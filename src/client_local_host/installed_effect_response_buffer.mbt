///|
/// Physical backing retained across reads. Callback count does not determine
/// the number of live buffers when the receiver appends into a single body.
pub(all) enum InstalledEffectResponseBuffer {
  Chunked(Int32)
  Contiguous
}

///|
// Keep the B+1 refusal window and the full byte overlap for both layouts.
// A chunked reader waits for Q bytes except at EOF; unqualified readers
// can retain one chunk per byte. A growing contiguous body can overlap its
// replacement and final copy, but retains no list of callback fragments.
fn installed_effect_response_buffer_representation(
  max_response_bytes : Int32,
  response_buffer~ : InstalledEffectResponseBuffer = Chunked(1),
) -> @execution.PreparationRepresentationUnits? {
  if max_response_bytes < 1 {
    return None
  }
  let b = max_response_bytes.to_int64()
  let chunks = match response_buffer {
    Contiguous => 1L
    Chunked(quantum) => {
      guard quantum > 0 else { return None }
      let q = quantum.to_int64()
      (b + q - 1L) / q
    }
  }
  guard @shape.collection_construction_extent({
      records: chunks + 2L,
      // Original read method retained once before any external byte observer.
      record_references: 1L,
      record_words: 0L,
      reference_arrays: 1L,
      reference_items: chunks,
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 0L,
      map_entries: 0L,
    })
    is Some(buffers) else {
    return None
  }
  Some({
    record_headers: buffers.record_headers,
    reference_slots: buffers.reference_slots,
    scalar_words: buffers.scalar_words,
    owned_utf16_units: 0L,
    owned_wire_bytes: 3L * b + 1L,
  })
}

///|
/// Logical constructor/storage DATA for the same observed binary receiver.
/// Successful end severs copied chunks/listeners; the concat body remains.
/// The complete receive peak stays held on failed/pending paths until cleanup.
/// Not a transfer debit, permission, physical
/// cleanup observation or whole Host/secret/failed-child capacity. The caller
/// separately backs quotation and composes every other overlapping owner.
pub fn installed_effect_response_buffer_construction_capacity(
  max_response_bytes : Int32,
  response_buffer~ : InstalledEffectResponseBuffer = Chunked(1),
) -> @execution.ExecutionCapacity? {
  guard installed_effect_response_buffer_representation(
      max_response_bytes,
      response_buffer~,
    )
    is Some(peak) else {
    return None
  }
  // SAME successful original receiver returns one binary body and severs its
  // copied prefix/Array/read listener before exposing it. Complete peak is
  // unchanged, including failed receive and concatenation prefixes.
  let retained : @execution.PreparationRepresentationUnits = {
    record_headers: 1L,
    reference_slots: 0L,
    scalar_words: 0L,
    owned_utf16_units: 0L,
    owned_wire_bytes: max_response_bytes.to_int64(),
  }
  @execution.preparation_execution_capacity({
    retained,
    workspace: {
      record_headers: peak.record_headers - retained.record_headers,
      reference_slots: peak.reference_slots,
      scalar_words: peak.scalar_words,
      owned_utf16_units: peak.owned_utf16_units,
      owned_wire_bytes: peak.owned_wire_bytes - retained.owned_wire_bytes,
    },
    retained_nodes: 0L,
    workspace_nodes: 0L,
    retained_bytes: 0L,
    workspace_bytes: 0L,
  })
}

///|
// Node's header counter charges field names/values, NOT CRLF/colon bytes;
// a valid field's nonempty name therefore permits up to H pairs, not H/4.
// It resets after initial headers, so header and trailer inventories coexist.
// See pinned node v22.22.0 src/node_http_parser.cc TrackHeader and
// on_headers_complete. No wrapper/VM/TLS tariff is defined here.
fn installed_effect_response_headers_representation(
  max_header_bytes : Int32,
) -> @execution.PreparationRepresentationUnits? {
  if max_header_bytes < 1 {
    return None
  }
  let h = max_header_bytes.to_int64()
  // Two normalized dictionaries retain key/value references. Arrays include
  // raw headers/trailers, their cookie-value alternatives, selected pairs and
  // outer view, plus the two parser flush vectors. Co-count alternatives and
  // use the existing collection owner for growth, never another slot price.
  guard @shape.collection_construction_extent({
      records: 2L,
      record_references: 4L * h,
      record_words: 0L,
      reference_arrays: 7L + h,
      reference_items: 13L * h,
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 0L,
      map_entries: 0L,
    })
    is Some(headers) else {
    return None
  }
  // Both raw blocks <=2H units. Co-count lowercase/prefixed/sliced names for
  // both blocks (6H) and old/new joined values including duplicate separators
  // (12H). Selected values borrow those same strings. Parser span/concatenation
  // prefixes for both blocks add4H bytes. These are live constructor bounds,
  // not a per-wrapper quota or a claim about engine rope/GC storage.
  Some({
    record_headers: headers.record_headers,
    reference_slots: headers.reference_slots,
    scalar_words: headers.scalar_words,
    owned_utf16_units: (2L + 6L + 12L) * h,
    owned_wire_bytes: 4L * h,
  })
}

