///|
pub(all) enum SessionIssue {
  Cancelled
  SessionClosed
}

///|
pub struct SessionProgress {
  priv mut active : Bool
  priv mut cancelled : Bool
  priv mut command_open : Bool
  priv mut physical_pending : Bool
}

///|
pub fn SessionProgress::new(cancelled : Bool) -> SessionProgress {
  { active: true, cancelled, command_open: false, physical_pending: false, }
}

///|
pub fn SessionProgress::current(
  self : SessionProgress,
) -> Result[Unit, SessionIssue] {
  if self.cancelled {
    Err(Cancelled)
  } else if !self.active {
    Err(SessionClosed)
  } else {
    Ok(())
  }
}

///|
pub fn SessionProgress::is_cancelled(self : SessionProgress) -> Bool {
  self.cancelled
}

///|
pub fn SessionProgress::command_pending(self : SessionProgress) -> Bool {
  self.command_open
}

///|
pub fn SessionProgress::begin(self : SessionProgress) -> Unit {
  self.command_open = true
}

///|
pub fn SessionProgress::end(self : SessionProgress) -> Unit {
  self.command_open = false
}

///|
pub fn SessionProgress::physical_pending(
  self : SessionProgress,
  pending : Bool,
) -> Unit {
  self.physical_pending = pending
}

///|
pub fn SessionProgress::cancel(self : SessionProgress) -> Bool {
  self.cancelled = true
  self.active && self.physical_pending
}

///|
pub fn SessionProgress::close(self : SessionProgress) -> Bool {
  self.active = false
  self.physical_pending
}

///|
pub struct CancellationWait {
  priv mut armed : Bool
  priv mut settled : Bool
}

///|
pub fn CancellationWait::new() -> CancellationWait {
  { armed: false, settled: false, }
}

///|
pub fn CancellationWait::arm(self : CancellationWait) -> Bool {
  if self.armed || self.settled {
    return false
  }
  self.armed = true
  true
}

///|
pub fn CancellationWait::settle(self : CancellationWait) -> Unit {
  self.settled = true
}

///|
pub fn CancellationWait::pending(self : CancellationWait) -> Bool {
  !self.settled
}
