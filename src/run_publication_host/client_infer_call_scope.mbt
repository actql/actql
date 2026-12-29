///|
/// Identity context for one checked INFER occurrence. It is not
/// a dispatch permission, completed model capture or reusable egress grant.
pub struct ClientInferCallScope {
  owner : PreparedClientProgram
  plan : ClientInferPlanGraph
  input : @execution.CompletedOutput
  artifact : @publication.RunEvidenceValue
  effective : @publication.RunEvidenceValue
  source : @publication.ModelSourceObservation?
  sources : Array[@publication.ModelSourceObservation]
  named_sources : Array[(String, @publication.ModelSourceObservation)]
  result_inputs : Array[ClientInferResultArtifactInput]
  priv original_result_inputs : Array[ClientInferResultArtifactInput]
  priv saved_origin : ClientInferSavedCallScope?
  priv mut custody : ClientInferCallScopeCustody
  priv mut whole_terminal : ClientWholeModelTerminal
  generation : ClientSerializationGeneration?
  unit_definition_cid : String
  source_ordinal : Int32
}

///|
priv enum ClientInferCallScopeCustody {
  OrdinaryInput
  PendingWholeOutcome
  HandingOffWholeOutcome
  ArmedWholeOutcome
  CompletingWholeOutcome
  WholeOutcome(@execution.CompletedOutputOccurrence)
}

///|
fn client_infer_call_scope_saved_input(
  value : ClientInferCallScope,
) -> ClientInferSavedCallScope? {
  if value.custody is OrdinaryInput {
    value.saved_origin
  } else {
    None
  }
}

///|
/// The same original scope's admitted execution contract. This DATA view is
/// not a new call scope, authority, resource admission or dispatch receipt.
pub fn client_infer_call_scope_model_execution(
  original : ClientInferCallScope,
) -> @environment.ModelExecutionContract {
  client_infer_plan_graph_execution_contract(original.plan)
}

///|
pub(all) enum ClientInferCallScopeIssue {
  ForeignOwner
  ForeignInput
  UnsupportedBindings
  Encoding
  Evidence(@publication.RunEvidenceValueIssue)
}

///|
/// Bind the completed input and its exact export receipt. An acquired input
/// supplies its checked capture owner, never a caller-provided CID map. Opaque
/// invocation bindings still require their separate authority admission.
pub fn issue_prepared_client_infer_call_scope(
  owner : PreparedClientProgram,
  plan : ClientInferPlanGraph,
  step : Int32,
  input : @execution.CompletedOutput,
  receipt : @execution.CompletedRelationExportReceipt,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  captured~ : ClientInferCapturedInput? = None,
) -> Result[ClientInferCallScope, ClientInferCallScopeIssue] {
  guard prepared_client_infer_execution_occurrence(owner, step)
    is Some(occurrence) else {
    return Err(ForeignOwner)
  }
  issue_client_infer_occurrence_call_scope(
    occurrence,
    plan,
    input,
    receipt,
    max_wire_bytes,
    max_nodes,
    max_depth,
    captured~,
  )
}

