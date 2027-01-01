///|
// Check the original leaf policy and count Text columns in the same walk.
fn client_local_json_leaf_text_fields(schema : @schema.Schema) -> Int64? {
  let count = @schema.field_count(schema)
  guard count <= client_local_schema_proof_work() else { return None }
  let mut text_fields = 0L
  for index in 0..<count {
    guard @schema.field_at(schema, index) is Some(field) else { return None }
    let contract = @schema.field_contract(field)
    guard @execution.json_leaf_representation_contract(contract) else {
      return None
    }
    if contract.shape is @contract.Text(_) {
      text_fields += 1L
    }
  }
  Some(text_fields)
}

///|
fn client_local_json_leaf_schema(schema : @schema.Schema) -> Bool {
  client_local_json_leaf_text_fields(schema) is Some(_)
}

///|
/// Host-private allowances for the actual installed Content composition. These
/// bound retained roots/wire buffers, not measured heap or logical work. The
/// original prefix reservation retains them through physical cleanup.
pub(all) struct ClientSerializationWorkspaceLimits {
  generation_bytes : Int32
  generation_nodes : Int32
  generation_depth : Int32
  generation_frames : Int32
  identity_slots : Int32
  reference_bytes : Int32
  reference_nodes : Int32
  reference_depth : Int32
  contract_bytes : Int32
  contract_nodes : Int32
  contract_depth : Int32
  export_limits : @publication_host.PublicationOutputExportLimits
}

