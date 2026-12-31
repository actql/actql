///|
// Pure compiler inputs belonging to one original checked keyed join. Retained
// sequences and port indices are not completed rows, access or an IO grant.
priv struct ClientKeyedPlanFragmentInputs {
  program : PreparedClientProgram
  preparation : @lower.BoundPrepared
  task : Int32
  acquisition : ClientKeyedAcquisition
  left : ClientTaskPipelineInput
  joined : ClientTaskPipelineInput
  left_input : Int32
  right_input : Int32
  left_port : String
  right_port : String
  left_target : @pipeline.Target
  join_step : Int32
  final_step : Int32
  left_node_id : String
  joined_node_id : String
}

///|
fn client_keyed_plan_acquisition_matches(
  acquisition : ClientKeyedAcquisition,
  occurrence : ClientInferOccurrence,
) -> Bool {
  match acquisition.program {
    KeyedPure(original) => physical_equal(original, occurrence.owner)
    KeyedEffect(original) =>
      client_infer_occurrence_matches_effect(occurrence, original)
  }
}

///|
// Common immutable compiler binding, after the Model or Source-only caller
// has selected its actual checked occurrence. This is no execution original,
// physical input, Model stand-in or authority to open a Source.
fn client_keyed_plan_program_matches(
  acquisition : ClientKeyedAcquisition,
  program : PreparedClientProgram,
) -> Bool {
  match acquisition.program {
    KeyedPure(original) => physical_equal(original, program)
    KeyedEffect(original) =>
      physical_equal(
        @strategy.checked_effect_computation_graph(original.graph),
        program.graph,
      ) &&
      physical_equal(original.source, program.source)
  }
}

///|
/// The Model receives an existing graph edge, which must carry the original
/// Lookup in its checked left lineage. A completion-only dependency cannot
/// supply Model rows.
fn prepare_client_keyed_plan_fragment_inputs(
  occurrence : ClientInferOccurrence,
  acquisition : ClientKeyedAcquisition,
  sequence_limits : @lower.SequenceLimits,
  max_nodes : Int32,
) -> Result[ClientKeyedPlanFragmentInputs, ClientInferPlanGraphIssue] {
  let owner = occurrence.owner
  guard client_keyed_plan_acquisition_matches(acquisition, occurrence) &&
    client_infer_occurrence_matches_keyed_source(occurrence, acquisition) else {
    return Err(UnsupportedProgram)
  }
  prepare_client_keyed_plan_fragment_inputs_original(
    owner, acquisition, sequence_limits, max_nodes,
  )
}

///|
/// Verify the checked DataEdge at the consumer operand and trace its original
/// producer. A supplied declaration has no previously computed ancestry.
fn client_keyed_operation_lineage(
  graph : @strategy.CheckedDAG,
  task : Int32,
  step : Int32,
  max_work : Int32,
) -> Result[@strategy_view.CheckedSourceLineage?, @strategy.GraphIssue] {
  guard @strategy.graph_task_unit_index(graph, task) is Some(stage) &&
    @strategy.graph_stage_operation_task(graph, stage, step) == Some(task) &&
    @strategy.graph_task_owner(graph, task) is Some(owner) &&
    @lower.node_at(@lower.bound_preparation(owner), step) is Some(operation) &&
    @lower.payload(operation) is (@lower.Infer(_) | @lower.Serialize(_)) &&
    @lower.node_input_target(operation, 0) is Some(target) else {
    return Err(@strategy_view.GraphIssue::ForeignPort(task, 0))
  }
  let mut remaining = max_work
  for edge in graph.data_iter() {
    if remaining <= 0 {
      return Err(@strategy_view.GraphIssue::WorkLimit)
    }
    remaining -= 1
    let origin = @strategy.data_edge_input_origin(edge)
    let receives = match origin {
      @execution.OperationOperand(operation, operand) =>
        operation == step && operand == 0
      @execution.DeclaredInput(input) => target == @pipeline.Input(input)
    }
    if edge.consumer != task || !receives {
      continue
    }
    let same_target = match target {
      @pipeline.Step(_) => edge.source_input is None && edge.target == target
      @pipeline.Input(input) => edge.source_input == Some(input)
    }
    guard @strategy.graph_task_input_origin_at(graph, task, edge.input) == Some(origin) else {
      return Err(@strategy_view.GraphIssue::ForeignPort(task, edge.input))
    }
    guard same_target &&
      @strategy.graph_task_unit_index(graph, edge.producer) is Some(producer) else {
      return Err(@strategy_view.GraphIssue::ForeignPort(task, edge.input))
    }
    return graph.checked_source_lineage(producer, edge.target, remaining).map(
      path => Some(path),
    )
  }
  Ok(None)
}

