///|
/// Original checked owner inventory, before generated task views are expanded.
/// This changes only the sequence row envelope; cells, expression work, bytes,
/// admission and Run resource capacities retain their independent enforcement.
fn client_closed_owner_rows(
  owners : Array[@lower.BoundPrepared],
  max_work : Int32,
) -> (Int32, Bool)? {
  if owners.is_empty() || owners.length() > max_work {
    return None
  }
  let mut remaining = max_work - owners.length()
  let mut maximum = 0
  let mut metered_inner_join = false
  for owner in owners {
    guard @lower.prepared_local_row_inventory(
        @lower.bound_preparation(owner),
        remaining,
      )
      is Some((rows, metered, used)) else {
      return None
    }
    remaining -= used
    metered_inner_join = metered_inner_join || metered
    maximum = Int32::max(maximum, rows)
  }
  Some((Int32::max(1, maximum), metered_inner_join))
}
