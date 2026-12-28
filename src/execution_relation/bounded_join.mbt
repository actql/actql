///|
priv enum BoundedJoinPhase {
  PrepareCompletionPort
  ChargeInput
  ResolveKey
  ResolveKeySource
  ResolveField
  ChargeOutputName
  ResolveSource
  BeginPair
  BuildCell
  RecheckCell
  ChargeCell
  CommitRow
  FinishOutput
  Terminal
}

///|
priv struct BoundedJoinState {
  left : FixedRelationRead
  right : FixedRelationRead
  profile : @lower.PreparedInnerJoin
  output_schema : @schema.Schema
  output_ceiling : Int32
  synchronous_input : Bool
  control : ControlBudget
  workspace : RowWorkspace
  input_scan : BoundedBinaryInputScan
  pairs : BoundedJoinPairs
  admitted_limits : @admitted.Limits
  mut output : AdmittedOutput?
  rows : Ref[AdmittedOutputRows?]
  live : Ref[Bool]
  accepted : Ref[Bool]
  mut port : TrustedOutputPort[Unit]?
  mut port_preparation : TrustedOutputPreparation?
  mut names : Array[String]
  mut columns : Array[(Bool, Int32)]
  mut phase : BoundedJoinPhase
  mut field : Int32
  mut source_field : @schema.FieldName
  mut metadata_lookup : ChargedRowMetadataLookup?
  mut name_charge : RowNameCharge?
  mut output_name : String
  mut on_left : Bool
  mut column : Int32
  mut emitted : Int32
  mut checked_row : Array[@admitted.Value]
  mut pair : JoinPair?
  mut pending : @admitted.Value?
  mut output_recheck : @admitted.RecheckCursor?
  mut measure : SteppedValueMeasure?
  mut key_left_column : Int32
  mut reclamation_steps : Int64
}

///|
pub(all) enum BoundedJoinIssue {
  InvalidExecution
  InputLimit
  Rows(RowIssue)
  Capture(CaptureIssue)
  Completion(TrustedOutputIssue)
  Execution(@bounded.Issue)
}

///|
struct BoundedJoinExecution {
  session : @bounded.Session[
    BoundedJoinState,
    CompletedOutput,
    BoundedJoinIssue,
  ]
  mut token : @bounded.Token?
  accepted : Ref[Bool]
  state : BoundedJoinState
}

///|
fn bounded_join_state(value : BoundedJoinExecution) -> BoundedJoinState {
  value.state
}

///|
pub enum BoundedJoinPoll {
  BoundedJoinContinue(progress~ : Int64, work~ : Int64)
  BoundedJoinComplete(CompletedOutput, progress~ : Int64, work~ : Int64)
  BoundedJoinFailed(BoundedJoinIssue, progress~ : Int64, work~ : Int64)
  BoundedJoinStopped(@bounded.StopReason, progress~ : Int64, work~ : Int64)
}

///|
fn bounded_join_failure(
  issue : BoundedJoinIssue,
  progress : Int32,
  work : Int32,
) -> @bounded.KernelStep[CompletedOutput, BoundedJoinIssue] {
  @bounded.Failed(issue, progress, work)
}

///|
fn cleanup_bounded_join_state(state : BoundedJoinState) -> Bool {
  if state.port_preparation is Some(cursor) {
    cancel_trusted_output_preparation(cursor)
    state.port_preparation = None
  }
  cleanup_binary_input_scan(state.input_scan)
  cleanup_bounded_join_pairs(state.pairs)
  if state.metadata_lookup is Some(cursor) {
    close_row_metadata_lookup(cursor.lookup)
    state.metadata_lookup = None
  }
  if state.name_charge is Some(cursor) {
    close_row_name_charge(cursor)
    state.name_charge = None
  }
  if state.output_recheck is Some(cursor) {
    @admitted.cancel_recheck_runtime_value(cursor)
    state.output_recheck = None
  }
  if state.measure is Some(cursor) {
    clear_stepped_measure(cursor)
    state.measure = None
  }
  state.pending = None
  if state.output is Some(output) {
    let (released, removed) = reclaim_bounded_admitted_output_counted(
      output,
      state.accepted.val,
    )
    state.reclamation_steps += removed.to_int64()
    if !released {
      return false
    }
    state.output = None
  }
  state.names = []
  state.columns = []
  state.checked_row = []
  release_slots(state.workspace, state.workspace.live)
  if !state.accepted.val {
    state.rows.val = None
    state.live.val = false
  }
  true
}

