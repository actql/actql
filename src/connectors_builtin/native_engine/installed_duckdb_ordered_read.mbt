///|
/// The validated ordered response of the existing Source transaction. Its
/// admitted output stays with the original RowRun through reclamation.
pub struct ClientDuckDBOrderedRead {
  priv run : @row_source_host.RowRun
  priv companion : @row_source_host.RowInputCompanion
  priv acquisition : @row_source_host.RowInputAcquisition
  priv query : @duckdb_input.NativeSourceOrder
  priv completion : @execution.CompletionPreparation
  priv output : @execution.AdmittedOutput
  priv expected : Int32
  priv cells : Int32
  priv mut physical : @duckdb_input.PhysicalResult?
  priv mut finished : Bool
  priv validation : (@duckdb_input.OrderedValidation, Int32)
}

///|
/// One checked candidate for this original Source and transport.
priv struct ClientDuckDBOrderCandidate {
  acquisition : @row_source_host.RowInputAcquisition
  query : @duckdb_input.NativeSourceOrder
  completion : @execution.CompletionPreparation
}

///|
priv enum ClientDuckDBOrderPlan {
  WholeSource(InstalledNativeWholeFallback)
  OrderedSource(ClientDuckDBOrderCandidate)
}

///|
/// Compile the bound candidate for the existing Read and SQL transport.
fn client_duckdb_order_candidate(
  capacity : @local.ClientInstalledWholeSourceCapacity,
  decision : @strategy_view.SourceDecision,
  database_schema : String,
  table : String,
  sql_bytes : Int32,
) -> Result[ClientDuckDBOrderPlan, @planning.QueryPlanningIssue] {
  let steps = decision.pushdown_steps()
  guard decision.delivery is @strategy_view.OrderedCandidate(candidate) else {
    return Ok(
      WholeSource(
        match @local.installed_whole_order_stopping_reason(decision) {
          Some(reason) => OrderedFallback(steps, reason)
          None => NoOrderedCandidate
        },
      ),
    )
  }
  let refusal = reason => {
    Ok(WholeSource(OrderedFallback(steps, ResidualReason(reason))))
  }
  let source = @local.installed_whole_source_original(capacity)
  let acquisition = @local.installed_whole_source_acquisition(capacity)
  let limits = @row_source_host.row_input_acquisition_limits(acquisition)
  let schema = @row_source_host.row_input_acquisition_schema(acquisition)
  let width = @schema.field_count(schema)
  if width > limits.wire.max_columns {
    return refusal(ImplementationUnavailable)
  }
  guard @schema.all_fields_required(schema) && width > 0 else {
    return refusal(SemanticMismatch)
  }
  // The bounded output quote covers immediate scalar cells only.
  for index in 0..<width {
    match
      @schema.field_contract(@schema.field_at(schema, index).unwrap()).shape {
      @contract.Number | @contract.Boolean => ()
      _ => return refusal(SemanticMismatch)
    }
  }
  let order = match
    @duckdb_input.prepare_checked_native_source_order(
      source,
      @row_source_host.row_input_bound_owner(acquisition),
      candidate.take,
      steps,
      {
        max_entries: limits.retention.max_work,
        max_sql_bytes: sql_bytes,
        expressions: {
          max_nodes: limits.retention.max_nodes,
          max_work: limits.retention.max_work,
          max_depth: limits.retention.max_depth,
          max_literal_nodes: limits.retention.max_nodes,
          max_literal_text_bytes: limits.retention.max_text_bytes,
        },
      },
    ).bind(order => order.render(database_schema, table)) {
    Ok(value) => value
    Err(Planning(issue)) => return Err(issue)
    Err(Limit | InvalidLimits) => return refusal(ImplementationUnavailable)
    Err(_) => return refusal(SemanticMismatch)
  }
  guard @row_source_host.row_input_ordered_output_context(
      acquisition,
      candidate.take.output_step,
    )
    is Ok(completion) else {
    return refusal(SemanticMismatch)
  }
  Ok(OrderedSource({ acquisition, query: order, completion, }))
}

///|
fn reserve_ordered_read(
  run : @row_source_host.RowRun,
  acquisition : @row_source_host.RowInputAcquisition,
  query : @duckdb_input.NativeSourceOrder,
  completion : @execution.CompletionPreparation,
  slice : Int64,
  width : Int32,
  frame_rows : Int64,
  frame_bytes : Int64,
  validation : (@duckdb_input.OrderedValidation, Int32),
) -> Result[InstalledNativeWholeSelection, @row_source_host.RowHostIssue] {
  let owner = @row_source_host.row_input_bound_owner(acquisition)
  let limits = @row_source_host.row_input_acquisition_limits(acquisition)
  let frame_cells = frame_rows * width.to_int64()
  let cells = slice * width.to_int64()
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
    return Err(Physical(ExecutionLimit))
  }
  let retained = Ref(None)
  let companion = match
    @row_source_host.reserve_row_input_companion(run, acquisition, quote, () => {
      match retained.val {
        None => true
        Some(output) => {
          if !@execution.finish_admitted_output_reclamation(output) {
            return false
          }
          retained.val = None
          true
        }
      }
    }) {
    Ok(value) => value
    Err(issue) if issue.is_memory_limit() =>
      return Ok(
        WholeInput(
          OrderedFallback(
            query.pushdown_steps,
            @local.OrderedCompanionCapacity(issue),
          ),
        ),
      )
    Err(issue) => return Err(issue)
  }
  let output = match
    @execution.prepare_bounded_admitted_output(
      owner,
      @pipeline.Step(query.output_step),
      slice.to_int(),
      limits.retention,
    ) {
    Ok(value) => value
    Err(_) => return Err(@row_source_host.InvalidSpecification)
  }
  retained.val = Some(output)
  Ok(
    OrderedInput({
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
      validation,
    }),
  )
}

