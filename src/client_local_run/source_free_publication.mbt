///|
/// Issue the existing formal no-external-source invocation from the original
/// Plan/Policy and accepted start. This is not a publisher or Store grant.
pub fn issue_local_source_free_invocation(
  host : LocalComputeHost,
  start : LocalComputeStart,
  account : @authorization.AdmittedAccountConfiguration,
) -> Result[LocalRunInvocation, LocalResultPublicationIssue] {
  if !physical_equal(host, start.host) {
    return Err(ForeignCompute)
  }
  if !local_publication_current(host, account) {
    return Err(AuthorizationMismatch)
  }
  let limits = local_run_material_limits()
  let (observation, invocation) = match
    @host.issue_client_compiled_local_values_invocation(
      host.plan.compiled,
      host.plan.definition,
      limits.max_evidence_bytes,
      limits.max_evidence_nodes,
      limits.max_evidence_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Invocation(issue))
  }
  guard @host.client_compiled_run_source_free_result_policy_body(
      host.plan.compiled,
    )
    is Some(policy) else {
    return Err(MissingFacts)
  }
  Ok({
    host,
    start,
    observation,
    invocation,
    data_policy_cid: @publication.captured_effect_dependency_body_cid(policy),
  })
}

///|
fn validate_local_run_invocation_current(
  invocation : LocalRunInvocation,
  account : @authorization.AdmittedAccountConfiguration,
) -> Result[Unit, LocalResultPublicationIssue] {
  let host = invocation.host
  if !local_publication_current(host, account) {
    return Err(AuthorizationMismatch)
  }
  if !physical_equal(invocation.start.host, host) ||
    @host.prepared_client_acquisition_count(host.plan.prepared) != 0 {
    return Err(ForeignCompute)
  }
  guard @host.client_compiled_run_source_free_result_policy_body(
      host.plan.compiled,
    )
    is Some(policy) &&
    @publication.captured_effect_dependency_body_cid(policy) ==
    invocation.data_policy_cid else {
    return Err(MissingFacts)
  }
  Ok(())
}
