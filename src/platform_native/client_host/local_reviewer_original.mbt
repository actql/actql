///|
/// A preparation has no Run state. Run-only reviewers still have to
/// supply their exact definition and original checkpoint state.
priv struct NativeLocalReviewerOriginal {
  run_definition_cid : String?
  checkpoint_cid : String
  revision : Int64
  cancellation_requested : Bool
  state : @checkpoint.RunStateView?
}

///|
fn NativeClientOriginalCheckpointMetadata::reviewer_original(
  self : Self,
) -> NativeLocalReviewerOriginal {
  {
    run_definition_cid: Some(self.run_definition_cid),
    checkpoint_cid: self.checkpoint_cid,
    revision: self.revision,
    cancellation_requested: self.cancellation_requested,
    state: Some(self.state),
  }
}

///|
fn NativeLocalPreparationSigningOriginal::reviewer_original(
  self : Self,
) -> NativeLocalReviewerOriginal {
  {
    run_definition_cid: None,
    checkpoint_cid: self.record.artifact.checkpoint_cid,
    revision: self.record.revision,
    cancellation_requested: self.cancelled,
    state: None,
  }
}

///|
fn NativeLocalEffectReviewerBinding::original_snapshot_locked(
  self : Self,
  expected_checkpoint : String,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[NativeLocalReviewerProofSnapshot, NativeClientRunJournalIssue] {
  let journal = self.host.journal
  if self.original.run_definition_cid is Some(run) {
    return local_reviewer_proof_snapshot_locked(
      journal,
      self.request,
      run,
      expected_checkpoint,
      reads~,
      checkpoint_kind=self.installed.checkpoint_kind,
    )
  }
  guard self.approval_scope is PreparationApproval(original) &&
    original.active(@env.now().to_double()) &&
    self.installed.checkpoint_kind == @checkpoint.RunScope &&
    self.installed.reviewer.key_id == original.record.reviewer.key_id &&
    self.installed.reviewer.reviewer_id == original.record.reviewer.reviewer_id &&
    original.selection.request == self.request &&
    native_client_submission_reference_wire(original.selection.reference) ==
    native_client_submission_reference_wire(self.reference) &&
    expected_checkpoint == original.selection.checkpoint_cid else {
    return Err(AuthorizationDenied)
  }
  let saved = match journal.retained_submission(self.reference, reads~) {
    Ok(Some(record)) => record
    Err(issue) => return Err(issue)
    _ => return Err(CustodyLost)
  }
  guard saved.preparation_checkpoint is Some(current) &&
    current == original.record &&
    saved.preparation_checkpoint_cid == Some(expected_checkpoint) &&
    @host.client_submitted_intent_wire(saved.intent) ==
    @host.client_submitted_intent_wire(original.context.intent) &&
    !saved.cancelled_before_admission &&
    saved.run_admission is None else {
    return Err(Checkpoint(StaleRevision))
  }
  Ok({
    artifact: current.artifact,
    revision: current.revision,
    cancellation_requested: false,
    state: None,
    reported_unknown_effect_count: 0,
    settlement_only: false,
  })
}

///|
fn NativeLocalEffectReviewerBinding::original_snapshot(
  self : Self,
) -> Result[NativeLocalReviewerProofSnapshot, NativeClientRunJournalIssue] {
  if self.original.run_definition_cid is Some(run) {
    return local_reviewer_proof_snapshot(
      self.host.journal,
      self.request,
      run,
      self.original.checkpoint_cid,
      checkpoint_kind=self.installed.checkpoint_kind,
    )
  }
  guard self.approval_scope is PreparationApproval(original) else {
    return Err(CustodyLost)
  }
  match
    original.capture.with_original_journal_queries((host, queries) => {
      let authority = match
        original.capture.current_original_adoption_material(host, queries) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let access = queries.access()
      let scope = @host.client_request_authority_scope_cid(self.request)
      let current = () => {
        physical_equal(self.host, host) &&
        original.context.account.configuration_cid() ==
        authority.account.configuration_cid() &&
        original.capture.original_run_operation_allowed(
          host,
          authority,
          self.principal,
          self.connection,
          scope,
          "read",
        )
        is Ok(true) &&
        original.capture.operation_account(host, authority, {
          principal: self.principal,
          connection: self.connection,
          resource: "source-free-values",
          operation: "write",
        })
        is Ok(@authorization.Delegate(_))
      }
      queries.with_original_journal_snapshot(access, () => {
        if !current() {
          return Err(Journal(AuthorizationDenied))
        }
        let selected = self.original_snapshot_locked(
          self.original.checkpoint_cid,
          reads=Some(access),
        )
        if !current() {
          return Err(Journal(AuthorizationDenied))
        }
        selected.map_err(issue => Journal(issue))
      })
    }) {
    Ok(value) => Ok(value)
    Err(Journal(issue)) => Err(issue)
    _ => Err(CustodyLost)
  }
}
