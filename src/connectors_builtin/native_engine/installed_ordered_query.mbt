///|
/// The aggregate uses one physical row of three cells in the same session.
/// If the requested Take could fill the allowance, preserve the full scan.
fn ordered_validation_remainder(
  bounds : @duckdb_input.PhysicalResultLimits,
  count : Int64,
  width : Int32,
) -> @duckdb_input.PhysicalResultLimits? {
  guard width > 0 &&
    count > 0L &&
    count < bounds.max_rows.to_int64() &&
    bounds.max_cells >= 3 &&
    count <= ((bounds.max_cells - 3) / width).to_int64() else {
    return None
  }
  Some({
    ..bounds,
    max_rows: bounds.max_rows - 1,
    max_cells: bounds.max_cells - 3,
  })
}

///|
/// Probe the physical types before invoking numeric functions. An unsupported
/// schema or table falls back inside this transaction. An invalid witness,
/// a stopped reader or a declined frame can never produce a Take.
async fn InstalledNativeWholeTransport::validated_query(
  self : Self,
  command : @physical.CooperativeSourceCommand,
  source : @source.ResidentSourceConfiguration,
  prepared : @publication.PreparedClientProgram,
  capacity : @local.ClientInstalledWholeSourceCapacity,
  run : @row_source_host.RowRun,
  acquisition : @row_source_host.RowInputAcquisition,
  responses : @local.InstalledWholeSourceResponses,
  current : () -> Bool,
  used : Ref[Int64],
  refusal : Ref[@driver.CooperativeSourceFailure?],
  remaining : Ref[@duckdb_input.PhysicalResultLimits],
) -> Result[ClientDuckDBOrderedRead?, Unit] noraise {
  let limits = @row_source_host.row_input_acquisition_limits(acquisition)
  let bounds = self.bounds.result
  guard @local.installed_ordered_source_shape(prepared) &&
    client_duckdb_order_candidate(
      capacity,
      source.database_schema,
      source.table,
      self.bounds.max_sql_bytes,
      work=None,
    )
    is Some((query, completion)) &&
    ordered_validation_remainder(bounds, query.count, self.width)
    is Some(after_witness) &&
    @duckdb_input.prepare_ordered_validation(
      query,
      bounds.max_rows,
      self.bounds.max_sql_bytes,
      Int32::min(self.max_value_bytes, limits.wire.max_bytes),
      limits.retention.max_work,
    )
    is Some(plan) else {
    return Ok(None)
  }
  let active = fn() {
    current() &&
    @row_source_host.check_native_row_input_original(run, acquisition) is Ok(_)
  }
  let supported = Ref(false)
  if !active() ||
    !receive_installed_duckdb_columns(
      command,
      { sql: plan.fields_sql, parameters: [], max_rows: 1, },
      responses,
      self.width,
      () => (),
      (ticket, fields, _, rows) => {
        guard rows == 0 &&
          @row_source_host.consume_row_run_observation_charge(run, ticket)
          is Ok(_) &&
          @duckdb_input.decode_physical_fields(fields, self.frame) is Ok(header) else {
          return false
        }
        supported.val = plan.matches_fields(header)
        true
      },
    ) ||
    !active() {
    return Err(())
  }
  if !supported.val {
    return Ok(None)
  }
  // The auxiliary witness has its own three fields, independent of the
  // projection width. The installed frame bytes, nodes and rows still apply.
  let aggregate = self.frame.frame_budget().for_width(3)
  let witness = Ref(None)
  if !receive_installed_duckdb_columns(
      command,
      { sql: plan.counts_sql, parameters: [], max_rows: 1, },
      responses,
      3,
      () => (),
      (ticket, fields, columns, rows) => {
        guard @row_source_host.consume_row_run_observation_charge(run, ticket)
          is Ok(_) &&
          @duckdb_input.decode_physical_fields(fields, aggregate) is Ok(header) &&
          @duckdb_input.decode_transport_columns(columns, aggregate)
          is Ok(values) &&
          witness.val is None else {
          return false
        }
        if rows == 0 {
          return true
        }
        guard rows == 1 else { return false }
        match plan.validated_rows(header, values, bounds.max_cells) {
          Err(InvalidWitness) => return false
          observed => witness.val = Some(observed)
        }
        true
      },
    ) ||
    !active() {
    return Err(())
  }
  // A constraint refusal belongs to this Read only after its command
  // returns the complete witness and the original input is still current.
  let n = match witness.val {
    Some(Ok(n)) => n
    Some(Err(InvalidInput)) => {
      refusal.val = Some(OrderedInputRejected)
      return Err(())
    }
    Some(Err(InputRowLimit)) => {
      refusal.val = Some(TransportFailure(Observed(Some("Rows"))))
      return Err(())
    }
    Some(Err(InvalidWitness)) => return Err(())
    None => return Ok(None)
  }
  // The header probe consumed bytes only. This witness consumed one row
  // and three cells, even if the ordered reservation subsequently declines.
  remaining.val = after_witness
  let rows = n.to_int64()
  let slice = Int64::min(query.count, rows - Int64::min(rows, query.offset))
  let cells = rows * self.width.to_int64()
  guard cells <= limits.retention.max_nodes.to_int64() &&
    cells <= limits.retention.max_work.to_int64() &&
    cells <= bounds.max_nodes.to_int64() &&
    used.val < self.bounds.transfer_bytes else {
    return Ok(None)
  }
  let frame_rows = Int64::min(slice, limits.page.max_rows.to_int64())
  let frame_bytes = Int64::min(
    limits.page.max_bytes.to_int64(),
    self.bounds.transfer_bytes - used.val,
  )
  reserve_ordered_read(
    run,
    acquisition,
    query,
    completion,
    slice,
    self.width,
    frame_rows,
    frame_bytes,
    Some((plan, n)),
  ).map_err(_ => ())
}

