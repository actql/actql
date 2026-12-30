///|
/// The actual producer Artifact bound to a completed pre-Model input port.
/// This borrows existing custody; it owns no execution, permission or cleanup.
struct ClientInferResultArtifactInput {
  occurrence : ClientInferOccurrence
  input : @execution.CompletedOutput
  original : ClientInferResultArtifactOriginal
  interface : @checked.BuiltResultInterface
  restored_from : ClientInferSavedCallScope?
}

///|
priv enum ClientInferResultArtifactOriginal {
  Effect(ClientEffectLocalResultArtifact, ClientEffectLocalManifest)
  Whole(
    ClientWholeLocalResultArtifact,
    ClientWholeLocalResultManifest,
    ClientInferWholeResultReaderOriginal?,
  )
}

///|
fn client_infer_result_artifact_original_cids(
  value : ClientInferResultArtifactInput,
) -> (String, String) {
  match value.original {
    Effect(artifact, manifest) =>
      (client_effect_local_result_artifact_cid(artifact), manifest.cid)
    Whole(artifact, manifest, _) =>
      (client_whole_local_result_artifact_cid(artifact), manifest.cid)
  }
}

///|
/// Check the actual producer against the historical import in the same Run.
/// The saved Model input already carries the proof of its completed prefix.
pub fn client_infer_saved_effect_result_artifact_matches(
  saved : ClientInferSavedCallScope,
  occurrence : ClientInferOccurrence,
  plan : ClientInferPlanGraph,
  import_index : Int32,
  artifact : ClientEffectLocalResultArtifact,
  manifest : ClientEffectLocalManifest,
) -> Bool {
  let owner = artifact.invocation.owner
  let program = @checked.effect_program_static_checked_computation(
    owner.candidate,
  )
  guard client_infer_saved_call_scope_matches_occurrence(
      saved, occurrence, plan,
    ) &&
    saved.compiled.compilation is Effects(allowed) &&
    physical_equal(allowed.compilation.owner, owner) &&
    client_effect_local_artifact_run_definition_cid(artifact) ==
    Some(@publication.publication_contract_identity(saved.definition)) &&
    @checked.unit_result_import_at(program, occurrence.stage, import_index)
    is Some(interface) &&
    artifact.source is ResultSource(_, definition) &&
    interface.producer_unit_definition_cid == definition.unit_definition_cid &&
    interface.result_name == definition.result_name &&
    artifact.invocation.unit < occurrence.stage &&
    client_effect_local_artifact_matches_computation(artifact, owner) &&
    client_effect_local_manifest_matches(
      manifest,
      owner,
      artifact.invocation,
      manifest.artifacts,
    ) &&
    manifest.artifacts.any(original => physical_equal(original, artifact)) else {
    return false
  }
  let artifact_cid = client_effect_local_result_artifact_cid(artifact)
  saved.result_inputs.any(original => {
    original == (interface.input_name, artifact_cid, manifest.cid)
  }) &&
  (saved.available)()
}

///|
/// Lend the retained producer at the original checked port. The receiving
/// scope rechecks the saved owner and CIDs before adopting the entire tuple.
pub fn restore_effect_result_artifact_input(
  saved : ClientInferSavedCallScope,
  input : @execution.CompletedOutput,
  import_index : Int32,
  artifact : ClientEffectLocalResultArtifact,
  manifest : ClientEffectLocalManifest,
) -> Result[ClientInferResultArtifactInput, ClientInferCallScopeIssue] {
  let occurrence = saved.occurrence
  guard @checked.unit_result_import_at(
      @strategy.graph_program(occurrence.owner.graph),
      occurrence.stage,
      import_index,
    )
    is Some(interface) &&
    client_infer_saved_effect_result_artifact_matches(
      saved,
      occurrence,
      saved.plan,
      import_index,
      artifact,
      manifest,
    ) else {
    return Err(ForeignInput)
  }
  Ok({
    occurrence,
    input,
    original: Effect(artifact, manifest),
    interface,
    restored_from: Some(saved),
  })
}

