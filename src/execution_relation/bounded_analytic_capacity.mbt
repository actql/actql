///|
// The actual bounded analytic constructor scans original cells with charged
// cursors and a measuring writer. It builds no input forest or measurement
// body. Keep complete operation/frame/Fragment storage and final output DATA.
// Escaping argument Text must be the original immutable payload; unknown
// constructed/recursive/optional values retain the full generic recipe.
pub fn bounded_analytic_borrows_input(kernel : @lower.PreparedKernel) -> Bool {
  bounded_analytic_staged_layout(kernel, 0, 0L) is Some(_)
}

///|
fn bounded_expression_staged_nodes(expression : @lower.Expression?) -> Int64? {
  match expression {
    None => Some(0L)
    Some(expression) if @lower.expression_result_borrows_payload(expression) =>
      Some(0L)
    // A constructed INT64 is a new scalar per evaluation. The existing
    // Fragment still funds its evaluation; the staged value can outlive it.
    Some(expression) if @lower.expression_contract(expression).shape
      is @contract.Signed64 => Some(1L)
    _ => None
  }
}

///|
fn bounded_analytic_staged_layout(
  kernel : @lower.PreparedKernel,
  rows : Int32,
  work : Int64,
) -> BoundedAggregateResultCapacity? {
  guard @lower.kernel_analytic(kernel) is Some(analytic) &&
    analytic_execution_supported_with_numeric(analytic) &&
    bounded_flat_scalar_schema(@lower.kernel_input_schema(kernel)) &&
    bounded_flat_scalar_schema(@lower.kernel_output_schema(kernel)) else {
    return None
  }
  let mut results : BoundedAggregateResultCapacity = {
    nodes: 0L,
    coefficient_bytes: 0L,
    string_bytes: 0L,
  }
  for index in 0..<@lower.analytic_call_count(analytic) {
    let call = @lower.analytic_call_at(analytic, index).unwrap()
    let argument = match @lower.analytic_call_function(call) {
      @lower.PreparedRowNumber
      | @lower.PreparedRank
      | @lower.PreparedDenseRank
      | @lower.PreparedPercentRank
      | @lower.PreparedNtile(_) => None
      @lower.PreparedLag(expression, _)
      | @lower.PreparedLead(expression, _)
      | @lower.PreparedFirstValue(expression)
      | @lower.PreparedLastValue(expression) => Some(expression)
      @lower.PreparedFrameAggregate(aggregate) => {
        // The argument column outlives the frame. A selected argument
        // remains covered by its own staged node geometry.
        guard results.add(aggregate, rows, 0, work) is Some(next) else {
          return None
        }
        results = next
        match @lower.group_aggregate_argument(aggregate) {
          @lower.AggregateRows | @lower.AggregateField(_) => None
          @lower.AggregateExpression(expression) => Some(expression)
        }
      }
    }
    guard bounded_expression_staged_nodes(argument) is Some(argument_nodes) &&
      bounded_expression_staged_nodes(@lower.analytic_call_default(call))
      is Some(default_nodes) else {
      return None
    }
    guard checked_preparation_add_product(
        results.nodes,
        rows.to_int64() * (argument_nodes + default_nodes),
        1L,
      )
      is Some(nodes) else {
      return None
    }
    results = { ..results, nodes, }
  }
  Some(results)
}

///|
// Every frame result is held in evaluated[call][row] before output admission.
// The original output holding and the current frame's workspace stay separate.
fn bounded_analytic_staged_result_capacity(
  kernel : @lower.PreparedKernel,
  limits : SequenceExecutionLimits,
  received_rows : Int32?,
) -> Int64? {
  let ceiling = limits.rows.max_rows
  let rows = Int32::min(ceiling, received_rows.unwrap_or(ceiling))
  guard rows >= 0 && limits.max_work >= 0 else { return None }
  bounded_analytic_staged_layout(kernel, rows, limits.max_work.to_int64()).bind(capacity => {
      capacity.bytes()
    },
  )
}
