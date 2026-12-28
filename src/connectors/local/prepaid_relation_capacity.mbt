///|
/// Reprice the selected prepaid constructor with the original receiving
/// geometry. Its execution, measurement and authority checks retain the
/// installed limits; the geometry prices only the reserved representation.
pub fn[T] local_module_prepaid_capacity(
  installed : LocalComputeModule,
  slot : Int32,
  sequence : @execution.GeneratedSequence,
  request : @connector.ManagedFixedComputeRequest[T],
  original_input_text~ : () -> Int32? = () => None,
) -> @execution.ExecutionCapacity? {
  guard local_module_capacity_for_sequence(installed, slot, sequence)
    is Some(full) else {
    return None
  }
  let owner = @execution.generated_sequence_owner(sequence)
  guard physical_equal(
    @connector.managed_fixed_compute_request_owner(request),
    owner,
  ) else {
    return Some(full)
  }
  let is_default = installed.selected_default.get(slot)
    is Some(OriginalDefault(_))
  let provider = if is_default {
    None
  } else {
    local_module_managed_provider(installed, slot, sequence)
  }
  if !is_default &&
    provider.bind(value => value.bounded_relation_capacity) is None {
    return Some(full)
  }

  let bindings = @connector.managed_fixed_compute_request_bindings(request)
  let limits = installed.execution
  let rows = limits.rows
  let output = rows.output_values
  guard local_prepaid_relation_demand(sequence, output, original_input_text, (
      step,
      port,
      target,
    ) => {
      if bindings.get(port) is Some(binding) &&
        @execution.managed_input_binding_matches_operation_input(
          binding, owner, step, port,
        ) {
        @execution.managed_input_binding_captured_rows(
          binding, owner, step, port,
        )
      } else {
        guard target is @pipeline.Input(index) &&
          bindings.get(index) is Some(binding) else {
          return None
        }
        @execution.managed_input_binding_captured_rows(
          binding, owner, step, port,
        )
      }
    })
    is Some(demand) else {
    return Some(full)
  }

  let input = rows.input_values
  let measurement = installed.measurement
  let live_nodes = local_prepaid_borrowed_input_nodes(
    sequence,
    request,
    demand.nodes,
  )
  let priced = {
    ..limits,
    rows: {
      ..rows,
      input_values: {
        ..input,
        max_nodes: live_nodes
        .map(nodes => Int64::min(input.max_nodes.to_int64(), nodes).to_int())
        .unwrap_or(input.max_nodes),
      },
      output_values: {
        ..output,
        max_nodes: Int64::min(output.max_nodes.to_int64(), demand.nodes).to_int(),
        max_text_bytes: demand.text_bytes,
      },
    },
  }
  let priced_measurement = {
    ..measurement,
    max_nodes: live_nodes
    .map(nodes => Int64::min(measurement.max_nodes.to_int64(), nodes).to_int())
    .unwrap_or(measurement.max_nodes),
  }
  let quoted = match provider {
    Some(provider) =>
      managed_provider_relation_quote(
        provider,
        sequence,
        priced,
        priced_measurement,
        observed_output=true,
      )
    None =>
      bounded_relation_chain_capacity(
        sequence,
        priced,
        priced_measurement,
        installed.managed_providers,
        original_policy=Some((limits, measurement)),
      )
  }
  guard quoted is Some(bound) &&
    bound.retained_bytes <= full.retained_bytes &&
    bound.execution_bytes <= full.execution_bytes else {
    return Some(full)
  }
  Some(bound)
}

///|
priv struct LocalPrepaidRelationDemand {
  nodes : Int64
  text_bytes : Int32
}

