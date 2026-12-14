///|
/// Index the original compiler Step IDs once in their original order.
pub fn client_managed_execution_attempt_steps(
  graph : @strategy.CheckedDAG,
  original_plan : @canonical.CanonicalValue?,
  fund : (Int32, Int32) -> Bool,
) -> Result[Array[Array[String]], ClientRunExecutionDecisionIssue] {
  let task_count = @strategy.graph_task_count(graph)
  let steps = original_plan
    .bind(plan => @canonical.object_field(plan, "logical_map"))
    .bind(map => @canonical.object_field(map, "steps"))
  let step_count = match steps {
    Some(Array(items)) => @canonical.array_count(items)
    _ => 0
  }
  if !fund(task_count, step_count) {
    return Err(CapacityExceeded)
  }
  let by_task : Array[Array[String]] = Array::makei(task_count, _ => [])
  try {
    if steps is Some(Array(items)) {
      for index in 0..<step_count {
        let step = @canonical.array_at(items, index).unwrap()
        let key = explanation_original_field(step, "key")
        let stage = explanation_original_ordinal(key, "stage_ordinal")
        let occurrence = explanation_original_field(key, "occurrence")
        if explanation_original_text(occurrence, "kind") == "operation" {
          let operation = explanation_original_ordinal(
            occurrence, "operation_ordinal",
          )
          if @strategy.graph_stage_operation_task(graph, stage, operation)
            is Some(task) &&
            @strategy.graph_task_unit_index(graph, task) == Some(stage) {
            by_task[task].push(explanation_original_text(step, "step_id"))
          }
        }
      }
    }
    Ok(by_task)
  } catch {
    _ => Err(InvalidOriginal)
  }
}

///|
/// Project the exact placement and this task's original operation keys.
/// The local execution owner supplies the durable attempt ordinal.
pub fn client_managed_execution_attempt_wire(
  task : Int32,
  attempt : Int32,
  decision : @strategy.StrategyRevision,
  logical_step_ids : ArrayView[String],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  fund_output~ : ((Int32, Int32, Int32) -> Bool)? = None,
) -> Result[String, ClientRunExecutionDecisionIssue] {
  guard @strategy.strategy_managed_registration_key(decision, task)
    is Some(registration) else {
    return Err(ForeignOriginal)
  }
  encode_client_execution_decision(
    max_bytes,
    max_nodes,
    max_depth,
    writer => {
      emit_managed_execution_attempt(
        writer, task, attempt, decision, registration, logical_step_ids,
      )
    },
    fund_output,
  )
}

///|
fn emit_managed_execution_attempt(
  writer : @encode.Writer,
  task : Int32,
  attempt : Int32,
  decision : @strategy.StrategyRevision,
  registration : String,
  logical_step_ids : ArrayView[String],
) -> Unit raise @encode.EncodeFailure {
  let peaks = @strategy.strategy_task_resource_peaks(decision, task)
  let assessment = @strategy.strategy_assessment(decision)
  @encode.begin_object(writer)
  @encode.key(writer, "attempt")
  @encode.number_value(writer, attempt.to_double())
  @encode.key(writer, "candidates")
  @encode.begin_array(writer)
  @encode.begin_object(writer)
  @encode.key(writer, "registration")
  @encode.string_value(writer, registration)
  @encode.key(writer, "state")
  @encode.string_value(writer, "selected")
  @encode.end_object(writer)
  for excluded in @strategy.strategy_managed_exclusions(decision) {
    @encode.begin_object(writer)
    @encode.key(writer, "reason")
    @encode.string_value(
      writer,
      match excluded.reason {
        Unsupported => "unsupported"
        FixedRegistration => "fixed_registration"
      },
    )
    @encode.key(writer, "registration")
    @encode.string_value(writer, excluded.registration)
    @encode.key(writer, "state")
    @encode.string_value(writer, "excluded")
    @encode.end_object(writer)
  }
  @encode.end_array(writer)
  @encode.key(writer, "logical_step_ids")
  @encode.begin_array(writer)
  for id in logical_step_ids {
    @encode.string_value(writer, id)
  }
  @encode.end_array(writer)
  @encode.key(writer, "quantities")
  @encode.begin_array(writer)
  emit_managed_execution_quantity(
    writer,
    "memory_peak",
    "estimate",
    "operator_model",
    peaks.bind(value => value.memory_bytes),
  )
  emit_managed_execution_quantity(
    writer,
    "temporary_disk_peak",
    "estimate",
    "operator_model",
    peaks.bind(value => value.temporary_disk_bytes),
  )
  emit_managed_execution_quantity(
    writer,
    "memory_reserved",
    "bound",
    "admitted_capacity",
    Some(assessment.execution_bytes),
  )
  @encode.end_array(writer)
  @encode.key(writer, "site")
  @encode.string_value(writer, "local")
  @encode.key(writer, "strategy_revision")
  @encode.number_value(
    writer,
    @strategy.strategy_revision_number(decision).to_double(),
  )
  @encode.key(writer, "task")
  @encode.number_value(writer, task.to_double())
  @encode.end_object(writer)
}

///|
fn emit_managed_execution_quantity(
  writer : @encode.Writer,
  name : String,
  kind : String,
  basis : String,
  value : Int64?,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  if value is Some(_) {
    @encode.key(writer, "basis")
    @encode.string_value(writer, basis)
  }
  @encode.key(writer, "kind")
  @encode.string_value(writer, kind)
  @encode.key(writer, "name")
  @encode.string_value(writer, name)
  if value is None {
    @encode.key(writer, "reason")
    @encode.string_value(writer, "insufficient_statistics")
  }
  @encode.key(writer, "state")
  @encode.string_value(
    writer,
    if value is Some(_) {
      "known"
    } else {
      "unknown"
    },
  )
  @encode.key(writer, "unit")
  @encode.string_value(writer, "bytes")
  if value is Some(bytes) {
    @encode.key(writer, "value")
    @encode.string_value(writer, bytes.to_string())
  }
  @encode.end_object(writer)
}

///|
/// Back the task array and the append buffers for the lists of borrowed IDs.
pub fn client_managed_execution_attempt_step_inventory(
  tasks : Int32,
  steps : Int32,
) -> Int64? {
  @execution.preparation_representation_cost({
    record_headers: 2L + 3L * tasks.to_int64(),
    reference_slots: tasks.to_int64() + 3L * steps.to_int64(),
    scalar_words: 2L + 2L * tasks.to_int64(),
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  })
}
