///|
struct ClientLocalConnectionOwner {
  mut accepting : Bool
  mut live_connections : Int32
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
  { accepting: true, live_connections: 0, }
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
  }
}

///|
/// A refused owner close leaves all existing connections usable.
/// A started close may be retried without admitting new connections.
pub fn ClientLocalConnectionOwner::begin_close(self : Self) -> Bool {
  if self.live_connections != 0 {
    return false
  }
  self.accepting = false
  true
}
