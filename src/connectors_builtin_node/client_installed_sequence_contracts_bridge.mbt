///|
#export_name("clientPrepareInstalledSequenceContracts")
pub fn client_prepare_installed_sequence_contracts(
  registry : String,
  values : String,
  fragment : String?,
  ordered : String?,
) -> Result[
  @client_local_host.ClientInstalledSequenceContracts,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.prepare_installed_sequence_contracts(
    registry, values, fragment, ordered,
  )
}

///|
#export_name("clientProgramPrepareInstalledMockModelSourceFreeWithContracts")
pub fn client_program_prepare_installed_mock_model_source_free_with_contracts(
  prepared : @publication_host.PreparedClientProgram,
  compilation : @publication_host.ClientTaskCompilation,
  original : @client_local_host.ClientInstalledSequenceContracts,
  values : String,
  fragment : String?,
  ordered : String?,
  retained_output : Bool,
  query_time : (
    @publication_host.ClientQueryTimePreparation,
    @publication_host.ClientRequestIdentity,
  )?,
) -> Result[
  @client_local_host.ClientInstalledManagedSourceFreePreparation,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.prepare_installed_mock_model_source_free_with_contracts(
    prepared,
    compilation,
    original,
    values,
    fragment,
    ordered,
    retained_output~,
    provider_factory=installed_client_family_providers,
    query_time~,
  )
}

///|
pub fn client_program_installed_mock_model_capture_plan_prepare(
  prepared : @publication_host.PreparedClientProgram,
  request : @publication_host.ClientRequestIdentity,
  compilation : @publication_host.ClientTaskCompilation,
  captures : Array[@client_local_host.ClientInstalledCaptureCapacity],
  transport_bytes : Array[Int64],
  transport_execution_bytes : Array[Int64],
  contracts : @client_local_host.ClientInstalledSequenceContracts,
  values : String,
  fragment : String?,
  ordered : String?,
  retained_output : Bool,
  query_time : @publication_host.ClientQueryTimePreparation?,
) -> Result[
  @client_local_host.ClientInstalledManagedCapturePlan,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.prepare_installed_mock_model_capture_plan(
    prepared,
    request,
    compilation,
    captures,
    transport_bytes,
    transport_execution_bytes,
    contracts,
    values,
    fragment,
    ordered,
    retained_output~,
    provider_factory=installed_client_family_providers,
    query_time~,
  )
}

///|
#export_name("clientProgramPrepareInstalledManagedSourceFreeWithContracts")
pub fn client_program_prepare_installed_managed_source_free_with_contracts(
  prepared : @publication_host.PreparedClientProgram,
  original : @client_local_host.ClientInstalledSequenceContracts,
  values : String,
  fragment : String?,
  ordered : String?,
  retained_output : Bool,
) -> Result[
  @client_local_host.ClientInstalledManagedSourceFreePreparation,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  @client_local_host.prepare_installed_managed_source_free_with_contracts(
    prepared,
    original,
    values,
    fragment,
    ordered,
    retained_output~,
    provider_factory=installed_client_family_providers,
  )
}

///|
#export_name("clientProgramInstalledMockModelCapturePlanPrepare")
pub fn client_program_installed_mock_model_capture_plan_prepare__js(
  js_arg_0 : @publication_host.PreparedClientProgram,
  js_arg_1 : @publication_host.ClientRequestIdentity,
  js_arg_2 : @publication_host.ClientTaskCompilation,
  js_arg_3 : FixedArray[@client_local_host.ClientInstalledCaptureCapacity],
  js_arg_4 : FixedArray[Int64],
  js_arg_5 : FixedArray[Int64],
  js_arg_6 : @client_local_host.ClientInstalledSequenceContracts,
  js_arg_7 : String,
  js_arg_8 : String?,
  js_arg_9 : String?,
  js_arg_10 : Bool,
  js_arg_11 : @publication_host.ClientQueryTimePreparation?,
) -> Result[
  @client_local_host.ClientInstalledManagedCapturePlan,
  @client_local_host.ClientInstalledManagedRunIssue,
] {
  let js_boundary_export_result = client_program_installed_mock_model_capture_plan_prepare(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    Array::from_fixed_array(js_arg_3),
    Array::from_fixed_array(js_arg_4),
    Array::from_fixed_array(js_arg_5),
    js_arg_6,
    js_arg_7,
    js_arg_8,
    js_arg_9,
    js_arg_10,
    js_arg_11,
  )
  js_boundary_export_result
}
