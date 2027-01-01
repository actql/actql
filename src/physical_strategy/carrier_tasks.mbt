///|
priv suberror CarrierWorkStop {
  CarrierWorkStop
}

///|
/// Spend the existing preparation balance before visiting an entry. Exhaustion
/// unwinds classification or remapping without publishing a partial graph.
fn carrier_work(
  work : Ref[Int32],
  amount~ : Int32 = 1,
) -> Unit raise CarrierWorkStop {
  if amount > work.val {
    raise CarrierWorkStop
  }
  work.val -= amount
}

///|
fn carrier_node_supports_selected_execution(
  node : @lower.PreparedNode,
  work : Ref[Int32],
  analytic~ : Bool = false,
) -> Bool raise CarrierWorkStop {
  // Relation DAGs with independent Values roots may hand an analytic occurrence to the already
  // registered bounded group provider. That provider retains the exact
  // order, frame, expression-context and numeric admission checks. Other
  // analytic shapes keep their existing fused ownership decision.
  if analytic && @lower.payload(node) is @lower.Analytic(_) {
    return true
  }
  // The lowering capability query scans aggregate descriptors. Reserve its
  // bounded scan before entering it, including unsupported count profiles.
  if @lower.payload(node) is @lower.CountGroup(checked) &&
    @relation.group(checked) is Some(group) {
    carrier_work(work, amount=@relation.aggregate_count(group))
  }
  @lower.node_managed_operation(node).standalone
}

///|
// Debug may stop at an analytic occurrence only when the existing selected
// Relation evaluator supports the checked Unit's original branch topology.
fn checked_debug_relation_dag(
  prepared : @lower.Prepared,
  work : Ref[Int32],
) -> Bool? raise CarrierWorkStop {
  let mut relation_only = true
  let mut values_roots = 0
  let mut binary_relation_consumer = false
  for step in 0..<@lower.node_count(prepared) {
    carrier_work(work)
    guard @lower.node_at(prepared, step) is Some(node) else { return None }
    let inputs = @lower.node_input_count(node)
    carrier_work(work, amount=inputs)
    if @lower.operation(node) == "REL.values" && inputs == 0 {
      values_roots += 1
    }
    if @carrier.kind(@lower.node_output_carrier(node)) != @carrier.RelationKind {
      relation_only = false
    } else if inputs == 2 {
      binary_relation_consumer = true
    }
  }
  Some(
    relation_only &&
    (values_roots > 1 || (values_roots > 0 && binary_relation_consumer)),
  )
}

///|
fn record_serialization_models(
  graph : CheckedDAG,
  work : Ref[Int32],
) -> Unit raise CarrierWorkStop {
  for stage, bound in graph.owners {
    let prepared = @lower.bound_preparation(bound)
    for step in @lower.prepared_serialization_steps(prepared) {
      carrier_work(work)
      if walk_serialization_input_models(graph, stage, step, work)
        is Some(models) {
        graph.serialization_models[(stage, step)] = models
      }
    }
  }
}

///|
/// The model coordinates come from the original checked relation and its
/// Result ports. A verified empty frontier is distinct from a missing entry.
pub fn graph_serialization_original_models(
  graph : CheckedDAG,
  task : Int32,
  step : Int32,
) -> ArrayView[(Int32, Int32)]? {
  guard graph_task_unit_index(graph, task) is Some(stage) &&
    graph_stage_operation_task(graph, stage, step) == Some(task) else {
    return None
  }
  graph.serialization_models.get((stage, step)).map(models => models[:])
}

