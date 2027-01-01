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
  named_sources : ArrayView[(String, @publication.ModelSourceObservation)]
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
// A Whole manifest has an additional nominal witness for the actual
// captured producer tuple. Check it on both issuance and restoration.
fn ClientInferResultArtifactInput::matches_producer_sources(
  self : Self,
  sources : ClientInferComposedSources?,
) -> Bool {
  if self.original is Whole(artifact, manifest, reader) {
    return client_infer_whole_result_sources_match(
      artifact, manifest, reader, sources,
    )
  }
  true
}

///|
/// A Model needs the same terminal proof when its checked output
/// is imported by another Model. Standalone Query results keep their existing
/// output custody; a mere authored Result name does not start a terminal claim.
fn client_infer_requires_result_handoff(
  occurrence : ClientInferOccurrence,
) -> Result[Bool, ClientInferCallScopeIssue] {
  let graph = occurrence.owner.graph
  guard prepared_client_composed_infer_occurrences(occurrence.owner)
    is Some(models) else {
    return Err(ForeignInput)
  }
  for model in models {
    if model.stage == occurrence.stage {
      continue
    }
    for port in model.input.provenance.result_imports() {
      guard @strategy.graph_data_at(graph, port.edge_index) is Some(edge) else {
        return Err(ForeignInput)
      }
      if edge.producer != occurrence.task {
        continue
      }
      guard graph.checked_source_lineage(occurrence.stage, edge.target, 1000000)
        is Ok(exported) else {
        return Err(ForeignInput)
      }
      if exported.reaches_step(occurrence.stage, occurrence.step) {
        return Ok(true)
      }
    }
  }
  Ok(false)
}

///|
fn client_infer_input_custody(
  occurrence : ClientInferOccurrence,
  sources : ClientInferComposedSources?,
) -> Result[ClientInferCallScopeCustody, ClientInferCallScopeIssue] {
  match sources {
    Some(tuple) => {
      if !client_infer_composed_unkeyed_sources_original(tuple, occurrence) {
        return Ok(OrdinaryInput)
      }
      if client_infer_composed_whole_sources_original(tuple, occurrence) {
        return Ok(PendingWholeOutcome)
      }
    }
    None =>
      if !(client_infer_occurrence_source_receipts(occurrence) is Ok(ports) &&
        ports.is_empty()) {
        return Ok(OrdinaryInput)
      }
  }
  client_infer_requires_result_handoff(occurrence).map(required => {
    if required {
      PendingWholeOutcome
    } else {
      OrdinaryInput
    }
  })
}

///|
/// Restore the original Relation producer selected for a split Model Task.
/// The checked producer supplies the nominal owner and its input slot order.
pub fn prepare_client_infer_retained_producer_completion(
  occurrence : ClientInferOccurrence,
  sequence : @execution.GeneratedSequence,
) -> (@execution.GeneratedSequence, @execution.CompletionPreparation)? {
  let graph = occurrence.owner.graph
  guard client_infer_relation_producer(occurrence) is Some((task, step)) &&
    @strategy.graph_task_owner(graph, task) is Some(owner) &&
    @strategy.graph_task_input_origins(graph, task) is Some(origins) &&
    @execution.select_generated_sequence_step(sequence, step) is Some(selected) &&
    @execution.generated_task_completion_preparation(selected, owner, origins)
    is Some(prepared) else {
    return None
  }
  Some((selected, prepared))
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
  KeyedAcquisition(ClientKeyedAcquisitionIssue)
  Encoding
  Evidence(@publication.RunEvidenceValueIssue)
}