///|
fn bounded_join_begin_cell_measure(
  state : BoundedJoinState,
  admitted : @admitted.Value,
) -> Bool {
  guard start_stepped_measure_result(Captured(admitted), state.workspace)
    is Some(cursor) else {
    return false
  }
  // Retain the cursor even if the additional name-frame reservation fails.
  state.measure = Some(cursor)
  if !push_stepped_measure(
      cursor,
      SteppedTextNext(state.names[state.column], 0),
    ) {
    return false
  }
  state.pending = Some(admitted)
  state.phase = ChargeCell
  true
}

///|
/// Borrow the input schema and preserve each candidate's original entry and
/// requested-name byte charges. The lookup owns its continuation until terminal
/// resolution or cleanup; no whole spelling is flattened or compared here.
fn bounded_join_metadata_column(
  state : BoundedJoinState,
) -> Result[Int32?, RowIssue] {
  if state.metadata_lookup is None {
    let schema = fixed_relation_read_schema(
      if state.on_left {
        state.left
      } else {
        state.right
      },
    )
    guard start_charged_row_metadata_lookup(
        schema,
        state.source_field,
        state.workspace,
        false,
      )
      is Some(cursor) else {
      return Err(RowLimit)
    }
    state.metadata_lookup = Some(cursor)
  }
  match
    advance_charged_row_metadata_lookup(
      state.metadata_lookup.unwrap(),
      state.control,
    ) {
    Ok(Some(column)) => {
      state.metadata_lookup = None
      Ok(Some(column))
    }
    other => other
  }
}

///|
// Only the bounded JOIN consumes these admitted cells. It rechecks both
// original inputs at slice and publication boundaries, and after any actual
// workspace reservation callback. No Host Read is held while reading cells.
fn join_current_supplied_cell(
  read : SuppliedRelationRead,
  row : Int32,
  column : Int32,
) -> @admitted.Value? {
  if read.synchronous_join {
    captured_cell(read.rows, row, column)
  } else {
    supplied_relation_read_cell(read, row, column)
  }
}

///|
fn join_current_cell(
  input : FixedRelationRead,
  row : Int32,
  column : Int32,
) -> Value? {
  match input {
    CompletedRelation(read) => producer_current_cell(read, row, column)
    SuppliedRelation(read) =>
      join_current_supplied_cell(read, row, column).map(capture)
  }
}

