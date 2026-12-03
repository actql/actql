///|
pub fn client_values_host_project_remote_task_run(
  progress : @host.ClientRemoteTaskProgress,
  observed_at : String,
  cancellation_requested : Bool,
  claimed_task_keys : Array[String],
) -> Result[@host.ClientRemoteTaskRunProjection, Unit] {
  @host.project_client_remote_task_run(
    progress, observed_at, cancellation_requested, claimed_task_keys,
  ).map_err(_ => ())
}

///|
pub fn client_values_host_remote_task_run_fields(
  value : @host.ClientRemoteTaskRunProjection,
) -> Array[String] {
  @host.client_remote_task_run_projection_fields(value)
}

///|
pub fn client_values_host_remote_task_run_work(
  value : @host.ClientRemoteTaskRunProjection,
) -> Array[String] {
  @host.client_remote_task_run_projection_work(value)
}

///|
#export_name("clientValuesHostProjectRemoteTaskRun")
pub fn client_values_host_project_remote_task_run__js(
  js_arg_0 : @host.ClientRemoteTaskProgress,
  js_arg_1 : String,
  js_arg_2 : Bool,
  js_arg_3 : FixedArray[String],
) -> Result[@host.ClientRemoteTaskRunProjection, Unit] {
  let js_boundary_export_result = client_values_host_project_remote_task_run(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    Array::from_fixed_array(js_arg_3),
  )
  js_boundary_export_result
}

///|
#export_name("clientValuesHostRemoteTaskRunFields")
pub fn client_values_host_remote_task_run_fields__js(
  js_arg_0 : @host.ClientRemoteTaskRunProjection,
) -> FixedArray[String] {
  let js_boundary_export_result = client_values_host_remote_task_run_fields(
    js_arg_0,
  )
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("clientValuesHostRemoteTaskRunWork")
pub fn client_values_host_remote_task_run_work__js(
  js_arg_0 : @host.ClientRemoteTaskRunProjection,
) -> FixedArray[String] {
  let js_boundary_export_result = client_values_host_remote_task_run_work(
    js_arg_0,
  )
  FixedArray::from_array(js_boundary_export_result[:])
}
