///|
/// A second statement over the existing Source transaction. Its admitted
/// output is reclaimed by the same RowRun after both physical work and its
/// consumer have stopped.
struct ClientDuckDBOrderedRead {
  run : @client_row_source_host.RowRun
  companion : @client_row_source_host.RowInputCompanion
  acquisition : @client_row_source_host.RowInputAcquisition
  query : @duckdb_input.NativeSourceOrder
  completion : @execution.CompletionPreparation
  output : @execution.AdmittedOutput
  expected : Int32
  cells : Int32
  mut physical : @duckdb_input.PhysicalResult?
  mut finished : Bool
}

///|
fn client_duckdb_order_shape(
  prepared : @publication_host.PreparedClientProgram,
) -> Bool {
  let graph = @publication_host.prepared_client_graph(prepared)
  // The public Program still has a captured prefix. Its adopted whole-Source
  // Plan later exposes that same occurrence as a supplied input.
  let supplied = graph.supplied_slots_count()
  let captured = @strategy.graph_captured_prefix(graph)
  ((supplied == 0 && captured == 1) || (supplied == 1 && captured == 0)) &&
  !@strategy.graph_program_has_effects(graph) &&
  @publication_host.prepared_client_serialization_occurrences(prepared).is_empty() &&
  @publication_host.prepared_client_composed_infer_occurrences(prepared)
  is Some([])
}

///|
/// Compile the actual candidate used by both static disclosure and the Source
/// reader. The reader alone admits the second statement against measured use.
fn client_duckdb_order_candidate(
  capacity : @client_local_host.ClientInstalledWholeSourceCapacity,
  database_schema : String,
  table : String,
  sql_bytes : Int32,
  work~ : Int32?,
) -> (@duckdb_input.NativeSourceOrder, @execution.CompletionPreparation)? {
  let source = @client_local_host.installed_whole_source_original(capacity)
  let acquisition = @client_local_host.installed_whole_source_acquisition(
    capacity,
  )
  let program = @client_row_source_host.row_input_program(acquisition)
  let owner = @client_row_source_host.row_input_bound_owner(acquisition)
  let limits = @client_row_source_host.row_input_acquisition_limits(acquisition)
  let schema = @client_row_source_host.row_input_acquisition_schema(acquisition)
  let work = match work {
    Some(available) => Int32::min(available, limits.retention.max_work)
    None => limits.retention.max_work
  }
  let width = @schema.field_count(schema)
  guard @schema.all_fields_required(schema) &&
    width > 0 &&
    width <= limits.wire.max_columns else {
    return None
  }
  // The bounded output quote below covers immediate scalar cells. Wider
  // carrier families retain their existing physical evaluation.
  for index in 0..<width {
    match
      @schema.field_contract(@schema.field_at(schema, index).unwrap()).shape {
      @parameter_contract.Number | @parameter_contract.Boolean => ()
      _ => return None
    }
  }
  let mode = @acquisition.source_acquisition_mode(source)
  let declaration = @context.program_identity_source_pushdown(
    program,
    @acquisition.selected_contract(@acquisition.mode_input(mode)),
  )
  guard @duckdb_input.compile_native_source_order(
      source,
      owner,
      declaration,
      database_schema,
      table,
      {
        max_entries: work,
        max_sql_bytes: sql_bytes,
        expressions: {
          max_nodes: limits.retention.max_nodes,
          max_work: work,
          max_depth: limits.retention.max_depth,
          max_literal_nodes: limits.retention.max_nodes,
          max_literal_text_bytes: limits.retention.max_text_bytes,
        },
      },
    )
    is Ok(query) &&
    @client_row_source_host.row_input_ordered_output_context(
      acquisition,
      query.take_step,
    )
    is Ok(completion) else {
    return None
  }
  Some((query, completion))
}

///|
#export_name("clientProgramDuckDBStaticSourceOrder")
pub fn client_program_duckdb_static_source_order(
  capacity : @client_local_host.ClientInstalledWholeSourceCapacity,
  database_schema : String,
  table : String,
  sql_bytes : Int32,
  work : Int32,
) -> @publication_host.ClientStaticSourcePushdown? {
  client_duckdb_order_candidate(
    capacity,
    database_schema,
    table,
    sql_bytes,
    work=Some(work),
  ).map(candidate => {
    @publication_host.client_static_source_pushdown(
      0,
      candidate.0.pushdown_steps,
    )
  })
}

