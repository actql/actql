///|
/// Completion of one wait. Backends only report remaining time when the
/// wait primitive actually observed it.
pub(all) struct WaitObservation[Failure] {
  remaining : PhysicalTime?
  error : Failure?
}

///|
/// The caller supplies completion callbacks and owns cancellation and
/// delivery state. Cancellation reports the outcome of the physical
/// removal call. The caller handles any already queued notifications.
/// A wait takes a duration. A signal subscription takes an OS signal number
/// and reports the received number to its callback.
pub(all) struct ClockAndSignalOperations[Wait, Subscription, Failure] {
  wall_clock : () -> Result[PhysicalTime, Failure]
  monotonic_clock : () -> Result[PhysicalTime, Failure]
  register_wait : (PhysicalTime, (WaitObservation[Failure]) -> Unit) -> Result[
    Wait,
    Failure,
  ]
  cancel_wait : (Wait) -> Result[Unit, Failure]
  register_signal : (Int32, (Int32) -> Unit) -> Result[Subscription, Failure]
  unregister_signal : (Subscription) -> Result[Unit, Failure]
}

///|
/// Resume only an interrupted wait which observed a remaining duration and
/// whose owner is still willing to wait.
pub fn[Failure] wait_with_remaining(
  duration : PhysicalTime,
  sleep : (PhysicalTime) -> WaitObservation[Failure],
  interrupted : (Failure) -> Bool,
  stopped : () -> Bool,
) -> WaitObservation[Failure] {
  for remaining = duration {
    let observation = sleep(remaining)
    match (observation.error, observation.remaining) {
      (Some(error), Some(remaining)) if interrupted(error) && !stopped() =>
        continue remaining
      _ => break observation
    }
  }
}

///|
/// Resolving competing wait notifications belongs to the caller. The
/// registration and removal ports may still deliver callbacks that had
/// already been queued.
struct WaitCompletion {
  mut finished : Bool
}

///|
pub fn WaitCompletion::new() -> WaitCompletion {
  { finished: false, }
}

///|
pub fn WaitCompletion::finished(self : WaitCompletion) -> Bool {
  self.finished
}

///|
pub fn WaitCompletion::finish(self : WaitCompletion) -> Bool {
  if self.finished {
    return false
  }
  self.finished = true
  true
}

///|
pub fn PhysicalTime::milliseconds(self : PhysicalTime) -> Int64? {
  if self.seconds < 0L || self.seconds > (9223372036854775807L - 999L) / 1000L {
    None
  } else {
    Some(self.seconds * 1000L + (self.nanoseconds / 1000000).to_int64())
  }
}

///|
/// The old actions are captured before either new handler is installed.
/// Once the first install succeeds, cleanup remains pending until both
/// original actions have been restored.
struct SignalPair {
  mut watching : Bool
}

///|
pub fn SignalPair::new() -> SignalPair {
  { watching: false, }
}

///|
pub fn SignalPair::install(
  self : SignalPair,
  save : (Bool) -> Bool,
  reset : () -> Unit,
  install : (Bool) -> Bool,
) -> Bool {
  if self.watching || !save(false) || !save(true) {
    return false
  }
  reset()
  if !install(false) {
    return false
  }
  self.watching = true
  install(true)
}

///|
pub fn SignalPair::restore(self : SignalPair, restore : (Bool) -> Bool) -> Bool {
  if !self.watching {
    return true
  }
  let first = restore(false)
  let second = restore(true)
  self.watching = !(first && second)
  !self.watching
}