///|
pub fn client_serialization_workspace_capacity(
  limits : ClientSerializationWorkspaceLimits,
) -> @execution.ExecutionCapacity? {
  let export_limits = limits.export_limits
  for
    n in [
      limits.generation_bytes,
      limits.generation_nodes,
      limits.generation_depth,
      limits.generation_frames,
      limits.identity_slots,
      limits.reference_bytes,
      limits.reference_nodes,
      limits.reference_depth,
      limits.contract_bytes,
      limits.contract_nodes,
      limits.contract_depth,
      export_limits.max_result_fields,
      export_limits.max_result_mapping_work,
      export_limits.max_result_order_work,
      export_limits.max_result_workspace_entries,
      export_limits.schema.max_fields,
      export_limits.schema.max_bytes,
      export_limits.schema.max_nodes,
      export_limits.schema.max_depth,
    ] {
    if n < 0 {
      return None
    }
  }
  if limits.generation_nodes == 0 ||
    limits.generation_frames == 0 ||
    limits.reference_nodes == 0 ||
    limits.contract_nodes == 0 {
    return None
  }
  // The existing export owner accounts for preparation, reference roots, row
  // cursors and batch buffers. Publication retains both canonical writers.
  guard @local.local_export_retention_capacity({
      max_rows: export_limits.max_rows,
      values: export_limits.values,
      wire: export_limits.payload_wire,
      max_batch_bytes: export_limits.max_batch_bytes,
    })
    is Some(payload) else {
    return None
  }
  guard @local.local_export_retention_capacity({
      max_rows: export_limits.max_rows,
      values: export_limits.values,
      wire: export_limits.logical_wire,
      max_batch_bytes: export_limits.max_batch_bytes,
    })
    is Some(logical) else {
    return None
  }
  // The SAME closed proof issuers enforce these bounds before writing or
  // admitting their bodies. Preserve every lower caller limit. The unrelated
  // generic contract codec can accept larger bodies but does not allocate them
  // in this Content constructor or its encrypted three-proof holding path.
  let (proof_bytes, proof_nodes, proof_depth) = @publication_host.client_serialization_evidence_codec_bounds()
  let contract_bytes = Int32::min(limits.contract_bytes, proof_bytes)
  let contract_nodes = Int32::min(limits.contract_nodes, proof_nodes)
  let contract_depth = Int32::min(limits.contract_depth, proof_depth)
  // Original byte completion, issued Ref and three private proof bodies remain
  // alive together. Two reference bodies overlap candidate issuance; proof
  // canonical bodies and their encrypted Store transport may overlap cleanup.
  @execution.execution_capacity_inventory(
    [
      // Existing installed owner-control allowance, already denominated in
      // bytes. This is not a node tariff or a measured object size.
      { unit: QuotedBytes, count: 8192L, copies: 1, },
      {
        unit: CanonicalWireBytes,
        count: limits.generation_bytes.to_int64(),
        copies: 1,
      },
      {
        unit: CanonicalWireBytes,
        count: limits.reference_bytes.to_int64(),
        copies: 2,
      },
      { unit: CanonicalWireBytes, count: contract_bytes.to_int64(), copies: 6, },
      {
        unit: ValueNodeSlots,
        count: limits.reference_nodes.to_int64(),
        copies: 2,
      },
      { unit: ValueNodeSlots, count: contract_nodes.to_int64(), copies: 6, },
    ],
    [
      // Payload and logical writers coexist with additional roots, not a
      // second input body. Every root occurrence stays a separate instance.
      { unit: QuotedBytes, count: payload, copies: 1, },
      { unit: QuotedBytes, count: logical, copies: 1, },
      {
        unit: CursorRootSlots,
        count: limits.identity_slots.to_int64(),
        copies: 1,
      },
      {
        unit: ValueNodeSlots,
        count: limits.generation_nodes.to_int64(),
        copies: 1,
      },
      {
        unit: CursorRootSlots,
        count: limits.generation_depth.to_int64(),
        copies: 1,
      },
      {
        unit: CursorRootSlots,
        count: limits.generation_frames.to_int64(),
        copies: 1,
      },
      {
        unit: CursorRootSlots,
        count: limits.reference_depth.to_int64(),
        copies: 1,
      },
      { unit: CursorRootSlots, count: contract_depth.to_int64(), copies: 1, },
      {
        unit: CursorRootSlots,
        count: export_limits.schema.max_fields.to_int64(),
        copies: 1,
      },
      {
        unit: ValueNodeSlots,
        count: export_limits.schema.max_nodes.to_int64(),
        copies: 1,
      },
      {
        unit: CursorRootSlots,
        count: export_limits.schema.max_depth.to_int64(),
        copies: 1,
      },
      {
        unit: CursorRootSlots,
        count: export_limits.max_result_fields.to_int64(),
        copies: 1,
      },
      {
        unit: CursorRootSlots,
        count: export_limits.max_result_workspace_entries.to_int64(),
        copies: 1,
      },
      {
        unit: CanonicalWireBytes,
        count: export_limits.schema.max_bytes.to_int64(),
        copies: 1,
      },
    ],
    @execution.RetainedAlongsideExecution,
  )
}

