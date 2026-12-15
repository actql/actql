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
) -> Int32? {
  let count = inputs.length()
  guard count == node.input_targets.length() &&
    collect_node_cardinality_inputs(count, index => inputs.get(index))
    is Some(bounds) else {
    return None
  }
  node_row_count_bound_from_inputs(node, bounds)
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
      )
    CrossJoinRows(join) =>
      intrinsic_join_row_bound(
        @join.Inner,
        @join.cross_output_guard(join),
        inputs,
      )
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
      let total = inputs.first.to_int64() * per_row
      if total > 2147483647L {
        None
      } else {
        Some(total.to_int())
      }
    }
    Derive(_)
    | Where(_)
    | Select(_)
    | Limit(_)
    | TopK(_)
    | TopKBy(_)
    | Distinct(_)
    | Dedupe(_)
    | Sort(_)
    | AssertRows(_) => if inputs.count == 1 { Some(inputs.first) } else { None }
    CountGroup(_) =>
      if inputs.count == 1 {
        Some(Int32::max(1, inputs.first))
      } else {
        None
      }
    AppendRows(_) =>
      if inputs.total > 2147483647L {
        None
      } else {
        Some(inputs.total.to_int())
      }
    _ => None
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
  let bounds : Array[Int32] = []
  let mut maximum = 0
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
      inputs.push(rows)
    }
    guard node_row_count_bound(node, inputs) is Some(rows) else { return None }
    bounds.push(rows)
    maximum = Int32::max(maximum, rows)
    if target_step == Some(index) {
      return Some((rows, max_work - remaining))
    }
  }
  Some((maximum, max_work - remaining))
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
// Successful equijoin output cannot exceed every possible matching pair plus
// the relevant unmatched side. These are bounds, not uniqueness assumptions.
// Parameter guards can only reduce successful output, so need not be resolved.
fn intrinsic_join_row_bound(
  kind : @join.Kind,
  output_guard : @join.Guard?,
  inputs : NodeCardinalityInputs,
) -> Int32? {
  if inputs.count != 2 {
    return None
  }
  let left = inputs.first.to_int64()
  let right = inputs.second.to_int64()
  let intrinsic = match kind {
    @join.Inner => left * right
    @join.Left => left * Int64::max(1L, right)
    @join.Right => Int64::max(1L, left) * right
    @join.Semi | @join.Anti => left
    // Full Join execution remains outside this specialization's supported
    // route; retain only its existing checked literal guard proof.
    @join.Full => return declared_join_row_bound(output_guard, 2)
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
