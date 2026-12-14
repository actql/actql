///|
pub(all) enum StatementIssue {
  InvalidSettings
  AlreadyBound
  Closed
  PendingRequest
  WrongRequest
  WrongResponse
  AlreadyAttempted
  NotAttempted
  AlreadyObserved
  RequestLimit
  InvalidResponse
  ForeignHandle
  UnrepresentableHandle
  HttpRejected(Int32)
  TransportUnknown
  Read(ReadIssue)
}

///|
type StatementRequestKind = @http.AsyncQueryPhase[Int32]

///|
type StatementMaterial = (String, String, String?)

///|
/// Provider request progress for the same already-accounted Read. This does
/// not create a Run, reservation, credential grant or recovery authority.
pub struct StatementRead {
  priv read : Read
  priv request_id : String
  priv body : String
  priv max_request_bytes : Int32
  priv progress : @http.AsyncQueryJob[
    Int32,
    StatementMaterial,
    @rows.RowPageCharge,
  ]
  priv mut handle : String?
}

///|
/// One nominal, one-shot physical request candidate. Its path/body is material;
/// dispatch still requires the existing current credential/Source authority.
pub struct StatementRequest {
  priv original : @http.AsyncQueryDispatch[Int32, StatementMaterial]
}

///|
/// The original physical body has already consumed transfer capacity, before
/// any decompression or provider JSON parsing. This ticket grants no rows or
/// successful completion and can be admitted only by its original session.
pub struct StatementResponse {
  priv request : StatementRequest
  priv original : @http.AsyncQueryReply[@rows.RowPageCharge]
  priv status_code : Int32
}

///|
fn statement_uuid(value : String) -> Bool {
  if value.length() != 36 {
    return false
  }
  for index in 0..<36 {
    let character = value[index]
    if index == 8 || index == 13 || index == 18 || index == 23 {
      if character != '-' {
        return false
      }
    } else if !((character >= '0' && character <= '9') ||
      (character >= 'a' && character <= 'f') ||
      (character >= 'A' && character <= 'F')) {
      return false
    }
  }
  true
}

///|
/// Encode the original handle as one bounded path segment. Never follow a
/// server-supplied status URL or interpret a handle as path/query syntax.
fn statement_handle_path(
  handle : String,
  partition : Int32?,
  max_bytes : Int32,
) -> Result[String, StatementIssue] {
  // Standard URL construction removes exact dot segments, including %2E.
  // Keep the valid opaque observation, but issue no changed-handle candidate.
  if handle == "." || handle == ".." {
    return Err(UnrepresentableHandle)
  }
  let prefix = "/api/v2/statements/"
  let suffix = match partition {
    Some(value) => "?partition=" + value.to_string()
    None => ""
  }
  if prefix.length() > max_bytes ||
    suffix.length() > max_bytes - prefix.length() {
    return Err(InvalidSettings)
  }
  let remaining = max_bytes - prefix.length() - suffix.length()
  match @http.encode_async_query_component(handle, remaining) {
    Some(encoded) => Ok(prefix + encoded + suffix)
    None => Err(InvalidSettings)
  }
}

