///|
/// A field-to-source mapping emits the checked object schema, row mapping,
/// request and resource identities, preimage, and final document.
pub fn selected_fields_mapping_capacity(
  field_count : Int32,
  source_count : Int32,
  input_units : Int64,
  max_name_bytes : Int32,
  output : @source.ParseLimits,
) -> @execution.ExecutionCapacity? {
  if field_count < 0 ||
    field_count > 1073741821 ||
    source_count < 0 ||
    input_units < 0L ||
    input_units > 2305843009213693951L ||
    max_name_bytes < 1 ||
    output.max_input_bytes < 1 ||
    output.max_nodes < 1 ||
    output.max_depth < 1 {
    return None
  }
  let f = field_count.to_int64()
  let s = source_count.to_int64()
  // Scalar, decimal and string-array schemas may repeat escaped names in
  // both the selected schema and its source list. The output limits cap
  // writer demand. Unused headroom is never initialized.
  guard @execution.preparation_writer_bound(output.max_input_bytes, [
      (4096L, 1L),
      (Int64::min(input_units, output.max_input_bytes.to_int64()), 48L),
      (f, 2048L),
      (s, 1024L),
    ])
    is Some(bytes) &&
    @execution.preparation_writer_bound(output.max_nodes, [
      (256L, 1L),
      (f, 128L),
      (s, 64L),
    ])
    is Some(nodes) else {
    return None
  }
  let depth = Int32::min(output.max_depth, 16)
  // The result keeps the final document, selected names/sources, canonical
  // identifiers and its native/Host projection records. Original field text
  // and the immutable Catalog are references. The final document owns text.
  guard @execution.preparation_layout_units(
      [
        Records(1L, headers=24L, references=48L, words=24L),
        Records(f, headers=4L, references=8L, words=4L),
        Records(s, headers=4L, references=8L, words=4L),
      ],
      [OwnedText(bytes.to_int64(), copies=2L), OwnedText(512L, copies=1L)],
    )
    is Some(retained) else {
    return None
  }
  // Checked Object contracts, selected/sorted name arrays, source maps and
  // the declaration's schema identity remain live with intermediate documents.
  guard codec_object_fields(
      field_count + 2,
      max_name_bytes,
      field_count * 2 + 4,
    )
    is Some(contract) &&
    @execution.preparation_layout_units(
      [
        Records(1L, headers=32L, references=48L, words=32L),
        Records(f, headers=16L, references=24L, words=16L),
        Records(s, headers=12L, references=20L, words=12L),
        ReferenceArrays(1L, arrays=12L, items=16L),
        ReferenceArrays(f, arrays=0L, items=10L),
        ReferenceArrays(s, arrays=0L, items=8L),
        ScalarArrays(1L, arrays=2L, items=64L),
        ScalarArrays(f, arrays=0L, items=4L),
        ScalarArrays(s, arrays=0L, items=4L),
        Maps(1L, maps=4L, entries=0L),
        Maps(f, maps=0L, entries=4L),
        Maps(s, maps=0L, entries=4L),
      ],
      [
        OwnedText(bytes.to_int64(), copies=8L),
        OwnedWire(bytes.to_int64(), copies=2L),
      ],
    )
    is Some(controls) else {
    return None
  }
  codec_storage(retained, transform=[contract, controls], write=[
    TextCopies(bytes, nodes, depth, copies=6, held=0),
    Digest(0, 0),
  ]).bind(@execution.preparation_storage_capacity)
}
