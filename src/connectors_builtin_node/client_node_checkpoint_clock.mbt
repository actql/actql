///|
#derive(Eq, Hash)
priv enum NodeCheckpointRecoveryKey {
  Model
  Run(String)
}

///|
priv struct NodeCheckpointRecovery {
  at : Double
  wake : (Double) -> Unit
}

///|
pub(all) struct ClientNodeCheckpointInstant {
  utc : String
  wall_ms : Double
}

///|
pub(all) struct ClientNodeCheckpointClockPorts {
  sample_wall : () -> ClientNodeCheckpointInstant
  monotonic_ms : () -> Double
  timer : (Double, () -> Unit) -> () -> Unit
  retire_models : (String) -> Double
  recover_sources : () -> Unit
  recover_models : () -> Unit
  model_lease_ms : () -> Double
  report_model_failure : (@node_journal.HostError) -> Unit
}

///|
pub struct ClientNodeCheckpointClock {
  priv ports : ClientNodeCheckpointClockPorts
  priv scheduled : Map[NodeCheckpointRecoveryKey, NodeCheckpointRecovery]
  priv mut maintenance_at : Double
  priv mut cancel_timer : (() -> Unit)?
  priv mut stopped : Bool
}

///|
#export_name("clientNewNodeCheckpointClock")
pub fn client_new_node_checkpoint_clock(
  ports : ClientNodeCheckpointClockPorts,
) -> ClientNodeCheckpointClock {
  {
    ports,
    scheduled: {},
    maintenance_at: 1.0 / 0.0,
    cancel_timer: None,
    stopped: false,
  }
}

///|
fn ClientNodeCheckpointClock::cancel_current_timer(self : Self) -> Unit {
  if self.cancel_timer is Some(cancel) {
    cancel()
    self.cancel_timer = None
  }
}

///|
fn ClientNodeCheckpointClock::arm(self : Self) -> Unit {
  self.cancel_current_timer()
  guard !self.stopped else { return }
  let wall = (self.ports.sample_wall)().wall_ms
  let mut delay = self.maintenance_at - (self.ports.monotonic_ms)()
  for _, recovery in self.scheduled {
    let until = recovery.at - wall
    if until.is_nan() || until < delay {
      delay = until
    }
  }
  guard delay.is_finite() else { return }
  // Node's timer bounds are also used by the installed Host's previous clock.
  self.cancel_timer = Some(
    (self.ports.timer)(delay.clamp(min=1.0, max=2147483647.0), () => self.tick()),
  )
}

///|
fn ClientNodeCheckpointClock::tick(self : Self) -> Unit {
  self.cancel_timer = None
  let instant = (self.ports.sample_wall)()
  let observed_at = instant.wall_ms
  // Resuming can register another deadline. Only visit the entries already
  // present when this tick began, in registration order.
  let scheduled = self.scheduled.iter().to_array()
  for (key, recovery) in scheduled {
    if recovery.at > observed_at {
      continue
    }
    self.scheduled.remove(key)
    (recovery.wake)(observed_at)
  }
  let maintenance_at = (self.ports.monotonic_ms)()
  if self.maintenance_at <= maintenance_at {
    self.maintenance_at = maintenance_at +
      (self.ports.retire_models)(instant.utc)
    (self.ports.recover_sources)()
  }
  self.arm()
}

///|
fn ClientNodeCheckpointClock::schedule(
  self : Self,
  key : NodeCheckpointRecoveryKey,
  at : Double,
  wake : (Double) -> Unit,
) -> Unit {
  guard !self.stopped else { return }
  let previous = self.scheduled.get(key).map(recovery => recovery.at)
  guard !(at >= previous.unwrap_or(1.0 / 0.0)) else { return }
  self.scheduled[key] = { at, wake, }
  self.arm()
}

///|
#export_name("clientScheduleNodeModelRecovery")
pub fn ClientNodeCheckpointClock::client_schedule_node_model_recovery(
  self : ClientNodeCheckpointClock,
  at : Double,
) -> Unit {
  self.schedule(Model, at, observed_at => {
    if @node_journal.attempt(self.ports.recover_models) is Err(cause) {
      (self.ports.report_model_failure)(cause)
      self.client_schedule_node_model_recovery(
        client_node_checkpoint_retry_at(
          observed_at,
          (self.ports.model_lease_ms)(),
          observed_at,
        ),
      )
    }
  })
}

///|
#export_name("clientScheduleNodeRunRecovery")
pub fn ClientNodeCheckpointClock::client_schedule_node_run_recovery(
  self : ClientNodeCheckpointClock,
  run_definition_cid : String,
  at : Double,
  wake : (Double) -> Unit,
) -> Unit {
  self.schedule(Run(run_definition_cid), at, wake)
}

///|
#export_name("clientStartNodeCheckpointClock")
pub fn ClientNodeCheckpointClock::client_start_node_checkpoint_clock(
  self : ClientNodeCheckpointClock,
) -> Unit {
  self.maintenance_at = (self.ports.monotonic_ms)()
  self.arm()
}

///|
#export_name("clientStopNodeCheckpointClock")
pub fn ClientNodeCheckpointClock::client_stop_node_checkpoint_clock(
  self : ClientNodeCheckpointClock,
) -> Unit {
  self.stopped = true
  self.cancel_current_timer()
  self.scheduled.clear()
}

///|
#export_name("clientNodeCheckpointClockStopped")
pub fn ClientNodeCheckpointClock::is_stopped(
  self : ClientNodeCheckpointClock,
) -> Bool {
  self.stopped
}

///|
#export_name("clientNodeCheckpointRetryAt")
pub fn client_node_checkpoint_retry_at(
  at : Double,
  lease_ms : Double,
  lease_expires_at : Double,
) -> Double {
  let renewal = at + lease_ms
  if renewal.is_nan() || lease_expires_at.is_nan() {
    return 0.0 / 0.0
  }
  renewal.max(lease_expires_at) + 100.0
}
