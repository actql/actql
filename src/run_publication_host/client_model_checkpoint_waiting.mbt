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
/// The Run CAS and both Checkpoint indexes are one Journal write.
/// The exact successor can be observed after the physical scope returns.
struct ClientModelWaitingCheckpointWrite {
  before : ClientJournalPhysicalRow
  run : ClientJournalPhysicalRow
  locator : ClientJournalPhysicalRow
  pending : ClientJournalPhysicalMutation
  checkpoint : ClientCheckpointJournalRecord
  publication_binding : String?
}

///|
/// Keep the Run's original execution context in the Journal binding. The
/// installation half also covers the Accounts used by the approval gate.
pub fn client_model_checkpoint_resume_binding(
  compiled : ClientCompiledRun,
  installed : @checkpoint.ResumeBinding,
) -> @checkpoint.ResumeBinding {
  model_checkpoint_resume_binding(
    @publication.run_publication_execution_context(compiled.admission),
    installed,
  )
}

///|
fn model_checkpoint_resume_binding(
  execution_context : String,
  installed : @checkpoint.ResumeBinding,
) -> @checkpoint.ResumeBinding {
  {
    authorization_context_cid: execution_context,
    environment_binding_cid: "sha256:" +
    @sha.hex(
      @utf8.encode(
        installed.authorization_context_cid +
        "\n" +
        installed.environment_binding_cid,
      ),
    ),
  }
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
  fund_observation : (Int32, Int32, Int32) -> Bool,
  before_checkpoint : () -> Bool,
  before_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
  authorization~ : ClientEffectCheckpointAuthorization? = None,
  require_recovery_materials~ : Bool = false,
) -> Result[
  ClientModelWaitingCheckpointWrite,
  ClientModelWaitingCheckpointIssue,
] {
  if !current() {
    return Err(NotCurrent)
  }
  let (_, scope_definition_cid, _) = @publication.model_invocation_scope_run(
    scope,
  )
  let scope_prepared_cid = @publication.model_invocation_scope_prepared_cid(
    scope,
  )
  guard scope_definition_cid ==
    @publication.publication_contract_identity(definition) &&
    scope_prepared_cid ==
    @publication.run_evidence_value_identity(compiled.prepared) else {
    return Err(ForeignOriginal)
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
    (compiled.compilation is Effects(_)) ==
    (run.effect_material_originals is Some(_)) else {
    return Err(ForeignOriginal)
  }
  // Native returns this Checkpoint only once the original Run can supply
  // its compiler input to a new process. Effect-backed Models retain the
  // same compiler input in their already accepted Effect materials.
  if require_recovery_materials &&
    (
      run.publication_policy_originals is None ||
      (run.task_materials_cid is None && run.effect_material_originals is None)
    ) {
    return Err(ForeignOriginal)
  }
  // The same compiled identity must also be present in the exact physical Run
  // predecessor. Keep the initial wire through this transition.
  guard @scalar.admit_utf8_length(observation, CLIENT_RUN_JOURNAL_BODY_BYTES)
    is Ok(bytes) &&
    bytes > 0 else {
    return Err(ForeignOriginal)
  }
  let construction_bytes = bytes * 3
  if !fund_observation(
      construction_bytes,
      Int32::min(8192, construction_bytes),
      64,
    ) {
    return Err(Encoding(CapacityExceeded))
  }
  if !current() {
    return Err(NotCurrent)
  }
  guard restore_client_run_observation_originals_wire(
      definition,
      observation,
      CLIENT_RUN_JOURNAL_BODY_BYTES,
      8192,
      64,
      program=Some(client_request_program_cid(request)),
    )
    is Ok(original) &&
    @publication.run_evidence_value_identity(original.prepared) ==
    scope_prepared_cid else {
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
      effect_authorization=authorization,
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
  if !current() {
    return Err(NotCurrent)
  }
  guard client_waiting_checkpoint_indexes(
      request,
      definition,
      artifact,
      before.revision + 1L,
      updated_at,
    )
    is Ok((locator, pending)) else {
    return Err(ForeignOriginal)
  }
  Ok({
    before,
    run: { key: before.key, revision: before.revision + 1L, body, },
    locator,
    pending,
    checkpoint,
    publication_binding: run.publication_binding,
  })
}

///|
pub fn ClientModelWaitingCheckpointWrite::publication_binding(
  self : Self,
) -> String? {
  self.publication_binding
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
      write.pending,
    ],
  )
}