///|
/// Walk each checked relation and named Result port in reverse topological
/// order. An INFER is a completion boundary when no other needed INFER
/// depends on it. This choice precedes physical task splitting. The
/// encoder still reads its exact checked relation, including every input
/// needed to compute that relation.
fn walk_serialization_input_models(
  graph : CheckedDAG,
  stage : Int32,
  serialization : Int32,
  work : Ref[Int32],
) -> Array[(Int32, Int32)]? raise CarrierWorkStop {
  let steps : Map[(Int32, Int32), Bool] = Map([((stage, serialization), false)])
  let inputs : Map[(Int32, Int32), Bool] = Map([])
  let producers = []
  let mark = (owner, target, through_model) => {
    let (needed, index) = match target {
      @pipeline.Step(index) => (steps, index)
      @pipeline.Input(index) => (inputs, index)
    }
    let coordinate = (owner, index)
    needed[coordinate] = through_model ||
      needed.get(coordinate).unwrap_or(false)
  }
  for owner = stage; owner >= 0; owner = owner - 1 {
    carrier_work(work)
    let prepared = @lower.bound_preparation(graph.owners[owner])
    let last = if owner == stage {
      serialization
    } else {
      @lower.node_count(prepared) - 1
    }
    for step = last; step >= 0; step = step - 1 {
      carrier_work(work)
      guard steps.get((owner, step)) is Some(has_model_successor) else {
        continue
      }
      guard @lower.node_at(prepared, step) is Some(node) else { return None }
      let is_model = @lower.payload(node) is @lower.Infer(_)
      if is_model && !has_model_successor {
        carrier_work(work)
        producers.push((owner, step))
      }
      for index in 0..<@lower.node_input_count(node) {
        carrier_work(work)
        guard @lower.node_input_target(node, index) is Some(parent) else {
          return None
        }
        mark(owner, parent, has_model_successor || is_model)
      }
    }
    for index in 0..<graph.task_inputs[owner].length() {
      carrier_work(work)
      guard inputs.get((owner, index)) is Some(has_model_successor) else {
        continue
      }
      if original_data_edge(graph, owner, index, work) is Some(edge) {
        carrier_work(work)
        mark(edge.producer, edge.target, has_model_successor)
      }
    }
  }
  Some(producers)
}

///|
// Potential Query completion is a checked output boundary. Its existence
// never selects Query over Whole or grants a source permit.
fn checked_receipt_boundary(
  graph : CheckedDAG,
  unit : Int32,
  work : Ref[Int32],
) -> Int32? raise CarrierWorkStop {
  guard unit < graph.captured_prefix &&
    @context.program_identity_stage_requests(
      @checked.source_identity(graph.program),
      unit,
    )
    is Some(requests) else {
    return None
  }
  let prepared = @lower.bound_preparation(graph.owners[unit])
  let count = @lower.node_count(prepared)
  guard count > 2 &&
    @lower.node_at(prepared, 0) is Some(first) &&
    @lower.node_input_target(first, 0) is Some(@pipeline.Input(input)) &&
    @checked.unit_input_completeness(graph.program, unit, input)
    is Some({ binding: @checked.Source(original), .. }) else {
    return None
  }
  let source = @checked.source_execution_subject(original)
  guard source.stage == unit &&
    source.request is @acquisition.Direct(_, _) &&
    physical_equal(source.owner, @checked.source_identity(graph.program)) else {
    return None
  }
  let pipeline = @lower.pipeline(prepared)
  let start_work = work.val
  carrier_work(work)
  for step in 0..<count {
    carrier_work(work)
    let statement = @pipeline.step_at(pipeline, step).unwrap()
    carrier_work(work, amount=@pipeline.input_occurrence_count(statement))
    if statement.operation is @pipeline.Unary(operation) {
      carrier_work(work, amount=@relation.binding_count(operation))
    }
  }
  guard @results.stage_at(@checked.checked_stage_results(graph.program), unit)
    is Some(results) else {
    return None
  }
  carrier_work(work, amount=@ports.count(results))
  match
    @acquisition.checked_filter_select(
      @acquisition.pipeline_requests_uses(requests),
      source.input,
      start_work - work.val,
    ) {
    Ok(Some({ select_index, .. })) => Some(select_index + 1)
    _ => None
  }
}

