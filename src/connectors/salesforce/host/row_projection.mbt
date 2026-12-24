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
fn salesforce_integer_prefilter(
  plan : @catalog.ReadProjection,
  expression : @lower.Expression,
) -> Result[
  (@catalog.ReadProjection, @environment.PushdownDecision),
  @environment.PushdownResidualReason,
] {
  checked_integer_comparisons(expression).bind(comparisons => {
    @catalog.with_int_comparison_prefilter(plan, comparisons[:])
  })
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
    salesforce_integer_prefilter(plan, expression)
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
fn projection_columns(
  plan : @catalog.ReadProjection,
  schema : @schema.Schema,
) -> @catalog.ReadProjection? {
  projection_selected_columns(plan, @schema.field_count(schema), index => {
    @schema.field_at(schema, index).map(field => {
      (@schema.field_reference_name(field), @schema.field_contract(field))
    })
  })
}

///|
fn projection_selected_columns(
  plan : @catalog.ReadProjection,
  width : Int32,
  field_at : (Int32) -> (String, @contract.Contract)?,
) -> @catalog.ReadProjection? {
  let names = @catalog.read_projection_fields(plan)
  if width != names.length() {
    return None
  }
  let indices : Map[String, Int32] = Map([])
  for source_column in 0..<names.length() {
    let name = names[source_column]
    if indices.contains(name) {
      return None
    }
    indices[name] = source_column
  }
  let contracts : Array[@contract.Contract?] = Array::make(names.length(), None)
  for output_column in 0..<names.length() {
    guard field_at(output_column) is Some((name, contract)) &&
      indices.get(name) is Some(source_column) else {
      return None
    }
    if contracts[source_column] is Some(_) {
      return None
    }
    contracts[source_column] = Some(contract)
  }
  let exact = []
  for contract in contracts {
    match contract {
      Some(value) => exact.push(value)
      None => return None
    }
  }
  @catalog.bind_read_projection_contracts(plan, exact)
}

///|
fn bind_salesforce_checked_projection(
  plan : @catalog.ReadProjection,
  schema : @schema.Schema,
  connector_instance : String,
  site_declaration : @catalog.StaticDeclaration,
  source_view_cid : String,
) -> Result[@catalog.ReadProjection, SalesforceReadPreparationIssue] {
  guard projection_columns(plan, schema) is Some(bound) else {
    return Err(InvalidInputSchema)
  }
  if connector_instance != site_declaration.connector_id {
    return Err(ForeignSource)
  }
  check_salesforce_bound_projection(site_declaration, bound, source_view_cid)
}

///|
fn check_salesforce_bound_projection(
  declaration : @catalog.StaticDeclaration,
  bound : @catalog.ReadProjection,
  source_view_cid : String,
) -> Result[@catalog.ReadProjection, SalesforceReadPreparationIssue] {
  @catalog.check_declared_read(declaration, bound, source_view_cid)
  .map(_ => bound)
  .map_err(issue => Undeclared(issue))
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
  let bound = match
    bind_salesforce_checked_projection(
      plan,
      schema,
      connector_instance,
      site_declaration,
      @planning.query_requirement_source(requirement).1,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let generated = @query.query_generated_sequence(sequence)
  let filter = @sourcequery.query_acquisition_filter_index(query)
  let provider_plan = if @execution.generated_sequence_step_index_at(
      generated, 0,
    ) ==
    Some(filter) &&
    @execution.generated_sequence_step_at(generated, 0)
    is Some(@lower.RowStep(kernel)) &&
    @lower.kernel_body(kernel) is @lower.Filter(expression) {
    salesforce_provider_projection(
      bound,
      @planning.query_requirement_source_pushdown(requirement),
      expression,
    )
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

///|
/// Compare the live Describe to the adopted declaration before lending SOQL.
fn project_installed_salesforce_source_read(
  original : InstalledSalesforceDeclaration,
  selection : @local.InstalledHttpSourceReadSelection,
  reply : @local.InstalledHttpSourceAcceptedReply,
  api_version : String,
  describe_limits : @catalog.DescribeLimits,
  max_soql_bytes : Int32,
) -> Result[@list.ListSpec[Unit], InstalledSalesforceIssue] {
  project_installed_salesforce_describe_body(
    original,
    selection,
    reply.body(),
    describe_limits,
    max_soql_bytes,
  ).bind(plan => {
    match @catalog.salesforce_declared_query_page(plan, api_version) {
      Some(page) => Ok(page)
      None => Err(InvalidInput)
    }
  })
}

///|
fn project_installed_salesforce_describe_body(
  original : InstalledSalesforceDeclaration,
  selection : @local.InstalledHttpSourceReadSelection,
  body : Bytes,
  describe_limits : @catalog.DescribeLimits,
  max_soql_bytes : Int32,
) -> Result[@catalog.ReadProjection, InstalledSalesforceIssue] {
  guard selection.source_identity() is Some((source_ref, source_view_cid)) &&
    selection.target_resource() is Some(resource) &&
    selection.columns() is Some(columns) &&
    original.declaration.views.any(view => {
      view.source_ref == source_ref &&
      view.resource == resource &&
      view.view_cid == source_view_cid
    }) else {
    return Err(UndeclaredSource)
  }
  prepare_salesforce_declared_page_projection(
    original.declaration,
    (resource, source_view_cid),
    columns,
    index => selection.column_contract(index),
    body,
    describe_limits,
    max_soql_bytes,
  ).map(checked => {
    match selection.leading_row_filter() {
      Some(filter) =>
        salesforce_provider_projection(
          checked,
          filter.declaration,
          filter.expression,
        )
      None => checked
    }
  })
}

///|
fn prepare_salesforce_declared_page_projection(
  declaration : @catalog.StaticDeclaration,
  target : (String, String),
  columns : Array[String],
  contract_at : (Int32) -> @contract.Contract?,
  live_describe : Bytes,
  describe_limits : @catalog.DescribeLimits,
  max_soql_bytes : Int32,
) -> Result[@catalog.ReadProjection, InstalledSalesforceIssue] {
  guard !columns.is_empty() else { return Err(Projection(EmptyProjection)) }
  let (resource, source_view_cid) = target
  let provider_columns = columns.copy()
  if !columns.contains("Id") {
    provider_columns.push("Id")
  }
  let plan = match
    @catalog.prepare_adopted_read_projection(
      declaration, resource, provider_columns, live_describe, describe_limits, max_soql_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Projection(issue))
  }
  guard projection_selected_columns(plan, provider_columns.length(), index => {
      let contract = if index < columns.length() {
        contract_at(index)
      } else {
        @catalog.read_projection_field_contract(plan, index)
      }
      contract.map(value => (provider_columns[index], value))
    })
    is Some(bound) else {
    return Err(Preparation(InvalidInputSchema))
  }
  check_salesforce_bound_projection(declaration, bound, source_view_cid).map_err(issue => {
      Preparation(issue)
    },
  )
}
