///|
struct CalendarListRead {
  request : @list.RequestSpec
  progress : @list.PageRead
  limits : @catalog.CalendarListLimits
  columns : Array[String]
  wire_bytes : Int32
  wire_nodes : Int32
  wire_depth : Int32
}

///|
#external
pub type CalendarListReadWire

///|
extern "js" fn calendar_list_request_wire(
  path : String,
  query : FixedArray[FixedArray[String]],
) -> CalendarListReadWire =
  #| (path, query) => ({method: "GET", path, query, headers: [["accept", "application/json"]], responseHeaders: []})

///|
fn calendar_list_read_code(issue : @list.PageReadIssue) -> String {
  match issue {
    InvalidBounds => "InvalidCalendarListRead"
    PageLimit => "CalendarListPageLimit"
    RequestLimit => "CalendarListRequestLimit"
    RowLimit => "CalendarListRowLimit"
    DuplicateKey => "CalendarListDuplicateRecord"
    RepeatedCursor => "CalendarListCursorCycle"
    RejectedResponse => "CalendarListReadRejected"
  }
}

///|
#export_name("calendarOpenListRead")
pub fn calendar_open_list_read(
  names : FixedArray[String],
  values : FixedArray[Double],
) -> Result[CalendarListRead, String] {
  guard @list.page_read_positive_limits(values)
    is Some(
      [
        max_bytes,
        max_nodes,
        max_depth,
        max_pages,
        max_rows,
        max_requests,
        per_page,
        max_cursor_units,
        max_value_nodes,
        max_value_text_bytes,
        wire_bytes,
        wire_nodes,
        wire_depth,
      ],
    ) &&
    per_page <= 250 else {
    return Err("InvalidCalendarListRead")
  }
  let columns = @catalog.calendar_list_column_names()
  guard @list.select_columns(columns[:], Array::from_fixed_array(names)[:])
    is Ok(_) else {
    return Err("InvalidCalendarListRead")
  }
  @list.start_page_read({
    max_pages,
    max_requests,
    max_rows,
    page_size: per_page,
  })
  .map(progress => {
    request: @catalog.calendar_list_request(),
    progress,
    limits: {
      max_bytes,
      max_nodes,
      max_depth,
      max_rows: per_page,
      max_cursor_units,
      max_value_nodes,
      max_value_text_bytes,
    },
    columns,
    wire_bytes,
    wire_nodes,
    wire_depth,
  })
  .map_err(calendar_list_read_code)
}

///|
#export_name("calendarListHttpRequest")
pub fn calendar_list_http_request(
  read : CalendarListRead,
  page_index : Int32,
  row_count : Int32,
) -> Result[CalendarListReadWire, String] {
  read.progress
  .request(page_index, row_count)
  .map(bounds => {
    let (size, cursor) = bounds
    let request = read.request
    // This declaration sends size before the fixed parameters. Preserve the
    // exact target seen by the signed Credential and response fixture.
    let query = [(request.size_arg, size.to_string())]
    query.append(request.fixed)
    if cursor is Some(value) {
      query.push((request.cursor_arg, value))
    }
    calendar_list_request_wire(
      request.path,
      FixedArray::from_array(
        query.map(fn(pair) -> FixedArray[String] { [pair.0, pair.1] })[:],
      ),
    )
  })
  .map_err(calendar_list_read_code)
}

///|
#export_name("calendarListResponseWire")
pub fn calendar_list_response_wire(
  read : CalendarListRead,
  page_index : Int32,
  row_count : Int32,
  accepted : Bool,
  status : () -> Double,
  body : Bytes,
) -> Result[(String, Int32, Bool), (String, @catalog.CalendarListIssue?)] {
  read.progress
  .consume_http_page(
    page_index,
    row_count,
    accepted,
    status,
    max_rows => {
      @catalog.project_calendar_list(body, { ..read.limits, max_rows, })
    },
    page => {
      let ids = @catalog.calendar_list_ids(page)
      (@catalog.calendar_list_row_count(page), ids[:], page.next_page_token)
    },
    page => {
      @catalog.calendar_list_rows_wire(
        page,
        read.columns,
        read.wire_bytes,
        read.wire_nodes,
        read.wire_depth,
      )
    },
  )
  .map_err(issue => {
    match issue {
      Read(issue) => (calendar_list_read_code(issue), None)
      Codec(issue) => ("MoonBitHostFailure", Some(issue))
    }
  })
}