///|
/// Decide using only installed declarations, the checked terminal operation,
/// and the remaining allowance of the already-open reader.
#export_name("clientProgramPrepareDuckDBOrderedRead")
pub fn client_program_prepare_duckdb_ordered_read(
  prepared : @publication_host.PreparedClientProgram,
  run : @client_row_source_host.RowRun,
  capacity : @client_local_host.ClientInstalledWholeSourceCapacity,
  database_schema : String,
  table : String,
  sql_bytes : Int32,
  whole_rows : Int32,
  whole_cells : Int64,
  used_bytes : Int64,
  max_rows : Int32,
  max_cells : Int64,
  max_bytes : Int64,
  header_bytes : Int64,
  widest_row_bytes : Int64,
) -> Result[ClientDuckDBOrderedRead?, @client_row_source_host.RowHostIssue] {
  guard client_duckdb_order_shape(prepared) &&
    whole_rows >= 0 &&
    whole_rows <= max_rows &&
    whole_cells >= 0L &&
    whole_cells <= max_cells &&
    used_bytes >= 0L &&
    used_bytes <= max_bytes &&
    header_bytes > 0L &&
    widest_row_bytes >= 0L &&
    (whole_rows == 0 || widest_row_bytes > 0L) else {
    return Ok(None)
  }
  let acquisition = @client_local_host.installed_whole_source_acquisition(
    capacity,
  )
  let owner = @client_row_source_host.row_input_bound_owner(acquisition)
  let limits = @client_row_source_host.row_input_acquisition_limits(acquisition)
  let width = @schema.field_count(
    @client_row_source_host.row_input_acquisition_schema(acquisition),
  )
  guard client_duckdb_order_candidate(
      capacity,
      database_schema,
      table,
      sql_bytes,
      work=None,
    )
    is Some((query, completion)) &&
    query.count > 0L else {
    return Ok(None)
  }
  let full = whole_rows.to_int64()
  let slice = Int64::min(query.count, full - Int64::min(full, query.offset))
  let cells = slice * width.to_int64()
  // The unchanged columns have identical parameter and metadata framing.
  // A Take row belongs to the full input; allow one frame per returned row.
  guard slice <= (max_rows - whole_rows).to_int64() &&
    cells <= max_cells - whole_cells &&
    cells <= limits.retention.max_nodes.to_int64() &&
    @execution.checked_preparation_add_product(
      header_bytes, slice, widest_row_bytes,
    )
    is Some(transfer) &&
    transfer <= max_bytes - used_bytes else {
    return Ok(None)
  }
  let frame_rows = Int64::min(slice, limits.page.max_rows.to_int64())
  let frame_cells = frame_rows * width.to_int64()
  guard @execution.checked_preparation_add_product(
      header_bytes, frame_rows, widest_row_bytes,
    )
    is Some(frame_bytes) else {
    return Ok(None)
  }
  guard @execution.execution_capacity_inventory(
      [
        { unit: ValueNodeSlots, count: cells, copies: 1, },
        {
          unit: CursorRootSlots,
          count: slice + cells + width.to_int64(),
          copies: 1,
        },
      ],
      [
        {
          unit: ValueNodeSlots,
          count: frame_cells + frame_rows + width.to_int64(),
          copies: 1,
        },
        { unit: CanonicalWireBytes, count: frame_bytes, copies: 2, },
        { unit: CursorRootSlots, count: width.to_int64() + 1L, copies: 1, },
      ],
      RetainedAlongsideExecution,
    )
    is Some(quote) else {
    return Ok(None)
  }
  let retained = Ref(None)
  let companion = match
    @client_row_source_host.reserve_row_input_companion(
      run,
      acquisition,
      quote,
      () => {
        match retained.val {
          None => true
          Some(output) => {
            if !@execution.reclaim_bounded_admitted_output(output, false) {
              return false
            }
            retained.val = None
            true
          }
        }
      },
    ) {
    Ok(value) => value
    Err(@client_row_source_host.Physical(RetentionLimit | ExecutionLimit)) =>
      return Ok(None)
    Err(issue) => return Err(issue)
  }
  let output = match
    @execution.prepare_bounded_admitted_output(
      owner,
      @pipeline.Step(query.take_step),
      slice.to_int(),
      limits.retention,
    ) {
    Ok(value) => value
    Err(_) => return Err(@client_row_source_host.InvalidSpecification)
  }
  retained.val = Some(output)
  Ok(
    Some({
      run,
      companion,
      acquisition,
      query,
      completion,
      output,
      expected: slice.to_int(),
      cells: cells.to_int(),
      physical: None,
      finished: false,
    }),
  )
}

///|
#export_name("clientProgramDuckDBOrderedStatement")
pub fn client_program_duckdb_ordered_statement(
  read : ClientDuckDBOrderedRead,
) -> String {
  read.query.result_sql
}

