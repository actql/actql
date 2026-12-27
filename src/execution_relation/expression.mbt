///|
/// Private control kernel, not an admission or fragment execution API. Its
/// caller must supply an admitted row frame. Full value/Relation accounting is
/// a separate integration obligation; these limits bound control work only.
priv struct ControlBudget {
  mut remaining : Int32
  max_frames : Int32
}

///|
fn spend_control(budget : ControlBudget, units : Int32) -> Bool {
  if units < 0 || units > budget.remaining {
    return false
  }
  budget.remaining -= units
  true
}

///|
fn spend_control_text(budget : ControlBudget, text : String) -> Bool {
  match @scalar.utf8_length_within(text, budget.remaining) {
    Some(bytes) => spend_control(budget, bytes)
    None => false
  }
}

///|
#derive(Eq, Debug)
pub(all) enum EvalIssueKind {
  InvalidControlLimits
  ControlLimit
  WorkspaceLimit
  MissingValue
  Scalar(ScalarIssue)
  LogicalEntry(LogicalBudgetIssue)
  LogicalValue(LogicalBudgetIssue)
  QueryEvaluationTimeUnavailable
  TextBounds(@text_bounds.Issue)
  NumberConversion(@source.ParseIssue)
  TimestampCanonicalRequired
}

///|
pub struct EvalIssue {
  kind : EvalIssueKind
  expression : @lower.Expression
}

///|
priv enum Continuation {
  Forward(@lower.Expression)
  Unary(@lower.Expression, @lower.UnaryOperator)
  Property(@lower.Expression, String, Int32)
  SubscriptValue(@lower.Expression, @lower.Expression)
  SubscriptIndex(@lower.Expression, Value, ExpressionRootLease?)
  Array(ArrayExpressionState)
  Object(ObjectExpressionState)
  Cast(@lower.Expression, @lower.Expression)
  TryDecimal(@lower.Expression, @lower.Expression)
  TryNumber(@lower.Expression, @lower.Expression)
  TryTimestamp(@lower.Expression, @lower.Expression)
  Quantize(@lower.Expression, String)
  Left(@lower.Expression, @lower.BinaryOperator, @lower.Expression)
  Right(@lower.Expression, @lower.BinaryOperator, Value, ExpressionRootLease?)
  VectorLeft(@lower.Expression, @lower.VectorMetric, @lower.Expression)
  VectorRight(
    @lower.Expression,
    @lower.VectorMetric,
    Value,
    ExpressionRootLease?,
  )
  VectorConcat(
    @lower.Expression,
    Array[@lower.Expression],
    Int32,
    Array[@admitted.FrozenArray[Double]?],
    Array[ExpressionRootLease?],
    Bool,
    Int32,
  )
  Choose(@lower.Expression, @lower.Expression, @lower.Expression)
  Many(
    @lower.Expression,
    @lower.ManyOperator,
    Array[@lower.Expression],
    Int32,
    Value,
    ExpressionRootLease?,
  )
  Case(
    @lower.Expression,
    Array[(@lower.Expression, @lower.Expression)],
    Int32,
    @lower.Expression,
  )
  SimpleCaseOperand(
    @lower.Expression,
    Array[(@lower.Expression, @lower.Expression)],
    @lower.Expression,
  )
  SimpleCaseMatch(SimpleCaseState)
  BetweenArguments(BetweenArgumentsState)
  TextArguments(TextArgumentsState)
  TemporalArguments(TemporalArgumentsState)
  GenerateArrayArguments(GenerateArrayArguments)
  ArrayConcatArguments(ArrayConcatArguments)
}

///|
priv struct SimpleCaseState {
  expression : @lower.Expression
  clauses : Array[(@lower.Expression, @lower.Expression)]
  otherwise : @lower.Expression
  selector : Value
  selector_root : ExpressionRootLease?
  mut index : Int32
}

///|
priv enum Evaluation {
  Enter(@lower.Expression)
  Return(Value)
  Membership(MembershipState)
  Score(VectorScoreState)
  Concat(VectorConcatState)
  FinishArray(ArrayExpressionState)
  MeasureArray(
    @lower.Expression,
    ExpressionRootLease,
    Value,
    LogicalMeasureCursor,
  )
  ArrayText(ArrayExpressionState, RawTextAdmission)
  FinishObject(ObjectExpressionState)
  MeasureObject(ObjectExpressionState, Value, LogicalMeasureCursor)
  MeasureResult(Value, LogicalMeasureCursor)
  CompareBetween(BetweenArgumentsState, BinaryComparisonState, Value?)
  DecimalRounding(
    @lower.Expression,
    DecimalRounding,
    ExpressionRootLease?,
    ExpressionRootLease?,
  )
  CompareBinary(BinaryComparisonState)
  CompareSimpleCase(SimpleCaseState, BinaryComparisonState)
  CompareMembership(MembershipState, BinaryComparisonState)
  TextFunction(TextFunctionState)
  RegexMatching(RegexMatchFrame)
  RegexExtracting(TextFunctionState, RegexMatchFrame, Int32, Int64)
  RegexCaptureText(TextFunctionState, RegexCaptureText)
  RegexReplacing(RegexReplaceFrame)
  ArrayTextJoin(TextFunctionState, ArrayTextJoin)
  FormatText(TextFunctionState, FormatStrings)
  SqlJsonText(TextFunctionState, SqlJsonCursor)
  JsonValueText(TextFunctionState, JsonValueQuery)
  Fingerprint(FarmFingerprint)
  Digest(Sha256Expression)
  SplitFunction(SplitFunctionState)
  GenerateArray(GenerateArrayState)
  ArrayConcat(ArrayConcatState)
  PropertyName(PropertyNameState)
  FieldName(FieldNameState)
  ObjectName(ObjectNameState)
  ObjectText(ObjectExpressionState, RawTextAdmission)
}

///|
priv struct BinaryComparisonState {
  expression : @lower.Expression
  op : @lower.BinaryOperator
  left : Value
  right : Value
  left_root : ExpressionRootLease?
  right_root : ExpressionRootLease?
  charge : BoundedTextCharge
  mut phase : Int32
  mut offset : Int32
}

///|
priv struct ArrayExpressionState {
  expression : @lower.Expression
  children : Array[@lower.Expression]
  builder : @admitted.ArrayBuilder
  roots : Array[ExpressionRootLease?]
  root : ExpressionRootLease?
  mut index : Int32
}

///|
priv struct ObjectExpressionState {
  expression : @lower.Expression
  fields : Array[(String, @lower.Expression)]
  builder : @admitted.ObjectBuilder
  roots : Array[ExpressionRootLease?]
  root : ExpressionRootLease?
  mut index : Int32
}

///|
priv struct MembershipState {
  expression : @lower.Expression
  operation : @lower.BinaryOperator
  left : Value
  items : @admitted.FrozenArray[@admitted.Value]?
  left_root : ExpressionRootLease?
  right_root : ExpressionRootLease?
  mut index : Int32
  mut matched : Bool
  mut unknown : Bool
}

///|
priv struct VectorScoreState {
  expression : @lower.Expression
  fold : @vector.ScoreFold
  left : @admitted.FrozenArray[Double]
  right : @admitted.FrozenArray[Double]
  left_root : ExpressionRootLease?
  right_root : ExpressionRootLease?
  mut index : Int32
}

///|
priv struct VectorConcatState {
  expression : @lower.Expression
  builder : @admitted.VectorBuilder
  vectors : Array[@admitted.FrozenArray[Double]?]
  roots : Array[ExpressionRootLease?]
  expected_dimension : Int32
  mut child : Int32
  mut component : Int32
}

///|
fn evaluate_expression_with_workspace(
  root : @lower.Expression,
  input : Map[String, Value],
  slots : Array[Value],
  budget : ControlBudget,
  workspace : RowWorkspace,
  logical_work~ : LogicalBudget? = None,
  query_time~ : @publication.QueryEvaluationTime? = None,
) -> Result[Value, EvalIssue] {
  release_expression_result(
    root,
    evaluate_expression_retained(
      root,
      input,
      slots,
      budget,
      workspace,
      logical_work~,
      query_time~,
    ),
  )
}

///|
fn release_expression_result(
  root : @lower.Expression,
  result : Result[EvaluatedValue, EvalIssue],
) -> Result[Value, EvalIssue] {
  match result {
    Err(e) => Err(e)
    Ok(result) => {
      if result.root is Some(lease) {
        match release_logical_root(lease.owner, lease) {
          Ok(_) => ()
          Err(e) => return Err({ kind: LogicalValue(e), expression: root, })
        }
      }
      Ok(result.value)
    }
  }
}

///|
fn evaluate_expression_retained(
  root : @lower.Expression,
  input : Map[String, Value],
  slots : Array[Value],
  budget : ControlBudget,
  workspace : RowWorkspace,
  logical_work~ : LogicalBudget? = None,
  query_time~ : @publication.QueryEvaluationTime? = None,
) -> Result[EvaluatedValue, EvalIssue] {
  let scope = logical_work.map(b => expression_roots(b, workspace.limit))
  let result = evaluate_expression_impl(
    root,
    input,
    slots,
    budget,
    workspace,
    scope,
    query_time~,
  )
  check_expression_result(root, result, logical_work)
}

///|
/// Apply the same detached-root limit to draining and resumable callers.
fn check_expression_result(
  root : @lower.Expression,
  result : Result[EvaluatedValue, EvalIssue],
  logical_work : LogicalBudget?,
) -> Result[EvaluatedValue, EvalIssue] {
  // The final-root ceiling is separate from retained-row limits. Acquisition
  // mode also checks intermediate roots in the shared result event. Reuse the
  // already measured successful root;
  // never reevaluate it, double-charge it, or inspect an undemanded branch.
  if result is Ok(value) &&
    value.root is Some(retained) &&
    logical_work is Some(logical) &&
    logical.root_result_bytes is Some(ceiling) &&
    retained.bytes > ceiling {
    release_logical_root(logical, retained) |> ignore
    logical.failed = true
    return Err({
      kind: LogicalValue(ValueMeasure(WireMeasureFailure)),
      expression: root,
    })
  }
  if result is Err(_) && logical_work is Some(logical) {
    logical.failed = true
  }
  // Frames close their temporary roots on success/failure. Invalid frame
  // construction has not created any roots; detached results belong to callers.
  result
}

///|
/// A resumable semantic frame. Advancing is not permission to reorder logical
/// rows/slots: the caller still owns that schedule. Input and slot values are
/// borrowed for the frame lifetime; the expression scope owns temporary roots.
priv struct ExpressionFrame {
  root : @lower.Expression
  input : ExpressionInput
  slots : Array[Value]
  budget : ControlBudget
  workspace : RowWorkspace
  scope : ExpressionRoots?
  mut query_time : @publication.QueryEvaluationTime?
  stack : Array[Continuation]
  arrays : Array[@admitted.ArrayBuilder]
  objects : Array[@admitted.ObjectBuilder]
  mut object_context : Int32
  mut membership_context : Int32
  mut state : Evaluation
  mut active : @lower.Expression
  mut current_root : ExpressionRootLease?
  mut selection_root : ExpressionRootLease?
  mut selection_pending : Bool
  mut result_prepaid : Bool
  mut measurement_slots : Int32
  workspace_baseline : Int32
  mut closed : Bool
}

