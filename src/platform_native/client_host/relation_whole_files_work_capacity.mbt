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
  let site_count = sources
    .iter()
    .filter(source => {
      source.physical
      is (SiteInput(_, _, _, _) | CatalogInput(_) | CapturedCatalogInput(_, _))
    })
    .count()
    .to_int64()
  let site_vectors = if site_count == 0L { 0L } else { 1L }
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
  guard relation_file_work_control_bytes() is Some(fixed) &&
    native_relation_whole_file_clock_capacity() is Some(clock) &&
    @execution.preparation_array_representation(
      12L + site_vectors,
      12L * count.to_int64() + site_count,
      true,
    )
    is Some(vector_units) &&
    @execution.preparation_representation_cost(vector_units) is Some(vectors) &&
    @execution.preparation_representation_cost({
      // Read/acquisition tuples, option/Result handoffs and per-slot Source
      // wrappers; the fixed partial failure/capture/clock/cleanup closures.
      // The same managed-owner/count route pair adds H1/R1/W1.
      // One additional original prepared-extent check after the once-only
      // Ledger take: backed-original and binding Ok(Unit), holder Ok,
      // extent pair/Ok, map_err closure and conservative mapped Ok.
      // H7/R3/W9 = 208 logical bytes, summed without cleanup/GC reuse.
      // The body Some is borrowed; owner-retired and scope checks are pure.
      // The locator snapshot also borrows one optional listing provider.
      record_headers: 33L + 7L + 12L * count.to_int64() + 3L * site_count,
      reference_slots: 65L + 3L + 21L * count.to_int64() + 4L * site_count,
      scalar_words: 49L + 9L + 12L * count.to_int64() + 2L * site_count,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(wrappers) else {
    return None
  }
  let mut retained = if model {
    guard @execution.checked_preparation_add_product(
        fixed, native_whole_model_start_control_bytes, 1L,
      )
      is Some(value) else {
      return None
    }
    value
  } else {
    fixed
  }
  for input in sources {
    guard input.physical is FileInput(provider, selection, limits, _) else {
      continue
    }
    guard @row_file.native_relation_file_caller_preparation_inventory(
        selection,
        limits,
        prepared_provider=Some(provider),
      )
      is Some(units) &&
      @execution.preparation_representation_cost(units) is Some(bytes) &&
      @execution.checked_preparation_add_product(retained, bytes, 1L)
      is Some(next) else {
      return None
    }
    retained = next
  }
  guard @execution.checked_preparation_add_product(retained, vectors, 1L)
    is Some(base) &&
    @execution.checked_preparation_add_product(base, wrappers, 1L) is Some(base) &&
    @execution.checked_preparation_add_product(
      base,
      @execution.execution_capacity_retained_bytes(clock),
      1L,
    )
    is Some(base) &&
    @execution.checked_preparation_add_product(base, compute_retained, 1L)
    is Some(r) &&
    @execution.checked_preparation_add_product(base, compute_working, 1L)
    is Some(e) else {
    return None
  }
  @execution.execution_capacity(r, e)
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
  guard native_relation_whole_files_work_control_capacity(
      sources,
      graph,
      model~,
      terminal~,
    )
    is Some(work) &&
    native_relation_whole_file_preback_read_capacity() is Some(backing) &&
    @execution.checked_preparation_add_product(
      @execution.execution_capacity_retained_bytes(work),
      native_whole_files_entry_geometry_bytes,
      1L,
    )
    is Some(retained) &&
    @execution.checked_preparation_add_product(
      @execution.execution_capacity_execution_bytes(work),
      native_whole_files_entry_geometry_bytes,
      1L,
    )
    is Some(executing) else {
    return None
  }
  let mut r = retained
  let mut e = executing
  for source in sources {
    guard source.physical is FileInput(_, selection, _, _) else { continue }
    guard native_relation_file_entry_read_control_capacity(
        selection,
        prepared_diagnostic=true,
      )
      is Some(entry) &&
      @execution.checked_preparation_add_product(
        r,
        @execution.execution_capacity_retained_bytes(entry),
        1L,
      )
      is Some(nr) &&
      @execution.checked_preparation_add_product(
        e,
        @execution.execution_capacity_execution_bytes(entry),
        1L,
      )
      is Some(ne) else {
      return None
    }
    r = nr
    e = ne
  }
  guard @execution.checked_preparation_add_product(
      r,
      @execution.execution_capacity_retained_bytes(backing),
      1L,
    )
    is Some(r) &&
    @execution.checked_preparation_add_product(
      e,
      @execution.execution_capacity_execution_bytes(backing),
      1L,
    )
    is Some(e) else {
    return None
  }
  @execution.execution_capacity(r, e)
}
