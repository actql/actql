///|
pub(all) enum StrategyPreflightPending {
  SiteCleanupPending
  SetupCleanupPending
}

///|
pub(all) struct StrategyPreflightCleanupPorts[Cause] {
  stop : () -> Result[Unit, Cause]
  close_outputs : () -> Result[Unit, Cause]
  site_pending : () -> Result[Bool, Cause]
  retry_site : () -> Result[Unit, Cause]
  usage_pending : () -> Result[Bool, Cause]
  usage_isolated : () -> Result[Bool, Cause]
  pending_error : (StrategyPreflightPending) -> Cause
  release : () -> Unit
}

///|
priv enum StrategyPreflightClose[Cause] {
  NotStarted
  Started
  Refused(Cause)
}

///|
struct StrategyPreflightCleanup[Cause] {
  mut stopped : Bool
  mut outputs_closed : Bool
  mut released : Bool
  mut close : StrategyPreflightClose[Cause]
  mut last_failure : Cause?
}

///|
pub fn[Cause] begin_strategy_preflight_cleanup() -> StrategyPreflightCleanup[
  Cause,
] {
  {
    stopped: false,
    outputs_closed: false,
    released: false,
    close: NotStarted,
    last_failure: None,
  }
}

///|
fn[Cause] stop_preflight_setup(
  owner : StrategyPreflightCleanup[Cause],
  ports : StrategyPreflightCleanupPorts[Cause],
) -> Result[Unit, Cause] {
  if owner.stopped {
    return Ok(())
  }
  (ports.stop)().map(_ => owner.stopped = true)
}

///|
fn[Cause] close_preflight_outputs(
  owner : StrategyPreflightCleanup[Cause],
  ports : StrategyPreflightCleanupPorts[Cause],
) -> Result[Unit, Cause] {
  if owner.outputs_closed {
    return Ok(())
  }
  (ports.close_outputs)().map(_ => owner.outputs_closed = true)
}

///|
fn[Cause] retry_preflight_site(
  ports : StrategyPreflightCleanupPorts[Cause],
) -> Result[Unit, Cause] {
  (ports.site_pending)()
  .bind(pending => {
    if pending {
      (ports.retry_site)().bind(_ => (ports.site_pending)())
    } else {
      Ok(false)
    }
  })
  .bind(pending => {
    if pending {
      Err((ports.pending_error)(SiteCleanupPending))
    } else {
      Ok(())
    }
  })
}

///|
fn[Cause] confirm_preflight_usage(
  ports : StrategyPreflightCleanupPorts[Cause],
) -> Result[Unit, Cause] {
  (ports.usage_pending)()
  .bind(pending => if pending { (ports.usage_isolated)() } else { Ok(true) })
  .bind(clear => {
    if clear {
      Ok(())
    } else {
      Err((ports.pending_error)(SetupCleanupPending))
    }
  })
}

///|
/// Physical stop and output close are never repeated after success.
/// A partial Site and its checked usage must still release before the
/// containing strategy can retire the original setup.
pub fn[Cause] retry_strategy_preflight_cleanup(
  owner : StrategyPreflightCleanup[Cause],
  ports : StrategyPreflightCleanupPorts[Cause],
) -> Result[Unit, Cause] {
  if owner.released {
    return Ok(())
  }
  let result = stop_preflight_setup(owner, ports)
    .bind(_ => close_preflight_outputs(owner, ports))
    .bind(_ => retry_preflight_site(ports))
    .bind(_ => confirm_preflight_usage(ports))
  match result {
    Ok(_) => {
      owner.released = true
      (ports.release)()
    }
    Err(issue) => owner.last_failure = Some(issue)
  }
  result
}

///|
/// The initial close is sticky. Only explicit cleanup retries a failed
/// close; after retirement every close returns normally.
pub fn[Cause] close_strategy_preflight_cleanup(
  owner : StrategyPreflightCleanup[Cause],
  ports : StrategyPreflightCleanupPorts[Cause],
) -> Result[Unit, Cause] {
  if owner.released {
    return Ok(())
  }
  match owner.close {
    Started => Ok(())
    Refused(issue) => Err(issue)
    NotStarted => {
      owner.close = Started
      let result = retry_strategy_preflight_cleanup(owner, ports)
      if result is Err(issue) {
        owner.close = Refused(issue)
      }
      result
    }
  }
}

///|
pub fn[Cause] strategy_preflight_cleanup_status(
  owner : StrategyPreflightCleanup[Cause],
) -> (Bool, Cause?) {
  if owner.released {
    (false, None)
  } else {
    (true, owner.last_failure)
  }
}