///|
// One logical partition serves normal and debugger runs. Stop requests add
// boundaries to the same checked output and operation requirements.
fn checked_task_partitions(
  graph : CheckedDAG,
  required_boundaries : Array[(Int32, Int32)],
  work : Ref[Int32],
) -> Result[Array[Array[TaskInterval]], GraphIssue] raise CarrierWorkStop {
  let cuts = Array::makei(graph.owners.length(), unit => {
    carrier_work(work)
    let count = graph.task_intervals[unit].end
    carrier_work(work, amount=count)
    Array::make(count + 1, false)
  })
  for (unit, first) in required_boundaries {
    carrier_work(work)
    guard cuts.get(unit) is Some(boundaries) &&
      first > 0 &&
      first < boundaries.length() else {
      return Err(ForeignPort(unit, first))
    }
    boundaries[first] = true
  }
  for result in graph.results {
    carrier_work(work)
    let target = @ports.port_target(
      @execution.managed_result_occurrence_port(result.occurrence),
    )
    if target is @pipeline.Step(step) {
      cuts[result.task][step + 1] = true
    }
  }
  for edge in graph.data {
    carrier_work(work)
    if edge.target is @pipeline.Step(step) {
      cuts[edge.producer][step + 1] = true
    }
  }
  for index in 0..<@checked.source_execution_count(graph.program) {
    carrier_work(work)
    let check = @checked.source_execution_at(graph.program, index).unwrap()
    if @checked.source_execution_kind(check) is @checked.KeyedRequest(keyed) {
      let subject = @checked.source_execution_subject(check)
      if @acquisition.keyed_join_left(keyed.join) is @pipeline.Step(left) {
        cuts[subject.stage][left + 1] = true
      }
    }
  }
  let partitions : Array[Array[TaskInterval]] = []
  for unit, owner in graph.owners {
    carrier_work(work)
    let prepared = @lower.bound_preparation(owner)
    let count = @lower.node_count(prepared)
    let boundaries = cuts[unit]
    if checked_receipt_boundary(graph, unit, work) is Some(end) {
      boundaries[end] = true
    }
    for step in 0..<count {
      carrier_work(work)
      guard @lower.node_at(prepared, step) is Some(node) else {
        return Err(ForeignPort(unit, step))
      }
      if @lower.managed_operation_requires_task(
          @lower.node_managed_operation(node),
        ) {
        boundaries[step] = true
        boundaries[step + 1] = true
      }
    }
    // A crossing operand needs its producer's original terminal view.
    // Walk backwards so the new earlier boundary is seen before assigning
    // the preceding interval. Every boundary position is traversed once.
    let mut first = count
    for consumer = count - 1; consumer >= 0; consumer = consumer - 1 {
      if consumer < first {
        first = consumer
        while first > 0 && !boundaries[first] {
          carrier_work(work)
          first -= 1
        }
      }
      carrier_work(work)
      let node = @lower.node_at(prepared, consumer).unwrap()
      for operand in 0..<@lower.node_input_count(node) {
        carrier_work(work)
        if @lower.node_input_target(node, operand)
          is Some(@pipeline.Step(producer)) &&
          producer < first {
          boundaries[producer + 1] = true
        }
      }
    }
    let intervals = []
    first = 0
    for end in 1..<count {
      carrier_work(work)
      if boundaries[end] {
        intervals.push({
          unit,
          first,
          end,
          execution: managed_task_execution(prepared, first),
        })
        first = end
      }
    }
    intervals.push({
      unit,
      first,
      end: count,
      execution: managed_task_execution(prepared, first),
    })
    partitions.push(intervals)
  }
  Ok(partitions)
}

///|
fn mapped_stage_target(
  tasks : Array[Array[Int32]],
  stage : Int32,
  target : @pipeline.Target,
) -> Int32? {
  guard tasks.get(stage) is Some(stage_tasks) && !stage_tasks.is_empty() else {
    return None
  }
  if stage_tasks.length() == 1 {
    return stage_tasks.get(0)
  }
  match target {
    @pipeline.Step(step) => stage_tasks.get(step)
    @pipeline.Input(_) => None
  }
}

///|
fn original_data_edge(
  graph : CheckedDAG,
  stage : Int32,
  input : Int32,
  work : Ref[Int32],
) -> DataEdge? raise CarrierWorkStop {
  for edge in graph.data {
    carrier_work(work)
    if edge.consumer == stage && edge.source_input == Some(input) {
      return Some(edge)
    }
  }
  None
}

