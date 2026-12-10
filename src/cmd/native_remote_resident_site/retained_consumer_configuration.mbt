///|
/// Finite resident consumer profile. The ordinary Native standard Host still
/// chooses and executes the checked suffix. Engine memory is explicitly set by
/// the Site operator; no dispatch can expand it or replace the Source mapping.
fn retained_consumer_configuration(
  source : @resident_host.ResidentSourceConfiguration,
  installed_contracts : @local_values.ClientInstalledSequenceContracts,
  values_body : String,
  engine_bytes : Int64,
) -> @resident_host.ResidentSourceComputeConfiguration? {
  let input_limits = retained_consumer_input_limits()
  guard @output.native_remote_standard_transfer_source_capacity(input_limits)
    is Some(decoding) &&
    engine_bytes > 0L &&
    engine_bytes < source.ledger.execution_bytes - decoding.execution_bytes &&
    source.ledger.retained_bytes > decoding.retained_bytes else {
    return None
  }
  let values : @execution.ValueLimits = {
    max_nodes: 10000,
    max_text_bytes: 10000,
    max_depth: 100,
    max_work: 100000,
  }
  let max_sql_bytes = 10000
  let transfer_bytes = 100000
  // One command imports bounded frames. The reserved input wire and decoded
  // value nodes bound the total rows/cells, while SQL bytes bound marker slots.
  let transfer_rows = Int32::min(input_limits.max_wire_bytes, values.max_nodes)
  Some({
    source: {
      ..source,
      // This same profile also opens the Effect producer acquisition. Reserve
      // the operator's engine allocation together with the acquisition scratch;
      // using the entire execution ceiling as engine memory leaves no capacity
      // for the existing acquisition Owner. The Site ceiling is unchanged.
      memory_bytes: engine_bytes,
      // One reservation/holding for the bounded decoder and one for the
      // checked consumer. The operator's byte ceilings remain unchanged.
      ledger: { ..source.ledger, attempts: 2, holdings: 2, },
    },
    installed_contracts,
    values_body,
    dispatch: {
      input_entries: 100,
      input_name_bytes: 10000,
      candidate_work: 100,
      join_validation: {
        max_rows: transfer_rows,
        max_work: 1000,
        max_entries: 1000,
      },
      capacity: {
        contract_cid: "sha256:7d59718b965451d8a19ccf7095b92777ba0cdd8c3bb71f437ab387801fe7271f",
        max_rows: transfer_rows,
        max_value_bytes: 10000,
        common_fragment: None,
      },
      local_execution: {
        rows: {
          max_rows: transfer_rows,
          metadata_entries: 10000,
          retained_entries: 10000,
          operation_entries: 10000,
          input_values: values,
          output_values: values,
        },
        max_work: 100000,
        max_frames: 100,
      },
      guards: {
        max_work: 10000,
        max_bytes: 10000,
        max_nodes: 10000,
        max_depth: 100,
      },
      native_query: {
        max_entries: 100,
        max_sql_bytes: 10000,
        expressions: {
          max_nodes: 1000,
          max_work: 10000,
          max_depth: 100,
          max_literal_nodes: 1000,
          max_literal_text_bytes: 10000,
        },
      },
      native: {
        values: {
          max_work: 1000,
          max_bytes: 10000,
          max_nodes: 1000,
          max_depth: 20,
        },
        demand: {
          max_work: 1000,
          max_bytes: 10000,
          max_nodes: 1000,
          max_depth: 20,
        },
        physical: {
          max_rows: transfer_rows,
          max_cells: 1000,
          max_nodes: 1000,
          max_text_bytes: 10000,
        },
        retention: values,
        metadata_work: 1000,
        completion_entries: 100,
        completion_name_bytes: 1000,
      },
      transport: {
        max_bytes: transfer_bytes,
        max_nodes: values.max_nodes,
        max_columns: 10,
        max_rows: transfer_rows,
        max_text_bytes: transfer_bytes,
      },
    },
    estimates: [
      {
        local_rates: [
          {
            work_slots: [0, 1, 2, 3, 4],
            fixed_ms: Some(1000L),
            per_row_ms: Some(0L),
            per_wire_byte_ms: Some(0L),
            per_pair_ms: Some(0L),
          },
        ],
        native_rates: [
          {
            work_slots: [0, 1, 2, 3, 4, 5, 6, 7],
            fixed_ms: Some(10L),
            per_row_ms: Some(0L),
            per_wire_byte_ms: Some(0L),
            per_pair_ms: Some(0L),
          },
        ],
        // The chosen envelope includes the engine and bounded decoding scratch.
        native_capacity: {
          transfer_bytes: transfer_bytes.to_int64(),
          retained_bytes: source.ledger.retained_bytes - decoding.retained_bytes,
          execution_bytes: source.ledger.execution_bytes -
          decoding.execution_bytes,
        },
        output_rows_per_mille: Some(1000),
      },
    ],
    search: {
      max_offers: 6,
      max_strategies: 8,
      max_work: 10000,
      max_revisions: 4,
    },
    imports: {
      max_rows: transfer_rows,
      max_cells: values.max_nodes,
      max_parameters: max_sql_bytes,
      max_sql_bytes,
      max_batch_rows: 2,
    },
    transfer_bytes: transfer_bytes.to_int64(),
    execution_bytes: engine_bytes,
    retained: None,
  })
}

///|
fn retained_consumer_input_limits() -> @output.NativeRemoteStandardTransferSourceLimits {
  let max_wire_bytes = 1000
  let max_name_bytes = 10000
  {
    // Every row consumes at least one byte of its nonempty wire frame.
    max_rows: max_wire_bytes,
    max_wire_bytes,
    max_read_bytes: 65536,
    max_entries: max_name_bytes,
    max_name_bytes,
    values: {
      max_nodes: 10000,
      max_text_bytes: 100000,
      max_depth: 10,
      max_work: 200000,
    },
    wire: { max_bytes: 100, max_nodes: 20, max_depth: 4, max_text_bytes: 100, },
  }
}
