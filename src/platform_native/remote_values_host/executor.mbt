///|
/// Bounds one source-free Values occurrence and its Result export. Site
/// registration does not open the Local kernel or consume these limits.
pub(all) struct NativeRemoteValuesTaskLimits {
  finalization_quantum : Int32
  max_finalization_rounds : Int32
  row_decode : @execution.RetainedRowDecodeLimits
  bridge_max_entries : Int32
  bridge_max_name_bytes : Int32
  output : @output.NativeRemoteStandardTaskLimits
}

///|
pub(all) enum NativeRemoteValuesHostIssue {
  ForeignRun
  UnsupportedProgram
  InvalidInputBinding
  InvalidLimits
  ResultInventory(@publication.PublicationInventoryIssue)
  Runtime(@runtime.NativeRemoteRuntimeIssue)
}

///|
/// One checked Values implementation selected before Site admission. The
/// runtime callback stays private to this composition boundary.
struct NativeRemoteValuesTaskExecutor {
  executor : @runtime.NativeRemoteTaskExecutor
  run_definition_cid : String
  task_key : String
  result_definition_cid : String
}

///|
fn values_failure(
  code : String,
  cleanup : () -> Bool,
) -> @runtime.NativeRemotePhysicalExecution {
  if cleanup() {
    @runtime.prepare_native_remote_failure(code, false, false, true, () => true).unwrap()
  } else {
    @runtime.prepare_native_remote_failure(code, false, true, false, cleanup).unwrap()
  }
}

///|
/// The accepted envelope and a later cleanup both use the same exact
/// input-free Task. Callers retain their current Site and lifetime checks.
pub fn bind_native_remote_values_dispatch(
  materials : @host.ClientRunMaterials,
  request : @remote.DispatchRequest,
  input : @remote.RemoteInputBinding,
) -> Result[(String, String, String), NativeRemoteValuesHostIssue] {
  guard @remote.dispatch_request_connector_registration(request) == "local" else {
    return Err(UnsupportedProgram)
  }
  let (definition_cid, task_key) = @remote.dispatch_request_task_scope(request)
  let checked = match
    @host.bind_client_single_local_compute_task(
      materials.prepared,
      materials.compilation,
      materials.admission,
      materials.run_definition,
      task_key,
    ) {
    Ok(value) => value
    Err(ForeignRun) => return Err(ForeignRun)
    Err(UnsupportedProgram) => return Err(UnsupportedProgram)
  }
  guard definition_cid == @host.client_task_run_binding_definition_cid(checked) else {
    return Err(ForeignRun)
  }
  guard @remote.remote_input_binding_body(input) == "{}" &&
    @remote.remote_input_binding_matches_dispatch(input, request) else {
    return Err(InvalidInputBinding)
  }
  Ok((definition_cid, task_key, checked.result_names[0]))
}

