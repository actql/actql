///|
/// Decode a numeric account identity, recheck its spelling, and export the
/// fixed identity or refusal. The optional projection borrows the original
/// digest but must retain its name after the parser and export are released.
pub fn numeric_identity_capacity(
  body_bytes : Int32,
  encoded_units : Int32,
  identity_units : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  retain_identity~ : Bool,
) -> @execution.ExecutionCapacity? {
  if body_bytes < 0 ||
    encoded_units < 0 ||
    identity_units < 0 ||
    max_bytes < 1 ||
    body_bytes > max_bytes ||
    max_nodes < 1 ||
    max_depth < 1 {
    return None
  }
  let b = Int32::max(1, body_bytes)
  let n = Int32::min(b, max_nodes)
  guard @execution.preparation_layout_units(
      [
        // The account view, lookup, integer and decimal outcomes survive
        // through export. Include both builder backings, the copied lexeme
        // and the final canonical coefficient.
        Records(1L, headers=48L, references=64L, words=48L),
        ReferenceArrays(1L, arrays=8L, items=32L),
        ScalarArrays(1L, arrays=2L, items=32L),
        ScalarArrays(b.to_int64(), arrays=0L, items=3L),
        Maps(1L, maps=4L, entries=8L),
        Maps(n.to_int64(), maps=0L, entries=1L),
      ],
      [
        OwnedText(b.to_int64(), copies=4L),
        OwnedText(encoded_units.to_int64(), copies=1L),
        OwnedText(identity_units.to_int64(), copies=1L),
        OwnedText(256L, copies=1L),
        OwnedWire(body_bytes.to_int64(), copies=1L),
      ],
    )
    is Some(account) &&
    codec_peak(receive=[Indexed(b, n, max_depth)], transform=[account], write=[
      Text(256, 8, 3),
      Digest(0, 0),
    ])
    is Some(peak) else {
    return None
  }
  if !retain_identity {
    return Some(peak)
  }
  guard @execution.preparation_layout_units(
      [Records(1L, headers=4L, references=8L, words=2L)],
      [
        OwnedText(identity_units.to_int64(), copies=1L),
        OwnedText(64L, copies=1L),
      ],
    )
    is Some(account) &&
    @execution.preparation_retained_capacity([account]) is Some(retained) &&
    @execution.add_execution_capacity(
      retained,
      @execution.project_preparation_capacity(peak, PeakAsWorkspace),
    )
    is Some(result) else {
    return None
  }
  Some(result)
}
