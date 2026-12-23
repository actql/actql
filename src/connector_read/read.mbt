///|
pub(all) enum Position {
  Cursor(String)
  More
  Done
}

///|
pub(all) enum Page[Payload] {
  Observation
  RetryAfter(Int64)
  Rows(Payload, Int32, Position, String)
}

///|
pub(all) struct Declaration[Payload, Issue, Quota] {
  next : (String?) -> Result[@http.Request?, Issue]
  accept : (@http.Receipt, Int32) -> Result[Page[Payload], Issue]
  inspect : (@http.Response) -> Result[Quota, Issue]
  exhausted : (Quota) -> Bool
}

///|
pub(all) struct Custody[Payload, Cause] {
  current : () -> Result[Unit, Cause]
  observe : async () -> Result[Unit, Cause] noraise
  consume : async (Payload, Int32) -> Result[Unit, Cause] noraise
}

///|
pub(all) struct ReadPosition {
  cursor : String?
  remaining_rows : Int64
  page : Int32
}

///|
pub(all) struct ReadDeclaration[Payload, Evidence, Issue, Quota] {
  next : (ReadPosition) -> Result[@http.Request?, Issue]
  accept : (@http.Receipt, Evidence, ReadPosition, Int32) -> Result[
    Page[Payload],
    Issue,
  ]
  inspect : (@http.Response) -> Result[Quota, Issue]
  exhausted : (Quota) -> Bool
  keys : (Payload) -> Array[String]?
}

///|
pub(all) struct ReadCustody[Payload, Evidence, Cause] {
  current : () -> Result[Unit, Cause]
  observe : async (Evidence, Int64?) -> Result[Unit, Cause] noraise
  consume : async (Payload, Evidence, Int32) -> Result[Unit, Cause] noraise
}

///|
pub(all) enum ReadIssue[Issue, Quota, Cause] {
  Provider(Issue, Quota?)
  RateLimited(Quota)
  Allowance(@sequence.Refusal)
  PageLimit
  DuplicateKey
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
    Provider(_, _) | RateLimited(_) | Allowance(_) | PageLimit | DuplicateKey =>
      None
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
pub async fn[Payload, Issue, Quota, Cause] read(
  declared : Declaration[Payload, Issue, Quota],
  limits : @sequence.Limits,
  http : @http.Http[Cause],
  custody : Custody[Payload, Cause],
) -> Result[Array[AcceptedPage], Stopped[Issue, Quota, Cause]] noraise {
  read_with_evidence(
    {
      next: position => (declared.next)(position.cursor),
      accept: (receipt, _, _, remaining) => {
        (declared.accept)(receipt, remaining)
      },
      inspect: declared.inspect,
      exhausted: declared.exhausted,
      keys: _ => None,
    },
    limits,
    (request, ordinal) => http(request, ordinal).map(receipt => (receipt, ())),
    {
      current: custody.current,
      observe: (_, _) => (custody.observe)(),
      consume: (payload, _, page) => (custody.consume)(payload, page),
    },
  )
}

///|
/// Carry the exact physical evidence from a response to its one consumer.
/// Cursor, page and row admission belong here before delivering any payload.
pub async fn[Payload, Evidence, Issue, Quota, Cause] read_with_evidence(
  declared : ReadDeclaration[Payload, Evidence, Issue, Quota],
  limits : @sequence.Limits,
  http : async (@http.Request, Int32) -> Result[
    (@http.Receipt, Evidence),
    Cause,
  ] noraise,
  custody : ReadCustody[Payload, Evidence, Cause],
  max_pages~ : Int32? = None,
  retain_accepted~ : Bool = true,
) -> Result[Array[AcceptedPage], Stopped[Issue, Quota, Cause]] noraise {
  let sequence = @sequence.start(limits)
  let accepted = []
  let keys = Set([])
  let mut after = None
  let mut page = 1
  let mut last_quota = None
  let mut done = false
  let stop = issue => { issue, accepted, unfetched: { after, page, }, }
  let position = () => ReadPosition::{
    cursor: after,
    remaining_rows: sequence.remaining_rows(),
    page,
  }
  let next = _ => {
    if done {
      return Ok(None)
    }
    let request = match (declared.next)(position()) {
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
    let (receipt, evidence) = match http(request, spend.first_ordinal) {
      Ok(value) => value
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
    match
      (declared.accept)(receipt, evidence, position(), spend.remaining_requests) {
      Err(issue) => return Err(stop(Provider(issue, last_quota)))
      Ok(Observation | RetryAfter(_)) as observed => {
        let delay = match observed {
          Ok(RetryAfter(delay)) => Some(delay)
          _ => None
        }
        match (custody.observe)(evidence, delay) {
          Err(cause) => return Err(stop(Observation(cause)))
          Ok(_) => ()
        }
        match (custody.current)() {
          Err(cause) => return Err(stop(Observation(cause)))
          Ok(_) => ()
        }
      }
      Ok(Rows(payload, rows, position, use_cid)) => {
        let next_cursor = match position {
          Cursor(cursor) => Some(cursor)
          More | Done => None
        }
        if sequence.accept_page(rows~, next_cursor~) is Refused(issue) {
          return Err(stop(Allowance(issue)))
        }
        if !(position is Done) {
          if max_pages is Some(limit) && page >= limit {
            return Err(stop(PageLimit))
          }
          if max_pages is Some(_) && sequence.remaining_rows() == 0L {
            return Err(stop(Allowance(RowLimit)))
          }
        }
        if (declared.keys)(payload) is Some(page_keys) {
          guard page_keys.length() == rows else {
            return Err(stop(DuplicateKey))
          }
          for identity in page_keys {
            if keys.contains(identity) {
              return Err(stop(DuplicateKey))
            }
            keys.insert(identity)
          }
        }
        match (custody.consume)(payload, evidence, page) {
          Err(cause) => return Err(stop(Page(cause)))
          Ok(_) => ()
        }
        match (custody.current)() {
          Err(cause) => return Err(stop(Page(cause)))
          Ok(_) => ()
        }
        if retain_accepted {
          accepted.push({ page, use_cid, rows, })
        }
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
