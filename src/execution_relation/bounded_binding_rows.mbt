///|
priv enum BoundedBindingRowsPhase {
  PrepareInputNames
  PrepareCompletionPort
  PrepareOutputNames
  PrepareRowSources
  PrepareOperationMetadata
  PrepareDistinctTerms
  PrepareDedupeTerms
  InitializeDistinctKeep
  MarkDistinct
  MarkDedupe
  CheckUniqueKeys
  CheckUniquePairs
  ChargeInput
  RetainInputs
  ChargeSortNames
  ChargeSortRows
  PrepareSortTerms
  StartSort
  SortIdentityRows
  SortRows
  InitializeLagValues
  BuildLagValues
  ChargeSortedRows
  ChargeTakeNames
  BeginRow
  PickJson
  SnapshotRow
  EvaluateBindings
  EvaluatePredicate
  BuildOutputRow
  CopyPresenceRow
  RecheckPresenceCell
  CheckOutputRow(Value)
  MeasureOutputCell(BoundedOutputCell)
  ChargeOutputRow
  ChargeCaptureRow
  RetainOutputRow
  RetainOutputRoot
  CommitOutputRow
  FinishOutput
  Terminal
}

///|
priv enum BoundedOutputCell {
  CheckedOutputCell(@admitted.CheckedValue)
  ExactAdmittedOutputCell(@admitted.Value)
}

///|
priv enum BindingRowSource {
  InputColumn(Int32, @contract.Contract?)
  BindingColumn(Int32)
  PickedJsonColumn
  WatermarkTimeColumn
  WatermarkLateColumn
  WatermarkDecisionColumn
  LagColumn
}

///|
priv enum BindingLogicalOutput {
  DenseBindingLogicalRow(SteppedLogicalRow[Array[Value]])
  PresenceBindingLogicalRow(SteppedLogicalRow[Ref[Array[@admitted.Value?]]])
}

///|
fn advance_binding_logical_output(
  value : BindingLogicalOutput,
) -> Result[LogicalRoot?, RowIssue] {
  match value {
    DenseBindingLogicalRow(cursor) => advance_stepped_logical_row(cursor)
    PresenceBindingLogicalRow(cursor) => advance_stepped_logical_row(cursor)
  }
}

///|
fn close_binding_logical_output(value : BindingLogicalOutput) -> Unit {
  match value {
    DenseBindingLogicalRow(cursor) => close_stepped_logical_row(cursor)
    PresenceBindingLogicalRow(cursor) => {
      close_stepped_logical_row(cursor)
      // The enclosing state removes this pending owner after closing it.
      release_slots(cursor.workspace, 1)
    }
  }
}

///|
// Only the direct synchronous projection uses the established slice
// currentness. The supplied read itself keeps its usual checks elsewhere.
fn bounded_binding_projection_cell(
  input : FixedRelationRead,
  row : Int32,
  column : Int32,
  projection_current : Bool,
) -> Value? {
  match input {
    CompletedRelation(read) => producer_read_cell(read, row, column)
    SuppliedRelation(read) =>
      (if projection_current {
        captured_cell(read.rows, row, column)
      } else {
        supplied_relation_read_cell(read, row, column)
      }).map(capture)
  }
}

///|
// Resource admission inspects typed presence, not ordinary expression access.
// Missing metadata and unavailable reads remain errors, never NULL or omission.
fn bounded_binding_input_charge_cell(
  input : FixedRelationRead,
  row : Int32,
  column : Int32,
  projection_current~ : Bool = false,
) -> Result[Value?, BoundedBindingRowsIssue] {
  let schema = fixed_relation_read_schema(input)
  if @schema.all_fields_required(schema) {
    return match
      bounded_binding_projection_cell(input, row, column, projection_current) {
      Some(value) => Ok(Some(value))
      None => Err(InvalidExecution)
    }
  }
  let cell = match input {
    CompletedRelation(read) => {
      guard producer_read_available(read) &&
        read.columns.get(column) is Some(source) else {
        return Err(InvalidExecution)
      }
      completed_presence_cell(read.bound.output, row, source)
    }
    SuppliedRelation(read) => {
      if !supplied_relation_read_available(read) {
        return Err(InvalidExecution)
      }
      captured_presence_cell(read.rows, row, column)
    }
  }
  match cell {
    Ok(Absent) => Ok(None)
    Ok(Present(value)) => Ok(Some(capture(value)))
    Err(_) => Err(InvalidExecution)
  }
}

///|
/// Only an admitted backing table can carry a reusable cell proof. A raw
/// RowTable may contain computed values and must be checked again.
fn bounded_binding_input_admitted_cell(
  input : FixedRelationRead,
  row : Int32,
  column : Int32,
  projection_current~ : Bool = false,
) -> @admitted.Value? {
  match input {
    CompletedRelation(read) => producer_read_admitted_cell(read, row, column)
    SuppliedRelation(read) =>
      if projection_current {
        captured_cell(read.rows, row, column)
      } else {
        supplied_relation_read_cell(read, row, column)
      }
  }
}

///|
/// An identical checked contract can reuse an admitted source cell without
/// recursively rechecking a large value. Separately allocated Text contracts
/// retain the bounded shallow equivalence used by existing projections.
fn bounded_binding_same_admitted_contract(
  source : @contract.Contract,
  output : @contract.Contract,
) -> Bool {
  if physical_equal(source, output) {
    true
  } else if source.shape is @contract.Text(_) &&
    output.shape is @contract.Text(_) {
    @contract.type_equal(source, output, 1) catch {
      _ => false
    }
  } else {
    false
  }
}

///|
fn fixed_relation_read_from_trusted(
  input : TrustedOutputInput,
) -> FixedRelationRead? {
  match input.value {
    RelationInput(read) => Some(CompletedRelation(read))
    SuppliedRelationInput(read) => Some(SuppliedRelation(read))
    CarrierInput(_) => None
  }
}

///|
fn bounded_binding_input_available(input : FixedRelationRead) -> Bool {
  fixed_relation_read_available(input) &&
  fixed_relation_read_has_cell_access(input)
}

///|
priv struct BoundedBindingRow {
  input : FixedRelationRead
  row : Int32
  width : Int32
}

///|
impl RowValues for BoundedBindingRow with fn value_count(self) {
  self.width
}

///|
impl RowValues for BoundedBindingRow with fn value_at(self, column) {
  bounded_binding_input_charge_cell(self.input, self.row, column)
  .unwrap()
  .unwrap()
}

///|
impl RowValues for BoundedBindingRow with fn value_present(self, column) {
  bounded_binding_input_charge_cell(self.input, self.row, column).unwrap()
  is Some(_)
}

///|
/// One comparison cursor is reused by the merge and partition-boundary
/// phases. Text charging and comparison each advance by one UTF-16 scalar or
/// code unit, so an equal long prefix never occupies a whole resume step.
priv struct BoundedRowComparison {
  mut left : Int32
  mut right : Int32
  mut terms : Int32
  mut term : Int32
  mut phase : Int32
  mut offset : Int32
  charge : BoundedTextCharge
  mut tree : BoundedRowComparisonContinuation
}

///|
/// Reuse the existing optional tree continuation's tag and payload slot. Text
/// and recursive complete-value comparisons never coexist in one term.
priv enum BoundedRowComparisonContinuation {
  NoRowComparison
  TreeRowComparison(BoundedCompleteTreeComparison)
  TextRowComparison(BoundedComparisonTextOperands)
}

///|
/// Exact in-memory reads anchor the cell DATA for its live owner. Supplied
/// rows use the same sealed backing as a producer's captured-input table.
/// Their availability callback is still checked by every owning pair poll;
/// this record retains Text DATA, never a currentness or permission result.
priv struct BoundedComparisonTextSource {
  left : FixedRelationRead
  right : FixedRelationRead
  keys : Array[(Int32, Int32)]
}

///|
priv struct BoundedComparisonTextOperands {
  source : BoundedComparisonTextSource
  key : Int32
  left_column : Int32
  right_column : Int32
  left : String
  right : String
  workspace : RowWorkspace
}

///|
fn bounded_comparison_text_input_supported(input : FixedRelationRead) -> Bool {
  match input {
    CompletedRelation(read) => read.bound.output.table is Some(_)
    SuppliedRelation(_) => true
  }
}

///|
fn bounded_comparison_text_input_current(input : FixedRelationRead) -> Bool {
  match input {
    CompletedRelation(read) => producer_read_available(read)
    SuppliedRelation(read) => supplied_relation_read_available(read)
  }
}

///|
fn prepare_bounded_comparison_text_source(
  left : FixedRelationRead,
  right : FixedRelationRead,
  keys : Array[(Int32, Int32)],
  workspace : RowWorkspace,
) -> Result[BoundedComparisonTextSource?, OrderingIssue] {
  guard bounded_comparison_text_input_supported(left) &&
    bounded_comparison_text_input_supported(right) else {
    return Ok(None)
  }
  // One record header and three borrowed fields. The exact live reads retain
  // their sealed backing; no String or row payload is copied.
  if !reserve_slots(workspace, 4) {
    return Err(Limit)
  }
  Ok(Some({ left, right, keys, }))
}

///|
fn clear_bounded_comparison_text(cursor : BoundedRowComparison) -> Unit {
  if cursor.tree is TextRowComparison(text) {
    cursor.tree = NoRowComparison
    release_slots(text.workspace, 8)
  }
}

///|
fn reset_bounded_row_comparison(cursor : BoundedRowComparison) -> Unit {
  clear_bounded_comparison_text(cursor)
  if cursor.tree is TreeRowComparison(tree) {
    close_complete_tree_comparison(tree)
    cursor.tree = NoRowComparison
  }
  cursor.phase = -1
  cursor.offset = 0
  reset_bounded_text_charge(cursor.charge)
}

///|
fn bounded_comparison_charge_text(
  value : Value,
) -> Result[String?, OrderingIssue] {
  match value {
    Text(text) => Ok(Some(text))
    Captured(@admitted.Date(text)) | Captured(@admitted.Timestamp(text)) =>
      Ok(Some(text))
    Captured(@admitted.Decimal(decimal)) => Ok(Some(decimal.coefficient))
    // Admitted reference CIDs have a fixed canonical width. Use the existing
    // scalar operand charge, including its current-authorization check and
    // complete CID work debit, rather than reopening the operand per byte.
    Captured(@admitted.Reference(_)) => Ok(None)
    _ => Ok(None)
  }
}

///|
fn bounded_comparison_read_cell(
  read_cell : (Int32, Int32) -> Value?,
  text_source : BoundedComparisonTextSource?,
  row : Int32,
  column : Int32,
) -> Value? {
  match text_source {
    Some(source) => {
      guard source.keys.get(column) is Some(columns) else { return None }
      if row >= 0 {
        fixed_relation_read_cell(source.left, row, columns.0)
      } else {
        fixed_relation_read_cell(source.right, -1 - row, columns.1)
      }
    }
    None => read_cell(row, column)
  }
}

///|
fn bounded_row_comparison_step_with(
  cursor : BoundedRowComparison,
  orders : Array[ColumnOrder],
  control : ControlBudget,
  read_cell : (Int32, Int32) -> Value?,
  left_row : Int32,
  right_row : Int32,
  terms : Int32,
  presence~ : ((Int32, Int32) -> Result[Bool, OrderingIssue])? = None,
  complete_values~ : Bool = false,
  workspace? : RowWorkspace,
  positional_at~ : (Int32) -> Int32 = _ => 0,
  text_source~ : BoundedComparisonTextSource? = None,
  join_pair_debits~ : Bool = false,
) -> Result[Int32?, OrderingIssue] {
  let result = bounded_row_comparison_step_inner(
    cursor,
    orders,
    control,
    read_cell,
    left_row,
    right_row,
    terms,
    presence~,
    complete_values~,
    workspace?,
    positional_at~,
    join_pair_debits~,
    text_source=if presence is None { text_source } else { None },
  )
  // The general complete-value path keeps its original failed tree until its
  // owning cleanup. Only this Text extension owns the new borrowed operands.
  if result is Err(_) &&
    (
      cursor.tree is TextRowComparison(_) ||
      (text_source is Some(_) && presence is None)
    ) {
    reset_bounded_row_comparison(cursor)
  }
  result
}

///|
// A suspended comparison carries no owned result.
let pending_row_ordering : Result[Int32?, OrderingIssue] = Ok(None)

///|
fn fixed_comparison_operand(value : Value) -> Bool {
  match value {
    Null
    | Number(_)
    | Boolean(_)
    | Captured(@admitted.Signed64(_))
    | Captured(@admitted.Null)
    | Captured(@admitted.Number(_))
    | Captured(@admitted.Boolean(_)) => true
    _ => false
  }
}

///|
// One synchronous term is bounded by two short strings. Keep the original
// scalar boundary on refusal, including an incomplete UTF-8 allowance.
fn charge_short_comparison_text(
  control : ControlBudget,
  value : String,
) -> Result[Unit, OrderingIssue] {
  if spend_control_text(control, value) {
    return Ok(())
  }
  let mut offset = 0
  while offset < value.length() {
    match bounded_text_charge_step(control, value, offset) {
      Ok(next) => offset = next
      Err(issue) => return Err(issue)
    }
  }
  Err(Limit)
}

