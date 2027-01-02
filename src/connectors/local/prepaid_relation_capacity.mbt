///|
/// Reprice the selected prepaid constructor with the original receiving
/// geometry. Its execution, measurement and authority checks retain the
/// installed limits; the geometry prices only the reserved representation.
pub fn[T] local_module_prepaid_capacity(
  installed : LocalComputeModule,
  slot : Int32,
  sequence : @execution.GeneratedSequence,
  request : @connector.ManagedFixedComputeRequest[T],
  carrier_input : (
    @carrier_runtime.ProducerView,
    @execution.CarrierManagedProducerRead,
  )?,
  original_input_text~ : () -> Int32? = () => None,
) -> (@execution.ExecutionCapacity, Int32?)? {
  guard local_module_capacity_for_sequence(installed, slot, sequence)
    is Some(full) else {
    return None
  }
  let owner = @execution.generated_sequence_owner(sequence)
  guard physical_equal(
    @connector.managed_fixed_compute_request_owner(request),
    owner,
  ) else {
    return Some((full, None))
  }
  let provider = local_module_managed_provider(installed, slot, sequence).filter(
    managed_provider_has_relation_quote,
  )
  guard provider is Some(_) ||
    installed.selected_default.get(slot) is Some(OriginalDefault(_)) else {
    return Some((full, None))
  }

  let bindings = @connector.managed_fixed_compute_request_bindings(request)
  let limits = installed.execution
  let measurement = installed.measurement
  if carrier_input is Some((view, read)) &&
    bindings is [binding] &&
    @execution.managed_input_binding_has_original_carrier_read(binding, read) &&
    @carrier_runtime.producer_view_matches_read(
      view,
      @execution.carrier_managed_producer_read_carrier_reference(read),
    ) {
    if provider is Some(provider) &&
      managed_provider_input_quote(
        provider,
        sequence,
        limits,
        measurement,
        false,
        ReceivedCarrier(view),
      )
      is Some(bound) &&
      bound.retained_bytes == full.retained_bytes &&
      bound.execution_bytes <= full.execution_bytes {
      return Some((bound, None))
    }
  }
  let rows = limits.rows
  let output = rows.output_values
  guard local_prepaid_relation_demand(sequence, output, original_input_text, (
      step,
      port,
      target,
    ) => local_received_rows(bindings, owner, step, port, target))
    is Some(demand) else {
    // A Carrier may have exact Relation inputs without a Relation-shaped
    // output. Only its selected provider can price that borrowed input.
    if provider is Some(provider) &&
      local_initial_received_rows(sequence, bindings) is Some(received) &&
      managed_provider_relation_quote(
        provider,
        sequence,
        limits,
        measurement,
        observed_output=false,
        received_rows=Some(received),
      )
      is Some(bound) &&
      bound.retained_bytes == full.retained_bytes &&
      bound.execution_bytes <= full.execution_bytes {
      return Some((bound, None))
    }
    return Some((full, None))
  }

  let input = rows.input_values
  let live_nodes = demand.input_nodes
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
      output_values: local_prepaid_output_values(output, demand),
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
        received_rows=@execution.generated_sequence_step_index_at(sequence, 0)
          .bind(step => demand.step_rows.get(step))
          .bind(rows => rows.input),
      )
    None =>
      selected_relation_chain_capacity(
        sequence,
        priced,
        priced_measurement,
        local_module_managed_provider(installed, slot, sequence)
        .map(value => value.relation_children)
        .unwrap_or([]),
        pricing=Some({
          original_limits: limits,
          original_measurement: measurement,
          step_rows: demand.step_rows,
        }),
      )
  }
  guard quoted is Some(bound) &&
    bound.retained_bytes <= full.retained_bytes &&
    bound.execution_bytes <= full.execution_bytes else {
    return Some((full, None))
  }
  Some((bound, Some(priced.rows.output_values.max_nodes)))
}

///|
fn local_initial_received_rows(
  sequence : @execution.GeneratedSequence,
  bindings : Array[@execution.ManagedInputBinding],
) -> ManagedInputRowBounds? {
  let owner = @execution.generated_sequence_owner(sequence)
  guard @execution.generated_sequence_step_index_at(sequence, 0) is Some(step) &&
    @lower.node_at(@lower.bound_preparation(owner), step) is Some(node) else {
    return None
  }
  let inputs = []
  for port in 0..<@lower.node_input_count(node) {
    guard @lower.node_input_target(node, port) is Some(target) &&
      local_received_rows(bindings, owner, step, port, target) is Some(rows) else {
      return None
    }
    inputs.push(rows)
  }
  managed_input_row_bounds(inputs)
}

