///|
pub(all) enum Position {
  Cursor(String)
  More
  Done
}

///|
pub(all) enum Page[Row] {
  Observation
  Rows(Array[Row], Position, String)
}

///|
pub(all) struct Declaration[Row, Issue, Quota] {
  next : (String?) -> Result[@http.Request?, Issue]
  accept : (@http.Receipt, Int32) -> Result[Page[Row], Issue]
  inspect : (@http.Response) -> Result[Quota, Issue]
  exhausted : (Quota) -> Bool
}

///|
pub(all) struct Custody[Row, Cause] {
  current : () -> Result[Unit, Cause]
  observe : async () -> Result[Unit, Cause] noraise
  consume : async (Array[Row], Int32) -> Result[Unit, Cause] noraise
}

///|
pub(all) enum ReadIssue[Issue, Quota, Cause] {
  Provider(Issue, Quota?)
  RateLimited(Quota)
  Allowance(@sequence.Refusal)
  Exchange(Cause)
  Observation(Cause)
  Page(Cause)
}

///|
pub(all) struct AcceptedPage {
  page : Int32
  use_cid : String
  rows : Int32
}

///|
pub(all) struct Unfetched {
  after : String?
  page : Int32
}

///|
pub(all) struct Stopped[Issue, Quota, Cause] {
  issue : ReadIssue[Issue, Quota, Cause]
  accepted : Array[AcceptedPage]
  unfetched : Unfetched
}

///|
/// The typed stop a registered reader returns after projecting its diagnostic.
pub(all) struct ReadFailure[Diagnostic, Cause] {
  diagnostic : Diagnostic
  cause : Cause?
  accepted : Array[AcceptedPage]
  unfetched : Unfetched
}

///|
pub fn[Issue, Quota, Cause, Diagnostic] Stopped::report(
  self : Self[Issue, Quota, Cause],
  describe : (ReadIssue[Issue, Quota, Cause]) -> Diagnostic,
) -> ReadFailure[Diagnostic, Cause] {
  let cause = match self.issue {
    Exchange(cause) | Observation(cause) | Page(cause) => Some(cause)
    Provider(_, _) | RateLimited(_) | Allowance(_) => None
  }
  {
    diagnostic: describe(self.issue),
    cause,
    accepted: self.accepted,
    unfetched: self.unfetched,
  }
}

///|
/// Each physical response is either consumed as an observation or delivered
/// with its completed logical page. A stop reports only pages already delivered.
pub async fn[Row, Issue, Quota, Cause] read(
  declared : Declaration[Row, Issue, Quota],
  limits : @sequence.Limits,
  http : @http.Http[Cause],
  custody : Custody[Row, Cause],
) -> Result[Array[AcceptedPage], Stopped[Issue, Quota, Cause]] noraise {
  let sequence = @sequence.start(limits)
  let accepted = []
  let mut after = None
  let mut page = 1
  let mut last_quota = None
  let mut done = false
  let stop = issue => { issue, accepted, unfetched: { after, page, }, }
  let next = _ => {
    if done {
      return Ok(None)
    }
    let request = match (declared.next)(after) {
      Ok(Some(request)) => request
      Ok(None) => return Ok(None)
      Err(issue) => return Err(stop(Provider(issue, last_quota)))
    }
    if last_quota is Some(quota) && (declared.exhausted)(quota) {
      return Err(stop(RateLimited(quota)))
    }
    let spend = match sequence.spend_requests() {
      Ok(spend) => spend
      Err(issue) => return Err(stop(Allowance(issue)))
    }
    Ok(Some((request, spend)))
  }
  @http.drive_http_pages_noraise(next, async fn(entry, _) noraise {
    let (request, spend) = entry
    let receipt = match http(request, spend.first_ordinal) {
      Ok(receipt) => receipt
      Err(cause) => return Err(stop(Exchange(cause)))
    }
    match (custody.current)() {
      Err(cause) => return Err(stop(Exchange(cause)))
      Ok(_) => ()
    }
    match (declared.inspect)(receipt.response) {
      Ok(quota) => last_quota = Some(quota)
      Err(issue) => return Err(stop(Provider(issue, None)))
    }
    match (declared.accept)(receipt, spend.remaining_requests) {
      Err(issue) => return Err(stop(Provider(issue, last_quota)))
      Ok(Observation) => {
        match (custody.observe)() {
          Err(cause) => return Err(stop(Observation(cause)))
          Ok(_) => ()
        }
        match (custody.current)() {
          Err(cause) => return Err(stop(Observation(cause)))
          Ok(_) => ()
        }
      }
      Ok(Rows(rows, position, use_cid)) => {
        let next_cursor = match position {
          Cursor(cursor) => Some(cursor)
          More | Done => None
        }
        if sequence.accept_page(rows=rows.length(), next_cursor~)
          is Refused(issue) {
          return Err(stop(Allowance(issue)))
        }
        match (custody.consume)(rows, page) {
          Err(cause) => return Err(stop(Page(cause)))
          Ok(_) => ()
        }
        match (custody.current)() {
          Err(cause) => return Err(stop(Page(cause)))
          Ok(_) => ()
        }
        accepted.push({ page, use_cid, rows: rows.length(), })
        if position is Done {
          done = true
        } else {
          after = next_cursor
          page += 1
        }
      }
    }
    Ok(())
  }).map(_ => accepted)
}
