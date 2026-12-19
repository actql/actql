///|
fn LocalCommandBusinessPreparation::adopt_resident_request_run(
  self : Self,
  parent : @local_values.ClientRequestPreparation[LocalCommandBusinessInput],
  input : LocalCommandBusinessInput,
  request : @run_host.ClientRequestIdentity,
) -> Result[
  @local_values.ClientInstalledManagedRun,
  @initial_resources.LedgerIssue,
] raise ClientStop {
  guard self.resident_source is Some(original) &&
    self.original.business is Some(business) &&
    business.request_body is Some(holder) &&
    @local_host.native_client_submitted_preparation(self.preparation)
    is Computation(prepared) else {
    stop("LocalBusinessOriginalUnavailable")
  }
  let root = local_host_result(
    self.capture.managed_root_path_in_original_read(),
  ).unwrap_or_else(() => stop("LocalBusinessOriginalUnavailable"))
  match
    business.file.prepare_resident_request(
      parent,
      input,
      prepared,
      request,
      original,
      root,
      self.assets,
    ) {
    Ok(_) => ()
    Err(
      WholeInstallationCapacity(issue)
      | QueryPlan(@local_values.Plan(_), Some(InstallationCapacity(issue))),
    ) => return Err(issue)
    Err(QueryPlan(@local_values.Plan(issue), selection)) => {
      self.original.retain_primary(CommandBusinessQueryCapture(issue))
      stop(
        match selection {
          Some(Installation) => "LocalSourceInstallationChanged"
          Some(Requirement) => "LocalSourceQueryRequirementUnavailable"
          Some(Contracts) => "LocalSourceContractsUnavailable"
          Some(Acquisition) => "LocalSourceAcquisitionUnavailable"
          Some(Capacity | InstallationCapacity(_)) =>
            "LocalSourceCaptureCapacityUnavailable"
          None => "LocalSourcePlanUnavailable"
        },
      )
    }
    Err(QueryPlan(@local_values.Limits(issue) | @local_values.Module(issue), _)) => {
      self.original.retain_primary(CommandBusinessQueryPlan(issue))
      stop("LocalModulePreparationUnavailable")
    }
    Err(WholePlan(issue)) =>
      local_command_file_preparation_failure(self.original, issue)
  }
  @local_host.return_native_client_submitted_request_body(holder).unwrap_or_else(() => {
      stop("LocalRequestBodyReturnPending")
    },
  )
  |> ignore
  business.request_body = None
  Ok(
    @local_values.begin_request_capture_managed_run(parent, request).unwrap_or_else(() => {
        stop("LocalRequestRunUnavailable")
      },
    ),
  )
}

///|
fn LocalCommandBusinessPreparation::prepare_resident_source_entry(
  self : LocalCommandBusinessPreparation,
  owner : LocalCommandBusinessOriginal,
  settings : LocalHostSettings,
  request : @run_host.ClientRequestIdentity,
  prepared : @run_host.PreparedClientProgram,
  accepted : @local_host.NativeLocalValuesRunDefinition,
  operation : @local_host.NativeLocalStoreOperation,
  store : @local_store.Store,
  managed_root : String,
) -> @local_host.NativeLocalResidentSourceEntry raise ClientStop {
  guard self.resident_source is Some(source) &&
    owner.request_run is Some(managed) &&
    store.uses_combined_publication() else {
    stop("LocalSourceWorkEntryUnavailable")
  }
  match
    self.host.prepare_original_native_source_work(
      operation,
      (settings.principal, settings.connection),
      request,
      prepared,
      accepted,
      managed,
      source,
      managed_root,
      ClientStop("LocalSourceLibraryUnavailable"),
      _ => ClientStop("LocalSourceWorkEntryUnavailable"),
    ) {
    Ok(entry) => entry
    Err(issue) => raise issue
  }
}
