///|
pub(all) enum NativeRootGuardIssue {
  InvalidLimit
  UnsupportedCeiling
}

///|
/// A static eligibility witness for the byte limits of the comparison's
/// operands and predicate result. Metadata and returned rows are admitted
/// separately. No source row is read to create this witness.
struct NativeRootGuard {
  query : NativeQuery
  ceiling : Int32
  bound : Int32
}

///|
/// The compiler admits one eager primitive comparison, with no lazy branches
/// or arithmetic. Its root is true (4 bytes), false (5), or null (4). A bound
/// NULL RHS makes the comparison root NULL for every admitted input value.
/// Measure the bound right operand once in its canonical wire representation.
/// The left field may be evaluated even when its row never reaches admission.
/// Prove its bound from the checked domain before selecting this realization.
/// A ceiling violation makes only this native realization ineligible.
pub fn prepare_native_root_guard(
  query : NativeQuery,
  max_value_bytes : Int32,
) -> Result[NativeRootGuard, NativeRootGuardIssue] {
  if max_value_bytes < 0 {
    return Err(InvalidLimit)
  }
  let null_rhs = match query.parameter.value {
    Null | Admitted(@admitted.Null) => true
    _ => false
  }
  let bound = if query.predicate_field is None || null_rhs { 4 } else { 5 }
  if max_value_bytes < bound {
    return Err(UnsupportedCeiling)
  }
  try {
    let writer = @encode.measuring_writer(max_value_bytes, 1, 1)
    emit_parameter_wire_value(query.parameter.value, writer)
    @encode.finish_measurement_usage(writer) |> ignore
  } catch {
    _ => return Err(UnsupportedCeiling)
  }
  if query.predicate_field is Some((_, contract)) {
    // Nullable scalar domains also contain "null", which fits both bounds.
    let field_bound = match contract.shape {
      @contract.Number => @encode.canonical_number_wire_byte_bound()
      @contract.Boolean => "false".length()
      _ => return Err(UnsupportedCeiling)
    }
    if field_bound > max_value_bytes {
      return Err(UnsupportedCeiling)
    }
  }
  Ok({ query, ceiling: max_value_bytes, bound, })
}

///|
pub fn native_root_guard_matches(
  witness : NativeRootGuard,
  query : NativeQuery,
  max_value_bytes : Int32,
) -> Bool {
  physical_equal(witness.query, query) && witness.ceiling == max_value_bytes
}

///|
pub fn native_root_guard_bound(witness : NativeRootGuard) -> Int32 {
  witness.bound
}