///|
/// Bind the actual Unit/task to the same completed-input identity owner used
/// by the installed component. A checked Effect view remains private here.
pub fn issue_client_infer_occurrence_call_scope(
  occurrence : ClientInferOccurrence,
  plan : ClientInferPlanGraph,
  input : @execution.CompletedOutput,
  receipt : @execution.CompletedRelationExportReceipt,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  captured~ : ClientInferCapturedInput? = None,
  sources~ : ClientInferComposedSources? = None,
  generation~ : ClientSerializationGeneration? = None,
  result_inputs~ : Array[ClientInferResultArtifactInput] = [],
) -> Result[ClientInferCallScope, ClientInferCallScopeIssue] {
  // Freeze the same original pointer inventory before any fallible callback.
  // The public Array view is not an immutable proof after this issuance.
  let result_inputs = result_inputs.copy()
  let owner = occurrence.owner
  let step = occurrence.step
  let prefix = occurrence.preparation
  let generated_sources = match generation {
    None => None
    Some(value) => {
      if captured is Some(_) || sources is Some(_) {
        return Err(ForeignInput)
      }
      guard client_serialization_generation_sources_for_infer(
          value, occurrence, plan,
        )
        is Some(originals) else {
        return Err(ForeignInput)
      }
      Some(originals)
    }
  }
  if sources is Some(value) &&
    (
      captured is Some(_) ||
      !client_infer_composed_sources_matches(value, occurrence)
    ) {
    return Err(ForeignInput)
  }
  if captured is Some(value) &&
    client_infer_captured_input_source(value, owner, step) is None {
    return Err(ForeignInput)
  }
  // These issuer-owned bindings retain actual completed producer Artifacts,
  // not the raw Sources contributing to those Results.
  let result_bindings : Array[(String, String)] = []
  for original in result_inputs {
    let binding = match
      client_infer_result_artifact_input_binding(original, occurrence, input) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if result_bindings.any(value => value.0 == binding.0) {
      return Err(ForeignInput)
    }
    if original.original is Whole(artifact, _, _) &&
      !(sources is Some(tuple) &&
      client_infer_composed_whole_sources_original(tuple, occurrence) &&
      client_infer_whole_result_sources_match(artifact, tuple)) {
      return Err(ForeignInput)
    }
    result_bindings.push(binding)
  }
  let all_result_inputs = infer_all_result_ports(
    occurrence,
    result_bindings.length(),
  )
  if sources is Some(value) && !all_result_inputs {
    for index in 0..<value.inputs.length() {
      let source = value.inputs[index]
      if value.inputs
        .iter()
        .take(index)
        .any(previous => previous.name == source.name) &&
        !result_bindings.any(binding => binding.0 == source.name) {
        // Ancestry alone cannot supply rows under a shared Result name.
        return Err(ForeignInput)
      }
    }
  }
  if client_infer_occurrence_has_captured_sources(occurrence) &&
    captured is None &&
    sources is None &&
    generated_sources is None &&
    !all_result_inputs {
    // An imported Source path needs its complete capture closure; it cannot
    // silently take the no-external-sources identity route.
    return Err(ForeignInput)
  }
  guard client_infer_occurrence_matches_plan(occurrence, plan) &&
    @checked.unit_definition_cid(
      @strategy.graph_program(owner.graph),
      occurrence.stage,
    )
    is Some(unit_definition_cid) else {
    return Err(ForeignOwner)
  }
  if !@execution.completed_output_matches_port(
      input,
      prefix,
      @pipeline.Step(step - 1),
    ) ||
    !@execution.completed_relation_export_matches_output(receipt, input) {
    return Err(ForeignInput)
  }
  let bindings = match
    issue_prepared_client_empty_invocation_bindings(
      owner, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(_) => return Err(UnsupportedBindings)
  }
  let identity = prepared_client_identity(owner)
  let writer = @encode.writer(max_wire_bytes, max_nodes, max_depth) catch {
    _ => return Err(Encoding)
  }
  let effective_body = try {
    @encode.begin_object(writer)
    @encode.key(writer, "version")
    @encode.string_value(writer, "actql-model-effective-inputs/0.1")
    @encode.key(writer, "parameter_values_cid")
    @encode.string_value(writer, identity.parameter_values_cid)
    @encode.key(writer, "invocation_bindings_cid")
    @encode.string_value(
      writer,
      @publication.run_evidence_value_identity(bindings),
    )
    @encode.key(writer, "input_artifacts")
    @encode.begin_object(writer)
    for (name, cid) in result_bindings {
      @encode.key(writer, name)
      @encode.string_value(writer, cid)
    }
    if !all_result_inputs &&
      captured is Some(value) &&
      !result_bindings.any(binding => binding.0 == value.name) {
      @encode.key(writer, value.name)
      @encode.string_value(
        writer,
        @publication.run_evidence_value_identity(value.logical),
      )
    }
    if !all_result_inputs && sources is Some(value) {
      for input in value.inputs {
        if result_bindings.any(binding => binding.0 == input.name) {
          continue
        }
        @encode.key(writer, input.name)
        @encode.string_value(
          writer,
          @publication.run_evidence_value_identity(input.logical),
        )
      }
      if value.keyed is Some((name, keyed, _)) {
        @encode.key(writer, name)
        @encode.string_value(
          writer,
          @publication.run_evidence_value_identity(keyed.input),
        )
      }
    }
    if !all_result_inputs && generated_sources is Some(originals) {
      for (name, observation) in originals {
        let (_, logical, _, _) = @publication.model_source_observation_originals(
          observation,
        )
        @encode.key(writer, name)
        @encode.string_value(
          writer,
          @publication.run_evidence_value_identity(logical),
        )
      }
    }
    @encode.end_object(writer)
    @encode.end_object(writer)
    @encode.finish(writer)
  } catch {
    _ => return Err(Encoding)
  }
  let effective = match
    @publication.seal_run_evidence_value(
      "model_effective_inputs", effective_body, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Evidence(issue))
  }
  let artifact_body = "{\"version\":\"actql-model-input-artifact/0.1\"," +
    "\"program_definition_cid\":\"" +
    identity.program_definition_cid +
    "\",\"unit_definition_cid\":\"" +
    unit_definition_cid +
    "\",\"source_ordinal\":" +
    step.to_string() +
    ",\"effective_inputs_cid\":\"" +
    @publication.run_evidence_value_identity(effective) +
    "\",\"input_fragment_cid\":\"" +
    plan.input_fragment_cid +
    "\",\"logical_relation_cid\":\"" +
    @execution.logical_relation_cid(
      @execution.completed_relation_export_identity(receipt),
    ) +
    "\",\"relation_schema_cid\":\"" +
    @execution.relation_schema_cid(
      @execution.completed_relation_export_schema_identity(receipt),
    ) +
    "\",\"ordered_rows_cid\":\"" +
    @execution.output_stream_identity(
      @execution.completed_relation_export_content(receipt),
    ).0 +
    "\",\"completeness\":\"complete\"}"
  let artifact = match
    @publication.seal_run_evidence_value(
      "model_input_artifact", artifact_body, max_wire_bytes, max_nodes, max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Evidence(issue))
  }
  Ok({
    owner,
    plan,
    input,
    artifact,
    effective,
    source: captured.map(value => value.observation),
    sources: match generated_sources {
      Some(originals) => originals.map(item => item.1)
      None =>
        sources.map(client_infer_composed_source_observations).unwrap_or([])
    },
    named_sources: match captured {
      Some(value) => [(value.name, value.observation)]
      None =>
        match generated_sources {
          Some(originals) => originals
          None =>
            sources
            .map(client_infer_composed_named_source_observations)
            .unwrap_or([])
        }
    },
    result_inputs: result_inputs.copy(),
    original_result_inputs: result_inputs,
    saved_origin: None,
    custody: if sources is Some(tuple) &&
      client_infer_composed_whole_sources_original(tuple, occurrence) {
      PendingWholeOutcome
    } else {
      OrdinaryInput
    },
    whole_terminal: Unclaimed,
    unit_definition_cid,
    source_ordinal: step,
    generation,
  })
}

///|
pub fn client_infer_call_scope_matches(
  value : ClientInferCallScope,
  owner : PreparedClientProgram,
  input : @execution.CompletedOutput,
) -> Bool {
  client_infer_call_scope_generation_available(value) &&
  physical_equal(value.owner, owner) &&
  @execution.completed_output_available(input) &&
  @execution.completed_output_same_occurrence(value.input, input)
}

///|
// Pure original-inventory fence. External Array mutation cannot replace,
// duplicate, remove or reorder an already sealed Scope's Kernel-bound ports.
// This is an existing per-input control, not a new authority/token owner.
pub fn client_infer_result_input_inventory_current(
  value : ClientInferCallScope,
) -> Bool {
  if value.result_inputs.length() != value.original_result_inputs.length() {
    return false
  }
  for index, original in value.original_result_inputs {
    if !physical_equal(value.result_inputs[index], original) {
      return false
    }
  }
  true
}

///|
/// Confirm the nomination issued by the actual completed prefix after it
/// consumed its staged Reader. The caller fences the whole Scope inventory
/// once, then selects each required port without rewalking its Manifest.
pub fn client_infer_call_scope_matches_whole_result_reader(
  scope : ClientInferCallScope,
  reader : ClientInferWholeResultReaderOriginal,
) -> Bool {
  guard client_infer_occurrence_matches_plan(reader.occurrence, scope.plan) &&
    physical_equal(reader.occurrence.owner, scope.owner) &&
    scope.result_inputs.get(reader.import_index) is Some(input) &&
    scope.original_result_inputs.get(reader.import_index) is Some(original) &&
    physical_equal(input, original) &&
    input.original is Whole(artifact, manifest, Some(consumed)) &&
    physical_equal(consumed, reader) &&
    physical_equal(artifact, reader.artifact) &&
    physical_equal(manifest, reader.manifest) else {
    return false
  }
  client_infer_whole_result_reader_retained(reader)
}

