///|
#derive(Eq, Debug)
pub(all) enum ClientEffectResultImportIssue {
  ForeignInput
  ForeignArtifact
  ForeignManifest
  ForeignInterface
  Encoding
}

///|
/// Semantic observation issued from an actual retained input. Current Run
/// authority is checked separately and is not part of this semantic body.
struct ClientEffectResultImportObservation {
  owner : PreparedClientEffectComputation
  custody : ClientEffectLocalArtifactCustody
  captured : @strategy.CapturedEffectResultImport
  manifest : ClientEffectLocalManifest
  artifact : ClientEffectLocalResultArtifact
  cid : String
  wire : String
}

///|
fn emit_client_effect_result_import(
  writer : @encode.Writer,
  consumer : String,
  input_name : String,
  interface : String,
  manifest : String,
  artifact : String,
  self_cid : String?,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  @encode.key(writer, "consumer_unit_definition_cid")
  @encode.string_value(writer, consumer)
  @encode.key(writer, "import_interface_cid")
  @encode.string_value(writer, interface)
  @encode.key(writer, "input_name")
  @encode.string_value(writer, input_name)
  @encode.key(writer, "producer_local_manifest_cid")
  @encode.string_value(writer, manifest)
  @encode.key(writer, "result_artifact_cid")
  @encode.string_value(writer, artifact)
  if self_cid is Some(cid) {
    @encode.key(writer, "self_cid")
    @encode.string_value(writer, cid)
  }
  @encode.key(writer, "version")
  @encode.string_value(writer, "actql-result-import-observation/0.1")
  @encode.end_object(writer)
}

///|
pub fn issue_client_effect_result_import_observation(
  owner : PreparedClientEffectComputation,
  inputs : @strategy.CapturedEffectInputs,
  captured : @strategy.CapturedEffectResultImport,
  manifest : ClientEffectLocalManifest,
  artifact : ClientEffectLocalResultArtifact,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_body~ : ((String, @encode.EncodingConstructionGeometry) -> Bool)? = None,
) -> Result[ClientEffectResultImportObservation, ClientEffectResultImportIssue] {
  issue_original_effect_result_import_observation(
    owner,
    EffectInputs(inputs),
    captured,
    manifest,
    artifact,
    max_wire_bytes,
    max_nodes,
    max_depth,
    before_body,
  )
}

///|
fn check_effect_result_import_current(
  custody : ClientEffectLocalArtifactCustody,
  captured : @strategy.CapturedEffectResultImport,
  artifact : ClientEffectLocalResultArtifact,
) -> Result[Unit, ClientEffectResultImportIssue] {
  match custody {
    EffectInputs(inputs) => {
      guard @strategy.captured_effect_result_import_matches(
        captured,
        inputs,
        @strategy.captured_effect_result_import_consumer(captured),
        @strategy.captured_effect_result_import_producer(captured),
      ) else {
        return Err(ForeignInput)
      }
      guard client_effect_local_artifact_matches_inputs(artifact, inputs) else {
        return Err(ForeignArtifact)
      }
      Ok(())
    }
    AcquiredUnit(consumer) => {
      guard @strategy.captured_effect_result_import_local_unit_producer(
          captured, consumer,
        )
        is Some(original) else {
        return Err(ForeignInput)
      }
      guard artifact.custody is AcquiredUnit(producer) &&
        physical_equal(producer, original) else {
        return Err(ForeignArtifact)
      }
      Ok(())
    }
  }
}

///|
fn effect_result_import_custody_matches(
  left : ClientEffectLocalArtifactCustody,
  right : ClientEffectLocalArtifactCustody,
  owner : PreparedClientEffectComputation,
) -> Bool {
  match (left, right) {
    (EffectInputs(a), EffectInputs(b)) =>
      physical_equal(a, b) &&
      @strategy.captured_effect_inputs_match_computation(a, owner.graph)
    (AcquiredUnit(a), AcquiredUnit(b)) =>
      physical_equal(a, b) &&
      @strategy.captured_effect_local_unit_inputs_match_computation(
        a,
        owner.graph,
      )
    _ => false
  }
}

