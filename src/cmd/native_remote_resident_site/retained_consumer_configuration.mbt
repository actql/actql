///|
/// Finite resident consumer profile. The ordinary Native standard Host still
/// chooses and executes the checked suffix. Engine memory is explicitly set by
/// the Site operator; no dispatch can expand it or replace the Source mapping.
fn retained_consumer_configuration(
  source : @resident_host.ResidentSourceConfiguration,
  receive : @resident_host.ResidentQueryReceiveLimits,
  installed_contracts : @local_values.ClientInstalledSequenceContracts,
  values_body : String,
  engine_bytes : Int64,
  placed~ : Bool = false,
) -> @resident_host.ResidentSourceComputeConfiguration? {
  let input = if placed {
    @output.native_remote_placed_file_decoder_limits(0, 0)
  } else {
    retained_consumer_input_limits()
  }
  guard @output.native_remote_standard_transfer_source_capacity(input)
    is Some(decoding) &&
    @resident_host.resident_retained_engine_fits(
      source.ledger,
      engine_bytes,
      decoding,
    ) &&
    (placed || source.ledger.retained_bytes > decoding.retained_bytes) else {
    return None
  }
  let values : @execution.ValueLimits = {
    max_nodes: 10000,
    max_text_bytes: 10000,
    max_depth: 100,
    max_work: 100000,
  }
  // The placed File path specializes these row ceilings with the admitted
  // Plan and Dispatch budget. The original non-placed profile is unchanged.
  let compute = @output.native_remote_retained_compute_profile(100)
  let rows = compute.capacity.max_rows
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
      ledger: {
        ..source.ledger,
        attempts: Int32::min(2, source.ledger.attempts),
        holdings: Int32::min(2, source.ledger.holdings),
      },
    },
    query_receive: receive,
    installed_contracts,
    values_body,
    dispatch: {
      input_entries: compute.input_entries,
      input_name_bytes: compute.input_name_bytes,
      candidate_work: 100,
      join_validation: { max_rows: rows, max_work: 1000, max_entries: 1000, },
      capacity: compute.capacity,
      local_execution: {
        rows: {
          max_rows: rows,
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
          max_rows: rows,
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
        max_bytes: 100000,
        max_nodes: 10000,
        max_rows: rows,
        max_text_bytes: 100000,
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
            fixed_ms: Some(@strategy.RESIDENT_NATIVE_COMPUTE_FIXED_MS),
            per_row_ms: Some(0L),
            per_wire_byte_ms: Some(0L),
            per_pair_ms: Some(0L),
          },
        ],
        // The chosen envelope includes the engine and bounded decoding scratch.
        native_capacity: {
          transfer_bytes: 100000L,
          retained_bytes: source.ledger.retained_bytes - decoding.retained_bytes,
          execution_bytes: source.ledger.execution_bytes -
          decoding.execution_bytes,
        },
        output_rows_per_mille: Some(1000),
      },
    ],
    search: @strategy.SearchLimits::from_planning_work(
      source.ledger.planning_work,
    ),
    imports: {
      max_rows: rows,
      max_cells: 40,
      max_parameters: 8,
      max_sql_bytes: 10000,
      max_batch_rows: 2,
    },
    transfer_bytes: 100000L,
    execution_bytes: engine_bytes,
    retained: None,
  })
}

///|
fn retained_consumer_input_limits() -> @output.NativeRemoteStandardTransferSourceLimits {
  @output.native_remote_retained_consumer_input_limits(1000)
}