///|
pub fn installed_duckdb_ordered_statement(
  read : ClientDuckDBOrderedRead,
) -> String {
  read.query.result_sql
}

///|
pub fn accept_installed_duckdb_ordered_page(
  read : ClientDuckDBOrderedRead,
  charge : @row_source_host.RowPageCharge,
  fields_wire : String,
  columns_wire : String,
  rows : Int32,
) -> Result[Unit, @row_source_host.RowHostIssue] {
  guard !read.finished &&
    @row_source_host.row_input_companion_current(read.companion) else {
    return Err(@row_source_host.InvalidState)
  }
  match @row_source_host.consume_row_run_observation_charge(read.run, charge) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let limits = @row_source_host.row_input_acquisition_limits(read.acquisition)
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
        read.validation.0.matches_fields(fields) &&
        @duckdb_input.prepare_physical_result(
          @row_source_host.row_input_acquisition_schema(read.acquisition),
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
        return Err(@row_source_host.InvalidSpecification)
      }
      read.physical = Some(value)
      value
    }
  }
  guard @duckdb_input.decode_transport_columns(columns_wire, transport)
    is Ok(columns) &&
    @duckdb_input.admit_physical_chunk(physical, rows, columns) is Ok(batch) else {
    return Err(@row_source_host.InvalidSpecification)
  }
  let selected = read.query.output_columns
  for row in 0..<rows {
    if @execution.append_admitted_output_cells(read.output, selected.length(), column => {
        @duckdb_input.physical_batch_cell(batch, row, selected[column])
      })
      is Err(_) {
      return Err(@row_source_host.InvalidSpecification)
    }
  }
  Ok(())
}

///|
/// Admit one charged column frame against the exact bound whole-source Read.
pub fn accept_installed_duckdb_whole_source_page(
  run : @row_source_host.RowRun,
  acquisition : @row_source_host.RowInputAcquisition,
  charge : @row_source_host.RowPageCharge,
  fields_wire : String,
  columns_wire : String,
  rows : Int32,
) -> Result[Int32, @row_source_host.RowHostIssue] {
  match @row_source_host.check_native_row_input_original(run, acquisition) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let limits = @row_source_host.row_input_acquisition_limits(acquisition)
  let schema = @row_source_host.row_input_acquisition_schema(acquisition)
  let width = @schema.field_count(schema)
  if rows < 0 ||
    rows > limits.page.max_rows ||
    width <= 0 ||
    rows > 2147483647 / width {
    return Err(@row_source_host.InvalidSpecification)
  }
  let transport : @duckdb_input.TransportColumnLimits = {
    max_bytes: limits.page.max_bytes,
    max_nodes: limits.page.max_nodes,
    max_columns: limits.wire.max_columns,
    max_rows: limits.page.max_rows,
    max_text_bytes: limits.retention.max_text_bytes,
  }
  let fields = match
    @duckdb_input.decode_physical_fields(fields_wire, transport) {
    Ok(value) => value
    Err(_) => return Err(@row_source_host.InvalidSpecification)
  }
  let columns = match
    @duckdb_input.decode_transport_columns(columns_wire, transport) {
    Ok(value) => value
    Err(_) => return Err(@row_source_host.InvalidSpecification)
  }
  if fields.length() != width || columns.length() != width {
    return Err(@row_source_host.InvalidSpecification)
  }
  let mappings = []
  for index in 0..<width {
    let field = @schema.field_at(schema, index).unwrap()
    if fields[index].0 != @schema.field_reference_name(field) ||
      @decode.array_length(columns[index]) != Some(rows) {
      return Err(@row_source_host.InvalidSpecification)
    }
    match
      @duckdb_input.prepare_value_mapping(
        fields[index].1,
        @schema.field_contract(field),
      ) {
      Ok(value) => mappings.push(value)
      Err(_) => return Err(@row_source_host.InvalidSpecification)
    }
  }
  let values = []
  for row in 0..<rows {
    let cells = []
    for column in 0..<width {
      match
        @duckdb_input.admit_physical_value(
          mappings[column],
          @decode.element_at(columns[column], row).unwrap(),
          {
            max_nodes: limits.retention.max_nodes,
            max_depth: limits.retention.max_depth,
            max_text_bytes: limits.retention.max_text_bytes,
          },
        ) {
        Ok(value) => cells.push(value)
        Err(_) => return Err(@row_source_host.InvalidSpecification)
      }
    }
    values.push(cells)
  }
  @row_source_host.accept_charged_row_run_values(
    run,
    charge,
    fields.map(value => value.0),
    values,
  )
}
