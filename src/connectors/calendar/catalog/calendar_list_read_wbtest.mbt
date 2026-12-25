///|
test "Calendar list continues with the exact bounded credential target" {
  let spec = calendar_list_definition()
  let limits : @list.DecodeLimits = {
    max_bytes: 4096,
    max_nodes: 64,
    max_depth: 8,
    max_rows: 1,
    max_cursor_bytes: 64,
    max_value_nodes: 16,
    max_value_text_bytes: 512,
  }
  let target = (cursor, target_bytes) => {
    let query = @list.request_query(spec.request, 1, cursor)
    @http.credential_query_target(spec.request.path, query[:], target_bytes)
  }
  let decode = body => @list.read_response(spec, (), @utf8.encode(body), limits)
  let first = target(None, 2048).unwrap()
  let prefix = "/calendar/v3/users/me/calendarList?showHidden=true&showDeleted=false&fields=kind%2Citems%28id%2Csummary%2CtimeZone%2CaccessRole%2Cdeleted%29%2CnextPageToken&maxResults=1"
  assert_eq(first.text(), prefix)
  assert_eq(spec.request.operation, "calendar:calendars:list")
  let first_body =
    #|{"kind":"calendar#calendarList","nextPageToken":"opaque/+ =","items":[{"id":"one","summary":"first","timeZone":"UTC","accessRole":"reader"}]}
  let first_page = decode(first_body).unwrap()
  assert_eq(@list.page_keys(first_page).to_owned(), ["one"])
  let project = page => @list.rows_wire(page, ["id"][:], 4096, 64, 8).unwrap()
  assert_eq(project(first_page), "[{\"id\":\"one\"}]")
  let next = first_page.next_cursor
  let expected = prefix + "&pageToken=opaque%2F%2B%20%3D"
  assert_eq(target(next, expected.length()).unwrap().text(), expected)
  assert_true(target(next, expected.length() - 1) is None)
  let empty_body =
    #|{"kind":"calendar#calendarList","nextPageToken":"opaque/+ ="}
  let empty = decode(empty_body).unwrap()
  assert_eq(@list.row_count(empty), 0)
  assert_eq(project(empty), "[]")
  assert_eq(
    target(empty.next_cursor, expected.length()).unwrap().text(),
    expected,
  )
  let null_cursor =
    #|{"kind":"calendar#calendarList","nextPageToken":null}
  assert_true(decode(null_cursor) is Err(InvalidCursor))
  let next_body =
    #|{"kind":"calendar#calendarList","items":[{"id":"two","summary":"second","timeZone":"UTC","accessRole":"reader"}]}
  let page = decode(next_body).unwrap()
  assert_eq(@list.page_keys(page).to_owned(), ["two"])
  assert_eq(project(page), "[{\"id\":\"two\"}]")
  assert_true(page.next_cursor is None)
}
