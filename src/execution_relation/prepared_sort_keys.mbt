///|
priv struct PreparedSortKeys {
  keys : FixedArray[Value?]
  width : Int32
  count : Int32
  slots : Int32
  passes : Int64
  mut filled : Int32
  mut total_units : Int64
  mut max_units : Int64
}

///|
fn sort_merge_levels(count : Int32) -> Int64 {
  let mut size = count
  let mut levels = 0L
  while size > 1 {
    size = size / 2 + size % 2
    levels += 1L
  }
  levels
}

///|
fn prepare_sort_keys(
  workspace : RowWorkspace,
  count : Int32,
  width : Int32,
  passes : Int64,
) -> PreparedSortKeys? {
  guard count >= 0 && width >= 0 && passes > 0L else { return None }
  // One array entry and at most one captured scalar box per cell.
  let cells = count.to_int64() * width.to_int64()
  let slots = if cells == 0L { 0L } else { 1L + 2L * cells }
  guard slots <= 2147483647L && reserve_slots(workspace, slots.to_int()) else {
    return None
  }
  Some({
    keys: FixedArray::make(cells.to_int(), None),
    width,
    count,
    slots: slots.to_int(),
    passes,
    filled: 0,
    total_units: 0L,
    max_units: 0L,
  })
}

///|
fn release_sort_keys(workspace : RowWorkspace, keys : PreparedSortKeys) -> Unit {
  release_slots(workspace, keys.slots)
}

///|
fn prepared_sort_cell(
  keys : PreparedSortKeys,
  row : Int32,
  term : Int32,
) -> Value {
  keys.keys[row * keys.width + term].unwrap()
}

///|
fn prepared_text_units(text : String, remaining : Int64) -> Int64 {
  if remaining < 1L {
    return 1L
  }
  match @scalar.admit_utf8_length(text, (remaining - 1L).to_int()) {
    Ok(bytes) => 1L + bytes.to_int64()
    Err(_) => remaining + 1L
  }
}

///|
fn prepared_admitted_units(
  value : @admitted.Value,
  remaining : Int64,
  frames : Int32,
) -> Int64 {
  if remaining < 1L {
    return 1L
  }
  match value {
    @admitted.Text(text) | @admitted.Date(text) | @admitted.Timestamp(text) =>
      prepared_text_units(text, remaining)
    @admitted.Decimal(decimal) =>
      prepared_text_units(decimal.coefficient, remaining)
    @admitted.Reference(reference) =>
      1L + @admitted.reference_identity_cid(reference).length().to_int64()
    @admitted.Binary(bytes) =>
      1L + @admitted.bytes_wire_text(bytes).length().to_int64()
    @admitted.Vector(items) => 1L + @admitted.element_count(items).to_int64()
    @admitted.JsonData(child) =>
      if frames <= 0 {
        remaining + 1L
      } else {
        1L + prepared_admitted_units(child, remaining - 1L, frames - 1)
      }
    @admitted.Array(items) => {
      if frames <= 0 {
        return remaining + 1L
      }
      let mut units = 1L
      for index in 0..<@admitted.element_count(items) {
        units += prepared_admitted_units(
          @admitted.element_at(items, index).unwrap(),
          remaining - units,
          frames - 1,
        )
        if units > remaining {
          break
        }
      }
      units
    }
    @admitted.Object(items) => {
      if frames <= 0 {
        return remaining + 1L
      }
      let mut units = 1L
      for index in 0..<@admitted.element_count(items) {
        let (name, child) = @admitted.element_at(items, index).unwrap()
        units += prepared_text_units(name, remaining - units)
        units += prepared_admitted_units(child, remaining - units, frames - 1)
        if units > remaining {
          break
        }
      }
      units
    }
    _ => 1L
  }
}

///|
fn collect_sort_keys(
  keys : PreparedSortKeys,
  control : ControlBudget,
  quantum : Int32,
  read : (Int32, Int32) -> Result[Value?, RowIssue],
) -> Result[Int32, RowIssue] {
  let mut used = 0
  while used < quantum && keys.filled < keys.count {
    let offset = keys.filled * keys.width
    let allowance = control.remaining.to_int64() / keys.passes
    let mut units = 1L
    for term in 0..<keys.width {
      let value = match read(keys.filled, term) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      units += match value {
        Some(Text(text)) => prepared_text_units(text, allowance - units)
        Some(Captured(value)) =>
          prepared_admitted_units(value, allowance - units, control.max_frames)
        _ => 1L
      }
      if units > allowance {
        return Err(RowLimit)
      }
      keys.keys[offset + term] = value
    }
    if units > allowance ||
      !spend_control(control, (units * keys.passes).to_int()) {
      return Err(RowLimit)
    }
    keys.filled += 1
    keys.total_units += units
    keys.max_units = Int64::max(keys.max_units, units)
    used += 1
  }
  Ok(used)
}

