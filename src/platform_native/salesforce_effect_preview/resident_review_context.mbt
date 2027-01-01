///|
/// Borrow the actual completed consumer Result while review custody is live.
/// The caller retains the Result export and returns it after review cleanup.
pub fn NativeResidentEffectReview::result_capture(
  self : NativeResidentEffectReview,
) -> @resident.ResidentEffectResultCapture? {
  if self.current() {
    Some(self.result)
  } else {
    None
  }
}

///|
/// The exact dispatch remains the key for the CLI's existing task custody.
/// This projection grants no approval, release or current Provider permission.
pub fn NativeResidentEffectReview::dispatch_identity(
  self : NativeResidentEffectReview,
) -> String {
  @remote.dispatch_request_identity(
    @resident.resident_retained_consumer_request(self.holder),
  )
}
