///|
fn LocalCommandBusinessPreparation::prepare_resident_request_capture(
  self : Self,
  parent : @local_values.ClientRequestPreparation[LocalCommandBusinessInput],
  input : LocalCommandBusinessInput,
  request : @run_host.ClientRequestIdentity,
  root : String,
) -> Result[Unit, @local_host.NativeLocalRunAdoptionIssue[ClientStop]] raise ClientStop {
  guard self.resident_source is Some(original) &&
    self.original.business is Some(business) &&
    business.request_body is Some(_) &&
    @local_host.native_client_submitted_preparation(self.preparation)
    is Computation(prepared) else {
    stop("LocalBusinessOriginalUnavailable")
  }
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
    ) => return Err(InstallationCapacity(issue))
    Err(QueryPlan(@local_values.Plan(_), Some(AcquisitionDeferred))) =>
      return Err(AcquisitionDeferred)
    Err(QueryPlan(@local_values.Plan(_), Some(AcquisitionUnsupported))) =>
      return Err(AcquisitionUnsupported)
    Err(QueryPlan(@local_values.Plan(issue), selection)) => {
      self.original.retain_primary(CommandBusinessQueryCapture(issue))
      stop(
        match selection {
          Some(Installation) => "LocalSourceInstallationChanged"
          Some(Requirement) => "LocalSourceQueryRequirementUnavailable"
          Some(Contracts) => "LocalSourceContractsUnavailable"
          Some(Acquisition | AcquisitionDeferred | AcquisitionUnsupported) =>
            "LocalSourceAcquisitionUnavailable"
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
  Ok(())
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