///|
fn bounded_row_comparison_step_inner(
  cursor : BoundedRowComparison,
  orders : Array[ColumnOrder],
  control : ControlBudget,
  read_cell : (Int32, Int32) -> Value?,
  left_row : Int32,
  right_row : Int32,
  terms : Int32,
  presence~ : ((Int32, Int32) -> Result[Bool, OrderingIssue])? = None,
  complete_values~ : Bool = false,
  workspace? : RowWorkspace,
  positional_at~ : (Int32) -> Int32 = _ => 0,
  text_source~ : BoundedComparisonTextSource? = None,
  join_pair_debits~ : Bool = false,
) -> Result[Int32?, OrderingIssue] {
  if terms < 0 || terms > orders.length() {
    return Err(InvalidInput)
  }
  if cursor.phase == -1 {
    cursor.left = left_row
    cursor.right = right_row
    cursor.terms = terms
    cursor.term = 0
    cursor.phase = 0
    cursor.offset = 0
    reset_bounded_text_charge(cursor.charge)
  } else if cursor.left != left_row ||
    cursor.right != right_row ||
    cursor.terms != terms {
    return Err(InvalidInput)
  }
  if cursor.term == terms {
    reset_bounded_row_comparison(cursor)
    return Ok(Some(0))
  }
  let order = orders[cursor.term]
  if presence is Some(read_presence) {
    let left_present = match read_presence(left_row, order.column) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let right_present = match read_presence(right_row, order.column) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if !left_present || !right_present {
      if !spend_control(control, 1) {
        return Err(Limit)
      }
      // This private index order groups equal complete rows. It neither
      // fabricates a scalar nor grants authors permission to order by absence.
      if left_present != right_present {
        reset_bounded_row_comparison(cursor)
        return Ok(Some(if left_present { 1 } else { -1 }))
      }
      clear_bounded_comparison_text(cursor)
      cursor.term += 1
      cursor.phase = 0
      cursor.offset = 0
      reset_bounded_text_charge(cursor.charge)
      return pending_row_ordering
    }
  }
  let (left, right) = match cursor.tree {
    TextRowComparison(text) => {
      guard text_source is Some(source) &&
        physical_equal(text.source, source) &&
        text.key == order.column &&
        source.keys.get(order.column) is Some(columns) &&
        text.left_column == (if left_row >= 0 { columns.0 } else { columns.1 }) &&
        text.right_column ==
        (if right_row >= 0 { columns.0 } else { columns.1 }) else {
        return Err(InvalidInput)
      }
      (Text(text.left), Text(text.right))
    }
    NoRowComparison | TreeRowComparison(_) => {
      guard bounded_comparison_read_cell(
          read_cell,
          text_source,
          left_row,
          order.column,
        )
        is Some(left) &&
        bounded_comparison_read_cell(
          read_cell,
          text_source,
          right_row,
          order.column,
        )
        is Some(right) else {
        return Err(InvalidInput)
      }
      if text_source is Some(source) &&
        presence is None &&
        left is Text(a) &&
        right is Text(b) {
        guard workspace is Some(workspace) &&
          source.keys.get(order.column) is Some(columns) else {
          return Err(InvalidInput)
        }
        // Header plus seven fields, including the workspace and exact source
        // anchors. The two Strings borrow existing immutable backing bytes.
        if !reserve_slots(workspace, 8) {
          return Err(Limit)
        }
        // Funding can call the Host. It cannot carry the entry check across
        // that callback, even though the retained DATA itself is immutable.
        if !bounded_comparison_text_input_current(source.left) ||
          !bounded_comparison_text_input_current(source.right) {
          release_slots(workspace, 8)
          return Err(InvalidInput)
        }
        cursor.tree = TextRowComparison({
          source,
          key: order.column,
          left_column: if left_row >= 0 {
            columns.0
          } else {
            columns.1
          },
          right_column: if right_row >= 0 {
            columns.0
          } else {
            columns.1
          },
          left: a,
          right: b,
          workspace,
        })
      }
      (left, right)
    }
  }
  let positional_count = positional_at(cursor.term)
  if positional_count > 1 &&
    !(left is Captured(@admitted.Object(_)) &&
    right is Captured(@admitted.Object(_))) {
    return Err(InvalidInput)
  }
  if (complete_values || positional_count > 1) &&
    !(left is Text(_) && right is Text(_)) {
    // The private whole-row order uses the same complete-value domain as Set.
    // Recursive admitted values retain their cursor, roots and reservation
    // across merge and adjacent-row polls; this is not an authored sort key.
    if cursor.tree is NoRowComparison &&
      left is Captured(a) &&
      right is Captured(b) &&
      (match (a, b) {
        (@admitted.Array(_), @admitted.Array(_))
        | (@admitted.Object(_), @admitted.Object(_))
        | (@admitted.Vector(_), @admitted.Vector(_))
        | (@admitted.JsonData(_), @admitted.JsonData(_)) => true
        _ => false
      }) {
      guard workspace is Some(workspace) else { return Err(InvalidInput) }
      match
        start_complete_tree_comparison(
          a,
          b,
          control,
          workspace,
          positional_count~,
        ) {
        Ok(tree) => cursor.tree = TreeRowComparison(tree)
        Err(issue) => return Err(issue)
      }
    }
    let compared = match cursor.tree {
      TreeRowComparison(tree) => advance_complete_tree_comparison(tree, control)
      NoRowComparison =>
        compare_complete_value(left, right, control).map(value => Some(value))
      TextRowComparison(_) => return Err(InvalidInput)
    }
    let compared = match compared {
      Ok(None) => return pending_row_ordering
      Ok(Some(value)) => value
      Err(issue) => return Err(issue)
    }
    if cursor.tree is TreeRowComparison(tree) {
      close_complete_tree_comparison(tree)
      cursor.tree = NoRowComparison
    }
    if compared != 0 {
      reset_bounded_row_comparison(cursor)
      return Ok(Some(compared))
    }
    clear_bounded_comparison_text(cursor)
    cursor.term += 1
    cursor.phase = 0
    cursor.offset = 0
    reset_bounded_text_charge(cursor.charge)
    return pending_row_ordering
  }
  let fixed = cursor.phase == 0 &&
    presence is None &&
    fixed_comparison_operand(left) &&
    fixed_comparison_operand(right)
  let short_text = cursor.phase == 0 &&
    presence is None &&
    left is Text(a) &&
    right is Text(b) &&
    a.length() <= 32 &&
    b.length() <= 32
  if fixed {
    guard spend_control(control, 1) else { return Err(Limit) }
    // JOIN charges one unit on every entry into its pair machine. Preserve
    // the three former resumes even when the term is finished in one step.
    if join_pair_debits {
      for _ in 0..<3 {
        guard spend_control(control, 1) else { return Err(Limit) }
      }
    }
    match charge_comparison_pair(control, left, right) {
      Err(ComparisonChargeLimit) => return Err(Limit)
      Err(ComparisonChargeInvalidOperand) => return Err(Scalar(InvalidOperand))
      Ok(_) => ()
    }
    cursor.phase = 3
  } else if short_text && left is Text(a) && right is Text(b) {
    guard spend_control(control, 1) else { return Err(Limit) }
    match charge_short_comparison_text(control, a) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    match charge_short_comparison_text(control, b) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    cursor.phase = 3
  }
  match cursor.phase {
    0 => {
      if !spend_control(control, 1) {
        return Err(Limit)
      }
      cursor.phase = 1
      pending_row_ordering
    }
    1 => {
      match bounded_comparison_charge_text(left) {
        Err(issue) => return Err(issue)
        Ok(Some(value)) =>
          match advance_bounded_text_charge(cursor.charge, control, value) {
            Ok(false) => return pending_row_ordering
            Ok(true) => ()
            Err(issue) => return Err(issue)
          }
        Ok(None) =>
          match charge_comparison_operand(control, left) {
            Ok(_) => ()
            Err(ComparisonChargeLimit) => return Err(Limit)
            Err(ComparisonChargeInvalidOperand) =>
              return Err(Scalar(InvalidOperand))
          }
      }
      cursor.phase = 2
      cursor.offset = 0
      reset_bounded_text_charge(cursor.charge)
      pending_row_ordering
    }
    2 => {
      match bounded_comparison_charge_text(right) {
        Err(issue) => return Err(issue)
        Ok(Some(value)) =>
          match advance_bounded_text_charge(cursor.charge, control, value) {
            Ok(false) => return pending_row_ordering
            Ok(true) => ()
            Err(issue) => return Err(issue)
          }
        Ok(None) =>
          match charge_comparison_operand(control, right) {
            Ok(_) => ()
            Err(ComparisonChargeLimit) => return Err(Limit)
            Err(ComparisonChargeInvalidOperand) =>
              return Err(Scalar(InvalidOperand))
          }
      }
      cursor.phase = 3
      cursor.offset = 0
      reset_bounded_text_charge(cursor.charge)
      pending_row_ordering
    }
    3 => {
      let compared = match (left, right) {
        (Text(a), Text(b)) if short_text => @canonical.compare_utf16(a, b)
        (Text(a), Text(b)) => {
          let (compared, offset) = bounded_utf16_comparison_step(
            a,
            b,
            cursor.offset,
          )
          cursor.offset = offset
          guard compared is Some(compared) else { return pending_row_ordering }
          compared
        }
        (Null, Null) => 0
        (Null, _) => if order.nulls_first { -1 } else { 1 }
        (_, Null) => if order.nulls_first { 1 } else { -1 }
        _ =>
          match compare(left, right) {
            Ok(value) => value
            Err(issue) => return Err(Scalar(issue))
          }
      }
      let compared = if left is Null || right is Null || !order.descending {
        compared
      } else {
        -compared
      }
      if (fixed || short_text) && compared == 0 && cursor.term + 1 == terms {
        // A fused fixed-width equality still carries its original JOIN debit.
        if fixed && join_pair_debits && !spend_control(control, 1) {
          return Err(Limit)
        }
        reset_bounded_row_comparison(cursor)
        return Ok(Some(0))
      }
      if compared != 0 {
        reset_bounded_row_comparison(cursor)
        Ok(Some(compared))
      } else {
        clear_bounded_comparison_text(cursor)
        cursor.term += 1
        cursor.phase = 0
        cursor.offset = 0
        reset_bounded_text_charge(cursor.charge)
        pending_row_ordering
      }
    }
    _ => Err(InvalidInput)
  }
}

///|
priv struct StableSortOperand {
  mut row : Int32
  mut column : Int32
  mut value : Value?
}

///|
fn stable_binding_sort_reader(
  input : FixedRelationRead,
) -> (Int32, Int32) -> Value? {
  guard input is CompletedRelation(read) &&
    !read.bound.output.completion.readmitted &&
    read.bound.output.table
    is Some(RowTable(_) | NumberTable(_) | AdmittedTable(_) | ColumnTable(_)) else {
    return (row, column) => fixed_relation_read_cell(input, row, column)
  }
  // Hold just the two most recently loaded immutable cells for this merge.
  // Cache hits still perform the original ProducerRead availability check for
  // each operand, independently of the merge's before_step check.
  let first : StableSortOperand = { row: -1, column: -1, value: None, }
  let second : StableSortOperand = { row: -1, column: -1, value: None, }
  let next = Ref(first)
  fn(row, column) {
    if first.row == row && first.column == column && first.value is Some(_) {
      if producer_read_available(read) {
        first.value
      } else {
        None
      }
    } else if second.row == row &&
      second.column == column &&
      second.value is Some(_) {
      if producer_read_available(read) {
        second.value
      } else {
        None
      }
    } else {
      let value = producer_read_cell(read, row, column)
      if value is Some(_) {
        let operand = next.val
        operand.row = row
        operand.column = column
        operand.value = value
        next.val = if physical_equal(operand, first) { second } else { first }
      }
      value
    }
  }
}

///|
let pending_binding_sort_comparison : Result[Int32?, RowIssue] = Ok(None)

///|
fn binding_sort_comparison_result(
  result : Result[Int32?, OrderingIssue],
) -> Result[Int32?, RowIssue] {
  match result {
    Ok(None) => pending_binding_sort_comparison
    Ok(order) => Ok(order)
    Err(issue) => Err(ordering_row_issue(issue))
  }
}

///|
fn bounded_binding_sort_comparator(
  state : BoundedBindingRowsState,
) -> (Int32, Int32) -> Result[Int32?, RowIssue] {
  if state.sort_kernel is Some(kernel) && @lower.kernel_is_sort(kernel) {
    if prepare_borrowed_numeric_sort_reader(state) is Some(read_key) {
      return (left, right) => {
        compare_borrowed_numeric_sort_keys(
          read_key,
          state.comparison,
          state.sort_orders,
          state.control,
          left,
          right,
        )
      }
    }
    let read_cell = stable_binding_sort_reader(state.input)
    let positional_at = term => {
      bounded_binding_sort_positional_count(state, term)
    }
    fn(left, right) {
      bounded_row_comparison_step_with(
        state.comparison,
        state.sort_orders,
        state.control,
        read_cell,
        left,
        right,
        state.sort_orders.length(),
        workspace=state.workspace,
        positional_at~,
      )
      |> binding_sort_comparison_result
    }
  } else {
    fn(left, right) {
      bounded_row_comparison_step(
        state,
        left,
        right,
        state.sort_orders.length(),
      )
      |> binding_sort_comparison_result
    }
  }
}

///|
fn bounded_binding_sort_positional_count(
  state : BoundedBindingRowsState,
  term : Int32,
) -> Int32 {
  match state.sort_kernel {
    Some(kernel) =>
      @lower.kernel_sort_term_positional_count(
        kernel,
        term - state.partition_terms,
      )
    None => 0
  }
}

///|
fn bounded_row_comparison_step(
  state : BoundedBindingRowsState,
  left_row : Int32,
  right_row : Int32,
  terms : Int32,
) -> Result[Int32?, OrderingIssue] {
  bounded_row_comparison_step_with(
    state.comparison,
    state.sort_orders,
    state.control,
    (row, column) => {
      if state.distinct && state.preserve_presence {
        // Complete-row equality reads admitted cells, not expression refs.
        // The presence callback below preserves unavailable/invalid failures.
        match bounded_binding_input_charge_cell(state.input, row, column) {
          Ok(value) => value
          Err(_) => None
        }
      } else {
        fixed_relation_read_cell(state.input, row, column)
      }
    },
    left_row,
    right_row,
    terms,
    presence=if state.distinct && state.preserve_presence {
      Some(fn(row, column) {
        match bounded_binding_input_charge_cell(state.input, row, column) {
          Ok(value) => Ok(value is Some(_))
          Err(_) => Err(InvalidInput)
        }
      })
    } else {
      None
    },
    complete_values=state.distinct && !state.dedupe,
    workspace=state.workspace,
    positional_at=term => bounded_binding_sort_positional_count(state, term),
  )
}

///|
priv struct BoundedBindingRowsState {
  input : FixedRelationRead
  available : () -> Bool
  scoped_projection : Bool
  scoped_scalar_projection : Bool
  retired_after_reservation : Ref[Bool]
  bindings : @lower.PreparedBindings?
  predicate : @lower.Expression?
  assertion : Bool
  unique_keys : @lower.PreparedUniqueKeys?
  distinct : Bool
  dedupe : Bool
  dedupe_kernel : @lower.PreparedKernel?
  dedupe_key_terms : Int32
  dedupe_order_terms : Int32
  mut dedupe_orders : Array[ColumnOrder]
  mut dedupe_leader : Int32
  mut dedupe_compare_order : Bool
  mut distinct_keep : Array[Bool]
  mut distinct_cursor : Int32
  input_names : Array[String]
  mut output_names : Array[String]
  input_ordinals : Map[String, Int32]
  binding_ordinals : Map[String, Int32]
  row_sources : Array[BindingRowSource]
  stepped_metadata : Bool
  metadata_projection : @lower.PreparedProjection?
  mut metadata_projection_field : Int32
  mut metadata_binding : Int32
  mut metadata_offset : Int32
  mut metadata_lookup : RowMetadataLookup?
  mut metadata_source : @schema.FieldName?
  mut metadata_generated_field : Int32
  mut metadata_generated_seen : Int32
  mut term_column : Int32?
  mut name_charge : RowNameCharge?
  projection_ordinals : Map[String, Int32]?
  json_path : @lower.PreparedJsonPick?
  mut json_source_column : Int32
  json_output_name : String
  mut watermark : (
    Int32,
    Bool,
    @relation.LatePolicy,
    @lower.PreparedWatermarkThreshold,
  )?
  mut watermark_times : Array[Double]
  mut watermark_prefix_max : Double
  mut watermark_has_prefix : Bool
  mut watermark_checked : Bool
  mut watermark_current : Double
  mut watermark_late : Bool
  mut lag : (Int32, String, Int64)?
  mut lag_values : Array[Value]
  mut lag_values_reserved : Bool
  mut lag_position : Int32
  mut lag_partition_start : Int32
  mut lag_row_open : Bool
  mut json_current : @admitted.Value?
  mut json_picked : Value?
  mut json_segment : Int32
  mut json_field : Int32
  mut json_name_offset : Int32
  mut json_name_open : Bool
  mut json_name_matches : Bool
  take_range : (Int32, Int32)?
  partition_limit : Int64?
  partition_terms : Int32
  mut partition_leader : Int32
  mut partition_taken : Int64
  mut partition_checked : Bool
  comparison : BoundedRowComparison
  sort_kernel : @lower.PreparedKernel?
  sort_only : Bool
  engine : @bounded.Control
  mut sort_orders : Array[ColumnOrder]
  mut sort_execution : BoundedIndexSort?
  mut sort_input_unavailable : Bool
  mut sorted_indices : Array[Int32]?
  mut sort_row : Int32
  mut sort_column : Int32
  mut sort_charge_open : Bool
  mut sort_measure : SteppedValueMeasure?
  mut unique_key : Int32
  mut unique_row : Int32
  mut unique_pair : Int32
  output_schema : @schema.Schema
  preserve_presence : Bool
  measure_projected_capture_once : Bool
  measure_projection_storage : Bool
  projection_funding : OutputWorkspaceOriginal?
  borrowed_projection : CompletedAdmitted?
  admitted_limits : @admitted.Limits
  input_values : ValueBudget
  output_values : ValueBudget
  logical : LogicalBudget?
  scope : ExpressionRoots?
  control : ControlBudget
  workspace : RowWorkspace
  mut input_roots : Array[ExpressionRootLease]
  mut input_logical : SteppedLogicalRow[BoundedBindingRow]?
  mut output_logical : BindingLogicalOutput?
  mut output : AdmittedOutput?
  mut reclamation_steps : Int64
  rows : Ref[AdmittedOutputRows?]
  live : Ref[Bool]
  accepted : Ref[Bool]
  mut port : TrustedOutputPort[Unit]?
  mut port_preparation : TrustedOutputPreparation?
  mut phase : BoundedBindingRowsPhase
  mut charge_row : Int32
  mut charge_column : Int32
  mut charge_open : Bool
  mut charge_measure : SteppedValueMeasure?
  mut input_row : Int32
  mut row : Int32
  mut column : Int32
  mut snapshot : Array[(String, Value)]
  mut binding_execution : OrderedBindingsExecution?
  mut predicate_execution : ExpressionFrame?
  mut values : Array[Value]
  mut slot_roots : Array[ExpressionRootLease]
  mut output_row : Array[Value]
  // Exact admitted copies still pass the output's stepped value limits.
  mut checked_row : Array[BoundedOutputCell]
  mut output_recheck : @admitted.RecheckCursor?
  mut output_charge_open : Bool
  mut output_charge_column : Int32
  mut output_charge_measure : SteppedValueMeasure?
  mut output_requires_steps : Bool
  mut capture_charge_open : Bool
  mut capture_charge_column : Int32
  mut capture_charge_measure : SteppedValueMeasure?
  mut capture_row : Array[@admitted.Value]
  mut presence_cells : Array[@admitted.Value?]
  mut presence_usage_start : ValueUsage?
}

///|
pub(all) enum BoundedBindingRowsIssue {
  InvalidExecution
  UnsupportedDistinctField(@schema.FieldName)
  InputLimit
  Rows(RowIssue)
  Capture(CaptureIssue)
  Completion(TrustedOutputIssue)
  Execution(@bounded.Issue)
}

///|
struct BoundedBindingRowsExecution {
  state : BoundedBindingRowsState
  session : @bounded.Session[
    BoundedBindingRowsState,
    CompletedOutput,
    BoundedBindingRowsIssue,
  ]
  mut token : @bounded.Token?
  accepted : Ref[Bool]
}

///|
// This read-only probe is used by white-box cancellation tests.
#warnings("-unused_value")
fn bounded_binding_rows_comparison_state(
  value : BoundedBindingRowsExecution,
) -> (BoundedBindingRowsPhase, Int32, Int32) {
  (value.state.phase, value.state.comparison.phase, value.state.comparison.term)
}

///|
pub enum BoundedBindingRowsPoll {
  BoundedBindingRowsContinue(progress~ : Int64, work~ : Int64)
  BoundedBindingRowsComplete(CompletedOutput, progress~ : Int64, work~ : Int64)
  BoundedBindingRowsFailed(
    BoundedBindingRowsIssue,
    progress~ : Int64,
    work~ : Int64,
  )
  BoundedBindingRowsStopped(
    @bounded.StopReason,
    progress~ : Int64,
    work~ : Int64,
  )
}

///|
fn checked_ordered_output_value(
  value : Value,
  contract : @contract.Contract,
  limits : @admitted.Limits,
) -> @admitted.CheckedValue? {
  let admitted = match value {
    Null => Some(@admitted.null_value())
    Number(number) => @admitted.number_value(number)
    Boolean(boolean) => Some(@admitted.boolean_value(boolean))
    Text(text) => @admitted.text_value(text, limits.max_text_bytes)
    Captured(captured) => Some(captured)
  }
  guard admitted is Some(admitted) else { return None }
  @admitted.recheck_runtime_value(admitted, contract, limits)
}

///|
// Keep the existing one-step charge only for a statically small row. Larger
// or recursive values use the resumable measurement path below.
fn bounded_small_admitted_leaf(value : @admitted.Value) -> Bool {
  match value {
    @admitted.Null | @admitted.Boolean(_) | @admitted.Number(_) => true
    @admitted.Text(text) | @admitted.Date(text) | @admitted.Timestamp(text) =>
      text.length() <= 64
    @admitted.Decimal(decimal) => decimal.coefficient.length() <= 64
    @admitted.Vector(items) => @admitted.element_count(items) <= 8
    _ => false
  }
}

