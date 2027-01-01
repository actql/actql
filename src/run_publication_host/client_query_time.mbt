///|
priv enum ClientQueryTimeOwner {
  Query(PreparedClientProgram)
  Effect(PreparedClientEffectComputation)
}

///|
/// A fresh invocation's preparation DATA. The trusted Host samples before
/// dependent acquisition; this retains its exact checked owner and request.
/// Neither the sample nor this value grants a physical dispatch or COMMIT.
struct ClientQueryTimePreparation {
  owner : ClientQueryTimeOwner
  request : ClientRequestIdentity
  created_at : String
  sample : @values.CheckedValue
  mut _observed_query_compilation : ClientCompiledRun?
  mut definition : @publication.PublicationContract?
  mut context : @publication.QueryEvaluationTime?
}

///|
pub(all) enum ClientQueryTimeIssue {
  InvalidSample
  ForeignPreparation
  ForeignRequest
  ForeignRun
  RunBinding(@publication.RunProgramBindingIssue)
  Requirement(@lower.QueryTimeRequirementIssue)
  WorkLimit
  MissingTask
}

///|
let client_query_time_inspection_limit : Int32 = 100000

///|
/// Read the complete original checked graph, including lazy expressions.
/// The same remaining inspection budget crosses every task boundary.
pub fn prepared_client_requires_query_time(
  owner : PreparedClientProgram,
  max_work~ : Int32 = client_query_time_inspection_limit,
  max_expressions_per_task~ : Int32 = client_query_time_inspection_limit,
) -> Result[Bool, ClientQueryTimeIssue] {
  if max_work < 0 || max_expressions_per_task < 0 {
    return Err(WorkLimit)
  }
  let count = @strategy.graph_task_count(owner.graph)
  let mut remaining = max_work
  let mut required = false
  for task in 0..<count {
    if remaining == 0 {
      return Err(WorkLimit)
    }
    remaining -= 1
    guard @strategy.graph_task_owner(owner.graph, task) is Some(prepared) else {
      return Err(MissingTask)
    }
    let (needed, spent) = match
      @lower.bound_prepared_query_time_requirement_usage(
        prepared,
        max_work=remaining,
        max_expressions=max_expressions_per_task,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Requirement(issue))
    }
    if spent < 0 || spent > remaining {
      return Err(WorkLimit)
    }
    remaining -= spent
    required = required || needed
  }
  Ok(required)
}

///|
pub fn prepared_client_effect_requires_query_time(
  owner : PreparedClientEffectComputation,
  max_work : Int32,
  max_expressions_per_task : Int32,
) -> Result[Bool, ClientQueryTimeIssue] {
  prepared_client_requires_query_time(
    client_effect_program_view(owner),
    max_work~,
    max_expressions_per_task~,
  )
}

///|
fn prepare_client_query_time_sample(
  owner : ClientQueryTimeOwner,
  request : ClientRequestIdentity,
  created_at : String,
) -> Result[ClientQueryTimePreparation, ClientQueryTimeIssue] {
  let identity = match owner {
    Query(original) => prepared_client_identity(original)
    Effect(original) => {
      if request.caller_input_intent_cid !=
        client_effect_original_input_intent_cid(original) {
        return Err(ForeignRequest)
      }
      prepared_client_effect_identity(original)
    }
  }
  if identity.program_definition_cid != request.program_definition_cid ||
    identity.parameter_values_cid != request.parameter_values_cid {
    return Err(ForeignRequest)
  }
  guard @values.checked_timestamp_value(
      created_at,
      @contract.primitive(@contract.TimestampType, nullable=false),
    )
    is Some(sample) else {
    return Err(InvalidSample)
  }
  Ok({
    owner,
    request,
    created_at,
    sample,
    _observed_query_compilation: None,
    definition: None,
    context: None,
  })
}

///|
pub fn prepare_client_query_time(
  owner : PreparedClientProgram,
  request : ClientRequestIdentity,
  created_at : String,
) -> Result[ClientQueryTimePreparation, ClientQueryTimeIssue] {
  prepare_client_query_time_sample(Query(owner), request, created_at)
}

