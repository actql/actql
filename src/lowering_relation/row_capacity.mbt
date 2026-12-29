///|
priv struct NodeCardinalityInputs {
  count : Int32
  first : Int32
  second : Int32
  total : Int64
}

///|
fn collect_node_cardinality_inputs(
  count : Int32,
  input_at : (Int32) -> Int32?,
) -> NodeCardinalityInputs? {
  let mut first = 0
  let mut second = 0
  let mut total = 0L
  for index in 0..<count {
    guard input_at(index) is Some(value) && value >= 0 else { return None }
    if index == 0 {
      first = value
    } else if index == 1 {
      second = value
    }
    // Both the positional input count and each admitted value are Ints.
    total += value.to_int64()
  }
  Some({ count, first, second, total, })
}

///|
/// A cardinality fact about the original checked node, not execution authority.
/// Unknown/expanding operations deliberately return None. Input occurrences are
/// positional, so repeated Append inputs contribute independently.
pub fn node_row_count_bound(
  node : PreparedNode,
  inputs : Array[Int32],
  meter_unbounded_inner_join~ : Bool = false,
) -> Int32? {
  let count = inputs.length()
  guard count == node.input_targets.length() &&
    collect_node_cardinality_inputs(count, index => inputs.get(index))
    is Some(bounds) else {
    return None
  }
  // An empty or singleton side cannot amplify the other input. Keep that
  // geometric proof available to every downstream step.
  if meter_unbounded_inner_join &&
    node_meters_inner_join_output(node) &&
    bounds.first > 1 &&
    bounds.second > 1 {
    return None
  }
  node_row_count_bound_from_inputs(node, bounds)
}

///|
/// With neither a uniqueness assertion nor a checked literal output guard,
/// the bounded INNER JOIN charges each output on its original reservation.
fn node_meters_inner_join_output(node : PreparedNode) -> Bool {
  node.payload is InnerJoin(join) &&
  @join.kind(join) is @join.Inner &&
  @join.assertion(join) is None &&
  !(@join.output_guard(join) is Some(@join.Literal(_)))
}

///|
fn node_row_count_bound_from_inputs(
  node : PreparedNode,
  inputs : NodeCardinalityInputs,
) -> Int32? {
  match node.payload {
    Values(_) | Serialize(_) => node_input_independent_row_count_bound(node)
    InnerJoin(join) =>
      intrinsic_join_row_bound(
        @join.kind(join),
        @join.output_guard(join),
        inputs,
        inner_assertion=if @join.kind(join) is @join.Inner {
          @join.assertion(join)
        } else {
          None
        },
      )
    IntervalJoinRows(join) =>
      intrinsic_join_row_bound(
        @join.interval_kind(join),
        @join.interval_output_guard(join),
        inputs,
      )
    // ASOF emits at most one match (or one NULL-extended row) per left row.
    AsOfJoinRows(_) => if inputs.count == 2 { Some(inputs.first) } else { None }
    // NEST emits one row per parent. Children only change its value size.
    NestRows(_) => if inputs.count == 2 { Some(inputs.first) } else { None }
    NearestValue(checked) => {
      guard inputs.count == 2 else { return None }
      let options = @vector.nearest_pair_options(@vector.nearest_pair(checked))
      nearest_row_count_bound(
        inputs.first,
        inputs.second,
        @vector.nearest_k(options),
      )
    }
    SetRows(set) =>
      if inputs.count == 2 {
        Some(
          match @set.operation(set) {
            Except => inputs.first
            Intersect => Int32::min(inputs.first, inputs.second)
          },
        )
      } else {
        None
      }
    CrossJoinRows(join) =>
      intrinsic_join_row_bound(
        @join.Inner,
        @join.cross_output_guard(join),
        inputs,
      )
    Unpivot(operation) => {
      let columns = @relation.unpivot_columns_count(operation)
      guard inputs.count == 1 && columns > 0 else { return None }
      expanded_row_count_bound(inputs.first, columns.to_int64())
    }
    Unnest(operation) => {
      // The checked array bound and positional input count prove this product.
      // Missing bounds remain unknown; a policy ceiling is never an item bound.
      guard inputs.count == 1 &&
        @relation.reshape(operation)
        is Some(@relation.Unnest(outer~, max_items=Some(items), ..)) &&
        items >= 0L &&
        items <= 2147483647L else {
        return None
      }
      let per_row = if outer { Int64::max(1L, items) } else { items }
      expanded_row_count_bound(inputs.first, per_row)
    }
    Limit(operation) | TopK(operation) | TopKBy(operation) =>
      if inputs.count == 1 {
        match @relation.row_count_rule(operation) {
          @relation.Slice(limit~, offset~) => {
            let remaining = match offset {
              Some(skip) if skip >= 0L =>
                Int64::max(0L, inputs.first.to_int64() - skip)
              _ => inputs.first.to_int64()
            }
            Some(Int64::min(remaining, limit.unwrap_or(remaining)).to_int())
          }
          _ => Some(inputs.first)
        }
      } else {
        None
      }
    Analytic(_)
    | Derive(_)
    | Where(_)
    | Select(_)
    | Distinct(_)
    | Dedupe(_)
    | Sort(_)
    | AssertRows(_) => if inputs.count == 1 { Some(inputs.first) } else { None }
    // A pivot emits at most one row per distinct index. Allow one
    // aggregate group even when the input is empty.
    Pivot(_) | CountGroup(_) =>
      if inputs.count == 1 {
        Some(Int32::max(1, inputs.first))
      } else {
        None
      }
    // A ranked candidate comes from one positional input occurrence.
    AppendRows(_) | RankingValue(_) =>
      if inputs.total > 2147483647L {
        None
      } else {
        Some(inputs.total.to_int())
      }
    _ => None
  }
}