///|
fn bounded_join_step(
  state : BoundedJoinState,
  quantum : Int32,
  reader : @bounded.Reader,
) -> @bounded.KernelStep[CompletedOutput, BoundedJoinIssue] {
  let mut used = 0
  let mut progress = 0
  let mut last_check = -1
  let interval = @bounded.current_work_interval()
  while used < quantum {
    if @bounded.stop_requested(reader) is Some(reason) {
      return @bounded.Stopped(reason, progress, used)
    }
    if state.phase is FinishOutput ||
      (
        used != last_check &&
        (used == 0 || (state.synchronous_input && used % interval == 0))
      ) {
      if !bounded_binding_input_available(state.left) ||
        !bounded_binding_input_available(state.right) {
        return bounded_join_failure(InvalidExecution, progress, used)
      }
      last_check = used
    }
    match state.phase {
      PrepareCompletionPort => {
        guard state.port_preparation is Some(cursor) else {
          return bounded_join_failure(InvalidExecution, progress, used)
        }
        match advance_trusted_output_preparation(cursor) {
          Err(issue) =>
            return bounded_join_failure(Completion(issue), progress, used + 1)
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
                return bounded_join_failure(
                  Completion(issue),
                  progress,
                  used + 1,
                )
            }
            state.port_preparation = None
            state.phase = ChargeInput
          }
        }
        used += 1
      }
      ChargeInput => {
        match advance_binary_input_scan(state.input_scan, join_current=true) {
          Ok(true) => state.phase = ResolveKey
          Ok(false) => ()
          Err(ValueLimit) =>
            return bounded_join_failure(InputLimit, progress, used + 1)
          Err(ControlLimit) =>
            return bounded_join_failure(Rows(RowLimit), progress, used + 1)
          Err(WorkspaceLimit) =>
            return bounded_join_failure(Rows(RowLimit), progress, used + 1)
          Err(InputUnavailable) =>
            return bounded_join_failure(InvalidExecution, progress, used + 1)
        }
        used += 1
      }
      ResolveKey => {
        if state.field == @lower.inner_join_key_count(state.profile) {
          state.field = 0
          state.phase = ResolveField
          continue
        }
        guard @lower.inner_join_key_at(state.profile, state.field)
          is Some((left, _)) else {
          return bounded_join_failure(InvalidExecution, progress, used)
        }
        state.source_field = left
        state.on_left = true
        state.phase = ResolveKeySource
        used += 1
      }
      ResolveKeySource => {
        let column = match bounded_join_metadata_column(state) {
          Ok(None) => {
            used += 1
            continue
          }
          Ok(Some(column)) => column
          Err(issue) =>
            return bounded_join_failure(Rows(issue), progress, used + 1)
        }
        if column < 0 {
          return bounded_join_failure(InvalidExecution, progress, used + 1)
        }
        if state.on_left {
          state.key_left_column = column
          let (_, right) = @lower.inner_join_key_at(state.profile, state.field).unwrap()
          state.source_field = right
          state.on_left = false
        } else {
          if !reserve_slots(state.workspace, 3) {
            return bounded_join_failure(Rows(RowLimit), progress, used)
          }
          state.pairs.keys.push(
            if state.pairs.reversed {
              (column, state.key_left_column)
            } else {
              (state.key_left_column, column)
            },
          )
          state.pairs.orders.push({
            column: state.field,
            descending: false,
            nulls_first: true,
          })
          state.field += 1
          state.phase = ResolveKey
        }
        used += 1
      }
      ResolveField => {
        if state.field == @lower.inner_join_field_count(state.profile) {
          state.phase = BeginPair
          continue
        }
        guard @lower.inner_join_field_at(state.profile, state.field)
          is Some(field) else {
          return bounded_join_failure(InvalidExecution, progress, used)
        }
        let (on_left, source) = match field.input {
          @schema.Qualified(side, name) =>
            (side == @schema.Left, @schema.Unqualified(name))
          _ => return bounded_join_failure(InvalidExecution, progress, used)
        }
        // Lowering constructs projection entries in exact output-schema order.
        // Borrow the admitted spelling, including scoped names, without copying.
        guard @schema.field_reference_name_at(state.output_schema, state.field)
          is Some(name) else {
          return bounded_join_failure(InvalidExecution, progress, used)
        }
        if !spend_control(state.control, 1) {
          return bounded_join_failure(Rows(RowLimit), progress, used)
        }
        guard start_row_name_charge(name, state.workspace) is Some(cursor) else {
          return bounded_join_failure(Rows(RowLimit), progress, used)
        }
        state.name_charge = Some(cursor)
        state.output_name = name
        state.source_field = source
        state.on_left = on_left
        state.phase = ChargeOutputName
        used += 1
      }
      ChargeOutputName => {
        guard state.name_charge is Some(cursor) else {
          return bounded_join_failure(InvalidExecution, progress, used)
        }
        match advance_row_name_charge(cursor, Some(state.control), None) {
          Err(issue) =>
            return bounded_join_failure(Rows(issue), progress, used + 1)
          Ok(false) => ()
          Ok(true) => {
            state.name_charge = None
            state.phase = ResolveSource
          }
        }
        used += 1
      }
      ResolveSource => {
        let column = match bounded_join_metadata_column(state) {
          Ok(None) => {
            used += 1
            continue
          }
          Ok(Some(column)) => column
          Err(issue) =>
            return bounded_join_failure(Rows(issue), progress, used + 1)
        }
        if column < 0 {
          return bounded_join_failure(InvalidExecution, progress, used + 1)
        }
        if !reserve_slots(state.workspace, 3) {
          return bounded_join_failure(Rows(RowLimit), progress, used)
        }
        state.names.push(state.output_name)
        state.columns.push((state.on_left, column))
        state.field += 1
        state.phase = ResolveField
        used += 1
      }
      BeginPair => {
        match advance_bounded_join_pairs(state.pairs) {
          Err(issue) =>
            return bounded_join_failure(Rows(issue), progress, used + 1)
          Ok(JoinPairContinue) => ()
          Ok(JoinPairsComplete) => state.phase = FinishOutput
          Ok(JoinPairReady(pair)) => {
            guard state.output is Some(output) else {
              return bounded_join_failure(InvalidExecution, progress, used)
            }
            if state.emitted >= state.output_ceiling ||
              !output.buffer.open ||
              output.buffer.reading ||
              !reserve_slots(state.workspace, 2) {
              return bounded_join_failure(Rows(RowLimit), progress, used + 1)
            }
            if !charge_node(
                output.buffer.budget,
                1,
                storage=Some(estimated_row_storage_bytes(state.names.length())),
              ) {
              return bounded_join_failure(
                Capture(CaptureLimit),
                progress,
                used + 1,
              )
            }
            state.pair = Some(
              if state.pairs.reversed {
                { left: pair.right, right: pair.left, }
              } else {
                pair
              },
            )
            state.checked_row = []
            state.column = 0
            state.phase = BuildCell
          }
        }
        used += 1
      }
      BuildCell => {
        if state.column == state.columns.length() {
          state.phase = CommitRow
          continue
        }
        let source = state.columns[state.column]
        guard state.pair is Some(pair) &&
          @schema.field_at(state.output_schema, state.column) is Some(field) else {
          return bounded_join_failure(InvalidExecution, progress, used)
        }
        let input = if source.0 { state.left } else { state.right }
        let row = if source.0 { pair.left } else { pair.right }
        if !spend_control(state.control, 1) ||
          !reserve_slots(state.workspace, 1) {
          return bounded_join_failure(Rows(RowLimit), progress, used)
        }
        let admitted = match row {
          None => {
            if !field.contract.nullable {
              return bounded_join_failure(InvalidExecution, progress, used)
            }
            @admitted.null_value()
          }
          Some(row) =>
            match
              (match input {
                CompletedRelation(read) =>
                  producer_current_admitted_cell(read, row, source.1)
                SuppliedRelation(read) =>
                  join_current_supplied_cell(read, row, source.1)
              }) {
              // The exact checked join projection preserves the source domain,
              // with only a nullable lift for an outer side.
              Some(value) => value
              None => {
                guard join_current_cell(input, row, source.1) is Some(value) else {
                  return bounded_join_failure(InvalidExecution, progress, used)
                }
                if !bounded_small_output_value(value) {
                  guard start_ordered_output_value_recheck(
                      value,
                      field.contract,
                      state.admitted_limits,
                    )
                    is Some(cursor) else {
                    return bounded_join_failure(
                      InvalidExecution,
                      progress,
                      used,
                    )
                  }
                  state.output_recheck = Some(cursor)
                  state.phase = RecheckCell
                  used += 1
                  continue
                }
                guard checked_ordered_output_value(
                    value,
                    field.contract,
                    state.admitted_limits,
                  )
                  is Some(checked) else {
                  return bounded_join_failure(InvalidExecution, progress, used)
                }
                checked.value
              }
            }
        }
        if !bounded_join_begin_cell_measure(state, admitted) {
          return bounded_join_failure(Rows(RowLimit), progress, used)
        }
        used += 1
      }
      RecheckCell => {
        guard state.output_recheck is Some(cursor) else {
          return bounded_join_failure(InvalidExecution, progress, used)
        }
        match @admitted.advance_recheck_runtime_value(cursor) {
          RecheckContinue => ()
          RecheckFailed =>
            return bounded_join_failure(InvalidExecution, progress, used + 1)
          RecheckComplete(checked, _, _) => {
            state.output_recheck = None
            if !bounded_join_begin_cell_measure(state, checked.value) {
              return bounded_join_failure(Rows(RowLimit), progress, used + 1)
            }
          }
        }
        used += 1
      }
      ChargeCell => {
        guard state.output is Some(output) && state.measure is Some(cursor) else {
          return bounded_join_failure(InvalidExecution, progress, used)
        }
        if !spend_control(state.control, 1) {
          return bounded_join_failure(Rows(RowLimit), progress, used + 1)
        }
        match advance_stepped_measure_result(cursor, output.buffer.budget) {
          SteppedMeasureContinue => ()
          SteppedMeasureLimit =>
            return bounded_join_failure(
              Capture(CaptureLimit),
              progress,
              used + 1,
            )
          SteppedMeasureWorkspaceLimit =>
            return bounded_join_failure(Rows(RowLimit), progress, used + 1)
          SteppedMeasureComplete => {
            clear_stepped_measure(cursor)
            state.measure = None
            state.checked_row.push(state.pending.unwrap())
            state.pending = None
            state.column += 1
            state.phase = BuildCell
          }
        }
        used += 1
      }
      CommitRow => {
        guard state.output is Some(output) else {
          return bounded_join_failure(InvalidExecution, progress, used)
        }
        if !output.buffer.open || output.buffer.reading {
          return bounded_join_failure(InvalidExecution, progress, used)
        }
        // The complete row and every original cell occurrence were measured
        // above. Fund that cumulative output on this task before transfer.
        if !fund_output_retention(
            output.buffer.budget,
            output.buffer.budget.nodes,
            output.buffer.budget.text,
          ) ||
          !output.buffer.open ||
          output.buffer.reading {
          return bounded_join_failure(Capture(CaptureLimit), progress, used)
        }
        output.buffer.rows.push(state.checked_row)
        release_slots(state.workspace, 2 + state.checked_row.length())
        state.checked_row = []
        state.pair = None
        state.emitted += 1
        state.phase = BeginPair
        progress += 1
        used += 1
      }
      FinishOutput => {
        guard state.port is Some(port) else {
          return bounded_join_failure(InvalidExecution, progress, used)
        }
        guard state.output is Some(output) else {
          return bounded_join_failure(InvalidExecution, progress, used)
        }
        let rows = match finish_admitted_output(output) {
          Ok(value) => value
          Err(issue) =>
            return bounded_join_failure(Capture(issue), progress, used + 1)
        }
        state.rows.val = Some(rows)
        state.phase = Terminal
        used += 1
        return match complete_trusted_output(port, ()) {
          Ok(value) => @bounded.Complete(value, progress, used)
          Err(issue) => bounded_join_failure(Completion(issue), progress, used)
        }
      }
      Terminal => return bounded_join_failure(InvalidExecution, progress, used)
    }
  }
  if !bounded_binding_input_available(state.left) ||
    !bounded_binding_input_available(state.right) {
    return bounded_join_failure(InvalidExecution, progress, used)
  }
  @bounded.Continue(progress, used)
}

