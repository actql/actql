///|
/// A conservative allowance for an unclassified node or structural frame.
/// Measured value backing is priced by its kind and owned extent instead.
pub fn execution_capacity_node_bytes() -> Int64 {
  256L
}

///|
/// Host-private capacity allowances for the existing bounded row executor, not
/// measured heap/RSS or a replacement for any selected logical budget.
pub struct ExecutionCapacity {
  retained_bytes : Int64
  execution_bytes : Int64
}

///|
pub fn execution_capacity(
  retained_bytes : Int64,
  execution_bytes : Int64,
) -> ExecutionCapacity? {
  if retained_bytes < 0L || execution_bytes < retained_bytes {
    None
  } else {
    Some({ retained_bytes, execution_bytes, })
  }
}

///|
pub fn execution_capacity_retained_bytes(value : ExecutionCapacity) -> Int64 {
  value.retained_bytes
}

///|
pub fn execution_capacity_execution_bytes(value : ExecutionCapacity) -> Int64 {
  value.execution_bytes
}

///|
/// Price the declared simultaneous input inventory with the existing ledger
/// tariffs. A measured shape can select a reservation; it cannot grant one.
pub fn estimate_execution_input_capacity(
  retained : Array[ExecutionCapacityItem],
  workspace : Array[ExecutionCapacityItem],
  overlap : ExecutionCapacityOverlap,
  observed~ : (Array[ExecutionCapacityItem], Array[ExecutionCapacityItem])? = None,
) -> @preparation_counts.CapacityEstimate[ExecutionCapacity]? {
  guard execution_capacity_inventory(retained, workspace, overlap)
    is Some(upper_bound) else {
    return None
  }
  match observed {
    None => Some({ upper_bound, estimate: None, })
    Some((retained, workspace)) => {
      guard execution_capacity_inventory(retained, workspace, overlap)
        is Some(estimate) else {
        return None
      }
      let upper_bound = {
        retained_bytes: Int64::max(
          upper_bound.retained_bytes,
          estimate.retained_bytes,
        ),
        execution_bytes: Int64::max(
          upper_bound.execution_bytes,
          estimate.execution_bytes,
        ),
      }
      Some({ upper_bound, estimate: Some(estimate), })
    }
  }
}

///|
/// A selected sequence keeps the original context inventory for exact owner
/// validation, but only its selected operations can allocate fragment state.
fn capacity_uses_fragment_step(
  generated : GeneratedSequence,
  step : Int32,
) -> Bool {
  if generated.selected_steps is None && generated.selected_prefix_end is None {
    return true
  }
  for index in 0..<generated_sequence_step_count(generated) {
    if generated_sequence_step_index_at(generated, index) == Some(step) {
      return true
    }
  }
  false
}

///|
pub fn generated_sequence_capacity(
  generated : GeneratedSequence,
  limits : SequenceExecutionLimits,
  measurement : FixedInputGuardMeasureLimits,
) -> ExecutionCapacity? {
  sequence_capacity_with_measurement(generated, limits, measurement, false)
}

///|
/// FixedRecordGuardScan reserves the measuring writer and emitter in the
/// sequence's operation slots before construction. Its cumulative counters
/// create neither a second value forest nor an encoded output buffer.
pub fn record_guard_sequence_capacity(
  generated : GeneratedSequence,
  limits : SequenceExecutionLimits,
  measurement : FixedInputGuardMeasureLimits,
) -> ExecutionCapacity? {
  sequence_capacity_with_measurement(generated, limits, measurement, true)
}

///|
fn sequence_capacity_with_measurement(
  generated : GeneratedSequence,
  limits : SequenceExecutionLimits,
  measurement : FixedInputGuardMeasureLimits,
  bounded_measurement : Bool,
) -> ExecutionCapacity? {
  generated_sequence_capacity_with_roots(
    generated,
    limits,
    measurement,
    limits.rows.retained_entries.to_int64() +
    limits.rows.metadata_entries.to_int64(),
    limits.rows.metadata_entries.to_int64(),
    false,
    bounded_measurement~,
  )
}

///|
// Immediate scalar cells are borrowed without an input tree conversion. The
// bounded reader still charges every original logical occurrence; temporary
// row arrays and expression roots remain with their existing workspace owner.
fn bounded_immediate_binding_schema(schema : @schema.Schema) -> Bool {
  if !@schema.all_fields_required(schema) {
    return false
  }
  for index in 0..<@schema.field_count(schema) {
    match @schema.field_at(schema, index).unwrap().contract.shape {
      @contract.Number | @contract.Boolean => ()
      _ => return false
    }
  }
  true
}

///|
// The bounded direct COUNT/COUNT_IF reader borrows required scalar cells,
// including nullable Number/Bool, captured Signed64 and immutable Text. Its sorter/group/aggregate
// cursors are charged to operation_entries; it constructs no input value forest.
// Resolving a direct field and testing NULL/Bool use the same bounded cursor.
// Keep recursive/presence and expression aggregates on the full recipe.
fn bounded_count_group_borrows_input(kernel : @lower.PreparedKernel) -> Bool {
  guard @lower.kernel_count_group(kernel) is Some(group) &&
    @lower.count_group_aggregate_count(group) > 0 &&
    bounded_number_group_scalar_schema(
      @lower.kernel_input_schema(kernel),
      // Unkeyed COUNT charges the original decimal coefficient through its
      // stepped input measure. COUNT(field) only tests the original for NULL.
      decimal=@lower.count_group_key_count(group) == 0,
    ) &&
    bounded_number_group_scalar_schema(@lower.kernel_output_schema(kernel)) else {
    return false
  }
  true
}

