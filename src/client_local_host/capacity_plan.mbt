///|
/// A failed required quote is distinct from a graph-less calculator's genuine
/// absence of metadata and from a successfully quoted amount, including zero.
priv enum ClientLocalMetadataQuote {
  MetadataNotApplicable
  MetadataQuoted(Int64)
  MetadataUnavailable
}

///|
/// Immutable policy snapshot derived from the exact original sequences. It is
/// shared by the pre-admission quote and the configured Local task consumers.
priv struct ClientLocalCapacityPlan {
  sequences : Array[@execution.GeneratedSequence]
  admitted_rows : Int32
  meters_inner_join : Bool
  runtime_admission : Bool
  resource_policy : ClientLocalResourcePolicy
  dispatch_entries : Int32
  dispatch_name_bytes : Int32
  graph : @strategy.CheckedDAG?
  graph_offset : Int32
  _retained_result_envelope : ClientLocalResultEnvelope?
  publication : ClientLocalResultPublicationPlan?
  schema_inventory : ClientLocalSchemaProofInventory?
  demand_inventory : ClientLocalSchemaProofInventory?
  value_node_demand : ClientLocalValueNodeDemand?
  scalar_demand : ClientLocalScalarDemand?
  values : @execution.ValueLimits
  execution : @execution.SequenceExecutionLimits
  measurement : @execution.FixedInputGuardMeasureLimits
  max_value_bytes : Int32
  imports : @local.LocalImportLimits
  exports : @local.LocalExportLimits
  metadata : @local_driver.LocalManagedMetadataLimits
  metadata_retained_bytes : Int64
  metadata_quote : ClientLocalMetadataQuote
}