///|
fn original_supplied_slot(
  graph : CheckedDAG,
  stage : Int32,
  input : Int32,
  work : Ref[Int32],
) -> LocalInputSlot? raise CarrierWorkStop {
  for slot in graph.supplied_slots {
    carrier_work(work)
    if slot.consumer == stage && slot.source_input == input {
      return Some(slot)
    }
  }
  // A keyed Source response becomes a supplied Relation input only after its
  // original whole-key acquisition. This is a port requirement, not Local
  // completeness or permission to skip Source evidence/authorization. Keep
  // Direct acquisition roots out of this receiving-port inventory.
  // Only the captured root can contain this initial keyed acquisition shape.
  // Do not scan Source declarations on unrelated Compute ports: their input
  // inventory and exact existing classification work remain unchanged.
  if stage >= graph.captured_prefix ||
    @pipeline.step_count(
      @lower.pipeline(@lower.bound_preparation(graph.owners[stage])),
    ) <
    3 {
    return None
  }
  for index in 0..<@checked.source_execution_count(graph.program) {
    carrier_work(work)
    let check = @checked.source_execution_at(graph.program, index).unwrap()
    let subject = @checked.source_execution_subject(check)
    if subject.stage == stage &&
      subject.input == input &&
      @checked.source_execution_kind(check) is @checked.KeyedRequest(binding) &&
      binding.stage == stage &&
      @acquisition.keyed_join_input(binding.join) == input &&
      physical_equal(subject.owner, @checked.source_identity(graph.program)) {
      return Some({
        consumer: stage,
        input,
        source_input: input,
        operation_input: None,
      })
    }
  }
  None
}

///|
/// Split checked operations before binding any physical source or placement.
pub fn expand_internal_carrier_tasks(
  graph : CheckedDAG,
  max_tasks : Int32,
  max_work : Int32,
) -> Result[CheckedDAG, GraphIssue] {
  if max_tasks < 0 || max_work < 0 {
    return Err(InvalidLimits)
  }
  let work = Ref(max_work)
  expand_internal_carrier_tasks_with_work(graph, max_tasks, work, []) catch {
    CarrierWorkStop => Err(WorkLimit)
  }
}

