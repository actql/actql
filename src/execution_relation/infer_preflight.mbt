///|
/// Exact borrowed input for mapped-value preparation. Binding is not authority
/// to call a provider, and does not discharge model adapter preflight.
struct InferRowInput {
  prepared : @lower.PreparedInferInputs
  expected : @lower.BoundPrepared
  target : @pipeline.Target
  source : InferRowSource
}

///|
priv enum InferRowSource {
  CapturedInput(CapturedRows)
  CompletedInput(CompletedOutput)
  ReceivingRead(ProducerRead)
}

///|
pub(all) enum InferPreparationIssue {
  InvalidLimits
  ForeignInput
  InputUnavailable
  InputRepresentationUnavailable
  ItemLimit
  WorkLimit
  WorkspaceLimit
  ValueLimit
  InvalidKey(Int32, Int32)
  DuplicateKey(Int32, Int32)
  InvalidMappedValue(Int32, Int32)
  Evaluation(Int32, Int32, EvalIssue)
  Comparison(@admitted.KeyOrderIssue)
  Logical(LogicalBudgetIssue)
  Session(@bounded.Issue)
}

///|
pub(all) struct InferPreparationLimits {
  max_items : Int32
  max_work : Int32
  max_frames : Int32
  max_workspace_slots : Int32
  values : @admitted.Limits
  logical : LogicalLimits
}

///|
/// Bind a capture to the exact checked schema and bound invocation. Equal
/// schemas or a second binding of the same preparation cannot substitute.
pub fn bind_infer_captured_input(
  prepared : @lower.PreparedInferInputs,
  expected : @lower.BoundPrepared,
  target : @pipeline.Target,
  rows : CapturedRows,
) -> Result[InferRowInput, InferPreparationIssue] {
  let actual = match rows.origin {
    ValuesNode(index) => @pipeline.Step(index)
    SuppliedInput(index) => @pipeline.Input(index)
  }
  if !physical_equal(rows.owner, expected) ||
    actual != target ||
    !physical_equal(
      rows.schema,
      @evidence.infer_input_schema(@lower.infer_inputs_owner(prepared)),
    ) {
    return Err(ForeignInput)
  }
  Ok({ prepared, expected, target, source: CapturedInput(rows), })
}

///|
pub fn bind_infer_completed_input(
  prepared : @lower.PreparedInferInputs,
  expected : @lower.BoundPrepared,
  target : @pipeline.Target,
  output : CompletedOutput,
) -> Result[InferRowInput, InferPreparationIssue] {
  if !completed_output_available(output) {
    return Err(InputUnavailable)
  }
  if !completed_has_cell_access(output) {
    return Err(InputRepresentationUnavailable)
  }
  guard @lower.preparation_schema_at(
      @lower.bound_preparation(expected),
      output.target,
    )
    is Some(schema) else {
    return Err(ForeignInput)
  }
  if !physical_equal(
      @lower.sequence_owner(output.completion.sequence),
      expected,
    ) ||
    output.target != target ||
    !physical_equal(
      schema,
      @evidence.infer_input_schema(@lower.infer_inputs_owner(prepared)),
    ) {
    return Err(ForeignInput)
  }
  Ok({ prepared, expected, target, source: CompletedInput(output), })
}

///|
/// Use the original checked receiving view, including its column projection.
pub fn bind_infer_producer_read(
  prepared : @lower.PreparedInferInputs,
  expected : @lower.BoundPrepared,
  step : Int32,
  read : ProducerRead,
) -> Result[InferRowInput, InferPreparationIssue] {
  if !producer_read_available(read) {
    return Err(InputUnavailable)
  }
  if !producer_read_has_cell_access(read) {
    return Err(InputRepresentationUnavailable)
  }
  guard producer_read_matches_operation_input(read, expected, step, 0) &&
    physical_equal(
      producer_read_schema(read),
      @evidence.infer_input_schema(@lower.infer_inputs_owner(prepared)),
    ) &&
    @lower.node_at(@lower.bound_preparation(expected), step) is Some(node) &&
    @lower.node_infer_input_target(node) is Some(target) else {
    return Err(ForeignInput)
  }
  Ok({ prepared, expected, target, source: ReceivingRead(read), })
}

///|
fn infer_rows_count(input : InferRowInput) -> Int32 {
  match input.source {
    CapturedInput(rows) => captured_row_count(rows)
    CompletedInput(output) => completed_row_count(output)
    ReceivingRead(read) => producer_read_row_count(read)
  }
}

