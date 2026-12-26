///|
/// One original object yielded by the preserving JSON grammar. Its decoded
/// flat fields retain the original token spans and the measured text length.
/// Structured fields retain their syntax for ordinary domain admission.
pub struct JsonProjectedRow {
  priv fields : Array[JsonProjectedField]
  priv mut span : Span?
  priv mut nodes : Int32
}

///|
pub struct JsonProjectedField {
  key : String
  key_span : Span
  value : Value
  span : Span
  text_bytes : Int32?
}

///|
pub fn take_json_projected_row(cursor : JsonParse) -> JsonProjectedRow? {
  guard cursor.document.projection is Some(projection) else { return None }
  let row = projection.row
  projection.row = None
  row
}

///|
pub fn json_projected_row_span(row : JsonProjectedRow) -> Span {
  row.span.unwrap()
}

///|
pub fn json_projected_row_fields(
  row : JsonProjectedRow,
) -> ArrayView[JsonProjectedField] {
  row.fields[:]
}

///|
pub fn json_projected_row_nodes(row : JsonProjectedRow) -> Int32 {
  row.nodes
}
