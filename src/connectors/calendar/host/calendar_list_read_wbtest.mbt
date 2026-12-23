///|
test "Calendar list continues with the exact bounded credential target" {
  let config : CalendarListReadLimits = {
    progress: { max_pages: 2, max_requests: 2, max_rows: 2, page_size: 1, },
    response: {
      max_bytes: 4096,
      max_nodes: 64,
      max_depth: 8,
      max_rows: 1,
      max_cursor_units: 64,
      max_value_nodes: 16,
      max_value_text_bytes: 512,
    },
    wire_bytes: 4096,
    wire_nodes: 64,
    wire_depth: 8,
  }
  let request = (cursor, remaining : Int64) => {
    calendar_list_page_request(remaining.to_int(), cursor)
  }
  let first = request(None, 1L).http_request(2048, 4096).unwrap()
  let prefix = "/calendar/v3/users/me/calendarList?maxResults=1&showHidden=true&showDeleted=false&fields=kind%2Citems%28id%2Csummary%2CtimeZone%2CaccessRole%2Cdeleted%29%2CnextPageToken"
  assert_eq(first.path, prefix)
  assert_eq(first.operation, "calendar:calendars:list")
  assert_eq(first.verb.name(), "GET")
  let first_body =
    #|{"kind":"calendar#calendarList","nextPageToken":"opaque/+ =","items":[{"id":"one","summary":"first","timeZone":"UTC","accessRole":"reader"}]}
  let first_page = @catalog.decode_calendar_list_page(
    @utf8.encode(first_body),
    config.response,
  ).unwrap()
  assert_eq(@catalog.calendar_list_ids(first_page), ["one"])
  let project = page => {
    @catalog.calendar_list_rows_wire(
      page,
      ["id"],
      config.wire_bytes,
      config.wire_nodes,
      config.wire_depth,
    ).unwrap()
  }
  assert_eq(project(first_page), "[{\"id\":\"one\"}]")
  let next = request(first_page.next_page_token, 1L)
  let expected = prefix + "&pageToken=opaque%2F%2B%20%3D"
  assert_eq(next.http_request(expected.length(), 4096).unwrap().path, expected)
  assert_true(next.http_request(expected.length() - 1, 4096) is None)
  let next_body =
    #|{"kind":"calendar#calendarList","items":[{"id":"two","summary":"second","timeZone":"UTC","accessRole":"reader"}]}
  let page = @catalog.decode_calendar_list_page(
    @utf8.encode(next_body),
    config.response,
  ).unwrap()
  assert_eq(@catalog.calendar_list_ids(page), ["two"])
  assert_eq(project(page), "[{\"id\":\"two\"}]")
  assert_true(page.next_page_token is None)
}