///|
// The successful Credential call returns only the selected [name, value]
// pairs and their outer Array. Its unique names select at most H actual
// fields: each received field has a nonempty name under the same H counter.
// Keep the old full String bound conservatively, including borrowed names.
// Raw/trailer dictionaries, parser flush vectors and byte prefixes belong to
// the complete constructor peak, not this returned immutable header DATA.
fn installed_effect_response_headers_retained_representation(
  max_header_bytes : Int32,
) -> @execution.PreparationRepresentationUnits? {
  if max_header_bytes < 1 {
    return None
  }
  let h = max_header_bytes.to_int64()
  guard @shape.collection_construction_extent({
      records: 0L,
      record_references: 0L,
      record_words: 0L,
      reference_arrays: 1L + h,
      reference_items: 3L * h,
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 0L,
      map_entries: 0L,
    })
    is Some(headers) else {
    return None
  }
  Some({
    record_headers: headers.record_headers,
    reference_slots: headers.reference_slots,
    scalar_words: headers.scalar_words,
    owned_utf16_units: 20L * h,
    owned_wire_bytes: 0L,
  })
}

///|
// Only an explicitly installed empty observation returns the outer Array with
// no pairs/text. Full receive/parser backing is unchanged until success.
fn installed_effect_empty_response_header_return(
  max_header_bytes : Int32,
) -> (Int64, Int64)? {
  guard installed_effect_response_headers_retained_representation(
      max_header_bytes,
    )
    is Some(full) &&
    @shape.collection_construction_extent({
      records: 0L,
      record_references: 0L,
      record_words: 0L,
      reference_arrays: 1L,
      reference_items: 0L,
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps: 0L,
      map_entries: 0L,
    })
    is Some(empty) &&
    @execution.preparation_representation_cost(full) is Some(full_bytes) &&
    @execution.preparation_representation_cost({
      record_headers: empty.record_headers,
      reference_slots: empty.reference_slots,
      scalar_words: empty.scalar_words,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(empty_bytes) else {
    return None
  }
  Some((full_bytes, full_bytes - empty_bytes))
}

///|
/// Body and both raw/normalized header blocks coexist until this SAME
/// response owner severs them. This remains only response construction DATA;
/// native/provider output, requests, secrets, saved/failed overlap and control
/// backing must still be composed by the selected original implementation.
pub fn installed_effect_http_response_construction_capacity(
  max_response_bytes : Int32,
  max_header_bytes : Int32,
  response_buffer~ : InstalledEffectResponseBuffer = Chunked(1),
) -> @execution.ExecutionCapacity? {
  guard installed_effect_response_buffer_construction_capacity(
      max_response_bytes,
      response_buffer~,
    )
    is Some(body) &&
    installed_effect_response_headers_representation(max_header_bytes)
    is Some(peak) &&
    installed_effect_response_headers_retained_representation(max_header_bytes)
    is Some(retained) else {
    return None
  }
  guard @execution.preparation_execution_capacity({
      retained,
      workspace: {
        record_headers: peak.record_headers - retained.record_headers,
        reference_slots: peak.reference_slots - retained.reference_slots,
        scalar_words: peak.scalar_words - retained.scalar_words,
        owned_utf16_units: peak.owned_utf16_units - retained.owned_utf16_units,
        owned_wire_bytes: peak.owned_wire_bytes - retained.owned_wire_bytes,
      },
      retained_nodes: 0L,
      workspace_nodes: 0L,
      retained_bytes: 0L,
      workspace_bytes: 0L,
    })
    is Some(headers) else {
    return None
  }
  // Existing retainRunResponseOriginal optionally owns one independent
  // byte snapshot AFTER the successful receiver has severed copied chunks.
  // Co-fund both bodies in retention even for implementations that omit it.
  // That later two-body view fits the unchanged full receive peak; it never
  // overlaps the retired chunks/concat constructor/current-read envelope.
  @execution.execution_capacity(
    2L * @execution.execution_capacity_retained_bytes(body) +
    @execution.execution_capacity_retained_bytes(headers),
    @execution.execution_capacity_execution_bytes(body) +
    @execution.execution_capacity_execution_bytes(headers),
  )
}

///|
/// A necessary same-extent check before its original occurrence is borrowed
/// or bound. Transfer/attempt declarations alone cannot fund these buffers.
/// True says nothing about the remaining physical/Host/provider inventory.
pub fn installed_effect_operation_response_backing_fits(
  original : ClientInstalledEffectOperationExtent,
  max_response_bytes : Int32,
  max_header_bytes : Int32,
  response_buffer~ : InstalledEffectResponseBuffer = Chunked(1),
) -> Bool {
  if !original.physical_attempt {
    return false
  }
  guard installed_effect_http_response_construction_capacity(
      max_response_bytes,
      max_header_bytes,
      response_buffer~,
    )
    is Some(required) else {
    return false
  }
  @execution.execution_capacity_retained_bytes(original.capacity) >=
  @execution.execution_capacity_retained_bytes(required) &&
  @execution.execution_capacity_execution_bytes(original.capacity) >=
  @execution.execution_capacity_execution_bytes(required)
}