///|
#export_name("clientProgramAcceptDuckDBOrderedPage")
pub fn client_program_accept_duckdb_ordered_page(
  read : ClientDuckDBOrderedRead,
  charge : @client_row_source_host.RowPageCharge,
  fields_wire : String,
  columns_wire : String,
  rows : Int32,
) -> Result[Unit, @client_row_source_host.RowHostIssue] {
  guard !read.finished &&
    @client_row_source_host.row_input_companion_current(read.companion) else {
    return Err(@client_row_source_host.InvalidState)
  }
  match
    @client_row_source_host.consume_row_run_observation_charge(read.run, charge) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let limits = @client_row_source_host.row_input_acquisition_limits(
    read.acquisition,
  )
  let transport : @duckdb_input.TransportColumnLimits = {
    max_bytes: limits.page.max_bytes,
    max_nodes: limits.page.max_nodes,
    max_columns: limits.wire.max_columns,
    max_rows: limits.page.max_rows,
    max_text_bytes: limits.retention.max_text_bytes,
  }
  let physical = match read.physical {
    Some(value) => value
    None => {
      guard @duckdb_input.decode_physical_fields(fields_wire, transport)
        is Ok(fields) &&
        @duckdb_input.prepare_physical_result(
          @client_row_source_host.row_input_acquisition_schema(read.acquisition),
          fields,
          {
            max_rows: read.expected,
            max_cells: read.cells,
            max_nodes: limits.retention.max_nodes,
            max_text_bytes: limits.retention.max_text_bytes,
          },
          limits.retention.max_work,
        )
        is Ok(value) else {
        return Err(@client_row_source_host.InvalidSpecification)
      }
      read.physical = Some(value)
      value
    }
  }
  guard @duckdb_input.decode_transport_columns(columns_wire, transport)
    is Ok(columns) &&
    @duckdb_input.admit_physical_chunk(physical, rows, columns) is Ok(batch) else {
    return Err(@client_row_source_host.InvalidSpecification)
  }
  let width = @schema.field_count(
    @duckdb_input.physical_result_schema(physical),
  )
  for row in 0..<rows {
    if @execution.append_admitted_output_cells(read.output, width, column => {
        @duckdb_input.physical_batch_cell(batch, row, column)
      })
      is Err(_) {
      return Err(@client_row_source_host.InvalidSpecification)
    }
  }
  Ok(())
}

///|
#export_name("clientProgramFinishDuckDBOrderedRead")
pub fn client_program_finish_duckdb_ordered_read(
  read : ClientDuckDBOrderedRead,
  captured : @client_row_source_host.RowSourceCapture,
) -> Result[Unit, @client_row_source_host.RowHostIssue] {
  guard !read.finished &&
    read.physical is Some(_) &&
    @client_row_source_host.row_input_companion_original(
      read.companion,
      captured,
    )
    is Some(input) &&
    @client_row_source_host.row_capture_source(captured) is Ok(source) &&
    @execution.finish_admitted_output(read.output) is Ok(output) &&
    @execution.admitted_output_row_count(output) == read.expected else {
    return Err(@client_row_source_host.InvalidState)
  }
  read.finished = true
  let limits = @client_row_source_host.row_input_acquisition_limits(
    read.acquisition,
  )
  @duckdb_query.capture_duckdb_ordered_source(
    read.query.source,
    @client_row_source_host.row_input_program(read.acquisition),
    read.completion,
    read.query,
    input,
    output,
    limits.wire,
    limits.retention.max_work,
    limits.wire.max_columns,
    limits.wire.max_bytes,
    () => @client_row_source_host.row_input_companion_current(read.companion),
    registration=Some(
      @client_row_source_host.row_input_acquisition_registration(
        read.acquisition,
      ),
    ),
  )
  .map_err(issue => @client_row_source_host.Consumer(issue))
  .bind(receipt => {
    @query.retain_captured_ordered_source_result(source, receipt).map_err(issue => {
      @client_row_source_host.Consumer(issue)
    })
  })
}

///|
#export_name("clientProgramDrainDuckDBOrderedRead")
pub fn client_program_drain_duckdb_ordered_read(
  read : ClientDuckDBOrderedRead,
  yield_turn : () -> @js_async.Promise[Unit],
) -> @js_async.Promise[Result[Unit, @client_row_source_host.RowHostIssue]] {
  @js_async.Promise::from_async(() => {
    guard read.finished else {
      return Err(@client_row_source_host.InvalidState)
    }
    while true {
      match
        @client_row_source_host.advance_completed_row_input_cleanup(
          read.companion,
        ) {
        Ok(true) => return Ok(())
        Ok(false) =>
          yield_turn().wait() catch {
            _ => return Err(@client_row_source_host.InvalidState)
          }
        Err(issue) => return Err(issue)
      }
    }
    Ok(())
  })
}
