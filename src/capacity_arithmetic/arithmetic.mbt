///|
/// A nonnegative safe integer. This is numerical validation, not bound evidence.
#derive(Eq, Debug)
struct Value(Int64)

///|
#derive(Eq, Debug)
pub(all) enum Issue {
  InvalidValue
  Overflow
}

///|
pub fn read(value : Int64) -> Result[Value, Issue] {
  if value < 0L || value > 9007199254740991L {
    Err(InvalidValue)
  } else {
    Ok(Value(value))
  }
}

///|
pub fn value(bound : Value) -> Int64 {
  bound.0
}

///|
/// Reject overflow before addition; never round or saturate.
pub fn add(left : Value, right : Value) -> Result[Value, Issue] {
  if left.0 > 9007199254740991L - right.0 {
    Err(Overflow)
  } else {
    Ok(Value(left.0 + right.0))
  }
}

///|
/// Integer division makes the boundary independent of floating-point rounding.
pub fn multiply(left : Value, right : Value) -> Result[Value, Issue] {
  if right.0 != 0L && left.0 > 9007199254740991L / right.0 {
    Err(Overflow)
  } else {
    Ok(Value(left.0 * right.0))
  }
}

///|
/// Numeric minimum only: callers must retain both witnesses, even on equality.
pub fn minimum(left : Value, right : Value) -> Value {
  if left.0 < right.0 {
    left
  } else {
    right
  }
}

///|
/// An absent input bound can still be clamped by a validated maximum.
/// The returned number does not establish that the clamp was enforced.
pub fn clamp(input : Value?, maximum : Value) -> Value {
  match input {
    Some(input) => minimum(input, maximum)
    None => maximum
  }
}

///|
/// Select the next exact count for a positive growth under a signed bound.
/// Returns -1 on refusal. A valid successor is always strictly positive.
pub fn checked_bounded_capacity_growth(
  previous : Int64,
  added : Int64,
  maximum : Int64,
) -> Int64 {
  guard previous >= 0L &&
    added > 0L &&
    previous <= maximum &&
    added <= maximum - previous else {
    return -1L
  }
  previous + added
}