///|
/// Install one exact checked Values task for a native Remote Site. The
/// selected runtime still admits the dispatch, grant, bundle and budget before
/// invoking this executor. The admitted Run, compilation and source-free
/// binding are fixed at installation; no dispatch can replace them.
pub fn install_native_remote_values_task_executor(
  materials : @host.ClientRunMaterials,
  dispatch : @remote.DispatchRequest,
  input_binding : @remote.RemoteInputBinding,
  installed_contracts : @local.ClientInstalledSequenceContracts,
  values_body : String,
  fixed_ms : Int64,
  per_row_ms : Int64,
  per_wire_byte_ms : Int64,
  per_pair_ms : Int64,
  limits : NativeRemoteValuesTaskLimits,
) -> Result[NativeRemoteValuesTaskExecutor, NativeRemoteValuesHostIssue] {
  if limits.finalization_quantum < 1 ||
    limits.max_finalization_rounds < 1 ||
    limits.bridge_max_entries < 1 ||
    limits.bridge_max_name_bytes < 1 {
    return Err(InvalidLimits)
  }
  let (run_definition_cid, task_key, result_name) = match
    bind_native_remote_values_dispatch(materials, dispatch, input_binding) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let prepared = materials.prepared
  let inventory = match
    @publication.prepare_checked_publication_inventory(
      @host.prepared_client_identity(prepared).program_definition_cid,
      [result_name],
      [0],
    ) {
    Ok(value) => value
    Err(issue) => return Err(ResultInventory(issue))
  }
  let result_definition_cid = match
    @publication.checked_publication_inventory_definition_cid(inventory, 0) {
    Ok(value) => value
    Err(issue) => return Err(ResultInventory(issue))
  }
  let binding_cid = @remote.remote_input_binding_cid(input_binding)
  let executor = @runtime.install_native_remote_task_executor(
    run_definition_cid,
    task_key,
    (request, binding, budget) => {
      if @remote.dispatch_request_task_scope(request) !=
        (run_definition_cid, task_key) ||
        @remote.remote_input_binding_cid(binding) != binding_cid ||
        !@remote.remote_input_binding_matches_dispatch(binding, request) ||
        @remote.dispatch_request_budget_cid(request) !=
        @remote.remote_dispatch_budget_cid(budget) {
        return values_failure("foreign-values-dispatch", () => true)
      }
      let setup = match
        @local.open_source_free_local_host(
          prepared, installed_contracts, values_body, fixed_ms, per_row_ms, per_wire_byte_ms,
          per_pair_ms,
        ) {
        Some(value) => value
        // The Local assembly API does not yet return a retryable cleanup
        // owner on failure. Retain explicit stop responsibility rather than
        // claiming physical cleanup from a missing handle.
        None => return values_failure("values-host-open", () => false)
      }
      let execution = match
        @local.execute_source_free_local_tasks_guarded(
          setup,
          limits.finalization_quantum,
          limits.max_finalization_rounds,
          () => true,
        ) {
        Ok(value) => value
        Err(failure) =>
          return values_failure("values-execution", () => {
            @local.retry_local_values_execution_failure_cleanup(failure)
          })
      }
      let result = match
        execution.prepare_result_export(
          0,
          limits.row_decode,
          limits.bridge_max_entries,
          limits.bridge_max_name_bytes,
          limits.output.output_export,
        ) {
        Ok(value) => value
        Err(_) =>
          return values_failure("values-result-export", () => execution.close())
      }
      @output.prepare_native_remote_standard_output_from_export(
        request,
        0,
        result.output_export(),
        () => {
          result.close()
          execution.close()
        },
        limits.output,
        budget,
      )
    },
  )
  match executor {
    Ok(value) =>
      Ok({
        executor: value,
        run_definition_cid,
        task_key,
        result_definition_cid,
      })
    Err(issue) => Err(Runtime(issue))
  }
}

///|
/// Compose a native Site from the checked Values task, verified runtime
/// component and durable Site journal. The common runtime remains the owner
/// of admission, physical stop, output custody and release transitions.
pub fn open_native_remote_values_site_runtime(
  site : @site.ExecutionSite,
  active_runtime : @bundle.NativeActiveRuntimeBinding,
  operation_capability_cid : String,
  issuer_capability_cid : String,
  executor : NativeRemoteValuesTaskExecutor,
  journal : @journal.Journal,
  bundles : @bundle.NativeRuntimeBundleStore,
  budgets : Array[@remote.RemoteDispatchBudget],
) -> Result[@runtime.NativeRemoteRuntime, NativeRemoteValuesHostIssue] {
  if budgets.is_empty() {
    return Err(InvalidLimits)
  }
  let registration = match
    @runtime.install_native_remote_runtime_registry_registration(
      site,
      active_runtime,
      operation_capability_cid,
      issuer_capability_cid,
      [executor.executor],
    ) {
    Ok(value) => value
    Err(issue) => return Err(Runtime(issue))
  }
  match
    @runtime.open_native_remote_runtime(
      journal,
      bundles,
      [registration],
      budgets,
    ) {
    Ok(value) => Ok(value)
    Err(issue) => Err(Runtime(issue))
  }
}

///|
/// The Result definition this executor's Values task publishes.
pub fn NativeRemoteValuesTaskExecutor::result_definition_cid(
  self : NativeRemoteValuesTaskExecutor,
) -> String {
  self.result_definition_cid
}
