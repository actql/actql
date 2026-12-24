///|
/// Provisional parameter stream for an exact fixed import. A database must not
/// execute its consumer until full content verification and normal transport,
/// guard/demand and resource admission have succeeded.
struct FixedImportStream {
  owner : FixedImport
  scan : @execution.RetainedProducerScan
  mut rows : Int32
  mut demand : FixedImportDemand?
  mut values_reused : Bool
  mut demand_physical : PhysicalResult?
  mut demand_read_rows : Int32
  // The demand was discharged from reused per-value facts, not scanned.
  mut demand_facts_reused : Bool
}

///|
pub fn reuse_fixed_import_identity(
  stream : FixedImportStream,
  evidence : @execution.RetainedScanReuse,
) -> Bool {
  @execution.reuse_retained_scan_identity(stream.scan, evidence)
}

///|
/// Reuse all value admission while leaving a new comparison demand to a
/// separate, ordered scan of its one required column. Missing evidence preserves
/// the ordinary full scanning path.
pub fn reuse_fixed_import_values(stream : FixedImportStream) -> Bool {
  if stream.rows != 0 {
    return false
  }
  if !@execution.reuse_retained_scan_values(stream.scan) {
    return false
  }
  stream.rows = @execution.fixed_relation_read_row_count(stream.owner.input)
  stream.values_reused = true
  true
}

///|
pub(all) enum FixedImportStreamIssue {
  Content(@execution.CompletedImportIssue)
  Parameter(ValueIssue)
  Demand(NativeDemandIssue)
  Physical(PhysicalResultIssue)
}

///|
pub fn prepare_fixed_import_physical(
  stream : FixedImportStream,
  fields : Array[(String, PhysicalType)],
  limits : PhysicalResultLimits,
  metadata_work : Int32,
) -> Result[PhysicalResult, FixedImportStreamIssue] {
  prepare_physical_result(
    @execution.retained_producer_scan_schema(stream.scan),
    fields,
    limits,
    metadata_work,
  ).map_err(issue => Physical(issue))
}

