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
    SourceInstallationCapacity(_) =>
      ClientStop("LocalSourceCaptureCapacityUnavailable")
    SourcePreparationRefused((code, classification)) =>
      local_recorded_preparation_refusal(
        code,
        classification,
        describe_plain=false,
      )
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
    Preparation(Limits) if business.terminal_content_selected =>
      "LocalContentPublicationLimit"
    Preparation(Limits) => "LocalValuesPublicationLimit"
    ValuesWork(None) => "LocalValuesExecutionProfileNotSupported"
    ValuesWork(Some(original)) => {
      local_values_command_diagnostic(original)
      local_values_failure_tags(original, native_timing_amount)
      local_values_capacity_message(
        "LocalOriginalValuesWorkUnavailable", original,
      )
    }
    Preparation(Invocation(original)) => {
      business.publication_failure = Some(original)
      "LocalValuesPublicationEvidenceUnavailable"
    }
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
    TerminalContent(original) =>
      local_terminal_content_stop(original) catch {
        ClientStop(value) => value
      }
    TerminalMissing | TerminalObservation(_) | TerminalRetention(_) =>
      "LocalRunStateNeedsReconciliation"
  }
  ClientStop(message)
}

///|
// A saved deterministic range refusal can be presented as Run state while the
// command still exits unsuccessfully after stdout and cleanup.
let command_saved_sum_refusal_exit : Ref[Bool] = Ref(false)