///|
fn client_serialization_output_limits_for_fields(
  component : @publication_host.ClientSerializationPlanGraph,
  generation_rows : Int32,
  limits : ClientSerializationWorkspaceLimits,
  fields : Int32,
  nested_nodes_per_row : Int64,
) -> Result[ClientSerializationWorkspaceLimits, ClientRequestPreparationIssue] {
  if generation_rows < 0 ||
    limits.generation_bytes < 0 ||
    limits.identity_slots < 0 {
    return Err(Policy)
  }
  let output = limits.export_limits
  let rows = Int32::min(
    Int32::min(output.max_rows, component.max_rows),
    generation_rows,
  )
  let bytes = Int32::min(limits.generation_bytes, component.max_bytes)
  if rows < 0 || bytes < 0 {
    return Err(Policy)
  }
  if fields < 0 {
    return Ok({
      ..limits,
      generation_bytes: bytes,
      export_limits: { ..output, max_rows: rows, },
    })
  }
  let n = rows.to_int64()
  let f = fields.to_int64()
  guard @execution.checked_preparation_add_product(
      1L + nested_nodes_per_row,
      f,
      2L,
    )
    is Some(value_fields) &&
    @execution.checked_preparation_add_product(1L, value_fields, n)
    is Some(value_nodes) &&
    @execution.checked_preparation_add_product(
      1L,
      f + 1L + nested_nodes_per_row,
      n,
    )
    is Some(wire_nodes) &&
    @execution.checked_preparation_add_product(wire_nodes, 3L, 1L)
    is Some(logical_nodes) &&
    value_nodes <= 2147483647L &&
    logical_nodes <= 2147483647L else {
    return Err(SerializationOutputLimit)
  }
  let value_nodes = Int32::min(output.values.max_nodes, value_nodes.to_int())
  let wire_nodes = Int32::min(
    output.payload_wire.max_nodes,
    wire_nodes.to_int(),
  )
  let logical_nodes = Int32::min(
    output.logical_wire.max_nodes,
    logical_nodes.to_int(),
  )
  let columns = Int32::min(output.payload_wire.max_columns, fields)
  guard @execution.checked_preparation_add_product(
      0L,
      wire_nodes.to_int64(),
      2L,
    )
    is Some(slots) &&
    @execution.checked_preparation_add_product(
      slots,
      logical_nodes.to_int64(),
      1L,
    )
    is Some(slots) &&
    @execution.checked_preparation_add_product(slots, columns.to_int64(), 8L)
    is Some(slots) &&
    @execution.checked_preparation_add_product(
      slots,
      output.values.max_depth.to_int64(),
      2L,
    )
    is Some(slots) &&
    @execution.checked_preparation_add_product(slots, 4L, 1L) is Some(slots) &&
    slots <= 2147483647L else {
    return Err(SerializationOutputLimit)
  }
  Ok({
    ..limits,
    generation_bytes: bytes,
    // The encoder rechecks a cell's type as well as its data. The same
    // admitted schema codec also bounds contract nodes for empty containers.
    generation_nodes: Int64::min(
      limits.generation_nodes.to_int64(),
      Int64::max(value_fields, output.schema.max_nodes.to_int64()),
    ).to_int(),
    identity_slots: Int32::min(limits.identity_slots, slots.to_int()),
    export_limits: {
      ..output,
      max_rows: rows,
      values: { ..output.values, max_nodes: value_nodes, },
      payload_wire: {
        ..output.payload_wire,
        max_nodes: wire_nodes,
        max_columns: columns,
      },
      logical_wire: {
        ..output.logical_wire,
        max_nodes: logical_nodes,
        max_columns: Int32::min(output.logical_wire.max_columns, fields),
      },
    },
  })
}

///|
/// Price a serialized Relation that can only forward captured ContentRefs.
/// The product caller must use the Run's bounded reference issuer for the
/// right side. A direct Source with its own ContentRef proves no such bound.
fn client_keyed_serialization_output_demand(
  component : @publication_host.ClientSerializationPlanGraph,
  keyed : @publication_host.ClientKeyedAcquisition,
  direct : ClientInstalledCaptureCapacity,
  limits : ClientSerializationWorkspaceLimits,
  captured_reference_nodes : Int32,
) -> (ClientSerializationOutputDemand, Int32)? {
  guard captured_reference_nodes > 0 &&
    direct.original_input &&
    direct.provider is None &&
    direct.acquisition is Some(acquisition) &&
    @publication_host.client_keyed_direct_acquisition_coordinates(keyed)
    is Some((_, source_index, _)) &&
    @lower.preparation_input_schema(
      @lower.bound_preparation(
        @publication_host.client_keyed_acquisition_owner(keyed),
      ),
      source_index,
    )
    is Some(input_schema) &&
    @schema.field_count(input_schema) <= client_local_schema_proof_work() &&
    @publication_host.client_keyed_serialization_row_bounds(
      component,
      keyed,
      @row_source_host.row_acquisition_max_rows(acquisition),
      client_local_schema_proof_work(),
    )
    is Some((prefix_rows, rows)) else {
    return None
  }
  for index in 0..<@schema.field_count(input_schema) {
    guard @schema.field_at(input_schema, index) is Some(field) &&
      !(@schema.field_contract(field).shape is @contract.ContentRef(..)) else {
      return None
    }
  }
  let schema = @pipeline.serialization_input_schema(
    @lower.serialization_checked(component.barrier),
  )
  let fields = @schema.field_count(schema)
  guard fields <= client_local_schema_proof_work() else { return None }
  let mut references = 0L
  for index in 0..<fields {
    guard @schema.field_at(schema, index) is Some(field) else { return None }
    let contract = @schema.field_contract(field)
    if contract.shape is @contract.ContentRef(..) {
      references += 1L
    } else if !@execution.json_leaf_representation_contract(contract) {
      return None
    }
  }
  guard @execution.checked_preparation_add_product(
      0L,
      references,
      captured_reference_nodes.to_int64() - 1L,
    )
    is Some(nested_nodes) &&
    client_serialization_output_limits_for_fields(
      component, rows, limits, fields, nested_nodes,
    )
    is Ok(selected) &&
    client_serialization_workspace_capacity(selected) is Some(workspace) &&
    client_terminal_content_result_workspace(
      limits,
      @publication_host.prepared_client_result_count(component.owner),
    )
    is Some((result_limits, result_capacity)) &&
    @execution.add_execution_capacity(workspace, result_capacity)
    is Some(capacity) else {
    return None
  }
  Some(
    (
      {
        limits: selected,
        capacity,
        generation_rows: rows,
        result_limits: Some(result_limits),
      },
      prefix_rows,
    ),
  )
}

