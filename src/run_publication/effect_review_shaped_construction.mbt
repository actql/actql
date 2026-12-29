///|
// The original Host pairs the immutable wire with its nominal Preview before
// funding the parser and projection measurement.
fn review_original_wire_geometry(
  wire : String,
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> @encode.EncodingConstructionGeometry? {
  let cursor = match
    @source.start_json_source_preflight(
      wire,
      { max_input_bytes: bytes, max_nodes: nodes, max_depth: depth, },
      data_keys=true,
    ) {
    Ok(value) => value
    Err(_) => return None
  }
  defer @source.cancel_json_source_preflight(cursor)
  while true {
    match @source.advance_json_source_preflight(cursor, 4096) {
      Ok(@source.JsonSourceReady(value, ..)) =>
        return if review_original_geometry_fits(value, nodes, depth) {
          Some(review_original_geometry(value, value.fields))
        } else {
          None
        }
      Ok(@source.JsonSourceContinue(..)) => ()
      _ => return None
    }
  } nobreak {
    None
  }
}

///|
fn review_original_geometry(
  value : @source.JsonSourceGeometry,
  largest_object : Int32,
) -> @encode.EncodingConstructionGeometry {
  {
    bytes: value.input_bytes,
    nodes: value.node_upper,
    depth: value.depth_upper,
    arrays: value.arrays,
    objects: value.objects,
    fields: value.fields,
    largest_object,
    strings: Int32::min(value.node_upper, value.quoted_tokens),
    text_units: value.input_bytes,
  }
}

///|
fn review_original_geometry_fits(
  value : @source.JsonSourceGeometry,
  nodes : Int32,
  depth : Int32,
) -> Bool {
  value.node_upper >= 1 &&
  value.node_upper <= nodes &&
  value.depth_upper >= 1 &&
  value.depth_upper <= depth
}

///|
fn review_original_input_inventory(
  input_geometry : @encode.EncodingConstructionGeometry,
  members : Int32,
  rows : Int32,
) -> EffectPreviewIdentityConstructionInventory? {
  let count = members.to_int64() + rows.to_int64()
  if members < 0 || rows < 0 || count > input_geometry.nodes.to_int64() {
    return None
  }
  guard protocol_wire_codec_construction_inventory(
      input_geometry.bytes,
      input_geometry.nodes,
      input_geometry.depth,
      geometry=Some(input_geometry),
      // Preview semantic hash: root20 minus3 omitted, member27, row8 minus
      // idempotency. These unordered frames can coexist:17+27+7=51.
      live_keys=Some(17 + 27 + 7),
    )
    is Some(shape) &&
    preview_identity_member_row_inventory(count) is Some(identity) else {
    return None
  }
  Some({
    record_headers: shape.record_headers + identity.record_headers,
    reference_slots: shape.reference_slots + identity.reference_slots,
    scalar_words: shape.scalar_words + identity.scalar_words,
    owned_utf16_units: shape.owned_utf16_units + identity.owned_utf16_units,
    owned_wire_bytes: shape.owned_wire_bytes,
  })
}

///|
/// Reserve one parsed private Preview and the bounded measuring frame. The
/// emitted public shape supplies an independent exact outgoing quote.
pub fn effect_review_original_projection_input_inventory(
  original : EffectPreviewIdentity,
  preview_wire : String,
  preview_bytes : Int32,
  preview_nodes : Int32,
  preview_depth : Int32,
) -> EffectPreviewIdentityConstructionInventory? {
  guard review_original_wire_geometry(
      preview_wire, preview_bytes, preview_nodes, preview_depth,
    )
    is Some(geometry) else {
    return None
  }
  let mut rows = 0L
  for keys in original.row_keys {
    rows += keys.length().to_int64()
  }
  if rows > 2147483647L {
    return None
  }
  review_original_input_inventory(
    geometry,
    original.member_cids.length(),
    rows.to_int(),
  )
}

///|
/// Quote the SAME measured Review body through its single strict protocol
/// seal. Only the fixed self field is added. The codec already accounts for
/// the simultaneous canonical body/complete views and the final wire writer.
pub fn effect_review_projection_sealing_inventory(
  measured : @encode.EncodingConstructionGeometry,
) -> EffectPreviewIdentityConstructionInventory? {
  let self_field_bytes = 100
  guard measured.bytes > 0 &&
    measured.bytes <= 2147483647 - self_field_bytes &&
    measured.nodes > 0 &&
    measured.nodes < 2147483647 &&
    measured.fields >= 0 &&
    measured.fields < 2147483647 &&
    measured.strings >= 0 &&
    measured.strings < 2147483647 &&
    measured.text_units >= 0 &&
    measured.text_units <= 2147483647 - self_field_bytes &&
    measured.largest_object >= 0 &&
    measured.largest_object < 2147483647 else {
    return None
  }
  let complete : @encode.EncodingConstructionGeometry = {
    ..measured,
    bytes: measured.bytes + self_field_bytes,
    nodes: measured.nodes + 1,
    fields: measured.fields + 1,
    strings: measured.strings + 1,
    text_units: measured.text_units + self_field_bytes,
    largest_object: measured.largest_object + 1,
  }
  protocol_wire_codec_construction_inventory(
    complete.bytes,
    complete.nodes,
    complete.depth,
    geometry=Some(complete),
    live_keys=Some(13 + 1 + 4 + 8),
  ).map(codec => {
    ..codec,
    record_headers: codec.record_headers + 12L,
    reference_slots: codec.reference_slots + 24L,
    scalar_words: codec.scalar_words + 12L,
    // The authored body String remains borrowed by the Count/parser until
    // strict sealing has finished. No post-return Host/readback owner lives here.
    owned_utf16_units: codec.owned_utf16_units + measured.bytes.to_int64(),
  })
}