///|
/// The original sequence supplies each operator proof. An external input can
/// contribute only its receiving edge; an internal input uses the bound
/// computed for that same selected step. A checked literal guard can still
/// prove output geometry independently of a missing upstream row count.
fn local_prepaid_relation_demand(
  sequence : @execution.GeneratedSequence,
  limits : @execution.ValueLimits,
  original_input_text : () -> Int32?,
  received_rows : (Int32, Int32, @pipeline.Target) -> Int32?,
) -> LocalPrepaidRelationDemand? {
  let prepared = @lower.bound_preparation(
    @execution.generated_sequence_owner(sequence),
  )
  let count = @execution.generated_sequence_step_count(sequence)
  guard count > 0 else { return None }
  let prior_rows : Map[Int32, Int32] = Map([])
  let proof_work = Ref(limits.max_work)
  let mut nodes = 1L
  let mut text = 0L
  let mut cell_text : Int32? = None
  let mut previous = -1
  for index in 0..<count {
    guard @execution.generated_sequence_step_index_at(sequence, index)
      is Some(step) &&
      @lower.node_at(prepared, step) is Some(node) &&
      @lower.preparation_schema_at(prepared, @pipeline.Step(step))
      is Some(schema) &&
      local_prepaid_scalar_width(schema) is Some(width) else {
      return None
    }
    let ports = @lower.node_input_count(node)
    let inputs = []
    for port in 0..<ports {
      guard @lower.node_input_target(node, port) is Some(target) else {
        return None
      }
      let rows = match target {
        @pipeline.Step(source) =>
          match prior_rows.get(source) {
            Some(rows) => Some(rows)
            None => received_rows(step, port, target)
          }
        @pipeline.Input(_) => received_rows(step, port, target)
      }
      if rows is Some(value) {
        inputs.push(value)
      }
    }
    let declared = @lower.node_input_independent_row_count_bound(node)
    let bound = if inputs.length() == ports {
      match @lower.node_row_count_bound(node, inputs) {
        Some(rows) => Some(rows)
        None => declared
      }
    } else {
      declared
    }
    guard bound is Some(rows) else { return None }
    prior_rows.set(step, rows)
    nodes = Int64::max(nodes, 1L + rows.to_int64() * (width.to_int64() + 1L))

    // Preserve the existing stricter quote for Text borrowed or constructed
    // after a literal, checked INNER JOIN. Unsupported expressions retain the
    // standing text budget independently of the scalar node proof.
    if index == 0 {
      if count > 1 &&
        @execution.generated_sequence_step_at(sequence, index)
        is Some(@lower.JoinStep(join)) &&
        @lower.inner_join_kind(@lower.join_kernel_profile(join)) is Inner &&
        @execution.bounded_join_borrows_input(join) &&
        declared is Some(_) &&
        @lower.node_input_target(node, 0) == Some(@pipeline.Input(0)) &&
        @lower.node_input_target(node, 1) == Some(@pipeline.Input(1)) {
        cell_text = original_input_text().filter(bytes => {
          bytes >= 0 && bytes <= limits.max_text_bytes
        })
      }
    } else if cell_text is Some(bytes) {
      cell_text = if @execution.generated_sequence_step_at(sequence, index)
        is Some(@lower.RowStep(kernel)) &&
        selected_binding_rows_supported(kernel) &&
        ports == 1 &&
        @lower.node_input_target(node, 0) == Some(@pipeline.Step(previous)) {
        local_guarded_row_text(kernel, bytes, limits, proof_work)
      } else {
        None
      }
    }
    if cell_text is Some(bytes) {
      let mut columns = 0L
      for column in 0..<width {
        if @schema.field_at(schema, column).unwrap().contract.shape
          is @contract.Text(_) {
          columns += 1L
        }
      }
      let occurrences = columns * rows.to_int64()
      let cap = limits.max_text_bytes.to_int64()
      text = Int64::max(
        text,
        if bytes == 0 || occurrences <= cap / bytes.to_int64() {
          occurrences * bytes.to_int64()
        } else {
          cap
        },
      )
    }
    previous = step
  }
  Some({
    nodes,
    text_bytes: if cell_text is Some(_) {
      text.to_int()
    } else {
      limits.max_text_bytes
    },
  })
}