///|
fn client_local_capacity_plan(
  sequences : Array[@execution.GeneratedSequence],
  max_rows : Int32,
  scalar_values~ : Bool = false,
  graph~ : @strategy.CheckedDAG? = None,
  graph_offset~ : Int32 = 0,
  content~ : ClientInstalledEffectContentPreparation? = None,
  source_free_max_work~ : Int32? = None,
  meter_unbounded_inner_join~ : Bool = false,
  runtime_admission~ : Bool = false,
  metered_rows~ : Int32? = None,
  serialization_prefix~ : @lower.PreparedSerialization? = None,
) -> ClientLocalCapacityPlan {
  let ordinary_inventory = if scalar_values {
    client_local_schema_proof_inventory(
      sequences,
      graph~,
      graph_offset~,
      serialization_prefix~,
    )
  } else {
    None
  }
  let inventory = match ordinary_inventory {
    Some(value) => Some(value)
    None =>
      if scalar_values {
        client_local_schema_proof_inventory(
          sequences,
          graph~,
          graph_offset~,
          closed_carriers=true,
          serialization_prefix~,
        )
      } else {
        None
      }
  }
  let ordinary_node_inventory = match inventory {
    Some(value) => Some(value)
    None =>
      if scalar_values {
        client_local_schema_proof_inventory(
          sequences,
          graph~,
          graph_offset~,
          scalar_only=false,
          leaf_only=true,
          content~,
          serialization_prefix~,
        )
      } else {
        None
      }
  }
  let node_inventory = match ordinary_node_inventory {
    Some(value) => Some(value)
    None =>
      if scalar_values {
        client_local_schema_proof_inventory(
          sequences,
          graph~,
          graph_offset~,
          scalar_only=false,
          leaf_only=true,
          closed_carriers=true,
          serialization_prefix~,
        )
      } else {
        None
      }
  }
  let dispatch_inventory = match node_inventory {
    Some(value) => Some(value)
    None =>
      client_local_schema_proof_inventory(
        sequences,
        graph~,
        graph_offset~,
        scalar_only=false,
        serialization_prefix~,
      )
  }
  let dispatch_bounds = client_local_dispatch_bounds(dispatch_inventory, graph)
  let admitted_rows = max_rows
  let meters_inner_join = meter_unbounded_inner_join
  let max_rows = client_local_capacity_execution_rows(
    admitted_rows,
    meters_inner_join,
    dispatch_inventory.bind(value => value.closed_rows),
  )
  let scalar_demand = match inventory {
    Some(proof) => client_local_scalar_demand(proof, max_rows)
    None => None
  }
  let value_node_demand = match node_inventory {
    Some(proof) => client_local_value_node_demand(proof, max_rows)
    None => None
  }
  let (values, execution, measurement) = client_local_execution_limits(
    max_rows~,
    scalar_inventory=inventory,
    scalar_demand~,
    value_node_demand~,
    source_free_max_work~,
  )
  let execution = {
    ..execution,
    rows: {
      ..execution.rows,
      operation_entries: match dispatch_inventory {
        Some({ closed_rows: Some(_), .. }) =>
          client_local_request_operation_entries(
            sequences,
            max_rows,
            execution.rows.operation_entries,
            execution.max_frames,
          )
        _ => execution.rows.operation_entries
      },
    },
  }
  // Preserve the existing Text quote separately from the default cumulative
  // Compute work bound. An explicit selection keeps its original quote.
  let flat_text_quote_bytes = source_free_max_work.unwrap_or(20000000)
  // A checked literal width still configures the per-row decoder and frame.
  // The owned path does not use this quote to cap cumulative data.
  let proven_text_wire = if scalar_demand is None {
    value_node_demand.bind(demand => {
      match client_local_original_values_text_bound(sequences, demand) {
        Some(value) => Some(value)
        None if client_local_original_values_copy_text_bound(
            sequences, demand, graph, graph_offset,
          )
          is Some(value) => Some(value)
        None if client_local_original_values_replace_text_bound(
            sequences, demand, graph, graph_offset,
          )
          is Some(value) &&
          value.0 <= flat_text_quote_bytes => Some(value)
        None => None
      }
    })
  } else {
    None
  }
  // A flat unproved Text relation uses a finite quote. Measured allocation
  // can still admit its actual Text.
  let work_text_wire = if proven_text_wire is None &&
    content is None &&
    scalar_demand is None &&
    metered_rows is None &&
    value_node_demand is Some(demand) &&
    demand.original.flat_json_leaves {
    let text = flat_text_quote_bytes
    client_local_json_leaf_wire_byte_bound(demand.nodes, 1, text.to_int64()).map(wire => {
        (text, wire, wire)
      },
    )
  } else {
    None
  }
  let leaf_text_wire = match proven_text_wire {
    Some(_) => proven_text_wire
    None => work_text_wire
  }
  let value_node_demand = if scalar_demand is None &&
    value_node_demand is Some(original) {
    Some({
      ..original,
      text_bound: match leaf_text_wire {
        Some((bytes, _, _)) => Some(bytes)
        None =>
          match content {
            Some(selected) =>
              installed_content_text_bound(
                selected,
                sequences,
                original,
                values.max_text_bytes,
              )
            None =>
              client_local_decimal_text_bound(
                sequences,
                original,
                values.max_text_bytes,
              )
          }
      },
    })
  } else {
    value_node_demand
  }
  // The SAME contextual inventory sums every original input port and output
  // schema before taking their maximum. The physical guard shares one node
  // budget across input and final-output scans; two sides bound that budget.
  // Configure its actual constructor as well as the quote. Unknown/foreign
  // references keep the original envelope; byte/depth/work and Fragment
  // execution limits are independent and remain unchanged. Captured suffixes
  // use the same complete record proof, including Event record projections;
  // Carrier-private storage is not measured as a synthetic row here.
  let measurement = if (content is Some(_) || graph_offset > 0) &&
    value_node_demand is Some(demand) &&
    demand.nodes <= 1073741823 {
    {
      ..measurement,
      max_nodes: Int32::min(measurement.max_nodes, 2 * demand.nodes),
    }
  } else {
    measurement
  }
  // IO observes scalar cells plus row field names, not evaluator intermediates.
  // Keep expression text independent unless every original typed child and
  // generated step has a separate text-free proof.
  let checked_text = value_node_demand.bind(demand => demand.text_bound)
  let io_text = match scalar_demand {
    Some(demand) => Some(demand.name_bytes)
    None => checked_text
  }
  let values = match io_text {
    Some(bytes) => { ..values, max_text_bytes: bytes, }
    None => values
  }
  let execution = if io_text is Some(bytes) &&
    (
      checked_text is Some(_) ||
      client_local_text_free_scalar_sequences(sequences)
    ) {
    {
      ..execution,
      rows: {
        ..execution.rows,
        input_values: { ..execution.rows.input_values, max_text_bytes: bytes, },
        output_values: {
          ..execution.rows.output_values,
          max_text_bytes: bytes,
        },
      },
    }
  } else {
    execution
  }
  let measurement = match leaf_text_wire {
    Some((_, wire, _)) =>
      { ..measurement, max_bytes: Int32::max(measurement.max_bytes, wire), }
    None => measurement
  }
  let original_imports = client_local_import_limits_for_rows(max_rows, values)
  let original_exports = client_local_export_limits(max_rows, values)
  let fields = dispatch_inventory.map(value => value.fields)
  let imports = {
    ..original_imports,
    // The SAME complete checked record inventory already bounds every input
    // occurrence and output. Carry its per-row node width into the default
    // decoder as well as the aggregate wire budget; it is not rows * width.
    // Unknown inventories keep the original profile, and callers selecting
    // explicit import limits remain on their separate existing entry.
    row: {
      ..original_imports.row,
      max_nodes: match value_node_demand {
        Some(demand) if demand.original.max_node_width <= 2147483644L =>
          Int32::max(
            original_imports.row.max_nodes,
            (demand.original.max_node_width + 3L).to_int(),
          )
        _ => original_imports.row.max_nodes
      },
    },
    wire: {
      ..original_imports.wire,
      max_columns: fields.unwrap_or(original_imports.wire.max_columns),
      max_nodes: match value_node_demand {
        Some(demand) => demand.nodes + 3
        None => original_imports.wire.max_nodes
      },
    },
  }
  let exports = {
    ..original_exports,
    wire: {
      ..original_exports.wire,
      max_columns: fields.unwrap_or(original_exports.wire.max_columns),
      max_nodes: match value_node_demand {
        Some(demand) => demand.nodes + 3
        None => original_exports.wire.max_nodes
      },
    },
  }
  // Snapshot metadata before any independently proved wire specialization.
  let metadata : @local_driver.LocalManagedMetadataLimits = {
    name_bytes: imports.wire.max_bytes,
    bridge_entries: original_imports.wire.max_nodes,
    completion_entries: original_imports.wire.max_nodes,
    schema: {
      max_fields: imports.wire.max_columns,
      max_bytes: imports.wire.max_bytes,
      max_nodes: original_imports.wire.max_nodes,
      max_depth: imports.wire.max_depth,
    },
    result_workspace_entries: imports.max_rows,
    result_rows_reserved: if scalar_values {
      Some(1)
    } else {
      None
    },
    retained_bytes: 0L,
  }
  // These are working/transport extents of the SAME checked Values, not new
  // policy or capacity. Quote and provider construction consume them together;
  // the original Ledger and operator facility still admit the resulting cost.
  let imports = match leaf_text_wire {
    Some((text, wire, row_wire)) =>
      {
        ..imports,
        wire: {
          ..imports.wire,
          max_bytes: Int32::max(imports.wire.max_bytes, wire),
        },
        row: {
          ..imports.row,
          // SAME finite checked row-wire proof; importer/framer constructors
          // remain funded on their original task before allocating this bound.
          max_bytes: Int32::max(imports.row.max_bytes, row_wire),
          max_text_bytes: Int32::max(
            imports.row.max_text_bytes,
            Int32::min(text, row_wire),
          ),
        },
        max_batch_bytes: Int32::max(
          imports.max_batch_bytes,
          Int32::min(row_wire, 16777216),
        ),
      }
    None => imports
  }
  let exports = match leaf_text_wire {
    Some((_, wire, row_wire)) =>
      {
        ..exports,
        wire: {
          ..exports.wire,
          max_bytes: Int32::max(exports.wire.max_bytes, wire),
        },
        // Keep the existing export constructor's 16MiB batch ceiling. Total
        // wire demand is distinct; oversized actual rows still refuse there.
        max_batch_bytes: Int32::max(
          exports.max_batch_bytes,
          Int32::min(row_wire, 16777216),
        ),
      }
    None => exports
  }
  // The same producer proof bounds every JSON node, including its opaque
  // reference envelope; arbitrary ContentRef still has no such proof. Use a
  // conservative punctuation/numeric envelope per node and escaped text.
  let content_wire = if content is Some(_) &&
    checked_text is Some(bytes) &&
    value_node_demand is Some(demand) {
    client_local_json_leaf_wire_byte_bound(demand.nodes, 1, bytes.to_int64())
  } else {
    None
  }
  let imports = match content_wire {
    Some(bytes) =>
      {
        ..imports,
        wire: {
          ..imports.wire,
          max_bytes: Int32::min(imports.wire.max_bytes, bytes),
        },
      }
    None => imports
  }
  let exports = match content_wire {
    Some(bytes) =>
      {
        ..exports,
        wire: {
          ..exports.wire,
          max_bytes: Int32::min(exports.wire.max_bytes, bytes),
        },
      }
    None => exports
  }
  // Value admission follows the selected finite value/measurement policy.
  // Row framing keeps its small initial window: actual measured output grows
  // the same Task workspace before allocating a larger export batch.
  let max_value_bytes = if scalar_demand is Some(_) {
    10000
  } else {
    Int32::max(
      10000,
      Int32::min(
        // The actual provider measures one COMPLETE row, not one cell or
        // physical chunk. Keep this same row/measurement bound; it grants no
        // storage and does not enlarge the independent bounded batch window.
        match leaf_text_wire {
          // The SAME closed proof already separated per-row spelling from
          // cumulative output. Total bytes cannot stand in for one row here.
          Some(_) => imports.row.max_bytes
          None => Int32::max(imports.row.max_bytes, imports.wire.max_bytes)
        },
        measurement.max_bytes,
      ),
    )
  }
  // Keep the checked Plan and prepaid constructor's original value limits.
  // The measured transport only widens dimensions lacking a proof over
  // the entire relation. The projected File page is a quote for one window.
  let (imports, exports) = if runtime_admission {
    let actual = materialized_local_value_limits(
      values,
      max_work=source_free_max_work,
    )
    let max_nodes = if metered_rows is None && value_node_demand is Some(demand) {
      demand.nodes
    } else {
      actual.max_nodes
    }
    let max_text_bytes = if metered_rows is None && work_text_wire is None {
      io_text.unwrap_or(actual.max_text_bytes)
    } else {
      actual.max_text_bytes
    }
    let actual = { ..actual, max_nodes, max_text_bytes, }
    let bytes = client_local_retained_byte_ceiling().to_int()
    let transport = content_wire
      .map(cap => Int32::min(cap, bytes))
      .unwrap_or(bytes)
    let fixed_wire = metered_rows is None && proven_text_wire is Some(_)
    (
      {
        ..imports,
        max_rows: metered_rows.unwrap_or(max_rows),
        values: actual,
        wire: if fixed_wire {
          imports.wire
        } else {
          { ..imports.wire, max_bytes: transport, max_nodes: bytes, }
        },
      },
      {
        ..exports,
        max_rows: metered_rows.unwrap_or(max_rows),
        values: actual,
        wire: if fixed_wire {
          exports.wire
        } else {
          { ..exports.wire, max_bytes: transport, max_nodes: bytes, }
        },
      },
    )
  } else {
    (imports, exports)
  }
  let result_rows = exports.max_rows
  let result_envelope = match graph {
    Some(original) => client_local_result_envelope(original, result_rows)
    None => None
  }
  let publication = match graph {
    Some(original) =>
      Some(
        client_local_result_publication_plan(
          original,
          result_rows,
          result_envelope,
          execution.max_work,
        ),
      )
    None => None
  }
  let scalar_metadata = if scalar_values &&
    graph is Some(original) &&
    result_envelope is Some(envelope) &&
    inventory is Some(proof) &&
    client_local_inventory_nodes(proof, max_rows) is Some(_) {
    client_local_scalar_metadata_envelope(proof, original, 1, envelope)
  } else {
    None
  }
  let metadata_quote = client_local_result_metadata_quote(
    graph, scalar_values, publication, 1,
  )
  // Unavailable Plans carry no usable metadata amount and cannot pass either
  // the typed constructor refusal or the original Plan matcher below.
  let result_metadata = match metadata_quote {
    MetadataQuoted(bytes) => bytes
    MetadataNotApplicable | MetadataUnavailable => 0L
  }
  match scalar_metadata {
    None =>
      {
        sequences: sequences.copy(),
        admitted_rows,
        meters_inner_join,
        runtime_admission,
        resource_policy: client_local_resource_policy(),
        dispatch_entries: dispatch_bounds.0,
        dispatch_name_bytes: dispatch_bounds.1,
        graph,
        graph_offset,
        _retained_result_envelope: result_envelope,
        publication,
        schema_inventory: inventory,
        demand_inventory: dispatch_inventory,
        value_node_demand,
        // A general metadata layout does not invalidate the independently
        // checked schema demand already used by this Plan's value policy.
        scalar_demand,
        values,
        execution,
        measurement,
        max_value_bytes,
        imports,
        exports,
        metadata: {
          ..metadata,
          retained_bytes: result_metadata,
          result_workspace_entries: if result_metadata > 0L {
            result_envelope
            .map(value => value.workspace_entries)
            .unwrap_or(metadata.result_workspace_entries)
          } else {
            metadata.result_workspace_entries
          },
        },
        metadata_retained_bytes: result_metadata,
        metadata_quote,
      }
    Some((extra, result_workspace)) => {
      // One outer row array, plus the two nodes of the logical Relation wrapper.
      // The metadata admission ceilings remain independent and unchanged.
      let wire_nodes = if runtime_admission {
        imports.wire.max_nodes
      } else {
        values.max_nodes + 3
      }
      let wire_bytes = match inventory {
        Some(proof) =>
          client_local_scalar_wire_byte_bound(
            proof.fields,
            proof.names,
            max_rows,
          ).unwrap_or(imports.wire.max_bytes)
        None => imports.wire.max_bytes
      }
      {
        sequences: sequences.copy(),
        admitted_rows,
        meters_inner_join,
        runtime_admission,
        resource_policy: client_local_resource_policy(),
        dispatch_entries: dispatch_bounds.0,
        dispatch_name_bytes: dispatch_bounds.1,
        graph,
        graph_offset,
        _retained_result_envelope: result_envelope,
        publication,
        schema_inventory: inventory,
        demand_inventory: dispatch_inventory,
        value_node_demand,
        scalar_demand,
        values,
        execution,
        measurement,
        max_value_bytes,
        imports: if runtime_admission {
          imports
        } else {
          {
            ..imports,
            wire: {
              ..imports.wire,
              max_nodes: wire_nodes,
              max_bytes: wire_bytes,
            },
          }
        },
        exports: if runtime_admission {
          exports
        } else {
          {
            ..exports,
            wire: {
              ..exports.wire,
              max_nodes: wire_nodes,
              max_bytes: wire_bytes,
            },
          }
        },
        metadata: {
          ..metadata,
          retained_bytes: extra,
          result_workspace_entries: result_workspace,
        },
        metadata_retained_bytes: extra,
        metadata_quote: MetadataQuoted(extra),
      }
    }
  }
}

