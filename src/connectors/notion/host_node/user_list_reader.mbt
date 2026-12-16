///|
struct NotionUserListReader {
  limits : @catalog.NotionUserListLimits
  max_total_bytes : Int64
  max_target_bytes : Int32
  page_size : Int32
  wire_bytes : Int32
  wire_nodes : Int32
  wire_depth : Int32
  columns : Array[String]
  cursor : @rows.RowSourceCursorProgress
  identities : @catalog.NotionUserListIdentityProgress
}

///|
fn notion_user_cursor_issue(issue : @rows.RowSourceCursorIssue) -> String {
  match issue {
    InvalidLimits => "InvalidRestSourceCursorLimits"
    ProgressMismatch => "RestSourceCursorProgressMismatch"
    Completed => "RestSourceCursorCompleted"
    PageLimit => "NotionUserListPageLimit"
    RowLimit => "NotionUserListRowLimit"
    CursorLimit => "InvalidRestSourceCursor"
    CursorCycle => "NotionUserListRepeatedCursor"
    ForeignPage => "RestSourceCursorRuntimeBindingMismatch"
    NoNextCursor => "RestSourceCursorUnavailable"
  }
}

///|
fn notion_positive_int(value : Double) -> Int32? {
  if value >= 1.0 &&
    value <= 2147483647.0 &&
    value == value.to_int().to_double() {
    Some(value.to_int())
  } else {
    None
  }
}

///|
#export_name("notionUserListStartReader")
pub fn notion_user_list_start_reader(
  names : FixedArray[String],
  supplied_limits : FixedArray[Double],
  declared_page_size : Double,
) -> Result[NotionUserListReader, String] {
  let bounds = []
  for supplied in supplied_limits {
    guard notion_positive_int(supplied) is Some(value) else {
      return Err("InvalidNotionUserListRead")
    }
    bounds.push(value)
  }
  guard bounds
    is [
      max_bytes,
      total_bytes,
      max_nodes,
      max_depth,
      max_rows,
      total_rows,
      max_pages,
      page_size,
      max_cursor_bytes,
      max_identity_bytes,
      max_target_bytes,
      max_value_nodes,
      max_value_text_bytes,
      wire_bytes,
      wire_nodes,
      wire_depth,
    ] &&
    notion_positive_int(declared_page_size) is Some(declared_size) &&
    page_size <= declared_size else {
    return Err("InvalidNotionUserListRead")
  }
  let columns = @catalog.notion_user_list_column_names()
  if names.length() > columns.length() {
    return Err("InvalidNotionUserListRead")
  }
  let seen = Set([], capacity=columns.length())
  for name in names {
    if !columns.contains(name) || seen.contains(name) {
      return Err("InvalidNotionUserListRead")
    }
    seen.insert(name)
  }
  let cursor = match
    @rows.prepare_row_source_cursor_progress(
      max_pages, total_rows, page_size, max_cursor_bytes,
    ) {
    Ok(cursor) => cursor
    Err(issue) => return Err(notion_user_cursor_issue(issue))
  }
  let identities = match
    @catalog.prepare_notion_user_list_identity_progress(total_rows) {
    Ok(identities) => identities
    Err(_) => return Err("MoonBitHostFailure")
  }
  Ok({
    limits: {
      max_bytes,
      max_nodes,
      max_depth,
      max_rows: Int32::min(max_rows, page_size),
      max_cursor_bytes,
      max_identity_bytes,
      max_value_nodes,
      max_value_text_bytes,
    },
    max_total_bytes: total_bytes.to_int64(),
    max_target_bytes,
    page_size,
    wire_bytes,
    wire_nodes,
    wire_depth,
    columns,
    cursor,
    identities,
  })
}

///|
#export_name("notionUserListNextRequest")
pub fn notion_user_list_next_request(
  reader : NotionUserListReader,
  page_index : Int32,
  row_count : Int32,
) -> Result[(Int32, Int32, String?), String] {
  let remaining = match
    @rows.row_source_cursor_remaining_rows(reader.cursor, page_index, row_count) {
    Ok(value) => value
    Err(issue) => return Err(notion_user_cursor_issue(issue))
  }
  if @rows.row_source_cursor_has_next(reader.cursor) {
    return @rows.row_source_cursor_next(reader.cursor)
      .map(cursor => (remaining, reader.page_size, Some(cursor)))
      .map_err(notion_user_cursor_issue)
  }
  Ok((remaining, reader.page_size, None))
}

///|
#export_name("notionUserListCheckTargetBytes")
pub fn notion_user_list_check_target_bytes(
  reader : NotionUserListReader,
  target_bytes : Int32,
) -> Result[Unit, String] {
  if target_bytes > reader.max_target_bytes {
    Err("NotionUserListTargetLimit")
  } else {
    Ok(())
  }
}

///|
#export_name("notionUserListAcceptPage")
pub fn notion_user_list_accept_page(
  reader : NotionUserListReader,
  page_index : Int32,
  row_count : Int32,
  received_body_bytes : Int64,
  accepted : Bool,
  status : () -> Double,
  body : Bytes,
) -> Result[(String, Int32, Bool), (String, @catalog.NotionUserListIssue?)] {
  if received_body_bytes > reader.max_total_bytes {
    return Err(("NotionUserListResponseLimit", None))
  }
  if !@http.accepted_credential_http_status(accepted, status, false) {
    return Err(("NotionUserListReadRejected", None))
  }
  let page = match @catalog.project_notion_user_list(body, reader.limits) {
    Ok(page) => page
    Err(issue) => return Err(("MoonBitHostFailure", Some(issue)))
  }
  let (page_rows, cursor) = match
    @catalog.notion_user_list_checked_metadata(
      page,
      reader.wire_bytes,
      reader.wire_nodes,
      reader.wire_depth,
    ) {
    Ok(metadata) => metadata
    Err(issue) => return Err(("MoonBitHostFailure", Some(issue)))
  }
  let remaining = match
    @rows.row_source_cursor_remaining_rows(reader.cursor, page_index, row_count) {
    Ok(value) => value
    Err(issue) => return Err((notion_user_cursor_issue(issue), None))
  }
  if page_rows > remaining {
    return Err(("NotionUserListRowLimit", None))
  }
  match
    @catalog.track_notion_user_list_page_identities(reader.identities, page) {
    Ok(_) => ()
    Err(DuplicateUser) => return Err(("NotionUserListDuplicateUser", None))
    Err(BudgetExceeded) => return Err(("NotionUserListRowLimit", None))
    Err(_) => return Err(("NotionUserListIdentityRuntimeMismatch", None))
  }
  let done = match
    @rows.advance_row_source_cursor_progress_from_provider_page(
      reader.cursor,
      page_index,
      row_count,
      page_rows,
      cursor,
    ) {
    Ok(done) => done
    Err(issue) => return Err((notion_user_cursor_issue(issue), None))
  }
  @catalog.notion_user_list_rows_wire(
    page,
    reader.columns,
    reader.wire_bytes,
    reader.wire_nodes,
    reader.wire_depth,
  )
  .map(rows => (rows, page_rows, done))
  .map_err(issue => ("MoonBitHostFailure", Some(issue)))
}
