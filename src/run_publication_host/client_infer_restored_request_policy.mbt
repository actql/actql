///|
pub struct ClientInferRestoredRequestPolicies {
  priv prepared : PreparedClientProgram
  priv checked : @checked.CheckedProgram
}

///|
pub fn client_infer_request_value_policy_binding_sha256(
  prepared : PreparedClientProgram,
) -> String? {
  @checked.checked_request_value_policy_binding_sha256(
    @strategy.graph_program(prepared.graph),
  )
}

///|
// Rebind policy only, on the same nominal Program that owns the restored Run.
// The checked input is only used for Model egress. The original prepared
// Program and its saved Result policy remain the Run's originals.
pub fn client_infer_restore_request_policies(
  prepared : PreparedClientProgram,
  evidence : Array[@checked.HostRequestValuePolicyEvidence],
  saved_binding : String,
  limits : @checked.CompileLimits,
) -> ClientInferRestoredRequestPolicies? {
  let original = @strategy.graph_program(prepared.graph)
  let (supplemented, _, _) = @checked.observe_supplement_checked_request_value_policies(
    original, evidence, limits,
  )
  guard supplemented is Ok(@checked.Checked(checked)) &&
    @checked.checked_request_value_policy_binding_sha256(checked) ==
    Some(saved_binding) else {
    return None
  }
  Some({ prepared, checked, })
}

///|
pub fn admit_client_restored_infer_occurrence_egress(
  occurrence : ClientInferOccurrence,
  execution : @environment.ModelExecutionContract,
  observe : () -> ClientInferEgressObservation?,
  policies : ClientInferRestoredRequestPolicies,
) -> Result[ClientInferEgressAdmission, ClientInferEgressIssue] {
  if !physical_equal(occurrence.owner, policies.prepared) ||
    !client_infer_occurrence_matches(occurrence, policies.prepared) {
    return Err(ForeignOwner)
  }
  admit_client_infer_egress_for_occurrence(
    occurrence,
    execution,
    observe,
    verified_program=Some(policies.checked),
  )
}