///|
fn infer_rows_available(input : InferRowInput) -> Bool {
  match input.source {
    CapturedInput(rows) => physical_equal(rows.owner, input.expected)
    CompletedInput(output) =>
      completed_output_matches_port(output, input.expected, input.target)
    ReceivingRead(read) => producer_read_available(read)
  }
}

///|
fn infer_rows_cell(
  input : InferRowInput,
  row : Int32,
  column : Int32,
) -> Value? {
  match input.source {
    CapturedInput(rows) => captured_cell(rows, row, column).map(capture)
    CompletedInput(output) => completed_cell(output, row, column)
    ReceivingRead(read) => producer_read_cell(read, row, column)
  }
}

///|
/// Checked mapped values in canonical typed key order. This is neither a
/// dispatch plan nor captured outcomes: no response or authority is invented.
struct PreparedInferRows {
  input : InferRowInput
  keys : Array[Array[@admitted.CheckedValue]]
  order : Array[Int32]
  values : Array[@admitted.CheckedValue]
  workspace : RowWorkspace
  logical : LogicalBudget
  roots : Array[LogicalRoot]
  mut reclaimed : Bool
  mut consumers : Int32
}

///|
/// Match mapped input to the exact live completion it borrowed. Content
/// equality and a captured-source input do not substitute for that owner.
pub fn prepared_infer_rows_matches_completed_input(
  value : PreparedInferRows,
  output : CompletedOutput,
) -> Bool {
  if value.reclaimed || !completed_output_available(output) {
    return false
  }
  match value.input.source {
    CompletedInput(source) => completed_output_same_occurrence(source, output)
    ReceivingRead(read) => producer_read_has_exact_output(read, output)
    CapturedInput(_) => false
  }
}

///|
/// Borrow the same receiving input used for row mapping while it is live.
pub fn prepared_infer_rows_producer_read(
  value : PreparedInferRows,
) -> ProducerRead? {
  guard !value.reclaimed &&
    value.input.source is ReceivingRead(read) &&
    producer_read_available(read) else {
    return None
  }
  Some(read)
}

///|
/// Exact nonpersistent custody for a ModelTask consuming mapped input.
struct InferRowsUse {
  owner : PreparedInferRows
  mut released : Bool
}

///|
pub fn acquire_prepared_infer_rows(value : PreparedInferRows) -> InferRowsUse? {
  if value.reclaimed ||
    !infer_rows_available(value.input) ||
    value.consumers == 2147483647 {
    return None
  }
  value.consumers += 1
  Some({ owner: value, released: false, })
}

///|
pub fn release_prepared_infer_rows_use(value : InferRowsUse) -> Bool {
  if value.released {
    return false
  }
  value.released = true
  value.owner.consumers -= 1
  true
}

///|
pub fn prepared_infer_rows_owner(
  value : PreparedInferRows,
) -> @evidence.CheckedInfer {
  @lower.infer_inputs_owner(value.input.prepared)
}

///|
pub fn prepared_infer_rows_count(value : PreparedInferRows) -> Int32 {
  value.order.length()
}

///|
/// Retain the guard from the same typed mapping that admitted these keys.
/// Reading it does not discharge the separate Host and Contract ceilings.
pub fn prepared_infer_rows_item_guard(value : PreparedInferRows) -> Int64? {
  @lower.infer_input_item_guard(value.input.prepared)
}

///|
pub fn prepared_infer_rows_key(
  value : PreparedInferRows,
  slot : Int32,
  component : Int32,
) -> @admitted.CheckedValue? {
  if value.reclaimed || !infer_rows_available(value.input) {
    return None
  }
  value.order
  .get(slot)
  .bind(row => value.keys.get(row))
  .bind(key => key.get(component))
}

///|
pub fn prepared_infer_rows_value(
  value : PreparedInferRows,
  slot : Int32,
  role : Int32,
) -> @admitted.CheckedValue? {
  if value.reclaimed || !infer_rows_available(value.input) {
    return None
  }
  let width = @lower.infer_input_count(value.input.prepared)
  guard slot >= 0 && slot < value.order.length() && role >= 0 && role < width else {
    return None
  }
  // Each completed row has exactly this many checked values in role order.
  value.values.get(slot * width + role)
}

