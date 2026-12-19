///|
/// The native acquisition runner uses the same portable Host attempt and
/// Connector admission as the Node Host. Runtime errors report only physical
/// observations and cannot issue completion evidence themselves.
pub(all) enum NativeAcquisitionExecutionIssue {
  RuntimeState
  InvalidLimits
  ParameterCount
  MetadataShape
  Runtime(@native_duckdb.NativeDuckDBIssue)
  Parameter(NativeParameterBindingIssue)
  Fields(@duckdb.PhysicalFieldsIssue)
  Columns(@duckdb.TransportColumnIssue)
  Host(@duckdb_host.NativeHostIssue)
}

///|
/// A failed physical acquisition preserves a rollback observation separately
/// from the primary failure. A failed rollback never becomes proof that source
/// access stopped.
pub(all) struct NativeAcquisitionFailure {
  primary : NativeAcquisitionExecutionIssue
  rollback : @native_duckdb.NativeDuckDBIssue?
}

///|
fn prepare_native_query(
  database : @native_duckdb.Database,
  statement : @duckdb_host.NativeSourceStatement,
  limits : @duckdb.TransportColumnLimits,
) -> Result[(@native_duckdb.Query, String), NativeAcquisitionExecutionIssue] {
  if statement.max_rows < 0 ||
    limits.max_columns < 0 ||
    limits.max_rows < 1 ||
    limits.max_bytes < 1 {
    return Err(InvalidLimits)
  }
  let query = match
    database.prepare_stream_query(
      statement.sql,
      limits.max_columns,
      statement.max_rows.to_int64(),
      limits.max_rows,
      limits.max_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Runtime(issue))
  }
  if query.parameter_count() != statement.parameters.length() {
    query.close() |> ignore
    return Err(ParameterCount)
  }
  for index, parameter in statement.parameters {
    match bind_native_parameter(query, index, parameter) {
      Ok(_) => ()
      Err(issue) => {
        query.close() |> ignore
        return Err(Parameter(issue))
      }
    }
  }
  match query.execute() {
    Ok(_) => ()
    Err(issue) => {
      query.close() |> ignore
      return Err(Runtime(issue))
    }
  }
  match query.fields_json() {
    Ok(text) => Ok((query, text))
    Err(issue) => {
      query.close() |> ignore
      Err(Runtime(issue))
    }
  }
}

