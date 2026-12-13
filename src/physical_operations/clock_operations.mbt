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