///|
/// Bind an actual checked Result import before Model dispatch. Equal rows,
/// raw Source identities or another read of that producer are not substitutes
/// for the inputs retained by this completed prefix's original provider.
/// The bounded borrowed wrapper uses existing Common preparation overhead;
/// variable Artifact bodies and retained inventories keep their original owner.
pub fn prepare_client_infer_result_artifact_input(
  occurrence : ClientInferOccurrence,
  plan : ClientInferPlanGraph,
  import_index : Int32,
  input : @execution.CompletedOutput,
  sequence : @execution.GeneratedSequence,
  bindings : Array[(Int32, Int32, @execution.ProducerRead)],
  completed : @execution.CompletedSegmentInputs,
  artifact : ClientEffectLocalResultArtifact,
  manifest : ClientEffectLocalManifest,
) -> Result[ClientInferResultArtifactInput, ClientInferCallScopeIssue] {
  prepare_client_infer_result_artifact_input_original(
    occurrence,
    plan,
    import_index,
    input,
    sequence,
    completed,
    artifact,
    manifest,
    () => {
      @execution.completed_segment_inputs_output(completed, sequence, bindings)
    },
  )
}

///|
/// The same Artifact admission consumes the complete mixed prefix proof.
pub fn prepare_client_infer_fixed_result_artifact_input(
  occurrence : ClientInferOccurrence,
  plan : ClientInferPlanGraph,
  import_index : Int32,
  input : @execution.CompletedOutput,
  sequence : @execution.GeneratedSequence,
  bindings : Array[(Int32, Int32, @execution.FixedRelationRead)],
  completed : @execution.CompletedSegmentInputs,
  artifact : ClientEffectLocalResultArtifact,
  manifest : ClientEffectLocalManifest,
  sources~ : ClientInferComposedSources? = None,
) -> Result[ClientInferResultArtifactInput, ClientInferCallScopeIssue] {
  // A keyed join consumes its left prefix as one Relation. The imported
  // Results were read by that prefix, before the managed suffix started.
  let imports = if sources is Some(tuple) &&
    tuple.keyed is Some((_, observed, _)) &&
    client_infer_occurrence_coordinates(tuple.occurrence) ==
    client_infer_occurrence_coordinates(occurrence) &&
    observed.lookup.left.composed is Some(left) &&
    left.completed is Some(prefix) {
    guard client_infer_composed_sources_matches(tuple, occurrence) &&
      observed.lookup.read is Some(right) &&
      bindings is [(step, 0, first), (same, 1, second)] &&
      step == same &&
      step == @acquisition.keyed_join_step(left.keyed.binding.join) &&
      @execution.fixed_relation_read_exact(
        first,
        @execution.fixed_completed_relation_read(observed.lookup.left.read),
      ) &&
      @execution.fixed_relation_read_exact(
        second,
        @execution.fixed_supplied_relation_read(right),
      ) else {
      return Err(ForeignInput)
    }
    prefix
  } else {
    completed
  }
  prepare_client_infer_result_artifact_input_original(
    occurrence,
    plan,
    import_index,
    input,
    sequence,
    imports,
    artifact,
    manifest,
    () => {
      @execution.completed_fixed_segment_inputs_output(
        completed, sequence, bindings,
      )
    },
  )
}