///|
/// Bound the materialized cells of the retained prefix using the checked
/// input and output schemas of its actual steps. Text, work, indexing and
/// Fragment ceilings keep their original allowances.
fn client_keyed_serialization_prefix_nodes(
  sequence : @execution.GeneratedSequence,
  keyed : @publication_host.ClientKeyedAcquisition,
  serialization_step : Int32,
  rows : Int32,
  reference_nodes : Int32,
) -> Int32? {
  let owner = @execution.generated_sequence_owner(sequence)
  let prepared = @lower.bound_preparation(owner)
  guard physical_equal(
      owner,
      @publication_host.client_keyed_acquisition_owner(keyed),
    ) &&
    @publication_host.client_keyed_acquisition_coordinates(keyed)
    is Some((_, _, join)) else {
    return None
  }
  let count = @execution.generated_sequence_step_count(sequence)
  let max_work = client_local_schema_proof_work()
  guard count > 0 && count <= max_work else { return None }
  let mut widest = 1L
  let mut work = max_work
  for candidate in 0..<count {
    guard @execution.generated_sequence_step_index_at(sequence, candidate)
      is Some(step) &&
      @lower.node_at(prepared, step) is Some(node) else {
      return None
    }
    // SERIALIZE's order-by lowers to a row sort in the prefix. The encoded
    // ContentRef is produced later. The sort forwards its input schema.
    let serialization_sort = step == serialization_step &&
      @execution.generated_sequence_step_at(sequence, candidate)
      is Some(@lower.RowStep(kernel)) &&
      @lower.kernel_is_sort(kernel)
    guard serialization_sort ||
      step == join ||
      @lower.node_borrows_rows_without_expansion(node) else {
      return None
    }
    let inputs = @lower.node_input_count(node)
    for port in 0..<(if serialization_sort { inputs } else { inputs + 1 }) {
      let output = @pipeline.Step(step)
      let target = if port == inputs {
        Some(output)
      } else {
        @lower.node_input_target(node, port)
      }
      guard target is Some(target) &&
        @lower.preparation_schema_at(prepared, target) is Some(schema) else {
        return None
      }
      let fields = @schema.field_count(schema)
      guard fields < work else { return None }
      work -= fields + 1
      let mut row_nodes = 1L
      for field in 0..<fields {
        guard @schema.field_at(schema, field) is Some(field) else {
          return None
        }
        let contract = @schema.field_contract(field)
        row_nodes += if contract.shape is @contract.ContentRef(..) {
          reference_nodes.to_int64() + 1L
        } else if @execution.json_leaf_representation_contract(contract) {
          2L
        } else if @admitted.reference_contract_value_node_bound(contract)
          is Some(nodes) {
          nodes.to_int64() + 1L
        } else {
          return None
        }
      }
      widest = Int64::max(widest, row_nodes)
    }
  }
  // Collection roots plus both inputs, output and the overlapping measured
  // rows. Cursor and frame allowances remain independently charged.
  guard @execution.checked_preparation_add_product(
      4L,
      widest * 4L,
      Int32::max(rows, 1).to_int64(),
    )
    is Some(nodes) &&
    nodes <= 2147483647L else {
    return None
  }
  Some(nodes.to_int())
}