///|
pub fn prepare_statement_read(
  read : Read,
  request_id : String,
  warehouse : String,
  role : String,
  timeout_seconds : Int32,
  max_requests : Int32,
  max_request_bytes : Int32,
) -> Result[StatementRead, StatementIssue] {
  if !read_available(read) || read.finished || read.pages != 0 {
    return Err(Closed)
  }
  if read.statement_bound {
    return Err(AlreadyBound)
  }
  if !statement_uuid(request_id) ||
    warehouse.is_empty() ||
    role.is_empty() ||
    warehouse.contains("\u0000") ||
    role.contains("\u0000") ||
    timeout_seconds <= 0 ||
    max_requests <= 0 ||
    max_request_bytes <= 0 ||
    @scalar.admit_utf8_length(warehouse, max_request_bytes) is Err(_) ||
    @scalar.admit_utf8_length(role, max_request_bytes) is Err(_) {
    return Err(InvalidSettings)
  }
  let mut date_output = false
  let mut utc_output = false
  for index, _ in @description.read_projection_fields(read.projection) {
    guard read_column_contract(read, index) is Some(contract) else {
      return Err(InvalidSettings)
    }
    match contract.shape {
      @contract.Date => date_output = true
      @contract.Timestamp => utc_output = true
      _ => ()
    }
  }
  let body = try {
    // Five root values, one parameter object and at most four parameters fit
    // the existing structural bound. Old non-temporal request bytes stay exact.
    // This structural encoding bound is not a physical allocation grant.
    let writer = @encode.writer(max_request_bytes, 16, 4)
    @encode.begin_ordered_object(writer)
    @encode.ordered_key(writer, "parameters")
    @encode.begin_ordered_object(writer)
    if date_output {
      @encode.ordered_key(writer, "date_output_format")
      @encode.string_value(writer, "YYYY-MM-DD")
    }
    @encode.ordered_key(writer, "multi_statement_count")
    @encode.string_value(writer, "1")
    if utc_output {
      @encode.ordered_key(writer, "timestamp_ltz_output_format")
      @encode.string_value(writer, "YYYY-MM-DD\"T\"HH24:MI:SS.FF9\"Z\"")
      @encode.ordered_key(writer, "timezone")
      @encode.string_value(writer, "UTC")
    }
    @encode.end_object(writer)
    @encode.ordered_key(writer, "role")
    @encode.string_value(writer, role)
    @encode.ordered_key(writer, "statement")
    @encode.string_value(
      writer,
      @description.read_projection_statement(read.projection),
    )
    @encode.ordered_key(writer, "timeout")
    @encode.number_value(writer, timeout_seconds.to_double())
    @encode.ordered_key(writer, "warehouse")
    @encode.string_value(writer, warehouse)
    @encode.end_object(writer)
    @encode.finish(writer)
  } catch {
    _ => return Err(InvalidSettings)
  }
  let path = "/api/v2/statements?requestId=" + request_id
  if path.length() > max_request_bytes {
    return Err(InvalidSettings)
  }
  read.statement_bound = true
  Ok({
    read,
    request_id,
    body,
    max_request_bytes,
    progress: @http.AsyncQueryJob::new(max_requests),
    handle: None,
  })
}

///|
fn statement_live(value : StatementRead) -> Bool {
  read_available(value.read) && !value.progress.is_unknown()
}

///|
fn[T] fail_statement(
  value : StatementRead,
  issue : StatementIssue,
) -> Result[T, StatementIssue] {
  interrupt_result_read(value.read)
  value.progress.interrupt()
  Err(issue)
}

///|
fn statement_issue(issue : @http.AsyncQueryIssue) -> StatementIssue {
  match issue {
    PendingRequest => PendingRequest
    RequestLimit => RequestLimit
    WrongRequest => WrongRequest
    WrongResponse => WrongResponse
    AlreadyAttempted => AlreadyAttempted
    NotAttempted => NotAttempted
    AlreadyObserved => AlreadyObserved
  }
}

///|
fn statement_request_material(
  value : StatementRead,
  kind : StatementRequestKind,
) -> Result[StatementMaterial, StatementIssue] {
  match kind {
    SubmitQuery =>
      Ok(
        (
          "POST",
          "/api/v2/statements?requestId=" + value.request_id,
          Some(value.body),
        ),
      )
    PollQuery | ReadQueryPage(_) => {
      guard value.handle is Some(handle) else { return Err(InvalidResponse) }
      let partition = match kind {
        ReadQueryPage(index) => Some(index)
        _ => None
      }
      statement_handle_path(handle, partition, value.max_request_bytes).map(path => {
        ("GET", path, None)
      })
    }
  }
}