///|
pub fn cleanup_prepared_infer_rows(value : PreparedInferRows) -> Bool {
  if value.consumers > 0 {
    return false
  }
  if !value.reclaimed {
    for root in value.roots {
      release_logical_root(value.logical, root) |> ignore
    }
    retire_infer_owned_array(value.roots)
    retire_infer_owned_array(value.keys)
    retire_infer_owned_array(value.order)
    retire_infer_owned_array(value.values)
    release_slots(value.workspace, value.workspace.live)
    value.reclaimed = true
  }
  true
}

///|
// Only retire arrays owned by this preparation after their existing custody
// guard. Non-JS clear alone leaves references in the old backing slots.
fn[T] retire_infer_owned_array(values : Array[T]) -> Unit {
  values.clear()
  values.shrink_to_fit()
}

///|
priv enum InferPreparationPhase {
  ResolveSourceColumns
  ResolveKeyColumns
  ReadKeys
  InitializeOrder
  StartKeySort
  SortKeys
  CheckDuplicates
  ReadSnapshot
  EvaluateMapping
  ValidateMapping
  FinishRow
  Finished
}

///|
priv struct InferPreparationState {
  input : InferRowInput
  limits : InferPreparationLimits
  control : ControlBudget
  workspace : RowWorkspace
  logical : LogicalBudget
  roots : Array[LogicalRoot]
  mut pending_root : LogicalRoot?
  mut phase : InferPreparationPhase
  key_columns : Array[Int32]
  source_columns : Array[Int32]
  keys : Array[Array[@admitted.CheckedValue]]
  mut order : Array[Int32]
  mut sort : AggregateMergeSort[Int32]?
  mut comparison_failure : InferPreparationIssue?
  values : Array[@admitted.CheckedValue]
  mut row : Int32
  mut field : Int32
  mut column : Int32
  mut component : Int32
  mut comparison : @admitted.BoundedKeyComparison?
  mut recheck : @admitted.RecheckCursor?
  mut recheck_slots : Int32
  mut value_nodes : Int32
  mut value_bytes : Int32
  snapshot : Map[String, Value]
  mut frame : ExpressionFrame?
  mut snapshot_slots : Int32
  name_charge : BoundedTextCharge
  mut snapshot_charged : Bool
  mut transferred : Bool
}

///|
struct InferRowsPreparation {
  state : InferPreparationState
  session : @bounded.Session[
    InferPreparationState,
    PreparedInferRows,
    InferPreparationIssue,
  ]
  mut token : @bounded.Token
}

///|
pub enum InferRowsPreparationPoll {
  InferRowsContinue(work~ : Int64)
  InferRowsComplete(PreparedInferRows, work~ : Int64)
  InferRowsStopped(@bounded.StopReason, work~ : Int64)
}

///|
/// Small start only. Key scanning, sorting, validation, snapshots and INPUT
/// evaluation all take place in resume, before any model call can be planned.
pub fn start_infer_rows_preparation(
  control : @bounded.Control,
  input : InferRowInput,
  limits : InferPreparationLimits,
) -> Result[InferRowsPreparation, InferPreparationIssue] {
  if limits.max_items < 0 ||
    limits.max_work < 0 ||
    limits.max_frames < 0 ||
    limits.max_workspace_slots < 0 ||
    limits.values.max_nodes < 0 ||
    limits.values.max_text_bytes < 0 ||
    limits.values.max_depth < 0 {
    return Err(InvalidLimits)
  }
  if !infer_rows_available(input) {
    return Err(InputUnavailable)
  }
  // This is a preparation ceiling, not the final Contract/Host/author limit.
  if infer_rows_count(input) > limits.max_items {
    return Err(ItemLimit)
  }
  let logical = match
    logical_budget(
      limits.logical,
      Int64::min(limits.logical.max_value_bytes, 2147483647L).to_int(),
      limits.values.max_nodes,
      limits.values.max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Logical(issue))
  }
  match admit_logical_rows(logical, infer_rows_count(input).to_int64()) {
    Err(issue) => return Err(Logical(issue))
    Ok(_) => ()
  }
  let state : InferPreparationState = {
    input,
    limits,
    control: { remaining: limits.max_work, max_frames: limits.max_frames, },
    workspace: row_workspace(limits.max_workspace_slots),
    logical,
    roots: [],
    pending_root: None,
    phase: ResolveSourceColumns,
    source_columns: [],
    key_columns: [],
    keys: [],
    order: [],
    values: [],
    sort: None,
    comparison_failure: None,
    row: 0,
    field: 0,
    column: 0,
    component: 0,
    comparison: None,
    recheck: None,
    recheck_slots: 0,
    value_nodes: limits.values.max_nodes,
    value_bytes: limits.values.max_text_bytes,
    snapshot: Map([]),
    frame: None,
    snapshot_slots: 0,
    name_charge: { offset: 0, next: 0, remaining: 0, },
    snapshot_charged: false,
    transferred: false,
  }
  let (session, token) = @bounded.start(
    control, state, infer_preparation_advance, infer_preparation_cleanup, cleanup_prepared_infer_rows,
  )
  Ok({ state, session, token, })
}

