///|
pub(all) enum DuckDBNativeAttemptIssue {
  ForeignChoice
  InvalidState
  Receiving(@duckdb.NativeReceivingIssue)
  Demand(@duckdb.NativeDemandIssue)
  Receipts(@duckdb.NativeReceiptIdentityIssue)
}

///|
priv enum DuckDBNativeState {
  Receiving
  Settled
  Measured(DuckDBNativeMeasurement)
  EvidenceIssued(DuckDBNativeRecords)
  Captured(DuckDBNativeObservation)
  Failed
}

///|
/// One selected physical attempt. The native receiver implements metadata,
/// receipt ordering, full-column admission and common acquisition guards.
/// This lifecycle cannot manufacture execution records or engine completion.
struct DuckDBNativeAttempt {
  preparation : DuckDBNativePreparation
  authority : DuckDBNativeAuthority?
  receiver : @duckdb.NativeReceiving
  mut state : DuckDBNativeState
  mut streaming_output : Bool
  mut retained_material : @execution.RetainedOutputMaterial?
}

///|
struct DuckDBNativeMeasurement {
  // The receiver is freshly created for the selected attempt. Retain its
  // original inputs, not the mutable attempt that retains this measurement.
  preparation : DuckDBNativePreparation
  authority : DuckDBNativeAuthority?
  receiver : @duckdb.NativeReceiving
  demand : @duckdb.NativeDemandMeasurement
  receipts : @duckdb.NativeReceiptIdentities
}

///|
pub fn prepare_duckdb_native_attempt(
  choice : @planning.AcquisitionChoice[@planning.QueryRequirement],
  candidate : @planning.PreparedAcquisition[
    @planning.QueryRequirement,
    DuckDBNativePreparation,
  ],
  physical : @duckdb.PhysicalResultLimits,
  max_metadata_work : Int32,
  measurement : @execution.FixedInputGuardMeasureLimits,
) -> Result[DuckDBNativeAttempt, DuckDBNativeAttemptIssue] {
  guard @planning.acquisition_choice_payload(choice, candidate)
    is Some(preparation) else {
    return Err(ForeignChoice)
  }
  if !@duckdb.native_root_guard_matches(
      preparation.root,
      @duckdb.native_scan_query(preparation.scan),
      @planning.query_requirement_guards(preparation.requirement).max_value_bytes,
    ) {
    return Err(InvalidState)
  }
  @duckdb.prepare_native_receiving(
    preparation.scan,
    physical,
    max_metadata_work,
    {
      max_value_bytes: @planning.query_requirement_guards(
        preparation.requirement,
      ).max_value_bytes,
      max_output_rows: @planning.query_requirement_guards(
        preparation.requirement,
      ).max_rows,
    },
    measurement,
  )
  .map_err(issue => DuckDBNativeAttemptIssue::Receiving(issue))
  .map(receiver => {
    preparation,
    authority: None,
    receiver,
    state: Receiving,
    streaming_output: false,
    retained_material: None,
  })
}

///|
pub fn duckdb_native_attempt_preparation(
  attempt : DuckDBNativeAttempt,
) -> DuckDBNativePreparation {
  attempt.preparation
}

///|
/// Configure data-side validation accounting before receipt work. This changes
/// physical retention only; the issuer still checks exact transport and proofs.
pub fn stream_duckdb_native_validation(
  attempt : DuckDBNativeAttempt,
  wire : @execution.RowWireLimits,
  demand : @execution.FixedInputGuardMeasureLimits,
  max_chunk_rows : Int32,
) -> Result[Unit, DuckDBNativeAttemptIssue] {
  if !(attempt.state is Receiving) {
    return Err(InvalidState)
  }
  @duckdb.stream_native_validation(
    attempt.receiver,
    wire,
    demand,
    max_chunk_rows,
  ).map_err(issue => Receiving(issue))
}

///|
pub fn abort_duckdb_native_attempt(attempt : DuckDBNativeAttempt) -> Unit {
  if attempt.state is Captured(_) {
    return
  }
  @duckdb.abort_native_receiving(attempt.receiver)
  attempt.retained_material = None
  attempt.state = Failed
}

///|
fn[T] native_attempt_receive(
  attempt : DuckDBNativeAttempt,
  action : () -> Result[T, @duckdb.NativeReceivingIssue],
) -> Result[T, DuckDBNativeAttemptIssue] {
  if !(attempt.state is Receiving) {
    abort_duckdb_native_attempt(attempt)
    return Err(InvalidState)
  }
  match action() {
    Ok(value) => Ok(value)
    Err(issue) => {
      abort_duckdb_native_attempt(attempt)
      Err(Receiving(issue))
    }
  }
}