///|
fn prepare_client_keyed_plan_fragment_inputs_original(
  program : PreparedClientProgram,
  acquisition : ClientKeyedAcquisition,
  sequence_limits : @lower.SequenceLimits,
  max_nodes : Int32,
) -> Result[ClientKeyedPlanFragmentInputs, ClientInferPlanGraphIssue] {
  let graph = program.graph
  let preparation = acquisition.owner
  let join_step = @acquisition.keyed_join_step(acquisition.binding.join)
  let left_target = @acquisition.keyed_join_left(acquisition.binding.join)
  guard client_keyed_plan_program_matches(acquisition, program) &&
    @strategy_view.graph_checked_source_lookup_port(graph, acquisition.check)
    is Some(right) &&
    @strategy.graph_task_owner(graph, right.consumer) is Some(owner) &&
    physical_equal(owner, preparation) &&
    @strategy.graph_task_input_origins(graph, right.consumer) is Some(origins) &&
    origins.length() <= max_nodes else {
    return Err(UnsupportedProgram)
  }
  let task = right.consumer
  let prepared = @lower.bound_preparation(preparation)
  guard client_keyed_plan_left_input(origins, join_step, left_target)
    is Some(left_slot) &&
    left_slot != right.input &&
    client_task_fragment_input(prepared, left_slot, origins[left_slot])
    is Some((left_port, _)) &&
    client_task_fragment_input(prepared, right.input, origins[right.input])
    is Some((right_port, _)) else {
    return Err(UnsupportedProgram)
  }
  let joined = match
    prepare_prepared_client_task_pipeline_input(program, task, sequence_limits) {
    Ok(value) => value
    Err(issue) => return Err(Input(Pipeline(issue)))
  }
  let left : ClientTaskPipelineInput = {
    ..joined,
    end_step: join_step,
    output: left_port,
    selected: Some(join_step),
    first_sequence_step: join_step,
    sequence_end: join_step,
    emission: None,
  }
  let prefix = "task_" + task.to_string() + "_lookup_" + join_step.to_string()
  Ok({
    program,
    preparation,
    task,
    acquisition,
    left,
    joined,
    left_input: left_slot,
    right_input: right.input,
    left_port,
    right_port,
    left_target,
    join_step,
    final_step: joined.end_step,
    left_node_id: prefix + "_left",
    joined_node_id: client_compilation_task_node_id(task),
  })
}

///|
fn client_keyed_plan_left_input(
  origins : ArrayView[@execution.TaskInputOrigin],
  join_step : Int32,
  left_target : @pipeline.Target,
) -> Int32? {
  let mut found = None
  for index, origin in origins {
    let matches = match origin {
      @execution.OperationOperand(step, operand) =>
        step == join_step && operand == 0
      @execution.DeclaredInput(input) => left_target == @pipeline.Input(input)
    }
    if matches {
      guard found is None else { return None }
      found = Some(index)
    }
  }
  found
}

///|
// Both measurements use the same filtered emitter as construction. Their
// containing Request must reserve the complete simultaneous geometry before
// the issuer runs; a tuple of byte counts is not a capacity token.
fn measure_client_keyed_plan_fragments(
  original : ClientKeyedPlanFragmentInputs,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  (ClientTaskFragmentConstruction, ClientTaskFragmentConstruction),
  ClientInferPlanGraphIssue,
] {
  let before = match
    measure_client_task_fragment_construction(
      original.preparation,
      original.left_target,
      original.left_node_id,
      original.left,
      max_wire_bytes,
      max_nodes,
      max_depth,
      source_selection=Some([original.left_input]),
    ) {
    Ok(value) => value
    Err(issue) => return Err(Input(issue))
  }
  let joined = match
    measure_client_task_fragment_construction(
      original.preparation,
      @pipeline.Step(original.final_step),
      original.joined_node_id,
      original.joined,
      max_wire_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Input(issue))
  }
  Ok((before, joined))
}

///|
fn issue_client_keyed_plan_fragments(
  original : ClientKeyedPlanFragmentInputs,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  (ClientTaskFragmentNode, ClientTaskFragmentNode),
  ClientInferPlanGraphIssue,
] {
  let before = match
    construct_client_task_pipeline(
      original.left,
      max_wire_bytes,
      max_nodes,
      max_depth,
      source_selection=Some([original.left_input]),
    ) {
    Ok(value) => value
    Err(issue) => return Err(Input(Pipeline(issue)))
  }
  let joined = match
    construct_client_task_pipeline(
      original.joined,
      max_wire_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Input(Pipeline(issue)))
  }
  let before = match
    issue_client_task_fragment_body(
      original.preparation,
      original.left_target,
      original.left_node_id,
      before,
      max_wire_bytes,
      max_nodes,
      max_depth,
      source_selection=Some([original.left_input]),
      forwarded_input=Some(original.left.output),
    ) {
    Ok(value) => value
    Err(issue) => return Err(Input(issue))
  }
  let joined = match
    issue_client_task_fragment_body(
      original.preparation,
      @pipeline.Step(original.final_step),
      original.joined_node_id,
      joined,
      max_wire_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Input(issue))
  }
  Ok((before, joined))
}
