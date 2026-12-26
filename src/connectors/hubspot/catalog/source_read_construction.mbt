///|
// Same twelve sizing scalars, never a Catalog/permission/parser transfer.
fn property_response_geometry_data(
  data : Array[Int32],
  expected_bytes : Int32,
) -> @source.JsonSourceGeometry?? {
  if data.is_empty() {
    Some(None)
  } else {
    if data.length() != 12 || data[0] != expected_bytes {
      return None
    }
    for v in data {
      if v < 0 || v > data[0] {
        return None
      }
    }
    if data[7] > data[6] || data[6] > data[1] {
      return None
    }
    Some(
      Some(
        (
          {
            input_bytes: data[0],
            input_utf16_units: data[1],
            objects: data[2],
            arrays: data[3],
            fields: data[4],
            quoted_tokens: data[5],
            quoted_raw_utf16_units: data[6],
            longest_quoted_raw_utf16: data[7],
            atoms: data[8],
            longest_atom_utf16: data[9],
            depth_upper: data[10],
            node_upper: data[11],
          } : @source.JsonSourceGeometry),
      ),
    )
  }
}
