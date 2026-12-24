///|
pub(all) suberror InstalledNativeComputeFailure {
  Strategy(@driver.NativeStandardStrategyRunIssue)
  ResultRead(@driver.NativeStandardRunPublicationIssue)
}

///|
/// An installed Compute engine bound to the Run's original strategy and
/// Local module. It does not own or reopen a Source.
pub struct InstalledNativeComputeRun {
  priv driver : @driver.NativeStandardStrategyRun
  priv run : @strategy.CapturedDAG
  priv physical : @physical.CooperativeCompute?
}

///|
pub fn installed_compute_engine_capability(
  registration : String,
) -> @connector.CapabilityDescription? {
  let engine = @builtin.duckdb_compute_capability
  if registration == engine.name {
    Some(engine)
  } else {
    None
  }
}

///|
pub fn bind_installed_compute_engine(
  registration : String,
  library : String,
  physical : @physical.CooperativeCompute?,
  plan : @local.ClientInstalledManagedCapturePlan,
  run : @strategy.CapturedDAG,
  dispatch : @dispatch.TaskDispatchLimits,
  profiles : Array[@dispatch.DispatchEstimateProfile],
  search : @strategy.SearchLimits,
  imports : @driver.NativeComputeImportLimits,
  transfer_bytes : Int64,
  execution_bytes : Int64,
) -> Result[InstalledNativeComputeRun, @driver.NativeStandardStrategyRunIssue] {
  guard installed_compute_engine_capability(registration) is Some(_) &&
    @local.prepared_installed_local_dispatch(plan) is Some(local_original) else {
    return Err(InvalidSelection)
  }
  let graph = @strategy.captured_dag_graph(run)
  let (dispatch, estimates) = match
    @driver.prepare_native_standard_compute_dispatch(
      graph,
      graph,
      @strategy.captured_dag_ledger(run),
      @local.prepared_installed_capture_sequences(plan),
      dispatch,
      profiles,
      local_original=Some(local_original),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let native_operations = if physical is Some(_) {
    None
  } else {
    guard @library.load_library(library) is Ok(opened) else {
      return Err(DuckDBUnavailable)
    }
    Some(@driver.native_source_operations(opened))
  }
  @driver.bind_native_standard_compute_dispatch(
    run,
    dispatch,
    estimates,
    search,
    imports,
    transfer_bytes,
    execution_bytes,
    native_operations~,
    selected_registration=Some(registration),
  ).map(driver => { driver, run, physical, })
}

///|
pub fn InstalledNativeComputeRun::configured(
  self : Self,
) -> @builtin.ConfiguredComputeHost[@strategy.RunIssue] {
  self.driver.configured_compute()
}

///|
pub fn InstalledNativeComputeRun::tasks(
  self : Self,
  current : () -> Bool,
) -> @local.LocalCapturedCompute {
  let refuse = issue => {
    @local.LocalValuesExecutionIssue::Compute(Strategy(issue))
  }
  {
    select: (task, borrow) => {
      guard @driver.native_standard_strategy_original_task(self.driver, task)
        is Some(original) else {
        return Err(refuse(InvalidSelection))
      }
      match
        @driver.prepare_mixed_cooperative_standard_strategy_task(
          self.driver,
          self.physical,
          current,
          original,
          borrow,
        ) {
        Ok(None) => Ok(None)
        Ok(Some(Physical(wait))) =>
          Ok(
            Some(
              @local.await_cooperative_local_task(() => {
                match wait() {
                  Ok(Some(_)) => Ok(())
                  Ok(None) => Err(refuse(InvalidSelection))
                  Err(issue) => Err(refuse(issue))
                }
              }),
            ),
          )
        Ok(Some(InProcess(_))) => Err(refuse(InvalidSelection))
        Err(issue) => Err(refuse(issue))
      }
    },
    complete_local: _ => Ok(()),
  }
}

///|
pub fn InstalledNativeComputeRun::read_result(
  self : Self,
  task : Int32,
  limits : @publication.PublicationOutputExportLimits,
) -> Result[@execution.CompletedOutput?, @local.LocalValuesResultExportIssue] {
  if task < @strategy.captured_compute_first_task(self.run) {
    return Ok(None)
  }
  @driver.read_native_standard_task_output(
    self.driver,
    task,
    limits.max_rows,
    limits.values,
    limits.payload_wire,
    limits.max_batch_bytes,
  )
  .map(output => Some(output))
  .map_err(issue => {
    @local.LocalValuesResultExportIssue::Compute(ResultRead(issue))
  })
}

///|
pub fn InstalledNativeComputeRun::close(self : Self) -> Bool {
  @driver.close_native_standard_strategy_run(self.driver) is Ok(true)
}
