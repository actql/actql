///|
/// The Host supplies already-persisted Coordinator bytes. The common owners
/// admit them and select readiness from the original checked dependency graph.
pub fn client_values_host_inspect_task_progress(
  prepared : @host.PreparedClientProgram,
  compilation : @host.ClientTaskCompilation,
  admission : @publication.RunPublicationAdmission,
  definition : @publication.PublicationContract,
  authority : String,
  wires : Array[String],
) -> Result[@host.ClientRemoteTaskProgress, Unit] {
  let saved : Array[@remote.DurableCoordinatorDispatchRecord] = []
  for wire in wires {
    match
      @remote.admit_durable_coordinator_dispatch_record(@utf8.encode(wire)) {
      Ok(value) => saved.push(value)
      Err(_) => return Err(())
    }
  }
  @host.inspect_client_remote_task_progress(
    prepared, compilation, admission, definition, authority, saved,
  ).map_err(_ => ())
}

///|
#export_name("clientValuesHostTaskProgressNext")
pub fn client_values_host_task_progress_next(
  value : @host.ClientRemoteTaskProgress,
) -> Int32 {
  @host.client_remote_task_progress_next_task(value).unwrap_or(-1)
}

///|
#export_name("clientValuesHostTaskProgressExecutionComplete")
pub fn client_values_host_task_progress_execution_complete(
  value : @host.ClientRemoteTaskProgress,
) -> Bool {
  @host.client_remote_task_progress_execution_complete(value)
}

///|
#export_name("clientValuesHostTaskProgressCleanupComplete")
pub fn client_values_host_task_progress_cleanup_complete(
  value : @host.ClientRemoteTaskProgress,
) -> Bool {
  @host.client_remote_task_progress_cleanup_complete(value)
}

///|
pub fn client_values_host_task_progress_result_tasks(
  value : @host.ClientRemoteTaskProgress,
) -> Array[Int32] {
  @host.client_remote_task_progress_result_tasks(value)
}

///|
pub fn client_values_host_task_progress_fields(
  value : @host.ClientRemoteTaskProgress,
) -> Array[Array[String]] {
  @host.client_remote_task_progress_fields(value)
}

///|
pub fn client_values_host_task_progress_scopes(
  value : @host.ClientRemoteTaskProgress,
) -> Array[Array[String]] {
  @host.client_remote_task_progress_scopes(value)
}

///|
#export_name("clientValuesHostInspectTaskProgress")
pub fn client_values_host_inspect_task_progress__js(
  js_arg_0 : @host.PreparedClientProgram,
  js_arg_1 : @host.ClientTaskCompilation,
  js_arg_2 : @publication.RunPublicationAdmission,
  js_arg_3 : @publication.PublicationContract,
  js_arg_4 : String,
  js_arg_5 : FixedArray[String],
) -> Result[@host.ClientRemoteTaskProgress, Unit] {
  let js_boundary_export_result = client_values_host_inspect_task_progress(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    js_arg_3,
    js_arg_4,
    Array::from_fixed_array(js_arg_5),
  )
  js_boundary_export_result
}

///|
#export_name("clientValuesHostTaskProgressResultTasks")
pub fn client_values_host_task_progress_result_tasks__js(
  js_arg_0 : @host.ClientRemoteTaskProgress,
) -> FixedArray[Int32] {
  let js_boundary_export_result = client_values_host_task_progress_result_tasks(
    js_arg_0,
  )
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("clientValuesHostTaskProgressFields")
pub fn client_values_host_task_progress_fields__js(
  js_arg_0 : @host.ClientRemoteTaskProgress,
) -> FixedArray[FixedArray[String]] {
  let js_boundary_export_result = client_values_host_task_progress_fields(
    js_arg_0,
  )
  let js_boundary_collection_0 = js_boundary_export_result
  FixedArray::makei(js_boundary_collection_0.length(), js_boundary_index_1 => {
    FixedArray::from_array(js_boundary_collection_0[js_boundary_index_1][:])
  })
}

///|
#export_name("clientValuesHostTaskProgressScopes")
pub fn client_values_host_task_progress_scopes__js(
  js_arg_0 : @host.ClientRemoteTaskProgress,
) -> FixedArray[FixedArray[String]] {
  let js_boundary_export_result = client_values_host_task_progress_scopes(
    js_arg_0,
  )
  let js_boundary_collection_0 = js_boundary_export_result
  FixedArray::makei(js_boundary_collection_0.length(), js_boundary_index_1 => {
    FixedArray::from_array(js_boundary_collection_0[js_boundary_index_1][:])
  })
}
