///|
/// The installing salesforceWriteDriver closure, its returned original method
/// view and the initializer's one result holder. Installed Mapping/Catalog,
/// Site, namespace functions and limits are borrowed from this SAME parent.
/// This does not fund later per-Run callbacks or infer a managed recipe.
pub fn effect_driver_construction_capacity() -> @execution.ExecutionCapacity? {
  // Six helpers, twelve public callbacks and eight installation views.
  @installed_effect.installed_binding_capacity(
    OperationFamilies(kinds=3),
    methods=26,
  )
}

///|
/// Recovery keeps this connector bundle's original Preview identity through
/// request reconstruction, then returns only the requests and Catalogs. The
/// complete identity constructor is therefore private capture workspace, not
/// another permanently retained Preview or an allowance inferred from rows.
pub fn effect_recovery_preview_construction_capacity(
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> @execution.ExecutionCapacity? {
  guard @publication.effect_preview_identity_construction_inventory(
      bytes, nodes, depth,
    )
    is Some(peak) else {
    return None
  }
  @execution.preparation_storage_capacity({
    retained: @execution.empty_preparation_units(),
    workspace: {
      record_headers: peak.record_headers,
      reference_slots: peak.reference_slots,
      scalar_words: peak.scalar_words,
      owned_utf16_units: peak.owned_utf16_units,
      owned_wire_bytes: peak.owned_wire_bytes,
    },
  })
}

///|
/// prepare_write_projection -> prepare_execution_write_body -> original
/// SingleWriteRequest/CID and target JSON export. Body DATA stays preserving;
/// only the existing external-ID URI owner performs its original NFC step.
/// Input String/Bytes, Host JSON output, HTTP and recovery are composed by the
/// same checked implementation recipe, never inferred from these quantities.
pub fn effect_request_construction_capacity(
  body : @catalog.WriteBodyLimits,
  request : @catalog.WriteRequestLimits,
  fields : Int32,
  field_name_units : Int32,
  api_units : Int32,
  resource_units : Int32,
) -> @execution.ExecutionCapacity? {
  if body.max_bytes < 1 ||
    body.max_nodes < 1 ||
    body.max_depth < 1 ||
    request.max_path_bytes < 1 ||
    request.max_target_bytes < 1 ||
    request.max_body_bytes < 1 ||
    fields < 1 ||
    field_name_units < 1 ||
    api_units < 1 ||
    resource_units < 1 {
    return None
  }
  let b = body.max_bytes.to_int64()
  let n = Int32::min(body.max_bytes, body.max_nodes)
  let f = fields.to_int64()
  let t = request.max_target_bytes.to_int64()
  guard @execution.preparation_count([
      ("/services/data//sobjects//".length().to_int64(), 1L),
      (api_units.to_int64(), 1L),
      (resource_units.to_int64(), 1L),
      (field_name_units.to_int64(), 1L),
      (1L, 1L),
      (t, 1L),
    ])
    is Some(path) &&
    @execution.preparation_count([(2L, 1L)], escaped_utf16=[(t, 1L)])
    is Some(target_json) else {
    return None
  }
  @installed_effect.codec_capacity(
    Layout(
      [
        // Binding, WriteProjection, external Some, WriteBody, request, target
        // alternative, and the bounded request-CID/target export carriers.
        // fieldsOf input, Native field names/selection, and returned copy.
        // Their field metadata and String payloads borrow the original Catalog.
        // Five distinct returned Strings include the two body spellings.
        Records(1L, headers=13L, references=32L, words=16L),
        ReferenceArrays(1L, arrays=4L, items=0L),
        ReferenceArrays(f, arrays=0L, items=4L),
      ],
      [
        OwnedText(b, copies=2L),
        OwnedText(path, copies=1L),
        OwnedText(target_json, copies=1L),
        OwnedText(71L, copies=1L),
      ],
    ),
    receive=[Indexed(body.max_bytes, n, body.max_depth)],
    transform=[
      NormalizedText(request.max_target_bytes),
      IndexedChildren(copies=8),
      Layout(
        [
          // Current lookup/cell/array item, scalar conversion, and typed
          // refusal alternatives. These close before the next field is emitted.
          // Object-name vector, sorted field copy, active writer pair, and
          // multi-value scalar traversal. No F independent full input copies.
          Records(1L, headers=16L, references=24L, words=32L),
          ReferenceArrays(1L, arrays=4L, items=4L),
          ReferenceArrays(n.to_int64(), arrays=0L, items=1L),
          ReferenceArrays(f, arrays=0L, items=1L),
          ScalarArrays(1L, arrays=1L, items=0L),
        ],
        [
          // Temporary path construction and decoded input coexist with the
          // returned body even when the final HTTP path check fails.
          OwnedText(b, copies=1L),
          OwnedText(path, copies=2L),
          OwnedText(target_json, copies=2L),
          OwnedText(128L, copies=1L),
          OwnedWire(t, copies=1L),
        ],
      ),
    ],
    write=[
      TextCopies(body.max_bytes, n, body.max_depth, copies=2, held=2),
      Digest(16, 2),
    ],
  )
}

///|
/// ONE target response followed by its original Preview-row projection.
/// The physical response Bytes and original request/Catalog are borrowed.
/// This inventory keeps their returned observation/row, original before wire
/// and all target identity digests; HTTP/credential/Host parsing is composed
/// by the existing Plan recipe, not granted by this constructor quantity.
pub fn effect_target_construction_capacity(
  limits : @catalog.TargetObservationLimits,
  fields : Int32,
) -> @execution.ExecutionCapacity? {
  guard limits.max_bytes > 0 &&
    limits.max_nodes > 0 &&
    limits.max_depth > 0 &&
    limits.max_identity_bytes > 0 &&
    fields > 0 else {
    return None
  }
  let nodes = Int32::min(limits.max_bytes, limits.max_nodes)
  let b = limits.max_bytes.to_int64()
  let identity = limits.max_identity_bytes.to_int64()
  @installed_effect.codec_capacity(
    Layout(
      [
        // Observation(9R), Preview row(5R), expected/observed and
        // later Preview target identities(3R each), plus the original returned
        // bridge field vector and observed-target/Result alternatives.
        Records(1L, headers=23L, references=32L, words=8L),
        ReferenceArrays(1L, arrays=1L, items=5L),
      ],
      [
        // Expected and observed triples, version digest and preview target.
        OwnedText(b, copies=1L),
        OwnedText(identity, copies=1L),
        OwnedText(71L, copies=10L),
        OwnedText(64L, copies=1L),
      ],
    ),
    receive=[Indexed(limits.max_bytes, nodes, limits.max_depth)],
    transform=[
      IndexedChildren(copies=10),
      Layout(
        [
          // Current field/identity target lookups, cell conversion
          // and typed refusal carriers. Ordered fields borrow Catalog metadata;
          // current decoded array traversal cannot exceed original JSON nodes.
          // Two borrowed metadata lookups (cursor/Some), two byte-span tuples,
          // returned digest Result and loop/error carriers. Hash scratch is
          // sequential with the raw digest; its original block is already below.
          Records(1L, headers=23L, references=27L, words=36L),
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
      ),
    ],
    write=[
      TextCopies(limits.max_bytes, nodes, limits.max_depth, copies=1, held=1),
      TextCopies(limits.max_identity_bytes, 2, 1, copies=1, held=1),
      Digest(64, 2),
      Digest(0, 0),
    ],
  )
}

///|
/// Original single-record success/rejection classification, typed outcome
/// writer, and the subsequent data-key Preview-row/outcome correspondence.
/// Unknown/unclassified replies retain the physical observation in its old
/// owner; this quantity neither classifies one nor acknowledges its cleanup.
pub fn effect_response_construction_capacity(
  limits : @catalog.WriteCollectionResponseLimits,
  identity_bytes : Int32,
  fields : Int32,
) -> @execution.ExecutionCapacity? {
  let bytes = limits.max_bytes
  let depth = limits.max_depth
  let nodes = Int32::min(bytes, limits.max_nodes)
  guard nodes > 0 && depth > 0 && fields > 0 && identity_bytes > 0 else {
    return None
  }
  let b = bytes.to_int64()
  let n = nodes.to_int64()
  let identity = identity_bytes.to_int64()
  let input = @installed_effect.CodecRead::Indexed(bytes, nodes, depth)
  @installed_effect.codec_capacity(
    // Each rejected field consumes a response node. The projection borrows
    // the published codes and keeps the outcome and digests.
    Layout(
      [
        Records(1L, headers=20L, references=16L, words=8L),
        Records(n, headers=2L, references=3L, words=1L),
        ReferenceArrays(1L, arrays=2L, items=0L),
        ReferenceArrays(n, arrays=1L, items=2L),
      ],
      [
        OwnedText(b, copies=2L),
        OwnedText(64L, copies=1L),
        OwnedText(71L, copies=8L),
      ],
    ),
    receive=[input, input, Indexed(identity_bytes, 64, 8)],
    transform=[
      JsonForest([(n, 1L)]),
      // Current error, failed alternatives and ordered field tuples.
      Layout(
        [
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
          OwnedText(identity, copies=1L),
          OwnedWire(b, copies=1L),
          OwnedWire(identity, copies=1L),
        ],
      ),
    ],
    write=[TextCopies(bytes, nodes, depth, copies=2, held=1), Digest(64, 2)],
  )
}
