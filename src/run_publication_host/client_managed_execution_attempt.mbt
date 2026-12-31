///|
pub struct ClientAttemptOriginalStep {
  ordinal : Int32
  id : String
}

///|
/// Index the original compiler Step IDs once in their original order.
pub fn client_managed_execution_attempt_steps(
  graph : @strategy.CheckedDAG,
  original_plan : @canonical.CanonicalValue?,
  fund : (Int32, Int32) -> Bool,
) -> Result[
  Array[Array[ClientAttemptOriginalStep]],
  ClientRunExecutionDecisionIssue,
] {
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
  let by_task : Array[Array[ClientAttemptOriginalStep]] = Array::makei(
    task_count,
    _ => [],
  )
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
            by_task[task].push({
              ordinal: operation,
              id: explanation_original_text(step, "step_id"),
            })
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
  decision : @strategy.CapturedExecutionDecision,
  logical_steps : ArrayView[ClientAttemptOriginalStep],
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  fund_output~ : ((Int32, Int32, Int32) -> Bool)? = None,
) -> Result[String, ClientRunExecutionDecisionIssue] {
  let pushdown = match decision {
    ManagedComputeSourceResidual(_, sources) =>
      Some(
        sources
        .iter()
        .flat_map(source => source.steps.iter())
        .filter(step => {
          logical_steps.any(logical => logical.ordinal == step.step)
        })
        .collect()[:],
      )
    OrderedSource(source) => Some(source.steps)
    ManagedCompute(_) | QuerySource(_, _) | RestoredQuerySource(_) => None
  }
  let (registration, revision, placement, steps) = match decision {
    ManagedCompute(placement) | ManagedComputeSourceResidual(placement, _) => {
      guard @strategy.strategy_managed_registration_key(placement, task)
        is Some(registration) else {
        return Err(ForeignOriginal)
      }
      (
        registration,
        @strategy.strategy_revision_number(placement),
        Some(placement),
        logical_steps,
      )
    }
    OrderedSource(source) => (source.registration, 0, None, logical_steps)
    QuerySource(registration, operations) => {
      guard client_query_receipt_step_ids(logical_steps, operations)
        is Some((filter, select)) else {
        return Err(ForeignOriginal)
      }
      (registration, 0, None, [filter, select])
    }
    RestoredQuerySource(_) => return Err(ForeignOriginal)
  }
  encode_client_execution_decision(
    max_bytes,
    max_nodes,
    max_depth,
    writer => {
      emit_managed_execution_attempt(
        writer, task, attempt, revision, registration, steps, placement, pushdown,
      )
    },
    fund_output,
  )
}

///|
fn client_query_receipt_step_ids(
  steps : ArrayView[ClientAttemptOriginalStep],
  operations : @strategy.QueryReceiptOperations,
) -> (ClientAttemptOriginalStep, ClientAttemptOriginalStep)? {
  guard operations.filter < operations.select else { return None }
  let mut filter = None
  let mut select = None
  for step in steps {
    if step.ordinal == operations.filter {
      guard filter is None else { return None }
      filter = Some(step)
    }
    if step.ordinal == operations.select {
      guard select is None else { return None }
      select = Some(step)
    }
  }
  match (filter, select) {
    (Some(filter), Some(select)) if filter.id != select.id =>
      Some((filter, select))
    _ => None
  }
}

///|
/// Find the one recorded attempt for the restored Query. Acquisition can
/// first occur after a checkpoint, so its actual attempt is read from the
/// Journal rather than inherited from the current continuation.
pub fn client_original_query_receipt_attempt(
  decisions : ArrayView[ClientRunExecutionDecision],
  steps : ArrayView[ClientAttemptOriginalStep],
  operations : @strategy.QueryReceiptOperations,
) -> Int32? {
  guard decisions is [decision] &&
    client_execution_decision_matches_query_receipt(decision, steps, operations) else {
    return None
  }
  Some(decision.attempt)
}

