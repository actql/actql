///|
#external
pub type ThreadDrivePorts

///|
#external
pub type ThreadDriveOutcome

///|
#external
priv type ThreadChild

///|
#external
priv type ThreadRequest

///|
#external
priv type ThreadResponse

///|
#external
priv type ThreadProjection

///|
#external
priv type ThreadRows

///|
type ThreadQuery = FixedArray[FixedArray[String]]

///|
type NextThread = Result[@catalog.GmailThreadRequest?, @journal.HostError]

///|
extern "js" fn ThreadDrivePorts::project_next(
  self : Self,
  next : () -> NextThread,
) -> NextThread = "(ports, next) => ports.projectNext(next)"

///|
extern "js" fn ThreadDrivePorts::target_bytes(
  self : Self,
  path : String,
  query : ThreadQuery,
) -> Int32 = "(ports, path, query) => ports.targetBytes(path, query)"

///|
extern "js" fn ThreadDrivePorts::read_child(
  self : Self,
  child : ThreadChild,
) -> @js_async.Promise[ThreadProjection] = "(ports, child) => ports.readChild(child)"

///|
extern "js" fn ThreadDrivePorts::consume_observation(
  self : Self,
) -> @js_async.Promise[Unit] = "ports => ports.consumeObservation()"

///|
extern "js" fn ThreadDrivePorts::consume_rows(
  self : Self,
  projection : ThreadProjection,
) -> @js_async.Promise[Unit] = "(ports, projection) => ports.consumePage(projection.rows)"

///|
extern "js" fn ThreadDrivePorts::accepted(
  self : Self,
  response : ThreadResponse,
) -> Bool = "(ports, response) => ports.accepted(response)"

///|
extern "js" fn ThreadResponse::body(self : Self) -> Bytes = "response => response.body"

///|
extern "js" fn make_thread_child(
  operation : String,
  index : Int32,
  prepare : () -> ThreadRequest,
) -> ThreadChild = "(operation, index, prepare) => ({operation, index, prepare})"

///|
extern "js" fn make_thread_request(
  original : @catalog.GmailThreadRequest,
  path : String,
  query : ThreadQuery,
  project : (ThreadResponse) -> ThreadProjection,
) -> ThreadRequest =
  #|(original, path, query, project) => ({original, project,
  #|  request: {method: 'GET', path, query, headers: [['accept', 'application/json']], responseHeaders: []}})

///|
extern "js" fn encode_thread_component(value : String) -> String =
  #|value => encodeURIComponent(value).replace(/[!'()*]/gu, char =>
  #|  `%${char.charCodeAt(0).toString(16).toUpperCase()}`)

///|
extern "js" fn parse_thread_rows(wire : String) -> ThreadRows = "JSON.parse"

///|
extern "js" fn list_projection(
  page : @catalog.GmailThreadListPage,
) -> ThreadProjection = "page => ({page})"

///|
extern "js" fn thread_projection(
  thread : @catalog.GmailThreadProjection,
  rows : ThreadRows,
) -> ThreadProjection = "(thread, rows) => ({thread, rows})"

///|
extern "js" fn thread_read_failure(
  issue : @catalog.GmailThreadReadIssue,
) -> @journal.HostError =
  #|cause => Object.assign(new Error('MoonBitHostFailure'), {code:'MoonBitHostFailure', cause})

///|
extern "js" fn thread_rows_failure(
  issue : @catalog.GmailThreadIssue,
) -> @journal.HostError =
  #|cause => Object.assign(new Error('MoonBitHostFailure'), {code:'MoonBitHostFailure', cause})

///|
extern "js" fn thread_drive_done() -> ThreadDriveOutcome = "() => ({ok: true})"

///|
extern "js" fn thread_drive_failed(
  cause : @journal.HostError,
) -> ThreadDriveOutcome = "cause => ({ok: false, cause})"

///|
fn thread_list_query(page_size : Int32, token : String?) -> ThreadQuery {
  let fields : Array[FixedArray[String]] = [
    ["maxResults", page_size.to_string()],
    ["fields", "threads(id,snippet,historyId),nextPageToken,resultSizeEstimate"],
  ]
  match token {
    Some(token) => fields.push(["pageToken", token])
    None => ()
  }
  FixedArray::from_array(fields)
}

///|
fn thread_detail_query() -> ThreadQuery {
  [
    ["format", "metadata"],
    ["metadataHeaders", "Subject"],
    ["metadataHeaders", "Date"],
    [
      "fields", "id,messages(id,threadId,labelIds,internalDate,payload(headers(name,value)))",
    ],
  ]
}

///|
fn[T] require_thread_success(value : Result[T, @journal.HostError]) -> T {
  match value {
    Ok(value) => value
    Err(cause) => {
      @journal.abort_write(cause)
      abort("unreachable")
    }
  }
}