///|
pub fn prepare_client_effect_query_time(
  owner : PreparedClientEffectComputation,
  request : ClientRequestIdentity,
  created_at : String,
) -> Result[ClientQueryTimePreparation, ClientQueryTimeIssue] {
  prepare_client_query_time_sample(Effect(owner), request, created_at)
}

///|
/// This is the original preparation value, not a new clock read. The Run
/// issuer must use it unchanged; final binding below rejects substitution.
pub fn client_query_time_preparation_created_at(
  preparation : ClientQueryTimePreparation,
) -> String {
  preparation.created_at
}

///|
pub fn client_query_time_preparation_context(
  preparation : ClientQueryTimePreparation,
) -> @publication.QueryEvaluationTime? {
  preparation.context
}

///|
/// Read an already bound invocation for the exact original handoff. Its
/// admission and Definition were checked when this context was constructed;
/// this lookup neither revalidates the Definition nor binds a new Run/sample.
pub fn client_query_time_preparation_context_for_run(
  preparation : ClientQueryTimePreparation,
  owner : PreparedClientProgram,
  compilation : ClientCompiledRun,
  definition : @publication.PublicationContract,
  request : ClientRequestIdentity,
) -> Result[@publication.QueryEvaluationTime, ClientQueryTimeIssue] {
  guard preparation.owner is Query(original) &&
    physical_equal(original, owner) &&
    client_compiled_run_matches(compilation, owner) else {
    return Err(ForeignPreparation)
  }
  if !physical_equal(preparation.request, request) {
    return Err(ForeignRequest)
  }
  guard preparation.definition is Some(bound_definition) &&
    physical_equal(bound_definition, definition) &&
    preparation.context is Some(original) &&
    @publication.query_evaluation_time_matches(
      original,
      compilation.admission,
      definition,
    ) else {
    return Err(ForeignRun)
  }
  Ok(original)
}

///|
/// Return the first bound invocation, not another admission from its artifact.
/// The caller already owns this immutable preparation; visibility is no grant.
pub fn client_query_time_preparation_invocation(
  preparation : ClientQueryTimePreparation,
  owner : PreparedClientProgram,
) -> (
  ClientQueryTimePreparation,
  ClientRequestIdentity,
  ClientCompiledRun,
  @publication.PublicationContract,
)? {
  guard preparation._observed_query_compilation is Some(compiled) &&
    preparation.definition is Some(definition) &&
    client_query_time_preparation_context_for_run(
      preparation,
      owner,
      compiled,
      definition,
      preparation.request,
    )
    is Ok(_) else {
    return None
  }
  Some((preparation, preparation.request, compiled, definition))
}

///|
fn check_client_query_time_request(
  preparation : ClientQueryTimePreparation,
  request : ClientRequestIdentity,
  definition : @publication.PublicationContract,
) -> Result[Unit, ClientQueryTimeIssue] {
  if !physical_equal(preparation.request, request) {
    return Err(ForeignRequest)
  }
  guard @publication.run_definition_lifetime(definition) is Some((created, _)) &&
    created == preparation.created_at else {
    return Err(ForeignRun)
  }
  if preparation.definition is Some(original) &&
    !physical_equal(original, definition) {
    return Err(ForeignRun)
  }
  Ok(())
}

///|
/// Once the caller has checked its admitted original, both paths use that
/// admission and saved Definition to bind the same kind of clock context.
fn bind_client_query_time_context(
  preparation : ClientQueryTimePreparation,
  admission : @publication.RunPublicationAdmission,
  definition : @publication.PublicationContract,
) -> Result[@publication.QueryEvaluationTime, ClientQueryTimeIssue] {
  if preparation.context is Some(original) {
    if @publication.query_evaluation_time_matches(
        original, admission, definition,
      ) {
      return Ok(original)
    }
    return Err(ForeignRun)
  }
  let (identity, semantics, environment) = match preparation.owner {
    Query(owner) =>
      (
        prepared_client_identity(owner),
        prepared_client_program_semantics_cid(owner),
        prepared_client_check_environment_cid(owner),
      )
    Effect(owner) =>
      (
        prepared_client_effect_identity(owner),
        prepared_client_effect_computation_semantics_cid(owner),
        prepared_client_effect_computation_environment_cid(owner),
      )
  }
  @publication.bind_query_evaluation_time(
    admission,
    definition,
    identity.program_definition_cid,
    semantics,
    environment,
  )
  .map_err(issue => ClientQueryTimeIssue::RunBinding(issue))
  .map(time => {
    preparation.definition = Some(definition)
    preparation.context = Some(time)
    time
  })
}

