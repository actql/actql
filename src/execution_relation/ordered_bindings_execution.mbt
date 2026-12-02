///|
/// Private resumable state for one ordered-binding row. The enclosing row
/// operation owns the immutable input snapshot, logical scope and budgets.
/// A single advance either starts one slot or performs one expression
/// transition; it never drains a second transition implicitly.
priv struct OrderedBindingsExecution {
  bindings : BindingExpressions
  snapshot : ExpressionInput
  control : ControlBudget
  workspace : RowWorkspace
  scope : ExpressionRoots
  row : Int32
  ordered : Bool
  mut slot : Int32
  mut active : ExpressionFrame?
  mut values : Array[Value]
  mut roots : Array[ExpressionRootLease]
  mut finished : Bool
}

///|
priv enum BindingExpressions {
  ArrayBindings(Array[(String, @lower.Expression)])
  BorrowedBindings(@lower.PreparedBindings)
}

///|
fn binding_expression_count(bindings : BindingExpressions) -> Int32 {
  match bindings {
    ArrayBindings(values) => values.length()
    BorrowedBindings(view) => @lower.bindings_count(view)
  }
}

///|
fn binding_expression_at(
  bindings : BindingExpressions,
  index : Int32,
) -> @lower.Expression? {
  match bindings {
    ArrayBindings(values) => values.get(index).map(value => value.1)
    BorrowedBindings(view) =>
      @lower.binding_at(view, index).map(value => value.1)
  }
}

///|
priv enum OrderedBindingsAdvance {
  OrderedBindingsContinue
  OrderedBindingsComplete(Array[Value], Array[ExpressionRootLease])
}

///|
fn start_bindings_execution(
  bindings : Array[(String, @lower.Expression)],
  snapshot : Map[String, Value],
  control : ControlBudget,
  workspace : RowWorkspace,
  scope : ExpressionRoots,
  row : Int32,
  ordered : Bool,
) -> OrderedBindingsExecution {
  start_bindings_with_input(
    bindings,
    MapExpressionInput(snapshot),
    control,
    workspace,
    scope,
    row,
    ordered,
  )
}

///|
fn start_prepared_bindings_with_input(
  bindings : @lower.PreparedBindings,
  snapshot : ExpressionInput,
  control : ControlBudget,
  workspace : RowWorkspace,
  scope : ExpressionRoots,
  row : Int32,
) -> OrderedBindingsExecution {
  start_binding_expressions_with_input(
    BorrowedBindings(bindings),
    snapshot,
    control,
    workspace,
    scope,
    row,
    @lower.bindings_ordered(bindings),
  )
}

///|
fn start_bindings_with_input(
  bindings : Array[(String, @lower.Expression)],
  snapshot : ExpressionInput,
  control : ControlBudget,
  workspace : RowWorkspace,
  scope : ExpressionRoots,
  row : Int32,
  ordered : Bool,
) -> OrderedBindingsExecution {
  start_binding_expressions_with_input(
    ArrayBindings(bindings),
    snapshot,
    control,
    workspace,
    scope,
    row,
    ordered,
  )
}

///|
fn start_binding_expressions_with_input(
  bindings : BindingExpressions,
  snapshot : ExpressionInput,
  control : ControlBudget,
  workspace : RowWorkspace,
  scope : ExpressionRoots,
  row : Int32,
  ordered : Bool,
) -> OrderedBindingsExecution {
  {
    bindings,
    snapshot,
    control,
    workspace,
    scope,
    row,
    ordered,
    slot: 0,
    active: None,
    values: [],
    roots: [],
    finished: false,
  }
}

///|
fn start_ordered_bindings_execution(
  bindings : Array[(String, @lower.Expression)],
  snapshot : Map[String, Value],
  control : ControlBudget,
  workspace : RowWorkspace,
  scope : ExpressionRoots,
  row : Int32,
) -> OrderedBindingsExecution {
  start_bindings_execution(
    bindings, snapshot, control, workspace, scope, row, true,
  )
}

///|
/// Release only state owned by this row execution. The input snapshot and
/// enclosing logical scope remain owned by the row operation.
fn cancel_ordered_bindings_execution(
  execution : OrderedBindingsExecution,
) -> Unit {
  if execution.finished {
    return
  }
  let active_slots = if execution.active is Some(_) { 2 } else { 0 }
  if execution.active is Some(frame) {
    close_expression_frame(frame)
    execution.active = None
  }
  for root in execution.roots {
    release_expression_root(root) |> ignore
  }
  let retained_slots = execution.values.length() * 2 + active_slots
  if retained_slots > 0 {
    release_slots(execution.workspace, retained_slots)
  }
  execution.values = []
  execution.roots = []
  execution.finished = true
}

///|
fn advance_ordered_bindings_execution(
  execution : OrderedBindingsExecution,
) -> Result[OrderedBindingsAdvance, RowIssue] {
  if execution.finished {
    return Err(InvalidRows)
  }
  if execution.active is Some(frame) {
    match advance_expression_frame(frame) {
      Err(issue) => {
        cancel_ordered_bindings_execution(execution)
        return Err(evaluation_row_issue(execution.row, execution.slot, issue))
      }
      Ok(None) => return Ok(OrderedBindingsContinue)
      Ok(Some(evaluated)) => {
        execution.active = None
        guard evaluated.root is Some(root) else {
          cancel_ordered_bindings_execution(execution)
          return Err(InvalidRows)
        }
        let lease = match register_scope_root(execution.scope, root) {
          Ok(value) => value
          Err(issue) => {
            cancel_ordered_bindings_execution(execution)
            return Err(LogicalRows(issue))
          }
        }
        execution.roots.push(lease)
        execution.values.push(evaluated.value)
        execution.slot += 1
        return Ok(OrderedBindingsContinue)
      }
    }
  }
  if execution.slot == binding_expression_count(execution.bindings) {
    execution.finished = true
    return Ok(OrderedBindingsComplete(execution.values, execution.roots))
  }
  match charge_logical_work(execution.scope.budget, 1L) {
    Err(issue) => {
      cancel_ordered_bindings_execution(execution)
      return Err(LogicalRows(issue))
    }
    Ok(_) => ()
  }
  if !reserve_slots(execution.workspace, 2) {
    cancel_ordered_bindings_execution(execution)
    return Err(RowLimit)
  }
  guard binding_expression_at(execution.bindings, execution.slot)
    is Some(expression) else {
    release_slots(execution.workspace, 2)
    cancel_ordered_bindings_execution(execution)
    return Err(InvalidRows)
  }
  execution.active = match
    expression_frame_with_input(
      expression,
      execution.snapshot,
      if execution.ordered {
        execution.values
      } else {
        []
      },
      execution.control,
      execution.workspace,
      Some(
        expression_roots(
          execution.scope.budget,
          execution.workspace.limit,
          query_time=execution.scope.query_time,
        ),
      ),
    ) {
    Ok(frame) => Some(frame)
    Err(issue) => {
      release_slots(execution.workspace, 2)
      cancel_ordered_bindings_execution(execution)
      return Err(evaluation_row_issue(execution.row, execution.slot, issue))
    }
  }
  Ok(OrderedBindingsContinue)
}
