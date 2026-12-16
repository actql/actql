///|
// The process transport installs this on its original domain before acquiring
// physical resources. Retain the transport's real probe through partial close.
priv struct BackedProcessAttachment[T, C] {
  require_current : (T, NativeBackedLiveChannel[T, C]) -> Result[
    Unit,
    NativeBackedExecutionIssue,
  ]
}