///|
pub fn InstalledNativeWholeRead::is_ordered_query(self : Self) -> Bool {
  self.ordered is Some(read) && read.validation is Some(_)
}

///|
pub fn InstalledNativeWholeRead::finish_ordered_query(
  self : Self,
  run : @row_source_host.RowRun,
  acquisition : @row_source_host.RowInputAcquisition,
  request : @publication.ClientRequestIdentity,
) -> Result[Unit, @row_source_host.RowHostIssue] {
  guard self.returned &&
    self.failure is None &&
    self.ordered is Some(read) &&
    physical_equal(read.run, run) &&
    physical_equal(read.acquisition, acquisition) &&
    !read.finished &&
    read.physical is Some(_) &&
    read.validation is Some((plan, validated_rows)) &&
    @execution.finish_admitted_output(read.output) is Ok(slice) &&
    @execution.admitted_output_row_count(slice) == read.expected &&
    @publication.client_request_identity_record_wire(request) is Ok(run_wire) &&
    @sha.text_hex(plan.fields_sql) is Ok(fields) &&
    @sha.text_hex(plan.counts_sql) is Ok(validation) &&
    @sha.text_hex(plan.query.result_sql) is Ok(result) else {
    return Err(@row_source_host.InvalidState)
  }
  read.finished = true
  let limits = @row_source_host.row_input_acquisition_limits(acquisition)
  @row_source_host.finish_ordered_row_query(
    run,
    acquisition,
    read.companion,
    {
      fields_cid: "sha256:" + fields,
      validation_cid: "sha256:" + validation,
      result_cid: "sha256:" + result,
      count: plan.query.count,
      offset: plan.query.offset,
      validated_rows: validated_rows.to_int64(),
      transfer_bytes: self.transfer_bytes,
    },
    run_wire,
    @publication.client_request_authority_scope_cid(request),
    live => {
      @duckdb_query.capture_validated_duckdb_query(
        plan,
        @row_source_host.row_input_program(acquisition),
        read.completion,
        slice,
        validated_rows,
        limits.wire,
        limits.retention.max_work,
        @row_source_host.row_input_acquisition_registration(acquisition),
        live,
      )
    },
  )
}
