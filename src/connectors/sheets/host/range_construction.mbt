///|
// The Source keeps this original binding beyond every individual Run. Back
// the reference, configuration String/bytes, native parse/canonical copies,
// checked Column vector and the actual retained binding before construction.
pub fn sheets_range_installation_construction_capacity(
  configuration_bytes : Int32,
  columns : Int32,
  origin_bytes : Int32,
  spreadsheet_bytes : Int32,
) -> @installed_effect.ExecutionCapacity? {
  if configuration_bytes < 1 || columns < 1 || columns > 64 {
    return None
  }
  guard sheets_range_reference_construction_capacity(
      origin_bytes, spreadsheet_bytes,
    )
    is Some(reference) &&
    @catalog.range_reference_construction_bounds(
      origin_bytes, spreadsheet_bytes,
    )
    is Some(target) &&
    @installed_effect.preparation_json_input_units(
      configuration_bytes,
      10 + 4 * columns,
      32,
      SourceLiteral,
    )
    is Some(configuration) &&
    @installed_effect.preparation_json_input_units(
      target.reference_bytes,
      target.reference_nodes,
      32,
      SourceLiteral,
    )
    is Some(target_input) &&
    @installed_effect.preparation_native_json_units(
      configuration_bytes,
      10 + 4 * columns,
      GrowingJson,
    )
    is Some(configuration_json) &&
    @installed_effect.preparation_native_json_units(
      target.reference_bytes,
      target.reference_nodes,
      GrowingJson,
    )
    is Some(target_json) &&
    @installed_effect.preparation_json_writer_units(
      target.reference_bytes,
      target.reference_nodes,
      32,
    )
    is Some(writer) &&
    @installed_effect.preparation_layout_units(
      [
        // The admitted binding retains its original native target.
        Records(1L, headers=4L, references=6L, words=0L),
        Records(1L, headers=2L, references=11L, words=4L),
        Records(columns.to_int64(), headers=1L, references=1L, words=2L),
        ReferenceArrays(1L, arrays=1L, items=0L),
        ReferenceArrays(columns.to_int64(), arrays=0L, items=1L),
      ],
      [
        OwnedText(configuration_bytes.to_int64(), copies=1L),
        OwnedText(target.reference_bytes.to_int64(), copies=2L),
        OwnedWire(configuration_bytes.to_int64(), copies=1L),
        OwnedWire(target.reference_bytes.to_int64(), copies=1L),
      ],
    )
    is Some(binding) &&
    @installed_effect.preparation_retained_capacity([
      configuration, configuration_json, target_input, target_json, target_json,
      writer, binding,
    ])
    is Some(bound) else {
    return None
  }
  @installed_effect.add_execution_capacity(reference, bound)
}