///|
fn bounded_number_group_scalar_schema(
  schema : @schema.Schema,
  decimal~ : Bool = false,
) -> Bool {
  if !@schema.all_fields_required(schema) {
    return false
  }
  for field in 0..<@schema.field_count(schema) {
    match @schema.field_at(schema, field).unwrap().contract.shape {
      @contract.Number
      | @contract.Signed64
      | @contract.Boolean
      | @contract.Text(_) => ()
      @contract.Decimal(..) if decimal => ()
      _ => return false
    }
  }
  true
}

///|
// The actual bounded group constructor scans the original scalar cells.
// Its contributor arrays, DISTINCT hash/comparison cursors and output recheck
// reserve the existing RowWorkspace; no input forest or measurement wire is
// copied. Keep complete output DATA and Fragment inventories independently.
// This is a representation proof, not another aggregate-support table.
fn bounded_scalar_group_borrows_input(kernel : @lower.PreparedKernel) -> Bool {
  guard @lower.kernel_group(kernel) is Some(group) &&
    !@lower.group_is_window(group) &&
    @lower.group_aggregate_count(group) > 0 &&
    bounded_number_group_scalar_schema(@lower.kernel_input_schema(kernel)) &&
    bounded_number_group_scalar_schema(@lower.kernel_output_schema(kernel)) else {
    return false
  }
  for index in 0..<@lower.group_aggregate_count(group) {
    let aggregate = @lower.group_aggregate_at(group, index).unwrap()
    if @lower.group_aggregate_order_count(aggregate) != 0 {
      return false
    }
    if @lower.group_aggregate_filter(aggregate) is Some(filter) &&
      !bounded_string_group_scalar_filter(filter) {
      return false
    }
    match @lower.group_aggregate_argument(aggregate) {
      @lower.AggregateRows => ()
      @lower.AggregateField(_) => ()
      @lower.AggregateExpression(expression) =>
        // Walk the checked expression without copying a branch view. Only
        // the result can be borrowed; its Fragment still funds evaluation.
        if !@lower.expression_result_borrows_payload(expression) {
          // Keep the existing direct scalar fields and literals (including
          // Signed64) outside the proof's Number/Boolean/Text domain.
          if @lower.expression_view_entries(expression) != 0 {
            return false
          }
          match @lower.expression_body(expression) {
            @lower.Field(_, @relation.InputField(_))
            | @lower.Literal(_)
            | @lower.TypedNull => ()
            _ => return false
          }
        }
    }
  }
  true
}

///|
/// Direct Number SUM/AVG and row COUNT borrow the original scalar input cells.
/// Key cells are returned from the representative input row; aggregate Number
/// cells and pending row arrays are funded by the complete group workspace.
/// Constructed/dynamic/recursive/presence-bearing families keep the full path.
pub fn bounded_number_group_borrows_input(
  kernel : @lower.PreparedKernel,
) -> Bool {
  // The specialized direct COUNT kernel uses the same borrowed scalar
  // constructor; retain its checked argument and NULL semantics unchanged.
  if @lower.kernel_count_group(kernel) is Some(_) {
    return bounded_count_group_borrows_input(kernel)
  }
  guard @lower.kernel_group(kernel) is Some(group) &&
    !@lower.group_is_window(group) &&
    @lower.group_aggregate_count(group) > 0 else {
    return false
  }
  let input = @lower.kernel_input_schema(kernel)
  if !bounded_number_group_scalar_schema(input) ||
    !bounded_number_group_scalar_schema(@lower.kernel_output_schema(kernel)) {
    return false
  }
  for index in 0..<@lower.group_aggregate_count(group) {
    let aggregate = @lower.group_aggregate_at(group, index).unwrap()
    guard @lower.group_aggregate_filter(aggregate) is None &&
      @lower.group_aggregate_distinct(aggregate) != Some(true) &&
      @lower.group_aggregate_order_count(aggregate) == 0 &&
      @lower.group_aggregate_result(aggregate).shape is @contract.Number else {
      return false
    }
    match
      (
        @lower.group_aggregate_function(aggregate),
        @lower.group_aggregate_argument(aggregate),
      ) {
      (@relation.Sum | @relation.Avg, @lower.AggregateField(field)) => {
        guard @schema.lookup(input, field) is Some(contract) &&
          contract.shape is @contract.Number else {
          return false
        }
      }
      // COUNT(*) counts row occurrences without reading an argument or
      // constructing a value forest. COUNT(field) has a distinct NULL rule
      // and keeps its original recipe; no argument is erased by this proof.
      (@relation.Count, @lower.AggregateRows) => ()
      (@relation.Count, @lower.AggregateExpression(expression)) => {
        // A typed NULL, including its checked scalar CAST, constructs no
        // input forest. The actual expression still runs with its original
        // Fragment context, NULL rule and logical/physical guards.
        match @lower.expression_contract(expression).shape {
          @contract.Number | @contract.Boolean => ()
          _ => return false
        }
        match @lower.expression_body(expression) {
          @lower.TypedNull => ()
          @lower.Cast(child) if @lower.expression_body(child)
            is @lower.TypedNull => ()
          _ => return false
        }
      }
      _ => return false
    }
  }
  true
}

