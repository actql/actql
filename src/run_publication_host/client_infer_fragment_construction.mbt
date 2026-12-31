///|
fn client_infer_selected_input(
  occurrence : ClientInferOccurrence,
) -> (@pipeline.Target, String)? {
  let graph = occurrence.owner.graph
  let task = occurrence.task
  let owner = occurrence.preparation
  let step = occurrence.step
  guard client_infer_occurrence_matches(occurrence, occurrence.owner) &&
    @strategy_view.graph_task_interval(graph, task) is Some(interval) &&
    interval.first == step &&
    @strategy.graph_task_input_count(graph, task) == Some(1) &&
    @strategy_view.graph_task_operation_receiving_slot(
      graph, task, owner, step, 0,
    )
    is Some(slot) &&
    @strategy.graph_task_input_origin_at(graph, task, slot) is Some(origin) &&
    client_infer_original_input_target(occurrence) is Some(target) &&
    client_task_fragment_input(@lower.bound_preparation(owner), slot, origin)
    is Some((port, _)) else {
    return None
  }
  if origin is @execution.DeclaredInput(source) &&
    !graph
    .data_iter()
    .any(edge => {
      edge.consumer == task &&
      edge.input == slot &&
      edge.source_input == Some(source)
    }) {
    return None
  }
  Some((target, port))
}

///|
fn client_infer_original_input_target(
  occurrence : ClientInferOccurrence,
) -> @pipeline.Target? {
  client_infer_checked_input_target(occurrence.preparation, occurrence.step)
}

///|
fn client_infer_checked_input_target(
  preparation : @lower.BoundPrepared,
  step : Int32,
) -> @pipeline.Target? {
  guard @lower.node_at(@lower.bound_preparation(preparation), step)
    is Some(node) &&
    @lower.payload(node) is @lower.Infer(_) &&
    @lower.node_input_count(node) == 1 else {
    return None
  }
  @lower.node_input_target(node, 0)
}

///|
fn client_infer_original_input_matches_output(
  occurrence : ClientInferOccurrence,
  output : @execution.CompletedOutput,
) -> Bool {
  client_infer_original_input_target(occurrence) is Some(target) &&
  target is @pipeline.Step(_) &&
  @execution.completed_output_matches_port(
    output,
    occurrence.preparation,
    target,
  )
}

///|
fn prepare_client_infer_selected_input_pipeline(
  occurrence : ClientInferOccurrence,
  port : String,
  sequence_limits : @lower.SequenceLimits,
) -> Result[ClientTaskPipelineInput, ClientTaskFragmentIssue] {
  let owner = occurrence.preparation
  let step = occurrence.step
  let sequence = match
    @lower.prepare_sequence_for_task_interval(
      owner,
      step,
      step + 1,
      sequence_limits,
    ) {
    Ok(sequence) => sequence
    Err(issue) => return Err(Pipeline(Sequence(issue)))
  }
  // The incoming graph edge supplies this port. Its Plan fragment forwards
  // the checked input without executing any preceding or synthetic kernel.
  Ok({
    owner,
    sequence,
    end_step: step,
    output: port,
    selected: Some(step),
    prefix_end: None,
    ports: CheckedTask(occurrence.owner.graph, occurrence.task),
    first_sequence_step: step,
    sequence_end: step,
    emission: None,
    compiler_contracts: occurrence.owner.compiler_contracts,
  })
}

///|
// Same prefix/suffix lowering inputs as the original Model Graph issuer.
// This returns only codec construction DATA; no Fragment, Graph or CID exists.
fn measure_client_infer_fragment_construction(
  occurrence : ClientInferOccurrence,
  step : Int32,
  sequence_limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  serialization_boundary~ : Int32? = None,
) -> Result[
  (ClientTaskFragmentConstruction, ClientTaskPipelineInput),
  ClientTaskFragmentIssue,
] {
  let owner = occurrence.preparation
  if step == occurrence.step - 1 &&
    client_infer_selected_input(occurrence) is Some((target, port)) {
    return prepare_client_infer_selected_input_pipeline(
      occurrence, port, sequence_limits,
    ).bind(input => {
      measure_client_task_fragment_construction(
        owner,
        target,
        client_infer_input_fragment_id(occurrence),
        input,
        max_wire_bytes,
        max_nodes,
        max_depth,
      ).map(geometry => (geometry, input))
    })
  }
  guard step >= 0 &&
    step != occurrence.step &&
    @lower.node_at(@lower.bound_preparation(owner), step) is Some(output) else {
    return Err(MissingOutput)
  }
  let before = step < occurrence.step
  let selected = if before { None } else { Some(step) }
  let input = match
    prepare_client_task_pipeline_input(
      owner,
      step,
      @lower.node_id(output),
      selected,
      if before {
        Some(step)
      } else {
        None
      },
      before,
      sequence_limits,
      infer_boundary=if before { None } else { Some(occurrence.step) },
      serialization_boundary=if before { None } else { serialization_boundary },
    ) {
    Err(issue) => return Err(Pipeline(issue))
    Ok(value) => value
  }
  let name = if before {
    client_infer_input_fragment_id(occurrence)
  } else {
    "task_" + occurrence.task.to_string() + "_after_infer_" + step.to_string()
  }
  measure_client_task_fragment_construction(
    owner,
    @pipeline.Step(step),
    name,
    input,
    max_wire_bytes,
    max_nodes,
    max_depth,
  ).map(geometry => (geometry, input))
}