///|
/// Build the workspace from the original checked artifact ceilings. The same
/// Request narrows the relation writers to the checked input geometry before
/// the execution ledger admits their overlapping storage.
fn client_terminal_serialization_workspace_limits(
  component : @publication_host.ClientSerializationPlanGraph,
  input_rows~ : Int32,
) -> ClientSerializationWorkspaceLimits? {
  guard @publication_host.prepared_client_terminal_serialization_ceilings(
      component.owner,
    )
    is Some((_, bytes)) else {
    return None
  }
  let schema = @pipeline.serialization_input_schema(
    @lower.serialization_checked(component.barrier),
  )
  // The identity writers cover the complete Relation, even when CSV or a
  // projection writes fewer bytes to the artifact. For scalar rows use the
  // same checked full-schema wire proof as ordinary Local computation.
  let wire = client_local_scalar_schema_width(schema)
    .bind(_ => {
      client_local_scalar_wire_byte_bound(
        @schema.field_count(schema),
        @schema.field_reference_name_bytes(schema),
        input_rows,
      )
    })
    .unwrap_or(bytes)
  Some(client_serialization_workspace_ceiling(component.max_rows, bytes, wire~))
}

///|
fn client_serialization_workspace_ceiling(
  max_rows : Int32,
  generation_bytes : Int32,
  wire~ : Int32 = generation_bytes,
) -> ClientSerializationWorkspaceLimits {
  let reference_bytes = 16384
  let wire_bytes = Int32::max(reference_bytes, wire)
  // An unproved input must still have a canonical representation within the
  // byte envelope. Each emitted node needs at least one byte. A checked
  // schema normally replaces this envelope with a much smaller quote.
  let nodes = Int32::min(wire_bytes, 2147483644)
  let logical_nodes = nodes + 3
  let identity_slots = Int64::min(
    2147483647L,
    nodes.to_int64() * 3L + 3L + 8L * 100L + 2L * 64L + 4L,
  ).to_int()
  {
    generation_bytes,
    generation_nodes: nodes,
    generation_depth: 64,
    generation_frames: 256,
    identity_slots,
    reference_bytes,
    reference_nodes: 256,
    reference_depth: 32,
    contract_bytes: 1000000,
    contract_nodes: 100000,
    contract_depth: 64,
    export_limits: {
      max_result_fields: 10,
      max_result_mapping_work: 1000,
      max_result_order_work: 10000,
      max_result_workspace_entries: 100,
      max_rows,
      values: {
        max_nodes: nodes,
        max_text_bytes: wire_bytes,
        max_depth: 64,
        max_work: 1000000,
      },
      payload_wire: {
        max_bytes: wire_bytes,
        max_nodes: nodes,
        max_depth: 64,
        max_columns: 100,
        max_order_work: 1000000,
      },
      logical_wire: {
        max_bytes: wire_bytes,
        max_nodes: logical_nodes,
        max_depth: 66,
        max_columns: 100,
        max_order_work: 1000000,
      },
      schema: {
        max_fields: 100,
        max_bytes: 100000,
        max_nodes: 10000,
        max_depth: 64,
      },
      max_batch_bytes: 65536,
    },
  }
}