///|
fn expand_internal_carrier_tasks_with_work(
  graph : CheckedDAG,
  max_tasks : Int32,
  work : Ref[Int32],
  required_boundaries : Array[(Int32, Int32)],
) -> Result[CheckedDAG, GraphIssue] raise CarrierWorkStop {
  guard graph.source_decisions is SourceDecisionsPending else {
    return Err(UnsupportedIncoming(0))
  }
  if graph.task_intervals.get(0) is Some({ execution, .. }) &&
    !(execution is UnpartitionedUnit) {
    // Partitioned coordinates already refer to physical Tasks. Reusing the
    // checked graph does not visit authored operations or apply a new ceiling.
    carrier_work(work, amount=graph.task_intervals.length())
    return Ok(graph)
  }
  let stages = graph.owners.length()
  let partitions = match
    checked_task_partitions(graph, required_boundaries, work) {
    Ok(partitions) => partitions
    Err(issue) => return Err(issue)
  }
  let stage_tasks : Array[Array[Int32]] = Array::makei(stages, unit => {
    let count = if partitions[unit].length() == 1 {
      1
    } else {
      graph.task_intervals[unit].end
    }
    carrier_work(work, amount=count)
    Array::make(count, -1)
  })
  let owners = []
  let targets = []
  let task_inputs : Array[Array[TaskInputOrigin]] = []
  let task_intervals : Array[TaskInterval] = []
  let operations : Array[Array[TaskOperationRequirement]] = []
  let numeric : Array[Array[TaskNumericObservation]] = []
  let add_task = fn(
    interval : TaskInterval,
    capture : Bool,
  ) -> Bool raise CarrierWorkStop {
    if owners.length() >= max_tasks {
      return false
    }
    carrier_work(work)
    let unit = interval.unit
    let task = owners.length()
    if partitions[unit].length() == 1 {
      stage_tasks[unit][0] = task
    } else {
      for step in interval.first..<interval.end {
        stage_tasks[unit][step] = task
      }
    }
    owners.push(graph.owners[unit])
    task_intervals.push(interval)
    operations.push([])
    numeric.push([])
    targets.push(
      if partitions[unit].length() == 1 {
        graph.targets[unit]
      } else if capture && interval.end == 0 {
        None
      } else {
        Some(@pipeline.Step(interval.end - 1))
      },
    )
    // The initial unsegmented acquisition continues to own its declaration
    // ports even when the execution binding is established after selection.
    let declared = partitions[unit].length() == 1
    task_inputs.push(if declared { graph.task_inputs[unit] } else { [] })
    true
  }
  // Independent original acquisitions keep their checked leading positions.
  // Additional Tasks in their Units are scheduled after that prefix.
  for unit in 0..<graph.captured_prefix {
    if !add_task(partitions[unit][0], true) {
      return Err(TaskLimit)
    }
  }
  for unit, intervals in partitions {
    let first = if unit < graph.captured_prefix { 1 } else { 0 }
    for index in first..<intervals.length() {
      if !add_task(intervals[index], false) {
        return Err(TaskLimit)
      }
    }
  }

  let data : Array[DataEdge] = []
  let supplied_slots : Array[LocalInputSlot] = []
  for edge in graph.data {
    carrier_work(work)
    let unit = edge.consumer
    if partitions[unit].length() == 1 {
      guard mapped_stage_target(stage_tasks, edge.producer, edge.target)
        is Some(producer) else {
        return Err(ForeignPort(unit, edge.input))
      }
      data.push({ ..edge, producer, consumer: stage_tasks[unit][0], })
    }
  }
  for slot in graph.supplied_slots {
    carrier_work(work)
    if partitions[slot.consumer].length() == 1 {
      supplied_slots.push({ ..slot, consumer: stage_tasks[slot.consumer][0], })
    }
  }
  let mut content_receivers : Array[DataEdge]? = None
  for consumer, interval in task_intervals {
    carrier_work(work)
    let unit = interval.unit
    if partitions[unit].length() == 1 {
      continue
    }
    let prepared = @lower.bound_preparation(owners[consumer])
    let inputs = task_inputs[consumer]
    for step in interval.first..<interval.end {
      carrier_work(work)
      guard @lower.node_at(prepared, step) is Some(node) else {
        return Err(ForeignPort(unit, step))
      }
      for operand in 0..<@lower.node_input_count(node) {
        carrier_work(work)
        let slot = inputs.length()
        let origin = @execution.OperationOperand(step, operand)
        let position = Some((step, operand))
        match @lower.node_input_target(node, operand) {
          Some(@pipeline.Step(previous)) => {
            guard stage_tasks[unit].get(previous) is Some(producer) else {
              return Err(ForeignPort(unit, operand))
            }
            if producer != consumer {
              inputs.push(origin)
              let edge = {
                producer,
                target: @pipeline.Step(previous),
                consumer,
                input: slot,
                source_input: None,
                operation_input: position,
              }
              data.push(edge)
              if operand == 0 &&
                @lower.payload(node) is @lower.Infer(_) &&
                @lower.prepared_serialization_steps(prepared).get(0)
                is Some(first) &&
                first <= previous {
                carrier_work(work)
                if content_receivers is Some(receivers) {
                  receivers.push(edge)
                } else {
                  content_receivers = Some([edge])
                }
              }
            }
          }
          Some(@pipeline.Input(input)) => {
            inputs.push(origin)
            if original_data_edge(graph, unit, input, work) is Some(edge) {
              guard mapped_stage_target(stage_tasks, edge.producer, edge.target)
                is Some(producer) else {
                return Err(ForeignPort(unit, input))
              }
              data.push({
                producer,
                target: edge.target,
                consumer,
                input: slot,
                source_input: Some(input),
                operation_input: position,
              })
            } else if original_supplied_slot(graph, unit, input, work)
              is Some(_) {
              supplied_slots.push({
                consumer,
                input: slot,
                source_input: input,
                operation_input: position,
              })
            } else if !(@checked.unit_input_completeness(
                graph.program,
                unit,
                input,
              )
              is Some({ binding: @checked.Source(_), .. })) {
              return Err(MissingProducer(unit, input))
            }
          }
          None => return Err(ForeignPort(unit, operand))
        }
      }
    }
  }

  let control = []
  for edge in graph.control {
    carrier_work(work)
    let predecessor_tasks = stage_tasks[edge.predecessor]
    let consumer_tasks = stage_tasks[edge.consumer]
    control.push({
      predecessor: predecessor_tasks[predecessor_tasks.length() - 1],
      consumer: consumer_tasks[0],
      gate: edge.gate,
    })
  }
  for stage in 0..<stages {
    carrier_work(work)
    for requirement in graph.operations[stage] {
      carrier_work(work)
      let task = stage_tasks[stage][if partitions[stage].length() == 1 {
          0
        } else {
          requirement.site.step
        }]
      operations[task].push(requirement)
    }
    for observation in graph.numeric[stage] {
      carrier_work(work)
      let task = stage_tasks[stage][if partitions[stage].length() == 1 {
          0
        } else {
          observation.step
        }]
      numeric[task].push(observation)
    }
  }
  let results = []
  for result in graph.results {
    carrier_work(work)
    let target = @ports.port_target(
      @execution.managed_result_occurrence_port(result.occurrence),
    )
    guard mapped_stage_target(stage_tasks, result.task, target) is Some(task) else {
      return Err(ForeignPort(result.task, 0))
    }
    results.push({ task, occurrence: result.occurrence, })
  }
  let expanded : CheckedDAG = {
    program: graph.program,
    source_free_root: graph.source_free_root,
    captured_prefix: graph.captured_prefix,
    original_tasks: Array::makei(owners.length(), task => task),
    original_task_count: owners.length(),
    owners,
    stage_tasks,
    serialization_models: graph.serialization_models,
    model_content_inputs: content_receivers.map(_ => Map([])),
    targets,
    task_inputs,
    task_intervals,
    effect_members: [],
    task_outputs: index_checked_task_outputs(
      owners.length(),
      data,
      results,
      work,
    ),
    data,
    supplied_slots,
    source_decisions: SourceDecisionsPending,
    control,
    operations,
    numeric,
    results,
  }
  if content_receivers is Some(receivers) &&
    expanded.model_content_inputs is Some(index) {
    record_checked_model_content_inputs(expanded, receivers, index, work)
  }
  Ok(expanded)
}

