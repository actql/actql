///|
pub(all) struct HttpDetailRead {
  request_operation : String
  request_query : Array[(String, String)]
  key_field : String
  columns : Array[(String, @contract.Contract)]
  content_limits : Array[String]
  project : (@decode.ObjectView, String, ContentBudget) -> Result[
    Array[@admitted.Value],
    ListIssue,
  ]
}

///|
pub fn HttpDetailRead::rows_wire(
  self : Self,
  body : Bytes,
  key : String,
  columns : ArrayView[String],
  body_limits : DecodeLimits,
  wire_bounds : (Int32, Int32, Int32),
  content : Map[String, Int32],
) -> Result[String, ListIssue] {
  let (max_bytes, max_nodes, max_depth) = wire_bounds
  read_followup_response(body, body_limits, self.key_field, key)
  .bind(root => (self.project)(root, key, content_budget(content)))
  .bind(values => {
    projected_row_wire(
      self.columns,
      values,
      columns,
      {
        max_nodes: body_limits.max_value_nodes,
        max_depth: body_limits.max_depth,
        max_text_bytes: body_limits.max_value_text_bytes,
      },
      max_bytes,
      max_nodes,
      max_depth,
    )
  })
}
