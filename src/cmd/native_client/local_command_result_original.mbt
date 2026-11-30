///|
// Caller retention of already authenticated originals. This private selection
// issues no Account outcome, Run, grant, physical capacity or replacement Store.
priv struct LocalCommandResultOriginal {
  owner : LocalCommandPreparationOriginal
  host : @local_host.NativeLocalHostConnection
  capture : @local_host.NativeLocalJournalCapture
  original : @local_host.NativeClientOriginalRunSelection
  binding : @local_host.NativeLocalReadPolicyBinding
  policy : @local_host.NativeLocalRunPolicyBinding
  store : @local_store.Store
  scope : String
  result_names : String
  result_name : String
}

///|
// Static caller context keeps a failed original fence identifiable without
// exposing configuration paths or replacing its actual error/cleanup duty.
fn[T] local_result_host_value(
  result : Result[T, @local_host.NativeLocalAdoptionIssue],
  stage : String,
) -> T raise ClientStop {
  match result {
    Ok(value) => value
    Err(issue) => stop(local_host_issue(issue) + " [result: " + stage + "]")
  }
}

///|
fn LocalCommandPreparationOriginal::prepare_original_result(
  self : LocalCommandPreparationOriginal,
  host : @local_host.NativeLocalHostConnection,
  capture : @local_host.NativeLocalJournalCapture,
  settings : LocalHostSettings,
  configuration_name : String,
  runtime : LocalPackagedRuntime,
  sqlite : @local_sqlite.Library,
  child : @argparse.Matches,
  publication? : LocalCommandBusinessPreparation? = None,
  configuration? : LocalCommandConfiguration? = None,
  retained? : @local_host.NativeClientSavedRunStateSelection? = None,
  standard_stdout? : Bool = false,
) -> LocalCommandResultOriginal raise ClientStop {
  native_timing_begin(6)
  defer native_timing_end(6)
  native_timing_begin(20)
  defer native_timing_end(20)
  guard self.journal is Some(actual_capture) &&
    physical_equal(actual_capture, capture) &&
    capture.original_host() is Some(actual_host) &&
    physical_equal(actual_host, host) &&
    self.runtime is Some(actual_runtime) &&
    physical_equal(actual_runtime, runtime.physical) &&
    self.business is Some(business) &&
    business.operation is Some(operation) &&
    self.journal_read_open &&
    !self.closing &&
    !self.closed &&
    self.primary is None else {
    stop("LocalReadOriginalCustodyUnavailable")
  }
  let directory = @env.current_dir().unwrap_or_else(() => {
    stop("ProjectConfigurationDirectoryUnavailable")
  })
  let delivery = local_result_delivery_selection(child, directory)
  if delivery.files.is_empty() {
    local_result_stdout_only(child)
  }
  ignore(local_result_format(child))
  let environment_name = match configuration {
    None if standard_stdout => "environment.json"
    Some(original) => {
      guard original.configuration_name == configuration_name &&
        physical_equal(original.settings, settings) else {
        stop("LocalConfigurationChanged")
      }
      original.environment_name
    }
    None if publication is Some(original) => {
      guard original.configuration_name == configuration_name &&
        physical_equal(original.original, self) &&
        physical_equal(original.host, host) &&
        physical_equal(original.capture, capture) else {
        stop("LocalConfigurationChanged")
      }
      original.environment_name
    }
    None => {
      let text = local_check_original_text(
        local_result_host_value(
          capture.selected_configuration_in_original_read(configuration_name),
          "configuration",
        ),
      )
      local_configuration(text).0
    }
  }
  let run_file = settings.run_file.unwrap_or_else(() => {
    stop("LocalRunOriginalNotSelected")
  })
  if standard_stdout {
    guard configuration is None &&
      publication is None &&
      settings.read_file == Some("sdk-read.json") &&
      run_file == "compute.json" &&
      delivery.files.is_empty() &&
      settings.principal == "local-cli" &&
      settings.connection == "local" &&
      runtime.physical.check_current() is Ok(_) else {
      stop("PackagedLocalRuntimeChanged")
    }
    let original_compute = local_result_host_value(
      capture.selected_configuration_in_original_read(run_file),
      "Runtime Compute",
    )
    guard local_project_text_payload_extent(
        original_compute.length().to_int64(),
      )
      is Some((retained, execution)) else {
      stop("LocalReadOriginalCustodyUnavailable")
    }
    command_preparation_result(self.prepare_host_metadata(retained, execution))
    let assets = runtime.assets
    guard capture.selected_configuration_in_original_read(environment_name)
      is Ok(environment) &&
      environment == @utf8.encode(assets.environment) &&
      @local_values.admit_client_local_shared_compute_original(
        original_compute,
        assets.registry,
        assets.values,
        assets.fragment,
        assets.ordered,
        Some(runtime.installed_contracts),
      )
      is Ok(_) &&
      runtime.physical.check_current() is Ok(_) else {
      stop("PackagedLocalRuntimeChanged")
    }
  } else {
    local_result_host_value(
      capture.bind_packaged_runtime_in_original_read(
        runtime.physical,
        settings.principal,
        settings.connection,
        environment_name,
        run_file,
        "runtime.json",
      ),
      "runtime binding",
    )
  }
  let scope = local_result_host_value(
    capture.authority_scope_cid_in_original_read(
      settings.principal,
      settings.connection,
    ),
    "authority",
  )
  let id = required(child, "run")
  let saved = match retained {
    Some(value) => {
      if @publication.run_definition_run_id(value.definition()) != Ok(id) {
        stop("LocalOriginalRunReferenceMismatch")
      }
      value
    }
    None =>
      local_result_host_value(
        capture.lookup_submitted_run_state_by_id_in_original_read(
          settings.principal,
          settings.connection,
          id,
          @env.now().to_double(),
        ),
        "saved Run",
      ).unwrap_or_else(() => stop("LocalOriginalRunStateUnavailable"))
  }
  // State restoration selected and authenticated this exact original already.
  // No callback or mutation intervenes; consume it without another indexed
  // identity transaction or comparing reconstructed copies of the same fields.
  let original = saved.original()
  let profile_file = settings.run_policy_profile_file.unwrap_or_else(() => {
    stop("LocalRunPolicyOriginalUnavailable")
  })
  let read_file = settings.read_file.unwrap_or_else(() => {
    stop("LocalReadPolicyOriginalNotSelected")
  })
  let policy = local_result_host_value(
    capture.bind_run_policy_profile_in_original_read(
      settings.principal,
      settings.connection,
      profile_file,
      read_file,
      run_file,
      standard_saved=standard_stdout,
    ),
    "Run policy",
  )
  let reference = local_original_run_reference(original.definition(), scope)
  guard reference is Object(fields) &&
    json_text(fields, "namespaceId") is Some(namespace_id) else {
    stop("LocalOriginalRunUnavailable")
  }
  let run = if standard_stdout {
    let store_original = local_result_host_value(
      capture.selected_configuration_in_original_read("store.json"),
      "Store installation",
    )
    let retention_original = local_result_host_value(
      capture.selected_configuration_in_original_read("retention-policy.json"),
      "retention installation",
    )
    @local_values.admit_client_local_standard_saved_store(
      settings.state_parent + "/source",
      store_original,
      retention_original,
    ).unwrap_or_else(() => stop("LocalOriginalStoreUnavailable"))
  } else {
    let run_body = local_result_host_value(
      capture.selected_configuration_in_original_read(run_file),
      "Run installation",
    )
    match configuration {
      Some(original) => original.run_installation(run_file, run_body)
      None if publication is Some(original) =>
        original.configuration.run_installation(run_file, run_body)
      None => local_run_installation(local_check_original_text(run_body))
    }
  }
  if run.namespace_id != namespace_id ||
    (!standard_stdout && run.source_free is None) {
    stop("LocalOriginalRunReferenceMismatch")
  }
  let expected_managed = if standard_stdout {
    Some(
      local_result_host_value(
        capture.managed_root_original_in_original_read(),
        "managed Store root",
      ).unwrap_or_else(() => stop("LocalManagedRootRequired")),
    )
  } else {
    None
  }
  let managed = if standard_stdout {
    settings.state_parent
  } else {
    local_result_host_value(
      capture.managed_root_path_in_original_read(),
      "managed Store root",
    ).unwrap_or_else(() => stop("LocalManagedRootRequired"))
  }
  local_result_host_value(
    capture.check_current_in_original_read(),
    "Store current",
  )
  // Restore only the existing Store. Missing path/DB/custody cannot initialize
  // another namespace, schema, key or Run merely to obtain a public result.
  let store = match publication {
    None =>
      match business.store {
        None => {
          command_preparation_result(
            operation.activate().map_err(issue => CommandStoreOperation(issue)),
          )
          self.open_business_store(
            sqlite,
            managed,
            run,
            existing=true,
            shared_publication=standard_stdout,
            expected_managed~,
          )
        }
        Some(store) => {
          // The retained receipt already opened this same original Store.
          // Keep independent Result policy/current admission above; do not
          // acquire another physical Store or treat receipt visibility as Allow.
          let bridge = operation
            .sqlite_original()
            .unwrap_or_else(() => stop("LocalReadOriginalCustodyUnavailable"))
          if !store.matches_original_operation(bridge) {
            stop("LocalReadOriginalCustodyUnavailable")
          }
          store
        }
      }
    Some(published) => {
      // A quick query reads the Store that published this exact request. It
      // neither opens a second DB nor retires the still-owned Values children.
      if !physical_equal(published.original, self) ||
        !physical_equal(published.capture, capture) ||
        !published.current(host, settings, published.environment) {
        stop("LocalReadOriginalCustodyUnavailable")
      }
      guard @local_host.native_client_submitted_preparation(
          published.preparation,
        )
        is Computation(prepared) else {
        stop("LocalReadOriginalCustodyUnavailable")
      }
      let request = @run_host.prepare_source_free_client_request_identity(
        prepared,
        published.scope,
        @run_host.client_request_caller_id(original.request()),
      ).unwrap_or_else(() => stop("LocalOriginalRunReferenceMismatch"))
      if @run_host.client_request_identity_relation(request, original.request()) !=
        @run_host.SameRequest {
        stop("LocalOriginalRunReferenceMismatch")
      }
      let store = business.store.unwrap_or_else(() => {
        stop("LocalReadOriginalCustodyUnavailable")
      })
      let bridge = operation
        .sqlite_original()
        .unwrap_or_else(() => stop("LocalReadOriginalCustodyUnavailable"))
      if !store.matches_original_operation(bridge) {
        stop("LocalReadOriginalCustodyUnavailable")
      }
      store
    }
  }
  local_result_host_value(
    capture.check_current_in_original_read(),
    "Store current",
  )
  let reference_names = match
    local_result_host_value(
      capture.lookup_original_result_names_json_in_original_read(
        settings.principal,
        settings.connection,
        original,
        store,
        namespace_id,
      ),
      "committed Result inventory",
    ) {
    Ok(Some(value)) => value
    Ok(None) => stop("LocalResultPublicationUnavailable")
    Err(issue) => stop(local_saved_state_issue(@local_host.Journal(issue)))
  }
  let requested = if delivery.files.is_empty() {
    optional(child, "result")
  } else {
    delivery.files[0].result_name
  }
  let result_name = local_result_name(reference_names, requested)
  // Two additional retained aliases in this SAME existing command record.
  guard @execution.preparation_representation_cost({
      record_headers: 0L,
      reference_slots: 2L,
      scalar_words: 0L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(alias_cost) else {
    stop("LocalReadOriginalCustodyUnavailable")
  }
  command_preparation_result(self.prepare_host_metadata(alias_cost, alias_cost))
  if !delivery.files.is_empty() &&
    !settings.installation_files.contains("file-read.json") {
    stop("LocalResultFileOriginalNotSelected")
  }
  let binding_result = capture.bind_requested_original_result_read_in_original_read(
    policy,
    original,
    store,
    namespace_id,
    result_name,
    @env.now().to_double(),
    (r, e) => {
      match self.prepare_host_metadata(r, e) {
        Ok(_) => true
        Err(issue) => {
          self.retain_primary(issue)
          false
        }
      }
    },
    file_configuration=if delivery.files.is_empty() {
      None
    } else {
      Some("file-read.json")
    },
  )
  let binding = match binding_result {
    Ok(value) => value
    Err(issue) => stop(local_read_issue(issue))
  }
  {
    owner: self,
    host,
    capture,
    original,
    binding,
    policy,
    store,
    scope,
    result_names: reference_names,
    result_name,
  }
}

///|
// Open an ordinary saved Result through the same adopted Journal and
// Publication owners. The standard installation's settings are selected
// by their Common roles; the adopted SDK read describes the original Run.
fn LocalCommandPreparationOriginal::execute_standard_saved_result(
  self : LocalCommandPreparationOriginal,
  parent : String,
  runtime : LocalPackagedRuntime,
  child : @argparse.Matches,
) -> String raise ClientStop {
  local_result_stdout_only(child)
  ignore(local_result_format(child))
  guard self.native_storage.publication_snapshot_bytes is Some(_) &&
    self.native_storage.journal_shared_wal_bytes > 0L else {
    stop("LocalPublicationOriginalStorageUnavailable")
  }
  let quote = local_host_metadata_price(
    local_host_metadata_units(9L, 42L, 5L, 2L * parent.length().to_int64()),
  )
  command_preparation_result(self.prepare_host_metadata(quote, quote))
  let settings : LocalHostSettings = {
    account_file: "account.json",
    account_id: "local-cli",
    principal: "local-cli",
    connection: "local",
    state_parent: parent,
    state_name: @run_host.client_local_journal_state_directory(),
    managed_root: parent,
    sqlite_library: runtime.sqlite,
    signature_library: runtime.crypto,
    ttl_ms: 86400000.0,
    record_limit: 1024,
    snapshot_bytes: 8388608L,
    installation_files: @run_host.client_local_standard_settings_file_names(),
    source_file: None,
    run_file: Some("compute.json"),
    read_file: Some("sdk-read.json"),
    run_policy_profile_file: Some("run-policy-profile.json"),
    reviewer_file: None,
    initial_host_signing: None,
    model_http_installations: None,
  }
  ignore(
    command_preparation_result(
      self.prepare_adoption(
        {
          parent_path: parent,
          state_name: settings.state_name,
          source_path: parent + "/source",
          source_name: settings.account_file,
          account_id: settings.account_id,
          configuration_files: settings.installation_files,
          managed_root_path: Some(
            parent +
            "/" +
            @run_host.client_local_publication_results_directory(),
          ),
        },
        false,
      ),
      stage=Some("adoption-open"),
    ),
  )
  command_preparation_result(
    self.prepare_adopted_journal(false, {
      initialize_signing: false,
      ttl_ms: settings.ttl_ms,
      max_records: settings.record_limit,
      max_snapshot_bytes: settings.snapshot_bytes,
      initial_host_signing: None,
    }),
    stage=Some("journal-open"),
  )
  command_preparation_result(
    self.read_command(fn(host, capture) {
      try {
        guard self.host is Some(physical) &&
          self.pair is Some(pair) &&
          physical.borrow_local_host_sqlite(pair) is Ok(sqlite) else {
          stop("LocalBusinessOriginalUnavailable")
        }
        let crypto = command_preparation_result(self.library(true))
        let original = self.prepare_original_result(
          host,
          capture,
          settings,
          "compute.json",
          runtime,
          sqlite,
          child,
          standard_stdout=true,
        )
        Ok(
          local_public_result(
            host,
            settings,
            crypto,
            sqlite,
            child,
            prepared=Some(original),
          ),
        )
      } catch {
        ClientStop(message) => Err(message)
      }
    }),
  )
}
