///|
priv enum BoundedIndexSortPhase {
  Initialize
  PrepareRun
  MergeRun
  Terminal
}

///|
priv struct BoundedIndexSortState {
  count : Int32
  compare : (Int32, Int32) -> Result[Int32?, RowIssue]
  before_step : (() -> Bool)?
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
        state.source.push(state.source.length())
        state.target.push(0)
        used += 1
        progress += 1
      }
      PrepareRun => {
        if state.width >= state.count {
          state.phase = Terminal
          return @bounded.Complete(state.source, progress, used)
        }
        if state.start >= state.count {
          let previous = state.source
          state.source = state.target
          state.target = previous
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
            (state.compare)(state.source[state.left], state.source[state.right]) {
            Ok(Some(value)) => value <= 0
            Ok(None) => {
              used += 1
              progress += 1
              continue
            }
            Err(issue) => return @bounded.Failed(issue, progress, used + 1)
          }
        }
        if choose_left {
          state.target[state.output] = state.source[state.left]
          state.left += 1
        } else {
          state.target[state.output] = state.source[state.right]
          state.right += 1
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
) -> BoundedIndexSort? {
  if count < 0 {
    return None
  }
  let state : BoundedIndexSortState = {
    count,
    compare,
    before_step,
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
