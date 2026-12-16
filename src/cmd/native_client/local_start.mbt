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
fn local_submission_start(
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
  match
    @local_host.check_native_client_submission_journal_capacity(
      @local_host.native_client_submitted_preparation(business.preparation),
      reference,
      business.intent,
    ) {
    Ok(_) => ()
    Err(@run_host.CapacityExceeded) => {
      if !current() {
        stop("LocalSubmissionAuthorizationDenied")
      }
      command_preparation_diagnostic.val = SubmittedJournalCapacity
      stop("LocalSubmittedIntentCapacityExceeded")
    }
    Err(_) => stop("LocalSubmissionAdmissionUnavailable")
  }
  try {
    let intent = business.intent
    if !current() {
      stop("LocalSubmissionAuthorizationDenied")
    }
    let original = match
      capture.record_submitted_intent_in_original_read(
        settings.principal,
        settings.connection,
        scope,
        reference,
        intent,
        @env.now().to_double(),
      ) {
      Ok(value) => value
      Err(issue) => {
        local_report_submission_failure(issue)
        match issue {
          issue if issue.requires_transaction_reconciliation() =>
            stop("LocalSubmissionAcceptanceUnknown")
          _ => stop("LocalSubmissionAcceptanceUnavailable")
        }
      }
    }
    if !current() {
      stop("LocalSubmissionAuthorizationDenied")
    }
    if @local_host.native_client_submitted_preparation_problem(original)
      is Some(_) {
      stop("LocalSubmissionPreparationFailed")
    }
    if @local_host.native_client_submitted_run_admission(original)
      is Some(admission) {
      if business.recover_cancelled_submission_save(
          settings, sqlite, reference, admission,
        )
        is Some(wire) {
        return wire
      }
      // Observe the original Run; never recompile its lifetime or reopen Source.
      return observe_original()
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
    let request = @run_host.prepare_source_free_client_request_identity(
      prepared,
      scope,
      @local_host.native_client_submission_request_id(reference),
    ).unwrap_or_else(() => stop("LocalRequestIdentityUnavailable"))
    let policy_binding = local_run_policy_binding(
      host,
      settings,
      crypto,
      business=Some(business),
    ).unwrap_or_else(() => stop("LocalRunPolicyOriginalUnavailable"))
    let (run, now) = match
      local_business_policy_result(
        business,
        capture.prepare_run_policy_in_original_read(
          policy_binding,
          reference,
          preparation,
          request,
          local_utc_now(),
          @env.now().to_double(),
        ),
      ) {
      Ok(Accepted(_)) => return observe_original()
      Ok(Pending(policy, issued_at)) =>
        ({ ..run, retention: policy, }, issued_at)
      Err(_) => stop("LocalRunPolicyPreparationUnavailable")
    }
    if !@publication.result_retention_intervals_valid(run.retention) ||
      !(@publication.result_retention_interval_state(run.retention, now)
      is Ok("available")) {
      stop("LocalResultRetentionUnavailable")
    }
    let retention = @decode.open_object(
      local_input_cursor(@publication.publication_contract_json(run.retention)),
    ).unwrap_or_else(() => stop("InvalidLocalResultRetentionPolicy"))
    let until = run_text(retention, "available_until")
    let compilation : @run_host.ClientRunCompilation = match model {
      Some(model) => @run_host.Tasks(model.compilation)
      None => business.request_compilation(run)
    }
    let (compiled, definition) = {
      let configuration_cid = local_host_result(
        capture.configuration_in_original_read(),
      ).configuration_cid()
      let compiled = match compilation {
        @run_host.Values(original) =>
          @run_host.issue_client_values_compiled_run(
            prepared, original, scope, configuration_cid, until,
          )
        @run_host.Tasks(original) =>
          @run_host.issue_client_task_compiled_run(
            prepared, original, scope, configuration_cid, until,
          )
        @run_host.Effects(_) => stop("LocalBusinessProgramUnavailable")
      }
      let compiled = compiled.unwrap_or_else(() => {
        stop("LocalCompiledRunNotReady")
      })
      let compiled = if source_free {
        let values = run.source_free.unwrap()
        @run_host.with_client_source_free_result_policy(
          compiled,
          values.result_policy_cid,
          values.result_policy_wire,
          65536,
          8192,
          64,
        ).unwrap_or_else(() => stop("LocalValuesResultPolicyNotAdmitted"))
      } else {
        compiled
      }
      let definition = @run_host.issue_client_compiled_run_definition(
        compiled,
        run.namespace_id,
        @local_host.native_client_submission_request_id(reference),
        now,
        until,
      ).unwrap_or_else(() => stop("LocalRunDefinitionNotReady"))
      (compiled, definition)
    }
    // Each branch transfers the same prepared Request to its managed Run.
    match model {
      Some(model) =>
        business.prepare_model_run(model, request, compiled, definition)
      None => business.adopt_request_run(request, compiled, definition)
    }
    let terminal_content = @run_host.client_compiled_run_serialization(compiled)
      is Some(_)
    if terminal_content && (!source_free || model is Some(_)) {
      stop("LocalSerializationExecutionUnavailable")
    }
    let accepted = local_business_policy_result(
      business,
      capture.accept_issued_policy_run_in_original_read(
        policy_binding,
        reference,
        preparation,
        request,
        compiled,
        definition,
        run.retention,
        now,
        @env.now().to_double(),
        managed=if installed_source {
          business.original.business.bind(owner => owner.request_run)
        } else {
          None
        },
      ),
    )
    match accepted {
      Ok(_) => ()
      // Another accepted observer wins the same request. Its immutable original
      // is the only result to return; this candidate never begins physical work.
      Err(ForeignRun | ChangedIntent) => {
        let saved_policy = local_business_policy_result(
          business,
          capture.lookup_run_policy_in_original_read(
            policy_binding,
            reference,
            request,
            @env.now().to_double(),
          ),
        )
        saved_policy.unwrap_or_else(() => stop("LocalRunAdmissionUnavailable"))
        |> ignore
        return observe_original()
      }
      Err(_) => stop("LocalRunAdmissionUnavailable")
    }
    if !current() {
      stop("LocalSubmissionAuthorizationDenied")
    }
    if source_free || installed_source {
      local_retain_values_policy_originals(
        business, settings, request, prepared, compiled, definition,
      )
    }
    if business.configuration.adopted_sdk() is None &&
      settings.read_file is Some(file) {
      let read = local_read_installation_or_stop(
        @utf8.decode(
          local_host_result(
            capture.selected_configuration_in_original_read(file),
          ),
        ) catch {
          _ => stop("InvalidLocalReadPolicyOriginal")
        },
      )
      if read.enabled() && !source_free && !installed_source {
        local_retain_values_policy_originals(
          business, settings, request, prepared, compiled, definition,
        )
      }
    }
    let managed = local_host_result(
      capture.managed_root_path_in_original_read(),
    ).unwrap_or_else(() => stop("LocalManagedRootRequired"))
    let store = business.open_store(sqlite, managed, run)
    let binding = @local_host.install_native_client_cancellation_publication(
      store,
      run.namespace_id,
      65536,
      8192,
      64,
    ).unwrap_or_else(() => stop("LocalPublicationBindingUnavailable"))
    local_host_result(
      capture.bind_installed_publication_in_original_read(
        settings.principal,
        settings.connection,
        request,
        binding,
      ),
    )
    if terminal_content {
      local_execute_original_publish_terminal_content(
        business, settings, run, compiled, definition, prepared, request, reference,
        attempt, store,
      )
    } else if source_free {
      local_execute_original_publish_values(
        business, settings, run, compiled, definition, prepared, request, reference,
        attempt, store,
      )
    } else if business.resident_selected {
      local_execute_original_publish_resident_source(
        business, settings, run, compiled, definition, prepared, request, reference,
        attempt, store, managed,
      )
    } else {
      local_execute_original_publish_file_source(
        business, settings, run, compiled, definition, prepared, request, reference,
        attempt, store,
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
