///|
/// Resolve up to two numeric sort terms into physical source columns once.
/// The sealed table stays with the original ProducerRead throughout the sort.
fn prepare_borrowed_numeric_sort_reader(
  state : BoundedBindingRowsState,
  count : Int32,
) -> Result[((Int32, Int32) -> Double?, NumericSortEntries)?, RowIssue] {
  guard state.input is CompletedBindingInput(read) &&
    !read.bound.output.completion.readmitted &&
    read.bound.output.table is Some(table) &&
    state.sort_orders.length() <= 2 &&
    state.sort_orders.length() > 0 else {
    return Ok(None)
  }
  let schema = producer_read_schema(read)
  for order in state.sort_orders {
    guard @schema.field_at(schema, order.column) is Some(field) &&
      field.presence is @schema.Required &&
      field.contract.shape is @contract.Number &&
      !@contract.contract_nullable(field.contract) else {
      return Ok(None)
    }
  }
  let first = read.columns[state.sort_orders[0].column]
  let second = if state.sort_orders.length() == 2 {
    read.columns[state.sort_orders[1].column]
  } else {
    first
  }
  let key = match table {
    AdmittedTable(table) =>
      fn(row, column) {
        match table.rows[row][column] {
          @admitted.Number(number) => Some(number)
          _ => None
        }
      }
    NumberTable(table) =>
      fn(row, column) {
        let index = match table.selection {
          Some(indices) => indices[row]
          None => row
        }
        let buffer = table.columns[column]
        if buffer.valid[index] == b'\x00' {
          None
        } else {
          Some(buffer.values[index])
        }
      }
    RowTable(table) =>
      fn(row, column) {
        match table.rows[row][column] {
          Number(number) => Some(number)
          _ => None
        }
      }
    ColumnTable(table) =>
      fn(row, column) {
        let index = match table.selection {
          Some(indices) => indices[row]
          None => row
        }
        match table.columns[column][index] {
          Number(number) => Some(number)
          _ => None
        }
      }
    PresenceTable(_) => return Ok(None)
  }
  let entries = match
    reserve_numeric_sort_entries(
      state.workspace,
      count,
      state.sort_orders.length(),
    ) {
    Ok(Some(entries)) => entries
    Ok(None) => return Ok(None)
    Err(issue) => return Err(issue)
  }
  let read_key = (row, term) => {
    // Preserve the availability check on every operand, including cache hits.
    // Missing operands still fail at the comparison that first needs them.
    if !producer_read_available(read) {
      return None
    }
    let entry = entries.rows[row]
    if term == 0 {
      if entry.first is None {
        entry.first = key(row, first)
      }
      entry.first
    } else {
      if entry.second is None {
        entry.second = key(row, second)
      }
      entry.second
    }
  }
  Ok(Some((read_key, entries)))
}

///|
/// Keep the merge's original control debit and cancellation quantum. The
/// numeric charge steps do not need to read operands.
fn compare_borrowed_numeric_sort_keys(
  read_key : (Int32, Int32) -> Double?,
  cursor : BoundedRowComparison,
  orders : Array[ColumnOrder],
  budget : ControlBudget,
  left : Int32,
  right : Int32,
) -> Result[Int32?, RowIssue] {
  if cursor.phase == -1 {
    cursor.term = 0
    cursor.phase = 0
  }
  let term = cursor.term
  if term == orders.length() {
    reset_bounded_row_comparison(cursor)
    return Ok(Some(0))
  }
  match cursor.phase {
    0 => {
      if !spend_control(budget, 1) {
        return Err(RowLimit)
      }
      cursor.phase = 1
      pending_binding_sort_comparison
    }
    1 | 2 => {
      cursor.phase += 1
      pending_binding_sort_comparison
    }
    _ => {
      guard read_key(left, term) is Some(a) && read_key(right, term) is Some(b) else {
        return Err(InvalidRows)
      }
      if a.is_nan() || b.is_nan() || a.is_inf() || b.is_inf() {
        return Err(Comparison(InvalidOperand))
      }
      if a == b {
        cursor.term += 1
        cursor.phase = 0
        return pending_binding_sort_comparison
      }
      let order = if a < b { -1 } else { 1 }
      reset_bounded_row_comparison(cursor)
      Ok(Some(if orders[term].descending { -order } else { order }))
    }
  }
}