///|
/// Flat joins use the same charged comparison cursor for Text in either
/// traversal direction. Missing outer partners add NULL only to the metered
/// output. Recursive carried values retain the existing INNER-only proof.
pub fn bounded_join_borrows_input(kernel : @lower.PreparedJoinKernel) -> Bool {
  let owner = @lower.bound_preparation(@lower.join_kernel_owner(kernel))
  let step = @lower.join_kernel_step(kernel)
  let profile = @lower.join_kernel_profile(kernel)
  let kind = @lower.inner_join_kind(profile)
  guard kind != @join.Full &&
    @lower.inner_join_key_count(profile) > 0 &&
    @lower.node_at(owner, step) is Some(node) &&
    @lower.node_input_count(node) == 2 &&
    @lower.preparation_schema_at(owner, @pipeline.Step(step)) is Some(output) &&
    @schema.all_fields_required(output) else {
    return false
  }
  // The checked keys are fields of these two inputs. When every field
  // qualifies, composite keys require no further name lookup.
  if bounded_number_group_scalar_schema(output) &&
    bounded_number_group_scalar_schema(
      @lower.inner_join_input_schema(profile, true),
    ) &&
    bounded_number_group_scalar_schema(
      @lower.inner_join_input_schema(profile, false),
    ) {
    return true
  }
  guard kind == @join.Inner else { return false }
  for port in 0..<2 {
    let schema = @lower.inner_join_input_schema(profile, port == 0)
    guard @schema.all_fields_required(schema) else { return false }
    for index in 0..<@lower.inner_join_key_count(profile) {
      guard @lower.inner_join_key_at(profile, index) is Some((left, right)) &&
        @schema.lookup(schema, if port == 0 { left } else { right })
        is Some(contract) else {
        return false
      }
      match contract.shape {
        @contract.Number | @contract.Boolean | @contract.Signed64 => ()
        @contract.Text(_) if !contract.nullable => ()
        _ => return false
      }
    }
  }
  true
}

///|
// The bounded DISTINCT reader charges/rechecks the same original scalar cells,
// including explicit NULL and borrowed Text. Sorting retains row indices and
// workspace-funded comparison cursors; it builds no input forest or canonical
// measurement body. Optional presence and recursive shapes keep the full recipe.
fn bounded_distinct_borrows_input(kernel : @lower.PreparedKernel) -> Bool {
  @lower.kernel_body(kernel) is @lower.DistinctRows &&
  bounded_number_group_scalar_schema(@lower.kernel_input_schema(kernel)) &&
  bounded_number_group_scalar_schema(@lower.kernel_output_schema(kernel))
}

///|
// The original Whole one-step SELECT uses the same bounded Relation
// constructor as its selected-step view. A prefix or other kernel retains
// its independently selected quote.
fn whole_single_select_sequence(generated : GeneratedSequence) -> Bool {
  generated.selected_steps is None &&
  generated.selected_prefix_end is None &&
  @lower.sequence_count(generated.sequence) == 1 &&
  generated_sequence_step_at(generated, 0) is Some(@lower.RowStep(kernel)) &&
  @lower.kernel_body(kernel) is @lower.Select(_)
}

