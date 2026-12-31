///|
// These predicate leaves borrow checked scalar cells or immutable scalar
// literals. Reject copied expression views before asking for their body.
fn bounded_string_group_scalar_filter_leaf(
  expression : @lower.Expression,
) -> Bool {
  match @lower.expression_contract(expression).shape {
    @contract.Number | @contract.Boolean => ()
    _ => return false
  }
  if @lower.expression_view_entries(expression) != 0 {
    return false
  }
  match @lower.expression_body(expression) {
    @lower.Field(_, @relation.InputField(_))
    | @lower.Literal(_)
    | @lower.TypedNull => true
    _ => false
  }
}

///|
// Keep the complete existing Fragment context and its live-value/frame quote.
// This only classifies a closed scalar predicate whose evaluation introduces
// no Text/container payload or copied input forest. Unknown bodies fall back.
fn bounded_string_group_scalar_filter(expression : @lower.Expression) -> Bool {
  guard @lower.expression_contract(expression).shape is @contract.Boolean &&
    @lower.expression_view_entries(expression) == 0 else {
    return false
  }
  match @lower.expression_body(expression) {
    @lower.Binary(operator, left, right) => {
      match operator {
        @lower.Equal
        | @lower.NotEqual
        | @lower.IsDistinctFrom
        | @lower.Less
        | @lower.LessEqual
        | @lower.Greater
        | @lower.GreaterEqual => ()
        _ => return false
      }
      bounded_string_group_scalar_filter_leaf(left) &&
      bounded_string_group_scalar_filter_leaf(right)
    }
    @lower.Unary(operator, child) => {
      match operator {
        @lower.Not
        | @lower.IsNull
        | @lower.NotNull
        | @lower.IsTrue
        | @lower.IsFalse
        | @lower.IsUnknown => ()
        _ => return false
      }
      bounded_string_group_scalar_filter_leaf(child)
    }
    @lower.Field(_, @relation.InputField(_))
    | @lower.Literal(_)
    | @lower.TypedNull => true
    _ => false
  }
}

///|
fn bounded_string_group_number_cast(expression : @lower.Expression) -> Bool {
  @lower.expression_view_entries(expression) == 0 &&
  @lower.expression_contract(expression).shape is @contract.Text(_) &&
  @lower.expression_body(expression) is @lower.Cast(child) &&
  @lower.expression_view_entries(child) == 0 &&
  @lower.expression_contract(child).shape is @contract.Number &&
  @lower.expression_body(child) is @lower.Field(_, @relation.InputField(_))
}

///|
// Parameter lowering retains the same checked literal. Its existing Fragment
// evaluation captures that immutable Text (or Null), without constructing a
// Text payload or an input forest. The full Fragment snapshot, roots and
// frame quote remains selected by bounded_group_step_supported. A cast of
// an original Number field borrows the input and funds its new Text below.
fn bounded_string_group_argument(
  kernel : @lower.PreparedKernel,
  argument : @lower.PreparedAggregateArgument,
) -> Bool {
  match argument {
    @lower.AggregateField(field) =>
      @schema.lookup(@lower.kernel_input_schema(kernel), field)
      .map(contract => contract.shape is @contract.Text(_))
      .unwrap_or(false)
    @lower.AggregateExpression(expression) => {
      if !(@lower.expression_contract(expression).shape is @contract.Text(_)) ||
        @lower.expression_view_entries(expression) != 0 {
        return false
      }
      match @lower.expression_body(expression) {
        @lower.Literal(checked) =>
          checked.value is @admitted.Text(_) || checked.value is @admitted.Null
        @lower.TypedNull => true
        @lower.Cast(_) => bounded_string_group_number_cast(expression)
        _ => false
      }
    }
    _ => false
  }
}

///|
// The direct ordered StringAgg constructor keeps contributor indices and
// borrowed flat cells. Its sorter and exact UTF16 builder reserve the SAME
// RowWorkspace before allocation, including the builder/to_string overlap.
// Complete output Text DATA remains independently charged by the row limits.
// DISTINCT keeps its complete charged index/sorter. A closed scalar filter
// keeps the same Fragment context, logical roots and work. The selected
// Number cast keeps an additional Text holding through the contributor sort.
// Other constructed Text and recursive arguments keep the full recipe.
pub fn bounded_string_group_borrows_input(
  kernel : @lower.PreparedKernel,
) -> Bool {
  guard bounded_scalar_group(kernel) is Some(group) else { return false }
  let count = @lower.group_aggregate_count(group)
  let mut string = false
  for index in 0..<count {
    let aggregate = @lower.group_aggregate_at(group, index).unwrap()
    guard bounded_group_contributor(kernel, aggregate) is Some(_) else {
      return false
    }
    string = string ||
      @lower.group_aggregate_function(aggregate) is @relation.StringAgg
  }
  string
}