///|
/// All exact successors are required in a fresh admitted Read after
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
      (
        write.pending.target.namespace_name,
        {
          key: write.pending.target.key,
          revision: write.pending.successor_revision(),
          body: write.pending.body,
        },
      ),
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
  before_artifact : (Int32, Int32, Int32) -> Bool,
  before_decode : (ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  before_checkpoint : () -> Bool,
  before_encode : (Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
  authorization~ : ClientEffectCheckpointAuthorization? = None,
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
    before_artifact,
    before_checkpoint,
    before_encode,
    authorization~,
  )
}

///|
pub fn ClientModelWaitingCheckpointWrite::projection(
  self : Self,
) -> ClientCheckpointWaitingProjection {
  client_checkpoint_waiting_projection(self.checkpoint)
}

///|
/// The pending Model Checkpoint and the original admitted Submission that owns
/// its Run. A metadata observation grants no access to the review holding and
/// does not admit a resolution or resume.
pub struct ClientModelWaitingOriginal {
  submission : ClientSavedSubmissionSnapshot
  run : ClientRunJournalEncoding
  checkpoint : ClientCheckpointJournalRecord
  publication_binding : String
  waiting_revision : Int64
  cancellation_guards : Array[ClientJournalPhysicalExactRow]
}

///|
/// Validate the retained Model locator and its Run/Submission on the caller's
/// current Journal Read. The physical caller supplies the adopted scope,
/// current authorization, actual Publisher binding, and funded row bodies.
pub fn[E] read_client_waiting_model_checkpoint_locator(
  namespace_id : String,
  authority_scope_cid : String,
  store_binding : String,
  locator : ClientJournalPhysicalRow,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  decode_run : (ClientJournalPhysicalRow) -> Result[ClientRunJournalEncoding, E],
  current : () -> Bool,
  custody_lost : E,
  fund : (Int32, Int32, Int32) -> Result[Unit, E],
) -> Result[ClientModelWaitingOriginal, E] {
  guard current() &&
    !locator.body.is_empty() &&
    locator.body.length() <= CLIENT_CHECKPOINT_LOCATOR_BYTES else {
    return Err(custody_lost)
  }
  match fund(locator.body.length(), 4096, 64) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  guard decode_client_checkpoint_locator(locator)
    is Ok(
      { request, waiting_revision, state: ActiveCheckpointLocator, .. } as location,
    ) &&
    client_request_authority_scope_cid(request) == authority_scope_cid &&
    current() else {
    return Err(custody_lost)
  }
  let scope = client_request_scope_cid(request)
  let run_row = match read("client_runs", scope) {
    Ok(Some(row)) if row.key == scope &&
      row.revision >= waiting_revision &&
      !row.body.is_empty() &&
      row.body.length() <= CLIENT_RUN_JOURNAL_BODY_BYTES => row
    Err(issue) => return Err(issue)
    _ => return Err(custody_lost)
  }
  let run = match decode_run(run_row) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  read_active_model_waiting(
    namespace_id, authority_scope_cid, store_binding, locator, location, run_row,
    run, read, current, custody_lost, fund,
  )
}

