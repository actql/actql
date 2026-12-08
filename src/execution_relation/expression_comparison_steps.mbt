///|
/// Advance the shared canonical UTF-16 order by at most one code unit. The
/// caller owns the charged operands and offset; no substring is constructed.
fn bounded_utf16_comparison_step(
  left : String,
  right : String,
  offset : Int32,
) -> (Int32?, Int32) {
  if offset < left.length() && offset < right.length() {
    let a = left[offset]
    let b = right[offset]
    if a == b {
      return (None, offset + 1)
    }
    return (Some(if a < b { -1 } else { 1 }), offset)
  }
  (Some(Int32::compare(left.length(), right.length())), offset)
}

///|
/// Resume the existing scalar comparison. Its caller owns operand roots and
/// cursor reservations; suspending neither consumes operands again nor adds
/// semantic work. Operand byte charges cover the subsequent UTF-16 scan.
fn advance_binary_comparison(
  state : BinaryComparisonState,
  budget : ControlBudget,
) -> Result[Value?, EvalIssue] {
  if state.phase < 2 {
    let operand = if state.phase == 0 { state.left } else { state.right }
    match bounded_comparison_charge_text(operand) {
      Err(Scalar(issue)) =>
        return Err({ kind: Scalar(issue), expression: state.expression, })
      Err(_) =>
        return Err({ kind: ControlLimit, expression: state.expression, })
      Ok(Some(text)) =>
        match advance_bounded_text_charge(state.charge, budget, text) {
          Err(_) =>
            return Err({ kind: ControlLimit, expression: state.expression, })
          Ok(false) => return Ok(None)
          Ok(true) => ()
        }
      Ok(None) =>
        match charge_comparison_operand(budget, operand) {
          Err(ComparisonChargeLimit) =>
            return Err({ kind: ControlLimit, expression: state.expression, })
          Err(ComparisonChargeInvalidOperand) =>
            return Err({
              kind: Scalar(InvalidOperand),
              expression: state.expression,
            })
          Ok(_) => ()
        }
    }
    state.phase += 1
    reset_bounded_text_charge(state.charge)
    return Ok(None)
  }
  // Affix predicates retain the original strings. A poll compares at most
  // one UTF-16 unit, without slicing, normalization or a host string search.
  // Valid admitted scalar strings make exact unit matching equivalent to
  // exact codepoint prefix/suffix matching. Operand byte charges above cover
  // this scan, and the existing frame retains both roots until completion.
  if (state.op == @lower.StartsWith || state.op == @lower.EndsWith) &&
    state.left is Text(left) &&
    state.right is Text(right) {
    if right.length() > left.length() {
      return Ok(Some(Boolean(false)))
    }
    if state.offset == right.length() {
      return Ok(Some(Boolean(true)))
    }
    let start = if state.op == @lower.EndsWith {
      left.length() - right.length()
    } else {
      0
    }
    if left[start + state.offset] != right[state.offset] {
      return Ok(Some(Boolean(false)))
    }
    state.offset += 1
    return Ok(None)
  }
  let comparison_operator = match state.op {
    Add
    | Subtract
    | Multiply
    | Divide
    | SafeDivide
    | SafeAdd
    | SafeSubtract
    | SafeMultiply
    | Modulo
    | ExactModulo
    | IntegerDivide
    | Pow
    | Atan2
    | Log
    | In
    | NotIn
    | RoundAt
    | TruncAt
    | TrimSet
    | LTrimSet
    | RTrimSet
    | Strpos
    | StartsWith
    | EndsWith
    | Contains
    | Like => false
    _ => true
  }
  let result = if comparison_operator &&
    state.left is Text(left) &&
    state.right is Text(right) {
    let (compared, offset) = bounded_utf16_comparison_step(
      left,
      right,
      state.offset,
    )
    state.offset = offset
    guard compared is Some(compared) else { return Ok(None) }
    binary_comparison_result(state.op, state.left, compared)
  } else {
    binary(state.op, state.left, state.right)
  }
  match result {
    Ok(value) => Ok(Some(value))
    Err(issue) => Err({ kind: Scalar(issue), expression: state.expression, })
  }
}

///|
fn bounded_comparison_charge_text(
  value : Value,
) -> Result[String?, OrderingIssue] {
  match value {
    Text(text) => Ok(Some(text))
    Captured(@admitted.Date(text)) | Captured(@admitted.Timestamp(text)) =>
      Ok(Some(text))
    Captured(@admitted.Decimal(decimal)) => Ok(Some(decimal.coefficient))
    // Admitted reference CIDs have a fixed canonical width. Use the existing
    // scalar operand charge, including its current-authorization check and
    // complete CID work debit, rather than reopening the operand per byte.
    Captured(@admitted.Reference(_)) => Ok(None)
    _ => Ok(None)
  }
}
