///|
priv enum OriginalHttpDispatch {
  NotEntered
  Open
  Sending
  Closed(Bool)
}

///|
pub(all) enum HttpAcquisitionEnd {
  NotStarted
  Stopped
  Unknown
}

///|
pub struct HttpReadProgress {
  priv mut original : OriginalHttpDispatch
  priv mut attempted : Int32
  priv mut exchanges : Int32
  priv mut wire_bytes : Int64
  priv mut decoded_bytes : Int64
  priv mut response_lost : Bool
}

///|
pub fn HttpReadProgress::new() -> HttpReadProgress {
  {
    original: NotEntered,
    attempted: 0,
    exchanges: 0,
    wire_bytes: 0L,
    decoded_bytes: 0L,
    response_lost: false,
  }
}

///|
pub fn HttpReadProgress::open_original(self : Self) -> Bool {
  if self.original is NotEntered {
    self.original = Open
    true
  } else {
    false
  }
}

///|
pub fn HttpReadProgress::claim_original(self : Self) -> Bool {
  if self.original is Open {
    self.original = Sending
    true
  } else {
    false
  }
}

///|
pub fn HttpReadProgress::close_original(self : Self) -> Bool {
  let sent = self.original is Sending || self.original is Closed(true)
  if !(self.original is NotEntered) {
    self.original = Closed(sent)
  }
  sent
}

///|
pub fn HttpReadProgress::attempt(self : Self) -> Unit {
  self.attempted += 1
}

///|
pub fn HttpReadProgress::receive(self : Self, wire_bytes : Int32) -> Unit {
  self.exchanges += 1
  self.wire_bytes += wire_bytes.to_int64()
}

///|
pub fn HttpReadProgress::decode(self : Self, decoded_bytes : Int32) -> Unit {
  self.decoded_bytes += decoded_bytes.to_int64()
}

///|
pub fn HttpReadProgress::usage(self : Self) -> (Int32, Int64, Int64) {
  (self.exchanges, self.wire_bytes, self.decoded_bytes)
}

///|
pub fn HttpReadProgress::lose_response(self : Self) -> Unit {
  self.response_lost = true
}

///|
pub fn HttpReadProgress::end(
  self : Self,
  transport_stopped : Bool,
  remote_done : Bool,
) -> HttpAcquisitionEnd {
  if !transport_stopped ||
    self.response_lost ||
    self.original is Closed(false) ||
    self.original is Open ||
    (self.attempted != 0 && !remote_done) {
    Unknown
  } else if self.attempted == 0 {
    NotStarted
  } else {
    Stopped
  }
}

///|
pub(all) enum HttpReadCoding {
  Identity
  Gzip
}

///|
pub fn http_read_coding(name : String) -> HttpReadCoding? {
  // HTTP content coding names compare case-insensitively.
  match name.to_lower() {
    "identity" => Some(Identity)
    "gzip" => Some(Gzip)
    _ => None
  }
}