///|
fn[E] read_active_model_waiting(
  namespace_id : String,
  authority_scope_cid : String,
  store_binding : String,
  locator : ClientJournalPhysicalRow,
  location : ClientCheckpointLocator,
  run_row : ClientJournalPhysicalRow,
  run : ClientRunJournalEncoding,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  current : () -> Bool,
  custody_lost : E,
  fund : (Int32, Int32, Int32) -> Result[Unit, E],
  fund_task_read~ : ((Int64) -> Result[Unit, E])? = None,
  cancelled~ : Bool = false,
) -> Result[ClientModelWaitingOriginal, E] {
  let { request, checkpoint_id: id, checkpoint_cid: cid, waiting_revision, .. } = location
  guard client_request_identity_relation(request, run.request) == SameRequest &&
    @publication.run_definition_namespace(run.definition) == Some(namespace_id) &&
    run.publication_binding == Some(store_binding) &&
    run.dispatch_reserved &&
    run.physical_start_claimed &&
    run.cancellation_requested() == cancelled &&
    run.checkpoint is Some(wire) &&
    !wire.is_empty() &&
    wire.length() <= 262144 else {
    return Err(custody_lost)
  }
  match fund(wire.length() * 3, 4096, 64) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  guard decode_client_checkpoint_journal_row(
      wire,
      run.definition,
      client_checkpoint_journal_limits(),
    )
    is Ok(checkpoint) &&
    checkpoint.artifact.checkpoint.kind == @checkpoint.ModelInvocation &&
    checkpoint.artifact.checkpoint.phase == @checkpoint.Preflight &&
    checkpoint.state.status == @publication.WaitingCheckpoint &&
    checkpoint.resolution_cid is None &&
    checkpoint.verified_wire is None &&
    checkpoint.resume_intent_id is None &&
    checkpoint.resume_intent is None &&
    !checkpoint.settlement_only &&
    checkpoint.effect_ledger.is_empty() &&
    checkpoint.unknown_effects.is_empty() &&
    checkpoint.artifact.checkpoint_cid == cid &&
    checkpoint.artifact.checkpoint.checkpoint_id == id &&
    client_checkpoint_locator_body(
      run.request,
      checkpoint.artifact,
      waiting_revision,
    )
    is Ok(expected) &&
    locator.body == expected else {
    return Err(custody_lost)
  }
  let cancellation_guards = []
  if cancelled {
    guard run.cancellation_head is Some(head) &&
      head.observed_revision == run_row.revision &&
      observe_client_accepted_cancellation_head(
        head,
        namespace_id,
        {
          request: run.request,
          definition: run.definition,
          revision: run_row.revision,
          cancellation_requested: true,
          publication_binding: run.publication_binding,
        },
        (namespace_name, key) => {
          let row = read(namespace_name, key)
          if row is Ok(Some(row)) {
            cancellation_guards.push({ namespace_name, row, })
          }
          row
        },
        custody_lost,
      )
      is Ok(_) else {
      return Err(custody_lost)
    }
  }
  read_model_checkpoint_submission(
    namespace_id, authority_scope_cid, run_row, run, checkpoint, read, current, custody_lost,
    fund_task_read,
  ).bind(tuple => {
    let (value, _) = tuple
    if current() {
      Ok({
        submission: value,
        run,
        checkpoint,
        publication_binding: store_binding,
        waiting_revision,
        cancellation_guards,
      })
    } else {
      Err(custody_lost)
    }
  })
}

///|
/// Reuse the selected Run when resolving its canonical submission and task
/// materials. All remaining rows belong to the caller's original Read.
fn[E] read_model_checkpoint_submission(
  namespace_id : String,
  authority_scope_cid : String,
  run_row : ClientJournalPhysicalRow,
  run : ClientRunJournalEncoding,
  checkpoint : ClientCheckpointJournalRecord,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  current : () -> Bool,
  custody_lost : E,
  fund_task_read : ((Int64) -> Result[Unit, E])?,
) -> Result[
  (ClientSavedSubmissionSnapshot, ClientEffectMaterialJournalPacket?),
  E,
] {
  let definition_cid = @publication.publication_contract_identity(
    run.definition,
  )
  let mut refusal = None
  let before_construction = fund_task_read.map(fund => {
    stage => {
      guard client_submitted_journal_decode_construction(stage)
        is Some((_, peak, _)) else {
        return Err(ClientJournalDecodingIssue::CustodyLost)
      }
      match fund(peak) {
        Ok(_) => Ok(())
        Err(issue) => {
          refusal = Some(issue)
          Err(ClientJournalDecodingIssue::CustodyLost)
        }
      }
    }
  })
  let original = read_client_saved_run_reference(
    namespace_id,
    authority_scope_cid,
    definition_cid,
    (table, key) => {
      guard current() else { return Err(custody_lost) }
      if table == "client_runs" && key == run_row.key {
        // The same physical Read already owns this exact funded Run body.
        Ok(Some(run_row))
      } else {
        read(table, key)
      }
    },
    row => {
      guard row.key == run_row.key &&
        row.revision == run_row.revision &&
        row.body == run_row.body else {
        return Err(custody_lost)
      }
      Ok({
        request: run.request,
        definition: run.definition,
        checkpoint: Some(checkpoint.effect_ledger),
        cancellation_head: run.cancellation_head,
        task_materials_cid: run.task_materials_cid,
      })
    },
    custody_lost,
    fund_task_read~,
    before_construction~,
  )
  if refusal is Some(issue) {
    return Err(issue)
  }
  original.bind(saved => {
    read_model_effect_material(
      run_row,
      run,
      saved,
      (table, key) => {
        guard current() else { return Err(custody_lost) }
        read(table, key)
      },
      custody_lost,
      fund_task_read,
    ).map(material => (saved, material))
  })
}