///|
fn client_local_capacity_execution_rows(
  admitted_rows : Int32,
  meters_inner_join : Bool,
  closed_rows : Int32?,
) -> Int32 {
  // A finite worst case may narrow the evaluator's ceiling and node proof.
  // Runtime admission still reserves only what the operator actually uses.
  let ceiling = if meters_inner_join {
    client_local_materialized_row_ceiling(client_local_resource_policy()).unwrap_or(
      admitted_rows,
    )
  } else {
    admitted_rows
  }
  closed_rows
  .map(bound => Int32::min(ceiling, Int32::max(1, bound)))
  .unwrap_or(ceiling)
}

///|
fn client_local_capacity_plan_matches(
  plan : ClientLocalCapacityPlan,
  sequences : Array[@execution.GeneratedSequence],
  max_rows : Int32,
) -> Bool {
  match plan.metadata_quote {
    MetadataUnavailable => return false
    MetadataNotApplicable =>
      if plan.graph is Some(_) || plan.metadata_retained_bytes != 0L {
        return false
      }
    MetadataQuoted(bytes) =>
      if bytes != plan.metadata_retained_bytes {
        return false
      }
  }
  if plan.graph_offset < 0 {
    return false
  }
  match plan.graph {
    Some(graph) => {
      let count = @strategy.graph_task_count(graph)
      if plan.graph_offset > count ||
        sequences.length() != count - plan.graph_offset {
        return false
      }
      for index, sequence in sequences {
        guard @strategy.graph_task_owner(graph, index + plan.graph_offset)
          is Some(original) &&
          physical_equal(
            original,
            @execution.generated_sequence_owner(sequence),
          ) else {
          return false
        }
      }
    }
    None => if plan.graph_offset != 0 { return false }
  }
  if plan.metadata.retained_bytes != plan.metadata_retained_bytes ||
    (
      plan.graph is Some(_) &&
      plan.metadata_retained_bytes < client_local_cleanup_retained_bytes()
    ) ||
    (plan.schema_inventory is Some(_) && plan.scalar_demand is None) ||
    !physical_equal(plan.resource_policy, client_local_resource_policy()) ||
    plan.admitted_rows != max_rows ||
    plan.sequences.length() != sequences.length() {
    return false
  }
  let operation_entries = match plan.demand_inventory {
    Some({ closed_rows: Some(_), .. }) =>
      client_local_request_operation_entries(
        sequences,
        plan.execution.rows.max_rows,
        client_local_default_operation_entries(),
        plan.execution.max_frames,
      )
    _ => client_local_default_operation_entries()
  }
  if plan.execution.rows.operation_entries != operation_entries {
    return false
  }
  // The scalar proof still owns the full-width upper bound. A complete
  // per-operation proof can select a tighter value budget for this same Plan.
  if plan.scalar_demand is Some(demand) &&
    !(plan.schema_inventory is Some(original) &&
    physical_equal(original, demand.original) &&
    demand.rows == plan.execution.rows.max_rows &&
    client_local_scalar_product(original.max_node_width, demand.rows, 3) ==
    Some(demand.value_nodes) &&
    (
      plan.value_node_demand is Some(_) ||
      demand.value_nodes == plan.values.max_nodes
    )) {
    return false
  }
  if plan.value_node_demand is Some(demand) &&
    !(plan.demand_inventory is Some(original) &&
    physical_equal(original, demand.original) &&
    demand.rows == plan.execution.rows.max_rows &&
    demand.nodes == plan.values.max_nodes &&
    client_local_inventory_nodes(original, demand.rows) == Some(demand.nodes)) {
    return false
  }
  if plan.value_node_demand is Some({ text_bound: Some(bytes), .. }) &&
    (
      plan.scalar_demand is Some(_) ||
      bytes < 0 ||
      plan.values.max_text_bytes != bytes ||
      plan.execution.rows.input_values.max_text_bytes != bytes ||
      plan.execution.rows.output_values.max_text_bytes != bytes
    ) {
    return false
  }
  if plan.value_node_demand is None &&
    plan.scalar_demand is None &&
    plan.values.max_nodes != client_local_general_value_nodes() {
    return false
  }
  if plan.demand_inventory is Some({ closed_rows: Some(bound), .. }) &&
    plan.execution.rows.max_rows !=
    client_local_capacity_execution_rows(
      max_rows,
      plan.meters_inner_join,
      Some(bound),
    ) {
    return false
  }
  for index, sequence in sequences {
    if !physical_equal(plan.sequences[index], sequence) {
      return false
    }
  }
  true
}

///|
fn client_local_result_metadata_quote(
  graph : @strategy.CheckedDAG?,
  scalar_values : Bool,
  publication : ClientLocalResultPublicationPlan?,
  rows : Int32,
) -> ClientLocalMetadataQuote {
  guard graph is Some(original) else { return MetadataNotApplicable }
  if !scalar_values || @strategy.graph_result_count(original) == 0 {
    return MetadataQuoted(client_local_cleanup_retained_bytes())
  }
  guard publication is Some(layout) &&
    layout.envelope is Some(original_envelope) else {
    return MetadataUnavailable
  }
  // The same checked publication layout has already measured each original
  // Result schema, retaining its finite upper bound on unproved geometry.
  match
    client_local_result_metadata_retained(
      original_envelope,
      rows,
      layout.schema_bytes,
    ) {
    Some(bytes) => MetadataQuoted(bytes)
    None => MetadataUnavailable
  }
}
