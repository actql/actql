///|
// Literal public queries remain distinct from the original file-backed AQL
// protocol command. Neither command spelling nor an output format selects a
// different parser, Host, submission owner or retry policy.
fn local_quick_query_requested(
  operation : String,
  child : @argparse.Matches,
) -> Bool {
  operation == "sql" || (operation == "aql" && child.values.contains("query"))
}

///|
fn local_quick_query_format(
  child : @argparse.Matches,
) -> String raise ClientStop {
  let value = optional(child, "format").unwrap_or("table")
  if !["table", "json", "jsonl", "csv"].contains(value) {
    stop("InvalidQuickQueryResultFormat")
  }
  value
}

///|
// Metadata selection for the ordinary captured caller. The original Result
// Owner still supplies File authority, exclusive Writer and cleanup. Legacy
// callers above retain their refusal rather than borrowing this capability.
fn local_quick_query_file_output(
  child : @argparse.Matches,
  directory : String,
) -> String? raise ClientStop {
  match optional(child, "output") {
    None => None
    Some(path) => {
      if local_quick_query_format(child) == "table" {
        stop("LocalResultFileDeliveryUnavailable")
      }
      Some(local_result_output_path(directory, path))
    }
  }
}

///|
fn normalize_native_query_arguments(
  matches : @argparse.Matches,
) -> Unit raise ClientStop {
  guard matches.subcommand is Some((operation, child)) else { return }
  if !local_quick_query_requested(operation, child) {
    if operation == "aql" {
      // Keep the original required fields before any project or credential I/O.
      for
        name in [
          "program-file", "format", "submission-ref-file", "operation-attempt-id",
        ] {
        ignore(required(child, name))
      }
    }
    return
  }
  ignore(required(child, "query"))
  for
    name in [
      "program-file", "stop-before", "request-id", "submission-ref-file", "operation-attempt-id",
    ] {
    if child.values.contains(name) {
      stop("ConflictingQuickQuerySelection")
    }
  }
  match (optional(child, "params"), optional(child, "parameters-file")) {
    (Some(_), Some(_)) => stop("ConflictingParameterInputs")
    (Some(path), None) => {
      child.values["parameters-file"] = [path]
      ignore(child.values.remove("params"))
    }
    _ => ()
  }
  ignore(local_quick_query_format(child))
}

