///|
#external
pub type SheetsReadRequestWire

///|
extern "js" fn invalid_read_spreadsheet_id() -> SheetsReadRequestWire =
  #|() => { throw Object.assign(new Error("InvalidSheetsSpreadsheetId"), {code: "InvalidSheetsSpreadsheetId"}); }

///|
extern "js" fn grid_request_wire(
  verb : String,
  path : String,
  query : FixedArray[FixedArray[String]],
  body : String,
) -> SheetsReadRequestWire =
  #|(method, path, query, body) => ({method, path, query, headers: [["accept", "application/json"]], responseHeaders: [], body})

///|
extern "js" fn target_request_wire(
  verb : String,
  path : String,
) -> SheetsReadRequestWire =
  #|(method, path) => Object.freeze({method, path})

///|
extern "js" fn source_target_request_wire(
  verb : String,
  path : String,
) -> SheetsReadRequestWire =
  #|(method, path) => ({method, path, query: [], headers: [["accept", "application/json"]], responseHeaders: []})

///|
fn sheets_grid_http_request(
  spreadsheet_id : String,
  body : String,
) -> SheetsReadRequestWire {
  guard @catalog.valid_spreadsheet_id(spreadsheet_id) else {
    return invalid_read_spreadsheet_id()
  }
  let (verb, path, query) = grid_http_read(spreadsheet_id)
  grid_request_wire(
    verb.name(),
    path,
    FixedArray::from_array(
      query.map(fn(pair) -> FixedArray[String] { [pair.0, pair.1] })[:],
    ),
    body,
  )
}

///|
#export_name("sheetsRangeTargetHttpRequest")
pub fn sheets_range_target_http_request(
  spreadsheet_id : String,
) -> SheetsReadRequestWire {
  guard @catalog.valid_spreadsheet_id(spreadsheet_id) else {
    return invalid_read_spreadsheet_id()
  }
  let (verb, path, _) = range_target_http_read(spreadsheet_id)
  target_request_wire(verb.name(), path)
}
