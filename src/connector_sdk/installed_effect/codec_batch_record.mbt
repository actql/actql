///|
/// A set of typed field writes with a marker and an independent keyed read.
/// Inputs, output, batch body and read request each keep their own limits.
pub fn batch_record_request_capacity(
  input : @source.ParseLimits,
  result : @source.ParseLimits,
  batch_body : @source.ParseLimits,
  lookup : @source.ParseLimits,
  value_nodes~ : Int32,
  name_bytes~ : Int32,
  value_text_bytes~ : Int32,
  fields~ : Int32,
  field_units~ : Int32,
  binding_units~ : Int32,
) -> @execution.ExecutionCapacity? {
  if fields < 1 ||
    field_units < 1 ||
    binding_units < 1 ||
    name_bytes < 1 ||
    value_nodes < 1 ||
    value_text_bytes < 1 {
    return None
  }
  let f = fields.to_int64()
  let b = input.max_input_bytes.to_int64()
  let output = result.max_input_bytes.to_int64()
  let batch = batch_body.max_input_bytes.to_int64()
  let read_bytes = lookup.max_input_bytes.to_int64()
  // Original value, selector and marked string-property decoders execute
  // sequentially. A complete maximum decoder covers their failure prefixes;
  // the retained body documents above coexist with that private decoder.
  let parse_bytes = Int32::max(
    input.max_input_bytes,
    batch_body.max_input_bytes,
  )
  let parse_nodes = Int32::min(
    parse_bytes,
    Int32::max(input.max_nodes, batch_body.max_nodes),
  )
  let parse_depth = Int32::max(input.max_depth, batch_body.max_depth)
  let values = Int32::min(parse_bytes, value_nodes).to_int64()
  guard codec_object_fields(fields, name_bytes, fields) is Some(contract) &&
    @execution.preparation_layout_units(
      [
        // Object/field/target lookup Results, cursor alternatives, sorted names,
        // request/marker argument vectors and the active typed-cell comparison.
        // The two checked cell forests have at most V nodes each; their source
        // input and output text are disjoint fields, never F full input copies.
        Records(1L, headers=48L, references=96L, words=64L),
        Records(f, headers=20L, references=32L, words=20L),
        Records(values, headers=4L, references=8L, words=4L),
        ReferenceArrays(1L, arrays=16L, items=64L),
        ReferenceArrays(f, arrays=0L, items=12L),
        ReferenceArrays(values, arrays=0L, items=4L),
        ScalarArrays(1L, arrays=4L, items=0L),
        ScalarArrays(b, arrays=0L, items=4L),
        ScalarArrays(values, arrays=0L, items=4L),
        Maps(1L, maps=8L, entries=0L),
        Maps(f, maps=0L, entries=4L),
        Maps(values, maps=0L, entries=1L),
      ],
      [
        // Logical and physical preimages can precede the final output check.
        // Charge the full nested escaping prefix even on a failed request.
        OwnedText(b, copies=12L),
        OwnedText(batch, copies=12L),
        OwnedText(binding_units.to_int64(), copies=12L),
        OwnedText(field_units.to_int64(), copies=12L),
        OwnedText(value_text_bytes.to_int64(), copies=4L),
        OwnedText(4096L, copies=1L),
        OwnedWire(b, copies=2L),
        OwnedWire(batch, copies=2L),
      ],
    )
    is Some(controls) &&
    @execution.preparation_layout_units(
      [
        // Body, selector, batches, marker, read request and finalization envelopes.
        Records(1L, headers=48L, references=192L, words=32L),
        Records(f, headers=0L, references=8L, words=0L),
      ],
      [
        // The marked body is a new document. Installed names remain borrowed.
        OwnedText(output, copies=3L),
        OwnedText(batch, copies=1L),
        OwnedText(b, copies=3L),
        OwnedText(read_bytes, copies=1L),
        OwnedText(71L, copies=1L),
      ],
    )
    is Some(retained) else {
    return None
  }
  codec_storage(
    retained,
    receive=[Indexed(parse_bytes, parse_nodes, parse_depth)],
    transform=[contract, controls],
    write=[
      TextCopies(
        result.max_input_bytes,
        result.max_nodes,
        result.max_depth,
        copies=2,
        held=0,
      ),
      Text(input.max_input_bytes, input.max_nodes, input.max_depth),
      TextCopies(
        batch_body.max_input_bytes,
        batch_body.max_nodes,
        batch_body.max_depth,
        copies=2,
        held=0,
      ),
      Text(lookup.max_input_bytes, lookup.max_nodes, lookup.max_depth),
      Digest(0, 0),
    ],
  ).bind(@execution.preparation_storage_capacity)
}

