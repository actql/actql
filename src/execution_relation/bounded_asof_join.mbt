///|
priv enum BoundedAsOfInput {
  RelationInput(ProducerRead)
  EventsInput(@managed_carrier.ProducerView)
}

///|
fn bounded_asof_input_available(input : BoundedAsOfInput) -> Bool {
  match input {
    RelationInput(value) => producer_read_available(value)
    EventsInput(value) =>
      @managed_carrier.producer_view_record_count(value) is Some(_)
  }
}

///|
fn bounded_asof_input_count(input : BoundedAsOfInput) -> Int32 {
  match input {
    RelationInput(value) => producer_read_row_count(value)
    EventsInput(value) =>
      @managed_carrier.producer_view_record_count(value).unwrap_or(0)
  }
}

///|
fn bounded_asof_input_cell(
  input : BoundedAsOfInput,
  row : Int32,
  column : Int32,
) -> Value? {
  match input {
    RelationInput(value) => producer_read_cell(value, row, column)
    EventsInput(value) =>
      match @managed_carrier.producer_view_record_field(value, row, column) {
        Ok((_, checked)) => Some(capture(checked.value))
        Err(_) => None
      }
  }
}

///|
priv enum BoundedAsOfPhase {
  PrepareCompletionPort
  ResolveMetadata
  PrepareIdentityKeys
  ReadIdentityKeys
  IdentitySort
  CheckUnique
  ReadLeftClocks
  ReadRightClocks
  StartOutputSort
  OutputSort
  PrepareSearchKeys
  ReadLeftSearchKeys
  ReadRightSearchKeys
  StartLeftSearch
  CompareKey
  EvaluateCandidate
  CompareTie
  FinishLeft
  BuildOutputRow
  CheckOutputRow
  CommitOutputRow
  FinishOutput
  Terminal
}

///|
priv struct BoundedAsOfState {
  left : BoundedAsOfInput
  right : ProducerRead
  kernel : @lower.PreparedAsOfJoin
  left_schema : @schema.Schema
  mut left_time : Int32
  mut right_time : Int32
  keys : Array[(Int32, Int32)]
  identities : Array[Int32]
  ties : Array[Int32]
  columns : Array[(Bool, Int32)]
  mut metadata_index : Int64
  mut metadata_left : Int32
  mut metadata_lookup : ChargedRowMetadataLookup?
  output_schema : @schema.Schema
  kind : @join.Kind
  direction : @asof.AsOfDirection
  tolerance : Int64
  left_timestamp : Bool
  right_timestamp : Bool
  search_ceiling : Int64
  output_ceiling : Int32
  engine : @bounded.Control
  control : ControlBudget
  workspace : RowWorkspace
  admitted_limits : @admitted.Limits
  mut output : AdmittedOutput?
  rows : Ref[AdmittedOutputRows?]
  live : Ref[Bool]
  accepted : Ref[Bool]
  mut port : TrustedOutputPort[Unit]?
  mut port_preparation : TrustedOutputPreparation?
  mut phase : BoundedAsOfPhase
  mut identity_keys : PreparedSortKeys?
  mut sort : BoundedIndexSort?
  mut identity_order : Array[Int32]
  mut ordered_left : Array[Int32]
  mut unique_index : Int32
  mut left_clocks : Array[Int64]
  mut right_clocks : Array[Int64]
  mut clock_row : Int32
  mut ordered_index : Int32
  mut left_row : Int32
  mut right_row : Int32
  mut key_index : Int32
  mut tie_index : Int32
  mut left_search_keys : PreparedSortKeys?
  mut right_search_keys : PreparedSortKeys?
  mut visited : Int64
  mut best : Int32?
  mut best_distance : Int64
  mut best_tied_with : Int32?
  mut candidate : Int32
  mut emitted : Int32
  mut column : Int32
  mut output_row : Array[Value]
  mut checked_row : Array[@admitted.Value]
  mut output_recheck : @admitted.RecheckCursor?
  mut output_charge : BoundedOutputRowCharge?
}

///|
pub(all) enum BoundedAsOfJoinIssue {
  InvalidExecution
  Rows(RowIssue)
  Capture(CaptureIssue)
  Completion(TrustedOutputIssue)
  Execution(@bounded.Issue)
}

///|
struct BoundedAsOfJoinExecution {
  session : @bounded.Session[
    BoundedAsOfState,
    CompletedOutput,
    BoundedAsOfJoinIssue,
  ]
  mut token : @bounded.Token?
  accepted : Ref[Bool]
  state : BoundedAsOfState
}

///|
pub enum BoundedAsOfJoinPoll {
  BoundedAsOfJoinContinue(progress~ : Int64, work~ : Int64)
  BoundedAsOfJoinComplete(CompletedOutput, progress~ : Int64, work~ : Int64)
  BoundedAsOfJoinFailed(BoundedAsOfJoinIssue, progress~ : Int64, work~ : Int64)
  BoundedAsOfJoinStopped(@bounded.StopReason, progress~ : Int64, work~ : Int64)
}

///|
fn bounded_asof_failure(
  issue : BoundedAsOfJoinIssue,
  progress : Int32,
  work : Int32,
) -> @bounded.KernelStep[CompletedOutput, BoundedAsOfJoinIssue] {
  @bounded.Failed(issue, progress, work)
}

