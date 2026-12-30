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
fn[T] NativeLocalJournalCapture::with_cancellation_authority(
  self : NativeLocalJournalCapture,
  principal : String,
  connection : String,
  expected_scope : String,
  request : @host.ClientRequestIdentity,
  https_authority : NativeLocalPolicyAuthority?,
  operation : (
    NativeClientRunJournal,
    NativeClientJournalOperationAccess,
    () -> Bool,
  ) -> Result[T, NativeClientRunJournalIssue],
) -> Result[T, NativeLocalAdoptionIssue] {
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
      if https_authority is Some(authority) {
        return self.configured_https_cancellation_current(authority)
      }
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
    let result = operation(host.journal, operations, current)
    match failure.val {
      Some(issue) => Err(issue)
      None => result.map_err(issue => Journal(issue))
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
  https_authority : NativeLocalPolicyAuthority?,
) -> Result[NativeClientCancellationLookup, NativeLocalAdoptionIssue] {
  self.with_cancellation_authority(
    principal,
    connection,
    expected_scope,
    request,
    https_authority,
    (journal, operations, current) => {
      journal.lookup_cancellation_with_reads(
        request,
        namespace_id,
        cancel_id,
        expected_revision,
        current,
        reads=Some(operations.reads),
      )
    },
  )
}

///|
/// The active Source needs its exact Read back after a refused COMMIT and
/// confirmed rollback.
fn NativeLocalJournalCapture::return_refused_cancellation_write(
  self : Self,
) -> Bool {
  self.original_resources is Some(resources) &&
  resources.combined_store_operation is Some(operation) &&
  operation.receiver.source_control is Some(control) &&
  control.reading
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
  https_authority : NativeLocalPolicyAuthority?,
  retirement? : Ref[NativeCancelledCheckpoint?],
) -> Result[NativeClientCancellationRecord, NativeLocalAdoptionIssue] {
  self.with_cancellation_authority(
    principal,
    connection,
    expected_scope,
    request,
    https_authority,
    (journal, operations, current) => {
      journal.cancel_operation_with_operations(
        request,
        namespace_id,
        cancel_id,
        expected_revision,
        current,
        publication,
        operations,
        return_refused_write=self.return_refused_cancellation_write(),
        retirement?,
        observe_accepted=record => {
          if self.installed_run_observation() is Some(observer) {
            (observer.emit)(
              {
                namespace_id: record.namespace_id,
                authority_scope_cid: @host.client_request_authority_scope_cid(
                  record.request,
                ),
                definition_cid: @publication.publication_contract_identity(
                  record.definition,
                ),
              },
              ObservedCancellationAccepted(record.observed_revision),
            )
          }
        },
      )
    },
  )
}

///|
pub(all) enum NativeRetainedCancellationRun {
  AdoptedCancellationRun(NativeLocalRunPolicyBinding)
  SubmittedCancellationRun(NativeClientSubmissionReference, Double)
  ConfiguredHttpsCancellationRun(NativeLocalPolicyAuthority)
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
/// Select the cancellation of this original Run at its observed control
/// revision. The existing cancellation transaction owns admission and replay.
pub fn NativeLocalJournalCapture::prepare_retained_run_id_cancellation_in_original_read(
  self : Self,
  principal : String,
  connection : String,
  id : String,
  now : Double,
) -> Result[
  (NativeRetainedCancellationRun, NativeRetainedCancellationRequest),
  NativeLocalAdoptionIssue,
] {
  self
  .lookup_retained_run_id_in_original_read(principal, connection, id)
  .bind(selection => {
    let (authority, original) = selection
    let definition = original.definition()
    guard @publication.publication_contract_run_definition_scope(definition)
      is Some(namespace_id) else {
      return Err(Journal(ForeignRun))
    }
    let definition_cid = @publication.publication_contract_identity(definition)
    self
    .restore_status_original_in_original_read(authority, original, now)
    .bind(observed => {
      let revision = match observed {
        Ok(state) => state.control_revision()
        Err(Journal(issue)) => return Err(Journal(issue))
        Err(_) => return Err(Journal(CustodyLost))
      }
      guard revision >= 0L && revision <= 2147483647L else {
        return Err(Journal(CancellationIdentity(InvalidRevision)))
      }
      let cancel_id = "run-cancel-" +
        definition_cid +
        "-" +
        revision.to_string()
      Ok(
        (
          SubmittedCancellationRun(original.reference(), now),
          {
            namespace_id,
            scope: authority.run_read_scope(),
            definition_cid,
            cancel_id,
            expected_revision: revision.to_int(),
            attempt_id: Some(cancel_id),
          },
        ),
      )
    })
  })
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
  retirement? : Ref[NativeCancelledCheckpoint?],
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
    ConfiguredHttpsCancellationRun(authority) => {
      guard authority.purpose is CancelConfiguredHttps(_) else {
        return Err(issue(Journal(AuthorizationDenied)))
      }
      self
      .lookup_configured_https_reference_in_original_read(
        authority, namespace_id, scope, definition_cid,
      )
      .map(pair => pair.0)
    }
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
          selected_rows: None,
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
  let https_authority = match locator {
    ConfiguredHttpsCancellationRun(authority) => Some(authority)
    _ => None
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
        https_authority,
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
      let result = self
        .cancel_operation_in_original_read(
          principal,
          connection,
          scope,
          original.request(),
          namespace_id,
          cancel_id,
          expected_revision,
          publication,
          https_authority,
          retirement?,
        )
        .map(record => OriginalCancellation(record))
      if result is Err(_) && retirement is Some(selected) {
        selected.val = None
      }
      if result is Ok(OriginalCancellation(record)) &&
        record.action is (AcceptCancellation | AlreadyRequested) {
        self.signal_original_source_stop(namespace_id, scope, definition_cid)
      }
      project(identity, result)
    })
  })
}

