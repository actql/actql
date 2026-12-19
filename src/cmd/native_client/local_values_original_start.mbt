///|
fn local_compiled_run_failure(
  selection : LocalCommandBusinessPreparation,
  issue : @local_host.NativeLocalCompiledRunIssue,
  ordinary_values~ : Bool,
) -> ClientStop {
  match issue {
    ConfigurationPreparation(original) if !ordinary_values =>
      ClientStop(local_host_issue(original))
    PolicyPreparation(original)
    | ConfigurationPreparation(original)
    | Acceptance(original) => {
      let message = if issue is Acceptance(_) {
        "LocalRunAdmissionUnavailable"
      } else {
        "LocalRunPolicyPreparationUnavailable"
      }
      let failed : Result[Unit, @local_host.NativeLocalAdoptionIssue] = Err(
        original,
      )
      try {
        local_business_policy_result(selection, failed) |> ignore
        ClientStop(message)
      } catch {
        ClientStop(_) as failure => failure
      }
    }
    RetentionUnavailable => ClientStop("LocalResultRetentionUnavailable")
    EffectCompilation if !ordinary_values =>
      ClientStop("LocalBusinessProgramUnavailable")
    EffectCompilation | CompiledRunUnavailable =>
      ClientStop("LocalCompiledRunNotReady")
    SourceSerializationUnavailable =>
      ClientStop("LocalSerializationExecutionUnavailable")
    ResultPolicyUnavailable => ClientStop("LocalValuesResultPolicyNotAdmitted")
    DefinitionUnavailable => ClientStop("LocalRunDefinitionNotReady")
    SourceInstallationCapacity(_) | SourcePreparationRefused(_) =>
      ClientStop("LocalSourceCaptureCapacityUnavailable")
    SourceRefusalAuthority => ClientStop("LocalSubmissionAuthorizationDenied")
    SourceRefusalWrite(issue) => {
      local_report_submission_failure(issue)
      ClientStop("LocalSubmissionAcceptanceUnknown")
    }
  }
}

///|
fn local_original_publication_issue(
  selection : LocalCommandBusinessPreparation,
  settings : LocalHostSettings,
  business : LocalCommandBusinessOriginal,
  issue : @local_host.NativeLocalValuesExecutionPublicationIssue,
) -> ClientStop {
  let message = match issue {
    Generation(_) => "LocalGenerationUnavailable"
    BusinessEntry(_) => "LocalBusinessScopeUnavailable"
    BusinessReturn(_) => "LocalBusinessScopeReturnPending"
    Preparation(Limits) => "LocalValuesPublicationLimit"
    ValuesWork(None) => "LocalValuesExecutionProfileNotSupported"
    ValuesWork(Some(original)) => {
      local_values_command_diagnostic(original)
      local_values_failure_tags(original, native_timing_amount)
      local_values_capacity_message(
        "LocalOriginalValuesWorkUnavailable", original,
      )
    }
    Preparation(Invocation(_)) => "LocalValuesPublicationEvidenceUnavailable"
    Preparation(Service(original)) => {
      business.publication_failure = Some(original)
      "LocalPublicationAuthorityUnavailable"
    }
    Preparation(Prepare(original)) => {
      business.publication_failure = Some(original)
      local_publication_failure_tags(original, native_timing_amount)
      if original is Publication(captured) {
        local_captured_publication_command_diagnostic(captured)
      }
      local_values_publication_failure_message(original)
    }
    ConfirmedIndexOnly => "LocalPublicationNeedsReconciliation"
    CancelUnconfirmed => "LocalPublicationCleanupPending"
    Commit(original) => {
      local_publication_commit_failure_tags(original, native_timing_amount)
      "LocalPublicationNeedsReconciliation"
    }
    CancelledTerminal(_) => "LocalCancellationNeedsReconciliation"
    TerminalObservation(Journal(@local_host.AuthorizationDenied)) if business.publication_publisher
      is Some(publisher) &&
      publisher.current() &&
      selection.current(selection.host, settings, selection.environment) =>
      "LocalRunStateUnavailable"
    SourceGeometry => "LocalSourcePublicationLimit"
    SourceWork(original) if selection.resident_source is Some(_) &&
      original.resident_failure_suffix() is Some(suffix) =>
      "LocalSourceWorkUnavailable" + suffix
    SourceWork(original) => local_file_open_failure_message(original)
    SourceSave(ResultContexts(Retention(_))) =>
      "LocalSourceResultRetentionUnavailable"
    SourceSave(ResultContexts(_)) => "LocalSourcePublicationEvidenceUnavailable"
    SourceSave(PublicationService(_)) => "LocalPublicationAuthorityUnavailable"
    SourceSave(Prepare(original)) => {
      business.file_publication_failure = Some(original)
      if original is CapturedPublication(primary) {
        local_captured_publication_command_diagnostic(primary)
      }
      local_file_result_publication_failure_message(original)
    }
    TerminalMissing | TerminalObservation(_) | TerminalRetention(_) =>
      "LocalRunStateNeedsReconciliation"
  }
  ClientStop(message)
}