///|
fn local_prepaid_output_values(
  limits : @execution.ValueLimits,
  demand : LocalPrepaidRelationDemand,
) -> @execution.ValueLimits {
  {
    ..limits,
    max_nodes: Int64::min(limits.max_nodes.to_int64(), demand.nodes).to_int(),
    max_text_bytes: demand.text_bytes,
  }
}

///|
priv struct LocalPrepaidRelationStepRows {
  input : ManagedInputRowBounds?
  output : Int32
  output_text_bytes : Int32
}

///|
priv struct LocalPrepaidRelationDemand {
  nodes : Int64
  input_nodes : Int64?
  step_rows : Map[Int32, LocalPrepaidRelationStepRows]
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
  let step_rows : Map[Int32, LocalPrepaidRelationStepRows] = Map([])
  let proof_work = @admitted.ContractValueNodeWork::new(limits.max_work)
  let mut nodes = 1L
  let mut input_nodes : Int64? = Some(0L)
  let mut checked_text = 0
  let mut text = 0L
  let mut cell_text : Int32? = None
  let mut previous = -1
  for index in 0..<count {
    guard @execution.generated_sequence_step_index_at(sequence, index)
      is Some(step) &&
      @lower.node_at(prepared, step) is Some(node) &&
      @lower.preparation_schema_at(prepared, @pipeline.Step(step))
      is Some(schema) &&
      local_prepaid_row_nodes(schema, proof_work, limits.max_depth)
      is Some(row_nodes) else {
      return None
    }
    let requires_text_allowance = local_prepaid_requires_text_allowance(schema)
    let ports = @lower.node_input_count(node)
    let inputs = []
    for port in 0..<ports {
      guard @lower.node_input_target(node, port) is Some(target) else {
        return None
      }
      let rows = match target {
        @pipeline.Step(source) =>
          match step_rows.get(source) {
            Some(rows) => Some(rows.output)
            None => received_rows(step, port, target)
          }
        @pipeline.Input(_) => received_rows(step, port, target)
      }
      if rows is Some(value) {
        inputs.push(value)
      }
      input_nodes = input_nodes.bind(total => {
        guard rows is Some(value) &&
          @lower.preparation_schema_at(prepared, target) is Some(schema) &&
          local_prepaid_row_nodes(schema, proof_work, limits.max_depth)
          is Some(row_nodes) else {
          return None
        }
        @execution.checked_preparation_add_product(
          total,
          local_prepaid_relation_nodes(value, row_nodes),
          1L,
        )
      })
    }
    let declared = @lower.node_input_independent_row_count_bound(node)
    let bound = local_relation_row_bound(node, inputs)
    guard bound is Some(rows) else { return None }
    let output_text_bytes = local_prepaid_scalar_output_text(
      schema,
      rows,
      limits.max_text_bytes,
    )
    let input = if inputs.length() == ports {
      managed_input_row_bounds(inputs)
    } else {
      None
    }
    step_rows.set(step, { input, output: rows, output_text_bytes, })
    checked_text = Int32::max(checked_text, output_text_bytes)
    nodes = Int64::max(nodes, local_prepaid_relation_nodes(rows, row_nodes))

    // Preserve the existing stricter quote for Text borrowed or constructed
    // after a literal, checked INNER JOIN. Unsupported expressions retain the
    // standing text budget independently of the scalar node proof.
    if requires_text_allowance {
      cell_text = None
    } else if index == 0 {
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
      for column in 0..<@schema.field_count(schema) {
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
    // Include every positional input occurrence and a receiving row forest.
    // Intermediate Results may coexist with original material or be measured
    // again by their consumer. An unproved input keeps the standing quote.
    step_rows,
    input_nodes: input_nodes.bind(total => {
      @execution.checked_preparation_add_product(total, nodes, 1L)
    }),
    text_bytes: if cell_text is Some(_) {
      Int32::min(checked_text, text.to_int())
    } else {
      checked_text
    },
  })
}

///|
/// Price the stored scalar payload of one checked output. Field names and
/// value slots have their own inventory. Unknown String bounds and encoded
/// scalar text preserve the original text allowance.
fn local_prepaid_scalar_output_text(
  schema : @schema.Schema,
  rows : Int32,
  limit : Int32,
) -> Int32 {
  if limit <= 0 {
    return limit
  }
  if rows == 0 {
    return 0
  }
  let per_row_limit = limit.to_int64() / rows.to_int64()
  let mut per_row = 0L
  for index in 0..<@schema.field_count(schema) {
    let bytes = match @schema.field_at(schema, index).unwrap().contract.shape {
      @contract.Text({ max_utf8_bytes: Some(bytes), .. }) => bytes
      @contract.Text(_)
      | @contract.Decimal(..)
      | @contract.Date
      | @contract.Timestamp => return limit
      @contract.Number | @contract.Boolean | @contract.Signed64 => 0L
      _ => return limit
    }
    if bytes > per_row_limit - per_row {
      return limit
    }
    per_row += bytes
  }
  (per_row * rows.to_int64()).to_int()
}

///|
fn local_prepaid_row_nodes(
  schema : @schema.Schema,
  work : @admitted.ContractValueNodeWork,
  depth : Int32,
) -> Int64? {
  guard @schema.all_fields_required(schema) else { return None }
  let mut nodes = 1L
  for column in 0..<@schema.field_count(schema) {
    let contract = @schema.field_at(schema, column).unwrap().contract
    let child = match contract.shape {
      @contract.Date | @contract.Timestamp => Some(1L)
      _ => @admitted.contract_value_node_bound(contract, work, depth)
    }
    guard child is Some(child) && child <= 2147483647L - nodes else {
      return None
    }
    nodes += child
  }
  Some(nodes)
}

///|
// The literal-join Text proof covers only the evaluated String fields.
fn local_prepaid_requires_text_allowance(schema : @schema.Schema) -> Bool {
  for column in 0..<@schema.field_count(schema) {
    match @schema.field_at(schema, column).unwrap().contract.shape {
      @contract.Number
      | @contract.Boolean
      | @contract.Signed64
      | @contract.Text(_) => ()
      _ => return true
    }
  }
  false
}

///|
fn local_prepaid_relation_nodes(rows : Int32, row_nodes : Int64) -> Int64 {
  // One enclosing Relation plus each row's complete value tree.
  1L + rows.to_int64() * row_nodes
}

///|
/// Bound the complete value and wire representation of a checked scalar
/// Relation without changing row admission or the provider's execution limits.
pub fn numeric_relation_output_quote_limits(
  schema : @schema.Schema,
  row_count : Int32,
  execution : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
) -> (
  @execution.SequenceExecutionLimits,
  @execution.FixedInputGuardMeasureLimits,
)? {
  let fields = @schema.field_count(schema)
  let rows = execution.rows
  guard row_count >= 0 &&
    fields <= execution.max_work &&
    @schema.all_fields_required(schema) else {
    return None
  }
  for index in 0..<fields {
    let shape = @schema.field_at(schema, index).unwrap().contract.shape
    match shape {
      @contract.Number | @contract.Boolean => ()
      _ => return None
    }
  }
  let count = Int32::min(row_count, rows.max_rows)
  let names = @schema.field_reference_name_bytes(schema).to_int64() *
    count.to_int64()
  guard @execution.flat_relation_wire_byte_bound(fields, count, names)
    is Some(wire) else {
    return None
  }
  let nodes = 3L + (fields.to_int64() + 1L) * count.to_int64()
  let output = rows.output_values
  Some(
    (
      {
        ..execution,
        rows: {
          ..rows,
          output_values: {
            ..output,
            max_nodes: Int64::min(output.max_nodes.to_int64(), nodes).to_int(),
            max_text_bytes: Int64::min(output.max_text_bytes.to_int64(), names).to_int(),
          },
        },
      },
      {
        ..measurement,
        max_nodes: Int64::min(measurement.max_nodes.to_int64(), nodes).to_int(),
        max_bytes: Int32::min(measurement.max_bytes, wire),
      },
    ),
  )
}

///|
fn local_guarded_row_text(
  kernel : @lower.PreparedKernel,
  input_bytes : Int32,
  limits : @execution.ValueLimits,
  work : @admitted.ContractValueNodeWork,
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
      let available = work.remaining()
      let (quote, remaining) = @lower.expression_text_output_bytes(
        value,
        input_bytes,
        limits.max_text_bytes,
        limits.max_depth,
        available,
      )
      guard work.spend(available - remaining) && quote is Some(bytes) else {
        return None
      }
      largest = Int32::max(largest, bytes)
    }
  }
  Some(largest)
}