///|
// Share the original settings and both database owners with ordinary adopt.
// Once a directory exists it must admit as the same retained installation.
async fn LocalCommandPreparationOriginal::execute_sdk_product_operation(
  self : LocalCommandPreparationOriginal,
  location : LocalProductLocation,
  parent : String,
  runtime : LocalPackagedRuntime,
  matches : @argparse.Matches,
  operation : String,
  child : @argparse.Matches,
  first : Bool,
) -> String raise ClientStop {
  let quick_query = local_quick_query_requested(operation, child)
  let retained_run_entrance = local_retained_run_entrance(operation, child)
  let checking = operation == "check"
  let status = local_run_observation_operation(operation)
  let explain = operation == "explain"
  let saved_explain = explain && optional(child, "run") is Some(_)
  let cancellation = operation == "cancel" || operation == "lookup-cancellation"
  let submission_lookup = operation == "lookup-submission" ||
    operation == "lookup-request"
  let checkpoint_action = operation == "approve" ||
    operation == "reject" ||
    operation == "reconcile"
  let simple_command = checking ||
    (explain && !saved_explain) ||
    operation == "new-submission" ||
    submission_lookup ||
    cancellation
  let retained_command = status ||
    explain ||
    checking ||
    submission_lookup ||
    cancellation
  if status {
    command_preparation_diagnostic.val = RunObservationFailed
  }
  if quick_query {
    ignore(local_quick_query_format(child))
  }
  let input_root = optional(matches, "input-root").unwrap_or_else(() => {
    @env.current_dir().unwrap_or_else(() => stop("LocalDocumentRootUnavailable"))
  })
  let source_path = parent + "/source"
  if first && checkpoint_action {
    stop("LocalOriginalCheckpointUnavailable")
  }
  if first && !retained_command {
    self.stage_fresh_sdk_product(location, source_path)
  }
  let roles = @run_host.client_local_product_sdk_settings()
  self.prepare_sdk_product_journal(
    parent,
    source_path,
    roles,
    first && !retained_command,
  )
  if !retained_command {
    self.prepare_publication_entrance(
      parent,
      allow_journal_status=retained_run_entrance,
    )
  }
  if operation == "status" ||
    operation == "wait" ||
    checkpoint_action ||
    (
      !retained_command &&
      !simple_command &&
      !quick_query &&
      !child.flags.get("json").unwrap_or(false)
    ) {
    command_preparation_result(self.prepare_run_observation_operation())
  }
  let sdk_settings = fn(
    capture : @local_host.NativeLocalJournalCapture,
  ) -> (LocalCommandAdoptedResultSettings, LocalHostSettings) raise ClientStop {
    let adopted = self.adopted_result_settings(capture, roles, runtime)
    let (principal, connection) = adopted.policy.subjects()
    let account = local_host_result(capture.configuration_in_original_read())
    let settings : LocalHostSettings = {
      ..local_sdk_product_host_settings(parent, roles, runtime),
      principal,
      connection,
      account_id: account.account_id(),
    }
    (adopted, settings)
  }
  let sdk_configuration = fn(
    capture : @local_host.NativeLocalJournalCapture,
    adopted : LocalCommandAdoptedResultSettings,
    settings : LocalHostSettings,
  ) -> LocalCommandConfiguration raise ClientStop {
    let assets = runtime.assets
    let environment_body = local_host_result(
      capture.selected_configuration_in_original_read(roles.environment),
    )
    let environment_wire = local_check_original_text(environment_body)
    let environment = @decode.open_object(local_input_cursor(environment_wire)).unwrap_or_else(() => {
        stop("InvalidLocalCheckEnvironment")
      },
    )
    let values : LocalValuesInstallation = {
      _observed_registry_body: assets.registry,
      values_max_rows: None,
      max_work: None,
      installed_contracts: runtime.installed_contracts,
      values_body: assets.values,
      fragment_body: Some(assets.fragment),
      ordered_body: assets.ordered,
      result_policy_wire: assets.result_policy,
      result_policy_cid: "sha256:" +
      @sha.hex(@utf8.encode(assets.result_policy)),
    }
    let original = local_host_result(
      capture.selected_configuration_in_original_read(roles.compute),
    )
    {
      configuration_name: roles.compute,
      configuration_body: original,
      settings,
      environment_name: roles.environment,
      environment_evidence: run_text(environment, "evidence_bundle_cid"),
      environment_body,
      environment: local_command_check_environment(
        operation,
        child,
        environment_wire,
        run_text(environment, "evidence_bundle_cid"),
      ),
      run_original: Some(
        SdkRun(
          roles.compute,
          original,
          { ..adopted.run, source_free: Some(values), },
          adopted,
        ),
      ),
      sources: @local_host.NativeLocalInstalledSources::empty(),
      model_authorization: None,
    }
  }
  if simple_command {
    return command_preparation_result(
      self.read_command((host, capture) => {
        try {
          guard self.inner_library is Some(crypto) else {
            stop("LocalBusinessOriginalUnavailable")
          }
          let (adopted, settings) = sdk_settings(capture)
          Ok(
            match operation {
              "new-submission" =>
                local_new_submission_reference(settings, capture, child)
              "lookup-submission" =>
                local_submission_lookup(
                  host,
                  settings,
                  crypto,
                  input_root,
                  child,
                  capture=Some(capture),
                  namespace_id=Some(adopted.run.namespace_id),
                )
              "lookup-request" =>
                local_request_lookup(
                  host,
                  settings,
                  crypto,
                  child,
                  capture=Some(capture),
                  namespace_id=Some(adopted.run.namespace_id),
                )
              "cancel" | "lookup-cancellation" =>
                local_cancellation_operation(
                  self,
                  host,
                  settings,
                  crypto,
                  input_root,
                  child,
                  capture,
                  operation == "cancel",
                  namespace_id => {
                    // The writer may still own the publication directory.
                    // Its adopted Store binding is held by the Journal.
                    let store = adopted.run
                    if store.namespace_id != namespace_id {
                      return Err("LocalOriginalRunReferenceMismatch")
                    }
                    Ok((store.store_authority_cid, store.store_record_bytes))
                  },
                )
              "explain" =>
                self.explain_original_request(
                  host,
                  capture,
                  crypto,
                  sdk_configuration(capture, adopted, settings),
                  input_root,
                  child,
                  Some(runtime.installed_contracts),
                )
              _ =>
                self.check_original_request(
                  host,
                  capture,
                  crypto,
                  sdk_configuration(capture, adopted, settings),
                  input_root,
                  child,
                )
            },
          )
        } catch {
          ClientStop(issue) => Err(issue)
        }
      }),
    )
  }
  if status {
    let primary : Ref[String?] = Ref(None)
    let configuration = match
      self.status_read_scope((_, capture) => {
        try {
          let (adopted, settings) = sdk_settings(capture)
          Ok(sdk_configuration(capture, adopted, settings))
        } catch {
          ClientStop(message) => {
            primary.val = Some(message)
            Err(@run_host.StatusOriginalUnavailable)
          }
        }
      }) {
      Ok(value) => value
      Err(issue) => stop(local_common_status_failure(issue, primary.val))
    }
    return self.read_selected_status(
      configuration, runtime, input_root, operation, child,
    )
  }
  if checkpoint_action {
    return self.execute_original_checkpoint_command(
      Some(runtime),
      operation,
      input_root,
      child,
      capture => {
        let (adopted, settings) = sdk_settings(capture)
        sdk_configuration(capture, adopted, settings)
      },
    )
  }
  self.present_command((host, capture) => {
    let (adopted, settings) = sdk_settings(capture)
    if saved_explain {
      guard self.inner_library is Some(crypto) else {
        stop("LocalBusinessOriginalUnavailable")
      }
      return PresentedCommand(
        local_saved_run_explain(
          host,
          settings,
          crypto,
          child,
          capture=Some(capture),
        ),
      )
    }
    let configuration = sdk_configuration(capture, adopted, settings)
    if quick_query {
      self.execute_original_quick_query(
        host, capture, configuration, runtime, input_root, operation, child,
      )
    } else {
      guard self.inner_library is Some(crypto) else {
        stop("LocalBusinessOriginalUnavailable")
      }
      self.execute_selected_run(
        host, capture, configuration, runtime, crypto, input_root, operation, child,
      )
    }
  })
}

