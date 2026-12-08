///|
/// Indexed parent-major nest over two managed reads, with the semantics of
/// `evaluate_nest_rows`: NULL keys never match, parent duplicates stay
/// separate occurrences, and each parent's items follow the resolved child
/// order. Admission, name resolution, the child index sort, every key
/// prepared-key comparison, match collection, item construction, envelope
/// measurement and output cells advance one bounded step at a time. The
/// nested array is built in place, and its envelope measurement and output
/// contract check and logical output charge advance between value nodes and
/// bounded Text chunks.
priv enum BoundedNestPhase {
  PrepareCompletionPort
  ChargeInput
  ResolveKey
  ResolveOrder
  ResolveField
  ResolveOutput
  SeedChild
  SortChild
  InitGrouped
  BeginParent
  CheckNull
  SearchChild
  MatchChild
  ChargeRow
  BuildItem
  MeasureNested
  CheckAttached
  BuildCell
  CommitRow
  FinishOutput
  Terminal
}

///|
priv struct BoundedNestState {
  parent : ProducerRead
  child : ProducerRead
  kernel : @lower.PreparedNestKernel
  output_schema : @schema.Schema
  item_limit : Int64
  grouped_limit : Int64
  attached_limit : Int64
  control : ControlBudget
  workspace : RowWorkspace
  value_output : ValueBudget
  input_scan : BoundedBinaryInputScan
  admitted_limits : @admitted.Limits
  mut output : AdmittedOutput?
  rows : Ref[AdmittedOutputRows?]
  live : Ref[Bool]
  accepted : Ref[Bool]
  mut port : TrustedOutputPort[Unit]?
  mut port_preparation : TrustedOutputPreparation?
  mut metadata_lookup : ChargedRowMetadataLookup?
  mut metadata_started : Bool
  mut metadata_part : Int32
  mut metadata_left : Int32
  mut metadata_offset : Int32
  mut name_charge : RowNameCharge?
  keys : Array[(Int32, Int32)]
  // Key terms first, then the resolved child order terms.
  terms : Array[ColumnOrder]
  term_columns : Array[Int32]
  projection : Array[(String, Int32)]
  names : Array[String]
  output_columns : Array[Int32?]
  attachment_columns : Array[Int32]
  mut parent_keys : PreparedSortKeys?
  mut child_keys : PreparedSortKeys?
  pending : PendingUnits
  mut phase : BoundedNestPhase
  mut index : Int32
  mut charging : Bool
  mut seed : Array[Int32]
  mut sorter : AggregateMergeSort[Int32]?
  mut child_index : Array[Int32]
  grouped : Array[Bool]
  mut grouped_bytes : Int64
  mut attached_bytes : Int64
  // The current parent row.
  mut parent_row : Int32
  mut low : Int32
  mut high : Int32
  mut position : Int32
  matches : Array[Int32]
  mut item : Int32
  mut item_column : Int32
  mut entries : Array[(String, @admitted.Value)]
  mut builder : @admitted.ArrayBuilder?
  mut measure : LogicalMeasureCursor?
  mut recheck : @admitted.RecheckCursor?
  mut nested : Value
  mut nested_bytes : Int64
  mut column : Int32
  mut output_row_open : Bool
  mut output_row : Array[@admitted.Value]
  mut output_pending : @admitted.CheckedValue?
  mut output_measure : SteppedValueMeasure?
}

///|
pub(all) enum BoundedNestIssue {
  InvalidExecution
  InputLimit
  Rows(RowIssue)
  Capture(CaptureIssue)
  Completion(TrustedOutputIssue)
  Execution(@bounded.Issue)
}

///|
struct BoundedNestExecution {
  session : @bounded.Session[
    BoundedNestState,
    CompletedOutput,
    BoundedNestIssue,
  ]
  mut token : @bounded.Token?
  accepted : Ref[Bool]
  state : BoundedNestState
}

///|
pub enum BoundedNestPoll {
  BoundedNestContinue(progress~ : Int64, work~ : Int64)
  BoundedNestComplete(CompletedOutput, progress~ : Int64, work~ : Int64)
  BoundedNestFailed(BoundedNestIssue, progress~ : Int64, work~ : Int64)
  BoundedNestStopped(@bounded.StopReason, progress~ : Int64, work~ : Int64)
}

///|
fn bounded_nest_failure(
  issue : BoundedNestIssue,
  progress : Int32,
  work : Int32,
) -> @bounded.KernelStep[CompletedOutput, BoundedNestIssue] {
  @bounded.Failed(issue, progress, work)
}

