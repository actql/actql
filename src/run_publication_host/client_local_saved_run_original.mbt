///|
/// Exact retained Run metadata from the same physical Saved Read. The
/// publication chain, named Result authority and close still have their owners.
struct ClientLocalSavedRunOriginal {
  snapshot : ClientSavedSubmissionSnapshot
  policy : ClientLocalRunPolicyOriginal
  original : ClientSavedRunOriginal
  run_policy_wire : String
  run_observation_wire : String
  checkpoint_status_original : @checkpoint.RunStateView?
  completed_effect_checkpoint : Bool
  checkpoint_companion : Bool
  checkpoint_outcome : (
    @publication.RunOutcomeStatus,
    @checkpoint.ResumeIntentState?,
    @checkpoint.CheckpointKind,
  )?
  cancellable_checkpoint : ClientCheckpointJournalRecord?
  effect_reconciliation_checkpoint : @checkpoint.SealedCheckpoint?
  effect_retirement_checkpoint : @checkpoint.SealedCheckpoint?
  published_effect_preview : String?
  published_captured_model : Bool
  owner_required : ClientLocalSavedRunSupport?
}

///|
/// Original owners needed to use a verified saved Run. Project this only after
/// authenticating and authorizing that Run.
pub(all) enum ClientLocalSavedRunSupport {
  SavedModelOwnerRequired
  SavedCheckpointOwnerRequired
  SavedEffectOwnerRequired
  SavedSourceOwnerRequired
}

///|
fn eligible_effect_retirement_checkpoint(
  value : ClientCheckpointJournalRecord,
) -> @checkpoint.SealedCheckpoint? {
  if value.artifact.checkpoint.kind
    is (@checkpoint.EffectSet | @checkpoint.ReadAccess) &&
    value.artifact.checkpoint.prepare_attempt_id() is None &&
    value.state.status is (@publication.Failed | @publication.Cancelled) &&
    value.unknown_effects.is_empty() &&
    !value.settlement_only &&
    value.resume_intent.map(intent => intent.state)
    is (None | Some(@checkpoint.ResumeCompleted)) {
    Some(value.artifact)
  } else {
    None
  }
}

