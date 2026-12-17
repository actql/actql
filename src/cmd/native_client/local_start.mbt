///|
#borrow(bytes)
extern "C" fn local_utc_now_ffi(bytes : Bytes, length : Int32) -> Bool = "actql_native_client_utc_now"

///|
// An empty value on clock failure is refused by the existing timestamp owner.
// It must never be replaced by a caller date or a previously sampled time.
fn local_utc_now() -> String {
  let bytes = Bytes::make(25, 0)
  if local_utc_now_ffi(bytes, bytes.length()) {
    @utf8.decode(bytes[:24].to_owned()) catch {
      _ => ""
    }
  } else {
    ""
  }
}

///|
fn local_submit_allowed(
  host : @local_host.NativeLocalHostConnection,
  settings : LocalHostSettings,
  crypto : @local_crypto.Library,
  scope : String,
  business~ : LocalCommandBusinessPreparation? = None,
) -> Bool {
  match business {
    Some(original) =>
      original.scope == scope &&
      physical_equal(original.host, host) &&
      local_captured_run_operation_allowed(
        original.capture,
        settings,
        scope,
        "submit",
      )
    None => local_run_operation_allowed(host, settings, crypto, scope, "submit")
  }
}

///|
fn local_run_operation_allowed(
  host : @local_host.NativeLocalHostConnection,
  settings : LocalHostSettings,
  crypto : @local_crypto.Library,
  scope : String,
  operation : String,
  capture~ : @local_host.NativeLocalJournalCapture? = None,
) -> Bool {
  native_timing_count(19)
  if capture is Some(original) {
    return local_captured_run_operation_allowed(
      original, settings, scope, operation,
    )
  }
  host.authority_scope_cid(settings.principal, settings.connection, crypto)
  is Ok(current) &&
  current == scope &&
  host.authorize({
    principal: settings.principal,
    connection: settings.connection,
    resource: "run",
    operation,
  })
  is Ok(Allow(_))
}

///|
// Existing Account decision under the actual captured Read. Currentness is
// checked by these same authority ports; a live Command or matching scope
// alone never supplies submit/cancel/lookup permission. Keep both callers on
// this one decision without allocating another optional capture wrapper.
fn local_captured_run_operation_allowed(
  original : @local_host.NativeLocalJournalCapture,
  settings : LocalHostSettings,
  scope : String,
  operation : String,
) -> Bool {
  original.authority_scope_cid_in_original_read(
    settings.principal,
    settings.connection,
  )
  is Ok(current) &&
  current == scope &&
  original.authorize_in_original_read({
    principal: settings.principal,
    connection: settings.connection,
    resource: "run",
    operation,
  })
  is Ok(Allow(_))
}

///|
// Both literal queries and file-backed text retain the same bounded declaration
// input. Values never infer declarations, defaults or nullability.
fn local_aql_intent_input(
  root : String,
  text : String,
  format : String,
  child : @argparse.Matches,
) -> Json raise ClientStop {
  let input : Map[String, Json] = Map([
    ("text", Json::string(text)),
    ("format", Json::string(format)),
  ])
  if optional(child, "parameter-declarations-file") is Some(file) {
    if format != "aql-text" && format != "sql" {
      stop("external declarations require aql-text or sql")
    }
    input["parameterDeclarations"] = local_input_json_file(root, file, 65536L)
  }
  Json::object(input)
}