///|
fn cleanup_bounded_asof_state(state : BoundedAsOfState) -> Bool {
  if state.metadata_lookup is Some(cursor) {
    close_row_metadata_lookup(cursor.lookup)
    state.metadata_lookup = None
  }
  if state.port_preparation is Some(cursor) {
    cancel_trusted_output_preparation(cursor)
    state.port_preparation = None
  }
  if state.output_recheck is Some(cursor) {
    @admitted.cancel_recheck_runtime_value(cursor)
    state.output_recheck = None
  }
  if state.output_charge is Some(cursor) {
    cleanup_bounded_output_row_charge(cursor)
    state.output_charge = None
  }
  if state.sort is Some(active) {
    // Parent stop does not confirm the child's physical stop. Keep its
    // callback state and borrowed cells until stop and reclamation succeed.
    if !bounded_index_sort_stopped(active) {
      @bounded.request_cancel(state.engine) |> ignore
      match advance_bounded_index_sort(active, 1) {
        Ok(BoundedIndexSortStopped(_)) => ()
        _ => return false
      }
    }
    if !cleanup_bounded_index_sort(active) {
      return false
    }
    state.sort = None
  }
  if state.output is Some(output) {
    if !reclaim_bounded_admitted_output(output, state.accepted.val) {
      return false
    }
    state.output = None
  }
  state.identity_order = []
  state.ordered_left = []
  state.left_clocks = []
  state.right_clocks = []
  state.keys.clear()
  state.identities.clear()
  state.ties.clear()
  state.columns.clear()
  state.output_row = []
  state.checked_row = []
  state.identity_keys = None
  state.left_search_keys = None
  state.right_search_keys = None
  state.workspace.live = 0
  if !state.accepted.val {
    state.rows.val = None
    state.live.val = false
  }
  true
}

///|
fn bounded_asof_inputs_available(state : BoundedAsOfState) -> Bool {
  bounded_asof_input_available(state.left) &&
  producer_read_available(state.right)
}

///|
fn bounded_asof_compare_identity(
  keys : PreparedSortKeys,
  first : Int32,
  second : Int32,
) -> Result[Int32, RowIssue] {
  for index in 0..<keys.width {
    match
      compare_prepared_complete(
        prepared_sort_cell(keys, first, index),
        prepared_sort_cell(keys, second, index),
      ) {
      Ok(0) => ()
      decided => return decided
    }
  }
  Ok(0)
}

///|
fn bounded_asof_schedule_output(state : BoundedAsOfState) -> Bool {
  if state.emitted >= state.output_ceiling {
    return false
  }
  state.column = 0
  state.output_row = []
  state.checked_row = []
  state.phase = BuildOutputRow
  true
}

///|
fn bounded_asof_next_left(state : BoundedAsOfState) -> Unit {
  state.ordered_index += 1
  state.right_row = 0
  state.key_index = 0
  state.tie_index = 0
  state.best = None
  state.best_distance = 0L
  state.best_tied_with = None
  state.phase = StartLeftSearch
}

