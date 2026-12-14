///|
priv enum ResponsePhase {
  AwaitingHead
  Writing
  Ended
}

///|
pub struct ResponseProgress {
  priv budget : BodyBudget?
  priv mut phase : ResponsePhase
}

///|
pub fn ResponseProgress::new(maximum : Int64?) -> ResponseProgress {
  { budget: maximum.map(BodyBudget::new), phase: AwaitingHead, }
}

///|
pub fn ResponseProgress::may_reply(
  self : ResponseProgress,
  headers_sent : Bool,
) -> Bool {
  self.phase is AwaitingHead && !headers_sent
}

///|
pub fn ResponseProgress::start(
  self : ResponseProgress,
  status : Int32,
  headers_sent : Bool,
  write_head : () -> Unit,
) -> Bool {
  if !self.may_reply(headers_sent) || status < 100 || status > 599 {
    return false
  }
  write_head()
  self.phase = Writing
  true
}

///|
fn ResponseProgress::accepts_bytes(
  self : ResponseProgress,
  bytes : Int64,
) -> Bool {
  match self.budget {
    Some(budget) => budget.accept(bytes)
    None => bytes >= 0L
  }
}

///|
pub fn ResponseProgress::write(self : ResponseProgress, bytes : Int64) -> Bool {
  self.phase is Writing && self.accepts_bytes(bytes)
}

///|
pub fn ResponseProgress::end(self : ResponseProgress) -> Bool {
  if !(self.phase is Writing) {
    return false
  }
  self.phase = Ended
  true
}

///|
pub fn valid_buffered_response(
  status : Int32,
  content_type : String,
  bytes : Int64,
  maximum : Int64,
) -> Bool {
  status >= 100 &&
  status <= 599 &&
  valid_native_text(content_type) &&
  bytes >= 0L &&
  bytes <= maximum
}

///|
/// Buffered Native responses are accepted by the physical listener atomically.
pub fn ResponseProgress::buffered(
  self : ResponseProgress,
  bytes : Int64,
) -> Bool {
  if !(self.phase is AwaitingHead) || !self.accepts_bytes(bytes) {
    return false
  }
  self.phase = Ended
  true
}
