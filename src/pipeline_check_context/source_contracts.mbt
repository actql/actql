///|
#derive(Eq, Debug)
pub(all) struct SourceContractLimits {
  max_work : Int32
  max_inputs : Int32
  max_references : Int32
}

///|
#derive(Eq, Debug)
pub(all) enum SourceContractIssue {
  InvalidLimits
  BudgetExceeded
  ForeignContext
}

///|
struct SourceContractRequirements {
  context : ReconciledContexts
  stages : Array[Array[@sourceviews.ResolvedInput]]
  work : Int32
  inputs : Int32
  references : Int32
}

///|
struct ProgramSourceContracts {
  identity : ProgramSourceIdentity
  requirements : SourceContractRequirements
  work : Int32
}

///|
/// Retain selected SourceView declarations, including unused inputs. This is
/// an occurrence inventory, not a mode-specific or transitive contract closure.
pub fn collect_source_contracts(
  context : ReconciledContexts,
  limits : SourceContractLimits,
) -> Result[SourceContractRequirements, SourceContractIssue] {
  if limits.max_work < 0 || limits.max_inputs < 0 || limits.max_references < 0 {
    return Err(InvalidLimits)
  }
  let count = context.wired.stages.contexts.length()
  if limits.max_work == 0 || count > limits.max_work - 1 {
    return Err(BudgetExceeded)
  }
  let mut work = 1 + count
  let mut inputs = 0
  let mut references = 0
  let stages = []
  for stage in 0..<count {
    let selected = []
    if context.sourceviews is Some(views) {
      let n = @sourceviews.pipeline_input_count(views, stage).unwrap()
      if n > limits.max_inputs - inputs || n > limits.max_work - work {
        return Err(BudgetExceeded)
      }
      work += n
      inputs += n
      for i in 0..<n {
        let input = @sourceviews.pipeline_input_source(views, stage, i).unwrap()
        let refs = @sourceviews.selected_reference_count(input)
        if refs > limits.max_references - references {
          return Err(BudgetExceeded)
        }
        references += refs
        selected.push(input)
      }
    }
    stages.push(selected)
  }
  Ok({ context, stages, work, inputs, references, })
}

///|
/// Join only at the exact input context already retained by the identity.
/// Equal Program/contract CIDs cannot substitute another admitted environment.
pub fn bind_program_source_contracts(
  identity : ProgramSourceIdentity,
  requirements : SourceContractRequirements,
  max_work : Int32,
) -> Result[ProgramSourceContracts, SourceContractIssue] {
  if max_work < 0 {
    return Err(InvalidLimits)
  }
  let context = identity.requests.inputs
  if !physical_equal(context, requirements.context) {
    return Err(ForeignContext)
  }
  if max_work == 0 {
    return Err(BudgetExceeded)
  }
  Ok({ identity, requirements, work: 1, })
}

///|
pub fn source_contract_context(
  v : SourceContractRequirements,
) -> ReconciledContexts {
  v.context
}

///|
/// Collection work only; the admitted context is not prepared again.
pub fn source_contract_usage(
  v : SourceContractRequirements,
) -> (Int32, Int32, Int32) {
  (v.work, v.inputs, v.references)
}

///|
pub fn source_contract_stage_count(v : SourceContractRequirements) -> Int32 {
  v.stages.length()
}

///|
pub fn source_contract_input_count(
  v : SourceContractRequirements,
  stage : Int32,
) -> Int32? {
  v.stages.get(stage).map(xs => xs.length())
}

///|
pub fn source_contract_input_at(
  v : SourceContractRequirements,
  stage : Int32,
  index : Int32,
) -> @sourceviews.ResolvedInput? {
  v.stages.get(stage).bind(xs => xs.get(index))
}