///|
fn bounded_asof_step(
  state : BoundedAsOfState,
  quantum : Int32,
  reader : @bounded.Reader,
) -> @bounded.KernelStep[CompletedOutput, BoundedAsOfJoinIssue] {
  let mut used = 0
  let mut progress = 0
  let left_count = bounded_asof_input_count(state.left)
  let right_count = producer_read_row_count(state.right)
  while used < quantum {
    if @bounded.stop_requested(reader) is Some(reason) {
      return @bounded.Stopped(reason, progress, used)
    }
    if !(state.phase
      is (ReadIdentityKeys
      | IdentitySort
      | OutputSort
      | ReadLeftSearchKeys
      | ReadRightSearchKeys
      | CompareKey
      | EvaluateCandidate
      | CompareTie)) &&
      !bounded_asof_inputs_available(state) {
      return bounded_asof_failure(InvalidExecution, progress, used)
    }
    match state.phase {
      PrepareCompletionPort => {
        guard state.port_preparation is Some(cursor) else {
          return bounded_asof_failure(InvalidExecution, progress, used)
        }
        match advance_trusted_output_preparation(cursor) {
          Err(issue) =>
            return bounded_asof_failure(Completion(issue), progress, used + 1)
          Ok(false) => ()
          Ok(true) => {
            let live = state.live
            let rows = state.rows
            state.port = match
              finish_trusted_output_preparation(cursor, fn(_) {
                if live.val {
                  rows.val
                } else {
                  None
                }
              }) {
              Ok(port) => Some(port)
              Err(issue) =>
                return bounded_asof_failure(
                  Completion(issue),
                  progress,
                  used + 1,
                )
            }
            state.port_preparation = None
            state.phase = ResolveMetadata
          }
        }
        used += 1
      }
      ResolveMetadata => {
        let key_end = 2L +
          @lower.asof_join_key_count(state.kernel).to_int64() * 2L
        let identity_end = key_end +
          @lower.asof_join_identity_count(state.kernel).to_int64()
        let tie_end = identity_end +
          @lower.asof_join_tie_break_count(state.kernel).to_int64()
        let end = tie_end +
          @lower.asof_join_field_count(state.kernel).to_int64()
        let index = state.metadata_index
        if index >= end {
          state.phase = PrepareIdentityKeys
          continue
        }
        let (on_left, field) = if index < 2 {
          (index == 0, @lower.asof_join_time(state.kernel, index == 0))
        } else if index < key_end {
          let at = index - 2
          let pair = @lower.asof_join_key_at(state.kernel, (at / 2).to_int()).unwrap()
          (at % 2 == 0, if at % 2 == 0 { pair.0 } else { pair.1 })
        } else if index < identity_end {
          (
            true,
            @lower.asof_join_identity_at(
              state.kernel,
              (index - key_end).to_int(),
            ).unwrap(),
          )
        } else if index < tie_end {
          (
            false,
            @lower.asof_join_tie_break_at(
              state.kernel,
              (index - identity_end).to_int(),
            ).unwrap(),
          )
        } else {
          let output = @lower.asof_join_field_at(
            state.kernel,
            (index - tie_end).to_int(),
          ).unwrap()
          guard output.input is @schema.Qualified(side, name) else {
            return bounded_asof_failure(InvalidExecution, progress, used)
          }
          (side == @schema.Left, @schema.Unqualified(name))
        }
        if state.metadata_lookup is None {
          guard start_charged_row_metadata_lookup(
              if on_left {
                state.left_schema
              } else {
                producer_read_schema(state.right)
              },
              field,
              state.workspace,
              false,
            )
            is Some(cursor) else {
            return bounded_asof_failure(Rows(RowLimit), progress, used + 1)
          }
          state.metadata_lookup = Some(cursor)
        }
        match
          advance_charged_row_metadata_lookup(
            state.metadata_lookup.unwrap(),
            state.control,
          ) {
          Err(_) =>
            return bounded_asof_failure(InvalidExecution, progress, used + 1)
          Ok(None) => ()
          Ok(Some(column)) => {
            state.metadata_lookup = None
            if column < 0 {
              return bounded_asof_failure(InvalidExecution, progress, used + 1)
            }
            if index == 0 {
              state.left_time = column
            } else if index == 1 {
              state.right_time = column
            } else if index < key_end {
              if index % 2 == 0 {
                state.metadata_left = column
              } else {
                state.keys.push((state.metadata_left, column))
              }
            } else if index < identity_end {
              state.identities.push(column)
            } else if index < tie_end {
              state.ties.push(column)
            } else {
              state.columns.push((on_left, column))
            }
            state.metadata_index += 1
            if state.metadata_index == end {
              state.phase = PrepareIdentityKeys
            }
          }
        }
        used += 1
      }
      PrepareIdentityKeys => {
        guard prepare_sort_keys(
            state.workspace,
            left_count,
            state.identities.length(),
            3L + 2L * sort_merge_levels(left_count),
          )
          is Some(keys) else {
          return bounded_asof_failure(Rows(RowLimit), progress, used)
        }
        state.identity_keys = Some(keys)
        state.phase = ReadIdentityKeys
        used += 1
      }
      ReadIdentityKeys => {
        guard state.identity_keys is Some(keys) else {
          return bounded_asof_failure(InvalidExecution, progress, used)
        }
        match
          collect_sort_keys(keys, state.control, quantum - used, (row, term) => {
            let column = state.identities[term]
            let value = match state.left {
              RelationInput(read) => prepared_producer_cell(read, row, column)
              EventsInput(_) => bounded_asof_input_cell(state.left, row, column)
            }
            if value is Some(cell) && asof_null(cell) {
              Err(AssertionNullKey(row, term))
            } else {
              require_prepared_cell(value)
            }
          }) {
          Ok(work) => used += work
          Err(issue) => return bounded_asof_failure(Rows(issue), progress, used)
        }
        if used == quantum {
          continue
        }
        state.sort = start_prepared_index_sort(
          state.engine,
          state.workspace,
          left_count,
          (first, second) => bounded_asof_compare_identity(keys, first, second),
        )
        guard state.sort is Some(_) else {
          return bounded_asof_failure(Rows(RowLimit), progress, used)
        }
        state.phase = IdentitySort
        used += 1
      }
      IdentitySort => {
        guard state.sort is Some(active) else {
          return bounded_asof_failure(InvalidExecution, progress, used)
        }
        let before = active.work
        let poll = advance_bounded_index_sort(active, quantum - used)
        used += (active.work - before).to_int()
        match poll {
          Ok(BoundedIndexSortContinue) => ()
          Ok(BoundedIndexSortComplete(indices)) => {
            if !bounded_asof_inputs_available(state) {
              return bounded_asof_failure(InvalidExecution, progress, used)
            }
            cleanup_bounded_index_sort(active) |> ignore
            state.sort = None
            release_slots(state.workspace, left_count)
            state.identity_order = indices
            state.unique_index = 1
            state.phase = CheckUnique
            return @bounded.Continue(progress, used)
          }
          Ok(BoundedIndexSortFailed(issue)) | Err(issue) =>
            return bounded_asof_failure(Rows(issue), progress, used)
          Ok(BoundedIndexSortStopped(reason)) =>
            return @bounded.Stopped(reason, progress, used)
        }
      }
      CheckUnique => {
        if state.unique_index >= state.identity_order.length() {
          state.identity_order = []
          release_slots(state.workspace, left_count)
          state.phase = ReadLeftClocks
          continue
        }
        let first = state.identity_order[state.unique_index - 1]
        let second = state.identity_order[state.unique_index]
        guard state.identity_keys is Some(keys) else {
          return bounded_asof_failure(InvalidExecution, progress, used)
        }
        match bounded_asof_compare_identity(keys, first, second) {
          Ok(0) =>
            return bounded_asof_failure(
              Rows(AssertionDuplicate(first, second)),
              progress,
              used + 1,
            )
          Ok(_) => ()
          Err(issue) =>
            return bounded_asof_failure(Rows(issue), progress, used + 1)
        }
        state.unique_index += 1
        used += 1
        progress += 1
      }
      ReadLeftClocks => {
        if state.clock_row == left_count {
          state.clock_row = 0
          state.phase = ReadRightClocks
          continue
        }
        guard bounded_asof_input_cell(
            state.left,
            state.clock_row,
            state.left_time,
          )
          is Some(raw) else {
          return bounded_asof_failure(InvalidExecution, progress, used)
        }
        match interval_clock(raw, state.left_timestamp, state.control) {
          Ok(value) => state.left_clocks.push(value)
          Err(issue) =>
            return bounded_asof_failure(Rows(issue), progress, used + 1)
        }
        state.clock_row += 1
        used += 1
        progress += 1
      }
      ReadRightClocks => {
        if state.clock_row == right_count {
          state.clock_row = 0
          state.phase = StartOutputSort
          continue
        }
        guard producer_read_cell(state.right, state.clock_row, state.right_time)
          is Some(raw) else {
          return bounded_asof_failure(InvalidExecution, progress, used)
        }
        match interval_clock(raw, state.right_timestamp, state.control) {
          Ok(value) => state.right_clocks.push(value)
          Err(issue) =>
            return bounded_asof_failure(Rows(issue), progress, used + 1)
        }
        state.clock_row += 1
        used += 1
        progress += 1
      }
      StartOutputSort => {
        guard state.identity_keys is Some(keys) else {
          return bounded_asof_failure(InvalidExecution, progress, used)
        }
        state.sort = start_prepared_index_sort(
          state.engine,
          state.workspace,
          left_count,
          (first, second) => {
            let time = Int64::compare(
              state.left_clocks[first],
              state.left_clocks[second],
            )
            if time == 0 {
              bounded_asof_compare_identity(keys, first, second)
            } else {
              Ok(time)
            }
          },
        )
        guard state.sort is Some(_) else {
          return bounded_asof_failure(Rows(RowLimit), progress, used)
        }
        state.phase = OutputSort
        used += 1
      }
      OutputSort => {
        guard state.sort is Some(active) else {
          return bounded_asof_failure(InvalidExecution, progress, used)
        }
        let before = active.work
        let poll = advance_bounded_index_sort(active, quantum - used)
        used += (active.work - before).to_int()
        match poll {
          Ok(BoundedIndexSortContinue) => ()
          Ok(BoundedIndexSortComplete(indices)) => {
            if !bounded_asof_inputs_available(state) {
              return bounded_asof_failure(InvalidExecution, progress, used)
            }
            cleanup_bounded_index_sort(active) |> ignore
            state.sort = None
            release_slots(state.workspace, left_count)
            if state.identity_keys is Some(keys) {
              release_sort_keys(state.workspace, keys)
              state.identity_keys = None
            }
            state.ordered_left = indices
            state.ordered_index = 0
            state.phase = PrepareSearchKeys
            return @bounded.Continue(progress, used)
          }
          Ok(BoundedIndexSortFailed(issue)) | Err(issue) =>
            return bounded_asof_failure(Rows(issue), progress, used)
          Ok(BoundedIndexSortStopped(reason)) =>
            return @bounded.Stopped(reason, progress, used)
        }
      }
      PrepareSearchKeys => {
        guard prepare_sort_keys(
            state.workspace,
            left_count,
            state.keys.length(),
            1L + Int64::min(right_count.to_int64(), state.search_ceiling),
          )
          is Some(left) &&
          prepare_sort_keys(
            state.workspace,
            right_count,
            state.keys.length() + state.ties.length(),
            1L,
          )
          is Some(right) else {
          return bounded_asof_failure(Rows(RowLimit), progress, used)
        }
        state.left_search_keys = Some(left)
        state.right_search_keys = Some(right)
        state.phase = ReadLeftSearchKeys
        used += 1
      }
      ReadLeftSearchKeys => {
        let keys = state.left_search_keys.unwrap()
        match
          collect_sort_keys(keys, state.control, quantum - used, (row, term) => {
            let column = state.keys[term].0
            require_prepared_cell(
              match state.left {
                RelationInput(read) => prepared_producer_cell(read, row, column)
                EventsInput(_) =>
                  bounded_asof_input_cell(state.left, row, column)
              },
            )
          }) {
          Ok(work) => used += work
          Err(issue) => return bounded_asof_failure(Rows(issue), progress, used)
        }
        if keys.filled == left_count {
          state.phase = ReadRightSearchKeys
        }
      }
      ReadRightSearchKeys => {
        let keys = state.right_search_keys.unwrap()
        match
          collect_sort_keys(keys, state.control, quantum - used, (row, term) => {
            let column = if term < state.keys.length() {
              state.keys[term].1
            } else {
              state.ties[term - state.keys.length()]
            }
            require_prepared_cell(
              prepared_producer_cell(state.right, row, column),
            )
          }) {
          Ok(work) => used += work
          Err(issue) => return bounded_asof_failure(Rows(issue), progress, used)
        }
        if keys.filled == right_count {
          state.phase = StartLeftSearch
        }
      }
      StartLeftSearch => {
        if state.ordered_index == state.ordered_left.length() {
          if state.left_search_keys is Some(keys) {
            release_sort_keys(state.workspace, keys)
            state.left_search_keys = None
          }
          if state.right_search_keys is Some(keys) {
            release_sort_keys(state.workspace, keys)
            state.right_search_keys = None
          }
          state.phase = FinishOutput
          continue
        }
        let right = state.right_search_keys.unwrap()
        // One scan reads each candidate once. An incumbent's tie key can be
        // compared against every later candidate in that same scan.
        let work = right.total_units +
          (if state.ties.is_empty() {
            0L
          } else {
            right.max_units * right_count.to_int64()
          })
        if work > state.control.remaining.to_int64() ||
          !spend_control(state.control, work.to_int()) {
          return bounded_asof_failure(Rows(RowLimit), progress, used)
        }
        state.phase = CompareKey
        used += 1
      }
      CompareKey => {
        if state.ordered_index == state.ordered_left.length() {
          state.phase = FinishOutput
          continue
        }
        state.left_row = state.ordered_left[state.ordered_index]
        if state.right_row == right_count {
          state.phase = FinishLeft
          continue
        }
        if state.visited >= state.search_ceiling {
          return bounded_asof_failure(Rows(RowLimit), progress, used)
        }
        if state.key_index == state.keys.length() {
          state.phase = EvaluateCandidate
          continue
        }
        let left_value = prepared_sort_cell(
          state.left_search_keys.unwrap(),
          state.left_row,
          state.key_index,
        )
        let right_value = prepared_sort_cell(
          state.right_search_keys.unwrap(),
          state.right_row,
          state.key_index,
        )
        let order = if asof_null(left_value) || asof_null(right_value) {
          1
        } else {
          match compare_prepared_complete(left_value, right_value) {
            Ok(order) => order
            Err(issue) =>
              return bounded_asof_failure(Rows(issue), progress, used + 1)
          }
        }
        if order == 0 {
          state.key_index += 1
        } else {
          state.visited += 1L
          state.right_row += 1
          state.key_index = 0
          progress += 1
        }
        used += 1
      }
      EvaluateCandidate => {
        state.visited += 1L
        let left_clock = state.left_clocks[state.left_row]
        let right_clock = state.right_clocks[state.right_row]
        let eligible = match state.direction {
          @asof.AsOfDirection::Backward => right_clock <= left_clock
          @asof.AsOfDirection::Forward => right_clock >= left_clock
          @asof.AsOfDirection::Nearest => true
        }
        let distance = if right_clock <= left_clock {
          left_clock - right_clock
        } else {
          right_clock - left_clock
        }
        if eligible && distance <= state.tolerance {
          match state.best {
            None => {
              state.best = Some(state.right_row)
              state.best_distance = distance
              state.best_tied_with = None
            }
            Some(_) if distance < state.best_distance => {
              state.best = Some(state.right_row)
              state.best_distance = distance
              state.best_tied_with = None
            }
            Some(_) if distance == state.best_distance => {
              state.candidate = state.right_row
              state.tie_index = 0
              state.phase = CompareTie
              used += 1
              progress += 1
              continue
            }
            _ => ()
          }
        }
        state.right_row += 1
        state.key_index = 0
        state.phase = CompareKey
        used += 1
        progress += 1
      }
      CompareTie => {
        guard state.best is Some(best) else {
          return bounded_asof_failure(InvalidExecution, progress, used)
        }
        if state.tie_index == state.ties.length() {
          state.best_tied_with = Some(state.candidate)
          state.right_row += 1
          state.key_index = 0
          state.phase = CompareKey
          used += 1
          progress += 1
          continue
        }
        let right = state.right_search_keys.unwrap()
        let term = state.keys.length() + state.tie_index
        let candidate = prepared_sort_cell(right, state.candidate, term)
        let prior = prepared_sort_cell(right, best, term)
        let candidate_null = asof_null(candidate)
        let prior_null = asof_null(prior)
        let comparison = if candidate_null || prior_null {
          if candidate_null == prior_null {
            0
          } else if candidate_null {
            1
          } else {
            -1
          }
        } else {
          match compare_prepared_complete(candidate, prior) {
            Ok(order) => order
            Err(issue) =>
              return bounded_asof_failure(Rows(issue), progress, used + 1)
          }
        }
        if comparison < 0 {
          state.best = Some(state.candidate)
          state.best_tied_with = None
          state.right_row += 1
          state.key_index = 0
          state.phase = CompareKey
        } else if comparison > 0 {
          state.right_row += 1
          state.key_index = 0
          state.phase = CompareKey
        } else {
          state.tie_index += 1
        }
        used += 1
        progress += 1
      }
      FinishLeft => {
        if state.best is Some(prior) && state.best_tied_with is Some(other) {
          return bounded_asof_failure(
            Rows(AsOfTopTie(state.left_row, prior, other)),
            progress,
            used + 1,
          )
        }
        if state.best is Some(_) || state.kind == @join.Left {
          if !bounded_asof_schedule_output(state) {
            return bounded_asof_failure(Rows(RowLimit), progress, used)
          }
        } else {
          bounded_asof_next_left(state)
        }
        used += 1
        progress += 1
      }
      BuildOutputRow => {
        if state.column == state.columns.length() {
          state.column = 0
          state.phase = CheckOutputRow
          continue
        }
        let source = state.columns[state.column]
        let value = if source.0 {
          bounded_asof_input_cell(state.left, state.left_row, source.1)
        } else {
          match state.best {
            Some(row) => producer_read_cell(state.right, row, source.1)
            None => Some(Null)
          }
        }
        guard value is Some(value) && reserve_slots(state.workspace, 1) else {
          return bounded_asof_failure(Rows(RowLimit), progress, used)
        }
        state.output_row.push(value)
        state.column += 1
        used += 1
      }
      CheckOutputRow => {
        if state.output_recheck is Some(cursor) {
          match @admitted.advance_recheck_runtime_value(cursor) {
            RecheckContinue => ()
            RecheckFailed =>
              return bounded_asof_failure(InvalidExecution, progress, used + 1)
            RecheckComplete(checked, _, _) => {
              state.output_recheck = None
              state.checked_row.push(checked.value)
              state.column += 1
            }
          }
          used += 1
          continue
        }
        if state.column == state.columns.length() {
          state.phase = CommitOutputRow
          continue
        }
        guard @schema.field_at(state.output_schema, state.column) is Some(field) else {
          return bounded_asof_failure(InvalidExecution, progress, used)
        }
        if !reserve_slots(state.workspace, 1) {
          return bounded_asof_failure(Rows(RowLimit), progress, used)
        }
        let cell = state.output_row[state.column]
        if bounded_small_output_value(cell) {
          guard checked_ordered_output_value(
              cell,
              field.contract,
              state.admitted_limits,
            )
            is Some(checked) else {
            return bounded_asof_failure(InvalidExecution, progress, used)
          }
          state.checked_row.push(checked.value)
          state.column += 1
        } else {
          guard start_ordered_output_value_recheck(
              cell,
              field.contract,
              state.admitted_limits,
            )
            is Some(cursor) else {
            return bounded_asof_failure(InvalidExecution, progress, used)
          }
          state.output_recheck = Some(cursor)
        }
        used += 1
      }
      CommitOutputRow => {
        guard state.output is Some(output) else {
          return bounded_asof_failure(InvalidExecution, progress, used)
        }
        if state.output_charge is None {
          match
            start_bounded_output_row_charge(
              output,
              state.checked_row,
              state.workspace,
            ) {
            Err(OutputCapture(issue)) =>
              return bounded_asof_failure(Capture(issue), progress, used + 1)
            Err(OutputWorkspace) =>
              return bounded_asof_failure(Rows(RowLimit), progress, used + 1)
            Ok(cursor) => state.output_charge = Some(cursor)
          }
          used += 1
          continue
        }
        match advance_bounded_output_row_charge(state.output_charge.unwrap()) {
          Err(OutputCapture(issue)) =>
            return bounded_asof_failure(Capture(issue), progress, used + 1)
          Err(OutputWorkspace) =>
            return bounded_asof_failure(Rows(RowLimit), progress, used + 1)
          Ok(false) => {
            used += 1
            continue
          }
          Ok(true) => state.output_charge = None
        }
        release_slots(
          state.workspace,
          state.output_row.length() + state.checked_row.length(),
        )
        state.output_row = []
        state.checked_row = []
        state.emitted += 1
        bounded_asof_next_left(state)
        used += 1
        progress += 1
      }
      FinishOutput => {
        guard state.port is Some(port) else {
          return bounded_asof_failure(InvalidExecution, progress, used)
        }
        guard state.output is Some(output) else {
          return bounded_asof_failure(InvalidExecution, progress, used)
        }
        let rows = match finish_admitted_output(output) {
          Ok(value) => value
          Err(issue) =>
            return bounded_asof_failure(Capture(issue), progress, used + 1)
        }
        state.rows.val = Some(rows)
        state.phase = Terminal
        used += 1
        return match complete_trusted_output(port, ()) {
          Ok(value) => @bounded.Complete(value, progress, used)
          Err(issue) => bounded_asof_failure(Completion(issue), progress, used)
        }
      }
      Terminal => return bounded_asof_failure(InvalidExecution, progress, used)
    }
  }
  @bounded.Continue(progress, used)
}

