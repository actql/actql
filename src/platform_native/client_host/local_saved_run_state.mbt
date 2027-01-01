///|
/// Saved original outcome only. The SQL Submission metadata revision is never
/// exposed as a public control revision. Control remains the actual Run row.
struct NativeClientSavedRunState {
  original : @host.ClientRunStateOriginal?
  checkpoint_terminal : Bool
  state_wire : String
  control_revision : Int64
  cancellation_requested : Bool
  owner_observation : @publication.RunOwnerObservation?
}

///|
pub fn NativeClientSavedRunState::wire(
  self : NativeClientSavedRunState,
) -> String {
  self.state_wire
}

///|
pub fn NativeClientSavedRunState::owner_observation(
  self : Self,
) -> @publication.RunOwnerObservation? {
  self.owner_observation
}

///|
pub fn NativeClientSavedRunState::control_revision(
  self : NativeClientSavedRunState,
) -> Int64 {
  self.control_revision
}

///|
/// The absence of a stored State original is admitted only by the existing
/// Checkpoint restore path. It does not supply an observation revision.
pub fn NativeClientSavedRunState::is_original_checkpoint(
  self : NativeClientSavedRunState,
) -> Bool {
  self.original is None
}

///|
pub fn NativeClientSavedRunState::cancellation_requested(self : Self) -> Bool {
  self.cancellation_requested
}

///|
pub fn NativeClientSavedRunState::has_published_manifest(self : Self) -> Bool {
  self.original is Some(original) && original.original_manifest() is Some(_)
}

///|
pub(all) enum NativeSavedRunStatusObservation {
  RetainedStatus(NativeClientSavedRunState)
  ReadPublishedStatus(NativeClientSavedRunState)
  ReadModelTerminalStatus
}

///|
pub fn native_saved_run_status_observation(
  saved : Result[NativeClientSavedRunState, NativeClientSavedRunStateIssue],
) -> Result[NativeSavedRunStatusObservation, NativeClientSavedRunStateIssue] {
  match saved {
    Ok(state) if state.has_published_manifest() &&
      !state.cancellation_requested() => Ok(ReadPublishedStatus(state))
    Ok(state) => Ok(RetainedStatus(state))
    Err(ModelProofRequired) => Ok(ReadModelTerminalStatus)
    Err(issue) => Err(issue)
  }
}

///|
/// An authenticated terminal without an original Result manifest.
pub fn NativeClientSavedRunState::is_unpublished_terminal(self : Self) -> Bool {
  self.checkpoint_terminal ||
  (self.original is Some(original) && original.is_unpublished_terminal())
}

///|
pub(all) enum NativeClientSavedRunStateIssue {
  Unavailable
  ModelProofRequired
  Journal(NativeClientRunJournalIssue)
}