///|
fn client_infer_call_scope_generation_available(
  value : ClientInferCallScope,
) -> Bool {
  if !client_infer_result_input_inventory_current(value) {
    return false
  }
  if value.saved_origin is Some(saved) &&
    (
      (value.custody is OrdinaryInput && !value.result_inputs.is_empty()) ||
      !physical_equal(value.plan, saved.plan) ||
      !physical_equal(value.artifact, saved.artifact) ||
      !physical_equal(value.effective, saved.effective) ||
      !(saved.available)()
    ) {
    return false
  }
  if !value.result_inputs.all(original => {
      if original.original is Whole(artifact, _, _) &&
        !client_infer_whole_result_scope_sources_match(
          artifact,
          value.named_sources,
          value.sources,
        ) {
        return false
      }
      client_infer_result_artifact_input_binding(
        original,
        value.plan.occurrence,
        value.input,
      )
      is Ok(_)
    }) {
    return false
  }
  value.generation
  .map(generation => {
    client_serialization_generation_source_observations_for(
      generation,
      generation.run,
    )
    is Some(_)
  })
  .unwrap_or(true)
}

///|
pub fn client_infer_call_scope_artifact(
  value : ClientInferCallScope,
) -> @publication.RunEvidenceValue {
  value.artifact
}

///|
/// Saved replay matches the actual input even when its logical slot inventory
/// is empty. This validates original evidence, never fresh dispatch authority.
pub fn check_client_infer_saved_observation_scope(
  scope : ClientInferCallScope,
  admission : @publication.RunPublicationAdmission,
  definition : @publication.PublicationContract,
  observation : @publication.RunEvidenceValue,
  compiled : ClientCompiledRun,
) -> Result[Unit, @publication.RunEvidenceValueIssue] {
  guard physical_equal(scope.owner, compiled.owner) &&
    client_compiled_run_has_infer(compiled, scope.plan) &&
    check_client_compiled_run_definition(compiled, definition) is Ok(_) &&
    client_compiled_run_infer_observation_policy(compiled) is Some(policy_cid) else {
    return Err(
      @publication.RunEvidenceReferenceMismatch("observation.data_policy_cid"),
    )
  }
  @publication.check_saved_model_observation(
    admission,
    definition,
    observation,
    scope.artifact,
    prepared_client_identity(scope.owner).program_definition_cid,
    prepared_client_program_semantics_cid(scope.owner),
    prepared_client_check_environment_cid(scope.owner),
    policy_cid,
    source=scope.source,
    sources=scope.sources,
  )
}

///|
pub fn client_infer_call_scope_source_observations(
  scope : ClientInferCallScope,
) -> Array[@publication.ModelSourceObservation] {
  match scope.source {
    Some(value) => [value]
    None => scope.sources.copy()
  }
}

///|
pub fn client_infer_call_scope_matches_rows(
  value : ClientInferCallScope,
  rows : @execution.PreparedInferRows,
  fixed_request_cid : String,
) -> Bool {
  client_infer_call_scope_generation_available(value) &&
  fixed_request_cid == value.plan.request_cid &&
  @execution.prepared_infer_rows_matches_completed_input(rows, value.input) &&
  physical_equal(
    @infer.model_task(@execution.prepared_infer_rows_owner(rows)),
    @environment.model_execution_task(value.plan.execution),
  )
}