///|
pub fn bind_client_query_evaluation_time(
  preparation : ClientQueryTimePreparation,
  owner : PreparedClientProgram,
  compilation : ClientCompiledRun,
  definition : @publication.PublicationContract,
  request : ClientRequestIdentity,
) -> Result[@publication.QueryEvaluationTime, ClientQueryTimeIssue] {
  guard preparation.owner is Query(original) &&
    physical_equal(original, owner) &&
    client_compiled_run_matches(compilation, owner) else {
    return Err(ForeignPreparation)
  }
  match check_client_query_time_request(preparation, request, definition) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if check_client_compiled_run_definition(compilation, definition) is Err(_) {
    return Err(ForeignRun)
  }
  bind_client_query_time_context(preparation, compilation.admission, definition).map(time => {
      if preparation._observed_query_compilation is None {
        preparation._observed_query_compilation = Some(compilation)
      }
      time
    },
  )
}

///|
pub fn bind_client_effect_query_evaluation_time(
  preparation : ClientQueryTimePreparation,
  owner : PreparedClientEffectComputation,
  allowed : ClientEffectAllowedRun,
  definition : @publication.PublicationContract,
  request : ClientRequestIdentity,
) -> Result[@publication.QueryEvaluationTime, ClientQueryTimeIssue] {
  guard preparation.owner is Effect(original) && physical_equal(original, owner) else {
    return Err(ForeignPreparation)
  }
  match check_client_query_time_request(preparation, request, definition) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if bind_client_effect_compiled_run(owner, allowed, definition) is Err(_) {
    return Err(ForeignRun)
  }
  bind_client_query_time_context(preparation, allowed.admission, definition)
}

///|
/// Reopening uses the saved admitted definition, never a replacement sample.
fn restore_client_query_time_context(
  owner : ClientQueryTimeOwner,
  admission : @publication.RunPublicationAdmission,
  definition : @publication.PublicationContract,
  request : ClientRequestIdentity,
) -> Result[ClientQueryTimePreparation, ClientQueryTimeIssue] {
  guard @publication.run_definition_lifetime(definition) is Some((created, _)) else {
    return Err(ForeignRun)
  }
  let preparation = match
    prepare_client_query_time_sample(owner, request, created) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  bind_client_query_time_context(preparation, admission, definition).map(_ =>
    preparation)
}

///|
pub fn restore_client_effect_query_time_preparation(
  owner : PreparedClientEffectComputation,
  allowed : ClientEffectAllowedRun,
  definition : @publication.PublicationContract,
  request : ClientRequestIdentity,
) -> Result[ClientQueryTimePreparation, ClientQueryTimeIssue] {
  if bind_client_effect_compiled_run(owner, allowed, definition) is Err(_) {
    return Err(ForeignRun)
  }
  restore_client_query_time_context(
    Effect(owner),
    allowed.admission,
    definition,
    request,
  )
}

///|
pub fn restore_client_query_time_preparation(
  owner : PreparedClientProgram,
  compilation : ClientCompiledRun,
  definition : @publication.PublicationContract,
  request : ClientRequestIdentity,
) -> Result[ClientQueryTimePreparation, ClientQueryTimeIssue] {
  if !client_compiled_run_matches(compilation, owner) ||
    check_client_compiled_run_definition(compilation, definition) is Err(_) {
    return Err(ForeignRun)
  }
  restore_client_query_time_context(
    Query(owner),
    compilation.admission,
    definition,
    request,
  ).map(preparation => {
    preparation._observed_query_compilation = Some(compilation)
    preparation
  })
}

