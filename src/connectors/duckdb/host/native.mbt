///|
/// Trusted Host-owned orchestration. No fixed Program, catalog or test exports
/// belong here. The Node assembly supplies only its private transport verifier.
struct NativeHostRun {
  issuer : @duckdb_query.DuckDBNativeIssuer
  requirement : @planning.QueryRequirement
  capability_contract_cid : String
  attempt : @duckdb_query.DuckDBNativeAttempt
  scan : @duckdb.NativeScan
  mut port : @duckdb.NativeReceiptPort?
  mut observation : @duckdb_query.DuckDBNativeObservation?
  mut closed : Bool
}

///|
pub(all) enum NativeHostIssue {
  InvalidState
  Evidence(@duckdb_query.DuckDBEvidenceIssue)
  Attempt(@duckdb_query.DuckDBNativeAttemptIssue)
  Completion(@execution.TrustedOutputIssue)
  Binding(@execution.ProducerBindingIssue)
}

///|
/// Trusted bootstrap, not ordinary Connector registration. The standard Node
/// entry must install its settlement verifier without a Program-level override.
pub fn start_native_host(
  contract : @planning.QueryEvidenceContracts,
  requirement : @planning.QueryRequirement,
  choice : @planning.AcquisitionChoice[@planning.QueryRequirement],
  candidate : @planning.PreparedAcquisition[
    @planning.QueryRequirement,
    @duckdb_query.DuckDBNativePreparation,
  ],
  nonce : String,
  max_nonce_chars : Int32,
  physical : @duckdb.PhysicalResultLimits,
  metadata_work : Int32,
  measurement : @execution.FixedInputGuardMeasureLimits,
  verify_transport : (@duckdb_query.DuckDBNativeAttempt) -> Bool,
) -> Result[NativeHostRun, NativeHostIssue] {
  let issuer = match
    @duckdb_query.prepare_duckdb_native_issuer(
      contract, requirement, nonce, max_nonce_chars, verify_transport,
    ) {
    Ok(issuer) => issuer
    Err(issue) => return Err(Evidence(issue))
  }
  let attempt = match
    @duckdb_query.prepare_issued_duckdb_native_attempt(
      issuer, choice, candidate, physical, metadata_work, measurement,
    ) {
    Ok(attempt) => attempt
    Err(issue) => {
      @duckdb_query.close_duckdb_native_issuer(issuer)
      return Err(Evidence(issue))
    }
  }
  Ok({
    issuer,
    requirement,
    capability_contract_cid: @planning.query_evidence_contract_identity(),
    attempt,
    scan: @duckdb_query.duckdb_native_preparation_scan(
      @duckdb_query.duckdb_native_attempt_preparation(attempt),
    ),
    port: None,
    observation: None,
    closed: false,
  })
}

///|
pub fn native_host_attempt(
  run : NativeHostRun,
) -> @duckdb_query.DuckDBNativeAttempt {
  run.attempt
}

///|
pub fn native_host_scan(run : NativeHostRun) -> @duckdb.NativeScan {
  run.scan
}

///|
pub(all) enum NativeSourceStatementKind {
  Metadata
  Rows
}

///|
/// One statement from the selected read plan. Only the physical driver
/// prepares, binds and executes it.
pub(all) struct NativeSourceStatement {
  sql : String
  parameters : FixedArray[@duckdb.PhysicalParameter]
  max_rows : Int32
}

///|
pub fn native_host_source_statement(
  run : NativeHostRun,
  kind : NativeSourceStatementKind,
  limits : NativeHostLimits,
) -> Result[NativeSourceStatement, NativeHostIssue] {
  if !can_receive(run) {
    return Err(InvalidState)
  }
  let scan = native_host_scan(run)
  match kind {
    Metadata => {
      guard @duckdb.native_scan_metadata_parameter(scan, 0) is Some(schema) &&
        @duckdb.native_scan_metadata_parameter(scan, 1) is Some(table) else {
        return Err(InvalidState)
      }
      Ok({
        sql: @duckdb.native_scan_metadata_sql(scan),
        parameters: [schema, table],
        max_rows: 1,
      })
    }
    Rows => {
      let query = @duckdb.native_scan_query(scan)
      Ok({
        sql: @duckdb.native_query_sql(query),
        parameters: [@duckdb.native_query_parameter(query)],
        max_rows: limits.physical.max_rows,
      })
    }
  }
}

///|
pub fn abort_native_host(run : NativeHostRun) -> Unit {
  if run.observation is None {
    @duckdb_query.abort_duckdb_native_attempt(run.attempt)
  }
  run.port = None
}

///|
pub fn close_native_host(run : NativeHostRun) -> Unit {
  if run.closed {
    return
  }
  abort_native_host(run)
  @duckdb_query.close_duckdb_native_issuer(run.issuer)
  run.closed = true
}

///|
fn can_receive(run : NativeHostRun) -> Bool {
  !run.closed && run.observation is None
}