///|
fn bounded_small_output_value(value : Value) -> Bool {
  match value {
    Null | Boolean(_) | Number(_) => true
    Text(text) => text.length() <= 64
    Captured(captured) =>
      match captured {
        @admitted.Array(items) => {
          let count = @admitted.element_count(items)
          if count > 8 {
            return false
          }
          for index in 0..<count {
            guard @admitted.element_at(items, index) is Some(item) &&
              bounded_small_admitted_leaf(item) else {
              return false
            }
          }
          true
        }
        @admitted.Object(items) => {
          let count = @admitted.element_count(items)
          if count > 8 {
            return false
          }
          for index in 0..<count {
            guard @admitted.element_at(items, index) is Some((name, item)) &&
              name.length() <= 64 &&
              bounded_small_admitted_leaf(item) else {
              return false
            }
          }
          true
        }
        _ => bounded_small_admitted_leaf(captured)
      }
  }
}

///|
fn cleanup_bounded_binding_rows_state(state : BoundedBindingRowsState) -> Bool {
  if state.port_preparation is Some(cursor) {
    cancel_trusted_output_preparation(cursor)
    state.port_preparation = None
  }
  if state.input_logical is Some(cursor) {
    close_stepped_logical_row(cursor)
    state.input_logical = None
  }
  if state.output_logical is Some(cursor) {
    close_binding_logical_output(cursor)
    state.output_logical = None
  }
  if state.output_recheck is Some(cursor) {
    @admitted.cancel_recheck_runtime_value(cursor)
    state.output_recheck = None
  }
  if state.sort_execution is Some(execution) {
    // The parent may already be stopped while its child sort still owns two
    // private arrays. Observe the child's stop before releasing its custody.
    if !bounded_index_sort_stopped(execution) {
      @bounded.request_cancel(state.engine) |> ignore
      match advance_bounded_index_sort(execution, 1) {
        Ok(BoundedIndexSortStopped(_)) => ()
        Ok(BoundedIndexSortContinue)
        | Ok(BoundedIndexSortComplete(_))
        | Ok(BoundedIndexSortFailed(_))
        | Err(_) => return false
      }
    }
    if !cleanup_bounded_index_sort(execution) {
      return false
    }
    state.sort_execution = None
  }
  // The child sort must confirm stop before its borrowed comparison cursor
  // can release the admitted roots and scratch reservation.
  reset_bounded_row_comparison(state.comparison)
  state.sort_orders = []
  state.dedupe_orders = []
  state.sorted_indices = None
  state.lag_values = []
  state.distinct_keep = []
  if state.binding_execution is Some(execution) {
    cancel_ordered_bindings_execution(execution)
    state.binding_execution = None
  }
  if state.predicate_execution is Some(execution) {
    close_expression_frame(execution)
    state.predicate_execution = None
  }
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
  if state.scope is Some(scope) {
    cleanup_expression_roots(scope)
  }
  state.input_roots = []
  state.slot_roots = []
  state.values = []
  state.snapshot = []
  if state.name_charge is Some(cursor) {
    close_row_name_charge(cursor)
  }
  state.name_charge = None
  if state.metadata_lookup is Some(cursor) {
    close_row_metadata_lookup(cursor)
  }
  state.metadata_lookup = None
  if state.metadata_source is Some(_) {
    release_slots(state.workspace, 1)
    state.metadata_source = None
  }
  state.metadata_generated_field = -1
  state.metadata_generated_seen = 0
  state.term_column = None
  if state.stepped_metadata {
    state.input_names.clear()
    state.output_names.clear()
    state.row_sources.clear()
  }
  state.output_row = []
  state.checked_row = []
  state.capture_row = []
  state.presence_cells = []
  state.presence_usage_start = None
  state.json_current = None
  state.json_picked = None
  state.watermark_times = []
  if state.charge_measure is Some(cursor) {
    clear_stepped_measure(cursor)
    state.charge_measure = None
  }
  if state.sort_measure is Some(cursor) {
    clear_stepped_measure(cursor)
    state.sort_measure = None
  }
  if state.output_charge_measure is Some(cursor) {
    clear_stepped_measure(cursor)
    state.output_charge_measure = None
  }
  if state.capture_charge_measure is Some(cursor) {
    clear_stepped_measure(cursor)
    state.capture_charge_measure = None
  }
  if state.workspace.live >= 0 {
    release_slots(state.workspace, state.workspace.live)
  }
  if !state.accepted.val {
    state.rows.val = None
    state.live.val = false
  }
  true
}

///|
fn fail_bounded_binding_rows(
  issue : BoundedBindingRowsIssue,
  progress : Int32,
  used : Int32,
) -> @bounded.KernelStep[CompletedOutput, BoundedBindingRowsIssue] {
  @bounded.Failed(issue, progress, used)
}

///|
/// Stepped metadata already resolved each projected field. Only the same
/// immutable output schema can reuse its contract at capture.
fn binding_output_contract(
  state : BoundedBindingRowsState,
  schema : @schema.Schema,
  column : Int32,
) -> @contract.Contract? {
  if physical_equal(schema, state.output_schema) &&
    column >= 0 &&
    column < state.row_sources.length() &&
    state.row_sources[column] is InputColumn(_, Some(contract)) {
    return Some(contract)
  }
  @schema.field_at(schema, column).map(field => field.contract)
}

///|
// Only keep a pending value across a work boundary. A direct projection
// owns one output array. Other kernels need the original row for evaluation.
fn advance_output_cell(
  state : BoundedBindingRowsState,
  left : Int32,
) -> Result[Int32, (BoundedBindingRowsIssue, Int32)] {
  let direct = state.measure_projected_capture_once
  let mut n = 0
  while n < left {
    let column = state.column
    if column == state.output_names.length() {
      state.column = 0
      state.phase = if !direct && state.output_requires_steps {
        ChargeOutputRow
      } else {
        RetainOutputRow
      }
      break
    }
    let source_row = match state.sorted_indices {
      Some(indices) => indices[state.row]
      None => state.row
    }
    // Local to this step: resumption must re-establish the original charge.
    let mut name_bytes = -1
    let checked = if state.phase is MeasureOutputCell(cell) {
      cell
    } else {
      let value = if state.phase is CheckOutputRow(v) {
        v
      } else {
        if !direct &&
          state.name_charge is None &&
          !reserve_slots(state.workspace, 1) {
          return Err((Rows(RowLimit), n))
        }
        let name = state.output_names[column]
        if state.take_range is Some(_) {
          if !spend_control(state.control, 1) {
            return Err((Rows(RowLimit), n))
          }
        } else if name.length() > 64 && state.name_charge is None {
          guard start_row_name_charge(name, state.workspace) is Some(cursor) else {
            return Err((Rows(RowLimit), n))
          }
          state.name_charge = Some(cursor)
          return Ok(n + 1)
        } else {
          let before = state.control.remaining
          match advance_binding_name_control_bytes(state, name) {
            Err(_) => return Err((Rows(RowLimit), n))
            Ok(false) => return Ok(n + 1)
            Ok(true) =>
              if direct && name.length() <= 64 {
                name_bytes = before - state.control.remaining
              }
          }
        }
        guard binding_row_source(state, state.column) is Some(row_source) else {
          return Err((InvalidExecution, n))
        }
        let value = match row_source {
          InputColumn(index, _) =>
            bounded_binding_projection_cell(
              state.input,
              source_row,
              index,
              state.scoped_projection,
            )
          BindingColumn(index) => state.values.get(index)
          PickedJsonColumn => state.json_picked
          WatermarkTimeColumn => Some(Number(state.watermark_current))
          WatermarkLateColumn => Some(Boolean(state.watermark_late))
          WatermarkDecisionColumn =>
            Some(Text(if state.watermark_late { "mark" } else { "keep" }))
          LagColumn => state.lag_values.get(source_row)
        }

        guard value is Some(v) else { return Err((InvalidExecution, n)) }
        if !direct {
          state.output_row.push(v)
        }
        n += 1
        if n == left {
          state.phase = CheckOutputRow(v)
          break
        }
        v
      }
      let cell : BoundedOutputCell = if state.output_recheck is Some(cursor) {
        match @admitted.advance_recheck_runtime_value(cursor) {
          RecheckContinue => return Ok(n + 1)
          RecheckFailed => return Err((InvalidExecution, n + 1))
          RecheckComplete(v, _, _) => {
            state.output_recheck = None
            if direct {
              release_slots(state.workspace, 1)
            }
            CheckedOutputCell(v)
          }
        }
      } else {
        guard binding_output_contract(state, state.output_schema, column)
          is Some(contract) else {
          return Err((InvalidExecution, n))
        }
        let small = bounded_small_output_value(value)
        let exact_admitted = if state.projection_ordinals is Some(_) &&
          !(small && state.scoped_projection) {
          match binding_row_source(state, state.column) {
            Some(InputColumn(source_column, _)) =>
              match
                @schema.field_at(
                  fixed_relation_read_schema(state.input),
                  source_column,
                ) {
                Some(source_field) =>
                  if bounded_binding_same_admitted_contract(
                      source_field.contract,
                      contract,
                    ) {
                    bounded_binding_input_admitted_cell(
                      state.input,
                      source_row,
                      source_column,
                      projection_current=state.scoped_projection,
                    )
                  } else {
                    None
                  }
                None => None
              }
            _ => None
          }
        } else {
          None
        }

        if !small || state.output_names[column].length() > 64 {
          state.output_requires_steps = true
        }
        if !direct || (!small && exact_admitted is None) {
          if !reserve_slots(state.workspace, 1) {
            return Err((Rows(RowLimit), n))
          }
        }
        if small {
          guard checked_ordered_output_value(
              value,
              contract,
              state.admitted_limits,
            )
            is Some(v) else {
            return Err((InvalidExecution, n))
          }
          CheckedOutputCell(v)
        } else if exact_admitted is Some(v) {
          ExactAdmittedOutputCell(v)
        } else {
          guard start_ordered_output_value_recheck(
              value,
              contract,
              state.admitted_limits,
            )
            is Some(cursor) else {
            return Err((InvalidExecution, n))
          }
          state.phase = CheckOutputRow(value)
          state.output_recheck = Some(cursor)
          return Ok(n + 1)
        }
      }
      n += 1
      cell
    }
    if direct {
      if n == left {
        state.phase = MeasureOutputCell(checked)
        break
      }
      guard state.output is Some(output) else {
        return Err((InvalidExecution, n))
      }
      match
        measure_output_cell(state, output, column, Some(checked), name_bytes) {
        Err(issue) => return Err((issue, n))
        Ok(false) => {
          state.phase = MeasureOutputCell(checked)
          return Ok(n + 1)
        }
        Ok(true) => n += 1
      }
    } else {
      state.checked_row.push(checked)
    }
    state.column += 1
    state.phase = BuildOutputRow
    if !direct || !state.scoped_scalar_projection {
      break
    }
  }
  Ok(n)
}

///|
fn measure_output_cell(
  state : BoundedBindingRowsState,
  output : AdmittedOutput,
  column : Int32,
  cell : BoundedOutputCell?,
  name_bytes : Int32,
) -> Result[Bool, BoundedBindingRowsIssue] {
  let schema = output.buffer.schema
  let value = if state.preserve_presence {
    guard state.presence_cells.get(column) is Some(v) else {
      return Err(InvalidExecution)
    }
    v
  } else {
    guard binding_output_contract(state, schema, column) is Some(contract) &&
      cell is Some(checked) else {
      return Err(
        Capture(ForeignCheckedValue(output.buffer.rows.length(), column)),
      )
    }
    match checked {
      CheckedOutputCell(v) => {
        if !physical_equal(contract, v.contract) {
          return Err(
            Capture(ForeignCheckedValue(output.buffer.rows.length(), column)),
          )
        }
        Some(v.value)
      }
      ExactAdmittedOutputCell(v) => Some(v)
    }
  }
  if state.capture_charge_measure is None {
    // The output name was borrowed from this exact schema. The control
    // charge above measured the complete short name; debit the value budget
    // independently, at the original point after the contract check.
    if name_bytes >= 0 &&
      !state.preserve_presence &&
      physical_equal(schema, state.output_schema) {
      if !charge_admitted_name(output.buffer.budget, name_bytes) {
        return Err(Capture(CaptureLimit))
      }
    } else {
      let name = if state.preserve_presence {
        state.output_names[column]
      } else {
        @schema.field_reference_name_at(schema, column).unwrap()
      }
      match advance_binding_name_value(state, name, output.buffer.budget) {
        Err(NameValueLimit) => return Err(Capture(CaptureLimit))
        Err(NameWorkspaceLimit) => return Err(Rows(RowLimit))
        Ok(false) => return Ok(false)
        Ok(true) => ()
      }
    }
    guard value is Some(v) else {
      if !charge_node(output.buffer.budget, 2) {
        return Err(Capture(CaptureLimit))
      }
      state.capture_charge_column += 1
      return Ok(true)
    }
    // These admitted leaves finish on the first poll. Keep the frame's
    // workspace peak and release it before the same depth-two debit.
    if !state.preserve_presence && state.measure_projected_capture_once {
      match v {
        @admitted.Null
        | @admitted.Boolean(_)
        | @admitted.Number(_)
        | @admitted.Signed64(_) => {
          if !reserve_slots(state.workspace, 1) {
            return Err(Rows(RowLimit))
          }
          release_slots(state.workspace, 1)
          guard charge_stepped_admitted_value(output.buffer.budget, v, 2)
            is MeasuredAdmittedValue else {
            return Err(Capture(CaptureLimit))
          }
          state.capture_row.push(v)
          state.capture_charge_column += 1
          return Ok(true)
        }
        _ => ()
      }
    }
    guard start_stepped_measure_result(
        if state.preserve_presence {
          capture(v)
        } else {
          Captured(v)
        },
        state.workspace,
      )
      is Some(cursor) else {
      return Err(Rows(RowLimit))
    }
    state.capture_charge_measure = Some(cursor)
  }
  let cursor = state.capture_charge_measure.unwrap()
  match advance_stepped_measure_result(cursor, output.buffer.budget) {
    SteppedMeasureLimit => Err(Capture(CaptureLimit))
    SteppedMeasureWorkspaceLimit => Err(Rows(RowLimit))
    SteppedMeasureContinue => Ok(false)
    SteppedMeasureComplete => {
      clear_stepped_measure(cursor)
      state.capture_charge_measure = None
      if !state.preserve_presence || @schema.all_fields_required(schema) {
        guard value is Some(v) else { return Err(InvalidExecution) }
        if !state.measure_projected_capture_once &&
          !reserve_slots(state.workspace, 1) {
          return Err(Rows(RowLimit))
        }
        state.capture_row.push(v)
      }
      state.capture_charge_column += 1
      Ok(true)
    }
  }
}

