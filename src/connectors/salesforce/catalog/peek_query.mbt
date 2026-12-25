///|
/// Encode one admitted page using the existing bounded display shape and
/// the selected order of fields.
pub fn query_page_display_json(
  page : QueryPage,
  max_bytes : Int32,
  max_nodes : Int32,
) -> String raise @encode.EncodeFailure {
  let names = query_page_field_names(page)
  let writer = @encode.writer(max_bytes, max_nodes, 8)
  @encode.begin_array(writer)
  for row in 0..<query_page_row_count(page) {
    @encode.begin_object(writer)
    for column in 0..<names.length() {
      @encode.key(writer, names[column])
      match query_page_cell(page, row, column) {
        Some(value) => @admitted.emit_checked_wire_value(value, writer)
        None => @encode.null_value(writer)
      }
    }
    @encode.end_object(writer)
  }
  @encode.end_array(writer)
  @encode.finish(writer)
}

///|
pub fn prepare_peek_query(
  observation : CatalogObservation,
  resource : String,
  fields : Array[String],
  rows : Int32,
) -> Result[ReadProjection, ReadProjectionIssue] {
  guard observation.binding is SiteCatalog(binding) else {
    return Err(ForeignCurrentObservation)
  }
  prepare_read_projection(observation, binding, resource, fields, 4096).bind(plan => {
    let ordered = if read_projection_id_sortable(plan) {
      guard with_id_order(plan) is Some(value) else { return Err(QueryLimit) }
      value
    } else {
      plan
    }
    guard with_row_limit(ordered, rows) is Some(value) else {
      return Err(QueryLimit)
    }
    Ok(value)
  })
}