///|
/// Interpret a selected reference through its own admitted Catalog, never a
/// caller-supplied replacement environment. None is only an absent occurrence;
/// an unsupported body is an error, not a dependency-free leaf.
pub fn source_contract_body_at(
  v : SourceContractRequirements,
  stage : Int32,
  input : Int32,
  reference : Int32,
) -> Result[
  @environment.CatalogBodyDependencies?,
  @environment.BodyDependencyIssue,
] {
  guard source_contract_input_at(v, stage, input) is Some(selected) else {
    return Ok(None)
  }
  guard @sourceviews.selected_reference_at(selected, reference)
    is Some(selected_ref) else {
    return Ok(None)
  }
  let schemas = @environment.source_request_carriers(
    @sourceviews.catalog_owner(selected),
  )
  match
    @environment.check_catalog_body_dependencies(
      schemas,
      @environment.reference_contract(selected_ref),
    ) {
    Ok(body) => Ok(Some(body))
    Err(issue) => Err(issue)
  }
}

///|
pub fn program_source_contract_identity(
  v : ProgramSourceContracts,
) -> ProgramSourceIdentity {
  v.identity
}

///|
pub fn program_source_contract_requirements(
  v : ProgramSourceContracts,
) -> SourceContractRequirements {
  v.requirements
}

///|
/// Binding work only; neither input's prior preparation is charged here.
pub fn program_source_contract_work(v : ProgramSourceContracts) -> Int32 {
  v.work
}

///|
/// Includes lookup-facts and pushdown admissions from this identity's request checks.
/// Component admission cannot cover other fact extensions implicitly.
pub fn program_source_contract_body_at(
  v : ProgramSourceContracts,
  stage : Int32,
  input : Int32,
  reference : Int32,
) -> Result[
  @environment.CatalogBodyDependencies?,
  @environment.BodyDependencyIssue,
] {
  guard source_contract_input_at(v.requirements, stage, input) is Some(selected) else {
    return Ok(None)
  }
  guard @sourceviews.selected_reference_at(selected, reference)
    is Some(selected_ref) else {
    return Ok(None)
  }
  let envelope = @environment.reference_contract(selected_ref)
  let kind = @environment.contract_role(envelope)
  if kind != "carrier_facts" && kind != "pushdown" {
    return source_contract_body_at(v.requirements, stage, input, reference)
  }
  let requests = v.identity.requests
  if kind == "pushdown" {
    guard requests.pushdowns is Some(pushdowns) else {
      return Err(@environment.MissingBodyAdmission)
    }
    return match
      @environment.check_pushdown_body_dependencies(pushdowns, envelope) {
      Ok(body) => Ok(Some(body))
      Err(issue) => Err(issue)
    }
  }
  guard requests.facts is Some(facts) else {
    return Err(@environment.MissingBodyAdmission)
  }
  let view = @sourceviews.selected_contract(selected)
  let carrier = @environment.source_view_carrier(
    @environment.source_request_carriers(@sourceviews.catalog_owner(selected)),
    @environment.source_request_member(view),
  ).unwrap()
  let body = if @environment.source_view_relation_scores(carrier) is Some(_) {
    @environment.check_relation_score_body_dependencies(
      @sourceviews.catalog_owner(selected),
      view,
      facts,
      envelope,
    )
  } else if @environment.source_view_relation_keys(carrier) is Some(_) {
    @environment.check_relation_key_body_dependencies(
      @sourceviews.catalog_owner(selected),
      view,
      facts,
      envelope,
    )
  } else if @environment.source_request_file_listing(view) is Some(_) {
    @environment.check_listing_body_dependencies(
      @sourceviews.catalog_owner(selected),
      view,
      facts,
      envelope,
    )
  } else if @environment.source_request_file_content(view) is Some(_) {
    @environment.check_content_body_dependencies(
      @sourceviews.catalog_owner(selected),
      view,
      facts,
      envelope,
    )
  } else {
    @environment.check_lookup_body_dependencies(facts, envelope)
  }
  match body {
    Ok(body) => Ok(Some(body))
    Err(issue) => Err(issue)
  }
}
