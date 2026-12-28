///|
/// A connector renders requests and projects accepted replies. The common
/// reader owns the one-shot submit, the accepted handle and the next phase.
pub(all) struct InstalledHttpAsyncQueryProjection {
  handle : String
  progress : @http.AsyncQueryProgress[String]
  response : InstalledHttpSourceConsumed
}

///|
/// Row admission can fail after the original provider job has finished.
/// A completed refusal carries the same bounded handle as a successful page.
pub(all) enum InstalledHttpAsyncQueryReply[Issue] {
  Projected(InstalledHttpAsyncQueryProjection)
  CompletedRefusal(String, Issue)
  OriginalMismatch
}

///|
pub(all) struct InstalledHttpAsyncQueryCodec[Issue] {
  ordered : InstalledHttpOrderedQuery?
  request : (@http.AsyncQueryPhase[String], String?, Int64) -> Result[
    InstalledHttpSourceRequest,
    Issue,
  ]
  consume : (
    @http.AsyncQueryPhase[String],
    String?,
    InstalledHttpSourceAcceptedReply,
    Int64,
  ) -> Result[InstalledHttpAsyncQueryReply[Issue], Issue]
}

///|
/// The same Run journal owns each write. An unconfirmed original or response
/// write never authorizes a subsequent provider request.
pub(all) enum InstalledHttpAsyncQueryObservation {
  BeforeSend(@http.Request)
  Accepted(String, String)
  Refused(Int32, String)
}

///|
pub type InstalledHttpAsyncQueryRecord = (InstalledHttpAsyncQueryObservation) -> Bool

///|
priv struct InstalledHttpAsyncQuery[Issue] {
  codec : InstalledHttpAsyncQueryCodec[Issue]
  record : InstalledHttpAsyncQueryRecord
  progress : @http.AsyncQueryJob[
    String,
    @http.Request,
    InstalledHttpSourceAcceptedReply,
  ]
  mut selected : @http.AsyncQueryDispatch[String, @http.Request]?
  mut accepted_handle : String?
  mut prepared : Bool
  mut entered : Bool
  mut completion_confirmed : Bool
}

///|
priv enum InstalledHttpAsyncQueryIssue[Issue] {
  State
  AttemptsExhausted
  OriginalUnavailable
  ProviderConfirmedFailure
  CodecRefused(Issue)
  CompletedCodecRefusal(Issue)
}

///|
fn[Issue] InstalledHttpAsyncQuery::new(
  codec : InstalledHttpAsyncQueryCodec[Issue],
  record : InstalledHttpAsyncQueryRecord,
  max_requests : Int32,
) -> InstalledHttpAsyncQuery[Issue] {
  {
    codec,
    record,
    progress: @http.AsyncQueryJob::new(max_requests),
    selected: None,
    accepted_handle: None,
    prepared: false,
    entered: false,
    completion_confirmed: false,
  }
}

///|
fn[Issue] InstalledHttpAsyncQuery::next(
  self : InstalledHttpAsyncQuery[Issue],
  bind : (InstalledHttpSourceRequest) -> @http.Request?,
  remaining : Int64,
) -> Result[@http.Request?, InstalledHttpAsyncQueryIssue[Issue]] {
  let selected = self.progress.select(phase => {
    (self.codec.request)(phase, self.accepted_handle, remaining)
    .map_err(issue => CodecRefused(issue))
    .bind(material => {
      guard bind(material) is Some(request) else { return Err(State) }
      match (phase, request.verb, self.accepted_handle) {
        (SubmitQuery, Post, None)
        | (PollQuery | ReadQueryPage(_), Get, Some(_)) => Ok(request)
        _ => Err(State)
      }
    })
  })
  match selected {
    Ok(request) => {
      self.selected = request
      self.prepared = false
      self.entered = false
      Ok(request.map(value => value.details().2))
    }
    Err(Operation(issue)) => Err(issue)
    Err(Admission(RequestLimit)) => Err(AttemptsExhausted)
    Err(Admission(_)) => Err(State)
  }
}

