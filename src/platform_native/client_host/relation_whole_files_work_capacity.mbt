///|
// The entry's same-Plan geometry lookup repeats the original admission Some
// (H1/R1/W1), then returns graph/row/two-count tuple and Some (H2/R3/W3).
// Precompute this fixed quantity outside the Read whose grow it precedes.
let native_whole_files_entry_geometry_bytes : Int64 = @execution.preparation_representation_cost({
    record_headers: 3L,
    reference_slots: 4L,
    scalar_words: 4L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  },
).unwrap()

///|
// Original Model settings, retained Source vector wrapper, the one pending
// result cell, configuration callback and failure holder before data sizing.
let native_whole_model_start_control_bytes : Int64 = @execution.preparation_representation_cost({
    record_headers: 10L,
    reference_slots: 19L,
    scalar_words: 8L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  },
).unwrap()

///|
/// Complete Whole-input control peak on the SAME prepared Work. Every
/// Source has its own already-quoted physical capture/provider debt. This
/// recipe adds the Native vectors, per-slot typed handoffs, partial-open
/// cleanup frontier and the existing Common complete-input executor.
pub fn native_relation_whole_files_work_control_capacity(
  sources : Array[NativeRelationFileWholeSource],
  graph : @strategy.CheckedDAG,
  model~ : Bool = false,
  terminal~ : Bool = false,
) -> @execution.ExecutionCapacity? {
  let count = sources.length()
  if count <= 0 {
    return None
  }
  // Terminal Content funds the prefix in its own retained Plan. File Work
  // needs the capture handoff, but never constructs the local task scheduler.
  let (compute_retained, compute_working) = if terminal {
    (0L, 0L)
  } else {
    guard @local.source_input_local_tasks_control_capacity(graph)
      is Some(compute) else {
      return None
    }
    (
      @execution.execution_capacity_retained_bytes(compute),
      @execution.execution_capacity_execution_bytes(compute),
    )
  }
  // The locator snapshot borrows one optional listing provider per slot.
  relation_file_work_control_capacity(
    count.to_int64(),
    count.to_int64(),
    0L,
    21L * count.to_int64(),
    if model {
      native_whole_model_start_control_bytes
    } else {
      0L
    },
    compute_retained,
    compute_working,
  )
}

///|
/// Original Read constructor and all selection snapshots, separate from the
/// one business Work debit. No capacity is acquired by this quantity DATA.
pub fn native_relation_whole_files_entry_read_capacity(
  sources : Array[NativeRelationFileWholeSource],
  graph : @strategy.CheckedDAG,
  model~ : Bool = false,
  terminal~ : Bool = false,
) -> @execution.ExecutionCapacity? {
  native_relation_whole_files_work_control_capacity(
    sources,
    graph,
    model~,
    terminal~,
  ).bind(work => {
    relation_file_entry_read_capacity(
      work, native_whole_files_entry_geometry_bytes,
    )
  })
}
