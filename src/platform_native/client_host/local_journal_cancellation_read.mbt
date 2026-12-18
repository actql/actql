///|
/// Select the original signed Submission and its admitted Run under current
/// Cancel authority. Neither a supplied Run reference nor its CID grants use.
pub fn NativeLocalJournalCapture::lookup_submitted_run_for_cancellation_in_original_read(
  self : NativeLocalJournalCapture,
  principal : String,
  connection : String,
  expected_scope : String,
  reference : NativeClientSubmissionReference,
  now : Double,
) -> Result[
  (NativeClientSubmittedRunAdmission, NativeClientRunRecord),
  NativeLocalAdoptionIssue,
] {
  self.with_current_adoption_material_in_original_read((
    host,
    material,
    operations,
  ) => {
    match
      self.original_run_operation_allowed(
        host, material, principal, connection, expected_scope, "cancel",
      ) {
      Ok(true) => ()
      Ok(false) => return Err(Journal(AuthorizationDenied))
      Err(issue) => return Err(issue)
    }
    let admission = match
      host.journal.lookup_submitted_intent_with_operations(
        host.epoch,
        reference,
        expected_scope,
        true,
        now,
        operations~,
      ) {
      Ok(Submitted(record)) =>
        match record.run_admission {
          Some(value) => value
          None => return Err(Journal(CustodyLost))
        }
      Ok(UnresolvedSubmissionHistory) => return Err(Journal(CustodyLost))
      Err(issue) => return Err(Journal(issue))
    }
    let run = match
      host.journal.lookup_submitted_admission_with_reads(
        admission,
        expected_scope,
        reads=Some(operations.reads),
      ) {
      Ok(value) => value
      Err(issue) => return Err(Journal(issue))
    }
    match
      self.original_run_operation_allowed(
        host, material, principal, connection, expected_scope, "cancel",
      ) {
      Ok(true) => Ok((admission, run))
      Ok(false) => Err(Journal(AuthorizationDenied))
      Err(issue) => Err(issue)
    }
  })
}

///|
/// Observe only the same immutable cancellation record. It performs no Store
/// action, stop, retry, revision refresh or new execution admission.
pub fn NativeLocalJournalCapture::lookup_cancellation_in_original_read(
  self : NativeLocalJournalCapture,
  principal : String,
  connection : String,
  expected_scope : String,
  request : @host.ClientRequestIdentity,
  namespace_id : String,
  cancel_id : String,
  expected_revision : Int32,
) -> Result[NativeClientCancellationLookup, NativeLocalAdoptionIssue] {
  self.with_current_adoption_material_in_original_read((
    host,
    material,
    operations,
  ) => {
    if @host.client_request_authority_scope_cid(request) != expected_scope {
      return Err(Journal(ChangedIntent))
    }
    let failure : Ref[NativeLocalAdoptionIssue?] = Ref(None)
    let current = () => {
      match
        self.original_run_operation_allowed(
          host, material, principal, connection, expected_scope, "cancel",
        ) {
        Ok(value) => value
        Err(issue) => {
          if failure.val is None {
            failure.val = Some(issue)
          }
          false
        }
      }
    }
    let result = host.journal.lookup_cancellation_with_reads(
      request,
      namespace_id,
      cancel_id,
      expected_revision,
      current,
      reads=Some(operations.reads),
    )
    match failure.val {
      Some(issue) => Err(issue)
      None => result.map_err(issue => Journal(issue))
    }
  })
}

