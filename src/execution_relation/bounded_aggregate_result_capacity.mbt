///|
// Results can outlive the workspace of their aggregate before a row is
// admitted. Count detached values apart from the cursor references to them.
priv struct BoundedAggregateResultCapacity {
  nodes : Int64
  coefficient_bytes : Int64
  string_bytes : Int64
}

///|
// A plain scalar result fits in the existing row slots. Captured sums create
// a distinct value and Decimal also owns a signed coefficient. An aggregate
// that selects its contributor may extend that value's lifetime: GROUP
// releases the contributor array, while analytic evaluation keeps its entire
// argument column funded until output is complete.
fn BoundedAggregateResultCapacity::add(
  self : Self,
  aggregate : @lower.PreparedAggregate,
  occurrences : Int32,
  released_contributor_nodes : Int32,
  work : Int64,
) -> Self? {
  let kind = @lower.group_aggregate_function(aggregate)
  let shape = @lower.group_aggregate_result(aggregate).shape
  let (nodes, coefficient, string) = match kind {
    @relation.Sum =>
      match shape {
        @contract.Decimal(precision~, ..) => (1L, precision.to_int64() + 1L, 0L)
        @contract.Signed64 => (1L, 0L, 0L)
        _ => (0L, 0L, 0L)
      }
    @relation.StringAgg => {
      guard @lower.group_aggregate_byte_limit(aggregate) is Some(maximum) &&
        maximum >= 0L else {
        return None
      }
      (1L, 0L, Int64::min(maximum, work))
    }
    @relation.AnyValue
    | @relation.Min
    | @relation.Max
    | @relation.First
    | @relation.Last
    | @relation.PercentileDisc =>
      if shape is @contract.Signed64 {
        (released_contributor_nodes.to_int64(), 0L, 0L)
      } else {
        (0L, 0L, 0L)
      }
    @relation.Count
    | @relation.CountIf
    | @relation.Avg
    | @relation.ArrayAgg
    | @relation.PercentileCont
    | @relation.VarPop
    | @relation.VarSamp
    | @relation.StddevPop
    | @relation.StddevSamp => (0L, 0L, 0L)
  }
  // An Int32 row count times one value or its declared precision fits
  // Int64. Compose those element counts with the common positive unit tariff.
  let count = occurrences.to_int64()
  guard checked_preparation_add_product(self.nodes, count * nodes, 1L)
    is Some(total_nodes) &&
    checked_preparation_add_product(
      self.coefficient_bytes,
      count * coefficient,
      1L,
    )
    is Some(coefficient_bytes) else {
    return None
  }
  // StringAgg pays one unit per completed byte on the same nonrefilling
  // counter across all rows and calls. Coefficients use a separate extent.
  let remaining = work - self.string_bytes
  let string_bytes = if string == 0L || count <= remaining / string {
    self.string_bytes + count * string
  } else {
    work
  }
  Some({ nodes: total_nodes, coefficient_bytes, string_bytes, })
}

///|
fn BoundedAggregateResultCapacity::bytes(self : Self) -> Int64? {
  execution_capacity_inventory_bytes([
    { unit: ValueNodeSlots, count: self.nodes, copies: 1, },
    { unit: DecodedTextBytes, count: self.coefficient_bytes, copies: 1, },
    { unit: DecodedTextBytes, count: self.string_bytes, copies: 1, },
  ])
}
