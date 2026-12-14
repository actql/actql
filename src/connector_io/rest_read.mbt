///|
pub(all) enum RestResponseShape {
  ExactStatus(Int32)
  SuccessField(status~ : Int32, ok~ : String, error~ : String)
}

///|
pub(all) struct RestReadDefinition {
  operation : String
  origin : String
  path : String
  auth : RestAuth
  query : Array[(String, String)]
  page_size : (String, Int32)?
  headers : Array[(String, String)]
  response_headers : Array[String]
  response : RestResponseShape
  items : Array[String]
  pagination : RestPagination
}

///|
pub(all) struct RestReadLimits {
  max_pages : Int32
  max_rows : Int64
  max_page_rows : Int32
  max_continuation_bytes : Int32
}

///|
pub(all) struct RestPageRequest {
  operation : String
  path : String
  auth : RestAuth
  query : Array[(String, String)]
  headers : Array[(String, String)]
  response_headers : Array[String]
}

///|
pub(all) enum RestReadIssue[Issue] {
  Page(RestPageIssue)
  Host(Issue)
}

///|
pub(all) struct RestReadPorts[Input, Page, Issue] {
  // Return the observed response after the existing physical owner charges it.
  exchange : async (RestPageRequest) -> Result[Response, Issue]
  decode : (Bytes) -> Result[(@decode.Cursor, Input), Issue]
  project : (Input, Int32) -> Result[Page, Issue]
  consume : async (Page) -> Result[Unit, Issue]
}

///|
pub fn rest_response_status(
  response : RestResponseShape,
  accepted : Bool,
  status : Int32,
) -> Result[Unit, RestPageIssue] {
  let expected = match response {
    ExactStatus(value) | SuccessField(status=value, ..) => value
  }
  if accepted && status == expected {
    Ok(())
  } else {
    Err(RejectedResponse)
  }
}

///|
pub fn rest_response_envelope(
  response : RestResponseShape,
  original : @decode.Cursor,
) -> Result[Unit, RestPageIssue] {
  match response {
    ExactStatus(_) => Ok(())
    SuccessField(ok~, error~, ..) =>
      @decode.open_object(original)
      .map_err(_ => InvalidResponse)
      .bind(root => rest_check_success_fields(root, ok, error))
  }
}

///|
pub fn rest_check_success_fields(
  root : @decode.ObjectView,
  ok : String,
  error : String,
) -> Result[Unit, RestPageIssue] {
  guard @decode.lookup(root, ok) is Some(success) else {
    return Err(InvalidResponse)
  }
  match (@decode.boolean(success), @decode.lookup(root, error)) {
    (Ok(true), None) => Ok(())
    (Ok(false), Some(error)) if @decode.text(error) is Ok(code) =>
      Err(ProviderError(code))
    _ => Err(InvalidResponse)
  }
}

///|
fn rest_page_request(
  definition : RestReadDefinition,
  position : RestPagePosition,
  remaining : Int32,
) -> (RestPageRequest, Int32) {
  let requested = match definition.page_size {
    None => remaining
    Some((_, limit)) => remaining.min(limit)
  }
  let path = match position {
    Target(path) => path
    _ => definition.path
  }
  let query = match position {
    Target(_) => []
    _ => {
      let query = definition.query.copy()
      if definition.page_size is Some((parameter, _)) {
        query.push((parameter, requested.to_string()))
      }
      match position {
        Query(parameter~, value~) => query.push((parameter, value))
        OffsetAt(parameter~, value~) =>
          query.push((parameter, value.to_string()))
        _ => ()
      }
      query
    }
  }
  let request = {
    operation: definition.operation,
    path,
    auth: definition.auth,
    query,
    headers: definition.headers,
    response_headers: definition.response_headers,
  }
  (request, requested)
}

///|
fn rest_sequence_issue(refusal : @sequence.Refusal) -> RestPageIssue {
  match refusal {
    RequestLimit => PageLimit
    RowLimit => RowLimit
    RepeatedCursor => RepeatedContinuation
  }
}

///|
fn rest_continuation_identity(position : RestPagePosition) -> String? {
  match position {
    Query(value~, ..) => Some(value)
    OffsetAt(value~, ..) => Some(value.to_string())
    Target(target) => Some(target)
    First | End => None
  }
}

///|
/// The provider supplies one bounded response at a time. Continuation is
/// selected from its original envelope and advanced only after consumption.
pub async fn[Input, Page, Issue] drive_rest_read(
  definition : RestReadDefinition,
  limits : RestReadLimits,
  ports : RestReadPorts[Input, Page, Issue],
) -> Result[Unit, RestReadIssue[Issue]] {
  guard limits.max_pages > 0 &&
    limits.max_rows > 0L &&
    limits.max_page_rows > 0 &&
    limits.max_continuation_bytes >= 0 &&
    !(definition.page_size is Some((_, limit)) && limit <= 0) else {
    return Err(Page(InvalidDefinition))
  }
  let sequence = @sequence.start({
    max_requests: limits.max_pages,
    max_rows: limits.max_rows,
  })
  let mut remaining_rows = limits.max_rows
  let mut position = rest_first_position(definition.pagination)
  let next = _ => {
    if position is End {
      return Ok(None)
    }
    if remaining_rows == 0L {
      return Err(Page(RowLimit))
    }
    sequence
    .spend_requests()
    .map_err(issue => Page(rest_sequence_issue(issue)))
    .map(_ => {
      Some(
        rest_page_request(
          definition,
          position,
          remaining_rows.min(limits.max_page_rows.to_int64()).to_int(),
        ),
      )
    })
  }
  drive_http_pages(next, async fn(requested, _) {
    let (request, requested_rows) = requested
    let response = match (ports.exchange)(request) {
      Ok(response) => response
      Err(issue) => return Err(Host(issue))
    }
    if rest_response_status(
        definition.response,
        response.accepted,
        response.status,
      )
      is Err(issue) {
      return Err(Page(issue))
    }
    let (envelope, input) = match (ports.decode)(response.body) {
      Ok(decoded) => decoded
      Err(issue) => return Err(Host(issue))
    }
    if rest_response_envelope(definition.response, envelope) is Err(issue) {
      return Err(Page(issue))
    }
    guard rest_response_at(envelope, definition.items) is Ok(Some(items)) &&
      @decode.array_length(items) is Some(row_count) else {
      return Err(Page(InvalidResponse))
    }
    let page_limit = remaining_rows
      .min(limits.max_page_rows.to_int64())
      .to_int()
    guard row_count <= page_limit else { return Err(Page(RowLimit)) }
    let page = match (ports.project)(input, page_limit) {
      Ok(page) => page
      Err(issue) => return Err(Host(issue))
    }
    let continuation = match
      rest_next_position(
        definition.pagination,
        position,
        envelope,
        response.body,
        response.headers,
        origin=definition.origin,
        path=definition.path,
        row_count~,
        requested_rows~,
        max_continuation_bytes=limits.max_continuation_bytes,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Page(issue))
    }
    if continuation == position && !(continuation is End) {
      return Err(Page(RepeatedContinuation))
    }
    match
      sequence.accept_page(
        rows=row_count,
        next_cursor=rest_continuation_identity(continuation),
      ) {
      Refused(issue) => return Err(Page(rest_sequence_issue(issue)))
      Continue(remaining_rows=left, ..) => remaining_rows = left
      Finished => ()
    }
    match (ports.consume)(page) {
      Err(issue) => Err(Host(issue))
      Ok(_) => {
        position = continuation
        Ok(())
      }
    }
  })
}