///|
fn[E] read_model_effect_material(
  row : ClientJournalPhysicalRow,
  run : ClientRunJournalEncoding,
  saved : ClientSavedSubmissionSnapshot,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
  fund : ((Int64) -> Result[Unit, E])?,
) -> Result[ClientEffectMaterialJournalPacket?, E] {
  guard run.effect_material_originals is Some(wire) else { return Ok(None) }
  guard run.task_materials_cid is None &&
    !wire.is_empty() &&
    wire.length() <= CLIENT_RUN_JOURNAL_BODY_BYTES &&
    fund is Some(reserve) else {
    return Err(custody_lost)
  }
  match reserve(6L * wire.length().to_int64()) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  read_client_effect_material_journal_packet(
    wire,
    read,
    custody_lost,
    fund_workspace=Some(reserve),
  ).bind(material => {
    guard material.matches_run(
        row.key,
        @publication.publication_contract_identity(run.definition),
      ) &&
      material.matches_submission(saved.record) else {
      return Err(custody_lost)
    }
    Ok(Some(material))
  })
}

///|
/// Project the same confirmed data. Review and resolution retain their
/// independent current authorization and artifact checks.
pub fn client_model_waiting_originals(
  original : ClientModelWaitingOriginal,
) -> (ClientSavedSubmissionSnapshot, ClientCheckpointJournalRecord) {
  (original.submission, original.checkpoint)
}

///|
/// The public Model summary requires the actual invocation identity. Admit
/// the original scope and review from the same waiting context before
/// writing it. The caller returns the page only after its Read can return.
pub fn ClientModelWaitingOriginal::write_summary(
  self : ClientModelWaitingOriginal,
  scope : @publication.BoundModelInvocationScope,
  review : @publication.RunEvidenceValue,
  observed_at : String,
  current : () -> Bool,
  writer : @encode.Writer,
) -> Bool raise {
  guard self.public_summary_invocation(scope, review, observed_at, current)
    is Some(prepared) else {
    return false
  }
  write_client_run_checkpoint_summary(
    self.checkpoint.artifact,
    writer,
    Some(prepared),
  ) &&
  current()
}

///|
fn ClientModelWaitingOriginal::public_summary_invocation(
  self : Self,
  scope : @publication.BoundModelInvocationScope,
  review : @publication.RunEvidenceValue,
  observed_at : String,
  current : () -> Bool,
) -> String? {
  let artifact = self.checkpoint.artifact
  guard current() &&
    @checkpoint.checkpoint_expired_at(artifact, observed_at) is Ok(false) &&
    @checkpoint.bind_model_checkpoint(artifact, scope, review) is Ok(_) &&
    current() else {
    return None
  }
  Some(@publication.model_invocation_scope_prepared_cid(scope))
}

///|
/// The public list projects the original prepared invocation from the same
/// admitted Run. Review and resolution retain their own proof requirements.
pub fn ClientModelWaitingOriginal::pending_index_original(
  self : Self,
  observation : String,
  funded : (Int32, Int32, Int32) -> Bool,
) -> ClientCheckpointPendingOriginal? {
  guard client_saved_submission_run_identity(self.submission)
    is Some((request, definition)) &&
    funded(observation.length() * 3, 8192, 64) &&
    restore_client_run_observation_originals_wire(
      definition,
      observation,
      CLIENT_RUN_JOURNAL_BODY_BYTES,
      8192,
      64,
      program=Some(client_request_program_cid(request)),
    )
    is Ok(original) else {
    return None
  }
  self.pending_metadata(
    @publication.run_evidence_value_identity(original.prepared),
  )
}

///|
/// Use the original Model summary proof before projecting an ordered entry.
pub fn ClientModelWaitingOriginal::pending_page_original(
  self : Self,
  scope : @publication.BoundModelInvocationScope,
  review : @publication.RunEvidenceValue,
  observed_at : String,
  current : () -> Bool,
) -> ClientCheckpointPendingOriginal? {
  guard self.public_summary_invocation(scope, review, observed_at, current)
    is Some(prepared) else {
    return None
  }
  self.pending_metadata(prepared)
}