///|
/// Constructor-specific recipe for bounded Values, Append, primitive Set/Join,
/// INNER JOIN with immediate keys, required-field CROSS JOIN, scalar grouped
/// COUNT, UNNEST and binding-row
/// providers; not a claim about
/// arbitrary executors of the same kernel.
/// The bounded single-operation constructors use an operation workspace, not
/// the legacy sequence wiring/table store. Their completed port retains exact
/// schema names and input identities. Keep a second metadata occurrence in
/// scratch; all operation, DATA, measurement and fragment allowances stay intact.
pub fn generated_bounded_sequence_capacity(
  generated : GeneratedSequence,
  limits : SequenceExecutionLimits,
  measurement : FixedInputGuardMeasureLimits,
) -> ExecutionCapacity? {
  guard generated_sequence_step_index_at(generated, 0) is Some(step) &&
    generated_sequence_step_index_at(generated, 1) is None &&
    generated_sequence_step_at(generated, 0) is Some(operation) else {
    return generated_sequence_capacity(generated, limits, measurement)
  }
  let borrowed_distinct = match operation {
    @lower.RowStep(kernel) => bounded_distinct_borrows_input(kernel)
    _ => false
  }
  // The same one-step Relation provider invokes the bounded row constructor
  // for an original whole DISTINCT as for its selected-step view. No legacy
  // table is constructed. Keep its complete original retained holding below.
  let whole_distinct = borrowed_distinct &&
    @lower.sequence_count(generated.sequence) == 1 &&
    generated.selected_steps is None &&
    generated.selected_prefix_end is None
  let whole_set = operation is @lower.SetStep(_) &&
    @lower.sequence_count(generated.sequence) == 1 &&
    generated.selected_steps is None &&
    generated.selected_prefix_end is None
  if !(generated.selected_steps is Some([_]) ||
    operation is @lower.ValuesStep(_) ||
    whole_distinct ||
    whole_set ||
    whole_single_select_sequence(generated)) {
    return generated_sequence_capacity(generated, limits, measurement)
  }
  match operation {
    @lower.ValuesStep(_)
    | @lower.AppendStep(_)
    | @lower.SetStep(_)
    | @lower.JoinStep(_)
    | @lower.CrossJoinStep(_)
    | @lower.WindowStep(_)
    | @lower.RowStep(_) => ()
    _ => return generated_sequence_capacity(generated, limits, measurement)
  }
  let prepared = @lower.bound_preparation(
    @lower.sequence_owner(generated.sequence),
  )
  guard @lower.node_at(prepared, step) is Some(node) &&
    completion_preparation_schema(
      generated_completion_preparation(generated),
      @pipeline.Step(step),
    )
    is Some(schema) else {
    return generated_sequence_capacity(generated, limits, measurement)
  }
  // Both Values readers borrow the checked cells. The stepped reader pays
  // for recheck and measurement cursors through RowWorkspace. Neither reader
  // constructs an input forest or serialization body.
  let borrowed_values = operation is @lower.ValuesStep(_)
  let mut primitive_values = borrowed_values
  if primitive_values {
    for index in 0..<@schema.field_count(schema) {
      guard @schema.field_at(schema, index) is Some(field) else { return None }
      primitive_values = primitive_values &&
        (match @schema.field_contract(field).shape {
          @contract.Number | @contract.Boolean => true
          _ => false
        })
    }
  }
  let (literal_nodes, literal_text) = if borrowed_values {
    bounded_values_literal_output_inventory(node, schema).unwrap_or((-1L, -1L))
  } else {
    (-1L, -1L)
  }
  let borrowed_group = match operation {
    @lower.RowStep(kernel) => bounded_count_group_borrows_input(kernel)
    _ => false
  }
  if operation is @lower.RowStep(kernel) &&
    @lower.kernel_count_group(kernel) is Some(_) &&
    !borrowed_group {
    return generated_sequence_capacity(generated, limits, measurement)
  }
  let borrowed_unnest = match operation {
    @lower.RowStep(kernel) =>
      @lower.kernel_unnest(kernel) is Some(_) &&
      @schema.all_fields_required(@lower.kernel_input_schema(kernel)) &&
      @schema.all_fields_required(schema)
    _ => false
  }
  if operation is @lower.RowStep(kernel) &&
    @lower.kernel_unnest(kernel) is Some(_) &&
    !borrowed_unnest {
    return generated_sequence_capacity(generated, limits, measurement)
  }
  // The bounded UNPIVOT input and output checks retain original admitted
  // cells. Its RowWorkspace funds maps, rows and resumable cursor frames;
  // no input forest or canonical measurement body is constructed here.
  let borrowed_unpivot = match operation {
    @lower.RowStep(kernel) =>
      @lower.kernel_unpivot_outputs(kernel) is Some(_) &&
      @schema.all_fields_required(@lower.kernel_input_schema(kernel)) &&
      @schema.all_fields_required(schema)
    _ => false
  }
  // Bounded numeric PIVOT scans original required scalar cells, including
  // the immutable text axis. It keeps aggregate/order scratch and the full
  // retained output; it constructs no copied input or measurement forest.
  let borrowed_pivot = match operation {
    @lower.RowStep(kernel) if @lower.kernel_pivot(kernel) is Some(pivot) => {
      let input = @lower.kernel_input_schema(kernel)
      let mut borrowed = @schema.all_fields_required(input) &&
        @schema.all_fields_required(schema)
      for field in 0..<@schema.field_count(input) {
        match @schema.field_at(input, field).unwrap().contract.shape {
          @contract.Number | @contract.Boolean | @contract.Text(_) => ()
          _ => borrowed = false
        }
      }
      for field in 0..<@schema.field_count(schema) {
        match @schema.field_at(schema, field).unwrap().contract.shape {
          @contract.Number | @contract.Boolean => ()
          // Match the checked index identity: canonical schema order is
          // independent of PIVOT index order. Text aggregates stay excluded.
          @contract.Text(_) => {
            let name = @schema.field_at(schema, field).unwrap().name
            let mut index_key = false
            for index in 0..<@lower.pivot_index_count(pivot) {
              if @lower.pivot_index_at(pivot, index) == Some(name) {
                index_key = true
              }
            }
            if !index_key {
              borrowed = false
            }
          }
          _ => borrowed = false
        }
      }
      borrowed
    }
    _ => false
  }
  let borrowed_row = match operation {
    @lower.RowStep(kernel) => {
      let bounded = @lower.kernel_bindings(kernel) is Some(_) ||
        (match @lower.kernel_body(kernel) {
          @lower.Filter(_)
          | @lower.Select(_)
          | @lower.DistinctRows
          | @lower.StableSort(_)
          | @lower.Limit(_, _, _)
          | @lower.AssertAll(_)
          | @lower.AssertUnique(_)
          | @lower.Watermark(_, _, _, _) => true
          _ => false
        })
      (
        bounded ||
        borrowed_group ||
        borrowed_unnest ||
        borrowed_unpivot ||
        borrowed_pivot
      ) &&
      @lower.node_input_count(node) == 1 &&
      // Only the input forest is borrowed. A binding may construct recursive
      // output through its existing logical-root growth owner; its complete
      // output and fragment-live envelopes remain prepaid below.
      @lower.node_input_target(node, 0)
      .bind(target => @lower.preparation_schema_at(prepared, target))
      .map(input => {
        bounded_immediate_binding_schema(input) ||
        borrowed_distinct ||
        // Binding snapshots and these forwarding constructors borrow the
        // original immutable cells. Recursive recheck returns the same value,
        // not an input tree copy. Preserve the complete independent output
        // and recheck/traversal inventories.
        (
          (
            @lower.kernel_bindings(kernel) is Some(_) ||
            @lower.kernel_body(kernel) is @lower.StableSort(_) ||
            @lower.kernel_body(kernel) is @lower.Select(_) ||
            // FILTER forwards the same admitted cells after its unchanged
            // predicate, stepped input/output rechecks and occurrence charge.
            // Its complete independent Fragment workspace remains below.
            @lower.kernel_body(kernel) is @lower.Filter(_) ||
            // LIMIT measures every original cell and forwards checked cells;
            // its range/order metadata constructs no copied input forest.
            @lower.kernel_body(kernel) is @lower.Limit(_, _, _) ||
            // A direct Boolean assertion reads immediate scalar operands.
            // It forwards all other required scalar cells from the same row;
            // the original Fragment frames and complete output stay funded.
            (match @lower.kernel_body(kernel) {
              @lower.AssertAll(predicate) =>
                bounded_string_group_scalar_filter(predicate) &&
                bounded_number_group_scalar_schema(input)
              _ => false
            }) ||
            // ASSERT UNIQUE compares original cells through its bounded
            // key/index workspace and forwards the same admitted values.
            // It builds no second input forest or measurement wire.
            @lower.kernel_body(kernel) is @lower.AssertUnique(_) ||
            // WATERMARK scans and forwards the same original cells. Numeric
            // time/late fields and the static decision Text use its existing
            // workspace and complete retained-output allowance.
            @lower.kernel_body(kernel) is @lower.Watermark(_, _, _, _) ||
            // UNNEST scans original arrays and rechecks the same immutable
            // carried/element values. Its maps, row arrays, complete input
            // charge and recheck/measurement cursors remain funded below.
            borrowed_unnest ||
            // UNPIVOT borrows kept and selected original cells, including
            // recursive values, and immutable prepared column labels.
            borrowed_unpivot ||
            borrowed_pivot
          ) &&
          @schema.all_fields_required(input) &&
          @schema.all_fields_required(schema)
        )
      })
      .unwrap_or(false)
    }
    _ => false
  }
  // The bounded CROSS JOIN scans both original ProducerReads with its
  // operation workspace. It constructs names/column maps and output row
  // arrays, but rechecks the same immutable cells without copying input DATA.
  let cross = operation is @lower.CrossJoinStep(_)
  let mut borrowed_cross = cross &&
    @lower.node_input_count(node) == 2 &&
    @schema.all_fields_required(schema)
  if borrowed_cross {
    for index in 0..<2 {
      if @lower.node_input_target(node, index)
        .bind(target => @lower.preparation_schema_at(prepared, target))
        .map(@schema.all_fields_required)
        .unwrap_or(false) ==
        false {
        borrowed_cross = false
      }
    }
  }
  if cross && !borrowed_cross {
    return generated_sequence_capacity(generated, limits, measurement)
  }
  let borrowed_join = match operation {
    @lower.JoinStep(kernel) => bounded_join_borrows_input(kernel)
    _ => false
  }
  // Bounded window reductions read the original required cells. Their maps,
  // aggregate state and pending row containers use the existing workspace;
  // dynamic arguments/filters use the SAME supported Fragment context and its
  // complete independent live-value/frame inventory below. Neither path copies
  // an input forest or encodes a measurement body. Keep all retained output
  // DATA and the original expression/work limits.
  let borrowed_window_group = match operation {
    @lower.RowStep(kernel) =>
      @lower.kernel_group(kernel)
      .map(group => {
        @lower.group_is_window(group) &&
        bounded_group_step_supported(generated, kernel) &&
        @schema.all_fields_required(@lower.kernel_input_schema(kernel)) &&
        @schema.all_fields_required(schema)
      })
      .unwrap_or(false)
    _ => false
  }
  let borrowed_analytic = match operation {
    @lower.RowStep(kernel) =>
      bounded_analytic_borrows_input(kernel) &&
      bounded_group_step_supported(generated, kernel)
    _ => false
  }
  let borrowed_number_group = match operation {
    @lower.RowStep(kernel) =>
      bounded_number_group_borrows_input(kernel) &&
      (
      // Direct COUNT uses the separate bounded global-count constructor.
      // Its original stepped measure borrows cells with RowWorkspace; the
      // generic Groups capability predicate does not describe that kernel.
        @lower.kernel_count_group(kernel) is Some(_) ||
        bounded_group_step_supported(generated, kernel)
      )
    _ => false
  }
  let borrowed_scalar_group = match operation {
    @lower.RowStep(kernel) =>
      bounded_scalar_group_borrows_input(kernel) &&
      bounded_group_step_supported(generated, kernel)
    _ => false
  }
  let borrowed_string_group = match operation {
    @lower.RowStep(kernel) =>
      bounded_string_group_borrows_input(kernel) &&
      bounded_group_step_supported(generated, kernel)
    _ => false
  }
  if operation is @lower.RowStep(kernel) &&
    (
      @lower.kernel_group(kernel) is Some(_) ||
      @lower.kernel_pivot(kernel) is Some(_) ||
      @lower.kernel_analytic(kernel) is Some(_)
    ) &&
    !borrowed_window_group &&
    !borrowed_analytic &&
    !borrowed_number_group &&
    !borrowed_scalar_group &&
    !borrowed_string_group &&
    !borrowed_pivot {
    return generated_sequence_capacity(generated, limits, measurement)
  }
  // The original unkeyed direct Number MIN/MAX yields one nullable cell.
  // Its contributors borrow already admitted cells. The existing workspace
  // funds contributor references, comparison state and pending row storage.
  let singleton_number_extremum = borrowed_scalar_group &&
    @schema.field_count(schema) == 1 &&
    operation is @lower.RowStep(kernel) &&
    @lower.kernel_group(kernel) is Some(group) &&
    @lower.group_key_count(group) == 0 &&
    @lower.group_aggregate_count(group) == 1 &&
    @lower.group_aggregate_at(group, 0) is Some(aggregate) &&
    @lower.group_aggregate_function(aggregate)
    is (@relation.Min | @relation.Max) &&
    @lower.group_aggregate_distinct(aggregate) != Some(true) &&
    @lower.group_aggregate_filter(aggregate) is None &&
    @lower.group_aggregate_result(aggregate).shape is @contract.Number &&
    @lower.group_aggregate_argument(aggregate) is @lower.AggregateField(field) &&
    @schema.lookup(@lower.kernel_input_schema(kernel), field) is Some(contract) &&
    contract.shape is @contract.Number
  // The bounded window constructor charges original input cells with its
  // workspace-funded stepped cursor. Carried output cells are the same
  // immutable values; only the two numeric boundaries and row containers are
  // constructed. Keep their complete retained output and operation workspace,
  // but do not quote an input forest or a canonical measurement body which
  // this constructor never builds. Presence-bearing inputs keep the generic
  // recipe because this direct cell reader requires every checked field.
  let borrowed_window = operation is @lower.WindowStep(_) &&
    @lower.node_input_count(node) == 1 &&
    @schema.all_fields_required(schema) &&
    @lower.node_input_target(node, 0)
    .bind(target => @lower.preparation_schema_at(prepared, target))
    .map(@schema.all_fields_required)
    .unwrap_or(false)
  if operation is @lower.WindowStep(_) && !borrowed_window {
    return generated_sequence_capacity(generated, limits, measurement)
  }
  // Bounded EXCEPT/INTERSECT scans both original reads, sorts row indices and
  // forwards checked cells. Its input scan/rechecks own workspace cursors, not
  // copied input forests or a physical-measurement canonical body.
  let mut borrowed_set = operation is @lower.SetStep(_) &&
    @lower.node_input_count(node) == 2 &&
    bounded_number_group_scalar_schema(schema)
  if borrowed_set {
    for index in 0..<2 {
      if @lower.node_input_target(node, index)
        .bind(target => @lower.preparation_schema_at(prepared, target))
        .map(schema => bounded_number_group_scalar_schema(schema))
        .unwrap_or(false) ==
        false {
        borrowed_set = false
      }
    }
  }
  let binary = operation is @lower.SetStep(_) || operation is @lower.JoinStep(_)
  let mut borrowed_binary = binary &&
    @lower.node_input_count(node) == 2 &&
    bounded_immediate_binding_schema(schema)
  if borrowed_binary {
    for index in 0..<2 {
      if @lower.node_input_target(node, index)
        .bind(target => @lower.preparation_schema_at(prepared, target))
        .map(bounded_immediate_binding_schema)
        .unwrap_or(false) ==
        false {
        borrowed_binary = false
      }
    }
  }
  // Unsupported binary shapes keep the full existing envelope. Immediate
  // Set/Join inputs and the checked INNER JOIN's carried DATA are borrowed;
  // every logical occurrence still uses the bounded charged input scan.
  if binary && !borrowed_binary && !borrowed_join && !borrowed_set {
    return generated_sequence_capacity(generated, limits, measurement)
  }
  let roots = @schema.field_count(schema).to_int64() +
    @lower.node_input_count(node).to_int64()
  let ordinary = generated_sequence_capacity_with_roots(
    generated,
    limits,
    measurement,
    roots,
    roots,
    true,
    borrowed_input_values=borrowed_values ||
      operation is @lower.AppendStep(_) ||
      borrowed_row ||
      borrowed_binary ||
      borrowed_set ||
      borrowed_cross ||
      borrowed_join ||
      borrowed_window ||
      borrowed_window_group ||
      borrowed_analytic ||
      borrowed_number_group ||
      borrowed_scalar_group ||
      borrowed_string_group,
    // Append uses the same workspace-funded binary input scan as CROSS JOIN;
    // its constructor receives no physical measurement forest or wire buffer.
    literal_output_nodes=if singleton_number_extremum {
      1L
    } else {
      literal_nodes
    },
    literal_output_text=if singleton_number_extremum {
      0L
    } else {
      literal_text
    },
    bounded_measurement=borrowed_values ||
      (borrowed_row && !borrowed_group) ||
      operation is @lower.AppendStep(_) ||
      borrowed_set ||
      borrowed_cross ||
      borrowed_join ||
      borrowed_window ||
      borrowed_window_group ||
      borrowed_analytic ||
      borrowed_number_group ||
      borrowed_scalar_group ||
      borrowed_string_group,
  )
  guard ordinary is Some(ordinary) else { return None }
  let ordinary = if borrowed_analytic {
    guard operation is @lower.RowStep(kernel) &&
      bounded_analytic_staged_text_capacity(kernel, limits) is Some(staged) &&
      generated_sequence_capacity(generated, limits, measurement) is Some(full) &&
      full.retained_bytes >= ordinary.retained_bytes &&
      checked_preparation_add_product(ordinary.execution_bytes, staged, 1L)
      is Some(execution) &&
      checked_preparation_add_product(
        execution,
        full.retained_bytes - ordinary.retained_bytes,
        1L,
      )
      is Some(execution) else {
      return generated_sequence_capacity(generated, limits, measurement)
    }
    { retained_bytes: full.retained_bytes, execution_bytes: execution, }
  } else if borrowed_string_group {
    guard operation is @lower.RowStep(kernel) &&
      bounded_string_group_cast_capacity(kernel, limits) is Some(staged) &&
      checked_preparation_add_product(ordinary.execution_bytes, staged, 1L)
      is Some(execution) else {
      return generated_sequence_capacity(generated, limits, measurement)
    }
    { ..ordinary, execution_bytes: execution, }
  } else {
    ordinary
  }
  // The Values provider does not pass FixedInputGuardMeasureLimits to its
  // constructor. Its original admitted Number/Boolean cells are borrowed;
  // bounded_values_step uses the scalar measure/recheck branch, without a
  // copied input tree, stepped-measure cursor or output-recheck tree. Keep
  // the complete accumulated output in retained (and the driver's independent
  // copy), plus all operation/frame/metadata slots and the current row roots.
  // This changes constructor DATA only; all cumulative input/output budgets
  // and failures still execute. Other schemas/providers keep the old quote.
  if generated_sequence_step_at(generated, 0) is Some(@lower.ValuesStep(_)) &&
    limits.max_frames > 0 &&
    limits.rows.operation_entries.to_int64() >=
    @schema.field_count(schema).to_int64() + 2L &&
    !generated.contexts.any(context => {
      capacity_uses_fragment_step(generated, @lower.kernel_step(context.kernel))
    }) {
    if primitive_values && @schema.field_count(schema) > 0 {
      // The SAME cached required primitive literals use no stepped value
      // traversal. BeginRow holds two slots and BuildCell at most F checked
      // references. During CommitRow only a long field name adds one scalar
      // measurement frame: F+3 <= 2F+2 for F>=1. The configured semantic cap
      // still governs every reserve; unused capacity is not constructor DATA.
      // Parameters/optional presence retain the full original workspace quote.
      let full_workspace = limits.rows.operation_entries.to_int64()
      let checked_row_slots = 2L * @schema.field_count(schema).to_int64() + 2L
      let workspace_items = slots => {
        [
          { unit: CursorRootSlots, count: slots, copies: 1, },
          { unit: CursorRootSlots, count: roots, copies: 1, },
          {
            unit: CursorRootSlots,
            count: limits.max_frames.to_int64(),
            copies: 1,
          },
          { unit: CursorRootSlots, count: checked_row_slots, copies: 1, },
        ]
      }
      guard @lower.node_values_row_count(node) is Some(count) &&
        count >= 0 &&
        checked_preparation_add_product(
          count.to_int64(),
          count.to_int64(),
          @schema.field_count(schema).to_int64(),
        )
        is Some(items) &&
        preparation_array_representation(count.to_int64() + 1L, items, true)
        is Some(rows) &&
        preparation_representation_cost(rows) is Some(row_bytes) else {
        return None
      }
      // Commit retains the SAME checked primitive cells in one array per
      // original row and the outer row array; it creates no copied value/text
      // forest. Include their shared growth inventory, original completion
      // roots and the retained execution owner's fixed/cursor envelope. That
      // owner remains reachable until its existing cleanup acknowledges it.
      // Active workspace coexists with this retained output; the canonical
      // constructor preserves execution >= retention for every later caller.
      let inventory = slots => {
        let workspace = workspace_items(slots)
        let retained = workspace.copy()
        retained.push({ unit: QuotedBytes, count: row_bytes, copies: 1, })
        retained.push({ unit: CursorRootSlots, count: roots, copies: 1, })
        (retained, workspace)
      }
      let (retained, workspace) = inventory(full_workspace)
      let observed = if borrowed_values &&
        literal_nodes >= 0L &&
        literal_text >= 0L {
        Some(inventory(Int64::min(full_workspace, checked_row_slots)))
      } else {
        None
      }
      return estimate_execution_input_capacity(
        retained,
        workspace,
        RetainedAlongsideExecution,
        observed~,
      ).map(quote => quote.for_reservation())
    }
  }
  if whole_distinct || whole_set {
    guard generated_sequence_capacity(generated, limits, measurement)
      is Some(original) &&
      original.retained_bytes >= ordinary.retained_bytes &&
      checked_preparation_add_product(
        ordinary.execution_bytes,
        original.retained_bytes - ordinary.retained_bytes,
        1L,
      )
      is Some(execution) else {
      return None
    }
    // Only ended/absent constructor scratch changes. Preserve full provider R
    // alongside the complete bounded workspace; output retention is not deferred.
    return execution_capacity(original.retained_bytes, execution)
  }
  Some(ordinary)
}

