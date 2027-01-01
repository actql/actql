///|
// The captured-entry guard borrows its current port, DAG, capture and
// requirements. The shared task driver and the native cleanup port are
// funded by their respective owners.
let captured_local_tasks_control_units : @execution.PreparationRepresentationUnits = {
  record_headers: 1L,
  reference_slots: 4L,
  scalar_words: 0L,
  owned_utf16_units: 0L,
  owned_wire_bytes: 0L,
}

///|
let captured_local_tasks_control_bytes : Int64 = @execution.preparation_representation_cost(
  captured_local_tasks_control_units,
).unwrap()

///|
/// Pure constructor quote, not a reservation or an admission. The original
/// outer Host composes this once into its fixed control reservation before
/// execute_captured_local_tasks_guarded and retains it through result/failure
/// cleanup. Source and selected Common provider capacity remain separate.
pub fn captured_local_tasks_control_capacity() -> @execution.ExecutionCapacity? {
  @execution.execution_capacity(
    captured_local_tasks_control_bytes, captured_local_tasks_control_bytes,
  )
}

///|
/// Caller controls for a retained Effect tail, composed into the original
/// Plan before execution. Provider/import/output buffers remain in that Plan's
/// existing task quotes. This accounts only for the shared driving loop:
/// its task table, current/retained/reject/lookup/cleanup closures, result/failure
/// records, per-task operation/completion aliases and ordered input wrappers.
/// Count all task-local wrappers together, even though preparation temporaries
/// normally die before the next task. No row, String or provider copy is added.
pub fn retained_effect_local_tasks_control_capacity(
  graph : @strategy.CheckedDAG,
) -> @execution.ExecutionCapacity? {
  if !@strategy.graph_program_has_effects(graph) {
    return None
  }
  guard local_tasks_drive_capacity(graph, host_drive=false) is Some(base) &&
    // The Host callback (1H/2R) and the optional completed Result lookup
    // (2H/3R) borrow the existing task table.
    @execution.preparation_representation_cost({
      record_headers: 3L,
      reference_slots: 5L,
      scalar_words: 0L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(bytes) &&
    @execution.execution_capacity(bytes, bytes) is Some(current) else {
    return None
  }
  @execution.add_execution_capacity(base, current)
}

///|
/// The SAME physical Local task loop after whole inputs have been bound to
/// its original DAG. The quote grants no SourceFree purpose or execution.
pub fn source_input_local_tasks_control_capacity(
  graph : @strategy.CheckedDAG,
) -> @execution.ExecutionCapacity? {
  if @strategy.graph_program_has_effects(graph) ||
    @strategy.graph_captured_prefix(graph) != 0 {
    return None
  }
  local_tasks_control_capacity(graph)
}

///|
/// SAME loop control plus checked finite Query-prefix guards. No Source row,
/// reader, provider or String is copied. One exact finite reference snapshot
/// prevents caller-array mutation across callbacks; use the shared array extent.
/// The current guard retains seven references (1H/7R). The private Plan
/// option adds 1H/1R/1W. RowRun checks borrow the same reference snapshot.
/// The outer caller reserves this complete control before entering the loop.
pub fn installed_captured_local_tasks_control_capacity(
  graph : @strategy.CheckedDAG,
) -> @execution.ExecutionCapacity? {
  let first = graph.capture_count().to_int64()
  if first <= 0L ||
    first >= @strategy.graph_task_count(graph).to_int64() ||
    @strategy.graph_program_has_effects(graph) {
    return None
  }
  guard local_tasks_control_capacity(graph) is Some(base) &&
    @execution.preparation_array_representation(1L, first, false)
    is Some(snapshot) &&
    @execution.compose_preparation_representation([
      {
        record_headers: 2L,
        reference_slots: 8L,
        scalar_words: 1L,
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      },
      snapshot,
    ])
    is Some(guards) &&
    @execution.preparation_representation_cost(guards) is Some(guards) &&
    @execution.execution_capacity(guards, guards) is Some(guards) else {
    return None
  }
  @execution.add_execution_capacity(base, guards)
}

///|
fn local_tasks_control_capacity(
  graph : @strategy.CheckedDAG,
) -> @execution.ExecutionCapacity? {
  guard local_tasks_drive_capacity(graph, host_drive=true) is Some(drive) &&
    captured_task_completion_control_capacity(graph) is Some(history) else {
    return None
  }
  @execution.add_execution_capacity(drive, history)
}

///|
fn local_tasks_drive_capacity(
  graph : @strategy.CheckedDAG,
  host_drive~ : Bool,
) -> @execution.ExecutionCapacity? {
  let tasks = @strategy.graph_task_count(graph).to_int64()
  let ports = @strategy.graph_data_count(graph).to_int64()
  if tasks <= 0L {
    return None
  }
  // At most one Host drive is active. Its fenced Ref (1H/1W), entry
  // closure (1H/2R), guarded execute and advance (2H/4R/1W) and copy of
  // LocalManagedDispatchOperations (1H/24R/1W) coexist with the task table.
  let (drive_headers, drive_refs, drive_words) = if host_drive {
    (5L, 30L, 3L)
  } else {
    (0L, 0L, 0L)
  }
  let bytes = @execution.preparation_representation_cost({
    // Fixed loop/result/error frames; each task's record, Some/Result and
    // preparation/obligation wrappers; each ordered port's variant and array.
    // The retained owner predicate drops two captured references. The result
    // now retains its handoff current port, adding one reference. The task
    // scope also retains one optional Result lookup field. The DAG lifetime
    // has one optional reference for committed Result-input bindings.
    record_headers: 16L + 12L * tasks + 2L * ports + drive_headers,
    reference_slots: 32L + 17L * tasks + 4L * ports + drive_refs,
    scalar_words: 8L + 4L * tasks + ports + drive_words,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  })
  bytes.bind(value => @execution.execution_capacity(value, value))
}

///|
// The Run control owner retains completion evidence beyond output retirement.
// Per checked task: completion field; completion Some + record; count Some;
// occurrence Some + record. Original identity/target are borrowed DATA only.
// No rows, callbacks, input binding, holding or owned text/wire are retained.
fn captured_task_completion_control_capacity(
  graph : @strategy.CheckedDAG,
) -> @execution.ExecutionCapacity? {
  let tasks = @strategy.captured_task_completion_history_count(graph).to_int64()
  guard @strategy.captured_result_read_history_units(graph) is Some(reads) else {
    return None
  }
  @execution.compose_preparation_representation([
    {
      record_headers: 5L * tasks,
      reference_slots: 7L * tasks,
      scalar_words: 4L * tasks,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    },
    reads,
  ])
  .bind(@execution.preparation_representation_cost)
  .bind(bytes => @execution.execution_capacity(bytes, bytes))
}

///|
// Effect's outer Run token retains the history through completion and recovery.
// The independently funded suffix only owns its driving loop.
fn retained_effect_operation_inventory_capacity(
  graph : @strategy.CheckedDAG,
  control : @execution.ExecutionCapacity,
  implementation_retained : Int64,
  implementation_workspace : Int64,
) -> (@execution.ExecutionCapacity, Int64)? {
  guard captured_task_completion_control_capacity(graph) is Some(history) &&
    @execution.add_execution_capacity(control, history) is Some(base) &&
    @execution.checked_preparation_add_product(
      @execution.execution_capacity_execution_bytes(base),
      implementation_retained,
      1L,
    )
    is Some(idle) &&
    @execution.checked_preparation_add_product(
      implementation_retained, implementation_workspace, 1L,
    )
    is Some(working) &&
    @execution.execution_capacity(implementation_retained, working)
    is Some(implementation) &&
    @execution.add_execution_capacity(base, implementation) is Some(full) else {
    return None
  }
  Some((full, idle))
}