///|
fn bounded_ordered_string_aggregate(
  kernel : @lower.PreparedKernel,
  aggregate : @lower.PreparedAggregate,
) -> Bool {
  guard bounded_string_group_argument(
      kernel,
      @lower.group_aggregate_argument(aggregate),
    ) &&
    @lower.group_aggregate_result(aggregate).shape is @contract.Text(_) &&
    @lower.group_aggregate_delimiter(aggregate) is Some(_) &&
    @lower.group_aggregate_byte_limit(aggregate) is Some(maximum) &&
    maximum >= 0L &&
    @lower.group_aggregate_order_count(aggregate) > 0 else {
    return false
  }
  for index in 0..<@lower.group_aggregate_order_count(aggregate) {
    guard @lower.group_aggregate_order_term_at(aggregate, index)
      is Some((field, _, _)) &&
      @schema.lookup(@lower.kernel_input_schema(kernel), field) is Some(_) else {
      return false
    }
  }
  true
}

///|
fn bounded_scalar_group(
  kernel : @lower.PreparedKernel,
) -> @lower.PreparedGroup? {
  guard @lower.kernel_group(kernel) is Some(group) &&
    !@lower.group_is_window(group) &&
    bounded_flat_scalar_schema(@lower.kernel_input_schema(kernel)) &&
    bounded_flat_scalar_schema(@lower.kernel_output_schema(kernel)) else {
    return None
  }
  Some(group)
}

///|
// One new value can outlive its Fragment in the contributor array. The
// text bound is for its detached payload, not the original borrowed cell.
priv enum BoundedGroupContributor {
  BorrowedContributor
  ScalarContributor
  CastTextContributor
}

///|
fn bounded_group_contributor(
  kernel : @lower.PreparedKernel,
  aggregate : @lower.PreparedAggregate,
) -> BoundedGroupContributor? {
  if @lower.group_aggregate_filter(aggregate) is Some(filter) &&
    !bounded_string_group_scalar_filter(filter) {
    return None
  }
  let argument = @lower.group_aggregate_argument(aggregate)
  if @lower.group_aggregate_function(aggregate) is @relation.StringAgg {
    guard bounded_ordered_string_aggregate(kernel, aggregate) else {
      return None
    }
    return Some(
      if argument is @lower.AggregateExpression(expression) &&
        bounded_string_group_number_cast(expression) {
        CastTextContributor
      } else {
        BorrowedContributor
      },
    )
  }
  guard @lower.group_aggregate_order_count(aggregate) == 0 else { return None }
  match argument {
    @lower.AggregateRows | @lower.AggregateField(_) => Some(BorrowedContributor)
    @lower.AggregateExpression(expression) =>
      match bounded_expression_staged_nodes(Some(expression)) {
        Some(0L) => Some(BorrowedContributor)
        Some(_) => Some(ScalarContributor)
        None => None
      }
  }
}