///|
/// Before the input completes, fund only the constructor, its measurement
/// cursor and the bounded output backing. Input-sized writer workspace is
/// admitted with the actual completed Relation just before it is constructed.
fn client_serialization_start_capacity(
  limits : ClientSerializationWorkspaceLimits,
) -> @execution.ExecutionCapacity? {
  let output = limits.export_limits
  client_serialization_workspace_capacity({
    ..limits,
    generation_nodes: Int32::min(
      limits.generation_nodes,
      output.schema.max_nodes,
    ),
    identity_slots: 2 * output.values.max_depth + 4,
    export_limits: {
      ..output,
      max_rows: 0,
      values: { ..output.values, max_nodes: 1, max_text_bytes: 0, },
      payload_wire: { ..output.payload_wire, max_nodes: 1, max_bytes: 0, },
      logical_wire: { ..output.logical_wire, max_nodes: 4, max_bytes: 0, },
    },
  })
}

///|
/// The checked format uses the full input for identity even when only selected
/// fields enter the artifact. Quotes from the completed input cover both
/// writers. Preserve the installed depth, work and authored output ceilings.
fn measure_client_serialization_workspace(
  barrier : @lower.PreparedSerialization,
  output : @execution.CompletedOutput,
  limits : ClientSerializationWorkspaceLimits,
  geometry : @execution.CompletedSerializationGeometry,
) -> ClientSerializationWorkspaceLimits? {
  guard @execution.completed_serialization_geometry_usage(geometry, output)
    is Some((usage, measured_wire_nodes)) else {
    return None
  }
  size_measured_serialization_workspace(
    barrier, output, limits, usage, measured_wire_nodes,
  )
}

///|
fn size_measured_serialization_workspace(
  barrier : @lower.PreparedSerialization,
  output : @execution.CompletedOutput,
  limits : ClientSerializationWorkspaceLimits,
  usage : @execution.ValueUsage,
  measured_wire_nodes : Int64,
) -> ClientSerializationWorkspaceLimits? {
  let export_limits = limits.export_limits
  let values = export_limits.values
  let rows = @execution.completed_row_count(output)
  let fields = @schema.field_count(
    @pipeline.serialization_input_schema(@lower.serialization_checked(barrier)),
  )
  // Retain the charged logical nodes and original text, including field
  // names. Each wire node owns its scalar syntax and framing in addition to
  // the measured UTF-8 bytes. Escaping can expand any input byte at most sixfold.
  let nodes = usage.nodes.to_int64() * 4L + 4L
  let bytes = usage.text_bytes.to_int64() * 6L + nodes * 32L
  let payload = export_limits.payload_wire
  let logical = export_limits.logical_wire
  let extra_wire_nodes = Int64::max(
    0L,
    measured_wire_nodes - usage.nodes.to_int64(),
  )
  let wire_nodes = nodes + extra_wire_nodes
  let payload_nodes = Int64::min(payload.max_nodes.to_int64(), wire_nodes).to_int()
  let logical_nodes = Int64::min(logical.max_nodes.to_int64(), wire_nodes + 3L).to_int()
  let slots = 2L * payload_nodes.to_int64() +
    logical_nodes.to_int64() +
    8L * fields.to_int64() +
    2L * values.max_depth.to_int64() +
    4L
  Some({
    ..limits,
    generation_nodes: Int64::min(
      limits.generation_nodes.to_int64(),
      Int64::max(wire_nodes, export_limits.schema.max_nodes.to_int64()),
    ).to_int(),
    identity_slots: Int64::min(limits.identity_slots.to_int64(), slots).to_int(),
    export_limits: {
      ..export_limits,
      max_rows: Int32::min(export_limits.max_rows, rows),
      values: {
        ..values,
        max_nodes: Int64::min(values.max_nodes.to_int64(), nodes).to_int(),
        max_text_bytes: Int32::min(values.max_text_bytes, usage.text_bytes),
      },
      payload_wire: {
        ..payload,
        max_nodes: payload_nodes,
        max_bytes: Int64::min(payload.max_bytes.to_int64(), bytes).to_int(),
      },
      logical_wire: {
        ..logical,
        max_nodes: logical_nodes,
        max_bytes: Int64::min(logical.max_bytes.to_int64(), bytes + 64L).to_int(),
      },
    },
  })
}