///|
fn bounded_binding_rows_step(
  state : BoundedBindingRowsState,
  quantum : Int32,
  reader : @bounded.Reader,
) -> @bounded.KernelStep[CompletedOutput, BoundedBindingRowsIssue] {
  let mut used = 0
  let mut progress = 0
  let count = fixed_relation_read_row_count(state.input)
  let mut first = true
  while used < quantum {
    if @bounded.stop_requested(reader) is Some(reason) {
      return @bounded.Stopped(reason, progress, used)
    }
    if first {
      first = false
      if !(state.phase is SortRows) && !(state.available)() {
        return fail_bounded_binding_rows(InvalidExecution, progress, used)
      }
    }
    match state.phase {
      PrepareInputNames => {
        let schema = fixed_relation_read_schema(state.input)
        if state.column == @schema.field_count(schema) {
          state.column = 0
          state.phase = PrepareOutputNames
          continue
        }
        guard @schema.field_reference_name_at(schema, state.column)
          is Some(name) else {
          return fail_bounded_binding_rows(InvalidExecution, progress, used)
        }
        state.input_names.push(name)
        state.column += 1
        used += 1
      }
      PrepareCompletionPort => {
        guard state.port_preparation is Some(cursor) else {
          return fail_bounded_binding_rows(InvalidExecution, progress, used)
        }
        match reuse_selected_trusted_output_metadata(cursor) {
          Err(issue) =>
            return fail_bounded_binding_rows(
              Completion(issue),
              progress,
              used + 1,
            )
          Ok(true) => {
            state.phase = if state.stepped_metadata {
              PrepareInputNames
            } else {
              ChargeInput
            }
            continue
          }
          Ok(false) => ()
        }
        match advance_trusted_output_preparation(cursor) {
          Err(issue) =>
            return fail_bounded_binding_rows(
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
                return fail_bounded_binding_rows(
                  Completion(issue),
                  progress,
                  used + 1,
                )
            }
            state.port_preparation = None
            state.phase = if state.stepped_metadata {
              PrepareInputNames
            } else if state.dedupe {
              PrepareDedupeTerms
            } else if state.distinct {
              PrepareDistinctTerms
            } else if state.unique_keys is Some(_) {
              CheckUniqueKeys
            } else {
              ChargeInput
            }
          }
        }
        used += 1
      }
      PrepareOutputNames => {
        if state.column == @schema.field_count(state.output_schema) {
          state.column = 0
          state.metadata_binding = state.bindings
            .map(@lower.bindings_count)
            .unwrap_or(0) -
            1
          state.phase = PrepareRowSources
          continue
        }
        guard @schema.field_reference_name_at(state.output_schema, state.column)
          is Some(name) else {
          return fail_bounded_binding_rows(InvalidExecution, progress, used)
        }
        state.output_names.push(name)
        state.column += 1
        used += 1
      }
      PrepareRowSources => {
        if state.column == state.output_names.length() {
          state.column = 0
          if state.metadata_source is Some(_) &&
            state.metadata_generated_seen !=
            (if state.watermark is Some(_) { 7 } else { 1 }) {
            return fail_bounded_binding_rows(InvalidExecution, progress, used)
          }
          state.phase = if state.metadata_source is Some(_) {
            PrepareOperationMetadata
          } else if state.dedupe {
            PrepareDedupeTerms
          } else if state.distinct {
            PrepareDistinctTerms
          } else if state.unique_keys is Some(_) {
            CheckUniqueKeys
          } else {
            ChargeInput
          }
          continue
        }
        guard @schema.field_at(state.output_schema, state.column) is Some(field) else {
          return fail_bounded_binding_rows(InvalidExecution, progress, used)
        }
        if state.metadata_generated_field >= 0 {
          match advance_generated_row_source(state, field.name) {
            Err(_) =>
              return fail_bounded_binding_rows(
                InvalidExecution,
                progress,
                used + 1,
              )
            Ok(None) => ()
            Ok(Some(source)) => {
              state.row_sources.push(source)
              state.column += 1
            }
          }
          used += 1
          continue
        }
        let mut source_name = field.name
        if state.metadata_projection is Some(projection) {
          guard @lower.projection_field_at(
              projection,
              state.metadata_projection_field,
            )
            is Some(projected) else {
            return fail_bounded_binding_rows(InvalidExecution, progress, used)
          }
          if state.metadata_lookup is None {
            let (order, offset, _) = @schema.compare_reference_fragment(
              projected.output,
              field.name,
              state.metadata_offset,
              64,
            )
            state.metadata_offset = offset
            match order {
              None => {
                used += 1
                continue
              }
              Some(0) => ()
              Some(_) => {
                state.metadata_projection_field += 1
                used += 1
                continue
              }
            }
          }
          source_name = projected.input
        }
        // The last ordered binding wins, exactly as the former ordinal Map.
        if state.metadata_projection is None && state.metadata_binding >= 0 {
          let (order, offset, _) = @schema.compare_reference_fragment(
            @schema.Unqualified(
              @lower.binding_at(state.bindings.unwrap(), state.metadata_binding).unwrap().0,
            ),
            field.name,
            state.metadata_offset,
            64,
          )
          state.metadata_offset = offset
          match order {
            None => ()
            Some(0) => {
              state.row_sources.push(BindingColumn(state.metadata_binding))
              state.column += 1
              state.metadata_binding = state.bindings
                .map(@lower.bindings_count)
                .unwrap_or(0) -
                1
            }
            Some(_) => state.metadata_binding -= 1
          }
          used += 1
          continue
        }
        if state.metadata_lookup is None {
          guard start_row_metadata_lookup(
              fixed_relation_read_schema(state.input),
              source_name,
              state.workspace,
            )
            is Some(cursor) else {
            return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
          }
          state.metadata_lookup = Some(cursor)
        }
        match advance_row_metadata_lookup(state.metadata_lookup.unwrap()) {
          None => ()
          Some(column) => {
            state.metadata_lookup = None
            if column < 0 {
              if state.metadata_source is Some(_) {
                state.metadata_generated_field = 0
                used += 1
                continue
              }
              return fail_bounded_binding_rows(
                InvalidExecution,
                progress,
                used + 1,
              )
            }
            state.row_sources.push(InputColumn(column, Some(field.contract)))
            state.column += 1
            state.metadata_binding = state.bindings
              .map(@lower.bindings_count)
              .unwrap_or(0) -
              1
            state.metadata_projection_field = 0
          }
        }
        used += 1
      }
      PrepareOperationMetadata => {
        guard state.metadata_source is Some(field) else {
          return fail_bounded_binding_rows(InvalidExecution, progress, used)
        }
        if state.metadata_lookup is None {
          guard start_row_metadata_lookup(
              fixed_relation_read_schema(state.input),
              field,
              state.workspace,
            )
            is Some(cursor) else {
            return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
          }
          state.metadata_lookup = Some(cursor)
        }
        match advance_row_metadata_lookup(state.metadata_lookup.unwrap()) {
          None => ()
          Some(column) => {
            state.metadata_lookup = None
            if column < 0 {
              return fail_bounded_binding_rows(
                InvalidExecution,
                progress,
                used + 1,
              )
            }
            if state.json_path is Some(_) {
              state.json_source_column = column
            } else if state.watermark is Some((_, timestamp, policy, threshold)) {
              state.watermark = Some((column, timestamp, policy, threshold))
            } else if state.lag is Some((_, output, offset)) {
              state.lag = Some((column, output, offset))
            } else {
              return fail_bounded_binding_rows(
                InvalidExecution,
                progress,
                used + 1,
              )
            }
            release_slots(state.workspace, 1)
            state.metadata_source = None
            state.phase = ChargeInput
          }
        }
        used += 1
      }
      PrepareDistinctTerms => {
        if state.column == state.output_names.length() {
          state.column = 0
          state.phase = ChargeInput
          continue
        }
        guard @schema.field_at(state.output_schema, state.column) is Some(_) else {
          return fail_bounded_binding_rows(InvalidExecution, progress, used)
        }
        if !reserve_slots(state.workspace, 1) ||
          !spend_control(state.control, 1) {
          return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
        }
        guard binding_row_source(state, state.column)
          is Some(InputColumn(source, _)) else {
          return fail_bounded_binding_rows(InvalidExecution, progress, used)
        }
        state.sort_orders.push({
          column: source,
          descending: false,
          nulls_first: false,
        })
        state.column += 1
        used += 1
      }
      PrepareDedupeTerms => {
        guard state.dedupe_kernel is Some(kernel) else {
          return fail_bounded_binding_rows(InvalidExecution, progress, used)
        }
        let total = state.dedupe_key_terms + state.dedupe_order_terms
        if state.column == total {
          state.column = 0
          state.phase = ChargeInput
          continue
        }
        let key = state.column < state.dedupe_key_terms
        let (field, descending, nulls_first) = if key {
          guard @lower.kernel_dedupe_key_at(kernel, state.column) is Some(field) else {
            return fail_bounded_binding_rows(InvalidExecution, progress, used)
          }
          (field, false, true)
        } else {
          guard @lower.kernel_dedupe_order_at(
              kernel,
              state.column - state.dedupe_key_terms,
            )
            is Some(order) else {
            return fail_bounded_binding_rows(InvalidExecution, progress, used)
          }
          order
        }
        let column = match
          advance_row_term_preparation(state, field, if key { 1 } else { 2 }) {
          Err(issue) =>
            return fail_bounded_binding_rows(Rows(issue), progress, used + 1)
          Ok(None) => {
            used += 1
            continue
          }
          Ok(Some(column)) => column
        }
        let order = { column, descending, nulls_first, }
        state.sort_orders.push(order)
        if !key {
          state.dedupe_orders.push(order)
        }
        state.column += 1
        used += 1
      }
      InitializeDistinctKeep => {
        if state.distinct_keep.length() == count {
          state.distinct_cursor = 0
          state.phase = if state.dedupe { MarkDedupe } else { MarkDistinct }
          continue
        }
        if !spend_control(state.control, 1) {
          return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
        }
        state.distinct_keep.push(false)
        used += 1
      }
      MarkDistinct => {
        if state.distinct_cursor == count {
          release_slots(state.workspace, count + state.sort_orders.length())
          state.sorted_indices = None
          state.sort_orders = []
          state.row = 0
          state.phase = BeginRow
          continue
        }
        guard state.sorted_indices is Some(indices) else {
          return fail_bounded_binding_rows(InvalidExecution, progress, used)
        }
        if state.comparison.phase == -1 && !spend_control(state.control, 1) {
          return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
        }
        let first = if state.distinct_cursor == 0 {
          true
        } else {
          match
            bounded_row_comparison_step(
              state,
              indices[state.distinct_cursor - 1],
              indices[state.distinct_cursor],
              state.sort_orders.length(),
            ) {
            Ok(Some(comparison)) => comparison != 0
            Ok(None) => {
              used += 1
              continue
            }
            Err(issue) =>
              return fail_bounded_binding_rows(
                Rows(ordering_row_issue(issue)),
                progress,
                used + 1,
              )
          }
        }
        if first {
          state.distinct_keep[indices[state.distinct_cursor]] = true
        }
        state.distinct_cursor += 1
        used += 1
      }
      MarkDedupe => {
        if state.distinct_cursor == count {
          release_slots(
            state.workspace,
            state.sort_orders.length() + state.dedupe_orders.length(),
          )
          state.sort_orders = []
          state.dedupe_orders = []
          state.row = 0
          state.phase = BeginRow
          continue
        }
        guard state.sorted_indices is Some(indices) else {
          return fail_bounded_binding_rows(InvalidExecution, progress, used)
        }
        let candidate = indices[state.distinct_cursor]
        if state.distinct_cursor == 0 {
          if !spend_control(state.control, 1) {
            return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
          }
          state.distinct_keep[candidate] = true
          state.dedupe_leader = candidate
          state.distinct_cursor += 1
          used += 1
          continue
        }
        if !state.dedupe_compare_order && state.dedupe_key_terms > 0 {
          if state.comparison.phase == -1 && !spend_control(state.control, 1) {
            return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
          }
          match
            bounded_row_comparison_step(
              state,
              state.dedupe_leader,
              candidate,
              state.dedupe_key_terms,
            ) {
            Ok(None) => ()
            Ok(Some(0)) => state.dedupe_compare_order = true
            Ok(Some(_)) => {
              state.distinct_keep[candidate] = true
              state.dedupe_leader = candidate
              state.distinct_cursor += 1
            }
            Err(issue) =>
              return fail_bounded_binding_rows(
                Rows(ordering_row_issue(issue)),
                progress,
                used + 1,
              )
          }
          used += 1
          continue
        }
        if state.comparison.phase == -1 && !spend_control(state.control, 1) {
          return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
        }
        match
          bounded_row_comparison_step_with(
            state.comparison,
            state.dedupe_orders,
            state.control,
            (row, column) => fixed_relation_read_cell(state.input, row, column),
            state.dedupe_leader,
            candidate,
            state.dedupe_order_terms,
          ) {
          Ok(None) => ()
          Ok(Some(0)) =>
            return fail_bounded_binding_rows(
              Rows(DedupeTopTie(state.dedupe_leader, candidate)),
              progress,
              used + 1,
            )
          Ok(Some(_)) => {
            state.dedupe_compare_order = false
            state.distinct_cursor += 1
          }
          Err(issue) =>
            return fail_bounded_binding_rows(
              Rows(ordering_row_issue(issue)),
              progress,
              used + 1,
            )
        }
        used += 1
      }
      CheckUniqueKeys => {
        guard state.unique_keys is Some(keys) else {
          return fail_bounded_binding_rows(InvalidExecution, progress, used)
        }
        if state.unique_key == @lower.unique_key_count(keys) {
          state.phase = StartSort
          continue
        }
        if state.unique_row < 0 {
          let column = match
            advance_row_term_preparation(
              state,
              @lower.unique_key_at(keys, state.unique_key).unwrap(),
              1,
            ) {
            Err(issue) =>
              return fail_bounded_binding_rows(Rows(issue), progress, used + 1)
            Ok(None) => {
              used += 1
              continue
            }
            Ok(Some(column)) => column
          }
          state.sort_orders.push({
            column,
            descending: false,
            nulls_first: false,
          })
          state.unique_row = 0
          used += 1
        } else if state.unique_row < count {
          if !spend_control(state.control, 1) {
            return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
          }
          let column = state.sort_orders[state.unique_key].column
          guard fixed_relation_read_cell(state.input, state.unique_row, column)
            is Some(value) else {
            return fail_bounded_binding_rows(InvalidExecution, progress, used)
          }
          if value is Null {
            return fail_bounded_binding_rows(
              Rows(AssertionNullKey(state.unique_row, state.unique_key)),
              progress,
              used + 1,
            )
          }
          state.unique_row += 1
          used += 1
        } else {
          state.unique_key += 1
          state.unique_row = -1
        }
      }
      CheckUniquePairs => {
        if state.unique_pair >= count {
          release_slots(state.workspace, count + state.sort_orders.length())
          state.sorted_indices = None
          state.sort_orders = []
          state.phase = ChargeInput
          continue
        }
        guard state.sorted_indices is Some(indices) else {
          return fail_bounded_binding_rows(InvalidExecution, progress, used)
        }
        if state.comparison.phase == -1 && !spend_control(state.control, 1) {
          return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
        }
        let left = indices[state.unique_pair - 1]
        let right = indices[state.unique_pair]
        match
          bounded_row_comparison_step(
            state,
            left,
            right,
            state.sort_orders.length(),
          ) {
          Ok(None) => {
            used += 1
            continue
          }
          Ok(Some(0)) =>
            return fail_bounded_binding_rows(
              Rows(AssertionDuplicate(left, right)),
              progress,
              used + 1,
            )
          Ok(Some(_)) => ()
          Err(issue) =>
            return fail_bounded_binding_rows(
              Rows(ordering_row_issue(issue)),
              progress,
              used + 1,
            )
        }
        state.unique_pair += 1
        used += 1
      }
      ChargeInput => {
        if state.borrowed_projection is Some(original) {
          let measure = original.projection_measure.unwrap()
          if !projection_usage_fits(measure, state.input_values.limits) {
            return fail_bounded_binding_rows(InputLimit, progress, used)
          }
          let control_work = count.to_int64() *
            (
              2L +
              @schema.field_reference_name_bytes(state.output_schema).to_int64()
            )
          if control_work > state.control.remaining.to_int64() {
            return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
          }
          if !projection_usage_fits(measure, state.output_values.limits) {
            let issue : BoundedBindingRowsIssue = if state.measure_projected_capture_once {
              Capture(CaptureLimit)
            } else {
              Rows(RowLimit)
            }
            return fail_bounded_binding_rows(issue, progress, used)
          }
          if !reserve_slots(state.workspace, 1) {
            return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
          }
          if measure.funding is ProjectionImported(bytes) {
            guard state.output is Some(output) else {
              return fail_bounded_binding_rows(InvalidExecution, progress, used)
            }
            if !fund_output_retention(
                output.buffer.budget,
                measure.usage.nodes,
                measure.usage.text_bytes,
                measured_bytes=Some(bytes),
              ) ||
              !output.buffer.open {
              return fail_bounded_binding_rows(
                Capture(CaptureLimit),
                progress,
                used,
              )
            }
          }
          state.control.remaining -= control_work.to_int()
          state.row = count
          state.phase = FinishOutput
          progress += count
          used += 1
          continue
        }
        if state.charge_row == count {
          // No value/frame references survive into input retention.
          state.charge_measure = None
          state.phase = RetainInputs
          continue
        }
        if !state.charge_open {
          if !spend_control(state.control, 1) ||
            !charge_node(state.input_values, 1) {
            return fail_bounded_binding_rows(InputLimit, progress, used)
          }
          state.charge_open = true
          used += 1
        } else if state.charge_column < state.input_names.length() {
          let column = state.charge_column
          if state.charge_measure is None ||
            state.charge_measure.unwrap().frames.is_empty() {
            let charged = match
              bounded_binding_input_charge_cell(
                state.input,
                state.charge_row,
                column,
                projection_current=state.scoped_projection,
              ) {
              Ok(value) => value
              Err(issue) =>
                return fail_bounded_binding_rows(issue, progress, used)
            }
            match
              advance_binding_name_value(
                state,
                state.input_names[column],
                state.input_values,
              ) {
              Err(NameValueLimit) =>
                return fail_bounded_binding_rows(InputLimit, progress, used)
              Err(NameWorkspaceLimit) =>
                return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
              Ok(false) => {
                used += 1
                continue
              }
              Ok(true) => ()
            }
            guard charged is Some(value) else {
              if !charge_node(state.input_values, 2) {
                return fail_bounded_binding_rows(InputLimit, progress, used)
              }
              state.charge_column += 1
              used += 1
              continue
            }
            match state.charge_measure {
              Some(cursor) =>
                if !restart_completed_stepped_measure(cursor, value) {
                  return fail_bounded_binding_rows(
                    Rows(RowLimit),
                    progress,
                    used,
                  )
                }
              None => {
                guard start_stepped_measure_result(value, state.workspace)
                  is Some(cursor) else {
                  return fail_bounded_binding_rows(
                    Rows(RowLimit),
                    progress,
                    used,
                  )
                }
                state.charge_measure = Some(cursor)
              }
            }
          }
          let cursor = state.charge_measure.unwrap()
          match advance_stepped_measure_result(cursor, state.input_values) {
            SteppedMeasureLimit =>
              return fail_bounded_binding_rows(InputLimit, progress, used)
            SteppedMeasureWorkspaceLimit =>
              return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
            SteppedMeasureContinue => ()
            SteppedMeasureComplete => {
              clear_stepped_measure(cursor)
              state.charge_column += 1
            }
          }
          used += 1
        } else {
          if state.watermark is Some((column, timestamp, _, _)) {
            if !spend_control(state.control, 1) {
              return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
            }
            guard fixed_relation_read_cell(
                state.input,
                state.charge_row,
                column,
              )
              is Some(value) else {
              return fail_bounded_binding_rows(InvalidExecution, progress, used)
            }
            let time = match
              window_time_milliseconds(value, timestamp, state.control) {
              Ok(time) => time
              Err(issue) =>
                return fail_bounded_binding_rows(
                  Rows(window_time_row_issue(issue, state.charge_row)),
                  progress,
                  used,
                )
            }
            state.watermark_times.push(time)
            used += 1
          }
          if state.take_range is Some(_) && !spend_control(state.control, 1) {
            return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
          }
          state.charge_row += 1
          state.charge_column = 0
          state.charge_open = false
          if state.take_range is Some(_) {
            used += 1
          }
        }
      }
      RetainInputs => {
        if state.distinct {
          state.phase = StartSort
          continue
        }
        if state.lag is Some(_) {
          state.column = 0
          state.phase = ChargeSortNames
          continue
        }
        if state.take_range is Some(_) {
          state.column = 0
          state.phase = if state.sort_kernel is Some(_) {
            ChargeSortNames
          } else {
            ChargeTakeNames
          }
          continue
        }
        if state.logical is None {
          state.phase = BeginRow
          continue
        }
        if state.input_row == count {
          state.phase = BeginRow
          continue
        }
        guard state.logical is Some(logical) && state.scope is Some(scope) else {
          return fail_bounded_binding_rows(InvalidExecution, progress, used)
        }
        let source : BoundedBindingRow = {
          input: state.input,
          row: state.input_row,
          width: state.input_names.length(),
        }
        let small = state.input_logical is None &&
          bounded_small_logical_row(state.input_names, source)
        let root = if small {
          match
            retain_bounded_input_logical_row(logical, state.input_names, source) {
            Ok(value) => value
            Err(issue) =>
              return fail_bounded_binding_rows(
                Rows(LogicalRows(issue)),
                progress,
                used,
              )
          }
        } else {
          if !spend_control(state.control, 1) {
            return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
          }
          used += 1
          if state.input_logical is None {
            state.input_logical = match
              start_stepped_logical_row(
                logical,
                state.input_names,
                source,
                state.workspace,
              ) {
              Ok(cursor) => Some(cursor)
              Err(issue) =>
                return fail_bounded_binding_rows(Rows(issue), progress, used)
            }
          }
          match
            advance_stepped_borrowed_input_logical_row(
              state.input_logical.unwrap(),
            ) {
            Ok(None) => continue
            Ok(Some(root)) => {
              state.input_logical = None
              root
            }
            Err(issue) =>
              return fail_bounded_binding_rows(Rows(issue), progress, used)
          }
        }
        // Each retained input root occupies this same finite workspace. Fund
        // its registry/input entry before either array can be extended.
        if !reserve_slots(state.workspace, 1) {
          release_logical_root(logical, root) |> ignore
          return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
        }
        let lease = match register_scope_root(scope, root) {
          Ok(value) => value
          Err(issue) => {
            release_slots(state.workspace, 1)
            return fail_bounded_binding_rows(
              Rows(LogicalRows(issue)),
              progress,
              used,
            )
          }
        }
        state.input_roots.push(lease)
        state.input_row += 1
        // Small rows keep their former single-step charge. The cursor already
        // consumed this advance when it completed a larger row.
        if small {
          used += 1
        }
      }
      ChargeSortNames => {
        if state.column == state.input_names.length() {
          state.sort_row = 0
          state.phase = ChargeSortRows
          continue
        }
        if state.name_charge is None && !spend_control(state.control, 1) {
          return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
        }
        match
          advance_binding_name_control_bytes(
            state,
            state.input_names[state.column],
          ) {
          Err(issue) =>
            return fail_bounded_binding_rows(Rows(issue), progress, used + 1)
          Ok(false) => {
            used += 1
            continue
          }
          Ok(true) => ()
        }
        state.column += 1
        used += 1
      }
      ChargeSortRows => {
        if state.sort_row == count {
          state.column = 0
          state.phase = PrepareSortTerms
          continue
        }
        if !spend_control(state.control, 1) {
          return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
        }
        state.sort_row += 1
        used += 1
      }
      PrepareSortTerms => {
        guard state.sort_kernel is Some(kernel) else {
          return fail_bounded_binding_rows(InvalidExecution, progress, used)
        }
        if state.column ==
          state.partition_terms + @lower.kernel_sort_term_count(kernel) {
          state.phase = StartSort
          continue
        }
        let (field, descending, nulls_first) = if state.column <
          state.partition_terms {
          let field = if state.lag is Some(_) {
            @lower.kernel_lag_partition_at(kernel, state.column)
          } else {
            @lower.kernel_top_k_partition_at(kernel, state.column)
          }
          guard field is Some(field) else {
            return fail_bounded_binding_rows(InvalidExecution, progress, used)
          }
          (field, false, true)
        } else {
          guard @lower.kernel_sort_term_at(
              kernel,
              state.column - state.partition_terms,
            )
            is Some(order) else {
            return fail_bounded_binding_rows(InvalidExecution, progress, used)
          }
          order
        }
        let column = match advance_row_term_preparation(state, field, 0) {
          Err(InvalidRows) =>
            return fail_bounded_binding_rows(
              InvalidExecution,
              progress,
              used + 1,
            )
          Err(issue) =>
            return fail_bounded_binding_rows(Rows(issue), progress, used + 1)
          Ok(None) => {
            used += 1
            continue
          }
          Ok(Some(column)) => column
        }
        state.sort_orders.push({ column, descending, nulls_first, })
        state.column += 1
        used += 1
      }
      StartSort => {
        if state.sort_orders.is_empty() {
          if !reserve_slots(state.workspace, count) {
            return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
          }
          state.sorted_indices = Some([])
          state.sort_row = 0
          state.phase = SortIdentityRows
          continue
        }
        // The merge owns two index arrays. Reserve both before its first step.
        if count > (state.workspace.limit - state.workspace.live) / 2 ||
          !reserve_slots(state.workspace, count * 2) {
          return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
        }
        state.sort_execution = start_bounded_index_sort_stepped(
          state.engine,
          count,
          bounded_binding_sort_comparator(state),
          before_step=Some(() => {
            if !(state.available)() {
              state.sort_input_unavailable = true
              return false
            }
            state.comparison.phase != -1 || spend_control(state.control, 1)
          }),
        )
        guard state.sort_execution is Some(_) else {
          return fail_bounded_binding_rows(InvalidExecution, progress, used)
        }
        state.phase = SortRows
        used += 1
      }
      SortIdentityRows => {
        if state.sort_row == count {
          state.sort_row = 0
          state.phase = if state.distinct {
            if !reserve_slots(state.workspace, count) {
              return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
            }
            InitializeDistinctKeep
          } else if state.lag is Some(_) {
            InitializeLagValues
          } else if state.sort_only {
            BeginRow
          } else {
            ChargeSortedRows
          }
          continue
        }
        if !spend_control(state.control, 1) {
          return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
        }
        guard state.sorted_indices is Some(indices) else {
          return fail_bounded_binding_rows(InvalidExecution, progress, used)
        }
        indices.push(state.sort_row)
        state.sort_row += 1
        used += 1
      }
      SortRows => {
        guard state.sort_execution is Some(execution) else {
          return fail_bounded_binding_rows(InvalidExecution, progress, used)
        }
        // Share the parent's quantum and account for any short terminal batch.
        let previous_work = execution.reported_work
        let poll = match advance_bounded_index_sort(execution, quantum - used) {
          Err(issue) =>
            return fail_bounded_binding_rows(Rows(issue), progress, used)
          Ok(value) => value
        }
        used += (execution.reported_work - previous_work).to_int()
        match poll {
          BoundedIndexSortFailed(issue) =>
            return fail_bounded_binding_rows(
              if state.sort_input_unavailable {
                InvalidExecution
              } else {
                Rows(issue)
              },
              progress,
              used,
            )
          BoundedIndexSortStopped(reason) =>
            return @bounded.Stopped(reason, progress, used)
          BoundedIndexSortContinue => ()
          BoundedIndexSortComplete(indices) => {
            cleanup_bounded_index_sort(execution) |> ignore
            state.sort_execution = None
            release_slots(state.workspace, count)
            state.sorted_indices = Some(indices)
            state.sort_row = 0
            state.sort_column = 0
            state.sort_charge_open = false
            state.phase = if state.unique_keys is Some(_) {
              CheckUniquePairs
            } else if state.distinct {
              if !reserve_slots(state.workspace, count) {
                return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
              }
              InitializeDistinctKeep
            } else if state.lag is Some(_) {
              InitializeLagValues
            } else if state.sort_only {
              BeginRow
            } else {
              ChargeSortedRows
            }
            used += 1
          }
        }
      }
      InitializeLagValues => {
        if !state.lag_values_reserved {
          if !reserve_slots(state.workspace, count) {
            return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
          }
          state.lag_values_reserved = true
        }
        if state.lag_values.length() == count {
          state.lag_position = 0
          state.lag_partition_start = 0
          state.phase = BuildLagValues
          continue
        }
        if !spend_control(state.control, 1) {
          return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
        }
        state.lag_values.push(Null)
        used += 1
      }
      BuildLagValues => {
        guard state.lag is Some((source_column, _, offset)) &&
          state.sorted_indices is Some(indices) else {
          return fail_bounded_binding_rows(InvalidExecution, progress, used)
        }
        if state.lag_position == count {
          release_slots(state.workspace, count)
          state.sorted_indices = None
          state.phase = BeginRow
          continue
        }
        if !state.lag_row_open {
          if !spend_control(state.control, 1) {
            return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
          }
          state.lag_row_open = true
          used += 1
          continue
        }
        let position = state.lag_position
        if position > 0 {
          let same = match
            bounded_row_comparison_step(
              state,
              indices[position - 1],
              indices[position],
              state.partition_terms,
            ) {
            Ok(Some(value)) => value == 0
            Ok(None) => {
              used += 1
              continue
            }
            Err(issue) =>
              return fail_bounded_binding_rows(
                Rows(ordering_row_issue(issue)),
                progress,
                used + 1,
              )
          }
          if !same {
            state.lag_partition_start = position
          }
        }
        let within = position - state.lag_partition_start
        if within.to_int64() >= offset {
          guard fixed_relation_read_cell(
              state.input,
              indices[position - offset.to_int()],
              source_column,
            )
            is Some(value) else {
            return fail_bounded_binding_rows(InvalidExecution, progress, used)
          }
          state.lag_values[indices[position]] = value
        }
        state.lag_position += 1
        state.lag_row_open = false
        used += 1
      }
      ChargeSortedRows => {
        if state.sort_row == count {
          state.column = 0
          state.phase = ChargeTakeNames
          continue
        }
        guard state.sorted_indices is Some(indices) else {
          return fail_bounded_binding_rows(InvalidExecution, progress, used)
        }
        if !state.sort_charge_open {
          if !spend_control(state.control, 1) ||
            !charge_node(
              state.output_values,
              1,
              storage=Some(
                estimated_row_storage_bytes(state.output_names.length()),
              ),
            ) {
            return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
          }
          state.sort_charge_open = true
          used += 1
        } else if state.sort_column < state.input_names.length() {
          if state.sort_measure is None {
            guard bounded_binding_input_charge_cell(
                state.input,
                indices[state.sort_row],
                state.sort_column,
              )
              is Ok(cell) else {
              return fail_bounded_binding_rows(InvalidExecution, progress, used)
            }
            if !spend_control(state.control, 1) ||
              !charge_text(
                state.output_values,
                state.input_names[state.sort_column],
              ) {
              return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
            }
            guard cell is Some(value) else {
              if !charge_node(state.output_values, 2) {
                return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
              }
              state.sort_column += 1
              used += 1
              continue
            }
            guard start_stepped_measure_result(value, state.workspace)
              is Some(cursor) else {
              return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
            }
            state.sort_measure = Some(cursor)
          }
          let cursor = state.sort_measure.unwrap()
          match advance_stepped_measure_result(cursor, state.output_values) {
            SteppedMeasureLimit | SteppedMeasureWorkspaceLimit =>
              return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
            SteppedMeasureContinue => ()
            SteppedMeasureComplete => {
              clear_stepped_measure(cursor)
              state.sort_measure = None
              state.sort_column += 1
            }
          }
          used += 1
        } else {
          state.sort_row += 1
          state.sort_column = 0
          state.sort_charge_open = false
        }
      }
      ChargeTakeNames => {
        if state.column == state.output_names.length() {
          guard state.take_range is Some((start, _)) else {
            return fail_bounded_binding_rows(InvalidExecution, progress, used)
          }
          state.row = start
          state.phase = BeginRow
          continue
        }
        if state.name_charge is None && !spend_control(state.control, 1) {
          return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
        }
        match
          advance_binding_name_control_bytes(
            state,
            state.output_names[state.column],
          ) {
          Err(issue) =>
            return fail_bounded_binding_rows(Rows(issue), progress, used + 1)
          Ok(false) => {
            used += 1
            continue
          }
          Ok(true) => ()
        }
        state.column += 1
        used += 1
      }
      BeginRow => {
        if state.take_range is Some((_, end)) && state.row >= end {
          state.phase = FinishOutput
          continue
        }
        if state.row == count {
          state.phase = FinishOutput
          continue
        }
        if state.watermark is Some((_, _, policy, threshold)) &&
          !state.watermark_checked {
          if !spend_control(state.control, 1) {
            return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
          }
          guard state.watermark_times.get(state.row) is Some(time) else {
            return fail_bounded_binding_rows(InvalidExecution, progress, used)
          }
          let watermark = match threshold {
            @lower.FixedWatermark(value) => value
            @lower.PrefixWatermark(skew, _) => {
              if !state.watermark_has_prefix ||
                time > state.watermark_prefix_max {
                state.watermark_prefix_max = time
                state.watermark_has_prefix = true
              }
              let value = state.watermark_prefix_max - skew.to_double()
              if value.is_nan() || value.is_inf() {
                return fail_bounded_binding_rows(
                  Rows(WindowArithmetic(state.row)),
                  progress,
                  used,
                )
              }
              if value == 0.0 {
                0.0
              } else {
                value
              }
            }
          }
          state.watermark_current = watermark
          state.watermark_late = time < watermark
          if state.watermark_late && policy is @relation.DropLate {
            state.row += 1
          } else {
            state.watermark_checked = true
          }
          used += 1
          continue
        }
        if state.partition_limit is Some(limit) && !state.partition_checked {
          if state.comparison.phase == -1 && !spend_control(state.control, 1) {
            return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
          }
          guard state.sorted_indices is Some(indices) else {
            return fail_bounded_binding_rows(InvalidExecution, progress, used)
          }
          let source = indices[state.row]
          let different = if state.partition_leader < 0 {
            true
          } else {
            match
              bounded_row_comparison_step(
                state,
                state.partition_leader,
                source,
                state.partition_terms,
              ) {
              Ok(Some(value)) => value != 0
              Ok(None) => {
                used += 1
                continue
              }
              Err(issue) =>
                return fail_bounded_binding_rows(
                  Rows(ordering_row_issue(issue)),
                  progress,
                  used + 1,
                )
            }
          }
          if different {
            state.partition_leader = source
            state.partition_taken = 0L
          }
          state.partition_checked = true
          used += 1
          if state.partition_taken >= limit {
            state.row += 1
            state.partition_checked = false
          } else {
            state.partition_taken += 1L
          }
          continue
        }
        if state.distinct {
          if !spend_control(state.control, 1) {
            return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
          }
          let selected = if state.dedupe {
            guard state.sorted_indices is Some(indices) else {
              return fail_bounded_binding_rows(InvalidExecution, progress, used)
            }
            indices[state.row]
          } else {
            state.row
          }
          if !state.distinct_keep[selected] {
            state.row += 1
            used += 1
            continue
          }
        }
        if state.control.remaining == 0 {
          return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
        }
        state.control.remaining -= 1
        if state.logical is Some(logical) {
          match charge_logical_work(logical, 1L) {
            Err(issue) =>
              return fail_bounded_binding_rows(
                Rows(LogicalRows(issue)),
                progress,
                used,
              )
            Ok(_) => ()
          }
        }
        state.snapshot = []
        state.output_row = []
        state.checked_row = []
        state.capture_row = []
        state.output_requires_steps = state.output_names.length() > 8
        state.column = 0
        state.phase = if state.json_path is Some(_) {
          PickJson
        } else if state.preserve_presence &&
          state.projection_ordinals is Some(_) {
          CopyPresenceRow
        } else if state.projection_ordinals is Some(_) {
          BuildOutputRow
        } else {
          SnapshotRow
        }
        used += 1
      }
      PickJson => {
        guard state.json_path is Some(path) else {
          return fail_bounded_binding_rows(InvalidExecution, progress, used)
        }
        if state.json_segment < 0 {
          guard fixed_relation_read_cell(
              state.input,
              state.row,
              state.json_source_column,
            )
            is Some(source) else {
            return fail_bounded_binding_rows(InvalidExecution, progress, used)
          }
          state.json_current = match source {
            Null => None
            Captured(value) => Some(value)
            _ =>
              return fail_bounded_binding_rows(
                Rows(InvalidRows),
                progress,
                used,
              )
          }
          state.json_segment = 0
          used += 1
          continue
        }
        if state.json_segment == @lower.json_pick_path_count(path) {
          state.json_picked = Some(
            match state.json_current {
              None => Null
              Some(value) => capture(value)
            },
          )
          state.column = 0
          state.phase = BuildOutputRow
          used += 1
          continue
        }
        match state.json_current {
          None | Some(@admitted.Null) => {
            state.json_picked = Some(Null)
            state.column = 0
            state.phase = BuildOutputRow
            used += 1
          }
          Some(@admitted.Object(fields)) => {
            if state.json_field == @admitted.element_count(fields) {
              return fail_bounded_binding_rows(
                Rows(InvalidRows),
                progress,
                used,
              )
            }
            guard @admitted.element_at(fields, state.json_field)
              is Some((name, value)) else {
              return fail_bounded_binding_rows(InvalidExecution, progress, used)
            }
            if !state.json_name_open {
              if !spend_control(state.control, 1) {
                return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
              }
              state.json_name_open = true
              used += 1
              continue
            }
            if state.json_name_offset < name.length() {
              let offset = state.json_name_offset
              let next = match
                bounded_text_charge_step(state.control, name, offset) {
                Ok(next) => next
                Err(_) =>
                  return fail_bounded_binding_rows(
                    Rows(RowLimit),
                    progress,
                    used,
                  )
              }
              guard @lower.json_pick_path_at(path, state.json_segment)
                is Some(segment) else {
                return fail_bounded_binding_rows(
                  InvalidExecution,
                  progress,
                  used,
                )
              }
              if next > segment.length() ||
                name[offset] != segment[offset] ||
                (next == offset + 2 && name[offset + 1] != segment[offset + 1]) {
                state.json_name_matches = false
              }
              state.json_name_offset = next
              used += 1
              continue
            }
            guard @lower.json_pick_path_at(path, state.json_segment)
              is Some(segment) else {
              return fail_bounded_binding_rows(InvalidExecution, progress, used)
            }
            if state.json_name_matches && name.length() == segment.length() {
              state.json_current = Some(value)
              state.json_segment += 1
              state.json_field = 0
            } else {
              state.json_field += 1
            }
            state.json_name_offset = 0
            state.json_name_open = false
            state.json_name_matches = true
            used += 1
          }
          Some(_) =>
            return fail_bounded_binding_rows(Rows(InvalidRows), progress, used)
        }
      }
      SnapshotRow => {
        if state.column == state.input_names.length() {
          match state.predicate {
            Some(predicate) => {
              guard state.logical is Some(logical) else {
                return fail_bounded_binding_rows(
                  InvalidExecution,
                  progress,
                  used,
                )
              }
              if !reserve_slots(state.workspace, 2) {
                return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
              }
              state.predicate_execution = match
                expression_frame_with_input(
                  predicate,
                  indexed_expression_input(state.snapshot),
                  [],
                  state.control,
                  state.workspace,
                  Some(
                    expression_roots(
                      logical,
                      state.workspace.limit,
                      query_time=state.scope.bind(s => s.query_time),
                    ),
                  ),
                ) {
                Ok(value) => Some(value)
                Err(issue) =>
                  return fail_bounded_binding_rows(
                    Rows(evaluation_row_issue(state.row, 0, issue)),
                    progress,
                    used,
                  )
              }
              state.phase = EvaluatePredicate
            }
            None => {
              guard state.scope is Some(scope) else {
                return fail_bounded_binding_rows(
                  InvalidExecution,
                  progress,
                  used,
                )
              }
              guard state.bindings is Some(bindings) else {
                return fail_bounded_binding_rows(
                  InvalidExecution,
                  progress,
                  used,
                )
              }
              state.binding_execution = Some(
                start_prepared_bindings_with_input(
                  bindings,
                  indexed_expression_input(state.snapshot),
                  state.control,
                  state.workspace,
                  scope,
                  state.row,
                ),
              )
              state.phase = EvaluateBindings
            }
          }
          continue
        }
        // Snapshot construction copies existing checked name references only.
        // Actual expression lookup and semantic row/name measurement keep
        // their original full charges; no name bytes are traversed here.
        if !reserve_slots(state.workspace, 1) ||
          !spend_control(state.control, 1) {
          return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
        }
        let field = @schema.field_at(
          fixed_relation_read_schema(state.input),
          state.column,
        ).unwrap()
        if !state.preserve_presence || field.presence == @schema.Required {
          guard fixed_relation_read_cell(state.input, state.row, state.column)
            is Some(value) else {
            return fail_bounded_binding_rows(InvalidExecution, progress, used)
          }
          state.snapshot.push((state.input_names[state.column], value))
        } else {
          // Conditional cells never enter ordinary expression scope, even
          // when this particular row happens to contain a value.
          release_slots(state.workspace, 1)
        }
        state.column += 1
        used += 1
      }
      EvaluateBindings => {
        guard state.binding_execution is Some(execution) else {
          return fail_bounded_binding_rows(InvalidExecution, progress, used)
        }
        match advance_ordered_bindings_execution(execution) {
          Err(issue) =>
            return fail_bounded_binding_rows(Rows(issue), progress, used)
          Ok(OrderedBindingsContinue) => used += 1
          Ok(OrderedBindingsComplete(values, roots)) => {
            state.values = values
            state.slot_roots = roots
            state.binding_execution = None
            state.column = 0
            state.phase = if state.preserve_presence {
              CopyPresenceRow
            } else {
              BuildOutputRow
            }
            used += 1
          }
        }
      }
      EvaluatePredicate => {
        guard state.predicate_execution is Some(execution) else {
          return fail_bounded_binding_rows(InvalidExecution, progress, used)
        }
        match advance_expression_frame(execution) {
          Err(issue) =>
            return fail_bounded_binding_rows(
              Rows(evaluation_row_issue(state.row, 0, issue)),
              progress,
              used,
            )
          Ok(None) => used += 1
          Ok(Some(evaluated)) => {
            state.predicate_execution = None
            release_slots(state.workspace, 2)
            if evaluated.root is Some(root) {
              match release_logical_root(root.owner, root) {
                Err(issue) =>
                  return fail_bounded_binding_rows(
                    Rows(LogicalRows(issue)),
                    progress,
                    used,
                  )
                Ok(_) => ()
              }
            }
            match evaluated.value {
              Boolean(true) => {
                state.column = 0
                state.phase = if state.preserve_presence {
                  CopyPresenceRow
                } else {
                  BuildOutputRow
                }
              }
              Boolean(false) | Null => {
                if state.assertion {
                  return fail_bounded_binding_rows(
                    Rows(AssertionPredicate(state.row)),
                    progress,
                    used,
                  )
                }
                match release_expression_root(state.input_roots[state.row]) {
                  Err(issue) =>
                    return fail_bounded_binding_rows(
                      Rows(LogicalRows(issue)),
                      progress,
                      used,
                    )
                  Ok(_) => ()
                }
                release_slots(state.workspace, state.snapshot.length())
                state.snapshot = []
                state.row += 1
                state.phase = BeginRow
              }
              Number(_) | Text(_) | Captured(_) =>
                return fail_bounded_binding_rows(
                  Rows(
                    if state.assertion {
                      AssertionPredicate(state.row)
                    } else {
                      InvalidRows
                    },
                  ),
                  progress,
                  used,
                )
            }
            used += 1
          }
        }
      }
      CopyPresenceRow => {
        if state.column == state.output_names.length() {
          state.presence_usage_start = Some({
            nodes: state.output_values.nodes,
            text_bytes: state.output_values.text,
            work: state.output_values.work,
          })
          state.phase = ChargeOutputRow
          continue
        }
        if !reserve_slots(state.workspace, 1) ||
          !spend_control(state.control, 1) {
          return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
        }
        let source_row = match state.sorted_indices {
          Some(indices) => indices[state.row]
          None => state.row
        }
        guard binding_row_source(state, state.column) is Some(row_source) else {
          return fail_bounded_binding_rows(InvalidExecution, progress, used)
        }
        let cell = if row_source is BindingColumn(slot) {
          guard state.values.get(slot) is Some(value) &&
            @schema.field_at(state.output_schema, state.column) is Some(field) else {
            return fail_bounded_binding_rows(InvalidExecution, progress, used)
          }
          if !bounded_small_output_value(value) {
            guard start_ordered_output_value_recheck(
                value,
                field.contract,
                state.admitted_limits,
              )
              is Some(cursor) else {
              return fail_bounded_binding_rows(InvalidExecution, progress, used)
            }
            state.output_recheck = Some(cursor)
            state.phase = RecheckPresenceCell
            used += 1
            continue
          }
          guard checked_ordered_output_value(
              value,
              field.contract,
              state.admitted_limits,
            )
            is Some(checked) else {
            return fail_bounded_binding_rows(InvalidExecution, progress, used)
          }
          Some(checked.value)
        } else {
          guard row_source is InputColumn(column, _) else {
            return fail_bounded_binding_rows(InvalidExecution, progress, used)
          }
          match
            bounded_binding_input_charge_cell(state.input, source_row, column) {
            Ok(None) => None
            Ok(Some(_)) => {
              // An unchanged source field retains its admission proof. Binding
              // outputs were checked above; a present NULL stays Some(Null).
              let value = match state.input {
                CompletedRelation(read) => {
                  guard read.columns.get(column) is Some(source) &&
                    completed_presence_cell(
                      read.bound.output,
                      source_row,
                      source,
                    )
                    is Ok(Present(value)) else {
                    return fail_bounded_binding_rows(
                      InvalidExecution,
                      progress,
                      used,
                    )
                  }
                  value
                }
                SuppliedRelation(read) => {
                  guard captured_presence_cell(read.rows, source_row, column)
                    is Ok(Present(value)) else {
                    return fail_bounded_binding_rows(
                      InvalidExecution,
                      progress,
                      used,
                    )
                  }
                  value
                }
              }
              Some(value)
            }
            Err(issue) =>
              return fail_bounded_binding_rows(issue, progress, used)
          }
        }
        state.presence_cells.push(cell)
        state.column += 1
        used += 1
      }
      RecheckPresenceCell => {
        guard state.output_recheck is Some(cursor) else {
          return fail_bounded_binding_rows(InvalidExecution, progress, used)
        }
        match @admitted.advance_recheck_runtime_value(cursor) {
          RecheckContinue => ()
          RecheckFailed =>
            return fail_bounded_binding_rows(
              InvalidExecution,
              progress,
              used + 1,
            )
          RecheckComplete(checked, _, _) => {
            state.output_recheck = None
            state.presence_cells.push(Some(checked.value))
            state.column += 1
            state.phase = CopyPresenceRow
          }
        }
        used += 1
      }
      BuildOutputRow | CheckOutputRow(_) | MeasureOutputCell(_) => {
        if state.measure_projected_capture_once && !state.capture_charge_open {
          state.phase = ChargeCaptureRow
          continue
        }
        match advance_output_cell(state, quantum - used) {
          Err((issue, n)) =>
            return fail_bounded_binding_rows(issue, progress, used + n)
          Ok(n) => used += n
        }
      }
      ChargeOutputRow =>
        if !state.output_charge_open {
          if !charge_node(
              state.output_values,
              1,
              storage=Some(
                estimated_row_storage_bytes(state.output_names.length()),
              ),
            ) {
            return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
          }
          state.output_charge_open = true
          used += 1
        } else if state.output_charge_column < state.output_names.length() {
          let column = state.output_charge_column
          if state.output_charge_measure is None {
            match
              advance_binding_name_value(
                state,
                state.output_names[column],
                state.output_values,
              ) {
              Err(_) =>
                return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
              Ok(false) => {
                used += 1
                continue
              }
              Ok(true) => ()
            }
            let value = if state.preserve_presence {
              guard state.presence_cells.get(column) is Some(cell) else {
                return fail_bounded_binding_rows(
                  InvalidExecution,
                  progress,
                  used,
                )
              }
              guard cell is Some(value) else {
                if !charge_node(state.output_values, 2) {
                  return fail_bounded_binding_rows(
                    Rows(RowLimit),
                    progress,
                    used,
                  )
                }
                state.output_charge_column += 1
                used += 1
                continue
              }
              capture(value)
            } else {
              guard state.output_row.get(column) is Some(value) else {
                return fail_bounded_binding_rows(
                  InvalidExecution,
                  progress,
                  used,
                )
              }
              value
            }
            guard start_stepped_measure_result(value, state.workspace)
              is Some(cursor) else {
              return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
            }
            state.output_charge_measure = Some(cursor)
          }
          let cursor = state.output_charge_measure.unwrap()
          match advance_stepped_measure_result(cursor, state.output_values) {
            SteppedMeasureLimit | SteppedMeasureWorkspaceLimit =>
              return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
            SteppedMeasureContinue => ()
            SteppedMeasureComplete => {
              clear_stepped_measure(cursor)
              state.output_charge_measure = None
              state.output_charge_column += 1
            }
          }
          used += 1
        } else {
          state.phase = ChargeCaptureRow
        }
      ChargeCaptureRow => {
        guard state.output is Some(output) else {
          return fail_bounded_binding_rows(InvalidExecution, progress, used)
        }
        if !state.capture_charge_open {
          if !output.buffer.open ||
            output.buffer.reading ||
            (if !@schema.all_fields_required(output.buffer.schema) {
              output.buffer.presence_rows.length()
            } else {
              output.buffer.rows.length()
            }) >=
            output.buffer.max_rows ||
            !charge_node(
              output.buffer.budget,
              1,
              storage=Some(
                estimated_row_storage_bytes(
                  @schema.field_count(output.buffer.schema),
                ),
              ),
            ) {
            return fail_bounded_binding_rows(
              Capture(CaptureLimit),
              progress,
              used,
            )
          }
          state.capture_charge_open = true
          if state.measure_projected_capture_once {
            if !reserve_slots(state.workspace, state.output_names.length()) {
              return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
            }
            state.capture_row = Array(capacity=state.output_names.length())
            state.phase = BuildOutputRow
          }
          used += 1
        } else {
          let col = state.capture_charge_column
          if col >=
            (if state.preserve_presence {
              state.presence_cells.length()
            } else {
              state.checked_row.length()
            }) {
            state.phase = RetainOutputRow
            continue
          }
          match
            measure_output_cell(
              state,
              output,
              col,
              state.checked_row.get(col),
              -1,
            ) {
            Err(issue) =>
              return fail_bounded_binding_rows(issue, progress, used)
            Ok(_) => used += 1
          }
        }
      }
      RetainOutputRow => {
        if !state.preserve_presence &&
          !state.output_requires_steps &&
          !retain_row(state.output_row, state.output_names, state.output_values) {
          return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
        }
        state.phase = RetainOutputRoot
      }
      RetainOutputRoot => {
        if state.scope is Some(scope) {
          let source_row = if state.preserve_presence {
            match state.sorted_indices {
              Some(indices) => indices[state.row]
              None => state.row
            }
          } else {
            state.row
          }
          guard state.input_roots.get(source_row) is Some(root) else {
            return fail_bounded_binding_rows(InvalidExecution, progress, used)
          }
          let small = if state.output_logical is Some(_) {
            false
          } else if state.preserve_presence {
            if !reserve_slots(state.workspace, 1) {
              return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
            }
            let small = bounded_small_logical_row(
              state.output_names,
              Ref(state.presence_cells),
            )
            release_slots(state.workspace, 1)
            small
          } else {
            bounded_small_logical_row(state.output_names, state.output_row)
          }
          if state.output_logical is None && small {
            guard state.output is Some(output) else {
              return fail_bounded_binding_rows(InvalidExecution, progress, used)
            }
            let measured = if state.preserve_presence ||
              !state.output_requires_steps {
              state.output_values
            } else {
              output.buffer.budget
            }
            let usage : ValueUsage = {
              nodes: measured.nodes,
              text_bytes: measured.text,
              work: measured.work,
            }
            // Fund complete actual DATA while all producing roots still live,
            // before the logical transfer and persistent storage constructor.
            // Commit keeps its original current/admission check and same peak.
            if !fund_output_retention(
                output.buffer.budget,
                usage.nodes,
                usage.text_bytes,
                measured=Some(measured),
              ) ||
              !output.buffer.open {
              return fail_bounded_binding_rows(
                Capture(CaptureLimit),
                progress,
                used,
              )
            }
            let result = if state.preserve_presence {
              if !reserve_slots(state.workspace, 1) {
                return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
              }
              let result = row_event_funded_output(
                scope,
                state.output_names,
                Ref(state.presence_cells),
                state.slot_roots,
                root,
                output.buffer.budget,
                usage,
                sizing=Some(measured),
              )
              release_slots(state.workspace, 1)
              result
            } else {
              row_event_funded_output(
                scope,
                state.output_names,
                state.output_row,
                state.slot_roots,
                root,
                output.buffer.budget,
                usage,
                sizing=Some(measured),
              )
            }
            if result is Err(issue) {
              return fail_bounded_binding_rows(Rows(issue), progress, used)
            }
          } else {
            if !spend_control(state.control, 1) {
              return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
            }
            used += 1
            if state.output_logical is None {
              let pending = if state.preserve_presence {
                if !reserve_slots(state.workspace, 1) {
                  return fail_bounded_binding_rows(
                    Rows(RowLimit),
                    progress,
                    used,
                  )
                }
                match
                  start_stepped_logical_row(
                    scope.budget,
                    state.output_names,
                    Ref(state.presence_cells),
                    state.workspace,
                  ) {
                  Ok(cursor) => PresenceBindingLogicalRow(cursor)
                  Err(issue) => {
                    release_slots(state.workspace, 1)
                    return fail_bounded_binding_rows(
                      Rows(issue),
                      progress,
                      used,
                    )
                  }
                }
              } else {
                match
                  start_stepped_logical_row(
                    scope.budget,
                    state.output_names,
                    state.output_row,
                    state.workspace,
                  ) {
                  Ok(cursor) => DenseBindingLogicalRow(cursor)
                  Err(issue) =>
                    return fail_bounded_binding_rows(
                      Rows(issue),
                      progress,
                      used,
                    )
                }
              }
              state.output_logical = Some(pending)
            }
            let pending = state.output_logical.unwrap()
            match advance_binding_logical_output(pending) {
              Ok(None) => continue
              Err(issue) =>
                return fail_bounded_binding_rows(Rows(issue), progress, used)
              Ok(Some(output_root)) => {
                close_binding_logical_output(pending)
                state.output_logical = None
                if row_event_retained_output(
                    scope,
                    output_root,
                    state.slot_roots,
                    root,
                  )
                  is Err(issue) {
                  return fail_bounded_binding_rows(Rows(issue), progress, used)
                }
              }
            }
          }
        }
        state.phase = CommitOutputRow
      }
      CommitOutputRow => {
        guard state.output is Some(output) else {
          return fail_bounded_binding_rows(InvalidExecution, progress, used)
        }
        if state.scoped_projection {
          if !state.scoped_scalar_projection && !(state.available)() {
            return fail_bounded_binding_rows(InvalidExecution, progress, used)
          }
          if @bounded.stop_requested(reader) is Some(reason) {
            return @bounded.Stopped(reason, progress, used)
          }
        }
        // These direct paths already charged their complete original output
        // usage. Fund that same cumulative DATA before persistent row transfer;
        // the small checked-cell append below funds at its existing commit.
        if state.preserve_presence || state.output_requires_steps {
          let usage = if state.preserve_presence {
            state.output_values
          } else {
            output.buffer.budget
          }
          if !fund_output_retention(
              output.buffer.budget,
              usage.nodes,
              usage.text,
              measured=Some(usage),
            ) ||
            !output.buffer.open {
            return fail_bounded_binding_rows(
              Capture(CaptureLimit),
              progress,
              used,
            )
          }
        }
        if state.preserve_presence {
          guard state.presence_usage_start is Some(start) &&
            output.buffer.open &&
            !output.buffer.reading &&
            (if @schema.all_fields_required(output.buffer.schema) {
              output.buffer.rows.length()
            } else {
              output.buffer.presence_rows.length()
            }) <
            output.buffer.max_rows &&
            state.presence_cells.length() ==
            @schema.field_count(output.buffer.schema) else {
            return fail_bounded_binding_rows(InvalidExecution, progress, used)
          }
          if !reserve_slots(state.workspace, 1) {
            return fail_bounded_binding_rows(Rows(RowLimit), progress, used)
          }
          if @schema.all_fields_required(output.buffer.schema) {
            guard state.capture_row.length() == state.presence_cells.length() else {
              return fail_bounded_binding_rows(InvalidExecution, progress, used)
            }
          } else {
            output.buffer.presence_rows.push({
              schema: state.output_schema,
              cells: state.presence_cells,
              usage: {
                nodes: state.output_values.nodes - start.nodes,
                text_bytes: state.output_values.text - start.text_bytes,
                work: state.output_values.work - start.work,
              },
            })
          }
        }
        if (!state.preserve_presence && state.output_requires_steps) ||
          (
            state.preserve_presence &&
            @schema.all_fields_required(output.buffer.schema)
          ) {
          if !output.buffer.open ||
            output.buffer.reading ||
            output.buffer.rows.length() >= output.buffer.max_rows ||
            state.capture_row.length() !=
            (if state.preserve_presence {
              state.presence_cells.length()
            } else if state.measure_projected_capture_once {
              state.capture_charge_column
            } else {
              state.checked_row.length()
            }) ||
            state.capture_row.length() !=
            @schema.field_count(output.buffer.schema) {
            return fail_bounded_binding_rows(InvalidExecution, progress, used)
          }
          output.buffer.rows.push(state.capture_row)
          if state.preserve_presence {
            // The dense references remain retained, just as sparse cells do.
            // Drop only the construction array which is no longer the output.
            release_slots(state.workspace, state.presence_cells.length())
            state.capture_row = []
          }
        } else if !state.preserve_presence {
          match
            append_admitted_output_cells(output, state.checked_row.length(), index => {
              match state.checked_row.get(index) {
                Some(CheckedOutputCell(value)) => Some(value)
                _ => None
              }
            }) {
            Err(issue) =>
              return fail_bounded_binding_rows(Capture(issue), progress, used)
            Ok(_) => ()
          }
        }
        release_slots(
          state.workspace,
          state.snapshot.length() +
          state.values.length() * 2 +
          state.output_row.length() +
          state.checked_row.length() +
          state.capture_row.length(),
        )
        state.snapshot = []
        state.values = []
        state.slot_roots = []
        state.output_row = []
        state.checked_row = []
        state.capture_row = []
        // Retained presence cells remain owned by the output buffer until its
        // transfer/cleanup. Do not release their workspace reservation here.
        state.presence_cells = []
        state.presence_usage_start = None
        state.output_charge_open = false
        state.output_charge_column = 0
        state.capture_charge_open = false
        state.capture_charge_column = 0
        state.json_current = None
        state.json_picked = None
        state.json_segment = -1
        state.json_field = 0
        state.json_name_offset = 0
        state.json_name_open = false
        state.json_name_matches = true
        state.watermark_checked = false
        state.row += 1
        state.partition_checked = false
        state.phase = BeginRow
        progress += 1
        used += 1
      }
      FinishOutput => {
        guard state.output is Some(output) else {
          return fail_bounded_binding_rows(InvalidExecution, progress, used)
        }
        if state.port is None && state.port_preparation is Some(cursor) {
          let live = state.live
          let rows = state.rows
          state.port = match
            finish_selected_trusted_output_preparation(
              cursor,
              state.output_names,
              fn(_) { if live.val { rows.val } else { None } },
            ) {
            Ok(port) => Some(port)
            Err(issue) =>
              return fail_bounded_binding_rows(
                Completion(issue),
                progress,
                used,
              )
          }
          state.output_names = []
          state.port_preparation = None
        }
        if state.scope is Some(scope) {
          cleanup_expression_roots(scope)
        }
        state.input_roots = []
        let rows = match state.borrowed_projection {
          Some(original) => {
            // The provisional buffer remains empty. A failure after sealing
            // must never reclaim or mutate the original's accepted rows.
            let measure = original.projection_measure.unwrap()
            {
              owner: output.owner,
              target: output.target,
              schema: state.output_schema,
              rows: original.rows,
              presence_rows: [],
              usage: measure.usage,
              projection_measure: Some({
                ..measure,
                funding: projection_output_funding(state.projection_funding),
              }),
            }
          }
          None => {
            let rows = match finish_admitted_output(output) {
              Ok(value) => value
              Err(issue) =>
                return fail_bounded_binding_rows(Capture(issue), progress, used)
            }
            if state.measure_projection_storage {
              {
                ..rows,
                projection_measure: Some(
                  projection_storage_measure(rows, state.projection_funding),
                ),
              }
            } else {
              rows
            }
          }
        }
        if state.sorted_indices is Some(_) {
          release_slots(state.workspace, count)
          state.sorted_indices = None
        }
        if state.watermark is Some(_) {
          release_slots(state.workspace, state.watermark_times.length())
          state.watermark_times = []
        }
        if state.lag_values_reserved {
          release_slots(state.workspace, state.lag_values.length())
          state.lag_values = []
          state.lag_values_reserved = false
        }
        if state.distinct {
          release_slots(state.workspace, state.distinct_keep.length())
          state.distinct_keep = []
        }
        // The final transfer can run without another cell read. Observe
        // current after private cleanup and before making the rows visible.
        if !(state.available)() {
          return fail_bounded_binding_rows(InvalidExecution, progress, used)
        }
        state.rows.val = Some(rows)
        state.phase = Terminal
        used += 1
        guard state.port is Some(port) else {
          return fail_bounded_binding_rows(InvalidExecution, progress, used)
        }
        return match complete_trusted_output(port, ()) {
          Ok(value) => @bounded.Complete(value, progress, used)
          Err(issue) =>
            fail_bounded_binding_rows(Completion(issue), progress, used)
        }
      }
      Terminal =>
        return fail_bounded_binding_rows(InvalidExecution, progress, used)
    }
  }
  if state.scoped_scalar_projection && !(state.available)() {
    return fail_bounded_binding_rows(InvalidExecution, progress, used)
  }
  @bounded.Continue(progress, used)
}

