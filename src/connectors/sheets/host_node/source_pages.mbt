///|
struct SheetsSourcePage {
  spreadsheet_id : String
  schema : String
  range : @catalog.GridRange
  response_limits : @catalog.Limits
  max_rows : Int32
  request_body : String?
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
  target : Bool,
) -> Result[SheetsSourcePage, SheetsPageFailure] {
  let invalid = ("InvalidSheetsGridPages", None)
  guard @catalog.valid_spreadsheet_id(spreadsheet_id) &&
    grid_range_at(coordinates) is Some(range) &&
    values is [request, response, nodes, depth, cells, rows] &&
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
  let request_body = if target {
    guard names is [] || names is ["target"] else {
      return Err(("InvalidSheetsRangeTargetPages", None))
    }
    None
  } else {
    let request_limits = { ..response_limits, max_bytes: request.to_int(), }
    guard columns_of(schema, request_limits) is Some(columns) else {
      return Err(sheets_contract_failure(InvalidSchema))
    }
    let seen = Set([])
    for name in names {
      guard columns.any(column => column.name == name) && !seen.contains(name) else {
        return Err(invalid)
      }
      seen.insert(name)
    }
    match @catalog.read_request(range, columns, request_limits) {
      Ok(body) => Some(body)
      Err(issue) => return Err(sheets_contract_failure(issue))
    }
  }
  Ok({
    spreadsheet_id,
    schema,
    range,
    response_limits,
    max_rows: rows.to_int(),
    request_body,
  })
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
    match read.request_body {
      Some(body) => sheets_grid_http_request(read.spreadsheet_id, body)
      None => {
        let (verb, path, _) = range_target_http_read(read.spreadsheet_id)
        source_target_request_wire(verb.name(), path)
      }
    }
  })
}

///|
#export_name("sheetsSourceGridResponse")
pub fn sheets_source_grid_response(
  read : SheetsSourcePage,
  page_index : Double,
  row_count : Double,
  accepted : () -> Bool,
  status : () -> Double,
  body : () -> Bytes,
) -> Result[(String, Int32), SheetsPageFailure] {
  sheets_original_page_frame(page_index, row_count).bind(_ => {
    guard @http.accepted_credential_http_status(accepted(), status, false) else {
      return Err(("SheetsReadRejected", None))
    }
    let limits = read.response_limits
    guard columns_of(read.schema, limits) is Some(columns) else {
      return Err(sheets_contract_failure(InvalidSchema))
    }
    @catalog.project_grid(
      body(),
      read.spreadsheet_id,
      read.range,
      columns,
      limits,
    )
    .map_err(sheets_contract_failure)
    .bind(page => {
      let rows = @catalog.page_rows(page)
      guard rows.length() <= read.max_rows else {
        return Err(("SheetsReadRowLimit", None))
      }
      Ok((Json::array(rows).stringify(), rows.length()))
    })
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
