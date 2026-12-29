///|
/// Immutable input for the existing submission compiler. This does not carry
/// a grant, claim, lease, policy outcome or replacement submission.
struct NativeLocalApprovedPreparation {
  submitted : NativeClientSubmittedIntentRecord
  attempt : String
  selection : NativeLocalPreparationSelection
}

///|
pub fn NativeLocalApprovedPreparation::submitted(
  self : Self,
) -> NativeClientSubmittedIntentRecord {
  self.submitted
}

///|
pub fn NativeLocalApprovedPreparation::attempt(self : Self) -> String {
  self.attempt
}

///|
pub fn NativeLocalJournalCapture::read_preparation_resume_input_in_original_read(
  self : Self,
  selected : NativeLocalPreparationSelection,
  principal : String,
  connection : String,
  namespace_id : String,
) -> Result[NativeLocalApprovedPreparation, NativeLocalAdoptionIssue] {
  guard namespace_id == selected.namespace_id else {
    return Err(Journal(ForeignRun))
  }
  let scope = @host.client_request_authority_scope_cid(selected.request)
  guard self.admit_run_read_in_original_read(principal, connection)
    is Ok(authority) &&
    authority.run_read_scope() == scope else {
    return Err(Journal(AuthorizationDenied))
  }
  let now = @env.now().reinterpret_as_int64()
  let submitted = match
    self.lookup_submitted_intent_in_original_read(
      principal,
      connection,
      scope,
      selected.reference,
      now.to_double(),
      namespace_id=Some(namespace_id),
    ) {
    Ok(Submitted(value)) => value
    Ok(_) => return Err(CustodyLost)
    Err(issue) => return Err(issue)
  }
  guard submitted.run_admission is None &&
    !submitted.cancelled_before_admission &&
    submitted.preparation_checkpoint is Some(record) &&
    record.request == selected.request &&
    record.artifact.checkpoint_cid == selected.checkpoint_cid &&
    record.artifact.checkpoint.checkpoint_id == selected.checkpoint_id &&
    record.artifact.checkpoint.prepare_attempt_id() is Some(attempt) &&
    record.verified_wire is Some(_) &&
    preparation_resume_available(record, now) else {
    return Err(Journal(Checkpoint(NeedsOriginalContinuation)))
  }
  Ok({ submitted, attempt, selection: selected, })
}

///|
fn preparation_resume_available(
  record : @host.ClientPreparationCheckpoint,
  now : Int64,
) -> Bool {
  record.admitted_definition is None &&
  record.resume_intent is Some(intent) &&
  (
    intent.state == @checkpoint.ResumePending ||
    (
      intent.state == @checkpoint.ResumeClaimed &&
      intent.lease_expires_ms <= now
    )
  ) &&
  @values.epoch_milliseconds_timestamp(now) is Some(at) &&
  @checkpoint.checkpoint_expired_at(record.artifact, at) == Ok(false)
}

///|
/// Reuse only the authenticated intent. Do not call the ingress writer,
/// create a second name, or persist a different preparation problem.
fn NativeLocalApprovedPreparation::matches(
  self : Self,
  input : NativeLocalPreparedSubmission,
) -> Bool {
  let selection = self.selection
  self.submitted.reference.original.wire == input.reference.original.wire &&
  self.submitted.preparation_checkpoint_cid == Some(selection.checkpoint_cid) &&
  @host.client_submitted_intent_wire(self.submitted.intent) ==
  @host.client_submitted_intent_wire(input.intent) &&
  input.preparation.intent_cid ==
  @host.client_submitted_intent_cid(input.intent) &&
  input.preparing_attempt == (selection.namespace_id, self.attempt) &&
  input.scope == @host.client_request_authority_scope_cid(selection.request) &&
  native_client_submitted_preparation(input.preparation) is Computation(_)
}

///|
priv struct NativeLocalPreparationClaim {
  original : NativeLocalPreparationSigningOriginal
  lease : @host.ClientPreparationLease
}