///|
fn[Issue] InstalledHttpAsyncQuery::prepare_attempt(
  self : InstalledHttpAsyncQuery[Issue],
  request : @http.Request,
) -> Bool {
  guard self.selected is Some(selected) &&
    physical_equal(selected.details().2, request) else {
    return false
  }
  if self.progress.attempt_with_original(selected, original => {
      if (self.record)(BeforeSend(original)) {
        Ok(())
      } else {
        Err(())
      }
    })
    is Ok(_) {
    self.prepared = true
    true
  } else {
    false
  }
}

///|
fn[Issue] InstalledHttpAsyncQuery::enter(
  self : InstalledHttpAsyncQuery[Issue],
) -> Bool {
  guard self.prepared && !self.entered else { return false }
  self.entered = true
  true
}

///|
fn[Issue] InstalledHttpAsyncQuery::unresolved(
  self : InstalledHttpAsyncQuery[Issue],
) -> Bool {
  !self.completion_confirmed &&
  (
    self.entered ||
    (self.accepted_handle is Some(_) && !self.progress.is_idle())
  )
}

///|
fn[Issue] InstalledHttpAsyncQuery::refuse(
  self : InstalledHttpAsyncQuery[Issue],
  receipt : @http.Receipt,
) -> Bool {
  guard self.entered &&
    self.selected is Some(selected) &&
    selected.details().0 is SubmitQuery &&
    receipt.response.status >= 300 &&
    receipt.response.status < 500 &&
    receipt.response.status != 408 else {
    return false
  }
  (self.record)(Refused(receipt.response.status, receipt.use_cid))
}

///|
fn async_query_projection_matches(
  progress : @http.AsyncQueryProgress[String],
  response : InstalledHttpSourceProjection,
) -> Bool {
  let position = match response {
    Rows(page) => Some(page.position)
    TypedRows(page) => Some(page.position)
    _ => None
  }
  match progress {
    JobRunning | JobFailed | FirstPageReady(_) | PagePending =>
      response is (Observation | ObservationAfter(_))
    PageAccepted(next) =>
      match (position, next) {
        (Some(Done), None) => true
        (Some(Cursor(cursor) | EmptyTail(cursor)), Some(expected)) =>
          cursor == expected
        _ => false
      }
  }
}

///|
fn[Issue] InstalledHttpAsyncQuery::consume(
  self : InstalledHttpAsyncQuery[Issue],
  reply : InstalledHttpSourceAcceptedReply,
  remaining : Int64,
) -> Result[InstalledHttpSourceConsumed, InstalledHttpAsyncQueryIssue[Issue]] {
  guard self.selected is Some(selected) else { return Err(State) }
  let charge = fn() -> Result[InstalledHttpSourceAcceptedReply, Unit] {
    Ok(reply)
  }
  guard self.progress.observe(selected, charge) is Ok(original) &&
    self.progress.consume(original) is Ok(accepted) else {
    return Err(State)
  }
  let (phase, _, _) = selected.details()
  let (handle, progress, response) = match
    (self.codec.consume)(phase, self.accepted_handle, accepted, remaining) {
    Ok(Projected(value)) => {
      guard async_query_projection_matches(
        value.progress,
        value.response.projection,
      ) else {
        return Err(State)
      }
      let response = if value.progress is JobFailed {
        Err(ProviderConfirmedFailure)
      } else {
        Ok(value.response)
      }
      (value.handle, value.progress, response)
    }
    Ok(CompletedRefusal(handle, issue)) =>
      (handle, PageAccepted(None), Err(CompletedCodecRefusal(issue)))
    Ok(OriginalMismatch) => return Err(State)
    Err(issue) => return Err(CodecRefused(issue))
  }
  guard !handle.is_empty() &&
    self.accepted_handle.map_or(true, expected => expected == handle) &&
    self.progress.advance(selected, progress) else {
    return Err(State)
  }
  if phase is SubmitQuery {
    guard (self.record)(Accepted(handle, accepted.receipt.use_cid)) else {
      return Err(OriginalUnavailable)
    }
    self.accepted_handle = Some(handle)
  }
  // Entering a result page requires a confirmed completion on this handle.
  if progress is (FirstPageReady(_) | PageAccepted(_) | JobFailed) {
    self.completion_confirmed = true
  }
  self.selected = None
  self.entered = false
  response
}