///|
fn local_prepaid_scalar_width(schema : @schema.Schema) -> Int32? {
  guard @schema.all_fields_required(schema) else { return None }
  let width = @schema.field_count(schema)
  for column in 0..<width {
    match @schema.field_at(schema, column).unwrap().contract.shape {
      @contract.Number
      | @contract.Boolean
      | @contract.Text(_)
      | @contract.Signed64
      | @contract.Date
      | @contract.Timestamp => ()
      _ => return None
    }
  }
  Some(width)
}

///|
/// The existing LEFT JOIN and stable sort recipe can also price its borrowed
/// input and measurement from original managed captures. The common output
/// proof already accounts for the intermediate rows retained across the sort.
fn[T] local_prepaid_borrowed_input_nodes(
  sequence : @execution.GeneratedSequence,
  request : @connector.ManagedFixedComputeRequest[T],
  output_nodes : Int64,
) -> Int64? {
  let owner = @execution.generated_sequence_owner(sequence)
  let prepared = @lower.bound_preparation(owner)
  guard @execution.generated_sequence_step_count(sequence) == 2 &&
    @execution.generated_sequence_step_at(sequence, 0)
    is Some(@lower.JoinStep(join)) &&
    @lower.inner_join_kind(@lower.join_kernel_profile(join)) is Left &&
    @lower.node_at(prepared, @lower.join_kernel_step(join)) is Some(node) &&
    @lower.node_input_target(node, 0) == Some(@pipeline.Input(0)) &&
    @lower.node_input_target(node, 1) == Some(@pipeline.Input(1)) &&
    @execution.generated_sequence_step_at(sequence, 1)
    is Some(@lower.RowStep(sort)) &&
    @lower.kernel_body(sort) is @lower.StableSort(_) &&
    @lower.node_at(prepared, @lower.kernel_step(sort)) is Some(next) &&
    @lower.node_input_target(next, 0) ==
    Some(@pipeline.Step(@lower.join_kernel_step(join))) &&
    @connector.managed_fixed_compute_request_inputs(request) is [left, right] else {
    return None
  }
  let mut captured = 0L
  for index, read in [left, right] {
    guard @execution.managed_producer_read_input_index(read) == index &&
      physical_equal(@execution.managed_producer_read_receiver(read), owner) &&
      @execution.managed_producer_read_available(read) &&
      local_prepaid_scalar_width(@execution.managed_producer_read_schema(read))
      is Some(width) else {
      return None
    }
    let rows = @execution.managed_producer_read_row_count(read).to_int64()
    captured += Int64::max(
      @execution.managed_producer_read_capture_usage(read).nodes.to_int64(),
      1L + rows * (width.to_int64() + 1L),
    )
  }
  Some(Int64::max(captured, output_nodes))
}

///|
fn local_guarded_row_text(
  kernel : @lower.PreparedKernel,
  input_bytes : Int32,
  limits : @execution.ValueLimits,
  work : Ref[Int32],
) -> Int32? {
  if @lower.kernel_is_projection(kernel) {
    return Some(input_bytes)
  }
  guard @lower.kernel_bindings(kernel) is Some(bindings) &&
    !@lower.bindings_ordered(bindings) else {
    return None
  }
  let mut largest = input_bytes
  for index in 0..<@lower.bindings_count(bindings) {
    guard @lower.binding_at(bindings, index) is Some((_, value)) else {
      return None
    }
    if @lower.expression_contract(value).shape is @contract.Text(_) {
      let (quote, remaining) = @lower.expression_text_output_bytes(
        value,
        input_bytes,
        limits.max_text_bytes,
        limits.max_depth,
        work.val,
      )
      work.val = remaining
      guard quote is Some(bytes) else { return None }
      largest = Int32::max(largest, bytes)
    }
  }
  Some(largest)
}
