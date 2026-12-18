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
fn NativeLocalJournalCapture::lookup_cancellation_in_original_read(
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
fn NativeLocalJournalCapture::cancel_operation_in_original_read(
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
pub(all) enum NativeRetainedCancellationRun {
  AdoptedCancellationRun(NativeLocalRunPolicyBinding)
  SubmittedCancellationRun(NativeClientSubmissionReference, Double)
}

///|
pub(all) struct NativeRetainedCancellationRequest {
  namespace_id : String
  scope : String
  definition_cid : String
  cancel_id : String
  expected_revision : Int32
  attempt_id : String?
}

///|
/// The original Journal selects and prepares one Cancel operation. The
/// caller supplies its Store opening and projects the acknowledged outcome.
pub fn[T, Issue] NativeLocalJournalCapture::retained_cancellation_in_original_read(
  self : Self,
  subjects : (String, String),
  locator : NativeRetainedCancellationRun,
  request : NativeRetainedCancellationRequest,
  open_store : () -> Result[(String, Int64), Issue],
  retain : (@host.ClientCancellationIdentity) -> Result[Unit, Issue],
  project : (
    @host.ClientCancellationIdentity,
    Result[NativeClientCancellationLookup, NativeLocalAdoptionIssue],
  ) -> Result[T, Issue],
  issue : (NativeLocalAdoptionIssue) -> Issue,
) -> Result[T, Issue] {
  let {
    namespace_id,
    scope,
    definition_cid,
    cancel_id,
    expected_revision,
    attempt_id,
  } = request
  if attempt_id is Some(value) && !@host.valid_client_cancellation_text(value) {
    return Err(issue(InvalidInput))
  }
  let (principal, connection) = subjects
  let selected = match locator {
    AdoptedCancellationRun(policy) =>
      self
      .lookup_retained_sdk_run_for_operation(
        policy, namespace_id, scope, definition_cid, "cancel",
      )
      .map(pair => pair.0)
    SubmittedCancellationRun(reference, now) =>
      self
      .lookup_submitted_run_for_cancellation_in_original_read(
        principal, connection, scope, reference, now,
      )
      .map(pair => {
        let (admission, run) = pair
        {
          reference,
          request: native_client_submitted_run_request(admission),
          definition: run.definition,
          scope,
        }
      })
  }
  let original = match selected {
    Ok(value) => value
    Err(cause) => return Err(issue(cause))
  }
  if @publication.publication_contract_identity(original.definition()) !=
    definition_cid ||
    @publication.publication_contract_run_definition_scope(
      original.definition(),
    ) !=
    Some(namespace_id) {
    return Err(issue(Journal(ForeignRun)))
  }
  let identity = match
    @host.prepare_client_cancellation_identity(
      namespace_id,
      scope,
      cancel_id,
      original.definition(),
      expected_revision,
    ) {
    Err(cause) => return Err(issue(Journal(CancellationIdentity(cause))))
    Ok(value) => value
  }
  if attempt_id is None {
    return project(
      identity,
      self.lookup_cancellation_in_original_read(
        principal,
        connection,
        scope,
        original.request(),
        namespace_id,
        cancel_id,
        expected_revision,
      ),
    )
  }
  open_store()
  .bind(pair => {
    let (authority, record_bytes) = pair
    self
    .combined_cancellation_publication(
      original.reference(),
      authority,
      namespace_id,
      record_bytes,
    )
    .map_err(issue)
  })
  .bind(publication => {
    retain(identity).bind(_ => {
      project(
        identity,
        self
        .cancel_operation_in_original_read(
          principal,
          connection,
          scope,
          original.request(),
          namespace_id,
          cancel_id,
          expected_revision,
          publication,
        )
        .map(record => OriginalCancellation(record)),
      )
    })
  })
}

///|
/// Render the public SDK operation reply from the common cancellation record.
pub fn retained_cancellation_reply(
  request : NativeRetainedCancellationRequest,
  identity : @host.ClientCancellationIdentity,
  observed : Result[NativeClientCancellationLookup, NativeLocalAdoptionIssue],
) -> Result[String, NativeLocalAdoptionIssue] {
  match (request.attempt_id, observed) {
    (None, Ok(UnresolvedCancellationHistory)) =>
      Ok(
        @host.client_cancellation_unknown_lookup_wire(
          request.namespace_id,
          request.scope,
          request.definition_cid,
          request.cancel_id,
          request.expected_revision,
        ),
      )
    (None, Ok(OriginalCancellation(record))) =>
      match @host.client_cancellation_lookup_wire(record) {
        Some(reply) => Ok(reply)
        None => Err(Encoding)
      }
    (Some(attempt), Ok(OriginalCancellation(record))) =>
      match @host.client_cancellation_attempt_wire(record, attempt) {
        Some(reply) => Ok(reply)
        None => Err(Encoding)
      }
    (Some(attempt), Err(Journal(cause) as failure)) => {
      let reason : @host.ClientCancellationJournalOperationIssue[
        NativeClientRunJournalIssue,
      ] = match cause {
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
    (_, Err(issue)) => Err(issue)
    (Some(_), Ok(UnresolvedCancellationHistory)) => Err(CustodyLost)
  }
}