///|
fn ClientModelWaitingOriginal::pending_metadata(
  self : ClientModelWaitingOriginal,
  prepared : String,
) -> ClientCheckpointPendingOriginal? {
  let checkpoint = self.checkpoint
  guard client_saved_submission_run_identity(self.submission)
    is Some((request, definition)) &&
    client_checkpoint_pending_run_targets(
      request,
      definition,
      checkpoint.artifact,
    )
    is Some(targets) else {
    return None
  }
  Some({
    scope: client_request_authority_scope_cid(request),
    persisted_at: checkpoint.updated_at,
    checkpoint: checkpoint.artifact,
    request_id: None,
    prepared_invocation_cid: Some(prepared),
    cancelled: self.run.cancellation_requested(),
    targets,
  })
}

///|
/// Select the original Model checkpoint and its continuation under the
/// current adopted Publication Read. The Host opens the exact physical holding.
pub fn ClientModelWaitingOriginal::review_opening(
  self : ClientModelWaitingOriginal,
  adoption : String,
  binding : String,
  observed_at : String,
  current : () -> Bool,
) -> Result[(String, String), ClientCheckpointJournalIssue] {
  let checkpoint = self.checkpoint.artifact
  guard current() &&
    valid_client_request_cid(adoption) &&
    self.publication_binding == binding &&
    @checkpoint.checkpoint_expired_at(checkpoint, observed_at) is Ok(false) else {
    return Err(InvalidMaterial)
  }
  if current() {
    Ok(
      (checkpoint.checkpoint_cid, checkpoint.checkpoint.continuation_state_cid),
    )
  } else {
    Err(InvalidMaterial)
  }
}

///|
/// Exact review object selected by the original sealed continuation. The
/// check retains the storage digest separately from the public evidence CID.
pub struct ClientModelSavedReviewReference {
  artifact : @checkpoint.SealedCheckpoint
  review_storage_cid : String
  continuation_wire : String
  priv source_captures : Array[String]
}

///|
/// Admit the existing continuation record after authenticated opening. The
/// continuation CID covers the complete original bytes and selects only the
/// review associated with this Model Checkpoint and Run.
pub fn admit_client_model_review_continuation(
  artifact : @checkpoint.SealedCheckpoint,
  bytes : Bytes,
  max_bytes : Int32,
  fund : (Int32, Int32, Int32) -> Bool,
  observed_at : String,
  current : () -> Bool,
) -> Result[ClientModelSavedReviewReference, ClientCheckpointJournalIssue] {
  guard current() &&
    @checkpoint.checkpoint_expired_at(artifact, observed_at) is Ok(false) else {
    return Err(InvalidMaterial)
  }
  read_client_model_review_continuation_original(
    artifact, bytes, max_bytes, fund, current,
  )
}

///|
fn read_client_model_review_continuation_original(
  artifact : @checkpoint.SealedCheckpoint,
  bytes : Bytes,
  max_bytes : Int32,
  fund : (Int32, Int32, Int32) -> Bool,
  current : () -> Bool,
) -> Result[ClientModelSavedReviewReference, ClientCheckpointJournalIssue] {
  let checkpoint = artifact.checkpoint
  let extent = bytes.length()
  guard checkpoint.kind == @checkpoint.ModelInvocation &&
    max_bytes > 0 &&
    max_bytes <= 1048576 &&
    extent > 0 &&
    extent <= max_bytes &&
    fund(extent, 4096, 16) &&
    current() &&
    "sha256:" + @sha.hex(bytes) == checkpoint.continuation_state_cid &&
    @source.parse_json_bytes_preserving(bytes, {
      max_input_bytes: max_bytes,
      max_nodes: 4096,
      max_depth: 16,
    })
    is Ok(source) &&
    @decode.admit(source, {
      max_nodes: 4096,
      max_depth: 16,
      max_string_bytes: max_bytes,
      max_total_string_bytes: max_bytes,
    })
    is Ok(cursor) &&
    @decode.closed_object(cursor, [
      "version", "run_definition_cid", "model_invocation_scope_cid", "review_projection_cid",
      "review_storage_cid", "continuation_wire", "source_captures",
    ])
    is Ok(fields) &&
    client_checkpoint_text(fields, "version") ==
    Some("actql-installed-model-checkpoint-storage/0.1") &&
    checkpoint.subject is @checkpoint.RunUnit(run_definition_cid~, ..) &&
    client_checkpoint_text(fields, "run_definition_cid") ==
    Some(run_definition_cid) &&
    client_checkpoint_text(fields, "model_invocation_scope_cid") ==
    Some(checkpoint.required_artifact_cid) &&
    client_checkpoint_text(fields, "review_projection_cid") ==
    Some(checkpoint.review_projection_cid) &&
    client_checkpoint_text(fields, "review_storage_cid")
    is Some(review_storage_cid) &&
    valid_client_request_cid(review_storage_cid) &&
    client_checkpoint_text(fields, "continuation_wire") is Some(wire) &&
    !wire.is_empty() &&
    current() else {
    return Err(InvalidMaterial)
  }
  let source_captures = match @decode.lookup(fields, "source_captures") {
    None => []
    Some(captures) => {
      guard @decode.elements(captures) is Ok(elements) else {
        return Err(InvalidMaterial)
      }
      let cids = Array(capacity=elements.length())
      for entry in elements {
        guard @decode.text(entry) is Ok(cid) && valid_client_request_cid(cid) else {
          return Err(InvalidMaterial)
        }
        cids.push(cid)
      }
      cids
    }
  }
  Ok({ artifact, review_storage_cid, continuation_wire: wire, source_captures, })
}

