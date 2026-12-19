///|
/// Completed restoration installs an exact non-entering registration. Runtime
/// restores saved custody; this entry cannot re-execute Source or Compute.
fn open_resident_completed_runtime(
  journal : @journal.Journal,
  execution : ResidentExecution,
  completed : ResidentCompletedDispatch,
  current_time : () -> String,
  input_max_bytes : Int64,
) -> Result[(@runtime.NativeRemoteRuntime, String?), ResidentExecutionFailure] {
  let { materials, binding, request, task, retained_input, } = completed
  if !retained_input {
    return open_resident_attempt_runtime(
      journal,
      execution,
      materials,
      binding,
      request,
      current_time,
      None,
    )
  }
  if resident_retained_task_route_at(
      materials, request, binding, task, input_max_bytes,
    )
    is Err(_) {
    return Err(failed(Refused(@resident.ForeignSource)))
  }
  let scope = @remote.dispatch_request_task_scope(request)
  let factory = match
    @output.register_native_remote_standard_dispatch_run_factory(
      request,
      binding,
      () => {
        Err(
          @output.reject_native_remote_standard_input(
            "completed-restoration-only",
          ).unwrap(),
        )
      },
    ) {
    Ok(value) => value
    Err(issue) => return Err(failed(Source(Standard(issue))))
  }
  let executor = match
    @output.install_native_remote_standard_bound_task_executor(
      scope.0,
      scope.1,
      task,
      factory,
      execution.limits.output,
    ) {
    Ok(value) => value
    Err(issue) => return Err(failed(Source(Standard(issue))))
  }
  guard resident_single_task_result_definition(materials.prepared, task)
    is Ok(result_definition_cid) else {
    return Err(failed(Refused(@resident.UnsupportedTask)))
  }
  match
    @output.open_native_remote_standard_site_runtime(
      execution.site,
      execution.active_runtime,
      execution.operation_capability_cid,
      execution.issuer_capability_cid,
      [executor],
      journal,
      execution.bundles,
      execution.budgets,
    ) {
    Ok(runtime) => Ok((runtime, result_definition_cid))
    Err(issue) => Err(failed(Source(Standard(issue))))
  }
}
