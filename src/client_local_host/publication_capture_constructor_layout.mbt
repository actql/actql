///|
/// Captured-context issuance, AFTER snapshots already own their
/// canonical row arrays. This component does not price snapshot parse/admission
/// or Store re-admission. Flat rows have at most max_fields keys; recursive
/// rows supply their original retained node envelope for nested writer keys.
/// metadata_nodes bounds all non-row metadata occurrences in the capture.
/// Inputs must come from original publication owners/plan, never caller grants.
priv struct PublicationCaptureConstructorLayout {
  retained : @execution.PreparationRepresentationUnits
  temporary : @execution.PreparationRepresentationUnits
}

///|
fn publication_capture_constructor_layout(
  wire_bytes : Int32,
  metadata_nodes : Int32,
  depth : Int32,
  results : Int32,
  total_fields : Int32,
  max_fields : Int32,
  models : Int32,
  row_key_nodes~ : Int32 = 0,
  effect_members~ : Int32 = 0,
  contents~ : Int32 = 0,
  sequential_construction~ : Bool = false,
) -> PublicationCaptureConstructorLayout? {
  if wire_bytes < 1 ||
    metadata_nodes < 1 ||
    depth < 1 ||
    results < 0 ||
    total_fields < 0 ||
    max_fields < 0 ||
    models < 0 ||
    effect_members < 0 ||
    contents < 0 ||
    row_key_nodes < 0 ||
    (
      results == 0 &&
      (total_fields != 0 || max_fields != 0 || row_key_nodes != 0)
    ) {
    return None
  }
  // A canonical row emitter visits one child at a time. Open ancestor object
  // keys comprise enclosing Result maps/roots, one row, and metadata siblings;
  // no map retains all rows' field names. The same ordered writer proves this.
  let live_keys = metadata_nodes.to_int64() +
    3L * results.to_int64() +
    max_fields.to_int64() +
    row_key_nodes.to_int64() +
    24L
  if live_keys > 2147483647L ||
    results.to_int64() + models.to_int64() + effect_members.to_int64() >
    2147483647L ||
    depth > 2147483645 {
    return None
  }
  guard @encode.hash_writer_live_key_inventory(live_keys.to_int(), depth)
    is Some(writer) &&
    closed_values_append_capacity(results) is Some(rc) &&
    closed_values_append_capacity(metadata_nodes) is Some(mc) &&
    closed_values_append_capacity(depth + 2) is Some(dc) &&
    closed_values_append_capacity(results + models + effect_members) is Some(ic) else {
    return None
  }
  let c = results.to_int64()
  let f = total_fields.to_int64()
  let m = models.to_int64()
  let inventory_items = c + m + effect_members.to_int64()
  let g = contents.to_int64()
  // Fixed root family majorant128H/256R/128W: context/envelope pre/post identity
  // root field tuples44H/88R; four root variants/frozen/array/backings16H/12R/8W;
  // nine empty metadata containers36H/27R/18W; material/inputs/phases6H/30R/8W;
  // result/contract/Some carriers8H/20R/16W. Remaining fixed slots are explicit
  // conservative slack, not a source-token census or physical stack charge.
  // Each Result adds three map tuples and its fields canonical array; field
  // String variants borrow names. Snapshot.rows and metadata values are shared.
  // A Content entry retains its five existing evidence children through the
  // enclosing canonical object and array. Original proof trees are shared.
  let retained : @execution.PreparationRepresentationUnits = {
    record_headers: 129L + 7L * c + f + 2L * m + 12L * g,
    reference_slots: 256L + 17L * c + 3L * f + 4L * m + 3L * rc + 26L * g,
    scalar_words: 128L + 2L * c + 2L * m + 12L * g,
    owned_utf16_units: wire_bytes.to_int64() + 142L,
    owned_wire_bytes: 0L,
  }
  // Context material/measuring→context hash→envelope measure→seal hash→seal
  // text are sequential. Slot clearing does not remove the caller
  // local: a finished material or measurement writer overlaps its successor.
  // Price TWO full writer control/key envelopes for that transition. Immutable
  // child values survive in retained; this deliberately overquotes residual
  // finished controls rather than asserting an immediate release.
  let writer_units : @execution.PreparationRepresentationUnits = {
    record_headers: writer.record_headers,
    reference_slots: writer.reference_slots,
    scalar_words: writer.scalar_words,
    owned_utf16_units: writer.owned_utf16_units,
    owned_wire_bytes: writer.owned_wire_bytes,
  }
  // CanonicalEmit holds <=depth+2 frames, one mutable container cursor per
  // level, and its append backing. Text/key cursor storage is in writer_units.
  let emission : @execution.PreparationRepresentationUnits = {
    record_headers: 5L + 2L * (depth.to_int64() + 2L),
    reference_slots: 5L + 3L * (depth.to_int64() + 2L) + dc,
    scalar_words: 4L + 2L * (depth.to_int64() + 2L),
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
  // Protocol roots1882/2303 have maximum schema DAG chain10. Pending parent /
  // child frames plus pop/result overlap <=24. Result-values rule81 permits
  // arbitrary children without visiting row trees. Same-package regression
  // pins the generated graph; this is NOT a constant cap on input row count.
  let validation : @execution.PreparationRepresentationUnits = {
    record_headers: 29L,
    reference_slots: 58L + 32L,
    scalar_words: 84L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
  // Unique metadata arrays (not row arrays) copy values and retain canonical
  // item Strings during comparison. All item wires together fit the enclosing
  // wire bound. No per-comparison history/closures are retained.
  let unique : @execution.PreparationRepresentationUnits = {
    record_headers: 4L + metadata_nodes.to_int64(),
    reference_slots: 2L + 2L * mc,
    scalar_words: 4L,
    owned_utf16_units: wire_bytes.to_int64(),
    owned_wire_bytes: 0L,
  }
  // TextOutput/StringBuilder + old/new backing and returned String coexist.
  // Four full wire UTF16 bounds are conservative; no claim about VM ropes/RSS.
  let text : @execution.PreparationRepresentationUnits = {
    record_headers: 6L,
    reference_slots: 5L,
    scalar_words: 6L,
    owned_utf16_units: 4L * wire_bytes.to_int64(),
    owned_wire_bytes: 0L,
  }
  // Capture inventories sort Result/model/Effect occurrences before materialization.
  // Two preparation/Sort records, key arrays with singleton String tuples,
  // detached selected arrays, and both integer merge backings are explicit.
  // Input values and names remain borrowed; no row traversal is repeated.
  let inventory : @execution.PreparationRepresentationUnits = {
    record_headers: 32L + 2L * inventory_items,
    reference_slots: 64L + 2L * inventory_items + 4L * ic,
    scalar_words: 64L + 2L * inventory_items + 6L * ic,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
  let body_workspace = if sequential_construction {
    // The stepped issuer cancels each Shape cursor before starting the text
    // writer. Shape may keep canonical uniqueness scratch; Encode may keep
    // the full mutable text. The final sealed String is already retained.
    guard @execution.preparation_representation_cost(unique)
      is Some(unique_bytes) &&
      @execution.preparation_representation_cost(text) is Some(text_bytes) else {
      return None
    }
    [if unique_bytes > text_bytes { unique } else { text }]
  } else {
    [unique, text]
  }
  guard @execution.compose_preparation_representation(
      [
        writer_units, writer_units, emission, validation, inventory, ..body_workspace,
      ],
    )
    is Some(temporary) &&
    @execution.preparation_representation_cost(retained) is Some(_) else {
    return None
  }
  Some({ retained, temporary, })
}