///|
/// Qualify the already selected Run for the finite installed read policy. The
/// selector supplies the original snapshot only after its scope, canonical
/// Reference, Submission and any funded task materials match this Run.
pub fn[E] inspect_client_local_saved_run_reference(
  reference : ClientSubmissionReferenceRecord,
  row : ClientJournalPhysicalRow,
  intent : ClientSubmittedIntent,
  selected_policy : (ClientLocalRunPolicyProfile, String, String),
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  fund_run : (ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  custody_lost : E,
  fund_nested~ : ((Int32, Int32, Int32) -> Result[Unit, E])? = None,
) -> Result[ClientSavedRunInspection[ClientLocalSavedRunOriginal, E], E] {
  let (original, run_policy_wire, run_observation_wire, companion) = match
    inspect_client_saved_run_with_wires(
      reference,
      row,
      custody_lost,
      Some(fund_run),
      None,
      false,
      None,
      admit_companion=true,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let run = original.run
  let captured_task = run.checkpoint is None &&
    run.effect_material_originals is None &&
    client_request_input_cid(run.request) !=
    source_free_caller_input_intent_cid()
  let fund_captured_task = if captured_task {
    guard run.task_materials_cid is Some(_) &&
      fund_nested is Some(fund) &&
      captured_task_input_matches_submission(run.request, intent) else {
      return Err(custody_lost)
    }
    Some(fund)
  } else {
    None
  }
  let (installed_profile, adoption_cid, read_selection_cid) = selected_policy
  let profile = if run.effect_material_originals is Some(_) &&
    run.publication_binding is Some(_) {
    guard installed_profile.for_effect() is Ok(effect_profile) else {
      return Err(custody_lost)
    }
    effect_profile
  } else {
    installed_profile
  }
  let policy = match
    admit_client_saved_run_original_policy(
      original.policy_evidence(),
      profile,
      adoption_cid,
      read_selection_cid,
    ) {
    Ok(value) => value
    Err(_) => return Err(custody_lost)
  }
  if run.checkpoint is Some(_) || run.effect_material_originals is Some(_) {
    guard fund_nested is Some(fund) else { return Err(custody_lost) }
    match
      fund_client_run_nested_originals(
        run.checkpoint,
        run.effect_material_originals,
        fund,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  let checkpoint = match run.checkpoint {
    None => None
    Some(wire) if companion => {
      guard fund_nested is Some(fund) else { return Err(custody_lost) }
      match
        decode_client_checkpoint_journal_companion_row(
          wire,
          run.definition,
          custody_lost,
          client_effect_checkpoint_entry_reader(
            row.key,
            read,
            fund,
            custody_lost,
          ),
        ) {
        Ok(value) => Some(value)
        Err(issue) => return Err(issue)
      }
    }
    Some(wire) =>
      match
        decode_client_checkpoint_journal_row(
          wire,
          run.definition,
          client_checkpoint_journal_limits(),
        ) {
        Ok(value) => Some(value)
        Err(_) => return Err(custody_lost)
      }
  }
  let materials = match run.effect_material_originals {
    None => None
    Some(wire) =>
      match
        read_client_effect_material_journal_packet(
          wire,
          read,
          custody_lost,
          fund_workspace=fund_nested.map(fund => {
            bytes => fund(bytes.to_int(), 1, 1)
          }),
        ) {
        Ok(packet) if packet.matches_run(
            row.key,
            @publication.publication_contract_identity(run.definition),
          ) => Some(packet)
        Ok(_) | Err(_) => return Err(custody_lost)
      }
  }
  if checkpoint is Some(value) &&
    (
      value.is_unapproved_cancellation() ||
      (
        (
          value.artifact.checkpoint.kind == @checkpoint.ModelInvocation ||
          (companion && value.artifact.checkpoint.kind == @checkpoint.EffectSet)
        ) &&
        value.state.status == @publication.Cancelled &&
        value.resume_intent.map(intent => intent.state) ==
        Some(@checkpoint.ResumeCompleted)
      )
    ) &&
    !run.cancellation_requested() {
    return Err(custody_lost)
  }
  let published_effect_preview = if companion &&
    checkpoint is Some(value) &&
    value.state.status == @publication.Succeeded {
    Some(value.artifact.checkpoint.required_artifact_cid)
  } else {
    None
  }
  let published_model = checkpoint is Some(value) &&
    value.artifact.checkpoint.kind == @checkpoint.ModelInvocation &&
    value.state.status == @publication.Succeeded &&
    value.resume_intent.map(intent => intent.state) ==
    Some(@checkpoint.ResumeCompleted)
  let published_captured_model = published_model &&
    client_request_input_cid(run.request) !=
    source_free_caller_input_intent_cid()
  if published_captured_model &&
    !captured_task_input_matches_submission(run.request, intent) {
    return Err(custody_lost)
  }
  // The Model or Effect terminal record and publication share one Write.
  // The saved reader opens and verifies the selected publication as usual.
  let owner_required : ClientLocalSavedRunSupport? = if published_effect_preview
    is Some(_) ||
    published_model {
    None
  } else if checkpoint is Some(_) {
    Some(SavedCheckpointOwnerRequired)
  } else if materials is Some(_) {
    Some(SavedEffectOwnerRequired)
  } else if captured_task {
    Some(SavedSourceOwnerRequired)
  } else {
    None
  }
  let cancellable_checkpoint = checkpoint.bind(value => {
    if value.is_pending_target_resume() ||
      (
        value.artifact.checkpoint.kind == @checkpoint.ReadAccess &&
        value.effect_authorization is Some(_) &&
        value.state.status == @publication.Resuming &&
        value.resume_intent.map(intent => intent.state) ==
        Some(@checkpoint.ResumeClaimed)
      ) ||
      (
        value.artifact.checkpoint.kind == @checkpoint.ReadAccess &&
        value.state.status == @publication.Cancelled &&
        value.resume_intent.map(intent => intent.state) ==
        Some(@checkpoint.ResumeCompleted) &&
        run.cancellation_requested()
      ) {
      return Some(value)
    }
    let cancellable_kind = match value.artifact.checkpoint.kind {
      @checkpoint.EffectSet => companion
      @checkpoint.ModelInvocation => !companion
      _ => false
    }
    let unknown_effect = companion &&
      value.artifact.checkpoint.kind == @checkpoint.EffectSet &&
      value.state.status == @publication.NeedsReconciliation &&
      !value.unknown_effects.is_empty()
    if cancellable_kind &&
      value.effect_authorization is Some(_) &&
      (
        (
          value.state.status == @publication.Resuming &&
          value.resume_intent is Some(_)
        ) ||
        (
          (
            value.state.status == @publication.Cancelled ||
            value.state.status == @publication.NeedsReconciliation ||
            (companion && value.state.status == @publication.Failed)
          ) &&
          value.resume_intent.map(intent => intent.state) ==
          Some(@checkpoint.ResumeCompleted) &&
          (run.cancellation_requested() || unknown_effect)
        )
      ) {
      Some(value)
    } else if (
        cancellable_kind ||
        (!companion && value.artifact.checkpoint.kind == @checkpoint.ReadAccess)
      ) &&
      value.effect_authorization is Some(_) &&
      value.resume_intent is None &&
      value.unknown_effects.is_empty() &&
      value.effect_ledger.all(entry => entry.state is @effect.Prepared) &&
      (
        value.state.status == @publication.WaitingCheckpoint ||
        (
          value.state.status == @publication.Cancelled &&
          value.resolution_cid is None &&
          run.cancellation_requested()
        )
      ) {
      Some(value)
    } else {
      None
    }
  })
  let checkpoint_status_original = checkpoint.bind(value => {
    match value.state.status {
      WaitingCheckpoint | Resuming | Cancelled | Failed | NeedsReconciliation =>
        Some(value.state)
      _ => None
    }
  })
  let effect_retirement_checkpoint = checkpoint.bind(
    eligible_effect_retirement_checkpoint,
  )
  let inspection = client_saved_source_free_run_inspection(original)
  let complete = (snapshot : ClientSavedSubmissionSnapshot) => {
    if fund_captured_task is Some(fund) {
      guard snapshot.task_materials is Some(task) else {
        return Err(custody_lost)
      }
      let funding_issue : Ref[E?] = Ref(None)
      if !saved_captured_task_matches_run(
          task,
          run.definition,
          original.evidence.observation,
          (_, bytes, nodes, depth) => {
            match fund(bytes, nodes, depth) {
              Ok(_) => true
              Err(issue) => {
                funding_issue.val = Some(issue)
                false
              }
            }
          },
        ) {
        return Err(funding_issue.val.unwrap_or(custody_lost))
      }
    }
    if materials is Some(packet) && !packet.matches_submission(snapshot.record) {
      return Err(custody_lost)
    }
    match
      confirm_client_saved_submission_cancellation(snapshot, read, custody_lost) {
      Ok(true) =>
        Ok({
          snapshot: {
            ..snapshot,
            physical_start_unclaimed: !run.physical_start_claimed,
            effect_start_without_checkpoint: saved_effect_start_without_checkpoint(
              owner_required, run,
            ),
            physically_unstarted: !run.physical_start_claimed &&
            (
              owner_required is Some(SavedSourceOwnerRequired) ||
              (
                checkpoint is None &&
                materials is None &&
                client_request_input_cid(run.request) ==
                source_free_caller_input_intent_cid()
              )
            ),
          },
          policy,
          original,
          run_policy_wire,
          run_observation_wire,
          checkpoint_status_original,
          checkpoint_companion: companion,
          completed_effect_checkpoint: companion &&
          checkpoint is Some(value) &&
          value.artifact.checkpoint.kind == @checkpoint.EffectSet &&
          value.resume_intent.map(intent => intent.state) ==
          Some(@checkpoint.ResumeCompleted),
          checkpoint_outcome: checkpoint.map(value => {
            (
              value.state.status,
              value.resume_intent.map(intent => intent.state),
              value.artifact.checkpoint.kind,
            )
          }),
          cancellable_checkpoint,
          effect_reconciliation_checkpoint: checkpoint.bind(value => {
            if companion &&
              value.artifact.checkpoint.kind == @checkpoint.EffectSet &&
              value.state.status == @publication.NeedsReconciliation &&
              value.effect_ledger.any(entry => {
                entry.state is (@effect.Dispatching | @effect.Unknown)
              }) {
              Some(value.artifact)
            } else {
              None
            }
          }),
          effect_retirement_checkpoint,
          published_effect_preview,
          published_captured_model,
          owner_required,
        })
      Ok(false) => Err(custody_lost)
      Err(issue) => Err(issue)
    }
  }
  Ok({
    inspection: {
      ..inspection,
      checkpoint: checkpoint.map(value => value.effect_ledger),
      task_materials_cid: run.task_materials_cid,
    },
    complete,
  })
}

///|
pub fn ClientLocalSavedRunOriginal::support(
  self : ClientLocalSavedRunOriginal,
) -> ClientLocalSavedRunSupport? {
  if self.owner_required is Some(_) {
    return self.owner_required
  }
  if self.snapshot.state_original is Some(state) && state.requires_model_proof() {
    Some(SavedModelOwnerRequired)
  } else {
    None
  }
}

///|
/// An authenticated captured Task can project its saved state and publication.
/// Resuming its execution still requires the original Source owner.
pub fn ClientLocalSavedRunOriginal::check_projection(
  self : Self,
) -> Result[Unit, ClientLocalSavedRunSupport] {
  match self.support() {
    None => Ok(())
    Some(SavedSourceOwnerRequired) =>
      match self.snapshot.state_original {
        Some(state) if state.requires_model_proof() =>
          Err(SavedModelOwnerRequired)
        _ => Ok(())
      }
    Some(required) => Err(required)
  }
}

///|
pub fn ClientLocalSavedRunOriginal::originals(
  self : ClientLocalSavedRunOriginal,
) -> (
  ClientSavedSubmissionSnapshot,
  ClientLocalRunPolicyOriginal,
  ClientRunObservationOriginals,
) {
  (self.snapshot, self.policy, self.original.evidence.observation)
}

///|
pub struct ClientOriginalModelRetirementPreimage {
  run : ClientJournalPhysicalRow
  submission : ClientJournalPhysicalRow
  policy : ClientLocalRunPolicyOriginal
}

///|
/// Compare the trusted clock observation with the admitted payload deadline.
pub fn ClientOriginalModelRetirementPreimage::deletion_due(
  self : Self,
  observed_at : String,
) -> Bool {
  let retention = client_local_run_policy_original_retention(self.policy)
  guard @publication.result_retention_delete_by(retention) is Some(delete_by) &&
    @values.timestamp_epoch_milliseconds(delete_by) is Some(deadline) &&
    @values.timestamp_epoch_milliseconds(observed_at) is Some(now) else {
    return false
  }
  now >= deadline
}

///|
/// Borrow the finite retention policy and both original rows for a terminal
/// Run. The Write must still establish that neither row changed since this
/// observation. The caller separately checks the approved deletion deadline.
pub fn ClientLocalSavedRunOriginal::model_original_retirement_preimage(
  self : Self,
  source_capture~ : Bool = false,
) -> ClientOriginalModelRetirementPreimage? {
  let outcome = match self.checkpoint_outcome {
    Some(
      (status, None | Some(@checkpoint.ResumeCompleted) as intent_state, kind),
    ) => {
      // A still-pending Checkpoint takes priority over an earlier RunState
      // that belonged to a previous phase of the same Run.
      if self.snapshot.state_original is Some(state) &&
        state.original.status != status &&
        // Closing a waiting Model or Effect updates the Checkpoint and leaves the
        // earlier execution observation in the submission. Its exact
        // cancelled original authorizes retirement of the Source capture.
        !(source_capture &&
        (status, intent_state, kind)
        is (Cancelled, None, @checkpoint.ModelInvocation | @checkpoint.EffectSet
        ) &&
        state.original.status is Running) {
        return None
      }
      status
    }
    Some((_, Some(@checkpoint.ResumePending | @checkpoint.ResumeClaimed), _)) =>
      return None
    None => {
      guard self.snapshot.state_original is Some(state) &&
        state.resolve() is Ok(original) else {
        return None
      }
      original.status
    }
  }
  guard @checkpoint.run_outcome_terminal(outcome) &&
    client_saved_submission_run_row(self.snapshot) is Some(run) else {
    return None
  }
  Some({
    run,
    submission: client_saved_submission_row(self.snapshot),
    policy: self.policy,
  })
}

///|
/// Exact binding decoded from this same authenticated Run row. The selected
/// publication namespace, authority and live physical Store remain separate.
pub fn ClientLocalSavedRunOriginal::publication_binding(
  self : ClientLocalSavedRunOriginal,
) -> String? {
  self.original.run.publication_binding
}

///|
/// A completed Model or Effect Checkpoint and its Result are published in one
/// Write. The submission observation can still be from execution. Source
/// capture retirement must confirm the published head before using these rows.
pub fn ClientLocalSavedRunOriginal::published_source_capture_retirement_preimage(
  self : Self,
) -> ClientOriginalModelRetirementPreimage? {
  guard (
      self.published_captured_model || self.published_effect_preview is Some(_)
    ) &&
    self.snapshot.state_original is Some(state) &&
    state.original.status is (@publication.Running | @publication.Resuming) &&
    client_saved_submission_run_row(self.snapshot) is Some(run) else {
    return None
  }
  Some({
    run,
    submission: client_saved_submission_row(self.snapshot),
    policy: self.policy,
  })
}

///|
pub fn ClientLocalSavedRunOriginal::published_effect_preview(
  self : Self,
) -> String? {
  self.published_effect_preview
}

///|
/// The retained Policy packet from the Run already decoded on this Saved Read.
pub fn ClientLocalSavedRunOriginal::publication_policy_original(
  self : ClientLocalSavedRunOriginal,
) -> String? {
  self.original.run.publication_policy_originals
}

///|
/// The bounded original reader acquired this row and decoded it together.
pub fn ClientLocalSavedRunOriginal::run(
  self : ClientLocalSavedRunOriginal,
) -> (ClientJournalPhysicalRow, ClientRunJournalEncoding) {
  (self.snapshot.run.unwrap(), self.original.run)
}

///|
/// Same bounded and authenticated row, kept as a guard for an append.
pub fn ClientLocalSavedRunOriginal::execution_decision_parent(
  self : Self,
) -> ClientRetainedRunJournalRow? {
  let (row, original) = self.run()
  if original.cancellation_requested() || !original.physical_start_claimed {
    return None
  }
  Some({
    row,
    original: {
      request: original.request,
      definition: original.definition,
      checkpoint: None,
      cancellation_head: original.cancellation_head,
      task_materials_cid: original.task_materials_cid,
    },
  })
}

///|
/// The scoped Saved Read has already checked the checkpoint and each linked
/// ledger entry against the original Run, including its predecessor.
pub fn ClientLocalSavedRunOriginal::effect_ledger_entries(
  self : Self,
) -> ArrayView[@effect.EffectLedgerEntry] {
  match self.snapshot.inspection {
    Some({ checkpoint: Some(entries), .. }) => entries[:]
    _ => []
  }
}

///|
pub fn ClientLocalSavedRunOriginal::effect_reconciliation_checkpoint(
  self : Self,
) -> @checkpoint.SealedCheckpoint? {
  self.effect_reconciliation_checkpoint
}

///|
/// Measure an admitted Effect entry without encoding a second copy.
pub fn client_effect_observation_wire_bytes(
  wire : String,
  limit : Int32,
) -> Int32? {
  @scalar.utf8_length_within(wire, limit)
}

///|
/// Retain the same publication authority operand used by request cancellation.
pub fn ClientLocalSavedRunOriginal::cancellation_run(
  self : ClientLocalSavedRunOriginal,
) -> ClientRequestCancellationRun {
  { record: self.original.run, }
}

///|
/// A stopped Run, cancelled Run, or Checkpoint-owned Run has its own owner.
pub fn ClientLocalSavedRunOriginal::can_recover_direct_model(
  self : Self,
) -> Result[Bool, ClientSavedRunStateUpdateIssue] {
  let (_, run) = self.run()
  if run.cancellation_requested() {
    return Ok(false)
  }
  self.can_observe_recovered_local_stop()
}

///|
/// The original physical claim may be observed after reopening under the
/// same Store's successor lease. Each caller proves its own stop outcome.
fn ClientLocalSavedRunOriginal::can_observe_recovered_local_stop(
  self : Self,
) -> Result[Bool, ClientSavedRunStateUpdateIssue] {
  let (_, run) = self.run()
  if !run.dispatch_reserved ||
    !run.physical_start_claimed ||
    (
      self.snapshot.state_original is Some(state) &&
      state.original.is_unpublished_terminal()
    ) ||
    run.checkpoint is Some(_) {
    return Ok(false)
  }
  client_run_state_storage_retained_control(self.snapshot).map(state => {
    state is None || state is Some((_, false))
  })
}

///|
/// The admitted Checkpoint supplies status independently of access to its
/// private evidence or permission to continue the Run.
pub fn ClientLocalSavedRunOriginal::checkpoint_status(
  self : Self,
  project_control~ : Bool = false,
) -> Result[String?, ClientCheckpointJournalIssue] {
  match self.checkpoint_status_original {
    Some(state) => {
      let (row, run) = self.run()
      if !project_control {
        return checkpoint_journal_status_wire(state, row.revision).map(wire => {
          Some(wire)
        })
      }
      let invalid = ClientCheckpointJournalIssue::InvalidMaterial
      guard row.revision <= 2147483647L else { return Err(invalid) }
      let stopped_revision = if self.completed_effect_checkpoint ||
        (
          state.status == @publication.WaitingCheckpoint &&
          run.effect_material_originals is Some(_)
        ) {
        match client_run_state_storage_retained_control(self.snapshot) {
          Ok(Some((revision, true))) if revision == row.revision =>
            Some(revision)
          // This Saved Read already verified the accepted cancellation head.
          // It advances control once without reopening the stopped Effect.
          Ok(Some((revision, true))) if self.cancellable_unknown_effect() &&
            revision + 1L == row.revision &&
            run.cancellation_head is Some(head) &&
            head.observed_revision == row.revision => Some(revision)
          Ok(_) => None
          Err(_) => return Err(invalid)
        }
      } else {
        None
      }
      let control : @publication.RunControlFacts = {
        revision: row.revision.to_int(),
        cancellation_requested: run.cancellation_requested(),
        physically_unstarted: false,
        pre_dispatch_failure_confirmed: false,
        physical_close_confirmed: stopped_revision is Some(_) ||
        (state.status == @publication.Cancelled && run.cancellation_requested()),
      }
      @publication.prepare_run_state_observation(
        state.wire,
        state.run_id,
        row.revision,
        65536,
        8192,
        64,
        control=Some(control),
      )
      .map_err(_ => invalid)
      .bind(observed => {
        if stopped_revision is Some(revision) {
          // The checkpoint owns the waiting view. Its producer's separate
          // Running observation records only the confirmed physical cleanup.
          let original_key = if state.status == @publication.WaitingCheckpoint {
            guard self.snapshot.state_original is Some(retained) &&
              retained.resolve() is Ok(producer) &&
              producer.status == @publication.Running &&
              @publication.prepare_run_state_observation(
                producer.state_wire(),
                state.run_id,
                revision,
                65536,
                8192,
                64,
              )
              is Ok(original) else {
              return Err(invalid)
            }
            original.key()
          } else if revision == row.revision {
            observed.key()
          } else {
            guard @publication.prepare_run_state_observation(
                state.wire,
                state.run_id,
                revision,
                65536,
                8192,
                64,
                control=Some({
                  ..control,
                  revision: revision.to_int(),
                  cancellation_requested: false,
                }),
              )
              is Ok(original) else {
              return Err(invalid)
            }
            original.key()
          }
          guard self.snapshot.record.run_state_observation
            is Some((_, Some(key))) &&
            original_key == key else {
            return Err(invalid)
          }
        }
        observed
        .wire(row.revision)
        .map(wire => Some(wire))
        .map_err(_ => invalid)
      })
    }
    None => Ok(None)
  }
}

///|
fn ClientLocalSavedRunOriginal::cancellable_unknown_effect(self : Self) -> Bool {
  self.completed_effect_checkpoint &&
  self.cancellable_checkpoint is Some(checkpoint) &&
  checkpoint.state.status == @publication.NeedsReconciliation &&
  !checkpoint.unknown_effects.is_empty()
}

///|
/// The presence of a Checkpoint state does not imply that the Run has ended.
pub fn ClientLocalSavedRunOriginal::checkpoint_is_terminal(self : Self) -> Bool {
  self.checkpoint_status_original is Some({ status: Cancelled | Failed, .. }) ||
  (
    self.checkpoint_status_original is Some({ status: NeedsReconciliation, .. }) &&
    !self.cancellable_unknown_effect()
  )
}

///|
/// The saved Run's transfer and terminal facts. A physical stop and absence
/// of a committed publication are still required before any reclamation.
pub(all) enum ClientEffectInputRetirementState {
  UntransferredEffectInput
  TerminalEffectInput(@checkpoint.SealedCheckpoint)
}

///|
pub fn ClientLocalSavedRunOriginal::effect_input_retirement_state(
  self : Self,
) -> ClientEffectInputRetirementState? {
  let (_, run) = self.run()
  match self.effect_retirement_checkpoint {
    Some(checkpoint) => Some(TerminalEffectInput(checkpoint))
    None if run.checkpoint is None && run.effect_material_originals is Some(_) =>
      Some(UntransferredEffectInput)
    None => None
  }
}

///|
/// The same authenticated ledger states used by the unsent refusal Write.
pub fn ClientLocalSavedRunOriginal::effect_input_retirement_is_unsent(
  self : Self,
) -> Bool {
  self.effect_retirement_checkpoint is Some(_) &&
  self.checkpoint_companion &&
  self.snapshot.inspection is Some({ checkpoint: Some(entries), .. }) &&
  entries.all(entry => entry.state is @effect.Prepared)
}

///|
pub fn ClientLocalSavedRunOriginal::supports_cancellation(self : Self) -> Bool {
  self.check_projection() is Ok(_) || self.cancellable_checkpoint is Some(_)
}

///|
/// A physical claim lets an authorized reader observe an interrupted Effect
/// before its first Checkpoint. Attachment does not grant execution authority.
pub fn ClientLocalSavedRunOriginal::can_attach(self : Self) -> Bool {
  self.check_projection() is Ok(_) ||
  self.checkpoint_status_original is Some(_) ||
  (
    self.claimed_effect_without_checkpoint() &&
    !(self.snapshot.state_original is Some(state) &&
    state.requires_model_proof())
  ) ||
  self.observes_saved_effect_state()
}

///|
/// A retained observation permits status reads of the same Run without
/// restoring execution authority or overriding a Model proof requirement.
fn ClientLocalSavedRunOriginal::observes_saved_effect_state(
  self : Self,
) -> Bool {
  self.support() is Some(SavedEffectOwnerRequired) &&
  self.snapshot.state_original is Some(state) &&
  !state.requires_model_proof()
}

///|
/// Only the authenticated Run can select a committed publication for this
/// physical start. Neither the Run nor a retained publication grants dispatch.
pub fn ClientLocalSavedRunOriginal::claimed_effect_without_checkpoint(
  self : Self,
) -> Bool {
  let (_, run) = self.run()
  saved_effect_start_without_checkpoint(self.owner_required, run)
}

///|
fn saved_effect_start_without_checkpoint(
  owner_required : ClientLocalSavedRunSupport?,
  run : ClientRunJournalEncoding,
) -> Bool {
  owner_required is Some(SavedEffectOwnerRequired) &&
  run.physical_start_claimed &&
  run.checkpoint is None
}

///|
/// The physical Result read still checks the publication and deletion fence.
pub fn ClientLocalSavedRunOriginal::can_read_committed_result(
  self : Self,
) -> Bool {
  self.check_projection() is Ok(_) || self.claimed_effect_without_checkpoint()
}

///|
/// Restore the exact observed state while the original Read is active.
/// Current operation authorization and any physical Model proof stay with
/// the caller. The Run control revision and Submission observation stay distinct.
pub fn[E] ClientLocalSavedRunOriginal::restore_state(
  self : ClientLocalSavedRunOriginal,
  model~ : (
    (String, String) -> Result[@publication.BoundModelHttpFailure, E],
    (String, String) -> Result[Unit, E],
  )? = None,
) -> Result[ClientSavedRunState?, ClientSavedRunStateRestoreIssue[E]] {
  let record = self.snapshot.record
  restore_client_saved_run_state(
    self.original.run.definition,
    self.original.revision,
    None,
    record.run_state_original,
    record.run_state_observation,
    self.snapshot.state_original,
    model~,
  )
}