///|
fn expression_frame(
  root : @lower.Expression,
  input : Map[String, Value],
  slots : Array[Value],
  budget : ControlBudget,
  workspace : RowWorkspace,
  scope : ExpressionRoots?,
  query_time~ : @publication.QueryEvaluationTime? = None,
) -> Result[ExpressionFrame, EvalIssue] {
  expression_frame_with_input(
    root,
    MapExpressionInput(input),
    slots,
    budget,
    workspace,
    scope,
    query_time~,
  )
}

///|
fn expression_frame_with_input(
  root : @lower.Expression,
  input : ExpressionInput,
  slots : Array[Value],
  budget : ControlBudget,
  workspace : RowWorkspace,
  scope : ExpressionRoots?,
  query_time~ : @publication.QueryEvaluationTime? = None,
) -> Result[ExpressionFrame, EvalIssue] {
  if budget.remaining < 0 ||
    budget.max_frames < 0 ||
    workspace.limit < 0 ||
    workspace.live < 0 ||
    workspace.live > workspace.limit {
    return Err({ kind: InvalidControlLimits, expression: root, })
  }
  if query_time is Some(explicit) &&
    scope.bind(s => s.query_time) is Some(original) &&
    !physical_equal(explicit, original) {
    return Err({ kind: QueryEvaluationTimeUnavailable, expression: root, })
  }
  Ok({
    root,
    input,
    slots,
    budget,
    workspace,
    scope,
    query_time: match query_time {
      Some(time) => Some(time)
      None => scope.bind(s => s.query_time)
    },
    stack: [],
    arrays: [],
    objects: [],
    object_context: 0,
    membership_context: 0,
    state: Enter(root),
    active: root,
    current_root: None,
    selection_root: None,
    selection_pending: false,
    result_prepaid: false,
    measurement_slots: 0,
    workspace_baseline: workspace.live,
    closed: false,
  })
}

///|
/// Cancellation releases temporary roots, without refunding cumulative work or
/// releasing caller-owned input/slot roots. Successful result roots are detached.
fn close_expression_frame(frame : ExpressionFrame) -> Unit {
  if frame.scope is Some(scope) {
    cleanup_expression_roots(scope)
  }
  for builder in frame.arrays {
    @admitted.cancel_array_value(builder) |> ignore
  }
  frame.arrays.clear()
  for builder in frame.objects {
    @admitted.cancel_object_value(builder) |> ignore
  }
  frame.objects.clear()
  frame.object_context = 0
  frame.membership_context = 0
  frame.stack.clear()
  frame.current_root = None
  frame.query_time = None
  frame.selection_root = None
  frame.selection_pending = false
  match frame.state {
    TextFunction(state)
    | ArrayTextJoin(state, _)
    | FormatText(state, _)
    | SqlJsonText(state, _)
    | JsonValueText(state, _)
    | RegexCaptureText(state, _) => state.builder = None
    RegexMatching(state) | RegexExtracting(_, state, _, _) =>
      if state.search is Some(search) {
        search.cancel()
      }
    RegexReplacing(state) => {
      if state.search.search is Some(search) {
        search.cancel()
      }
      state.selected = None
      state.output.builder = None
    }
    SplitFunction(state) => {
      state.text_builder = None
      if state.admission is Some(admission) {
        close_raw_text_admission(admission)
      }
      state.admission = None
    }
    Concat(state) => @admitted.cancel_vector_value(state.builder) |> ignore
    MeasureArray(_, _, _, cursor) | MeasureObject(_, _, cursor) =>
      clear_logical_measure(cursor)
    MeasureResult(_, cursor) => clear_logical_measure(cursor)
    ArrayText(_, cursor) | ObjectText(_, cursor) =>
      close_raw_text_admission(cursor)
    _ => ()
  }
  release_slots(frame.workspace, frame.measurement_slots)
  frame.measurement_slots = 0
  frame.result_prepaid = false
  if frame.workspace.live > frame.workspace_baseline {
    release_slots(
      frame.workspace,
      frame.workspace.live - frame.workspace_baseline,
    )
  }
  frame.state = Return(Null)
  frame.closed = true
}

///|
fn advance_expression_frame(
  frame : ExpressionFrame,
  drain~ : Bool = false,
) -> Result[EvaluatedValue?, EvalIssue] {
  if frame.closed {
    return Err({ kind: InvalidControlLimits, expression: frame.root, })
  }
  let result = advance_expression_frame_impl(frame, drain)
  match result {
    Err(_) => {
      if frame.scope is Some(scope) {
        scope.budget.failed = true
      }
      close_expression_frame(frame)
    }
    Ok(Some(_)) => close_expression_frame(frame)
    Ok(None) => ()
  }
  result
}

///|
fn evaluate_expression_impl(
  root : @lower.Expression,
  input : Map[String, Value],
  slots : Array[Value],
  budget : ControlBudget,
  workspace : RowWorkspace,
  scope : ExpressionRoots?,
  query_time~ : @publication.QueryEvaluationTime? = None,
) -> Result[EvaluatedValue, EvalIssue] {
  let frame = match
    expression_frame(root, input, slots, budget, workspace, scope, query_time~) {
    Ok(frame) => frame
    Err(issue) => return Err(issue)
  }
  while true {
    match advance_expression_frame(frame, drain=true) {
      Ok(None) => ()
      Ok(Some(value)) => return Ok(value)
      Err(issue) => return Err(issue)
    }
  } nobreak {
    Err({ kind: ControlLimit, expression: root, })
  }
}