///|
fn local_intent_wire(
  root : String,
  operation : String,
  child : @argparse.Matches,
) -> String raise ClientStop {
  let stop_before = native_requested_stop_before(child)
  let query = local_quick_query_requested(operation, child)
  let input = if query {
    local_aql_intent_input(
      root,
      required(child, "query"),
      if operation == "sql" {
        "sql"
      } else {
        "aql-text"
      },
      child,
    )
  } else if operation == "start" {
    local_input_json_file(root, required(child, "program-file"), 65536L)
  } else {
    let format = required(child, "format")
    guard @frontend.select_format(format) is Ok(_) else {
      stop("UnsupportedLocalSourceFormat")
    }
    local_aql_intent_input(
      root,
      local_input_text_file(root, required(child, "program-file"), 65536L),
      format,
      child,
    )
  }
  let parameters = match optional(child, "parameters-file") {
    Some(file) => local_input_json_file(root, file, 65536L)
    None => Json::null()
  }
  let fields : Map[String, Json] = Map([
    ("kind", Json::string(if operation == "start" { "program" } else { "aql" })),
    ("input", input),
    ("parameters", parameters),
  ])
  if stop_before is Some(boundary) {
    fields["stopBefore"] = Json::string(boundary)
  }
  if query {
    fields["readOnly"] = Json::boolean(true)
  }
  encode_request_json(Json::object(fields), 65536)
}

///|
// Allocate a new opaque generation once, before the existing Store persists
// its payload custody. Replayed submissions never enter this allocation path.
fn local_generation_cid(
  crypto : @local_crypto.Library,
) -> String raise ClientStop {
  native_timing_begin(23)
  defer native_timing_end(23)
  @run_host.generate_local_opaque_cid(count => crypto.random_bytes(count), nonce => {
    crypto
    .sha256_hasher()
    .bind(hash => hash.update(nonce).bind(_ => hash.finish_hex()))
  }).unwrap_or_else(() => stop("LocalGenerationUnavailable"))
}

///|
priv enum LocalCommandAcceptedPublication {
  TerminalContent(
    @local_values.ClientInstalledManagedRun,
    @run_host.ClientLocalNormalization,
    Int32,
  )
  ModelValues(LocalCommandModelRun, String, Int32)
  ResidentSource(@local_host.NativeLocalResidentSourceEntry)
  FileSource
}

