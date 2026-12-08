///|
priv enum BoundedIntervalPhase {
  PrepareCompletionPort
  ResolveMetadata
  ReadLeftClocks
  ReadRightClocks
  BeginPair
  CompareKey
  EvaluatePair
  EmitRemainder
  BuildOutputRow
  CheckOutputRow
  CommitOutputRow
  FinishOutput
  Terminal
}

///|
priv enum IntervalEmitContinuation {
  NextPair
  NextLeft
}

///|
priv struct BoundedIntervalState {
  left : ProducerRead
  right : ProducerRead
  kernel : @lower.PreparedIntervalJoin
  keys : Array[(Int32, Int32)]
  mut left_operand : (Int32, Int32?)
  mut right_operand : (Int32, Int32)
  columns : Array[(Bool, Int32)]
  mut metadata_index : Int64
  mut metadata_left : Int32
  mut metadata_lookup : ChargedRowMetadataLookup?
  output_schema : @schema.Schema
  kind : @join.Kind
  overlap : Bool
  timestamp : Bool
  search_ceiling : Int64
  output_ceiling : Int32
  control : ControlBudget
  workspace : RowWorkspace
  admitted_limits : @admitted.Limits
  mut output : AdmittedOutput?
  rows : Ref[AdmittedOutputRows?]
  live : Ref[Bool]
  accepted : Ref[Bool]
  mut port : TrustedOutputPort[Unit]?
  mut port_preparation : TrustedOutputPreparation?
  mut left_starts : Array[Int64]
  mut left_ends : Array[Int64]
  mut right_starts : Array[Int64]
  mut right_ends : Array[Int64]
  mut phase : BoundedIntervalPhase
  mut left_row : Int32
  mut right_row : Int32
  mut left_keys : PreparedSortKeys?
  mut right_keys : PreparedSortKeys?
  mut matched : Bool
  mut visited : Int64
  mut emitted : Int32
  mut emit_right : Int32?
  mut emit_continuation : IntervalEmitContinuation
  mut column : Int32
  mut output_row : Array[Value]
  mut checked_row : Array[@admitted.Value]
  mut output_recheck : @admitted.RecheckCursor?
  mut output_charge : BoundedOutputRowCharge?
}

///|
pub(all) enum BoundedIntervalJoinIssue {
  InvalidExecution
  Rows(RowIssue)
  Capture(CaptureIssue)
  Completion(TrustedOutputIssue)
  Execution(@bounded.Issue)
}

///|
struct BoundedIntervalJoinExecution {
  session : @bounded.Session[
    BoundedIntervalState,
    CompletedOutput,
    BoundedIntervalJoinIssue,
  ]
  mut token : @bounded.Token?
  accepted : Ref[Bool]
  state : BoundedIntervalState
}

///|
pub enum BoundedIntervalJoinPoll {
  BoundedIntervalJoinContinue(progress~ : Int64, work~ : Int64)
  BoundedIntervalJoinComplete(CompletedOutput, progress~ : Int64, work~ : Int64)
  BoundedIntervalJoinFailed(
    BoundedIntervalJoinIssue,
    progress~ : Int64,
    work~ : Int64,
  )
  BoundedIntervalJoinStopped(
    @bounded.StopReason,
    progress~ : Int64,
    work~ : Int64,
  )
}

///|
fn bounded_interval_failure(
  issue : BoundedIntervalJoinIssue,
  progress : Int32,
  work : Int32,
) -> @bounded.KernelStep[CompletedOutput, BoundedIntervalJoinIssue] {
  @bounded.Failed(issue, progress, work)
}

///|
fn cleanup_bounded_interval_state(state : BoundedIntervalState) -> Bool {
  if state.metadata_lookup is Some(cursor) {
    close_row_metadata_lookup(cursor.lookup)
    state.metadata_lookup = None
  }
  if state.port_preparation is Some(cursor) {
    cancel_trusted_output_preparation(cursor)
    state.port_preparation = None
  }
  state.left_keys = None
  state.right_keys = None
  if state.output_recheck is Some(cursor) {
    @admitted.cancel_recheck_runtime_value(cursor)
    state.output_recheck = None
  }
  if state.output_charge is Some(cursor) {
    cleanup_bounded_output_row_charge(cursor)
    state.output_charge = None
  }
  if state.output is Some(output) {
    if !reclaim_bounded_admitted_output(output, state.accepted.val) {
      return false
    }
    state.output = None
  }
  state.left_starts = []
  state.left_ends = []
  state.right_starts = []
  state.right_ends = []
  state.keys.clear()
  state.columns.clear()
  state.output_row = []
  state.checked_row = []
  state.workspace.live = 0
  if !state.accepted.val {
    state.rows.val = None
    state.live.val = false
  }
  true
}

