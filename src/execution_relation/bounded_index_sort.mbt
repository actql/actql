///|
priv enum BoundedIndexSortPhase {
  Initialize
  PrepareRun
  MergeRun
  Terminal
}

///|
priv struct NumericSortEntry {
  mut index : Int32
  mut first : Double?
  mut second : Double?
}

///|
/// One reserved merge array uses entries that also hold the source row's keys.
/// A merge changes the index in an entry without moving that entry's keys.
priv struct NumericSortEntries {
  mut from_entries : Bool
  mut rows : Array[NumericSortEntry]
  workspace : RowWorkspace
  reserved_slots : Int32
}

///|
fn reserve_numeric_sort_entries(
  workspace : RowWorkspace,
  count : Int32,
  terms : Int32,
) -> Result[NumericSortEntries?, RowIssue] {
  // The caller owns both index buffers separately. Fund one retained entry
  // and up to one boxed key per term and row, plus the fixed cache objects.
  // If the structural ceiling only fits the original sort, use that sort.
  let fixed = 4
  guard count >= 2 && terms >= 1 && terms <= 2 && workspace.live >= 0 else {
    return Ok(None)
  }
  let available = workspace.limit - workspace.live
  let per_row = 1 + terms
  guard available >= fixed && count <= (available - fixed) / per_row else {
    return Ok(None)
  }
  let reserved_slots = fixed + count * per_row
  if !reserve_slots(workspace, reserved_slots) {
    return Err(RowLimit)
  }
  // Start on the side that leaves the final permutation in the Int32 array.
  let mut width = count - 1
  let mut from_entries = false
  while width > 0 {
    from_entries = !from_entries
    width = width >> 1
  }
  Ok(Some({ from_entries, rows: [], workspace, reserved_slots, }))
}

///|
priv struct BoundedIndexSortState {
  count : Int32
  compare : (Int32, Int32) -> Result[Int32?, RowIssue]
  before_step : (() -> Bool)?
  numeric_entries : NumericSortEntries?
  mut phase : BoundedIndexSortPhase
  mut source : Array[Int32]
  mut target : Array[Int32]
  mut width : Int32
  mut start : Int32
  mut middle : Int32
  mut end : Int32
  mut left : Int32
  mut right : Int32
  mut output : Int32
}

///|
priv struct BoundedIndexSort {
  session : @bounded.Session[BoundedIndexSortState, Array[Int32], RowIssue]
  mut token : @bounded.Token?
  mut reported_work : Int64
}

///|
priv enum BoundedIndexSortPoll {
  BoundedIndexSortContinue
  BoundedIndexSortComplete(Array[Int32])
  BoundedIndexSortFailed(RowIssue)
  BoundedIndexSortStopped(@bounded.StopReason)
}

///|
fn bounded_sort_source_index(
  state : BoundedIndexSortState,
  slot : Int32,
) -> Int32 {
  match state.numeric_entries {
    Some(entries) if entries.from_entries => entries.rows[slot].index
    _ => state.source[slot]
  }
}

