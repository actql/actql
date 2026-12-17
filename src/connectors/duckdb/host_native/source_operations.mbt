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
      for kind in [@duckdb_host.Metadata, @duckdb_host.Rows] {
        if !current() {
          return Err(SourceNotCurrent)
        }
        let statement = match
          @duckdb_host.broad_host_source_statement(run, kind) {
          Ok(value) => value
          Err(issue) => return Err(BroadRead(issue))
        }
        let receiver = prepare_source_receiver(Broad(run), kind, limits)
        match execute_native_source_receipt(database, statement, receiver) {
          Ok(_) => ()
          Err(issue) => return Err(issue.source_failure())
        }
      }
      Ok(())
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