///|
/// The Relation and Events entrypoints share search, ordering and accounting.
pub fn start_bounded_asof_join(
  engine : @bounded.Control,
  generated : GeneratedSequence,
  left : ProducerRead,
  right : ProducerRead,
  max_rows : Int32,
  values : ValueLimits,
  max_work : Int32,
  max_frames : Int32,
  max_entries : Int32,
  max_name_bytes : Int32,
) -> Result[BoundedAsOfJoinExecution, BoundedAsOfJoinIssue] {
  let owner = @lower.sequence_owner(generated.sequence)
  guard generated_sequence_step_count(generated) == 1 &&
    generated_sequence_step_index_at(generated, 0) is Some(step) &&
    producer_read_matches_operation_input(left, owner, step, 0) &&
    producer_read_has_cell_access(left) else {
    return Err(InvalidExecution)
  }
  start_bounded_asof_join_input(
    engine,
    generated,
    RelationInput(left),
    right,
    producer_read_schema(left),
    [trusted_output_relation_input(left), trusted_output_relation_input(right)],
    max_rows,
    values,
    max_work,
    max_frames,
    max_entries,
    max_name_bytes,
  )
}

///|
/// Preserve the exact Events generation and operation port in completion.
pub fn start_bounded_asof_join_events(
  engine : @bounded.Control,
  generated : GeneratedSequence,
  left : @managed_carrier.ProducerView,
  right : ProducerRead,
  max_rows : Int32,
  values : ValueLimits,
  max_work : Int32,
  max_frames : Int32,
  max_entries : Int32,
  max_name_bytes : Int32,
) -> Result[BoundedAsOfJoinExecution, BoundedAsOfJoinIssue] {
  let owner = @lower.sequence_owner(generated.sequence)
  let prepared = @lower.bound_preparation(owner)
  let reference = @managed_carrier.producer_view_read_reference(left)
  guard generated_sequence_step_count(generated) == 1 &&
    generated_sequence_step_index_at(generated, 0) is Some(step) &&
    @lower.node_at(prepared, step) is Some(node) &&
    @lower.node_input_target(node, 0) is Some(target) &&
    @managed_carrier.producer_view_kind(left) == @carrier.EventsKind &&
    @managed_carrier.producer_read_reference_matches_operation_input(
      reference, owner, step, 0,
    ) &&
    @lower.preparation_carrier_at(prepared, target)
    is Some(@carrier.EventValue(events)) &&
    @carrier.complete_schema(@carrier.event_records(events)) is Some(schema) else {
    return Err(InvalidExecution)
  }
  start_bounded_asof_join_input(
    engine,
    generated,
    EventsInput(left),
    right,
    schema,
    [
      trusted_output_carrier_input(reference),
      trusted_output_relation_input(right),
    ],
    max_rows,
    values,
    max_work,
    max_frames,
    max_entries,
    max_name_bytes,
  )
}