///|
fn prepare_client_infer_result_artifact_input_original(
  occurrence : ClientInferOccurrence,
  plan : ClientInferPlanGraph,
  import_index : Int32,
  input : @execution.CompletedOutput,
  sequence : @execution.GeneratedSequence,
  completed : @execution.CompletedSegmentInputs,
  artifact : ClientEffectLocalResultArtifact,
  manifest : ClientEffectLocalManifest,
  original_output : () -> @execution.CompletedOutput?,
) -> Result[ClientInferResultArtifactInput, ClientInferCallScopeIssue] {
  let owner = artifact.invocation.owner
  if !client_infer_occurrence_matches_plan(occurrence, plan) ||
    !physical_equal(
      occurrence.owner.graph,
      @strategy.checked_effect_computation_graph(owner.graph),
    ) ||
    !physical_equal(
      @execution.generated_sequence_owner(sequence),
      occurrence.preparation,
    ) ||
    !@execution.completed_output_matches_port(
      input,
      occurrence.preparation,
      @pipeline.Step(occurrence.step - 1),
    ) ||
    !client_effect_local_artifact_matches_computation(artifact, owner) ||
    !client_effect_local_manifest_matches(
      manifest,
      owner,
      artifact.invocation,
      manifest.artifacts,
    ) ||
    !manifest.artifacts.any(original => physical_equal(original, artifact)) {
    return Err(ForeignInput)
  }
  let program = @checked.effect_program_static_checked_computation(
    owner.candidate,
  )
  guard @checked.unit_result_import_at(program, occurrence.stage, import_index)
    is Some(interface) &&
    artifact.source is ResultSource(borrow, definition) &&
    interface.producer_unit_definition_cid == definition.unit_definition_cid &&
    interface.result_name == definition.result_name &&
    artifact.invocation.unit < occurrence.stage else {
    return Err(ForeignInput)
  }
  guard @strategy.captured_any_result_borrow_export_original_output(
      borrow,
      artifact.export_receipt,
    )
    is Some(original) &&
    client_infer_result_input_slot(occurrence, interface) is Some(slot) &&
    original_output() is Some(actual) &&
    physical_equal(actual, input) &&
    @execution.completed_segment_inputs_has_original_pipeline_input(
      completed,
      occurrence.preparation,
      slot,
      original,
    ) &&
    client_effect_local_artifact_matches_computation(artifact, owner) else {
    return Err(ForeignInput)
  }
  Ok({
    occurrence,
    input,
    original: Effect(artifact, manifest),
    interface,
    restored_from: None,
  })
}

///|
fn whole_result_import_interface(
  occurrence : ClientInferOccurrence,
  plan : ClientInferPlanGraph,
  import_index : Int32,
  artifact : ClientWholeLocalResultArtifact,
  manifest : ClientWholeLocalResultManifest,
) -> @checked.BuiltResultInterface? {
  let owner = artifact.invocation.owner
  let program = @strategy.graph_program(occurrence.owner.graph)
  guard client_infer_occurrence_matches_plan(occurrence, plan) &&
    physical_equal(owner.scope.origin.compiled.owner, occurrence.owner) &&
    artifact.invocation.unit < occurrence.stage &&
    @checked.unit_result_import_at(program, occurrence.stage, import_index)
    is Some(interface) &&
    interface.producer_unit_definition_cid ==
    artifact.source.unit_definition_cid &&
    interface.result_name == artifact.source.result_name &&
    client_whole_local_result_manifest_matches(manifest, artifact) else {
    return None
  }
  Some(interface)
}

///|
// Historical input proves the completed prefix. Only the actual retained
// producer on this Run can supply a port; no prefix is executed again.
pub fn restore_whole_result_artifact_input(
  saved : ClientInferSavedCallScope,
  input : @execution.CompletedOutput,
  import_index : Int32,
  artifact : ClientWholeLocalResultArtifact,
  manifest : ClientWholeLocalResultManifest,
  reader : ClientInferWholeResultReaderOriginal?,
) -> Result[ClientInferResultArtifactInput, ClientInferCallScopeIssue] {
  let occurrence = saved.occurrence
  let owner = artifact.invocation.owner
  guard physical_equal(owner.scope.origin.compiled, saved.compiled) &&
    physical_equal(owner.definition, saved.definition) &&
    whole_result_import_interface(
      occurrence,
      saved.plan,
      import_index,
      artifact,
      manifest,
    )
    is Some(interface) else {
    return Err(ForeignInput)
  }
  if reader is Some(original) &&
    !(physical_equal(original.occurrence, occurrence) &&
    original.import_index == import_index &&
    physical_equal(original.artifact, artifact) &&
    physical_equal(original.manifest, manifest) &&
    client_infer_whole_result_reader_retained(original)) {
    return Err(ForeignInput)
  }
  Ok({
    occurrence,
    input,
    original: Whole(artifact, manifest, reader),
    interface,
    restored_from: Some(saved),
  })
}

