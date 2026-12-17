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
fn local_execute_original_publish_resident_source(
  selection : LocalCommandBusinessPreparation,
  settings : LocalHostSettings,
  run : LocalRunInstallation,
  accepted : @local_host.NativeLocalValuesRunDefinition,
  record : @local_host.NativeClientSubmittedIntentRecord,
  prepared : @run_host.PreparedClientProgram,
  request : @run_host.ClientRequestIdentity,
  reference : @local_host.NativeClientSubmissionReference,
  attempt : String,
  sqlite : @local_sqlite.Library,
  policy : @local_host.NativeLocalRunPolicyBinding,
  run_file : String,
) -> String raise ClientStop {
  guard selection.original.business is Some(business) else {
    stop("LocalBusinessOriginalUnavailable")
  }
  let (operation, store, publisher, entry) = match
    selection.capture.prepare_accepted_local_run_publication(
      selection.host,
      policy,
      prepared,
      accepted,
      record,
      {
        request,
        namespace_id: run.namespace_id,
        installation_name: run_file,
        sdk_policy: selection.configuration
        .adopted_sdk()
        .map(value => value.policy),
      },
      Some(() => {
        selection.selection_current(
          selection.host,
          settings,
          selection.environment,
        )
      }),
      () => {
        try {
          let managed_root = local_host_result(
            selection.capture.managed_root_path_in_original_read(),
          ).unwrap_or_else(() => stop("LocalManagedRootRequired"))
          let store = selection.open_store(sqlite, managed_root, run)
          guard business.operation is Some(operation) else {
            stop("LocalBusinessOriginalUnavailable")
          }
          Ok((operation, store, managed_root))
        } catch {
          ClientStop(_) as issue => Err(issue)
        }
      },
      (operation, store, managed_root) => {
        guard selection.configuration.resident_source is Some(source) &&
          business.request_run is Some(managed) &&
          business.store is Some(original_store) &&
          physical_equal(store, original_store) &&
          store.uses_combined_publication() &&
          business.publication_publisher is None &&
          !business.publication_retired &&
          selection.current(selection.host, settings, selection.environment) else {
          return Err(ClientStop("LocalSourceWorkEntryUnavailable"))
        }
        selection.host.prepare_original_resident_source_work(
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
        )
      },
      issue => {
        match issue {
          CompiledRun(original) =>
            local_compiled_run_failure(
              selection,
              original,
              ordinary_values=false,
            )
          Authority => ClientStop("LocalSubmissionAuthorizationDenied")
          RetainPolicy(original) =>
            try {
              local_require_values_policy_originals(selection, Err(original))
              ClientStop("LocalResultPolicyOriginalsUnavailable")
            } catch {
              ClientStop(_) as failure => failure
            }
          CancellationBinding(original) =>
            try {
              let failed : Result[Unit, @local_host.NativeLocalAdoptionIssue] = Err(
                original,
              )
              local_host_result(failed)
              ClientStop("LocalPublicationBindingUnavailable")
            } catch {
              ClientStop(_) as failure => failure
            }
          CancellationInstallation =>
            ClientStop("LocalPublicationBindingUnavailable")
          Publisher(_) => ClientStop("LocalPublisherAuthorityUnavailable")
          Publication(_) => ClientStop("LocalRunStateNeedsReconciliation")
        }
      },
    ) {
    Ok(value) => value
    Err(issue) => raise issue
  }
  business.publication_publisher = Some(publisher)
  let authoring = selection.publication_authoring(prepared)
  let commit_timed = Ref(false)
  defer (if commit_timed.val { native_timing_end(4) })
  let saved = selection.capture.publish_original_local_source_sync(
    entry,
    accepted,
    operation,
    store,
    publisher,
    reference,
    run.result_payload_bytes,
    attempt,
    authoring,
    local_utc_now,
    opened => {
      match opened {
        Ok(work) => business.resident_work = Some(work)
        Err(Open(_, cleanup)) => business.resident_failure = Some(cleanup)
        Err(_) => ()
      }
    },
    stage => {
      match stage {
        BoundPublisher(_) => ()
        BusinessEntered(active) => business.active = active
        ResultContexts(results) => business.publication_results = Some(results)
        RetainedService(service) =>
          business._retained_publication_service = Some(service)
        PreparedSave(save) => business.publication_pending = Some(save)
        CommitEntered => {
          native_timing_begin(4)
          commit_timed.val = true
          business.publication_attempted = true
        }
        CommitObserved(acknowledgement) =>
          match acknowledgement {
            Published(value) => {
              business.publication_result = Some(value)
              native_publication_commit_race_barrier()
            }
            RecordedIndexOnly(value) =>
              business.publication_result = Some(value)
            SaveCancellationConfirmed => {
              business.publication_attempted = false
              business.publication_pending = None
            }
            SaveCancellationCleanupPending =>
              business.publication_attempted = false
            SaveOutcomeUnconfirmed(issue) =>
              business._retained_publication_commit_failure = Some(issue)
          }
        ObservedReceipt(receipt) =>
          business.run_receipt_original = Some(FreshRunReceipt(receipt))
      }
    },
  )
  match saved {
    Ok(value) => value.wire()
    Err(SourceGeometry) => stop("LocalSourcePublicationLimit")
    Err(SourceWork(Open(issue, _) | Work(issue))) =>
      stop(local_resident_source_failure(issue))
    Err(SourceWork(issue)) => stop(local_file_open_failure_message(issue))
    Err(SourceSave(ResultContexts(Retention(_)))) =>
      stop("LocalSourceResultRetentionUnavailable")
    Err(SourceSave(ResultContexts(_))) =>
      stop("LocalSourcePublicationEvidenceUnavailable")
    Err(SourceSave(PublicationService(_))) =>
      stop("LocalPublicationAuthorityUnavailable")
    Err(SourceSave(Prepare(issue))) => {
      business.file_publication_failure = Some(issue)
      if issue is CapturedPublication(primary) {
        local_captured_publication_command_diagnostic(primary)
      }
      stop(local_file_result_publication_failure_message(issue))
    }
    Err(Generation(_)) => stop("LocalGenerationUnavailable")
    Err(BusinessEntry(_)) => stop("LocalBusinessScopeUnavailable")
    Err(BusinessReturn(_)) => stop("LocalBusinessScopeReturnPending")
    Err(Commit(issue)) => {
      local_publication_commit_failure_tags(issue, native_timing_amount)
      stop("LocalPublicationNeedsReconciliation")
    }
    Err(ConfirmedIndexOnly) => stop("LocalPublicationNeedsReconciliation")
    Err(CancelUnconfirmed) => stop("LocalPublicationCleanupPending")
    Err(CancelledTerminal(_)) => stop("LocalCancellationNeedsReconciliation")
    Err(TerminalObservation(Journal(@local_host.AuthorizationDenied))) if publisher.current() &&
      selection.current(selection.host, settings, selection.environment) =>
      stop("LocalRunStateUnavailable")
    Err(Preparation(_) | TerminalMissing | TerminalObservation(_)) =>
      stop("LocalRunStateNeedsReconciliation")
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
