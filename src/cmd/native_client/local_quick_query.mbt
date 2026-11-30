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
// Refuse unsupported destinations before allocating a Submission or attempt.
// A stdout byte receipt cannot acknowledge an internal material receiver.
fn local_quick_query_delivery(
  child : @argparse.Matches,
) -> String raise ClientStop {
  let format = local_quick_query_format(child)
  if format == "table" {
    stop("LocalQueryTablePresentationUnavailable")
  }
  if child.values.contains("output") {
    stop("LocalResultFileDeliveryUnavailable")
  }
  format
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
fn LocalCommandPreparationOriginal::execute_sdk_product_quick_query(
  self : LocalCommandPreparationOriginal,
  location : LocalProductLocation,
  parent : String,
  runtime : LocalPackagedRuntime,
  matches : @argparse.Matches,
  operation : String,
  child : @argparse.Matches,
) -> String raise ClientStop {
  ignore(local_quick_query_format(child))
  let input_root = optional(matches, "input-root").unwrap_or_else(() => {
    @env.current_dir().unwrap_or_else(() => stop("LocalDocumentRootUnavailable"))
  })
  let product_parent = command_preparation_result(
    self.select_product_parent(location.parent_path),
    stage=Some("product-parent"),
  )
  let first = product_parent
    .inspect_directory(location.directory_name)
    .unwrap_or_else(() => stop("LocalProductCustodyUnavailable"))
    is None
  let source_path = parent + "/source"
  if first {
    self.stage_fresh_sdk_product(location, source_path)
  }
  let roles = @run_host.client_local_product_sdk_settings()
  self.prepare_sdk_product_journal(parent, source_path, roles, first)
  command_preparation_result(
    self.read_command(fn(host, capture) {
      try {
        let adopted = self.adopted_result_settings(
          capture, roles, runtime, source_path,
        )
        let (principal, connection) = adopted.policy.subjects()
        let account = local_host_result(
          capture.configuration_in_original_read(),
        )
        let settings = {
          ..local_sdk_product_host_settings(parent, roles, runtime),
          principal,
          connection,
          account_id: account.account_id(),
        }
        let assets = runtime.assets
        let environment = @decode.open_object(
          local_input_cursor(assets.environment),
        ).unwrap_or_else(() => stop("InvalidLocalCheckEnvironment"))
        let values : LocalValuesInstallation = {
          _observed_registry_body: assets.registry,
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
        let configuration : LocalCommandConfiguration = {
          configuration_name: roles.compute,
          configuration_body: original,
          settings,
          environment_name: roles.environment,
          environment_body: @utf8.encode(assets.environment),
          environment: local_command_check_environment(
            operation,
            child,
            assets.environment,
            run_text(environment, "evidence_bundle_cid"),
          ),
          run_original: Some({
            name: roles.compute,
            body: original,
            installation: { ..adopted.run, source_free: Some(values), },
            sdk: Some(adopted),
          }),
          declared_file_source: None,
        }
        Ok(
          self.execute_original_quick_query(
            host, capture, configuration, runtime, input_root, operation, child,
          ),
        )
      } catch {
        ClientStop(message) => Err(message)
      }
    }),
  )
}

///|
// Observe and read the original accepted Run. A completed submission callback
// or an index flag is never a Result-availability or successful-delivery fact.
fn local_quick_query(
  host : @local_host.NativeLocalHostConnection,
  settings : LocalHostSettings,
  crypto : @local_crypto.Library,
  sqlite : @local_sqlite.Library,
  environment : @checked.CheckEnvironment,
  input_root : String,
  operation : String,
  child : @argparse.Matches,
) -> String raise ClientStop {
  let format = local_quick_query_delivery(child)
  let original = local_submission_start(
    host,
    settings,
    crypto,
    sqlite,
    environment,
    input_root,
    operation,
    child,
    public_run=true,
  )
  let result = local_quick_query_result(original, format)
  local_public_result(host, settings, crypto, sqlite, result.0) catch {
    ClientStop(issue) => stop(issue + result.1)
  }
}

///|
// Select the exact returned Run only. A refusal after submission includes the
// original correlation; it never retries or starts a replacement query.
fn local_quick_query_result(
  original : String,
  format : String,
  output? : String? = None,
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
fn LocalCommandPreparationOriginal::execute_original_quick_query(
  self : LocalCommandPreparationOriginal,
  host : @local_host.NativeLocalHostConnection,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  runtime : LocalPackagedRuntime,
  input_root : String,
  operation : String,
  child : @argparse.Matches,
) -> String raise ClientStop {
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
  if presentation == "table" &&
    !settings.installation_files.contains("material-read.json") {
    stop("LocalResultMaterialOriginalNotSelected")
  }
  // JSON is the private material transfer encoding, never a stdout receipt
  // relabelled as a table. The selected receiver owns the checked rows.
  let format = if presentation == "table" { "json" } else { presentation }
  let publication = self.prepare_business_submission(
    host, capture, configuration, runtime, input_root, operation, child,
  )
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
  let original = local_submission_start(
    host,
    settings,
    crypto,
    sqlite,
    publication.environment,
    input_root,
    operation,
    child,
    public_run=true,
    business=Some(publication),
  )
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
      publication=Some(publication),
      configuration=Some(configuration),
      adopted=configuration.adopted_sdk(),
    )
    local_public_result(
      host,
      settings,
      crypto,
      sqlite,
      result,
      prepared=Some(selected),
      material_table=presentation == "table",
    )
  } catch {
    ClientStop(issue) => stop(issue + correlation)
  }
}
