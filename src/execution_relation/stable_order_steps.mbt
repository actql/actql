///|
/// Stable merge of prepared keys. Keep the original row indices in ties.
priv struct StableOrderExecution[T] {
  table : T
  order : Array[ColumnOrder]
  control : ControlBudget
  workspace : RowWorkspace
  baseline : Int32
  count : Int32
  mut keys : PreparedSortKeys?
  extra_keys : Array[ColumnOrder]
  retain_keys : Bool
  positional : Array[Array[Int32]?]
  positional_at : (Int32) -> Int32
  mut phase : Int32
  mut cursor : Int32
  mut source : Array[Int32]
  mut target : Array[Int32]
  mut width : Int32
  mut start : Int32
  mut middle : Int32
  mut end : Int32
  mut left : Int32
  mut right : Int32
  mut output : Int32
  mut closed : Bool
}

///|
fn[T : IndexedRows] start_stable_order(
  table : T,
  order : Array[ColumnOrder],
  control : ControlBudget,
  workspace : RowWorkspace,
  positional_at~ : (Int32) -> Int32 = _ => 0,
  extra_keys~ : Array[ColumnOrder] = [],
  retain_keys~ : Bool = false,
) -> StableOrderExecution[T] {
  {
    table,
    order,
    control,
    workspace,
    positional_at,
    baseline: workspace.live,
    count: table.row_count(),
    keys: None,
    extra_keys,
    retain_keys,
    positional: [],
    phase: 0,
    cursor: 0,
    source: [],
    target: [],
    width: 1,
    start: 0,
    middle: 0,
    end: 0,
    left: 0,
    right: 0,
    output: 0,
    closed: false,
  }
}

///|
fn[T] close_stable_order(state : StableOrderExecution[T]) -> Unit {
  if state.closed {
    return
  }
  state.keys = None
  state.positional.clear()
  state.source = []
  state.target = []
  release_slots(state.workspace, state.workspace.live - state.baseline)
  state.closed = true
}

///|
fn[T : IndexedRows] advance_stable_order(
  state : StableOrderExecution[T],
) -> Result[Array[Int32]?, OrderingIssue] {
  if state.closed {
    return Err(InvalidInput)
  }
  let result = advance_stable_order_impl(state)
  if result is Err(_) {
    close_stable_order(state)
  }
  result
}

///|
fn[T : IndexedRows] advance_stable_order_impl(
  s : StableOrderExecution[T],
) -> Result[Array[Int32]?, OrderingIssue] {
  match s.phase {
    0 => {
      if s.control.remaining < 0 ||
        !workspace_healthy(s.workspace) ||
        s.count < 0 {
        return Err(InvalidInput)
      }
      if !reserve_slots(s.workspace, s.order.length()) {
        return Err(Limit)
      }
      s.phase = 1
    }
    1 =>
      if s.cursor < s.order.length() {
        if !spend_control(s.control, 1) {
          return Err(Limit)
        }
        let column = s.order[s.cursor].column
        if column < 0 || column >= s.table.column_count() {
          return Err(InvalidInput)
        }
        let positional = (s.positional_at)(s.cursor)
        if positional > 1 {
          if positional > 2147483645 ||
            !reserve_slots(s.workspace, positional + 2) {
            return Err(Limit)
          }
          s.positional.push(Some(prepared_positional_members(positional)))
        } else {
          s.positional.push(None)
        }
        s.cursor += 1
      } else {
        s.cursor = 0
        s.phase = 2
      }
    2 =>
      if s.cursor < s.count {
        if !spend_control(s.control, 1) {
          return Err(Limit)
        }
        if s.table.row_width(s.cursor) != s.table.column_count() {
          return Err(InvalidInput)
        }
        s.cursor += 1
      } else {
        if s.control.remaining < s.count || !reserve_slots(s.workspace, s.count) {
          return Err(Limit)
        }
        s.phase = 3
      }
    3 =>
      if s.source.length() < s.count {
        if !spend_control(s.control, 1) {
          return Err(Limit)
        }
        s.source.push(s.source.length())
      } else if s.count < 2 || (s.order.is_empty() && s.extra_keys.is_empty()) {
        s.phase = 7
      } else {
        let passes = Int64::max(sort_merge_levels(s.count), 1L) +
          (if s.retain_keys { 2L } else { 0L })
        guard prepare_sort_keys(
            s.workspace,
            s.count,
            s.order.length() + s.extra_keys.length(),
            passes,
          )
          is Some(keys) else {
          return Err(Limit)
        }
        s.keys = Some(keys)
        s.phase = 8
      }
    8 => {
      let keys = s.keys.unwrap()
      match
        collect_sort_keys(keys, s.control, 1, (row, term) => {
          let order = if term < s.order.length() {
            s.order[term]
          } else {
            s.extra_keys[term - s.order.length()]
          }
          if order.column < 0 || order.column >= s.table.column_count() {
            return Err(InvalidRows)
          }
          validate_prepared_sort_cell(
            Some(s.table.read_cell(row, order.column)),
            s.positional.get(term).unwrap_or(None),
          )
        }) {
        Err(issue) => return Err(prepared_ordering_issue(issue))
        Ok(_) => ()
      }
      if keys.filled == keys.count {
        if s.order.is_empty() {
          s.phase = 7
        } else {
          if !reserve_slots(s.workspace, s.count) {
            return Err(Limit)
          }
          s.phase = 4
        }
      }
    }
    4 =>
      if s.target.length() < s.count {
        s.target.push(0)
      } else {
        s.phase = 5
      }
    5 =>
      if s.width >= s.count {
        s.phase = 7
      } else if s.start >= s.count {
        let previous = s.source
        s.source = s.target
        s.target = previous
        s.start = 0
        s.width = if s.width > s.count / 2 { s.count } else { s.width * 2 }
      } else {
        s.middle = s.start + Int32::min(s.width, s.count - s.start)
        s.end = s.middle + Int32::min(s.width, s.count - s.middle)
        s.left = s.start
        s.right = s.middle
        s.output = s.start
        s.phase = 6
      }
    6 => {
      if s.output == s.end {
        s.start = s.end
        s.phase = 5
        return Ok(None)
      }
      let choose_left = if s.left == s.middle {
        false
      } else if s.right == s.end {
        true
      } else {
        let keys = s.keys.unwrap()
        match
          compare_prepared_sort_keys(
            keys,
            s.source[s.left],
            keys,
            s.source[s.right],
            s.order,
            s.order.length(),
            positional=Some(s.positional),
          ) {
          Ok(value) => value <= 0
          Err(issue) => return Err(prepared_ordering_issue(issue))
        }
      }
      if choose_left {
        s.target[s.output] = s.source[s.left]
        s.left += 1
      } else {
        s.target[s.output] = s.source[s.right]
        s.right += 1
      }
      s.output += 1
    }
    7 => {
      let kept = if s.retain_keys && s.keys is Some(keys) {
        keys.slots
      } else {
        0
      }
      if kept == 0 {
        s.keys = None
      }
      s.positional.clear()
      release_slots(s.workspace, s.workspace.live - s.baseline - s.count - kept)
      s.target = []
      s.closed = true
      return Ok(Some(s.source))
    }
    _ => return Err(InvalidInput)
  }
  Ok(None)
}
