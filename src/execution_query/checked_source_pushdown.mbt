///|
pub(all) enum SourcePushdownIssue {
  InvalidLimits
  PlanningLimit
  ForeignSource
  ForeignCapability
}

///|
pub(all) struct SourcePushdownLimits {
  work : Int32
  bindings : Int32
  name_bytes : Int32
  expression : @lower.ExpressionLimits
}

///|
pub struct SourcePushdownAssessment {
  step : Int32
  operation : @environment.PushdownOperation
  requirement : PushdownRequirement?
  decision : @environment.PushdownDecision
}

///|
pub struct CheckedSourcePushdown {
  priv route : @acquisition.SourceAcquisitionRoute
  priv owner : @lower.BoundPrepared
  priv unary_chain : @acquisition.SourceUnaryChain
  operations : ArrayView[SourcePushdownAssessment]
  required_columns : Array[@schema.FieldName]
  priv ordered : CheckedOrderedSourceTake?
}

///|
pub struct CheckedOrderedSourceTake {
  order : @pipeline.SortOrder
  take_step : Int32
  output_step : Int32
  count : Int64
  offset : Int64
}

///|
pub(all) enum SourceDecisionStop {
  EndOfChain
  SharedInput
  HostOperation
  RecheckPrefilter
  LookupBoundary
  Residual(@environment.PushdownResidualReason)
}

///|
/// The provider selected for the original Query receipt. Declared-row
/// acquisitions keep the checked residual; a resident provider also retains
/// the reason it placed the Query at the Source or the Host.
pub(all) enum SourceQueryPlacement {
  UnspecifiedQueryPlacement
  SelectedQueryWithoutPlacement
  QueryUsesDeclaredRows
  QueryAtSource
  QueryAtHostPreferred
  QueryAtHostEstimatedFastest
}

///|
pub fn CheckedSourcePushdown::matches_owner(
  self : Self,
  owner : @lower.BoundPrepared,
) -> Bool {
  physical_equal(self.owner, owner)
}

///|
pub fn CheckedSourcePushdown::matches_source(
  self : Self,
  source : @acquisition.SourceAcquisition,
) -> Bool {
  self.route is @acquisition.WholeInputRoute(original) &&
  physical_equal(original, source)
}

///|
pub fn CheckedSourcePushdown::matches_query(
  self : Self,
  query : @acquisition.QueryAcquisition,
) -> Bool {
  self.route is @acquisition.QueryRoute(original) &&
  physical_equal(original, query)
}

///|
pub fn CheckedSourcePushdown::original_unary_steps(
  self : Self,
) -> ArrayView[Int32] {
  self.unary_chain.steps[:]
}

///|
pub fn CheckedSourcePushdown::stopped_by(self : Self) -> SourceDecisionStop {
  for operation in self.operations {
    match operation.decision {
      Exact => ()
      Prefilter => return RecheckPrefilter
      Residual(reason) => return Residual(reason)
    }
  }
  match self.unary_chain.boundary {
    EndOfSourceChain => EndOfChain
    SharedSourceTarget => SharedInput
    SourceHostOperation => HostOperation
  }
}

///|
/// Intended completion of a nonempty original operation prefix. The selected
/// request and the receiving attempt must still establish its actual output.
/// `at_source` ends at the last contiguous operation done by the provider.
/// `at_receipt` ends at the checked result after receiving and validating it.
pub struct CompletedPrefix {
  at_source : Int32?
  at_receipt : Int32
}

///|
fn checked_completed_prefix(
  at_source : Int32?,
  at_receipt : Int32?,
) -> CompletedPrefix? {
  let receipt = match (at_receipt, at_source) {
    (Some(receipt), _) | (None, Some(receipt)) => receipt
    (None, None) => return None
  }
  guard receipt >= 0 else { return None }
  if at_source is Some(source) && (source < 0 || source > receipt) {
    return None
  }
  Some({ at_source, at_receipt: receipt, })
}

///|
/// A Query receiver evaluates the original Filter and Select. A provider
/// prefilter can reduce candidates, but completes neither of those operations.
pub fn query_receipt_completed_prefix(
  query : @acquisition.QueryAcquisition,
) -> CompletedPrefix? {
  guard @acquisition.query_acquisition_capture(query) is @pipeline.Step(select) else {
    return None
  }
  checked_completed_prefix(None, Some(select))
}

