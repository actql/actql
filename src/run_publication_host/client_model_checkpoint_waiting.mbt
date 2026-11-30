///|
pub(all) enum ClientModelWaitingCheckpointIssue {
  NotCurrent
  ForeignOriginal
  InvalidArtifact(@checkpoint.CheckpointIssue)
  Binding(@checkpoint.ResolutionIssue)
  Waiting(ClientWaitingCheckpointRecordIssue)
  Encoding(ClientJournalEncodingIssue)
}

///|
/// The Run CAS and immutable Checkpoint locator are one Journal write.
/// The exact successor can be observed after the physical scope returns.
struct ClientModelWaitingCheckpointWrite {
  before : ClientJournalPhysicalRow
  run : ClientJournalPhysicalRow
  locator : ClientJournalPhysicalRow
  checkpoint : ClientCheckpointJournalRecord
}

///|
/// Select the waiting transition for the original checked Model Run. The
/// caller owns the retained review and continuation, original Run row and
/// live authority. The Checkpoint is first persisted with its Run successor.
pub fn prepare_client_model_waiting_checkpoint_write(
  request : ClientRequestIdentity,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  before : ClientJournalPhysicalRow,
  artifact : @checkpoint.SealedCheckpoint,
  scope : @publication.BoundModelInvocationScope,
  review : @publication.RunEvidenceValue,
  binding : @checkpoint.ResumeBinding,
  updated_at : String,
  current : () -> Bool,
  before_decode : (ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  before_checkpoint : () -> Bool,
  before_encode : (Int, Int, Int) -> Result[Unit, ClientJournalEncodingIssue],
) -> Result[
  ClientModelWaitingCheckpointWrite,
  ClientModelWaitingCheckpointIssue,
] {
  if !current() {
    return Err(NotCurrent)
  }
  guard before.key == client_request_scope_cid(request) &&
    before.revision >= 0L &&
    before.revision < 9223372036854775807L &&
    !before.body.is_empty() &&
    before.body.length() <= CLIENT_RUN_JOURNAL_BODY_BYTES &&
    client_compiled_run_has_original_definition(compiled, definition) &&
    client_compiled_run_has_infers(compiled) else {
    return Err(ForeignOriginal)
  }
  guard decode_client_run_journal_row_with_retained_identity(
      before.body,
      request,
      definition,
      require_retained_identity=true,
      before_construction=Some(before_decode),
    )
    is Ok((run, Some(policy), Some(observation))) &&
    run.dispatch_reserved &&
    run.physical_start_claimed &&
    !run.cancellation_requested() &&
    run.checkpoint is None &&
    run.effect_material_originals is None else {
    return Err(ForeignOriginal)
  }
  match @checkpoint.bind_model_checkpoint(artifact, scope, review) {
    Err(issue) => return Err(Binding(issue))
    Ok(_) => ()
  }
  if !before_checkpoint() {
    return Err(Encoding(CapacityExceeded))
  }
  let (checkpoint, checkpoint_wire) = match
    stage_client_waiting_checkpoint_record(
      definition,
      artifact,
      client_compiled_run_result_names(compiled),
      [],
      binding,
      updated_at,
      client_checkpoint_journal_limits(),
    ) {
    Ok(value) => value
    Err(issue) => return Err(Waiting(issue))
  }
  let body = match
    client_run_journal_row_body(
      { ..run, checkpoint: Some(checkpoint_wire), },
      local_run_policy_originals=Some(policy),
      run_observation_originals=Some(observation),
      measure_construction=true,
      before_construction=Some(before_encode),
    ) {
    Ok(value) if value.length() <= CLIENT_RUN_JOURNAL_BODY_BYTES => value
    Ok(_) => return Err(Encoding(CapacityExceeded))
    Err(issue) => return Err(Encoding(issue))
  }
  guard client_checkpoint_locator_body(request, artifact) is Ok(locator_body) else {
    return Err(ForeignOriginal)
  }
  if !current() {
    return Err(NotCurrent)
  }
  let scope_cid = client_request_authority_scope_cid(request)
  Ok({
    before,
    run: { key: before.key, revision: before.revision + 1L, body, },
    locator: {
      key: client_checkpoint_locator_key(
        scope_cid,
        artifact.checkpoint.checkpoint_id,
      ),
      revision: 0L,
      body: locator_body,
    },
    checkpoint,
  })
}

///|
pub fn client_model_waiting_checkpoint_storage(
  write : ClientModelWaitingCheckpointWrite,
) -> (ClientJournalPhysicalExactRow, Array[ClientJournalPhysicalMutation]) {
  let run : ClientJournalPhysicalKey = {
    namespace_name: "client_runs",
    key: write.run.key,
  }
  (
    { namespace_name: run.namespace_name, row: write.before, },
    [
      {
        target: run,
        expected_revision: Some(write.before.revision),
        body: write.run.body,
      },
      {
        target: {
          namespace_name: "client_checkpoint_id_index",
          key: write.locator.key,
        },
        expected_revision: None,
        body: write.locator.body,
      },
    ],
  )
}

///|
/// The same exact two successors are required in a fresh admitted Read after
/// an uncertain COMMIT. Success exposes only the retained Checkpoint facts.
pub fn[E] confirm_client_model_waiting_checkpoint_write(
  write : ClientModelWaitingCheckpointWrite,
  read : (String, String, Int64) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
) -> Result[ClientCheckpointJournalRecord, E] {
  for
    (namespace_name, expected) in [
      ("client_runs", write.run),
      ("client_checkpoint_id_index", write.locator),
    ] {
    match
      read(namespace_name, expected.key, expected.body.length().to_int64()) {
      Err(error) => return Err(error)
      Ok(Some(row)) if row.key == expected.key &&
        row.revision == expected.revision &&
        row.body == expected.body => ()
      Ok(_) => return Err(custody_lost)
    }
  }
  Ok(write.checkpoint)
}

///|
/// Seal the original Host checkpoint body inside the waiting transaction.
/// The same limits govern the retained checkpoint read and state projection.
pub fn prepare_client_model_waiting_checkpoint_body(
  request : ClientRequestIdentity,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  before : ClientJournalPhysicalRow,
  artifact_body : String,
  scope : @publication.BoundModelInvocationScope,
  review : @publication.RunEvidenceValue,
  authorization_context_cid : String,
  environment_binding_cid : String,
  updated_at : String,
  current : () -> Bool,
  before_artifact : (Int, Int, Int) -> Bool,
  before_decode : (ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  before_checkpoint : () -> Bool,
  before_encode : (Int, Int, Int) -> Result[Unit, ClientJournalEncodingIssue],
) -> Result[
  ClientModelWaitingCheckpointWrite,
  ClientModelWaitingCheckpointIssue,
] {
  if !current() {
    return Err(NotCurrent)
  }
  let limits = client_checkpoint_journal_limits()
  guard @scalar.admit_utf8_length(artifact_body, limits.max_wire_bytes)
    is Ok(bytes) &&
    before_artifact(bytes, limits.max_nodes, limits.max_depth) else {
    return Err(Encoding(CapacityExceeded))
  }
  if !current() {
    return Err(NotCurrent)
  }
  let artifact = match @checkpoint.seal_checkpoint_body(artifact_body, limits) {
    Ok(value) => value
    Err(issue) => return Err(InvalidArtifact(issue))
  }
  prepare_client_model_waiting_checkpoint_write(
    request,
    compiled,
    definition,
    before,
    artifact,
    scope,
    review,
    { authorization_context_cid, environment_binding_cid, },
    updated_at,
    current,
    before_decode,
    before_checkpoint,
    before_encode,
  )
}

///|
/// The gate may expose these fields after receiving the exact stored rows.
pub fn client_model_waiting_checkpoint_projection(
  record : ClientCheckpointJournalRecord,
) -> (String, String, String, String) {
  (
    record.artifact.checkpoint_cid,
    record.artifact.checkpoint.checkpoint_id,
    record.state.run_id,
    record.state.wire,
  )
}