///|
// Select the exact returned Run only. A refusal after submission includes the
// original correlation; it never retries or starts a replacement query.
fn local_quick_query_result(
  original : String,
  format : String,
  output~ : String? = None,
) -> (@argparse.Matches, String) raise ClientStop {
  let root = @decode.open_object(local_input_cursor(original)).unwrap_or_else(() => {
    stop("LocalQuerySavedStateUnavailable")
  })
  let run_id = run_text(root, "run_id")
  let correlation = " originalRunId=" +
    encode_request_json(Json::string(run_id), 8192) +
    " (observe this Run; do not repeat the query submission)"
  let ready = @publication.run_wait_ready_until(
    original,
    None,
    @publication.Final,
    65536,
    8192,
    64,
  ).unwrap_or_else(() => stop("LocalQuerySavedStateUnavailable" + correlation))
  if !ready {
    stop("LocalQueryNotFinal" + correlation)
  }
  // Select only that original returned Run; the Result Owner restores its
  // succeeded originals and rechecks current read permission independently.
  let arguments = ["result", "--format", format]
  if output is Some(path) {
    arguments.push("--output")
    arguments.push(path)
  }
  arguments.push("--")
  arguments.push(run_id)
  let selected = command().parse(argv=arguments[:], env=Map([])) catch {
    _ => stop("LocalQueryResultSelectionUnavailable" + correlation)
  }
  let (_, result) = selected.subcommand.unwrap()
  (result, correlation)
}

