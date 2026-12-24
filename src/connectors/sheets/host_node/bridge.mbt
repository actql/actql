// Pure provider projection. The common Host owns admission, credentials,
// attempts, capture, approval and cleanup; no bridge entry performs I/O.

///|
fn issue_json(issue : @catalog.Issue) -> Json {
  match issue {
    CellError(row~, column~) =>
      { "kind": "CellError", "row": Json(row), "column": Json(column) }
    MissingEffectiveValue(row~, column~) =>
      {
        "kind": "MissingEffectiveValue",
        "row": Json(row),
        "column": Json(column),
      }
    RequiredCell(row~, column~) =>
      { "kind": "RequiredCell", "row": Json(row), "column": Json(column) }
    InvalidCell(row~, column~) =>
      { "kind": "InvalidCell", "row": Json(row), "column": Json(column) }
    UnrepresentableWrite(column) =>
      { "kind": "UnrepresentableWrite", "column": Json(column) }
    InvalidLimits => { "kind": "InvalidLimits" }
    BudgetExceeded => { "kind": "BudgetExceeded" }
    InvalidRange => { "kind": "InvalidRange" }
    InvalidSchema => { "kind": "InvalidSchema" }
    InvalidResponse => { "kind": "InvalidResponse" }
    ForeignSpreadsheet => { "kind": "ForeignSpreadsheet" }
    ForeignSheet => { "kind": "ForeignSheet" }
    ForeignRange => { "kind": "ForeignRange" }
  }
}

///|
fn parse_wire(text : String, limits : @catalog.Limits) -> @decode.Cursor? {
  guard @source.parse_json_bytes_preserving(@utf8.encode(text), {
      max_input_bytes: limits.max_bytes,
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
    })
    is Ok(parsed) else {
    return None
  }
  match
    @decode.admit(parsed, {
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
      max_string_bytes: limits.max_bytes,
      max_total_string_bytes: limits.max_bytes,
    }) {
    Ok(value) => Some(value)
    Err(_) => None
  }
}

///|
fn columns_of(
  text : String,
  limits : @catalog.Limits,
) -> Array[@catalog.Column]? {
  guard parse_wire(text, limits) is Some(root) &&
    @decode.elements(root) is Ok(items) &&
    items.length() > 0 &&
    items.length() <= 64 else {
    return None
  }
  let columns : Array[@catalog.Column] = []
  let names = []
  for item in items {
    guard @decode.closed_object(item, ["name", "type", "nullable"])
      is Ok(object) &&
      @decode.lookup(object, "name") is Some(name) &&
      @decode.text(name) is Ok(name) &&
      !name.is_empty() &&
      name.length() <= 255 &&
      !names.contains(name) &&
      @decode.lookup(object, "nullable") is Some(nullable) &&
      @decode.boolean(nullable) is Ok(nullable) &&
      @decode.lookup(object, "type") is Some(kind) &&
      @decode.text(kind) is Ok(kind) else {
      return None
    }
    let cell_type : @catalog.CellType = match kind {
      "string" => Text
      "number" => Number
      "boolean" => Boolean
      _ => return None
    }
    names.push(name)
    columns.push({ name, cell_type, nullable, })
  }
  Some(columns)
}

///|
#export_name("sheetsGridRequest")
pub fn sheets_grid_request(
  columns : String,
  sheet_id : Int32,
  start_row : Int32,
  end_row : Int32,
  start_column : Int32,
  end_column : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_cells : Int32,
) -> Result[String, SheetsPageFailure] {
  let limits : @catalog.Limits = { max_bytes, max_nodes, max_depth, max_cells, }
  guard columns_of(columns, limits) is Some(columns) else {
    return Err(sheets_contract_failure(InvalidSchema))
  }
  @catalog.read_request(
    { sheet_id, start_row, end_row, start_column, end_column, },
    columns,
    limits,
  ).map_err(sheets_contract_failure)
}

///|
#export_name("sheetsAppendRequestJson")
pub fn sheets_append_request_json(
  columns : String,
  row : String,
  sheet_id : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_cells : Int32,
) -> String {
  let limits : @catalog.Limits = { max_bytes, max_nodes, max_depth, max_cells, }
  guard columns_of(columns, limits) is Some(columns) &&
    @source.parse_json_bytes_preserving(@utf8.encode(row), {
      max_input_bytes: max_bytes,
      max_nodes,
      max_depth,
    })
    is Ok(root) &&
    root.value is @source.Object(fields) &&
    fields.length() == columns.length() &&
    fields.all(field => columns.any(column => column.name == field.key)) else {
    return ({ "refused": issue_json(InvalidSchema) } : Json).stringify()
  }
  // Only this fresh private parse reaches the borrowed field view. Its
  // complete grammar, duplicate-key, Unicode and byte/node/depth admission
  // already ran. Decoded text totals cannot exceed the same original wire;
  // another generic index would repeat that admission without new evidence.
  let object : Map[String, @source.Node] = Map([])
  for field in fields {
    object[field.key] = field.value
  }
  let values = []
  for column in columns {
    guard object.get(column.name) is Some(value) else {
      return (
        { "refused": issue_json(UnrepresentableWrite(column.name)) } : Json).stringify()
    }
    let scalar : Json = match value.value {
      @source.Null => Json::null()
      @source.String(text) => Json(text)
      @source.Number(number) => Json(number)
      @source.Bool(boolean) => Json(boolean)
      _ =>
        return (
          { "refused": issue_json(UnrepresentableWrite(column.name)) } : Json).stringify()
    }
    values.push(scalar)
  }
  let result : Json = match
    @catalog.append_request(sheet_id, columns, values, limits) {
    Ok(body) => { "body": Json(body) }
    Err(issue) => { "refused": issue_json(issue) }
  }
  result.stringify()
}

