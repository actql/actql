///|
/// Logical preparation representation units, not engine heap measurements.
/// Each field counts independently owned storage. Borrowed strings/containers
/// contribute references here and their backing only at their nominal owner.
/// Array slots include spare capacity; Map entries and their backing are
/// expanded into headers/slots by the constructor-specific inventory.
/// Payload-bearing variants (including Some) use one header, one scalar tag,
/// and their payload slots. Zero-payload variants are inline scalar tags, not
/// new records; shared canonical tags belong to the Host baseline. Algorithmic
/// recursion frames use their bounded live local/reference inventory. Opaque
/// engine stack and GC backing are outside this logical representation.
/// Fixed nonrecursive VM frames, for both ordinary Core and builtin helpers,
/// are the installed runtime baseline rather than request-owned records.
/// Allocated objects created by those calls remain charged, as do explicit
/// dynamic work containers and input-dependent recursion/sort frames.
#derive(Eq)
pub(all) struct PreparationRepresentationUnits {
  record_headers : Int64
  reference_slots : Int64
  scalar_words : Int64
  owned_utf16_units : Int64
  owned_wire_bytes : Int64
}

///|
/// One internal accounting representation, version 1. A word is eight logical
/// bytes and a record header is two words. UTF16 and wire storage retain their
/// different units. These are selected ledger tariffs, not a V8/MoonBit object
/// layout claim or a bound on opaque GC/allocator metadata. They do not grant
/// any resource allowance: the original installed Ledger still admits totals.
priv struct PreparationRepresentationCostPolicy {
  record_header_bytes : Int64
  reference_slot_bytes : Int64
  scalar_word_bytes : Int64
  utf16_unit_bytes : Int64
  wire_byte_bytes : Int64
}

///|
let preparation_representation_cost_policy : PreparationRepresentationCostPolicy = {
  record_header_bytes: 16L,
  reference_slot_bytes: 8L,
  scalar_word_bytes: 8L,
  utf16_unit_bytes: 2L,
  wire_byte_bytes: 1L,
}

///|
/// Checked projection shared by preparation phase proofs and actual logical
/// inventory reconciliation. No separate quote/runtime coefficient table.
pub fn preparation_representation_cost(
  units : PreparationRepresentationUnits,
) -> Int64? {
  let policy = preparation_representation_cost_policy
  let mut total = 0L
  total = @preparation_counts.checked_nonnegative_add_product_value(
    total,
    units.record_headers,
    policy.record_header_bytes,
  )
  guard total >= 0L else { return None }
  total = @preparation_counts.checked_nonnegative_add_product_value(
    total,
    units.reference_slots,
    policy.reference_slot_bytes,
  )
  guard total >= 0L else { return None }
  total = @preparation_counts.checked_nonnegative_add_product_value(
    total,
    units.scalar_words,
    policy.scalar_word_bytes,
  )
  guard total >= 0L else { return None }
  total = @preparation_counts.checked_nonnegative_add_product_value(
    total,
    units.owned_utf16_units,
    policy.utf16_unit_bytes,
  )
  guard total >= 0L else { return None }
  checked_preparation_add_product(
    total,
    units.owned_wire_bytes,
    policy.wire_byte_bytes,
  )
}

///|
pub fn checked_preparation_add_product(
  total : Int64,
  count : Int64,
  price : Int64,
) -> Int64? {
  @preparation_counts.checked_nonnegative_add_product(total, count, price)
}

///|
/// Compose declared simultaneous inventories in the same representation units.
/// Domains own multiplicity, aliasing and lifetime facts; this common operation
/// rejects each negative extent, checked addition overflow and tariff overflow.
/// It neither deduplicates owners nor grants/reserves capacity. A caller may
/// reuse a phase peak only after the original owner confirms prior retirement.
pub fn compose_preparation_representation(
  values : Array[PreparationRepresentationUnits],
) -> PreparationRepresentationUnits? {
  guard sum_preparation_units(values) is Some(result) &&
    preparation_representation_cost(result) is Some(_) else {
    return None
  }
  Some(result)
}

///|
/// Combine construction counts before applying any tariff. Callers that
/// return an unpriced inventory preserve its independent field bounds.
/// A capacity or priced peak still requires the full cost check.
pub fn sum_preparation_units(
  values : Array[PreparationRepresentationUnits],
) -> PreparationRepresentationUnits? {
  let mut h = 0L
  let mut r = 0L
  let mut w = 0L
  let mut t = 0L
  let mut b = 0L
  for value in values {
    guard checked_preparation_add_product(h, value.record_headers, 1L)
      is Some(n) else {
      return None
    }
    h = n
    guard checked_preparation_add_product(r, value.reference_slots, 1L)
      is Some(n) else {
      return None
    }
    r = n
    guard checked_preparation_add_product(w, value.scalar_words, 1L) is Some(n) else {
      return None
    }
    w = n
    guard checked_preparation_add_product(t, value.owned_utf16_units, 1L)
      is Some(n) else {
      return None
    }
    t = n
    guard checked_preparation_add_product(b, value.owned_wire_bytes, 1L)
      is Some(n) else {
      return None
    }
    b = n
  }
  let result : PreparationRepresentationUnits = {
    record_headers: h,
    reference_slots: r,
    scalar_words: w,
    owned_utf16_units: t,
    owned_wire_bytes: b,
  }
  Some(result)
}

///|
/// Domain callers supply storage/slot inventories, never another tariff or
/// an already guessed budget. Workspace is simultaneous with retained state;
/// ExecutionCapacity therefore includes both components in its execution peak.
pub(all) struct PreparationExecutionInventory {
  retained : PreparationRepresentationUnits
  workspace : PreparationRepresentationUnits
  retained_nodes : Int64
  workspace_nodes : Int64
  retained_bytes : Int64
  workspace_bytes : Int64
}