///|
pub fn start_bounded_join(
  engine : @bounded.Control,
  generated : GeneratedSequence,
  left : TrustedOutputInput,
  right : TrustedOutputInput,
  max_rows : Int32,
  input_values : ValueLimits,
  output_values : ValueLimits,
  max_work : Int32,
  max_frames : Int32,
  max_entries : Int32,
  max_name_bytes : Int32,
) -> Result[BoundedJoinExecution, BoundedJoinIssue] {
  if max_rows < 0 ||
    max_work < 0 ||
    max_frames < 0 ||
    max_entries < 0 ||
    max_name_bytes < 0 {
    return Err(InvalidExecution)
  }
  guard fixed_relation_read_from_trusted(left) is Some(left) &&
    fixed_relation_read_from_trusted(right) is Some(right) else {
    return Err(InvalidExecution)
  }
  let owner = @lower.sequence_owner(generated.sequence)
  guard generated_sequence_step_index_at(generated, 0) is Some(step) &&
    generated_sequence_step_index_at(generated, 1) is None &&
    @lower.sequence_step(generated.sequence, step)
    is Some(@lower.JoinStep(kernel)) &&
    fixed_relation_read_matches_operation_input(left, owner, step, 0) &&
    fixed_relation_read_matches_operation_input(right, owner, step, 1) &&
    bounded_binding_input_available(left) &&
    bounded_binding_input_available(right) &&
    @lower.preparation_schema_at(
      @lower.bound_preparation(owner),
      @pipeline.Step(step),
    )
    is Some(output_schema) else {
    return Err(InvalidExecution)
  }
  let left_count = fixed_relation_read_row_count(left)
  let right_count = fixed_relation_read_row_count(right)
  if left_count > max_rows || right_count > max_rows {
    return Err(Rows(RowLimit))
  }
  let profile = @lower.join_kernel_profile(kernel)
  let mut ceiling = max_rows
  if @lower.join_kernel_output_limit(kernel) is Some(limit) &&
    limit < ceiling.to_int64() {
    if limit < 0L {
      return Err(InvalidExecution)
    }
    ceiling = limit.to_int()
  }
  if generated_join_output_ceiling(generated, step) is Some(limit) &&
    limit < ceiling.to_int64() {
    if limit < 0L {
      return Err(InvalidExecution)
    }
    ceiling = limit.to_int()
  }
  let width = @lower.inner_join_field_count(profile)
  if width > (max_entries - 2) / 3 ||
    width != @schema.field_count(output_schema) {
    return Err(Rows(RowLimit))
  }
  let after_reservation = Some(() => {
    bounded_binding_input_available(left) &&
    bounded_binding_input_available(right)
  })
  let (workspace, array_workspace) = if generated.working is Some(growth) &&
    growth.retained_outputs is Some(_) {
    // Each input supplies one NULL marker. The right side may keep one
    // match marker, and a sort retains two index arrays for one side.
    // Only the existing byte-metered path can fund these row-scaled arrays
    // separately. Its shared growth owner charges them along with the
    // ordinary workspace, whose configured entry ceiling remains exact.
    let pair_entries = 4L * (left_count.to_int64() + right_count.to_int64())
    (
      { ..working_row_workspace(generated, max_entries), after_reservation, },
      {
        ..working_row_workspace(
          generated,
          Int64::min(2147483647L, pair_entries).to_int(),
        ),
        after_reservation,
      },
    )
  } else {
    let workspace = { ..row_workspace(max_entries), after_reservation, }
    (workspace, workspace)
  }
  // Existing key/order roots plus the optional immutable source reference.
  if !reserve_slots(workspace, 3) {
    return Err(Rows(RowLimit))
  }
  let control : ControlBudget = { remaining: max_work, max_frames, }
  let reversed = @lower.inner_join_kind(profile) == @join.Right
  let keys = []
  let text_source = match
    prepare_bounded_comparison_text_source(
      if reversed {
        right
      } else {
        left
      },
      if reversed {
        left
      } else {
        right
      },
      keys,
      workspace,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Rows(ordering_row_issue(issue)))
  }
  let pairs : BoundedJoinPairs = {
    reversed,
    left: if reversed {
      right
    } else {
      left
    },
    right: if reversed {
      left
    } else {
      right
    },
    profile,
    control,
    workspace,
    array_workspace,
    engine,
    keys,
    orders: [],
    text_source,
    comparison: {
      left: 0,
      right: 0,
      terms: 0,
      term: 0,
      phase: -1,
      offset: 0,
      charge: { offset: 0, next: 0, remaining: 0, },
      tree: NoRowComparison,
    },
    phase: ValidateSide,
    on_left: true,
    row: 0,
    key: 0,
    row_null: false,
    left_nulls: [],
    right_nulls: [],
    right_matches: [],
    sorter: None,
    index: [],
    position: 0,
    representative: None,
    duplicate: None,
    left_row: 0,
    low: 0,
    high: 0,
    matched: false,
  }
  guard binary_binding_input_scan(left, right, input_values, control, workspace)
    is Some(input_scan) else {
    return Err(InvalidExecution)
  }
  let budget = match value_budget(output_values, after_reservation~) {
    Ok(value) => value
    Err(issue) => return Err(Capture(issue))
  }
  budget.retention = generated.working
  // A join without an authored projection has a checked scoped schema.
  // Keep that exact private layout for its qualified consumer; it is not
  // an externally supplied object and must not pass the object-only importer.
  let output : AdmittedOutput = {
    owner,
    target: @pipeline.Step(step),
    buffer: {
      schema: output_schema,
      max_rows: ceiling,
      budget,
      rows: [],
      presence_rows: [],
      open: true,
      reading: false,
      reclaiming: false,
      columns: None,
      deferred_reclamation: true,
    },
  }
  let rows : Ref[AdmittedOutputRows?] = Ref(None)
  let live = Ref(true)
  let accepted = Ref(false)
  let completion = generated_completion_preparation(generated)
  // The bounded Join binds its original operation ports above. A fused
  // prefix can leave other inputs in the enclosing Stage.
  let completion = if generated.selected_prefix_end == Some(step) {
    { ..completion, selected_step: Some(step), }
  } else {
    completion
  }
  let port_preparation = match
    start_trusted_output_preparation(
      completion,
      @pipeline.Step(step),
      max_entries,
      max_name_bytes,
      Some([
        trusted_output_fixed_relation_input(left),
        trusted_output_fixed_relation_input(right),
      ]),
    ) {
    Ok(value) => value
    Err(issue) => {
      cancel_admitted_output(output) |> ignore
      return Err(Completion(issue))
    }
  }
  let state : BoundedJoinState = {
    left,
    right,
    profile,
    output_schema,
    output_ceiling: ceiling,
    synchronous_input: (left is SuppliedRelation(read) && read.synchronous_join) ||
    (right is SuppliedRelation(read) && read.synchronous_join),
    control,
    workspace,
    input_scan,
    pairs,
    admitted_limits: {
      max_nodes: output_values.max_nodes,
      max_depth: output_values.max_depth,
      max_text_bytes: output_values.max_text_bytes,
    },
    output: Some(output),
    rows,
    live,
    accepted,
    port: None,
    port_preparation: Some(port_preparation),
    names: [],
    columns: [],
    phase: PrepareCompletionPort,
    field: 0,
    source_field: @schema.Unqualified(""),
    metadata_lookup: None,
    name_charge: None,
    output_name: "",
    on_left: true,
    column: 0,
    emitted: 0,
    checked_row: [],
    pair: None,
    pending: None,
    output_recheck: None,
    measure: None,
    key_left_column: 0,
    reclamation_steps: 0L,
  }
  let (session, token) = @bounded.start(
    engine,
    state,
    bounded_join_step,
    cleanup_bounded_join_state,
    _ => {
      state.live.val = false
      true
    },
  )
  Ok({ session, token: Some(token), accepted, state, })
}

