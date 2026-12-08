///|
priv enum BoundedJoinPairPhase {
  PrepareSide
  ValidateSide
  StartIndex
  BuildIndex
  CheckUnique
  BeginLeft
  SearchRight
  SearchRightEnd
  MatchRight
  FinishLeft
  UnmatchedRight
  Terminal
}

///|
/// Coordinates and indices remain private to the owning join session. Every
/// call advances at most one row, key, comparison cursor, or sort step.
priv struct BoundedJoinPairs {
  left : BoundedBindingInput
  right : BoundedBindingInput
  reversed : Bool
  profile : @lower.PreparedInnerJoin
  keys : Array[(Int32, Int32)]
  orders : Array[ColumnOrder]
  control : ControlBudget
  workspace : RowWorkspace
  engine : @bounded.Control
  mut left_keys : PreparedSortKeys?
  mut right_keys : PreparedSortKeys?
  mut work : Int32
  mut phase : BoundedJoinPairPhase
  mut on_left : Bool
  mut row : Int32
  left_nulls : Array[Bool]
  right_nulls : Array[Bool]
  right_matches : Array[Bool]
  mut sorter : BoundedIndexSort?
  mut index : Array[Int32]
  mut position : Int32
  mut representative : Int32?
  mut duplicate : (Int32, Int32)?
  mut left_row : Int32
  mut low : Int32
  mut high : Int32
  mut match_end : Int32
  mut matched : Bool
}

///|
priv enum BoundedJoinPairPoll {
  JoinPairContinue
  JoinPairReady(JoinPair)
  JoinPairsComplete
}

///|
fn bounded_join_side_keys(
  state : BoundedJoinPairs,
  on_left : Bool,
) -> PreparedSortKeys? {
  if on_left {
    state.left_keys
  } else {
    state.right_keys
  }
}

///|
fn bounded_join_pair_compare(
  state : BoundedJoinPairs,
  left : Int32,
  right : Int32,
) -> Result[Int32, RowIssue] {
  guard bounded_join_side_keys(state, left >= 0) is Some(a) &&
    bounded_join_side_keys(state, right >= 0) is Some(b) else {
    return Err(InvalidRows)
  }
  compare_prepared_sort_keys(
    a,
    if left >= 0 {
      left
    } else {
      -1 - left
    },
    b,
    if right >= 0 {
      right
    } else {
      -1 - right
    },
    state.orders,
    state.orders.length(),
  )
}

///|
fn bounded_join_requires_unique(state : BoundedJoinPairs) -> Bool {
  match @lower.inner_join_assertion(state.profile) {
    Some(OneToOne) => true
    Some(OneToMany) => state.on_left != state.reversed
    Some(ManyToOne) => state.on_left == state.reversed
    _ => false
  }
}

///|
fn bounded_join_begin_right(state : BoundedJoinPairs) -> Unit {
  release_slots(state.workspace, state.index.length())
  state.index = []
  state.on_left = false
  state.row = 0
  state.phase = PrepareSide
}

///|
fn advance_bounded_join_pairs(
  state : BoundedJoinPairs,
  quantum : Int32,
) -> Result[BoundedJoinPairPoll, RowIssue] {
  let mut used = 0
  while used < quantum {
    let poll = bounded_join_pair_step(state, quantum - used)
    used += state.work
    if !(poll is Ok(JoinPairContinue)) {
      state.work = used
      return poll
    }
  }
  state.work = used
  Ok(JoinPairContinue)
}