///|
fn sheets_range_request_profile(
  metadata : @catalog.RangeConstructionMetadata,
  input_bytes : Int32,
  input_nodes : Int32,
  input_depth : Int32,
  clear : Bool,
) -> (@installed_effect.ExecutionCapacity, @installed_effect.ParseLimits)? {
  if input_bytes < 1 ||
    input_nodes < 1 ||
    input_depth < 1 ||
    metadata.columns < 1 ||
    metadata.columns > 64 ||
    metadata.rows < 0 {
    return None
  }
  let b = Int32::min(input_bytes, metadata.limits.max_bytes)
  let n = Int32::min(input_nodes, metadata.limits.max_nodes)
  let d = Int32::min(input_depth, metadata.limits.max_depth)
  guard @catalog.range_write_construction_bounds(metadata, b, clear)
    is Some(output) else {
    return None
  }
  let target_bytes = Int64::max(
    3L * metadata.target_units.to_int64(),
    input_bytes.to_int64(),
  )
  // Fixed request/failure envelope syntax, two decimal coordinates and the
  // request CID fit within1024 ASCII units; original variable text remains
  // separate below. This is a constructor bound, not a new input limit.
  guard sheets_range_facts_bytes(metadata, b) is Some(facts_bytes) &&
    @installed_effect.preparation_count([
      (n.to_int64(), 1L),
      (metadata.target_units.to_int64(), 1L),
      (16L, 1L),
    ])
    is Some(facts_nodes) &&
    target_bytes <= 2147483647L &&
    facts_bytes <= 2147483647L &&
    facts_nodes <= 2147483647L else {
    return None
  }
  // A successful update has exactly the declared rectangle and scalar cells.
  // Its write document has at least as many value nodes as the returned input
  // rows. Clear returns an empty value. The original target is immutable JSON;
  // its node/text population is bounded by its original UTF16 spelling.
  let returned_nodes = Int64::min(n.to_int64(), output.body_nodes.to_int64()) +
    metadata.target_units.to_int64() +
    16L
  guard @installed_effect.preparation_json_input_units(b, n, d, SourceLiteral)
    is Some(input) &&
    @installed_effect.preparation_json_input_units(
      Int32::min(target_bytes.to_int(), metadata.limits.max_bytes),
      Int32::min(n, metadata.limits.max_nodes),
      metadata.limits.max_depth,
      SourceLiteral,
    )
    is Some(target) &&
    @installed_effect.preparation_json_input_units(
      Int32::min(output.body_bytes, metadata.limits.max_bytes),
      Int32::min(output.body_nodes, metadata.limits.max_nodes),
      output.body_depth,
      PreservingAdmission,
    )
    is Some(validation) &&
    @installed_effect.preparation_native_json_units(b, n, GrowingJson)
    is Some(native_input) &&
    @installed_effect.preparation_native_json_units(
      facts_bytes.to_int(),
      returned_nodes.to_int(),
      GrowingJson,
    )
    is Some(native_output) &&
    @installed_effect.preparation_native_json_units(
      target_bytes.to_int(),
      n,
      GrowingJson,
    )
    is Some(native_target) &&
    @installed_effect.preparation_canonical_json_units(
      n,
      metadata.limits.max_depth,
    )
    is Some(target_canonical) &&
    @installed_effect.preparation_json_writer_units(
      target_bytes.to_int(),
      n,
      metadata.limits.max_depth,
    )
    is Some(target_writer) &&
    @installed_effect.preparation_canonical_json_units(n, d)
    is Some(value_canonical) &&
    @installed_effect.preparation_json_writer_units(
      output.body_bytes,
      output.body_nodes,
      output.body_depth,
    )
    is Some(body_writer) &&
    @installed_effect.preparation_json_writer_units(
      facts_bytes.to_int(),
      facts_nodes.to_int(),
      metadata.limits.max_depth,
    )
    is Some(facts_writer) else {
    return None
  }
  // Clear's successful input is exactly {}; its returned fields contain only
  // the original binding and one validated UUID. The full arbitrary input
  // bound above still backs every pre-refusal parser and failed constructor.
  let output_bytes = if clear {
    guard sheets_range_facts_bytes(metadata, @catalog.clear_marker_text_units())
      is Some(bytes) else {
      return None
    }
    bytes
  } else {
    facts_bytes
  }
  let output_limits : @installed_effect.ParseLimits = {
    max_input_bytes: Int64::min(
      output_bytes,
      metadata.limits.max_bytes.to_int64(),
    ).to_int(),
    max_nodes: Int64::min(returned_nodes, metadata.limits.max_nodes.to_int64()).to_int(),
    max_depth: metadata.limits.max_depth,
  }
  let zero : @installed_effect.PreparationRepresentationUnits = @installed_effect.empty_preparation_units()
  guard (if clear {
      Some(zero)
    } else {
      // Only a successful rectangle escapes into the original request. The
      // original outgoing body contains at least all those scalar value nodes.
      // Invalid wider/deeper input still uses the full parser phases below.
      @installed_effect.preparation_native_json_units(
        b,
        Int32::min(n, output.body_nodes),
        GrowingJson,
      )
    })
    is Some(retained_value) &&
    @installed_effect.preparation_layout_units(
      [
        Records(
          1L,
          headers=3L,
          references=if clear { 14L } else { 15L },
          words=4L,
        ),
      ],
      [
        OwnedText(
          Int32::min(output.body_bytes, metadata.limits.max_bytes).to_int64(),
          copies=1L,
        ),
        OwnedText(
          if clear {
            @catalog.clear_marker_text_units().to_int64()
          } else {
            Int64::min(facts_bytes, metadata.limits.max_bytes.to_int64())
          },
          copies=1L,
        ),
        OwnedText(metadata.spreadsheet_units.to_int64(), copies=1L),
        OwnedText(128L, copies=1L),
        OwnedText(output_limits.max_input_bytes.to_int64(), copies=1L),
      ],
      base=retained_value,
    )
    is Some(returned) &&
    @installed_effect.preparation_layout_units([], [
      OwnedText(input_bytes.to_int64(), copies=2L),
      OwnedText(target_bytes, copies=1L),
      OwnedText(facts_bytes, copies=1L),
      OwnedText(output.body_bytes.to_int64(), copies=1L),
      OwnedWire(input_bytes.to_int64(), copies=2L),
      OwnedWire(target_bytes, copies=1L),
      OwnedWire(output.body_bytes.to_int64(), copies=3L),
      OwnedWire(metadata.origin_units.to_int64(), copies=3L),
      OwnedWire(128L, copies=1L),
    ])
    is Some(original_text) else {
    return None
  }
  guard @installed_effect.preparation_phase_capacity(
      returned,
      [
        [target],
        [native_target, target_canonical, target_writer],
        [input],
        [
          native_input, native_input, validation, value_canonical, body_writer, facts_writer,
        ],
        // Facts reuse the original value and target. The binding or retained
        // output already owns their trees.
        [native_output, facts_writer],
      ],
      shared=original_text,
    )
    is Some(native) else {
    return None
  }
  Some((native, output_limits))
}