///|
fn interval_prepared_keys_match(
  state : BoundedIntervalState,
) -> Result[Bool, RowIssue] {
  if state.keys.is_empty() {
    return Ok(true)
  }
  let left = state.left_keys.unwrap()
  let right = state.right_keys.unwrap()
  for term in 0..<left.width {
    let a = prepared_sort_cell(left, state.left_row, term)
    let b = prepared_sort_cell(right, state.right_row, term)
    if a is Null || b is Null {
      return Ok(false)
    }
    match compare_prepared_complete(a, b) {
      Ok(0) => ()
      Ok(_) => return Ok(false)
      Err(issue) => return Err(issue)
    }
  }
  Ok(true)
}

///|
fn bounded_interval_inputs_available(state : BoundedIntervalState) -> Bool {
  producer_read_available(state.left) && producer_read_available(state.right)
}

///|
fn bounded_interval_schedule_output(
  state : BoundedIntervalState,
  right : Int32?,
  continuation : IntervalEmitContinuation,
) -> Bool {
  if state.emitted >= state.output_ceiling {
    return false
  }
  state.emit_right = right
  state.emit_continuation = continuation
  state.column = 0
  state.output_row = []
  state.checked_row = []
  state.phase = BuildOutputRow
  true
}

///|
fn bounded_interval_step(
  state : BoundedIntervalState,
  quantum : Int32,
  reader : @bounded.Reader,
) -> @bounded.KernelStep[CompletedOutput, BoundedIntervalJoinIssue] {
  let mut used = 0
  let mut progress = 0
  let left_count = producer_read_row_count(state.left)
  let right_count = producer_read_row_count(state.right)
  while used < quantum {
    if @bounded.stop_requested(reader) is Some(reason) {
      return @bounded.Stopped(reason, progress, used)
    }
    if !bounded_interval_inputs_available(state) {
      return bounded_interval_failure(InvalidExecution, progress, used)
    }
    match state.phase {
      PrepareCompletionPort => {
        guard state.port_preparation is Some(cursor) else {
          return bounded_interval_failure(InvalidExecution, progress, used)
        }
        match advance_trusted_output_preparation(cursor) {
          Err(issue) =>
            return bounded_interval_failure(
              Completion(issue),
              progress,
              used + 1,
            )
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
                return bounded_interval_failure(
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
        let key_count = @lower.interval_join_key_count(state.kernel).to_int64()
        let column_count = @lower.interval_join_field_count(state.kernel).to_int64()
        let left_operand = @lower.interval_join_operand(state.kernel, true)
        let operand_count = if left_operand is @join.Point(_) { 3L } else { 4L }
        let index = state.metadata_index
        if index >= key_count * 2 + operand_count + column_count {
          state.phase = ReadLeftClocks
          continue
        }
        let (on_left, field) = if index < key_count * 2 {
          let pair = @lower.interval_join_key_at(
            state.kernel,
            (index / 2).to_int(),
          ).unwrap()
          (index % 2 == 0, if index % 2 == 0 { pair.0 } else { pair.1 })
        } else if index < key_count * 2 + operand_count {
          let at = index - key_count * 2
          match (left_operand, at) {
            (@join.Point(time), 0L) => (true, time)
            (@join.Interval(start, _), 0L) => (true, start)
            (@join.Interval(_, end), 1L) => (true, end)
            _ => {
              guard @lower.interval_join_operand(state.kernel, false)
                is @join.Interval(start, end) else {
                return bounded_interval_failure(
                  InvalidExecution,
                  progress,
                  used,
                )
              }
              (false, if at == operand_count - 2 { start } else { end })
            }
          }
        } else {
          let output = @lower.interval_join_field_at(
            state.kernel,
            (index - key_count * 2 - operand_count).to_int(),
          ).unwrap()
          guard output.input is @schema.Qualified(side, name) else {
            return bounded_interval_failure(InvalidExecution, progress, used)
          }
          (side == @schema.Left, @schema.Unqualified(name))
        }
        if state.metadata_lookup is None {
          guard start_charged_row_metadata_lookup(
              producer_read_schema(
                if on_left {
                  state.left
                } else {
                  state.right
                },
              ),
              field,
              state.workspace,
              false,
            )
            is Some(cursor) else {
            return bounded_interval_failure(Rows(RowLimit), progress, used + 1)
          }
          state.metadata_lookup = Some(cursor)
        }
        match
          advance_charged_row_metadata_lookup(
            state.metadata_lookup.unwrap(),
            state.control,
          ) {
          Err(_) =>
            return bounded_interval_failure(
              InvalidExecution,
              progress,
              used + 1,
            )
          Ok(None) => ()
          Ok(Some(column)) => {
            state.metadata_lookup = None
            if column < 0 {
              return bounded_interval_failure(
                InvalidExecution,
                progress,
                used + 1,
              )
            }
            if index < key_count * 2 {
              if index % 2 == 0 {
                state.metadata_left = column
              } else {
                state.keys.push((state.metadata_left, column))
              }
            } else if index < key_count * 2 + operand_count {
              let at = index - key_count * 2
              if on_left {
                if at == 0 {
                  state.left_operand = (column, None)
                } else {
                  state.left_operand = (state.left_operand.0, Some(column))
                }
              } else if at == operand_count - 2 {
                state.right_operand = (column, -1)
              } else {
                state.right_operand = (state.right_operand.0, column)
              }
            } else {
              state.columns.push((on_left, column))
            }
            state.metadata_index += 1
            if state.metadata_index ==
              key_count * 2 + operand_count + column_count {
              state.phase = ReadLeftClocks
            }
          }
        }
        used += 1
      }
      ReadLeftClocks => {
        if !state.keys.is_empty() && state.left_keys is None {
          guard prepare_sort_keys(
              state.workspace,
              left_count,
              state.keys.length(),
              1L,
            )
            is Some(left_keys) &&
            prepare_sort_keys(
              state.workspace,
              right_count,
              state.keys.length(),
              1L,
            )
            is Some(right_keys) else {
            return bounded_interval_failure(Rows(RowLimit), progress, used + 1)
          }
          state.left_keys = Some(left_keys)
          state.right_keys = Some(right_keys)
        }
        if state.left_row == left_count {
          state.left_row = 0
          state.phase = ReadRightClocks
          continue
        }
        guard producer_read_cell(
            state.left,
            state.left_row,
            state.left_operand.0,
          )
          is Some(raw_start) else {
          return bounded_interval_failure(InvalidExecution, progress, used)
        }
        let start = match
          interval_clock(raw_start, state.timestamp, state.control) {
          Ok(value) => value
          Err(issue) =>
            return bounded_interval_failure(Rows(issue), progress, used + 1)
        }
        let end = match state.left_operand.1 {
          None => start
          Some(column) => {
            guard producer_read_cell(state.left, state.left_row, column)
              is Some(raw_end) else {
              return bounded_interval_failure(InvalidExecution, progress, used)
            }
            match interval_clock(raw_end, state.timestamp, state.control) {
              Ok(value) if start < value => value
              Ok(_) =>
                return bounded_interval_failure(
                  Rows(InvalidRows),
                  progress,
                  used + 1,
                )
              Err(issue) =>
                return bounded_interval_failure(Rows(issue), progress, used + 1)
            }
          }
        }
        if state.left_keys is Some(keys) {
          match
            collect_sort_keys(keys, state.control, 1, (row, term) => {
              require_prepared_cell(
                prepared_producer_cell(state.left, row, state.keys[term].0),
              )
            }) {
            Ok(_) => ()
            Err(issue) =>
              return bounded_interval_failure(Rows(issue), progress, used + 1)
          }
        }
        state.left_starts.push(start)
        state.left_ends.push(end)
        state.left_row += 1
        used += 1
        progress += 1
      }
      ReadRightClocks => {
        if state.right_row == right_count {
          if state.left_keys is Some(left) && state.right_keys is Some(right) {
            let pairs = left_count.to_int64() * right_count.to_int64()
            let units = Int64::min(left.max_units, right.max_units)
            if units > 0L &&
              (
                pairs > state.control.remaining.to_int64() / units ||
                !spend_control_bytes(state.control, pairs * units)
              ) {
              return bounded_interval_failure(
                Rows(RowLimit),
                progress,
                used + 1,
              )
            }
          }
          state.right_row = 0
          state.phase = BeginPair
          continue
        }
        guard producer_read_cell(
            state.right,
            state.right_row,
            state.right_operand.0,
          )
          is Some(raw_start) &&
          producer_read_cell(
            state.right,
            state.right_row,
            state.right_operand.1,
          )
          is Some(raw_end) else {
          return bounded_interval_failure(InvalidExecution, progress, used)
        }
        let start = match
          interval_clock(raw_start, state.timestamp, state.control) {
          Ok(value) => value
          Err(issue) =>
            return bounded_interval_failure(Rows(issue), progress, used + 1)
        }
        let end = match
          interval_clock(raw_end, state.timestamp, state.control) {
          Ok(value) if start < value => value
          Ok(_) =>
            return bounded_interval_failure(
              Rows(InvalidRows),
              progress,
              used + 1,
            )
          Err(issue) =>
            return bounded_interval_failure(Rows(issue), progress, used + 1)
        }
        if state.right_keys is Some(keys) {
          match
            collect_sort_keys(keys, state.control, 1, (row, term) => {
              require_prepared_cell(
                prepared_producer_cell(state.right, row, state.keys[term].1),
              )
            }) {
            Ok(_) => ()
            Err(issue) =>
              return bounded_interval_failure(Rows(issue), progress, used + 1)
          }
        }
        state.right_starts.push(start)
        state.right_ends.push(end)
        state.right_row += 1
        used += 1
        progress += 1
      }
      BeginPair => {
        if state.left_row == left_count {
          state.phase = FinishOutput
          continue
        }
        if state.right_row == right_count {
          state.phase = EmitRemainder
          continue
        }
        if state.visited >= state.search_ceiling {
          return bounded_interval_failure(Rows(RowLimit), progress, used)
        }
        if !spend_control(state.control, 1) {
          return bounded_interval_failure(Rows(RowLimit), progress, used + 1)
        }
        state.phase = CompareKey
        used += 1
      }
      CompareKey => {
        match interval_prepared_keys_match(state) {
          Ok(true) => state.phase = EvaluatePair
          Ok(false) => {
            state.visited += 1L
            state.right_row += 1
            state.phase = BeginPair
            progress += 1
          }
          Err(issue) =>
            return bounded_interval_failure(Rows(issue), progress, used + 1)
        }
        used += 1
      }
      EvaluatePair => {
        state.visited += 1L
        let temporal_match = if state.overlap {
          state.left_starts[state.left_row] < state.right_ends[state.right_row] &&
          state.right_starts[state.right_row] < state.left_ends[state.left_row]
        } else {
          state.right_starts[state.right_row] <=
          state.left_starts[state.left_row] &&
          state.left_starts[state.left_row] < state.right_ends[state.right_row]
        }
        if temporal_match {
          state.matched = true
        }
        if temporal_match &&
          (state.kind == @join.Inner || state.kind == @join.Left) {
          if !bounded_interval_schedule_output(
              state,
              Some(state.right_row),
              NextPair,
            ) {
            return bounded_interval_failure(Rows(RowLimit), progress, used)
          }
        } else {
          state.right_row += 1
          state.phase = BeginPair
        }
        used += 1
        progress += 1
      }
      EmitRemainder => {
        let emit = (state.kind == @join.Left && !state.matched) ||
          (state.kind == @join.Semi && state.matched) ||
          (state.kind == @join.Anti && !state.matched)
        if emit {
          if !bounded_interval_schedule_output(state, None, NextLeft) {
            return bounded_interval_failure(Rows(RowLimit), progress, used)
          }
        } else {
          state.left_row += 1
          state.right_row = 0
          state.matched = false
          state.phase = BeginPair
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
          producer_read_cell(state.left, state.left_row, source.1)
        } else {
          match state.emit_right {
            Some(row) => producer_read_cell(state.right, row, source.1)
            None => Some(Null)
          }
        }
        guard value is Some(value) && reserve_slots(state.workspace, 1) else {
          return bounded_interval_failure(Rows(RowLimit), progress, used)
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
              return bounded_interval_failure(
                InvalidExecution,
                progress,
                used + 1,
              )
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
          return bounded_interval_failure(InvalidExecution, progress, used)
        }
        if !reserve_slots(state.workspace, 1) {
          return bounded_interval_failure(Rows(RowLimit), progress, used)
        }
        let cell = state.output_row[state.column]
        if bounded_small_output_value(cell) {
          guard checked_ordered_output_value(
              cell,
              field.contract,
              state.admitted_limits,
            )
            is Some(checked) else {
            return bounded_interval_failure(InvalidExecution, progress, used)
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
            return bounded_interval_failure(InvalidExecution, progress, used)
          }
          state.output_recheck = Some(cursor)
        }
        used += 1
      }
      CommitOutputRow => {
        guard state.output is Some(output) else {
          return bounded_interval_failure(InvalidExecution, progress, used)
        }
        if state.output_charge is None {
          match
            start_bounded_output_row_charge(
              output,
              state.checked_row,
              state.workspace,
            ) {
            Err(OutputCapture(issue)) =>
              return bounded_interval_failure(
                Capture(issue),
                progress,
                used + 1,
              )
            Err(OutputWorkspace) =>
              return bounded_interval_failure(
                Rows(RowLimit),
                progress,
                used + 1,
              )
            Ok(cursor) => state.output_charge = Some(cursor)
          }
          used += 1
          continue
        }
        match advance_bounded_output_row_charge(state.output_charge.unwrap()) {
          Err(OutputCapture(issue)) =>
            return bounded_interval_failure(Capture(issue), progress, used + 1)
          Err(OutputWorkspace) =>
            return bounded_interval_failure(Rows(RowLimit), progress, used + 1)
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
        match state.emit_continuation {
          NextPair => {
            state.right_row += 1
            state.phase = BeginPair
          }
          NextLeft => {
            state.left_row += 1
            state.right_row = 0
            state.matched = false
            state.phase = BeginPair
          }
        }
        used += 1
        progress += 1
      }
      FinishOutput => {
        guard state.port is Some(port) else {
          return bounded_interval_failure(InvalidExecution, progress, used)
        }
        guard state.output is Some(output) else {
          return bounded_interval_failure(InvalidExecution, progress, used)
        }
        let rows = match finish_admitted_output(output) {
          Ok(value) => value
          Err(issue) =>
            return bounded_interval_failure(Capture(issue), progress, used + 1)
        }
        state.rows.val = Some(rows)
        state.phase = Terminal
        used += 1
        return match complete_trusted_output(port, ()) {
          Ok(value) => @bounded.Complete(value, progress, used)
          Err(issue) =>
            bounded_interval_failure(Completion(issue), progress, used)
        }
      }
      Terminal =>
        return bounded_interval_failure(InvalidExecution, progress, used)
    }
  }
  @bounded.Continue(progress, used)
}

///|
pub fn start_bounded_interval_join(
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
) -> Result[BoundedIntervalJoinExecution, BoundedIntervalJoinIssue] {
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
    is Some(@lower.IntervalJoinStep(kernel)) &&
    producer_read_matches_operation_input(left, owner, step, 0) &&
    producer_read_matches_operation_input(right, owner, step, 1) &&
    producer_read_has_cell_access(left) &&
    producer_read_has_cell_access(right) &&
    producer_read_row_count(left) <= max_rows &&
    producer_read_row_count(right) <= max_rows &&
    @lower.preparation_schema_at(
      @lower.bound_preparation(owner),
      @pipeline.Step(step),
    )
    is Some(output_schema) else {
    return Err(InvalidExecution)
  }
  let search_ceiling = match
    generated_interval_search_ceiling(generated, step) {
    Some(value) if value >= 0L => value
    _ => return Err(InvalidExecution)
  }
  let left_count = producer_read_row_count(left)
  let right_count = producer_read_row_count(right)
  if right_count != 0 &&
    left_count.to_int64() > search_ceiling / right_count.to_int64() {
    return Err(Rows(RowLimit))
  }
  let key_count = @lower.interval_join_key_count(kernel)
  let column_count = @lower.interval_join_field_count(kernel)
  let mut available_entries = max_entries
  if key_count < 0 || column_count < 0 || left_count > available_entries / 2 {
    return Err(Rows(RowLimit))
  }
  available_entries -= left_count * 2
  if right_count > available_entries / 2 {
    return Err(Rows(RowLimit))
  }
  available_entries -= right_count * 2
  if key_count > available_entries / 2 {
    return Err(Rows(RowLimit))
  }
  available_entries -= key_count * 2
  if column_count > available_entries / 2 {
    return Err(Rows(RowLimit))
  }
  let mut output_ceiling = max_rows
  if @lower.interval_join_output_limit(kernel) is Some(value) &&
    value < output_ceiling.to_int64() {
    if value < 0L {
      return Err(InvalidExecution)
    }
    output_ceiling = value.to_int()
  }
  if generated_join_output_ceiling(generated, step) is Some(value) &&
    value < output_ceiling.to_int64() {
    if value < 0L {
      return Err(InvalidExecution)
    }
    output_ceiling = value.to_int()
  }
  let control : ControlBudget = { remaining: max_work, max_frames, }
  let workspace = row_workspace(max_entries)
  let left_slots = left_count * 2
  let right_slots = right_count * 2
  let key_slots = key_count * 2
  let column_slots = column_count * 2
  if key_slots > max_entries - column_slots {
    return Err(Rows(RowLimit))
  }
  let metadata = key_slots + column_slots
  if !reserve_slots(workspace, metadata) ||
    !reserve_slots(workspace, left_slots) ||
    !reserve_slots(workspace, right_slots) {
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
      Some([
        trusted_output_relation_input(left),
        trusted_output_relation_input(right),
      ]),
    ) {
    Ok(value) => value
    Err(issue) => {
      cancel_admitted_output(output) |> ignore
      return Err(Completion(issue))
    }
  }
  let state : BoundedIntervalState = {
    left,
    right,
    kernel,
    keys: [],
    left_operand: (-1, None),
    right_operand: (-1, -1),
    columns: [],
    metadata_index: 0L,
    metadata_left: -1,
    metadata_lookup: None,
    output_schema,
    kind: @lower.interval_join_kind(kernel),
    overlap: @lower.interval_join_mode(kernel) == @join.Overlap,
    timestamp: @lower.interval_join_uses_timestamps(kernel),
    search_ceiling,
    output_ceiling,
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
    left_starts: [],
    left_ends: [],
    right_starts: [],
    right_ends: [],
    phase: PrepareCompletionPort,
    left_row: 0,
    right_row: 0,
    left_keys: None,
    right_keys: None,
    matched: false,
    visited: 0L,
    emitted: 0,
    emit_right: None,
    emit_continuation: NextPair,
    column: 0,
    output_row: [],
    checked_row: [],
    output_recheck: None,
    output_charge: None,
  }
  let (session, token) = @bounded.start(
    engine,
    state,
    bounded_interval_step,
    cleanup_bounded_interval_state,
    _ => {
      state.live.val = false
      true
    },
  )
  Ok({ session, token: Some(token), accepted, state, })
}

///|
pub fn advance_bounded_interval_join(
  value : BoundedIntervalJoinExecution,
  quantum : Int32,
) -> Result[BoundedIntervalJoinPoll, BoundedIntervalJoinIssue] {
  guard value.token is Some(token) else {
    return Err(Execution(@bounded.Terminal))
  }
  match @bounded.advance(value.session, token, quantum) {
    Err(issue) => Err(Execution(issue))
    Ok(@bounded.ContinueWith(next, progress~, work~)) => {
      value.token = Some(next)
      Ok(BoundedIntervalJoinContinue(progress~, work~))
    }
    Ok(@bounded.Completed(output, progress~, work~)) => {
      value.token = None
      value.accepted.val = true
      Ok(BoundedIntervalJoinComplete(output, progress~, work~))
    }
    Ok(@bounded.FailedWith(issue, progress~, work~)) => {
      value.token = None
      Ok(BoundedIntervalJoinFailed(issue, progress~, work~))
    }
    Ok(@bounded.StoppedWith(reason, progress~, work~)) => {
      value.token = None
      Ok(BoundedIntervalJoinStopped(reason, progress~, work~))
    }
  }
}

///|
pub fn cleanup_bounded_interval_join(
  value : BoundedIntervalJoinExecution,
) -> Result[Bool, BoundedIntervalJoinIssue] {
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
pub fn bounded_interval_join_cleanup_pending(
  value : BoundedIntervalJoinExecution,
) -> Bool {
  @bounded.cleanup_pending(value.session)
}
