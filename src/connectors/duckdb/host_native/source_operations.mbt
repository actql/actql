///|
/// The Native DuckDB component stays with the physical operations. The
/// resident Host retains only the installed operations for its Source.
struct NativeSourceOperations {
  library : @native_duckdb.Library
}

///|
pub fn native_source_operations(
  library : @native_duckdb.Library,
) -> NativeSourceOperations {
  { library, }
}

///|
pub fn NativeSourceOperations::open_read_only(
  self : NativeSourceOperations,
  binding : NativeReadOnlySourceBinding,
  setup : @duckdb_host.NativeHostConfiguration,
  nonce : String,
) -> Result[NativeAcquisitionRuntime, NativeReadOnlySourceIssue] {
  open_native_read_only_source_acquisition(binding, setup, self.library, nonce)
}

///|
/// Open the same read-only database and drive the same receipt decoder as an
/// exact query. Broad keeps the sealed scan for its existing Local residual.
pub fn NativeSourceOperations::scan_broad(
  self : NativeSourceOperations,
  binding : NativeReadOnlySourceBinding,
  setup : @duckdb_host.BroadHostConfiguration,
  nonce : String,
  current : () -> Bool,
) -> Result[BroadSourceScan, CooperativeSourceFailure] {
  if @duckdb_host.configured_broad_host_source(setup) !=
    (binding.source_ref, binding.source_contract_cid) {
    return Err(Binding(ForeignSource))
  }
  if !current() {
    return Err(SourceNotCurrent)
  }
  let database = match open_source_database(binding, self.library) {
    Ok(value) => value
    Err(issue) => return Err(Binding(issue))
  }
  defer database.close()
  let settled = Ref(false)
  let run = match
    @duckdb_host.start_configured_broad_host(setup, nonce, _ => settled.val) {
    Ok(value) => value
    Err(issue) => return Err(BroadRead(issue))
  }
  let limits = @duckdb_host.configured_broad_host_limits(setup).transport
  if database.begin_transaction() is Err(issue) {
    @duckdb_host.close_broad_host(run)
    return Err(Read(Runtime(issue)))
  }
  let result = settle_native_source_read(
    database,
    () => {
      execute_native_source_receipts(
        database,
        Broad(run, limits),
        () => if current() { Ok(()) } else { Err(SourceNotCurrent) },
        issue => issue.source_failure(),
      )
    },
    issue => Read(Runtime(issue)),
  )
  if result is Err((issue, _)) {
    @duckdb_host.close_broad_host(run)
    return Err(issue)
  }
  if !current() {
    @duckdb_host.close_broad_host(run)
    return Err(SourceNotCurrent)
  }
  settled.val = true
  Ok({
    run,
    close: () => {
      settled.val = false
      @duckdb_host.close_broad_host(run)
      true
    },
  })
}

///|
pub fn NativeSourceOperations::open_strategy_run(
  self : NativeSourceOperations,
  dispatch : @duckdb_standard_host.StrategyHostDispatch,
  import_limits : NativeComputeImportLimits,
  transfer_bytes : Int64,
  execution_bytes : Int64,
  retained_profile : NativeStrategyRetainedOutputProfile?,
) -> Result[NativeStandardStrategyRun, NativeStandardStrategyRunIssue] {
  open_native_standard_strategy_run(
    dispatch,
    import_limits,
    transfer_bytes,
    execution_bytes,
    library=Some(self.library),
    retained_profile?,
  )
}

///|
/// Native transport errors are reported to the resident caller without
/// changing the cooperative port used by other physical implementations.
pub(all) enum NativeCooperativeSourceIssue {
  Open(NativeReadOnlySourceIssue)
  Read(NativeAcquisitionExecutionIssue?, @native_duckdb.NativeDuckDBIssue?)
}

///|
/// Lend the same read-only database, statement decoder and transaction to a
/// Common Source owner that supplies the statement and accepts its frames.
pub fn NativeSourceOperations::cooperative_read(
  self : Self,
  observe_issue? : (NativeCooperativeSourceIssue) -> Unit,
) -> @duckdb_host.CooperativeSourceRead {
  async fn(path, memory, limits, bounds, read, current, accounting) noraise {
    let closed : @duckdb_host.CooperativeSourceSettlement = {
      completed: false,
      closed: () => true,
    }
    let report = observe_issue.unwrap_or(_ => ())
    let binding = match
      prepare_read_only_source_binding(("", ""), path, memory) {
      Ok(value) => value
      Err(issue) => {
        report(Open(issue))
        return closed
      }
    }
    guard current() && (accounting.start)() else { return closed }
    let database = match open_source_database(binding, self.library) {
      Ok(value) => value
      Err(issue) => {
        report(Open(issue))
        return closed
      }
    }
    defer database.close()
    if database.begin_transaction() is Err(issue) {
      report(Read(Some(Runtime(issue)), None))
      return closed
    }
    let primary : Ref[NativeAcquisitionExecutionIssue?] = Ref(None)
    let completed = read((statement, receive_fields, receive_rows) => {
      guard statement.max_rows <= bounds.result.max_rows &&
        statement.parameters.length() <= bounds.max_parameters &&
        @scalar.admit_utf8_length(statement.sql, bounds.max_sql_bytes) is Ok(_) else {
        return false
      }
      let charge = (text : String) => {
        @scalar.admit_utf8_length(text, limits.max_bytes) is Ok(bytes) &&
        (accounting.charge)(bytes.to_int64())
      }
      match
        stream_native_source_statement(
          database,
          statement,
          limits,
          fields => {
            if charge(fields) && receive_fields(fields) {
              Ok(())
            } else {
              Err(None)
            }
          },
          (rows, columns) => {
            if charge(columns) && receive_rows(rows, columns) {
              Ok(())
            } else {
              Err(None)
            }
          },
          issue => Some(issue),
          issue => Some(Runtime(issue)),
        ) {
        Ok(_) => true
        Err(issue) => {
          primary.val = issue
          false
        }
      }
    })
    match
      settle_native_source_read(
        database,
        () => if completed { Ok(()) } else { Err(primary.val) },
        issue => Some(Runtime(issue)),
      ) {
      Ok(_) => { ..closed, completed: true, }
      Err((issue, rollback)) => {
        report(Read(issue, rollback))
        closed
      }
    }
  }
}