///|
/// The original ordered validator checks all input columns and projects the
/// checked output on receipt. This does not credit a preceding or intervening
/// Select to the provider. The separate ordered receipt proves Sort and Take
/// for this attempt, including when neither is in the provider-only prefix.
pub fn CheckedOrderedSourceTake::completed_prefix(
  self : Self,
) -> CompletedPrefix? {
  ordered_receipt_completed_prefix(
    @pipeline.sort_order_step(self.order),
    self.take_step,
    self.output_step,
  )
}

///|
fn ordered_receipt_completed_prefix(
  sort : Int32,
  take : Int32,
  output : Int32,
) -> CompletedPrefix? {
  // ordered_source_steps permits only name-preserving Select besides the
  // checked Sort and Take. A gap is therefore projection performed on receipt.
  let at_source = if sort == 0 {
    if take == sort + 1 {
      Some(take)
    } else {
      Some(sort)
    }
  } else {
    None
  }
  checked_completed_prefix(at_source, Some(output))
}

///|
/// The ordered receipt can replace only the exact, exclusive Sort/Take.
pub fn checked_ordered_source_take(
  assessment : CheckedSourcePushdown,
) -> CheckedOrderedSourceTake? {
  assessment.ordered
}

///|
pub(all) enum FilterSelectReceiptIssue {
  MissingFilterSelect
  FilterSelectResidual(@environment.PushdownResidualReason)
}

///|
/// A native Query receipt must prove its original Filter and Select. A
/// prefilter alone is insufficient, even when it preserves all matches.
pub fn checked_filter_select_receipt(
  assessment : CheckedSourcePushdown,
) -> Result[Unit, FilterSelectReceiptIssue] {
  guard assessment.operations
    is [
      { step: 0, operation: Filter, decision: filter, .. },
      { step: 1, operation: Projection, decision: projection, .. },
      ..,
    ] else {
    return Err(MissingFilterSelect)
  }
  for decision in [filter, projection] {
    match decision {
      Exact => ()
      Residual(reason) => return Err(FilterSelectResidual(reason))
      Prefilter => return Err(FilterSelectResidual(SemanticMismatch))
    }
  }
  Ok(())
}

///|
fn collect_checked_ordered_source_take(
  candidate : OrderedSourceSteps?,
  operations : Array[SourcePushdownAssessment],
) -> CheckedOrderedSourceTake? {
  guard candidate is Some(steps) &&
    operations
    is [
      {
        step: sort_step,
        requirement: Some(OrderKeys(order)),
        decision: Exact,
        ..
      },
      {
        step: take_step,
        requirement: Some(LimitRows(count~, offset~, ..)),
        decision: Exact,
        ..
      },
    ] &&
    sort_step == steps.sort &&
    take_step == steps.take &&
    count > 0L &&
    offset >= 0L else {
    return None
  }
  Some({
    order,
    take_step: steps.take,
    output_step: steps.output,
    count,
    offset,
  })
}

///|
pub fn checked_source_pushdown_steps(
  assessment : CheckedSourcePushdown,
) -> Array[@environment.SourcePushdownStepDecision] {
  assessment.operations.map(operation => {
    step: operation.step,
    operation: operation.operation,
    decision: operation.decision,
  })
}

