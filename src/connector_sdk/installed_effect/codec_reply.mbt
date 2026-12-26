///|
/// A body with indexed rows and per-row outcome maps. The failed prefix
/// may use all admitted nodes even when the successful response is small.
pub fn indexed_rows_reply_capacity(
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> @execution.ExecutionCapacity? {
  if bytes < 1 || nodes < 1 || depth < 1 {
    return None
  }
  let n = Int32::min(bytes, nodes)
  guard @execution.preparation_layout_units(
      [
        Records(1L, headers=48L, references=64L, words=32L),
        Records(n.to_int64(), headers=8L, references=12L, words=8L),
        ReferenceArrays(1L, arrays=8L, items=24L),
        ReferenceArrays(n.to_int64(), arrays=0L, items=4L),
        Maps(1L, maps=4L, entries=0L),
        Maps(n.to_int64(), maps=0L, entries=2L),
      ],
      [OwnedText(bytes.to_int64(), copies=1L)],
    )
    is Some(views) else {
    return None
  }
  codec_storage(
    {
      record_headers: 8L,
      reference_slots: 16L,
      scalar_words: 4L,
      owned_utf16_units: bytes.to_int64(),
      owned_wire_bytes: 0L,
    },
    receive=[Indexed(bytes, n, depth)],
    transform=[views],
    write=[Digest(0, 0)],
  ).bind(@execution.preparation_storage_capacity)
}

///|
/// The response, its separately checked outcome, and the original target
/// each own a decoder. Published error fields borrow the admitted row.
pub fn correlated_row_reply_capacity(
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
  identity_bytes : Int32,
  fields : Int32,
) -> @execution.ExecutionCapacity? {
  if bytes < 1 || nodes < 1 || depth < 1 || identity_bytes < 1 || fields < 1 {
    return None
  }
  let nodes = Int32::min(bytes, nodes)
  let n = nodes.to_int64()
  let b = bytes.to_int64()
  guard @execution.preparation_json_forest_units([(n, 1L)]) is Some(canonical) &&
    @execution.preparation_layout_units(
      [
        // Write result, row/rejection/Some alternatives, returned
        // projection and error records. Each error/field consumed distinct
        // response nodes; never errors*independently-full max_nodes vectors.
        Records(1L, headers=8L + 12L, references=16L, words=8L),
        Records(n, headers=2L, references=3L, words=1L),
        ReferenceArrays(1L, arrays=2L, items=0L),
        ReferenceArrays(n, arrays=1L, items=2L),
      ],
      [
        // Only the outcome wire and digests survive. Published codes and
        // fields borrow the decoded response.
        OwnedText(b, copies=2L),
        OwnedText(64L, copies=1L),
        OwnedText(71L, copies=8L),
      ],
    )
    is Some(output) &&
    @execution.preparation_layout_units(
      [
        // Current error and published-field selection; validation cursors,
        // sorted canonical field tuples and failed typed alternatives. The
        // declared-field vector borrows the original immutable projection.
        Records(1L, headers=32L, references=48L, words=48L),
        Records(n, headers=8L, references=8L, words=8L),
        ReferenceArrays(1L, arrays=6L, items=1L),
        ReferenceArrays(n, arrays=0L, items=3L),
        ReferenceArrays(fields.to_int64(), arrays=0L, items=2L),
        ScalarArrays(1L, arrays=1L, items=1L),
        ScalarArrays(depth.to_int64(), arrays=0L, items=1L),
      ],
      [
        OwnedText(b, copies=2L),
        OwnedText(identity_bytes.to_int64(), copies=1L),
        OwnedWire(b, copies=1L),
        OwnedWire(identity_bytes.to_int64(), copies=1L),
      ],
    )
    is Some(controls) else {
    return None
  }
  let input = Indexed(bytes, nodes, depth)
  codec_storage(
    output,
    receive=[input, input, Indexed(identity_bytes, 64, 8)],
    transform=[canonical, controls],
    write=[TextCopies(bytes, nodes, depth, copies=2, held=1), Digest(64, 2)],
  ).bind(@execution.preparation_storage_capacity)
}

///|
/// An acknowledgement classified from borrowed object views. Both the
/// coordinate marker and the outcome can be emitted before the result
/// escapes. All lookups share one original literal and at most five maps.
pub fn coordinate_reply_capacity(
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
  marker_bytes~ : Int32,
  outcome_bytes~ : Int32,
) -> @execution.ExecutionCapacity? {
  if bytes < 1 ||
    nodes < 1 ||
    depth < 1 ||
    depth == 2147483647 ||
    marker_bytes < 1 ||
    outcome_bytes < 1 {
    return None
  }
  guard @execution.preparation_layout_units(
      [
        Records(1L, headers=32L, references=64L, words=24L),
        ReferenceArrays(1L, arrays=5L, items=0L),
        Maps(1L, maps=5L, entries=0L),
        Maps(nodes.to_int64(), maps=0L, entries=1L),
      ],
      [],
    )
    is Some(views) &&
    @execution.preparation_native_json_units(marker_bytes, 8, GrowingJson)
    is Some(marker) &&
    @execution.preparation_canonical_json_units(8, 2, objects=2)
    is Some(canonical) else {
    return None
  }
  codec_storage(
    @execution.preparation_string_units(outcome_bytes.to_int64()),
    receive=[Literal(bytes, nodes, depth)],
    transform=[views, marker, canonical],
    write=[Text(marker_bytes, 8, 2), Text(outcome_bytes, 3, 1)],
  ).bind(@execution.preparation_storage_capacity)
}
