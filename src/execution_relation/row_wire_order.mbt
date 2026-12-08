///|
/// Immutable column spelling and source position for canonical row emission.
/// This is serialization metadata, never ownership or execution evidence.
struct RowWireOrder {
  columns : Array[(String, Int32)]
  work : Int32
}

///|
pub fn prepare_row_wire_order(
  names : Array[String],
  max_columns : Int32,
  max_work : Int32,
  work~ : ((Int32) -> Bool)? = None,
) -> Result[RowWireOrder, RowWireIssue] {
  if work is Some(spend) && !spend(1) {
    return Err(OrderLimit)
  }
  let cursor = match start_row_wire_order(names, max_columns, max_work) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let quantum = if work is Some(_) { 1 } else { 64 }
  while !cursor.done {
    if work is Some(spend) && !spend(1) {
      cancel_row_wire_order(cursor) |> ignore
      return Err(OrderLimit)
    }
    match advance_row_wire_order(cursor, quantum) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  finish_row_wire_order(cursor)
}

///|
/// Serialization metadata only. The caller keeps borrowed input names stable
/// until transfer or cancellation; the finished order owns its column entries.
struct RowWireOrderPreparation {
  mut names : Array[String]?
  width : Int32
  control : ControlBudget
  maximum_work : Int32
  mut columns : Array[(String, Int32)]
  mut sort : AggregateMergeSort[(String, Int32)]?
  mut index : Int32
  mut done : Bool
  mut closed : Bool
  mut advancing : Bool
  mut poll_work : Int32
}

///|
pub fn start_row_wire_order(
  names : Array[String],
  max_columns : Int32,
  max_work : Int32,
) -> Result[RowWireOrderPreparation, RowWireIssue] {
  if max_columns < 0 || max_work < 0 {
    return Err(InvalidLimits)
  }
  let width = names.length()
  if width > max_columns || width > max_work {
    return Err(OrderLimit)
  }
  Ok({
    names: Some(names),
    width,
    control: { remaining: max_work - width, max_frames: 0, },
    maximum_work: max_work,
    columns: [],
    sort: None,
    index: 0,
    done: false,
    closed: false,
    advancing: false,
    poll_work: 0,
  })
}

///|
pub fn cancel_row_wire_order(value : RowWireOrderPreparation) -> Bool {
  if value.closed {
    return false
  }
  value.closed = true
  value.names = None
  if value.sort is Some(sort) {
    close_aggregate_merge_sort(sort)
    value.sort = None
  }
  value.columns = []
  true
}

///|
fn row_wire_merge_comparisons(count : Int32) -> Int64 {
  let length = count.to_int64()
  let mut span = 1L
  let mut bound = 0L
  while span < length {
    let pair = 2L * span
    let tail = length % pair
    bound += length / pair * (pair - 1L)
    if tail > span {
      bound += tail - 1L
    }
    span = pair
  }
  bound
}

///|
fn advance_row_wire_order_frame(
  value : RowWireOrderPreparation,
  names : Array[String],
) -> Result[Unit, RowWireIssue] {
  if value.index < value.width {
    let name = names[value.index]
    let passes = sort_merge_levels(value.width).to_int()
    if passes > 0 {
      match @scalar.admit_utf8_length(name, value.control.remaining / passes) {
        Ok(bytes) if spend_control(value.control, bytes * passes) => ()
        _ => return Err(OrderLimit)
      }
    }
    value.columns.push((name, value.index))
    value.index += 1
  } else if value.width < 2 {
    value.done = true
  } else if value.sort is Some(sort) {
    match advance_aggregate_merge_sort(sort) {
      Err(RowLimit) => return Err(OrderLimit)
      Err(_) => return Err(InvalidLayout)
      Ok(None) => ()
      Ok(Some(columns)) => {
        value.columns = columns
        close_aggregate_merge_sort(sort)
        value.sort = None
        value.done = true
      }
    }
  } else {
    if !spend_control_bytes(
        value.control,
        row_wire_merge_comparisons(value.width),
      ) {
      return Err(OrderLimit)
    }
    value.sort = Some(
      start_aggregate_merge_sort(value.columns, (left, right) => {
        let order = @canonical.compare_utf16(left.0, right.0)
        if order == 0 {
          Err(InvalidRows)
        } else {
          Ok(order)
        }
      }),
    )
    value.columns = []
  }
  Ok(())
}

///|
pub fn advance_row_wire_order(
  value : RowWireOrderPreparation,
  quantum : Int32,
) -> Result[(Bool, Int32), RowWireIssue] {
  if value.closed || value.advancing || quantum <= 0 {
    return Err(InvalidLayout)
  }
  value.poll_work = 0
  guard value.names is Some(names) && names.length() == value.width else {
    cancel_row_wire_order(value) |> ignore
    return Err(InvalidLayout)
  }
  if value.done {
    return Ok((true, 0))
  }
  value.advancing = true
  let result = (fn() -> Result[(Bool, Int32), RowWireIssue] {
    for step in 0..<quantum {
      value.poll_work = step + 1
      match advance_row_wire_order_frame(value, names) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
      if value.done {
        return Ok((true, step + 1))
      }
    }
    Ok((false, quantum))
  })()
  value.advancing = false
  if result is Err(_) {
    cancel_row_wire_order(value) |> ignore
  }
  result
}

///|
pub fn finish_row_wire_order(
  value : RowWireOrderPreparation,
) -> Result[RowWireOrder, RowWireIssue] {
  if value.closed || value.advancing || !value.done {
    return Err(InvalidLayout)
  }
  let columns = value.columns
  value.columns = []
  value.names = None
  value.closed = true
  Ok({ columns, work: value.maximum_work - value.control.remaining, })
}

///|
pub fn row_wire_order_column(
  order : RowWireOrder,
  index : Int32,
) -> (String, Int32)? {
  order.columns.get(index)
}

///|
pub fn row_wire_order_work(order : RowWireOrder) -> Int32 {
  order.work
}