///|
/// Claim exactly the approved original, after all answer Read loans return.
/// Every new connection must authenticate both signatures again.
fn NativeLocalJournalCapture::claim_preparation(
  self : Self,
  policy : NativeLocalRunPolicyBinding,
  selection : NativeLocalValuesRunSelection,
  store : @publication_store.Store,
) -> Result[NativeLocalPreparationClaim, NativeLocalAdoptionIssue] {
  let submitted = selection.original
  guard submitted.preparation_checkpoint is Some(selected) &&
    selected.request == selection.request &&
    selected.artifact.checkpoint.prepare_attempt_id() == Some(selection.attempt) &&
    selected.admitted_definition is None &&
    !submitted.cancelled_before_admission &&
    submitted.run_admission is None else {
    return Err(CustodyLost)
  }
  let held = match
    self.preparation_signing_original(
      policy,
      {
        reference: submitted.reference,
        request: selection.request,
        namespace_id: selection.namespace_id,
        checkpoint_id: selected.artifact.checkpoint.checkpoint_id,
        checkpoint_cid: selected.artifact.checkpoint_cid,
      },
      store,
    ) {
    Ok(value) if value.record == selected &&
      @host.client_submitted_intent_wire(value.context.intent) ==
      @host.client_submitted_intent_wire(submitted.intent) => value
    Ok(_) => return Err(Journal(Checkpoint(StaleRevision)))
    Err(issue) => return Err(issue)
  }
  let verified = match held.verified_answer(policy, true) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  self.with_current_adoption_material_in_original_read((
    host,
    material,
    operations,
  ) => {
    let reads = Some(operations.reads)
    let authorized = () => {
      physical_equal(host, policy.host) &&
      material.account.configuration_cid() ==
      selected.binding.environment_binding_cid &&
      held.current(policy, true)
    }
    if !authorized() {
      return Err(Journal(AuthorizationDenied))
    }
    host.journal
    .transaction_with_reads(
      () => {
        let original = match
          host.journal.retained_submission(submitted.reference, reads~) {
          Ok(Some(value)) => value
          Ok(_) => return Err(CustodyLost)
          Err(issue) => return Err(issue)
        }
        guard original.preparation_checkpoint == Some(selected) &&
          !original.cancelled_before_admission &&
          original.run_admission is None &&
          @host.client_submitted_intent_wire(original.intent) ==
          @host.client_submitted_intent_wire(submitted.intent) &&
          authorized() &&
          selected.claim(
            held.material,
            verified,
            verified.resolution_cid,
            @env.now().reinterpret_as_int64(),
            30000L,
          )
          is Some(lease) else {
          return Err(Checkpoint(NeedsOriginalContinuation))
        }
        if host.journal.advance_preparation_locked(
            self,
            selected,
            lease.record,
            operations,
          )
          is Err(issue) {
          return Err(issue)
        }
        if !authorized() || !lease.current(@env.now().reinterpret_as_int64()) {
          return Err(AuthorizationDenied)
        }
        Ok({ original: held, lease, })
      },
      reads~,
    )
    .map_err(issue => Journal(issue))
  })
}

///|
/// The claimed locator and the first Ready must advance together. A stale
/// generation, changed compilation or mismatched original rolls back both.
fn NativeClientRunJournal::complete_preparation_locked(
  self : Self,
  claim : NativeLocalPreparationClaim,
  submitted : NativeClientSubmittedIntentRecord,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  operations : NativeClientJournalOperationAccess,
) -> Result[Unit, NativeClientRunJournalIssue] {
  let original = claim.original
  guard submitted.preparation_checkpoint is Some(selected) &&
    !submitted.cancelled_before_admission &&
    submitted.reference.original.wire ==
    original.selection.reference.original.wire &&
    @host.client_submitted_intent_wire(submitted.intent) ==
    @host.client_submitted_intent_wire(original.context.intent) &&
    claim.lease.complete(
      selected,
      original.material,
      compiled,
      definition,
      @env.now().reinterpret_as_int64(),
    )
    is Some(next) else {
    return Err(Checkpoint(NeedsOriginalContinuation))
  }
  self.advance_preparation_locked(original.capture, selected, next, operations)
}
