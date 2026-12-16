///|
fn LocalCommandBusinessPreparation::adopt_resident_request_run(
  self : Self,
  parent : @local_values.ClientRequestPreparation[LocalCommandBusinessInput],
  input : LocalCommandBusinessInput,
  request : @run_host.ClientRequestIdentity,
) -> @local_values.ClientInstalledManagedRun raise ClientStop {
  guard self.configuration.resident_source is Some(original) &&
    self.original.business is Some(business) &&
    business.request_body is Some(holder) &&
    @local_host.native_client_submitted_preparation(self.preparation)
    is Computation(prepared) else {
    stop("LocalBusinessOriginalUnavailable")
  }
  let source = original.settings
  let source_issue : Ref[String?] = Ref(None)
  @local_values.prepare_request_installed_capture_module(
    parent,
    input,
    source.installed_contracts,
    _ => {
      guard @run_host.select_client_direct_acquisition_occurrences(
          prepared, 1000000,
        )
        is Ok(occurrences) else {
        return Err(@local_values.Unsupported)
      }
      let count = @run_host.client_direct_acquisition_occurrence_count(
        occurrences,
      )
      let selected_sources : Map[
        (String, String),
        LocalCommandResidentSourceBinding,
      ] = Map([])
      for binding in source.sources {
        let identity = (binding.source_ref, binding.source_contract_cid)
        if selected_sources.contains(identity) {
          source_issue.val = Some("LocalSourceInstallationChanged")
          return Err(@local_values.ForeignOriginal)
        }
        selected_sources[identity] = binding
      }
      let capacities = []
      let execution_bytes = []
      for occurrence in 0..<count {
        guard @run_host.client_direct_acquisition_occurrence_at(
            occurrences, occurrence,
          )
          is Some((stage, input_index, _)) &&
          @run_host.prepared_client_source_evidence_facts(
            prepared, stage, input_index,
          )
          is Some(evidence) else {
          source_issue.val = Some("LocalSourceQueryRequirementUnavailable")
          return Err(@local_values.Unsupported)
        }
        let facts = @planning.query_source_evidence_fact_values(evidence)
        guard selected_sources.get((facts[0], facts[1])) is Some(binding) else {
          source_issue.val = Some("LocalSourceInstallationChanged")
          return Err(@local_values.ForeignOriginal)
        }
        guard @local_values.prepare_local_query_occurrence_requirement(
            prepared,
            occurrences,
            occurrence,
            source.installed_contracts,
            source.values_body,
            Some(source.fragment_contract_body),
            None,
            duckdb_source_ref=Some(binding.source_ref),
            funded_duckdb=true,
          )
          is Ok(requirement) else {
          source_issue.val = Some("LocalSourceQueryRequirementUnavailable")
          return Err(@local_values.Unsupported)
        }
        guard @planning.query_requirement_source(requirement) ==
          (binding.source_ref, binding.source_contract_cid) else {
          source_issue.val = Some("LocalSourceInstallationChanged")
          return Err(@local_values.ForeignOriginal)
        }
        let selected = match
          @local_values.prepare_client_duckdb_acquisition(
            requirement,
            binding.database_schema,
            binding.table,
            source.query_contract_body,
            source.evidence_contract_body,
            funded_receipt=true,
          ) {
          Ok(value) => value
          Err(issue) => {
            source_issue.val = Some(
              match issue {
                InvalidContracts => "LocalSourceContractsUnavailable"
                Preparation | Candidate | Selection =>
                  "LocalSourceAcquisitionUnavailable"
                _ => "LocalSourceCaptureCapacityUnavailable"
              },
            )
            return Err(@local_values.Unsupported)
          }
        }
        guard @local_values.installed_duckdb_capture_capacity(
            @duckdb_host.native_capture_configuration(selected),
          )
          is Some(capacity) else {
          source_issue.val = Some("LocalSourceCaptureCapacityUnavailable")
          return Err(@local_values.InsufficientCapacity)
        }
        capacities.push(capacity)
        execution_bytes.push(binding.memory_bytes)
      }
      @local_values.prepare_installed_managed_capture_plan(
        prepared,
        request,
        capacities,
        Array::make(count, 0L),
        execution_bytes,
        source.installed_contracts,
        source.values_body,
        Some(source.fragment_contract_body),
        None,
        retained_output=false,
        provider_factory=native_request_provider_factory,
        runtime_admission=true,
        admitted_compute_rows=Some(source.dispatch.capacity.max_rows),
      )
    },
    manifests=native_request_manifests,
    retained_output=false,
    provider_factory=native_request_provider_factory,
  ) catch {
    @local_values.Plan(issue) => {
      self.original.retain_primary(CommandBusinessQueryCapture(issue))
      stop(source_issue.val.unwrap_or("LocalSourcePlanUnavailable"))
    }
    @local_values.Limits(issue) | @local_values.Module(issue) => {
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
  @local_values.begin_request_capture_managed_run(parent, request).unwrap_or_else(() => {
      stop("LocalRequestRunUnavailable")
    },
  )
}

///|
fn LocalCommandResidentSourceSettings::physical_configuration(
  self : Self,
  store_path : String,
) -> (
  @source_owner.ResidentSourceComputeConfiguration,
  Array[@source_owner.ResidentSourceConfiguration],
) raise ClientStop {
  let library = @duckdb.load_library(self.duckdb_library).unwrap_or_else(() => {
    stop("LocalSourceLibraryUnavailable")
  })
  let sources = self.sources.map(binding => @source_owner.ResidentSourceConfiguration::{
    source_ref: binding.source_ref,
    source_contract_cid: binding.source_contract_cid,
    library,
    retained_output_root: None,
    database_path: store_path + "/" + binding.database_file,
    memory_bytes: binding.memory_bytes,
    database_schema: binding.database_schema,
    table: binding.table,
    query_contract_body: self.query_contract_body,
    evidence_contract_body: self.evidence_contract_body,
    fragment_contract_body: self.fragment_contract_body,
    ledger: self.ledger,
  })
  (
    {
      source: sources[0],
      installed_contracts: self.installed_contracts,
      values_body: self.values_body,
      dispatch: self.dispatch,
      estimates: self.estimates,
      search: self.search,
      imports: self.imports,
      transfer_bytes: self.transfer_bytes,
      execution_bytes: self.execution_bytes,
      retained: None,
    },
    sources,
  )
}

///|
fn local_execute_original_publish_resident_source(
  selection : LocalCommandBusinessPreparation,
  settings : LocalHostSettings,
  run : LocalRunInstallation,
  compiled : @run_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  prepared : @run_host.PreparedClientProgram,
  request : @run_host.ClientRequestIdentity,
  reference : @local_host.NativeClientSubmissionReference,
  attempt : String,
  store : @local_store.Store,
  managed_root : String,
) -> String raise ClientStop {
  guard selection.configuration.resident_source is Some(source) &&
    selection.original.business is Some(business) &&
    business.request_run is Some(managed) &&
    business.operation is Some(operation) &&
    business.store is Some(original_store) &&
    physical_equal(store, original_store) &&
    store.uses_combined_publication() &&
    business.publication_publisher is None &&
    !business.publication_retired &&
    selection.current(selection.host, settings, selection.environment) else {
    stop("LocalSourceWorkEntryUnavailable")
  }
  let (graph, _, _, evidence_entries) = @local_values.installed_managed_capture_publication_geometry_original(
    managed, prepared, request,
  ).unwrap_or_else(() => stop("LocalSourcePublicationLimit"))
  let limits = @local_values.installed_managed_publication_limits(
    managed,
    prepared,
    local_values_publication_payload_limit(run),
  ).unwrap_or_else(() => stop("LocalSourcePublicationLimit"))
  // Apply the original installation preflight to each selected Source before
  // loading the configured library. The acquired Work still checks current
  // permission at the same claim and per-Source physical open boundaries.
  let requirements = @local_values.installed_managed_capture_duckdb_requirements_original(
    managed, prepared, request,
  ).unwrap_or_else(() => stop("LocalSourceWorkEntryUnavailable"))
  let authorized : Set[String] = Set([])
  for requirement in requirements {
    let (resource, _) = @planning.query_requirement_source(requirement)
    if !authorized.contains(resource) {
      guard selection.capture.authorize_in_original_read({
          principal: settings.principal,
          connection: settings.connection,
          resource,
          operation: "read",
        })
        is Ok(Allow(_)) else {
        stop("LocalSourceWorkEntryUnavailable")
      }
      authorized.insert(resource)
    }
  }
  let (configuration, sources) = source.settings.physical_configuration(
    managed_root,
  )
  let entry = selection.host
    .prepare_original_resident_source_work(
      operation,
      settings.principal,
      settings.connection,
      request,
      prepared,
      compiled,
      definition,
      managed,
      configuration,
      sources,
    )
    .unwrap_or_else(() => stop("LocalSourceWorkEntryUnavailable"))
  let publisher = selection
    .bind_original_publisher(operation, settings, request, definition, store)
    .unwrap_or_else(() => stop("LocalPublisherAuthorityUnavailable"))
  business.publication_publisher = Some(publisher)
  let terminal = publisher.atomic_values_terminal(reference)
  let authoring = selection.publication_authoring(prepared)
  let now = local_utc_now()
  let intent : @local_publication.NativeRunPublicationIntent = {
    namespace_id: run.namespace_id,
    authority_scope_cid: @run_host.client_request_authority_scope_cid(request),
    publication_policy_cid: publisher.publication_policy_cid(),
    publication_target_cid: run.store_authority_cid,
    requested_at: now,
  }
  let occurrence : @local_publication.NativeRunPublicationOccurrence = {
    attempt_id: attempt,
    fence_cid: publisher
    .sample_original_generation_cid()
    .unwrap_or_else(() => stop("LocalGenerationUnavailable")),
    external_idempotency_key: None,
    started_at: now,
    committed_at: now,
  }
  let generations = []
  for _ in 0..<@strategy.graph_result_count(graph) {
    generations.push(
      publisher
      .sample_original_generation_cid()
      .unwrap_or_else(() => stop("LocalGenerationUnavailable")),
    )
  }
  business.active = true
  operation
  .enter_business_from_original_read()
  .unwrap_or_else(() => stop("LocalBusinessScopeUnavailable"))
  let work = match entry.open(attempt, local_utc_now, store) {
    Ok(work) => {
      business.resident_work = Some(work)
      work
    }
    Err(Open(issue, cleanup)) => {
      business.resident_failure = Some(cleanup)
      stop(local_resident_source_failure(issue))
    }
    Err(issue) => stop(local_file_open_failure_message(issue))
  }
  for
    task in @strategy.graph_captured_prefix(graph)..<@strategy.graph_task_count(
      graph,
    ) {
    match work.execute_task(task) {
      Ok(_) => ()
      Err(Work(issue)) => stop(local_resident_source_failure(issue))
      Err(issue) => stop(local_file_open_failure_message(issue))
    }
  }
  let original = work
    .publication_original(limits, 65536, 8192, 64)
    .unwrap_or_else(() => stop("LocalSourcePublicationEvidenceUnavailable"))
  let policy = original.data_policy_cid
  let retention = @publication.issue_result_retention_for_data_policy(
    run.retention,
    policy,
    8192,
    64,
    8,
  ).unwrap_or_else(() => stop("LocalSourceResultRetentionUnavailable"))
  let results : Array[@local_publication.NativeCapturedResultPublicationContext] = generations.map(generation => {
      retention,
      computation_contract_cid: @publication.publication_contract_identity(
        @run_host.client_compiled_run_plan(compiled),
      ),
      input_relation_cids: original.input_relation_cids,
      scope_cid: @publication.publication_contract_identity(definition),
      effective_data_policy_cid: policy,
      store_authority_cid: run.store_authority_cid,
      material_generation_cid: generation,
      max_payload_bytes: run.result_payload_bytes,
    },
  )
  business.publication_results = Some(results)
  let service = entry
    .install_publication_service(work, publisher, terminal, 65536, 8192, 64)
    .unwrap_or_else(() => stop("LocalPublicationAuthorityUnavailable"))
  business._retained_publication_service = Some(service)
  let pending = match
    work.prepare_local_publication(
      service, results, authoring, intent, occurrence, limits, 65536, 8192, 64,
    ) {
    Ok(value) => value
    Err(CapturedPublication(Prepare(Output(_, SaveCancelled)))) =>
      return local_finish_original_cancelled_save(
        selection, reference, business, operation, publisher, compiled,
      )
    Err(issue) => {
      business.file_publication_failure = Some(issue)
      if issue is CapturedPublication(primary) {
        local_captured_publication_command_diagnostic(primary)
      }
      stop(local_file_result_publication_failure_message(issue))
    }
  }
  business.publication_pending = Some(pending)
  local_commit_original_publication(
    selection,
    settings,
    request,
    reference,
    business,
    operation,
    publisher,
    pending,
    evidence_entries,
    compiled,
    terminal=Some(terminal),
  )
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
