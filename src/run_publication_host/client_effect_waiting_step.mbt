///|
pub(all) enum ClientEffectWaitingStepIssue {
  NotCurrent
  ForeignOriginal
  Checkpoint(ClientEffectCheckpointBindingIssue)
  Waiting(ClientWaitingCheckpointRecordIssue)
  Encoding(ClientJournalEncodingIssue)
}

///|
/// The compare/exchange of the claimed Run and its companions belongs to
/// the caller's original transaction. These bytes claim no COMMIT.
pub struct ClientEffectWaitingStep {
  before : ClientJournalPhysicalRow
  body : Bytes
  witness : ClientJournalPhysicalRow
  locator : ClientJournalPhysicalRow
  pending : ClientJournalPhysicalMutation
  prepared : Array[@effect.EffectLedgerEntry]
  record : ClientCheckpointJournalRecord
}

///|
/// Prepare waiting only after the caller has confirmed the original private
/// Store custody and reobserved this exact claimed Run under current. The
/// caller funds the Checkpoint, locator and witness codecs in that frame;
/// independently quote the original Run decode and successor encoder.
pub fn prepare_client_effect_waiting_step(
  materials : ClientEffectRunMaterials,
  original : ClientEffectRunJournalAppend,
  claim : ClientEffectFirstStartStep,
  before : ClientJournalPhysicalRow,
  original_checkpoint : @checkpoint.SealedCheckpoint,
  persisted : @checkpoint.PersistedCheckpoint,
  store : (String, String, UInt64, UInt64),
  updated_at : String,
  current_authorization : Bool,
  before_decode~ : ((ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
  before_checkpoint~ : (() -> Bool)? = None,
  before_encode~ : ((Int32, Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ])? = None,
) -> Result[ClientEffectWaitingStep, ClientEffectWaitingStepIssue] {
  if !current_authorization {
    return Err(NotCurrent)
  }
  guard !claim.dispatch &&
    physical_equal(persisted.artifact, original_checkpoint) &&
    physical_equal(original, claim.original) &&
    materials.request is Some(request) &&
    confirm_client_effect_first_start_step(claim, before) &&
    @publication.run_definition_namespace(materials.run_definition) ==
    Some(store.0) &&
    client_publication_store_binding_body(store.0, store.1, store.2, store.3)
    is Ok(binding) else {
    return Err(ForeignOriginal)
  }
  let resume_binding : @checkpoint.ResumeBinding = {
    authorization_context_cid: client_request_authority_scope_cid(request),
    environment_binding_cid: prepared_client_effect_computation_environment_cid(
      materials.prepared,
    ),
  }
  prepare_claimed_effect_waiting(
    request,
    materials,
    before,
    original_checkpoint,
    binding,
    resume_binding,
    updated_at,
    None,
    [],
    before_decode,
    before_checkpoint,
    before_encode,
  )
}

///|
/// Use the exact successor and materials the original physical start already
/// constructed. The returned Write compares that successor before mutation.
pub fn ClientLocalNodeValuesStartStep::prepare_effect_waiting(
  self : Self,
  checkpoint : @checkpoint.SealedCheckpoint,
  resume_binding : @checkpoint.ResumeBinding,
  updated_at : String,
  effect_authorization~ : ClientEffectCheckpointAuthorization? = None,
  claims~ : FixedArray[ClientEffectDispatchClaim] = [],
  before_decode~ : ((ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])? = None,
  before_checkpoint~ : (() -> Bool)? = None,
  before_encode~ : ((Int32, Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ])? = None,
) -> Result[ClientEffectWaitingStep, ClientEffectWaitingStepIssue] {
  guard self.pending.companion is Effect(materials) &&
    self.claimed_effect_row() is Some(row) else {
    return Err(ForeignOriginal)
  }
  prepare_claimed_effect_waiting(
    self.pending.request,
    materials,
    row,
    checkpoint,
    self.pending.publication.body,
    resume_binding,
    updated_at,
    effect_authorization,
    claims,
    before_decode,
    before_checkpoint,
    before_encode,
  )
}

///|
fn ClientLocalNodeValuesStartStep::claimed_effect_row(
  self : Self,
) -> ClientJournalPhysicalRow? {
  if !self.physical {
    return None
  }
  Some({
    key: self.before.key,
    revision: self.before.revision + 1L,
    body: self.body,
  })
}

///|
/// Borrow the exact Run row established by this Effect's physical start.
pub fn ClientLocalNodeValuesStartStep::effect_source_capture_original(
  self : Self,
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
) -> ClientJournalPhysicalRow? {
  guard self.pending.companion is Effect(_) &&
    client_request_identity_relation(request, self.pending.request)
    is SameRequest &&
    @publication.publication_contract_identity(definition) ==
    @publication.publication_contract_identity(self.pending.definition) else {
    return None
  }
  self.claimed_effect_row()
}

///|
fn read_claimed_effect_waiting_run(
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
  before : ClientJournalPhysicalRow,
  binding : String,
  before_decode : ((ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])?,
) -> Result[
  (ClientRunJournalEncoding, String?, String?),
  ClientEffectWaitingStepIssue,
] {
  let (run, policy, observation) = match
    decode_client_run_journal_row_with_retained_identity(
      before.body,
      request,
      definition,
      require_retained_identity=true,
      before_construction=before_decode,
    ) {
    Ok(value) => value
    Err(_) => return Err(ForeignOriginal)
  }
  guard run.dispatch_reserved &&
    run.physical_start_claimed &&
    !run.cancellation_requested() &&
    run.checkpoint is None &&
    run.effect_material_originals is Some(_) &&
    (
      run.publication_binding is None ||
      run.publication_binding == Some(binding)
    ) else {
    return Err(ForeignOriginal)
  }
  Ok((run, policy, observation))
}

///|
fn client_effect_waiting_result_names(
  prepared : PreparedClientEffectComputation,
) -> Array[String]? {
  let count = prepared_client_effect_result_count(prepared)
  let declared_results = Array(capacity=count)
  for index in 0..<count {
    guard prepared_client_effect_result_name(prepared, index) is Some(name) else {
      return None
    }
    declared_results.push(name)
  }
  Some(declared_results)
}

///|
fn encode_claimed_waiting_run(
  run : ClientRunJournalEncoding,
  policy : String?,
  observation : String?,
  checkpoint_wire : String,
  binding : String,
  companion : Bool,
  ledger_bytes : Int32,
  before_encode : ((Int32, Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ])?,
) -> Result[Bytes, ClientEffectWaitingStepIssue] {
  match
    client_run_journal_row_body(
      {
        ..run,
        checkpoint: Some(checkpoint_wire),
        publication_binding: Some(binding),
      },
      local_run_policy_originals=policy,
      run_observation_originals=observation,
      checkpoint_companion=companion,
      measure_construction=companion || before_encode is Some(_),
      before_construction=before_encode.map(fund => {
        (bytes, nodes, depth) => {
          fund(bytes, nodes, depth, checkpoint_wire.length() + ledger_bytes)
        }
      }),
    ) {
    Ok(value) if companion && value.length() > CLIENT_RUN_JOURNAL_BODY_BYTES =>
      Err(Encoding(CapacityExceeded))
    Ok(value) => Ok(value)
    Err(issue) => Err(Encoding(issue))
  }
}

///|
/// Select the read wait before computing the Effect. Its Write contains only
/// the original Run and the two existing Checkpoint indexes.
pub fn ClientLocalNodeValuesStartStep::prepare_effect_read_waiting(
  self : Self,
  artifact : @checkpoint.SealedCheckpoint,
  authorization : ClientEffectCheckpointAuthorization,
  resume_binding : @checkpoint.ResumeBinding,
  at : String,
  before_decode : (ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ],
  before_encode : (Int32, Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ],
  review? : String,
) -> Result[
  (ClientJournalPhysicalWritePlan, ClientCheckpointJournalRecord),
  ClientEffectWaitingStepIssue,
] {
  guard self.pending.companion is Effect(materials) &&
    self.claimed_effect_row() is Some(before) else {
    return Err(ForeignOriginal)
  }
  let request = self.pending.request
  let definition = materials.run_definition
  let binding = self.pending.publication.body
  guard read_claimed_effect_waiting_run(
      request,
      definition,
      before,
      binding,
      Some(before_decode),
    )
    is Ok((run, policy, observation)) else {
    return Err(ForeignOriginal)
  }
  guard artifact.checkpoint.kind == @checkpoint.ReadAccess &&
    artifact.checkpoint.phase == @checkpoint.Preflight else {
    return Err(Checkpoint(UnsupportedReview))
  }
  if is_source_read_checkpoint_id(artifact.checkpoint.checkpoint_id) {
    let limits = client_checkpoint_journal_limits()
    guard review is Some(review) &&
      @scalar.admit_utf8_length(review, limits.max_wire_bytes) is Ok(bytes) &&
      before_encode(0, bytes.min(limits.max_nodes), limits.max_depth, 4 * bytes)
      is Ok(_) else {
      return Err(Encoding(CapacityExceeded))
    }
    guard matches_client_effect_source_read_review(
      request, materials, artifact, authorization, review,
    ) else {
      return Err(Checkpoint(ForeignSubject))
    }
  } else {
    match
      validate_client_effect_checkpoint_subject(
        materials.allowed,
        definition,
        artifact,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(Checkpoint(issue))
    }
  }
  match
    validate_client_effect_checkpoint_lifetime(
      materials.allowed,
      definition,
      artifact,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Checkpoint(issue))
  }
  guard client_effect_waiting_result_names(materials.prepared)
    is Some(declared_results) else {
    return Err(ForeignOriginal)
  }
  let (checkpoint, wire) = match
    stage_client_waiting_checkpoint_record(
      definition,
      artifact,
      declared_results,
      [],
      resume_binding,
      at,
      client_checkpoint_journal_limits(),
      effect_authorization=Some(authorization),
    ) {
    Ok(waiting) => waiting
    Err(issue) => return Err(Waiting(issue))
  }
  let body = match
    encode_claimed_waiting_run(
      run,
      policy,
      observation,
      wire,
      binding,
      false,
      0,
      Some(before_encode),
    ) {
    Ok(body) => body
    Err(issue) => return Err(issue)
  }
  if body.length() > CLIENT_RUN_JOURNAL_BODY_BYTES {
    return Err(Encoding(CapacityExceeded))
  }
  guard client_waiting_checkpoint_indexes(
      request,
      definition,
      artifact,
      before.revision + 1L,
      at,
    )
    is Ok((locator, pending)) else {
    return Err(ForeignOriginal)
  }
  Ok(
    (
      client_waiting_checkpoint_write_plan(
        before,
        body,
        locator,
        pending,
        None,
        [],
      ),
      checkpoint,
    ),
  )
}

///|
/// A Source review retains the Source's scope and occurrence. The Effect
/// compilation supplies the parent unit, and no Target unit grants access.
fn matches_client_effect_source_read_review(
  request : ClientRequestIdentity,
  materials : ClientEffectRunMaterials,
  artifact : @checkpoint.SealedCheckpoint,
  authorization : ClientEffectCheckpointAuthorization,
  wire : String,
) -> Bool {
  let checkpoint = artifact.checkpoint
  let definition = materials.run_definition
  let limits = client_checkpoint_journal_limits()
  guard source_read_identity_matches(artifact) &&
    checkpoint.subject
    is @checkpoint.RunUnit(run_id~, unit_id~, run_definition_cid~) &&
    @publication.run_definition_run_id(definition) is Ok(actual_run_id) &&
    run_id == actual_run_id &&
    run_definition_cid == @publication.publication_contract_identity(definition) &&
    requested_effect_stop_value(wire, limits) is Ok(review) &&
    @canonical.object_field(review, "configuration_cid")
    is Some(String(configuration)) &&
    authorization.configuration_cid == Some(configuration) &&
    @canonical.object_field(review, "scope") is Some(scope) &&
    @canonical.object_field(scope, "version")
    is Some(String("actql-effect-source-read-scope/0.1")) &&
    @canonical.object_field(scope, "run_definition_cid")
    is Some(String(scope_definition)) &&
    scope_definition == run_definition_cid &&
    @canonical.object_field(scope, "authority_scope_cid")
    is Some(String(authority_scope)) &&
    authority_scope == client_request_authority_scope_cid(request) &&
    @canonical.object_field(scope, "unit_id") is Some(String(scope_unit)) &&
    scope_unit == unit_id &&
    @canonical.object_field(scope, "occurrence") is Some(occurrence) &&
    @canonical.object_field(occurrence, "task") is Some(Number(task)) &&
    task >= 0.0 &&
    task <= 2147483647.0 &&
    task == task.to_int().to_double() &&
    unit_id ==
    client_effect_compilation_unit_id(materials.compilation) +
    "-source-" +
    task.to_int().to_string() else {
    return false
  }
  (@canonical.cid_value(
    scope,
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ) ==
  checkpoint.required_artifact_cid) catch {
    _ => false
  }
}

///|
fn prepare_claimed_effect_waiting(
  request : ClientRequestIdentity,
  materials : ClientEffectRunMaterials,
  before : ClientJournalPhysicalRow,
  original_checkpoint : @checkpoint.SealedCheckpoint,
  binding : String,
  resume_binding : @checkpoint.ResumeBinding,
  updated_at : String,
  effect_authorization : ClientEffectCheckpointAuthorization?,
  claims : FixedArray[ClientEffectDispatchClaim],
  before_decode : ((ClientRunJournalConstruction) -> Result[
    Unit,
    ClientJournalDecodingIssue,
  ])?,
  before_checkpoint : (() -> Bool)?,
  before_encode : ((Int32, Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ])?,
) -> Result[ClientEffectWaitingStep, ClientEffectWaitingStepIssue] {
  let definition = materials.run_definition
  guard read_claimed_effect_waiting_run(
      request, definition, before, binding, before_decode,
    )
    is Ok((run, policy, observation)) else {
    return Err(ForeignOriginal)
  }
  stage_claimed_effect_waiting(
    request, materials, before, run, policy, observation, original_checkpoint, binding,
    resume_binding, updated_at, effect_authorization, claims, before_checkpoint,
    before_encode,
  )
}

///|
fn stage_claimed_effect_waiting(
  request : ClientRequestIdentity,
  materials : ClientEffectRunMaterials,
  before : ClientJournalPhysicalRow,
  run : ClientRunJournalEncoding,
  policy : String?,
  observation : String?,
  original_checkpoint : @checkpoint.SealedCheckpoint,
  binding : String,
  resume_binding : @checkpoint.ResumeBinding,
  updated_at : String,
  effect_authorization : ClientEffectCheckpointAuthorization?,
  claims : FixedArray[ClientEffectDispatchClaim],
  before_checkpoint : (() -> Bool)?,
  before_encode : ((Int32, Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ])?,
) -> Result[ClientEffectWaitingStep, ClientEffectWaitingStepIssue] {
  let definition = materials.run_definition
  let requirements = [@checkpoint.EffectScopeApproved]
  if effect_authorization is Some(gate) &&
    gate.requested_claims.contains(@checkpoint.PartialApplicationAccepted) {
    requirements.push(@checkpoint.PartialApplicationAccepted)
  }
  match
    validate_client_effect_review_checkpoint_subject(
      materials.allowed,
      definition,
      original_checkpoint,
      requirements~,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Checkpoint(issue))
  }
  guard client_effect_waiting_result_names(materials.prepared)
    is Some(declared_results) else {
    return Err(ForeignOriginal)
  }
  if before_checkpoint is Some(fund) && !fund() {
    return Err(Encoding(CapacityExceeded))
  }
  let (entries, ledger_bytes) = match
    prepare_waiting_effect_entries(
      before.key,
      original_checkpoint.checkpoint.required_artifact_cid,
      claims,
      before_encode,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let companion = !entries.is_empty()
  let (checkpoint, checkpoint_wire) = match
    stage_client_waiting_checkpoint_record(
      definition,
      original_checkpoint,
      declared_results,
      [],
      resume_binding,
      updated_at,
      { max_wire_bytes: 65536, max_nodes: 128, max_depth: 16, },
      effect_authorization~,
      effect_ledger=entries,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Waiting(issue))
  }
  let body = match
    encode_claimed_waiting_run(
      run, policy, observation, checkpoint_wire, binding, companion, ledger_bytes,
      before_encode,
    ) {
    Ok(body) => body
    Err(issue) => return Err(issue)
  }
  guard client_effect_ledger_base_witness(request, definition, checkpoint)
    is Some(witness) &&
    client_waiting_checkpoint_indexes(
      request,
      definition,
      original_checkpoint,
      before.revision + 1L,
      updated_at,
    )
    is Ok((locator, pending)) else {
    return Err(ForeignOriginal)
  }
  Ok({
    before,
    body,
    witness: { key: before.key, revision: 0L, body: witness, },
    locator,
    pending,
    prepared: entries,
    record: checkpoint,
  })
}