///|
fn local_confirmed_sum_refusal(
  saved : @local_host.NativeClientSavedRunState,
) -> Bool {
  guard saved.is_unpublished_terminal() &&
    saved.owner_observation()
    is Some({ status: Failed, physical_stop_confirmed: true, .. }) else {
    return false
  }
  let (code, _) = @execution.signed64_sum_overflow_diagnostic()
  let cursor = local_input_cursor(saved.wire()) catch {
    ClientStop(_) => return false
  }
  guard @decode.open_object(cursor) is Ok(root) &&
    @decode.lookup(root, "terminal_error") is Some(error) &&
    @decode.open_object(error) is Ok(error) &&
    @decode.lookup(error, "code") is Some(original) else {
    return false
  }
  @decode.text(original) is Ok(value) && value == code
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
      compile: retention => {
        Ok(selection.request_compilation({ ..run, retention, })) catch {
          ClientStop(_) as issue => Err(issue)
        }
      },
      adopt: admitted => {
        try {
          if selection.adopt_request_run(request, admitted) is Err(issue) {
            return Err(issue)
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
      authoring: selection.authoring,
      retain: stage => {
        business.retain_original_values_publication_stage(stage, () => {
          native_timing_begin(4)
          commit_timed.val = true
        })
      },
      finish: (_, saved, work_issue) => {
        match work_issue {
          Some(_) if local_confirmed_sum_refusal(saved) => {
            command_saved_sum_refusal_exit.val = true
            Ok(saved.wire())
          }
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
          Authoring => ClientStop("LocalAuthoringEvidenceUnavailable")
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
          installations: [],
          prepare: (accepted, operation, store, _) => {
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
      file: if source &&
        !profile.special &&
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
        } else if self.adopt_request_run(request, run) is Err(issue) {
          return Err(issue)
        }
        Ok(owner.request_run)
      } catch {
        ClientStop(_) as issue => Err(CallbackFailed(issue))
      }
    },
    infer_materials: model.map(_ => () => materials.val),
    model_project_source: model.bind(_ => {
      owner.file.selected_project_model_source(self.model_source)
    }),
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
          return Ok(execution => {
            try {
              let authoring = self.publication_authoring(prepared)
              owner.terminal_content_selected = true
              let commit_timed = Ref(false)
              defer (if commit_timed.val { native_timing_end(4) })
              self.capture
              .publish_original_terminal_content(
                execution,
                prepared,
                managed,
                reference,
                attempt,
                run.result_payload_bytes,
                normalization,
                authoring,
                local_utc_now,
                () => @env.now().to_double(),
                stage => {
                  owner.retain_original_values_publication_stage(stage, () => {
                    native_timing_begin(4)
                    commit_timed.val = true
                  })
                },
              )
              .map(saved => saved.wire())
              .map_err(issue => {
                local_original_publication_issue(self, settings, owner, issue)
              })
            } catch {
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
          let { accepted, operation, publisher, store, .. } = execution
          Ok(
            local_publish_original_model_execution(
              self, settings, run, compiled, definition, prepared, request, reference,
              attempt, owner, operation, publisher, store, model, accepted, values_publication,
            ),
          ) catch {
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
enum LocalOriginalModelInputs {
  Values(String)
  Files(@local_host.NativeClientRelationFileWorkEntry, Array[String])
}

///|
// The selected caller retains every original child before a fallible call.
// The outer command closes them after its borrowed callback returns; an
// application exception must not run Store/Compute cleanup in the wrong scope.
async fn local_publish_original_model_execution(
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
  store : @local_store.Store,
  model : LocalCommandModelRun,
  accepted : @local_host.NativeClientSubmittedIntentRecord,
  result_policy_cid : String?,
) -> String raise ClientStop {
  let authoring = selection.publication_authoring(prepared)
  let (intent, occurrence) = publisher
    .original_values_publication_intent(attempt, local_utc_now())
    .unwrap_or_else(() => stop("LocalGenerationUnavailable"))
  let inputs = match result_policy_cid {
    Some(policy) => Values(policy)
    None => {
      let (entry, generations) = selection.prepare_file_work_entry(
        prepared, compiled, definition, request, publisher,
      )
      Files(entry, generations)
    }
  }
  errdefer (if inputs is Files(_, _) { business.file.cancel_unclaimed_entry() })
  let model_wait_driver = selection.original.configured_model_wait_driver(
    selection,
    business,
    operation,
    publisher,
    accepted,
    run.store_record_bytes,
  )
  // The original execution was admitted before epoch/Run admission. Record
  // this attempt before suspending the parent; Err never proves non-entry.
  business.active = true
  operation
  .enter_business_from_original_read()
  .unwrap_or_else(() => stop("LocalBusinessScopeUnavailable"))
  let work = match inputs {
    Files(entry, generations) => {
      let driver = model_wait_driver.unwrap_or_else(() => {
        selection.configured_model_task_driver(business, model, run, reference)
      })
      match
        business.file.drive_original_whole_model(
          selection.host,
          operation,
          store,
          entry,
          generations,
          attempt,
          local_utc_now,
          driver,
          model.owner,
          business.model_work,
          run.retention,
          issue => {
            selection.original.retain_primary(CommandBusinessModel(issue))
          },
          settlement_reference=Some(reference),
          content_publication=Some(
            (
              publisher,
              stage => {
                business.retain_original_values_publication_stage(stage, () => {
                  ()
                })
              },
            ),
          ),
        ) {
        Ok(work) => work
        Err(issue) => stop(local_file_open_failure_message(issue))
      }
    }
    Values(policy) =>
      match
        selection.open_values_work(
          run,
          compiled,
          definition,
          request,
          reference,
          publisher,
          model_wait_driver~,
        ) {
        Ok(work) => @local_host.CompletedOriginalModelValues(work, policy)
        Err(waiting) => @local_host.WaitingOriginalModel(waiting)
      }
  }
  if work is @local_host.WaitingOriginalModel(waiting) {
    command_preparation_result(
      operation
      .return_business_to_original_read()
      .map_err(issue => CommandStoreOperation(issue)),
    )
    business.active = false
    return waiting
  }
  let prepared_normalization = if inputs is Files(_, _) {
    local_values_publication_payload_limit(run) |> ignore
    Some(
      selection.normalization.unwrap_or_else(() => {
        stop("LocalOriginalNormalizationNotInstalled")
      }),
    )
  } else {
    None
  }
  let commit_timed = Ref(false)
  defer (if commit_timed.val { native_timing_end(4) })
  let published = selection.capture.publish_completed_original_model(
    operation,
    publisher,
    reference,
    { compiled, definition, retention: run.retention, },
    work,
    business.model_work,
    model.owner.graphs(),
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
      match (work, issue) {
        (
          @local_host.CompletedOriginalWholeModelFiles(_, _),
          SourceSave(PublicationService(cause)),
        ) => {
          business.file_publication_failure = Some(cause)
          ClientStop("LocalPublicationAuthorityUnavailable")
        }
        (@local_host.CompletedOriginalWholeModelFiles(file, _), SourceWork(_)) =>
          ClientStop(
            local_file_publication_failure_message(
              file.publication_invocation_failure(),
            ),
          )
        _ =>
          local_original_publication_issue(selection, settings, business, issue)
      }
    },
    refuse_file_binding=Some(issue => {
      business.file_publication_failure = Some(issue)
      ClientStop("LocalSourcePublicationEvidenceUnavailable")
    }),
    prepared_normalization~,
    saved_read=prepared_normalization.map(_ => {
      (local_utc_now, () => @env.now().to_double())
    }),
  )
  match published {
    Ok(saved) => saved.wire()
    Err(issue) => raise issue
  }
}

///|
extern "C" fn native_publication_commit_race_barrier() = "actql_native_publication_commit_race_barrier"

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
    ObservedCapacityFailure(_) => ()
    GeneratedTerminalContent(original) =>
      business.terminal_content_custody = Some(original)
    AbandonedTerminalContent => business.terminal_content_custody = None
  }
}