///|
/// Record through the same Journal transaction and original Store observer.
/// This retains the existing cancellation Owner, immutable intent, current
/// fences and lost-COMMIT uncertainty. A record is never physical stop ACK.
pub fn NativeLocalJournalCapture::cancel_operation_in_original_read(
  self : NativeLocalJournalCapture,
  principal : String,
  connection : String,
  expected_scope : String,
  request : @host.ClientRequestIdentity,
  namespace_id : String,
  cancel_id : String,
  expected_revision : Int32,
  publication : NativeClientCancellationPublication,
) -> Result[NativeClientCancellationRecord, NativeLocalAdoptionIssue] {
  self.with_current_adoption_material_in_original_read((
    host,
    material,
    operations,
  ) => {
    if @host.client_request_authority_scope_cid(request) != expected_scope {
      return Err(Journal(ChangedIntent))
    }
    let failure : Ref[NativeLocalAdoptionIssue?] = Ref(None)
    let current = () => {
      match
        self.original_run_operation_allowed(
          host, material, principal, connection, expected_scope, "cancel",
        ) {
        Ok(value) => value
        Err(issue) => {
          if failure.val is None {
            failure.val = Some(issue)
          }
          false
        }
      }
    }
    let result = host.journal.cancel_operation_with_operations(
      request, namespace_id, cancel_id, expected_revision, current, publication,
      operations,
    )
    match failure.val {
      Some(issue) => Err(issue)
      None => result.map_err(issue => Journal(issue))
    }
  })
}

///|
/// Cancel or observe the same retained Run through the combined Journal.
/// The invocation identifier selects only the wire reply, never a new Run.
pub fn NativeLocalJournalCapture::retained_sdk_cancellation_in_original_read(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  namespace_id : String,
  scope : String,
  definition_cid : String,
  cancel_id : String,
  expected_revision : Int32,
  attempt_id : String?,
) -> Result[String, NativeLocalAdoptionIssue] {
  if attempt_id is Some(value) && !@host.valid_client_cancellation_text(value) {
    return Err(InvalidInput)
  }
  guard policy.sdk_publication_store() is Some(installation) else {
    return Err(CustodyLost)
  }
  let (original, _) = match
    self.lookup_retained_sdk_run_for_operation(
      policy, namespace_id, scope, definition_cid, "cancel",
    ) {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  let identity = match
    @host.prepare_client_cancellation_identity(
      namespace_id,
      scope,
      cancel_id,
      original.definition(),
      expected_revision,
    ) {
    Err(issue) => return Err(Journal(CancellationIdentity(issue)))
    Ok(value) => value
  }
  let (principal, connection) = policy.subjects()
  guard attempt_id is Some(attempt) else {
    return self
      .lookup_cancellation_in_original_read(
        principal,
        connection,
        scope,
        original.request(),
        namespace_id,
        cancel_id,
        expected_revision,
      )
      .bind(lookup => {
        match lookup {
          UnresolvedCancellationHistory =>
            Ok(
              @host.client_cancellation_unknown_lookup_wire(
                namespace_id, scope, definition_cid, cancel_id, expected_revision,
              ),
            )
          OriginalCancellation(record) =>
            match @host.client_cancellation_lookup_wire(record) {
              Some(reply) => Ok(reply)
              None => Err(Encoding)
            }
        }
      })
  }
  self
  .combined_cancellation_publication(
    original.reference(),
    installation.store_authority_cid,
    installation.namespace_id,
    installation.store_record_bytes,
  )
  .bind(publication => {
    match
      self.cancel_operation_in_original_read(
        principal,
        connection,
        scope,
        original.request(),
        namespace_id,
        cancel_id,
        expected_revision,
        publication,
      ) {
      Ok(record) =>
        match @host.client_cancellation_attempt_wire(record, attempt) {
          Some(reply) => Ok(reply)
          None => Err(Encoding)
        }
      Err(Journal(issue) as failure) => {
        let reason : @host.ClientCancellationJournalOperationIssue[
          NativeClientRunJournalIssue,
        ] = match issue {
          CapacityExceeded => @host.CapacityExceeded
          AuthorizationDenied => @host.AuthorizationDenied
          ChangedIntent => @host.ChangedIntent
          CancellationOperation(original) => @host.Operation(original)
          _ => return Err(failure)
        }
        match
          @host.client_cancellation_rejection_wire(identity, attempt, reason) {
          Some(reply) => Ok(reply)
          None => Err(failure)
        }
      }
      Err(issue) => Err(issue)
    }
  })
}