///|
fn infer_preparation_cleanup(state : InferPreparationState) -> Bool {
  if state.frame is Some(frame) && !frame.closed {
    close_expression_frame(frame)
  }
  state.frame = None
  if state.pending_root is Some(root) {
    release_logical_root(state.logical, root) |> ignore
  }
  state.pending_root = None
  if state.recheck is Some(cursor) {
    @admitted.cancel_recheck_runtime_value(cursor)
  }
  state.recheck = None
  state.comparison = None
  state.snapshot.clear()
  if state.sort is Some(sort) {
    close_aggregate_merge_sort(sort)
  }
  state.sort = None
  retire_infer_owned_array(state.key_columns)
  retire_infer_owned_array(state.source_columns)
  if !state.transferred {
    for root in state.roots {
      release_logical_root(state.logical, root) |> ignore
    }
    retire_infer_owned_array(state.roots)
    retire_infer_owned_array(state.keys)
    retire_infer_owned_array(state.order)
    retire_infer_owned_array(state.values)
    release_slots(state.workspace, state.workspace.live)
  }
  true
}

///|
fn infer_preparation_reserve(
  state : InferPreparationState,
  size : Int32,
) -> Result[Unit, InferPreparationIssue] {
  if reserve_slots(state.workspace, size) {
    Ok(())
  } else {
    Err(WorkspaceLimit)
  }
}

///|
// This converts representation, not admission. The caller must subsequently
// use the exact receiving contract's resumable runtime recheck.
fn infer_preparation_value(value : Value, max_text : Int32) -> @admitted.Value? {
  match value {
    Captured(value) => Some(value)
    Text(value) => @admitted.text_value(value, max_text)
    Null => Some(@admitted.null_value())
    Number(value) => @admitted.number_value(value)
    Boolean(value) => Some(@admitted.boolean_value(value))
  }
}

///|
fn infer_preparation_start_recheck(
  state : InferPreparationState,
  value : @admitted.Value,
  contract : @contract.Contract,
) -> Result[Unit, InferPreparationIssue] {
  if state.value_nodes == 0 {
    return Err(ValueLimit)
  }
  // A node cursor and at most two frames per container depth coexist. Reserve
  // their finite upper bound before constructing the shared recheck cursor.
  let slots = match contract.shape {
    @contract.Array(_, ..) | @contract.Object(_) | @contract.Json => {
      let depth = Int32::min(
        Int32::min(state.limits.values.max_depth, state.value_nodes),
        1073741822,
      )
      depth * 2 + 3
    }
    _ => 1
  }
  match infer_preparation_reserve(state, slots) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard @admitted.start_recheck_runtime_value(value, contract, {
      max_nodes: state.value_nodes,
      max_text_bytes: state.value_bytes,
      max_depth: state.limits.values.max_depth,
    })
    is Some(cursor) else {
    release_slots(state.workspace, slots)
    return Err(ValueLimit)
  }
  state.recheck = Some(cursor)
  state.recheck_slots = slots
  Ok(())
}