///|
async fn local_run_prepared_computation(
  selection : LocalCommandBusinessPreparation,
  settings : LocalHostSettings,
  sqlite : @local_sqlite.Library,
  policy : @local_host.NativeLocalRunPolicyBinding,
  run : LocalRunInstallation,
  prepared : @run_host.PreparedClientProgram,
  request : @run_host.ClientRequestIdentity,
  original : @local_host.NativeClientSubmittedIntentRecord,
  attempt : String,
  observe : () -> String raise ClientStop,
  profile : @local_host.NativeLocalSubmissionProfile,
  model : LocalCommandModelCompilation?,
) -> String raise ClientStop {
  guard selection.original.business is Some(business) else {
    stop("LocalBusinessOriginalUnavailable")
  }
  let source = !profile.source_free
  let installation_name = settings.run_file.unwrap_or_else(() => {
    stop("LocalRunInstallationRequired")
  })
  let publication_timed = Ref(false)
  defer (if publication_timed.val { native_timing_end(3) })
  let commit_timed = Ref(false)
  defer (if commit_timed.val { native_timing_end(4) })
  let special = if profile.special {
    Some(
      selection.special_run_execution(
        settings,
        run,
        prepared,
        request,
        @local_host.native_client_submitted_intent_reference(original),
        attempt,
        business,
        profile,
        model,
      ),
    )
  } else {
    None
  }
  let saved = selection.capture.run_original_local_work(
    selection.host,
    policy,
    prepared,
    {
      original,
      attempt,
      preparation: selection.preparation,
      request,
      namespace_id: run.namespace_id,
      result_payload_bytes: run.result_payload_bytes,
      installation_name,
      sdk_policy: selection.configuration
      .adopted_sdk()
      .map(value => value.policy),
    },
    {
      clock: () => @env.now().to_double(),
      issue_time: local_utc_now(),
      publication_time: local_utc_now,
      compile: retention => {
        Ok(selection.request_compilation({ ..run, retention, })) catch {
          ClientStop(_) as issue => Err(issue)
        }
      },
      adopt: admitted => {
        try {
          if selection.adopt_request_run(
              request,
              admitted.compiled,
              admitted.definition,
            )
            is Err(issue) {
            return Err(InstallationCapacity(issue))
          }
          Ok(business.request_run)
        } catch {
          ClientStop(_) as issue => Err(CallbackFailed(issue))
        }
      },
      observe: () => {
        Ok(observe()) catch {
          ClientStop(_) as issue => Err(issue)
        }
      },
      selection_current: Some(() => {
        selection.selection_current(
          selection.host,
          settings,
          selection.environment,
        )
      }),
      open_store: () => {
        try {
          if profile.special &&
            selection.configuration.adopted_sdk() is None &&
            settings.read_file is Some(file) {
            let bytes = local_host_result(
              selection.capture.selected_configuration_in_original_read(file),
            )
            local_read_installation_or_stop(
              @utf8.decode(bytes) catch {
                _ => stop("InvalidLocalReadPolicyOriginal")
              },
            )
            |> ignore
          }
          let managed = local_host_result(
            selection.capture.managed_root_path_in_original_read(),
          ).unwrap_or_else(() => stop("LocalManagedRootRequired"))
          let store = selection.open_store(sqlite, managed, run)
          let operation = business.operation.unwrap_or_else(() => {
            stop("LocalBusinessOriginalUnavailable")
          })
          Ok((operation, store))
        } catch {
          ClientStop(_) as issue => Err(issue)
        }
      },
      before_publisher: Some(() => {
        native_timing_begin(3)
        publication_timed.val = true
        if business.publication_publisher is Some(_) ||
          business.publication_retired ||
          !selection.current(selection.host, settings, selection.environment) {
          return Err(ClientStop("LocalBusinessOriginalUnavailable"))
        }
        Ok(())
      }),
      authoring: () => {
        Ok(selection.publication_authoring(prepared)) catch {
          ClientStop(_) as issue => Err(issue)
        }
      },
      retain: stage => {
        business.retain_original_values_publication_stage(stage, () => {
          native_timing_begin(4)
          commit_timed.val = true
        })
      },
      finish: (_, saved, work_issue) => {
        match work_issue {
          Some(issue) => Err(issue)
          None => Ok(saved.wire())
        }
      },
      refuse: issue => {
        match issue {
          CompiledRun(original) =>
            local_compiled_run_failure(
              selection,
              original,
              ordinary_values=!source && !profile.special,
            )
          Authority => ClientStop("LocalSubmissionAuthorizationDenied")
          RetainPolicy(original) =>
            try {
              local_require_values_policy_originals(selection, Err(original))
              ClientStop("LocalResultPolicyOriginalsUnavailable")
            } catch {
              ClientStop(_) as failure => failure
            }
          CancellationInstallation =>
            ClientStop("LocalPublicationBindingUnavailable")
          CancellationBinding(original) if profile.special =>
            ClientStop(local_host_issue(original))
          CancellationBinding(original) => {
            let failed : Result[Unit, @local_host.NativeLocalAdoptionIssue] = Err(
              original,
            )
            try {
              local_host_result(failed)
              ClientStop("LocalPublicationBindingUnavailable")
            } catch {
              ClientStop(_) as failure => failure
            }
          }
          Publisher(original) => {
            if !profile.special || !source {
              local_report_publisher_binding_issue(original)
            }
            ClientStop("LocalPublisherAuthorityUnavailable")
          }
          Publication(issue) =>
            local_original_publication_issue(
              selection, settings, business, issue,
            )
        }
      },
    },
    {
      resident: if selection.resident_source is Some(_) {
        Some({
          prepare: (accepted, operation, store) => {
            Ok(
              selection.prepare_resident_source_entry(
                business,
                settings,
                request,
                prepared,
                accepted,
                operation,
                store,
                selection.configuration.settings.state_parent,
              ),
            ) catch {
              ClientStop(_) as issue => Err(issue)
            }
          },
          compute: None,
          original: business.resident,
        })
      } else {
        None
      },
      file: if (
          selection.file_source is Some(_) ||
          selection.resident_source is Some(_)
        ) &&
        selection.normalization is Some(normalization) {
        Some({
          stop: None,
          yield_turn: () => true,
          normalization,
          original: business.file,
          prepare: (accepted, publisher) => {
            Ok(
              selection.prepare_file_work_entry(
                prepared,
                accepted.compiled,
                accepted.definition,
                request,
                publisher,
              ),
            ) catch {
              ClientStop(_) as issue => Err(issue)
            }
          },
        })
      } else {
        None
      },
      values: run.source_free.map(installed => {
        result_policy_cid: installed.result_policy_cid,
        result_policy_wire: installed.result_policy_wire,
        installed_contracts: selection.installed_contracts,
        values_body: installed.values_body,
        fragment_body: installed.fragment_body,
        ordered_body: installed.ordered_body,
        requirements: selection.requirements,
        borrow_managed: () => {
          if business.values_work is Some(_) ||
            business.values_failure is Some(_) ||
            selection.original.closing ||
            selection.original.closed {
            Err(ClientStop("LocalBusinessOriginalUnavailable"))
          } else {
            Ok(business.request_run)
          }
        },
        retain_work: result => {
          match result {
            Ok(work) => business.values_work = Some(work)
            Err(failure) => business.values_failure = Some(failure)
          }
        },
      }),
    },
    special~,
  )
  match saved {
    Ok(value) => value
    Err(issue) => raise issue
  }
}