///|
/// The key identity is supplied by the typed request-preparation owner. This
/// value remains identity material, never proof that a model has been called.
pub fn issue_client_infer_call_slot(
  value : ClientInferCallScope,
  key : @publication.RunEvidenceValue,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[@publication.RunEvidenceValue, ClientInferCallScopeIssue] {
  if !client_infer_call_scope_generation_available(value) ||
    !@execution.completed_output_available(value.input) ||
    @publication.run_evidence_value_name(key) != "model_input_key" {
    return Err(ForeignInput)
  }
  let identity = prepared_client_identity(value.owner)
  let body = "{\"version\":\"actql-model-call-slot/0.1\"," +
    "\"program_definition_cid\":\"" +
    identity.program_definition_cid +
    "\",\"unit_definition_cid\":\"" +
    value.unit_definition_cid +
    "\",\"source_ordinal\":" +
    value.source_ordinal.to_string() +
    ",\"effective_inputs_cid\":\"" +
    @publication.run_evidence_value_identity(value.effective) +
    "\",\"input_artifact_cid\":\"" +
    @publication.run_evidence_value_identity(value.artifact) +
    "\",\"input_key_cid\":\"" +
    @publication.run_evidence_value_identity(key) +
    "\",\"model_task_cid\":\"" +
    @environment.model_task_identity(
      @environment.model_execution_task(value.plan.execution),
    ).2 +
    "\",\"fixed_request_cid\":\"" +
    value.plan.request_cid +
    "\"}"
  @publication.seal_run_evidence_value(
    "model_call_slot", body, max_wire_bytes, max_nodes, max_depth,
  ).map_err(issue => Evidence(issue))
}

///|
/// The exact completed input remains with its original execution owner.
/// Exporting or restoring it uses the ordinary bounded Relation/Store path.
pub fn client_infer_call_scope_input(
  value : ClientInferCallScope,
) -> @execution.CompletedOutput? {
  if @execution.completed_output_available(value.input) {
    Some(value.input)
  } else {
    None
  }
}

///|
/// The authored Unit coordinate selected by the same checked occurrence.
pub fn client_infer_call_scope_unit_id(value : ClientInferCallScope) -> String? {
  @syntax.stages(value.owner.source)
  .get(value.plan.stage)
  .map(stage => stage.id)
}

///|
/// Pure semantic coordinate of the same checked INFER. No Run, physical
/// capture or replacement task/step is selected by this DATA projection.
pub fn client_infer_call_scope_local_coordinate(
  value : ClientInferCallScope,
) -> (String, Int32) {
  (value.unit_definition_cid, value.source_ordinal)
}

///|
// One actual emitter for snapshot wire and its prefunded construction census.
// Measuring it does not serialize a body or reconstruct any Source authority.
fn emit_client_infer_call_scope_snapshot(
  value : ClientInferCallScope,
  writer : @encode.Writer,
) -> Result[Unit, ClientInferCallScopeIssue] {
  try {
    @encode.begin_object(writer)
    @encode.key(writer, "version")
    @encode.string_value(writer, "actql-host-model-input-scope/0.1")
    @encode.key(writer, "input_artifact_wire")
    @encode.string_value(
      writer,
      @publication.run_evidence_value_json(value.artifact),
    )
    @encode.key(writer, "effective_inputs_wire")
    @encode.string_value(
      writer,
      @publication.run_evidence_value_json(value.effective),
    )
    @encode.key(writer, "sources")
    @encode.begin_array(writer)
    for (name, observation) in value.named_sources {
      let (source, input, started, completed) = @publication.model_source_observation_originals(
        observation,
      )
      @encode.begin_object(writer)
      for
        (field, text) in [
          ("name", name),
          ("source_evidence_wire", @publication.run_evidence_value_json(source)),
          ("source_input_wire", @publication.run_evidence_value_json(input)),
          ("capture_started_at", started),
          ("capture_completed_at", completed),
        ] {
        @encode.key(writer, field)
        @encode.string_value(writer, text)
      }
      @encode.end_object(writer)
    }
    @encode.end_array(writer)
    if !value.result_inputs.is_empty() ||
      client_infer_call_scope_saved_input(value)
      .map(saved => !saved.result_inputs.is_empty())
      .unwrap_or(false) {
      @encode.key(writer, "result_inputs")
      @encode.begin_array(writer)
      for original in value.result_inputs {
        let (name, artifact) = match
          client_infer_result_artifact_input_binding(
            original,
            value.plan.occurrence,
            value.input,
          ) {
          Ok(value) => value
          Err(_) => return Err(ForeignInput)
        }
        @encode.begin_object(writer)
        @encode.key(writer, "name")
        @encode.string_value(writer, name)
        @encode.key(writer, "result_artifact_cid")
        @encode.string_value(writer, artifact)
        @encode.key(writer, "producer_local_manifest_cid")
        @encode.string_value(
          writer,
          client_infer_result_artifact_original_cids(original).1,
        )
        @encode.end_object(writer)
      }
      if client_infer_call_scope_saved_input(value) is Some(saved) {
        for (name, artifact, manifest) in saved.result_inputs {
          @encode.begin_object(writer)
          @encode.key(writer, "name")
          @encode.string_value(writer, name)
          @encode.key(writer, "result_artifact_cid")
          @encode.string_value(writer, artifact)
          @encode.key(writer, "producer_local_manifest_cid")
          @encode.string_value(writer, manifest)
          @encode.end_object(writer)
        }
      }
      @encode.end_array(writer)
    }
    @encode.end_object(writer)
    Ok(())
  } catch {
    _ => Err(Encoding)
  }
}

///|
/// Exact private originals for a completed fixed input. This record is not
/// a public artifact or permission; authenticated Store custody is required
/// before it can be used by the saved-scope reader below.
pub fn client_infer_call_scope_snapshot(
  value : ClientInferCallScope,
) -> Result[String, ClientInferCallScopeIssue] {
  if !client_infer_call_scope_generation_available(value) ||
    !@execution.completed_output_available(value.input) {
    return Err(ForeignInput)
  }
  let writer = @encode.writer(1000000, 100000, 100) catch {
    _ => return Err(Encoding)
  }
  match emit_client_infer_call_scope_snapshot(value, writer) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let body = @encode.finish(writer) catch { _ => return Err(Encoding) }

  // The completed input's availability observer can call out after the first
  // saved-custody observation. Keep the same receiving owner across that cut.
  if value.saved_origin is Some(_) &&
    !client_infer_call_scope_generation_available(value) {
    return Err(ForeignInput)
  }
  guard parse_plan_identity_value(body, 1000000, 100000, 100) is Some(parsed) else {
    return Err(Encoding)
  }
  Ok(@canonical.stringify_value(parsed, 1000000, 100000, 100)) catch {
    _ => Err(Encoding)
  }
}

///|
/// A receiving owner for authenticated historical input provenance. It has
/// no Source callback and cannot confer infer, egress or Effect permission.
pub struct ClientInferSavedCallScope {
  compiled : ClientCompiledRun
  definition : @publication.PublicationContract
  occurrence : ClientInferOccurrence
  plan : ClientInferPlanGraph
  artifact : @publication.RunEvidenceValue
  effective : @publication.RunEvidenceValue
  named_sources : Array[(String, @publication.ModelSourceObservation)]
  // Authenticated historical identities only. These never become live
  // producer reads, Result Artifacts or a Model/Source dispatch permission.
  priv result_inputs : Array[(String, String, String)]
  available : () -> Bool
}

///|
fn infer_scope_string(
  value : @canonical.CanonicalValue,
  field : String,
) -> String? {
  match @canonical.object_field(value, field) {
    Some(@canonical.String(text)) => Some(text)
    _ => None
  }
}

///|
fn infer_scope_evidence(
  name : String,
  wire : String,
) -> Result[@publication.RunEvidenceValue, ClientInferCallScopeIssue] {
  let value = match
    @publication.admit_run_evidence_value(name, wire, 1000000, 100000, 100) {
    Ok(value) => value
    Err(issue) => return Err(Evidence(issue))
  }
  if @publication.run_evidence_value_json(value) != wire {
    return Err(ForeignInput)
  }
  Ok(value)
}

///|
/// Resolve original Source names and contracts from the checked graph alone.
/// Preparing these logical acquisitions never contacts a Source provider.
fn infer_scope_expected_sources(
  occurrence : ClientInferOccurrence,
  plan~ : ClientInferPlanGraph? = None,
) -> Result[
  Array[(String, @planning.QuerySourceEvidenceFacts)],
  ClientInferCallScopeIssue,
] {
  let owner = occurrence.owner
  let graph = owner.graph
  match infer_scope_expected_whole_sources(occurrence) {
    Ok(Some(expected)) => return Ok(expected)
    Ok(None) => ()
    Err(issue) => return Err(issue)
  }

  if plan is Some(selected) && selected.serialization is Some(component) {
    if @strategy.graph_source_free_inputs_complete(graph) {
      return Ok([])
    }
    guard physical_equal(component.owner, owner) &&
      client_serialization_single_capture_shape(owner, component.task) &&
      @strategy.graph_task_unit_index(graph, 0) is Some(stage) &&
      prepare_client_query_acquisition(owner, stage, 0) is Ok(acquisition) &&
      @planning.query_acquisition_source_evidence_facts(acquisition)
      is Some(facts) &&
      @acquisition.pipeline_request_at(
        @acquisition.query_acquisition_owner(acquisition),
        @acquisition.query_acquisition_source_index(acquisition),
      )
      is Some(@acquisition.Direct(mode, _)) else {
      return Err(ForeignInput)
    }
    let name = @acquisition.declaration(@acquisition.mode_input(mode)).input_name
    let expected = [(name, facts)]
    if client_single_direct_observation_covers_sources(owner) {
      return Ok(expected)
    }
    guard select_client_single_keyed_acquisition(owner) is Ok(Some(keyed)) &&
      client_keyed_acquisition_coordinates(keyed) is Some((_, task, join)) &&
      task == component.task &&
      join < component.step &&
      @planning.keyed_source_evidence_facts(keyed.facts) is Some(right) &&
      @pipeline.input_at(
        @lower.pipeline(@lower.bound_preparation(keyed.owner)),
        @checked.source_execution_subject(keyed.check).input,
      )
      is Some((right_name, _)) &&
      right_name != name else {
      return Err(ForeignInput)
    }
    expected.push((right_name, right))
    return Ok(expected)
  }
  if select_client_single_keyed_acquisition(owner) is Ok(Some(keyed)) &&
    @strategy.graph_captured_prefix(graph) == 1 &&
    @strategy.graph_task_count(graph) == 1 &&
    occurrence.task == 0 {
    guard client_keyed_acquisition_coordinates(keyed)
      is Some((stage, task, join)) &&
      stage == occurrence.stage &&
      task == occurrence.task &&
      join < occurrence.step &&
      client_keyed_direct_acquisition_coordinates(keyed)
      is Some((direct_stage, input, _)) &&
      prepare_client_query_acquisition(owner, direct_stage, input)
      is Ok(acquisition) &&
      @planning.query_acquisition_source_evidence_facts(acquisition)
      is Some(left) &&
      @planning.keyed_source_evidence_facts(keyed.facts) is Some(right) &&
      @acquisition.pipeline_request_at(
        @acquisition.query_acquisition_owner(acquisition),
        @acquisition.query_acquisition_source_index(acquisition),
      )
      is Some(@acquisition.Direct(mode, _)) &&
      @pipeline.input_at(
        @lower.pipeline(@lower.bound_preparation(keyed.owner)),
        @checked.source_execution_subject(keyed.check).input,
      )
      is Some((right_name, _)) else {
      return Err(ForeignInput)
    }
    let name = @acquisition.declaration(@acquisition.mode_input(mode)).input_name
    if name == right_name {
      return Err(ForeignInput)
    }
    return Ok([(name, left), (right_name, right)])
  }
  if client_acquired_infer_prefix_owner(owner, 0, occurrence.step) is Some(_) {
    guard prepare_client_query_acquisition(owner, occurrence.stage, 0)
      is Ok(acquisition) &&
      @planning.query_acquisition_source_evidence_facts(acquisition)
      is Some(facts) &&
      @acquisition.pipeline_request_at(
        @acquisition.query_acquisition_owner(acquisition),
        @acquisition.query_acquisition_source_index(acquisition),
      )
      is Some(@acquisition.Direct(mode, _)) else {
      return Err(ForeignInput)
    }
    let name = @acquisition.declaration(@acquisition.mode_input(mode)).input_name
    return Ok([(name, facts)])
  }
  let count = @strategy.graph_captured_prefix(graph)
  if count == 0 {
    return Ok([])
  }
  if count < 1 || occurrence.task < count {
    return Err(UnsupportedBindings)
  }
  guard client_infer_composed_source_origin(occurrence) is Some(original) else {
    return Err(ForeignInput)
  }
  if client_infer_occurrence_coordinates(original) !=
    client_infer_occurrence_coordinates(occurrence) {
    return infer_scope_expected_sources(original)
  }
  let pipeline = @lower.pipeline(
    @lower.bound_preparation(occurrence.preparation),
  )
  let incoming : Array[(Int32, Int32)] = []
  for index in 0..<@strategy.graph_data_count(graph) {
    guard @strategy.graph_data_at(graph, index) is Some(edge) else {
      return Err(ForeignInput)
    }
    if @strategy.data_edge_consumer(edge) == occurrence.task {
      incoming.push(
        (@strategy.data_edge_producer(edge), @strategy.data_edge_input(edge)),
      )
    }
  }
  if incoming.length() != count {
    return Err(ForeignInput)
  }
  let expected : Array[(String, @planning.QuerySourceEvidenceFacts)] = []
  for task in 0..<count {
    let ports = incoming.filter(edge => edge.0 == task)
    guard ports.length() == 1 &&
      @pipeline.input_at(pipeline, ports[0].1) is Some((name, _)) &&
      @strategy.graph_task_unit_index(graph, task) is Some(stage) &&
      prepare_client_query_acquisition(owner, stage, 0) is Ok(acquisition) &&
      @planning.query_acquisition_source_evidence_facts(acquisition)
      is Some(facts) else {
      return Err(ForeignInput)
    }
    if expected.any(item => item.0 == name) {
      return Err(ForeignInput)
    }
    expected.push((name, facts))
  }
  match client_composed_keyed_source_coordinates(owner) {
    Ok(None) => ()
    Ok(Some((stage, input, join))) => {
      guard stage == occurrence.stage &&
        join < occurrence.step &&
        prepare_client_keyed_acquisition(
          owner,
          stage,
          input,
          1000000,
          join_step=Some(join),
        )
        is Ok(keyed) &&
        client_keyed_acquisition_coordinates(keyed) is Some((_, task, _)) &&
        task == occurrence.task &&
        @planning.keyed_source_evidence_facts(keyed.facts) is Some(facts) else {
        return Err(ForeignInput)
      }
      // Source declaration ordinals and lowered input slots are distinct. Use
      // the same original declared name as the live composed lookup projection.
      let subject = @checked.source_execution_subject(keyed.check)
      let name = @acquisition.declaration(subject.source).input_name
      guard @pipeline.lookup(pipeline, name) is Some(@pipeline.Input(_)) &&
        !expected.any(item => item.0 == name) else {
        return Err(ForeignInput)
      }
      expected.push((name, facts))
    }
    Err(_) => return Err(ForeignInput)
  }
  Ok(expected)
}

///|
// Current checked Source selections for the same saved provenance reader.
// This is immutable original metadata, never a query, capture or fresh read.
fn infer_scope_expected_whole_sources(
  occurrence : ClientInferOccurrence,
) -> Result[
  Array[(String, @planning.QuerySourceEvidenceFacts)]?,
  ClientInferCallScopeIssue,
] {
  let owner = occurrence.owner
  guard select_client_direct_acquisition_occurrences(owner, 1000000)
    is Ok(direct) else {
    return Ok(None)
  }
  let original = client_infer_composed_source_origin(occurrence)
  if original is Some(first) &&
    client_infer_occurrence_coordinates(first) !=
    client_infer_occurrence_coordinates(occurrence) {
    return infer_scope_expected_whole_sources(first)
  }
  let expected : Array[(String, @planning.QuerySourceEvidenceFacts)] = []
  let expected_checks : Array[(String, @checked.SourceExecution)] = []
  let mut invalid_port = false
  let mut whole = 0
  for slot in 0..<client_direct_acquisition_occurrence_count(direct) {
    guard client_direct_acquisition_occurrence_at(direct, slot)
      is Some((stage, input, _)) &&
      @context.program_identity_stage_requests(
        @checked.source_identity(@strategy.graph_program(owner.graph)),
        stage,
      )
      is Some(requests) else {
      return Err(ForeignInput)
    }
    let facts = match
      @acquisition.select_source_acquisition_route(requests, input, 1000000) {
      Ok(@acquisition.QueryRoute(acquisition)) =>
        @planning.query_acquisition_source_evidence_facts(acquisition)
      Ok(@acquisition.WholeInputRoute(acquisition)) => {
        whole += 1
        @planning.source_acquisition_evidence_facts(acquisition)
      }
      Err(_) => return Err(ForeignInput)
    }
    let name = model_effect_checked_source_port_name(
      @strategy.graph_program(owner.graph),
      occurrence.stage,
      direct.checks[slot],
    )
    if name is Some(name) &&
      facts is Some(facts) &&
      !expected_checks.any(entry => {
        entry.0 == name &&
        !model_effect_checks_share_result_port(
          @strategy.graph_program(owner.graph),
          occurrence.stage,
          name,
          entry.1,
          direct.checks[slot],
        )
      }) {
      expected.push((name, facts))
      expected_checks.push((name, direct.checks[slot]))
    } else {
      invalid_port = true
    }
  }
  if whole == 0 {
    return Ok(None)
  }
  if invalid_port || original is None {
    return Err(ForeignInput)
  }

  match client_composed_keyed_source_coordinates(owner) {
    Ok(None) => ()
    Ok(Some((stage, input, join))) => {
      guard stage == occurrence.stage &&
        join < occurrence.step &&
        prepare_client_keyed_acquisition(
          owner,
          stage,
          input,
          1000000,
          join_step=Some(join),
        )
        is Ok(keyed) &&
        client_keyed_acquisition_coordinates(keyed) is Some((_, task, _)) &&
        task == occurrence.task &&
        @planning.keyed_source_evidence_facts(keyed.facts) is Some(facts) else {
        return Err(ForeignInput)
      }
      let name = @acquisition.declaration(
          @checked.source_execution_subject(keyed.check).source,
        ).input_name
      if expected.any(entry => entry.0 == name) {
        return Err(ForeignInput)
      }
      expected.push((name, facts))
    }
    Err(_) => return Err(ForeignInput)
  }
  Ok(Some(expected))
}

///|
/// Re-admit historical source observations without a fresh acquisition or a
/// completed ObservationSet. The Host callback must authenticate the exact
/// original Run/scope snapshot and keep its durable holding available.
pub fn read_client_infer_saved_call_scope(
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  occurrence : ClientInferOccurrence,
  plan : ClientInferPlanGraph,
  snapshot_wire : String,
  authority_scope_cid : String,
  custody_available : () -> Bool,
) -> Result[ClientInferSavedCallScope, ClientInferCallScopeIssue] {
  if !custody_available() ||
    !client_infer_occurrence_matches_compiled_run(occurrence, compiled) ||
    check_client_compiled_run_definition(compiled, definition) is Err(_) ||
    !client_infer_occurrence_matches_plan(occurrence, plan) ||
    !client_compiled_run_has_infer(compiled, plan) {
    return Err(ForeignOwner)
  }
  guard parse_plan_identity_value(snapshot_wire, 1000000, 100000, 100)
    is Some(snapshot) &&
    @canonical.object_field_count(snapshot) ==
    Some(
      if @canonical.object_field(snapshot, "result_inputs") is Some(_) {
        5
      } else {
        4
      },
    ) &&
    infer_scope_string(snapshot, "version") ==
    Some("actql-host-model-input-scope/0.1") &&
    infer_scope_string(snapshot, "input_artifact_wire") is Some(artifact_wire) &&
    infer_scope_string(snapshot, "effective_inputs_wire")
    is Some(effective_wire) &&
    @canonical.object_field(snapshot, "sources")
    is Some(@canonical.Array(source_values)) else {
    return Err(ForeignInput)
  }
  let canonical = @canonical.stringify_value(snapshot, 1000000, 100000, 100) catch {
    _ => return Err(Encoding)
  }
  if canonical != snapshot_wire {
    return Err(ForeignInput)
  }
  let artifact = match
    infer_scope_evidence("model_input_artifact", artifact_wire) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let effective = match
    infer_scope_evidence("model_effective_inputs", effective_wire) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let result_inputs : Array[(String, String, String)] = []
  let result_names : Map[String, Bool] = Map([])
  match @canonical.object_field(snapshot, "result_inputs") {
    None => ()
    Some(@canonical.Array(values)) => {
      let entries = @canonical.array_values(values)
      let program = @strategy.graph_program(occurrence.owner.graph)
      guard @checked.unit_result_import_count(program, occurrence.stage)
        is Some(count) &&
        !entries.is_empty() &&
        entries.length() == count else {
        return Err(ForeignInput)
      }
      let ports : Map[String, Bool] = Map([])
      for index in 0..<count {
        guard @checked.unit_result_import_at(program, occurrence.stage, index)
          is Some(port) &&
          !ports.contains(port.input_name) else {
          return Err(ForeignInput)
        }
        ports[port.input_name] = true
      }
      for entry in entries {
        guard @canonical.object_field_count(entry) == Some(3) &&
          infer_scope_string(entry, "name") is Some(name) &&
          ports.contains(name) &&
          !result_names.contains(name) &&
          infer_scope_string(entry, "result_artifact_cid") is Some(artifact) &&
          valid_client_request_cid(artifact) &&
          infer_scope_string(entry, "producer_local_manifest_cid")
          is Some(manifest) &&
          valid_client_request_cid(manifest) else {
          return Err(ForeignInput)
        }
        result_names[name] = true
        result_inputs.push((name, artifact, manifest))
      }
    }
    Some(_) => return Err(ForeignInput)
  }
  let sources = @canonical.array_values(source_values)
  // This mirrors the live Scope's all-Result input arm. The authenticated
  // snapshot supplies the original semantic identities, not fresh Sources.
  let all_result_ports = infer_all_result_ports(
    occurrence,
    result_inputs.length(),
  )
  let expected = if all_result_ports && sources.is_empty() {
    match compiled.compilation {
      // The authenticated Effect form can bind the producer by its Result
      // manifest alone. Ordinary Whole retains its actual Source observations.
      Effects(_) => []
      Values(_) | Tasks(_) =>
        match infer_scope_expected_whole_sources(occurrence) {
          Ok(Some(value)) => value
          Ok(None) => []
          Err(issue) => return Err(issue)
        }
    }
  } else {
    match infer_scope_expected_sources(occurrence, plan=Some(plan)) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
  }
  if sources.length() != expected.length() {
    return Err(ForeignInput)
  }
  let named_sources : Array[(String, @publication.ModelSourceObservation)] = []
  let logicals : Array[(String, @publication.RunEvidenceValue)] = []
  for index in 0..<sources.length() {
    let source = sources[index]
    let (name, facts) = expected[index]
    guard @canonical.object_field_count(source) == Some(5) &&
      infer_scope_string(source, "name") == Some(name) &&
      infer_scope_string(source, "source_evidence_wire") is Some(source_wire) &&
      infer_scope_string(source, "source_input_wire") is Some(input_wire) &&
      infer_scope_string(source, "capture_started_at") is Some(started) &&
      infer_scope_string(source, "capture_completed_at") is Some(completed) else {
      return Err(ForeignInput)
    }
    let evidence = match infer_scope_evidence("source_evidence", source_wire) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let input = match infer_scope_evidence("source_input_logical", input_wire) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let observation = match
      @publication.admit_model_source_observation(
        evidence,
        input,
        facts.source_ref,
        facts.source_contract_cid,
        authority_scope_cid,
        facts.source_data_policy_cid,
        started,
        completed,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Evidence(issue))
    }
    named_sources.push((name, observation))
    logicals.push((name, input))
  }
  let identity = prepared_client_identity(occurrence.owner)
  let bindings = match
    issue_prepared_client_empty_invocation_bindings(
      occurrence.owner,
      100000,
      10000,
      100,
    ) {
    Ok(value) => value
    Err(_) => return Err(UnsupportedBindings)
  }
  guard parse_plan_identity_value(effective_wire, 1000000, 100000, 100)
    is Some(effective_value) &&
    infer_scope_string(effective_value, "parameter_values_cid") ==
    Some(identity.parameter_values_cid) &&
    infer_scope_string(effective_value, "invocation_bindings_cid") ==
    Some(@publication.run_evidence_value_identity(bindings)) &&
    @canonical.object_field(effective_value, "input_artifacts")
    is Some(input_map) &&
    @canonical.object_field_count(input_map) ==
    Some(
      (if all_result_ports {
        0
      } else {
        logicals.iter().filter(entry => !result_names.contains(entry.0)).count()
      }) +
      result_inputs.length(),
    ) else {
    return Err(ForeignInput)
  }
  for (name, input) in logicals {
    if all_result_ports || result_names.contains(name) {
      continue
    }
    if infer_scope_string(input_map, name) !=
      Some(@publication.run_evidence_value_identity(input)) {
      return Err(ForeignInput)
    }
  }
  for (name, artifact, _) in result_inputs {
    if infer_scope_string(input_map, name) != Some(artifact) {
      return Err(ForeignInput)
    }
  }
  guard @checked.unit_definition_cid(
      @strategy.graph_program(occurrence.owner.graph),
      occurrence.stage,
    )
    is Some(unit_cid) &&
    parse_plan_identity_value(artifact_wire, 1000000, 100000, 100)
    is Some(artifact_value) &&
    @canonical.object_field(artifact_value, "source_ordinal")
    is Some(@canonical.Number(source_ordinal)) &&
    source_ordinal == occurrence.step.to_double() else {
    return Err(ForeignInput)
  }
  for
    (field, expected) in [
      ("program_definition_cid", identity.program_definition_cid),
      ("unit_definition_cid", unit_cid),
      (
        "effective_inputs_cid",
        @publication.run_evidence_value_identity(effective),
      ),
      ("input_fragment_cid", plan.input_fragment_cid),
      ("completeness", "complete"),
    ] {
    if infer_scope_string(artifact_value, field) != Some(expected) {
      return Err(ForeignInput)
    }
  }
  if !custody_available() {
    return Err(ForeignInput)
  }
  Ok({
    compiled,
    definition,
    occurrence,
    plan,
    artifact,
    effective,
    named_sources,
    result_inputs,
    available: custody_available,
  })
}