///|
/// Bind the completed input and its exact export receipt. Opaque invocation
/// bindings still require their separate authority admission.
pub fn issue_prepared_client_infer_call_scope(
  owner : PreparedClientProgram,
  plan : ClientInferPlanGraph,
  step : Int32,
  input : @execution.CompletedOutput,
  receipt : @execution.CompletedRelationExportReceipt,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientInferCallScope, ClientInferCallScopeIssue] {
  guard prepared_client_infer_execution_occurrence(owner, step)
    is Some(occurrence) else {
    return Err(ForeignOwner)
  }
  issue_client_infer_occurrence_call_scope(
    occurrence, plan, input, receipt, max_wire_bytes, max_nodes, max_depth,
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
  sources~ : ClientInferComposedSources? = None,
  generation~ : ClientSerializationGeneration? = None,
  result_inputs~ : Array[ClientInferResultArtifactInput] = [],
) -> Result[ClientInferCallScope, ClientInferCallScopeIssue] {
  // Freeze the same original pointer inventory before any fallible callback.
  // The public Array view is not an immutable proof after this issuance.
  let result_inputs = result_inputs.copy()
  let owner = occurrence.owner
  let step = occurrence.step
  let generated_sources = match generation {
    None => None
    Some(value) => {
      if sources is Some(_) {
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
    !client_infer_composed_sources_matches(value, occurrence) {
    return Err(ForeignInput)
  }
  // These issuer-owned bindings retain actual completed producer Artifacts,
  // not the raw Sources contributing to those Results.
  let result_bindings : Array[(String, String)] = []
  for original in result_inputs {
    guard original.restored_from is None else { return Err(ForeignInput) }
    let binding = match
      client_infer_result_artifact_input_binding(original, occurrence, input) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if result_bindings.any(value => value.0 == binding.0) {
      return Err(ForeignInput)
    }
    guard original.matches_producer_sources(sources) else {
      return Err(ForeignInput)
    }
    result_bindings.push(binding)
  }
  let all_result_inputs = infer_all_result_ports(
    occurrence,
    result_bindings.length(),
  )
  if sources is Some(value) &&
    value.keyed is Some((original_receivers, observed, _)) {
    let receivers = client_infer_checked_source_receivers(
      occurrence,
      observed.lookup.left.acquisition.check,
    )
    if receivers is Some(receivers) {
      for receiver in receivers {
        if receiver is ImportedResult(interface) &&
          !result_inputs.any(original => {
            physical_equal(interface, original.interface)
          }) {
          return Err(ForeignInput)
        }
      }
    }
    for original in result_inputs {
      if original_receivers.any(receiver => {
          receiver.name() == original.interface.input_name
        }) &&
        !(receivers is Some(current) &&
        current.any(receiver => {
          receiver is ImportedResult(interface) &&
          physical_equal(interface, original.interface)
        })) {
        return Err(ForeignInput)
      }
    }
  }
  if sources is Some(value) && !all_result_inputs {
    for index, port in value.ports {
      let name = port.1
      if value.ports.iter().take(index).any(previous => previous.1 == name) &&
        !result_bindings.any(binding => binding.0 == name) {
        // Ancestry alone cannot supply rows under a shared Result name.
        return Err(ForeignInput)
      }
    }
  }
  if client_infer_occurrence_has_checked_sources(occurrence) &&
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
  if !client_infer_input_receipt_matches(
      occurrence, input, receipt, result_inputs,
    ) {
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
  guard client_infer_input_custody(occurrence, sources) is Ok(custody) else {
    return Err(ForeignInput)
  }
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
    if !all_result_inputs && sources is Some(value) {
      for (slot, name) in value.ports {
        if result_bindings.any(binding => binding.0 == name) {
          continue
        }
        let input = value.inputs[slot]
        @encode.key(writer, name)
        @encode.string_value(
          writer,
          @publication.run_evidence_value_identity(input.logical),
        )
      }
      if value.keyed is Some((receivers, keyed, _)) {
        for receiver in receivers {
          let name = receiver.name()
          if !result_bindings.any(binding => binding.0 == name) {
            @encode.key(writer, name)
            @encode.string_value(
              writer,
              @publication.run_evidence_value_identity(keyed.input),
            )
          }
        }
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
    source: None,
    sources: match generated_sources {
      Some(originals) => originals.map(item => item.1)
      None =>
        sources.map(client_infer_composed_source_observations).unwrap_or([])
    },
    named_sources: match generated_sources {
      Some(originals) => originals[:]
      None =>
        sources
        .map(client_infer_composed_named_source_observations)
        .unwrap_or([])[:]
    },
    result_inputs: result_inputs.copy(),
    original_result_inputs: result_inputs,
    saved_origin: None,
    custody,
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
    client_infer_scope_result_position(scope, reader.import_index)
    is Some(position) &&
    scope.result_inputs.get(position) is Some(input) &&
    scope.original_result_inputs.get(position) is Some(original) &&
    physical_equal(input, original) &&
    input.original is Whole(artifact, manifest, consumed) &&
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
      value.result_inputs.length() != saved.result_inputs.length() ||
      !physical_equal(value.plan, saved.plan) ||
      !physical_equal(value.artifact, saved.artifact) ||
      !physical_equal(value.effective, saved.effective) ||
      !(saved.available)()
    ) {
    return false
  }
  if value.original_result_inputs.any(input => input.original is Whole(_, _, _)) {
    // Issuance and restoration already checked the selected Result's nominal
    // Source proof. The immutable names/observations fence the exposed list.
    if value.source is Some(single) {
      guard value.sources.is_empty() &&
        value.named_sources.length() == 1 &&
        physical_equal(value.named_sources[0].1, single) else {
        return false
      }
    } else {
      guard value.sources.length() == value.named_sources.length() else {
        return false
      }
      for index, (_, original) in value.named_sources {
        if !physical_equal(value.sources[index], original) {
          return false
        }
      }
    }
  }
  if !value.result_inputs.all(original => {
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
    if !value.result_inputs.is_empty() {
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
  if @strategy.graph_source_free_inputs_complete(graph) {
    return Ok([])
  }
  let direct = select_client_direct_acquisition_occurrences(owner, 1000000)
  if direct is Ok(direct) && direct.scope_requires_source_observations() {
    return infer_scope_expected_direct_sources(occurrence, direct)
  }

  if plan is Some(selected) && selected.serialization is Some(component) {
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
    guard select_client_serialization_keyed_source(
        owner,
        component.task,
        component.step,
        1000000,
      )
      is Ok(Some(keyed)) &&
      @planning.keyed_source_evidence_facts(keyed.facts) is Some(right) &&
      @strategy_view.graph_checked_source_lookup_port(graph, keyed.check)
      is Some(port) &&
      @pipeline.input_at(
        @lower.pipeline(@lower.bound_preparation(keyed.owner)),
        port.source_input,
      )
      is Some((right_name, _)) &&
      right_name != name else {
      return Err(ForeignInput)
    }
    expected.push((right_name, right))
    return Ok(expected)
  }
  let count = @strategy.graph_captured_prefix(graph)
  guard direct is Ok(direct) else { return Err(ForeignInput) }
  if count < 1 || occurrence.task < count {
    return Err(UnsupportedBindings)
  }
  guard client_direct_acquisition_occurrence_count(direct) == count else {
    return Err(ForeignInput)
  }
  infer_scope_expected_direct_sources(occurrence, direct)
}

///|
// A supplied physical port keeps its Source observation even when Result
// manifests already account for every input port.
fn ClientDirectAcquisitionOccurrences::scope_requires_source_observations(
  self : Self,
) -> Bool {
  self.bindings.any(binding => binding is SupplyPort(_, _))
}

///|
// Only a checked acquisition inventory can establish that a Result manifest
// needs no separate Source observations.
fn infer_scope_expected_manifest_sources(
  occurrence : ClientInferOccurrence,
  inventory : Result[
    ClientDirectAcquisitionOccurrences,
    ClientDirectAcquisitionOccurrenceIssue,
  ],
) -> Result[
  Array[(String, @planning.QuerySourceEvidenceFacts)],
  ClientInferCallScopeIssue,
] {
  match inventory {
    Ok(direct) if direct.scope_requires_source_observations() =>
      infer_scope_expected_direct_sources(occurrence, direct)
    Ok(_) => Ok([])
    Err(_) => Err(ForeignInput)
  }
}

///|
// Resolve the same checked receiving port as live binding. A Result can
// carry its Source ancestry through intervening Units without adding a read.
fn infer_scope_expected_direct_sources(
  occurrence : ClientInferOccurrence,
  direct : ClientDirectAcquisitionOccurrences,
) -> Result[
  Array[(String, @planning.QuerySourceEvidenceFacts)],
  ClientInferCallScopeIssue,
] {
  let owner = occurrence.owner
  guard client_direct_acquisition_occurrences_match_program(direct, owner) else {
    return Err(ForeignInput)
  }
  guard client_infer_direct_source_ports(occurrence, direct) is Ok(receiving) &&
    client_infer_source_origin(occurrence, direct, receiving)
    is Ok((original, ports)) else {
    return Err(ForeignInput)
  }
  let expected : Array[(String, @planning.QuerySourceEvidenceFacts)] = []
  for (slot, name) in ports {
    let source = @checked.source_execution_subject(direct.checks[slot]).source
    guard @planning.selected_source_evidence_facts(source) is Some(facts) else {
      return Err(ForeignInput)
    }
    expected.push((name, facts))
  }
  match client_infer_checked_keyed_source(original) {
    Ok(None) => ()
    Ok(Some((check, binding))) => {
      let subject = @checked.source_execution_subject(check)
      guard prepare_client_keyed_acquisition(
          owner,
          subject.stage,
          subject.input,
          1000000,
          join_step=Some(@acquisition.keyed_join_step(binding.join)),
        )
        is Ok(keyed) &&
        physical_equal(keyed.check, check) &&
        client_infer_keyed_receiving_inputs(original, keyed, ports)
        is Some(receivers) &&
        @planning.keyed_source_evidence_facts(keyed.facts) is Some(facts) else {
        return Err(ForeignInput)
      }
      for receiver in receivers {
        expected.push((receiver.name(), facts))
      }
    }
    Err(issue) => return Err(issue)
  }
  Ok(expected)
}

///|
// Decode the original operand's Result bindings. Raw Source observations
// remain separate even when they all contributed to one upstream Result.
fn read_saved_infer_scope_result_inputs(
  occurrence : ClientInferOccurrence,
  wire : @canonical.CanonicalValue?,
) -> Result[
  (Array[(String, String, String)], Set[String]),
  ClientInferCallScopeIssue,
] {
  let result_inputs : Array[(String, String, String)] = []
  let result_names : Set[String] = Set([])
  let ports : Set[String] = Set([])
  let direct : Set[String] = Set([])
  let original = occurrence.input.provenance
  for port in original.result_imports() {
    ports.insert(port.interface.input_name)
    if port.receiver.consumer == occurrence.task {
      direct.insert(port.interface.input_name)
    }
  }
  match wire {
    None => ()
    Some(@canonical.Array(values)) => {
      let entries = @canonical.array_values(values)
      guard !entries.is_empty() && entries.length() <= ports.length() else {
        return Err(ForeignInput)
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
        result_names.insert(name)
        result_inputs.push((name, artifact, manifest))
      }
    }
    Some(_) => return Err(ForeignInput)
  }
  // The ordinary Values scheduler can consume an inherited Result in a
  // completed Compute task without issuing a separate Artifact and Manifest.
  // The caller verifies the exact completed input and authenticated snapshot.
  if direct.iter().any(name => !result_names.contains(name)) {
    return Err(ForeignInput)
  }
  Ok((result_inputs, result_names))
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
  let (result_inputs, result_names) = match
    read_saved_infer_scope_result_inputs(
      occurrence,
      @canonical.object_field(snapshot, "result_inputs"),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let sources = @canonical.array_values(source_values)
  // This mirrors the live Scope's all-Result input arm. The authenticated
  // snapshot supplies the original semantic identities, not fresh Sources.
  let all_result_ports = infer_all_result_ports(
    occurrence,
    result_inputs.length(),
  )
  let expected = if all_result_ports && sources.is_empty() {
    // The original bound publication can authenticate a producer solely
    // through its manifest. A Whole source tuple cannot be omitted.
    if compiled.definition_binding is Some(original) &&
      original.binding is EffectDefinition(binding) &&
      client_infer_occurrence_matches_effect(occurrence, binding.computation) &&
      @publication.publication_contract_identity(original.definition) ==
      @publication.publication_contract_identity(definition) {
      []
    } else {
      match
        infer_scope_expected_manifest_sources(
          occurrence,
          select_client_direct_acquisition_occurrences(
            occurrence.owner,
            1000000,
          ),
        ) {
        Ok(value) => value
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
  same_infer_run_original(
    value.compiled,
    value.definition,
    compiled,
    definition,
  )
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
fn saved_source_observation_matches(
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
fn ClientInferSavedCallScope::bind_source_observations(
  self : Self,
  sources : ClientInferComposedSources?,
) -> Result[
  Array[(String, @publication.ModelSourceObservation)],
  ClientInferCallScopeIssue,
] {
  guard sources is Some(tuple) else {
    // A serialized standalone input may own its observations without a DAG.
    // Imported Result ancestry must be lent by the producing DAG itself.
    if !self.named_sources.is_empty() && !self.result_inputs.is_empty() {
      return Err(ForeignInput)
    }
    return Ok(self.named_sources.copy())
  }
  guard client_infer_composed_sources_matches(tuple, self.occurrence) else {
    return Err(ForeignInput)
  }
  let named = client_infer_composed_named_source_observations(tuple)
  guard named.length() == self.named_sources.length() else {
    return Err(ForeignInput)
  }
  for index, port in named {
    let (name, original) = self.named_sources[index]
    if name != port.0 || !saved_source_observation_matches(original, port.1) {
      return Err(ForeignInput)
    }
  }
  Ok(named)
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
    !client_infer_input_receipt_matches(
      occurrence, input, receipt, result_inputs,
    ) {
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
  let named_sources = match value.bind_source_observations(sources) {
    Ok(named) => named
    Err(issue) => return Err(issue)
  }
  guard result_inputs.length() == value.result_inputs.length() else {
    return Err(ForeignInput)
  }
  let result_inputs = result_inputs.copy()
  let restored_names = Set([])
  let provenance = occurrence.input.provenance
  for port in result_inputs {
    guard physical_equal(port.input, input) &&
      physical_equal(port.occurrence, occurrence) &&
      port.restored_from is Some(original) &&
      physical_equal(original, value) &&
      client_infer_result_artifact_original_current(port) &&
      provenance
      .result_imports()
      .iter()
      .any(original => physical_equal(original.interface, port.interface)) &&
      !restored_names.contains(port.interface.input_name) else {
      return Err(ForeignInput)
    }
    guard port.matches_producer_sources(sources) else {
      return Err(ForeignInput)
    }
    let (cid, manifest) = client_infer_result_artifact_original_cids(port)
    if !value.result_inputs.contains((port.interface.input_name, cid, manifest)) {
      return Err(ForeignInput)
    }
    restored_names.insert(port.interface.input_name)
  }
  guard client_infer_input_custody(occurrence, sources) is Ok(custody) else {
    return Err(ForeignInput)
  }
  let single = sources is None && named_sources.length() == 1
  Ok({
    owner: occurrence.owner,
    plan: value.plan,
    input,
    artifact: value.artifact,
    effective: value.effective,
    source: if single {
      Some(named_sources[0].1)
    } else {
      None
    },
    sources: if single {
      []
    } else {
      named_sources.map(item => item.1)
    },
    named_sources: named_sources[:],
    result_inputs: result_inputs.copy(),
    original_result_inputs: result_inputs,
    saved_origin: Some(value),
    custody,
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
  occurrence.input.provenance.result_import_ordinals().length() == count &&
  occurrence.input.provenance.non_result_inputs() == 0
}