///|
pub fn advance_bounded_join(
  value : BoundedJoinExecution,
  quantum : Int32,
) -> Result[BoundedJoinPoll, BoundedJoinIssue] {
  guard value.token is Some(token) else {
    return Err(Execution(@bounded.Terminal))
  }
  match @bounded.advance(value.session, token, quantum) {
    Err(issue) => Err(Execution(issue))
    Ok(@bounded.ContinueWith(next, progress~, work~)) => {
      value.token = Some(next)
      Ok(BoundedJoinContinue(progress~, work~))
    }
    Ok(@bounded.Completed(output, progress~, work~)) => {
      reset_bounded_row_comparison(value.state.pairs.comparison)
      value.token = None
      value.accepted.val = true
      Ok(BoundedJoinComplete(output, progress~, work~))
    }
    Ok(@bounded.FailedWith(issue, progress~, work~)) => {
      reset_bounded_row_comparison(value.state.pairs.comparison)
      value.token = None
      let issue : BoundedJoinIssue = if value.state.workspace.growth
        is Some(growth) &&
        growth.failed &&
        (
          !bounded_binding_input_available(value.state.left) ||
          !bounded_binding_input_available(value.state.right)
        ) {
        InvalidExecution
      } else {
        issue
      }
      Ok(BoundedJoinFailed(issue, progress~, work~))
    }
    Ok(@bounded.StoppedWith(reason, progress~, work~)) => {
      reset_bounded_row_comparison(value.state.pairs.comparison)
      value.token = None
      Ok(BoundedJoinStopped(reason, progress~, work~))
    }
  }
}