///|
pub fn next_statement_request(
  value : StatementRead,
) -> Result[StatementRequest?, StatementIssue] {
  if !statement_live(value) {
    return Err(Closed)
  }
  match value.progress.select(kind => statement_request_material(value, kind)) {
    Ok(next) => Ok(next.map(original => { original, }))
    Err(Admission(RequestLimit)) => fail_statement(value, RequestLimit)
    Err(Admission(issue)) => Err(statement_issue(issue))
    Err(Operation(issue)) => fail_statement(value, issue)
  }
}

///|
/// This marks the one-shot dispatch attempt, not physical send or execution.
/// Failure after this point must retain the original and cannot repeat POST.
pub fn attempt_statement_request(
  value : StatementRead,
  request : StatementRequest,
) -> Result[Unit, StatementIssue] {
  if !statement_live(value) {
    return Err(Closed)
  }
  value.progress.attempt(request.original).map_err(statement_issue)
}

///|
pub fn statement_request_method(request : StatementRequest) -> String {
  let (_, _, (http_method, _, _)) = request.original.details()
  http_method
}

///|
pub fn statement_request_path(request : StatementRequest) -> String {
  let (_, _, (_, path, _)) = request.original.details()
  path
}

///|
pub fn statement_request_body(request : StatementRequest) -> String? {
  let (_, _, (_, _, body)) = request.original.details()
  body
}

///|
pub fn statement_request_sequence(request : StatementRequest) -> Int32 {
  let (_, sequence, _) = request.original.details()
  sequence
}

///|
/// Charge the exact physical body before its decoder allocates or parses the
/// provider representation. A lost/malformed decode never permits resending
/// the request, nor does receipt settle its socket or source responsibility.
pub fn charge_statement_response(
  value : StatementRead,
  request : StatementRequest,
  status_code : Int32,
  wire_body : Bytes,
) -> Result[StatementResponse, StatementIssue] {
  if value.read.custody is ManagedBorrow(_) {
    return Err(WrongResponse)
  }
  observe_statement_response(value, request, status_code, () => {
    @rows.charge_row_run_page(value.read.run, wire_body).map_err(issue => {
      Read(Host(issue))
    })
  })
}

///|
/// Bind the exact response that the shared credential reader already charged.
pub fn adopt_statement_response(
  value : StatementRead,
  request : StatementRequest,
  status_code : Int32,
  charge : @rows.RowPageCharge,
) -> Result[StatementResponse, StatementIssue] {
  guard value.read.custody is ManagedBorrow(borrow) &&
    @rows.row_run_response_charge_current(borrow, charge) else {
    return Err(WrongResponse)
  }
  observe_statement_response(value, request, status_code, () => Ok(charge))
}

///|
fn observe_statement_response(
  value : StatementRead,
  request : StatementRequest,
  status_code : Int32,
  charge : () -> Result[@rows.RowPageCharge, StatementIssue],
) -> Result[StatementResponse, StatementIssue] {
  if !statement_live(value) {
    return Err(Closed)
  }
  match value.progress.observe(request.original, charge) {
    Ok(original) => Ok({ request, original, status_code, })
    Err(Admission(issue)) => Err(statement_issue(issue))
    Err(Operation(issue)) => fail_statement(value, issue)
  }
}

///|
fn consume_statement_response(
  value : StatementRead,
  response : StatementResponse,
) -> Result[@rows.RowPageCharge, StatementIssue] {
  if !statement_live(value) {
    return Err(Closed)
  }
  value.progress.consume(response.original).map_err(statement_issue)
}

///|
/// A bounded decoder failure abandons only this original response. It is not
/// a response-loss retry, a new request, provider cancellation or close ACK.
pub fn reject_statement_response(
  value : StatementRead,
  response : StatementResponse,
) -> Result[Unit, StatementIssue] {
  match consume_statement_response(value, response) {
    Ok(_) => fail_statement(value, InvalidResponse)
    Err(issue) => Err(issue)
  }
}