///|
fn issue_original_effect_result_import_observation(
  owner : PreparedClientEffectComputation,
  custody : ClientEffectLocalArtifactCustody,
  captured : @strategy.CapturedEffectResultImport,
  manifest : ClientEffectLocalManifest,
  artifact : ClientEffectLocalResultArtifact,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_body : ((String, @encode.EncodingConstructionGeometry) -> Bool)?,
) -> Result[ClientEffectResultImportObservation, ClientEffectResultImportIssue] {
  let consumer = @strategy.captured_effect_result_import_consumer(captured)
  let producer = @strategy.captured_effect_result_import_producer(captured)
  if !effect_result_import_custody_matches(custody, custody, owner) {
    return Err(ForeignInput)
  }
  let current = () => {
    check_effect_result_import_current(custody, captured, artifact)
  }
  if current() is Err(issue) {
    return Err(issue)
  }
  guard artifact.source is ResultSource(borrow, result_definition) else {
    return Err(ForeignArtifact)
  }
  if !@strategy.captured_any_result_borrows_share_view(
      borrow,
      @strategy.captured_effect_local_result_borrow(producer),
    ) {
    return Err(ForeignArtifact)
  }
  if !client_effect_local_manifest_matches(
      manifest,
      owner,
      artifact.invocation,
      manifest.artifacts,
    ) {
    return Err(ForeignManifest)
  }
  let mut occurrences = 0
  for entry in manifest.artifacts {
    if physical_equal(entry, artifact) {
      occurrences += 1
    }
  }
  if occurrences != 1 {
    return Err(ForeignManifest)
  }
  let interface = @strategy.captured_effect_result_import_interface(captured)
  let program = @checked.effect_program_static_checked_computation(
    owner.candidate,
  )
  guard @checked.unit_definition_cid(program, consumer) is Some(definition) else {
    return Err(ForeignInterface)
  }
  if interface.producer_unit_definition_cid !=
    result_definition.unit_definition_cid ||
    interface.result_name != result_definition.result_name ||
    !client_effect_local_result_definition_matches(
      result_definition,
      owner,
      @strategy.captured_effect_local_result_stage(producer),
      interface.result_name,
    ) {
    return Err(ForeignInterface)
  }
  let artifact_cid = client_effect_local_result_artifact_cid(artifact)
  let (cid, wire) = match
    encode_client_result_import(
      definition,
      interface,
      artifact_cid,
      manifest.cid,
      // A lost borrow after the funding callback remains a current-input refusal.
      () => current() is Ok(_),
      max_wire_bytes,
      max_nodes,
      max_depth,
      before_body,
    ) {
    Ok(body) => body
    Err(issue) => return Err(issue)
  }
  Ok({ owner, custody, captured, manifest, artifact, cid, wire, })
}

///|
pub fn client_effect_result_import_observation_cid(
  value : ClientEffectResultImportObservation,
) -> String {
  value.cid
}

///|
pub fn client_effect_result_import_observation_json(
  value : ClientEffectResultImportObservation,
) -> String {
  value.wire
}

///|
/// The original observation and capture records persist with the final CID
/// and wire. The capture only borrows its checked interface, inputs and
/// producer. The issuer's hash/text writers have already returned.
pub fn client_effect_result_import_observation_retained_capacity(
  value : ClientEffectResultImportObservation,
) -> @execution.ExecutionCapacity? {
  @execution.preparation_representation_cost({
    record_headers: 4L,
    reference_slots: 10L,
    scalar_words: 2L,
    owned_utf16_units: value.cid.length().to_int64() +
    value.wire.length().to_int64(),
    owned_wire_bytes: 0L,
  }).bind(retained => @execution.execution_capacity(retained, retained))
}