///|
fn NativeClientRunJournal::saved_run_state_locked(
  self : NativeClientRunJournal,
  reference : NativeClientSubmissionReference,
  request : @host.ClientRequestIdentity,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[
  (NativeClientSubmittedIntentRecord, NativeClientRunRecord),
  NativeClientRunJournalIssue,
] {
  match
    client_journal_issuance_anchor(
      self.database,
      "client_submitted_intent_custody",
      self.max_records,
      reads~,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let (original, selected_run) = match
    self.retained_submission_with_run(reference, reads~) {
    Ok(Some(value)) => value
    Ok(None) => return Err(CustodyLost)
    Err(issue) => return Err(issue)
  }
  guard original.run_admission is Some(admission) && selected_run is Some(run) else {
    return Err(CustodyLost)
  }
  if @host.client_request_identity_relation(admission.request, request) !=
    @host.SameRequest {
    return Err(ChangedIntent)
  }
  // The shared Submission reader has already joined this exact Definition to
  // the admitted Reference, logical Request and original Run revision.
  Ok((original, run))
}

///|
fn NativeClientRunJournal::retain_observed_run_state(
  self : NativeClientRunJournal,
  reference : NativeClientSubmissionReference,
  request : @host.ClientRequestIdentity,
  observed : NativeLocalObservedRunState,
  authority : NativeLocalPolicyAuthority,
  operations~ : NativeClientJournalOperationAccess,
  settlement~ : NativeLocalEffectObservationSettlement? = None,
) -> Result[NativeClientSavedRunState, NativeClientRunJournalIssue] {
  let reads = Some(operations.reads)
  let publication_current = () => {
    (
      authority.purpose is WriteConfiguredHttps(_, _, _) ||
      authority.current_for(self, request)
    ) &&
    observed.publisher.current_in_owned_transaction()
  }
  self.transaction_with_reads(
    () => {
      if (observed.effect_outcomes is Some(_)) != (settlement is Some(_)) {
        return Err(Checkpoint(InvalidMaterial))
      }
      if !publication_current() {
        return Err(AuthorizationDenied)
      }
      let (original, run) = match
        self.saved_run_state_locked(reference, request, reads~) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      // Legacy admission cannot be repaired with a later observation.
      if run.run_observation_originals is None {
        return Err(CustodyLost)
      }
      let definition = @publication.publication_contract_identity(
        run.definition,
      )
      if observed.definition_cid() != definition ||
        @host.client_request_identity_relation(observed.request, request) !=
        @host.SameRequest ||
        !physical_equal(observed.host, authority.host) {
        return Err(ForeignRun)
      }
      let store = observed.publisher.store
      let namespace_id = observed.publisher.namespace_id
      if !observed.publisher.current_in_owned_transaction() {
        return Err(AuthorizationDenied)
      }
      let publication = match
        install_native_client_cancellation_publication(
          store, namespace_id, 65536, 8192, 64,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      if run.publication_binding != publication.binding {
        return Err(ForeignRun)
      }
      if settlement is Some(ApprovedEffectObservation(effect)) {
        if !(effect.current)() {
          return Err(AuthorizationDenied)
        }
        match
          self.require_current_file_effect_settlement_locked(
            effect.claim,
            @env.now().reinterpret_as_int64(),
            reads~,
          ) {
          Ok(_) => ()
          Err(issue) => return Err(issue)
        }
        match self.require_file_effect_completion_locked(run, effect, reads) {
          Ok(_) => ()
          Err(issue) => return Err(issue)
        }
      }
      if settlement is Some(DirectEffectObservation(witness)) {
        // The Store commit and this observation are separate Writes. The
        // publication receipt must still belong to this exact Run and witness.
        guard physical_equal(witness.first.journal, self) &&
          @publication.publication_contract_identity(observed.receipt) ==
          witness.final_receipt_cid &&
          witness.matches_locked(operations) else {
          return Err(CustodyLost)
        }
      }
      let saved = match
        self.retain_run_state_locked(
          original,
          run,
          observed.wire(),
          Some(observed.original_manifest()),
          publication_current,
          operations~,
          returned_source_credentials=[],
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      // Ordinary Saved-state metadata continues to leave the Run alone.
      // The matched saved File continuation also settles its own claim.
      if !publication_current() {
        return Err(AuthorizationDenied)
      }
      let current_publication = match
        install_native_client_cancellation_publication(
          store, namespace_id, 65536, 8192, 64,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      if current_publication.binding != publication.binding {
        return Err(CustodyLost)
      }
      match settlement {
        None | Some(DirectEffectObservation(_)) => Ok(saved)
        Some(ApprovedEffectObservation(effect)) =>
          self
          .finish_file_effect_resume_locked(
            run,
            observed,
            saved.state_wire,
            effect,
            operations,
          )
          .map(completed => { ..saved, control_revision: completed.revision, })
      }
    },
    reads~,
  )
}

///|
/// A stopped producer can leave the Checkpoint in charge of the public state.
/// Only the original published Run can also own a delivery.
pub enum NativeStoppedRun {
  RetainedRun(String, @host.ClientRunStateOriginal)
  WaitingRun(String)
  ReturnedUnpublished(NativeClientSavedRunState)
}

///|
/// Reply from the stopped original only after its observation committed.
/// Reconciliation preserves the unknown outcome of the entered operation.
pub fn NativeStoppedRun::returned_unpublished(
  self : Self,
) -> NativeClientSavedRunState? {
  match self {
    ReturnedUnpublished(saved) if saved.is_unpublished_terminal() &&
      saved.owner_observation()
      is Some({ status: Failed, physical_stop_confirmed: true, .. }) =>
      Some(saved)
    ReturnedUnpublished(saved) if !saved.has_published_manifest() &&
      saved.owner_observation()
      is Some(
        { status: NeedsReconciliation, physical_stop_confirmed: true, .. },
      ) => Some(saved)
    _ => None
  }
}

///|
fn NativeClientRunJournal::retain_published_run_stop(
  self : Self,
  reference : NativeClientSubmissionReference,
  observed : NativeLocalObservedRunState,
  current : () -> Bool,
  operations : NativeClientJournalOperationAccess,
  returned_source_credentials : Array[
    @credential_resource.NativeReturnedSourceReadGrant,
  ],
) -> Result[NativeStoppedRun, NativeClientRunJournalIssue] {
  let reads = Some(operations.reads)
  self.transaction_with_reads(
    () => {
      guard current() else { return Err(AuthorizationDenied) }
      self
      .saved_run_state_locked(reference, observed.request, reads~)
      .bind(pair => {
        let (submitted, run) = pair
        guard run.publication_binding == Some(observed.publisher.store_binding) &&
          !run.cancellation_requested() &&
          @publication.run_definition_run_id(run.definition) is Ok(run_id) &&
          observed.definition_cid() ==
          @publication.publication_contract_identity(run.definition) &&
          submitted.restored_state_original is Some(saved) &&
          saved.original.original_manifest() is Some(manifest) &&
          @publication.publication_contract_identity(manifest) ==
          @publication.publication_contract_identity(
            observed.original_manifest(),
          ) else {
          return Err(CustodyLost)
        }
        if saved.control is Some((_, true)) {
          return Ok(RetainedRun(run_id, saved.original))
        }
        self
        .retain_stopped_published_state_locked(
          submitted,
          run,
          saved.original,
          current,
          operations,
          returned_source_credentials~,
        )
        .bind(saved => {
          guard saved.original is Some(state) else { return Err(CustodyLost) }
          Ok(RetainedRun(run_id, state))
        })
      })
    },
    reads~,
  )
}

///|
// The caller has confirmed its exact published state and physical return.
fn NativeClientRunJournal::retain_stopped_published_state_locked(
  self : Self,
  submitted : NativeClientSubmittedIntentRecord,
  run : NativeClientRunRecord,
  original : @host.ClientRunStateOriginal,
  current : () -> Bool,
  operations : NativeClientJournalOperationAccess,
  returned_source_credentials~ : Array[
    @credential_resource.NativeReturnedSourceReadGrant,
  ] = [],
) -> Result[NativeClientSavedRunState, NativeClientRunJournalIssue] {
  guard original.original_manifest() is Some(manifest) else {
    return Err(CustodyLost)
  }
  guard run.work_control(true) is Some(control) else {
    return Err(CapacityExceeded)
  }
  self.retain_run_state_locked(
    submitted,
    run,
    original.state_wire(),
    Some(manifest),
    current,
    operations~,
    control=Some(control),
    returned_source_credentials~,
  )
}

///|
fn NativeClientRunRecord::work_control(
  self : Self,
  stop_confirmed : Bool,
) -> @publication.RunControlFacts? {
  guard self.revision >= 0L && self.revision <= 2147483647L else { return None }
  Some({
    revision: self.revision.to_int(),
    cancellation_requested: self.cancellation_requested(),
    physically_unstarted: false,
    pre_dispatch_failure_confirmed: false,
    physical_close_confirmed: stop_confirmed,
  })
}

///|
// Replace the same Submission's observation. An acknowledged physical stop
// that changes current control advances the original Run in this Write.
fn NativeClientRunJournal::retain_run_state_locked(
  self : NativeClientRunJournal,
  original : NativeClientSubmittedIntentRecord,
  run : NativeClientRunRecord,
  candidate_wire : String,
  manifest : @publication.PublicationContract?,
  current : () -> Bool,
  operations~ : NativeClientJournalOperationAccess,
  retain_row~ : ((@host.ClientJournalPhysicalExactRow) -> Unit)? = None,
  model_failure~ : @publication.BoundModelHttpFailure? = None,
  model_unknown~ : (String, String)? = None,
  control~ : @publication.RunControlFacts? = None,
  advance_stop_revision~ : Bool = true,
  supersede_producer_stop~ : Bool = false,
  stopped_target~ : (NativeResumedTargetReadStart, String)? = None,
  returned_source_credentials~ : Array[
    @credential_resource.NativeReturnedSourceReadGrant,
  ],
) -> Result[NativeClientSavedRunState, NativeClientRunJournalIssue] {
  guard self.transaction_active else { return Err(CustodyLost) }
  if (manifest is Some(_) && model_failure is Some(_)) ||
    (
      model_unknown is Some(_) &&
      (manifest is Some(_) || model_failure is Some(_))
    ) {
    return Err(CustodyLost)
  }
  guard original.run_state_observation is Some((prior_revision, prior_key)) else {
    // Historical absence is not the original issuance of counter zero.
    return Err(CustodyLost)
  }
  let run_id = match @publication.run_definition_run_id(run.definition) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  // Pair a resumed read's terminal intent with the Submission observation
  // in the same control CAS, including an unconfirmed physical stop.
  let stopped_target = match stopped_target {
    Some((start, at)) => {
      guard manifest is None &&
        control is Some(facts) &&
        facts.revision.to_int64() == run.revision else {
        return Err(CustodyLost)
      }
      match original.require_waiting_producer_stop(run, operations.reads) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
      match
        start.stopped_checkpoint(self, run, at, !facts.physical_close_confirmed) {
        Ok(value) => Some(value)
        Err(issue) => return Err(issue)
      }
    }
    None => None
  }
  let advance_stop = stopped_target is Some(_) ||
    (
      advance_stop_revision &&
      control is Some({ physical_close_confirmed: true, .. }) &&
      (
        supersede_producer_stop ||
        !(original.restored_state_original
        is Some({ control: Some((_, true)), .. }))
      )
    )
  let control = if advance_stop {
    guard control is Some(facts) && facts.revision < 2147483647 else {
      return Err(CapacityExceeded)
    }
    Some({ ..facts, revision: facts.revision + 1, })
  } else {
    control
  }
  let observation = match
    @publication.prepare_run_state_observation(
      candidate_wire,
      run_id,
      prior_revision,
      65536,
      8192,
      64,
      control~,
    ) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  let revision = match observation.next_revision(prior_key, prior_revision) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  let revision = if run.checkpoint is Some(checkpoint) &&
    (
      prior_key is None ||
      (
        revision != prior_revision &&
        original.restored_state_original.bind(saved => {
          saved.checkpoint_producer_stopped_revision(checkpoint)
        })
        is Some(_)
      )
    ) {
    // Until settlement the Checkpoint exposes the current Run row revision.
    // Publication must follow that revision even when Producer stop was saved.
    if run.revision < 0L || run.revision >= 9007199254740991L {
      return Err(CustodyLost)
    }
    Int64::max(revision, run.revision + 1L)
  } else {
    revision
  }
  let state_wire = match observation.wire(revision) {
    Ok(value) => value
    Err(_) => return Err(CapacityExceeded)
  }
  let prepared = match (manifest, model_unknown) {
    (Some(original), None) =>
      @host.prepare_client_run_state_original(
        run.definition,
        original,
        state_wire,
      )
    (None, Some((attempt, entry_digest))) =>
      @host.prepare_client_dependent_model_unknown_run_state_original(
        run.definition,
        state_wire,
        attempt,
        entry_digest,
      )
    _ =>
      @host.prepare_client_unpublished_run_state_original(
        run.definition,
        state_wire,
        model_failure~,
      )
  }
  let state = match prepared {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  let returned_terminal = run.physical_start_claimed &&
    control is Some({ physical_close_confirmed: true, .. }) &&
    (state.original_manifest() is Some(_) || state.is_unpublished_terminal())
  if !returned_source_credentials.is_empty() && !returned_terminal {
    return Err(CustodyLost)
  }
  let wire = state.wire()
  let body = match
    submitted_intent_body(
      before_construction=submitted_encode_construction(
        self.database,
        operations,
      ),
      original.reference,
      original.intent,
      run_admission=original.run_admission,
      restart_cid=original.restart_cid,
      run_state_original=Some(wire),
      run_state_observation=Some((revision, Some(observation.key()))),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if !current() {
    return Err(AuthorizationDenied)
  }
  let run = if advance_stop {
    let next = match stopped_target {
      Some(checkpoint) => { ..run, checkpoint: Some(checkpoint), }
      None => run
    }
    match self.save_observed_run(next, run, operations) {
      Ok(saved) if control is Some(facts) &&
        saved.revision == facts.revision.to_int64() => saved
      Ok(_) => return Err(CustodyLost)
      Err(issue) => return Err(issue)
    }
  } else {
    run
  }
  let namespace_name = "client_submitted_intents"
  let key = original.reference.request_id
  let row_revision = match original.run_state_original {
    Some(prior) if prior == wire => original.revision
    _ => {
      self.invalidate_operation_submission()
      match
        compare_exchange_client_journal_value(
          self.database,
          namespace_name,
          key,
          original.revision,
          body,
          operations,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Physical(issue))
      }
    }
  }
  if state.is_unpublished_terminal() &&
    self.retire_cancellable_save_entry_locked(run.definition, operations)
    is Err(issue) {
    return Err(issue)
  }
  // A checkpoint projects its own status over the saved producer observation.
  let returned_failed_checkpoint = run.physical_start_claimed &&
    run.checkpoint is Some(checkpoint) &&
    checkpoint.state.status == @publication.Failed &&
    checkpoint.resume_intent is Some({ state: @checkpoint.ResumeCompleted, .. }) &&
    !state.needs_physical_reconciliation() &&
    control
    is Some({ revision: stopped_revision, physical_close_confirmed: true, .. }) &&
    stopped_revision.to_int64() == run.revision
  if (returned_terminal || returned_failed_checkpoint) &&
    operations.terminal_source_owner is Some((owner, write)) &&
    owner.retire(run, operations, write, current) is Err(issue) {
    return Err(issue)
  }
  if self.retire_returned_source_credentials_in_write(
      returned_source_credentials, operations,
    )
    is Err(issue) {
    return Err(issue)
  }
  if retain_row is Some(retain) {
    retain({ namespace_name, row: { key, revision: row_revision, body, }, })
  }
  Ok({
    original: Some(state),
    checkpoint_terminal: false,
    state_wire: state.state_wire(),
    owner_observation: Some(observation.owner_observation(revision)),
    control_revision: run.revision,
    cancellation_requested: run.cancellation_requested(),
  })
}

///|
fn NativeClientRunJournal::source_read_retirement_access(
  self : Self,
  operations : NativeClientJournalOperationAccess,
) -> @credential_resource.NativeSourceReadRetirementAccess {
  {
    database: self.database,
    read: operations.reads.read,
    lookup_claim: operations.lookup_claim,
    remove_exact: operations.remove_exact,
  }
}

///|
fn NativeClientRunJournal::retire_returned_source_credentials_in_write(
  self : Self,
  grants : Array[@credential_resource.NativeReturnedSourceReadGrant],
  operations : NativeClientJournalOperationAccess,
) -> Result[Unit, NativeClientRunJournalIssue] {
  if grants.is_empty() {
    return Ok(())
  }
  let access = self.source_read_retirement_access(operations)
  for grant in grants {
    if grant.retire_in_terminal_write(access) is Err(issue) {
      return Err(Physical(issue))
    }
  }
  Ok(())
}

///|
/// Save only the original actual-Store opaque observation, under current
/// adopted RunRead. Old compiler Allow is metadata, never current permission.
fn NativeLocalHostConnection::retain_submitted_run_state_with_operations(
  self : NativeLocalHostConnection,
  crypto : @crypto.Library,
  principal : String,
  connection : String,
  reference : NativeClientSubmissionReference,
  request : @host.ClientRequestIdentity,
  observed : NativeLocalObservedRunState,
  now : Double,
  operations~ : NativeClientJournalOperationAccess,
  capture~ : NativeLocalJournalCapture? = None,
  settlement~ : NativeLocalEffectObservationSettlement? = None,
) -> Result[NativeClientSavedRunState, NativeClientRunJournalIssue] {
  if !physical_equal(observed.host, self) ||
    @host.client_request_identity_relation(observed.request, request) !=
    @host.SameRequest {
    return Err(ForeignRun)
  }
  if observed.read_authority.principal != principal ||
    observed.read_authority.connection != connection ||
    !observed.require_current_for(self, request) {
    return Err(AuthorizationDenied)
  }
  let authority = match observed.read_authority.purpose {
    WriteConfiguredHttps(_, _, _) => observed.read_authority
    _ =>
      match
        native_local_policy_authority_for(
          self,
          crypto,
          principal,
          connection,
          request,
          ReadRunMaterials,
          capture~,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
  }
  match
    self.journal.lookup_submitted_intent_with_operations(
      self.epoch,
      reference,
      authority.scope,
      authority.current_for(self.journal, request),
      now,
      operations~,
    ) {
    Ok(Submitted(_)) => ()
    Ok(UnresolvedSubmissionHistory) => return Err(CustodyLost)
    Err(issue) => return Err(issue)
  }
  self.journal.retain_observed_run_state(
    reference,
    request,
    observed,
    authority,
    operations~,
    settlement~,
  )
}

///|
/// Restore exact saved bytes without Store open, publication, preparation or
/// execution. Missing legacy state remains Unavailable; current is independent.
fn NativeLocalHostConnection::lookup_submitted_run_state_with_operations(
  self : NativeLocalHostConnection,
  crypto : @crypto.Library,
  principal : String,
  connection : String,
  reference : NativeClientSubmissionReference,
  request : @host.ClientRequestIdentity,
  now : Double,
  operations~ : NativeClientJournalOperationAccess,
  expected_checkpoint_state~ : String? = None,
  capture~ : NativeLocalJournalCapture? = None,
) -> Result[NativeClientSavedRunState, NativeClientSavedRunStateIssue] {
  let authority = match
    native_local_policy_authority_for(
      self,
      crypto,
      principal,
      connection,
      request,
      ReadRunMaterials,
      capture~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Journal(issue))
  }
  self.lookup_submitted_run_state_with_authority(
    reference,
    request,
    now,
    authority,
    operations~,
    expected_checkpoint_state~,
  )
}

///|
fn NativeLocalHostConnection::lookup_submitted_run_state_with_authority(
  self : NativeLocalHostConnection,
  reference : NativeClientSubmissionReference,
  request : @host.ClientRequestIdentity,
  now : Double,
  authority : NativeLocalPolicyAuthority,
  operations~ : NativeClientJournalOperationAccess,
  expected_checkpoint_state~ : String? = None,
  model_store~ : (@publication_store.Store, String, NativeLocalStoreOperation)? = None,
  reconcile_unobserved_start~ : Bool = false,
) -> Result[NativeClientSavedRunState, NativeClientSavedRunStateIssue] {
  let reads = Some(operations.reads)
  // Status is already admitted in this Read. The Model evidence readers
  // still check it across external Store calls.
  let current = () => {
    authority.material is None || authority.current_for(self.journal, request)
  }
  match
    self.journal.lookup_submitted_intent_with_operations(
      self.epoch,
      reference,
      authority.scope,
      current(),
      now,
      operations~,
    ) {
    Ok(Submitted(value)) if value.run_admission is Some(_) => ()
    Ok(_) => return Err(Unavailable)
    Err(issue) => return Err(Journal(issue))
  }
  self.journal
  .transaction_with_reads(
    () => {
      if !current() {
        return Err(AuthorizationDenied)
      }
      let read = self.journal
        .saved_run_state_locked(reference, request, reads~)
        .bind(saved => {
          let (submitted, run) = saved
          // Match the committed checkpoint before projecting the current
          // control revision onto its public observation.
          if expected_checkpoint_state is Some(wire) &&
            run.checkpoint.map(checkpoint => checkpoint.state.wire) !=
            Some(wire) {
            return Err(CustodyLost)
          }
          authority.restore_saved_run_in_snapshot(
            submitted,
            run,
            operations,
            model_store,
            reconcile_unobserved_start~,
          )
        })
      if !current() {
        return Err(AuthorizationDenied)
      }
      read
    },
    reads~,
  )
  .map_err(issue => NativeClientSavedRunStateIssue::Journal(issue))
  .bind(result => {
    match result {
      (Some(value), _) => Ok(value)
      (None, true) => Err(ModelProofRequired)
      (None, false) => Err(Unavailable)
    }
  })
}

///|
// Status and Inspect use the same Run original, Model evidence and
// accepted-but-unpublished observation.
fn NativeLocalPolicyAuthority::restore_saved_run_in_snapshot(
  authority : Self,
  submitted : NativeClientSubmittedIntentRecord,
  run : NativeClientRunRecord,
  operations : NativeClientJournalOperationAccess,
  model_store : (@publication_store.Store, String, NativeLocalStoreOperation)?,
  reconcile_unobserved_start~ : Bool = false,
) -> Result[(NativeClientSavedRunState?, Bool), NativeClientRunJournalIssue] {
  let model = match (authority.capture, model_store) {
    (Some(captured), Some((store, namespace_id, operation))) if operations.reads.before_metadata_construction
      is Some(_) =>
      Some(
        (
          (attempt, raw) => {
            captured.restore_saved_model_failure_in_snapshot(
              authority,
              run,
              store,
              namespace_id,
              operation,
              (attempt, raw),
              operations,
            )
          },
          (attempt, digest) => {
            captured.restore_saved_dependent_model_unknown_in_snapshot(
              authority,
              run,
              submitted,
              store,
              namespace_id,
              operation,
              (attempt, digest),
              operations,
            )
          },
        ),
      )
    _ => None
  }
  match
    restore_native_saved_run_state(submitted, run, operations.reads, model~) {
    Ok((None, false)) =>
      authority.host.journal
      .observe_unpublished_accepted_run(
        submitted,
        run,
        operations.reads,
        reconcile_unobserved_start~,
      )
      .map(value => (value, false))
    Ok((None, true)) if model_store is Some(_) && model is None =>
      Err(CustodyLost)
    other => other
  }
}
