///|
/// Resumable comparison shared by the remaining independent analytic,
/// aggregation, Result ordering and structural kernels. Text charging and comparison each advance by one UTF-16 scalar or
/// code unit, so an equal long prefix never occupies a whole resume step.
priv struct BoundedRowComparison {
  mut left : Int32
  mut right : Int32
  mut terms : Int32
  mut term : Int32
  mut phase : Int32
  mut offset : Int32
  charge : BoundedTextCharge
  mut tree : BoundedRowComparisonContinuation
}

///|
/// Reuse the existing optional tree continuation's tag and payload slot. Text
/// and recursive complete-value comparisons never coexist in one term.
priv enum BoundedRowComparisonContinuation {
  NoRowComparison
  TreeRowComparison(BoundedCompleteTreeComparison)
}

///|
fn reset_bounded_row_comparison(cursor : BoundedRowComparison) -> Unit {
  if cursor.tree is TreeRowComparison(tree) {
    close_complete_tree_comparison(tree)
    cursor.tree = NoRowComparison
  }
  cursor.phase = -1
  cursor.offset = 0
  reset_bounded_text_charge(cursor.charge)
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

///|
fn bounded_row_comparison_step_with(
  cursor : BoundedRowComparison,
  orders : Array[ColumnOrder],
  control : ControlBudget,
  read_cell : (Int32, Int32) -> Value?,
  left_row : Int32,
  right_row : Int32,
  terms : Int32,
  presence~ : ((Int32, Int32) -> Result[Bool, OrderingIssue])? = None,
  complete_values~ : Bool = false,
  workspace~ : RowWorkspace? = None,
  positional_at~ : (Int32) -> Int32 = _ => 0,
) -> Result[Int32?, OrderingIssue] {
  if terms < 0 || terms > orders.length() {
    return Err(InvalidInput)
  }
  if cursor.phase == -1 {
    cursor.left = left_row
    cursor.right = right_row
    cursor.terms = terms
    cursor.term = 0
    cursor.phase = 0
    cursor.offset = 0
    reset_bounded_text_charge(cursor.charge)
  } else if cursor.left != left_row ||
    cursor.right != right_row ||
    cursor.terms != terms {
    return Err(InvalidInput)
  }
  if cursor.term == terms {
    reset_bounded_row_comparison(cursor)
    return Ok(Some(0))
  }
  let order = orders[cursor.term]
  if presence is Some(read_presence) {
    let left_present = match read_presence(left_row, order.column) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let right_present = match read_presence(right_row, order.column) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if !left_present || !right_present {
      if !spend_control(control, 1) {
        return Err(Limit)
      }
      // This private index order groups equal complete rows. It neither
      // fabricates a scalar nor grants authors permission to order by absence.
      if left_present != right_present {
        reset_bounded_row_comparison(cursor)
        return Ok(Some(if left_present { 1 } else { -1 }))
      }
      cursor.term += 1
      cursor.phase = 0
      cursor.offset = 0
      reset_bounded_text_charge(cursor.charge)
      return Ok(None)
    }
  }
  guard read_cell(left_row, order.column) is Some(left) &&
    read_cell(right_row, order.column) is Some(right) else {
    return Err(InvalidInput)
  }
  let positional_count = positional_at(cursor.term)
  if positional_count > 1 &&
    !(left is Captured(@admitted.Object(_)) &&
    right is Captured(@admitted.Object(_))) {
    return Err(InvalidInput)
  }
  if (complete_values || positional_count > 1) &&
    !(left is Text(_) && right is Text(_)) {
    // The private whole-row order uses the same complete-value domain as Set.
    // Recursive admitted values retain their cursor, roots and reservation
    // across merge and adjacent-row polls; this is not an authored sort key.
    if cursor.tree is NoRowComparison &&
      left is Captured(a) &&
      right is Captured(b) &&
      (match (a, b) {
        (@admitted.Array(_), @admitted.Array(_))
        | (@admitted.Object(_), @admitted.Object(_))
        | (@admitted.Vector(_), @admitted.Vector(_))
        | (@admitted.JsonData(_), @admitted.JsonData(_)) => true
        _ => false
      }) {
      guard workspace is Some(workspace) else { return Err(InvalidInput) }
      match
        start_complete_tree_comparison(
          a,
          b,
          control,
          workspace,
          positional_count~,
        ) {
        Ok(tree) => cursor.tree = TreeRowComparison(tree)
        Err(issue) => return Err(issue)
      }
    }
    let compared = match cursor.tree {
      TreeRowComparison(tree) => advance_complete_tree_comparison(tree, control)
      NoRowComparison =>
        compare_complete_value(left, right, control).map(value => Some(value))
    }
    let compared = match compared {
      Ok(None) => return Ok(None)
      Ok(Some(value)) => value
      Err(issue) => return Err(issue)
    }
    if cursor.tree is TreeRowComparison(tree) {
      close_complete_tree_comparison(tree)
      cursor.tree = NoRowComparison
    }
    if compared != 0 {
      reset_bounded_row_comparison(cursor)
      return Ok(Some(compared))
    }
    cursor.term += 1
    cursor.phase = 0
    cursor.offset = 0
    reset_bounded_text_charge(cursor.charge)
    return Ok(None)
  }
  match cursor.phase {
    0 => {
      if !spend_control(control, 1) {
        return Err(Limit)
      }
      cursor.phase = 1
      Ok(None)
    }
    1 => {
      match bounded_comparison_charge_text(left) {
        Err(issue) => return Err(issue)
        Ok(Some(value)) =>
          match advance_bounded_text_charge(cursor.charge, control, value) {
            Ok(false) => return Ok(None)
            Ok(true) => ()
            Err(issue) => return Err(issue)
          }
        Ok(None) =>
          match charge_comparison_operand(control, left) {
            Ok(_) => ()
            Err(ComparisonChargeLimit) => return Err(Limit)
            Err(ComparisonChargeInvalidOperand) =>
              return Err(Scalar(InvalidOperand))
          }
      }
      cursor.phase = 2
      cursor.offset = 0
      reset_bounded_text_charge(cursor.charge)
      Ok(None)
    }
    2 => {
      match bounded_comparison_charge_text(right) {
        Err(issue) => return Err(issue)
        Ok(Some(value)) =>
          match advance_bounded_text_charge(cursor.charge, control, value) {
            Ok(false) => return Ok(None)
            Ok(true) => ()
            Err(issue) => return Err(issue)
          }
        Ok(None) =>
          match charge_comparison_operand(control, right) {
            Ok(_) => ()
            Err(ComparisonChargeLimit) => return Err(Limit)
            Err(ComparisonChargeInvalidOperand) =>
              return Err(Scalar(InvalidOperand))
          }
      }
      cursor.phase = 3
      cursor.offset = 0
      reset_bounded_text_charge(cursor.charge)
      Ok(None)
    }
    3 => {
      let compared = match (left, right) {
        (Text(a), Text(b)) => {
          let (compared, offset) = bounded_utf16_comparison_step(
            a,
            b,
            cursor.offset,
          )
          cursor.offset = offset
          guard compared is Some(compared) else { return Ok(None) }
          compared
        }
        (Null, Null) => 0
        (Null, _) => if order.nulls_first { -1 } else { 1 }
        (_, Null) => if order.nulls_first { 1 } else { -1 }
        _ =>
          match compare(left, right) {
            Ok(value) => value
            Err(issue) => return Err(Scalar(issue))
          }
      }
      let compared = if left is Null || right is Null || !order.descending {
        compared
      } else {
        -compared
      }
      if compared != 0 {
        reset_bounded_row_comparison(cursor)
        Ok(Some(compared))
      } else {
        cursor.term += 1
        cursor.phase = 0
        cursor.offset = 0
        reset_bounded_text_charge(cursor.charge)
        Ok(None)
      }
    }
    _ => Err(InvalidInput)
  }
}
