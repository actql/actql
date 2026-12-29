///|
fn result_read_data_cost(nodes : Int64, text : Int64, wire : Int64) -> Int64? {
  @execution.preparation_representation_cost({
    record_headers: 4L * nodes,
    reference_slots: 8L * nodes,
    scalar_words: 4L * nodes,
    owned_utf16_units: text,
    owned_wire_bytes: wire,
  })
}

///|
pub fn result_read_row_cost(units : Int32, max_nodes : Int32) -> Int64? {
  if units < 0 || max_nodes < 1 {
    return None
  }
  result_read_row_nodes_cost(units, Int32::min(units, max_nodes))
}

///|
fn result_read_row_nodes_cost(units : Int32, nodes : Int32) -> Int64? {
  if units < 0 || nodes < 0 {
    return None
  }
  let data = match
    result_read_data_cost(
      nodes.to_int64(),
      6L * units.to_int64(),
      2L * units.to_int64(),
    ) {
    Some(value) => value
    None => return None
  }
  let buffers = match
    @execution.preparation_representation_cost({
      record_headers: 2L,
      reference_slots: 2L * units.to_int64(),
      scalar_words: 2L * units.to_int64(),
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    }) {
    Some(value) => value
    None => return None
  }
  Some(data + buffers)
}

///|
/// Shared immutable workspace quote for the same bounded row-framer inputs.
/// This neither reserves a Request nor certifies Native allocator geometry.
pub fn result_read_frame_cost(max_row : Int32, frame : Int32) -> Int64? {
  if max_row < 1 || frame < 1 {
    return None
  }
  @execution.preparation_representation_cost({
    record_headers: frame.to_int64(),
    reference_slots: frame.to_int64(),
    scalar_words: 0L,
    owned_utf16_units: 2L * max_row.to_int64() + frame.to_int64(),
    owned_wire_bytes: max_row.to_int64() + Int32::min(frame, 65536).to_int64(),
  })
}

///|
/// Original schema/frame quote shared by the installed READ consumers.
pub fn result_read_schema_cost(units : Int32, max_nodes : Int32) -> Int64? {
  if units < 0 || max_nodes < 1 {
    return None
  }
  result_read_data_cost(
    Int32::min(units, max_nodes).to_int64(),
    4L * units.to_int64(),
    units.to_int64(),
  )
}