///|
/// The owning operation checks input provenance around key preparation and
/// sort. These internal reads use the immutable admitted backing it retains.
fn prepared_producer_cell(
  read : ProducerRead,
  row : Int32,
  column : Int32,
) -> Value? {
  guard read.bound.output.table is Some(table) &&
    read.columns.get(column) is Some(source) else {
    return None
  }
  completed_table_cell(table, row, source)
}

///|
fn prepared_binding_cell(
  input : BoundedBindingInput,
  row : Int32,
  column : Int32,
) -> Value? {
  match input {
    CompletedBindingInput(read) => prepared_producer_cell(read, row, column)
    SuppliedBindingInput(read) =>
      captured_cell(read.rows, row, column).map(capture)
  }
}

///|
fn prepared_binding_presence(
  input : BoundedBindingInput,
  row : Int32,
  column : Int32,
) -> Result[Value?, RowIssue] {
  let cell = match input {
    CompletedBindingInput(read) => {
      guard read.columns.get(column) is Some(source) else {
        return Err(InvalidRows)
      }
      completed_table_presence_cell(read.bound.output.table, row, source)
    }
    SuppliedBindingInput(read) => captured_presence_cell(read.rows, row, column)
  }
  match cell {
    Ok(Absent) => Ok(None)
    Ok(Present(value)) => Ok(Some(capture(value)))
    Err(_) => Err(InvalidRows)
  }
}

///|
fn compare_prepared_scalar(
  a : Value,
  b : Value,
  descending : Bool,
  nulls_first : Bool,
) -> Result[Int32, RowIssue] {
  let order = match (a, b) {
    (Null, Null) => return Ok(0)
    (Null, _) => return Ok(if nulls_first { -1 } else { 1 })
    (_, Null) => return Ok(if nulls_first { 1 } else { -1 })
    (Number(x), Number(y)) =>
      if x.is_nan() || y.is_nan() || x.is_inf() || y.is_inf() {
        return Err(Comparison(InvalidOperand))
      } else if x < y {
        -1
      } else if x > y {
        1
      } else {
        0
      }
    (Text(x), Text(y)) => @canonical.compare_utf16(x, y)
    _ =>
      match compare(a, b) {
        Ok(order) => order
        Err(issue) => return Err(Comparison(issue))
      }
  }
  Ok(if descending { -order } else { order })
}

///|
fn compare_prepared_sort_keys(
  left : PreparedSortKeys,
  left_row : Int32,
  right : PreparedSortKeys,
  right_row : Int32,
  orders : Array[ColumnOrder],
  terms : Int32,
  offset~ : Int32 = 0,
  positional~ : Array[Array[Int32]?]? = None,
) -> Result[Int32, RowIssue] {
  for term in 0..<terms {
    let order = orders[term]
    let a = prepared_sort_cell(left, left_row, offset + term)
    let b = prepared_sort_cell(right, right_row, offset + term)
    let compared = match positional.bind(terms => terms.get(term)) {
      Some(Some(members)) => compare_prepared_positional(a, b, members)
      _ => compare_prepared_scalar(a, b, order.descending, order.nulls_first)
    }
    match compared {
      Ok(0) => ()
      decided => return decided
    }
  }
  Ok(0)
}

///|
fn start_prepared_index_sort(
  control : @bounded.Control,
  workspace : RowWorkspace,
  count : Int32,
  compare : (Int32, Int32) -> Result[Int32, RowIssue],
) -> BoundedIndexSort? {
  guard count >= 0 &&
    count <= (workspace.limit - workspace.live) / 2 &&
    reserve_slots(workspace, count * 2) else {
    return None
  }
  start_bounded_index_sort(control, count, compare)
}

///|
fn compare_prepared_complete(
  left : Value,
  right : Value,
) -> Result[Int32, RowIssue] {
  match (left, right) {
    (Null, Null) => Ok(0)
    (Number(_), Number(_)) | (Boolean(_), Boolean(_)) | (Text(_), Text(_)) =>
      compare_prepared_scalar(left, right, false, true)
    (Captured(a), Captured(b)) => compare_prepared_admitted(a, b)
    _ => Ok(Int32::compare(value_rank(left), value_rank(right)))
  }
}