///|
pub fn client_infer_saved_call_scope_matches_run(
  value : ClientInferSavedCallScope,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
) -> Bool {
  (value.available)() &&
  infer_saved_call_scope_run_originals(value, compiled, definition)
}

///|
fn infer_saved_call_scope_run_originals(
  value : ClientInferSavedCallScope,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
) -> Bool {
  physical_equal(value.compiled, compiled) &&
  @publication.publication_contract_identity(value.definition) ==
  @publication.publication_contract_identity(definition)
}

///|
pub fn client_infer_saved_call_scope_matches_occurrence(
  value : ClientInferSavedCallScope,
  occurrence : ClientInferOccurrence,
  plan : ClientInferPlanGraph,
) -> Bool {
  (value.available)() &&
  infer_saved_call_scope_occurrence_originals(value, occurrence, plan)
}

///|
fn infer_saved_call_scope_occurrence_originals(
  value : ClientInferSavedCallScope,
  occurrence : ClientInferOccurrence,
  plan : ClientInferPlanGraph,
) -> Bool {
  client_infer_occurrence_matches(value.occurrence, occurrence.owner) &&
  client_infer_occurrence_coordinates(value.occurrence) ==
  client_infer_occurrence_coordinates(occurrence) &&
  physical_equal(value.plan, plan)
}

