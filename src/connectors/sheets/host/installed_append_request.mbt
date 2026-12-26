///|
/// Project the original complete row to one literal append request.
pub fn prepare_sheets_append_body(
  columns : Array[@catalog.Column],
  row : String,
  sheet_id : Int32,
  limits : @catalog.Limits,
) -> Result[String, @catalog.Issue] {
  @installed_effect.decode_literal_scalar_record(
    @utf8.encode(row),
    {
      max_input_bytes: limits.max_bytes,
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
    },
    columns,
    column => column.name,
    @catalog.InvalidSchema,
    column => @catalog.UnrepresentableWrite(column),
  ).bind(values => @catalog.append_request(sheet_id, columns, values, limits))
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
