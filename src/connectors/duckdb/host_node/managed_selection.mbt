///|
/// Opaque conditional selection preparation. It owns only private copied
/// metadata; input authority and actual execution remain with existing owners.
struct ManagedNodeSelection {
  cursor : @execution.ManagedViewSelectionPreparation[Int32]
  available : () -> Bool
}

///|
pub fn managed_query_selection_begin(
  query : @duckdb.ManagedFixedQuery[Int32],
  rows : Array[Int32],
  max_cells : Int32,
  max_work : Int32,
) -> ManagedNodeSelection raise NodeHostFailure {
  match
    @duckdb.begin_managed_fixed_query_selection(
      query, rows, max_cells, max_work,
    ) {
    Ok(cursor) => { cursor, available: fn() { true }, }
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("managedSelectionAdvance")
pub fn managed_selection_advance(
  selection : ManagedNodeSelection,
  quantum : Int32,
) -> (Bool, Int32) raise NodeHostFailure {
  if !(selection.available)() {
    managed_selection_cancel(selection) |> ignore
    raise InvalidCommand
  }
  match @execution.advance_managed_view_selection(selection.cursor, quantum) {
    Ok(poll) => poll
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("managedSelectionTake")
pub fn managed_selection_take(
  selection : ManagedNodeSelection,
) -> @execution.ManagedViewSelection[Int32] raise NodeHostFailure {
  if !(selection.available)() {
    managed_selection_cancel(selection) |> ignore
    raise InvalidCommand
  }
  match @execution.take_managed_view_selection(selection.cursor) {
    Ok(value) => value
    Err(_) => raise InvalidCommand
  }
}

///|
#export_name("managedSelectionCancel")
pub fn managed_selection_cancel(selection : ManagedNodeSelection) -> Bool {
  @execution.cancel_managed_view_selection_preparation(selection.cursor)
}

///|
pub fn managed_strategy_selection_begin(
  run : ManagedComputeNodeRun,
  rows : Array[Int32],
) -> ManagedNodeSelection raise NodeHostFailure {
  if run.closed {
    raise InvalidCommand
  }
  let selection = managed_query_selection_begin(
    @duckdb_driver.captured_managed_duckdb_query(run.task),
    rows,
    run.max_index_cells,
    run.limits.values.max_work,
  )
  { ..selection, available: fn() { !run.closed }, }
}

///|
#export_name("managedQuerySelectionBegin")
pub fn managed_query_selection_begin__js(
  js_arg_0 : @duckdb.ManagedFixedQuery[Int32],
  js_arg_1 : FixedArray[Int32],
  js_arg_2 : Int32,
  js_arg_3 : Int32,
) -> ManagedNodeSelection raise NodeHostFailure {
  let js_boundary_export_result = managed_query_selection_begin(
    js_arg_0,
    Array::from_fixed_array(js_arg_1),
    js_arg_2,
    js_arg_3,
  )
  js_boundary_export_result
}

///|
#export_name("managedStrategySelectionBegin")
pub fn managed_strategy_selection_begin__js(
  js_arg_0 : ManagedComputeNodeRun,
  js_arg_1 : FixedArray[Int32],
) -> ManagedNodeSelection raise NodeHostFailure {
  let js_boundary_export_result = managed_strategy_selection_begin(
    js_arg_0,
    Array::from_fixed_array(js_arg_1),
  )
  js_boundary_export_result
}