///|
// The contributor array is released before the next aggregate. Completed
// values are kept together until the current group's output row is admitted.
fn bounded_group_staged_capacity(
  kernel : @lower.PreparedKernel,
  limits : SequenceExecutionLimits,
  received_rows : Int32?,
) -> Int64? {
  guard bounded_scalar_group(kernel) is Some(group) &&
    limits.max_work >= 0 &&
    limits.rows.operation_entries >= 0 else {
    return None
  }
  let slots = limits.rows.operation_entries / aggregate_contributor_slots
  let rows = Int32::min(slots, received_rows.unwrap_or(slots))
  let mut peak = 0L
  let mut result_nodes = 0L
  let mut result_bytes = 0L
  let mut string_bytes = 0L
  for index in 0..<@lower.group_aggregate_count(group) {
    let aggregate = @lower.group_aggregate_at(group, index).unwrap()
    guard bounded_group_contributor(kernel, aggregate) is Some(contributor) else {
      return None
    }
    let (count, width) = match contributor {
      BorrowedContributor => (0, 0)
      ScalarContributor => (Int32::min(rows, limits.max_work), 0)
      CastTextContributor =>
        (
          Int32::min(rows, limits.max_work / scalar_cast_work),
          scalar_cast_text_growth_bytes,
        )
    }
    guard execution_capacity_inventory_bytes([
        { unit: ValueNodeSlots, count: count.to_int64(), copies: 1, },
        {
          unit: DecodedTextBytes,
          count: count.to_int64() * width.to_int64(),
          copies: 1,
        },
      ])
      is Some(contributor_bytes) else {
      return None
    }
    peak = Int64::max(peak, contributor_bytes)
    if @lower.group_aggregate_function(aggregate) is @relation.StringAgg {
      let maximum = @lower.group_aggregate_byte_limit(aggregate).unwrap()
      // The same nonrefilling work counter charges each string byte before
      // allocation. Saturate at that counter rather than summing declared caps.
      let work = limits.max_work.to_int64()
      string_bytes += Int64::min(maximum, work - string_bytes)
      result_nodes += 1L
    } else if @lower.group_aggregate_function(aggregate) is @relation.Sum &&
      @lower.group_aggregate_result(aggregate).shape
      is @contract.Decimal(precision~, ..) {
      result_bytes += precision.to_int64() + 1L
      result_nodes += 1L
    }
  }
  guard execution_capacity_inventory_bytes([
      { unit: ValueNodeSlots, count: result_nodes, copies: 1, },
      { unit: DecodedTextBytes, count: result_bytes + string_bytes, copies: 1, },
    ])
    is Some(staged_results) else {
    return None
  }
  checked_preparation_add_product(peak, staged_results, 1L)
}

///|
// Only these fixed built-in constructors select this serial peak. The Values
// literal borrows its same-owner cached DATA; the direct StringAgg and final
// projection keep their complete output holdings. Their operation kinds never
// consult an injected family in bounded_relation_step_provider.
pub fn bounded_literal_string_group_chain(sequence : GeneratedSequence) -> Bool {
  let prepared = @lower.bound_preparation(generated_sequence_owner(sequence))
  guard sequence.selected_steps is None &&
    sequence.selected_prefix_end is None &&
    @lower.sequence_count(sequence.sequence) == 3 &&
    @lower.preparation_input_count(prepared) == 0 &&
    @lower.node_count(prepared) == 3 &&
    generated_sequence_step_count(sequence) == 3 &&
    generated_sequence_step_index_at(sequence, 0) == Some(0) &&
    generated_sequence_step_index_at(sequence, 1) == Some(1) &&
    generated_sequence_step_index_at(sequence, 2) == Some(2) &&
    generated_sequence_step_at(sequence, 0) is Some(@lower.ValuesStep(_)) &&
    generated_sequence_step_at(sequence, 1) is Some(@lower.RowStep(group)) &&
    bounded_string_group_borrows_input(group) &&
    @lower.kernel_group(group) is Some(direct) &&
    @lower.group_aggregate_count(direct) == 1 &&
    @lower.group_aggregate_at(direct, 0) is Some(aggregate) &&
    @lower.group_aggregate_argument(aggregate) is @lower.AggregateField(_) &&
    @lower.group_aggregate_filter(aggregate) is None &&
    @lower.group_aggregate_distinct(aggregate) != Some(true) &&
    generated_sequence_step_at(sequence, 2) is Some(@lower.RowStep(projection)) &&
    @lower.kernel_is_projection(projection) &&
    @lower.node_at(prepared, 0) is Some(seed) &&
    @lower.node_input_count(seed) == 0 &&
    @lower.node_values_row_count(seed) is Some(_) &&
    @lower.node_values_literal_text_bytes(seed) is Some(_) else {
    return false
  }
  for index in 1..<3 {
    guard @lower.node_at(prepared, index) is Some(node) &&
      @lower.node_input_count(node) == 1 &&
      @lower.node_input_target(node, 0) == Some(@pipeline.Step(index - 1)) else {
      return false
    }
  }
  for index in 0..<3 {
    if index == 1 {
      continue
    }
    guard @lower.preparation_schema_at(prepared, @pipeline.Step(index))
      is Some(schema) &&
      @schema.all_fields_required(schema) else {
      return false
    }
    for field in 0..<@schema.field_count(schema) {
      if !json_leaf_representation_contract(
          @schema.field_at(schema, field).unwrap().contract,
        ) {
        return false
      }
    }
  }
  true
}