///|
pub fn start_bounded_binding_rows(
  engine : @bounded.Control,
  generated : GeneratedSequence,
  input : ProducerRead,
  max_rows : Int32,
  input_values : ValueLimits,
  values : ValueLimits,
  max_work : Int32,
  max_frames : Int32,
  max_entries : Int32,
  max_name_bytes : Int32,
) -> Result[BoundedBindingRowsExecution, BoundedBindingRowsIssue] {
  start_bounded_binding_rows_with_input(
    engine,
    generated,
    CompletedRelation(input),
    max_rows,
    input_values,
    values,
    max_work,
    max_frames,
    max_entries,
    max_name_bytes,
  )
}

///|
/// A supplied Local input keeps its own exact checked binding. It is not
/// converted into, or charged as, a completed upstream Relation.
pub fn start_bounded_binding_rows_supplied(
  engine : @bounded.Control,
  generated : GeneratedSequence,
  input : SuppliedRelationRead,
  max_rows : Int32,
  input_values : ValueLimits,
  values : ValueLimits,
  max_work : Int32,
  max_frames : Int32,
  max_entries : Int32,
  max_name_bytes : Int32,
) -> Result[BoundedBindingRowsExecution, BoundedBindingRowsIssue] {
  start_bounded_binding_rows_with_input(
    engine,
    generated,
    SuppliedRelation(input),
    max_rows,
    input_values,
    values,
    max_work,
    max_frames,
    max_entries,
    max_name_bytes,
  )
}