///|
/// The selected physical decoder must preserve the original wire/decoded
/// correspondence. This typed admission is not itself a gzip execution or a
/// proof of current authority, physical allocation or socket retirement.
pub fn accept_charged_statement_response(
  value : StatementRead,
  response : StatementResponse,
  decoded_body : Bytes,
) -> Result[Unit, StatementIssue] {
  let charge = match consume_statement_response(value, response) {
    Ok(charge) => charge
    Err(issue) => return Err(issue)
  }
  let read = value.read
  let request = response.request
  let status_code = response.status_code
  let (kind, _, _) = request.original.details()
  if status_code == 202 {
    if kind is ReadQueryPage(_) {
      return fail_statement(value, InvalidResponse)
    }
    let handle = match
      @response.project_running_statement(decoded_body, read.limits) {
      Ok(value) => value
      Err(issue) => return fail_statement(value, Read(Response(issue)))
    }
    if value.handle is Some(expected) && expected != handle {
      return fail_statement(value, ForeignHandle)
    }
    match @rows.consume_row_run_response_charge(read.run, charge) {
      Ok(_) => ()
      Err(issue) => return fail_statement(value, Read(Host(issue)))
    }
    value.handle = Some(handle)
    return advance_statement(value, request, JobRunning)
  }
  if status_code != 200 {
    return fail_statement(value, HttpRejected(status_code))
  }
  let accepted = match kind {
    ReadQueryPage(ordinal) =>
      accept_charged_result_partition(read, charge, ordinal, decoded_body)
    SubmitQuery | PollQuery =>
      accept_charged_first_result(read, charge, decoded_body, value.handle)
  }
  match accepted {
    Ok(_) => ()
    Err(issue) => return fail_statement(value, Read(issue))
  }
  guard read.original is Some(original) else {
    return fail_statement(value, InvalidResponse)
  }
  value.handle = Some(@response.result_set_handle(original))
  if read.pages == @response.result_set_partition_count(original) {
    match read.custody {
      Original(_) =>
        match finish_result_read(read) {
          Ok(_) => ()
          Err(issue) => return fail_statement(value, Read(issue))
        }
      ManagedBorrow(_) => {
        // Provider completeness is not Common finish, capture or cleanup.
        // Every partition count was admitted against the original metadata.
        if read.rows != @response.result_set_total_rows(original) {
          return fail_statement(value, Read(Incomplete))
        }
        read.finished = true
      }
    }
    advance_statement(value, request, PageAccepted(None))
  } else {
    advance_statement(value, request, PageAccepted(Some(read.pages)))
  }
}

///|
fn advance_statement(
  value : StatementRead,
  request : StatementRequest,
  progress : @http.AsyncQueryProgress[Int32],
) -> Result[Unit, StatementIssue] {
  if value.progress.advance(request.original, progress) {
    Ok(())
  } else {
    fail_statement(value, InvalidResponse)
  }
}

///|
/// Convenience for an already bounded identity decoder. Compressed transports
/// must use charge_statement_response before decoding, then the same response
/// ticket with accept_charged_statement_response.
pub fn accept_statement_response(
  value : StatementRead,
  request : StatementRequest,
  status_code : Int32,
  wire_body : Bytes,
  decoded_body : Bytes,
) -> Result[Unit, StatementIssue] {
  match charge_statement_response(value, request, status_code, wire_body) {
    Ok(response) =>
      accept_charged_statement_response(value, response, decoded_body)
    Err(issue) => Err(issue)
  }
}

///|
/// Lost response is not absence, a fresh attempt, provider cancellation, a
/// settled transport or permission to reissue the original request.
pub fn mark_statement_response_unknown(
  value : StatementRead,
  request : StatementRequest,
) -> Result[Unit, StatementIssue] {
  match value.progress.lose_response(request.original) {
    Ok(_) => fail_statement(value, TransportUnknown)
    Err(issue) => Err(statement_issue(issue))
  }
}

///|
pub fn statement_read_complete(value : StatementRead) -> Bool {
  statement_live(value) && value.read.finished && value.progress.is_idle()
}

///|
pub fn statement_read_request_id(value : StatementRead) -> String {
  value.request_id
}

///|
pub fn statement_read_handle(value : StatementRead) -> String? {
  value.handle
}