///|
fn[E] execute_native_source_receipts(
  database : @native_duckdb.Database,
  owner : SourceReceiptOwner,
  authorize : () -> Result[Unit, E],
  refusal : (SourceReceiptIssue) -> E,
) -> Result[Unit, E] {
  for kind in source_receipt_order {
    match authorize() {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    let (statement, receiver) = match owner.prepare(kind) {
      Ok(value) => value
      Err(issue) => return Err(refusal(issue))
    }
    match execute_native_source_receipt(database, statement, receiver) {
      Ok(_) => ()
      Err(issue) => return Err(refusal(issue))
    }
  }
  Ok(())
}

///|
fn execute_native_source_receipt(
  database : @native_duckdb.Database,
  statement : @duckdb_host.NativeSourceStatement,
  receiver : SourceReceiver,
) -> Result[Unit, SourceReceiptIssue] {
  stream_native_source_statement(
    database,
    statement,
    receiver.transport,
    text => receiver.begin(text),
    (rows, text) => receiver.accept(rows, text),
    issue => NativeRead(issue),
    issue => {
      if receiver.kind is Metadata && receiver.metadata_consumed {
        NativeRead(MetadataShape)
      } else {
        NativeRead(Runtime(issue))
      }
    },
  ).bind(_ => receiver.finish())
}

///|
fn[E] stream_native_source_statement(
  database : @native_duckdb.Database,
  statement : @duckdb_host.NativeSourceStatement,
  limits : @duckdb.TransportColumnLimits,
  fields : (String) -> Result[Unit, E],
  receive : (Int32, String) -> Result[Unit, E],
  prepare_error : (NativeAcquisitionExecutionIssue) -> E,
  read_error : (@native_duckdb.NativeDuckDBIssue) -> E,
) -> Result[Unit, E] {
  let (query, header) = match
    prepare_native_query(database, statement, limits) {
    Ok(value) => value
    Err(issue) => return Err(prepare_error(issue))
  }
  defer query.close() |> ignore
  if fields(header) is Err(issue) {
    return Err(issue)
  }
  while true {
    match query.next() {
      Ok(Some(chunk)) =>
        if receive(chunk.row_count, chunk.columns_json) is Err(issue) {
          return Err(issue)
        }
      Ok(None) => break
      Err(issue) => return Err(read_error(issue))
    }
  }
  Ok(())
}

///|
fn[E] settle_native_source_read(
  database : @native_duckdb.Database,
  read : () -> Result[Unit, E],
  transport_error : (@native_duckdb.NativeDuckDBIssue) -> E,
) -> Result[Unit, (E, @native_duckdb.NativeDuckDBIssue?)] {
  let result = read().bind(_ => {
    database.commit_transaction().map_err(transport_error)
  })
  match result {
    Ok(_) => Ok(())
    Err(issue) => {
      let rollback = match database.rollback_transaction() {
        Ok(_) => None
        Err(cleanup) => Some(cleanup)
      }
      Err((issue, rollback))
    }
  }
}

///|
/// Execute the metadata and row commands required by one admitted native
/// acquisition and commit through the portable Host's exact issuer. The
/// caller retains the database and Host run for output binding and cleanup.
fn execute_native_acquisition(
  run : @duckdb_host.NativeHostRun,
  database : @native_duckdb.Database,
  limits : @duckdb_host.NativeHostLimits,
  confirm_settlement : () -> Unit,
) -> Result[@duckdb_query.DuckDBNativeObservation, NativeAcquisitionFailure] {
  match database.begin_transaction() {
    Err(issue) => return Err({ primary: Runtime(issue), rollback: None, })
    Ok(_) => ()
  }
  let result = settle_native_source_read(
    database,
    () => {
      execute_native_source_receipts(
        database,
        Native(run, limits),
        () => Ok(()),
        source_receipt_native_failure,
      )
    },
    issue => Runtime(issue),
  )
  match result {
    Err((issue, rollback)) => {
      @duckdb_host.abort_native_host(run)
      Err({ primary: issue, rollback, })
    }
    Ok(_) => {
      confirm_settlement()
      match @duckdb_host.complete_native_host(run, limits.completion) {
        Ok(value) => Ok(value)
        Err(issue) => {
          @duckdb_host.abort_native_host(run)
          Err({ primary: Host(issue), rollback: None, })
        }
      }
    }
  }
}

///|
priv struct NativeRuntimeAuthority {
  mut settled : @duckdb_query.DuckDBNativeAttempt?
  mut live : Bool
}

///|
/// Standard native ownership of one admitted Host attempt and one DuckDB
/// connection. The verifier is private to this runtime and cannot be replaced
/// by a caller callback.
struct NativeAcquisitionRuntime {
  host : @duckdb_host.NativeHostRun
  database : @native_duckdb.Database
  limits : @duckdb_host.NativeHostLimits
  authority : NativeRuntimeAuthority
  mut observation : @duckdb_query.DuckDBNativeObservation?
  mut closed : Bool
}

///|
pub fn start_native_acquisition_runtime(
  setup : @duckdb_host.NativeHostConfiguration,
  nonce : String,
  database : @native_duckdb.Database,
) -> Result[NativeAcquisitionRuntime, @duckdb_host.NativeHostIssue] {
  let authority : NativeRuntimeAuthority = { settled: None, live: true, }
  let host = match
    @duckdb_host.start_configured_native_host(setup, nonce, attempt => {
      authority.live &&
      authority.settled is Some(settled) &&
      physical_equal(settled, attempt)
    }) {
    Ok(value) => value
    Err(issue) => {
      database.close()
      return Err(issue)
    }
  }
  Ok({
    host,
    database,
    limits: @duckdb_host.configured_native_host_limits(setup),
    authority,
    observation: None,
    closed: false,
  })
}

///|
pub fn execute_native_acquisition_runtime(
  runtime : NativeAcquisitionRuntime,
) -> Result[@duckdb_query.DuckDBNativeObservation, NativeAcquisitionFailure] {
  if runtime.closed || runtime.observation is Some(_) {
    return Err({ primary: RuntimeState, rollback: None, })
  }
  execute_native_acquisition(runtime.host, runtime.database, runtime.limits, () => {
    runtime.authority.settled = Some(
      @duckdb_host.native_host_attempt(runtime.host),
    )
  }).map(observation => {
    runtime.observation = Some(observation)
    observation
  })
}

///|
pub fn native_acquisition_runtime_output(
  runtime : NativeAcquisitionRuntime,
) -> Result[@duckdb_query.DuckDBNativeOutput, @duckdb_host.NativeHostIssue] {
  if runtime.closed {
    return Err(@duckdb_host.InvalidState)
  }
  guard runtime.observation is Some(observation) else {
    return Err(@duckdb_host.InvalidState)
  }
  @duckdb_host.native_host_output(
    runtime.host,
    observation,
    runtime.limits.output_rows,
    runtime.limits.retention,
  )
}

///|
pub fn close_native_acquisition_runtime(
  runtime : NativeAcquisitionRuntime,
) -> Unit {
  if runtime.closed {
    return
  }
  runtime.closed = true
  runtime.authority.live = false
  @duckdb_host.close_native_host(runtime.host)
  runtime.database.close()
}

///|
/// Obtain the exact live Source capture from the runtime that observed the
/// acquisition. The existing Host owns validation, completion and retention;
/// application composition cannot substitute observation or schema evidence.
pub fn native_acquisition_runtime_source_capture(
  runtime : NativeAcquisitionRuntime,
) -> Result[@duckdb_host.NativeHostSourceCapture, @query.CapturedSourceIssue] {
  if runtime.closed {
    return Err(Unavailable)
  }
  guard runtime.observation is Some(observation) else {
    return Err(Unavailable)
  }
  @duckdb_host.capture_native_host_source(
    runtime.host,
    observation,
    false,
    runtime.limits.output_rows,
    runtime.limits.retention,
    runtime.limits.output_entries,
    runtime.limits.output_name_bytes,
  )
}