///|
/// Both static classification and Model preparation use this original
/// receiving operand without resolving the path again.
pub fn graph_model_content_input(
  graph : CheckedDAG,
  task : Int32,
  step : Int32,
) -> CheckedModelContentInput? {
  guard graph.model_content_inputs is Some(index) &&
    index.get(task) is Some(input) &&
    input.receiver.operation_input == Some((step, 0)) else {
    return None
  }
  Some(input)
}

///|
fn record_checked_model_content_inputs(
  graph : CheckedDAG,
  receivers : Array[DataEdge],
  index : Map[Int32, CheckedModelContentInput],
  work : Ref[Int32],
) -> Unit raise CarrierWorkStop {
  for receiver in receivers {
    let task = receiver.consumer
    guard receiver.operation_input is Some((step, 0)) &&
      resolve_checked_model_content_input(
        graph,
        receiver,
        graph.task_intervals[task].unit,
        step,
        work,
      )
      is Some(input) else {
      continue
    }
    carrier_work(work)
    index[task] = input
  }
}

///|
fn resolve_checked_model_content_input(
  graph : CheckedDAG,
  receiver : DataEdge,
  stage : Int32,
  model_step : Int32,
  work : Ref[Int32],
) -> CheckedModelContentInput? raise CarrierWorkStop {
  let model_task = receiver.consumer
  let owner = graph.owners[model_task]
  let prepared = @lower.bound_preparation(owner)
  for task = model_task, step = model_step, target = receiver.target {
    carrier_work(work)
    guard target is @pipeline.Step(producer) &&
      producer < step &&
      @lower.node_at(prepared, producer) is Some(node) &&
      graph_stage_operation_task(graph, stage, producer) is Some(original) else {
      return None
    }
    let edge = if original == task {
      None
    } else {
      // The operation's operand is nominal. Its slot comes from the actual
      // receiving Task, which can have other earlier inputs.
      carrier_work(work, amount=graph.task_inputs[task].length())
      guard graph_task_operation_receiving_slot(graph, task, owner, step, 0)
        is Some(slot) &&
        graph.targets[original] == Some(target) &&
        physical_equal(graph.owners[original], owner) else {
        return None
      }
      let mut selected = if step == model_step && receiver.input == slot {
        Some(receiver)
      } else {
        None
      }
      if step != model_step {
        for port in graph.task_outputs[original] {
          carrier_work(work)
          if port is TaskDataOutput(edge) &&
            edge.consumer == task &&
            edge.input == slot &&
            edge.operation_input == Some((step, 0)) {
            guard selected is None && edge.target == target else { return None }
            selected = Some(edge)
          }
        }
      }
      guard selected is Some(edge) else { return None }
      Some(edge)
    }
    if @lower.payload(node) is @lower.Serialize(_) {
      guard edge is Some(content) else { return None }
      return Some({ receiver, content, })
    }
    guard !(@lower.payload(node) is @lower.Infer(_)) &&
      @lower.node_input_count(node) == 1 &&
      @lower.node_input_target(node, 0) is Some(previous) else {
      return None
    }
    continue original, producer, previous
  }
}
