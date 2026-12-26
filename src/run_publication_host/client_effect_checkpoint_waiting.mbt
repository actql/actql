///|
pub(all) enum ClientEffectCheckpointWaitingIssue {
  Checkpoint(@checkpoint.CheckpointIssue)
  RunState(@checkpoint.RunStateWireIssue)
}

///|
/// Project the original admitted Checkpoint after its caller supplies the
/// actual stored wire. Physical custody/revision and current authority remain
/// with that operation; this function issues neither a Store ACK nor permission.
pub fn client_effect_review_checkpoint_waiting_state(
  original : @checkpoint.SealedCheckpoint,
  stored_wire : String,
  updated_at : String,
  declared_results : Array[String],
  limits : @checkpoint.WireLimits,
) -> Result[String, ClientEffectCheckpointWaitingIssue] {
  let persisted = match
    @checkpoint.confirm_checkpoint_persisted(original, stored_wire) {
    Ok(value) => value
    Err(issue) => return Err(Checkpoint(issue))
  }
  @checkpoint.issue_waiting_run_state(
    persisted, updated_at, declared_results, limits,
  ).map_err(issue => RunState(issue))
}

///|
pub(all) enum ClientWaitingCheckpointRecordIssue {
  Expired
  State(@checkpoint.RunStateWireIssue)
  InvalidMaterial
}

///|
/// Construct and read-admit the existing waiting row for the confirmed
/// Checkpoint. The caller still owns the physical Run, current authority and
/// atomic Journal transaction.
pub fn prepare_client_waiting_checkpoint_record(
  definition : @publication.PublicationContract,
  persisted : @checkpoint.PersistedCheckpoint,
  declared_results : Array[String],
  unknown_effects : Array[String],
  binding : @checkpoint.ResumeBinding,
  updated_at : String,
  ledger_limits : @checkpoint.WireLimits,
  target~ : ClientEffectReadWaiting? = None,
) -> Result[
  (ClientCheckpointJournalRecord, String),
  ClientWaitingCheckpointRecordIssue,
] {
  if target is Some(waiting) &&
    (
      waiting.artifact != persisted.artifact ||
      !unknown_effects.is_empty() ||
      binding != waiting.review.resume_binding() ||
      !client_effect_run_checkpoint(persisted.artifact)
    ) {
    return Err(InvalidMaterial)
  }
  stage_client_waiting_checkpoint_record(
    definition,
    persisted.artifact,
    declared_results,
    unknown_effects,
    binding,
    updated_at,
    ledger_limits,
    effect_authorization=target.map(waiting => waiting.gate),
  )
}

///|
/// The same body is used when the original Checkpoint is first stored in
/// the Run CAS. The plan must keep the candidate private until readback.
fn stage_client_waiting_checkpoint_record(
  definition : @publication.PublicationContract,
  artifact : @checkpoint.SealedCheckpoint,
  declared_results : Array[String],
  unknown_effects : Array[String],
  binding : @checkpoint.ResumeBinding,
  updated_at : String,
  ledger_limits : @checkpoint.WireLimits,
  effect_authorization~ : ClientEffectCheckpointAuthorization? = None,
  effect_ledger~ : Array[@effect.EffectLedgerEntry] = [],
) -> Result[
  (ClientCheckpointJournalRecord, String),
  ClientWaitingCheckpointRecordIssue,
] {
  if updated_at < artifact.checkpoint.created_at ||
    @checkpoint.checkpoint_expired_at(artifact, updated_at) != Ok(false) {
    return Err(Expired)
  }
  let limits = match artifact.checkpoint.kind {
    @checkpoint.ModelInvocation =>
      @checkpoint.installed_checkpoint_wire_limits()
    _ => client_checkpoint_journal_limits()
  }
  let wire = match
    @checkpoint.prepare_waiting_run_state_body(
      artifact, updated_at, declared_results, limits,
    ) {
    Ok(value) => value
    Err(issue) => return Err(State(issue))
  }
  guard @checkpoint.admit_run_state_wire(wire, limits) is Ok(state) else {
    return Err(InvalidMaterial)
  }
  let record : ClientCheckpointJournalRecord = {
    artifact,
    declared_results,
    unknown_effects: unknown_effects.copy(),
    updated_at,
    state,
    binding,
    effect_authorization,
    resolution_cid: None,
    verified_wire: None,
    resume_intent_id: None,
    resume_intent: None,
    source_read_entered_generation: None,
    settlement_only: false,
    effect_ledger,
  }
  let companion = !effect_ledger.is_empty()
  let body = if companion {
    client_checkpoint_journal_companion_row_body(record)
  } else {
    client_checkpoint_journal_row_body(record)
  }
  body
  .bind(body => {
    let decoded = if companion {
      let mut index = 0
      decode_client_checkpoint_journal_companion_row(
        body,
        definition,
        ClientCheckpointJournalIssue::InvalidMaterial,
        (checkpoint, previous) => {
          guard checkpoint == artifact.checkpoint_cid &&
            effect_ledger.get(index) is Some(entry) &&
            client_effect_ledger_slot(checkpoint, effect_ledger, index) ==
            previous else {
            return Err(ClientCheckpointJournalIssue::InvalidMaterial)
          }
          index += 1
          Ok(entry)
        },
      )
    } else {
      decode_client_checkpoint_journal_row(body, definition, ledger_limits)
    }
    decoded.map(_ => (record, body))
  })
  .map_err(_ => InvalidMaterial)
}