///|
fn start_bounded_asof_join_input(
  engine : @bounded.Control,
  generated : GeneratedSequence,
  left : BoundedAsOfInput,
  right : ProducerRead,
  left_schema : @schema.Schema,
  trusted_inputs : Array[TrustedOutputInput],
  max_rows : Int32,
  values : ValueLimits,
  max_work : Int32,
  max_frames : Int32,
  max_entries : Int32,
  max_name_bytes : Int32,
) -> Result[BoundedAsOfJoinExecution, BoundedAsOfJoinIssue] {
  if max_rows < 0 ||
    max_work < 0 ||
    max_frames < 0 ||
    max_entries < 0 ||
    max_name_bytes < 0 {
    return Err(InvalidExecution)
  }
  let sequence = generated.sequence
  let owner = @lower.sequence_owner(sequence)
  guard generated_sequence_step_count(generated) == 1 &&
    generated_sequence_step_index_at(generated, 0) is Some(step) &&
    generated_sequence_step_at(generated, 0)
    is Some(@lower.AsOfJoinStep(kernel)) &&
    producer_read_matches_operation_input(right, owner, step, 1) &&
    bounded_asof_input_available(left) &&
    producer_read_has_cell_access(right) &&
    bounded_asof_input_count(left) <= max_rows &&
    producer_read_row_count(right) <= max_rows &&
    @lower.preparation_schema_at(
      @lower.bound_preparation(owner),
      @pipeline.Step(step),
    )
    is Some(output_schema) else {
    return Err(InvalidExecution)
  }
  let search_ceiling = match generated_asof_search_ceiling(generated, step) {
    Some(value) if value >= 0L => value
    _ => return Err(InvalidExecution)
  }
  let left_count = bounded_asof_input_count(left)
  let right_count = producer_read_row_count(right)
  if right_count != 0 &&
    left_count.to_int64() > search_ceiling / right_count.to_int64() {
    return Err(Rows(RowLimit))
  }
  let key_count = @lower.asof_join_key_count(kernel)
  let identity_count = @lower.asof_join_identity_count(kernel)
  let tie_count = @lower.asof_join_tie_break_count(kernel)
  let column_count = @lower.asof_join_field_count(kernel)
  let mut available_entries = max_entries
  if key_count < 0 ||
    identity_count < 0 ||
    tie_count < 0 ||
    column_count < 0 ||
    left_count > available_entries {
    return Err(Rows(RowLimit))
  }
  available_entries -= left_count
  if right_count > available_entries {
    return Err(Rows(RowLimit))
  }
  available_entries -= right_count
  if key_count > available_entries / 2 {
    return Err(Rows(RowLimit))
  }
  available_entries -= key_count * 2
  if column_count > available_entries / 2 {
    return Err(Rows(RowLimit))
  }
  available_entries -= column_count * 2
  if identity_count > available_entries {
    return Err(Rows(RowLimit))
  }
  available_entries -= identity_count
  if tie_count > available_entries {
    return Err(Rows(RowLimit))
  }
  let mut output_ceiling = max_rows
  if generated_join_output_ceiling(generated, step) is Some(value) &&
    value < output_ceiling.to_int64() {
    if value < 0L {
      return Err(InvalidExecution)
    }
    output_ceiling = value.to_int()
  }
  let control : ControlBudget = { remaining: max_work, max_frames, }
  let workspace = row_workspace(max_entries)
  if identity_count == 0 {
    return Err(InvalidExecution)
  }
  let key_slots = key_count * 2
  let column_slots = column_count * 2
  let metadata = key_slots + column_slots + identity_count + tie_count
  if !reserve_slots(workspace, metadata) ||
    !reserve_slots(workspace, left_count) ||
    !reserve_slots(workspace, right_count) {
    return Err(Rows(RowLimit))
  }
  let output = match
    prepare_bounded_admitted_output(
      owner,
      @pipeline.Step(step),
      output_ceiling,
      values,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Capture(issue))
  }
  let rows : Ref[AdmittedOutputRows?] = Ref(None)
  let live = Ref(true)
  let accepted = Ref(false)
  let port_preparation = match
    start_trusted_output_preparation(
      generated_completion_preparation(generated),
      @pipeline.Step(step),
      max_entries,
      max_name_bytes,
      Some(trusted_inputs),
    ) {
    Ok(value) => value
    Err(issue) => {
      cancel_admitted_output(output) |> ignore
      return Err(Completion(issue))
    }
  }
  let state : BoundedAsOfState = {
    left,
    right,
    kernel,
    left_schema,
    left_time: -1,
    right_time: -1,
    keys: [],
    identities: [],
    ties: [],
    columns: [],
    metadata_index: 0L,
    metadata_left: -1,
    metadata_lookup: None,
    output_schema,
    kind: @lower.asof_join_kind(kernel),
    direction: @lower.asof_join_direction(kernel),
    tolerance: @lower.asof_join_tolerance(kernel),
    left_timestamp: @lower.asof_join_uses_timestamp(kernel, true),
    right_timestamp: @lower.asof_join_uses_timestamp(kernel, false),
    search_ceiling,
    output_ceiling,
    engine,
    control,
    workspace,
    admitted_limits: {
      max_nodes: values.max_nodes,
      max_depth: values.max_depth,
      max_text_bytes: values.max_text_bytes,
    },
    output: Some(output),
    rows,
    live,
    accepted,
    port: None,
    port_preparation: Some(port_preparation),
    phase: PrepareCompletionPort,
    identity_keys: None,
    sort: None,
    identity_order: [],
    ordered_left: [],
    unique_index: 0,
    left_clocks: [],
    right_clocks: [],
    clock_row: 0,
    ordered_index: 0,
    left_row: 0,
    right_row: 0,
    key_index: 0,
    tie_index: 0,
    left_search_keys: None,
    right_search_keys: None,
    visited: 0L,
    best: None,
    best_distance: 0L,
    best_tied_with: None,
    candidate: 0,
    emitted: 0,
    column: 0,
    output_row: [],
    checked_row: [],
    output_recheck: None,
    output_charge: None,
  }
  let (session, token) = @bounded.start(
    engine,
    state,
    bounded_asof_step,
    cleanup_bounded_asof_state,
    _ => {
      state.live.val = false
      true
    },
  )
  Ok({ session, token: Some(token), accepted, state, })
}

