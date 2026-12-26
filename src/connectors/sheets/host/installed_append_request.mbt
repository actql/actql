///|
/// Project the original complete row to one literal append request.
pub fn prepare_sheets_append_body(
  columns : Array[@catalog.Column],
  row : String,
  sheet_id : Int32,
  limits : @catalog.Limits,
) -> Result[String, @catalog.Issue] {
  guard @source.parse_json_bytes_preserving(@utf8.encode(row), {
      max_input_bytes: limits.max_bytes,
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
    })
    is Ok(root) &&
    root.value is @source.Object(fields) &&
    fields.length() == columns.length() &&
    fields.all(field => columns.any(column => column.name == field.key)) else {
    return Err(InvalidSchema)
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
      return Err(UnrepresentableWrite(column.name))
    }
    let scalar : Json = match value.value {
      @source.Null => Json::null()
      @source.String(text) => Json(text)
      @source.Number(number) => Json(number)
      @source.Bool(boolean) => Json(boolean)
      _ => return Err(UnrepresentableWrite(column.name))
    }
    values.push(scalar)
  }
  @catalog.append_request(sheet_id, columns, values, limits)
}

///|
pub fn sheets_issue_json(issue : @catalog.Issue) -> Json {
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