///|
pub fn ClientModelSavedReviewReference::storage_cid(
  self : ClientModelSavedReviewReference,
) -> String {
  self.review_storage_cid
}

///|
/// The Source snapshot addresses are authenticated by the same continuation
/// CID as the fixed Model input, in the original File Work's occurrence order.
pub fn ClientModelSavedReviewReference::source_captures(
  self : Self,
) -> ArrayView[String] {
  self.source_captures[:]
}

///|
/// The sealed continuation names the original fixed input for this Run.
pub fn ClientModelSavedReviewReference::captured_input(
  self : Self,
) -> Result[
  (ClientModelCapturedInputReceipt, Bytes),
  ClientCheckpointJournalIssue,
] {
  let checkpoint = self.artifact.checkpoint
  guard checkpoint.subject
    is @checkpoint.RunUnit(run_id~, run_definition_cid~, ..) else {
    return Err(InvalidMaterial)
  }
  let receipt : ClientModelCapturedInputReceipt = try {
    let wire = @checkpoint.parse_model_original(self.continuation_wire)
    if @checkpoint.model_original_text(wire, "version") !=
      "actql-installed-model-continuation/0.1" ||
      @checkpoint.model_original_text(wire, "scopeCid") !=
      checkpoint.required_artifact_cid {
      return Err(InvalidMaterial)
    }
    let value = @checkpoint.model_original_field(wire, "receipt")
    {
      owner_id: @checkpoint.model_original_text(value, "ownerId"),
      cid: @checkpoint.model_original_text(value, "cid"),
      run_id: @checkpoint.model_original_text(value, "runId"),
      run_definition_cid: @checkpoint.model_original_text(
        value, "runDefinitionCid",
      ),
    }
  } catch {
    _ => return Err(InvalidMaterial)
  }
  if receipt.run_id == run_id &&
    receipt.run_definition_cid == run_definition_cid &&
    receipt.aad() is Some(aad) {
    Ok((receipt, aad))
  } else {
    Err(InvalidMaterial)
  }
}

///|
/// Confirm the exact UTF-8 Review from the current physical holding. Return
/// the original bytes only after its two identities, bound scope, expiry and
/// current Review authorization have all been checked.
pub fn ClientModelSavedReviewReference::confirm_review(
  self : ClientModelSavedReviewReference,
  scope : @publication.BoundModelInvocationScope,
  bytes : Bytes,
  max_bytes : Int32,
  fund : (Int32, Int32, Int32) -> Bool,
  observed_at : String,
  current : () -> Bool,
) -> Result[Bytes, ClientCheckpointJournalIssue] {
  self
  .bind_review(scope, bytes, max_bytes, fund, observed_at, current)
  .map(_ => bytes)
}

///|
/// A signed answer uses the same binding as an immediate Model authorization.
pub fn ClientModelSavedReviewReference::bind_review(
  self : Self,
  scope : @publication.BoundModelInvocationScope,
  bytes : Bytes,
  max_bytes : Int32,
  fund : (Int32, Int32, Int32) -> Bool,
  observed_at : String,
  current : () -> Bool,
) -> Result[
  (@checkpoint.ModelCheckpointBinding, @publication.RunEvidenceValue),
  ClientCheckpointJournalIssue,
] {
  self
  .admit_public_review(bytes, max_bytes, fund, observed_at, current)
  .bind(review => {
    guard @checkpoint.bind_model_checkpoint(self.artifact, scope, review)
      is Ok(binding) &&
      current() else {
      return Err(InvalidMaterial)
    }
    Ok((binding, review))
  })
}

