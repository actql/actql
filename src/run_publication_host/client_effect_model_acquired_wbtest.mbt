///|
// The original Model owner supplies its retained Scope and composed inputs.
// No CID-only Source reconstruction, second request/Model, or contribution
// upgrade is accepted. The caller backs these bounded metadata constructors.
fn issue_single_model_client_effect_acquired_evidence(
  compiled : ClientCompiledRun,
  call_scope : ClientInferCallScope,
  model : @publication.CapturedEffectDependencyBody,
  sources : ClientInferComposedSources,
  retention : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  imports~ : ClientEffectImportedEvidence? = None,
  saved_scope~ : ClientInferSavedCallScope? = None,
  before_body~ : ((String, @encode.EncodingConstructionGeometry) -> Bool)? = None,
) -> Result[
  ClientEffectModelAcquiredEvidence,
  ClientEffectAcquiredEvidenceIssue,
] {
  issue_original_model_acquisition(
    compiled,
    call_scope,
    model,
    Some(model).iter(),
    sources,
    retention,
    max_bytes,
    max_nodes,
    max_depth,
    imports,
    saved_scope,
    before_body,
  )
}

///|
// Semantic refusal over the existing explicit Scope fixture. This does not
// establish Source/Model execution, capacity, Store custody or ordinary CLI.
test "Model acquired closure refuses foreign originals and missing acquisition provenance" {
  let (compiled, scope, model) = model_local_invocation_fixture()
  let occurrence = scope.plan.occurrence
  let sources : ClientInferComposedSources = {
    occurrence,
    inputs: [],
    ports: [],
    observation_ports: [],
    keyed: None,
  }
  let (foreign, foreign_scope, _) = model_local_invocation_fixture()
  assert_true(
    issue_single_model_client_effect_acquired_evidence(
      foreign,
      scope,
      model,
      sources,
      compiled.plan,
      10000,
      1000,
      20,
    )
    is Err(Invocation(ForeignCapturedInput)),
  )
  assert_true(
    issue_single_model_client_effect_acquired_evidence(
      compiled,
      scope,
      model,
      { ..sources, occurrence: foreign_scope.plan.occurrence, },
      compiled.plan,
      10000,
      1000,
      20,
    )
    is Err(Invocation(ForeignCapturedInput)),
  )
  // A Model Invocation alone cannot invent an acquisition scope. This fixture
  // has no original captures; the whole acquired entrance must stay closed.
  assert_true(
    issue_single_model_client_effect_acquired_evidence(
      compiled,
      scope,
      model,
      sources,
      compiled.plan,
      10000,
      1000,
      20,
    )
    is Err(Relation(WrongScope)),
  )
}
