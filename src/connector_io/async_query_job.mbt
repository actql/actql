///|
fn query_component_unreserved(n : Int32) -> Bool {
  (n >= 65 && n <= 90) ||
  (n >= 97 && n <= 122) ||
  (n >= 48 && n <= 57) ||
  n == 45 ||
  n == 46 ||
  n == 95 ||
  n == 126
}

///|
/// Preserve a provider's opaque identifier as one bounded URL component.
pub fn encode_async_query_component(
  text : String,
  max_bytes : Int32,
) -> String? {
  let bytes = @utf8.encode(text)
  let mut remaining = max_bytes
  for byte in bytes {
    let n = byte.to_int()
    let used = if query_component_unreserved(n) { 1 } else { 3 }
    if used > remaining {
      return None
    }
    remaining -= used
  }
  let out = StringBuilder()
  let hex = "0123456789ABCDEF"
  for byte in bytes {
    let n = byte.to_int()
    if query_component_unreserved(n) {
      out.write_char(n.to_char().unwrap())
    } else {
      out.write_char('%')
      out.write_char(hex[n / 16].to_int().to_char().unwrap())
      out.write_char(hex[n % 16].to_int().to_char().unwrap())
    }
  }
  Some(out.to_string())
}

///|
/// A cursor is provider data. The driver owns when a cursor can be used.
pub(all) enum AsyncQueryPhase[Cursor] {
  SubmitQuery
  PollQuery
  ReadQueryPage(Cursor)
}

///|
/// The provider classifies an admitted response into one of the known outcomes.
pub(all) enum AsyncQueryProgress[Cursor] {
  JobRunning
  JobFailed
  FirstPageReady(Cursor)
  PagePending
  PageAccepted(Cursor?)
}

///|
pub fn[Cursor] AsyncQueryPhase::advance(
  self : AsyncQueryPhase[Cursor],
  progress : AsyncQueryProgress[Cursor],
) -> Result[AsyncQueryPhase[Cursor]?, Unit] {
  match (self, progress) {
    (_, JobFailed) => Ok(None)
    (SubmitQuery | PollQuery, JobRunning) => Ok(Some(PollQuery))
    (SubmitQuery | PollQuery, FirstPageReady(cursor)) =>
      Ok(Some(ReadQueryPage(cursor)))
    (ReadQueryPage(cursor), PagePending) => Ok(Some(ReadQueryPage(cursor)))
    (_, PageAccepted(Some(cursor))) => Ok(Some(ReadQueryPage(cursor)))
    (_, PageAccepted(None)) => Ok(None)
    _ => Err(())
  }
}

///|
pub(all) enum AsyncQueryIssue {
  PendingRequest
  RequestLimit
  WrongRequest
  WrongResponse
  AlreadyAttempted
  NotAttempted
  AlreadyObserved
}

///|
pub(all) enum AsyncQueryOperationIssue[Issue] {
  Admission(AsyncQueryIssue)
  Operation(Issue)
}

///|
pub struct AsyncQueryDispatch[Cursor, Material] {
  priv phase : AsyncQueryPhase[Cursor]
  priv sequence : Int32
  priv material : Material
  priv mut attempted : Bool
  priv mut observed : Bool
}

///|
pub struct AsyncQueryReply[Charge] {
  priv charge : Charge
  priv mut consumed : Bool
}

///|
/// One nominal query keeps its selected request and charged response until the
/// provider admits that exact response. An unknown result closes progression.
pub struct AsyncQueryJob[Cursor, Material, Charge] {
  priv request_limit : Int32
  priv mut issued : Int32
  priv mut next : AsyncQueryPhase[Cursor]?
  priv mut pending : AsyncQueryDispatch[Cursor, Material]?
  priv mut observed_request : AsyncQueryDispatch[Cursor, Material]?
  priv mut reply : AsyncQueryReply[Charge]?
  priv mut unknown : Bool
}

///|
pub fn[Cursor, Material, Charge] AsyncQueryJob::new(
  request_limit : Int32,
) -> AsyncQueryJob[Cursor, Material, Charge] {
  {
    request_limit,
    issued: 0,
    next: Some(SubmitQuery),
    pending: None,
    observed_request: None,
    reply: None,
    unknown: false,
  }
}