///|
/// Finalization retains the marked body and its digest over the same private
/// workspace as the complete request. The caller retains the prior request.
pub fn marked_batch_capacity(
  original : @execution.ExecutionCapacity,
  bytes : Int32,
) -> @execution.ExecutionCapacity? {
  if bytes < 1 {
    return None
  }
  guard @execution.preparation_layout_units(
      [Records(1L, headers=8L, references=48L, words=8L)],
      [OwnedText(bytes.to_int64(), copies=1L), OwnedText(71L, copies=1L)],
    )
    is Some(marked) &&
    @execution.preparation_retained_capacity([marked]) is Some(retained) &&
    @execution.add_execution_capacity(
      retained,
      @execution.project_preparation_capacity(original, WorkspaceOnly),
    )
    is Some(result) else {
    return None
  }
  Some(result)
}

///|
/// A selected row projected into a typed before value and binding guard.
pub fn indexed_target_capacity(
  input : @source.ParseLimits,
  output : @source.ParseLimits,
  value_nodes~ : Int32,
  value_text_bytes~ : Int32,
  fields~ : Int32,
  field_units~ : Int32,
  binding_units~ : Int32,
) -> @execution.ExecutionCapacity? {
  if fields < 1 ||
    field_units < 1 ||
    binding_units < 1 ||
    value_nodes < 1 ||
    value_text_bytes < 1 ||
    input.max_input_bytes < 1 ||
    output.max_input_bytes < 1 ||
    input.max_depth < 1 ||
    output.max_depth < 1 {
    return None
  }
  let bytes = input.max_input_bytes
  let nodes = Int32::min(bytes, input.max_nodes)
  let values = Int32::min(bytes, value_nodes).to_int64()
  let f = fields.to_int64()
  guard @execution.preparation_writer_bound(
      output.max_input_bytes,
      [(f, 64L), (1024L, 1L)],
      escaped_utf16=[(bytes.to_int64(), 1L), (field_units.to_int64(), 1L)],
    )
    is Some(output_bytes) &&
    @execution.preparation_writer_bound(output.max_nodes, [
      (bytes.to_int64(), 2L),
      (f, 4L),
      (16L, 1L),
    ])
    is Some(output_nodes) &&
    @execution.preparation_writer_bound(value_text_bytes, [(f, 64L)], escaped_utf16=[
      (bytes.to_int64(), 1L),
    ])
    is Some(value_text) else {
    return None
  }
  guard @execution.preparation_layout_units(
      [
        // Page/record/cell views, checked values and recheck/selector maps. One
        // row per physical child; malformed wider responses stop before admission.
        Records(1L, headers=64L, references=96L, words=48L),
        Records(f, headers=24L, references=40L, words=24L),
        Records(values, headers=4L, references=8L, words=4L),
        ReferenceArrays(1L, arrays=12L, items=48L),
        ReferenceArrays(f, arrays=0L, items=8L),
        ReferenceArrays(values, arrays=0L, items=4L),
        ScalarArrays(1L, arrays=4L, items=0L),
        ScalarArrays(bytes.to_int64(), arrays=0L, items=4L),
        Maps(1L, maps=8L, entries=0L),
        Maps(nodes.to_int64(), maps=0L, entries=2L),
        Maps(f, maps=0L, entries=4L),
      ],
      [
        // Split arrays, normalized Decimal and UTC text, the canonical row
        // and the exact guard preimage end before the target escapes.
        OwnedText(value_text.to_int64(), copies=4L),
        OwnedText(output_bytes.to_int64(), copies=8L),
        OwnedText(binding_units.to_int64(), copies=6L),
        OwnedText(1024L, copies=1L),
        OwnedWire(output.max_input_bytes.to_int64(), copies=1L),
      ],
    )
    is Some(controls) &&
    @execution.preparation_layout_units(
      [
        Records(1L, headers=8L, references=16L, words=8L),
        Records(output_nodes.to_int64(), headers=1L, references=2L, words=1L),
      ],
      [
        OwnedText(output_bytes.to_int64(), copies=1L),
        OwnedText(field_units.to_int64(), copies=1L),
        OwnedText(71L, copies=1L),
      ],
    )
    is Some(retained) else {
    return None
  }
  let indexed = Indexed(bytes, nodes, input.max_depth)
  codec_storage(retained, receive=[indexed, indexed], transform=[controls], write=[
    Text(output_bytes, output_nodes, Int32::min(output.max_depth, 6)),
    Digest(0, 0),
  ]).bind(@execution.preparation_storage_capacity)
}