///|
/// A Whole-backed Model prefix must consume the canonical exported Result
/// from the already completed producer Unit at its own checked input port.
pub fn prepare_client_infer_whole_result_artifact_input(
  occurrence : ClientInferOccurrence,
  plan : ClientInferPlanGraph,
  import_index : Int32,
  input : @execution.CompletedOutput,
  sequence : @execution.GeneratedSequence,
  bindings : Array[(Int32, Int32, @execution.FixedRelationRead)],
  completed : @execution.CompletedSegmentInputs,
  artifact : ClientWholeLocalResultArtifact,
  manifest : ClientWholeLocalResultManifest,
  reader~ : ClientInferWholeResultReaderOriginal? = None,
) -> Result[ClientInferResultArtifactInput, ClientInferCallScopeIssue] {
  guard whole_result_import_interface(
      occurrence, plan, import_index, artifact, manifest,
    )
    is Some(interface) &&
    @execution.completed_output_matches_port(
      input,
      occurrence.preparation,
      @pipeline.Step(occurrence.step - 1),
    ) &&
    @execution.completed_fixed_segment_inputs_output(
      completed, sequence, bindings,
    )
    is Some(actual) &&
    physical_equal(actual, input) &&
    @strategy.captured_completed_unit_result_input_original(artifact.custody)
    is Some(original) else {
    return Err(ForeignInput)
  }
  guard client_infer_result_input_slot(occurrence, interface) is Some(slot) &&
    @execution.completed_segment_inputs_has_exact_pipeline_input(
      completed,
      occurrence.preparation,
      slot,
      original,
    ) &&
    client_whole_local_result_manifest_matches(manifest, artifact) else {
    return Err(ForeignInput)
  }
  if reader is Some(original) &&
    !(physical_equal(original.occurrence, occurrence) &&
    original.import_index == import_index &&
    physical_equal(original.artifact, artifact) &&
    physical_equal(original.manifest, manifest) &&
    @execution.completed_segment_inputs_has_exact_pipeline_reader(
      completed,
      occurrence.preparation,
      slot,
      original.read,
    ) &&
    client_infer_whole_result_reader_retained(original)) {
    return Err(ForeignInput)
  }
  Ok({
    occurrence,
    input,
    original: Whole(artifact, manifest, reader),
    interface,
    restored_from: None,
  })
}

///|
fn client_infer_result_input_slot(
  occurrence : ClientInferOccurrence,
  interface : @checked.BuiltResultInterface,
) -> Int32? {
  let pipeline = @lower.pipeline(
    @lower.bound_preparation(occurrence.preparation),
  )
  for index in 0..<@pipeline.input_count(pipeline) {
    if @pipeline.input_at(pipeline, index).map(value => value.0) ==
      Some(interface.input_name) {
      return Some(index)
    }
  }
  None
}

///|
fn client_infer_whole_result_sources_match(
  artifact : ClientWholeLocalResultArtifact,
  supplied : ClientInferComposedSources,
) -> Bool {
  let original = artifact.invocation.owner.sources
  if original.inputs.length() != supplied.inputs.length() ||
    supplied.keyed is Some(_) {
    return false
  }
  for index, input in original.inputs {
    let actual = supplied.inputs[index]
    if !physical_equal(input.observation, actual.observation) ||
      !physical_equal(input.source, actual.source) {
      return false
    }
  }
  true
}

///|
fn client_infer_whole_result_scope_sources_match(
  artifact : ClientWholeLocalResultArtifact,
  named : Array[(String, @publication.ModelSourceObservation)],
  sources : Array[@publication.ModelSourceObservation],
) -> Bool {
  let original = artifact.invocation.owner.sources.inputs
  if named.length() != original.length() ||
    sources.length() != original.length() {
    return false
  }
  for index, input in original {
    if !physical_equal(input.observation, sources[index]) ||
      !physical_equal(input.observation, named[index].1) {
      return false
    }
  }
  true
}

///|
fn client_infer_result_artifact_original_current(
  value : ClientInferResultArtifactInput,
) -> Bool {
  match value.original {
    Effect(artifact, manifest) =>
      physical_equal(manifest.invocation, artifact.invocation) &&
      client_effect_local_artifact_matches_computation(
        artifact,
        artifact.invocation.owner,
      )
    Whole(artifact, manifest, _) =>
      client_whole_local_result_manifest_matches(manifest, artifact)
  }
}