///|
fn compare_prepared_admitted(
  left : @admitted.Value,
  right : @admitted.Value,
) -> Result[Int32, RowIssue] {
  match (left, right) {
    (@admitted.JsonData(a), @admitted.JsonData(b)) =>
      compare_prepared_admitted(a, b)
    (@admitted.Array(a), @admitted.Array(b)) => {
      let left_count = @admitted.element_count(a)
      let right_count = @admitted.element_count(b)
      for index in 0..<Int32::min(left_count, right_count) {
        match
          compare_prepared_admitted(
            @admitted.element_at(a, index).unwrap(),
            @admitted.element_at(b, index).unwrap(),
          ) {
          Ok(0) => ()
          decided => return decided
        }
      }
      Ok(Int32::compare(left_count, right_count))
    }
    (@admitted.Object(a), @admitted.Object(b)) => {
      let left_count = @admitted.element_count(a)
      let right_count = @admitted.element_count(b)
      for index in 0..<Int32::min(left_count, right_count) {
        let (an, av) = @admitted.element_at(a, index).unwrap()
        let (bn, bv) = @admitted.element_at(b, index).unwrap()
        let order = @canonical.compare_utf16(an, bn)
        if order != 0 {
          return Ok(order)
        }
        match compare_prepared_admitted(av, bv) {
          Ok(0) => ()
          decided => return decided
        }
      }
      Ok(Int32::compare(left_count, right_count))
    }
    (@admitted.Vector(a), @admitted.Vector(b)) => {
      let left_count = @admitted.element_count(a)
      let right_count = @admitted.element_count(b)
      for index in 0..<Int32::min(left_count, right_count) {
        let first = @admitted.element_at(a, index).unwrap()
        let second = @admitted.element_at(b, index).unwrap()
        if first < second {
          return Ok(-1)
        }
        if first > second {
          return Ok(1)
        }
      }
      Ok(Int32::compare(left_count, right_count))
    }
    (@admitted.Binary(a), @admitted.Binary(b)) =>
      Ok(
        @canonical.compare_utf16(
          @admitted.bytes_wire_text(a),
          @admitted.bytes_wire_text(b),
        ),
      )
    (@admitted.Null, @admitted.Null) => Ok(0)
    _ =>
      if admitted_rank(left) == admitted_rank(right) {
        compare_prepared_scalar(capture(left), capture(right), false, true)
      } else {
        Ok(Int32::compare(admitted_rank(left), admitted_rank(right)))
      }
  }
}

///|
fn require_prepared_cell(value : Value?) -> Result[Value?, RowIssue] {
  match value {
    Some(_) => Ok(value)
    None => Err(InvalidRows)
  }
}

///|
fn compare_prepared_positional(
  left : Value,
  right : Value,
  members : Array[Int32],
) -> Result[Int32, RowIssue] {
  guard left is Captured(@admitted.Object(a)) &&
    right is Captured(@admitted.Object(b)) &&
    @admitted.element_count(a) == members.length() &&
    @admitted.element_count(b) == members.length() else {
    return Err(InvalidRows)
  }
  for index in members {
    let (_, av) = @admitted.element_at(a, index).unwrap()
    let (_, bv) = @admitted.element_at(b, index).unwrap()
    match compare_prepared_admitted(av, bv) {
      Ok(0) => ()
      decided => return decided
    }
  }
  Ok(0)
}

///|
fn prepared_ordering_issue(issue : RowIssue) -> OrderingIssue {
  match issue {
    RowLimit => Limit
    Comparison(issue) => Scalar(issue)
    _ => InvalidInput
  }
}

///|
fn charge_prepared_key(
  control : ControlBudget,
  value : Value,
  passes : Int64,
) -> Bool {
  let allowance = control.remaining.to_int64() / passes
  let units = match value {
    Text(text) => prepared_text_units(text, allowance)
    Captured(value) =>
      prepared_admitted_units(value, allowance, control.max_frames)
    _ => 1L
  }
  units <= allowance && spend_control(control, (units * passes).to_int())
}

///|
fn compare_prepared_complete_rows(
  left : PreparedSortKeys,
  left_row : Int32,
  right : PreparedSortKeys,
  right_row : Int32,
  terms : Int32,
) -> Result[Int32, RowIssue] {
  for term in 0..<terms {
    match
      compare_prepared_complete(
        prepared_sort_cell(left, left_row, term),
        prepared_sort_cell(right, right_row, term),
      ) {
      Ok(0) => ()
      decided => return decided
    }
  }
  Ok(0)
}

///|
fn compare_prepared_adjacent(
  keys : PreparedSortKeys?,
  left : Int32,
  right : Int32,
  orders : Array[ColumnOrder],
  offset~ : Int32 = 0,
) -> Result[Int32, RowIssue] {
  if orders.is_empty() {
    return Ok(0)
  }
  guard keys is Some(keys) else { return Err(InvalidRows) }
  compare_prepared_sort_keys(
    keys,
    left,
    keys,
    right,
    orders,
    orders.length(),
    offset~,
  )
}

///|
fn prepared_positional_members(count : Int32) -> Array[Int32] {
  let members = Array::make(count, 0)
  let mut position = 1
  for index in 1..<count {
    members[position] = index
    if position <= (count - 1) / 10 {
      position *= 10
    } else {
      while position % 10 == 9 || position == count - 1 {
        position /= 10
      }
      position += 1
    }
  }
  members
}

///|
fn validate_prepared_sort_cell(
  value : Value?,
  members : Array[Int32]?,
) -> Result[Value?, RowIssue] {
  if members is Some(members) {
    guard value is Some(Captured(@admitted.Object(fields))) &&
      @admitted.element_count(fields) == members.length() else {
      return Err(InvalidRows)
    }
    for index, position in members {
      let (name, item) = @admitted.element_at(fields, position).unwrap()
      if name != index.to_string() || item is @admitted.Null {
        return Err(InvalidRows)
      }
    }
  }
  require_prepared_cell(value)
}