///|
fn cleanup_bounded_nest_state(state : BoundedNestState) -> Bool {
  if state.metadata_lookup is Some(cursor) {
    close_row_metadata_lookup(cursor.lookup)
    state.metadata_lookup = None
  }
  if state.name_charge is Some(cursor) {
    close_row_name_charge(cursor)
    state.name_charge = None
  }
  if state.port_preparation is Some(cursor) {
    cancel_trusted_output_preparation(cursor)
    state.port_preparation = None
  }
  cleanup_binary_input_scan(state.input_scan)
  if state.sorter is Some(sorter) {
    close_aggregate_merge_sort(sorter)
    state.sorter = None
  }
  if state.output is Some(output) {
    if !reclaim_bounded_admitted_output(output, state.accepted.val) {
      return false
    }
    state.output = None
  }
  state.seed = []
  state.parent_keys = None
  state.child_keys = None
  state.child_index = []
  state.grouped.clear()
  state.keys.clear()
  state.terms.clear()
  state.term_columns.clear()
  state.projection.clear()
  state.names.clear()
  state.output_columns.clear()
  state.attachment_columns.clear()
  state.matches.clear()
  bounded_nest_release_value(state)
  state.entries = []
  if state.output_measure is Some(cursor) {
    clear_stepped_measure(cursor)
    state.output_measure = None
  }
  state.output_pending = None
  state.output_row = []
  state.output_row_open = false
  release_slots(state.workspace, state.workspace.live)
  if !state.accepted.val {
    state.rows.val = None
    state.live.val = false
  }
  true
}

