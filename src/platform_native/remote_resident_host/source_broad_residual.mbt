///|
/// Keep the physical scan, its bound Local residual and the original Run
/// reservation together until the checked Source capture has been released.
priv struct ResidentBroadSourceWork {
  started : ResidentStartedSourceInput
  scan : @duckdb_native.BroadSourceScan
  residual : @local.ClientBroadResidual
}

///|
fn prepare_resident_broad_source(
  started : ResidentStartedSourceInput,
  scan : @duckdb_native.BroadSourceScan,
  setup : @duckdb_host.BroadHostConfiguration,
) -> Result[ResidentBroadSourceWork, (ResidentSourceComputeIssue, () -> Bool)] {
  let limits = @duckdb_host.configured_broad_host_limits(setup)
  match
    @local.prepare_client_broad_residual(
      scan.run,
      limits.completion.records.max_bytes,
    ) {
    Ok(residual) => Ok({ started, scan, residual, })
    Err(issue) =>
      Err(
        (
          BroadResidualPreparation(issue),
          () => (scan.close)() && started.settle(),
        ),
      )
  }
}

///|
fn ResidentBroadSourceWork::advance(
  self : Self,
  current : () -> Bool,
) -> Result[ResidentOpenedSourceInput?, ResidentSourceComputeIssue] {
  if !current() {
    return Err(CooperativeAcquisition(SourceNotCurrent))
  }
  match @local.advance_client_broad_residual(self.residual, 128) {
    Ok(false) => return Ok(None)
    Ok(true) => ()
    Err(issue) => return Err(BroadResidualExecution(issue))
  }
  if !current() {
    return Err(CooperativeAcquisition(SourceNotCurrent))
  }
  let observation = match @local.complete_client_broad_residual(self.residual) {
    Ok(value) => value
    Err(issue) => return Err(BroadAcquisition(issue))
  }
  let capture = match
    @duckdb_host.capture_broad_host_source(self.scan.run, observation) {
    Ok(value) => value
    Err(_) => return Err(Capture)
  }
  self.started
  .retain_capture(BroadReceipt(capture), () => self.close())
  .map(opened => Some(opened))
  .map_err(error => error.0)
}

///|
fn ResidentBroadSourceWork::close(self : Self) -> Bool {
  let execution = @local.client_broad_residual_execution(self.residual)
  if !@compute_local.managed_provider_stopped(execution) {
    @compute_local.cancel_managed_provider(execution) |> ignore
    @local.advance_client_broad_residual(self.residual, 128) |> ignore
  }
  @local.cleanup_client_broad_residual(self.residual) is Ok(true) &&
  (self.scan.close)() &&
  self.started.settle()
}