///|
/// Open the original public Review without loading the Model's execution inputs.
pub fn ClientModelSavedReviewReference::confirm_public_review(
  self : Self,
  bytes : Bytes,
  max_bytes : Int32,
  fund : (Int32, Int32, Int32) -> Bool,
  observed_at : String,
  current : () -> Bool,
) -> Result[String, ClientCheckpointJournalIssue] {
  self
  .admit_public_review(bytes, max_bytes, fund, observed_at, current)
  .map(review => @publication.run_evidence_value_identity(review))
}

///|
fn ClientModelSavedReviewReference::admit_public_review(
  self : Self,
  bytes : Bytes,
  max_bytes : Int32,
  fund : (Int32, Int32, Int32) -> Bool,
  observed_at : String,
  current : () -> Bool,
) -> Result[@publication.RunEvidenceValue, ClientCheckpointJournalIssue] {
  guard current() &&
    @checkpoint.checkpoint_expired_at(self.artifact, observed_at) is Ok(false) else {
    return Err(InvalidMaterial)
  }
  self.admit_saved_review_original(bytes, max_bytes, fund, current)
}

///|
fn ClientModelSavedReviewReference::admit_saved_review_original(
  self : Self,
  bytes : Bytes,
  max_bytes : Int32,
  fund : (Int32, Int32, Int32) -> Bool,
  current : () -> Bool,
) -> Result[@publication.RunEvidenceValue, ClientCheckpointJournalIssue] {
  let artifact = self.artifact
  let extent = bytes.length()
  guard max_bytes > 0 &&
    max_bytes <= 1048576 &&
    extent > 0 &&
    extent <= max_bytes &&
    fund(extent, 10000, 64) &&
    current() &&
    "sha256:" + @sha.hex(bytes) == self.review_storage_cid else {
    return Err(InvalidMaterial)
  }
  let wire = @utf8.decode(bytes) catch { _ => return Err(InvalidMaterial) }
  guard @publication.admit_run_evidence_value(
      "run_review_projection", wire, max_bytes, 10000, 64,
    )
    is Ok(review) &&
    @publication.run_evidence_value_json(review) == wire &&
    @publication.run_evidence_value_identity(review) ==
    artifact.checkpoint.review_projection_cid &&
    current() else {
    return Err(InvalidMaterial)
  }
  Ok(review)
}

///|
/// Authenticate the stored Model Review and continuation for retirement from
/// the exact unanswered waiting row. This opening cannot issue a Review, an
/// invocation grant, or a lease for the expired Checkpoint.
pub fn confirm_expired_client_model_review_original(
  checkpoint : ClientCheckpointJournalRecord,
  continuation : Bytes,
  review : Bytes,
  limits : @checkpoint.WireLimits,
  at : String,
  fund : (Int32, Int32, Int32) -> Bool,
  current : () -> Bool,
  cancelled_source~ : ClientCompletedModelSourceRetirement? = None,
) -> Result[ClientModelSavedReviewReference, ClientCheckpointJournalIssue] {
  read_expired_client_model_review_original(
    checkpoint,
    continuation,
    review,
    limits,
    at,
    fund,
    current,
    cancelled_source~,
  ).map(value => value.0)
}

///|
fn read_expired_client_model_review_original(
  checkpoint : ClientCheckpointJournalRecord,
  continuation : Bytes,
  review : Bytes,
  limits : @checkpoint.WireLimits,
  at : String,
  fund : (Int32, Int32, Int32) -> Bool,
  current : () -> Bool,
  cancelled_source~ : ClientCompletedModelSourceRetirement? = None,
) -> Result[
  (ClientModelSavedReviewReference, @publication.RunEvidenceValue),
  ClientCheckpointJournalIssue,
] {
  let artifact = checkpoint.artifact
  guard current() &&
    artifact.checkpoint.kind == @checkpoint.ModelInvocation &&
    (
      checkpoint.state.status == @publication.WaitingCheckpoint ||
      (
        checkpoint.state.status == @publication.Cancelled &&
        cancelled_source is Some(proof) &&
        proof.artifact == artifact
      )
    ) &&
    checkpoint.resolution_cid is None &&
    checkpoint.verified_wire is None &&
    checkpoint.resume_intent_id is None &&
    checkpoint.resume_intent is None &&
    @checkpoint.checkpoint_expired_at(artifact, at) is Ok(true) else {
    return Err(InvalidMaterial)
  }
  read_client_model_review_continuation_original(
    artifact,
    continuation,
    limits.max_wire_bytes,
    fund,
    current,
  ).bind(original => {
    original
    .admit_saved_review_original(review, limits.max_wire_bytes, fund, current)
    .map(value => (original, value))
  })
}