///|
fn bounded_nest_metadata_column(
  state : BoundedNestState,
  parent : Bool,
  field : @schema.FieldName,
) -> Result[Int32?, RowIssue] {
  if state.metadata_lookup is None {
    guard start_charged_row_metadata_lookup(
        producer_read_schema(if parent { state.parent } else { state.child }),
        field,
        state.workspace,
        true,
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
    Err(issue) => Err(issue)
    Ok(None) => Ok(None)
    Ok(Some(column)) => {
      state.metadata_lookup = None
      if column < 0 {
        Err(InvalidRows)
      } else {
        Ok(Some(column))
      }
    }
  }
}

///|
/// Parent rows are non-negative; child rows are encoded as `-1 - row`.
fn bounded_nest_cell(
  state : BoundedNestState,
  row : Int32,
  term : Int32,
) -> Value? {
  if term < state.keys.length() {
    if row >= 0 {
      prepared_producer_cell(state.parent, row, state.keys[term].0)
    } else {
      prepared_producer_cell(state.child, -1 - row, state.keys[term].1)
    }
  } else if row < 0 {
    prepared_producer_cell(state.child, -1 - row, state.term_columns[term])
  } else {
    None
  }
}

///|
fn bounded_nest_compare(
  state : BoundedNestState,
  left : Int32,
  right : Int32,
  terms : Int32,
) -> Result[Int32, RowIssue] {
  let first = if left >= 0 {
    state.parent_keys.unwrap()
  } else {
    state.child_keys.unwrap()
  }
  let second = if right >= 0 {
    state.parent_keys.unwrap()
  } else {
    state.child_keys.unwrap()
  }
  compare_prepared_sort_keys(
    first,
    if left >= 0 {
      left
    } else {
      -1 - left
    },
    second,
    if right >= 0 {
      right
    } else {
      -1 - right
    },
    state.terms,
    terms,
  )
}

///|
/// Pay previously decided units, one per advance. Returns true when paid.
fn bounded_nest_pay(state : BoundedNestState, units : Int32) -> Bool? {
  if !state.charging {
    state.pending.remaining = units
    state.charging = true
  }
  match pay_pending_unit(state.pending, state.control) {
    Err(_) => None
    Ok(false) => Some(false)
    Ok(true) => {
      state.charging = false
      Some(true)
    }
  }
}

///|
/// Drop the unpublished nested value and every builder or cursor that still
/// references it or its parts.
fn bounded_nest_release_value(state : BoundedNestState) -> Unit {
  if state.builder is Some(builder) {
    @admitted.cancel_array_value(builder) |> ignore
    state.builder = None
  }
  if state.measure is Some(cursor) {
    clear_logical_measure(cursor)
    state.measure = None
  }
  if state.recheck is Some(cursor) {
    @admitted.cancel_recheck_runtime_value(cursor)
    state.recheck = None
  }
  state.nested = Null
}

///|
/// One step of `measure_nest_value`: the envelope check, one logical measure
/// node, or the final weight charge. Returns the wire bytes when measured.
fn bounded_nest_measure_step(
  state : BoundedNestState,
  value : Value,
  ceiling : Int64,
  used : Int64,
) -> Result[Int64?, RowIssue] {
  let cursor = match state.measure {
    Some(cursor) => cursor
    None => {
      if ceiling < 0L || used < 0L || used > ceiling {
        return Err(NestEnvelope(Measurement))
      }
      match
        start_logical_measure(
          value,
          state.control.remaining.to_int64(),
          2147483647,
          state.value_output.limits.max_nodes,
          state.value_output.limits.max_depth,
        ) {
        Ok(cursor) => {
          state.measure = Some(cursor)
          return Ok(None)
        }
        Err(LogicalWorkLimit) => return Err(RowLimit)
        Err(_) => return Err(NestEnvelope(Measurement))
      }
    }
  }
  match advance_logical_measure(cursor) {
    Ok(None) => Ok(None)
    Ok(Some(measured)) => {
      state.measure = None
      if !spend_control_bytes(state.control, measured.weight) {
        return Err(RowLimit)
      }
      Ok(Some(measured.wire_bytes.to_int64()))
    }
    Err(issue) => {
      state.measure = None
      Err(
        if issue is LogicalWorkLimit {
          RowLimit
        } else {
          NestEnvelope(Measurement)
        },
      )
    }
  }
}

///|
fn bounded_nest_step(
  state : BoundedNestState,
  quantum : Int32,
  reader : @bounded.Reader,
) -> @bounded.KernelStep[CompletedOutput, BoundedNestIssue] {
  let mut used = 0
  let mut progress = 0
  let kernel = state.kernel
  let key_count = @lower.nest_kernel_key_count(kernel)
  let order_count = @lower.nest_kernel_order_count(kernel)
  let field_count = @lower.nest_kernel_field_count(kernel)
  let output_width = @schema.field_count(state.output_schema)
  let into = @lower.nest_kernel_into(kernel)
  let child_count = producer_read_row_count(state.child)
  let parent_count = producer_read_row_count(state.parent)
  let row_limit = fn(used : Int32) {
    bounded_nest_failure(Rows(RowLimit), progress, used + 1)
  }
  while used < quantum {
    if @bounded.stop_requested(reader) is Some(reason) {
      return @bounded.Stopped(reason, progress, used)
    }
    if !producer_read_available(state.parent) ||
      !producer_read_available(state.child) {
      return bounded_nest_failure(InvalidExecution, progress, used)
    }
    match state.phase {
      PrepareCompletionPort => {
        guard state.port_preparation is Some(cursor) else {
          return bounded_nest_failure(InvalidExecution, progress, used)
        }
        match advance_trusted_output_preparation(cursor) {
          Err(issue) =>
            return bounded_nest_failure(Completion(issue), progress, used + 1)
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
                return bounded_nest_failure(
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
        match advance_binary_input_scan(state.input_scan) {
          Ok(true) => state.phase = ResolveKey
          Ok(false) => ()
          Err(ValueLimit) =>
            return bounded_nest_failure(InputLimit, progress, used + 1)
          Err(ControlLimit) | Err(WorkspaceLimit) => return row_limit(used)
          Err(InputUnavailable) =>
            return bounded_nest_failure(InvalidExecution, progress, used + 1)
        }
        used += 1
      }
      ResolveKey => {
        if state.index >= key_count {
          state.index = 0
          state.phase = ResolveOrder
          continue
        }
        if !state.metadata_started {
          if !reserve_slots(state.workspace, 2) ||
            !spend_control(state.control, 1) {
            return row_limit(used)
          }
          state.metadata_started = true
        }
        let pair = @lower.nest_kernel_key_at(kernel, state.index).unwrap()
        match
          bounded_nest_metadata_column(
            state,
            state.metadata_part == 0,
            if state.metadata_part == 0 {
              pair.left
            } else {
              pair.right
            },
          ) {
          Err(issue) =>
            return bounded_nest_failure(Rows(issue), progress, used + 1)
          Ok(None) => {
            used += 1
            continue
          }
          Ok(Some(column)) => {
            if state.metadata_part == 0 {
              state.metadata_left = column
              state.metadata_part = 1
              used += 1
              continue
            }
            state.keys.push((state.metadata_left, column))
            state.term_columns.push(column)
          }
        }
        state.terms.push({
          column: state.terms.length(),
          descending: false,
          nulls_first: true,
        })
        state.metadata_part = 0
        state.metadata_started = false
        state.index += 1
        used += 1
      }
      ResolveOrder => {
        if state.index >= order_count {
          state.index = 0
          state.phase = ResolveField
          continue
        }
        if !state.metadata_started {
          if !reserve_slots(state.workspace, 1) ||
            !spend_control(state.control, 1) {
            return row_limit(used)
          }
          state.metadata_started = true
        }
        let term = @lower.nest_kernel_order_at(kernel, state.index).unwrap()
        let column = match
          bounded_nest_metadata_column(state, false, term.field) {
          Ok(None) => {
            used += 1
            continue
          }
          Ok(Some(value)) => value
          Err(issue) =>
            return bounded_nest_failure(Rows(issue), progress, used + 1)
        }
        state.terms.push({
          column: state.terms.length(),
          descending: term.descending,
          nulls_first: term.nulls_first,
        })
        state.term_columns.push(column)
        state.metadata_started = false
        state.index += 1
        used += 1
      }
      ResolveField => {
        if state.index >= field_count {
          if output_width > (state.workspace.limit - state.workspace.live) / 3 ||
            !reserve_slots(state.workspace, output_width * 3) {
            return row_limit(used)
          }
          state.index = 0
          state.phase = ResolveOutput
          used += 1
          continue
        }
        if !state.metadata_started {
          if !reserve_slots(state.workspace, 2) ||
            !spend_control(state.control, 1) {
            return row_limit(used)
          }
          state.metadata_started = true
        }
        let field = @lower.nest_kernel_field_at(kernel, state.index).unwrap()
        let column = match
          bounded_nest_metadata_column(state, false, field.input) {
          Ok(None) => {
            used += 1
            continue
          }
          Ok(Some(value)) => value
          Err(issue) =>
            return bounded_nest_failure(Rows(issue), progress, used + 1)
        }
        state.projection.push((field.output, column))
        state.metadata_started = false
        state.index += 1
        used += 1
      }
      ResolveOutput => {
        if state.index >= output_width {
          if !reserve_slots(state.workspace, child_count) ||
            !reserve_slots(state.workspace, child_count) ||
            !reserve_slots(state.workspace, child_count) {
            return row_limit(used)
          }
          let levels = sort_merge_levels(child_count)
          let search = levels +
            1L +
            Int64::min(state.item_limit, child_count.to_int64()) +
            1L
          guard prepare_sort_keys(
              state.workspace,
              parent_count,
              key_count,
              search,
            )
            is Some(parent_keys) &&
            prepare_sort_keys(
              state.workspace,
              child_count,
              state.terms.length(),
              levels + 1L,
            )
            is Some(child_keys) else {
            return row_limit(used)
          }
          state.parent_keys = Some(parent_keys)
          state.child_keys = Some(child_keys)
          state.phase = SeedChild
          used += 1
          continue
        }
        let output = @schema.field_at(state.output_schema, state.index).unwrap()
        let name = @schema.field_reference_name_at(
          state.output_schema,
          state.index,
        ).unwrap()
        if state.metadata_part == 0 {
          if state.name_charge is None {
            guard start_row_name_charge(name, state.workspace) is Some(cursor) else {
              return row_limit(used)
            }
            state.name_charge = Some(cursor)
          }
          match
            advance_row_name_charge(
              state.name_charge.unwrap(),
              Some(state.control),
              None,
            ) {
            Err(_) => return row_limit(used)
            Ok(false) => {
              used += 1
              continue
            }
            Ok(true) => {
              state.name_charge = None
              state.metadata_part = 1
            }
          }
        }
        if state.metadata_part == 1 {
          let (order, offset, _) = @schema.compare_reference_fragment(
            output.name,
            @schema.Unqualified(into),
            state.metadata_offset,
            64,
          )
          state.metadata_offset = offset
          match order {
            None => {
              used += 1
              continue
            }
            Some(0) => state.metadata_part = 3
            Some(_) => state.metadata_part = 2
          }
        }
        if state.metadata_part == 2 {
          match bounded_nest_metadata_column(state, true, output.name) {
            Ok(None) => {
              used += 1
              continue
            }
            Ok(Some(column)) => state.output_columns.push(Some(column))
            Err(issue) =>
              return bounded_nest_failure(Rows(issue), progress, used + 1)
          }
        } else {
          state.output_columns.push(None)
        }
        state.names.push(name)
        match output.contract.shape {
          @contract.Array(_, ..) | @contract.Object(_) =>
            state.attachment_columns.push(state.index)
          _ => ()
        }
        state.metadata_part = 0
        state.metadata_offset = 0
        state.index += 1
        used += 1
      }
      SeedChild => {
        if state.seed.length() < child_count {
          match
            collect_sort_keys(state.child_keys.unwrap(), state.control, 1, (
              row,
              term,
            ) => require_prepared_cell(bounded_nest_cell(state, -1 - row, term))) {
            Err(issue) =>
              return bounded_nest_failure(Rows(issue), progress, used + 1)
            Ok(_) => state.seed.push(state.seed.length())
          }
        } else {
          let terms = state.terms.length()
          state.sorter = Some(
            start_aggregate_merge_sort(state.seed, (a, b) => {
              bounded_nest_compare(state, -1 - a, -1 - b, terms)
            }),
          )
          state.seed = []
          state.phase = SortChild
        }
        used += 1
      }
      SortChild => {
        guard state.sorter is Some(sorter) else {
          return bounded_nest_failure(InvalidExecution, progress, used)
        }
        match advance_aggregate_merge_sort(sorter) {
          Err(issue) => {
            state.sorter = None
            return bounded_nest_failure(Rows(issue), progress, used + 1)
          }
          Ok(None) => ()
          Ok(Some(order)) => {
            state.sorter = None
            state.child_index = order
            state.phase = InitGrouped
          }
        }
        used += 1
      }
      InitGrouped => {
        if state.grouped.length() < child_count {
          state.grouped.push(false)
        } else {
          state.phase = BeginParent
        }
        used += 1
      }
      BeginParent => {
        if state.parent_row >= parent_count {
          state.phase = FinishOutput
          continue
        }
        if !spend_control(state.control, 1) {
          return row_limit(used)
        }
        match
          collect_sort_keys(state.parent_keys.unwrap(), state.control, 1, (
            row,
            term,
          ) => require_prepared_cell(bounded_nest_cell(state, row, term))) {
          Err(issue) =>
            return bounded_nest_failure(Rows(issue), progress, used + 1)
          Ok(_) => ()
        }
        state.matches.clear()
        state.index = 0
        state.phase = CheckNull
        used += 1
      }
      // NULL keys never match.
      CheckNull => {
        if state.index >= key_count {
          state.low = 0
          state.high = state.child_index.length()
          state.phase = SearchChild
          continue
        }
        let value = prepared_sort_cell(
          state.parent_keys.unwrap(),
          state.parent_row,
          state.index,
        )
        if value is Null {
          state.phase = ChargeRow
        } else {
          state.index += 1
        }
        used += 1
      }
      SearchChild => {
        if state.low == state.high {
          state.position = state.low
          state.phase = MatchChild
          continue
        }
        let middle = state.low + (state.high - state.low) / 2
        match
          bounded_nest_compare(
            state,
            state.parent_row,
            -1 - state.child_index[middle],
            key_count,
          ) {
          Err(issue) =>
            return bounded_nest_failure(Rows(issue), progress, used + 1)
          Ok(order) =>
            if order > 0 {
              state.low = middle + 1
            } else {
              state.high = middle
            }
        }
        used += 1
      }
      MatchChild => {
        if state.position >= state.child_index.length() {
          state.phase = ChargeRow
          continue
        }
        let child = state.child_index[state.position]
        match
          bounded_nest_compare(state, state.parent_row, -1 - child, key_count) {
          Err(issue) =>
            return bounded_nest_failure(Rows(issue), progress, used + 1)
          Ok(0) => {
            if (state.matches.length() + 1).to_int64() > state.item_limit {
              return bounded_nest_failure(
                Rows(NestItemLimit(state.parent_row)),
                progress,
                used + 1,
              )
            }
            if !reserve_slots(state.workspace, 1) {
              return row_limit(used)
            }
            state.matches.push(child)
            state.position += 1
          }
          Ok(_) => state.phase = ChargeRow
        }
        used += 1
      }
      ChargeRow => {
        let count = state.matches.length()
        guard checked_row_slots_add(count, state.names.length())
          is Some(entries) &&
          checked_row_slots_add(entries, 1) is Some(row_work) else {
          return row_limit(used)
        }
        match bounded_nest_pay(state, row_work) {
          None => return row_limit(used)
          Some(false) => ()
          Some(true) => {
            if !reserve_slots(state.workspace, state.names.length()) ||
              !reserve_slots(state.workspace, 1) {
              return row_limit(used)
            }
            state.builder = @admitted.prepare_array_value(
              state.matches.length(),
            )
            state.item = 0
            state.item_column = -1
            state.phase = BuildItem
          }
        }
        used += 1
      }
      BuildItem => {
        if state.item >= state.matches.length() {
          // Seal the in-place builder; no element array is copied.
          guard state.builder is Some(builder) &&
            @admitted.finish_array_value(builder) is Some(array) else {
            return bounded_nest_failure(Rows(InvalidRows), progress, used + 1)
          }
          state.builder = None
          state.nested = Captured(array)
          state.phase = MeasureNested
          continue
        }
        // Entry: reserve the projected entries and pay one unit each.
        if state.item_column < 0 {
          if !state.charging &&
            !reserve_slots(state.workspace, state.projection.length()) {
            return row_limit(used)
          }
          match bounded_nest_pay(state, state.projection.length()) {
            None => return row_limit(used)
            Some(false) => ()
            Some(true) => {
              state.entries = []
              state.item_column = 0
            }
          }
          used += 1
          continue
        }
        if state.item_column < state.projection.length() {
          let (name, column) = state.projection[state.item_column]
          guard producer_read_cell(
              state.child,
              state.matches[state.item],
              column,
            )
            is Some(cell) else {
            return bounded_nest_failure(InvalidExecution, progress, used)
          }
          match admitted_nest_value(cell, state.control) {
            Ok(value) => state.entries.push((name, value))
            Err(issue) =>
              return bounded_nest_failure(Rows(issue), progress, used + 1)
          }
          state.item_column += 1
          used += 1
          continue
        }
        guard @admitted.object_value(state.entries) is Some(object) else {
          return bounded_nest_failure(Rows(InvalidRows), progress, used + 1)
        }
        guard state.builder is Some(builder) &&
          @admitted.append_array_item(builder, object) else {
          return bounded_nest_failure(Rows(InvalidRows), progress, used + 1)
        }
        state.entries = []
        state.item += 1
        state.item_column = -1
        used += 1
      }
      MeasureNested => {
        let bytes = match
          bounded_nest_measure_step(
            state,
            state.nested,
            Int64::max(state.grouped_limit, state.attached_limit),
            0L,
          ) {
          Ok(Some(value)) => value
          Ok(None) => {
            used += 1
            continue
          }
          Err(issue) =>
            return bounded_nest_failure(Rows(issue), progress, used + 1)
        }
        state.nested_bytes = bytes
        if state.matches.length() > 0 {
          let group = state.matches[0]
          if !state.grouped[group] {
            if bytes > state.grouped_limit - state.grouped_bytes {
              return bounded_nest_failure(
                Rows(NestEnvelope(GroupedBytes)),
                progress,
                used + 1,
              )
            }
            state.grouped_bytes += bytes
            state.grouped[group] = true
          }
        }
        state.index = 0
        state.phase = CheckAttached
        used += 1
      }
      CheckAttached => {
        if state.index >= state.attachment_columns.length() {
          state.column = 0
          state.output_row = []
          state.output_row_open = false
          state.phase = BuildCell
          continue
        }
        let column = state.attachment_columns[state.index]
        let bytes = match state.output_columns[column] {
          None => state.nested_bytes
          Some(source) => {
            guard producer_read_cell(state.parent, state.parent_row, source)
              is Some(value) else {
              return bounded_nest_failure(InvalidExecution, progress, used)
            }
            match
              bounded_nest_measure_step(
                state,
                value,
                state.attached_limit,
                state.attached_bytes,
              ) {
              Ok(Some(value)) => value
              Ok(None) => {
                used += 1
                continue
              }
              Err(issue) =>
                return bounded_nest_failure(Rows(issue), progress, used + 1)
            }
          }
        }
        if bytes > state.attached_limit - state.attached_bytes {
          return bounded_nest_failure(
            Rows(NestEnvelope(AttachedBytes)),
            progress,
            used + 1,
          )
        }
        state.attached_bytes += bytes
        state.index += 1
        used += 1
      }
      BuildCell => {
        guard state.output is Some(output) else {
          return bounded_nest_failure(InvalidExecution, progress, used)
        }
        if !state.output_row_open {
          if !output.buffer.open || output.buffer.reading {
            return bounded_nest_failure(Capture(ClosedCapture), progress, used)
          }
          if !@schema.all_fields_required(output.buffer.schema) {
            return bounded_nest_failure(
              Capture(ConditionalInputRequiresPresence),
              progress,
              used,
            )
          }
          if output.buffer.rows.length() >= output.buffer.max_rows ||
            !charge_node(output.buffer.budget, 1) {
            return bounded_nest_failure(Capture(CaptureLimit), progress, used)
          }
          if output_width >
            output.buffer.budget.limits.max_nodes - output.buffer.budget.nodes {
            return bounded_nest_failure(Capture(CaptureLimit), progress, used)
          }
          state.output_row_open = true
          continue
        }
        if state.column >= output_width {
          state.phase = CommitRow
          continue
        }
        guard @schema.field_at(state.output_schema, state.column) is Some(field) else {
          return bounded_nest_failure(InvalidExecution, progress, used)
        }
        if state.output_measure is Some(cursor) {
          match advance_stepped_measure_result(cursor, output.buffer.budget) {
            SteppedMeasureLimit =>
              return bounded_nest_failure(
                Capture(CaptureLimit),
                progress,
                used + 1,
              )
            SteppedMeasureWorkspaceLimit =>
              return bounded_nest_failure(Rows(RowLimit), progress, used + 1)
            SteppedMeasureContinue => ()
            SteppedMeasureComplete => {
              clear_stepped_measure(cursor)
              state.output_measure = None
              guard state.output_pending is Some(checked) else {
                return bounded_nest_failure(
                  InvalidExecution,
                  progress,
                  used + 1,
                )
              }
              state.output_row.push(checked.value)
              state.output_pending = None
              state.column += 1
            }
          }
          used += 1
          continue
        }
        if state.output_pending is Some(checked) {
          if !physical_equal(field.contract, checked.contract) {
            return bounded_nest_failure(Rows(InputMismatch), progress, used + 1)
          }
          guard start_stepped_measure_result(
              Captured(checked.value),
              state.workspace,
            )
            is Some(cursor) else {
            return bounded_nest_failure(Rows(RowLimit), progress, used + 1)
          }
          state.output_measure = Some(cursor)
          used += 1
          continue
        }
        if state.recheck is None {
          if !charge_text(
              output.buffer.budget,
              @schema.reference_name(field.name),
            ) {
            return bounded_nest_failure(
              Capture(CaptureLimit),
              progress,
              used + 1,
            )
          }
        }
        let value = match state.output_columns[state.column] {
          None => state.nested
          Some(source) =>
            match producer_read_cell(state.parent, state.parent_row, source) {
              Some(value) => value
              None =>
                return bounded_nest_failure(InvalidExecution, progress, used)
            }
        }
        // The output contract check advances one value node per step.
        let cursor = match state.recheck {
          Some(cursor) => cursor
          None => {
            if value is Text(text) {
              guard @admitted.start_recheck_runtime_text(
                  text,
                  field.contract,
                  state.admitted_limits,
                )
                is Some(cursor) else {
                return bounded_nest_failure(
                  Rows(InputMismatch),
                  progress,
                  used + 1,
                )
              }
              state.recheck = Some(cursor)
              used += 1
              continue
            }
            let admitted = match value {
              Null => Some(@admitted.null_value())
              Number(number) => @admitted.number_value(number)
              Boolean(boolean) => Some(@admitted.boolean_value(boolean))
              Text(_) => None
              Captured(captured) => Some(captured)
            }
            guard admitted is Some(admitted) &&
              @admitted.start_recheck_runtime_value(
                admitted,
                field.contract,
                state.admitted_limits,
              )
              is Some(cursor) else {
              return bounded_nest_failure(
                Rows(InputMismatch),
                progress,
                used + 1,
              )
            }
            state.recheck = Some(cursor)
            used += 1
            continue
          }
        }
        match @admitted.advance_recheck_runtime_value(cursor) {
          RecheckContinue => ()
          RecheckComplete(checked, _, _) => {
            state.recheck = None
            state.output_pending = Some(checked)
          }
          RecheckFailed => {
            state.recheck = None
            return bounded_nest_failure(Rows(InputMismatch), progress, used + 1)
          }
        }
        used += 1
      }
      CommitRow => {
        guard state.output is Some(output) else {
          return bounded_nest_failure(InvalidExecution, progress, used)
        }
        if !output.buffer.open ||
          output.buffer.reading ||
          output.buffer.rows.length() >= output.buffer.max_rows ||
          !state.output_row_open ||
          state.output_row.length() != output_width ||
          state.output_pending is Some(_) ||
          state.output_measure is Some(_) ||
          state.recheck is Some(_) {
          return bounded_nest_failure(InvalidExecution, progress, used + 1)
        }
        output.buffer.rows.push(state.output_row)
        state.output_row = []
        state.output_row_open = false
        bounded_nest_release_value(state)
        state.parent_row += 1
        state.phase = BeginParent
        progress += 1
        used += 1
      }
      FinishOutput => {
        guard state.port is Some(port) else {
          return bounded_nest_failure(InvalidExecution, progress, used)
        }
        guard state.output is Some(output) else {
          return bounded_nest_failure(InvalidExecution, progress, used)
        }
        let rows = match finish_admitted_output(output) {
          Ok(value) => value
          Err(issue) =>
            return bounded_nest_failure(Capture(issue), progress, used + 1)
        }
        state.rows.val = Some(rows)
        state.phase = Terminal
        used += 1
        return match complete_trusted_output(port, ()) {
          Ok(value) => @bounded.Complete(value, progress, used)
          Err(issue) => bounded_nest_failure(Completion(issue), progress, used)
        }
      }
      Terminal => return bounded_nest_failure(InvalidExecution, progress, used)
    }
  }
  @bounded.Continue(progress, used)
}

///|
pub fn start_bounded_nest(
  engine : @bounded.Control,
  generated : GeneratedSequence,
  parent : ProducerRead,
  child : ProducerRead,
  max_rows : Int32,
  input_values : ValueLimits,
  output_values : ValueLimits,
  max_work : Int32,
  max_frames : Int32,
  max_entries : Int32,
  max_name_bytes : Int32,
) -> Result[BoundedNestExecution, BoundedNestIssue] {
  if max_rows < 0 ||
    max_work < 0 ||
    max_frames < 0 ||
    max_entries < 0 ||
    max_name_bytes < 0 {
    return Err(InvalidExecution)
  }
  let owner = @lower.sequence_owner(generated.sequence)
  guard generated_sequence_step_index_at(generated, 0) is Some(step) &&
    generated_sequence_step_index_at(generated, 1) is None &&
    @lower.sequence_step(generated.sequence, step)
    is Some(@lower.NestStep(kernel)) &&
    producer_read_matches_operation_input(parent, owner, step, 0) &&
    producer_read_matches_operation_input(child, owner, step, 1) &&
    producer_read_has_cell_access(parent) &&
    producer_read_has_cell_access(child) &&
    @lower.preparation_schema_at(
      @lower.bound_preparation(owner),
      @pipeline.Step(step),
    )
    is Some(output_schema) else {
    return Err(InvalidExecution)
  }
  if producer_read_row_count(parent) > max_rows ||
    producer_read_row_count(child) > max_rows {
    return Err(Rows(RowLimit))
  }
  let item_limit = match
    (
      @lower.nest_kernel_item_limit(kernel),
      selected_step_ceiling(generated.nest_item_ceilings, step),
    ) {
    (Some(left), Some(right)) => Int64::min(left, right)
    (Some(value), None) | (None, Some(value)) => value
    (None, None) => return Err(Rows(NestItemLimitRequired))
  }
  guard selected_step_ceiling(generated.nest_grouped_byte_ceilings, step)
    is Some(grouped_limit) &&
    selected_step_ceiling(generated.nest_attached_byte_ceilings, step)
    is Some(attached_limit) else {
    return Err(Rows(NestEnvelope(Measurement)))
  }
  if item_limit < 0L || grouped_limit < 0L || attached_limit < 0L {
    return Err(Rows(InvalidRowLimits))
  }
  let value_output = match value_budget(output_values) {
    Ok(value) => value
    Err(_) => return Err(InvalidExecution)
  }
  let workspace = row_workspace(max_entries)
  let control : ControlBudget = { remaining: max_work, max_frames, }
  guard binary_input_scan(parent, child, input_values, control, workspace)
    is Some(input_scan) else {
    return Err(InvalidExecution)
  }
  let output = match
    prepare_bounded_admitted_output(
      owner,
      @pipeline.Step(step),
      max_rows,
      output_values,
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
        trusted_output_relation_input(parent),
        trusted_output_relation_input(child),
      ]),
    ) {
    Ok(value) => value
    Err(issue) => {
      cancel_admitted_output(output) |> ignore
      return Err(Completion(issue))
    }
  }
  let state : BoundedNestState = {
    parent,
    child,
    kernel,
    output_schema,
    item_limit,
    grouped_limit,
    attached_limit,
    control,
    workspace,
    value_output,
    input_scan,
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
    metadata_lookup: None,
    metadata_started: false,
    metadata_part: 0,
    metadata_left: -1,
    metadata_offset: 0,
    name_charge: None,
    keys: [],
    terms: [],
    term_columns: [],
    projection: [],
    names: [],
    output_columns: [],
    attachment_columns: [],
    parent_keys: None,
    child_keys: None,
    pending: { remaining: 0, },
    phase: PrepareCompletionPort,
    index: 0,
    charging: false,
    seed: [],
    sorter: None,
    child_index: [],
    grouped: [],
    grouped_bytes: 0L,
    attached_bytes: 0L,
    parent_row: 0,
    low: 0,
    high: 0,
    position: 0,
    matches: [],
    item: 0,
    item_column: -1,
    entries: [],
    builder: None,
    measure: None,
    recheck: None,
    nested: Null,
    nested_bytes: 0L,
    column: 0,
    output_row_open: false,
    output_row: [],
    output_pending: None,
    output_measure: None,
  }
  let (session, token) = @bounded.start(
    engine,
    state,
    bounded_nest_step,
    cleanup_bounded_nest_state,
    _ => {
      state.live.val = false
      true
    },
  )
  Ok({ session, token: Some(token), accepted, state, })
}

///|
pub fn advance_bounded_nest(
  value : BoundedNestExecution,
  quantum : Int32,
) -> Result[BoundedNestPoll, BoundedNestIssue] {
  guard value.token is Some(token) else {
    return Err(Execution(@bounded.Terminal))
  }
  match @bounded.advance(value.session, token, quantum) {
    Err(issue) => Err(Execution(issue))
    Ok(@bounded.ContinueWith(next, progress~, work~)) => {
      value.token = Some(next)
      Ok(BoundedNestContinue(progress~, work~))
    }
    Ok(@bounded.Completed(output, progress~, work~)) => {
      value.token = None
      value.accepted.val = true
      Ok(BoundedNestComplete(output, progress~, work~))
    }
    Ok(@bounded.FailedWith(issue, progress~, work~)) => {
      value.token = None
      Ok(BoundedNestFailed(issue, progress~, work~))
    }
    Ok(@bounded.StoppedWith(reason, progress~, work~)) => {
      value.token = None
      Ok(BoundedNestStopped(reason, progress~, work~))
    }
  }
}

///|
/// Observe outstanding custody independently from cleanup's change result.
pub fn bounded_nest_cleanup_pending(value : BoundedNestExecution) -> Bool {
  @bounded.cleanup_pending(value.session)
}

///|
pub fn cleanup_bounded_nest(
  value : BoundedNestExecution,
) -> Result[Bool, BoundedNestIssue] {
  let changed = match @bounded.cleanup(value.session) {
    Ok(changed) => changed
    Err(issue) => return Err(Execution(issue))
  }
  if !@bounded.cleanup_pending(value.session) &&
    (
      value.state.input_scan.frames.length() != 0 ||
      value.state.workspace.live != 0
    ) {
    return Err(InvalidExecution)
  }
  Ok(changed)
}
