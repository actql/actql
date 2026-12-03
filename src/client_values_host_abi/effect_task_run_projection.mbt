///|
pub fn client_values_host_project_effect_task_run(
  progress : @host.ClientRemoteEffectTaskProgress,
  observed_at : String,
  cancellation_requested : Bool,
  task_keys : Array[String],
  dispatch_cids : Array[String],
  reserved : Array[Bool],
  physically_claimed : Array[Bool],
) -> Result[@host.ClientRemoteEffectTaskRunProjection, Unit] {
  if task_keys.length() != dispatch_cids.length() ||
    task_keys.length() != reserved.length() ||
    task_keys.length() != physically_claimed.length() {
    return Err(())
  }
  let claims : Array[@host.ClientRemoteEffectTaskRunClaim] = task_keys.mapi((
    index,
    task_key,
  ) => {
    task_key,
    dispatch_cid: if dispatch_cids[index].is_empty() {
      None
    } else {
      Some(dispatch_cids[index])
    },
    dispatch_reserved: reserved[index],
    physical_start_claimed: physically_claimed[index],
  })
  @host.project_client_remote_effect_task_run(
    progress, observed_at, cancellation_requested, claims,
  ).map_err(_ => ())
}

///|
pub fn client_values_host_effect_task_run_fields(
  value : @host.ClientRemoteEffectTaskRunProjection,
) -> Array[String] {
  @host.client_remote_effect_task_run_projection_fields(value)
}

///|
pub fn client_values_host_effect_task_run_work(
  value : @host.ClientRemoteEffectTaskRunProjection,
) -> Array[String] {
  @host.client_remote_effect_task_run_projection_work(value)
}

///|
#export_name("clientValuesHostProjectEffectTaskRun")
pub fn client_values_host_project_effect_task_run__js(
  js_arg_0 : @host.ClientRemoteEffectTaskProgress,
  js_arg_1 : String,
  js_arg_2 : Bool,
  js_arg_3 : FixedArray[String],
  js_arg_4 : FixedArray[String],
  js_arg_5 : FixedArray[Bool],
  js_arg_6 : FixedArray[Bool],
) -> Result[@host.ClientRemoteEffectTaskRunProjection, Unit] {
  let js_boundary_export_result = client_values_host_project_effect_task_run(
    js_arg_0,
    js_arg_1,
    js_arg_2,
    Array::from_fixed_array(js_arg_3),
    Array::from_fixed_array(js_arg_4),
    Array::from_fixed_array(js_arg_5),
    Array::from_fixed_array(js_arg_6),
  )
  js_boundary_export_result
}

///|
#export_name("clientValuesHostEffectTaskRunFields")
pub fn client_values_host_effect_task_run_fields__js(
  js_arg_0 : @host.ClientRemoteEffectTaskRunProjection,
) -> FixedArray[String] {
  let js_boundary_export_result = client_values_host_effect_task_run_fields(
    js_arg_0,
  )
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("clientValuesHostEffectTaskRunWork")
pub fn client_values_host_effect_task_run_work__js(
  js_arg_0 : @host.ClientRemoteEffectTaskRunProjection,
) -> FixedArray[String] {
  let js_boundary_export_result = client_values_host_effect_task_run_work(
    js_arg_0,
  )
  FixedArray::from_array(js_boundary_export_result[:])
}