///|
/// Plan against the actual Source's checked, bound pipeline. The assessment
/// is a capability proposal, not permission or proof of provider execution.
/// Required columns keep the boundary output and the Host's remaining inputs.
/// Whole-scan admission still validates the original Source separately.
pub fn assess_checked_source_pushdown(
  route : @acquisition.SourceAcquisitionRoute,
  owner : @lower.BoundPrepared,
  capability : SourcePushdownCapability?,
  limits : SourcePushdownLimits,
) -> Result[CheckedSourcePushdown, SourcePushdownIssue] {
  if limits.work < 0 || limits.bindings < 0 || limits.name_bytes < 0 {
    return Err(InvalidLimits)
  }
  let (requests, source_index, pipeline, input) = match route {
    @acquisition.QueryRoute(query) =>
      (
        @acquisition.query_acquisition_owner(query),
        @acquisition.query_acquisition_source_index(query),
        @acquisition.query_acquisition_pipeline(query),
        @acquisition.query_acquisition_input(query),
      )
    @acquisition.WholeInputRoute(source) =>
      (
        @acquisition.source_acquisition_owner(source),
        @acquisition.source_acquisition_source_index(source),
        @acquisition.source_acquisition_pipeline(source),
        @acquisition.source_acquisition_input(source),
      )
  }
  if !physical_equal(pipeline, @lower.pipeline(@lower.bound_preparation(owner))) {
    return Err(ForeignSource)
  }
  if capability is Some({ declaration: Some(declaration), .. }) {
    guard @acquisition.pipeline_request_at(requests, source_index)
      is Some(@acquisition.Direct(mode, _)) else {
      return Err(ForeignSource)
    }
    let source_member = @environment.source_request_member(
      @acquisition.selected_contract(@acquisition.mode_input(mode)),
    )
    let declared_member = @environment.reference_member(declaration.reference)
    if @environment.member_index(source_member) !=
      @environment.member_index(declared_member) ||
      !physical_equal(
        @environment.member_environment(source_member),
        @environment.member_environment(declared_member),
      ) {
      return Err(ForeignCapability)
    }
  }
  let unary_chain = match
    @acquisition.source_acquisition_route_unary_chain(route, limits.work) {
    Ok(chain) => chain
    Err(InvalidLimits) => return Err(InvalidLimits)
    Err(_) => return Err(PlanningLimit)
  }
  // Only a checked, exclusive Sort/Take chain can use ordered receipt
  // validation. Its two requirements still need exact capability answers
  // before the assessment supplies an ordered request candidate.
  let steps = unary_chain.steps
  let ordered = match route {
    @acquisition.WholeInputRoute(source) => ordered_source_steps(source, steps)
    @acquisition.QueryRoute(_) => None
  }
  let operations = []
  let mut earlier_residual = false
  let mut output = input
  for index in steps {
    let step = @pipeline.step_at(pipeline, index).unwrap()
    guard step.operation is @pipeline.Unary(checked) else { break }
    let operation : @environment.PushdownOperation = match
      @relation.operation(checked) {
      Select => Projection
      Filter => Filter
      Sort => OrderBy
      Take => Limit
      _ => break
    }
    // The ordered reader keeps the original wire columns and validates them
    // before selecting the final checked fields on receipt. These projections
    // commute with taking an ordered slice and require no provider capability.
    if ordered is Some(_) && operation is Projection {
      continue
    }
    let requirement = match
      checked_source_pushdown_requirement(
        pipeline, owner, index, checked, operation, limits,
      ) {
      Ok(requirement) => requirement
      Err(issue) => return Err(issue)
    }
    output = @pipeline.Step(index)
    if requirement is Some(FilterExpression(expression)) &&
      @lower.expression_body(expression)
      is Literal({ value: @value.Boolean(true), .. }) &&
      source_request_declares_query_receipt(requests, source_index) is Ok(false) {
      // A Query receipt can require a Filter for a whole read. Keep its
      // checked evaluation on the Host without reporting a row reduction.
      earlier_residual = true
      continue
    }
    let decision = assess_source_pushdown_operation(
      capability, operation, requirement, earlier_residual,
    )
    earlier_residual = earlier_residual || !(decision is @environment.Exact)
    operations.push({ step: index, operation, requirement, decision, })
  }
  Ok({
    route,
    owner,
    unary_chain,
    operations: operations[:],
    ordered: collect_checked_ordered_source_take(ordered, operations),
    required_columns: source_pushdown_required_columns(
      pipeline,
      if ordered is Some(_) {
        input
      } else {
        output
      },
      if ordered is Some(_) {
        []
      } else {
        operations[:]
      },
    ),
  })
}

///|
/// A kernel can be inapplicable to pushdown without consuming its work
/// allowance. Preserve an exhausted allowance instead of opting out.
pub fn prepare_checked_pushdown_kernel(
  owner : @lower.BoundPrepared,
  step : Int32,
  limits : SourcePushdownLimits,
) -> Result[@lower.PreparedKernel?, SourcePushdownIssue] {
  match
    @lower.prepare_kernel(
      owner,
      step,
      max_bindings=limits.bindings,
      max_name_bytes=limits.name_bytes,
      limits.expression,
    ) {
    Ok(kernel) => Ok(Some(kernel))
    Err(
      KernelBudgetExceeded
      | ExpressionFailure({ kind: ExpressionBudgetExceeded, .. }),
    ) => Err(PlanningLimit)
    Err(
      InvalidKernelLimits
      | ExpressionFailure({ kind: InvalidExpressionLimits, .. }),
    ) => Err(InvalidLimits)
    Err(_) => Ok(None)
  }
}