///|
fn issue_imported_client_effect_local_invocation_body(
  owner : PreparedClientEffectComputation,
  custody : ClientEffectLocalArtifactCustody,
  unit : Int32,
  inputs : Array[ClientEffectUnitInputEvidence],
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_body : ((String, @encode.EncodingConstructionGeometry) -> Bool)?,
  original : ClientEffectImportOriginal,
) -> Result[ClientEffectLocalInvocation, ClientEffectLocalInvocationIssue] {
  if !effect_result_import_custody_matches(custody, custody, owner) {
    return Err(ForeignCapturedInput)
  }
  let program = @checked.effect_program_static_checked_computation(
    owner.candidate,
  )
  guard @checked.unit_definition_cid(program, unit) is Some(definition) &&
    @checked.unit_used_values_cid(program, unit) is Some(values) &&
    @checked.unit_contracts_cid(program, unit) is Some(contracts) &&
    @checked.unit_result_import_count(program, unit) is Some(count) else {
    return Err(MissingUnit)
  }
  if @checked.unit_import_cid_count(program, unit) != Some(count) {
    return Err(IncompleteResultImports)
  }
  let seen = Set([])
  let cids : Array[String] = []
  for input in inputs {
    let observation = match input {
      ResultImportEvidence(value) => value
      KeyedLookupEvidence(value) => {
        cids.push(@publication.run_evidence_value_identity(value.source))
        continue
      }
      DirectSourceEvidence(value) => {
        let original = value.custody
        cids.push(
          @publication.run_evidence_value_identity(
            original.original.source.receipts[original.slot].evidence,
          ),
        )
        continue
      }
    }
    guard observation.artifact.source is ResultSource(borrow, _) else {
      return Err(ForeignResultImport)
    }
    let captured = observation.captured
    let producer = @strategy.captured_effect_result_import_producer(captured)
    let interface = @strategy.captured_effect_result_import_interface(captured)
    let ordinal = @strategy.captured_effect_result_import_ordinal(captured)
    if !physical_equal(observation.owner, owner) ||
      !effect_result_import_custody_matches(observation.custody, custody, owner) ||
      @strategy.captured_effect_result_import_consumer(captured) != unit ||
      check_effect_result_import_current(
        custody,
        captured,
        observation.artifact,
      )
      is Err(_) ||
      !@strategy.captured_any_result_borrows_share_view(
        borrow,
        @strategy.captured_effect_local_result_borrow(producer),
      ) ||
      !client_effect_local_manifest_matches(
        observation.manifest,
        owner,
        observation.artifact.invocation,
        observation.manifest.artifacts,
      ) ||
      seen.contains(ordinal) ||
      !(@checked.unit_result_import_at(program, unit, ordinal) is Some(checked) &&
      physical_equal(checked, interface)) {
      return Err(ForeignResultImport)
    }
    // The captured proof already binds the checked interface and input
    // position. No ordering or name supplied by the caller can relabel it.
    seen.insert(ordinal)
    cids.push(observation.cid)
  }
  let complete = match original {
    PreconsumerUnit(original) =>
      seen.length() == original.result_ordinals.length() &&
      original.result_ordinals.iter().all(ordinal => seen.contains(ordinal))
    PreviewUnit(_, _, _) => count > 0 && seen.length() == count
  }
  if !complete || cids.is_empty() {
    return Err(IncompleteResultImports)
  }
  cids.sort_by(@canonical_value.compare_utf16)
  issue_client_local_unit_invocation(
    owner,
    unit,
    definition,
    values,
    contracts,
    @checked.checked_local_policy_cid(program),
    cids,
    max_wire_bytes,
    max_nodes,
    max_depth,
    before_body~,
  )
}

///|
// The original completed pre-Model input already retains the producer
// Artifact/Manifest and kernel proof. This is a semantic body association,
// never a final Effect inventory, permission or independent cleanup owner.
priv struct ClientScopeResultImportObservation {
  input : ClientInferResultArtifactInput
  cid : String
  wire : String
}

///|
priv enum ClientScopeResultImportOriginal {
  EffectScope
  WholeScope(
    @strategy.CapturedDAG,
    ClientRequestIdentity,
    @publication.PublicationContract,
  )
}

///|
fn client_scope_result_import_original_matches(
  role : ClientScopeResultImportOriginal,
  input : ClientInferResultArtifactInput,
) -> Bool {
  match (role, input.original) {
    (EffectScope, Effect(_, _)) => true
    (WholeScope(run, request, definition), Whole(artifact, _, _)) =>
      physical_equal(artifact.invocation.owner.run, run) &&
      physical_equal(artifact.invocation.owner.request, request) &&
      physical_equal(artifact.invocation.owner.definition, definition)
    _ => false
  }
}

///|
fn issue_scope_model_result_import_observations(
  owner : PreparedClientEffectComputation,
  scope : ClientInferCallScope,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_body~ : ((String, @encode.EncodingConstructionGeometry) -> Bool)? = None,
) -> Result[
  Array[ClientScopeResultImportObservation],
  ClientEffectLocalInvocationIssue,
] {
  let occurrence = scope.plan.occurrence
  if !client_infer_occurrence_matches_effect(occurrence, owner) {
    return Err(IncompleteResultImports)
  }
  let program = @checked.effect_program_static_checked_computation(
    owner.candidate,
  )
  issue_original_scope_result_import_observations(
    program,
    scope,
    EffectScope,
    max_bytes,
    max_nodes,
    max_depth,
    before_body~,
  )
}

