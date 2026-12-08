///|
/// Select a MIN or MAX contributor after charging each admitted key once.
priv struct AggregateExtremum {
  values : Array[Value]
  minimum : Bool
  control : ControlBudget
  mut index : Int32
  mut selected : Value
  mut closed : Bool
}

///|
fn start_aggregate_extremum(
  values : Array[Value],
  minimum : Bool,
  control : ControlBudget,
) -> AggregateExtremum {
  {
    values,
    minimum,
    control,
    index: 0,
    selected: if values.is_empty() {
      Null
    } else {
      values[0]
    },
    closed: false,
  }
}

///|
fn close_aggregate_extremum(state : AggregateExtremum) -> Unit {
  state.closed = true
}

///|
fn advance_aggregate_extremum(
  state : AggregateExtremum,
) -> Result[Value?, RowIssue] {
  if state.closed {
    return Err(InvalidRows)
  }
  if state.values.length() < 2 || state.index >= state.values.length() {
    state.closed = true
    return Ok(Some(state.selected))
  }
  let candidate = state.values[state.index]
  if !charge_prepared_key(state.control, candidate, 1L) {
    close_aggregate_extremum(state)
    return Err(RowLimit)
  }
  if state.index == 0 {
    state.index += 1
    return Ok(None)
  }
  let comparison = match compare_prepared_complete(candidate, state.selected) {
    Ok(value) => value
    Err(issue) => {
      close_aggregate_extremum(state)
      return Err(issue)
    }
  }
  if (state.minimum && comparison < 0) || (!state.minimum && comparison > 0) {
    state.selected = state.values[state.index]
  }
  state.index += 1
  Ok(None)
}
