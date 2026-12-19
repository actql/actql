///|
pub type ClientValuesHostRetainedTaskInput = @host.ClientRetainedTaskHandoff

///|
#external
pub type ClientValuesHostRetainedDestination

///|
extern "js" fn ClientValuesHostRetainedDestination::borrow(
  self : Self,
  absent : @host.ClientRetainedInputDestination?,
  accept : (String, Int32, String) -> @host.ClientRetainedInputDestination?,
) -> @host.ClientRetainedInputDestination? =
  #| (value, absent, accept) => value === undefined
  #|   ? absent : accept(value.siteKey, value.siteGeneration, value.runtimeBundleCid)

///|
fn ClientValuesHostRetainedDestination::placement(
  self : Self,
) -> @host.ClientRetainedInputDestination? {
  self.borrow(None, (site_key, site_generation, runtime_bundle_cid) => {
    Some({ site_key, site_generation, runtime_bundle_cid, })
  })
}

///|
/// Current ports must query the trusted Host/Site/Transfer owners. A receipt
/// is admitted evidence, not physical payload access or a borrower claim.
#export_name("clientValuesHostPrepareRetainedTaskInput")
pub fn client_values_host_prepare_retained_task_input(
  producer : @host.ClientRetainedInputProducer,
  read_transfer : () -> String,
  receipt_wire : String,
  receipt_cid : String,
  destination_use_id : String,
  site_current : (String, String, String) -> Bool,
  authority : () -> String,
  now_unix_ms : () -> Int64,
  authorized : (String, String) -> Bool,
  max_chunks : Int32,
  max_manifest_bytes : Int32,
  max_referenced_bytes : Int64,
  max_binding_bytes : Int32,
  destination : ClientValuesHostRetainedDestination,
) -> Result[
  ClientValuesHostRetainedTaskInput,
  @host.ClientRetainedTaskInputIssue,
] {
  @host.prepare_client_retained_task_handoff(
    producer,
    read_transfer,
    receipt_wire,
    receipt_cid,
    destination_use_id,
    site_current,
    authority,
    now_unix_ms,
    authorized,
    max_chunks,
    max_manifest_bytes,
    max_referenced_bytes,
    max_binding_bytes,
    destination=destination.placement(),
  )
}

///|
/// Match the saved identity of the handoff prepared by the current operation.
#export_name("clientValuesHostMatchSavedRetainedTaskInput")
pub fn client_values_host_match_saved_retained_task_input(
  value : ClientValuesHostRetainedTaskInput,
  saved_wire : String,
  saved_cid : String,
) -> Result[Unit, @host.ClientRetainedTaskInputIssue] {
  @host.match_saved_client_retained_task_handoff(value, saved_wire, saved_cid)
}

///|
#export_name("clientValuesHostValidateRetainedTaskInput")
pub fn client_values_host_validate_retained_task_input(
  value : ClientValuesHostRetainedTaskInput,
) -> Result[Unit, @host.ClientRetainedTaskInputIssue] {
  @host.validate_client_retained_task_handoff(value)
}

///|
/// Historical binding wire is not authorization or a borrow/start claim.
pub fn client_values_host_retained_task_input_facts(
  value : ClientValuesHostRetainedTaskInput,
) -> Array[String] {
  @host.client_retained_task_handoff_facts(value)
}

///|
#export_name("clientValuesHostPrepareRetainedTaskDispatch")
pub fn client_values_host_prepare_retained_task_dispatch(
  prepared : @host.PreparedClientProgram,
  compilation : @host.ClientTaskCompilation,
  admission : @publication.RunPublicationAdmission,
  definition : @publication.PublicationContract,
  request : @host.ClientRequestIdentity,
  task : Int32,
  task_attempt : Int32,
  dispatch_id : String,
  site_key : String,
  site_generation : Int32,
  runtime_bundle_cid : String,
  connector_registration : String,
  connector_revision : String,
  strategy_revision : String,
  obligations_cid : String,
  budget_cid : String,
  evidence_issuer_capability_cid : String,
  grant_cid : String,
  value : ClientValuesHostRetainedTaskInput,
) -> Result[@remote.DispatchRequest, @host.ClientRetainedTaskDispatchIssue] {
  @host.prepare_client_retained_task_handoff_dispatch(
    prepared,
    compilation,
    admission,
    definition,
    request,
    task,
    task_attempt,
    dispatch_id,
    {
      site_key,
      site_generation,
      runtime_bundle_cid,
      connector_registration,
      connector_revision,
      strategy_revision,
      obligations_cid,
      budget_cid,
      evidence_issuer_capability_cid,
      grant_cid,
    },
    value,
  )
}

///|
#export_name("clientValuesHostPrepareRetainedTaskDispatchWithSource")
pub fn client_values_host_prepare_retained_task_dispatch_with_source(
  prepared : @host.PreparedClientProgram,
  compilation : @host.ClientTaskCompilation,
  admission : @publication.RunPublicationAdmission,
  definition : @publication.PublicationContract,
  request : @host.ClientRequestIdentity,
  task : Int32,
  task_attempt : Int32,
  dispatch_id : String,
  site_key : String,
  site_generation : Int32,
  runtime_bundle_cid : String,
  connector_registration : String,
  connector_revision : String,
  strategy_revision : String,
  obligations_cid : String,
  budget_cid : String,
  evidence_issuer_capability_cid : String,
  grant_cid : String,
  value : ClientValuesHostRetainedTaskInput,
  source : @host.ClientSourcePreparation,
) -> Result[@remote.DispatchRequest, @host.ClientRetainedTaskDispatchIssue] {
  @host.prepare_client_retained_task_handoff_dispatch(
    prepared,
    compilation,
    admission,
    definition,
    request,
    task,
    task_attempt,
    dispatch_id,
    {
      site_key,
      site_generation,
      runtime_bundle_cid,
      connector_registration,
      connector_revision,
      strategy_revision,
      obligations_cid,
      budget_cid,
      evidence_issuer_capability_cid,
      grant_cid,
    },
    value,
    source=Some(source),
  )
}

///|
#export_name("clientValuesHostRetainedTaskInputFacts")
pub fn client_values_host_retained_task_input_facts__js(
  js_arg_0 : ClientValuesHostRetainedTaskInput,
) -> FixedArray[String] {
  let js_boundary_export_result = client_values_host_retained_task_input_facts(
    js_arg_0,
  )
  FixedArray::from_array(js_boundary_export_result[:])
}
