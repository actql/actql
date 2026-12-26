///|
/// Project an indexed document into two body spellings, an escaped target
/// and a path. The final path check runs after the temporary builder prefix.
pub fn path_record_request_capacity(
  input : @source.ParseLimits,
  target_bytes : Int32,
  fields : Int32,
  field_name_units : Int32,
  path_units : Int32,
  version_units : Int32,
  resource_units : Int32,
) -> @execution.ExecutionCapacity? {
  if input.max_input_bytes < 1 ||
    input.max_nodes < 1 ||
    input.max_depth < 1 ||
    target_bytes < 1 ||
    fields < 1 ||
    field_name_units < 1 ||
    path_units < 0 ||
    version_units < 0 ||
    resource_units < 0 {
    return None
  }
  let b = input.max_input_bytes.to_int64()
  let n = Int32::min(input.max_input_bytes, input.max_nodes)
  let f = fields.to_int64()
  let t = target_bytes.to_int64()
  guard @execution.preparation_normalization_units(target_bytes)
    is Some((uri, _)) else {
    return None
  }
  let prefix = path_units.to_int64() +
    version_units.to_int64() +
    resource_units.to_int64()
  let suffix = field_name_units.to_int64() + 1L + t
  let path = prefix + suffix
  guard @execution.preparation_count([(2L, 1L)], escaped_utf16=[(t, 1L)])
    is Some(target_json) else {
    return None
  }
  let child = @decode.indexed_child_construction_extent()
  guard @execution.preparation_layout_units(
      [
        // Binding, WriteProjection, external Some, WriteBody, request, target
        // alternative, and the bounded request-CID/target export carriers.
        // fieldsOf input, Native field names/selection, and returned copy.
        // Their field metadata and String payloads borrow the original Catalog.
        // Five distinct returned Strings include the two body spellings.
        Records(1L, headers=8L + 5L, references=32L, words=16L),
        ReferenceArrays(1L, arrays=4L, items=0L),
        ReferenceArrays(f, arrays=0L, items=4L),
      ],
      [
        OwnedText(b, copies=2L),
        OwnedText(path, copies=1L),
        OwnedText(target_json, copies=1L),
        OwnedText(71L, copies=1L),
      ],
    )
    is Some(output) &&
    @execution.preparation_layout_units(
      [
        // Current lookup/cell/array item, scalar conversion, and typed
        // refusal alternatives. These close before the next field is emitted.
        // Object-name vector, sorted field copy, active writer pair, and
        // multi-value scalar traversal. No F independent full input copies.
        Records(1L, headers=16L, references=24L, words=32L),
        Instances(1L, child, copies=8L),
        ReferenceArrays(1L, arrays=4L, items=4L),
        ReferenceArrays(n.to_int64(), arrays=0L, items=1L),
        ReferenceArrays(f, arrays=0L, items=1L),
        ScalarArrays(1L, arrays=1L, items=0L),
      ],
      [
        // Temporary path construction and decoded input coexist with the
        // returned body even when the final HTTP path check fails.
        OwnedText(b, copies=1L),
        OwnedText(prefix, copies=2L),
        OwnedText(suffix, copies=2L),
        OwnedText(target_json, copies=2L),
        OwnedText(128L, copies=1L),
        OwnedWire(t, copies=1L),
      ],
    )
    is Some(controls) else {
    return None
  }
  codec_storage(
    output,
    receive=[Indexed(input.max_input_bytes, n, input.max_depth)],
    transform=[uri, controls],
    write=[
      TextCopies(input.max_input_bytes, n, input.max_depth, copies=2, held=2),
      Digest(16, 2),
    ],
  ).bind(@execution.preparation_storage_capacity)
}

///|
/// One before document with a separately spelled target identity and the
/// digests of the logical and physical originals.
pub fn identified_target_capacity(
  input : @source.ParseLimits,
  identity_bytes : Int32,
  fields : Int32,
) -> @execution.ExecutionCapacity? {
  if input.max_input_bytes < 1 ||
    input.max_nodes < 1 ||
    input.max_depth < 1 ||
    identity_bytes < 1 ||
    fields < 1 {
    return None
  }
  let nodes = Int32::min(input.max_input_bytes, input.max_nodes)
  let b = input.max_input_bytes.to_int64()
  let identity = identity_bytes.to_int64()
  let child = @decode.indexed_child_construction_extent()
  guard @execution.preparation_layout_units(
      [
        // Observation(9R), Preview row(5R), expected/observed and
        // later Preview target identities(3R each), plus the original returned
        // bridge field vector and observed-target/Result alternatives.
        Records(1L, headers=10L + 13L, references=32L, words=8L),
        ReferenceArrays(1L, arrays=1L, items=5L),
      ],
      [
        // Expected and observed triples, version digest and preview target.
        OwnedText(b, copies=1L),
        OwnedText(identity, copies=1L),
        OwnedText(71L, copies=10L),
        OwnedText(64L, copies=1L),
      ],
    )
    is Some(output) &&
    @execution.preparation_layout_units(
      [
        // Current field/identity target lookups, cell conversion
        // and typed refusal carriers. Ordered fields borrow Catalog metadata;
        // current decoded array traversal cannot exceed original JSON nodes.
        // Two borrowed metadata lookups (cursor/Some), two byte-span tuples,
        // returned digest Result and loop/error carriers. Hash scratch is
        // sequential with the raw digest; its original block is already below.
        Records(1L, headers=23L, references=27L, words=36L),
        Instances(1L, child, copies=10L),
        ReferenceArrays(1L, arrays=5L, items=16L),
        ReferenceArrays(nodes.to_int64(), arrays=0L, items=1L),
        ReferenceArrays(fields.to_int64(), arrays=0L, items=1L),
      ],
      [
        // Scalar spellings and the record-state digest coexist until the
        // version writer returns.
        OwnedText(b, copies=1L),
        OwnedText(192L, copies=1L),
      ],
    )
    is Some(controls) else {
    return None
  }
  codec_storage(
    output,
    receive=[Indexed(input.max_input_bytes, nodes, input.max_depth)],
    transform=[controls],
    write=[
      TextCopies(
        input.max_input_bytes,
        nodes,
        input.max_depth,
        copies=1,
        held=1,
      ),
      TextCopies(identity_bytes, 2, 1, copies=1, held=1),
      Digest(64, 2),
      Digest(0, 0),
    ],
  ).bind(@execution.preparation_storage_capacity)
}
