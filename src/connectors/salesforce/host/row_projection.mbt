///|
#derive(Eq, Debug)
pub(all) enum SalesforceReadPreparationIssue {
  ForeignSource
  InvalidInputSchema
  UnexpectedPrefilter
  Undeclared(@catalog.DeclarationUseIssue)
}

///|
/// One exact checked source and a broad provider projection. Selection,
/// current authority, physical capacity, evidence, and capture remain pending.
struct SalesforceReadPreparation {
  requirement : @planning.QueryRequirement
  plan : @catalog.ReadProjection
}

///|
/// An integer comparison over a nonnullable admitted Number has no local
/// scalar failure. A provider can omit the comparison if its Catalog does
/// not prove filter support and the original predicate still runs locally.
fn integer_comparison(
  expression : @lower.Expression,
) -> (String, @catalog.ExactIntComparison, Int32)? {
  guard @lower.expression_body(expression)
    is @lower.Binary(operator, left, right) &&
    @lower.expression_body(left)
    is @lower.Field(_, @relation.InputField(@schema.Unqualified(name))) &&
    @lower.expression_contract(left).shape is @contract.Number &&
    !@lower.expression_contract(left).nullable &&
    @lower.expression_body(right) is @lower.Literal(value) &&
    value.value is @admitted.Number(number) else {
    return None
  }
  let threshold = number.to_int()
  if threshold.to_double() != number {
    return None
  }
  let comparison = match operator {
    @lower.Equal => @catalog.ExactIntComparison::Equal
    @lower.Less => @catalog.ExactIntComparison::Less
    @lower.LessEqual => @catalog.ExactIntComparison::LessEqual
    @lower.Greater => @catalog.ExactIntComparison::Greater
    @lower.GreaterEqual => @catalog.ExactIntComparison::GreaterEqual
    _ => return None
  }
  Some((name, comparison, threshold))
}

///|
fn checked_integer_comparisons(
  expression : @lower.Expression,
) -> Result[
  Array[(String, @catalog.ExactIntComparison, Int32)],
  @environment.PushdownResidualReason,
] {
  let comparisons = []
  let pending = [expression]
  while pending.pop() is Some(term) {
    if @lower.expression_body(term) is @lower.Many(And, terms) {
      for index = terms.length() - 1; index >= 0; index = index - 1 {
        pending.push(terms[index])
      }
    } else if integer_comparison(term) is Some(comparison) {
      comparisons.push(comparison)
    } else {
      // A false prefilter may otherwise hide an error in a later operand.
      return Err(SemanticMismatch)
    }
  }
  Ok(comparisons)
}

///|
/// Without a declared filter, the Site receives the broad plan and the
/// original checked predicate stays with Local execution.
fn salesforce_provider_projection(
  plan : @catalog.ReadProjection,
  declaration : @environment.SourcePushdown?,
  expression : @lower.Expression,
) -> @catalog.ReadProjection {
  let candidate = if @environment.source_declares_pushdown(declaration, Filter) {
    checked_integer_comparisons(expression).bind(comparisons => {
      @catalog.with_int_comparison_prefilter(plan, comparisons[:])
    })
  } else {
    Err(@environment.OperationUndeclared)
  }
  let capability : @planning.SourcePushdownCapability = {
    declaration,
    assess: requirement => {
      match requirement {
        FilterExpression(original) if physical_equal(original, expression) =>
          match candidate {
            Ok((_, decision)) => decision
            Err(reason) => Residual(reason)
          }
        _ => Residual(ImplementationUnavailable)
      }
    },
  }
  let decisions = @planning.assess_source_pushdown(
    Some(capability),
    [@planning.FilterExpression(expression)][:],
  )
  match (decisions.get(0), candidate) {
    (Some(Exact | Prefilter), Ok((projection, _))) => projection
    _ => plan
  }
}

///|
/// The checked source must be a SourceView of this Site's declaration for
/// the planned Resource and fields; otherwise nothing is prepared.
pub fn prepare_salesforce_row_projection(
  requirement : @planning.QueryRequirement,
  plan : @catalog.ReadProjection,
  connector_instance : String,
  site_declaration : @catalog.StaticDeclaration,
) -> Result[SalesforceReadPreparation, SalesforceReadPreparationIssue] {
  if @catalog.read_projection_has_prefilter(plan) {
    return Err(UnexpectedPrefilter)
  }
  let sequence = @planning.query_material_owner(
    @planning.query_requirement_material(requirement),
  )
  let query = @query.query_sequence_requirement(sequence)
  let requests = @sourcequery.query_acquisition_owner(query)
  guard @sourcequery.pipeline_request_at(
      requests,
      @sourcequery.query_acquisition_source_index(query),
    )
    is Some(@sourcequery.Direct(mode, _)) else {
    return Err(ForeignSource)
  }
  let selected = @sourcequery.mode_input(mode)
  let declaration = @sourcequery.declaration(selected)
  if declaration.connector != connector_instance ||
    declaration.resource != @catalog.read_projection_resource(plan) {
    return Err(ForeignSource)
  }
  let owner = @query.query_sequence_owner(sequence)
  guard @sourcequery.query_acquisition_input(query)
    is @pipeline.Input(input_index) &&
    @lower.preparation_input_schema(
      @lower.bound_preparation(owner),
      input_index,
    )
    is Some(schema) else {
    return Err(InvalidInputSchema)
  }
  let (_, bound) = match projection_columns(plan, schema) {
    Some(value) => value
    None => return Err(InvalidInputSchema)
  }
  if connector_instance != site_declaration.connector_id {
    return Err(ForeignSource)
  }
  match
    @catalog.check_declared_read(
      site_declaration,
      bound,
      @planning.query_requirement_source(requirement).1,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Undeclared(issue))
  }
  let pushdown = @context.program_identity_source_pushdown(
    @planning.query_requirement_program(requirement),
    @sourcequery.selected_contract(selected),
  )
  let generated = @query.query_generated_sequence(sequence)
  let filter = @sourcequery.query_acquisition_filter_index(query)
  let provider_plan = if @execution.generated_sequence_step_index_at(
      generated, 0,
    ) ==
    Some(filter) &&
    @execution.generated_sequence_step_at(generated, 0)
    is Some(@lower.RowStep(kernel)) &&
    @lower.kernel_body(kernel) is @lower.Filter(expression) {
    salesforce_provider_projection(bound, pushdown, expression)
  } else {
    bound
  }
  Ok({ requirement, plan: provider_plan, })
}

///|
pub fn salesforce_read_requirement(
  preparation : SalesforceReadPreparation,
) -> @planning.QueryRequirement {
  preparation.requirement
}

///|
pub fn salesforce_read_plan(
  preparation : SalesforceReadPreparation,
) -> @catalog.ReadProjection {
  preparation.plan
}