///|
/// Select the checkpoint's transient inputs after its original work stopped.
/// The saved Run continues to own the durable Model evidence and any Result.
pub struct ClientCompletedModelSourceRetirement {
  artifact : @checkpoint.SealedCheckpoint
}

///|
pub fn ClientCheckpointJournalRecord::completed_model_source_retirement(
  self : Self,
  saved : ClientRetainedRunStateOriginal,
  run_revision : Int64,
) -> ClientCompletedModelSourceRetirement? {
  let artifact = self.artifact
  guard artifact.checkpoint.kind == @checkpoint.ModelInvocation &&
    self.state.status == @publication.Succeeded &&
    self.resume_intent is Some({ state: @checkpoint.ResumeCompleted, .. }) &&
    self.resolution_cid is Some(_) &&
    self.verified_wire is Some(_) &&
    self.unknown_effects.is_empty() &&
    model_source_retirement_matches_run(artifact, self.state.run_id, saved) &&
    saved.control == Some((run_revision, true)) &&
    saved.resolve() is Ok(terminal) &&
    terminal.original_manifest() is Some(_) &&
    !terminal.needs_physical_reconciliation() else {
    return None
  }
  Some({ artifact, })
}

///|
/// Select the approved invocation of a confirmed failed Run. The Host must
/// also establish that this exact scope has no stored Model Entry.
pub fn ClientCheckpointJournalRecord::failed_model_source_retirement(
  self : Self,
  saved : ClientRetainedRunStateOriginal,
  run_revision : Int64,
) -> ClientCompletedModelSourceRetirement? {
  let artifact = self.artifact
  guard artifact.checkpoint.kind == @checkpoint.ModelInvocation &&
    self.resolution_cid is Some(_) &&
    self.verified_wire is Some(_) &&
    self.resume_intent_id is Some(_) &&
    self.resume_intent is Some(_) &&
    self.unknown_effects.is_empty() &&
    model_source_retirement_matches_run(artifact, self.state.run_id, saved) &&
    saved.control == Some((run_revision, true)) &&
    saved.resolve() is Ok(terminal) &&
    terminal.status == @publication.Failed &&
    terminal.original_manifest() is None &&
    !terminal.needs_physical_reconciliation() else {
    return None
  }
  Some({ artifact, })
}

///|
/// A cancelled waiting Checkpoint can return its captures only after the
/// accepted cancellation was saved and its exact waiting producer stopped.
pub fn ClientCheckpointJournalRecord::cancelled_model_source_retirement(
  self : Self,
  producer : ClientRetainedRunStateOriginal,
  waiting_revision : Int64,
) -> ClientCompletedModelSourceRetirement? {
  let artifact = self.artifact
  guard artifact.checkpoint.kind == @checkpoint.ModelInvocation &&
    self.state.status == @publication.Cancelled &&
    self.resolution_cid is None &&
    self.verified_wire is None &&
    self.resume_intent is None &&
    self.resume_intent_id is None &&
    self.unknown_effects.is_empty() &&
    model_source_retirement_matches_run(artifact, self.state.run_id, producer) &&
    producer.checkpoint_producer_stopped_revision(self) ==
    Some(waiting_revision) else {
    return None
  }
  Some({ artifact, })
}

///|
fn model_source_retirement_matches_run(
  artifact : @checkpoint.SealedCheckpoint,
  state_run_id : String,
  saved : ClientRetainedRunStateOriginal,
) -> Bool {
  artifact.checkpoint.subject
  is @checkpoint.RunUnit(run_id~, run_definition_cid~, ..) &&
  state_run_id == run_id &&
  @publication.run_definition_run_id(saved.definition) is Ok(saved_run_id) &&
  saved_run_id == run_id &&
  @publication.publication_contract_identity(saved.definition) ==
  run_definition_cid
}

///|
pub fn ClientCompletedModelSourceRetirement::read_original(
  self : Self,
  continuation : Bytes,
  maximum : Int32,
  fund : (Int32, Int32, Int32) -> Bool,
  current : () -> Bool,
) -> Result[ClientModelSavedReviewReference, ClientCheckpointJournalIssue] {
  read_client_model_review_continuation_original(
    self.artifact,
    continuation,
    maximum,
    fund,
    current,
  )
}
