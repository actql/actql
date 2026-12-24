///|
pub(all) enum Position {
  Cursor(String)
  More
  Verify(@http.Request, VerificationContinuation)
  Done
}

///|
// A successful verification either completes this read or opens its next page.
pub(all) enum VerificationContinuation {
  FinishAfterVerification
  // Allow an empty next page to confirm exhaustion at the exact row limit.
  NextAfterVerification(String?)
}

///|
pub(all) enum Page[Payload] {
  Observation
  ContinuePage
  Verified
  RetryAfter(Int64)
  Followups(ReadFollowups)
  ContinueFollowup(FollowupContinuation)
  Rows(Payload, Int32, Position, String)
}

///|
pub(all) struct ReadFollowup {
  request : @http.Request
  key : String
}

///|
pub(all) struct ReadFollowups {
  requests : FixedArray[ReadFollowup]
  after : Position
}

///|
/// Continue the same original child or drain its dependent reads before
/// completing it. Each response still returns to the same custody.
pub(all) enum FollowupContinuation {
  Next(@http.Request)
  Children(FixedArray[ReadFollowup])
}

///|
priv struct PendingReadFollowups {
  requests : FixedArray[ReadFollowup]
  after : Position?
  mut index : Int32
  mut next : @http.Request?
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
  followup_key : String?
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
  NestedFollowups
  VerificationMismatch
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
    Provider(_, _)
    | RateLimited(_)
    | Allowance(_)
    | PageLimit
    | DuplicateKey
    | NestedFollowups
    | VerificationMismatch => None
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
  let child_keys = Set([])
  let followups : Array[PendingReadFollowups] = []
  let mut verification : (@http.Request, VerificationContinuation)? = None
  let mut after = None
  let mut page = 1
  let mut last_quota = None
  let mut leading_use = None
  let mut done = false
  let stop = issue => { issue, accepted, unfetched: { after, page, }, }
  let position = () => ReadPosition::{
    cursor: after,
    remaining_rows: sequence.remaining_rows(),
    page,
    followup_key: followups.last().map(batch => batch.requests[batch.index].key),
  }
  let cursor = position => {
    match position {
      Cursor(cursor) => Some(cursor)
      Verify(_, NextAfterVerification(next)) => next
      More | Verify(_, FinishAfterVerification) | Done => None
    }
  }
  let advance = position => {
    match position {
      Done => done = true
      Verify(request, continuation) =>
        verification = Some((request, continuation))
      More | Cursor(_) => {
        after = cursor(position)
        page += 1
      }
    }
  }
  let finish_followup = () => {
    while followups.last() is Some(batch) {
      batch.index += 1
      batch.next = None
      if batch.index < batch.requests.length() {
        break
      }
      ignore(followups.pop())
      if batch.after is Some(after) {
        advance(after)
      }
    }
  }
  let check_children = (requests : FixedArray[ReadFollowup], remaining) => {
    guard requests.length() <= remaining else {
      return Err(stop(Allowance(RequestLimit)))
    }
    for child in requests {
      if child_keys.contains(child.key) {
        return Err(stop(DuplicateKey))
      }
      child_keys.insert(child.key)
    }
    Ok(())
  }
  let next_page_refusal = allow_empty => {
    if max_pages is Some(limit) && page >= limit {
      Some(PageLimit)
    } else if !allow_empty &&
      max_pages is Some(_) &&
      sequence.remaining_rows() == 0L {
      Some(Allowance(RowLimit))
    } else {
      None
    }
  }
  let admit_page = (rows, position) => {
    if sequence.accept_page(rows~, next_cursor=cursor(position))
      is Refused(issue) {
      return Err(stop(Allowance(issue)))
    }
    if position is (More | Cursor(_)) && next_page_refusal(false) is Some(issue) {
      return Err(stop(issue))
    }
    Ok(())
  }
  let next = _ => {
    if done {
      return Ok(None)
    }
    let request = match followups.last() {
      Some(batch) => {
        if (custody.current)() is Err(cause) {
          return Err(stop(Exchange(cause)))
        }
        batch.next.unwrap_or_else(() => batch.requests[batch.index].request)
      }
      None if verification is Some((request, _)) => {
        if (custody.current)() is Err(cause) {
          return Err(stop(Exchange(cause)))
        }
        request
      }
      None =>
        match (declared.next)(position()) {
          Ok(Some(request)) => request
          Ok(None) => return Ok(None)
          Err(issue) => return Err(stop(Provider(issue, last_quota)))
        }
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
      Ok(Verified) if verification is None =>
        return Err(stop(VerificationMismatch))
      Ok(Observation | ContinuePage | RetryAfter(_) | Verified) as observed => {
        if verification is Some(_) &&
          (observed is Ok(Observation) || observed is Ok(ContinuePage)) {
          return Err(stop(VerificationMismatch))
        }
        if observed is Ok(ContinuePage) && leading_use is None {
          leading_use = Some(receipt.use_cid)
        }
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
        if observed is Ok(Verified) && verification is Some((_, continuation)) {
          verification = None
          match continuation {
            FinishAfterVerification => advance(Done)
            NextAfterVerification(next) => {
              let refusal = next_page_refusal(true)
              advance(next.map_or(More, value => Cursor(value)))
              if refusal is Some(issue) {
                return Err(stop(issue))
              }
            }
          }
        }
      }
      Ok(Followups(_) | ContinueFollowup(_) | Rows(_, _, _, _)) if verification
        is Some(_) => return Err(stop(VerificationMismatch))
      Ok(Followups(next)) => {
        guard followups.is_empty() else { return Err(stop(NestedFollowups)) }
        if check_children(next.requests, spend.remaining_requests) is Err(issue) {
          return Err(issue)
        }
        if admit_page(0, next.after) is Err(issue) {
          return Err(issue)
        }
        if (custody.observe)(evidence, None) is Err(cause) {
          return Err(stop(Observation(cause)))
        }
        if (custody.current)() is Err(cause) {
          return Err(stop(Observation(cause)))
        }
        if next.requests.is_empty() {
          advance(next.after)
        } else {
          followups.push({
            requests: next.requests.copy(),
            after: Some(next.after),
            index: 0,
            next: None,
          })
        }
      }
      Ok(ContinueFollowup(step)) => {
        guard followups.last() is Some(batch) else {
          return Err(stop(NestedFollowups))
        }
        if step is Children(requests) &&
          check_children(requests, spend.remaining_requests) is Err(issue) {
          return Err(issue)
        }
        if (custody.observe)(evidence, None) is Err(cause) {
          return Err(stop(Observation(cause)))
        }
        if (custody.current)() is Err(cause) {
          return Err(stop(Observation(cause)))
        }
        match step {
          Next(request) => batch.next = Some(request)
          Children(requests) if requests.is_empty() => finish_followup()
          Children(requests) =>
            followups.push({
              requests: requests.copy(),
              after: None,
              index: 0,
              next: None,
            })
        }
      }
      Ok(Rows(payload, rows, position, use_cid)) => {
        if !followups.is_empty() && position is Verify(_, _) {
          return Err(stop(VerificationMismatch))
        }
        // The listing owns the cursor and page position while a child's data
        // owns only the row allowance for its original response.
        let admitted = if !followups.is_empty() {
          admit_page(rows, Done)
        } else {
          admit_page(rows, position)
        }
        if admitted is Err(issue) {
          return Err(issue)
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
          accepted.push({ page, use_cid: leading_use.unwrap_or(use_cid), rows, })
        }
        leading_use = None
        if followups.is_empty() {
          advance(position)
        } else {
          finish_followup()
        }
      }
    }
    Ok(())
  }).map(_ => accepted)
}