///|
// Use the same admitted business selection and its actual publication Store.
// Run acceptance does not itself grant Result access: the existing captured
// Result Owner independently restores/current-checks that exact returned Run.
async fn LocalCommandPreparationOriginal::execute_original_quick_query(
  self : LocalCommandPreparationOriginal,
  host : @local_host.NativeLocalHostConnection,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  runtime : LocalPackagedRuntime,
  input_root : String,
  operation : String,
  child : @argparse.Matches,
) -> LocalCommandPresentation raise ClientStop {
  let settings = configuration.settings
  let configuration_name = configuration.configuration_name
  let presentation = local_quick_query_format(child)
  // Bound the complete destination before business preparation or Submission.
  // It is presentation DATA, never a new Run field or File permission.
  let output = if child.values.contains("output") {
    let directory = @env.current_dir().unwrap_or_else(() => {
      stop("ProjectConfigurationDirectoryUnavailable")
    })
    local_quick_query_file_output(child, directory)
  } else {
    None
  }
  if output is Some(_) &&
    !settings.installation_files.contains("file-read.json") {
    stop("LocalResultFileOriginalNotSelected")
  }
  let table = presentation == "table"
  if table && configuration.adopted_sdk() is None {
    stop("LocalResultMaterialOriginalNotSelected")
  }
  let format = if table { "jsonl" } else { presentation }
  let physical = self.host.unwrap_or_else(() => {
    stop("LocalBusinessOriginalUnavailable")
  })
  let pair = self.pair.unwrap_or_else(() => {
    stop("LocalBusinessOriginalUnavailable")
  })
  let sqlite = physical
    .borrow_local_host_sqlite(pair)
    .unwrap_or_else(() => stop("LocalBusinessOriginalUnavailable"))
  let crypto = self.inner_library.unwrap_or_else(() => {
    stop("LocalBusinessOriginalUnavailable")
  })
  let original_store_held = self.publication_entrance is Some(_)
  let preflight = if optional(child, "request-name") is Some(_) {
    self.local_explicit_submission_preflight(
      host,
      capture,
      configuration,
      crypto,
      input_root,
      operation,
      child,
      original_store_held~,
    )
  } else {
    FreshSubmissionInput
  }
  let (original, publication) = match preflight {
    RetainedPreparation(wire) => return PresentedCommand(wire)
    RetainedSubmissionRun(reply, _) => (reply.state().wire(), None)
    _ => {
      let original_input = match preflight {
        ExplicitSubmissionInput(selection, intent) => Some((selection, intent))
        _ => None
      }
      let publication = self.prepare_business_submission(
        host,
        capture,
        configuration,
        runtime,
        input_root,
        operation,
        child,
        original_input~,
      )
      let original = local_submission_start(
        host,
        settings,
        crypto,
        sqlite,
        publication.environment,
        child,
        publication,
      )
      (original, Some(publication))
    }
  }
  if self.run_reply is Some(HeldRequest) {
    return PresentedCommand(original)
  }
  let (result, correlation) = local_quick_query_result(
    original,
    format,
    output~,
  )
  try {
    let selected = self.prepare_original_result(
      host,
      capture,
      settings,
      configuration_name,
      runtime,
      sqlite,
      result,
      publication~,
      configuration=Some(configuration),
      adopted=configuration.adopted_sdk(),
      preparation=if output is Some(_) {
        SelectForSavedRead
      } else {
        BindPresentation
      },
    )
    if output is Some(path) {
      selected.file_presentation(
        settings,
        crypto,
        {
          files: [{ result_name: None, format, path, }],
          receipt: None,
          json: false,
        },
        "",
        correlation,
      )
    } else {
      PresentedCommand(selected.deliver(settings, crypto, result, table~))
    }
  } catch {
    ClientStop(issue) => stop(issue + correlation)
  }
}
