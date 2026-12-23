///|
pub(all) struct CalendarListReadLimits {
  response : @catalog.CalendarListLimits
  progress : @list.PageReadLimits
  wire_bytes : Int32
  wire_nodes : Int32
  wire_depth : Int32
}

///|
pub(all) struct CalendarListPageRequest {
  operation : String
  path : String
  query : Array[(String, String)]
}

///|
pub fn calendar_list_operation_route() -> @list.RequestSpec {
  @catalog.calendar_list_request()
}

///|
fn calendar_list_page_request(
  size : Int32,
  cursor : String?,
) -> CalendarListPageRequest {
  let request = @catalog.calendar_list_request()
  let query = [(request.size_arg, size.to_string())]
  query.append(request.fixed)
  if cursor is Some(value) {
    query.push((request.cursor_arg, value))
  }
  { operation: request.operation, path: request.path, query, }
}

///|
pub fn CalendarListPageRequest::http_request(
  self : Self,
  max_target_bytes : Int32,
  max_response_bytes : Int32,
) -> @http.Request? {
  guard max_response_bytes > 0 &&
    @http.credential_query_target(self.path, self.query[:], max_target_bytes)
    is Some(target) else {
    return None
  }
  Some({
    operation: self.operation,
    verb: Get,
    path: target.text(),
    headers: [("accept", "application/json")],
    response_headers: [],
    body: b"",
    max_request_bytes: 0,
    max_response_bytes,
  })
}