///|
fn client_query_time_acquisition_context(
  preparation : ClientQueryTimePreparation,
  request : ClientRequestIdentity,
) -> @publication.QueryEvaluationTime? {
  guard physical_equal(preparation.request, request) &&
    preparation.definition is Some(definition) &&
    preparation.context is Some(context) &&
    physical_equal(
      @publication.query_evaluation_time_definition(context),
      definition,
    ) &&
    @publication.query_evaluation_time_value(context).value
    is @values.Timestamp(actual) &&
    preparation.sample.value is @values.Timestamp(expected) &&
    actual == expected else {
    return None
  }
  Some(context)
}

///|
fn prepare_client_acquisition_at_query_time(
  prepared : PreparedClientProgram,
  stage : Int32,
  source_index : Int32,
  context : @publication.QueryEvaluationTime,
) -> Result[@acquisition.QueryAcquisition, ClientAcquisitionIssue] {
  let identity = @checked.source_identity(
    @strategy.graph_program(prepared.graph),
  )
  guard @context.program_identity_stage_at(identity, stage) is Some(_) else {
    return Err(MissingStage)
  }
  guard @context.program_identity_stage_requests(identity, stage)
    is Some(requests) else {
    return Err(MissingRequests)
  }
  @acquisition.derive_query_acquisition_with_query_time(
    requests, source_index, 1000000, context,
  ).map_err(issue => UnsupportedAcquisition(issue))
}

///|
/// Bind physical predicate preparation only after the exact checked request
/// and Run have sealed the original sample. No caller Timestamp is accepted.
pub fn prepare_client_query_acquisition_at_query_time(
  prepared : PreparedClientProgram,
  stage : Int32,
  source_index : Int32,
  preparation : ClientQueryTimePreparation,
  request : ClientRequestIdentity,
) -> Result[@acquisition.QueryAcquisition, ClientAcquisitionIssue] {
  guard preparation.owner is Query(original) &&
    physical_equal(original, prepared) &&
    client_query_time_acquisition_context(preparation, request) is Some(context) else {
    return Err(UnsupportedAcquisition(@acquisition.UnboundRequest))
  }
  prepare_client_acquisition_at_query_time(
    prepared, stage, source_index, context,
  )
}

///|
pub fn prepare_client_effect_query_acquisition_at_query_time(
  prepared : PreparedClientEffectComputation,
  stage : Int32,
  source_index : Int32,
  preparation : ClientQueryTimePreparation,
  request : ClientRequestIdentity,
) -> Result[@acquisition.QueryAcquisition, ClientAcquisitionIssue] {
  guard preparation.owner is Effect(original) &&
    physical_equal(original, prepared) &&
    client_query_time_acquisition_context(preparation, request) is Some(context) else {
    return Err(UnsupportedAcquisition(@acquisition.UnboundRequest))
  }
  prepare_client_acquisition_at_query_time(
    client_effect_program_view(prepared),
    stage,
    source_index,
    context,
  )
}

///|
/// Same prepared Program/occurrence and original invocation context. This
/// reads completed immutable binding DATA; it issues no current/Run permission.
pub fn client_query_requirement_matches_original_query_time(
  prepared : PreparedClientProgram,
  stage : Int32,
  source_index : Int32,
  requirement : @planning.QueryRequirement,
  selected : (ClientQueryTimePreparation, ClientRequestIdentity)?,
) -> Bool {
  if !client_query_requirement_matches_program(
      prepared, stage, source_index, requirement,
    ) {
    return false
  }
  let acquisition = @query.query_sequence_requirement(
    @planning.query_material_owner(
      @planning.query_requirement_material(requirement),
    ),
  )
  match selected {
    None => @acquisition.query_acquisition_query_time(acquisition) is None
    Some((original, request)) => {
      guard original.owner is Query(owner) &&
        physical_equal(owner, prepared) &&
        client_query_time_acquisition_context(original, request)
        is Some(context) &&
        @acquisition.query_acquisition_query_time(acquisition) is Some(captured) else {
        return false
      }
      physical_equal(context, captured)
    }
  }
}
