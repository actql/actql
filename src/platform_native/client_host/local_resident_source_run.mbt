///|
/// Own the resident Source work and any refusal that must survive its close.
struct NativeLocalResidentSourceRun {
  mut work : NativeClientSourceWork?
  mut opening_failure : @remote_output.NativeRemoteStandardInputFailure?
  mut acquisition_failure : NativeLocalSourceAcquisitionFailure?
}

///|
pub fn NativeLocalResidentSourceRun::new() -> Self {
  { work: None, opening_failure: None, acquisition_failure: None, }
}

///|
fn NativeLocalResidentSourceRun::retain_work(
  self : Self,
  opened : Result[NativeClientSourceWork, NativeClientSourceWorkIssue],
) -> Unit {
  match opened {
    Ok(work) => self.work = Some(work)
    Err(Open(_, failure)) => self.opening_failure = Some(failure)
    Err(_) => ()
  }
}

///|
pub fn NativeLocalResidentSourceRun::has_work(self : Self) -> Bool {
  self.work is Some(_) || self.opening_failure is Some(_)
}

///|
pub fn NativeLocalResidentSourceRun::close_work(self : Self) -> Bool {
  if self.work is Some(work) {
    if !work.close() {
      return false
    }
    self.work = None
    retire_late_source_acquisition(self.acquisition_failure)
  }
  if self.opening_failure is Some(failure) {
    if !@remote_output.retry_native_remote_standard_input_failure_cleanup(
        failure,
      ) {
      return false
    }
    self.opening_failure = None
  }
  true
}