///|
/// One current observation for the same synchronous Run/occurrence borrow.
/// Both original identity laws remain owned by the same private predicates.
pub fn client_infer_saved_call_scope_matches_originals(
  value : ClientInferSavedCallScope,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  occurrence : ClientInferOccurrence,
  plan : ClientInferPlanGraph,
) -> Bool {
  infer_saved_call_scope_run_originals(value, compiled, definition) &&
  infer_saved_call_scope_occurrence_originals(value, occurrence, plan) &&
  (value.available)()
}

///|
fn retained_infer_call_scope_origin(
  value : ClientInferSavedCallScope,
) -> ClientInferSavedCallScope? {
  if !value.result_inputs.is_empty() ||
    (
      value.compiled.compilation is Effects(_) &&
      client_compiled_run_source_free_result_policy_body(value.compiled)
      is Some(_) &&
      value.named_sources.is_empty()
    ) {
    // Source-free Effect evidence must still borrow the exact saved Scope.
    Some(value)
  } else {
    None
  }
}

///|
fn saved_whole_observation_matches(
  original : @publication.ModelSourceObservation,
  actual : @publication.ModelSourceObservation,
) -> Bool {
  let (source, input, start, finish) = @publication.model_source_observation_originals(
    actual,
  )
  let (_, _, expected_start, expected_finish) = @publication.model_source_observation_originals(
    original,
  )
  start == expected_start &&
  finish == expected_finish &&
  saved_model_imported_observation_matches(original, input, source)
}