///|
/// Read the existing checked input label and semantic Artifact identity only.
pub fn client_infer_result_artifact_input_binding(
  value : ClientInferResultArtifactInput,
  occurrence : ClientInferOccurrence,
  input : @execution.CompletedOutput,
) -> Result[(String, String), ClientInferCallScopeIssue] {
  if !physical_equal(value.occurrence, occurrence) ||
    !physical_equal(value.input, input) ||
    !client_infer_result_artifact_original_current(value) {
    return Err(ForeignInput)
  }
  Ok(
    (
      value.interface.input_name,
      client_infer_result_artifact_original_cids(value).0,
    ),
  )
}

///|
/// Checked import cardinality only; this grants no Artifact or input borrow.
pub fn client_infer_occurrence_result_import_count(
  occurrence : ClientInferOccurrence,
) -> Int32 {
  let imports = client_infer_occurrence_result_import_bound(occurrence)
  let mut count = 0
  for index in 0..<imports {
    if client_graph_unit_result_import_edge(
        occurrence.owner.graph,
        occurrence.task,
        index,
      )
      is Some(_) {
      count += 1
    }
  }
  count
}

///|
/// Upper ordinal of the Unit's imports. Individual choices still bind their
/// actual receiving Task, including after a checked Unit is split.
pub fn client_infer_occurrence_result_import_bound(
  occurrence : ClientInferOccurrence,
) -> Int32 {
  @checked.unit_result_import_count(
    @strategy.graph_program(occurrence.owner.graph),
    occurrence.stage,
  ).unwrap_or(0)
}

///|
/// Borrow one checked import coordinate without building a result inventory.
pub fn client_infer_occurrence_result_import_at(
  occurrence : ClientInferOccurrence,
  index : Int32,
) -> (Int32, String)? {
  guard client_graph_unit_result_import_edge(
      occurrence.owner.graph,
      occurrence.task,
      index,
    )
    is Some(_) else {
    return None
  }
  let program = @strategy.graph_program(occurrence.owner.graph)
  client_unit_result_import_at(program, occurrence.stage, index)
}

///|
/// Resolve the checked stage identity, even when two Units have equal rows.
pub fn client_unit_result_import_at(
  program : @checked.CheckedProgram,
  consumer : Int32,
  index : Int32,
) -> (Int32, String)? {
  guard @checked.unit_result_import_at(program, consumer, index)
    is Some(imported) else {
    return None
  }
  let site = @context.result_import_type_site(imported.row)
  guard site.stage == consumer &&
    site.requirement is @context.Result(name, original, _) &&
    name == imported.input_name else {
    return None
  }
  let identity = @checked.source_identity(program)
  for unit in 0..<consumer {
    if @context.program_identity_stage_at(identity, unit) is Some(candidate) &&
      physical_equal(candidate, original) &&
      @checked.unit_definition_cid(program, unit) ==
      Some(imported.producer_unit_definition_cid) {
      return Some((unit, imported.result_name))
    }
  }
  None
}

///|
/// Select one checked receiving edge on the original Whole graph. A matching
/// producer Result alone is insufficient when two ports import the same view.
pub fn client_infer_whole_result_input_edge(
  occurrence : ClientInferOccurrence,
  index : Int32,
  run : @strategy.CapturedDAG,
  port : @results.ResultPort,
) -> Int32? {
  let graph = @strategy.captured_dag_graph(run)
  guard client_infer_occurrence_matches(occurrence, occurrence.owner) &&
    @strategy.source_inputs_dag_matches_original(graph, occurrence.owner.graph) &&
    client_whole_unit_result_import_edge(run, occurrence.task, index)
    is Some(edge) &&
    @strategy_view.graph_result_input_port(graph, edge) is Ok(Some(actual)) &&
    physical_equal(actual, port) else {
    return None
  }
  Some(edge)
}

///|
/// Select the existing physical edge for a checked Result import at a Task.
pub fn client_whole_unit_result_import_edge(
  run : @strategy.CapturedDAG,
  task : Int32,
  index : Int32,
) -> Int32? {
  client_graph_unit_result_import_edge(
    @strategy.captured_dag_graph(run),
    task,
    index,
  )
}

