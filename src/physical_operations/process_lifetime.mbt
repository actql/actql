///|
/// A stop request and an acknowledged exit are independent. Only an
/// observation of process exit (or a known unstarted launch) settles custody.
struct ProcessLifetime[Exit] {
  mut stopping : Bool
  mut observed_exit : Exit?
}

///|
pub fn[Exit] ProcessLifetime::new() -> ProcessLifetime[Exit] {
  { stopping: false, observed_exit: None, }
}

///|
pub fn[Exit] ProcessLifetime::stopping(self : ProcessLifetime[Exit]) -> Bool {
  self.stopping
}

///|
pub fn[Exit] ProcessLifetime::observed_exit(
  self : ProcessLifetime[Exit],
) -> Exit? {
  self.observed_exit
}

///|
pub fn[Exit] ProcessLifetime::begin_stop(self : ProcessLifetime[Exit]) -> Bool {
  if self.stopping {
    return false
  }
  self.stopping = true
  true
}

///|
pub fn[Exit] ProcessLifetime::acknowledge_exit(
  self : ProcessLifetime[Exit],
  exit : Exit,
) -> Bool {
  if self.observed_exit is Some(_) {
    return false
  }
  self.observed_exit = Some(exit)
  self.stopping = true
  true
}

///|
pub fn[Exit, Failure] ProcessLifetime::wait(
  self : ProcessLifetime[Exit],
  observe : () -> Result[Exit?, Failure],
  interrupted : (Failure) -> Bool,
) -> Result[Exit?, Failure] {
  if self.observed_exit is Some(_) {
    return Ok(self.observed_exit)
  }
  match retry_interrupted(observe, interrupted) {
    Ok(Some(exit)) => {
      ignore(self.acknowledge_exit(exit))
      Ok(Some(exit))
    }
    other => other
  }
}

///|
/// A signal is sent only while no observed exit has settled the child.
pub fn[Exit] ProcessLifetime::signal(
  self : ProcessLifetime[Exit],
  send : () -> Bool,
) -> Bool {
  self.observed_exit is None && send()
}