///|
/// Reserve only the measured construction beyond the already-paid startup.
fn client_serialization_measured_charge(
  barrier : @lower.PreparedSerialization,
  original : @execution.CompletedOutput,
  profile : ClientSerializationWorkspaceLimits,
  geometry : @execution.CompletedSerializationGeometry,
  startup : @execution.ExecutionCapacity,
) -> (ClientSerializationWorkspaceLimits, Int64)? {
  guard measure_client_serialization_workspace(
      barrier, original, profile, geometry,
    )
    is Some(limits) else {
    return None
  }
  client_serialization_workspace_growth(limits, startup)
}

///|
fn client_serialization_workspace_growth(
  limits : ClientSerializationWorkspaceLimits,
  startup : @execution.ExecutionCapacity,
) -> (ClientSerializationWorkspaceLimits, Int64)? {
  client_serialization_workspace_capacity(limits).map(required => {
    (limits, Int64::max(0L, required.execution_bytes - startup.execution_bytes))
  })
}

///|
/// SERIALIZE produces one checked row with at most these five fields. Its
/// canonical ContentRef is a bounded object, even when the source Relation
/// contains one Number column. Reuse the installed byte, text, work and depth
/// limits; include the complete reference and outer row/Relation wrappers.
fn client_terminal_content_result_workspace(
  workspace : ClientSerializationWorkspaceLimits,
  result_count : Int32,
) -> (
  @publication_host.PublicationOutputExportLimits,
  @execution.ExecutionCapacity,
)? {
  let original = workspace.export_limits
  guard result_count > 0 &&
    workspace.reference_nodes >= 0 &&
    workspace.reference_nodes <= 2147483647 - 32 else {
    return None
  }
  let nodes = workspace.reference_nodes + 32
  let limits = {
    ..original,
    max_result_fields: Int32::min(original.max_result_fields, 5),
    max_rows: 1,
    values: {
      ..original.values,
      max_nodes: Int32::min(original.values.max_nodes, nodes),
    },
    payload_wire: {
      ..original.payload_wire,
      max_columns: Int32::min(original.payload_wire.max_columns, 5),
      max_nodes: Int32::min(original.payload_wire.max_nodes, nodes),
    },
    logical_wire: {
      ..original.logical_wire,
      max_columns: Int32::min(original.logical_wire.max_columns, 5),
      max_nodes: Int32::min(original.logical_wire.max_nodes, nodes),
    },
  }
  guard @local.local_export_retention_capacity({
      max_rows: limits.max_rows,
      values: limits.values,
      wire: limits.payload_wire,
      max_batch_bytes: limits.max_batch_bytes,
    })
    is Some(payload) &&
    @local.local_export_retention_capacity({
      max_rows: limits.max_rows,
      values: limits.values,
      wire: limits.logical_wire,
      max_batch_bytes: limits.max_batch_bytes,
    })
    is Some(logical) &&
    @execution.execution_capacity_inventory(
      [],
      [
        { unit: QuotedBytes, count: payload, copies: result_count, },
        { unit: QuotedBytes, count: logical, copies: result_count, },
        {
          unit: CursorRootSlots,
          count: limits.max_result_workspace_entries.to_int64(),
          copies: result_count,
        },
        {
          unit: ValueNodeSlots,
          count: limits.schema.max_nodes.to_int64(),
          copies: result_count,
        },
        {
          unit: CanonicalWireBytes,
          count: limits.schema.max_bytes.to_int64(),
          copies: result_count,
        },
      ],
      @execution.RetainedAlongsideExecution,
    )
    is Some(capacity) else {
    return None
  }
  Some((limits, capacity))
}
