///|
// Actual Local JS JSON.parse/stringify clones over bounded DATA. The ordinary
// supported runtime owns its implementation scratch; this is not a Moon
// Source Parser/JsonDocument constructor. Retain the full returned tree/text
// plus wire/digest peak, including rejected request prefixes. The separate
// native proposal parser remains in installed_standard_host_capture_row_capacity.
fn local_file_store_json_capacity(
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> @execution.ExecutionCapacity? {
  guard bytes > 0 &&
    nodes > 0 &&
    depth > 0 &&
    @source.json_tree_retained_construction_extent(
      nodes,
      nodes - 1,
      nodes,
      0,
      bytes.to_int64(),
      keep_spans=false,
    )
    is Some(returned) &&
    @execution.preparation_representation_cost({
      record_headers: returned.record_headers,
      reference_slots: returned.reference_slots,
      scalar_words: returned.scalar_words,
      owned_utf16_units: returned.owned_utf16_units,
      owned_wire_bytes: 0L,
    })
    is Some(retained) &&
    @execution.execution_capacity(retained, retained) is Some(tree) &&
    @execution.execution_capacity_inventory(
      [{ unit: DecodedTextBytes, count: bytes.to_int64(), copies: 1, }],
      // Canonical text and its digest/encoding input coexist with the returned
      // immutable tree. Sequential calls reuse workspace, never returned DATA.
      [{ unit: CanonicalWireBytes, count: bytes.to_int64(), copies: 1, }],
      RetainedAlongsideExecution,
    )
    is Some(wire) else {
    return None
  }
  @execution.add_execution_capacity(tree, wire)
}

///|
// The Local footprint borrows each original request and owns one target CID.
// Keep the target Array's growing slots and the temporary duplicate Set on
// the SAME control token until retirement. The Map entry recipe bounds a Set
// entry's single borrowed key, links and growing buckets. Its fixed headers
// and one bounded basename/hash constructor use the declared .footprint
// member scratch; global boundary/scheme Strings remain borrowed constants.
fn local_file_store_footprint_target_capacity() -> @execution.ExecutionCapacity? {
  guard @shape.collection_construction_extent({
      // One returned CID String header/length word per original row.
      records: 1L,
      record_references: 0L,
      record_words: 1L,
      reference_arrays: 0L,
      reference_items: 1L,
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 0L,
      map_entries: 1L,
    })
    is Some(target) &&
    @execution.preparation_representation_cost({
      record_headers: target.record_headers,
      reference_slots: target.reference_slots,
      scalar_words: target.scalar_words,
      owned_utf16_units: 71L,
      owned_wire_bytes: 0L,
    })
    is Some(retained) else {
    return None
  }
  // This deliberately retains the growing Set/Array peak, including an
  // opaque fallback's prefix. A successful constructor returns only scratch;
  // it does not pretend to release this original control DATA early.
  @execution.execution_capacity(retained, retained)
}

///|
// The original issuer borrows the checked decision and three CID Strings.
// Its empty proof, WeakMap value and returned carrier survive construction.
// The same row later holds {proof,useId}; the closed common use-id template
// borrows two 71-unit CIDs, "-write-", a hyphen and ten Int-index digits.
// WeakMap entries are not a cleanup ACK: keep their full per-occurrence cost
// until the original row/control aliases have drained at Run retirement.
fn local_file_store_grant_capacity() -> @execution.ExecutionCapacity? {
  guard @shape.collection_construction_extent({
      records: 5L,
      record_references: 7L,
      record_words: 2L,
      reference_arrays: 0L,
      reference_items: 0L,
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 0L,
      map_entries: 1L,
    })
    is Some(held) else {
    return None
  }
  standard_create_representation_capacity(
    {
      record_headers: held.record_headers,
      reference_slots: held.reference_slots,
      scalar_words: held.scalar_words,
      owned_utf16_units: 2L * 71L + 8L + 10L,
      owned_wire_bytes: 0L,
    },
    {
      // Destructured issuer frame (seven borrowed refs), Map.set receiver
      // and two arguments, and the nonoverlapping Object.freeze argument.
      // Original Account/current frames remain in the common control floor.
      record_headers: 3L,
      reference_slots: 11L,
      scalar_words: 0L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    },
  )
}

///|
pub struct InstalledLocalFileStoreRecipeCapacity {
  capture_fixed : @execution.ExecutionCapacity
  capture_row : @execution.ExecutionCapacity
  request : @execution.ExecutionCapacity
  physical : @execution.ExecutionCapacity
  application_controls : @execution.ExecutionCapacity
  effect_id : @execution.ExecutionCapacity
  grant_workspace : @execution.ExecutionCapacity
  project_workspace : @execution.ExecutionCapacity
  review_row_controls : @execution.ExecutionCapacity
}

///|
// Local STORE's existing Content child, request/recovery JSON and descriptor
// writer, not the HTTP/Credential recipe. Every quantity is inert DATA for the
// SAME managed Effect Plan. No grant, physical attempt or cleanup ACK is made.
// The passed read window covers only the consuming streaming peak. The SAME
// Content/Store owner must still fund its metadata/read preparation; this quote
// neither replaces that owner nor claims its maxObjectBytes as file backing.
pub fn installed_local_file_store_recipe_capacities(
  body_bytes : Int32,
  body_nodes : Int32,
  body_depth : Int32,
  preview_bytes : Int32,
  preview_nodes : Int32,
  preview_depth : Int32,
  request_bytes : Int32,
  recovery_bytes : Int32,
  response_bytes : Int32,
  stored_bytes : Int32,
  stored_nodes : Int32,
  stored_depth : Int32,
  native_original_bytes : Int64,
  path_bytes : Int32,
  name_bytes : Int32,
  max_components : Int32,
  native_depth : Int32,
  content_read_window_bytes : Int32,
  control_wire_bytes~ : Int32? = None,
  control_response_bytes~ : Int32? = None,
) -> Result[
  InstalledLocalFileStoreRecipeCapacity,
  ClientInstalledManagedRunIssue,
] {
  let control_bytes = control_wire_bytes.unwrap_or(stored_bytes)
  let response_read_bytes = control_response_bytes.unwrap_or(stored_bytes)
  if control_bytes < 1 ||
    control_bytes > stored_bytes ||
    response_read_bytes < 1 ||
    response_read_bytes > stored_bytes ||
    native_original_bytes <= 0L ||
    path_bytes < 1 ||
    name_bytes < 1 ||
    name_bytes > path_bytes ||
    max_components < 1 ||
    max_components >= 2147483647 ||
    max_components > native_depth ||
    content_read_window_bytes < 1 ||
    request_bytes < 1 ||
    recovery_bytes < 1 ||
    response_bytes < 1 ||
    stored_bytes < response_bytes {
    return Err(Unsupported)
  }
  // The existing Common export/parser path owns proposal/selector DATA once
  // per checked row. Core applies the actual checked row multiplicity later.
  guard installed_standard_host_capture_row_capacity(
      body_bytes, body_nodes, body_depth,
    )
    is Some(capture_row) &&
    local_file_store_json_capacity(preview_bytes, preview_nodes, preview_depth)
    is Some(preview) &&
    local_file_store_json_capacity(recovery_bytes, preview_nodes, preview_depth)
    is Some(recovery) &&
    standard_create_sequence_pair_capacity(preview, recovery)
    is Some(capture_fixed) &&
    local_file_store_json_capacity(body_bytes, body_nodes, body_depth)
    is Some(input) &&
    local_file_store_json_capacity(request_bytes, body_nodes, body_depth)
    is Some(immutable_request) &&
    // requestFrom serializes BEFORE enforcing its accepted request ceiling.
    // Keep the original body and selector/Preview envelope on failure, not
    // only the smaller accepted immutable request. No caller bound is raised.
    standard_create_sum_capacities(
      [input, preview, immutable_request],
      sequential_workspace=true,
    )
    is Some(request) &&
    @execution.execution_capacity_inventory_add(
      0L,
      QuotedBytes,
      native_original_bytes,
      max_components + 1,
    )
    is Some(descriptors) &&
    @execution.execution_capacity_inventory(
      [
        // Root, at most components-1 ancestors, and writer each own a real
        // native descriptor allocation. Its sizeof already includes names.
        { unit: QuotedBytes, count: descriptors, copies: 1, },
        { unit: QuotedBytes, count: response_bytes.to_int64(), copies: 1, },
        { unit: DecodedTextBytes, count: path_bytes.to_int64(), copies: 1, },
      ],
      [
        {
          unit: QuotedBytes,
          count: content_read_window_bytes.to_int64(),
          copies: 1,
        },
        {
          unit: CanonicalWireBytes,
          count: response_bytes.to_int64(),
          copies: 1,
        },
      ],
      RetainedAlongsideExecution,
    )
    is Some(physical) &&
    standard_create_saved_control_capacity(
      control_bytes, stored_nodes, stored_depth,
    )
    is Some(saved) &&
    local_file_store_json_capacity(response_bytes, stored_nodes, stored_depth)
    is Some(projected) &&
    @execution.execution_capacity_inventory(
      // The receiver bounds the native SQLite BLOB BEFORE materialization.
      // Its Buffer.from copy overlaps that row; if both single/batch records
      // exist, the prior single Buffer survives the second copy until refusal.
      [{ unit: QuotedBytes, count: response_read_bytes.to_int64(), copies: 3, }],
      [],
      RetainedAlongsideExecution,
    )
    is Some(stored_buffers) &&
    standard_create_sum_capacities(
      [saved, stored_buffers, projected],
      sequential_workspace=true,
    )
    is Some(saved_response) &&
    local_file_store_footprint_target_capacity() is Some(footprint_target) &&
    local_file_store_grant_capacity() is Some(grant) &&
    @execution.execution_capacity(
      @execution.execution_capacity_retained_bytes(grant),
      @execution.execution_capacity_retained_bytes(grant),
    )
    is Some(grant_held) &&
    @execution.add_execution_capacity(footprint_target, grant_held)
    is Some(review_row_controls) &&
    @execution.add_execution_capacity(saved_response, review_row_controls)
    is Some(application_controls) &&
    @execution.execution_capacity(
      0L,
      @execution.execution_capacity_execution_bytes(grant) -
      @execution.execution_capacity_retained_bytes(grant),
    )
    is Some(grant_workspace) &&
    @execution.execution_capacity(
      0L,
      @execution.execution_capacity_execution_bytes(projected) -
      @execution.execution_capacity_retained_bytes(projected),
    )
    is Some(project_workspace) else {
    return Err(Unsupported)
  }
  // Local's saved request envelope has no separately copied effect-id field.
  // Common's existing proposal/Preview body already owns that text. This is
  // the absent additive term, not an unfunded construction/physical extent.
  let no_additional_effect_id = @execution.execution_capacity(0L, 0L).unwrap()
  Ok({
    capture_fixed,
    capture_row,
    request,
    physical,
    application_controls,
    effect_id: no_additional_effect_id,
    grant_workspace,
    project_workspace,
    // Signed Review holds the footprint and grant controls for each checked
    // row. Its original application lends the saved-response quote once per
    // member for serial Receipt construction, SQLite copies and projection.
    review_row_controls,
  })
}

///|
/// Closed existing Ledger fields and the Local driver's applied-empty-result
/// receipt. All strings here are ASCII keys/enums or validated SHA256 CIDs.
/// The same installed codec limit must reject larger saved prefixes before
/// parsing. This is not a bound on arbitrary provider outcomes.
pub fn installed_local_file_store_control_wire_bound() -> Int32 {
  installed_effect_control_wire_bound(
    "{\"result\":{},\"state\":\"applied\"}".length(),
    1000000,
  ).unwrap()
}