///|
fn generated_sequence_capacity_with_roots(
  generated : GeneratedSequence,
  limits : SequenceExecutionLimits,
  measurement : FixedInputGuardMeasureLimits,
  retained_roots : Int64,
  metadata_scratch : Int64,
  bounded_single : Bool,
  borrowed_input_values~ : Bool = false,
  bounded_measurement~ : Bool = false,
  literal_output_nodes~ : Int64 = -1L,
  literal_output_text~ : Int64 = -1L,
) -> ExecutionCapacity? {
  let rows = limits.rows
  if rows.retained_entries < 0 ||
    rows.metadata_entries < 0 ||
    rows.input_values.max_nodes < 0 ||
    rows.input_values.max_text_bytes < 0 ||
    measurement.max_nodes < 0 ||
    measurement.max_bytes < 0 {
    return None
  }
  guard execution_capacity_inventory_bytes([
      { unit: CursorRootSlots, count: retained_roots, copies: 1, },
      {
        unit: ValueNodeSlots,
        count: if literal_output_nodes < 0L {
          rows.output_values.max_nodes.to_int64()
        } else {
          Int64::min(
            rows.output_values.max_nodes.to_int64(),
            literal_output_nodes,
          )
        },
        copies: 1,
      },
      {
        unit: DecodedTextBytes,
        count: if literal_output_text < 0L {
          rows.output_values.max_text_bytes.to_int64()
        } else {
          Int64::min(
            rows.output_values.max_text_bytes.to_int64(),
            literal_output_text,
          )
        },
        copies: 1,
      },
    ])
    is Some(retained) &&
    execution_capacity_inventory_bytes([
      {
        unit: CursorRootSlots,
        count: rows.operation_entries.to_int64(),
        copies: 1,
      },
      { unit: CursorRootSlots, count: metadata_scratch, copies: 1, },
      { unit: CursorRootSlots, count: limits.max_frames.to_int64(), copies: 1, },
      {
        unit: ValueNodeSlots,
        // The selected bounded constructor scans original input cells;
        // its cursor stack is already bounded by operation_entries. It does
        // not copy the input value forest. Logical input admission still
        // scans and charges every occurrence before any output is committed.
        count: if borrowed_input_values {
          0L
        } else {
          rows.input_values.max_nodes.to_int64()
        },
        copies: 1,
      },
      {
        unit: ValueNodeSlots,
        count: if literal_output_nodes < 0L {
          rows.output_values.max_nodes.to_int64()
        } else {
          Int64::min(
            rows.output_values.max_nodes.to_int64(),
            literal_output_nodes,
          )
        },
        copies: 1,
      },
      {
        unit: ValueNodeSlots,
        // Bounded row/UNNEST constructors use SteppedValueMeasure over the
        // same immutable cells. Every continuation reserves a RowWorkspace
        // slot before allocation; operation_entries funds those slots above.
        // No physical-measurement value forest is constructed on this path.
        count: if bounded_measurement {
          0L
        } else {
          measurement.max_nodes.to_int64()
        },
        copies: 1,
      },
      {
        unit: CursorRootSlots,
        count: measurement.max_depth.to_int64(),
        copies: 1,
      },
      {
        unit: DecodedTextBytes,
        count: if borrowed_input_values {
          0L
        } else {
          rows.input_values.max_text_bytes.to_int64()
        },
        copies: 1,
      },
      {
        unit: DecodedTextBytes,
        count: if literal_output_text < 0L {
          rows.output_values.max_text_bytes.to_int64()
        } else {
          Int64::min(
            rows.output_values.max_text_bytes.to_int64(),
            literal_output_text,
          )
        },
        copies: 1,
      },
      {
        unit: CanonicalWireBytes,
        // The same stepped traversal charges the logical text/work budgets
        // without encoding a second canonical body. Output, recheck, fragment
        // and depth inventories remain independent of this unused buffer.
        count: if bounded_measurement {
          0L
        } else {
          measurement.max_bytes.to_int64()
        },
        copies: 1,
      },
    ])
    is Some(scratch) else {
    return None
  }
  // Fragments execute serially; their selected live-value and physical traversal
  // ceilings bound the transient frame/root allowance. Never lower those ceilings
  // to manufacture a fitting candidate, or use elapsed time as logical work.
  let mut fragment_peak = 0L
  for context in generated.contexts {
    if !capacity_uses_fragment_step(
        generated,
        @lower.kernel_step(context.kernel),
      ) {
      continue
    }
    let live = context.limits.max_live_value_bytes
    let physical = context.physical
    if live < 0L ||
      physical.max_body_nodes < 0 ||
      physical.max_body_bytes < 0 ||
      physical.max_body_depth < 0 {
      return None
    }
    // Only the selected bounded constructor can use the borrowed-leaf proof.
    // Unknown expressions and all generic sequence paths retain the original
    // live-value envelope; neither case changes its actual logical guards.
    let leaf = if bounded_single {
      bounded_leaf_fragment_capacity(generated, context, limits)
    } else {
      None
    }
    let live_capacity = match leaf {
      Some(bytes) => Some(bytes)
      None =>
        execution_capacity_inventory_bytes([
          { unit: ValueNodeSlots, count: live, copies: 1, },
          { unit: CanonicalWireBytes, count: live, copies: 1, },
        ])
    }
    guard live_capacity is Some(live_capacity) else { return None }
    // This exact bounded leaf reads required immediate Number/Boolean
    // cells and returns the same admitted scalars. Its measuring writer and
    // charged row cursor construct neither a canonical body nor a decoded
    // value forest. Preserve all root/row/workspace/depth occurrences and
    // the unchanged runtime host limits. Text, recursive or constructing
    // expressions retain their complete original physical envelope.
    let immediate_leaf = leaf is Some(_) &&
      bounded_immediate_binding_schema(
        @lower.kernel_input_schema(context.kernel),
      ) &&
      bounded_immediate_binding_schema(
        @lower.kernel_output_schema(context.kernel),
      )
    guard execution_capacity_inventory_bytes([
        {
          unit: ValueNodeSlots,
          count: if immediate_leaf {
            0L
          } else {
            physical.max_body_nodes.to_int64()
          },
          copies: 1,
        },
        {
          unit: CursorRootSlots,
          count: physical.max_body_depth.to_int64(),
          copies: 1,
        },
        {
          unit: CanonicalWireBytes,
          count: if immediate_leaf {
            0L
          } else {
            physical.max_body_bytes.to_int64()
          },
          copies: 1,
        },
        { unit: QuotedBytes, count: live_capacity, copies: 1, },
      ])
      is Some(required) else {
      return None
    }
    if required > fragment_peak {
      fragment_peak = required
    }
  }
  guard execution_capacity_inventory_bytes([
      { unit: QuotedBytes, count: scratch, copies: 1, },
      { unit: QuotedBytes, count: fragment_peak, copies: 1, },
    ])
    is Some(execution) else {
    return None
  }
  // Preserve the original separate dimensions of this sequence quote. The
  // enclosing domain declares which retained components coexist at execution.
  Some({ retained_bytes: retained, execution_bytes: execution, })
}