///|
async fn local_submission_start(
  host : @local_host.NativeLocalHostConnection,
  settings : LocalHostSettings,
  crypto : @local_crypto.Library,
  sqlite : @local_sqlite.Library,
  environment : @checked.CheckEnvironment,
  child : @argparse.Matches,
  business : LocalCommandBusinessPreparation,
) -> String raise ClientStop {
  if !business.current(host, settings, environment) {
    stop("LocalBusinessOriginalUnavailable")
  }
  let scope = business.scope
  let current = () => business.current(host, settings, environment)
  if !current() {
    stop("LocalSubmissionAuthorizationDenied")
  }
  let selection = business.select_run_submission(settings, child)
  let reference = selection.reference
  let attempt = selection.attempt
  let capture = business.capture
  let observe_original = () => {
    local_submission_lookup_selected(
      host,
      settings,
      crypto,
      () => reference,
      capture=Some(capture),
    )
    |> ignore
    local_public_run_state_selection(
      host,
      settings,
      crypto,
      reference,
      capture=Some(capture),
    )
    .state()
    .wire()
  }
  try {
    let original = match
      capture.record_checked_local_submission(
        settings.principal,
        settings.connection,
        scope,
        reference,
        business.preparation,
        business.intent,
        () => @env.now().to_double(),
        selection_current=Some(current),
      ) {
      Ok(value) => value
      Err(Authority) => stop("LocalSubmissionAuthorizationDenied")
      Err(JournalCapacity(@run_host.CapacityExceeded)) => {
        command_preparation_diagnostic.val = SubmittedJournalCapacity
        stop("LocalSubmittedIntentCapacityExceeded")
      }
      Err(JournalCapacity(_)) => stop("LocalSubmissionAdmissionUnavailable")
      Err(Journal(issue)) => {
        local_report_submission_failure(issue)
        if issue.requires_transaction_reconciliation() {
          stop("LocalSubmissionAcceptanceUnknown")
        }
        stop("LocalSubmissionAcceptanceUnavailable")
      }
    }
    match @local_host.native_local_submission_record_phase(original) {
      PreparationRefused => stop("LocalSubmissionPreparationFailed")
      AlreadyAdmitted(admission) => {
        if business.recover_cancelled_submission_save(
            settings, sqlite, reference, admission,
          )
          is Some(wire) {
          return wire
        }
        return observe_original()
      }
      AwaitingAdmission => ()
    }
    let run_file = settings.run_file.unwrap_or_else(() => {
      stop("LocalRunInstallationRequired")
    })
    let run = business.configuration.run_installation(
      run_file,
      local_host_result(
        capture.selected_configuration_in_original_read(run_file),
      ),
    )
    let preparation = business.preparation
    guard @local_host.native_client_submitted_preparation(preparation)
      is Computation(prepared) else {
      match
        local_effect_prepare_start(
          host,
          settings,
          crypto,
          preparation,
          reference,
          original,
          run,
          scope,
          business=Some(business),
        ) {
        AlreadyAccepted => return observe_original()
        AuthoritySupplierUnavailable => ()
      }
      // A Native Model original may already own accepted/started Source work.
      // Its remaining continuation is still unavailable; never report that
      // partial work as a completed Run, checkpoint, write or retry permit.
      stop("LocalEffectAuthoritySupplierUnavailable")
    }
    let model = business.configured_model_compilation(prepared)
    let source_free = !@run_host.prepared_client_has_checked_sources(prepared)
    let original_file = business.file_source is Some(_)
    let installed_source = original_file || business.resident_selected
    if !source_free && model is Some(_) && !original_file {
      stop("LocalModelHttpSourcePlanUnavailable")
    }
    if source_free &&
      model is None &&
      !@local_host.native_client_local_values_profile_supported(prepared) {
      stop("LocalValuesExecutionProfileNotSupported")
    }
    if !source_free && !installed_source {
      stop("LocalBusinessProgramUnavailable")
    }
    if source_free && run.source_free is None {
      stop("LocalValuesInstallationRequired")
    }
    let runtime_selection = local_business_policy_result(
      business,
      capture.runtime_submission_assets_in_original_read(
        reference, preparation, 1000,
      ),
    )
    let run = match runtime_selection {
      Ok(Accepted) => return observe_original()
      Ok(Pending(None)) =>
        if model is Some(_) {
          let installed = run.source_free.unwrap_or_else(() => {
            stop("LocalValuesInstallationRequired")
          })
          {
            ..run,
            source_free: Some(
              local_current_values_installation(
                installed,
                business.assets,
                business.installed_contracts,
              ),
            ),
          }
        } else {
          run
        }
      Ok(Pending(Some((assets, installed_contracts)))) => {
        let installed = run.source_free.unwrap_or_else(() => {
          stop("LocalValuesInstallationRequired")
        })
        {
          ..run,
          source_free: Some(
            local_current_values_installation(
              installed, assets, installed_contracts,
            ),
          ),
        }
      }
      Err(_) => stop("LocalRuntimeSubmissionUnavailable")
    }
    // Business preparation admitted normalization on this exact checked
    // owner before acquiring execution or a durable attempt.
    if !(@local_host.native_client_submitted_preparation(business.preparation)
      is Computation(original_prepared) &&
      physical_equal(original_prepared, prepared)) {
      stop("LocalBusinessOriginalUnavailable")
    }
    let request = @local_host.prepare_native_local_values_submission_identity(
      prepared, scope, reference,
    ).unwrap_or_else(() => stop("LocalRequestIdentityUnavailable"))
    let policy_binding = local_run_policy_binding(
      host,
      settings,
      crypto,
      business=Some(business),
    ).unwrap_or_else(() => stop("LocalRunPolicyOriginalUnavailable"))
    if source_free &&
      model is None &&
      local_terminal_serialization_occurrence(prepared) is None {
      return local_run_ordinary_values(
        business, settings, sqlite, policy_binding, run, prepared, request, reference,
        attempt, observe_original,
      )
    }
    let result_policy : @local_host.NativeLocalCompiledRunPolicy = if source_free {
      let values = run.source_free.unwrap()
      SourceFree(values.result_policy_cid, values.result_policy_wire)
    } else {
      Source
    }
    let (accepted, record) = match
      capture.prepare_and_accept_original_local_run(
        policy_binding,
        prepared,
        {
          reference,
          preparation,
          request,
          namespace_id: run.namespace_id,
          result_policy,
        },
        {
          clock: () => @env.now().to_double(),
          issue_time: local_utc_now(),
          compile: retention => {
            Ok(
              match model {
                Some(model) => @run_host.Tasks(model.compilation)
                None => business.request_compilation({ ..run, retention, })
              },
            ) catch {
              ClientStop(_) as issue => Err(issue)
            }
          },
          adopt: issued => {
            try {
              match model {
                Some(model) =>
                  business.prepare_model_run(
                    model,
                    request,
                    issued.compiled,
                    issued.definition,
                  )
                None =>
                  match
                    business.adopt_request_run(
                      request,
                      issued.compiled,
                      issued.definition,
                    ) {
                    Ok(_) => ()
                    Err(issue) => {
                      if @local_host.native_local_source_installation_problem(
                          issue,
                        )
                        is Some(problem) {
                        if !current() {
                          stop("LocalSubmissionAuthorizationDenied")
                        }
                        if capture.record_local_preparation_refusal_in_original_read(
                            policy_binding,
                            original,
                            problem,
                            () => @env.now().to_double(),
                          )
                          is Err(problem_write) {
                          local_report_submission_failure(problem_write)
                          stop("LocalSubmissionAcceptanceUnknown")
                        }
                      }
                      stop("LocalSourceCaptureCapacityUnavailable")
                    }
                  }
              }
              if @run_host.client_compiled_run_serialization(issued.compiled)
                is Some(_) &&
                (!source_free || model is Some(_)) {
                stop("LocalSerializationExecutionUnavailable")
              }
              let managed = if installed_source {
                business.original.business.bind(owner => owner.request_run)
              } else {
                None
              }
              Ok(managed)
            } catch {
              ClientStop(_) as issue => Err(issue)
            }
          },
          refuse: issue => {
            local_compiled_run_failure(business, issue, ordinary_values=false)
          },
        },
      ) {
      Ok(None) => return observe_original()
      Ok(Some(value)) => value
      Err(ClientStop(message)) => stop(message)
    }
    let { compiled, definition, retention, } = accepted
    let run = { ..run, retention, }
    let terminal_content = @run_host.client_compiled_run_serialization(compiled)
      is Some(_)
    let resident = !terminal_content &&
      !source_free &&
      business.resident_selected
    guard business.original.business is Some(owner) else {
      stop("LocalBusinessOriginalUnavailable")
    }
    let publication_timed = Ref(false)
    defer (if publication_timed.val { native_timing_end(3) })
    let (operation, store, publisher, work) = match
      capture.prepare_accepted_local_run_publication(
        host,
        policy_binding,
        prepared,
        accepted,
        record,
        {
          request,
          namespace_id: run.namespace_id,
          installation_name: run_file,
          sdk_policy: business.configuration
          .adopted_sdk()
          .map(value => value.policy),
        },
        Some(() => business.selection_current(host, settings, environment)),
        () => {
          try {
            // Nonresident commands validate an explicitly selected Read
            // installation before borrowing their original Store.
            if !resident &&
              business.configuration.adopted_sdk() is None &&
              settings.read_file is Some(file) {
              local_read_installation_or_stop(
                @utf8.decode(
                  local_host_result(
                    capture.selected_configuration_in_original_read(file),
                  ),
                ) catch {
                  _ => stop("InvalidLocalReadPolicyOriginal")
                },
              )
              |> ignore
            }
            let managed_root = local_host_result(
              capture.managed_root_path_in_original_read(),
            ).unwrap_or_else(() => stop("LocalManagedRootRequired"))
            let store = business.open_store(sqlite, managed_root, run)
            guard owner.operation is Some(operation) else {
              stop("LocalBusinessOriginalUnavailable")
            }
            Ok((operation, store, managed_root))
          } catch {
            ClientStop(_) as issue => Err(issue)
          }
        },
        (operation, store, managed_root) => {
          if !resident {
            native_timing_begin(3)
            publication_timed.val = true
          }
          try {
            guard owner.store is Some(original_store) &&
              physical_equal(store, original_store) &&
              owner.publication_publisher is None &&
              !owner.publication_retired &&
              current() else {
              stop(
                if resident {
                  "LocalSourceWorkEntryUnavailable"
                } else {
                  "LocalBusinessOriginalUnavailable"
                },
              )
            }
            let work : LocalCommandAcceptedPublication = if terminal_content {
              guard owner.request_run is Some(managed) &&
                !owner.terminal_content_selected else {
                stop("LocalBusinessOriginalUnavailable")
              }
              let normalization = business.normalization.unwrap_or_else(() => {
                stop("LocalOriginalNormalizationNotInstalled")
              })
              let evidence_entries = @local_values.terminal_serialization_evidence_entries(
                managed,
              ).unwrap_or_else(() => stop("LocalContentPublicationLimit"))
              TerminalContent(managed, normalization, evidence_entries)
            } else if source_free {
              guard owner.model_run is Some(model) else {
                stop("LocalBusinessOriginalUnavailable")
              }
              business.prepare_configured_model_works(
                owner, request, run, store,
              )
              let installed = run.source_free.unwrap_or_else(() => {
                stop("LocalValuesInstallationRequired")
              })
              let payload_limit = local_values_publication_payload_limit(run)
              ModelValues(model, installed.result_policy_cid, payload_limit)
            } else if resident {
              ResidentSource(
                business.prepare_resident_source_entry(
                  owner, settings, request, prepared, accepted, operation, store,
                  managed_root,
                ),
              )
            } else {
              if owner.model_run is Some(_) {
                business.prepare_configured_model_works(
                  owner, request, run, store,
                )
              }
              FileSource
            }
            Ok(work)
          } catch {
            ClientStop(_) as issue => Err(issue)
          }
        },
        issue => {
          match issue {
            CompiledRun(original) =>
              local_compiled_run_failure(
                business,
                original,
                ordinary_values=false,
              )
            Authority => ClientStop("LocalSubmissionAuthorizationDenied")
            RetainPolicy(original) =>
              try {
                local_require_values_policy_originals(business, Err(original))
                ClientStop("LocalResultPolicyOriginalsUnavailable")
              } catch {
                ClientStop(_) as failure => failure
              }
            CancellationBinding(original) =>
              ClientStop(local_host_issue(original))
            CancellationInstallation =>
              ClientStop("LocalPublicationBindingUnavailable")
            Publisher(original) => {
              if !resident && (terminal_content || source_free) {
                local_report_publisher_binding_issue(original)
              }
              ClientStop("LocalPublisherAuthorityUnavailable")
            }
            Publication(_) => ClientStop("LocalRunStateNeedsReconciliation")
          }
        },
      ) {
      Ok(value) => value
      Err(issue) => raise issue
    }
    owner.publication_publisher = Some(publisher)
    match work {
      TerminalContent(managed, normalization, evidence_entries) =>
        local_execute_original_publish_terminal_content(
          business, settings, run, compiled, prepared, request, reference, attempt,
          owner, operation, publisher, managed, normalization, evidence_entries,
        )
      ModelValues(model, result_policy_cid, payload_limit) =>
        local_execute_original_publish_model_values(
          business, settings, run, compiled, definition, prepared, request, reference,
          attempt, owner, operation, publisher, model, result_policy_cid, payload_limit,
        )
      ResidentSource(entry) =>
        local_execute_original_publish_resident_source(
          business, settings, owner, run, accepted, prepared, reference, attempt,
          operation, store, publisher, entry,
        )
      FileSource =>
        local_execute_original_publish_file_source(
          business, settings, run, compiled, definition, prepared, request, reference,
          attempt, store, owner, operation, publisher,
        )
    }
  } catch {
    ClientStop(message) => {
      let publication = business.original.business.bind(owner => {
        match (owner.publication_failure, owner.file_publication_failure) {
          (Some(Publication(issue)), _)
          | (_, Some(CapturedPublication(issue))) => Some(issue)
          _ => None
        }
      })
      stop(local_run_submission_failure(selection, message, publication~))
    }
  }
}
