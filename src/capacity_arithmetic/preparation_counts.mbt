///|
/// Exact nonnegative Int64 count composition for preparation representation.
/// This does not construct a language Value: its independent safe-integer
/// admission remains unchanged. Counts, tariffs, original ownership and actual
/// resource backing must still come from their existing domain owners.
pub fn checked_nonnegative_add_product(
  total : Int64,
  count : Int64,
  coefficient : Int64,
) -> Int64? {
  let result = checked_nonnegative_add_product_value(total, count, coefficient)
  if result < 0L {
    None
  } else {
    Some(result)
  }
}

///|
/// Perform the same checked operation, returning -1 on failure. Successful
/// counts cannot be negative; callers composing a quote can keep them unboxed.
pub fn checked_nonnegative_add_product_value(
  total : Int64,
  count : Int64,
  coefficient : Int64,
) -> Int64 {
  if total < 0L ||
    count < 0L ||
    coefficient <= 0L ||
    count > (9223372036854775807L - total) / coefficient {
    -1L
  } else {
    total + count * coefficient
  }
}

///|
/// Pinned logical Array wrapper/backing convention used by preparation
/// inventories. Elements are borrowed references; independently owned entry
/// records and payloads belong to their constructor. This is not a byte price
/// or an engine heap estimate. Growth includes the old/new backing overlap.
pub fn preparation_array_slots(
  count : Int64,
  items : Int64,
  growing : Bool,
) -> (Int64, Int64, Int64)? {
  let headers = if growing { 3L } else { 2L }
  let backing = if growing { 13L } else { 9L }
  let entries = if growing { 3L } else { 2L }
  let h = checked_nonnegative_add_product_value(0L, count, headers)
  guard h >= 0L else { return None }
  let backing_slots = checked_nonnegative_add_product_value(0L, count, backing)
  guard backing_slots >= 0L else { return None }
  let r = checked_nonnegative_add_product_value(backing_slots, items, entries)
  guard r >= 0L else { return None }
  let w = checked_nonnegative_add_product_value(0L, count, 2L)
  guard w >= 0L else { return None }
  Some((h, r, w))
}

///|
/// An optional layout dimension may be absent. A zero multiplicity still
/// requires a valid count and must preserve any earlier error. Prices use
/// the stricter positive coefficient operation above.
pub fn checked_nonnegative_add_scaled_value(
  total : Int64,
  count : Int64,
  copies : Int64,
) -> Int64 {
  if copies == 0L && total >= 0L && count >= 0L {
    total
  } else {
    checked_nonnegative_add_product_value(total, count, copies)
  }
}