///|
fn LocalCommandBusinessPreparation::special_run_execution(
  self : Self,
  settings : LocalHostSettings,
  installation : LocalRunInstallation,
  prepared : @run_host.PreparedClientProgram,
  request : @run_host.ClientRequestIdentity,
  reference : @local_host.NativeClientSubmissionReference,
  attempt : String,
  owner : LocalCommandBusinessOriginal,
  profile : @local_host.NativeLocalSubmissionProfile,
  model : LocalCommandModelCompilation?,
) -> @local_host.NativeLocalSpecialRun[String, ClientStop] {
  let values = installation.source_free
  let materials = Ref(None)
  {
    source_free_result_policy: values.map(value => {
      (value.result_policy_cid, value.result_policy_wire)
    }),
    compile: retention => {
      Ok(
        match model {
          Some(value) => @run_host.Tasks(value.plan.compilation)
          None => self.request_compilation({ ..installation, retention, })
        },
      ) catch {
        ClientStop(_) as issue => Err(issue)
      }
    },
    adopt: run => {
      try {
        if model is Some(value) {
          materials.val = Some(
            self.prepare_model_run(value, request, run.compiled, run.definition),
          )
        } else if self.adopt_request_run(request, run.compiled, run.definition)
          is Err(issue) {
          return Err(InstallationCapacity(issue))
        }
        Ok(owner.request_run)
      } catch {
        ClientStop(_) as issue => Err(CallbackFailed(issue))
      }
    },
    infer_materials: model.map(_ => () => materials.val),
    prepare: (admitted, _, store) => {
      try {
        guard owner.store is Some(original_store) &&
          physical_equal(store, original_store) else {
          stop("LocalBusinessOriginalUnavailable")
        }
        let { compiled, definition, retention, } = admitted
        let run = { ..installation, retention, }
        if model is None {
          guard owner.request_run is Some(managed) &&
            !owner.terminal_content_selected else {
            stop("LocalBusinessOriginalUnavailable")
          }
          let normalization = self.normalization.unwrap_or_else(() => {
            stop("LocalOriginalNormalizationNotInstalled")
          })
          let entries = @local_values.terminal_serialization_evidence_entries(
            managed,
          ).unwrap_or_else(() => stop("LocalContentPublicationLimit"))
          return Ok(execution => {
            Ok(
              local_execute_original_publish_terminal_content(
                self,
                settings,
                run,
                compiled,
                prepared,
                request,
                reference,
                attempt,
                owner,
                execution.operation,
                execution.publisher,
                managed,
                normalization,
                entries,
              ),
            ) catch {
              ClientStop(_) as issue => Err(issue)
            }
          })
        }
        guard owner.model_run is Some(model) else {
          stop("LocalBusinessOriginalUnavailable")
        }
        self.prepare_configured_model_works(owner, request, run, store)
        let values_publication = if profile.source_free {
          values.map(values => {
            local_values_publication_payload_limit(run) |> ignore
            values.result_policy_cid
          })
        } else {
          None
        }
        Ok(execution => {
          let { accepted, operation, publisher, .. } = execution
          try {
            if values_publication is Some(result_policy_cid) {
              Ok(
                local_execute_original_publish_model_values(
                  self, settings, run, compiled, definition, prepared, request, reference,
                  attempt, owner, operation, publisher, model, accepted, result_policy_cid,
                ),
              )
            } else {
              Ok(
                local_execute_original_publish_model_file(
                  self, settings, run, compiled, definition, prepared, request, reference,
                  attempt, store, owner, operation, publisher, model, accepted,
                ),
              )
            }
          } catch {
            ClientStop(_) as issue => Err(issue)
          }
        })
      } catch {
        ClientStop(_) as issue => Err(issue)
      }
    },
  }
}

