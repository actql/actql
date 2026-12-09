///|
/// Continuation of the selected Store/read service's admitted-original
/// validation. This is not a preparation Ledger grant or a numeric heap bound.
priv enum ClientStorePublicationValidationState {
  Chain(@publication.ComputationEvidenceCheck)
  Commit(@publication.PublicationCommitPreparation)
}

///|
struct ClientStorePublicationValidation {
  mut state : ClientStorePublicationValidationState?
}

///|
pub(all) enum ClientStorePublicationValidationIssue {
  InvalidOriginal
  Closed
  Chain(@publication.RunEvidenceChainIssue)
  Commit(@publication.PublicationCommitIssue)
}

///|
pub fn client_store_begin_original_chain_validation(
  definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  definitions : Array[@publication.PublicationContract],
  artifacts : Array[@publication.PublicationContract],
  manifest : @publication.PublicationContract,
  receipt : @publication.PublicationContract,
  captured_run : @publication.PublicationContract,
) -> Result[
  ClientStorePublicationValidation,
  ClientStorePublicationValidationIssue,
] {
  guard @publication.prepare_original_effect_free_chain_validation(
      definition, invocation, definitions, artifacts, manifest, receipt, captured_run,
    )
    is Some(plan) else {
    return Err(InvalidOriginal)
  }
  guard @publication.start_planned_chain_validation(plan) is Some(checker) else {
    @publication.cancel_publication_validation_plan(plan)
    return Err(InvalidOriginal)
  }
  Ok({ state: Some(Chain(checker)), })
}

///|
#export_name("clientStoreBeginOriginalCommitValidation")
pub fn client_store_begin_original_commit_validation(
  definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  definitions : FixedArray[@publication.PublicationContract],
  artifacts : FixedArray[@publication.PublicationContract],
  derivations : FixedArray[@publication.PublicationContract],
  orderings : FixedArray[@publication.PublicationContract],
  retentions : FixedArray[@publication.PublicationContract],
  bindings : FixedArray[@publication.PublicationContract],
  manifest : @publication.PublicationContract,
  receipt : @publication.PublicationContract,
  captured_run : @publication.PublicationContract,
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  index : @publication.PublicationContract,
) -> Result[
  ClientStorePublicationValidation,
  ClientStorePublicationValidationIssue,
] {
  guard @publication.prepare_fixed_original_effect_free_commit_validation(
      definition, invocation, definitions, artifacts, derivations, orderings, retentions,
      bindings, manifest, receipt, captured_run, request, attempt, index,
    )
    is Some(plan) else {
    return Err(InvalidOriginal)
  }
  start_store_commit_validation(plan)
}

///|
#export_name("clientStoreBeginNodeRetainedCommitValidation")
pub fn client_store_begin_node_retained_commit_validation(
  first : @publication_host.ClientLocalNodeValuesFirstWrite,
  retained : @publication.CapturedRunIssuancePreparation,
  definition : @publication.PublicationContract,
  invocation : @publication.PublicationContract,
  definitions : FixedArray[@publication.PublicationContract],
  artifacts : FixedArray[@publication.PublicationContract],
  derivations : FixedArray[@publication.PublicationContract],
  orderings : FixedArray[@publication.PublicationContract],
  retentions : FixedArray[@publication.PublicationContract],
  bindings : FixedArray[@publication.PublicationContract],
  manifest : @publication.PublicationContract,
  receipt : @publication.PublicationContract,
  captured_run : @publication.PublicationContract,
  request : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  index : @publication.PublicationContract,
) -> Result[
  ClientStorePublicationValidation,
  ClientStorePublicationValidationIssue,
] {
  guard @publication.captured_content_generation_count(captured_run) is Some(1) ||
    @publication_host.client_model_definition_is_original(first, definition) else {
    return Err(InvalidOriginal)
  }
  let plan = @publication.prepare_fixed_original_effect_free_commit_validation(
    definition,
    invocation,
    definitions,
    artifacts,
    derivations,
    orderings,
    retentions,
    bindings,
    manifest,
    receipt,
    captured_run,
    request,
    attempt,
    index,
    retained=Some(retained),
  )
  guard plan is Some(original) else { return Err(InvalidOriginal) }
  guard @publication.publication_validation_plan_reuses_capture(original)
    is Some(true) else {
    @publication.cancel_publication_validation_plan(original)
    return Err(InvalidOriginal)
  }
  start_store_commit_validation(original)
}

///|
fn start_store_commit_validation(
  plan : @publication.PublicationValidationPlan,
) -> Result[
  ClientStorePublicationValidation,
  ClientStorePublicationValidationIssue,
] {
  guard @publication.start_planned_commit_validation(plan) is Some(checker) else {
    @publication.cancel_publication_validation_plan(plan)
    return Err(InvalidOriginal)
  }
  Ok({ state: Some(Commit(checker)), })
}

///|
#export_name("clientStoreAdvanceOriginalValidation")
pub fn client_store_advance_original_validation(
  value : ClientStorePublicationValidation,
  quantum : Int32,
) -> Result[(Bool, Int32), ClientStorePublicationValidationIssue] {
  match value.state {
    None => Err(Closed)
    Some(Chain(checker)) =>
      checker.advance(quantum).map_err(issue => Chain(issue))
    Some(Commit(checker)) =>
      checker.advance(quantum).map_err(issue => Commit(issue))
  }
}

///|
#export_name("clientStoreFinishOriginalValidation")
pub fn client_store_finish_original_validation(
  value : ClientStorePublicationValidation,
) -> Result[Unit, ClientStorePublicationValidationIssue] {
  match value.state {
    None => Err(Closed)
    Some(Chain(checker)) => checker.finish().map_err(issue => Chain(issue))
    Some(Commit(checker)) => checker.finish().map_err(issue => Commit(issue))
  }
}

///|
#export_name("clientStoreCancelOriginalValidation")
pub fn client_store_cancel_original_validation(
  value : ClientStorePublicationValidation,
) -> Unit {
  match value.state {
    None => ()
    Some(Chain(checker)) => checker.cancel()
    Some(Commit(checker)) => checker.cancel()
  }
  value.state = None
}

///|
#export_name("clientStoreBeginOriginalChainValidation")
pub fn client_store_begin_original_chain_validation__js(
  js_arg_0 : @publication.PublicationContract,
  js_arg_1 : @publication.PublicationContract,
  js_arg_2 : FixedArray[@publication.PublicationContract],
  js_arg_3 : FixedArray[@publication.PublicationContract],
  js_arg_4 : @publication.PublicationContract,
  js_arg_5 : @publication.PublicationContract,
  js_arg_6 : @publication.PublicationContract,
) -> Result[
  ClientStorePublicationValidation,
  ClientStorePublicationValidationIssue,
] {
  let js_boundary_export_result = client_store_begin_original_chain_validation(
    js_arg_0,
    js_arg_1,
    Array::from_fixed_array(js_arg_2),
    Array::from_fixed_array(js_arg_3),
    js_arg_4,
    js_arg_5,
    js_arg_6,
  )
  js_boundary_export_result
}
