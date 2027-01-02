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
  saved_scope~ : ClientInferSavedCallScope? = None,
  before_body~ : ((
    String,
    @encode.EncodingConstructionGeometry,
    ClientEffectDependencyKeySource,
  ) -> Bool)? = None,
) -> Result[
  ClientEffectModelAcquiredEvidence,
  ClientEffectAcquiredEvidenceIssue,
] {
  guard same_model_test_saved_scope(call_scope.saved_origin, saved_scope) else {
    return Err(Invocation(ForeignCapturedInput))
  }
  issue_single_model_member_for_test(
    compiled,
    { scope: call_scope, sources: Some(sources), inputs: Captured(None), },
    model,
    retention,
    max_bytes,
    max_nodes,
    max_depth,
    before_body,
  )
}

///|
fn same_model_test_saved_scope(
  original : ClientInferSavedCallScope?,
  current : ClientInferSavedCallScope?,
) -> Bool {
  match (original, current) {
    (None, None) => true
    (Some(left), Some(right)) => physical_equal(left, right)
    _ => false
  }
}

///|
fn issue_single_model_member_for_test(
  compiled : ClientCompiledRun,
  original : ClientEffectModelUnitMemberInput,
  model : @publication.CapturedEffectDependencyBody,
  retention : @publication.PublicationContract,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  before_body : ((
    String,
    @encode.EncodingConstructionGeometry,
    ClientEffectDependencyKeySource,
  ) -> Bool)?,
) -> Result[
  ClientEffectModelAcquiredEvidence,
  ClientEffectAcquiredEvidenceIssue,
] {
  prepare_client_effect_model_unit_observations(
    compiled,
    original.scope,
    [(original.scope, model)],
    max_nodes,
  )
  .map_err(issue => ClientEffectAcquiredEvidenceIssue::Invocation(issue))
  .bind(unit => {
    issue_effect_model_unit_acquisition(
      unit,
      [original],
      retention,
      max_bytes,
      max_nodes,
      max_depth,
      before_body,
    ).bind(group => {
      match group.for_scope(original.scope) {
        Some(value) => Ok(value)
        None => Err(Invocation(ForeignCapturedInput))
      }
    })
  })
}

///|
// Semantic refusal over the existing explicit Scope fixture. This does not
// establish Source/Model execution, capacity, Store custody or ordinary CLI.
test "Model acquired closure refuses foreign originals and missing acquisition provenance" {
  let (compiled, scope, model) = model_local_invocation_fixture()
  let occurrence = scope.plan.occurrence
  let graph = occurrence.owner.graph
  assert_true(@strategy.graph_source_free_inputs_complete(graph))
  // Take the source-free path's checked originals with no physical reads.
  // Still present a composed claim to test that it cannot invent acquisition.
  let bound = @strategy_view.bind_source_decisions(graph, [], [], 1000000).unwrap()
  let sources : ClientInferComposedSources = {
    occurrence,
    decisions: bound.bound_source_decisions().unwrap(),
    inputs: Map([]),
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