///|
// The selected caller retains every original child before a fallible call.
// The outer command closes them after its borrowed callback returns; an
// application exception must not run Store/Compute cleanup in the wrong scope.
async fn local_execute_original_publish_model_values(
  selection : LocalCommandBusinessPreparation,
  settings : LocalHostSettings,
  run : LocalRunInstallation,
  compiled : @run_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  prepared : @run_host.PreparedClientProgram,
  request : @run_host.ClientRequestIdentity,
  reference : @local_host.NativeClientSubmissionReference,
  attempt : String,
  business : LocalCommandBusinessOriginal,
  operation : @local_host.NativeLocalStoreOperation,
  publisher : @local_host.NativeLocalPublisherBinding,
  model : LocalCommandModelRun,
  accepted : @local_host.NativeClientSubmittedIntentRecord,
  result_policy_cid : String,
) -> String raise ClientStop {
  let authoring = selection.publication_authoring(prepared)
  let (intent, occurrence) = publisher
    .original_values_publication_intent(attempt, local_utc_now())
    .unwrap_or_else(() => stop("LocalGenerationUnavailable"))
  let model_wait_driver = selection.original.configured_model_wait_driver(
    selection, business, operation, accepted,
  )
  // The original execution was admitted before epoch/Run admission. Record
  // this attempt before suspending the parent; Err never proves non-entry.
  business.active = true
  operation
  .enter_business_from_original_read()
  .unwrap_or_else(() => stop("LocalBusinessScopeUnavailable"))
  let work = match
    selection.open_values_work(
      run,
      compiled,
      definition,
      request,
      reference,
      model_wait_driver~,
    ) {
    Ok(value) => value
    Err(waiting) => {
      command_preparation_result(
        operation
        .return_business_to_original_read()
        .map_err(issue => CommandStoreOperation(issue)),
      )
      business.active = false
      return waiting
    }
  }
  guard business.model_work.get(0) is Some(leader) else {
    stop("LocalOriginalModelUnavailable")
  }
  let commit_timed = Ref(false)
  defer (if commit_timed.val { native_timing_end(4) })
  let published = selection.capture.publish_completed_original_model_values(
    operation,
    publisher,
    reference,
    { compiled, definition, retention: run.retention, },
    work,
    leader,
    business.model_work,
    model.owner.graphs(),
    result_policy_cid,
    run.result_payload_bytes,
    authoring,
    intent,
    occurrence,
    stage => {
      business.retain_original_values_publication_stage(stage, () => {
        native_timing_begin(4)
        commit_timed.val = true
      })
    },
    issue => {
      selection.original.retain_primary(CommandBusinessModel(issue))
      ClientStop("LocalOriginalModelExecutionUnavailable")
    },
    issue => {
      local_original_publication_issue(selection, settings, business, issue)
    },
  )
  match published {
    Ok(saved) => saved.wire()
    Err(issue) => raise issue
  }
}

