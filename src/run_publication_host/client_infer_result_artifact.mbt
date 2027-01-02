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
    ClientInferWholeResultReaderOriginal,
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
  saved_effect_result_import(
    saved, occurrence, plan, import_index, artifact, manifest,
  )
  is Some(_)
}

///|
fn saved_effect_result_import(
  saved : ClientInferSavedCallScope,
  occurrence : ClientInferOccurrence,
  plan : ClientInferPlanGraph,
  import_index : Int32,
  artifact : ClientEffectLocalResultArtifact,
  manifest : ClientEffectLocalManifest,
) -> @checked.BuiltResultInterface? {
  let owner = artifact.invocation.owner
  guard client_infer_saved_call_scope_matches_occurrence(
      saved, occurrence, plan,
    ) &&
    saved.compiled.compilation is Effects(allowed) &&
    physical_equal(allowed.compilation.owner, owner) &&
    client_effect_local_artifact_run_definition_cid(artifact) ==
    Some(@publication.publication_contract_identity(saved.definition)) &&
    effect_result_import(occurrence, import_index, artifact, manifest)
    is Some(port) else {
    return None
  }
  let interface = port.interface
  let artifact_cid = client_effect_local_result_artifact_cid(artifact)
  guard saved.result_inputs.any(original => {
      original == (interface.input_name, artifact_cid, manifest.cid)
    }) &&
    (saved.available)() else {
    return None
  }
  Some(interface)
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
  guard saved_effect_result_import(
      saved,
      occurrence,
      saved.plan,
      import_index,
      artifact,
      manifest,
    )
    is Some(interface) else {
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
// The checked import identifies the same producer before a new Model call
// and when a saved Model scope borrows its already retained result.
fn checked_result_import(
  occurrence : ClientInferOccurrence,
  import_index : Int32,
  producer_unit : Int32,
  unit_definition_cid : String,
  result_name : String,
) -> @strategy_view.CheckedOperandResultImport? {
  let program = @strategy.graph_program(occurrence.owner.graph)
  guard producer_unit < occurrence.stage &&
    occurrence.input.provenance
    .result_imports()
    .iter()
    .find_first(port => port.ordinal == import_index)
    is Some(port) &&
    client_unit_result_import_at(program, occurrence.stage, import_index)
    is Some((original_unit, _)) &&
    original_unit == producer_unit &&
    port.interface.producer_unit_definition_cid == unit_definition_cid &&
    port.interface.result_name == result_name else {
    return None
  }
  Some(port)
}

///|
fn effect_result_import(
  occurrence : ClientInferOccurrence,
  import_index : Int32,
  artifact : ClientEffectLocalResultArtifact,
  manifest : ClientEffectLocalManifest,
) -> @strategy_view.CheckedOperandResultImport? {
  let owner = artifact.invocation.owner
  guard artifact.source is ResultSource(_, definition) &&
    checked_result_import(
      occurrence,
      import_index,
      artifact.invocation.unit,
      definition.unit_definition_cid,
      definition.result_name,
    )
    is Some(port) &&
    client_effect_local_artifact_matches_computation(artifact, owner) &&
    client_effect_local_manifest_matches(
      manifest,
      owner,
      artifact.invocation,
      manifest.artifacts,
    ) &&
    manifest.artifacts.any(original => physical_equal(original, artifact)) else {
    return None
  }
  Some(port)
}

///|
priv enum ClientInferEffectResultLoan {
  CheckedTask
  FixedPrefix(
    @execution.GeneratedSequence,
    Array[(Int32, Int32, @execution.FixedRelationRead)],
    @execution.CompletedSegmentInputs,
  )
}

///|
// The checked import identifies the producer Result port. The live Task
// loan or the completed fixed prefix proves which view the Model received.
fn client_infer_effect_result_input_lent(
  occurrence : ClientInferOccurrence,
  input : @execution.CompletedOutput,
  port : @strategy_view.CheckedOperandResultImport,
  artifact : ClientEffectLocalResultArtifact,
  loan : ClientInferEffectResultLoan,
) -> Bool {
  let graph = occurrence.owner.graph
  let provenance = occurrence.input.provenance
  guard artifact.source is ResultSource(borrow, _) &&
    @execution.completed_output_available(input) &&
    physical_equal(
      graph,
      @strategy.checked_effect_computation_graph(
        artifact.invocation.owner.graph,
      ),
    ) else {
    return false
  }
  guard physical_equal(
    port.port,
    @execution.managed_result_occurrence_port(
      @strategy.captured_any_result_borrow_occurrence(borrow),
    ),
  ) else {
    return false
  }
  match loan {
    CheckedTask =>
      artifact.custody is AcquiredUnit(pin) &&
      @strategy.captured_effect_local_unit_result_reaches_task(
        pin,
        borrow,
        provenance,
        port.edge_index,
        occurrence.task,
        input,
        64,
        @strategy.graph_data_count(graph),
      )
    FixedPrefix(sequence, bindings, completed) =>
      physical_equal(
        @execution.generated_sequence_owner(sequence),
        occurrence.preparation,
      ) &&
      @execution.completed_output_matches_port(
        input,
        occurrence.preparation,
        provenance.operand_target(),
      ) &&
      @strategy.captured_any_result_borrow_export_original_output(
        borrow,
        artifact.export_receipt,
      )
      is Some(original) &&
      client_infer_result_input_slot(occurrence, port.interface) is Some(slot) &&
      completed_result_import_matches(input, sequence, bindings, completed) &&
      @execution.completed_segment_inputs_has_original_pipeline_input(
        completed,
        occurrence.preparation,
        slot,
        original,
      )
  }
}

///|
/// Bind an actual checked Result import before Model dispatch. Equal rows,
/// raw Source identities or another read of that producer are not substitutes
/// for the inputs retained by this completed prefix's original provider.
/// The bounded borrowed wrapper uses existing Common preparation overhead;
/// variable Artifact bodies and retained inventories keep their original owner.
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
) -> Result[ClientInferResultArtifactInput, ClientInferCallScopeIssue] {
  guard client_infer_occurrence_matches_plan(occurrence, plan) &&
    effect_result_import(occurrence, import_index, artifact, manifest)
    is Some(port) &&
    client_infer_effect_result_input_lent(
      occurrence,
      input,
      port,
      artifact,
      FixedPrefix(sequence, bindings, completed),
    ) else {
    return Err(ForeignInput)
  }
  Ok({
    occurrence,
    input,
    original: Effect(artifact, manifest),
    interface: port.interface,
    restored_from: None,
  })
}

///|
/// Issue the same port binding from an already committed predecessor and
/// the selected Model's exact completed input, without reopening the Result.
pub fn prepare_client_infer_retained_effect_result_artifact_input(
  occurrence : ClientInferOccurrence,
  plan : ClientInferPlanGraph,
  input : @execution.CompletedOutput,
  import_index : Int32,
  artifact : ClientEffectLocalResultArtifact,
  manifest : ClientEffectLocalManifest,
) -> Result[ClientInferResultArtifactInput, ClientInferCallScopeIssue] {
  guard client_infer_occurrence_matches_plan(occurrence, plan) &&
    effect_result_import(occurrence, import_index, artifact, manifest)
    is Some(port) &&
    client_infer_effect_result_input_lent(
      occurrence,
      input,
      port,
      artifact,
      CheckedTask,
    ) else {
    return Err(ForeignInput)
  }
  Ok({
    occurrence,
    input,
    original: Effect(artifact, manifest),
    interface: port.interface,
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
  guard client_infer_occurrence_matches_plan(occurrence, plan) &&
    physical_equal(owner.scope.origin.compiled.owner, occurrence.owner) &&
    checked_result_import(
      occurrence,
      import_index,
      artifact.invocation.unit,
      artifact.source.unit_definition_cid,
      artifact.source.result_name,
    )
    is Some(port) &&
    client_whole_local_result_manifest_matches(manifest, artifact) else {
    return None
  }
  Some(port.interface)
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
  reader : ClientInferWholeResultReaderOriginal,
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
    is Some(interface) &&
    physical_equal(reader.occurrence, occurrence) &&
    reader.import_index == import_index &&
    physical_equal(reader.artifact, artifact) &&
    physical_equal(reader.manifest, manifest) &&
    client_infer_whole_result_reader_retained(reader) else {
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
// Both producers must cross the same completed receiving prefix. The producer
// proof remains specific to the retained representation used by that prefix.
fn completed_result_import_matches(
  input : @execution.CompletedOutput,
  sequence : @execution.GeneratedSequence,
  bindings : Array[(Int32, Int32, @execution.FixedRelationRead)],
  completed : @execution.CompletedSegmentInputs,
) -> Bool {
  @execution.completed_fixed_segment_inputs_output(
    completed, sequence, bindings,
  )
  is Some(actual) &&
  physical_equal(actual, input)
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
/// Borrow the provenance of the exact retained producer Result. The Unit
/// can expose other Results with the same schema and different Source inputs.
fn client_infer_whole_result_provenance(
  artifact : ClientWholeLocalResultArtifact,
  manifest : ClientWholeLocalResultManifest,
  edge_index : Int32,
) -> @strategy_view.CheckedOperandProvenance? {
  let owner = artifact.invocation.owner
  let graph = @strategy.captured_dag_graph(owner.run)
  guard client_whole_local_result_manifest_member(manifest, artifact)
    is Some(index) &&
    @strategy.captured_completed_unit_result_at(owner.results, index)
    is Some(borrow) &&
    @strategy.graph_data_at(graph, edge_index) is Some(edge) &&
    @strategy_view.graph_result_input_port(graph, edge_index) is Ok(Some(port)) else {
    return None
  }
  let result = @strategy.captured_any_result_borrow_occurrence(borrow)
  guard physical_equal(port, @execution.managed_result_occurrence_port(result)) &&
    @strategy_view.checked_result_provenance(
      graph,
      @strategy.data_edge_producer(edge),
      result,
    )
    is Ok(provenance) else {
    return None
  }
  Some(provenance)
}

///|
/// A Source inherited through an import is owned by that import's producer.
/// A missing local slot cannot be covered by an unrelated sibling Result.
fn client_infer_whole_result_source_original(
  artifact : ClientWholeLocalResultArtifact,
  provenance : @strategy_view.CheckedOperandProvenance,
  address : @strategy_view.SourceOccurrenceAddress,
  slot : Int32,
) -> ClientInferSourceInput? {
  let run = artifact.invocation.owner.run
  let pending = [(artifact, provenance)]
  let visited = Set([])
  let mut found : ClientInferSourceInput? = None
  while pending.pop() is Some((artifact, provenance)) {
    let owner = artifact.invocation.owner
    if owner.sources.get(slot) is Some(original) {
      if found is Some(previous) &&
        (
          !physical_equal(previous.source, original.source) ||
          !same_effect_model_source_original(
            previous.observation,
            original.observation,
          )
        ) {
        return None
      }
      found = Some(original)
      continue
    }
    guard client_whole_local_unit_import_artifacts(owner) is Ok(imports) else {
      return None
    }
    let mut traversed = false
    for port in provenance.result_imports() {
      if visited.contains(port.edge_index) {
        traversed = true
        continue
      }
      let bound = imports
        .iter()
        .find_first(imported => physical_equal(imported.0, port.interface))
      guard bound is Some((_, original, manifest)) &&
        original.invocation.owner.unit < owner.unit &&
        physical_equal(original.invocation.owner.run, run) else {
        return None
      }
      guard client_infer_whole_result_provenance(
          original,
          manifest,
          port.edge_index,
        )
        is Some(selected) &&
        @strategy_view.checked_operand_source_receipts(selected) is Ok(receipts) else {
        return None
      }
      if receipts.contains(address) {
        traversed = true
        visited.insert(port.edge_index)
        pending.push((original, selected))
      }
    }
    guard traversed else { return None }
  }
  found
}

///|
/// Both the live and restored Scope seal the same checked receipt projection.
fn client_infer_whole_result_sources_match(
  artifact : ClientWholeLocalResultArtifact,
  manifest : ClientWholeLocalResultManifest,
  reader : ClientInferWholeResultReaderOriginal,
  supplied : ClientInferComposedSources?,
) -> Bool {
  guard client_infer_whole_result_reader_retained(reader) &&
    client_infer_whole_result_provenance(artifact, manifest, reader.edge)
    is Some(selected) &&
    @strategy_view.checked_operand_source_receipts(selected) is Ok(required) else {
    return false
  }
  let producer = artifact.invocation.owner
  guard supplied is Some(tuple) else {
    return required.is_empty() &&
      physical_equal(
        producer.scope.origin.compiled.owner,
        reader.occurrence.owner,
      ) &&
      client_whole_local_unit_source_free_original(
        reader.occurrence,
        producer.run,
      )
  }
  // A Lookup in the consumer does not replace any of this Whole producer's
  // Direct receipts. The original receiving occurrence and lineage still
  // determine exactly which producer receipts must match.
  guard client_infer_composed_sources_original(tuple, reader.occurrence) else {
    return false
  }
  let graph = @strategy.captured_dag_graph(producer.run)
  guard graph.bound_source_decisions() is Ok(decisions) &&
    physical_equal(decisions, tuple.decisions) else {
    return false
  }
  let found = Set([])
  // Receiving aliases share the receipt at their checked Direct slot.
  // The address check still rejects a second slot claiming that occurrence.
  for slot in client_infer_source_port_slots(tuple.ports) {
    guard graph.direct_source_decision(slot) is Ok(decision) else {
      return false
    }
    let address = decision.occurrence_address()
    if !required.contains(address) {
      continue
    }
    guard !found.contains(address) &&
      tuple.inputs.get(slot) is Some(actual) &&
      client_infer_whole_result_source_original(
        artifact, selected, address, slot,
      )
      is Some(original) &&
      physical_equal(original.source, actual.source) &&
      same_effect_model_source_original(
        original.observation,
        actual.observation,
      ) else {
      return false
    }
    found.insert(address)
  }
  found.length() == required.length()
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
/// The recorded Effect Result can carry its own producer's Source lineage.
/// This is used after validating the actual restored manifest and Result.
fn ClientInferResultArtifactInput::recorded_effect_source_receipts(
  self : Self,
  definition : @publication.PublicationContract,
) -> @strategy_view.CheckedSourceReceipts? {
  guard self.original is Effect(artifact, _) &&
    artifact.source is ResultSource(borrow, _) &&
    client_effect_local_artifact_run_definition_cid(artifact) ==
    Some(@publication.publication_contract_identity(definition)) else {
    return None
  }
  let graph = self.occurrence.owner.graph
  let original = @strategy.captured_any_result_borrow_occurrence(borrow)
  let target = @results.port_target(
    @execution.managed_result_occurrence_port(original),
  )
  guard @strategy_view.graph_stage_target_task(
      graph,
      artifact.invocation.unit,
      target,
    )
    is Some(task) &&
    @strategy_view.checked_result_provenance(graph, task, original)
    is Ok(provenance) &&
    @strategy_view.checked_operand_source_receipts(provenance) is Ok(receipts) else {
    return None
  }
  Some(receipts)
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
// Resolve the checked interface only when the original port reaches this Task.
fn client_infer_direct_result_interface(
  occurrence : ClientInferOccurrence,
  index : Int32,
) -> @checked.BuiltResultInterface? {
  let graph = occurrence.owner.graph
  guard client_graph_unit_result_import_edge(graph, occurrence.task, index)
    is Some(_) else {
    return None
  }
  @checked.unit_result_import_at(
    @strategy.graph_program(graph),
    occurrence.stage,
    index,
  )
}

///|
fn client_infer_reached_result_interface(
  occurrence : ClientInferOccurrence,
  ordinal : Int32,
) -> @checked.BuiltResultInterface? {
  let original = occurrence.input.provenance
  for entry in original.result_imports() {
    if entry.ordinal == ordinal {
      return Some(entry.interface)
    }
  }
  None
}

///|
fn client_infer_scope_result_position(
  scope : ClientInferCallScope,
  ordinal : Int32,
) -> Int32? {
  guard client_infer_reached_result_interface(scope.plan.occurrence, ordinal)
    is Some(interface) else {
    return None
  }
  let mut position = None
  for index, input in scope.original_result_inputs {
    if physical_equal(input.interface, interface) {
      guard position is None else { return None }
      position = Some(index)
    }
  }
  position
}

///|
/// Checked import cardinality only; this grants no Artifact or input borrow.
pub fn client_infer_occurrence_result_import_count(
  occurrence : ClientInferOccurrence,
) -> Int32 {
  let imports = client_infer_occurrence_result_import_bound(occurrence)
  let mut count = 0
  for index in 0..<imports {
    if client_infer_direct_result_interface(occurrence, index) is Some(_) {
      count += 1
    }
  }
  count
}

///|
/// Only an import on the exact Model operand can supply its original Reader.
pub fn client_infer_occurrence_has_result_operand(
  occurrence : ClientInferOccurrence,
) -> Bool {
  let provenance = occurrence.input.provenance
  guard client_infer_checked_receiving_edge(occurrence) is Some(edge) else {
    return false
  }
  provenance.result_imports().iter().any(port => port.edge_index == edge)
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
pub fn client_infer_occurrence_reached_result_import_at(
  occurrence : ClientInferOccurrence,
  ordinal : Int32,
) -> (Int32, String)? {
  guard client_infer_reached_result_interface(occurrence, ordinal) is Some(_) else {
    return None
  }
  client_unit_result_import_at(
    @strategy.graph_program(occurrence.owner.graph),
    occurrence.stage,
    ordinal,
  )
}

///|
pub fn client_infer_occurrence_uses_result_input(
  occurrence : ClientInferOccurrence,
  input : ClientWholeUnitResultInput,
) -> Bool {
  occurrence.input.provenance
  .result_imports()
  .iter()
  .any(port => {
    port.ordinal == input.index &&
    port.receiver.consumer == input.task &&
    port.edge_index == input.edge &&
    physical_equal(port.interface, input.interface)
  })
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
    @checked.unit_result_import_at(program, unit, index) is Some(imported) else {
    return None
  }
  let mut selected = None
  for i in 0..<@strategy.graph_data_count(graph) {
    let edge = @strategy.graph_data_at(graph, i).unwrap()
    if @strategy.data_edge_consumer(edge) != task {
      continue
    }
    match @strategy_view.graph_result_input_binding(graph, i) {
      Ok(Some((original, _))) if physical_equal(imported, original) => {
        guard selected is None else { return None }
        selected = Some(i)
      }
      Ok(_) => ()
      Err(_) => return None
    }
  }
  selected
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
pub fn client_infer_whole_result_reader_retained(
  original : ClientInferWholeResultReaderOriginal,
) -> Bool {
  let owner = original.artifact.invocation.owner
  let occurrence = original.occurrence
  let provenance = occurrence.input.provenance
  @strategy.captured_completed_unit_result_input_retained(
    original.artifact.custody,
    original.edge,
    original.read,
  ) &&
  provenance
  .result_imports()
  .iter()
  .any(port => {
    port.ordinal == original.import_index &&
    port.edge_index == original.edge &&
    (
      port.receiver.consumer == occurrence.task ||
      @strategy.captured_result_input_reaches_task(
        owner.run,
        provenance,
        original.edge,
        occurrence.task,
        64,
        @strategy.graph_data_count(occurrence.owner.graph),
      )
    )
  })
}

///|
/// Only the exact checked operand supplies mapped rows. An inherited Result
/// remains ancestry evidence and keeps its existing reachability check.
pub fn client_infer_whole_result_matches_mapped_input(
  original : ClientInferWholeResultReaderOriginal,
  occurrence : ClientInferOccurrence,
  rows : @execution.PreparedInferRows,
) -> Bool {
  let provenance = occurrence.input.provenance
  guard physical_equal(original.occurrence, occurrence) &&
    client_infer_checked_receiving_edge(occurrence) is Some(edge) else {
    return false
  }
  if original.edge == edge {
    return @execution.prepared_infer_rows_producer_read(rows).map(read => {
        physical_equal(read, original.read)
      }) ==
      Some(true)
  }
  provenance
  .result_imports()
  .iter()
  .any(port => {
    port.edge_index == original.edge &&
    port.ordinal == original.import_index &&
    port.receiver.consumer < occurrence.task
  })
}

///|
/// Keep the installed original Result binding. Inherited evidence contains
/// the earlier Reader's committed identity and never supplies it to INFER.
pub fn retain_client_infer_whole_result_reader(
  occurrence : ClientInferOccurrence,
  input : ClientWholeUnitResultInput,
) -> ClientInferWholeResultReaderOriginal? {
  let owner = input.artifact.invocation.owner
  guard client_infer_occurrence_matches(occurrence, occurrence.owner) &&
    @strategy.graph_matches_original_source_view(
      @strategy.captured_dag_graph(owner.run),
      occurrence.owner.graph,
    ) &&
    client_infer_reached_result_interface(occurrence, input.index)
    is Some(interface) &&
    physical_equal(interface, input.interface) &&
    client_whole_local_result_manifest_member(input.manifest, input.artifact)
    is Some(_) else {
    return None
  }
  let original = {
    occurrence,
    import_index: input.index,
    artifact: input.artifact,
    manifest: input.manifest,
    edge: input.edge,
    read: input.read,
  }
  if client_infer_whole_result_reader_retained(original) {
    Some(original)
  } else {
    None
  }
}

///|
/// A split Model receives the checked operation's completed input. The same
/// edge proof handles preceding Compute and an installed direct Result port.
pub fn prepare_client_infer_retained_whole_result_artifact_input(
  occurrence : ClientInferOccurrence,
  plan : ClientInferPlanGraph,
  import_index : Int32,
  input : @execution.CompletedOutput,
  artifact : ClientWholeLocalResultArtifact,
  manifest : ClientWholeLocalResultManifest,
  original : ClientInferWholeResultReaderOriginal,
) -> Result[ClientInferResultArtifactInput, ClientInferCallScopeIssue] {
  let provenance = occurrence.input.provenance
  guard physical_equal(original.occurrence, occurrence) &&
    original.import_index == import_index &&
    physical_equal(original.artifact, artifact) &&
    physical_equal(original.manifest, manifest) &&
    client_infer_occurrence_operand_slot(occurrence) is Some(_) &&
    @strategy.captured_operand_completion_matches(
      artifact.invocation.owner.run,
      provenance,
      occurrence.task,
      input,
    ) &&
    whole_result_import_interface(
      occurrence, plan, import_index, artifact, manifest,
    )
    is Some(interface) &&
    client_infer_whole_result_reader_retained(original) else {
    return Err(ForeignInput)
  }
  Ok({
    occurrence,
    input,
    original: Whole(artifact, manifest, original),
    interface,
    restored_from: None,
  })
}

///|
/// Compare the exact live Model receiving port to the receipt for its row
/// view. An inherited import can prove ancestry but cannot supply this view.
fn client_infer_input_receipt_matches(
  occurrence : ClientInferOccurrence,
  input : @execution.CompletedOutput,
  receipt : @execution.CompletedRelationExportReceipt,
  bindings : Array[ClientInferResultArtifactInput],
) -> Bool {
  guard @execution.completed_relation_export_matches_output(receipt, input) else {
    return false
  }
  let provenance = occurrence.input.provenance
  guard client_infer_checked_receiving_edge(occurrence) is Some(edge) &&
    provenance
    .result_imports()
    .iter()
    .find_first(port => port.edge_index == edge)
    is Some(port) else {
    return client_infer_original_input_matches_output(occurrence, input)
  }
  bindings.any(binding => {
    if !physical_equal(binding.occurrence, occurrence) ||
      !physical_equal(binding.input, input) ||
      !physical_equal(binding.interface, port.interface) {
      return false
    }
    match binding.original {
      Effect(artifact, _) =>
        client_infer_effect_result_input_lent(
          occurrence,
          input,
          port,
          artifact,
          CheckedTask,
        )
      Whole(_, _, original) =>
        original.edge == edge &&
        physical_equal(original.occurrence, occurrence) &&
        @execution.producer_read_has_exact_output(original.read, input) &&
        @execution.producer_read_matches_operation_input(
          original.read,
          occurrence.preparation,
          occurrence.step,
          0,
        ) &&
        client_infer_whole_result_reader_retained(original)
    }
  })
}
