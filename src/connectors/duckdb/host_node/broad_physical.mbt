///|
type BroadPhysical = DuckDBAcquisitionPhysical[
  @acquisition_host.BroadHostSourceCapture,
  @duckdb_query.DuckDBBroadObservation,
  Unit,
]

///|
/// Borrow the SAME selected Broad receiver's window before physical allocation.
#export_name("broadHostTransportWindow")
pub fn broad_host_transport_window(
  setup : @acquisition_host.BroadHostConfiguration,
) -> (Int32, Int32) {
  let limits = @acquisition_host.configured_broad_host_limits(setup).transport
  (limits.max_rows, limits.max_bytes)
}

///|
#export_name("broadHostCapacity")
pub fn broad_host_capacity(
  setup : @acquisition_host.BroadHostConfiguration,
  retained : Bool,
) -> Int64 raise NodeHostFailure {
  guard @acquisition_host.configured_broad_capacity(setup) is Some(capacity) else {
    raise Physical(InvalidLimits)
  }
  if retained {
    capacity.retained_bytes
  } else {
    capacity.execution_bytes
  }
}

///|
/// Reserve before any physical read; use the original selected configuration
/// and bounded Client/Local residual, with no synthetic Native preparation.
#export_name("broadStrategyHostOpen")
pub fn broad_strategy_host_open(
  setup : @acquisition_host.BroadHostConfiguration,
  ledger : @resources.Ledger,
  nonce : String,
  verify : (@duckdb_query.DuckDBBroadAttempt) -> Bool,
  transfer : Int64,
  execution : Int64,
  release_confirmed : () -> Bool,
) -> BroadNodeRun raise NodeHostFailure {
  guard @acquisition_host.configured_broad_capacity(setup) is Some(capacity) &&
    @acquisition_host.configured_broad_physical_capacity(setup, execution)
    is Some(physical) else {
    raise Physical(InvalidLimits)
  }
  let reservation = match
    @resources.reserve_attempt(
      ledger,
      transfer,
      capacity.retained_bytes,
      physical.execution_bytes,
      quantities=@resources.quantity_neutral_amounts(ledger),
    ) {
    Ok(value) => value
    Err(issue) => raise Physical(issue)
  }
  match @acquisition_host.start_configured_broad_host(setup, nonce, verify) {
    Err(issue) => {
      @resources.settle_reservation(ledger, reservation) |> ignore
      raise Broad(issue)
    }
    Ok(host) =>
      {
        host,
        limits: @acquisition_host.configured_broad_host_limits(setup),
        physical: Some({
          ledger,
          reservation,
          retained_bytes: capacity.retained_bytes,
          cleanup_execution_bytes: capacity.execution_bytes,
          release_confirmed,
          detail: (),
          settled: false,
          closed: false,
          holding: None,
          capture: None,
          source: None,
          observation: None,
          dag: None,
        }),
      }
  }
}

///|
#export_name("broadHostPhysicalStart")
pub fn broad_host_physical_start(
  run : BroadNodeRun,
) -> Unit raise NodeHostFailure {
  guard run.physical is Some(p) && !p.closed else {
    raise Physical(InvalidCharge)
  }
  match @resources.consume_reserved_attempt(p.ledger, p.reservation) {
    Ok(_) => ()
    Err(issue) => raise Physical(issue)
  }
}

///|
#export_name("broadHostPhysicalCharge")
pub fn broad_host_physical_charge(
  run : BroadNodeRun,
  bytes : Int64,
) -> Unit raise NodeHostFailure {
  guard run.physical is Some(p) && !p.closed else {
    raise Physical(InvalidCharge)
  }
  match @resources.charge_transfer(p.ledger, p.reservation, bytes) {
    Ok(_) => ()
    Err(issue) => raise Physical(issue)
  }
}

///|
#export_name("broadHostPhysicalSettle")
pub fn broad_host_physical_settle(
  run : BroadNodeRun,
  confirmed : Bool,
) -> Unit raise NodeHostFailure {
  guard run.physical is Some(p) else { raise Physical(InvalidCharge) }
  p.settle(confirmed)
}

///|
/// Adopt only the original issuer's completed observation, after the bounded
/// residual returns. Reservation remains live through verification and capture.
#export_name("broadHostPhysicalComplete")
pub fn broad_host_physical_complete(
  run : BroadNodeRun,
  observation : @duckdb_query.DuckDBBroadObservation,
) -> Unit raise NodeHostFailure {
  guard run.physical is Some(p) else { return }
  if p.closed || !p.settled || p.holding is Some(_) || p.observation is Some(_) {
    raise Physical(InvalidCharge)
  }
  let capture = broad_host_source_capture(run, observation)
  let source = broad_host_source_capture_source(capture)
  let holding = match
    @resources.retain_allocation(p.ledger, p.reservation, p.retained_bytes) {
    Ok(value) => value
    Err(issue) => raise Physical(issue)
  }
  p.holding = Some(holding)
  p.capture = Some(capture)
  p.source = Some(source)
  p.observation = Some(observation)
  match @resources.settle_reservation(p.ledger, p.reservation) {
    Ok(_) => ()
    Err(issue) => raise Physical(issue)
  }
}

///|
#export_name("broadHostRetainCapturedTask")
pub fn broad_host_retain_captured_task(
  run : BroadNodeRun,
  dag : @strategy.CapturedDAG,
  task : Int32,
  observation : @duckdb_query.DuckDBBroadObservation,
) -> Unit raise NodeHostFailure {
  guard run.physical is Some(p) else { raise Physical(InvalidCharge) }
  p.retain_captured_task(dag, task, observation)
}

///|
fn close_broad_physical(run : BroadNodeRun) -> Unit {
  guard run.physical is Some(p) else { return }
  p.close()
  p.refresh()
}

///|
#export_name("broadHostPhysicalRefresh")
pub fn broad_host_physical_refresh(run : BroadNodeRun) -> Unit {
  if run.physical is Some(p) {
    p.refresh()
  }
}
