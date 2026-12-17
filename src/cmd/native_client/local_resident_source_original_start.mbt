///|
fn LocalCommandConfiguration::resident_source_installations(
  self : Self,
) -> Array[@local_host.NativeLocalResidentSourceBinding] {
  match self.resident_source {
    Some(original) => original.settings.sources
    None => []
  }
}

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
  guard self.configuration.resident_source is Some(original) &&
    self.original.business is Some(business) &&
    business.request_body is Some(holder) &&
    @local_host.native_client_submitted_preparation(self.preparation)
    is Computation(prepared) else {
    stop("LocalBusinessOriginalUnavailable")
  }
  let source = original.settings
  let sources : Array[@local_host.NativeLocalResidentSourceDeclaration] = self.configuration
    .resident_source_installations()
    .map(installed => {
      source_ref: installed.source_ref,
      source_contract_cid: installed.source_contract_cid,
      database_schema: installed.database_schema,
      table: installed.table,
      memory_bytes: installed.memory_bytes,
      ledger: source.ledger,
      installed_duckdb_planning: None,
    })
  match
    @local_host.prepare_native_local_resident_capture_module(
      parent,
      input,
      prepared,
      request,
      sources,
      source.installed_contracts,
      source.values_body,
      source.fragment_contract_body,
      source.query_contract_body,
      source.evidence_contract_body,
    ) {
    Ok(_) => ()
    Err((@local_values.Plan(_), Some(InstallationCapacity(issue)))) =>
      return Err(issue)
    Err((@local_values.Plan(issue), selection)) => {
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
    Err((@local_values.Limits(issue) | @local_values.Module(issue), _)) => {
      self.original.retain_primary(CommandBusinessQueryPlan(issue))
      stop("LocalModulePreparationUnavailable")
    }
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
  guard self.configuration.resident_source is Some(source) &&
    owner.request_run is Some(managed) &&
    store.uses_combined_publication() else {
    stop("LocalSourceWorkEntryUnavailable")
  }
  match
    self.host.prepare_original_resident_source_work(
      operation,
      settings.principal,
      settings.connection,
      request,
      prepared,
      accepted.compiled,
      accepted.definition,
      managed,
      () => {
        guard @duckdb.load_library(source.settings.duckdb_library)
          is Ok(library) else {
          return Err(ClientStop("LocalSourceLibraryUnavailable"))
        }
        let sources = source.settings.sources.map(installed => {
          installed.physical_source(
            source.settings,
            @source_owner.native_resident_source_physical(library),
            managed_root,
          )
        })
        Ok((source.settings.physical_configuration(sources[0]), sources))
      },
      _ => ClientStop("LocalSourceWorkEntryUnavailable"),
    ) {
    Ok(entry) => entry
    Err(issue) => raise issue
  }
}

///|
fn local_resident_source_failure(
  issue : @source_owner.ResidentSourceComputeIssue,
) -> String {
  match issue {
    UnsupportedGraph => "LocalSourceWorkUnavailable:graph"
    Source(Acquisition(InvalidContracts)) =>
      "LocalSourceWorkUnavailable:contracts"
    Source(Acquisition(Candidate | Selection)) =>
      "LocalSourceWorkUnavailable:acquisition-candidate"
    Source(Binding(_)) => "LocalSourceWorkUnavailable:binding"
    Source(_) => "LocalSourceWorkUnavailable:source"
    Acquisition(_) => "LocalSourceWorkUnavailable:acquisition"
    Execution(_) => "LocalSourceWorkUnavailable:execution"
    Capture => "LocalSourceWorkUnavailable:capture"
    RetainedInput(_) => "LocalSourceWorkUnavailable:retained-input"
    Run(_) => "LocalSourceWorkUnavailable:run"
    Dispatch(InvalidConfiguration) =>
      "LocalSourceWorkUnavailable:dispatch-configuration"
    Dispatch(_) => "LocalSourceWorkUnavailable:dispatch"
    Compute(_) => "LocalSourceWorkUnavailable:compute"
    Capacity(ExecutionLimit) => "LocalSourceWorkUnavailable:execution-limit"
    Capacity(RetentionLimit) => "LocalSourceWorkUnavailable:retention-limit"
    Capacity(_) => "LocalSourceWorkUnavailable:capacity"
    ObservationUnrecorded(_) => "LocalSourceWorkUnavailable:observation"
    _ => "LocalSourceWorkUnavailable"
  }
}