///|
pub fn verify_fixed_import_chunk(
  stream : FixedImportStream,
  physical : PhysicalResult,
  rows : Int32,
  columns : Array[@decode.Cursor],
) -> Result[Unit, FixedImportStreamIssue] {
  if !physical_equal(
      physical.schema,
      @execution.retained_producer_scan_schema(stream.scan),
    ) {
    @execution.cancel_retained_producer_scan(stream.scan) |> ignore
    return Err(Physical(SchemaMismatch))
  }
  let batch = match admit_physical_chunk(physical, rows, columns) {
    Ok(batch) => batch
    Err(issue) => {
      @execution.cancel_retained_producer_scan(stream.scan) |> ignore
      return Err(Physical(issue))
    }
  }
  if rows == 0 {
    return Ok(())
  }
  // The verifier consumes each row synchronously. Refill one bounded row
  // buffer instead of allocating a fresh array for every resident row.
  let values = Array::makei(@schema.field_count(physical.schema), column => {
    physical_batch_cell(batch, 0, column).unwrap()
  })
  for row in 0..<rows {
    if row > 0 {
      for column in 0..<values.length() {
        values[column] = physical_batch_cell(batch, row, column).unwrap()
      }
    }
    match verify_fixed_import_values(stream, values) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  Ok(())
}

///|
pub fn prepare_fixed_import_stream(
  owner : FixedImport,
  max_rows : Int32,
  values : @execution.ValueLimits,
  wire : @execution.RowWireLimits,
  max_batch_bytes : Int32,
) -> Result[FixedImportStream, FixedImportStreamIssue] {
  guard @execution.fixed_relation_read_completed(owner.input) is Some(input) else {
    return Err(Content(Unavailable))
  }
  @execution.prepare_retained_producer_scan(
    input, max_rows, values, wire, max_batch_bytes,
  )
  .map(scan => FixedImportStream::{
    owner,
    scan,
    rows: 0,
    demand: None,
    values_reused: false,
    demand_physical: None,
    demand_read_rows: 0,
    demand_facts_reused: false,
  })
  .map_err(issue => Content(issue))
}

///|
pub fn append_fixed_import_stream(
  stream : FixedImportStream,
  row : String,
  limits : @execution.RetainedRowDecodeLimits,
  materialize_parameters~ : Bool = true,
) -> Result[Array[PhysicalParameter], FixedImportStreamIssue] {
  let values = match
    @execution.append_retained_producer_scan_wire(stream.scan, row, limits) {
    Ok(values) => values
    Err(issue) => return Err(Content(issue))
  }
  finish_fixed_import_row(stream, values, materialize_parameters)
}

///|
/// Existing resident/column readers can supply checked values without first
/// serializing them as retained row JSON. All content and consumer obligations
/// remain on the same stream; successful verification alone grants no execution.
pub fn verify_fixed_import_values(
  stream : FixedImportStream,
  values : Array[@admitted.CheckedValue],
) -> Result[Unit, FixedImportStreamIssue] {
  let projected = match
    @execution.append_retained_producer_scan_values(stream.scan, values) {
    Ok(projected) => projected
    Err(issue) => return Err(Content(issue))
  }
  finish_fixed_import_row(stream, projected, false).map(_ => ())
}

///|
fn finish_fixed_import_row(
  stream : FixedImportStream,
  values : Array[@admitted.CheckedValue],
  materialize_parameters : Bool,
) -> Result[Array[PhysicalParameter], FixedImportStreamIssue] {
  accumulate_fixed_import_demand(stream, values)
  stream.rows += 1
  if !materialize_parameters {
    // prepare_fixed_import compiled this immutable receiver schema through
    // parameter_type before constructing owner. Direct/resident readers still
    // pass value admission, content verification and per-consumer demand above;
    // repeating schema-only eligibility for every cell discharges no new duty.
    return Ok([])
  }
  let parameters = []
  let schema = @execution.fixed_relation_read_schema(stream.owner.input)
  for column, value in values {
    let field = @schema.field_at(schema, column).unwrap()
    // Use the receiving column's contract exactly as the cell-backed importer
    // does; the stored producer's schema need not use the same field names.
    match
      parameter_from_cell(field.contract, @execution.Captured(value.value)) {
      Ok(parameter) => parameters.push(parameter)
      Err(issue) => {
        @execution.cancel_retained_producer_scan(stream.scan) |> ignore
        return Err(Parameter(issue))
      }
    }
  }
  if stream.owner.ordinal {
    match prepare_physical_ordinal(stream.rows - 1) {
      Ok(parameter) => parameters.push(parameter)
      Err(issue) => {
        @execution.cancel_retained_producer_scan(stream.scan) |> ignore
        return Err(Parameter(issue))
      }
    }
  }
  Ok(parameters)
}

///|
pub fn finish_fixed_import_stream(
  stream : FixedImportStream,
) -> Result[@execution.VerifiedProducerScan, FixedImportStreamIssue] {
  if stream.values_reused &&
    stream.demand is Some(_) &&
    stream.demand_read_rows != stream.rows {
    @execution.cancel_retained_producer_scan(stream.scan) |> ignore
    return Err(Demand(InvalidState))
  }
  let verified = match @execution.finish_retained_producer_scan(stream.scan) {
    Ok(verified) => verified
    Err(issue) => return Err(Content(issue))
  }
  if !fixed_import_scan_matches(stream.owner, verified) {
    return Err(Content(Unavailable))
  }
  if stream.demand is Some(demand) {
    demand.verified = Some(verified)
  }
  Ok(verified)
}

///|
pub fn cancel_fixed_import_stream(stream : FixedImportStream) -> Bool {
  @execution.cancel_retained_producer_scan(stream.scan)
}

///|
pub fn attach_fixed_import_join(
  stream : FixedImportStream,
  join : @execution.FixedJoinStream,
) -> Result[Unit, FixedImportStreamIssue] {
  @execution.attach_retained_join_scan(stream.scan, join).map_err(issue => {
    Content(JoinValidation(issue))
  })
}

///|
/// Input guard accounting runs on the exact decoded rows used for physical
/// parameters, under the same measurement session as the eventual output.
pub fn attach_fixed_import_measurement(
  stream : FixedImportStream,
  measurement : @execution.FixedProducerMeasurement,
) -> Result[Unit, FixedImportStreamIssue] {
  @execution.attach_retained_producer_measurement(measurement, stream.scan).map_err(issue => {
      Content(InputGuard(issue))
    },
  )
}

///|
fn fixed_import_scan_matches(
  owner : FixedImport,
  verified : @execution.VerifiedProducerScan,
) -> Bool {
  @execution.fixed_relation_read_completed(owner.input) is Some(input) &&
  @execution.verified_producer_scan_matches(verified, input)
}