///|
/// The KNN producer visits candidate port zero and query port one.
/// The same product bounds both preparation and the actual output check.
pub fn nearest_row_count_bound(
  candidates : Int32,
  queries : Int32,
  k : Int64,
) -> Int32? {
  if candidates < 0 || queries < 0 || k < 0L || k > 2147483647L {
    return None
  }
  expanded_row_count_bound(queries, Int64::min(k, candidates.to_int64()))
}

///|
fn expanded_row_count_bound(rows : Int32, per_row : Int64) -> Int32? {
  let total = rows.to_int64() * per_row
  if total <= 2147483647L {
    Some(total.to_int())
  } else {
    None
  }
}

///|
/// These unary operators forward existing cells and cannot produce additional
/// rows. Keep the typed payload test beside cardinality: Derive can construct
/// other cells, and CountGroup can produce a row from an empty input.
pub fn node_borrows_rows_without_expansion(node : PreparedNode) -> Bool {
  node.input_targets.length() == 1 &&
  (match node.payload {
    Where(_)
    | Select(_)
    | Limit(_)
    | TopK(_)
    | TopKBy(_)
    | Distinct(_)
    | Dedupe(_)
    | Sort(_)
    | AssertRows(_) => true
    _ => false
  })
}

///|
/// A successful-output bound already present on the same checked node, even
/// when an upstream input's cardinality is unknown. This neither proves that
/// input's demand nor turns a failed output guard into successful truncation.
/// Parameter guards require their original binding and deliberately decline.
pub fn node_input_independent_row_count_bound(node : PreparedNode) -> Int32? {
  match node.payload {
    Values(values) => Some(@values.row_count(values))
    Limit(operation) | TopK(operation) | TopKBy(operation) =>
      match @relation.row_count_rule(operation) {
        @relation.Slice(limit=Some(rows), ..) if node.input_targets.length() ==
          1 &&
          rows >= 0L &&
          rows <= 2147483647L => Some(rows.to_int())
        _ => None
      }
    // Successful serialization emits one Content metadata row, including for
    // empty input. This does not bound the separate input/sort workload.
    Serialize(_) =>
      if node.input_targets.length() == 1 {
        Some(1)
      } else {
        None
      }
    InnerJoin(join) =>
      declared_join_row_bound(
        @join.output_guard(join),
        node.input_targets.length(),
      )
    IntervalJoinRows(join) =>
      declared_join_row_bound(
        @join.interval_output_guard(join),
        node.input_targets.length(),
      )
    CrossJoinRows(join) =>
      declared_join_row_bound(
        @join.cross_output_guard(join),
        node.input_targets.length(),
      )
    _ => None
  }
}

///|
/// Work-bounded closed-pipeline cardinality certificate. The returned work is
/// debited by a caller composing multiple original owners; external inputs or
/// unknown cardinality operations cannot borrow an assumed row count.
pub fn prepared_closed_row_bound(
  prepared : Prepared,
  max_work : Int32,
  target_step~ : Int32? = None,
) -> (Int32, Int32)? {
  prepared_row_inventory(prepared, max_work, target_step, false).map(result => {
    (result.0, result.2)
  })
}

