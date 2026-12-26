///|
/// The original selector is borrowed. A conditional path is escaped and
/// encoded before the request, its fence and its CID leave this stage.
pub fn conditional_path_capacity(
  path_bytes : Int32,
) -> @execution.ExecutionCapacity? {
  if path_bytes < 1 {
    return None
  }
  let path = path_bytes.to_int64()
  guard @execution.preparation_layout_units(
      [Records(1L, headers=32L, references=48L, words=0L)],
      [OwnedText(path, copies=12L), OwnedWire(path, copies=6L)],
    )
    is Some(work) else {
    return None
  }
  codec_storage(
    {
      ..@execution.empty_preparation_units(),
      record_headers: 8L,
      reference_slots: 16L,
      owned_utf16_units: 71L,
    },
    transform=[work],
  ).bind(@execution.preparation_storage_capacity)
}

///|
/// Capture or restore an observed document with a conditional path, header
/// entries and a canonical before projection. The transport owns its bytes.
pub fn conditional_target_capacity(
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
  entries : Int32,
  path_bytes : Int32,
  projection_bytes : Int32,
  envelope_nodes~ : Int32,
) -> @execution.ExecutionCapacity? {
  if bytes < 0 ||
    nodes < 1 ||
    depth < 1 ||
    entries < 0 ||
    path_bytes < 1 ||
    projection_bytes < 1 ||
    envelope_nodes < 1 {
    return None
  }
  let path = path_bytes.to_int64()
  let output = projection_bytes.to_int64()
  let length = bytes.to_int64()
  let n = Int32::max(1, Int32::min(bytes, nodes))
  let d = Int32::min(n, depth)
  guard n <= 2147483647 - envelope_nodes &&
    @execution.preparation_data_json_emission_units(
      [(n.to_int64(), 3L), (envelope_nodes.to_int64(), 3L)],
      projection_bytes,
      n + envelope_nodes,
      [
        OwnedText(output, copies=4L),
        OwnedText(path, copies=8L),
        OwnedWire(output, copies=2L),
        OwnedWire(length, copies=1L),
      ],
      Int32::max(4, d),
    )
    is Some(emit) &&
    @execution.preparation_layout_units(
      [
        Records(1L, headers=48L, references=96L, words=48L),
        Records(entries.to_int64(), headers=8L, references=16L, words=0L),
      ],
      [
        OwnedText(path, copies=4L),
        OwnedText(length, copies=1L),
        OwnedText(output, copies=2L),
      ],
    )
    is Some(kept) else {
    return None
  }
  codec_storage(kept, receive=[Preserving(Int32::max(1, bytes), n, d)], transform=[
    emit,
  ]).bind(@execution.preparation_storage_capacity)
}

///|
/// Project a status-only response. The borrowed body is never parsed.
pub fn status_reply_capacity(
  outcome_bytes : Int32,
) -> @execution.ExecutionCapacity? {
  if outcome_bytes < 1 {
    return None
  }
  let length = outcome_bytes.to_int64()
  let base = @execution.empty_preparation_units()
  codec_storage(
    {
      ..base,
      record_headers: 12L,
      reference_slots: 24L,
      owned_utf16_units: length,
    },
    transform=[
      {
        ..base,
        record_headers: 40L,
        reference_slots: 80L,
        owned_utf16_units: 4L * length,
        owned_wire_bytes: length,
      },
    ],
  ).bind(@execution.preparation_storage_capacity)
}