///|
fn next_thread(
  read : @catalog.GmailThreadRead,
  mailbox : String,
  index : Int32,
  max_requests : Int32,
) -> NextThread {
  if index > max_requests {
    return Err(@journal.coded_error("GmailThreadRequestLimit"))
  }
  match @catalog.next_gmail_thread_request(read) {
    Err(issue) => Err(thread_read_failure(issue))
    Ok(None) if @catalog.gmail_thread_read_completed(read) => Ok(None)
    Ok(None) => Err(@journal.coded_error("IncompleteGmailThreadRead"))
    Ok(Some(request)) => {
      guard @catalog.gmail_thread_request_matches(read, request) &&
        @catalog.gmail_thread_request_mailbox(request) == mailbox &&
        @catalog.gmail_thread_request_ordinal(request) == index else {
        return Err(@journal.coded_error("ForeignGmailThreadRequest"))
      }
      Ok(Some(request))
    }
  }
}

///|
fn project_thread_response(
  read : @catalog.GmailThreadRead,
  request : @catalog.GmailThreadRequest,
  response : ThreadResponse,
  ports : ThreadDrivePorts,
  names : FixedArray[String],
  wire_limits : (Int32, Int32, Int32),
) -> Result[ThreadProjection, @journal.HostError] {
  guard @catalog.gmail_thread_request_matches(read, request) else {
    return Err(@journal.coded_error("ForeignGmailThreadRequest"))
  }
  guard ports.accepted(response) else {
    return Err(@journal.coded_error("GmailThreadReadRejected"))
  }
  if @catalog.gmail_thread_request_is_list(request) {
    return @catalog.accept_gmail_thread_list(read, request, response.body())
      .map(list_projection)
      .map_err(thread_read_failure)
  }
  let thread = match
    @catalog.accept_gmail_thread(read, request, response.body()) {
    Ok(value) => value
    Err(issue) => return Err(thread_read_failure(issue))
  }
  guard @catalog.gmail_thread_projection_matches_request(thread, request) else {
    return Err(@journal.coded_error("ForeignGmailThreadProjection"))
  }
  @catalog.gmail_thread_rows_wire_view(
    thread,
    names[:],
    wire_limits.0,
    wire_limits.1,
    wire_limits.2,
  )
  .map(wire => thread_projection(thread, parse_thread_rows(wire)))
  .map_err(thread_rows_failure)
}

///|
#export_name("gmailDriveThreadSequence")
pub fn gmail_drive_thread_sequence(
  read : @catalog.GmailThreadRead,
  mailbox : String,
  names : FixedArray[String],
  page_size : Int32,
  max_requests : Int32,
  max_target_bytes : Int32,
  max_wire_bytes : Int32,
  max_wire_nodes : Int32,
  max_wire_depth : Int32,
  ports : ThreadDrivePorts,
) -> @js_async.Promise[ThreadDriveOutcome] {
  @js_async.Promise::from_async(() => {
    let unavailable = @journal.coded_error("GmailThreadReadInterrupted")
    let base_path = "/gmail/v1/users/\{encode_thread_component(mailbox)}/threads"
    let result = @io.drive_http_pages_noraise(
      index => {
        match
          @journal.attempt(() => {
            ports.project_next(() => {
              next_thread(read, mailbox, index, max_requests)
            })
          }) {
          Ok(outcome) => outcome
          Err(cause) => Err(cause)
        }
      },
      async fn(request, index) noraise {
        let is_list = @catalog.gmail_thread_request_is_list(request)
        let operation = if is_list {
          "gmail:threads:list"
        } else {
          "gmail:threads:get"
        }
        let child = make_thread_child(operation, index, () => {
          let (path, query) = if is_list {
            (
              base_path,
              thread_list_query(
                page_size,
                @catalog.gmail_thread_request_page_token(request),
              ),
            )
          } else {
            let target = @catalog.gmail_thread_request_target_id(request).unwrap()
            (
              "\{base_path}/\{encode_thread_component(target)}",
              thread_detail_query(),
            )
          }
          if ports.target_bytes(path, query) > max_target_bytes {
            @journal.abort_write(@journal.coded_error("GmailThreadTargetLimit"))
          }
          make_thread_request(request, path, query, response => {
            require_thread_success(
              project_thread_response(
                read,
                request,
                response,
                ports,
                names,
                (max_wire_bytes, max_wire_nodes, max_wire_depth),
              ),
            )
          })
        })
        let reply = @journal.await_value(
          () => ports.read_child(child),
          cause => cause,
          unavailable,
        ) catch {
          _ => Err(unavailable)
        }
        let projection = match reply {
          Ok(value) => value
          Err(cause) => return Err(cause)
        }
        // The same Host owns the charged response. Advance only after it
        // acknowledges the observation or rows for this original request.
        @journal.await_action(
          () => {
            if is_list {
              ports.consume_observation()
            } else {
              ports.consume_rows(projection)
            }
          },
          cause => cause,
          unavailable,
        ) catch {
          _ => Err(unavailable)
        }
      },
    )
    match result {
      Ok(_) => thread_drive_done()
      Err(cause) => thread_drive_failed(cause)
    }
  })
}