///|
pub fn preparation_execution_capacity(
  inventory : PreparationExecutionInventory,
) -> ExecutionCapacity? {
  guard preparation_representation_cost(inventory.retained) is Some(retained) &&
    preparation_representation_cost(inventory.workspace) is Some(workspace) else {
    return None
  }
  execution_capacity_inventory(
    [
      { unit: QuotedBytes, count: retained, copies: 1, },
      { unit: ValueNodeSlots, count: inventory.retained_nodes, copies: 1, },
      { unit: QuotedBytes, count: inventory.retained_bytes, copies: 1, },
    ],
    [
      { unit: QuotedBytes, count: workspace, copies: 1, },
      { unit: ValueNodeSlots, count: inventory.workspace_nodes, copies: 1, },
      { unit: QuotedBytes, count: inventory.workspace_bytes, copies: 1, },
    ],
    RetainedAlongsideExecution,
  )
}

///|
/// Existing logical Array representation, shared by constructor inventories.
/// The returned units include wrapper/backing growth but no element payload.
pub fn preparation_array_representation(
  count : Int64,
  items : Int64,
  growing : Bool,
) -> PreparationRepresentationUnits? {
  guard @preparation_counts.preparation_array_slots(count, items, growing)
    is Some((h, r, w)) else {
    return None
  }
  Some({
    record_headers: h,
    reference_slots: r,
    scalar_words: w,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  })
}

///|
/// Pre-entry UTF8 Source text and the existing lexical preflight controls.
/// The caller already owns received bytes and separately admits the grammar
/// tree. This fixed constructor DATA grants no parse/current/permission proof.
pub fn json_source_preflight_capacity(
  max_bytes : Int32,
  object_width_depth~ : Int32 = 0,
) -> ExecutionCapacity? {
  if max_bytes < 1 || object_width_depth < 0 {
    return None
  }
  let controls = @source.json_source_preflight_control_extent()
  let mut headers = controls.record_headers + 4L
  let mut references = controls.reference_slots + 10L
  let mut words = controls.scalar_words + 4L
  if object_width_depth > 0 {
    guard @shape.collection_construction_extent({
        records: 1L,
        record_references: 1L,
        record_words: 1L,
        reference_arrays: 0L,
        reference_items: 0L,
        scalar_arrays: 1L,
        scalar_items: Int32::min(max_bytes, object_width_depth).to_int64(),
        maps: 0L,
        map_entries: 0L,
      })
      is Some(width) else {
      return None
    }
    // In addition to the observer and its array, cover the optional
    // carriers and the measurement returned by the funded scan.
    headers += width.record_headers + 5L
    references += width.reference_slots + 7L
    words += width.scalar_words + 5L
  }
  preparation_execution_capacity({
    retained: {
      record_headers: 0L,
      reference_slots: 0L,
      scalar_words: 0L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    },
    workspace: {
      record_headers: headers,
      reference_slots: references,
      scalar_words: words,
      owned_utf16_units: max_bytes.to_int64(),
      owned_wire_bytes: 0L,
    },
    retained_nodes: 0L,
    workspace_nodes: 0L,
    retained_bytes: 0L,
    workspace_bytes: 0L,
  })
}

///|
/// Project a collection's original construction extent into preparation units.
pub fn preparation_collection_units(
  value : @shape.CollectionConstructionExtent,
) -> PreparationRepresentationUnits {
  {
    record_headers: value.record_headers,
    reference_slots: value.reference_slots,
    scalar_words: value.scalar_words,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
}

///|
/// Compose a JSON parser's inventory with the index used for schema or metadata admission.
/// The caller selects whether the parser normalizes keys.
pub fn preparation_indexed_json_parse_units(
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
  normalize_keys : Bool,
) -> PreparationRepresentationUnits? {
  guard @source.json_construction_extent(bytes, nodes, depth, normalize_keys~)
    is Some(parsed) &&
    preparation_admission_units(nodes, nodes, nodes, nodes, depth)
    is Some(index) else {
    return None
  }
  sum_preparation_units([preparation_source_units(parsed), index])
}

///|
/// Charge all writer controls and growth buffers. Subtract only the text
/// already accounted as separately retained outputs of these same writers.
/// The default unordered-key envelope is the node limit. A known object
/// layout may also bound key controls before the later node check.
pub fn preparation_json_writer_units(
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
  copies~ : Int32 = 1,
  retained_outputs~ : Int32 = 0,
  live_keys? : Int32,
) -> PreparationRepresentationUnits? {
  guard copies >= 1 &&
    retained_outputs >= 0 &&
    retained_outputs <= copies &&
    nodes >= 1 &&
    @encode.text_writer_live_key_inventory(
      bytes,
      live_keys.unwrap_or(nodes),
      depth,
    )
    is Some(writer) else {
    return None
  }
  let owner : PreparationRepresentationUnits = {
    record_headers: writer.record_headers,
    reference_slots: writer.reference_slots,
    scalar_words: writer.scalar_words,
    owned_utf16_units: writer.owned_utf16_units,
    owned_wire_bytes: 0L,
  }
  if copies == 1 && retained_outputs == 0 {
    return Some(owner)
  }
  guard writer.owned_utf16_units >= bytes.to_int64() &&
    scale_preparation_units(owner, copies.to_int64()) is Some(total) else {
    return None
  }
  // Both factors are nonnegative Int32 bounds.
  let escaped = retained_outputs.to_int64() * bytes.to_int64()
  Some({ ..total, owned_utf16_units: total.owned_utf16_units - escaped, })
}