///|
/// The metadata fields have the same quoting in both documents. The
/// current value or clear marker supplies the remaining text.
fn sheets_range_facts_bytes(
  metadata : @catalog.RangeConstructionMetadata,
  text : Int32,
) -> Int64? {
  @installed_effect.preparation_count([(1024L, 1L)], escaped_utf16=[
    (text.to_int64(), 1L),
    (metadata.target_units.to_int64(), 1L),
    (metadata.origin_units.to_int64(), 1L),
    (metadata.spreadsheet_units.to_int64(), 1L),
  ])
}

///|
pub fn sheets_range_request_capacity(
  metadata : @catalog.RangeConstructionMetadata,
  input_bytes : Int32,
  input_nodes : Int32,
  input_depth : Int32,
  clear : Bool,
) -> @installed_effect.ExecutionCapacity? {
  guard sheets_range_request_profile(
      metadata, input_bytes, input_nodes, input_depth, clear,
    )
    is Some((native, output)) &&
    @installed_effect.preparation_json_input_units(
      output.max_input_bytes,
      output.max_nodes,
      output.max_depth,
      SourceLiteral,
    )
    is Some(literal) &&
    @installed_effect.preparation_retained_capacity([literal]) is Some(host) else {
    return None
  }
  // Fresh rows get this Host constructor from the existing Core composer.
  // Direct recovery instead needs the complete native+Host quantity here.
  // Neither route constructs or prices the Host projection twice.
  @installed_effect.add_execution_capacity(native, host)
}

///|
// Both classifiers borrow the private fresh Source tree. Clear opens at most
// five maps whose fields belong to that one parsed tree; all entries together
// are bounded by its original nodes. Replies borrow the original Source Array,
// without a second Array of Cursors or a full decoded/indexed tree.
fn sheets_range_ack_projection_construction(
  nodes : Int32,
) -> @installed_effect.PreparationRepresentationUnits? {
  guard @shape.collection_layout_extent([
      // Original map/field/Node/scalar lookup argument and Option carriers.
      // Include both finite-number/Int32 reader calls and all clear branches.
      Records(1L, headers=32L, references=64L, words=24L),
      ReferenceArrays(1L, arrays=5L, items=0L),
      Maps(1L, maps=5L, entries=0L),
      Maps(nodes.to_int64(), maps=0L, entries=1L),
    ])
    is Some(collections) else {
    return None
  }
  Some(@installed_effect.preparation_collection_units(collections))
}

