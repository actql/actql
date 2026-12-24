///|
#external
pub type SheetsReadRequestWire

///|
extern "js" fn invalid_read_spreadsheet_id() -> SheetsReadRequestWire =
  #|() => { throw Object.assign(new Error("InvalidSheetsSpreadsheetId"), {code: "InvalidSheetsSpreadsheetId"}); }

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
#export_name("sheetsRangeTargetHttpRequest")
pub fn sheets_range_target_http_request(
  spreadsheet_id : String,
) -> SheetsReadRequestWire {
  guard @catalog.valid_spreadsheet_id(spreadsheet_id) else {
    return invalid_read_spreadsheet_id()
  }
  let (verb, path, _) = @catalog.range_target_http_read(spreadsheet_id)
  target_request_wire(verb.name(), path)
}
