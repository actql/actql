///|
/// Standard Model-attempt transfer DATA for the installed Node provider.
/// Explicit caller-supplied wire limits still enter the existing writer unchanged.
#export_name("clientProgramStandardInferModelTransferBytes")
pub fn client_program_standard_infer_model_transfer_bytes(
  max_attempts : Int64,
) -> Int64 {
  let per_attempt = @infer_host.standard_model_attempt_transfer_bytes()
  if max_attempts <= 0L || max_attempts > 9007199254740991L / per_attempt {
    -1L
  } else {
    max_attempts * per_attempt
  }
}

///|
/// Common DATA for the same normalized Task and explicit finite Host policy.
/// The existing Request/Model/dependency owners still perform full admission.
#export_name("clientProgramNormalizedPublicModelTaskNoRetryMaterials")
pub fn client_program_normalized_public_model_task_no_retry_materials(
  value : @check_environment.NormalizedPublicModelTask,
  max_attempts : Int64,
  max_cost_units : Int64,
  max_duration_ms : Int64,
  max_wire_bytes : Int64,
  max_tokens : Int64,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_work : Int32,
) -> Result[
  (String, String, String, String, String, String),
  @check_environment.ModelTaskIssue,
] {
  @check_environment.normalized_public_model_task_no_retry_materials(
    value, max_attempts, max_cost_units, max_duration_ms, max_wire_bytes, max_tokens,
    max_bytes, max_nodes, max_depth, max_work,
  )
}
