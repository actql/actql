///|
pub struct CalendarListRead {
  priv request : @list.RequestSpec
  priv max_pages : Int32
  priv max_requests : Int32
  priv max_rows : Int32
  priv per_page : Int32
  priv sequence : @sequence.ReadSequence
  priv ids : Map[String, Bool]
  priv mut cursor : String?
}

///|
#external
pub type CalendarListReadWire

///|
extern "js" fn calendar_list_read_failure(
  code : String,
) -> CalendarListReadWire =
  #|code => { throw Object.assign(new Error(code), {code}); }

///|
extern "js" fn calendar_list_request_wire(
  path : String,
  query : FixedArray[FixedArray[String]],
) -> CalendarListReadWire =
  #|(path, query) => ({method: "GET", path, query, headers: [["accept", "application/json"]], responseHeaders: []})

///|
extern "js" fn calendar_list_done_wire(done : Bool) -> CalendarListReadWire =
  #|done => done

///|
#export_name("calendarStartListRead")
pub fn calendar_start_list_read(
  max_pages : Int32,
  max_requests : Int32,
  max_rows : Int32,
  per_page : Int32,
) -> CalendarListRead {
  {
    request: @catalog.calendar_list_request(),
    max_pages,
    max_requests,
    max_rows,
    per_page,
    sequence: @sequence.start({ max_requests, max_rows: max_rows.to_int64(), }),
    ids: Map([]),
    cursor: None,
  }
}

///|
#export_name("calendarListPageRows")
pub fn calendar_list_page_rows(
  read : CalendarListRead,
  row_count : Int32,
) -> Int32 {
  let remaining = read.max_rows - row_count
  if remaining < read.per_page {
    remaining
  } else {
    read.per_page
  }
}

///|
#export_name("calendarListHttpRequest")
pub fn calendar_list_http_request(
  read : CalendarListRead,
  page_index : Int32,
  row_count : Int32,
) -> CalendarListReadWire {
  if page_index >= read.max_pages {
    return calendar_list_read_failure("CalendarListPageLimit")
  }
  if page_index >= read.max_requests {
    return calendar_list_read_failure("CalendarListRequestLimit")
  }
  if row_count >= read.max_rows {
    return calendar_list_read_failure("CalendarListRowLimit")
  }
  let request = read.request
  let query = [
    (request.size_arg, calendar_list_page_rows(read, row_count).to_string()),
  ]
  query.append(request.fixed)
  if read.cursor is Some(cursor) {
    query.push((request.cursor_arg, cursor))
  }
  calendar_list_request_wire(
    request.path,
    FixedArray::from_array(
      query.map(fn(pair) -> FixedArray[String] { [pair.0, pair.1] })[:],
    ),
  )
}

///|
#export_name("calendarListAcceptPage")
pub fn calendar_list_accept_page(
  read : CalendarListRead,
  page : @catalog.CalendarListPage,
  page_index : Int32,
  row_count : Int32,
) -> CalendarListReadWire {
  let rows = @catalog.calendar_list_row_count(page)
  if rows > read.max_rows - row_count {
    return calendar_list_read_failure("CalendarListRowLimit")
  }
  for id in @catalog.calendar_list_ids(page) {
    if read.ids.contains(id) {
      return calendar_list_read_failure("CalendarListDuplicateRecord")
    }
    read.ids[id] = true
  }
  match read.sequence.accept_page(rows~, next_cursor=page.next_page_token) {
    Finished => {
      read.cursor = None
      calendar_list_done_wire(true)
    }
    Continue(cursor~, remaining_rows~) => {
      if page_index + 1 >= read.max_pages {
        return calendar_list_read_failure("CalendarListPageLimit")
      }
      if page_index + 1 >= read.max_requests {
        return calendar_list_read_failure("CalendarListRequestLimit")
      }
      if remaining_rows <= 0L {
        return calendar_list_read_failure("CalendarListRowLimit")
      }
      read.cursor = Some(cursor)
      calendar_list_done_wire(false)
    }
    Refused(RepeatedCursor) =>
      calendar_list_read_failure("CalendarListCursorCycle")
    Refused(_) => calendar_list_read_failure("CalendarListRowLimit")
  }
}