///|
fn prepare_waiting_effect_entries(
  scope : String,
  preview : String,
  claims : FixedArray[ClientEffectDispatchClaim],
  fund : ((Int32, Int32, Int32, Int32) -> Result[
    Unit,
    ClientJournalEncodingIssue,
  ])?,
) -> Result[
  (Array[@effect.EffectLedgerEntry], Int32),
  ClientEffectWaitingStepIssue,
] {
  if claims.is_empty() {
    return Ok(([], 0))
  }
  if claims.length() > CLIENT_EFFECT_DISPATCH_RUN_ROWS {
    return Err(Encoding(CapacityExceeded))
  }
  let locators : Set[String] = Set([])
  let member_keys : Set[(String, String, String, String)] = Set([])
  let limits = client_effect_ledger_wire_limits()
  let mut bytes = 0
  let mut nodes = 0
  let mut depth = 0
  for claim in claims {
    // A dispatch key identifies a row in the Preview. Different Effect
    // members can share that row while owning separate ledger entries.
    let locator = claim.locator
    let member_key = (
      locator.program_id,
      locator.node_id,
      locator.effect_id,
      claim.key.cid,
    )
    guard claim.belongs_to(scope, preview) &&
      !locators.contains(locator.cid) &&
      !member_keys.contains(member_key) else {
      return Err(ForeignOriginal)
    }
    locators.insert(locator.cid)
    member_keys.insert(member_key)
    guard @effect.measure_prepared_effect_ledger_entry(
        claim.basis,
        limits.max_wire_bytes,
        limits.max_nodes,
        limits.max_depth,
      )
      is Ok((extent, count, nesting)) else {
      return Err(Encoding(CapacityExceeded))
    }
    // The physical key joins the Run, Checkpoint and entry CIDs.
    bytes += extent + 3 * 71 + 2
    nodes += count
    depth = Int32::max(depth, nesting)
  }
  if fund is Some(quote) && quote(bytes, nodes, depth, 0) is Err(issue) {
    return Err(Encoding(issue))
  }
  let entries = Array(capacity=claims.length())
  for claim in claims {
    guard @effect.issue_prepared_effect_ledger_entry(
        claim.basis,
        limits.max_wire_bytes,
        limits.max_nodes,
        limits.max_depth,
      )
      is Ok(entry) else {
      return Err(ForeignOriginal)
    }
    entries.push(entry)
  }
  Ok((entries, bytes))
}