///|
// The captured DAG supplies custody. Its ordered observations must also be
// the exact leaves authenticated with the retained input, including time.
fn saved_whole_sources_match(
  saved : ClientInferSavedCallScope,
  sources : ClientInferComposedSources,
) -> Bool {
  guard !(saved.compiled.compilation is Effects(_)) &&
    client_infer_composed_whole_sources_original(sources, saved.occurrence) &&
    sources.inputs.length() == saved.named_sources.length() else {
    return false
  }
  for index, port in sources.inputs {
    let (name, original) = saved.named_sources[index]
    if name != port.name ||
      !saved_whole_observation_matches(original, port.observation) {
      return false
    }
  }
  true
}

///|
/// Adopt the restored completion only after its ordinary live identity scan.
/// All historical input and Source identities remain unchanged.
pub fn restore_client_infer_call_scope(
  value : ClientInferSavedCallScope,
  input : @execution.CompletedOutput,
  receipt : @execution.CompletedRelationExportReceipt,
  sources~ : ClientInferComposedSources? = None,
  result_inputs~ : Array[ClientInferResultArtifactInput] = [],
) -> Result[ClientInferCallScope, ClientInferCallScopeIssue] {
  let occurrence = value.occurrence
  if !(value.available)() ||
    !@execution.completed_output_matches_port(
      input,
      occurrence.preparation,
      @pipeline.Step(occurrence.step - 1),
    ) ||
    !@execution.completed_relation_export_matches_output(receipt, input) {
    return Err(ForeignInput)
  }
  guard parse_plan_identity_value(
      @publication.run_evidence_value_json(value.artifact),
      1000000,
      100000,
      100,
    )
    is Some(artifact) &&
    @checked.unit_definition_cid(
      @strategy.graph_program(occurrence.owner.graph),
      occurrence.stage,
    )
    is Some(unit_definition_cid) else {
    return Err(ForeignInput)
  }
  for
    (field, expected) in [
      (
        "logical_relation_cid",
        @execution.logical_relation_cid(
          @execution.completed_relation_export_identity(receipt),
        ),
      ),
      (
        "relation_schema_cid",
        @execution.relation_schema_cid(
          @execution.completed_relation_export_schema_identity(receipt),
        ),
      ),
      (
        "ordered_rows_cid",
        @execution.output_stream_identity(
          @execution.completed_relation_export_content(receipt),
        ).0,
      ),
    ] {
    if infer_scope_string(artifact, field) != Some(expected) {
      return Err(ForeignInput)
    }
  }
  if !(value.available)() {
    return Err(ForeignInput)
  }
  if sources is Some(tuple) {
    guard saved_whole_sources_match(value, tuple) &&
      result_inputs.length() == value.result_inputs.length() else {
      return Err(ForeignInput)
    }
    for index, port in result_inputs {
      guard physical_equal(port.input, input) &&
        physical_equal(port.occurrence, occurrence) &&
        port.original is Whole(artifact, _, _) &&
        client_infer_whole_result_sources_match(artifact, tuple) &&
        client_infer_result_artifact_original_current(port) &&
        @checked.unit_result_import_at(
          @strategy.graph_program(occurrence.owner.graph),
          occurrence.stage,
          index,
        )
        is Some(interface) &&
        physical_equal(interface, port.interface) else {
        return Err(ForeignInput)
      }
      let (cid, manifest) = client_infer_result_artifact_original_cids(port)
      if !value.result_inputs.contains((interface.input_name, cid, manifest)) {
        return Err(ForeignInput)
      }
    }
  } else if !result_inputs.is_empty() {
    return Err(ForeignInput)
  }
  Ok({
    owner: occurrence.owner,
    plan: value.plan,
    input,
    artifact: value.artifact,
    effective: value.effective,
    source: if sources is None && value.named_sources.length() == 1 {
      Some(value.named_sources[0].1)
    } else {
      None
    },
    sources: if sources is Some(tuple) {
      client_infer_composed_source_observations(tuple)
    } else if value.named_sources.length() == 1 {
      []
    } else {
      value.named_sources.map(item => item.1)
    },
    named_sources: if sources is Some(tuple) {
      client_infer_composed_named_source_observations(tuple)
    } else {
      value.named_sources.copy()
    },
    result_inputs: result_inputs.copy(),
    original_result_inputs: result_inputs,
    saved_origin: if sources is Some(_) {
      Some(value)
    } else {
      retained_infer_call_scope_origin(value)
    },
    custody: if sources is Some(_) {
      PendingWholeOutcome
    } else {
      OrdinaryInput
    },
    whole_terminal: Unclaimed,
    unit_definition_cid,
    source_ordinal: occurrence.step,
    generation: None,
  })
}