///|
#export_name("sheetsAppendOutcomeJson")
pub fn sheets_append_outcome_json(
  status : Int32,
  body : Bytes,
  spreadsheet_id : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_cells : Int32,
) -> String {
  let result : Json = match
    @catalog.classify_append(status, body, spreadsheet_id, {
      max_bytes,
      max_nodes,
      max_depth,
      max_cells,
    }) {
    Applied => { "outcome": "Applied" }
    Unknown => { "outcome": "Unknown" }
  }
  result.stringify()
}

///|
#export_name("sheetsUpdateRequestJson")
pub fn sheets_update_request_json(
  columns : String,
  rows : String,
  sheet_id : Int32,
  start_row : Int32,
  end_row : Int32,
  start_column : Int32,
  end_column : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_cells : Int32,
) -> String {
  let limits : @catalog.Limits = { max_bytes, max_nodes, max_depth, max_cells, }
  guard columns_of(columns, limits) is Some(columns) &&
    parse_wire(rows, limits) is Some(root) &&
    @decode.elements(root) is Ok(items) else {
    return ({ "refused": issue_json(InvalidSchema) } : Json).stringify()
  }
  let values : Array[Array[Json]] = []
  for item in items {
    guard @decode.closed_object(item, columns.map(column => column.name))
      is Ok(object) &&
      @decode.object_length(item) == Some(columns.length()) else {
      return ({ "refused": issue_json(InvalidSchema) } : Json).stringify()
    }
    let row = []
    for column in columns {
      guard @decode.lookup(object, column.name) is Some(value) else {
        return ({ "refused": issue_json(InvalidSchema) } : Json).stringify()
      }
      let scalar : Json = match @decode.view(value) {
        NullValue => Json::null()
        TextValue(text) => Json(text)
        NumberValue(number) => Json(number)
        BoolValue(boolean) => Json(boolean)
        _ =>
          return (
            { "refused": issue_json(UnrepresentableWrite(column.name)) } : Json).stringify()
      }
      row.push(scalar)
    }
    values.push(row)
  }
  let result : Json = match
    @catalog.update_request(
      { sheet_id, start_row, end_row, start_column, end_column, },
      columns,
      values,
      limits,
    ) {
    Ok(body) => { "body": Json(body) }
    Err(issue) => { "refused": issue_json(issue) }
  }
  result.stringify()
}

///|
type SheetsPageFailure = (String, String?)

///|
fn sheets_contract_failure(issue : @catalog.Issue) -> SheetsPageFailure {
  ("SheetsContractRefused", Some(issue_json(issue).stringify()))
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

///|
#export_name("sheetsCheckSourceGrid")
pub fn sheets_check_source_grid(
  source_profile_wire : String,
  origin : String,
  schema : String,
  sheet_id : Int32,
  start_row : Int32,
  end_row : Int32,
  start_column : Int32,
  end_column : Int32,
) -> Result[Unit, SheetsPageFailure] {
  let invalid = ("InvalidInstalledSourceLimits", None)
  guard @source.parse_json(source_profile_wire, {
      max_input_bytes: 65536,
      max_nodes: 65536,
      max_depth: 32,
    })
    is Ok(original) &&
    @decode.admit(original, {
      max_nodes: 65536,
      max_depth: 32,
      max_string_bytes: 65536,
      max_total_string_bytes: 65536,
    })
    is Ok(original) &&
    @sheets_host.sheets_source_grid_limits(original, origin)
    is Some((page_rows, declaration_bounds)) else {
    return Err(invalid)
  }
  guard columns_of(schema, declaration_bounds) is Some(columns) else {
    return Err(sheets_contract_failure(InvalidSchema))
  }
  @catalog.check_range(
    { sheet_id, start_row, end_row, start_column, end_column, },
    columns,
    {
      ..declaration_bounds,
      max_cells: @sheets_host.sheets_read_cell_limit(
        page_rows,
        columns.length(),
      ),
    },
  ).map_err(sheets_contract_failure)
}

///|
#export_name("sheetsTargetResponse")
pub fn sheets_effect_target_response(
  accepted : Bool,
  status : () -> Double,
  body : () -> Bytes,
  spreadsheet_id : String,
  columns : () -> String,
  sheet_id : Int32,
  start_row : Int32,
  end_row : Int32,
  start_column : Int32,
  end_column : Int32,
  append_sheet_id : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_cells : Int32,
) -> Result[Unit, SheetsPageFailure] {
  sheets_target_response(
    accepted,
    status,
    body,
    spreadsheet_id,
    columns,
    { sheet_id, start_row, end_row, start_column, end_column, },
    append_sheet_id,
    { max_bytes, max_nodes, max_depth, max_cells, },
  )
}