///|
/// Confirm stop on the same JOIN without advancing it or releasing its inputs.
pub fn confirm_bounded_join_stop(value : BoundedJoinExecution) -> Bool {
  if value.token is Some(token) &&
    @bounded.confirm_requested_stop(value.session, token) {
    reset_bounded_row_comparison(value.state.pairs.comparison)
    value.token = None
  }
  @bounded.session_stopped(value.session)
}

///|
/// Observe outstanding custody independently from cleanup's change result.
pub fn bounded_join_cleanup_pending(value : BoundedJoinExecution) -> Bool {
  @bounded.cleanup_pending(value.session)
}

///|
/// Count only removed private references while the original stopped JOIN
/// still owns an unpublished buffer with finite cleanup ready to continue.
pub fn bounded_join_cleanup_continuation(value : BoundedJoinExecution) -> Int64 {
  if !@bounded.session_stopped(value.session) ||
    value.accepted.val ||
    !@bounded.cleanup_pending(value.session) {
    return -1L
  }
  guard value.state.output is Some(output) &&
    !output.buffer.open &&
    output.buffer.reclaiming &&
    !output.buffer.reading else {
    return -1L
  }
  value.state.reclamation_steps
}

///|
pub fn cleanup_bounded_join(
  value : BoundedJoinExecution,
) -> Result[Bool, BoundedJoinIssue] {
  let changed = match @bounded.cleanup(value.session) {
    Ok(changed) => changed
    Err(issue) => return Err(Execution(issue))
  }
  let state = bounded_join_state(value)
  if !@bounded.cleanup_pending(value.session) &&
    (state.input_scan.frames.length() != 0 || state.workspace.live != 0) {
    return Err(InvalidExecution)
  }
  Ok(changed)
}
