///|
pub fn client_values_host_inspect_effect_task_progress(
  allowed : @host.ClientEffectAllowedRun,
  definition : @publication.PublicationContract,
  authority : String,
  wires : Array[String],
) -> Result[@host.ClientRemoteEffectTaskProgress, Unit] {
  let saved = []
  for wire in wires {
    match
      @remote.admit_durable_coordinator_dispatch_record(@utf8.encode(wire)) {
      Ok(value) => saved.push(value)
      Err(_) => return Err(())
    }
  }
  @host.inspect_client_remote_effect_task_progress(
    allowed, definition, authority, saved,
  ).map_err(_ => ())
}

///|
#export_name("clientValuesHostEffectTaskProgressNext")
pub fn client_values_host_effect_task_progress_next(
  value : @host.ClientRemoteEffectTaskProgress,
) -> Int32 {
  @host.client_remote_effect_task_progress_next_task(value).unwrap_or(-1)
}

///|
#export_name("clientValuesHostEffectTaskProgressComputationComplete")
pub fn client_values_host_effect_task_progress_computation_complete(
  value : @host.ClientRemoteEffectTaskProgress,
) -> Bool {
  @host.client_remote_effect_task_progress_computation_complete(value)
}

///|
#export_name("clientValuesHostEffectTaskProgressTaskCleanupComplete")
pub fn client_values_host_effect_task_progress_task_cleanup_complete(
  value : @host.ClientRemoteEffectTaskProgress,
) -> Bool {
  @host.client_remote_effect_task_progress_task_cleanup_complete(value)
}

///|
pub fn client_values_host_effect_task_progress_result_tasks(
  value : @host.ClientRemoteEffectTaskProgress,
) -> Array[Int32] {
  @host.client_remote_effect_task_progress_result_tasks(value)
}

///|
pub fn client_values_host_effect_task_progress_fields(
  value : @host.ClientRemoteEffectTaskProgress,
) -> Array[Array[String]] {
  @host.client_remote_effect_task_progress_fields(value)
}

///|
pub fn client_values_host_effect_task_progress_scopes(
  value : @host.ClientRemoteEffectTaskProgress,
) -> Array[Array[String]] {
  @host.client_remote_effect_task_progress_scopes(value)
}

///|
#export_name("clientValuesHostPrepareEffectTaskPhysicalStart")
pub fn client_values_host_prepare_effect_task_physical_start(
  progress : @host.ClientRemoteEffectTaskProgress,
  task_key : String,
  dispatch_cid : String,
  requested : @host.ClientRequestIdentity,
  retained : @host.ClientRequestIdentity,
  definition_cid : String,
  reserved : Bool,
  unstarted : Bool,
  authorized : Bool,
  cancelled : Bool,
  failed : Bool,
) -> Result[Bool, Unit] {
  @host.prepare_client_remote_effect_task_physical_start(
    progress, task_key, dispatch_cid, requested, retained, definition_cid, reserved,
    unstarted, authorized, cancelled, failed,
  ).map_err(_ => ())
}

///|
#export_name("clientValuesHostInspectEffectTaskProgress")
pub fn client_values_host_inspect_effect_task_progress__js(
  js_arg_0 : @host.ClientEffectAllowedRun,
  js_arg_1 : @publication.PublicationContract,
  js_arg_2 : String,
  js_arg_3 : FixedArray[String],
) -> Result[@host.ClientRemoteEffectTaskProgress, Unit] {
  let js_boundary_export_result = client_values_host_inspect_effect_task_progress(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    Array::from_fixed_array(js_arg_3),
  )
  js_boundary_export_result
}

///|
#export_name("clientValuesHostEffectTaskProgressResultTasks")
pub fn client_values_host_effect_task_progress_result_tasks__js(
  js_arg_0 : @host.ClientRemoteEffectTaskProgress,
) -> FixedArray[Int32] {
  let js_boundary_export_result = client_values_host_effect_task_progress_result_tasks(
    js_arg_0,
  )
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("clientValuesHostEffectTaskProgressFields")
pub fn client_values_host_effect_task_progress_fields__js(
  js_arg_0 : @host.ClientRemoteEffectTaskProgress,
) -> FixedArray[FixedArray[String]] {
  let js_boundary_export_result = client_values_host_effect_task_progress_fields(
    js_arg_0,
  )
  let js_boundary_collection_0 = js_boundary_export_result
  FixedArray::makei(js_boundary_collection_0.length(), js_boundary_index_1 => {
    FixedArray::from_array(js_boundary_collection_0[js_boundary_index_1][:])
  })
}

///|
#export_name("clientValuesHostEffectTaskProgressScopes")
pub fn client_values_host_effect_task_progress_scopes__js(
  js_arg_0 : @host.ClientRemoteEffectTaskProgress,
) -> FixedArray[FixedArray[String]] {
  let js_boundary_export_result = client_values_host_effect_task_progress_scopes(
    js_arg_0,
  )
  let js_boundary_collection_0 = js_boundary_export_result
  FixedArray::makei(js_boundary_collection_0.length(), js_boundary_index_1 => {
    FixedArray::from_array(js_boundary_collection_0[js_boundary_index_1][:])
  })
}
