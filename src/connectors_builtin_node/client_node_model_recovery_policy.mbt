///|
#export_name("clientInferRequestValuePolicyBindingSha256")
pub fn client_infer_request_value_policy_binding_sha256(
  prepared : @publication_host.PreparedClientProgram,
) -> String? {
  @publication_host.client_infer_request_value_policy_binding_sha256(prepared)
}

///|
#export_name("clientVerifyNodeModelRecoveryPolicies")
pub fn client_verify_node_model_recovery_policies(
  parent : @client_local_host.ClientRequestPreparation[
    ClientLocalPreparationInputOriginal,
  ],
  input : ClientLocalPreparationInputOriginal,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  prepared : @publication_host.PreparedClientProgram,
  saved_binding : String?,
  verify : (String) -> @js_async.Promise[String?],
) -> @js_async.Promise[
  Result[@publication_host.ClientInferRestoredRequestPolicies?, String],
] {
  @js_async.Promise::from_async(() => {
    @client_local_host.verify_request_model_recovery_policies(
      parent,
      input,
      request,
      definition,
      prepared,
      saved_binding,
      client_request_value_policy_limits(),
      subject => verify(subject).wait(),
    )
  })
}

///|
#export_name("clientProgramAdmitRestoredComposedInferEgress")
pub fn client_program_admit_restored_composed_infer_egress(
  occurrence : @publication_host.ClientInferOccurrence,
  execution : @check_environment.ModelExecutionContract,
  observe : () -> (String, String, Bool, Bool)?,
  policies : @publication_host.ClientInferRestoredRequestPolicies,
) -> Result[
  @publication_host.ClientInferEgressAdmission,
  @publication_host.ClientInferEgressIssue,
] {
  @publication_host.admit_client_restored_infer_occurrence_egress(
    occurrence,
    execution,
    () => client_infer_egress_observation(observe()),
    policies,
  )
}
