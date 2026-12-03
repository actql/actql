///|
fn github_read_collection_units(
  value : @shape.CollectionConstructionExtent,
) -> @execution.PreparationRepresentationUnits {
  {
    record_headers: value.record_headers,
    reference_slots: value.reference_slots,
    scalar_words: value.scalar_words,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
}

///|
// Both original native stringify calls precede the HTTP byte check. The
// installed Source always uses all states, no labels and no since; its only
// variable Text inputs are the admitted node ID (256) and cursor (1024).
// The fixed forest below co-counts every original request alternative's keys,
// first/number spellings, nulls and empty labels. Query quantities come from
// the SAME Catalog literals/fragments, never a second GraphQL document table.
fn github_read_request_inventory() -> @execution.PreparationRepresentationUnits? {
  let fixed = "{\"query\":\"\",\"variables\":{\"id\":\"\",\"first\":100,\"after\":\"\",\"number\":2147483647,\"states\":null,\"labels\":[],\"since\":null}}"
  let inner = fixed.length() +
    @catalog.source_read_query_units() +
    6 * (256 + 1024)
  let outer = "{\"body\":\"\"}".length() + 6 * inner
  // Each forest has <=32 nodes/depth4, including the exported body wrapper.
  // UTF8 at most triples a UTF16 bound; the writer owns old/new builders too.
  guard @encode.text_writer_construction_inventory(3 * inner, 32, 4)
    is Some(request) &&
    @encode.text_writer_construction_inventory(3 * outer, 32, 4)
    is Some(exported) else {
    return None
  }
  Some({
    record_headers: request.record_headers + exported.record_headers,
    reference_slots: request.reference_slots + exported.reference_slots,
    scalar_words: request.scalar_words + exported.scalar_words,
    owned_utf16_units: request.owned_utf16_units +
    exported.owned_utf16_units +
    inner.to_int64() +
    outer.to_int64(),
    owned_wire_bytes: 0L,
  })
}

///|
// These are the existing installed limits in their original units, followed
// by the largest ACTUAL owned body extent. This quantity does not parse,
// construct a request, change any rejection bound or issue capacity. The
// SAME RowRun must grow to the returned quantity before every projection.
#export_name("githubSourceReadConstructionCapacity")
pub fn github_source_read_construction_capacity(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_rows : Int32,
  pages : Int32,
  max_subjects : Int32,
  response_bytes : Int32,
  header_bytes : Int32,
) -> @execution.ExecutionCapacity? {
  github_read_prefix_construction_capacity(
    max_bytes, max_nodes, max_depth, max_rows, pages, max_subjects, response_bytes,
    header_bytes, pages,
  )
}

///|
/// Quote the actual retained response prefix before its next decoder. The
/// original page/row/parser limits are unchanged; future responses do not yet
/// own native rows. Keep the next request's original construction as well.
#export_name("githubSourceReadPrefixConstructionCapacity")
pub fn github_source_read_prefix_construction_capacity(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_rows : Int32,
  pages : Int32,
  max_subjects : Int32,
  response_bytes : Int32,
  header_bytes : Int32,
  responses : Int32,
) -> @execution.ExecutionCapacity? {
  if responses == 0 && response_bytes != 0 {
    return None
  }
  github_read_prefix_construction_capacity(
    max_bytes, max_nodes, max_depth, max_rows, pages, max_subjects, response_bytes,
    header_bytes, responses,
  )
}

///|
fn github_read_prefix_construction_capacity(
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_rows : Int32,
  pages : Int32,
  max_subjects : Int32,
  response_bytes : Int32,
  header_bytes : Int32,
  responses : Int32,
) -> @execution.ExecutionCapacity? {
  if max_bytes < 1 ||
    max_nodes < 1 ||
    max_depth < 1 ||
    max_rows < 1 ||
    pages < 1 ||
    max_subjects < 1 ||
    max_depth > 2147483643 ||
    response_bytes < 0 ||
    response_bytes > max_bytes ||
    responses < 0 ||
    responses > pages ||
    header_bytes < 1 ||
    header_bytes > 2147483647 / 12 {
    return None
  }
  let bytes = Int32::max(1, response_bytes)
  let nodes = Int32::min(max_nodes, bytes)
  let body_pages = Int32::max(1, responses)
  // No next request can pass the unchanged original page ceiling. A request
  // can already be prepared before the following response is received.
  let pages = if responses < pages { responses + 1 } else { pages }
  guard @execution.checked_preparation_add_product(
      0L,
      body_pages.to_int64(),
      bytes.to_int64(),
    )
    is Some(total_bytes) &&
    @execution.checked_preparation_add_product(
      0L,
      body_pages.to_int64(),
      nodes.to_int64(),
    )
    is Some(total_nodes) &&
    total_bytes <= (2147483647L - 1024L) / 6L else {
    return None
  }
  // The global JS row/subject checks happen AFTER a current native page is
  // constructed. Retained accepted rows and one offending full page coexist.
  // Every completed Issue, PullRequest, Comment and enumerated subject must
  // contain these two original text members. Their disjoint encoded objects
  // occupy at least this many bytes even with empty values. Escaped keys and
  // valid timestamps only increase that size. One additional partial/failed
  // current row is kept; parser/index scratch is separately bounded below.
  let row_bytes = "{\"id\":\"\",\"updatedAt\":\"\"}".length().to_int64()
  let prefix_rows = total_bytes / row_bytes + 1L
  // Each original decoder rejects an overfull page before constructing its
  // row vector. One first response cannot already hold two full pages.
  let rows = Int64::min(
    Int64::min(2L, body_pages.to_int64()) * max_rows.to_int64(),
    prefix_rows,
  )
  let subjects = Int64::min(
    Int64::min(2L, body_pages.to_int64()) * max_subjects.to_int64(),
    prefix_rows,
  )
  // Key/value strings are not duplicated by native typed getters. Their
  // backing survives the parser through the row/subject/continuation owner.
  // Co-count the Issue+PullRequest row alternatives:16H39R21W per row includes
  // their nine Some carriers and two original continuation+progress records.
  // Comment rows are smaller; original subjects add1H4R1W each.
  guard @shape.collection_construction_extent({
      // The Catalog's outer cursor-history wrapper adds 1H1R to the
      // growing map that replaces the Site's previous outer cursor Set.
      records: 1L + 16L * rows + subjects + 10L * pages.to_int64(),
      // One retained original constructor cleanup-projector alias and the
      // wrapper's reference to its own map.
      record_references: 2L +
      39L * rows +
      4L * subjects +
      32L * pages.to_int64(),
      record_words: 21L * rows + subjects + 24L * pages.to_int64(),
      // Native labels/assignees, their original pending cursor histories,
      // page rows/progress/subjects and JS accumulated row/page arrays.
      reference_arrays: 4L * rows + 5L * pages.to_int64() + 8L,
      reference_items: total_nodes +
      2L * rows * pages.to_int64() +
      4L * rows +
      2L * subjects +
      6L * pages.to_int64(),
      scalar_arrays: 1L,
      scalar_items: rows,
      // Grow the outer history for at most one cursor per original
      // response. Its key borrows the already quoted parsed cursor.
      // The retained escape Set can hold the original prefix failure and
      // its stopped-read wrapper at the same time.
      maps: 2L,
      map_entries: pages.to_int64() + 2L,
    })
    is Some(typed) &&
    github_read_request_inventory() is Some(request) else {
    return None
  }
  // Source parser and indexed admission of ONE actual current response.
  // Completed page/failed-prefix material remains separately retained above;
  // a second response decoder never runs concurrently inside this Reader.
  guard @source.json_construction_extent(
      bytes,
      nodes,
      max_depth,
      normalize_keys=true,
    )
    is Some(parser) &&
    @decode.admission_construction_inventory(
      nodes,
      nodes,
      nodes,
      nodes,
      Int32::min(nodes, max_depth),
    )
    is Some(index) else {
    return None
  }
  // A finished native page borrows its row Strings, then emits JSON before
  // Host JSON.parse and consumePage's JSON.stringify/Source parse. The whole
  // accumulated original response payload bounds text, including nested-page
  // strings. Fixed row keys/decimal identities fit512 units per row;6 bounds
  // JSON escaping without assuming ASCII. This is a constructor bound BEFORE
  // the unchanged later maxRowsWireBytes refusal, never a substituted cap.
  // Rate-limit/error JSON also exports the original declared header values.
  // Their SAME physical HTTPS Owner supplies header_bytes before any call;
  // an empty body cannot stand in for that independently bounded Text input.
  // A completed Issue/PullRequest has two original text connections, each
  // initial first:100; every extra child shares the SAME pages ceiling and
  // first<=100. Invalid larger arrays refuse before any finished row export.
  // Keep their possible temporary arrays in total_nodes above, not output.
  let output_items = Int64::min(
    // Native label/assignee elements require a complete original name/login
    // object, even when its Text is empty. Enumerated subjects are larger.
    // These disjoint source objects bound the emitted text-array items; an
    // invalid current element remains in parser/index scratch, not row JSON.
    total_bytes / "{\"name\":\"\"}".length().to_int64() + 1L,
    2L * rows * 100L + pages.to_int64() * 100L,
  )
  guard @execution.checked_preparation_add_product(
      1024L + 512L * rows + 6L * header_bytes.to_int64(),
      6L,
      total_bytes,
    )
    is Some(wire) &&
    wire <= 2147483647L &&
    @execution.checked_preparation_add_product(
      32L + 64L * rows,
      4L,
      output_items,
    )
    is Some(output_nodes) &&
    output_nodes <= 2147483647L else {
    return None
  }
  guard @encode.text_writer_construction_inventory(
      wire.to_int(),
      output_nodes.to_int(),
      5,
    )
    is Some(writer) &&
    @source.json_construction_extent(
      wire.to_int(),
      output_nodes.to_int(),
      5,
      normalize_keys=false,
    )
    is Some(output) else {
    return None
  }
  // The retained native state/prefix never depends on codec.close as physical
  // ACK. Responses themselves belong to the shared native Reader inventory.
  // Original request/export Strings can remain attached to every response.
  guard @execution.compose_preparation_representation([
      github_read_collection_units(typed),
      {
        // JS accumulated completed rows survive beside native closed pages.
        // This complete Source constructor conservatively bounds that same
        // plain JSON forest and backing; it is NOT another admission or parse.
        // Native exports have fixed ASCII member names and at most five
        // container levels (including the Comment page wrapper). Host
        // JSON.parse preserves them; it does not normalize each body-sized
        // hypothetical key. Raw provider parsing above keeps its original
        // NFC mode/depth, and RowRun owns its separate Source admission.
        record_headers: output.record_headers,
        reference_slots: output.reference_slots,
        scalar_words: output.scalar_words,
        owned_utf16_units: output.owned_utf16_units,
        owned_wire_bytes: 0L,
      },
      {
        record_headers: 2L * total_nodes + 4L * pages.to_int64(),
        reference_slots: 0L,
        scalar_words: 0L,
        // Native canonical timestamps own24 units (four possible fields
        // in the Issue+PullRequest family), while Host exports additionally
        // own the two original Signed64 decimal spellings (<=20 each).
        owned_utf16_units: total_bytes +
        (4L * 24L + 2L * 20L) * rows +
        pages.to_int64() * header_bytes.to_int64() +
        pages.to_int64() * request.owned_utf16_units +
        2L * pages.to_int64() * 1024L,
        owned_wire_bytes: 0L,
      },
    ])
    is Some(retained) &&
    @execution.compose_preparation_representation([
      request,
      {
        record_headers: parser.record_headers +
        index.indexed.record_headers +
        index.keys.record_headers +
        index.ancestry.record_headers +
        index.controls.record_headers,
        reference_slots: parser.reference_slots +
        index.indexed.reference_slots +
        index.keys.reference_slots +
        index.ancestry.reference_slots +
        index.controls.reference_slots,
        scalar_words: parser.scalar_words +
        index.indexed.scalar_words +
        index.keys.scalar_words +
        index.ancestry.scalar_words +
        index.controls.scalar_words,
        owned_utf16_units: parser.owned_utf16_units + bytes.to_int64(),
        owned_wire_bytes: 0L,
      },
      {
        // Native writer + original Host stringify, with their returned wire
        // and JS parsed tree simultaneously held before consumePage returns.
        // The Source constructor also overbounds that plain JSON tree forest.
        record_headers: 2L * writer.record_headers + 2L * output.record_headers,
        reference_slots: 2L * writer.reference_slots +
        2L * output.reference_slots,
        scalar_words: 2L * writer.scalar_words + 2L * output.scalar_words,
        owned_utf16_units: 2L * writer.owned_utf16_units +
        2L * output.owned_utf16_units +
        2L * wire,
        owned_wire_bytes: wire,
      },
    ])
    is Some(workspace) else {
    return None
  }
  @execution.preparation_execution_capacity({
    retained,
    workspace,
    retained_nodes: 0L,
    workspace_nodes: 0L,
    retained_bytes: 0L,
    workspace_bytes: 0L,
  })
}
