///|
/// Units in the existing logical backing allowances, not measured heap sizes.
/// A cursor root retains a reference, not another copy of its value tree.
/// Decoded text and canonical wire remain distinct even where their current
/// allowances happen to agree. QuotedBytes composes an existing byte quote.
pub(all) enum ExecutionCapacityUnit {
  ValueNodeSlots
  CursorRootSlots
  DecodedTextBytes
  CanonicalWireBytes
  QuotedBytes
}

///|
/// Domain code supplies the objects and simultaneous multiplicity. The common
/// capacity owner performs every conversion, multiplication and accumulation.
pub(all) struct ExecutionCapacityItem {
  unit : ExecutionCapacityUnit
  count : Int64
  copies : Int32
}

///|
pub(all) enum ExecutionCapacityOverlap {
  SeparateDimensions
  RetainedAlongsideExecution
}

///|
fn execution_capacity_unit_bytes(unit : ExecutionCapacityUnit) -> Int64 {
  match unit {
    ValueNodeSlots => execution_capacity_node_bytes()
    // The existing bounded traversal-entry envelope uses a node allowance;
    // this is not the preparation representation's raw reference-slot tariff
    // and does not charge a second tree. Retain each actual root occurrence.
    CursorRootSlots => execution_capacity_node_bytes()
    DecodedTextBytes => 8L
    CanonicalWireBytes => 8L
    QuotedBytes => 1L
  }
}

///|
/// Add one domain occurrence to the same checked inventory without allocating
/// another inventory array. Units and overflow rules remain common-owned.
pub fn execution_capacity_inventory_add(
  total : Int64,
  unit : ExecutionCapacityUnit,
  count : Int64,
  copies : Int32,
) -> Int64? {
  if total < 0L || count < 0L || copies < 0 {
    return None
  }
  // A zero multiplicity owns no instance, but invalid counts still refuse.
  if count == 0L || copies == 0 {
    return Some(total)
  }
  let bytes = execution_capacity_unit_bytes(unit)
  let amount = @preparation_counts.checked_nonnegative_add_product_value(
    0L, count, bytes,
  )
  guard amount >= 0L else { return None }
  @preparation_counts.checked_nonnegative_add_product(
    total,
    amount,
    copies.to_int64(),
  )
}

///|
pub fn execution_capacity_inventory_bytes(
  items : Array[ExecutionCapacityItem],
) -> Int64? {
  let mut total = 0L
  for item in items {
    guard execution_capacity_inventory_add(
        total,
        item.unit,
        item.count,
        item.copies,
      )
      is Some(next) else {
      return None
    }
    total = next
  }
  Some(total)
}

///|
/// Canonical wire bound for checked flat JSON leaves. Text includes field
/// names and payloads. The caller proves the schema and supplies that bound.
pub fn flat_relation_wire_byte_bound(
  fields : Int32,
  rows : Int32,
  total_text_bytes : Int64,
) -> Int32? {
  if fields < 0 ||
    rows < 0 ||
    total_text_bytes < 0L ||
    total_text_bytes > (2147483647L - 30L) / 6L {
    return None
  }
  // Array/wrapper: 30 B. Per row: 3 B. Per leaf: 4 B of key syntax
  // and at most 25 B of scalar syntax. Text content escapes at most sixfold.
  let text = 6L * total_text_bytes
  let row_bytes = 3L + 29L * fields.to_int64()
  if rows > 0 && row_bytes > (2147483647L - 30L - text) / rows.to_int64() {
    return None
  }
  Some((30L + text + rows.to_int64() * row_bytes).to_int())
}

///|
/// Compose only the declared simultaneous inventory. SeparateDimensions keeps
/// already-quoted retained/execution dimensions; RetainedAlongsideExecution
/// explicitly keeps the retained inventory live alongside workspace. Neither
/// projection reserves capacity, acknowledges disposal or refunds spent work.
pub fn execution_capacity_inventory(
  retained : Array[ExecutionCapacityItem],
  execution : Array[ExecutionCapacityItem],
  overlap : ExecutionCapacityOverlap,
) -> ExecutionCapacity? {
  guard execution_capacity_inventory_bytes(retained) is Some(retained) &&
    execution_capacity_inventory_bytes(execution) is Some(execution) else {
    return None
  }
  let execution = match overlap {
    SeparateDimensions => execution
    RetainedAlongsideExecution => {
      if execution > 9223372036854775807L - retained {
        return None
      }
      retained + execution
    }
  }
  execution_capacity(retained, execution)
}

///|
/// Both existing components remain live. A caller that wants peak reuse must
/// first prove retirement through its original owner, rather than using this
/// operation as a release or inferring non-overlap from equal byte amounts.
pub fn add_execution_capacity(
  first : ExecutionCapacity,
  second : ExecutionCapacity,
) -> ExecutionCapacity? {
  execution_capacity_inventory(
    [
      { unit: QuotedBytes, count: first.retained_bytes, copies: 1, },
      { unit: QuotedBytes, count: second.retained_bytes, copies: 1, },
    ],
    [
      { unit: QuotedBytes, count: first.execution_bytes, copies: 1, },
      { unit: QuotedBytes, count: second.execution_bytes, copies: 1, },
    ],
    SeparateDimensions,
  )
}