///|
pub fn native_host_metadata(
  run : NativeHostRun,
  rows : Int32,
  fields : Array[(String, @duckdb.PhysicalType)],
  columns : Array[@decode.Cursor],
) -> Result[Unit, NativeHostIssue] {
  if !can_receive(run) {
    return Err(InvalidState)
  }
  @duckdb_query.admit_duckdb_native_metadata(run.attempt, rows, fields, columns).map_err(issue => {
      Attempt(issue)
    },
  )
}

///|
pub fn begin_native_host_receipt(
  run : NativeHostRun,
  fields : Array[(String, @duckdb.PhysicalType)],
) -> Result[Unit, NativeHostIssue] {
  if !can_receive(run) {
    return Err(InvalidState)
  }
  if run.port is Some(_) {
    abort_native_host(run)
    return Err(InvalidState)
  }
  match @duckdb_query.begin_duckdb_native_receipt(run.attempt, fields) {
    Ok(port) => {
      run.port = Some(port)
      Ok(())
    }
    Err(issue) => Err(Attempt(issue))
  }
}

///|
pub fn accept_native_host_chunk(
  run : NativeHostRun,
  rows : Int32,
  columns : Array[@decode.Cursor],
) -> Result[Unit, NativeHostIssue] {
  if !can_receive(run) {
    return Err(InvalidState)
  }
  guard run.port is Some(port) else {
    abort_native_host(run)
    return Err(InvalidState)
  }
  @duckdb_query.accept_duckdb_native_chunk(run.attempt, port, rows, columns).map_err(issue => {
      Attempt(issue)
    },
  )
}

///|
pub fn finish_native_host_receipt(
  run : NativeHostRun,
) -> Result[Unit, NativeHostIssue] {
  if !can_receive(run) {
    return Err(InvalidState)
  }
  guard run.port is Some(port) else {
    abort_native_host(run)
    return Err(InvalidState)
  }
  run.port = None
  @duckdb_query.finish_duckdb_native_receipt(run.attempt, port).map_err(issue => {
    Attempt(issue)
  })
}

///|
pub fn complete_native_host(
  run : NativeHostRun,
  limits : @duckdb_query.DuckDBNativeCompletionLimits,
) -> Result[@duckdb_query.DuckDBNativeObservation, NativeHostIssue] {
  if run.closed {
    return Err(InvalidState)
  }
  match
    @duckdb_query.complete_duckdb_native_capture(
      run.issuer,
      run.attempt,
      limits,
    ) {
    Ok(observation) => {
      run.observation = Some(observation)
      Ok(observation)
    }
    Err(issue) => Err(Evidence(issue))
  }
}

///|
pub fn verify_native_host(
  run : NativeHostRun,
  observation : @duckdb_query.DuckDBNativeObservation,
) -> Bool {
  !run.closed &&
  @duckdb_query.verify_duckdb_native_observation(
    run.issuer,
    run.attempt,
    observation,
  )
  is Ok(_)
}

///|
pub fn native_host_output(
  run : NativeHostRun,
  observation : @duckdb_query.DuckDBNativeObservation,
  max_rows : Int32,
  retention : @execution.ValueLimits,
) -> Result[@duckdb_query.DuckDBNativeOutput, NativeHostIssue] {
  if run.closed {
    return Err(InvalidState)
  }
  @duckdb_query.materialize_duckdb_native_output(
    run.issuer,
    run.attempt,
    observation,
    max_rows,
    retention,
  ).map_err(issue => Evidence(issue))
}

///|
pub fn native_host_retained_output(
  run : NativeHostRun,
  observation : @duckdb_query.DuckDBNativeObservation,
  max_entries : Int32,
  max_name_bytes : Int32,
) -> Result[@execution.CompletedOutput, NativeHostIssue] {
  if run.closed {
    return Err(InvalidState)
  }
  @duckdb_query.complete_duckdb_native_retained_output(
    run.issuer,
    run.attempt,
    observation,
    max_entries,
    max_name_bytes,
  ).map_err(issue => Completion(issue))
}

///|
pub fn native_host_retained_source(
  run : NativeHostRun,
  observation : @duckdb_query.DuckDBNativeObservation,
  max_entries : Int32,
  max_name_bytes : Int32,
) -> Result[@query.CapturedInputSource, @query.CapturedSourceIssue] {
  if run.closed {
    return Err(Unavailable)
  }
  @duckdb_query.native_retained_captured_source(
    run.issuer,
    run.attempt,
    observation,
    max_entries,
    max_name_bytes,
  )
}

///|
pub fn bind_native_host_input(
  run : NativeHostRun,
  observation : @duckdb_query.DuckDBNativeObservation,
  receiver : @lower.BoundPrepared,
  input_index : Int32,
  max_rows : Int32,
  retention : @execution.ValueLimits,
  max_entries : Int32,
  max_name_bytes : Int32,
) -> Result[@execution.BoundProducerInput, NativeHostIssue] {
  let retained = match
    native_host_output(run, observation, max_rows, retention) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let completed = match
    @duckdb_query.complete_duckdb_native_output(
      retained, max_entries, max_name_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Completion(issue))
  }
  @execution.bind_completed_input(
    receiver,
    input_index,
    @duckdb.native_query_owner(@duckdb.native_scan_query(run.scan)),
    completed,
  ).map_err(issue => Binding(issue))
}