///|
/// Project the original waiting view. The caller releases it after commit.
pub fn ClientEffectWaitingStep::receipt(
  self : Self,
) -> (String, String, @checkpoint.RunStateView) {
  let artifact = self.record.artifact
  (
    artifact.checkpoint_cid,
    artifact.checkpoint.checkpoint_id,
    self.record.state,
  )
}

///|
/// Stage the waiting Run, its Ledger witness, and both Checkpoint indexes in
/// the original physical Write.
pub fn ClientEffectWaitingStep::write_plan(
  self : Self,
) -> ClientJournalPhysicalWritePlan {
  let checkpoint = self.record.artifact.checkpoint_cid
  client_waiting_checkpoint_write_plan(
    self.before,
    self.body,
    self.locator,
    self.pending,
    Some((self.witness, checkpoint)),
    self.prepared,
  )
}

///|
fn client_waiting_checkpoint_write_plan(
  before : ClientJournalPhysicalRow,
  body : Bytes,
  locator : ClientJournalPhysicalRow,
  pending : ClientJournalPhysicalMutation,
  witness : (ClientJournalPhysicalRow, String)?,
  entries : Array[@effect.EffectLedgerEntry],
) -> ClientJournalPhysicalWritePlan {
  let run : ClientJournalPhysicalKey = {
    namespace_name: "client_runs",
    key: before.key,
  }
  let mutations : Array[ClientJournalPhysicalMutation] = [
    { target: run, expected_revision: Some(before.revision), body, },
    {
      target: {
        namespace_name: "client_checkpoint_id_index",
        key: locator.key,
      },
      expected_revision: None,
      body: locator.body,
    },
    pending,
  ]
  if witness is Some((row, checkpoint)) {
    mutations.insert(1, {
      target: { namespace_name: "client_effect_custody", key: row.key, },
      expected_revision: None,
      body: row.body,
    })
    for entry in entries {
      mutations.push(
        client_effect_ledger_entry_mutation(run.key, checkpoint, entry),
      )
    }
  }
  {
    guards: [{ namespace_name: run.namespace_name, row: before, }],
    exact_replacement: None,
    mutations: FixedArray::from_array(mutations),
  }
}

///|
/// The actual original successor Read must confirm all three keys, revisions
/// and complete bodies. A failed read retains its own error; equality is not
/// physical cleanup, permission to apply, or permission to repeat the CAS.
pub fn[E] confirm_client_effect_waiting_step(
  step : ClientEffectWaitingStep,
  read : (String, String) -> Result[ClientJournalPhysicalRow?, E],
  custody_lost : E,
) -> Result[Unit, E] {
  let run : ClientJournalPhysicalRow = {
    key: step.before.key,
    revision: step.before.revision + 1L,
    body: step.body,
  }
  for
    (table, expected) in [
      ("client_runs", run),
      ("client_effect_custody", step.witness),
      ("client_checkpoint_id_index", step.locator),
    ] {
    match read(table, expected.key) {
      Err(issue) => return Err(issue)
      Ok(Some(actual)) if actual.key == expected.key &&
        actual.revision == expected.revision &&
        actual.body == expected.body => ()
      Ok(_) => return Err(custody_lost)
    }
  }
  Ok(())
}
