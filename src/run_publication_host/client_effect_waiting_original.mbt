///|
/// The waiting checkpoint and its original same-Store Submission. This
/// metadata does not restore a computation or accept a decision.
pub struct ClientEffectWaitingOriginal {
  submission : ClientSavedSubmissionSnapshot
  run : ClientRunJournalEncoding
  checkpoint : ClientCheckpointJournalRecord
  materials : ClientEffectMaterialJournalPacket
}

///|
pub(all) enum ClientEffectWaitingBinding {
  NativeWaitingScope
  ConfiguredMetadata
  ExactResumeBinding(@checkpoint.ResumeBinding)
}

///|
/// Read the exact, still waiting original. The caller owns the same live
/// physical reader and checks its adopted Account, epoch and Store binding.
/// The selected Run locator and Checkpoint ID locator must both join this Run.
pub fn[E] read_client_waiting_effect_original(
  namespace_id : String,
  authority_scope_cid : String,
  definition_cid : String,
  store_binding : String,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  decode_run : (ClientJournalPhysicalRow) -> Result[ClientRunJournalEncoding, E],
  custody_lost : E,
  fund : (Int32, Int32, Int32) -> Result[Unit, E],
  resume_binding~ : @checkpoint.ResumeBinding? = None,
) -> Result[ClientEffectWaitingOriginal, E] {
  read_client_waiting_effect_original_with_binding(
    namespace_id,
    authority_scope_cid,
    definition_cid,
    store_binding,
    read,
    decode_run,
    custody_lost,
    fund,
    resume_binding
    .map(binding => ExactResumeBinding(binding))
    .unwrap_or(NativeWaitingScope),
    false,
  )
}