///|
pub fn advance_bounded_asof_join(
  value : BoundedAsOfJoinExecution,
  quantum : Int32,
) -> Result[BoundedAsOfJoinPoll, BoundedAsOfJoinIssue] {
  guard value.token is Some(token) else {
    return Err(Execution(@bounded.Terminal))
  }
  match @bounded.advance(value.session, token, quantum) {
    Err(issue) => Err(Execution(issue))
    Ok(@bounded.ContinueWith(next, progress~, work~)) => {
      value.token = Some(next)
      Ok(BoundedAsOfJoinContinue(progress~, work~))
    }
    Ok(@bounded.Completed(output, progress~, work~)) => {
      value.token = None
      value.accepted.val = true
      Ok(BoundedAsOfJoinComplete(output, progress~, work~))
    }
    Ok(@bounded.FailedWith(issue, progress~, work~)) => {
      value.token = None
      Ok(BoundedAsOfJoinFailed(issue, progress~, work~))
    }
    Ok(@bounded.StoppedWith(reason, progress~, work~)) => {
      value.token = None
      Ok(BoundedAsOfJoinStopped(reason, progress~, work~))
    }
  }
}

///|
pub fn cleanup_bounded_asof_join(
  value : BoundedAsOfJoinExecution,
) -> Result[Bool, BoundedAsOfJoinIssue] {
  let changed = match @bounded.cleanup(value.session) {
    Ok(changed) => changed
    Err(issue) => return Err(Execution(issue))
  }
  if !@bounded.cleanup_pending(value.session) &&
    (
      value.state.workspace.live != 0 ||
      value.state.output_recheck is Some(_) ||
      value.state.output_charge is Some(_)
    ) {
    return Err(InvalidExecution)
  }
  Ok(changed)
}

///|
pub fn bounded_asof_join_cleanup_pending(
  value : BoundedAsOfJoinExecution,
) -> Bool {
  @bounded.cleanup_pending(value.session)
}