///|
fn issue_original_scope_result_import_observations(
  program : @checked.CheckedProgram,
  scope : ClientInferCallScope,
  role : ClientScopeResultImportOriginal,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_body~ : ((String, @encode.EncodingConstructionGeometry) -> Bool)? = None,
) -> Result[
  Array[ClientScopeResultImportObservation],
  ClientEffectLocalInvocationIssue,
] {
  let occurrence = scope.plan.occurrence
  let provenance = occurrence.input.provenance
  guard client_infer_call_scope_matches(scope, occurrence.owner, scope.input) &&
    @checked.unit_definition_cid(program, occurrence.stage) is Some(consumer) else {
    return Err(IncompleteResultImports)
  }
  let ordinals = provenance.result_import_ordinals()
  let count = ordinals.length()
  guard (count > 0 || role is WholeScope(_, _, _)) &&
    scope.result_inputs.length() == count else {
    return Err(IncompleteResultImports)
  }
  for ordinal in ordinals {
    if client_infer_scope_result_position(scope, ordinal) is None {
      return Err(IncompleteResultImports)
    }
  }
  if !scope.result_inputs.all(input => {
      client_scope_result_import_original_matches(role, input)
    }) {
    return Err(ForeignResultImport)
  }
  encode_scope_result_import_observations(
    count,
    consumer,
    index => {
      client_infer_scope_result_position(scope, ordinals[index]).bind(position => {
        scope.original_result_inputs.get(position)
      })
    },
    () => {
      client_infer_result_input_inventory_current(scope) &&
      (
        !(role is WholeScope(_, _, _)) ||
        (
          client_infer_call_scope_matches(scope, occurrence.owner, scope.input) &&
          client_infer_result_input_inventory_current(scope)
        )
      )
    },
    max_bytes,
    max_nodes,
    max_depth,
    before_body,
  )
}

///|
// The checked port owner supplies each original. Funding may retire that
// owner, so verify custody again before writing the measured body.
fn encode_scope_result_import_observations(
  count : Int32,
  consumer : String,
  at : (Int32) -> ClientInferResultArtifactInput?,
  current : () -> Bool,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_body : ((String, @encode.EncodingConstructionGeometry) -> Bool)?,
) -> Result[
  Array[ClientScopeResultImportObservation],
  ClientEffectLocalInvocationIssue,
] {
  let observations : Array[ClientScopeResultImportObservation] = []
  for index in 0..<count {
    guard at(index) is Some(original) else { return Err(ForeignResultImport) }
    let (artifact_cid, manifest_cid) = client_infer_result_artifact_original_cids(
      original,
    )
    // The original opaque Scope just checked its complete kernel-bound input
    // inventory. These immutable body fields need no second current callback.
    let (cid, wire) = match
      encode_client_result_import(
        consumer,
        original.interface,
        artifact_cid,
        manifest_cid,
        current,
        max_bytes,
        max_nodes,
        max_depth,
        before_body,
      ) {
      Ok(body) => body
      Err(ForeignInput) => return Err(ForeignResultImport)
      Err(_) => return Err(Encoding)
    }
    observations.push({ input: original, cid, wire, })
  }
  Ok(observations)
}

///|
// Shared canonical body. Each caller has already established custody of its
// exact checked input; funding callbacks must not retire that custody.
fn encode_client_result_import(
  consumer : String,
  interface : @checked.BuiltResultInterface,
  artifact_cid : String,
  manifest_cid : String,
  current : () -> Bool,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_body : ((String, @encode.EncodingConstructionGeometry) -> Bool)?,
) -> Result[(String, String), ClientEffectResultImportIssue] {
  if before_body is Some(back) {
    let measure = @encode.construction_measuring_writer(
      max_bytes, max_nodes, max_depth,
    ) catch {
      _ => return Err(Encoding)
    }
    let shape = try {
      emit_client_effect_result_import(
        measure,
        consumer,
        interface.input_name,
        interface.cid,
        manifest_cid,
        artifact_cid,
        Some(consumer),
      )
      @encode.finish_construction_measurement(measure)
    } catch {
      _ => {
        @encode.cancel_writer(measure)
        return Err(Encoding)
      }
    }
    if !back("result_import_observation", shape) {
      return Err(Encoding)
    }
    if !current() {
      return Err(ForeignInput)
    }
  }
  let hash = @encode.hashing_writer(max_bytes, max_nodes, max_depth) catch {
    _ => return Err(Encoding)
  }
  emit_client_effect_result_import(
    hash,
    consumer,
    interface.input_name,
    interface.cid,
    manifest_cid,
    artifact_cid,
    None,
  ) catch {
    _ => return Err(Encoding)
  }
  let cid = "sha256:" +
    (@encode.finish_hash(hash) catch { _ => return Err(Encoding) })
  let writer = @encode.writer(max_bytes, max_nodes, max_depth) catch {
    _ => return Err(Encoding)
  }
  emit_client_effect_result_import(
    writer,
    consumer,
    interface.input_name,
    interface.cid,
    manifest_cid,
    artifact_cid,
    Some(cid),
  ) catch {
    _ => return Err(Encoding)
  }
  let wire = @encode.finish(writer) catch { _ => return Err(Encoding) }
  Ok((cid, wire))
}