///|
fn client_infer_input_fragment_id(occurrence : ClientInferOccurrence) -> String {
  "task_" +
  occurrence.task.to_string() +
  "_before_infer_" +
  occurrence.step.to_string()
}

///|
// Issue from the SAME lowering/emission retained during construction sizing.
// No second prepare_sequence/prepare_sequence_prefix enters this path.
fn issue_constructed_client_infer_fragment(
  occurrence : ClientInferOccurrence,
  step : Int32,
  input : ClientTaskPipelineInput,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientTaskFragmentNode, ClientTaskFragmentIssue] {
  let owner = occurrence.preparation
  if step == occurrence.step - 1 &&
    client_infer_selected_input(occurrence) is Some((target, port)) {
    guard physical_equal(input.owner, owner) &&
      input.end_step == occurrence.step &&
      input.selected == Some(occurrence.step) &&
      client_task_pipeline_forwards_input(input) &&
      input.output == port else {
      return Err(MissingOutput)
    }
    return construct_client_task_pipeline(
        input, max_wire_bytes, max_nodes, max_depth,
      )
      .map_err(issue => ClientTaskFragmentIssue::Pipeline(issue))
      .bind(construction => {
        issue_client_task_fragment_body(
          owner,
          target,
          client_infer_input_fragment_id(occurrence),
          construction,
          max_wire_bytes,
          max_nodes,
          max_depth,
          forwarded_input=Some(input.output),
        )
      })
  }
  let before = step < occurrence.step
  let selected = if before { None } else { Some(step) }
  guard physical_equal(input.owner, owner) &&
    input.end_step == step &&
    input.selected == selected &&
    input.prefix_end == (if before { Some(step) } else { None }) &&
    @lower.node_at(@lower.bound_preparation(owner), step) is Some(output) &&
    input.output == @lower.node_id(output) else {
    return Err(MissingOutput)
  }
  let construction = match
    construct_client_task_pipeline(input, max_wire_bytes, max_nodes, max_depth) {
    Ok(value) => value
    Err(issue) => return Err(Pipeline(issue))
  }
  issue_client_task_fragment_body(
    owner,
    @pipeline.Step(step),
    if before {
      client_infer_input_fragment_id(occurrence)
    } else {
      "task_" + occurrence.task.to_string() + "_after_infer_" + step.to_string()
    },
    construction,
    max_wire_bytes,
    max_nodes,
    max_depth,
  )
}

///|
// The existing Content consumer lowering, retained before the enclosing Model
// issuer. The byte producer remains the same component, never REL.serialize.
fn measure_client_serialized_infer_fragment_construction(
  occurrence : ClientInferOccurrence,
  component : ClientSerializationPlanGraph,
  step : Int32,
  sequence_limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[
  (ClientTaskFragmentConstruction, ClientTaskPipelineInput),
  ClientTaskFragmentIssue,
] {
  let owner = occurrence.preparation
  guard physical_equal(component.owner, occurrence.owner) &&
    physical_equal(@lower.serialization_owner(component.barrier), owner) &&
    component.task == occurrence.task &&
    component.step < step &&
    step < occurrence.step &&
    @lower.node_at(@lower.bound_preparation(owner), step) is Some(output) else {
    return Err(MissingOutput)
  }
  let input = match
    prepare_client_task_pipeline_input(
      owner,
      step,
      @lower.node_id(output),
      Some(step),
      None,
      false,
      sequence_limits,
      completed_serialization=Some((component.step, occurrence.step - 1)),
    ) {
    Err(issue) => return Err(Pipeline(issue))
    Ok(value) => value
  }
  measure_client_task_fragment_construction(
    owner,
    @pipeline.Step(step),
    "task_" +
    occurrence.task.to_string() +
    "_after_serialize_" +
    step.to_string(),
    input,
    max_wire_bytes,
    max_nodes,
    max_depth,
  ).map(geometry => (geometry, input))
}

///|
// Consume the SAME already lowered Content consumer during Graph issuance.
// Nominal original checks below do not re-lower or reconstruct a byte producer.
fn issue_constructed_client_serialized_infer_fragment(
  occurrence : ClientInferOccurrence,
  component : ClientSerializationPlanGraph,
  step : Int32,
  input : ClientTaskPipelineInput,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientTaskFragmentNode, ClientTaskFragmentIssue] {
  let owner = occurrence.preparation
  guard physical_equal(component.owner, occurrence.owner) &&
    physical_equal(@lower.serialization_owner(component.barrier), owner) &&
    component.task == occurrence.task &&
    component.step < step &&
    step < occurrence.step &&
    physical_equal(input.owner, owner) &&
    input.end_step == step &&
    input.selected == Some(step) &&
    input.prefix_end is None &&
    input.first_sequence_step == step &&
    input.sequence_end == step + 1 &&
    @lower.node_at(@lower.bound_preparation(owner), step) is Some(output) &&
    input.output == @lower.node_id(output) else {
    return Err(MissingOutput)
  }
  let construction = match
    construct_client_task_pipeline(input, max_wire_bytes, max_nodes, max_depth) {
    Err(issue) => return Err(Pipeline(issue))
    Ok(value) => value
  }
  issue_client_task_fragment_body(
    owner,
    @pipeline.Step(step),
    "task_" +
    occurrence.task.to_string() +
    "_after_serialize_" +
    step.to_string(),
    construction,
    max_wire_bytes,
    max_nodes,
    max_depth,
  )
}
