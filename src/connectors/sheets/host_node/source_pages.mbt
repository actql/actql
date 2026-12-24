///|
struct SheetsSourcePage {
  spreadsheet_id : String
  schema : String
  range : @catalog.GridRange
  response_limits : @catalog.Limits
}

///|
type SheetsPageFailure = (String, String?)

///|
fn sheets_contract_failure(issue : @catalog.Issue) -> SheetsPageFailure {
  ("SheetsContractRefused", Some(issue_json(issue).stringify()))
}

///|
fn valid_grid_index(value : Double) -> Bool {
  value >= 0.0 &&
  value <= 2147483647.0 &&
  value == value.to_int().to_double() &&
  (value != 0.0 || 1.0 / value > 0.0)
}

///|
fn valid_page_bound(value : Double) -> Bool {
  value > 0.0 && value < 2147483647.0 && valid_grid_index(value)
}

///|
fn grid_range_at(coordinates : FixedArray[Double]) -> @catalog.GridRange? {
  guard coordinates is [sheet, row_start, row_end, column_start, column_end] &&
    coordinates.all(valid_grid_index) else {
    return None
  }
  Some({
    sheet_id: sheet.to_int(),
    start_row: row_start.to_int(),
    end_row: row_end.to_int(),
    start_column: column_start.to_int(),
    end_column: column_end.to_int(),
  })
}

///|
#export_name("sheetsOpenSourcePage")
pub fn sheets_open_source_page(
  spreadsheet_id : String,
  schema : String,
  coordinates : FixedArray[Double],
  names : FixedArray[String],
  values : FixedArray[Double],
) -> Result[SheetsSourcePage, SheetsPageFailure] {
  let invalid = ("InvalidSheetsGridPages", None)
  guard @catalog.valid_spreadsheet_id(spreadsheet_id) &&
    grid_range_at(coordinates) is Some(range) &&
    values is [_, response, nodes, depth, cells, rows] &&
    values.all(valid_page_bound) &&
    rows <= 100.0 &&
    range.end_row - range.start_row <= rows.to_int() else {
    return Err(invalid)
  }
  let response_limits : @catalog.Limits = {
    max_bytes: response.to_int(),
    max_nodes: nodes.to_int(),
    max_depth: depth.to_int(),
    max_cells: cells.to_int(),
  }
  guard names is [] || names is ["target"] else {
    return Err(("InvalidSheetsRangeTargetPages", None))
  }
  Ok({ spreadsheet_id, schema, range, response_limits, })
}

///|
fn sheets_original_page_frame(
  page_index : Double,
  row_count : Double,
) -> Result[Unit, SheetsPageFailure] {
  if page_index == 0.0 && row_count == 0.0 {
    Ok(())
  } else {
    Err(("InvalidSheetsGridFrame", None))
  }
}

///|
#export_name("sheetsSourcePageRequest")
pub fn sheets_source_page_request(
  read : SheetsSourcePage,
  page_index : Double,
  row_count : Double,
) -> Result[SheetsReadRequestWire, SheetsPageFailure] {
  sheets_original_page_frame(page_index, row_count).map(_ => {
    let (verb, path, _) = @catalog.range_target_http_read(read.spreadsheet_id)
    source_target_request_wire(verb.name(), path)
  })
}

///|
#export_name("sheetsSourceTargetResponse")
pub fn sheets_source_target_response(
  read : SheetsSourcePage,
  page_index : Double,
  row_count : Double,
  accepted : () -> Bool,
  status : () -> Double,
  body : () -> Bytes,
) -> Result[Unit, SheetsPageFailure] {
  sheets_original_page_frame(page_index, row_count).bind(_ => {
    sheets_target_response(
      accepted(),
      status,
      body,
      read.spreadsheet_id,
      () => read.schema,
      read.range,
      read.range.sheet_id,
      read.response_limits,
    )
  })
}

///|
fn sheets_target_response(
  accepted : Bool,
  status : () -> Double,
  body : () -> Bytes,
  spreadsheet_id : String,
  schema : () -> String,
  range : @catalog.GridRange,
  append_sheet_id : Int32,
  limits : @catalog.Limits,
) -> Result[Unit, SheetsPageFailure] {
  guard @http.accepted_credential_http_status(accepted, status, false) else {
    return Err(("SheetsTargetUnverified", None))
  }
  guard columns_of(schema(), limits) is Some(columns) else {
    return Err(sheets_contract_failure(InvalidSchema))
  }
  @catalog.check_target(
    body(),
    spreadsheet_id,
    range,
    append_sheet_id,
    columns,
    limits,
  ).map_err(sheets_contract_failure)
}
