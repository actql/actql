///|
/// Public source remains inside this ABI's existing preparation namespace.
#export_name("clientValuesHostPrepareSourceProgram")
pub fn client_values_host_prepare_source_program(
  intent : @host.ClientSubmittedIntent,
  environment : @checked.CheckEnvironment,
  publication : String,
  publication_environment : @source_publication.PreparedPublishedQueryEnvironment?,
) -> Result[@local.LocalSourceComputation, @local.LocalSourceComputationIssue] {
  @local.prepare_local_source_computation(
    intent,
    environment,
    publication,
    publication_environment~,
  )
}
