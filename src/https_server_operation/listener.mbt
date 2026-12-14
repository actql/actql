///|
pub struct ListenerProgress {
  priv mut accepting : Bool
  priv mut listener_closed : Bool
  priv mut finished : Bool
}

///|
pub fn ListenerProgress::new() -> ListenerProgress {
  { accepting: true, listener_closed: false, finished: false, }
}

///|
pub fn ListenerProgress::accepting(self : ListenerProgress) -> Bool {
  self.accepting
}

///|
pub fn ListenerProgress::stop_admission(self : ListenerProgress) -> Bool {
  let changed = self.accepting
  self.accepting = false
  changed
}

///|
pub fn ListenerProgress::listener_closed(self : ListenerProgress) -> Bool {
  self.listener_closed
}

///|
pub fn ListenerProgress::record_listener_closed(
  self : ListenerProgress,
) -> Unit {
  self.listener_closed = true
}

///|
pub fn ListenerProgress::finished(self : ListenerProgress) -> Bool {
  self.finished
}

///|
pub fn ListenerProgress::finish(self : ListenerProgress) -> Unit {
  self.finished = true
}

///|
pub fn ListenerProgress::draining(
  self : ListenerProgress,
  outstanding : Int32,
) -> Bool {
  !self.accepting && outstanding > 0
}
