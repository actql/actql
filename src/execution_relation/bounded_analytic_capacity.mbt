///|
// The actual bounded analytic constructor scans original cells with charged
// cursors and a measuring writer. It builds no input forest or measurement
// body. Keep complete operation/frame/Fragment storage and final output DATA.
// Escaping argument Text must be the original immutable payload; unknown
// constructed/recursive/optional values retain the full generic recipe.
pub fn bounded_analytic_borrows_input(kernel : @lower.PreparedKernel) -> Bool {
  bounded_analytic_staged_layout(kernel) is Some(_)
}

///|
fn analytic_staged_expression_nodes(expression : @lower.Expression?) -> Int64? {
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
) -> (@lower.PreparedAnalytic, Int64)? {
  guard @lower.kernel_analytic(kernel) is Some(analytic) &&
    analytic_execution_supported_with_numeric(analytic) &&
    bounded_number_group_scalar_schema(@lower.kernel_input_schema(kernel)) &&
    bounded_number_group_scalar_schema(@lower.kernel_output_schema(kernel)) else {
    return None
  }
  let mut scalar_nodes = 0L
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
        if @lower.group_aggregate_function(aggregate) is @relation.StringAgg {
          guard @lower.group_aggregate_byte_limit(aggregate) is Some(maximum) &&
            maximum >= 0L else {
            return None
          }
        }
        match @lower.group_aggregate_argument(aggregate) {
          @lower.AggregateRows | @lower.AggregateField(_) => None
          @lower.AggregateExpression(expression) => Some(expression)
        }
      }
    }
    guard analytic_staged_expression_nodes(argument) is Some(argument_nodes) &&
      analytic_staged_expression_nodes(@lower.analytic_call_default(call))
      is Some(default_nodes) else {
      return None
    }
    scalar_nodes += argument_nodes + default_nodes
  }
  Some((analytic, scalar_nodes))
}

///|
// Every frame result is retained in evaluated[call][row] before output-row
// admission. Price that complete staged Text independently of a tiny output
// policy. AggregateString spends one unit per output UTF-8 byte on the same
// nonrefilling control budget across all calls and rows, before construction.
// The original output holding and each current frame's builder remain separate.
fn bounded_analytic_staged_result_capacity(
  kernel : @lower.PreparedKernel,
  limits : SequenceExecutionLimits,
) -> Int64? {
  guard bounded_analytic_staged_layout(kernel) is Some((analytic, scalar_nodes)) &&
    limits.rows.max_rows >= 0 &&
    limits.max_work >= 0 else {
    return None
  }
  let rows = limits.rows.max_rows.to_int64()
  guard checked_preparation_add_product(0L, rows, scalar_nodes)
    is Some(scalar_total) else {
    return None
  }
  let mut nodes = scalar_total
  let mut bytes = 0L
  for index in 0..<@lower.analytic_call_count(analytic) {
    let call = @lower.analytic_call_at(analytic, index).unwrap()
    if @lower.analytic_call_function(call)
      is @lower.PreparedFrameAggregate(aggregate) &&
      @lower.group_aggregate_function(aggregate) is @relation.StringAgg {
      guard @lower.group_aggregate_byte_limit(aggregate) is Some(maximum) &&
        checked_preparation_add_product(nodes, rows, 1L) is Some(next_nodes) &&
        checked_preparation_add_product(bytes, rows, maximum)
        is Some(next_bytes) else {
        return None
      }
      nodes = next_nodes
      bytes = next_bytes
    }
  }
  execution_capacity_inventory_bytes([
    { unit: ValueNodeSlots, count: nodes, copies: 1, },
    {
      unit: DecodedTextBytes,
      count: Int64::min(bytes, limits.max_work.to_int64()),
      copies: 1,
    },
  ])
}