///|
pub fn[Cursor, Material, Charge, Issue] AsyncQueryJob::select(
  self : AsyncQueryJob[Cursor, Material, Charge],
  prepare : (AsyncQueryPhase[Cursor]) -> Result[Material, Issue],
) -> Result[
  AsyncQueryDispatch[Cursor, Material]?,
  AsyncQueryOperationIssue[Issue],
] {
  if self.pending is Some(_) || self.observed_request is Some(_) {
    return Err(Admission(PendingRequest))
  }
  guard self.next is Some(phase) else { return Ok(None) }
  if self.issued >= self.request_limit {
    return Err(Admission(RequestLimit))
  }
  let material = match prepare(phase) {
    Ok(material) => material
    Err(issue) => return Err(Operation(issue))
  }
  let request = {
    phase,
    sequence: self.issued,
    material,
    attempted: false,
    observed: false,
  }
  self.pending = Some(request)
  self.issued += 1
  self.next = None
  Ok(Some(request))
}

///|
pub fn[Cursor, Material] AsyncQueryDispatch::details(
  self : AsyncQueryDispatch[Cursor, Material],
) -> (AsyncQueryPhase[Cursor], Int32, Material) {
  (self.phase, self.sequence, self.material)
}

///|
fn[Cursor, Material, Charge] AsyncQueryJob::matches(
  self : AsyncQueryJob[Cursor, Material, Charge],
  request : AsyncQueryDispatch[Cursor, Material],
) -> Bool {
  self.pending is Some(original) && physical_equal(original, request)
}

///|
pub fn[Cursor, Material, Charge] AsyncQueryJob::matches_unattempted_submit(
  self : AsyncQueryJob[Cursor, Material, Charge],
  request : AsyncQueryDispatch[Cursor, Material],
) -> Bool {
  self.matches(request) &&
  request.phase is SubmitQuery &&
  request.sequence == 0 &&
  !request.attempted &&
  !request.observed
}

///|
pub fn[Cursor, Material, Charge] AsyncQueryJob::before_submit(
  self : AsyncQueryJob[Cursor, Material, Charge],
) -> Bool {
  self.reply is None &&
  (match self.pending {
    None => self.issued == 0 && self.next is Some(SubmitQuery)
    Some(request) =>
      self.issued == 1 && self.matches_unattempted_submit(request)
  })
}

///|
pub fn[Cursor, Material, Charge] AsyncQueryJob::attempt(
  self : AsyncQueryJob[Cursor, Material, Charge],
  request : AsyncQueryDispatch[Cursor, Material],
) -> Result[Unit, AsyncQueryIssue] {
  if !self.matches(request) {
    return Err(WrongRequest)
  }
  if request.observed {
    return Err(AlreadyObserved)
  }
  if request.attempted {
    return Err(AlreadyAttempted)
  }
  request.attempted = true
  Ok(())
}

///|
/// The shared Host records the exact submit on the original Run before it
/// can enter the physical port. A refusal or unconfirmed Write consumes the
/// local submit selection without entering it. Polls and pages do not create
/// another submit record.
pub fn[Cursor, Material, Charge, Issue] AsyncQueryJob::attempt_with_original(
  self : AsyncQueryJob[Cursor, Material, Charge],
  request : AsyncQueryDispatch[Cursor, Material],
  record_submit : (Material) -> Result[Unit, Issue],
) -> Result[Unit, AsyncQueryOperationIssue[Issue]] {
  self
  .attempt(request)
  .map_err(issue => Admission(issue))
  .bind(_ => {
    if !(request.phase is SubmitQuery) {
      return Ok(())
    }
    match record_submit(request.material) {
      Ok(_) => Ok(())
      Err(issue) => {
        self.pending = None
        Err(Operation(issue))
      }
    }
  })
}

