///|
/// Project the exact placement and the compiler's original operation keys.
/// The local execution owner supplies the durable attempt ordinal.
pub fn client_managed_execution_attempt_wire(
  run : @strategy.CapturedDAG,
  task : Int32,
  attempt : Int32,
  decision : @strategy.StrategyRevision,
  original_plan : @canonical.CanonicalValue?,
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
        writer, run, task, attempt, decision, registration, original_plan,
      )
    },
    fund_output,
  )
}

///|
fn emit_managed_execution_attempt(
  writer : @encode.Writer,
  run : @strategy.CapturedDAG,
  task : Int32,
  attempt : Int32,
  decision : @strategy.StrategyRevision,
  registration : String,
  original_plan : @canonical.CanonicalValue?,
) -> Unit raise @encode.EncodeFailure {
  let peaks = @strategy.strategy_task_resource_peaks(decision, task)
  let assessment = @strategy.strategy_assessment(decision)
  let graph = @strategy.captured_dag_graph(run)
  let stage = @strategy.graph_task_unit_index(graph, task)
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
  if stage is Some(stage) &&
    original_plan is Some(plan) &&
    @canonical.object_field(plan, "logical_map") is Some(map) &&
    @canonical.object_field(map, "steps") is Some(Array(steps)) {
    for index in 0..<@canonical.array_count(steps) {
      let step = @canonical.array_at(steps, index).unwrap()
      let key = explanation_original_field(step, "key")
      if explanation_original_ordinal(key, "stage_ordinal") != stage {
        continue
      }
      let occurrence = explanation_original_field(key, "occurrence")
      if explanation_original_text(occurrence, "kind") == "operation" {
        let operation = explanation_original_ordinal(
          occurrence, "operation_ordinal",
        )
        if @strategy.graph_stage_operation_task(graph, stage, operation) ==
          Some(task) {
          @encode.string_value(
            writer,
            explanation_original_text(step, "step_id"),
          )
        }
      }
    }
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