///|
pub fn admit_duckdb_native_metadata(
  attempt : DuckDBNativeAttempt,
  rows : Int32,
  fields : Array[(String, @duckdb.PhysicalType)],
  columns : Array[@decode.Cursor],
) -> Result[Unit, DuckDBNativeAttemptIssue] {
  native_attempt_receive(attempt, () => {
    @duckdb.admit_native_table_metadata(attempt.receiver, rows, fields, columns)
  })
}

///|
pub fn begin_duckdb_native_receipt(
  attempt : DuckDBNativeAttempt,
  role : @duckdb.NativeReceiptRole,
  fields : Array[(String, @duckdb.PhysicalType)],
) -> Result[@duckdb.NativeReceiptPort, DuckDBNativeAttemptIssue] {
  native_attempt_receive(attempt, () => {
    @duckdb.begin_native_receipt(attempt.receiver, role, fields)
  })
}

///|
pub fn accept_duckdb_native_chunk(
  attempt : DuckDBNativeAttempt,
  port : @duckdb.NativeReceiptPort,
  rows : Int32,
  columns : Array[@decode.Cursor],
) -> Result[Unit, DuckDBNativeAttemptIssue] {
  native_attempt_receive(attempt, () => {
    @duckdb.accept_native_receipt_chunk(attempt.receiver, port, rows, columns)
  })
}

///|
pub fn finish_duckdb_native_receipt(
  attempt : DuckDBNativeAttempt,
  port : @duckdb.NativeReceiptPort,
) -> Result[Unit, DuckDBNativeAttemptIssue] {
  native_attempt_receive(attempt, () => {
    @duckdb.finish_native_receipt(attempt.receiver, port)
  })
}

///|
/// Trusted Host acknowledgement after real read transaction and cleanup settle.
/// A later issuer must independently verify exact live transport provenance;
/// calling this operation alone is not that proof.
pub fn settle_duckdb_native_transport(
  attempt : DuckDBNativeAttempt,
) -> Result[Unit, DuckDBNativeAttemptIssue] {
  if !(attempt.state is Receiving) ||
    !@duckdb.native_receiving_has_both(attempt.receiver) {
    abort_duckdb_native_attempt(attempt)
    return Err(InvalidState)
  }
  attempt.state = Settled
  Ok(())
}

///|
/// Exact demanded-value and retained-receipt accounting, with no Local predicate
/// replay. Separate physical allowances do not waive common acquisition guards.
pub fn measure_duckdb_native_attempt(
  attempt : DuckDBNativeAttempt,
  demand_limits : @execution.FixedInputGuardMeasureLimits,
  wire_limits : @execution.RowWireLimits,
  max_received_rows : Int32,
  max_received_bytes : Int32,
) -> Result[DuckDBNativeMeasurement, DuckDBNativeAttemptIssue] {
  if !(attempt.state is Settled) {
    abort_duckdb_native_attempt(attempt)
    return Err(InvalidState)
  }
  let demand = match
    @duckdb.measure_native_demand(attempt.receiver, demand_limits) {
    Ok(value) => value
    Err(issue) => {
      abort_duckdb_native_attempt(attempt)
      return Err(Demand(issue))
    }
  }
  let receipts = match
    @duckdb.identify_native_receipts(
      attempt.receiver,
      wire_limits,
      max_received_rows,
      max_received_bytes,
    ) {
    Ok(value) => value
    Err(issue) => {
      abort_duckdb_native_attempt(attempt)
      return Err(Receipts(issue))
    }
  }
  let result = {
    preparation: attempt.preparation,
    authority: attempt.authority,
    receiver: attempt.receiver,
    demand,
    receipts,
  }
  attempt.state = Measured(result)
  Ok(result)
}

///|
pub fn duckdb_native_measurement_matches(
  measurement : DuckDBNativeMeasurement,
  attempt : DuckDBNativeAttempt,
) -> Bool {
  let issued = match attempt.state {
    Measured(value) => value
    EvidenceIssued(value) => value.measurement
    Captured(value) => value.records.measurement
    _ => return false
  }
  let same_authority = match (measurement.authority, attempt.authority) {
    (None, None) => true
    (Some(original), Some(actual)) => physical_equal(original, actual)
    _ => false
  }
  physical_equal(measurement.preparation, attempt.preparation) &&
  physical_equal(measurement.receiver, attempt.receiver) &&
  same_authority &&
  physical_equal(issued, measurement) &&
  @duckdb.native_demand_matches(measurement.demand, attempt.receiver) &&
  @duckdb.native_receipts_match(measurement.receipts, attempt.receiver)
}

///|
pub fn duckdb_native_measured_demand(
  measurement : DuckDBNativeMeasurement,
) -> @duckdb.NativeDemandUsage {
  @duckdb.native_demand_usage(measurement.demand)
}

///|
pub fn duckdb_native_measured_receipt(
  measurement : DuckDBNativeMeasurement,
  role : @duckdb.NativeReceiptRole,
) -> (String, Int32, Int32, Int32) {
  @duckdb.native_receipt_digest(measurement.receipts, role)
}
