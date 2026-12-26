///|
/// The installing salesforceWriteDriver closure, its returned original method
/// view and the initializer's one result holder. Installed Mapping/Catalog,
/// Site, namespace functions and limits are borrowed from this SAME parent.
/// This does not fund later per-Run callbacks or infer a managed recipe.
pub fn effect_driver_construction_capacity() -> @execution.ExecutionCapacity? {
  guard @shape.collection_layout_extent([
      // Six private helpers, twelve original method closures, plus installing
      // mapping/occurrence callbacks. Include each closure's captured view;
      // shared engine environment representation is conservatively co-held.
      // Three closed kind recipes: eight returned capacities, nine possible
      // typed operation extents, seven credential selections, nine JS
      // operation entries, root/selectors and their original typed carriers.
      // Staging keeps both initial/maximum capacity sets, eight extra extent
      // alternatives/four Some maxima, and four original callback/context
      // pairs per kind. Six added captured native methods share one owner.
      // The current-body projector adds the same 2H14R original-method view.
      // Two warm selectors per kind each retain their original extent and
      // closure context (2H14R); request selection adds one recipe reference.
      // Its equal-bound request stage adds the real extent (1H8R2W),
      // maximum Some (1H1R) and constructor Result (1H1R) before selection.
      // The three original immutable kind labels borrow module Strings.
      Records(
        1L,
        headers=2L * 26L +
          3L +
          3L * (24L + 17L + 7L + 9L + 3L + 16L + 4L + 8L + 4L + 3L),
        references=26L * 14L +
          19L +
          3L * (17L * 8L + 7L * 3L + 9L * 2L + 48L + 4L + 4L * 14L + 29L + 10L),
        words=1L + 3L * (24L * 2L + 17L * 4L + 7L * 3L + 32L + 4L + 2L),
      ),
      ReferenceArrays(
        1L,
        arrays=4L + 3L * 9L,
        items=3L + 22L + 8L + 6L + 3L * (24L + 4L + 5L + 7L + 4L + 24L),
      ),
    ])
    is Some(owned) else {
    return None
  }
  @execution.preparation_retained_capacity([
    @execution.preparation_collection_units(owned),
  ])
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
  guard @execution.preparation_indexed_json_parse_units(
      body.max_bytes,
      n,
      body.max_depth,
      false,
    )
    is Some(parsed) &&
    @execution.preparation_json_writer_units(
      body.max_bytes,
      n,
      body.max_depth,
      copies=2,
      retained_outputs=2,
    )
    is Some(writer) &&
    @execution.preparation_hash_writer_units(16, 2) is Some(hash) &&
    // The existing NFC+LF inventory contains every original NFC URI phase.
    // LF is unused here; this is an upper constructor envelope, not another
    // transformation of the target or of any body DATA.
    @execution.preparation_normalization_units(request.max_target_bytes)
    is Some((uri, _)) else {
    return None
  }
  // The prefix is constructed BEFORE the final path-byte refusal. Do not
  // replace its original immutable API/resource lengths by max_path_bytes.
  let prefix = "/services/data//sobjects//".length().to_int64() +
    api_units.to_int64() +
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
        // Current lookup/cell/array item, Date/Decimal conversion, and typed
        // refusal alternatives. These close before the next field is emitted.
        // Object-name vector, sorted field copy, active writer pair, and
        // multipicklist scalar traversal. No F independent full input copies.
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
  @execution.preparation_workspace_capacity(output, [
    parsed, writer, hash, uri, controls,
  ])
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
  if limits.max_bytes < 1 ||
    limits.max_nodes < 1 ||
    limits.max_depth < 1 ||
    limits.max_identity_bytes < 1 ||
    fields < 1 {
    return None
  }
  let nodes = Int32::min(limits.max_bytes, limits.max_nodes)
  let b = limits.max_bytes.to_int64()
  let identity = limits.max_identity_bytes.to_int64()
  guard @execution.preparation_indexed_json_parse_units(
      limits.max_bytes,
      nodes,
      limits.max_depth,
      false,
    )
    is Some(parsed) &&
    @execution.preparation_json_writer_units(
      limits.max_bytes,
      nodes,
      limits.max_depth,
      retained_outputs=1,
    )
    is Some(before) &&
    @execution.preparation_json_writer_units(
      limits.max_identity_bytes,
      2,
      1,
      retained_outputs=1,
    )
    is Some(target) &&
    @execution.preparation_hash_writer_units(64, 2) is Some(digest) &&
    @execution.preparation_hash_writer_units(0, 0) is Some(physical_digest) else {
    return None
  }
  let child = @decode.indexed_child_construction_extent()
  guard @execution.preparation_layout_units(
      [
        // TargetObservation(9R), TargetPreviewRow(5R), expected/observed and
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
        // Current field/Id/external target lookups, emit_write_cell conversion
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
  @execution.preparation_workspace_capacity(output, [
    parsed, before, target, digest, physical_digest, controls,
  ])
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
  if limits.max_bytes < 1 ||
    limits.max_nodes < 1 ||
    limits.max_depth < 1 ||
    identity_bytes < 1 ||
    fields < 1 {
    return None
  }
  let nodes = Int32::min(limits.max_bytes, limits.max_nodes)
  let n = nodes.to_int64()
  let b = limits.max_bytes.to_int64()
  guard @execution.preparation_indexed_json_parse_units(
      limits.max_bytes,
      nodes,
      limits.max_depth,
      false,
    )
    is Some(response) &&
    // check_effect_preview_row_outcome reparses the emitted outcome with
    // data_keys=true, converts it to CanonicalValue and re-emits it before
    // validating the existing closed shape. Preserve both original forests
    // and the complete failed prefix; this is not a normalizing DATA parser.
    @execution.preparation_json_forest_units([(n, 1L)]) is Some(canonical) &&
    @execution.preparation_indexed_json_parse_units(
      identity_bytes, 64, 8, false,
    )
    is Some(target) &&
    @execution.preparation_json_writer_units(
      limits.max_bytes,
      nodes,
      limits.max_depth,
      copies=2,
      retained_outputs=1,
    )
    is Some(writer) &&
    @execution.preparation_hash_writer_units(64, 2) is Some(digest) &&
    @execution.preparation_layout_units(
      [
        // WriteSingleResponse, row/rejection/Some alternatives, returned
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
        ScalarArrays(limits.max_depth.to_int64(), arrays=0L, items=1L),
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
  @execution.preparation_workspace_capacity(output, [
    // The response and emitted outcome have separate decoders.
    response, response, canonical, target, writer, digest, controls,
  ])
}