///|
/// Borrow only this original saved Scope's already-admitted Source leaves.
/// The combined identity/current predicate observes custody once at entry.
pub fn client_infer_saved_source_originals(
  value : ClientInferSavedCallScope,
  compiled : ClientCompiledRun,
  definition : @publication.PublicationContract,
  occurrence : ClientInferOccurrence,
  plan : ClientInferPlanGraph,
) -> Result[
  Array[(@publication.RunEvidenceValue, @publication.RunEvidenceValue)],
  ClientInferCallScopeIssue,
] {
  if !client_infer_saved_call_scope_matches_originals(
      value, compiled, definition, occurrence, plan,
    ) {
    return Err(ForeignOwner)
  }
  Ok(
    value.named_sources.map(item => {
      let (source, input, _, _) = @publication.model_source_observation_originals(
        item.1,
      )
      (source, input)
    }),
  )
}

///|
// A partial set of Result imports cannot replace a direct Source.
fn infer_all_result_ports(
  occurrence : ClientInferOccurrence,
  count : Int32,
) -> Bool {
  count > 0 &&
  @checked.unit_result_import_count(
    @strategy.graph_program(occurrence.owner.graph),
    occurrence.stage,
  ) ==
  Some(count) &&
  count ==
  @pipeline.input_count(
    @lower.pipeline(@lower.bound_preparation(occurrence.preparation)),
  )
}