///|
fn checked_source_pushdown_requirement(
  pipeline : @pipeline.CheckedPipeline,
  owner : @lower.BoundPrepared,
  index : Int32,
  checked : @relation.CheckedOperation,
  operation : @environment.PushdownOperation,
  limits : SourcePushdownLimits,
) -> Result[PushdownRequirement?, SourcePushdownIssue] {
  match operation {
    Projection => {
      let count = @relation.projection_field_count(checked)
      guard count > 0 && count <= limits.bindings else { return Ok(None) }
      let columns = []
      for i in 0..<count {
        let field = @relation.projection_field_at(checked, i).unwrap()
        // A provider that takes column names alone cannot implement renaming.
        guard field.input == field.output else { return Ok(None) }
        columns.push(field.input)
      }
      Ok(Some(ProjectColumns(columns[:])))
    }
    Filter =>
      match @lower.lower_expression(owner, index, 0, limits.expression) {
        Ok(expression) => Ok(Some(FilterExpression(expression)))
        Err({ kind: ExpressionBudgetExceeded, .. }) => Err(PlanningLimit)
        Err({ kind: InvalidExpressionLimits, .. }) => Err(InvalidLimits)
        Err(_) => Ok(None)
      }
    OrderBy =>
      Ok(@pipeline.sort_order(pipeline, index).map(order => OrderKeys(order)))
    Limit => {
      guard @pipeline.take_order(pipeline, index) is Some(order) else {
        return Ok(None)
      }
      prepare_checked_pushdown_kernel(owner, index, limits).map(candidate => {
        candidate
        .bind(kernel => @lower.kernel_take(kernel))
        .map(pair => LimitRows(count=pair.0, offset=pair.1, order~))
      })
    }
  }
}

///|
fn source_pushdown_required_columns(
  pipeline : @pipeline.CheckedPipeline,
  output : @pipeline.Target,
  operations : ArrayView[SourcePushdownAssessment],
) -> Array[@schema.FieldName] {
  let mut required : Map[String, Unit] = Map([])
  let mut all_fields_required = true
  let mut target = output
  for offset in 0..<operations.length() {
    let i = operations.length() - 1 - offset
    let assessment = operations[i]
    let step = @pipeline.step_at(pipeline, assessment.step).unwrap()
    let input = step.input.unwrap()
    guard step.operation is @pipeline.Unary(checked) else { break }
    match assessment.operation {
      Projection => {
        let prior : Map[String, Unit] = Map([])
        for j in 0..<@relation.projection_field_count(checked) {
          let field = @relation.projection_field_at(checked, j).unwrap()
          if all_fields_required ||
            !(assessment.decision is @environment.Exact) ||
            required.contains(@schema.reference_name(field.output)) {
            prior[@schema.reference_name(field.input)] = ()
          }
        }
        required = prior
        all_fields_required = false
      }
      Filter =>
        if !all_fields_required && !(assessment.decision is @environment.Exact) {
          for j in 0..<@relation.binding_count(checked) {
            let binding = @relation.binding_at(checked, j).unwrap()
            for reference in binding.references {
              if reference.target is @relation.InputField(field) {
                required[@schema.reference_name(field)] = ()
              }
            }
          }
        }
      // An order proof can depend on keys absent from the authored sort terms.
      OrderBy | Limit =>
        if !(assessment.decision is @environment.Exact) {
          all_fields_required = true
        }
    }
    target = input
  }
  let columns = []
  if @pipeline.schema_at(pipeline, target) is Some(schema) {
    for i in 0..<@schema.field_count(schema) {
      let field = @schema.field_at(schema, i).unwrap()
      if all_fields_required ||
        required.contains(@schema.reference_name(field.name)) {
        columns.push(field.name)
      }
    }
  }
  columns
}