///|
/// A replay consumes the original receipt decision as evidence. The saved
/// record supplies its original registration and the restored capture
/// independently supplies the exact Filter and Select coordinates.
fn client_execution_decision_matches_query_receipt(
  decision : ClientRunExecutionDecision,
  steps : ArrayView[ClientAttemptOriginalStep],
  operations : @strategy.QueryReceiptOperations,
) -> Bool {
  let value = decision.value
  guard client_query_receipt_step_ids(steps, operations)
    is Some((filter, select)) &&
    @canonical.object_field(value, "strategy_revision") is Some(Number(0.0)) &&
    @canonical.object_field(value, "site") is Some(String("local")) &&
    @canonical.object_field(value, "source_pushdown") is None &&
    @canonical.object_field(value, "candidates") is Some(Array(candidates)) &&
    @canonical.array_count(candidates) == 1 &&
    @canonical.array_at(candidates, 0) is Some(candidate) &&
    @canonical.object_field(candidate, "registration")
    is Some(String(registration)) &&
    !registration.is_empty() &&
    @canonical.object_field(candidate, "state") is Some(String("selected")) &&
    @canonical.object_field(candidate, "reason") is None &&
    @canonical.object_field(value, "quantities") is Some(Array(quantities)) &&
    @canonical.array_count(quantities) == 0 &&
    @canonical.object_field(value, "logical_step_ids") is Some(Array(ids)) &&
    @canonical.array_count(ids) == 2 &&
    @canonical.array_at(ids, 0) is Some(String(actual_filter)) &&
    @canonical.array_at(ids, 1) is Some(String(actual_select)) else {
    return false
  }
  actual_filter == filter.id && actual_select == select.id
}

///|
fn emit_managed_execution_attempt(
  writer : @encode.Writer,
  task : Int32,
  attempt : Int32,
  revision : Int32,
  registration : String,
  logical_steps : ArrayView[ClientAttemptOriginalStep],
  placement : @strategy.StrategyRevision?,
  source_pushdown : ArrayView[@environment.SourcePushdownStepDecision]?,
) -> Unit raise @encode.EncodeFailure {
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
  if placement is Some(decision) {
    emit_managed_execution_exclusions(writer, decision)
  }
  @encode.end_array(writer)
  @encode.key(writer, "logical_step_ids")
  @encode.begin_array(writer)
  for step in logical_steps {
    @encode.string_value(writer, step.id)
  }
  @encode.end_array(writer)
  @encode.key(writer, "quantities")
  @encode.begin_array(writer)
  if placement is Some(decision) {
    emit_managed_execution_quantities(writer, task, decision)
  }
  @encode.end_array(writer)
  @encode.key(writer, "site")
  @encode.string_value(writer, "local")
  if source_pushdown is Some(steps) && steps.length() > 0 {
    @encode.key(writer, "source_pushdown")
    emit_client_source_pushdown_steps(writer, steps, ordinal => {
      for step in logical_steps {
        if step.ordinal == ordinal {
          return Some(step.id)
        }
      }
      None
    })
  }
  @encode.key(writer, "strategy_revision")
  @encode.number_value(writer, revision.to_double())
  @encode.key(writer, "task")
  @encode.number_value(writer, task.to_double())
  @encode.end_object(writer)
}

///|
fn emit_managed_execution_exclusions(
  writer : @encode.Writer,
  decision : @strategy.StrategyRevision,
) -> Unit raise @encode.EncodeFailure {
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
}

///|
fn emit_managed_execution_quantities(
  writer : @encode.Writer,
  task : Int32,
  decision : @strategy.StrategyRevision,
) -> Unit raise @encode.EncodeFailure {
  let peaks = @strategy.strategy_task_resource_peaks(decision, task)
  let assessment = @strategy.strategy_assessment(decision)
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
    record_headers: 2L + 3L * tasks.to_int64() + steps.to_int64(),
    reference_slots: tasks.to_int64() + 4L * steps.to_int64(),
    scalar_words: 2L + 2L * tasks.to_int64() + steps.to_int64(),
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  })
}