///|
fn bounded_join_pair_step(
  state : BoundedJoinPairs,
  quantum : Int32,
) -> Result[BoundedJoinPairPoll, RowIssue] {
  state.work = 1
  let input = if state.on_left { state.left } else { state.right }
  let count = bounded_binding_input_row_count(input)
  match state.phase {
    PrepareSide => {
      if !bounded_binding_input_available(state.left) ||
        !bounded_binding_input_available(state.right) {
        return Err(InputMismatch)
      }
      let passes = if state.on_left {
        3L +
        sort_merge_levels(count) +
        2L *
        sort_merge_levels(
          Int32::max(1, bounded_binding_input_row_count(state.right)),
        )
      } else {
        3L + sort_merge_levels(count)
      }
      guard prepare_sort_keys(
          state.workspace,
          count,
          state.keys.length(),
          passes,
        )
        is Some(keys) else {
        return Err(RowLimit)
      }
      if state.on_left {
        state.left_keys = Some(keys)
      } else {
        state.right_keys = Some(keys)
      }
      state.phase = ValidateSide
      Ok(JoinPairContinue)
    }
    ValidateSide => {
      guard bounded_join_side_keys(state, state.on_left) is Some(keys) else {
        return Err(InvalidRows)
      }
      if state.row == count {
        if state.on_left && !bounded_join_requires_unique(state) {
          bounded_join_begin_right(state)
        } else {
          state.phase = StartIndex
        }
      } else {
        let mut has_null = false
        match
          collect_sort_keys(keys, state.control, 1, (row, key) => {
            let columns = state.keys[key]
            let value = prepared_binding_cell(
              input,
              row,
              if state.on_left {
                columns.0
              } else {
                columns.1
              },
            )
            if value is Some(Null) {
              if @lower.inner_join_fails_null(state.profile) {
                return Err(
                  JoinNullKey(state.on_left != state.reversed, row, key),
                )
              }
              has_null = true
            }
            require_prepared_cell(value)
          }) {
          Err(issue) => return Err(issue)
          Ok(_) => ()
        }
        let full_right = !state.on_left &&
          (
            bounded_join_traversal_kind(state) == @join.Full ||
            bounded_join_traversal_kind(state) == @join.Right
          )
        if !reserve_slots(state.workspace, if full_right { 2 } else { 1 }) {
          return Err(RowLimit)
        }
        if state.on_left {
          state.left_nulls.push(has_null)
        } else {
          state.right_nulls.push(has_null)
          if full_right {
            state.right_matches.push(false)
          }
        }
        state.row += 1
      }
      Ok(JoinPairContinue)
    }
    StartIndex => {
      let on_left = state.on_left
      state.sorter = start_prepared_index_sort(
        state.engine,
        state.workspace,
        count,
        (left, right) => {
          bounded_join_pair_compare(
            state,
            if on_left {
              left
            } else {
              -1 - left
            },
            if on_left {
              right
            } else {
              -1 - right
            },
          )
        },
      )
      guard state.sorter is Some(_) else { return Err(RowLimit) }
      state.phase = BuildIndex
      Ok(JoinPairContinue)
    }
    BuildIndex => {
      guard state.sorter is Some(sorter) else { return Err(InvalidRows) }
      let before = sorter.work
      let poll = advance_bounded_index_sort(sorter, quantum)
      state.work = (sorter.work - before).to_int()
      match poll {
        Err(issue) | Ok(BoundedIndexSortFailed(issue)) => return Err(issue)
        Ok(BoundedIndexSortContinue) => ()
        Ok(BoundedIndexSortComplete(indices)) => {
          if !bounded_binding_input_available(state.left) ||
            !bounded_binding_input_available(state.right) {
            return Err(InputMismatch)
          }
          state.index = indices
          cleanup_bounded_index_sort(sorter) |> ignore
          state.sorter = None
          release_slots(state.workspace, count)
          state.position = 0
          state.representative = None
          state.duplicate = None
          state.phase = if bounded_join_requires_unique(state) {
            CheckUnique
          } else {
            BeginLeft
          }
        }
        Ok(BoundedIndexSortStopped(_)) => return Err(InvalidRows)
      }
      Ok(JoinPairContinue)
    }
    CheckUnique => {
      if state.position == state.index.length() {
        if state.duplicate is Some((row, previous)) {
          return Err(
            JoinDuplicateKey(state.on_left != state.reversed, row, previous),
          )
        }
        if state.on_left {
          bounded_join_begin_right(state)
        } else {
          state.phase = BeginLeft
        }
        return Ok(JoinPairContinue)
      }
      let row = state.index[state.position]
      let nulls = if state.on_left {
        state.left_nulls
      } else {
        state.right_nulls
      }
      if nulls[row] {
        state.position += 1
      } else if state.representative is Some(previous) {
        match
          bounded_join_pair_compare(
            state,
            if state.on_left {
              previous
            } else {
              -1 - previous
            },
            if state.on_left {
              row
            } else {
              -1 - row
            },
          ) {
          Err(issue) => return Err(issue)
          Ok(comparison) => {
            if comparison == 0 {
              if state.duplicate is None || row < state.duplicate.unwrap().0 {
                state.duplicate = Some((row, previous))
              }
            } else {
              state.representative = Some(row)
            }
            state.position += 1
          }
        }
      } else {
        state.representative = Some(row)
        state.position += 1
      }
      Ok(JoinPairContinue)
    }
    BeginLeft => {
      if state.left_row == state.left_nulls.length() {
        state.position = 0
        state.phase = UnmatchedRight
      } else {
        state.matched = false
        state.low = 0
        state.high = state.index.length()
        state.phase = if state.left_nulls[state.left_row] {
          FinishLeft
        } else {
          SearchRight
        }
      }
      Ok(JoinPairContinue)
    }
    SearchRight | SearchRightEnd => {
      if state.low == state.high {
        if state.phase is SearchRight {
          state.position = state.low
          state.high = state.index.length()
          state.phase = SearchRightEnd
        } else {
          state.match_end = state.low
          state.phase = MatchRight
        }
      } else {
        let middle = state.low + (state.high - state.low) / 2
        match
          bounded_join_pair_compare(
            state,
            state.left_row,
            -1 - state.index[middle],
          ) {
          Err(issue) => return Err(issue)
          Ok(comparison) =>
            if comparison > 0 ||
              (comparison == 0 && state.phase is SearchRightEnd) {
              state.low = middle + 1
            } else {
              state.high = middle
            }
        }
      }
      Ok(JoinPairContinue)
    }
    MatchRight => {
      if state.position == state.match_end {
        state.phase = FinishLeft
        return Ok(JoinPairContinue)
      }
      let right = state.index[state.position]
      state.matched = true
      let kind = bounded_join_traversal_kind(state)
      if kind == @join.Semi || kind == @join.Anti {
        state.phase = FinishLeft
        return Ok(JoinPairContinue)
      }
      if kind == @join.Full || kind == @join.Right {
        state.right_matches[right] = true
      }
      state.position += 1
      Ok(JoinPairReady({ left: Some(state.left_row), right: Some(right), }))
    }
    FinishLeft => {
      let kind = bounded_join_traversal_kind(state)
      let emit = if kind == @join.Semi {
        state.matched
      } else if kind == @join.Anti || kind == @join.Left || kind == @join.Full {
        !state.matched
      } else {
        false
      }
      let row = state.left_row
      state.left_row += 1
      state.phase = BeginLeft
      if emit {
        Ok(JoinPairReady({ left: Some(row), right: None, }))
      } else {
        Ok(JoinPairContinue)
      }
    }
    UnmatchedRight => {
      if (
          bounded_join_traversal_kind(state) != @join.Full &&
          bounded_join_traversal_kind(state) != @join.Right
        ) ||
        state.position == state.right_matches.length() {
        state.phase = Terminal
        return Ok(JoinPairsComplete)
      }
      let row = state.position
      state.position += 1
      if !state.right_matches[row] {
        Ok(JoinPairReady({ left: None, right: Some(row), }))
      } else {
        Ok(JoinPairContinue)
      }
    }
    Terminal => Err(InvalidRows)
  }
}

///|
fn cleanup_bounded_join_pairs(state : BoundedJoinPairs) -> Unit {
  if state.sorter is Some(sorter) {
    // A failed parent may still own a live child. Revoke compute authority
    // before observing its stop, then release its private index storage.
    @bounded.request_cancel(state.engine) |> ignore
    advance_bounded_index_sort(sorter, 1) |> ignore
    cleanup_bounded_index_sort(sorter) |> ignore
    state.sorter = None
  }
  if state.left_keys is Some(keys) {
    release_sort_keys(state.workspace, keys)
    state.left_keys = None
  }
  if state.right_keys is Some(keys) {
    release_sort_keys(state.workspace, keys)
    state.right_keys = None
  }
  state.index = []
  state.left_nulls.clear()
  state.right_nulls.clear()
  state.right_matches.clear()
  state.keys.clear()
  state.orders.clear()
}

///|
fn bounded_join_traversal_kind(state : BoundedJoinPairs) -> @join.Kind {
  if state.reversed {
    @join.Left
  } else {
    @lower.inner_join_kind(state.profile)
  }
}