///|
fn advance_expression_frame_impl(
  frame : ExpressionFrame,
  drain : Bool,
) -> Result[EvaluatedValue?, EvalIssue] {
  let input = frame.input
  let slots = frame.slots
  let budget = frame.budget
  let workspace = frame.workspace
  let scope = frame.scope
  let logical_work = scope.map(s => s.budget)
  fn release(root : ExpressionRootLease?) -> LogicalBudgetIssue? {
    match root {
      None => None
      Some(r) =>
        match release_expression_root(r) {
          Ok(_) => None
          Err(e) => Some(e)
        }
    }
  }
  fn charge_value(
    value : Value,
    root : ExpressionRootLease?,
  ) -> LogicalBudgetIssue? {
    match logical_work {
      None => None
      Some(logical) =>
        match consume_expression_value(logical, value, root) {
          Ok(_) => None
          Err(issue) => Some(issue)
        }
    }
  }
  while true {
    // Right paid the transition and the operand byte charge covers both scans.
    // Splitting those scans must not add a charge for each resume or refund
    // work. The next semantic Return still pays its usual transition.
    if !(frame.state is CompareBinary(_) ||
      frame.state is CompareSimpleCase(_, _) ||
      frame.state is CompareMembership(_, _) ||
      frame.state is CompareBetween(_, _, _) ||
      frame.state is PropertyName(_) ||
      frame.state is FieldName(_) ||
      frame.state is ObjectName(_) ||
      frame.state is ArrayText(_, _) ||
      frame.state is ObjectText(_, _)) {
      if budget.remaining == 0 {
        return Err({ kind: ControlLimit, expression: frame.active, })
      }
      budget.remaining = budget.remaining - 1
    }
    match frame.state {
      Enter(expr) => {
        frame.active = expr
        // Input/slot/output row lifetimes belong to the enclosing row kernel.
        match expression_event_entry(logical_work, expr) {
          Ok(_) => ()
          Err(issue) => return Err(issue)
        }
        // Ancestor views stay reserved while descendants evaluate.
        let entries = @lower.expression_view_entries(expr)
        if !reserve_slots(workspace, entries) {
          return Err({ kind: WorkspaceLimit, expression: expr, })
        }
        if !spend_control(budget, entries) {
          return Err({ kind: ControlLimit, expression: expr, })
        }
        let body = @lower.expression_body(expr)
        let leaf = match body {
          Field(_, _)
          | Literal(_)
          | DateLiteral(_)
          | TypedNull
          | CurrentTimestamp
          | CurrentDate => true
          Unary(_, _)
          | Array(_)
          | EmptyArray
          | Object(_)
          | Property(_, _, _)
          | Subscript(_, _)
          | ArrayOffset(_, _, _)
          | Cast(_)
          | Binary(_, _, _)
          | VectorScore(_, _, _)
          | VectorConcat(_)
          | Many(_, _)
          | Conditional(_, _, _)
          | Case(_, _)
          | SimpleCase(_, _, _) => false
        }
        if !leaf && frame.stack.length() >= budget.max_frames {
          return Err({ kind: ControlLimit, expression: expr, })
        }
        if !leaf && !reserve_slots(workspace, 1) {
          return Err({ kind: WorkspaceLimit, expression: expr, })
        }
        match body {
          Field(name, target) => {
            if name.length() > 64 ||
              (
                target is @relation.InputField(_) &&
                input is IndexedExpressionInput(_, false)
              ) {
              if !reserve_slots(workspace, 2) {
                return Err({ kind: WorkspaceLimit, expression: expr, })
              }
              frame.state = FieldName({
                expression: expr,
                name,
                source: match target {
                  @relation.InputField(_) =>
                    InputFields(expression_input_entries(input))
                  @relation.PriorSlot(index) => PriorSlot(index)
                },
                offset: 0,
                measured: false,
                candidate: None,
              })
              continue
            }
            if !spend_control_text(budget, name) {
              return Err({ kind: ControlLimit, expression: expr, })
            }
            let value = match target {
              @relation.InputField(_) => expression_input_small_get(input, name)
              @relation.PriorSlot(i) => slots.get(i)
            }
            guard value is Some(value) else {
              return Err({ kind: MissingValue, expression: expr, })
            }
            frame.state = Return(value)
          }
          Literal(value) | DateLiteral(value) =>
            frame.state = Return(capture(value.value))
          CurrentTimestamp | CurrentDate => {
            guard frame.query_time is Some(original) else {
              return Err({
                kind: QueryEvaluationTimeUnavailable,
                expression: expr,
              })
            }
            let original = @publication.query_evaluation_time_value(original)
            if body is CurrentDate {
              guard original.value is @admitted.Timestamp(text) else {
                return Err({ kind: Scalar(InvalidOperand), expression: expr, })
              }
              match date_calendar_result(expr, text[:10].to_owned()) {
                Ok(date) => frame.state = Return(date)
                Err(issue) =>
                  return Err({ kind: Scalar(issue), expression: expr, })
              }
            } else {
              frame.state = Return(capture(original.value))
            }
          }
          TypedNull => frame.state = Return(Null)
          Property(child, name, index) => {
            frame.object_context += 1
            frame.stack.push(Property(expr, name, index))
            frame.state = Enter(child)
          }
          Subscript(value, index) | ArrayOffset(value, index, _) => {
            frame.object_context += 1
            frame.stack.push(SubscriptValue(expr, index))
            frame.state = Enter(value)
          }
          Array(_) | EmptyArray => {
            let children = match body {
              Array(children) => children
              _ => []
            }
            let state = match start_expression_array(frame, expr, children) {
              Ok(state) => state
              Err(issue) => return Err(issue)
            }
            if children.get(0) is Some(child) {
              frame.stack.push(Array(state))
              frame.state = Enter(child)
            } else {
              frame.state = FinishArray(state)
            }
          }
          Object(fields) => {
            let root = if scope is Some(scope) {
              let budget = scope.budget
              if budget.host_nodes < 1 ||
                budget.host_depth < 1 ||
                budget.host_bytes < 2 ||
                budget.limits.max_value_bytes < 2L {
                return Err({
                  kind: LogicalValue(ValueMeasure(HostMeasureLimit)),
                  expression: expr,
                })
              }
              let root = match reserve_logical_bytes(budget, 2L) {
                Ok(root) => root
                Err(issue) =>
                  return Err({ kind: LogicalValue(issue), expression: expr, })
              }
              match register_scope_root(scope, root) {
                Ok(root) => Some(root)
                Err(issue) =>
                  return Err({ kind: LogicalValue(issue), expression: expr, })
              }
            } else {
              None
            }
            guard fields.get(0) is Some((_, child)) &&
              reserve_slots(workspace, 1) &&
              @admitted.prepare_contract_object_value(
                @lower.expression_contract(expr),
              )
              is Some(builder) else {
              return Err({ kind: WorkspaceLimit, expression: expr, })
            }
            frame.objects.push(builder)
            frame.object_context += 1
            frame.stack.push(
              Object({
                expression: expr,
                fields,
                builder,
                roots: [],
                root,
                index: 0,
              }),
            )
            frame.state = Enter(child)
          }
          Cast(child) => {
            frame.stack.push(Cast(expr, child))
            frame.state = Enter(child)
          }
          Unary(op, child) => {
            if op is @lower.Quantize(rounding) {
              frame.stack.push(Quantize(expr, rounding))
            } else if op == @lower.TryNumber &&
              @lower.expression_text_bound(expr) is Some(_) {
              frame.stack.push(TryNumber(expr, child))
            } else if op == @lower.TryTimestamp {
              frame.stack.push(TryTimestamp(expr, child))
            } else if op == @lower.TryDecimal {
              frame.stack.push(TryDecimal(expr, child))
            } else {
              frame.stack.push(Unary(expr, op))
            }
            frame.state = Enter(child)
          }
          Binary(op, left, right) => {
            if op == @lower.In || op == @lower.NotIn {
              frame.membership_context += 1
            }
            frame.stack.push(Left(expr, op, right))
            frame.state = Enter(left)
          }
          VectorScore(metric, left, right) => {
            frame.stack.push(VectorLeft(expr, metric, right))
            frame.state = Enter(left)
          }
          VectorConcat(children) => {
            guard children.length() >= 2 &&
              @lower.expression_contract(expr).shape
              is @contract.Vector(dimensions~) &&
              dimensions >= 1.0 &&
              dimensions <= 2147483647.0 else {
              return Err({ kind: Scalar(InvalidOperand), expression: expr, })
            }
            let expected_dimension = dimensions.to_int()
            guard expected_dimension.to_double() == dimensions &&
              children.length() <= (workspace.limit - workspace.live) / 2 &&
              reserve_slots(workspace, children.length() * 2) else {
              return Err({ kind: WorkspaceLimit, expression: expr, })
            }
            frame.stack.push(
              VectorConcat(
                expr,
                children,
                0,
                Array::make(children.length(), None),
                Array::make(children.length(), None),
                false,
                expected_dimension,
              ),
            )
            frame.state = Enter(children[0])
          }
          Conditional(condition, yes, no) => {
            frame.stack.push(Choose(expr, yes, no))
            frame.state = Enter(condition)
          }
          Many(op, children) => {
            guard children.get(0) is Some(first) else {
              return Err({ kind: Scalar(InvalidOperand), expression: expr, })
            }
            if op == @lower.DateDifference ||
              op == @lower.MakeDate ||
              op == @lower.TimestampDifference ||
              op == @lower.DateBoundaryDifference ||
              op == @lower.DateIntervalAddition ||
              op == @lower.DateAddition ||
              op == @lower.TimestampAddition ||
              op == @lower.TimestampSubtraction {
              if children.length() != 3 || !reserve_slots(workspace, 6) {
                return Err({ kind: WorkspaceLimit, expression: expr, })
              }
              frame.stack.push(
                TemporalArguments({
                  expression: expr,
                  operation: op,
                  children,
                  values: [],
                  roots: [],
                  index: 0,
                }),
              )
              frame.state = Enter(first)
              continue
            }
            if op == @lower.Between {
              if children.length() != 3 || !reserve_slots(workspace, 6) {
                return Err({ kind: WorkspaceLimit, expression: expr, })
              }
              frame.stack.push(
                BetweenArguments({
                  expression: expr,
                  children,
                  values: [],
                  roots: [],
                  index: 0,
                }),
              )
              frame.state = Enter(first)
              continue
            }
            if op == @lower.ArrayConcat {
              // One retained frozen operand and its root per child.
              if children.length() > (workspace.limit - workspace.live) / 2 ||
                !reserve_slots(workspace, children.length() * 2) {
                return Err({ kind: WorkspaceLimit, expression: expr, })
              }
              frame.stack.push(
                ArrayConcatArguments({
                  expression: expr,
                  children,
                  operands: [],
                  roots: [],
                  count: 0L,
                  bytes: 2L,
                  has_null: false,
                }),
              )
              frame.state = Enter(first)
              continue
            }
            if op == @lower.GenerateArray {
              if (children.length() != 2 && children.length() != 3) ||
                !reserve_slots(workspace, children.length() * 2) {
                return Err({ kind: WorkspaceLimit, expression: expr, })
              }
              frame.stack.push(
                GenerateArrayArguments({
                  expression: expr,
                  children,
                  values: [],
                  roots: [],
                  index: 0,
                }),
              )
              frame.state = Enter(first)
              continue
            }
            if op == @lower.ArrayToString ||
              op == @lower.FormatStrings ||
              op == @lower.ToJsonString ||
              op == @lower.JsonValue ||
              op == @lower.RegexExtract ||
              op == @lower.RegexReplace ||
              op == @lower.Split ||
              op == @lower.SplitPart ||
              op == @lower.Replace ||
              op == @lower.Repeat ||
              op == @lower.Translate ||
              op == @lower.Instr ||
              op == @lower.Substring ||
              op == @lower.LeftString ||
              op == @lower.RightString ||
              op == @lower.LPad ||
              op == @lower.RPad {
              let valid = if op == @lower.FormatStrings {
                // The shared completion releases the child entries together
                // with the fixed cursor slots. Check that sum before any
                // multiplication of the variable arity.
                children.length() <= (2147483647 - FORMAT_STRINGS_SLOTS - 3) / 3
              } else if op == @lower.Split ||
                op == @lower.ToJsonString ||
                op == @lower.JsonValue {
                children.length() == 1 || children.length() == 2
              } else if op == @lower.Instr {
                children.length() >= 2 && children.length() <= 4
              } else if op == @lower.Replace ||
                op == @lower.Translate ||
                op == @lower.SplitPart ||
                op == @lower.RegexReplace {
                children.length() == 3
              } else if op == @lower.LeftString ||
                op == @lower.RightString ||
                op == @lower.Repeat {
                children.length() == 2
              } else {
                children.length() == 2 || children.length() == 3
              }
              if !valid || !reserve_slots(workspace, children.length() * 2) {
                return Err({ kind: WorkspaceLimit, expression: expr, })
              }
              frame.stack.push(
                TextArguments({
                  kind: if op == @lower.ArrayToString {
                    TextArrayJoin
                  } else if op == @lower.FormatStrings {
                    TextFormatStrings
                  } else if op == @lower.ToJsonString {
                    TextSqlJson
                  } else if op == @lower.JsonValue {
                    TextJsonValue
                  } else if op == @lower.RegexExtract {
                    TextRegexExtract
                  } else if op == @lower.RegexReplace {
                    TextRegexReplace
                  } else if op == @lower.Split {
                    TextSplit
                  } else if op == @lower.SplitPart {
                    TextSplitPart
                  } else if op == @lower.Repeat {
                    TextRepeat
                  } else if op == @lower.Translate {
                    TextTranslate
                  } else if op == @lower.Instr {
                    TextInstr
                  } else if op == @lower.Replace {
                    TextReplace
                  } else if op == @lower.LeftString {
                    TextLeft
                  } else if op == @lower.RightString {
                    TextRight
                  } else if op == @lower.LPad {
                    TextLPad
                  } else if op == @lower.RPad {
                    TextRPad
                  } else {
                    TextSubstring
                  },
                  expression: expr,
                  children,
                  values: [],
                  roots: [],
                  index: 0,
                }),
              )
              frame.state = Enter(first)
              continue
            }
            let initial = match op {
              And => Boolean(true)
              Or => Boolean(false)
              Coalesce
              | Between
              | Greatest
              | Least
              | DateDifference
              | MakeDate
              | TimestampDifference
              | DateBoundaryDifference
              | DateIntervalAddition
              | DateAddition
              | TimestampAddition
              | TimestampSubtraction
              | ArrayConcat
              | GenerateArray
              | ArrayToString
              | FormatStrings
              | ToJsonString
              | JsonValue
              | RegexExtract
              | RegexReplace => Null
              Concat
              | ConcatStrict
              | Replace
              | Repeat
              | Translate
              | Instr
              | Split
              | SplitPart
              | Substring
              | LeftString
              | RightString
              | LPad
              | RPad => Text("")
            }
            frame.stack.push(Many(expr, op, children, 0, initial, None))
            frame.state = Enter(first)
          }
          SimpleCase(operand, clauses, otherwise) => {
            frame.stack.push(SimpleCaseOperand(expr, clauses, otherwise))
            frame.state = Enter(operand)
          }
          Case(clauses, otherwise) =>
            if clauses.get(0) is Some((condition, _)) {
              frame.stack.push(Case(expr, clauses, 0, otherwise))
              frame.state = Enter(condition)
            } else {
              frame.stack.push(Forward(expr))
              frame.state = Enter(otherwise)
            }
        }
      }
      Return(value) => {
        // Any demanded large value needs a bounded first measurement, not just
        // an object/property receiver. Forwarded roots reuse their exact proof;
        // subsequent semantic consumptions still pay the complete weight.
        let object_operand = frame.object_context > 0 ||
          frame.membership_context > 0 ||
          @lower.expression_body(frame.active) is @lower.Property(_, _, _)
        if frame.current_root is None &&
          scope is Some(scope) &&
          (
            !bounded_small_output_value(value) ||
            (
              object_operand &&
              value is Captured(@admitted.Object(_) | @admitted.Array(_))
            )
          ) {
          if scope.free.is_empty() && scope.slots.length() >= scope.limit {
            scope.budget.failed = true
            return Err({
              kind: LogicalValue(LiveValueLimit),
              expression: frame.active,
            })
          }
          let logical = scope.budget
          let cursor = match
            start_charged_logical_measure(
              value,
              logical,
              workspace,
              logical.host_nodes,
              logical.host_depth,
            ) {
            Ok(cursor) => cursor
            Err(Workspace) =>
              return Err({ kind: WorkspaceLimit, expression: frame.active, })
            Err(Logical(issue)) =>
              return Err({
                kind: LogicalValue(issue),
                expression: frame.active,
              })
          }
          frame.measurement_slots = 9
          frame.state = MeasureResult(value, cursor)
          if !drain {
            return Ok(None)
          }
          continue
        }
        // Every Return completes one semantic expression, including selection
        // nodes forwarded from their chosen child. Internal boolean seeds and
        // fold accumulators do not invent extra semantic expression results.
        frame.current_root = match
          expression_event_result(
            scope,
            value,
            frame.current_root,
            frame.active,
            prepaid=frame.result_prepaid,
          ) {
          Ok(root) => root
          Err(issue) => return Err(issue)
        }
        frame.result_prepaid = false
        if frame.selection_pending {
          // The receiver remains accounted through bounded child measurement
          // and registration. Only then can its last-use root be returned.
          if release(frame.selection_root) is Some(issue) {
            return Err({ kind: LogicalValue(issue), expression: frame.active, })
          }
          frame.selection_root = None
          frame.selection_pending = false
          release_slots(workspace, 1)
        }
        guard frame.stack.pop() is Some(continuation) else {
          let retained = match frame.current_root {
            None => None
            Some(r) =>
              match detach_expression_root(r) {
                Ok(root) => Some(root)
                Err(e) =>
                  return Err({
                    kind: LogicalValue(e),
                    expression: frame.active,
                  })
              }
          }
          return Ok(Some({ value, root: retained, }))
        }
        match continuation {
          SubscriptValue(expr, index) => {
            frame.stack.push(SubscriptIndex(expr, value, frame.current_root))
            frame.current_root = None
            frame.state = Enter(index)
          }
          SubscriptIndex(expr, receiver, receiver_root) => {
            frame.object_context -= 1
            frame.active = expr
            if charge_value(receiver, receiver_root) is Some(issue) {
              return Err({ kind: LogicalValue(issue), expression: expr, })
            }
            if charge_value(value, frame.current_root) is Some(issue) {
              return Err({ kind: LogicalValue(issue), expression: expr, })
            }
            let selected = if @lower.expression_body(expr)
              is ArrayOffset(_, _, safe) {
              // Both authored children have completed before NULL/domain handling.
              if receiver is Null || value is Null {
                Null
              } else {
                guard value is Number(number) && number.trunc() == number else {
                  return Err({ kind: Scalar(InvalidOperand), expression: expr, })
                }
                guard receiver is Captured(@admitted.Array(items)) else {
                  return Err({ kind: Scalar(InvalidOperand), expression: expr, })
                }
                // Compare in the admitted Number domain before bounded narrowing.
                // Huge integral offsets are out of range, never a conversion cap.
                if number < 0.0 ||
                  number >= @admitted.element_count(items).to_double() {
                  if !safe {
                    return Err({
                      kind: Scalar(InvalidOperand),
                      expression: expr,
                    })
                  }
                  Null
                } else {
                  capture(@admitted.element_at(items, number.to_int()).unwrap())
                }
              }
            } else {
              // Validate even for NULL/empty receivers, before narrowing to Int.
              guard value is Number(number) &&
                @scalar.read_safe_integer(number) is Some(index) &&
                index >= 0L else {
                return Err({ kind: Scalar(InvalidOperand), expression: expr, })
              }
              match receiver {
                Null => Null
                Captured(@admitted.Array(items)) =>
                  if index >= @admitted.element_count(items).to_int64() {
                    Null
                  } else {
                    capture(
                      @admitted.element_at(items, index.to_int()).unwrap(),
                    )
                  }
                _ =>
                  return Err({ kind: Scalar(InvalidOperand), expression: expr, })
              }
            }
            if release(frame.current_root) is Some(issue) {
              return Err({ kind: LogicalValue(issue), expression: expr, })
            }
            frame.current_root = None
            frame.selection_root = receiver_root
            frame.selection_pending = true
            frame.state = Return(selected)
          }
          TemporalArguments(args) => {
            frame.active = args.expression
            if charge_value(value, frame.current_root) is Some(issue) {
              return Err({
                kind: LogicalValue(issue),
                expression: args.expression,
              })
            }
            args.values.push(value)
            args.roots.push(frame.current_root)
            frame.current_root = None
            args.index += 1
            if args.children.get(args.index) is Some(next) {
              frame.stack.push(TemporalArguments(args))
              frame.state = Enter(next)
            } else {
              for operand in args.values {
                match charge_comparison_operand(budget, operand) {
                  Err(ComparisonChargeLimit) =>
                    return Err({
                      kind: ControlLimit,
                      expression: args.expression,
                    })
                  Err(ComparisonChargeInvalidOperand) =>
                    return Err({
                      kind: Scalar(InvalidOperand),
                      expression: args.expression,
                    })
                  Ok(_) => ()
                }
              }
              let unit = match args.values[2] {
                Text(unit) => unit
                _ if args.operation is MakeDate => ""
                _ =>
                  return Err({
                    kind: Scalar(InvalidOperand),
                    expression: args.expression,
                  })
              }
              let addition = args.operation
                is (DateAddition
                | DateIntervalAddition
                | TimestampAddition
                | TimestampSubtraction)
              if addition && !reserve_slots(workspace, DATE_ADDITION_SLOTS) {
                return Err({
                  kind: WorkspaceLimit,
                  expression: args.expression,
                })
              }
              if addition && !spend_control(budget, 64) {
                return Err({ kind: ControlLimit, expression: args.expression, })
              }
              let computed = match args.operation {
                TimestampAddition | TimestampSubtraction =>
                  temporal_interval(
                    args.expression,
                    unit,
                    args.values[0],
                    args.values[1],
                    args.operation is TimestampSubtraction,
                  )
                DateAddition =>
                  temporal_addition(
                    args.expression,
                    unit,
                    args.values[0],
                    args.values[1],
                  )
                DateBoundaryDifference =>
                  date_boundary_difference(unit, args.values[0], args.values[1])
                DateIntervalAddition =>
                  date_interval_addition(
                    args.expression,
                    unit,
                    args.values[0],
                    args.values[1],
                  )
                DateDifference =>
                  temporal_difference(unit, args.values[0], args.values[1])
                MakeDate =>
                  make_date(
                    args.expression,
                    args.values[0],
                    args.values[1],
                    args.values[2],
                  )
                TimestampDifference =>
                  timestamp_difference(unit, args.values[0], args.values[1])
                _ => Err(InvalidOperand)
              }
              let result = match computed {
                Ok(result) => result
                Err(issue) =>
                  return Err({
                    kind: Scalar(issue),
                    expression: args.expression,
                  })
              }
              if addition {
                release_slots(workspace, DATE_ADDITION_SLOTS)
              }
              for root in args.roots {
                if release(root) is Some(issue) {
                  return Err({
                    kind: LogicalValue(issue),
                    expression: args.expression,
                  })
                }
              }
              release_slots(workspace, args.children.length() + 7)
              frame.state = Return(result)
            }
          }
          BetweenArguments(args) => {
            frame.active = args.expression
            if charge_value(value, frame.current_root) is Some(issue) {
              return Err({
                kind: LogicalValue(issue),
                expression: args.expression,
              })
            }
            args.values.push(value)
            args.roots.push(frame.current_root)
            frame.current_root = None
            args.index += 1
            if args.children.get(args.index) is Some(next) {
              frame.stack.push(BetweenArguments(args))
              frame.state = Enter(next)
            } else {
              if !reserve_slots(workspace, 2) {
                return Err({
                  kind: WorkspaceLimit,
                  expression: args.expression,
                })
              }
              frame.state = CompareBetween(
                args,
                between_comparison(args, false),
                None,
              )
            }
          }
          TextArguments(args) => {
            frame.active = args.expression
            if charge_value(value, frame.current_root) is Some(issue) {
              return Err({
                kind: LogicalValue(issue),
                expression: args.expression,
              })
            }
            args.values.push(value)
            args.roots.push(frame.current_root)
            frame.current_root = None
            args.index += 1
            if args.children.get(args.index) is Some(next) {
              frame.stack.push(TextArguments(args))
              frame.state = Enter(next)
            } else if args.kind == TextSplit {
              let state = match start_split_function(frame, args) {
                Ok(state) => state
                Err(issue) => return Err(issue)
              }
              frame.state = SplitFunction(state)
            } else {
              let state = match
                start_text_function(
                  args.expression,
                  args.values,
                  args.roots,
                  args.kind,
                  scope,
                  workspace,
                ) {
                Ok(state) => state
                Err(issue) => return Err(issue)
              }
              if state.kind == TextRegexExtract {
                match start_regex_extract(frame, state, args.values) {
                  Ok(_) => ()
                  Err(issue) => return Err(issue)
                }
              } else if state.kind == TextRegexReplace {
                match start_regex_replace(frame, state, args.values) {
                  Ok(_) => ()
                  Err(issue) => return Err(issue)
                }
              } else if state.kind == TextArrayJoin && !state.null_result {
                guard args.values[0] is Captured(@admitted.Array(items)) &&
                  args.values[1] is Text(delimiter) else {
                  return Err({
                    kind: Scalar(InvalidOperand),
                    expression: state.expression,
                  })
                }
                frame.state = ArrayTextJoin(state, {
                  items,
                  delimiter,
                  null_text: match args.values.get(2) {
                    Some(Text(text)) => Some(text)
                    _ => None
                  },
                  index: 0,
                  part: None,
                  separator: false,
                  seen: false,
                })
              } else if state.kind == TextJsonValue && !state.null_result {
                let path = match args.values.get(1) {
                  Some(Text(path)) => path
                  _ => "$"
                }
                guard json_value_query(args.values[0], path) is Some(query) else {
                  return Err({
                    kind: Scalar(InvalidOperand),
                    expression: state.expression,
                  })
                }
                frame.state = JsonValueText(state, query)
              } else if state.kind == TextSqlJson && !state.null_result {
                frame.state = SqlJsonText(state, {
                  original: args.values[0],
                  pretty: args.values.get(1) is Some(Boolean(true)),
                  parents: [],
                  phase: JsonValue(args.values[0]),
                  highwater: 0,
                  token_slots: 0,
                })
              } else if state.kind == TextFormatStrings &&
                args.values[0] is Text(_) {
                frame.state = FormatText(state, {
                  values: args.values,
                  template_position: 0,
                  argument: 1,
                  phase: FormatLiteral,
                  left: false,
                  width: 0,
                  precision: -1,
                  argument_position: 0,
                  argument_end: 0,
                  scalar_count: 0,
                  padding: 0,
                })
              } else {
                frame.state = TextFunction(state)
              }
            }
          }
          ArrayConcatArguments(args) => {
            frame.active = args.expression
            match push_array_concat_operand(frame, args, value) {
              Ok(_) => ()
              Err(issue) => return Err(issue)
            }
          }
          GenerateArrayArguments(args) => {
            frame.active = args.expression
            if charge_value(value, frame.current_root) is Some(issue) {
              return Err({
                kind: LogicalValue(issue),
                expression: args.expression,
              })
            }
            args.values.push(value)
            args.roots.push(frame.current_root)
            frame.current_root = None
            args.index += 1
            if args.children.get(args.index) is Some(next) {
              frame.stack.push(GenerateArrayArguments(args))
              frame.state = Enter(next)
            } else {
              match start_generate_array(frame, args) {
                Err(issue) => return Err(issue)
                Ok(Some(state)) => frame.state = GenerateArray(state)
                Ok(None) => {
                  for root in args.roots {
                    if release(root) is Some(issue) {
                      return Err({
                        kind: LogicalValue(issue),
                        expression: args.expression,
                      })
                    }
                  }
                  release_slots(workspace, args.children.length() * 3 + 1)
                  frame.state = Return(Null)
                }
              }
            }
          }
          Property(expr, name, index) => {
            frame.object_context -= 1
            frame.active = expr
            if charge_value(value, frame.current_root) is Some(issue) {
              return Err({ kind: LogicalValue(issue), expression: expr, })
            }
            if name.length() > 64 {
              if !reserve_slots(workspace, 2) {
                return Err({ kind: WorkspaceLimit, expression: expr, })
              }
              frame.state = PropertyName({
                expression: expr,
                name,
                index,
                value,
                offset: 0,
                measured: false,
                actual: "",
                selected: None,
              })
              continue
            }
            if !spend_control_text(budget, name) {
              return Err({ kind: ControlLimit, expression: expr, })
            }
            let selected = match value {
              Null => Null
              Captured(@admitted.Object(fields)) => {
                guard @admitted.element_at(fields, index)
                  is Some((actual, selected_value)) &&
                  actual == name else {
                  return Err({ kind: MissingValue, expression: expr, })
                }
                capture(selected_value)
              }
              _ =>
                return Err({ kind: Scalar(InvalidOperand), expression: expr, })
            }
            if release(frame.current_root) is Some(issue) {
              return Err({ kind: LogicalValue(issue), expression: expr, })
            }
            frame.current_root = None
            release_slots(workspace, 1)
            frame.state = Return(selected)
          }
          Array(state) => {
            frame.active = state.expression
            match append_expression_array_item(frame, state, value) {
              Ok(_) => ()
              Err(issue) => return Err(issue)
            }
          }
          Object(state) => {
            let expr = state.expression
            frame.active = expr
            if state.fields[state.index].0.length() > 64 {
              let value_bytes = if state.root is Some(root) {
                match
                  consume_expression_value(
                    root.scope.budget,
                    value,
                    frame.current_root,
                  ) {
                  Ok(measured) => measured.wire_bytes.to_int64()
                  Err(issue) =>
                    return Err({ kind: LogicalValue(issue), expression: expr, })
                }
              } else {
                0L
              }
              if !reserve_slots(workspace, 2) {
                return Err({ kind: WorkspaceLimit, expression: expr, })
              }
              frame.state = ObjectName({
                object: state,
                value,
                value_bytes,
                wire_bytes: 2,
                offset: 0,
                phase: 0,
              })
              continue
            }
            if state.root is Some(root) {
              let budget = root.scope.budget
              let measured = match
                consume_expression_value(budget, value, frame.current_root) {
                Ok(measured) => measured
                Err(issue) =>
                  return Err({ kind: LogicalValue(issue), expression: expr, })
              }
              let name_bytes = try {
                let writer = @encode.measuring_writer(budget.host_bytes, 1, 1)
                @encode.string_value(writer, state.fields[state.index].0)
                @encode.finish_measurement(writer)
              } catch {
                _ =>
                  return Err({
                    kind: LogicalValue(ValueMeasure(WireMeasureFailure)),
                    expression: expr,
                  })
              }
              let delta = name_bytes.to_int64() +
                1L +
                measured.wire_bytes.to_int64() +
                (if state.index == 0 { 0L } else { 1L })
              match grow_object_root(root, delta) {
                Ok(_) => ()
                Err(issue) =>
                  return Err({ kind: LogicalValue(issue), expression: expr, })
              }
            }
            // Reserve the field tuple and its retained child before append.
            if !reserve_slots(workspace, 3) {
              return Err({ kind: WorkspaceLimit, expression: expr, })
            }
            if !spend_control_text(budget, state.fields[state.index].0) {
              return Err({ kind: ControlLimit, expression: expr, })
            }
            match append_expression_object_field(frame, state, value) {
              Ok(_) => ()
              Err(issue) => return Err(issue)
            }
          }
          Forward(expr) => {
            release_slots(workspace, 1)
            frame.active = expr
            if charge_value(value, frame.current_root) is Some(issue) {
              return Err({ kind: LogicalValue(issue), expression: expr, })
            }
            frame.state = Return(value)
          }
          Unary(expr, op) => {
            release_slots(workspace, 1)
            frame.active = expr
            if charge_value(value, frame.current_root) is Some(issue) {
              return Err({ kind: LogicalValue(issue), expression: expr, })
            }
            if op == @lower.Length ||
              op == @lower.ByteLength ||
              op == @lower.Unicode ||
              op == @lower.Chr ||
              op == @lower.Reverse ||
              op == @lower.Upper ||
              op == @lower.Lower ||
              op == @lower.Nfkc ||
              op == @lower.CaseFold ||
              op == @lower.Trim ||
              op == @lower.LTrim ||
              op == @lower.RTrim {
              let state = match
                start_text_function(
                  expr,
                  [value],
                  [frame.current_root],
                  if op == @lower.Length {
                    TextLength
                  } else if op == @lower.ByteLength {
                    TextByteLength
                  } else if op == @lower.Unicode {
                    TextUnicode
                  } else if op == @lower.Reverse {
                    TextReverse
                  } else if op == @lower.Chr {
                    TextChr
                  } else if op == @lower.Upper {
                    TextUpper
                  } else if op == @lower.Nfkc {
                    TextNfkc
                  } else if op == @lower.CaseFold {
                    TextCaseFold
                  } else if op == @lower.Lower {
                    TextLower
                  } else if op == @lower.LTrim {
                    TextLTrim
                  } else if op == @lower.RTrim {
                    TextRTrim
                  } else {
                    TextTrim
                  },
                  scope,
                  workspace,
                ) {
                Ok(state) => state
                Err(issue) => return Err(issue)
              }
              frame.current_root = None
              frame.state = TextFunction(state)
              continue
            }
            if op == @lower.Sha256 && !(value is Null) {
              match start_sha256_expression(expr, value, workspace) {
                Ok(state) => frame.state = Digest(state)
                Err(issue) => return Err(issue)
              }
              continue
            }
            if op == @lower.FarmFingerprint && value is Text(text) {
              match start_farm_fingerprint(expr, text, workspace) {
                Ok(state) => frame.state = Fingerprint(state)
                Err(issue) => return Err(issue)
              }
              continue
            }
            match unary(op, value) {
              Ok(v) => {
                if release(frame.current_root) is Some(e) {
                  return Err({ kind: LogicalValue(e), expression: expr, })
                }
                frame.current_root = None
                frame.state = Return(v)
              }
              Err(e) => return Err({ kind: Scalar(e), expression: expr, })
            }
          }
          Quantize(expr, rounding) => {
            release_slots(workspace, 1)
            frame.active = expr
            if charge_value(value, frame.current_root) is Some(issue) {
              return Err({ kind: LogicalValue(issue), expression: expr, })
            }
            let converted = match
              quantize_expression_value(
                expr, value, rounding, budget, workspace,
              ) {
              Ok(value) => value
              Err(issue) => return Err(issue)
            }
            if release(frame.current_root) is Some(issue) {
              return Err({ kind: LogicalValue(issue), expression: expr, })
            }
            frame.current_root = None
            frame.state = Return(converted)
          }
          Cast(expr, child)
          | TryDecimal(expr, child)
          | TryNumber(expr, child)
          | TryTimestamp(expr, child) => {
            let decimal_failure_null = continuation is TryDecimal(_, _)
            let number_failure_null = continuation is TryNumber(_, _)
            let timestamp_failure_null = continuation is TryTimestamp(_, _)
            release_slots(workspace, 1)
            frame.active = expr
            if charge_value(value, frame.current_root) is Some(issue) {
              return Err({ kind: LogicalValue(issue), expression: expr, })
            }
            let converted = match
              cast_expression_value(
                expr,
                child,
                value,
                budget,
                decimal_failure_null~,
                number_failure_null~,
                timestamp_failure_null~,
              ) {
              Ok(value) => value
              Err(issue) => return Err(issue)
            }
            if release(frame.current_root) is Some(issue) {
              return Err({ kind: LogicalValue(issue), expression: expr, })
            }
            frame.current_root = None
            frame.state = Return(converted)
          }
          Left(expr, op, right) => {
            frame.stack.push(Right(expr, op, value, frame.current_root))
            frame.current_root = None
            frame.state = Enter(right)
          }
          Right(expr, op, left, left_root) => {
            frame.active = expr
            if op == @lower.In || op == @lower.NotIn {
              let state = match
                start_membership(
                  logical_work,
                  expr,
                  op,
                  left,
                  left_root,
                  value,
                  frame.current_root,
                ) {
                Ok(state) => state
                Err(issue) => return Err(issue)
              }
              frame.current_root = None
              frame.state = Membership(state)
              if !drain {
                return Ok(None)
              }
              continue
            }
            if op == @lower.RoundAt || op == @lower.TruncAt {
              if charge_value(left, left_root) is Some(issue) {
                return Err({ kind: LogicalValue(issue), expression: expr, })
              }
              if charge_value(value, frame.current_root) is Some(issue) {
                return Err({ kind: LogicalValue(issue), expression: expr, })
              }
              // Replace the popped Right frame with the fixed-size decimal
              // scratch cursor before allocating any integer temporaries.
              if !reserve_slots(workspace, DECIMAL_ROUNDING_SLOTS - 1) {
                return Err({ kind: WorkspaceLimit, expression: expr, })
              }
              let state = match start_decimal_rounding(op, left, value) {
                Ok(state) => state
                Err(issue) =>
                  return Err({ kind: Scalar(issue), expression: expr, })
              }
              frame.state = DecimalRounding(
                expr,
                state,
                left_root,
                frame.current_root,
              )
              frame.current_root = None
              if !drain {
                return Ok(None)
              }
              continue
            }
            if op == @lower.RegexMatch {
              if charge_value(left, left_root) is Some(issue) {
                return Err({ kind: LogicalValue(issue), expression: expr, })
              }
              if charge_value(value, frame.current_root) is Some(issue) {
                return Err({ kind: LogicalValue(issue), expression: expr, })
              }
              guard value is Text(_) && (left is Text(_) || left is Null) else {
                return Err({ kind: Scalar(InvalidOperand), expression: expr, })
              }
              release_slots(workspace, 1)
              let right_root = frame.current_root
              frame.current_root = None
              if left is Text(text) {
                match
                  start_regex_match(
                    expr, text, left_root, right_root, workspace,
                  ) {
                  Ok(state) => frame.state = RegexMatching(state)
                  Err(issue) => return Err(issue)
                }
                if !drain {
                  return Ok(None)
                }
              } else {
                if release(left_root) is Some(issue) {
                  return Err({ kind: LogicalValue(issue), expression: expr, })
                }
                if release(right_root) is Some(issue) {
                  return Err({ kind: LogicalValue(issue), expression: expr, })
                }
                frame.state = Return(Null)
              }
              continue
            }
            if op == @lower.ParseTimestamp ||
              op == @lower.TryPatternedTimestamp ||
              op == @lower.FormatTimestamp ||
              op == @lower.Utf8Truncate ||
              op == @lower.Contains ||
              op == @lower.Like ||
              op == @lower.Strpos ||
              op == @lower.TrimSet ||
              op == @lower.LTrimSet ||
              op == @lower.RTrimSet {
              if charge_value(left, left_root) is Some(issue) {
                return Err({ kind: LogicalValue(issue), expression: expr, })
              }
              if charge_value(value, frame.current_root) is Some(issue) {
                return Err({ kind: LogicalValue(issue), expression: expr, })
              }
              release_slots(workspace, 1)
              let state = match
                start_text_function(
                  expr,
                  [left, value],
                  [left_root, frame.current_root],
                  if op == @lower.ParseTimestamp {
                    TextParseTimestamp
                  } else if op == @lower.TryPatternedTimestamp {
                    TextTryPatternedTimestamp
                  } else if op == @lower.FormatTimestamp {
                    TextFormatTimestamp
                  } else if op == @lower.Utf8Truncate {
                    TextUtf8Truncate
                  } else if op == @lower.TrimSet {
                    TextTrim
                  } else if op == @lower.LTrimSet {
                    TextLTrim
                  } else if op == @lower.RTrimSet {
                    TextRTrim
                  } else if op == @lower.Like {
                    TextLike
                  } else if op == @lower.Contains {
                    TextContains
                  } else {
                    TextStrpos
                  },
                  scope,
                  workspace,
                ) {
                Ok(state) => state
                Err(issue) => return Err(issue)
              }
              frame.current_root = None
              frame.state = TextFunction(state)
              if !drain {
                return Ok(None)
              }
              continue
            }
            if op == @lower.StartsWith ||
              op == @lower.EndsWith ||
              (left is Text(text) && text.length() > 64) ||
              (value is Text(text) && text.length() > 64) {
              match
                expression_event_consume(
                  logical_work,
                  left,
                  expr,
                  root=left_root,
                ) {
                Err(issue) => return Err(issue)
                Ok(_) => ()
              }
              match
                expression_event_consume(
                  logical_work,
                  value,
                  expr,
                  root=frame.current_root,
                ) {
                Err(issue) => return Err(issue)
                Ok(_) => ()
              }
              // Reuse the popped continuation's slot and reserve the second
              // cursor handle before constructing the pending comparison.
              if !reserve_slots(workspace, 1) {
                return Err({ kind: WorkspaceLimit, expression: expr, })
              }
              frame.state = CompareBinary({
                expression: expr,
                op,
                left,
                right: value,
                left_root,
                right_root: frame.current_root,
                charge: { offset: 0, next: 0, remaining: 0, },
                phase: 0,
                offset: 0,
              })
              frame.current_root = None
              if !drain {
                return Ok(None)
              }
              continue
            }
            release_slots(workspace, 1)
            let result = match
              expression_event_binary(
                logical_work,
                budget,
                expr,
                op,
                left,
                left_root,
                value,
                frame.current_root,
                workspace=Some(workspace),
              ) {
              Ok(result) => result
              Err(issue) => return Err(issue)
            }
            frame.current_root = None
            frame.state = Return(result)
          }
          VectorLeft(expr, metric, right) => {
            frame.stack.push(
              VectorRight(expr, metric, value, frame.current_root),
            )
            frame.current_root = None
            frame.state = Enter(right)
          }
          VectorRight(expr, metric, left, left_root) => {
            frame.active = expr
            if charge_value(left, left_root) is Some(issue) {
              release_slots(workspace, 1)
              return Err({ kind: LogicalValue(issue), expression: expr, })
            }
            if charge_value(value, frame.current_root) is Some(issue) {
              release_slots(workspace, 1)
              return Err({ kind: LogicalValue(issue), expression: expr, })
            }
            let right_root = frame.current_root
            if left is Null || value is Null {
              if release(left_root) is Some(issue) {
                return Err({ kind: LogicalValue(issue), expression: expr, })
              }
              if release(right_root) is Some(issue) {
                return Err({ kind: LogicalValue(issue), expression: expr, })
              }
              frame.current_root = None
              release_slots(workspace, 1)
              frame.state = Return(Null)
            } else {
              guard left is Captured(@admitted.Vector(left_values)) &&
                value is Captured(@admitted.Vector(right_values)) &&
                @admitted.element_count(left_values) ==
                @admitted.element_count(right_values) &&
                @admitted.element_count(left_values) > 0 else {
                release_slots(workspace, 1)
                return Err({ kind: Scalar(InvalidOperand), expression: expr, })
              }
              frame.current_root = None
              frame.state = Score({
                expression: expr,
                fold: @vector.prepare_score(
                  match metric {
                    @lower.Cosine => @vector.Cosine
                    @lower.Dot => @vector.Dot
                    @lower.L2 => @vector.L2
                  },
                ),
                left: left_values,
                right: right_values,
                left_root,
                right_root,
                index: 0,
              })
            }
          }
          VectorConcat(
            expr,
            children,
            index,
            vectors,
            roots,
            null_seen,
            expected_dimension,
          ) => {
            frame.active = expr
            if charge_value(value, frame.current_root) is Some(issue) {
              return Err({ kind: LogicalValue(issue), expression: expr, })
            }
            let mut next_null = null_seen
            match value {
              Null => {
                next_null = true
                if release(frame.current_root) is Some(issue) {
                  return Err({ kind: LogicalValue(issue), expression: expr, })
                }
              }
              Captured(@admitted.Vector(vector)) => {
                vectors[index] = Some(vector)
                roots[index] = frame.current_root
              }
              _ =>
                return Err({ kind: Scalar(InvalidOperand), expression: expr, })
            }
            frame.current_root = None
            if children.get(index + 1) is Some(next) {
              frame.stack.push(
                VectorConcat(
                  expr,
                  children,
                  index + 1,
                  vectors,
                  roots,
                  next_null,
                  expected_dimension,
                ),
              )
              frame.state = Enter(next)
            } else if next_null {
              for root in roots {
                if release(root) is Some(issue) {
                  return Err({ kind: LogicalValue(issue), expression: expr, })
                }
              }
              release_slots(workspace, children.length() * 3 + 1)
              frame.state = Return(Null)
            } else {
              let tail_overhead = children.length() + 2
              if tail_overhead > budget.remaining ||
                expected_dimension > budget.remaining - tail_overhead {
                return Err({ kind: ControlLimit, expression: expr, })
              }
              guard reserve_slots(workspace, expected_dimension) &&
                @admitted.prepare_vector_value(expected_dimension)
                is Some(builder) else {
                return Err({ kind: WorkspaceLimit, expression: expr, })
              }
              frame.state = Concat({
                expression: expr,
                builder,
                vectors,
                roots,
                expected_dimension,
                child: 0,
                component: 0,
              })
            }
          }
          Choose(expr, yes, no) => {
            let selected = match
              expression_event_choice(
                logical_work,
                expr,
                value,
                frame.current_root,
              ) {
              Ok(selected) => selected
              Err(issue) => return Err(issue)
            }
            frame.current_root = None
            frame.stack.push(Forward(expr))
            frame.state = Enter(if selected { yes } else { no })
          }
          Many(expr, op, children, index, previous, previous_root) => {
            frame.active = expr
            if charge_value(value, frame.current_root) is Some(issue) {
              return Err({ kind: LogicalValue(issue), expression: expr, })
            }
            let combined = match op {
              Replace
              | Repeat
              | Translate
              | Instr
              | Split
              | SplitPart
              | GenerateArray
              | ArrayConcat
              | ArrayToString
              | FormatStrings
              | ToJsonString
              | JsonValue
              | RegexExtract
              | RegexReplace
              | Substring
              | LeftString
              | RightString
              | LPad
              | RPad
              | Between
              | DateDifference
              | MakeDate
              | TimestampDifference
              | DateBoundaryDifference
              | DateIntervalAddition
              | DateAddition
              | TimestampAddition
              | TimestampSubtraction =>
                return Err({ kind: Scalar(InvalidOperand), expression: expr, })
              Coalesce => value
              Greatest | Least =>
                match number_extremum(op, previous, value, index == 0) {
                  Ok(v) => v
                  Err(e) => return Err({ kind: Scalar(e), expression: expr, })
                }
              And | Or =>
                match boolean_pair(op, previous, value) {
                  Ok(v) => v
                  Err(e) => return Err({ kind: Scalar(e), expression: expr, })
                }
              Concat | ConcatStrict =>
                match (previous, value) {
                  (Text(prefix), Text(part)) => {
                    let cap = match logical_work {
                      Some(b) =>
                        Int64::min(
                          b.limits.max_value_bytes,
                          b.host_bytes.to_int64(),
                        ).to_int()
                      None => 2147483647
                    }
                    let prefix_bytes = match
                      @scalar.admit_utf8_length(prefix, cap) {
                      Ok(n) => n
                      Err(_) =>
                        return Err({ kind: ControlLimit, expression: expr, })
                    }
                    let part_bytes = match
                      @scalar.admit_utf8_length(part, cap - prefix_bytes) {
                      Ok(n) => n
                      Err(_) =>
                        return Err({ kind: ControlLimit, expression: expr, })
                    }
                    if !spend_control(budget, prefix_bytes + part_bytes) {
                      return Err({ kind: ControlLimit, expression: expr, })
                    }
                    Text(prefix + part)
                  }
                  (Text(prefix), Null) =>
                    if op == @lower.Concat {
                      Text(prefix)
                    } else {
                      Null
                    }
                  (Null, Text(_) | Null) if op == @lower.ConcatStrict => Null
                  _ =>
                    return Err({
                      kind: Scalar(InvalidOperand),
                      expression: expr,
                    })
                }
            }
            if release(previous_root) is Some(e) {
              return Err({ kind: LogicalValue(e), expression: expr, })
            }
            if op == @lower.Coalesce && !(combined is Null) {
              release_slots(workspace, children.length())
              release_slots(workspace, 1)
              frame.state = Return(combined)
            } else if children.get(index + 1) is Some(next) {
              if release(frame.current_root) is Some(e) {
                return Err({ kind: LogicalValue(e), expression: expr, })
              }
              frame.current_root = None
              let accumulator = if op != @lower.Coalesce && scope is Some(s) {
                match track_expression_root(s, combined, false) {
                  Ok(r) => Some(r)
                  Err(e) =>
                    return Err({ kind: LogicalValue(e), expression: expr, })
                }
              } else {
                None
              }
              frame.stack.push(
                Many(expr, op, children, index + 1, combined, accumulator),
              )
              frame.state = Enter(next)
            } else {
              release_slots(workspace, children.length())
              release_slots(workspace, 1)
              // Coalesce can transfer its final null root unchanged; boolean
              // reduction can change wire size and produces a fresh result.
              if op != @lower.Coalesce {
                if release(frame.current_root) is Some(e) {
                  return Err({ kind: LogicalValue(e), expression: expr, })
                }
                frame.current_root = None
              }
              frame.state = Return(combined)
            }
          }
          SimpleCaseOperand(expr, clauses, otherwise) => {
            frame.stack.push(
              SimpleCaseMatch({
                expression: expr,
                clauses,
                otherwise,
                selector: value,
                selector_root: frame.current_root,
                index: 0,
              }),
            )
            frame.current_root = None
            frame.state = Enter(clauses[0].0)
          }
          SimpleCaseMatch(state) => {
            let expr = state.expression
            if charge_value(state.selector, state.selector_root) is Some(issue) {
              return Err({ kind: LogicalValue(issue), expression: expr, })
            }
            if charge_value(value, frame.current_root) is Some(issue) {
              return Err({ kind: LogicalValue(issue), expression: expr, })
            }
            // The original selector root stays live across every reached WHEN.
            // The cursor uses the same two reserved slots as binary equality.
            if !reserve_slots(workspace, 1) {
              return Err({ kind: WorkspaceLimit, expression: expr, })
            }
            frame.state = CompareSimpleCase(state, {
              expression: expr,
              op: @lower.Equal,
              left: state.selector,
              right: value,
              left_root: state.selector_root,
              right_root: frame.current_root,
              charge: { offset: 0, next: 0, remaining: 0, },
              phase: 0,
              offset: 0,
            })
            frame.current_root = None
            if !drain {
              return Ok(None)
            }
          }
          Case(expr, clauses, index, otherwise) => {
            if charge_value(value, frame.current_root) is Some(issue) {
              return Err({ kind: LogicalValue(issue), expression: expr, })
            }
            if !(value is Null || value is Boolean(_)) {
              return Err({ kind: Scalar(InvalidOperand), expression: expr, })
            }
            if release(frame.current_root) is Some(e) {
              return Err({ kind: LogicalValue(e), expression: expr, })
            }
            frame.current_root = None
            if value is Boolean(true) {
              release_slots(workspace, clauses.length())
              frame.stack.push(Forward(expr))
              frame.state = Enter(clauses[index].1)
            } else if clauses.get(index + 1) is Some((condition, _)) {
              frame.stack.push(Case(expr, clauses, index + 1, otherwise))
              frame.state = Enter(condition)
            } else {
              release_slots(workspace, clauses.length())
              frame.stack.push(Forward(expr))
              frame.state = Enter(otherwise)
            }
          }
        }
      }
      ArrayText(state, admission) => {
        frame.active = state.expression
        match advance_raw_text_admission(admission, budget) {
          Err(_) =>
            return Err({ kind: ControlLimit, expression: state.expression, })
          Ok(None) => ()
          Ok(Some(value)) =>
            match append_admitted_expression_array_item(frame, state, value) {
              Ok(_) => ()
              Err(issue) => return Err(issue)
            }
        }
      }
      ObjectText(state, admission) => {
        frame.active = state.expression
        match advance_raw_text_admission(admission, budget) {
          Err(_) =>
            return Err({ kind: ControlLimit, expression: state.expression, })
          Ok(None) => ()
          Ok(Some(value)) =>
            match append_admitted_expression_object_field(frame, state, value) {
              Ok(_) => ()
              Err(issue) => return Err(issue)
            }
        }
      }
      ObjectName(state) => {
        frame.active = state.object.expression
        match advance_object_name(frame, state) {
          Ok(_) => ()
          Err(issue) => return Err(issue)
        }
      }
      FieldName(state) => {
        frame.active = state.expression
        match advance_field_name(state, slots, budget) {
          Err(issue) => return Err(issue)
          Ok(None) => ()
          Ok(Some(value)) => {
            release_slots(workspace, 2)
            frame.state = Return(value)
          }
        }
      }
      PropertyName(state) => {
        frame.active = state.expression
        match advance_property_name(state, budget) {
          Err(issue) => return Err(issue)
          Ok(None) => ()
          Ok(Some(value)) => {
            if release(frame.current_root) is Some(issue) {
              return Err({
                kind: LogicalValue(issue),
                expression: state.expression,
              })
            }
            frame.current_root = None
            release_slots(workspace, 3)
            frame.state = Return(value)
          }
        }
      }
      SplitFunction(state) => {
        frame.active = state.expression
        match advance_split_function(frame, state) {
          Err(issue) => return Err(issue)
          Ok(None) => ()
          Ok(Some(value)) => {
            for root in state.roots {
              if release(root) is Some(issue) {
                return Err({
                  kind: LogicalValue(issue),
                  expression: state.expression,
                })
              }
            }
            release_slots(workspace, state.reserved + state.allocated)
            frame.current_root = state.root
            frame.result_prepaid = state.root is Some(_)
            frame.state = Return(value)
          }
        }
      }
      ArrayConcat(state) => {
        frame.active = state.args.expression
        match advance_array_concat(frame, state) {
          Ok(_) => ()
          Err(issue) => return Err(issue)
        }
      }
      GenerateArray(state) => {
        frame.active = state.expression
        match advance_generate_array(frame, state) {
          Err(issue) => return Err(issue)
          Ok(None) => ()
          Ok(Some(value)) => {
            for root in state.roots {
              if release(root) is Some(issue) {
                return Err({
                  kind: LogicalValue(issue),
                  expression: state.expression,
                })
              }
            }
            release_slots(workspace, state.roots.length() * 3 + 3 + state.count)
            frame.current_root = state.root
            frame.result_prepaid = state.root is Some(_)
            frame.state = Return(value)
          }
        }
      }
      RegexMatching(state) => {
        frame.active = state.expression
        match advance_regex_search(state) {
          Err(issue) => return Err(issue)
          Ok(RegexSearching) => ()
          Ok(RegexComplete(found)) => {
            if release(state.left_root) is Some(issue) {
              return Err({
                kind: LogicalValue(issue),
                expression: state.expression,
              })
            }
            if release(state.right_root) is Some(issue) {
              return Err({
                kind: LogicalValue(issue),
                expression: state.expression,
              })
            }
            state.search = None
            release_slots(workspace, REGEX_MATCH_SLOTS + state.workspace.slots)
            frame.state = Return(Boolean(found is Some(_)))
          }
        }
      }
      RegexExtracting(state, search, capture, max_bytes) => {
        frame.active = state.expression
        match advance_regex_extract(frame, state, search, capture, max_bytes) {
          Ok(_) => ()
          Err(issue) => return Err(issue)
        }
      }
      RegexCaptureText(state, selected) => {
        frame.active = state.expression
        match advance_regex_capture(frame, state, selected) {
          Ok(_) => ()
          Err(issue) => return Err(issue)
        }
      }
      RegexReplacing(state) => {
        frame.active = state.output.expression
        match advance_regex_replace(frame, state) {
          Ok(_) => ()
          Err(issue) => return Err(issue)
        }
      }
      TextFunction(state) => {
        frame.active = state.expression
        match advance_text_function(state, workspace) {
          Err(issue) => return Err(issue)
          Ok(None) => ()
          Ok(Some(value)) =>
            match return_measured_text(frame, state, value) {
              Ok(_) => ()
              Err(issue) => return Err(issue)
            }
        }
      }
      ArrayTextJoin(state, join) => {
        frame.active = state.expression
        match advance_array_text_join(state, join, workspace) {
          Err(issue) => return Err(issue)
          Ok(None) => ()
          Ok(Some(value)) =>
            match return_measured_text(frame, state, value) {
              Ok(_) => ()
              Err(issue) => return Err(issue)
            }
        }
      }
      Digest(state) => {
        frame.active = state.expression
        match advance_sha256_expression(state) {
          Err(issue) => return Err(issue)
          Ok(None) => ()
          Ok(Some(value)) => {
            if release(frame.current_root) is Some(issue) {
              return Err({
                kind: LogicalValue(issue),
                expression: frame.active,
              })
            }
            frame.current_root = None
            release_slots(workspace, SHA256_WORKSPACE_SLOTS)
            frame.state = Return(value)
          }
        }
      }
      Fingerprint(state) => {
        frame.active = state.expression
        match advance_farm_fingerprint(state) {
          Err(issue) => return Err(issue)
          Ok(None) => ()
          Ok(Some(value)) => {
            if release(frame.current_root) is Some(issue) {
              return Err({
                kind: LogicalValue(issue),
                expression: frame.active,
              })
            }
            frame.current_root = None
            release_slots(workspace, FARM_FINGERPRINT_SLOTS)
            frame.state = Return(value)
          }
        }
      }
      JsonValueText(state, query) => {
        frame.active = state.expression
        match advance_json_value_query(state, query, workspace, scope) {
          Err(issue) => return Err(issue)
          Ok(None) => ()
          Ok(Some(value)) =>
            match return_measured_text(frame, state, value) {
              Ok(_) => ()
              Err(issue) => return Err(issue)
            }
        }
      }
      SqlJsonText(state, json) => {
        frame.active = state.expression
        match advance_sql_json(json, state, workspace) {
          Err(issue) => return Err(issue)
          Ok(None) => ()
          Ok(Some(value)) =>
            match return_measured_text(frame, state, value) {
              Ok(_) => ()
              Err(issue) => return Err(issue)
            }
        }
      }
      FormatText(state, format) => {
        frame.active = state.expression
        match advance_format_strings(state, format, workspace) {
          Err(issue) => return Err(issue)
          Ok(None) => ()
          Ok(Some(value)) =>
            match return_measured_text(frame, state, value) {
              Ok(_) => ()
              Err(issue) => return Err(issue)
            }
        }
      }
      Membership(state) => {
        frame.active = state.expression
        let item = match state.items {
          Some(items) => @admitted.element_at(items, state.index)
          None => None
        }
        if item is Some(item) {
          let right = capture(item)
          if (state.left is Text(text) && text.length() > 64) ||
            (right is Text(text) && text.length() > 64) {
            // Membership retains both original operand roots through all
            // items. This cursor only borrows one comparison pair.
            if !reserve_slots(workspace, 2) {
              return Err({ kind: WorkspaceLimit, expression: state.expression, })
            }
            frame.state = CompareMembership(state, {
              expression: state.expression,
              op: @lower.Equal,
              left: state.left,
              right,
              left_root: None,
              right_root: None,
              charge: { offset: 0, next: 0, remaining: 0, },
              phase: 0,
              offset: 0,
            })
            if !drain {
              return Ok(None)
            }
            continue
          }
          // Scan all admitted elements, including duplicates after a match.
          // Comparisons are control work, not synthetic semantic expressions.
          match
            membership_compare(budget, state.expression, state.left, right) {
            Ok(Boolean(true)) => state.matched = true
            Ok(Boolean(false)) => ()
            Ok(Null) => state.unknown = true
            Ok(_) =>
              return Err({
                kind: Scalar(InvalidOperand),
                expression: state.expression,
              })
            Err(issue) => return Err(issue)
          }
          state.index += 1
        } else {
          match expression_event_release(state.left_root, state.expression) {
            Ok(_) => ()
            Err(issue) => return Err(issue)
          }
          match expression_event_release(state.right_root, state.expression) {
            Ok(_) => ()
            Err(issue) => return Err(issue)
          }
          release_slots(workspace, 1)
          frame.membership_context -= 1
          frame.state = Return(
            membership_result(state.operation, state.matched, state.unknown),
          )
        }
      }
      Score(score) => {
        frame.active = score.expression
        if score.index < @admitted.element_count(score.left) {
          guard @admitted.element_at(score.left, score.index) is Some(left) &&
            @admitted.element_at(score.right, score.index) is Some(right) else {
            release_slots(workspace, 1)
            return Err({
              kind: Scalar(InvalidOperand),
              expression: score.expression,
            })
          }
          match @vector.score_step(score.fold, left, right) {
            Ok(_) => score.index += 1
            Err(_) => {
              release_slots(workspace, 1)
              return Err({
                kind: Scalar(ArithmeticFailure),
                expression: score.expression,
              })
            }
          }
        } else {
          let result = match @vector.finish_score(score.fold) {
            Ok(value) => value
            Err(_) => {
              release_slots(workspace, 1)
              return Err({
                kind: Scalar(ArithmeticFailure),
                expression: score.expression,
              })
            }
          }
          if release(score.left_root) is Some(issue) {
            release_slots(workspace, 1)
            return Err({
              kind: LogicalValue(issue),
              expression: score.expression,
            })
          }
          if release(score.right_root) is Some(issue) {
            release_slots(workspace, 1)
            return Err({
              kind: LogicalValue(issue),
              expression: score.expression,
            })
          }
          release_slots(workspace, 1)
          frame.state = Return(Number(result))
        }
      }
      Concat(concat) => {
        frame.active = concat.expression
        if concat.vectors.get(concat.child) is Some(Some(vector)) {
          if @admitted.element_at(vector, concat.component) is Some(component) {
            if !@admitted.append_vector_component(concat.builder, component) {
              return Err({
                kind: Scalar(InvalidOperand),
                expression: concat.expression,
              })
            }
            concat.component += 1
          } else {
            concat.child += 1
            concat.component = 0
          }
        } else if concat.child < concat.vectors.length() {
          return Err({
            kind: Scalar(InvalidOperand),
            expression: concat.expression,
          })
        } else {
          guard @contract.vector_contract(
              concat.expected_dimension.to_double(),
              nullable=false,
            )
            is Some(contract) &&
            @admitted.finish_checked_vector_value(concat.builder, contract)
            is Some(checked) else {
            return Err({
              kind: Scalar(InvalidOperand),
              expression: concat.expression,
            })
          }
          for root in concat.roots {
            if release(root) is Some(issue) {
              return Err({
                kind: LogicalValue(issue),
                expression: concat.expression,
              })
            }
          }
          release_slots(
            workspace,
            concat.vectors.length() * 3 + 1 + concat.expected_dimension,
          )
          frame.state = Return(Captured(checked.value))
        }
      }
      FinishArray(state) => {
        frame.active = state.expression
        match finish_expression_array(frame, state) {
          Ok(_) => ()
          Err(issue) => return Err(issue)
        }
      }
      MeasureArray(expression, root, value, cursor) => {
        frame.active = expression
        match
          advance_reserved_logical_measure(
            cursor,
            workspace,
            frame.measurement_slots,
          ) {
          Err(Workspace) => return Err({ kind: WorkspaceLimit, expression, })
          Err(Logical(issue)) =>
            return Err({ kind: LogicalValue(issue), expression, })
          Ok((measured, reserved)) => {
            frame.measurement_slots = reserved
            if measured is Some(measured) {
              guard root.root.bytes == measured.wire_bytes.to_int64() else {
                return Err({
                  kind: LogicalValue(InvalidRootLifetime),
                  expression,
                })
              }
              root.root.measurement = Some(measured)
              frame.current_root = Some(root)
              frame.state = Return(value)
            }
          }
        }
      }
      FinishObject(state) => {
        frame.active = state.expression
        if state.roots.get(state.index) is Some(root) {
          if release(root) is Some(issue) {
            return Err({
              kind: LogicalValue(issue),
              expression: state.expression,
            })
          }
          state.index += 1
          release_slots(workspace, 1)
        } else {
          guard @admitted.finish_object_value(state.builder) is Some(object) else {
            return Err({
              kind: Scalar(InvalidOperand),
              expression: state.expression,
            })
          }
          frame.objects.pop() |> ignore
          frame.object_context -= 1
          release_slots(workspace, state.fields.length() * 3 + 2)
          let value = Captured(object)
          if state.root is Some(root) {
            let budget = root.scope.budget
            let cursor = match
              start_logical_measure(
                value,
                budget.limits.max_work - budget.work,
                Int64::min(
                  budget.limits.max_value_bytes,
                  budget.host_bytes.to_int64(),
                ).to_int(),
                budget.host_nodes,
                budget.host_depth,
              ) {
              Ok(cursor) => cursor
              Err(issue) =>
                return Err({
                  kind: LogicalValue(ValueMeasure(issue)),
                  expression: state.expression,
                })
            }
            frame.state = MeasureObject(state, value, cursor)
          } else {
            frame.state = Return(value)
          }
        }
      }
      MeasureObject(state, value, cursor) => {
        frame.active = state.expression
        match advance_logical_measure(cursor) {
          Err(issue) =>
            return Err({
              kind: LogicalValue(ValueMeasure(issue)),
              expression: state.expression,
            })
          Ok(None) => ()
          Ok(Some(measured)) => {
            guard state.root is Some(root) &&
              root.root.bytes == measured.wire_bytes.to_int64() else {
              return Err({
                kind: LogicalValue(InvalidRootLifetime),
                expression: state.expression,
              })
            }
            root.root.measurement = Some(measured)
            frame.current_root = Some(root)
            frame.state = Return(value)
          }
        }
      }
      CompareBetween(args, comparison, first) => {
        frame.active = args.expression
        match advance_binary_comparison(comparison, budget) {
          Err(issue) => return Err(issue)
          Ok(None) => {
            if !drain {
              return Ok(None)
            }
            continue
          }
          Ok(Some(value)) =>
            match first {
              None =>
                frame.state = CompareBetween(
                  args,
                  between_comparison(args, true),
                  Some(value),
                )
              Some(low) => {
                let result = match boolean_pair(@lower.And, low, value) {
                  Ok(result) => result
                  Err(issue) =>
                    return Err({
                      kind: Scalar(issue),
                      expression: args.expression,
                    })
                }
                for root in args.roots {
                  if release(root) is Some(issue) {
                    return Err({
                      kind: LogicalValue(issue),
                      expression: args.expression,
                    })
                  }
                }
                // Three child views, one continuation, six operand slots and
                // two comparison handles were reserved before construction.
                release_slots(workspace, 12)
                frame.state = Return(result)
              }
            }
        }
      }
      DecimalRounding(expr, state, left_root, right_root) => {
        frame.active = expr
        let result = match advance_decimal_rounding(state) {
          Err(issue) => return Err({ kind: Scalar(issue), expression: expr, })
          Ok(None) => {
            if !drain {
              return Ok(None)
            }
            continue
          }
          Ok(Some(value)) => value
        }
        match expression_event_release(left_root, expr) {
          Err(issue) => return Err(issue)
          Ok(_) => ()
        }
        match expression_event_release(right_root, expr) {
          Err(issue) => return Err(issue)
          Ok(_) => ()
        }
        release_slots(workspace, DECIMAL_ROUNDING_SLOTS)
        frame.state = Return(result)
      }
      CompareBinary(state) => {
        frame.active = state.expression
        let result = match advance_binary_comparison(state, budget) {
          Err(issue) => return Err(issue)
          Ok(Some(value)) => value
          Ok(None) => {
            if !drain {
              return Ok(None)
            }
            continue
          }
        }
        match expression_event_release(state.left_root, state.expression) {
          Err(issue) => return Err(issue)
          Ok(_) => ()
        }
        match expression_event_release(state.right_root, state.expression) {
          Err(issue) => return Err(issue)
          Ok(_) => ()
        }
        release_slots(workspace, 2)
        frame.state = Return(result)
      }
      CompareSimpleCase(state, comparison) => {
        let expr = state.expression
        frame.active = expr
        let selected = match advance_binary_comparison(comparison, budget) {
          Err(issue) => return Err(issue)
          Ok(None) => {
            if !drain {
              return Ok(None)
            }
            continue
          }
          Ok(Some(Boolean(true))) => Some(state.clauses[state.index].1)
          Ok(Some(Boolean(false) | Null)) => None
          Ok(Some(_)) =>
            return Err({ kind: Scalar(InvalidOperand), expression: expr, })
        }
        if release(comparison.right_root) is Some(issue) {
          return Err({ kind: LogicalValue(issue), expression: expr, })
        }
        release_slots(workspace, 1)
        if selected is None &&
          state.clauses.get(state.index + 1) is Some((condition, _)) {
          state.index += 1
          frame.stack.push(SimpleCaseMatch(state))
          frame.state = Enter(condition)
        } else {
          if release(state.selector_root) is Some(issue) {
            return Err({ kind: LogicalValue(issue), expression: expr, })
          }
          release_slots(workspace, state.clauses.length())
          frame.stack.push(Forward(expr))
          frame.state = Enter(selected.unwrap_or(state.otherwise))
        }
      }
      CompareMembership(membership, comparison) => {
        frame.active = membership.expression
        match advance_binary_comparison(comparison, budget) {
          Err(issue) => return Err(issue)
          Ok(None) => {
            if !drain {
              return Ok(None)
            }
            continue
          }
          Ok(Some(Boolean(true))) => membership.matched = true
          Ok(Some(Boolean(false))) => ()
          Ok(Some(Null)) => membership.unknown = true
          Ok(Some(_)) =>
            return Err({
              kind: Scalar(InvalidOperand),
              expression: membership.expression,
            })
        }
        membership.index += 1
        release_slots(workspace, 2)
        frame.state = Membership(membership)
      }
      MeasureResult(value, cursor) => {
        guard scope is Some(scope) else {
          return Err({
            kind: LogicalValue(InvalidRootLifetime),
            expression: frame.active,
          })
        }
        match
          advance_charged_logical_measure(
            cursor,
            scope.budget,
            workspace,
            frame.measurement_slots,
          ) {
          Err(Workspace) =>
            return Err({ kind: WorkspaceLimit, expression: frame.active, })
          Err(Logical(issue)) =>
            return Err({ kind: LogicalValue(issue), expression: frame.active, })
          Ok((measured, reserved)) => {
            frame.measurement_slots = reserved
            if measured is Some(measured) {
              let root = match
                reserve_logical_root(
                  scope.budget,
                  measured.wire_bytes.to_int64(),
                  None,
                  estimated_storage=Some(measured.storage_bytes),
                ) {
                Ok(root) => root
                Err(issue) =>
                  return Err({
                    kind: LogicalValue(issue),
                    expression: frame.active,
                  })
              }
              root.measurement = Some(measured)
              frame.current_root = match register_scope_root(scope, root) {
                Ok(root) => Some(root)
                Err(issue) =>
                  return Err({
                    kind: LogicalValue(issue),
                    expression: frame.active,
                  })
              }
              // The first result event was paid incrementally. Only this Return
              // is prepaid; forwarding and operand consumption remain charged.
              frame.result_prepaid = true
              frame.state = Return(value)
            }
          }
        }
      }
    }
    if !drain {
      return Ok(None)
    }
  } nobreak {
    Err({ kind: ControlLimit, expression: frame.active, })
  }
}