///|
fn infer_preparation_compare(
  state : InferPreparationState,
  left : Int32,
  right : Int32,
) -> Result[Int32?, InferPreparationIssue] {
  let count = @evidence.infer_key_count(
    @lower.infer_inputs_owner(state.input.prepared),
  )
  if state.component == count {
    state.component = 0
    return Ok(Some(0))
  }
  if state.comparison is None {
    state.comparison = Some(
      match
        @admitted.start_bounded_key_comparison(
          state.keys[left][state.component],
          state.keys[right][state.component],
        ) {
        Ok(cursor) => cursor
        Err(issue) => return Err(Comparison(issue))
      },
    )
    return Ok(None)
  }
  match @admitted.advance_bounded_key_comparison(state.comparison.unwrap(), 1) {
    Err(issue) => Err(Comparison(issue))
    Ok(KeyComparisonContinue(..)) => Ok(None)
    Ok(KeyComparisonComplete(order~, ..)) => {
      state.comparison = None
      if order == 0 {
        state.component += 1
        Ok(None)
      } else {
        state.component = 0
        Ok(Some(order))
      }
    }
  }
}

///|
fn infer_preparation_step(
  state : InferPreparationState,
) -> Result[Bool, InferPreparationIssue] {
  if !infer_rows_available(state.input) {
    return Err(InputUnavailable)
  }
  if !spend_control(state.control, 1) {
    return Err(WorkLimit)
  }
  let owner = @lower.infer_inputs_owner(state.input.prepared)
  let schema = @evidence.infer_input_schema(owner)
  let count = infer_rows_count(state.input)
  match state.phase {
    ResolveSourceColumns =>
      if state.field == @schema.field_count(schema) {
        state.field = 0
        state.column = 0
        state.phase = ResolveKeyColumns
      } else {
        let expected = @schema.reference_name(
          @schema.field_at(schema, state.field).unwrap().name,
        )
        let position = match state.input.source {
          CapturedInput(_) | ReceivingRead(_) => Some(state.field)
          CompletedInput(output) => {
            if state.column >= completed_column_count(output) {
              return Err(ForeignInput)
            }
            if completed_column_name(output, state.column) == Some(expected) {
              Some(state.column)
            } else {
              state.column += 1
              None
            }
          }
        }
        if position is Some(index) {
          match infer_preparation_reserve(state, 1) {
            Err(e) => return Err(e)
            Ok(_) => ()
          }
          state.source_columns.push(index)
          state.field += 1
          state.column = 0
        }
      }
    ResolveKeyColumns =>
      if state.field == @evidence.infer_key_count(owner) {
        state.field = 0
        state.column = 0
        state.phase = ReadKeys
      } else if state.column == @schema.field_count(schema) {
        return Err(ForeignInput)
      } else {
        let key = @evidence.infer_key_at(owner, state.field).unwrap()
        if @schema.field_at(schema, state.column).unwrap().name == key.field {
          match infer_preparation_reserve(state, 1) {
            Err(e) => return Err(e)
            Ok(_) => ()
          }
          state.key_columns.push(state.column)
          state.field += 1
          state.column = 0
        } else {
          state.column += 1
        }
      }
    ReadKeys =>
      if state.row == count {
        state.row = 0
        state.phase = InitializeOrder
      } else if state.keys.length() == state.row {
        match infer_preparation_reserve(state, 1) {
          Err(e) => return Err(e)
          Ok(_) => ()
        }
        state.keys.push([])
      } else if state.field == state.key_columns.length() {
        state.row += 1
        state.field = 0
      } else if state.recheck is None {
        guard infer_rows_cell(
            state.input,
            state.row,
            state.source_columns[state.key_columns[state.field]],
          )
          is Some(value) else {
          return Err(InputUnavailable)
        }
        guard infer_preparation_value(value, state.value_bytes) is Some(value) else {
          return Err(ValueLimit)
        }
        let contract = @evidence.infer_key_at(owner, state.field).unwrap().contract
        match infer_preparation_start_recheck(state, value, contract) {
          Err(issue) => return Err(issue)
          Ok(_) => ()
        }
      } else {
        match @admitted.advance_recheck_runtime_value(state.recheck.unwrap()) {
          RecheckContinue => ()
          RecheckFailed => return Err(InvalidKey(state.row, state.field))
          RecheckComplete(value, nodes, bytes) => {
            release_slots(state.workspace, state.recheck_slots)
            state.recheck_slots = 0
            match infer_preparation_reserve(state, 1) {
              Err(e) => return Err(e)
              Ok(_) => ()
            }
            state.value_nodes -= nodes
            state.value_bytes -= bytes
            state.keys[state.row].push(value)
            state.recheck = None
            state.field += 1
          }
        }
      }
    InitializeOrder =>
      if state.row == count {
        state.row = 0
        state.phase = StartKeySort
      } else {
        match infer_preparation_reserve(state, 1) {
          Err(e) => return Err(e)
          Ok(_) => ()
        }
        state.order.push(state.row)
        state.row += 1
      }
    StartKeySort => {
      if count > (state.workspace.limit - state.workspace.live) / 2 {
        return Err(WorkspaceLimit)
      }
      match infer_preparation_reserve(state, count * 2) {
        Err(e) => return Err(e)
        Ok(_) => ()
      }
      state.sort = Some(
        start_aggregate_merge_sort(state.order, (left, right) => {
          match infer_preparation_compare(state, left, right) {
            Ok(order) => Ok(order)
            Err(issue) => {
              state.comparison_failure = Some(issue)
              Err(InvalidRows)
            }
          }
        }),
      )
      state.order = []
      state.phase = SortKeys
    }
    SortKeys => {
      let sort = state.sort.unwrap()
      match advance_aggregate_merge_sort(sort) {
        Err(_) => return Err(state.comparison_failure.unwrap_or(ForeignInput))
        Ok(None) => ()
        Ok(Some(order)) => {
          state.order = order
          close_aggregate_merge_sort(sort)
          state.sort = None
          release_slots(state.workspace, count * 2)
          state.row = 1
          state.phase = CheckDuplicates
        }
      }
    }
    CheckDuplicates =>
      if state.row >= count {
        state.row = 0
        state.column = 0
        state.phase = ReadSnapshot
      } else {
        match
          infer_preparation_compare(
            state,
            state.order[state.row - 1],
            state.order[state.row],
          ) {
          Err(e) => return Err(e)
          Ok(None) => ()
          Ok(Some(0)) =>
            return Err(
              DuplicateKey(state.order[state.row - 1], state.order[state.row]),
            )
          Ok(Some(_)) => state.row += 1
        }
      }
    ReadSnapshot => {
      if state.row == count {
        state.phase = Finished
        return Ok(true)
      }
      if state.column == @schema.field_count(schema) {
        state.field = 0
        state.phase = EvaluateMapping
      } else {
        let name = @schema.reference_name(
          @schema.field_at(schema, state.column).unwrap().name,
        )
        if !state.snapshot_charged {
          state.snapshot_charged = true
        } else {
          match
            advance_bounded_text_charge(state.name_charge, state.control, name) {
            Err(_) => return Err(WorkLimit)
            Ok(false) => return Ok(false)
            Ok(true) => ()
          }
          guard infer_rows_cell(
              state.input,
              state.order[state.row],
              state.source_columns[state.column],
            )
            is Some(value) else {
            return Err(InputUnavailable)
          }
          match infer_preparation_reserve(state, 1) {
            Err(e) => return Err(e)
            Ok(_) => ()
          }
          state.snapshot_slots += 1
          state.snapshot[name] = value
          state.column += 1
          state.snapshot_charged = false
          reset_bounded_text_charge(state.name_charge)
        }
      }
    }
    EvaluateMapping =>
      if state.field == @lower.infer_input_count(state.input.prepared) {
        state.phase = FinishRow
      } else if state.frame is None {
        let expression = @lower.infer_input_expression_at(
          state.input.prepared,
          state.field,
        ).unwrap()
        state.frame = Some(
          match
            expression_frame(
              expression,
              state.snapshot,
              [],
              state.control,
              state.workspace,
              Some(expression_roots(state.logical, state.workspace.limit)),
            ) {
            Ok(frame) => frame
            Err(issue) => return Err(Evaluation(state.row, state.field, issue))
          },
        )
      } else {
        match advance_expression_frame(state.frame.unwrap()) {
          Err(issue) => return Err(Evaluation(state.row, state.field, issue))
          Ok(None) => ()
          Ok(Some(result)) => {
            // The frame detached this exact root. Keep its custody through
            // receiving-contract validation, failure, or mapped-row handoff.
            state.pending_root = result.root
            if result.root is Some(_) {
              match infer_preparation_reserve(state, 1) {
                Err(issue) => return Err(issue)
                Ok(_) => ()
              }
            }
            guard infer_preparation_value(result.value, state.value_bytes)
              is Some(value) else {
              return Err(ValueLimit)
            }
            let binding = @evidence.infer_input_binding_at(owner, state.field).unwrap()
            guard @model_environment.model_task_input(
                @evidence.infer_model_task(owner),
              ).shape
              is @contract.Object(fields) &&
              @contract.field_at(fields, state.field) is Some(field) &&
              field.name == binding.role else {
              return Err(ForeignInput)
            }
            match
              infer_preparation_start_recheck(state, value, field.contract) {
              Err(issue) => return Err(issue)
              Ok(_) => ()
            }
            state.phase = ValidateMapping
          }
        }
      }
    ValidateMapping =>
      match @admitted.advance_recheck_runtime_value(state.recheck.unwrap()) {
        RecheckContinue => ()
        RecheckFailed => return Err(InvalidMappedValue(state.row, state.field))
        RecheckComplete(value, nodes, bytes) => {
          release_slots(state.workspace, state.recheck_slots)
          state.recheck_slots = 0
          state.value_nodes -= nodes
          state.value_bytes -= bytes
          state.recheck = None
          // advance_expression_frame already closed its temporary scope.
          // Closing again would release reservations acquired by this owner
          // after the frame returned, including the detached root sidecar.
          state.frame = None
          match infer_preparation_reserve(state, 1) {
            Err(e) => return Err(e)
            Ok(_) => ()
          }
          state.values.push(value)
          if state.pending_root is Some(root) {
            state.roots.push(root)
          }
          state.pending_root = None
          state.field += 1
          state.phase = EvaluateMapping
        }
      }
    FinishRow => {
      state.snapshot.clear()
      release_slots(state.workspace, state.snapshot_slots)
      state.snapshot_slots = 0
      state.row += 1
      state.column = 0
      state.phase = ReadSnapshot
    }
    Finished => return Ok(true)
  }
  Ok(false)
}