///|
/// Known upstream geometry is still useful when an unguarded INNER JOIN has
/// no static output estimate. Return the largest proven extent, whether the
/// JOIN's output is metered, the work spent visiting the original owner, and
/// the bounds of its individual steps. A missing step bound here is caused by
/// an admitted metered JOIN or an operation that depends on it.
pub fn prepared_local_row_inventory(
  prepared : Prepared,
  max_work : Int32,
) -> (Int32, Bool, Int32, Array[Int32?])? {
  prepared_row_inventory(prepared, max_work, None, true)
}

///|
fn prepared_row_inventory(
  prepared : Prepared,
  max_work : Int32,
  target_step : Int32?,
  meter_unbounded_inner_join : Bool,
) -> (Int32, Bool, Int32, Array[Int32?])? {
  if target_step is Some(step) && (step < 0 || step >= node_count(prepared)) {
    return None
  }
  if max_work < 0 || preparation_input_count(prepared) != 0 {
    return None
  }
  let count = node_count(prepared)
  if count > max_work {
    return None
  }
  let mut remaining = max_work - count
  let bounds : Array[Int32?] = []
  let mut maximum = 0
  let mut deferred = false
  for index in 0..<count {
    guard node_at(prepared, index) is Some(node) else { return None }
    let ports = node_input_count(node)
    if ports > remaining {
      return None
    }
    remaining -= ports
    let inputs : Array[Int32] = []
    for port in 0..<ports {
      guard node_input_target(node, port) is Some(@pipeline.Step(step)) &&
        bounds.get(step) is Some(rows) else {
        return None
      }
      if rows is Some(value) {
        inputs.push(value)
      }
    }
    let bound = if inputs.length() == ports {
      node_row_count_bound(node, inputs, meter_unbounded_inner_join~)
    } else {
      node_input_independent_row_count_bound(node)
    }
    if bound is Some(rows) {
      maximum = Int32::max(maximum, rows)
      if target_step == Some(index) {
        return Some((rows, false, max_work - remaining, bounds))
      }
    } else if meter_unbounded_inner_join &&
      (node_meters_inner_join_output(node) || inputs.length() < ports) {
      deferred = true
    } else {
      return None
    }
    bounds.push(bound)
  }
  Some((maximum, deferred, max_work - remaining, bounds))
}

///|
// A checked total-output guard bounds successful execution for every Join kind,
// including unmatched outer rows. It does not bound authored input demand and
// does not imply that an output above the guard may be truncated successfully.
// Parameter guards require their original binding; this unbound proof declines.
fn declared_join_row_bound(
  output_guard : @join.Guard?,
  ports : Int32,
) -> Int32? {
  if ports != 2 {
    return None
  }
  match output_guard {
    Some(@join.Literal(rows)) if rows > 0L && rows <= 2147483647L =>
      Some(rows.to_int())
    _ => None
  }
}

///|
// Successful INNER output can use the checked cardinality assertion: the
// JOIN validates the required key uniqueness before producing any pair.
// Without that assertion each pair can match. The other kinds keep their
// original unmatched-side bounds.
fn intrinsic_join_row_bound(
  kind : @join.Kind,
  output_guard : @join.Guard?,
  inputs : NodeCardinalityInputs,
  inner_assertion~ : @join.Cardinality? = None,
) -> Int32? {
  if inputs.count != 2 {
    return None
  }
  let left = inputs.first.to_int64()
  let right = inputs.second.to_int64()
  let intrinsic = match kind {
    @join.Inner =>
      match inner_assertion {
        Some(@join.OneToOne) => Int64::min(left, right)
        Some(@join.ManyToOne) => left
        Some(@join.OneToMany) => right
        None => left * right
      }
    @join.Left => left * Int64::max(1L, right)
    @join.Right => Int64::max(1L, left) * right
    @join.Semi | @join.Anti => left
    // Full Join execution remains outside this specialization's supported
    // route; retain only its existing checked literal guard proof.
    @join.Full => return declared_join_row_bound(output_guard, 2)
  }
  let intrinsic = if kind is @join.Inner && (left == 0L || right == 0L) {
    0L
  } else {
    intrinsic
  }
  let bound = match output_guard {
    Some(@join.Literal(rows)) if rows > 0L => Int64::min(intrinsic, rows)
    Some(@join.Literal(_)) => return None
    _ => intrinsic
  }
  if bound > 2147483647L {
    None
  } else {
    Some(bound.to_int())
  }
}