///|
fn start_bounded_binding_rows_with_input(
  engine : @bounded.Control,
  generated : GeneratedSequence,
  input : FixedRelationRead,
  max_rows : Int32,
  input_values : ValueLimits,
  values : ValueLimits,
  max_work : Int32,
  max_frames : Int32,
  max_entries : Int32,
  max_name_bytes : Int32,
) -> Result[BoundedBindingRowsExecution, BoundedBindingRowsIssue] {
  if max_rows < 0 ||
    max_work < 0 ||
    max_frames < 0 ||
    max_entries < 0 ||
    max_name_bytes < 0 {
    return Err(InvalidExecution)
  }
  let sequence = generated.sequence
  let owner = @lower.sequence_owner(sequence)
  let prepared = @lower.bound_preparation(owner)
  let (target, step, kernel) = match
    generated_sequence_step_index_at(generated, 0) {
    None if @lower.sequence_count(sequence) == 0 &&
      @lower.preparation_input_count(prepared) == 1 => {
      let exact = match input {
        CompletedRelation(read) =>
          physical_equal(producer_read_receiver(read), owner) &&
          producer_read_input_index(read) == 0
        SuppliedRelation(read) =>
          supplied_relation_read_matches_input(read, owner, 0)
      }
      if !exact {
        return Err(InvalidExecution)
      }
      (@pipeline.Input(0), -1, None)
    }
    Some(step) => {
      guard generated_sequence_step_index_at(generated, 1) is None &&
        @lower.sequence_step(sequence, step) is Some(@lower.RowStep(kernel)) &&
        fixed_relation_read_matches_operation_input(input, owner, step, 0) else {
        return Err(InvalidExecution)
      }
      (@pipeline.Step(step), step, Some(kernel))
    }
    _ => return Err(InvalidExecution)
  }
  guard bounded_binding_input_available(input) &&
    fixed_relation_read_row_count(input) <= max_rows &&
    completion_preparation_schema(
      generated_completion_preparation(generated),
      target,
    )
    is Some(output_schema) else {
    return Err(InvalidExecution)
  }
  let input_schema = fixed_relation_read_schema(input)
  let input_width = @schema.field_count(input_schema)
  let output_width = @schema.field_count(output_schema)
  let binding_count = kernel.map(@lower.kernel_view_entries).unwrap_or(0)
  let mut metadata_entries = 0
  fn admit_metadata(count : Int32) -> Bool {
    if count < 0 || count > max_entries - metadata_entries {
      false
    } else {
      metadata_entries += count
      true
    }
  }
  // Preserve the prepared-view admission before reading it, even when its
  // path is borrowed. Name arrays/maps are admitted before construction.
  if !admit_metadata(binding_count) {
    return Err(InvalidExecution)
  }
  // Borrow immutable metadata before any defensive array export. The scalar
  // variants retain their existing view and each borrowed kind stays explicit.
  let json_pick = kernel.bind(@lower.kernel_json_pick)
  let bindings = kernel.bind(@lower.kernel_bindings)
  let unique_keys = kernel.bind(@lower.kernel_unique_keys)
  let projection = kernel.bind(@lower.kernel_projection)
  let body = if json_pick is Some(_) ||
    bindings is Some(_) ||
    unique_keys is Some(_) ||
    projection is Some(_) {
    None
  } else {
    kernel.map(@lower.kernel_body)
  }
  // Keyed DISTINCT already owns projection followed by full-row comparison.
  // Only its Required projected columns are read by the comparator/output;
  // ChargeInput still admits every original cell, including omitted columns.
  let keyed_distinct = body is Some(@lower.DistinctRows) &&
    kernel.bind(@lower.kernel_distinct_projection) is Some(_) &&
    @schema.all_fields_required(output_schema)
  let preserve_presence = !@schema.all_fields_required(input_schema) &&
    (
      kernel is None ||
      body is Some(@lower.Filter(_)) ||
      bindings is Some(_) ||
      (projection is Some(_) && !@schema.all_fields_required(output_schema)) ||
      body is Some(@lower.StableSort(_)) ||
      body is Some(@lower.Limit(_, _, _)) ||
      (
        body is Some(@lower.DistinctRows) &&
        kernel.bind(@lower.kernel_distinct_projection) is None
      )
    )
  if !@schema.all_fields_required(input_schema) &&
    !preserve_presence &&
    projection is None &&
    !keyed_distinct {
    return Err(InvalidExecution)
  }
  if preserve_presence &&
    bindings is None &&
    projection is None &&
    !physical_equal(input_schema, output_schema) {
    return Err(InvalidExecution)
  }
  let (predicate, select_mode, take_range, sort_kernel) = match body {
    // Reuse the charged copy cursor, not a synthetic LIMIT or projection.
    // There is no expression fragment to execute for an input-only owner.
    None if kernel is None =>
      (None, false, Some((0, fixed_relation_read_row_count(input))), None)
    None if bindings is Some(_) || unique_keys is Some(_) =>
      (None, false, None, None)
    None if projection is Some(_) => (None, true, None, None)
    Some(@lower.Filter(expression)) => (Some(expression), false, None, None)
    Some(@lower.AssertAll(expression)) => (Some(expression), false, None, None)
    None if json_pick is Some(_) => (None, false, None, None)
    Some(@lower.Watermark(_, _, _, _)) => (None, false, None, None)
    Some(@lower.Lag(_, _)) => (None, false, None, kernel)
    Some(@lower.DistinctRows) => (None, false, None, None)
    Some(@lower.DedupeRows) => (None, false, None, None)
    Some(@lower.StableSort(_)) =>
      (None, false, Some((0, fixed_relation_read_row_count(input))), kernel)
    Some(@lower.TopK(top_count, _)) => {
      if top_count < 1L {
        return Err(InvalidExecution)
      }
      let size = fixed_relation_read_row_count(input)
      let selected = if top_count >= size.to_int64() {
        size
      } else {
        top_count.to_int()
      }
      (None, false, Some((0, selected)), kernel)
    }
    Some(@lower.PartitionedTopK(top_count, _)) => {
      if top_count < 1L {
        return Err(InvalidExecution)
      }
      (None, false, Some((0, fixed_relation_read_row_count(input))), kernel)
    }
    Some(@lower.Limit(take_count, offset, _)) => {
      let prepared = @lower.bound_preparation(owner)
      guard @lower.node_at(prepared, step) is Some(node) &&
        take_count > 0L &&
        offset >= 0L else {
        return Err(InvalidExecution)
      }
      let size = fixed_relation_read_row_count(input)
      let start = if offset >= size.to_int64() { size } else { offset.to_int() }
      let remaining = size - start
      let selected = if take_count >= remaining.to_int64() {
        remaining
      } else {
        take_count.to_int()
      }
      let sort_kernel = if @lower.order_node_id(node) is Some(_) {
        kernel
      } else {
        None
      }
      (None, false, Some((start, start + selected)), sort_kernel)
    }
    _ => return Err(InvalidExecution)
  }
  if !admit_metadata(input_width) ||
    !admit_metadata(output_width) ||
    !admit_metadata(input_width) ||
    !admit_metadata(bindings.map(@lower.bindings_count).unwrap_or(0)) {
    return Err(InvalidExecution)
  }
  let sort_only = body is Some(@lower.StableSort(_)) ||
    body is Some(@lower.TopK(_, _)) ||
    body is Some(@lower.PartitionedTopK(_, _))
  if !@schema.all_fields_required(input_schema) &&
    !select_mode &&
    !preserve_presence &&
    !keyed_distinct {
    return Err(InvalidExecution)
  }
  let partition_limit = match body {
    Some(@lower.PartitionedTopK(count, _)) => Some(count)
    _ => None
  }
  let partition_terms = if body is Some(@lower.Lag(_, _)) {
    kernel.map(@lower.kernel_lag_partition_count).unwrap_or(0)
  } else if partition_limit is Some(_) {
    kernel.map(@lower.kernel_top_k_partition_count).unwrap_or(0)
  } else {
    0
  }
  let dedupe = body is Some(@lower.DedupeRows)
  let distinct = body is Some(@lower.DistinctRows) || dedupe
  let dedupe_key_terms = if dedupe {
    kernel.map(@lower.kernel_dedupe_key_count).unwrap_or(0)
  } else {
    0
  }
  let dedupe_order_terms = if dedupe {
    kernel.map(@lower.kernel_dedupe_order_count).unwrap_or(0)
  } else {
    0
  }
  if dedupe && dedupe_order_terms == 0 {
    return Err(InvalidExecution)
  }
  let assertion = body is Some(@lower.AssertAll(_))
  let watermark_kind = body is Some(@lower.Watermark(_, _, _, _))
  let lag_kind = body is Some(@lower.Lag(_, _))
  if watermark_kind && output_width != input_width + 3 {
    return Err(InvalidExecution)
  }
  if lag_kind && output_width != input_width + 1 {
    return Err(InvalidExecution)
  }
  if json_pick is Some(view) &&
    (@lower.json_pick_path_count(view) == 0 || output_width != input_width + 1) {
    return Err(InvalidExecution)
  }
  if unique_keys is Some(keys) && @lower.unique_key_count(keys) == 0 {
    return Err(InvalidExecution)
  }
  if take_range is None &&
    !select_mode &&
    !distinct &&
    unique_keys is None &&
    json_pick is None &&
    !watermark_kind &&
    !lag_kind &&
    bindings.map(@lower.bindings_count).unwrap_or(0) != binding_count {
    return Err(InvalidExecution)
  }
  if (
      select_mode ||
      take_range is Some(_) ||
      distinct ||
      json_pick is Some(_) ||
      watermark_kind ||
      lag_kind
    ) &&
    !admit_metadata(output_width) {
    return Err(InvalidExecution)
  }
  if sort_kernel is Some(sort) &&
    (
      !admit_metadata(@lower.kernel_sort_term_count(sort)) ||
      !admit_metadata(partition_terms)
    ) {
    return Err(InvalidExecution)
  }
  let mut logical : LogicalBudget? = None
  for context in generated.contexts {
    if kernel is Some(kernel) && physical_equal(context.kernel, kernel) {
      if logical is Some(_) {
        return Err(InvalidExecution)
      }
      logical = match
        fragment_runtime_for_kernel(context, kernel, growth=generated.working) {
        Ok(value) => Some(value)
        Err(_) => return Err(InvalidExecution)
      }
    }
  }
  if !select_mode &&
    !distinct &&
    unique_keys is None &&
    take_range is None &&
    json_pick is None &&
    !watermark_kind &&
    !lag_kind {
    guard logical is Some(logical) else { return Err(InvalidExecution) }
    match
      admit_logical_rows(
        logical,
        fixed_relation_read_row_count(input).to_int64(),
      ) {
      Err(issue) => return Err(Rows(LogicalRows(issue)))
      Ok(_) => ()
    }
  }
  let binding_slots = bindings.map(@lower.bindings_count).unwrap_or(0)
  let mut small_binding_names = binding_slots <= 8
  if small_binding_names && bindings is Some(view) {
    for index in 0..<binding_slots {
      if @lower.binding_at(view, index).unwrap().0.length() > 64 {
        small_binding_names = false
        break
      }
    }
  }
  let small_metadata = input_width <= 8 &&
    output_width <= 8 &&
    small_binding_names &&
    bounded_small_schema_names(input_schema) &&
    bounded_small_schema_names(output_schema)
  // The body match above already limits this owner to its supported kernels.
  // Every accepted wide/long-name shape prepares metadata inside resume.
  let stepped_metadata = !small_metadata
  let input_names = if stepped_metadata {
    []
  } else {
    Array::makei(input_width, index => {
      @schema.field_reference_name_at(input_schema, index).unwrap()
    })
  }
  let output_names = if stepped_metadata {
    []
  } else {
    Array::makei(output_width, index => {
      @schema.field_reference_name_at(output_schema, index).unwrap()
    })
  }
  let input_ordinals : Map[String, Int32] = Map([])
  for index, name in input_names {
    if input_ordinals.contains(name) {
      return Err(InvalidExecution)
    }
    input_ordinals[name] = index
  }
  let watermark = match body {
    Some(@lower.Watermark(time, timestamp, policy, threshold)) => {
      let column = if stepped_metadata {
        -1
      } else {
        guard input_ordinals.get(@schema.reference_name(time)) is Some(column) else {
          return Err(InvalidExecution)
        }
        column
      }
      Some((column, timestamp, policy, threshold))
    }
    _ => None
  }
  let lag = if lag_kind {
    guard kernel.bind(@lower.kernel_lag) is Some((field, output, offset)) else {
      return Err(InvalidExecution)
    }
    let column = if stepped_metadata {
      -1
    } else {
      guard input_ordinals.get(@schema.reference_name(field)) is Some(column) &&
        !input_ordinals.contains(output) &&
        output_names.contains(output) else {
        return Err(InvalidExecution)
      }
      column
    }
    Some((column, output, offset))
  } else {
    None
  }
  let metadata_source = if stepped_metadata {
    match body {
      None => json_pick.map(@lower.json_pick_column)
      Some(@lower.Watermark(time, _, _, _)) => Some(time)
      Some(@lower.Lag(_, _)) =>
        kernel.bind(@lower.kernel_lag).map(view => view.0)
      _ => None
    }
  } else {
    None
  }
  if metadata_source is Some(_) && !admit_metadata(1) {
    return Err(InvalidExecution)
  }
  let binding_ordinals : Map[String, Int32] = Map([])
  if !stepped_metadata && bindings is Some(view) {
    for index in 0..<binding_slots {
      let binding = @lower.binding_at(view, index).unwrap()
      binding_ordinals[binding.0] = index
    }
  }
  let metadata_projection = if stepped_metadata && projection is Some(view) {
    guard @lower.projection_field_count(view) == output_width else {
      return Err(InvalidExecution)
    }
    Some(view)
  } else if stepped_metadata && distinct && !dedupe {
    kernel.bind(@lower.kernel_distinct_projection)
  } else {
    None
  }
  let projection_ordinals : Map[String, Int32]? = if stepped_metadata &&
    (
      select_mode ||
      distinct ||
      unique_keys is Some(_) ||
      take_range is Some(_) ||
      metadata_source is Some(_)
    ) {
    // The discriminant selects projection semantics; indexed sources are filled
    // before any row is read. Never hash large output names during start.
    Some(Map([]))
  } else if projection is Some(view) {
    let projection : Map[String, Int32] = Map([])
    for index in 0..<@lower.projection_field_count(view) {
      let field = @lower.projection_field_at(view, index).unwrap()
      let output_name = @schema.reference_name(field.output)
      guard input_ordinals.get(@schema.reference_name(field.input))
        is Some(index) &&
        !projection.contains(output_name) else {
        return Err(InvalidExecution)
      }
      projection[output_name] = index
    }
    if projection.length() != output_width {
      return Err(InvalidExecution)
    }
    Some(projection)
  } else if unique_keys is Some(_) {
    let projection : Map[String, Int32] = Map([])
    for name in output_names {
      guard input_ordinals.get(name) is Some(index) else {
        return Err(InvalidExecution)
      }
      projection[name] = index
    }
    if projection.length() != output_width || input_width != output_width {
      return Err(InvalidExecution)
    }
    Some(projection)
  } else {
    match body {
      Some(@lower.DistinctRows) => {
        let projection : Map[String, Int32] = Map([])
        match kernel.bind(@lower.kernel_distinct_projection) {
          Some(view) =>
            for field in @lower.projection_fields(view) {
              let output_name = @schema.reference_name(field.output)
              guard input_ordinals.get(@schema.reference_name(field.input))
                is Some(index) &&
                !projection.contains(output_name) else {
                return Err(InvalidExecution)
              }
              projection[output_name] = index
            }
          None =>
            for name in output_names {
              guard input_ordinals.get(name) is Some(index) else {
                return Err(InvalidExecution)
              }
              projection[name] = index
            }
        }
        if projection.length() != output_width {
          return Err(InvalidExecution)
        }
        Some(projection)
      }
      None if kernel is None => {
        let projection : Map[String, Int32] = Map([])
        for name in output_names {
          guard input_ordinals.get(name) is Some(index) else {
            return Err(InvalidExecution)
          }
          projection[name] = index
        }
        Some(projection)
      }
      Some(@lower.StableSort(_))
      | Some(@lower.TopK(_, _))
      | Some(@lower.PartitionedTopK(_, _))
      | Some(@lower.Limit(_, _, _))
      | Some(@lower.DedupeRows) => {
        let projection : Map[String, Int32] = Map([])
        for name in output_names {
          guard input_ordinals.get(name) is Some(index) else {
            return Err(InvalidExecution)
          }
          projection[name] = index
        }
        if projection.length() != output_width || input_width != output_width {
          return Err(InvalidExecution)
        }
        Some(projection)
      }
      None if json_pick is Some(view) => {
        let projection : Map[String, Int32] = Map([])
        let source = @lower.json_pick_column(view)
        let output = @lower.json_pick_output(view)
        let source_name = @schema.reference_name(source)
        if input_ordinals.get(source_name) is None ||
          input_ordinals.contains(output) ||
          !output_names.contains(output) {
          return Err(InvalidExecution)
        }
        for name in input_names {
          guard input_ordinals.get(name) is Some(index) else {
            return Err(InvalidExecution)
          }
          projection[name] = index
        }
        Some(projection)
      }
      Some(@lower.Watermark(_, _, _, _)) => {
        let projection : Map[String, Int32] = Map([])
        for name in input_names {
          guard input_ordinals.get(name) is Some(index) else {
            return Err(InvalidExecution)
          }
          projection[name] = index
        }
        if !output_names.contains("watermark_ms") ||
          !output_names.contains("watermark_late") ||
          !output_names.contains("watermark_decision") {
          return Err(InvalidExecution)
        }
        Some(projection)
      }
      Some(@lower.Lag(_, _)) => {
        let projection : Map[String, Int32] = Map([])
        for name in input_names {
          guard input_ordinals.get(name) is Some(index) else {
            return Err(InvalidExecution)
          }
          projection[name] = index
        }
        Some(projection)
      }
      _ => None
    }
  }
  let row_sources = []
  if !small_metadata {
    if !admit_metadata(output_width) {
      return Err(InvalidExecution)
    }
  }
  // The direct path cannot call an evaluator between these reads. Both
  // budgets use the same check only after an actual reservation callback.
  let scoped_projection = input is SuppliedRelation(_) &&
    projection is Some(_) &&
    logical is None &&
    !preserve_presence &&
    @schema.all_fields_required(input_schema)
  let available = fn() { bounded_binding_input_available(input) }
  let retired_after_reservation = Ref(false)
  let after_reservation = if scoped_projection {
    Some(fn() {
      let current = available()
      if !current {
        retired_after_reservation.val = true
      }
      current
    })
  } else {
    None
  }
  let output = match
    prepare_bounded_sequence_admitted_output(
      generated,
      target,
      max_rows,
      values,
      after_reservation~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Capture(issue))
  }
  let output_values = match value_budget(values) {
    Ok(value) => value
    Err(issue) => {
      cancel_admitted_output(output) |> ignore
      return Err(Capture(issue))
    }
  }
  let input_values = match value_budget(input_values) {
    Ok(value) => value
    Err(issue) => {
      cancel_admitted_output(output) |> ignore
      return Err(Capture(issue))
    }
  }
  let rows : Ref[AdmittedOutputRows?] = Ref(None)
  let live = Ref(true)
  let accepted = Ref(false)
  let port_preparation = match
    start_trusted_output_preparation(
      generated_completion_preparation(generated),
      target,
      max_entries,
      max_name_bytes,
      Some([trusted_output_fixed_relation_input(input)]),
    ) {
    Ok(value) => value
    Err(issue) => {
      cancel_admitted_output(output) |> ignore
      return Err(Completion(issue))
    }
  }
  let control : ControlBudget = { remaining: max_work, max_frames, }
  let workspace = {
    ..working_row_workspace(generated, max_entries),
    after_reservation,
  }
  // The scope retains every admitted input root alongside the unchanged
  // transient expression allowance. max_entries alone is not a row ceiling.
  let scope_limit = if logical is Some(_) {
    match
      checked_row_slots_add(max_entries, fixed_relation_read_row_count(input)) {
      Some(value) => value
      None => {
        cancel_admitted_output(output) |> ignore
        return Err(Rows(RowLimit))
      }
    }
  } else {
    max_entries
  }
  if !reserve_slots(workspace, metadata_entries) ||
    (
      watermark_kind &&
      !reserve_slots(workspace, fixed_relation_read_row_count(input))
    ) {
    cancel_admitted_output(output) |> ignore
    if retired_after_reservation.val {
      return Err(InvalidExecution)
    }
    return Err(Rows(RowLimit))
  }
  let measure_projection_storage = projection is Some(_) &&
    logical is None &&
    @schema.all_fields_required(input_schema) &&
    flat_projection_storage_schema(output_schema)
  let projection_funding = if measure_projection_storage {
    generated_output_workspace_original(generated)
  } else {
    None
  }
  // Pre-funded rows share the original output account. The typed import may
  // also supply retained rows, but only after the new output account funds
  // their measured backing independently of the input bridge's lifetime.
  let borrowed_projection = if measure_projection_storage &&
    input_width <= (max_entries - metadata_entries - 4) / 3 {
    identity_projection_storage(
      input,
      projection,
      input_schema,
      output_schema,
      projection_funding,
      generated.working is None,
    )
  } else {
    None
  }
  let state : BoundedBindingRowsState = {
    input,
    available,
    scoped_projection,
    // Flat values cannot invoke a reference verifier. Keep the existing
    // checks after reservation callbacks and before publishing the table.
    scoped_scalar_projection: scoped_projection &&
    flat_projection_storage_schema(input_schema) &&
    flat_projection_storage_schema(output_schema),
    retired_after_reservation,
    bindings,
    predicate,
    assertion,
    unique_keys,
    distinct,
    dedupe,
    dedupe_kernel: if dedupe {
      kernel
    } else {
      None
    },
    dedupe_key_terms,
    dedupe_order_terms,
    dedupe_orders: [],
    dedupe_leader: -1,
    dedupe_compare_order: false,
    distinct_keep: [],
    distinct_cursor: 0,
    input_names,
    output_names,
    input_ordinals,
    binding_ordinals,
    row_sources,
    stepped_metadata,
    metadata_projection,
    metadata_projection_field: 0,
    metadata_binding: -1,
    metadata_offset: 0,
    metadata_lookup: None,
    metadata_source,
    metadata_generated_field: -1,
    metadata_generated_seen: 0,
    term_column: None,
    name_charge: None,
    projection_ordinals,
    json_path: json_pick,
    json_source_column: match json_pick {
      Some(view) =>
        if stepped_metadata {
          -1
        } else {
          input_ordinals
          .get(@schema.reference_name(@lower.json_pick_column(view)))
          .unwrap_or(-1)
        }
      None => -1
    },
    json_output_name: match json_pick {
      Some(view) => @lower.json_pick_output(view)
      None => ""
    },
    watermark,
    watermark_times: [],
    watermark_prefix_max: 0.0,
    watermark_has_prefix: false,
    watermark_checked: false,
    watermark_current: 0.0,
    watermark_late: false,
    lag,
    lag_values: [],
    lag_values_reserved: false,
    lag_position: 0,
    lag_partition_start: 0,
    lag_row_open: false,
    json_current: None,
    json_picked: None,
    json_segment: -1,
    json_field: 0,
    json_name_offset: 0,
    json_name_open: false,
    json_name_matches: true,
    take_range,
    partition_limit,
    partition_terms,
    partition_leader: -1,
    partition_taken: 0L,
    partition_checked: false,
    comparison: {
      left: -1,
      right: -1,
      terms: 0,
      term: 0,
      phase: -1,
      offset: 0,
      charge: { offset: 0, next: 0, remaining: 0, },
      tree: NoRowComparison,
    },
    sort_kernel,
    sort_only,
    engine,
    sort_orders: [],
    sort_execution: None,
    sort_input_unavailable: false,
    sorted_indices: None,
    sort_row: 0,
    sort_column: 0,
    sort_charge_open: false,
    sort_measure: None,
    unique_key: 0,
    unique_row: -1,
    unique_pair: 1,
    output_schema,
    preserve_presence,
    // A wide, dense projection always takes the stepped path. Its capture
    // measures the exact checked cells it will publish with the same value
    // limits, so another scan of the preceding runtime row adds no check.
    // Other kernels keep their separate accounting for evaluator state.
    measure_projected_capture_once: projection is Some(_) &&
    output_width > 8 &&
    @schema.all_fields_required(output_schema) &&
    !preserve_presence &&
    logical is None,
    measure_projection_storage,
    projection_funding,
    borrowed_projection,
    admitted_limits: {
      max_nodes: values.max_nodes,
      max_depth: values.max_depth,
      max_text_bytes: values.max_text_bytes,
    },
    input_values,
    output_values,
    logical,
    // Every admitted input row stays a live root until output completes, as in
    // the synchronous row evaluator: the scope holds workspace entries, not
    // only expression frames.
    scope: logical.map(logical => {
      (
        {
          query_time: generated.query_time,
          budget: logical,
          slots: [],
          free: [],
          limit: scope_limit,
        } : ExpressionRoots)
    }),
    control,
    workspace,
    input_roots: [],
    input_logical: None,
    output_logical: None,
    output: Some(output),
    reclamation_steps: 0L,
    rows,
    live,
    accepted,
    port: None,
    port_preparation: Some(port_preparation),
    phase: PrepareCompletionPort,
    charge_row: 0,
    charge_column: 0,
    charge_open: false,
    charge_measure: None,
    input_row: 0,
    row: 0,
    column: 0,
    snapshot: [],
    binding_execution: None,
    predicate_execution: None,
    values: [],
    slot_roots: [],
    output_row: [],
    checked_row: [],
    output_recheck: None,
    output_charge_open: false,
    output_charge_column: 0,
    output_charge_measure: None,
    output_requires_steps: false,
    capture_charge_open: false,
    capture_charge_column: 0,
    capture_charge_measure: None,
    capture_row: [],
    presence_cells: [],
    presence_usage_start: None,
  }
  let (session, token) = @bounded.start(
    engine,
    state,
    bounded_binding_rows_step,
    cleanup_bounded_binding_rows_state,
    _output => {
      state.live.val = false
      true
    },
  )
  Ok({ state, session, token: Some(token), accepted, })
}