///|
/// Resolve the current HTTPS Account on entry and at the cancellation transaction fence.
fn NativeLocalJournalCapture::configured_https_cancellation_current(
  self : Self,
  authority : NativeLocalPolicyAuthority,
) -> Bool {
  guard authority.purpose is CancelConfiguredHttps(current_account) &&
    authority.belongs_to_original_read(self) &&
    current_account() is Some(wire) &&
    self.observe_configured_https_subject(authority.principal, wire)
    is Ok((_, (principal, connection, scope), account)) &&
    scope == authority.scope else {
    return false
  }
  self
  .read_account_memo(account)
  .evaluate({ principal, connection, resource: "run", operation: "cancel", })
  is @authorization.Allow(_)
}

///|
pub fn NativeLocalJournalCapture::retained_configured_https_cancellation_in_original_read(
  self : Self,
  principal : String,
  current_account : () -> Bytes?,
  request : NativeRetainedCancellationRequest,
  retain_review? : (
    NativeCancelledCheckpoint,
    @local.ClientLocalRunInstallationData,
  ) -> Unit,
) -> Result[String, NativeLocalAdoptionIssue] {
  guard current_account() is Some(account) else {
    return Err(Journal(AuthorizationDenied))
  }
  let authority = match
    self.admit_configured_https_operation_in_original_read(
      principal,
      account,
      CancelConfiguredHttps(current_account),
      "run",
      "cancel",
    ) {
    Ok(authority) => authority
    Err(RunReadDenied) => return Err(Journal(AuthorizationDenied))
    Err(RunReadScope(issue)) => return Err(issue)
    Err(RunReadUnavailable) => return Err(OriginalResourceScopePending)
  }
  if request.attempt_id is None {
    return self.retained_public_cancellation_in_original_read(
      (authority.principal, authority.connection),
      ConfiguredHttpsCancellationRun(authority),
      None,
      request,
    )
  }
  self
  .bind_configured_https_policy_in_original_read(authority)
  .bind(policy => {
    self.retained_public_cancellation_in_original_read(
      policy.subjects(),
      ConfiguredHttpsCancellationRun(authority),
      policy.sdk_publication_store(),
      request,
      retain_review?,
    )
  })
}

///|
pub fn NativeLocalJournalCapture::retained_adopted_cancellation_in_original_read(
  self : Self,
  request : NativeRetainedCancellationRequest,
  retain_review? : (
    NativeCancelledCheckpoint,
    @local.ClientLocalRunInstallationData,
  ) -> Unit,
) -> Result[String, NativeLocalAdoptionIssue] {
  let access = if request.attempt_id is None {
    LookupOriginalCancellation
  } else {
    ReadRunPolicy
  }
  self
  .bind_adopted_sdk_policy(access, None, None)
  .bind(policy => {
    self.retained_public_cancellation_in_original_read(
      policy.subjects(),
      AdoptedCancellationRun(policy),
      policy.sdk_publication_store(),
      request,
      retain_review?,
    )
  })
}

///|
fn NativeLocalJournalCapture::retained_public_cancellation_in_original_read(
  self : Self,
  subjects : (String, String),
  locator : NativeRetainedCancellationRun,
  installation : @local.ClientLocalRunInstallationData?,
  request : NativeRetainedCancellationRequest,
  retain_review? : (
    NativeCancelledCheckpoint,
    @local.ClientLocalRunInstallationData,
  ) -> Unit,
) -> Result[String, NativeLocalAdoptionIssue] {
  let retirement = Ref(None)
  self.retained_cancellation_in_original_read(
    subjects,
    locator,
    request,
    () => {
      guard installation is Some(store) else { return Err(CustodyLost) }
      Ok((store.store_authority_cid, store.store_record_bytes))
    },
    _ => Ok(()),
    (identity, result) => {
      if result is Ok(_) &&
        retain_review is Some(retain) &&
        retirement.val is Some(review) &&
        installation is Some(store) {
        retain(review, store)
      }
      retained_cancellation_reply(request, identity, result)
    },
    issue => issue,
    retirement~,
  )
}

///|
/// Render the public operation reply from the common cancellation record.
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