///|
// clear_marker_value has exactly eight Json nodes, seven fields and two
// objects. Its canonical projection borrows all original text (data_keys),
// retains seventeen value/FrozenArray/pair records and the two field vectors.
// Back its live depth-two BuildFrames, seen-key Maps and current sort scratch
// through the SAME collection/iterator owners, not another parser/index.
fn sheets_clear_ack_marker_construction() -> @installed_effect.PreparationRepresentationUnits? {
  guard @shape.collection_layout_extent([
      // Two output field arrays, one pending-frame array, one sort scratch.
      Records(
        1L,
        headers=17L + 5L + 1L + 6L,
        references=24L + 15L + 8L,
        words=16L + 10L + 3L + 6L,
      ),
      ReferenceArrays(1L, arrays=4L, items=7L + 5L + 7L),
      Maps(1L, maps=2L, entries=7L),
    ])
    is Some(body) else {
    return None
  }
  @installed_effect.preparation_json_traversal_units(body, 2L)
}

///|
pub fn sheets_range_response_capacity(
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> @installed_effect.ExecutionCapacity? {
  if bytes < 1 || nodes < 1 || depth < 1 || depth == 2147483647 {
    return None
  }
  guard @installed_effect.preparation_json_input_units(
      bytes,
      nodes,
      depth,
      SourceLiteral,
    )
    is Some(input) &&
    sheets_range_ack_projection_construction(nodes) is Some(projection) &&
    @installed_effect.preparation_json_writer_units(64, 3, 1) is Some(writer) &&
    // Clear additionally canonicalizes the fixed marker+five-coordinate
    // object. A36-ASCII marker, Int coordinates and original field syntax
    // fit256 bytes/eight nodes/depth2. Range safely shares this closed bound.
    @installed_effect.preparation_native_json_units(256, 8, GrowingJson)
    is Some(marker) &&
    sheets_clear_ack_marker_construction() is Some(marker_projection) &&
    @installed_effect.preparation_json_writer_units(256, 8, 2)
    is Some(marker_writer) &&
    @installed_effect.compose_preparation_representation([
      input, projection, marker, marker_projection, marker_writer, writer,
    ])
    is Some(workspace) else {
    return None
  }
  // Only the Native outcome String escapes this synchronous projection.
  // The original Source/maps and failure path do not escape. No second full
  // index or reply-Cursor forest is constructed by either classifier.
  // Common separately backs its declared64-byte Host output JSON projection.
  @installed_effect.preparation_storage_capacity({
    retained: @installed_effect.preparation_string_units(64L),
    workspace,
  })
}

///|
// The actual pre-NFC guards for fresh and saved metadata, respectively.
// Clear canonicalizes its reconstructed expected metadata before NFC; range
// additionally has its earlier independent saved-wire byte guard.
pub fn sheets_range_capture_normalization_inputs(
  binding_bytes : Int32,
  recovery_bytes : Int32,
  clear : Bool,
) -> (Int32, Int32) {
  (
    binding_bytes,
    if clear {
      recovery_bytes
    } else {
      Int32::min(
        recovery_bytes,
        @catalog.range_saved_recovery_wire_byte_limit(),
      )
    },
  )
}

///|
// Fixed metadata text already admitted by this SAME binding. Clear validates
// its row markers and canonical(expected)==wire BEFORE normalizing expected;
// unrelated fields in a supplied recovery tree never reach that NFC call.
// Marker text and metadata-node growth are charged per checked request row.
// effect_id alone is supplied later by the SAME checked member template.
pub fn sheets_range_recovery_metadata_text_units(
  metadata : @catalog.RangeConstructionMetadata,
) -> Int64? {
  @installed_effect.preparation_count([
    (1024L, 1L),
    (metadata.schema_bytes, 1L),
    (metadata.identity_units, 1L),
    (metadata.target_units.to_int64(), 3L),
    (metadata.origin_units.to_int64(), 1L),
    (metadata.spreadsheet_units.to_int64(), 1L),
  ])
}

///|
// One original validated UUID marker belongs to one checked request row.
// Compose its additive metadata families through their existing Owners. The
// enclosing member retains its full wire/forest bounds; this is only the
// proportional fresh/saved metadata workspace, with no new policy or grant.
pub fn sheets_clear_recovery_marker_capacity(
  depth : Int32,
) -> @installed_effect.ExecutionCapacity? {
  let units = @catalog.clear_marker_text_units()
  // The marker is ASCII, but preserve the general JSON escaping envelope.
  guard @installed_effect.preparation_count([(3L, 1L)], escaped_utf16=[
      (units.to_int64(), 1L),
    ])
    is Some(marker) &&
    marker <= 2147483647L else {
    return None
  }
  let bytes = marker.to_int()
  guard @installed_effect.preparation_json_input_units(
      bytes,
      1,
      depth,
      SourceLiteral,
    )
    is Some(parsed) &&
    @installed_effect.preparation_native_json_units(bytes, 1, GrowingJson)
    is Some(native) &&
    @installed_effect.preparation_canonical_json_units(1, depth)
    is Some(canonical) &&
    @installed_effect.preparation_json_writer_units(bytes, 1, depth)
    is Some(writer) &&
    @installed_effect.preparation_normalization_units(units)
    is Some((normalization, text_units)) &&
    @shape.collection_layout_extent([
      // Marker selection, seen-map admission and original ordered vectors.
      Records(1L, headers=2L, references=4L, words=2L),
      ReferenceArrays(1L, arrays=3L, items=3L),
      Maps(1L, maps=1L, entries=1L),
    ])
    is Some(slots) else {
    return None
  }
  @installed_effect.preparation_workspace_capacity(
    @installed_effect.empty_preparation_units(),
    [
      parsed,
      native,
      native,
      canonical,
      writer,
      writer,
      normalization,
      @installed_effect.preparation_collection_units(slots),
      @installed_effect.preparation_string_units(text_units),
    ],
  )
}

///|
pub fn sheets_range_capture_profile(
  metadata : @catalog.RangeConstructionMetadata,
  capture_bytes : Int32,
  capture_nodes : Int32,
  capture_depth : Int32,
  input_bytes : Int32,
  input_nodes : Int32,
  input_depth : Int32,
  recovery_bytes : Int32,
  recovery_nodes : Int32,
  recovery_depth : Int32,
  clear : Bool,
) -> Array[@installed_effect.ExecutionCapacity]? {
  if capture_bytes < 1 ||
    capture_nodes < 1 ||
    capture_depth < 1 ||
    recovery_bytes < 1 ||
    recovery_nodes < 1 ||
    recovery_depth < 1 {
    return None
  }
  // Saved recovery serializes complete original Preview/description input,
  // with an additional JSON String layer around native recovery wires. It
  // remains constructor material, separate from C's plaintext/Store custody.
  guard @installed_effect.preparation_count(
      [(capture_bytes.to_int64(), 1L), (metadata.schema_bytes, 1L), (1024L, 1L)],
      escaped_utf16=[
        (capture_bytes.to_int64(), 1L),
        (metadata.target_units.to_int64(), 1L),
      ],
    )
    is Some(wire) &&
    @installed_effect.preparation_count([
      (capture_nodes.to_int64(), 1L),
      (metadata.columns.to_int64(), 4L),
      (32L, 1L),
    ])
    is Some(nodes) &&
    wire <= 2147483647L &&
    nodes <= 2147483647L else {
    return None
  }
  // These are the SAME explicit limits supplied to recover_*_range_requests.
  // The binding's byte limit belongs to outgoing request construction; it
  // does not cap the independent incoming effects/recovery forests.
  let b = Int32::min(wire.to_int(), recovery_bytes)
  let n = Int32::min(nodes.to_int(), recovery_nodes)
  let binding_bytes = Int32::min(wire.to_int(), metadata.limits.max_bytes)
  let (_, entry_bytes) = sheets_range_capture_normalization_inputs(
    binding_bytes, b, clear,
  )
  guard sheets_range_recovery_metadata_text_units(metadata)
    is Some(metadata_text_units) else {
    return None
  }
  let fresh_normalization_bytes = Int64::min(
    binding_bytes.to_int64(),
    metadata_text_units,
  ).to_int()
  let cold_normalization_bytes = Int64::min(
    entry_bytes.to_int64(),
    metadata_text_units,
  ).to_int()
  let entry_nodes = Int32::min(n, entry_bytes)
  // Fresh metadata has no Preview values: columns, fixed coordinates, the
  // immutable target and (clear only) the already bounded marker vector.
  // A target JSON node consumes at least one original encoded byte. Its
  // UTF8 input is <=3*the retained original UTF16 units. No new input cap.
  guard @installed_effect.preparation_count([
      (metadata.columns.to_int64(), 4L),
      (metadata.target_units.to_int64(), 3L),
      (64L, 1L),
    ])
    is Some(metadata_nodes) &&
    metadata_nodes <= 2147483643L else {
    return None
  }
  let metadata_nodes = metadata_nodes.to_int()
  let zero : @installed_effect.PreparationRepresentationUnits = @installed_effect.empty_preparation_units()
  guard @installed_effect.preparation_json_input_units(
      b,
      n,
      recovery_depth,
      SourceLiteral,
    )
    is Some(input) &&
    @installed_effect.preparation_native_json_units(b, n, GrowingJson)
    is Some(native_build) &&
    @installed_effect.preparation_native_json_units(b, n, RetainedJson)
    is Some(native) &&
    @installed_effect.preparation_json_input_units(
      b,
      n,
      recovery_depth,
      NativeParseText,
    )
    is Some(native_text) &&
    (if clear {
      @installed_effect.preparation_json_input_units(
        entry_bytes,
        entry_nodes,
        recovery_depth,
        SourceLiteral,
      )
    } else {
      Some(zero)
    })
    is Some(entry_input) &&
    (if clear {
      @installed_effect.preparation_native_json_units(
        entry_bytes,
        entry_nodes,
        GrowingJson,
      )
    } else {
      Some(zero)
    })
    is Some(entry_build) &&
    (if clear {
      @installed_effect.preparation_native_json_units(
        entry_bytes,
        entry_nodes,
        RetainedJson,
      )
    } else {
      Some(zero)
    })
    is Some(entry) &&
    (if clear {
      @installed_effect.preparation_json_input_units(
        entry_bytes,
        entry_nodes,
        recovery_depth,
        NativeParseText,
      )
    } else {
      Some(zero)
    })
    is Some(entry_text) &&
    @installed_effect.preparation_json_writer_units(
      recovery_bytes,
      metadata_nodes + 4,
      recovery_depth,
    )
    is Some(writer) &&
    @installed_effect.preparation_normalization_units(cold_normalization_bytes)
    is Some((normalization, normalized_text_units)) &&
    @installed_effect.preparation_json_input_units(
      binding_bytes,
      metadata_nodes,
      metadata.limits.max_depth,
      SourceLiteral,
    )
    is Some(metadata_input) &&
    @installed_effect.preparation_native_json_units(
      binding_bytes,
      metadata_nodes,
      GrowingJson,
    )
    is Some(metadata_native) &&
    @installed_effect.preparation_canonical_json_units(
      metadata_nodes,
      metadata.limits.max_depth,
    )
    is Some(metadata_canonical) &&
    @installed_effect.preparation_json_writer_units(
      binding_bytes,
      metadata_nodes + 4,
      metadata.limits.max_depth,
    )
    is Some(metadata_writer) &&
    @installed_effect.preparation_normalization_units(fresh_normalization_bytes)
    is Some((metadata_normalization, metadata_text_units)) &&
    @installed_effect.preparation_layout_units(
      [
        // Entry text and return holder. Outer and inner request arrays and
        // current values survive until retirement.
        Records(1L, headers=5L, references=5L, words=0L),
        ReferenceArrays(1L, arrays=5L, items=5L),
      ],
      [
        OwnedText(binding_bytes.to_int64(), copies=1L),
        OwnedText(128L, copies=1L),
      ],
    )
    is Some(retained) &&
    // Both original serialized inputs and encodings coexist before the
    // byte-limit check. They do not escape with the native result.
    @installed_effect.preparation_layout_units(
      [Records(1L, headers=6L, references=0L, words=0L)],
      [OwnedText(wire, copies=2L), OwnedWire(wire, copies=2L)],
    )
    is Some(inputs) else {
    return None
  }
  // Both paths normalize only reconstructed original-binding metadata after
  // canonical equality. Clear alone parses the supplied marker document first;
  // range compares its entire wire directly without another supplied tree.
  let normalized = { ..metadata_native, owned_utf16_units: 0L, }
  // The first range_parse has returned before the second starts. The
  // completed first native tree survives; the second Source check and native
  // constructor are sequential. Both input Strings/encodings and every
  // complete failed-prefix constructor keep their original bounds.
  guard @installed_effect.compose_preparation_representation([
      native,
      native,
      entry,
      metadata_native,
      normalized,
      metadata_canonical,
      writer,
      { ..zero, owned_utf16_units: normalized_text_units, },
    ])
    is Some(canonical) &&
    @installed_effect.compose_preparation_representation([inputs, canonical])
    is Some(canonical_peak) &&
    @installed_effect.preparation_phase_capacity(
      retained,
      [
        [input, native],
        [native, native_build, native_text],
        [native, native, entry_input],
        [native, native, entry_build, entry_text],
        [native, native, entry, metadata_native, normalized, normalization],
        [canonical],
        [native, native, entry, metadata_input, metadata_native],
        [metadata_input, metadata_native],
        [metadata_native, normalized, metadata_normalization],
        [
          metadata_native,
          normalized,
          metadata_canonical,
          metadata_writer,
          { ..zero, owned_utf16_units: metadata_text_units, },
        ],
      ],
      shared=inputs,
    )
    is Some(fixed) &&
    sheets_range_request_capacity(
      metadata, input_bytes, input_nodes, input_depth, clear,
    )
    is Some(row) &&
    @shape.collection_layout_extent([ReferenceArrays(1L, arrays=0L, items=4L)])
    is Some(row_slots) &&
    @installed_effect.preparation_retained_capacity([
      @installed_effect.preparation_collection_units(row_slots),
    ])
    is Some(row_slots) &&
    @installed_effect.add_execution_capacity(row, row_slots) is Some(row) else {
    return None
  }
  let row = if clear {
    guard sheets_clear_recovery_marker_capacity(metadata.limits.max_depth)
      is Some(marker) &&
      // recover_clear_range_requests keeps its marker vectors, seen-map and
      // expected recovery material while constructing every row. Keep the
      // entire old per-marker envelope as retained, including conservative
      // parser/writer scratch; no part of that history is reused or retired.
      @installed_effect.add_execution_capacity(
        row,
        @installed_effect.project_preparation_capacity(marker, PeakAsRetained),
      )
      is Some(combined) else {
      return None
    }
    combined
  } else {
    row
  }
  // recover_range_requests finishes its input parses and metadata checks
  // before its synchronous per-change prepare_range_request calls. The two
  // complete native input forests and even the full metadata canonical/writer
  // envelope remain co-counted by canonical_peak here. Every returned row
  // stays charged by row.R; only the current request's private constructor
  // scratch is additional to that fixed prefix.
  //
  // Reuse is selected ONLY when this explicit same-owner phase (including
  // the fixed returned holders) fits the already selected complete fixed
  // peak. Otherwise keep the original row quotation unchanged. Clear's
  // complete marker history is now separately retained above for every row;
  // it cannot disappear into this synchronous constructor-workspace fold.
  let row = @installed_effect.preparation_cofunded_capacity(
    fixed, canonical_peak, row,
  )
  guard @installed_effect.preparation_normalization_growth_capacity()
    is Some(effect_id) else {
    return None
  }
  Some([fixed, row, effect_id])
}

///|
pub fn sheets_range_construction_profile(
  binding : @catalog.RangeBinding,
  input_bytes : Int32,
  input_nodes : Int32,
  input_depth : Int32,
  response_bytes : Int32,
  response_nodes : Int32,
  response_depth : Int32,
) -> Array[
  (
    @installed_effect.ExecutionCapacity,
    @installed_effect.ParseLimits?,
    @installed_effect.ParseLimits?,
  ),
]? {
  let metadata = @catalog.range_construction_metadata(binding)
  guard sheets_range_request_profile(
      metadata, input_bytes, input_nodes, input_depth, false,
    )
    is Some((request, output)) &&
    sheets_range_response_capacity(
      response_bytes, response_nodes, response_depth,
    )
    is Some(response) else {
    return None
  }
  Some([
    (request, None, Some(output)),
    (response, None, Some({ max_input_bytes: 64, max_nodes: 3, max_depth: 1, })),
  ])
}

///|
pub fn sheets_clear_construction_profile(
  binding : @catalog.ClearRangeBinding,
  input_bytes : Int32,
  input_nodes : Int32,
  input_depth : Int32,
  response_bytes : Int32,
  response_nodes : Int32,
  response_depth : Int32,
) -> Array[
  (
    @installed_effect.ExecutionCapacity,
    @installed_effect.ParseLimits?,
    @installed_effect.ParseLimits?,
  ),
]? {
  let metadata = @catalog.clear_range_construction_metadata(binding)
  guard sheets_range_request_profile(
      metadata, input_bytes, input_nodes, input_depth, true,
    )
    is Some((request, output)) &&
    sheets_range_response_capacity(
      response_bytes, response_nodes, response_depth,
    )
    is Some(response) else {
    return None
  }
  Some([
    (request, None, Some(output)),
    (response, None, Some({ max_input_bytes: 64, max_nodes: 3, max_depth: 1, })),
  ])
}

///|
pub fn sheets_range_capture_construction_profile(
  binding : @catalog.RangeBinding,
  capture_bytes : Int32,
  capture_nodes : Int32,
  capture_depth : Int32,
  input_bytes : Int32,
  input_nodes : Int32,
  input_depth : Int32,
  recovery_bytes : Int32,
  recovery_nodes : Int32,
  recovery_depth : Int32,
) -> Array[@installed_effect.ExecutionCapacity]? {
  sheets_range_capture_profile(
    @catalog.range_construction_metadata(binding),
    capture_bytes,
    capture_nodes,
    capture_depth,
    input_bytes,
    input_nodes,
    input_depth,
    recovery_bytes,
    recovery_nodes,
    recovery_depth,
    false,
  )
}

///|
pub fn sheets_clear_capture_construction_profile(
  binding : @catalog.ClearRangeBinding,
  capture_bytes : Int32,
  capture_nodes : Int32,
  capture_depth : Int32,
  input_bytes : Int32,
  input_nodes : Int32,
  input_depth : Int32,
  recovery_bytes : Int32,
  recovery_nodes : Int32,
  recovery_depth : Int32,
) -> Array[@installed_effect.ExecutionCapacity]? {
  sheets_range_capture_profile(
    @catalog.clear_range_construction_metadata(binding),
    capture_bytes,
    capture_nodes,
    capture_depth,
    input_bytes,
    input_nodes,
    input_depth,
    recovery_bytes,
    recovery_nodes,
    recovery_depth,
    true,
  )
}
