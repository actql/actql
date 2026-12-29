///|
/// Keep the physical scan, its bound Local residual and the original Run
/// reservation together until the checked Source capture has been released.
priv struct ResidentBroadSourceWork {
  started : ResidentStartedSourceInput
  scan : @duckdb_native.BroadSourceScan
  residual : @broad_source.ClientBroadResidual
}

///|
fn prepare_resident_broad_source(
  started : ResidentStartedSourceInput,
  scanned : Result[
    @duckdb_native.BroadSourceScan,
    (ResidentSourceComputeIssue, () -> Bool),
  ],
  setup : @duckdb_host.BroadHostConfiguration,
) -> Result[ResidentBroadSourceWork, (ResidentSourceComputeIssue, () -> Bool)] {
  let scan = match scanned {
    Ok(value) => value
    Err((issue, close)) =>
      return Err((issue, () => close() && started.settle()))
  }
  let close = () => (scan.close)() && started.settle()
  // Both scan ports confirm physical stop before returning a BroadSourceScan.
  // Decoded scan cells have moved to retainable rows. Only the physical
  // database and frame workspace are gone; keep residual and evidence scratch.
  guard @duckdb_host.configured_broad_receive_frame_scratch(setup)
    is Some(returned_frame) else {
    return Err((Capacity(InvalidCharge), close))
  }
  match started.return_transport(returned_frame~) {
    Ok(_) => ()
    Err(issue) => return Err((Capacity(issue), close))
  }
  let limits = @duckdb_host.configured_broad_host_limits(setup)
  match
    @broad_source.prepare_client_broad_residual(
      scan.run,
      limits.completion.records.max_bytes,
    ) {
    Ok(residual) => Ok({ started, scan, residual, })
    Err(issue) => Err((BroadResidualPreparation(issue), close))
  }
}

///|
fn ResidentBroadSourceWork::advance(
  self : Self,
  current : () -> Bool,
) -> Result[
  ResidentOpenedSourceInput?,
  (ResidentSourceComputeIssue, () -> Bool),
] {
  if !current() {
    return Err((CooperativeAcquisition(SourceNotCurrent), () => self.close()))
  }
  match @broad_source.advance_client_broad_residual(self.residual, 128) {
    Ok(false) => return Ok(None)
    Ok(true) => ()
    Err(issue) =>
      return Err((BroadResidualExecution(issue), () => self.close()))
  }
  let close = () => self.close()
  if !current() {
    return Err((CooperativeAcquisition(SourceNotCurrent), close))
  }
  let observation = match
    @broad_source.complete_client_broad_residual(self.residual) {
    Ok(value) => value
    Err(issue) => return Err((BroadAcquisition(issue), close))
  }
  let capture = match
    @duckdb_host.capture_broad_host_source(self.scan.run, observation) {
    Ok(value) => value
    Err(_) => return Err((Capture, close))
  }
  self.started
  .retain_capture(
    BroadReceipt(capture),
    close,
    settle_after_capture=self.started.metered,
  )
  .map(opened => Some(opened))
}

///|
fn ResidentBroadSourceWork::close(self : Self) -> Bool {
  let execution = @broad_source.client_broad_residual_execution(self.residual)
  if !@compute_local.managed_provider_stopped(execution) {
    @compute_local.cancel_managed_provider(execution) |> ignore
    @broad_source.advance_client_broad_residual(self.residual, 128) |> ignore
  }
  @broad_source.cleanup_client_broad_residual(self.residual) is Ok(true) &&
  (self.scan.close)() &&
  self.started.settle()
}
