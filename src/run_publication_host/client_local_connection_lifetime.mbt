///|
struct ClientLocalConnectionOwner {
  mut accepting : Bool
  mut live_connections : Int32
  returned : @async.Cond
}

///|
priv enum ClientLocalConnectionState {
  Open
  Sealed
  Released
}

///|
struct ClientLocalConnectionLease {
  owner : ClientLocalConnectionOwner
  mut state : ClientLocalConnectionState
}

///|
pub fn ClientLocalConnectionOwner::new() -> Self {
  { accepting: true, live_connections: 0, returned: @async.Cond(), }
}

///|
pub fn ClientLocalConnectionOwner::connect(
  self : Self,
) -> ClientLocalConnectionLease? {
  if !self.accepting || self.live_connections == 2147483647 {
    return None
  }
  self.live_connections += 1
  Some({ owner: self, state: Open, })
}

///|
pub fn ClientLocalConnectionLease::is_open(self : Self) -> Bool {
  self.state is Open
}

///|
pub fn ClientLocalConnectionLease::seal(self : Self) -> Unit {
  if self.state is Open {
    self.state = Sealed
  }
}

///|
/// Release after the original connection's cleanup has succeeded.
pub fn ClientLocalConnectionLease::release(self : Self) -> Unit {
  if self.state is Sealed {
    self.owner.live_connections -= 1
    self.state = Released
    if self.owner.live_connections == 0 {
      self.owner.returned.broadcast()
    }
  }
}

///|
/// A refused owner close leaves all existing connections usable.
/// A started close may be retried without admitting new connections.
pub fn ClientLocalConnectionOwner::begin_close(self : Self) -> Bool {
  if self.live_connections != 0 {
    return false
  }
  self.stop_accepting()
  true
}

///|
pub fn ClientLocalConnectionOwner::stop_accepting(self : Self) -> Unit {
  self.accepting = false
}

///|
/// A deadline retires only this wait. Outstanding leases still own return.
pub async fn ClientLocalConnectionOwner::await_returns(
  self : Self,
  milliseconds : Int32,
) -> Bool noraise {
  if self.live_connections == 0 {
    return true
  }
  (@async.with_timeout_opt(milliseconds, () => {
    while self.live_connections != 0 {
      self.returned.wait()
    }
  }) catch {
    _ => None
  })
  is Some(_)
}