///|
/// The compact Values constructor can quote immutable flat literals from
/// their checked row inventory. A general or parameterized Values
/// constructor funds its actual output on the same Task before row commit.
pub fn bounded_values_literal_output_inventory(
  node : @lower.PreparedNode,
  schema : @schema.Schema,
) -> (Int64, Int64)? {
  guard @schema.all_fields_required(schema) &&
    @lower.node_values_row_count(node) is Some(rows) &&
    rows >= 0 &&
    @lower.node_values_literal_text_bytes(node) is Some(text) &&
    text >= 0 else {
    return None
  }
  let width = @schema.field_count(schema)
  for field in 0..<width {
    guard @schema.field_at(schema, field) is Some(original) &&
      json_leaf_representation_contract(@schema.field_contract(original)) else {
      return None
    }
  }
  checked_preparation_add_product(0L, rows.to_int64(), width.to_int64() + 1L).map(nodes => {
      (nodes, text.to_int64())
    },
  )
}

///|
/// Existing flat JSON scalar representation, not value admission, operation
/// support, authority or a complete resource proof. Shared by the wire bound
/// and the bounded Values constructor which borrows these immutable cells.
pub fn json_leaf_representation_contract(contract : @contract.Contract) -> Bool {
  match contract.shape {
    @contract.Number | @contract.Boolean | @contract.Text(_) => true
    _ => false
  }
}
