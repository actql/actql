///|
fn client_local_scalar_wire_byte_bound(
  fields : Int32,
  names : Int32,
  rows : Int32,
) -> Int32? {
  if fields < 0 ||
    fields > client_local_schema_proof_work() ||
    names < 0 ||
    rows < 0 {
    return None
  }
  client_local_json_leaf_wire_byte_bound(
    fields,
    rows,
    rows.to_int64() * names.to_int64(),
  )
}

///|
// One wire formula for flat JSON leaves. The original value budget includes
// both field-name and Text payload bytes. Numeric-only schemas supply their
// exact name-byte envelope above; no Text policy or capacity is changed.
fn client_local_json_leaf_wire_byte_bound(
  fields : Int32,
  rows : Int32,
  total_text_bytes : Int64,
) -> Int32? {
  if fields > client_local_schema_proof_work() {
    return None
  }
  @execution.flat_relation_wire_byte_bound(fields, rows, total_text_bytes)
}