///|
extern "C" fn native_publication_commit_race_barrier() = "actql_native_publication_commit_race_barrier"

///|
fn local_commit_original_publication(
  selection : LocalCommandBusinessPreparation,
  settings : LocalHostSettings,
  reference : @local_host.NativeClientSubmissionReference,
  business : LocalCommandBusinessOriginal,
  operation : @local_host.NativeLocalStoreOperation,
  publisher : @local_host.NativeLocalPublisherBinding,
  pending : @local_publication.NativePreparedCapturedRunPublication,
  evidence_entries : Int32,
  compiled : @run_host.ClientCompiledRun,
  terminal~ : @local_host.NativeAtomicValuesTerminal? = None,
  model~ : @local_host.NativeClientMockModelWork? = None,
) -> String raise ClientStop {
  let timing = Ref(false)
  defer (if timing.val { native_timing_end(4) })
  let observation : @local_host.NativeLocalPublicationObservation = match
    terminal {
    Some(original) => Atomic(original)
    None => SavedRead(local_utc_now, () => @env.now().to_double())
  }
  match
    selection.capture.finish_original_local_publication(
      publisher,
      reference,
      compiled,
      pending,
      observation,
      evidence_entries,
      stage => {
        business.retain_original_values_publication_stage(stage, () => {
          native_timing_begin(4)
          timing.val = true
        })
      },
      model~,
      operation=Some(operation),
      terminal_content=business.terminal_content_custody,
    ) {
    Ok(saved) => saved.wire()
    Err(issue) =>
      raise local_original_publication_issue(
        selection, settings, business, issue,
      )
  }
}