///|
/// The same checked import edge before and after the physical task starts.
pub fn client_graph_unit_result_import_edge(
  graph : @strategy_view.CheckedDAG,
  task : Int32,
  index : Int32,
) -> Int32? {
  let program = @strategy.graph_program(graph)
  guard @strategy.graph_task_unit_index(graph, task) is Some(unit) &&
    @strategy_view.graph_task_owner(graph, task) is Some(owner) &&
    @checked.unit_result_import_at(program, unit, index) is Some(imported) else {
    return None
  }
  let prepared = @lower.bound_preparation(owner)
  let pipeline = @lower.pipeline(prepared)
  let mut slot = None
  for i in 0..<@pipeline.input_count(pipeline) {
    if @pipeline.input_at(pipeline, i).map(value => value.0) ==
      Some(imported.input_name) {
      guard slot is None else { return None }
      slot = Some(i)
    }
  }
  guard slot is Some(slot) else { return None }
  let mut selected = None
  for i in 0..<@strategy.graph_data_count(graph) {
    let edge = @strategy.graph_data_at(graph, i).unwrap()
    if @strategy.data_edge_consumer(edge) != task {
      continue
    }
    let target = match @strategy.data_edge_operation_input(edge) {
      Some((step, input)) =>
        @lower.node_at(prepared, step).bind(node => {
          @lower.node_input_target(node, input)
        })
      None => Some(@pipeline.Input(@strategy.data_edge_input(edge)))
    }
    if target != Some(@pipeline.Input(slot)) {
      continue
    }
    guard selected is None &&
      @strategy_view.graph_result_input_port(graph, i) is Ok(Some(_)) else {
      return None
    }
    selected = Some(i)
  }
  selected
}

///|
/// Match a receiving import to the exact previously staged Reader. The
/// Artifact and Manifest remain borrowed from the original producer Run.
pub fn client_infer_whole_result_reader_matches(
  occurrence : ClientInferOccurrence,
  import_index : Int32,
  artifact : ClientWholeLocalResultArtifact,
  manifest : ClientWholeLocalResultManifest,
  read : @execution.ProducerRead,
) -> Bool {
  prepare_client_infer_whole_result_reader(
    occurrence, import_index, artifact, manifest, read,
  )
  is Some(_)
}

///|
/// Original checked receiving edge after matching its actual staged Reader.
/// Its authority is limited to reobserving the already installed retention.
struct ClientInferWholeResultReaderOriginal {
  occurrence : ClientInferOccurrence
  import_index : Int32
  artifact : ClientWholeLocalResultArtifact
  manifest : ClientWholeLocalResultManifest
  edge : Int32
  read : @execution.ProducerRead
}

///|
pub fn prepare_client_infer_whole_result_reader(
  occurrence : ClientInferOccurrence,
  import_index : Int32,
  artifact : ClientWholeLocalResultArtifact,
  manifest : ClientWholeLocalResultManifest,
  read : @execution.ProducerRead,
) -> ClientInferWholeResultReaderOriginal? {
  let owner = artifact.invocation.owner
  guard client_whole_local_result_manifest_member(manifest, artifact)
    is Some(index) &&
    @strategy.captured_completed_unit_result_export_original(
      artifact.custody,
      owner.results,
      index,
    )
    is Some((port, receipt)) &&
    physical_equal(receipt, artifact.export_receipt) &&
    client_infer_whole_result_input_edge(
      occurrence,
      import_index,
      owner.run,
      port,
    )
    is Some(edge) &&
    @strategy.captured_completed_unit_result_input_matches(
      artifact.custody,
      edge,
      read,
    ) else {
    return None
  }
  Some({ occurrence, import_index, artifact, manifest, edge, read, })
}

///|
pub fn client_infer_whole_result_reader_retained(
  original : ClientInferWholeResultReaderOriginal,
) -> Bool {
  @strategy.captured_completed_unit_result_input_retained(
    original.artifact.custody,
    original.edge,
    original.read,
  )
}