///|
pub fn[Cursor, Material, Charge, Issue] AsyncQueryJob::observe(
  self : AsyncQueryJob[Cursor, Material, Charge],
  request : AsyncQueryDispatch[Cursor, Material],
  charge : () -> Result[Charge, Issue],
) -> Result[AsyncQueryReply[Charge], AsyncQueryOperationIssue[Issue]] {
  if request.observed {
    return Err(Admission(AlreadyObserved))
  }
  if !self.matches(request) {
    return Err(Admission(WrongRequest))
  }
  if !request.attempted {
    return Err(Admission(NotAttempted))
  }
  request.observed = true
  self.pending = None
  match charge() {
    Ok(charge) => {
      let reply = { charge, consumed: false, }
      self.observed_request = Some(request)
      self.reply = Some(reply)
      Ok(reply)
    }
    Err(issue) => Err(Operation(issue))
  }
}

///|
pub fn[Cursor, Material, Charge] AsyncQueryJob::consume(
  self : AsyncQueryJob[Cursor, Material, Charge],
  reply : AsyncQueryReply[Charge],
) -> Result[Charge, AsyncQueryIssue] {
  if reply.consumed {
    return Err(AlreadyObserved)
  }
  guard self.reply is Some(original) && physical_equal(reply, original) else {
    return Err(WrongResponse)
  }
  reply.consumed = true
  self.reply = None
  Ok(reply.charge)
}

///|
pub fn[Cursor, Material, Charge] AsyncQueryJob::advance(
  self : AsyncQueryJob[Cursor, Material, Charge],
  request : AsyncQueryDispatch[Cursor, Material],
  progress : AsyncQueryProgress[Cursor],
) -> Bool {
  guard self.reply is None &&
    self.observed_request is Some(original) &&
    physical_equal(request, original) else {
    return false
  }
  match request.phase.advance(progress) {
    Ok(next) => {
      self.observed_request = None
      self.next = next
      true
    }
    Err(_) => false
  }
}

///|
pub fn[Cursor, Material, Charge] AsyncQueryJob::lose_response(
  self : AsyncQueryJob[Cursor, Material, Charge],
  request : AsyncQueryDispatch[Cursor, Material],
) -> Result[Unit, AsyncQueryIssue] {
  if !self.matches(request) {
    return Err(WrongRequest)
  }
  if !request.attempted {
    return Err(NotAttempted)
  }
  request.observed = true
  self.pending = None
  self.unknown = true
  self.next = None
  Ok(())
}

///|
pub fn[Cursor, Material, Charge] AsyncQueryJob::interrupt(
  self : AsyncQueryJob[Cursor, Material, Charge],
) -> Unit {
  self.next = None
  self.observed_request = None
}

///|
pub fn[Cursor, Material, Charge] AsyncQueryJob::is_unknown(
  self : AsyncQueryJob[Cursor, Material, Charge],
) -> Bool {
  self.unknown
}

///|
pub fn[Cursor, Material, Charge] AsyncQueryJob::is_idle(
  self : AsyncQueryJob[Cursor, Material, Charge],
) -> Bool {
  self.pending is None && self.observed_request is None && self.next is None
}

///|
pub(all) enum AsyncQueryWait {
  AfterFollowUp
  WhilePending
}

///|
pub(all) enum AsyncQueryObservation {
  ProviderPending
  ProviderReceived
}

///|
/// The submit callback owns the original journal-authorized send. The driver
/// waits at the shared boundary after admission and before the next request.
pub async fn[Request, Issue] drive_async_query_job(
  next : () -> Result[Request?, Issue],
  submit : async (Request) -> Result[AsyncQueryObservation, Issue],
  follow_up : async (Request) -> Result[AsyncQueryObservation, Issue],
  wait_policy : AsyncQueryWait,
  poll_delay_ms : Int32,
  wait : async (Int32) -> Result[Unit, Issue],
) -> Result[Unit, Issue] {
  drive_http_pages(_ => next(), async fn(request, index) {
    let result = if index == 0 { submit(request) } else { follow_up(request) }
    let observation = match result {
      Ok(observation) => observation
      Err(issue) => return Err(issue)
    }
    let should_wait = match wait_policy {
      AfterFollowUp => index != 0
      WhilePending => observation is ProviderPending
    }
    if should_wait &&
      http_read_poll_delay(FollowUpReceived, poll_delay_ms) is Some(ms) {
      wait(ms)
    } else {
      Ok(())
    }
  })
}