///|
fn infer_preparation_advance(
  state : InferPreparationState,
  quantum : Int32,
  reader : @bounded.Reader,
) -> @bounded.KernelStep[PreparedInferRows, InferPreparationIssue] {
  let mut work = 0
  while work < quantum {
    if @bounded.stop_requested(reader) is Some(reason) {
      return Stopped(reason, work, work)
    }
    work += 1
    match infer_preparation_step(state) {
      Err(issue) => return Failed(issue, work, work)
      Ok(false) => ()
      Ok(true) => {
        release_slots(state.workspace, state.key_columns.length())
        release_slots(state.workspace, state.source_columns.length())
        retire_infer_owned_array(state.key_columns)
        retire_infer_owned_array(state.source_columns)
        state.transferred = true
        return Complete(
          {
            input: state.input,
            keys: state.keys,
            order: state.order,
            values: state.values,
            workspace: state.workspace,
            logical: state.logical,
            roots: state.roots,
            reclaimed: false,
            consumers: 0,
          },
          work,
          work,
        )
      }
    }
  }
  Continue(work, work)
}

///|
pub fn advance_infer_rows_preparation(
  value : InferRowsPreparation,
  quantum : Int32,
) -> Result[InferRowsPreparationPoll, InferPreparationIssue] {
  match @bounded.advance(value.session, value.token, quantum) {
    Err(issue) => Err(Session(issue))
    Ok(ContinueWith(token, work~, ..)) => {
      value.token = token
      Ok(InferRowsContinue(work~))
    }
    Ok(Completed(rows, work~, ..)) => Ok(InferRowsComplete(rows, work~))
    Ok(FailedWith(issue, ..)) => Err(issue)
    Ok(StoppedWith(reason, work~, ..)) => Ok(InferRowsStopped(reason, work~))
  }
}

///|
pub fn cleanup_infer_rows_preparation(
  value : InferRowsPreparation,
) -> Result[Bool, InferPreparationIssue] {
  @bounded.cleanup(value.session).map_err(issue => Session(issue))
}

///|
pub fn infer_rows_preparation_stopped(value : InferRowsPreparation) -> Bool {
  @bounded.session_stopped(value.session)
}

///|
pub fn infer_rows_preparation_usage(
  value : InferRowsPreparation,
) -> (Int32, Int32, Int32) {
  (
    value.state.limits.max_work - value.state.control.remaining,
    value.state.workspace.live,
    value.state.workspace.peak,
  )
}

///|
/// Cumulative expression work and live logical result-root bytes. Aliased
/// storage remains with the borrowed input's existing physical owner.
pub fn infer_rows_preparation_logical_usage(
  value : InferRowsPreparation,
) -> (Int64, Int64, Int64) {
  (value.state.logical.work, value.state.logical.live, value.state.logical.peak)
}