///|
fn[E] read_client_waiting_effect_original_with_binding(
  namespace_id : String,
  authority_scope_cid : String,
  definition_cid : String,
  store_binding : String,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  decode_run : (ClientJournalPhysicalRow) -> Result[ClientRunJournalEncoding, E],
  custody_lost : E,
  fund : (Int32, Int32, Int32) -> Result[Unit, E],
  binding : ClientEffectWaitingBinding,
  companion : Bool,
  fund_material_read~ : ((Int64) -> Result[Unit, E])? = None,
  before_submission~ : ((ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
  kind~ : @checkpoint.CheckpointKind = @checkpoint.EffectSet,
) -> Result[ClientEffectWaitingOriginal, E] {
  let original : Ref[
    (
      ClientRunJournalEncoding,
      ClientCheckpointJournalRecord,
      ClientEffectMaterialJournalPacket,
    )?,
  ] = Ref(None)
  let submission = match
    read_client_saved_run_reference(
      namespace_id,
      authority_scope_cid,
      definition_cid,
      read,
      row => {
        guard row.revision >= 3L && original.val is None else {
          return Err(custody_lost)
        }
        let run = match decode_run(row) {
          Ok(run) => run
          Err(issue) => return Err(issue)
        }
        guard client_request_scope_cid(run.request) == row.key &&
          client_request_authority_scope_cid(run.request) == authority_scope_cid &&
          @publication.publication_contract_identity(run.definition) ==
          definition_cid &&
          @publication.run_definition_namespace(run.definition) ==
          Some(namespace_id) &&
          run.publication_binding == Some(store_binding) &&
          run.dispatch_reserved &&
          run.physical_start_claimed &&
          !run.cancellation_requested() &&
          run.task_materials_cid is None &&
          run.checkpoint is Some(wire) &&
          run.effect_material_originals is Some(materials_wire) &&
          0 < wire.length() &&
          wire.length() <= 262144 &&
          0 < materials_wire.length() &&
          materials_wire.length() <= 131072 else {
          return Err(custody_lost)
        }
        match
          fund_client_run_nested_originals(
            Some(wire),
            Some(materials_wire),
            fund,
          ) {
          Err(issue) => return Err(issue)
          Ok(_) => ()
        }
        let load_entry = if companion {
          Some(
            client_effect_checkpoint_entry_reader(
              row.key,
              read,
              fund,
              custody_lost,
            ),
          )
        } else {
          None
        }
        let (checkpoint, _) = match
          decode_client_checkpoint_journal_row_in_format(
            wire,
            run.definition,
            client_effect_ledger_wire_limits(),
            custody_lost,
            load_entry,
          ) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        guard checkpoint.artifact.checkpoint.kind == kind &&
          (if kind == @checkpoint.ReadAccess {
            checkpoint.artifact.checkpoint.phase == @checkpoint.Preflight &&
            checkpoint.effect_authorization is Some(_) &&
            !companion
          } else {
            checkpoint.artifact.checkpoint.phase == @checkpoint.Commit
          }) &&
          checkpoint.artifact.checkpoint.subject
          is @checkpoint.RunUnit(run_definition_cid~, ..) &&
          run_definition_cid == definition_cid &&
          checkpoint.state.status == @publication.WaitingCheckpoint &&
          (match binding {
            ExactResumeBinding(expected) => checkpoint.binding == expected
            NativeWaitingScope =>
              checkpoint.binding.authorization_context_cid ==
              authority_scope_cid
            // A configured reader lists the original waiting metadata in its
            // adopted Store. Decisions still require the exact resume binding.
            ConfiguredMetadata =>
              checkpoint.effect_authorization is Some(_) ||
              checkpoint.binding.authorization_context_cid ==
              authority_scope_cid
          }) &&
          checkpoint.resolution_cid is None &&
          checkpoint.verified_wire is None &&
          checkpoint.resume_intent is None &&
          checkpoint.resume_intent_id is None &&
          !checkpoint.settlement_only else {
          return Err(custody_lost)
        }
        read_client_effect_material_journal_packet(
          materials_wire,
          read,
          custody_lost,
          fund_workspace=Some(
            fund_material_read.unwrap_or(bytes => fund(bytes.to_int(), 1, 1)),
          ),
        ).bind(materials => {
          guard materials.matches_run(row.key, definition_cid) else {
            return Err(custody_lost)
          }
          original.val = Some((run, checkpoint, materials))
          Ok({
            request: run.request,
            definition: run.definition,
            checkpoint: Some(checkpoint.effect_ledger),
            cancellation_head: run.cancellation_head,
            task_materials_cid: None,
          })
        })
      },
      custody_lost,
      before_construction=before_submission,
    ) {
    Ok(submission) => submission
    Err(issue) => return Err(issue)
  }
  let record = client_saved_submission_record(submission)
  guard client_saved_submission_run_row(submission) is Some(run_row) &&
    original.val is Some((run, checkpoint, materials)) &&
    materials.matches_submission(record) else {
    return Err(custody_lost)
  }
  if kind == @checkpoint.EffectSet {
    match
      confirm_client_unsent_effect_ledger_witness(
        run.request,
        run.definition,
        checkpoint,
        read,
        custody_lost,
      ) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
  }
  let artifact = checkpoint.artifact
  let key = client_checkpoint_locator_key(
    authority_scope_cid,
    artifact.checkpoint.checkpoint_id,
  )
  match read("client_checkpoint_id_index", key) {
    Err(issue) => Err(issue)
    Ok(Some(row)) if row.key == key &&
      row.revision == 0L &&
      client_checkpoint_locator_body(run.request, artifact, run_row.revision)
      is Ok(expected) &&
      row.body == expected => Ok({ submission, run, checkpoint, materials, })
    _ => Err(custody_lost)
  }
}

///|
fn[E] fund_client_run_nested_originals(
  checkpoint : String?,
  materials : String?,
  fund : (Int32, Int32, Int32) -> Result[Unit, E],
) -> Result[Unit, E] {
  let checkpoint_units = checkpoint.map(wire => wire.length()).unwrap_or(0)
  let material_units = materials.map(wire => wire.length()).unwrap_or(0)
  fund(checkpoint_units * 3 + material_units * 6, 4128, 64)
}

///|
/// Join the selected Checkpoint locator to the original accepted Run and
/// waiting record in the same physical snapshot. The locator alone is only
/// DATA. Cursor advancement, current RunRead and Read return are Host duties.
pub fn[E] read_client_waiting_effect_checkpoint_locator(
  namespace_id : String,
  authority_scope_cid : String,
  store_binding : String,
  locator : ClientJournalPhysicalRow,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  decode_run : (ClientJournalPhysicalRow) -> Result[ClientRunJournalEncoding, E],
  custody_lost : E,
  fund : (Int32, Int32, Int32) -> Result[Unit, E],
  resume_binding~ : @checkpoint.ResumeBinding? = None,
) -> Result[ClientEffectWaitingOriginal, E] {
  guard !locator.body.is_empty() &&
    locator.body.length() <= CLIENT_CHECKPOINT_LOCATOR_BYTES else {
    return Err(custody_lost)
  }
  match fund(locator.body.length(), 4096, 64) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard decode_client_checkpoint_locator(locator)
    is Ok({ request, waiting_revision, state: ActiveCheckpointLocator, .. }) &&
    client_request_authority_scope_cid(request) == authority_scope_cid else {
    return Err(custody_lost)
  }
  let scope = client_request_scope_cid(request)
  let row = match read("client_runs", scope) {
    Ok(Some(row)) if row.key == scope && row.revision == waiting_revision => row
    Ok(_) => return Err(custody_lost)
    Err(issue) => return Err(issue)
  }
  let run = match decode_run(row) {
    Ok(run) if client_request_identity_relation(request, run.request) ==
      SameRequest => run
    Ok(_) => return Err(custody_lost)
    Err(issue) => return Err(issue)
  }
  read_active_effect_waiting(
    namespace_id,
    authority_scope_cid,
    store_binding,
    locator,
    row,
    run,
    read,
    custody_lost,
    fund,
    resume_binding
    .map(binding => ExactResumeBinding(binding))
    .unwrap_or(NativeWaitingScope),
  )
}

///|
fn[E] read_active_effect_waiting(
  namespace_id : String,
  authority_scope_cid : String,
  store_binding : String,
  locator : ClientJournalPhysicalRow,
  row : ClientJournalPhysicalRow,
  run : ClientRunJournalEncoding,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
  fund : (Int32, Int32, Int32) -> Result[Unit, E],
  binding : ClientEffectWaitingBinding,
  companion~ : Bool = false,
  fund_material_read~ : ((Int64) -> Result[Unit, E])? = None,
  before_submission~ : ((ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
  kind~ : @checkpoint.CheckpointKind = @checkpoint.EffectSet,
) -> Result[ClientEffectWaitingOriginal, E] {
  read_client_waiting_effect_original_with_binding(
    namespace_id,
    authority_scope_cid,
    @publication.publication_contract_identity(run.definition),
    store_binding,
    (namespace_name, key) => {
      match namespace_name {
        "client_runs" => Ok(if key == row.key { Some(row) } else { None })
        "client_checkpoint_id_index" =>
          Ok(if key == locator.key { Some(locator) } else { None })
        _ => read(namespace_name, key)
      }
    },
    _ => Ok(run),
    custody_lost,
    fund,
    binding,
    companion,
    fund_material_read~,
    before_submission~,
    kind~,
  )
}

///|
/// The already joined Run can supply the same nested Journal inspection.
pub fn ClientEffectWaitingOriginal::inspection(
  self : ClientEffectWaitingOriginal,
) -> ClientRunJournalInspection {
  {
    request: self.run.request,
    definition: self.run.definition,
    checkpoint: Some(self.checkpoint.effect_ledger),
    cancellation_head: self.run.cancellation_head,
    task_materials_cid: None,
  }
}

///|
/// The original waiting subject and its exact Run row. A later claimant
/// must compare that row before using the installed signing key.
pub(all) struct ClientEffectCheckpointSigningOriginal {
  run : ClientJournalPhysicalRow
  request : ClientRequestIdentity
  definition : @publication.PublicationContract
  checkpoint : @checkpoint.SealedCheckpoint
  materials : ClientEffectMaterialJournalPacket
}

///|
pub fn ClientEffectWaitingOriginal::signing_original(
  self : Self,
  expected_cid : String,
  observed_at : String,
) -> Result[ClientEffectCheckpointSigningOriginal, ClientCheckpointJournalIssue] {
  let checkpoint = self.checkpoint.artifact
  guard checkpoint.checkpoint_cid == expected_cid &&
    @checkpoint.checkpoint_expired_at(checkpoint, observed_at) is Ok(false) &&
    client_saved_submission_run_row(self.submission) is Some(run) else {
    return Err(InvalidMaterial)
  }
  Ok({
    run,
    request: self.run.request,
    definition: self.run.definition,
    checkpoint,
    materials: self.materials,
  })
}

///|
/// The admitted waiting transition binds its existing Run control
/// generation and checkpoint state. Use the Common public observation codec
/// after joining the same physical Run and Submission.
pub fn ClientEffectWaitingOriginal::status_wire(
  self : ClientEffectWaitingOriginal,
) -> Result[String, ClientCheckpointJournalIssue] {
  guard client_saved_submission_run_row(self.submission) is Some(row) &&
    @publication.run_definition_run_id(self.run.definition) is Ok(run_id) &&
    self.checkpoint.state.run_id == run_id &&
    self.checkpoint.state.checkpoint_cid ==
    Some(self.checkpoint.artifact.checkpoint_cid) else {
    return Err(InvalidMaterial)
  }
  checkpoint_journal_status_wire(self.checkpoint.state, row.revision)
}

///|
/// Public metadata uses the same checkpoint subject, reason and artifacts
/// read back from the original accepted Run. No Review plaintext is read.
pub fn ClientEffectWaitingOriginal::write_summary(
  self : ClientEffectWaitingOriginal,
  writer : @encode.Writer,
) -> Bool raise {
  write_client_run_checkpoint_summary(self.checkpoint.artifact, writer, None)
}

///|
/// The ordered listing uses the same admitted waiting Run and Ledger.
pub fn ClientEffectWaitingOriginal::pending_page_original(
  self : Self,
  observed_at : String,
) -> ClientCheckpointPendingOriginal? {
  guard @checkpoint.checkpoint_expired_at(self.checkpoint.artifact, observed_at)
    is Ok(false) else {
    return None
  }
  self.pending_index_original()
}

///|
/// The ordered page authenticates an index row before applying its expiry.
pub fn ClientEffectWaitingOriginal::pending_index_original(
  self : Self,
) -> ClientCheckpointPendingOriginal? {
  let checkpoint = self.checkpoint
  client_checkpoint_pending_run_targets(
    self.run.request,
    self.run.definition,
    checkpoint.artifact,
  ).map(targets => {
    scope: client_request_authority_scope_cid(self.run.request),
    persisted_at: checkpoint.updated_at,
    checkpoint: checkpoint.artifact,
    request_id: None,
    prepared_invocation_cid: None,
    cancelled: false,
    targets,
  })
}

///|
fn write_client_run_checkpoint_summary(
  artifact : @checkpoint.SealedCheckpoint,
  writer : @encode.Writer,
  prepared_invocation_cid : String?,
) -> Bool raise {
  match (artifact.checkpoint.kind, artifact.checkpoint.phase) {
    (EffectSet, Commit)
    | (ModelInvocation, Preflight)
    | (ReadAccess, Preflight) =>
      write_client_checkpoint_summary(
        artifact,
        writer,
        None,
        prepared_invocation_cid,
      )
    _ => return false
  }
}

///|
fn write_client_checkpoint_summary(
  artifact : @checkpoint.SealedCheckpoint,
  writer : @encode.Writer,
  request_id : String?,
  prepared_invocation_cid : String?,
) -> Bool raise {
  let checkpoint = artifact.checkpoint
  let model_bound = match (checkpoint.kind, prepared_invocation_cid) {
    (ModelInvocation, Some(cid)) => valid_client_request_cid(cid)
    (ModelInvocation, None) | (_, Some(_)) => false
    (_, None) => true
  }
  guard model_bound else { return false }
  @encode.begin_object(writer)
  @encode.key(writer, "checkpointId")
  @encode.string_value(writer, checkpoint.checkpoint_id)
  @encode.key(writer, "checkpointCid")
  @encode.string_value(writer, artifact.checkpoint_cid)
  @encode.key(writer, "kind")
  @encode.string_value(
    writer,
    @checkpoint.checkpoint_kind_token(checkpoint.kind),
  )
  @encode.key(writer, "phase")
  @encode.string_value(
    writer,
    match checkpoint.phase {
      Commit => "commit"
      Preflight => "preflight"
    },
  )
  @encode.key(writer, "subject")
  @encode.begin_object(writer)
  @encode.key(writer, "kind")
  match (checkpoint.subject, request_id) {
    (RunUnit(run_id~, run_definition_cid~, ..), None) => {
      @encode.string_value(writer, "run_unit")
      @encode.key(writer, "runId")
      @encode.string_value(writer, run_id)
      @encode.key(writer, "runDefinitionCid")
      @encode.string_value(writer, run_definition_cid)
    }
    (PrepareAttempt(prepare_attempt_id~), Some(request)) => {
      @encode.string_value(writer, "prepare_attempt")
      @encode.key(writer, "prepareAttemptId")
      @encode.string_value(writer, prepare_attempt_id)
      @encode.key(writer, "requestId")
      @encode.string_value(writer, request)
    }
    _ => return false
  }
  @encode.end_object(writer)
  @encode.key(writer, "requiredArtifact")
  @encode.begin_object(writer)
  @encode.key(writer, "type")
  @encode.string_value(
    writer,
    @checkpoint.checkpoint_artifact_type(checkpoint.kind),
  )
  @encode.key(writer, "cid")
  @encode.string_value(writer, checkpoint.required_artifact_cid)
  @encode.end_object(writer)
  @encode.key(writer, "reviewProjectionCid")
  @encode.string_value(writer, checkpoint.review_projection_cid)
  @encode.key(writer, "requirements")
  @encode.begin_array(writer)
  for requirement in checkpoint.requirements {
    @encode.string_value(
      writer,
      @checkpoint.checkpoint_requirement_token(requirement),
    )
  }
  @encode.end_array(writer)
  @encode.key(writer, "createdAt")
  @encode.string_value(writer, checkpoint.created_at)
  @encode.key(writer, "expiresAt")
  @encode.string_value(writer, checkpoint.expires_at)
  @encode.key(writer, "humanSummary")
  @encode.string_value(writer, checkpoint.human_summary)
  if prepared_invocation_cid is Some(cid) {
    @encode.key(writer, "preparedInvocationCid")
    @encode.string_value(writer, cid)
  }
  @encode.end_object(writer)
  true
}

///|
pub struct ClientEffectClosedOriginal {
  request : ClientRequestIdentity
  current : (
    ClientJournalPhysicalRow,
    (ClientRunJournalEncoding, String?, String?),
  )?
  checkpoint : ClientCheckpointJournalRecord
  companion : Bool
  approval : @checkpoint.ResumedApproval?
}

///|
pub(all) enum ClientEffectCheckpointOriginal {
  PendingEffect(ClientEffectWaitingOriginal)
  ClosedEffect(ClientEffectClosedOriginal)
}

///|
/// The ID locator remains after closure so a signed repeat addresses its
/// original answer even after the pending order entry has been removed.
pub fn[E] read_client_effect_checkpoint_original(
  namespace_id : String,
  authority_scope_cid : String,
  store_binding : String,
  locator : ClientJournalPhysicalRow,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  decode_run : (ClientJournalPhysicalRow) -> Result[
    (ClientRunJournalEncoding, String?, String?, Bool),
    E,
  ],
  custody_lost : E,
  fund : (Int32, Int32, Int32) -> Result[Unit, E],
  waiting_binding : ClientEffectWaitingBinding,
  fund_material_read~ : ((Int64) -> Result[Unit, E])? = None,
  before_submission~ : ((ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
) -> Result[ClientEffectCheckpointOriginal?, E] {
  read_checkpoint_owner(
    namespace_id, authority_scope_cid, locator, read, decode_run, custody_lost, fund,
    before_submission,
  ).bind(selected => {
    guard selected is Some(RunOwner(location, row, decoded)) else {
      return Ok(None)
    }
    read_selected_effect_checkpoint(
      namespace_id,
      authority_scope_cid,
      store_binding,
      locator,
      location,
      row,
      decoded,
      read,
      custody_lost,
      fund,
      waiting_binding,
      fund_material_read~,
      before_submission~,
    )
  })
}

///|
priv enum ClientCheckpointOwner {
  RunOwner(
    ClientCheckpointLocator,
    ClientJournalPhysicalRow,
    (ClientRunJournalEncoding, String?, String?, Bool),
  )
  PreparationOwner(ClientPreparationOriginal)
}

///|
/// Both index lookups select their owner from the checked record. No public
/// ID prefix or submitted subject is sufficient to choose a Preparation.
fn[E] read_checkpoint_owner(
  namespace_id : String,
  authority_scope_cid : String,
  locator : ClientJournalPhysicalRow,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  decode_run : (ClientJournalPhysicalRow) -> Result[
    (ClientRunJournalEncoding, String?, String?, Bool),
    E,
  ],
  custody_lost : E,
  fund : (Int32, Int32, Int32) -> Result[Unit, E],
  before_submission : ((ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])?,
) -> Result[ClientCheckpointOwner?, E] {
  guard !locator.body.is_empty() &&
    locator.body.length() <= CLIENT_CHECKPOINT_LOCATOR_BYTES else {
    return Err(custody_lost)
  }
  match fund(locator.body.length(), 4096, 64) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard decode_client_checkpoint_locator(locator) is Ok(location) else {
    return Err(custody_lost)
  }
  let { request, waiting_revision, .. } = location
  let authority = client_request_authority_scope_cid(request)
  guard authority == authority_scope_cid else { return Ok(None) }
  if location.state is PreparationCheckpointLocator(_) {
    return location
      .read_preparation_original(
        namespace_id,
        authority_scope_cid,
        locator,
        read,
        custody_lost,
        fund,
        before_submission~,
      )
      .map(original => original.map(value => PreparationOwner(value)))
  }
  let scope = client_request_scope_cid(request)
  let row = match read("client_runs", scope) {
    Ok(Some(row)) if row.key == scope && row.revision >= waiting_revision => row
    Ok(_) => return Err(custody_lost)
    Err(issue) => return Err(issue)
  }
  let decoded = match decode_run(row) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok(Some(RunOwner(location, row, decoded)))
}

///|
fn[E] read_selected_effect_checkpoint(
  namespace_id : String,
  authority_scope_cid : String,
  store_binding : String,
  locator : ClientJournalPhysicalRow,
  location : ClientCheckpointLocator,
  row : ClientJournalPhysicalRow,
  decoded : (ClientRunJournalEncoding, String?, String?, Bool),
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
  fund : (Int32, Int32, Int32) -> Result[Unit, E],
  waiting_binding : ClientEffectWaitingBinding,
  fund_material_read~ : ((Int64) -> Result[Unit, E])? = None,
  before_submission~ : ((ClientSubmittedJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
  kind~ : @checkpoint.CheckpointKind = @checkpoint.EffectSet,
  expired_review_marker~ : ((@checkpoint.SealedCheckpoint) -> Bool)? = None,
) -> Result[ClientEffectCheckpointOriginal?, E] {
  let { request, waiting_revision, state, .. } = location
  let (run, _, _, compact_run) = decoded
  guard client_request_identity_relation(request, run.request) == SameRequest &&
    @publication.run_definition_namespace(run.definition) == Some(namespace_id) &&
    run.publication_binding == Some(store_binding) &&
    run.dispatch_reserved &&
    run.physical_start_claimed &&
    run.effect_material_originals is Some(_) else {
    return Err(custody_lost)
  }
  if state is ActiveCheckpointLocator && row.revision == waiting_revision {
    return read_active_effect_waiting(
      namespace_id,
      authority_scope_cid,
      store_binding,
      locator,
      row,
      run,
      read,
      custody_lost,
      fund,
      waiting_binding,
      companion=kind == @checkpoint.EffectSet && compact_run,
      fund_material_read~,
      before_submission~,
      kind~,
    ).map(original => Some(PendingEffect(original)))
  }
  read_closed_client_checkpoint(
    locator,
    location,
    row,
    decoded,
    read,
    custody_lost,
    fund,
    waiting_binding,
    kind,
    expired_review_marker~,
  ).map(original => {
    let (checkpoint, approval, current, companion) = original
    Some(ClosedEffect({ request, current, checkpoint, companion, approval, }))
  })
}

///|
fn[E] read_closed_client_checkpoint(
  locator : ClientJournalPhysicalRow,
  location : ClientCheckpointLocator,
  row : ClientJournalPhysicalRow,
  decoded : (ClientRunJournalEncoding, String?, String?, Bool),
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
  fund : (Int32, Int32, Int32) -> Result[Unit, E],
  waiting_binding : ClientEffectWaitingBinding,
  kind : @checkpoint.CheckpointKind,
  expired_review_marker~ : ((@checkpoint.SealedCheckpoint) -> Bool)? = None,
) -> Result[
  (
    ClientCheckpointJournalRecord,
    @checkpoint.ResumedApproval?,
    (ClientJournalPhysicalRow, (ClientRunJournalEncoding, String?, String?))?,
    Bool,
  ),
  E,
] {
  let { checkpoint_id: id, checkpoint_cid: cid, waiting_revision, state, .. } = location
  let (run, policy, observation, compact_run) = decoded
  let scope = row.key
  let (checkpoint_wire, current) = match state {
    ActiveCheckpointLocator =>
      (run.checkpoint, Some((row, (run, policy, observation))))
    ArchivedCheckpointLocator(_) | CheckpointArchiveReference(_) =>
      match read_client_checkpoint_archive(location, read, fund, custody_lost) {
        Ok(wire) => (Some(wire), None)
        Err(issue) => return Err(issue)
      }
    PreparationCheckpointLocator(_) => return Err(custody_lost)
  }
  guard checkpoint_wire is Some(checkpoint_wire) &&
    checkpoint_wire.length() > 0 &&
    checkpoint_wire.length() <= 262144 else {
    return Err(custody_lost)
  }
  match fund(checkpoint_wire.length() * 3, 4096, 64) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let companion = kind == @checkpoint.EffectSet &&
    current is Some(_) &&
    compact_run
  let limits = client_effect_ledger_wire_limits()
  let load_entry = if companion {
    Some(client_effect_checkpoint_entry_reader(scope, read, fund, custody_lost))
  } else {
    None
  }
  let (checkpoint, approval) = match
    decode_client_checkpoint_journal_row_in_format(
      checkpoint_wire,
      run.definition,
      limits,
      custody_lost,
      load_entry,
      expired_review_marker~,
      cancelled_review=if current is Some(_) {
        Some(() => {
          confirm_client_unanswered_review_cancellation(
            run,
            row.revision,
            read,
            custody_lost,
          )
        })
      } else {
        None
      },
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard checkpoint.artifact.checkpoint.kind == kind &&
    checkpoint.state.status != @publication.WaitingCheckpoint &&
    !((companion || (kind != @checkpoint.EffectSet && current is Some(_))) &&
    (
      checkpoint.is_unapproved_cancellation() ||
      (
        companion &&
        approval is Some(_) &&
        checkpoint.state.status == @publication.Cancelled
      )
    ) &&
    !run.cancellation_requested()) &&
    (match waiting_binding {
      ExactResumeBinding(expected) => expected == checkpoint.binding
      NativeWaitingScope | ConfiguredMetadata => true
    }) &&
    checkpoint.artifact.checkpoint_cid == cid &&
    checkpoint.artifact.checkpoint.checkpoint_id == id else {
    return Err(custody_lost)
  }
  if current is Some(_) &&
    client_checkpoint_locator_body(
      run.request,
      checkpoint.artifact,
      waiting_revision,
    ) !=
    Ok(locator.body) {
    return Err(custody_lost)
  }
  Ok((checkpoint, approval, current, companion))
}

///|
/// Emit a bounded metadata page using the caller's same adopted Read. Index
/// ordering only chooses candidates. Every disclosed item joins the physical
/// locator, original Submission, Run, scope, Store and waiting checkpoint.
pub fn[E] write_client_waiting_effect_checkpoint_page(
  writer : @encode.Writer,
  namespace_id : String,
  authority_scope_cid : String,
  store_binding : String,
  after : String,
  limit : Int32,
  checkpoint_id : String?,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  scan_after : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  decode_run : (ClientJournalPhysicalRow) -> Result[
    (ClientRunJournalEncoding, String?, String?, Bool),
    E,
  ],
  custody_lost : E,
  fund : (Int32, Int32, Int32) -> Result[Unit, E],
) -> Result[Unit, E] {
  if limit < 1 ||
    limit > 100 ||
    after.length() > 512 ||
    (
      checkpoint_id is Some(id) &&
      (id.is_empty() || id.length() > 512 || !after.is_empty() || limit != 1)
    ) {
    return Err(custody_lost)
  }
  let table = "client_checkpoint_id_index"
  let mut cursor = after
  let mut next = None
  try {
    @encode.begin_object(writer)
    @encode.key(writer, "items")
    @encode.begin_array(writer)
    let mut emitted = 0
    let mut ended = false
    for index in 0..<=1024 {
      let row = match checkpoint_id {
        Some(id) => {
          if index > 0 {
            ended = true
            break
          }
          read(table, client_checkpoint_locator_key(authority_scope_cid, id))
        }
        None => scan_after(table, cursor)
      }
      let original = match row {
        Ok(Some(row)) => row
        Ok(None) => {
          ended = true
          break
        }
        Err(issue) => return Err(issue)
      }
      if index == 1024 ||
        (checkpoint_id is None && original.key.lexical_compare(cursor) <= 0) {
        return Err(custody_lost)
      }
      let selected = match
        read_client_effect_checkpoint_original(
          namespace_id,
          authority_scope_cid,
          store_binding,
          original,
          read,
          decode_run,
          custody_lost,
          fund,
          NativeWaitingScope,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      if selected is Some(PendingEffect(pending)) {
        if emitted == limit {
          next = Some(cursor)
          ended = true
          break
        }
        if checkpoint_id is Some(id) &&
          pending.checkpoint.artifact.checkpoint.checkpoint_id != id {
          return Err(custody_lost)
        }
        if !pending.write_summary(writer) {
          return Err(custody_lost)
        }
        emitted += 1
      }
      cursor = original.key
    }
    if !ended {
      return Err(custody_lost)
    }
    @encode.end_array(writer)
    if next is Some(key) {
      @encode.key(writer, "next")
      @encode.string_value(writer, key)
    }
    @encode.end_object(writer)
    Ok(())
  } catch {
    _ => Err(custody_lost)
  }
}

///|
/// A review request supplies the checkpoint artifact CID. The physical
/// locator inventory chooses the candidate; the full waiting Run join
/// authenticates the selected locator before any holding is opened.
pub fn[E] select_client_waiting_effect_checkpoint_cid(
  namespace_id : String,
  authority_scope_cid : String,
  store_binding : String,
  selected_cid : String,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  scan_after : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  decode_run : (ClientJournalPhysicalRow) -> Result[ClientRunJournalEncoding, E],
  custody_lost : E,
  fund : (Int32, Int32, Int32) -> Result[Unit, E],
) -> Result[ClientEffectWaitingOriginal?, E] {
  if !valid_client_request_cid(selected_cid) {
    return Err(custody_lost)
  }
  let mut after = ""
  for _ in 0..<1024 {
    let row = match scan_after("client_checkpoint_id_index", after) {
      Ok(None) => return Ok(None)
      Ok(Some(row)) => row
      Err(issue) => return Err(issue)
    }
    guard row.key > after &&
      !row.body.is_empty() &&
      row.body.length() <= CLIENT_CHECKPOINT_LOCATOR_BYTES else {
      return Err(custody_lost)
    }
    match fund(row.body.length(), 4096, 64) {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
    guard decode_client_checkpoint_locator(row)
      is Ok({ request, checkpoint_cid: cid, state, .. }) else {
      return Err(custody_lost)
    }
    let scope = client_request_authority_scope_cid(request)
    if scope == authority_scope_cid &&
      cid == selected_cid &&
      state is ActiveCheckpointLocator {
      return read_client_waiting_effect_checkpoint_locator(
        namespace_id, authority_scope_cid, store_binding, row, read, decode_run,
        custody_lost, fund,
      ).map(original => Some(original))
    }
    after = row.key
  }
  Err(custody_lost)
}