///|
fn local_finish_original_cancelled_save(
  selection : LocalCommandBusinessPreparation,
  reference : @local_host.NativeClientSubmissionReference,
  business : LocalCommandBusinessOriginal,
  operation : @local_host.NativeLocalStoreOperation,
  publisher : @local_host.NativeLocalPublisherBinding,
  compiled : @run_host.ClientCompiledRun,
  model~ : @local_host.NativeClientMockModelWork? = None,
) -> String raise ClientStop {
  match
    selection.capture.finish_original_pure_cancelled(
      publisher,
      reference,
      compiled,
      model~,
      operation=if business.active { Some(operation) } else { None },
      terminal_content=business.terminal_content_custody,
      retain=stage => {
        business.retain_original_values_publication_stage(stage, () => ())
      },
    ) {
    Ok(saved) => saved.wire()
    Err(issue) => local_stop_original_publication(issue)
  }
}

///|
fn[T] local_stop_original_publication(
  issue : @local_host.NativeLocalValuesExecutionPublicationIssue,
) -> T raise ClientStop {
  match issue {
    BusinessReturn(_) => stop("LocalBusinessScopeReturnPending")
    CancelUnconfirmed => stop("LocalPublicationCleanupPending")
    CancelledTerminal(_) => stop("LocalCancellationNeedsReconciliation")
    _ => stop("LocalRunStateNeedsReconciliation")
  }
}

///|
fn LocalCommandBusinessOriginal::retain_original_values_publication_stage(
  business : Self,
  stage : @local_host.NativeLocalValuesPublicationStage,
  commit_timing : () -> Unit,
) -> Unit {
  match stage {
    BoundPublisher(publisher) =>
      business.publication_publisher = Some(publisher)
    ResultContexts(contexts) => business.publication_results = Some(contexts)
    BusinessEntered(entered) => business.active = entered
    RetainedService(service) =>
      business._retained_publication_service = Some(service)
    PreparedSave(pending) => business.publication_pending = Some(pending)
    CommitEntered => {
      commit_timing()
      business.publication_attempted = true
    }
    CommitObserved(acknowledgement) =>
      match acknowledgement {
        Published(value) => {
          business.publication_result = Some(value)
          native_publication_commit_race_barrier()
        }
        RecordedIndexOnly(value) => business.publication_result = Some(value)
        SaveCancellationConfirmed => {
          business.publication_attempted = false
          business.publication_pending = None
        }
        SaveCancellationCleanupPending => business.publication_attempted = false
        SaveOutcomeUnconfirmed(issue) =>
          business._retained_publication_commit_failure = Some(issue)
      }
    ObservedReceipt(receipt) =>
      business.run_receipt_original = Some(FreshRunReceipt(receipt))
    AbandonedTerminalContent => business.terminal_content_custody = None
  }
}