///|
pub fn advance_bounded_binding_rows(
  value : BoundedBindingRowsExecution,
  quantum : Int32,
) -> Result[BoundedBindingRowsPoll, BoundedBindingRowsIssue] {
  guard value.token is Some(token) else {
    return Err(Execution(@bounded.Terminal))
  }
  match @bounded.advance(value.session, token, quantum) {
    Err(issue) => Err(Execution(issue))
    Ok(@bounded.ContinueWith(next, progress~, work~)) => {
      value.token = Some(next)
      Ok(BoundedBindingRowsContinue(progress~, work~))
    }
    Ok(@bounded.Completed(output, progress~, work~)) => {
      value.token = None
      value.accepted.val = true
      Ok(BoundedBindingRowsComplete(output, progress~, work~))
    }
    Ok(@bounded.FailedWith(issue, progress~, work~)) => {
      value.token = None
      let issue = if value.state.retired_after_reservation.val {
        BoundedBindingRowsIssue::InvalidExecution
      } else {
        issue
      }
      Ok(BoundedBindingRowsFailed(issue, progress~, work~))
    }
    Ok(@bounded.StoppedWith(reason, progress~, work~)) => {
      value.token = None
      Ok(BoundedBindingRowsStopped(reason, progress~, work~))
    }
  }
}

///|
pub fn cleanup_bounded_binding_rows(
  value : BoundedBindingRowsExecution,
) -> Result[Bool, BoundedBindingRowsIssue] {
  @bounded.cleanup(value.session).map_err(issue => Execution(issue))
}

///|
pub fn bounded_binding_rows_cleanup_pending(
  value : BoundedBindingRowsExecution,
) -> Bool {
  @bounded.cleanup_pending(value.session)
}

///|
/// Observe only this stopped, unpublished buffer's actual reference removals.
/// Borrowed readers and unfinished stop/cleanup do not become release ACKs.
pub fn bounded_binding_rows_cleanup_continuation(
  value : BoundedBindingRowsExecution,
) -> Int64 {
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
