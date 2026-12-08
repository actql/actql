///|
/// Stable bottom-up merge over prepared keys. Each advance copies one
/// element or sets up a merge. Callers account for key work before comparing.
priv struct AggregateMergeSort[T] {
  compare : (T, T) -> Result[Int32, RowIssue]
  count : Int32
  mut source : Array[T]
  mut target : Array[T]
  mut input : Array[T]
  mut phase : Int32
  mut width : Int32
  mut start : Int32
  mut middle : Int32
  mut end : Int32
  mut left : Int32
  mut right : Int32
  mut closed : Bool
}

///|
fn[T] start_aggregate_merge_sort(
  items : Array[T],
  compare : (T, T) -> Result[Int32, RowIssue],
) -> AggregateMergeSort[T] {
  {
    compare,
    count: items.length(),
    source: [],
    target: [],
    input: items,
    phase: 0,
    width: 1,
    start: 0,
    middle: 0,
    end: 0,
    left: 0,
    right: 0,
    closed: false,
  }
}

///|
fn[T] close_aggregate_merge_sort(state : AggregateMergeSort[T]) -> Unit {
  state.source = []
  state.target = []
  state.input = []
  state.closed = true
}

///|
fn[T] advance_aggregate_merge_sort(
  state : AggregateMergeSort[T],
) -> Result[Array[T]?, RowIssue] {
  if state.closed {
    return Err(InvalidRows)
  }
  let result = advance_aggregate_merge_sort_impl(state)
  match result {
    Err(_) => close_aggregate_merge_sort(state)
    Ok(Some(_)) => state.closed = true
    Ok(None) => ()
  }
  result
}

///|
fn[T] advance_aggregate_merge_sort_impl(
  s : AggregateMergeSort[T],
) -> Result[Array[T]?, RowIssue] {
  match s.phase {
    // Copy the input one element per advance.
    0 => {
      if s.source.length() < s.count {
        s.source.push(s.input[s.source.length()])
        return Ok(None)
      }
      s.input = []
      s.phase = if s.count < 2 { 3 } else { 1 }
      Ok(None)
    }
    // Start the next run pair, or finish or swap a pass.
    1 => {
      if s.width >= s.count {
        s.phase = 3
      } else if s.start >= s.count {
        s.source = s.target
        s.target = []
        s.start = 0
        s.width = if s.width > s.count / 2 { s.count } else { s.width * 2 }
      } else {
        s.middle = s.start + Int32::min(s.width, s.count - s.start)
        s.end = s.middle + Int32::min(s.width, s.count - s.middle)
        s.left = s.start
        s.right = s.middle
        s.phase = 2
      }
      Ok(None)
    }
    // Merge one element of the current run pair.
    2 => {
      if s.left == s.middle && s.right == s.end {
        s.start = s.end
        s.phase = 1
        return Ok(None)
      }
      let take_left = if s.left == s.middle {
        false
      } else if s.right == s.end {
        true
      } else {
        match (s.compare)(s.source[s.left], s.source[s.right]) {
          Err(issue) => return Err(issue)
          Ok(order) => order <= 0
        }
      }
      if take_left {
        s.target.push(s.source[s.left])
        s.left += 1
      } else {
        s.target.push(s.source[s.right])
        s.right += 1
      }
      Ok(None)
    }
    _ => Ok(Some(s.source))
  }
}