///|
fn bounded_index_sort_step(
  state : BoundedIndexSortState,
  quantum : Int32,
  reader : @bounded.Reader,
) -> @bounded.KernelStep[Array[Int32], RowIssue] {
  let mut used = 0
  let mut progress = 0
  let mut admitted_step = -1
  while used < quantum {
    if @bounded.stop_requested(reader) is Some(reason) {
      return @bounded.Stopped(reason, progress, used)
    }
    // Phase changes with no work remain part of the same logical step.
    // A larger resume must not pay twice or amortize the caller's budget.
    if state.before_step is Some(check) && admitted_step != used {
      if !check() {
        return @bounded.Failed(RowLimit, progress, used)
      }
      admitted_step = used
    }
    match state.phase {
      Initialize => {
        if state.source.length() == state.count {
          if state.count < 2 {
            state.phase = Terminal
            return @bounded.Complete(state.source, progress, used)
          }
          state.phase = PrepareRun
          continue
        }
        let row = state.source.length()
        state.source.push(row)
        match state.numeric_entries {
          Some(entries) =>
            entries.rows.push({ index: row, first: None, second: None, })
          None => state.target.push(0)
        }
        used += 1
        progress += 1
      }
      PrepareRun => {
        if state.width >= state.count {
          state.phase = Terminal
          return @bounded.Complete(state.source, progress, used)
        }
        if state.start >= state.count {
          match state.numeric_entries {
            Some(entries) => entries.from_entries = !entries.from_entries
            None => {
              let previous = state.source
              state.source = state.target
              state.target = previous
            }
          }
          state.start = 0
          if state.width > state.count / 2 {
            state.width = state.count
          } else {
            state.width *= 2
          }
          used += 1
          progress += 1
          continue
        }
        state.middle = state.start +
          Int32::min(state.width, state.count - state.start)
        state.end = state.middle +
          Int32::min(state.width, state.count - state.middle)
        state.left = state.start
        state.right = state.middle
        state.output = state.start
        state.phase = MergeRun
        used += 1
      }
      MergeRun => {
        if state.output == state.end {
          state.start = state.end
          state.phase = PrepareRun
          continue
        }
        let choose_left = if state.left == state.middle {
          false
        } else if state.right == state.end {
          true
        } else {
          match
            (state.compare)(
              bounded_sort_source_index(state, state.left),
              bounded_sort_source_index(state, state.right),
            ) {
            Ok(Some(value)) => value <= 0
            Ok(None) => {
              used += 1
              progress += 1
              continue
            }
            Err(issue) => return @bounded.Failed(issue, progress, used + 1)
          }
        }
        let source_slot = if choose_left {
          let slot = state.left
          state.left += 1
          slot
        } else {
          let slot = state.right
          state.right += 1
          slot
        }
        let index = bounded_sort_source_index(state, source_slot)
        match state.numeric_entries {
          Some(entries) =>
            if entries.from_entries {
              state.source[state.output] = index
            } else {
              entries.rows[state.output].index = index
            }
          None => state.target[state.output] = index
        }
        state.output += 1
        used += 1
        progress += 1
      }
      Terminal => return @bounded.Failed(InvalidRows, progress, used)
    }
  }
  @bounded.Continue(progress, used)
}

///|
/// A comparison may consume one bounded step without deciding the pair.
/// The next advance retries that same pair; the callback owns its cursor.
fn start_bounded_index_sort_stepped(
  control : @bounded.Control,
  count : Int32,
  compare : (Int32, Int32) -> Result[Int32?, RowIssue],
  before_step~ : (() -> Bool)? = None,
  numeric_entries~ : NumericSortEntries? = None,
) -> BoundedIndexSort? {
  if count < 0 {
    return None
  }
  let state : BoundedIndexSortState = {
    count,
    compare,
    before_step,
    numeric_entries,
    phase: Initialize,
    source: [],
    target: [],
    width: 1,
    start: 0,
    middle: 0,
    end: 0,
    left: 0,
    right: 0,
    output: 0,
  }
  let (session, token) = @bounded.start(
    control,
    state,
    bounded_index_sort_step,
    value => {
      value.source = []
      value.target = []
      if value.numeric_entries is Some(entries) {
        entries.rows = []
        release_slots(entries.workspace, entries.reserved_slots)
      }
      true
    },
    _ => true,
  )
  Some({ session, token: Some(token), reported_work: 0L, })
}

///|
fn advance_bounded_index_sort(
  value : BoundedIndexSort,
  quantum : Int32,
) -> Result[BoundedIndexSortPoll, RowIssue] {
  guard value.token is Some(token) else { return Err(InvalidRows) }
  match @bounded.advance(value.session, token, quantum) {
    Err(_) => Err(InvalidRows)
    Ok(@bounded.ContinueWith(next, work~, ..)) => {
      value.token = Some(next)
      value.reported_work = work
      Ok(BoundedIndexSortContinue)
    }
    Ok(@bounded.Completed(indices, work~, ..)) => {
      value.token = None
      value.reported_work = work
      Ok(BoundedIndexSortComplete(indices))
    }
    Ok(@bounded.FailedWith(issue, work~, ..)) => {
      value.token = None
      value.reported_work = work
      Ok(BoundedIndexSortFailed(issue))
    }
    Ok(@bounded.StoppedWith(reason, work~, ..)) => {
      value.token = None
      value.reported_work = work
      Ok(BoundedIndexSortStopped(reason))
    }
  }
}

///|
fn cleanup_bounded_index_sort(value : BoundedIndexSort) -> Bool {
  @bounded.cleanup(value.session).unwrap_or(false)
}

///|
fn bounded_index_sort_stopped(value : BoundedIndexSort) -> Bool {
  @bounded.session_stopped(value.session)
}
