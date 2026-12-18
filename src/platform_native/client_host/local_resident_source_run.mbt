///|
/// Own the resident Source work and any refusal that must survive its close.
struct NativeLocalResidentSourceRun {
  mut work : NativeClientSourceWork?
  mut opening_failure : @remote_output.NativeRemoteStandardInputFailure?
  mut acquisition_failure : NativeLocalResidentAcquisitionFailure?
}

///|
priv struct NativeLocalResidentAcquisitionFailure {
  managed : @local.ClientInstalledManagedRun
  mut managed_return : Result[Unit, @local.ClientInstalledManagedRunIssue]?
  finish : (Result[Unit, @local.ClientInstalledManagedRunIssue]) -> Bool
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
pub fn NativeLocalResidentSourceRun::has_acquisition_failure(
  self : Self,
) -> Bool {
  self.acquisition_failure is Some(_)
}

///|
pub fn NativeLocalResidentSourceRun::close_work(self : Self) -> Bool {
  if self.work is Some(work) {
    if !work.close() {
      return false
    }
    self.work = None
    if self.acquisition_failure is Some(failure) {
      failure.managed_return = Some(
        @local.retire_installed_managed_run(failure.managed),
      )
    }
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

///|
/// The caller has returned the execution scope and still holds the Store.
pub fn NativeLocalResidentSourceRun::finish_acquisition_failure(
  self : Self,
) -> Bool {
  guard self.acquisition_failure is Some(failure) else { return true }
  guard failure.managed_return is Some(returned) && (failure.finish)(returned) else {
    return false
  }
  self.acquisition_failure = None
  true
}
