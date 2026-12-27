///|
// Caller retention of already authenticated originals. This private selection
// issues no Account outcome, Run, grant, physical capacity or replacement Store.
priv struct LocalCommandResultOriginal {
  owner : LocalCommandPreparationOriginal
  capture : @local_host.NativeLocalJournalCapture
  original : @local_host.NativeClientOriginalRunSelection
  binding : @local_host.NativeLocalReadPolicyBinding
  policy : @local_host.NativeLocalRunPolicyBinding
  store : @local_store.Store
  scope : String
  namespace_id : String
  result_name : String
  report_state : @local_host.NativeClientSavedRunState?
}

///|
priv struct LocalCommandAdoptedResultSettings {
  policy : @local_host.NativeLocalRunPolicyBinding
  run : LocalRunInstallation
  managed : @run_host.ClientLocalOriginalManagedRoot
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
priv enum LocalResultPreparation {
  BindPresentation
  SelectForSavedRead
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
  publication~ : LocalCommandBusinessPreparation? = None,
  configuration~ : LocalCommandConfiguration? = None,
  retained~ : @local_host.NativeClientSavedRunStateSelection? = None,
  adopted~ : LocalCommandAdoptedResultSettings? = None,
  preparation~ : LocalResultPreparation = BindPresentation,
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
  let run_file = settings.run_file.unwrap_or_else(() => {
    stop("LocalRunOriginalNotSelected")
  })
  if adopted is None {
    let environment_name = match configuration {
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
  if saved.state().is_unpublished_terminal() {
    stop("LocalResultPublicationUnavailable")
  }
  let original = saved.original()
  let policy = match adopted {
    Some(original) => original.policy
    None => {
      let profile_file = settings.run_policy_profile_file.unwrap_or_else(() => {
        stop("LocalRunPolicyOriginalUnavailable")
      })
      let read_file = settings.read_file.unwrap_or_else(() => {
        stop("LocalReadPolicyOriginalNotSelected")
      })
      local_result_host_value(
        capture.bind_run_policy_profile_in_original_read(
          settings.principal,
          settings.connection,
          profile_file,
          read_file,
          run_file,
        ),
        "Run policy",
      )
    }
  }
  let reference = local_original_run_reference(original.definition(), scope)
  guard reference is Object(fields) &&
    json_text(fields, "namespaceId") is Some(namespace_id) else {
    stop("LocalOriginalRunUnavailable")
  }
  let (run, managed, expected_managed) = match adopted {
    Some(selected) =>
      (selected.run, settings.state_parent, Some(selected.managed))
    None => {
      let run_body = local_result_host_value(
        capture.selected_configuration_in_original_read(run_file),
        "Run installation",
      )
      let run = match configuration {
        Some(original) => original.run_installation(run_file, run_body)
        None if publication is Some(original) =>
          original.configuration.run_installation(run_file, run_body)
        None => local_run_installation(local_check_original_text(run_body))
      }
      if run.source_free is None {
        stop("LocalOriginalRunReferenceMismatch")
      }
      let managed = local_result_host_value(
        capture.managed_root_path_in_original_read(),
        "managed Store root",
      ).unwrap_or_else(() => stop("LocalManagedRootRequired"))
      (run, managed, None)
    }
  }
  if run.namespace_id != namespace_id {
    stop("LocalOriginalRunReferenceMismatch")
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
            expected_managed.unwrap_or_else(() => {
              self.expected_publication_root()
            }),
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
  let requested = if delivery.files.is_empty() {
    optional(child, "result")
  } else {
    delivery.files[0].result_name
  }
  let result_name = match (preparation, requested) {
    (SelectForSavedRead, Some(name)) if delivery.files.length() <= 1 => name
    _ => {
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
      if delivery.files.length() > 1 {
        local_result_names(
          reference_names,
          delivery.files.map(destination => destination.result_name),
        )[0]
      } else {
        local_result_name(reference_names, requested)
      }
    }
  }
  // Retain the original selection in the existing command record.
  guard @execution.preparation_representation_cost({
      record_headers: 0L,
      reference_slots: 4L,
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
    if preparation is SelectForSavedRead {
      None
    } else {
      Some(store)
    },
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
    capture,
    original,
    binding,
    policy,
    store,
    scope,
    namespace_id,
    result_name,
    report_state: if delivery.json && preparation is SelectForSavedRead {
      Some(saved.state())
    } else {
      None
    },
  }
}

///|
// These installed roles are usable only after the original Journal Read has
// matched the adoption. The physical package and results directory each
// have their own currentness check.
fn LocalCommandPreparationOriginal::adopted_result_settings(
  self : LocalCommandPreparationOriginal,
  capture : @local_host.NativeLocalJournalCapture,
  roles : @run_host.ClientLocalProductSDKSettings,
  runtime : LocalPackagedRuntime,
) -> LocalCommandAdoptedResultSettings raise ClientStop {
  let policy = local_result_host_value(
    capture.bind_adopted_sdk_run_policy_in_original_read(),
    "adopted Run policy",
  )
  let original = name => {
    local_result_host_value(
      capture.selected_configuration_in_original_read(name),
      name,
    )
  }
  let compute = original(roles.compute)
  guard local_project_text_payload_extent(compute.length().to_int64())
    is Some((retained, execution)) else {
    stop("LocalReadOriginalCustodyUnavailable")
  }
  command_preparation_result(
    self.prepare_host_metadata(retained, execution),
    stage=Some("adopted-result-runtime"),
  )
  local_result_host_value(
    capture.bind_adopted_sdk_runtime_in_original_read(runtime.physical, policy),
    "adopted Runtime",
  )
  let run = policy
    .sdk_publication_store()
    .unwrap_or_else(() => stop("LocalOriginalStoreUnavailable"))
  let managed = local_result_host_value(
    capture.managed_root_original_in_original_read(),
    "managed Store root",
  ).unwrap_or_else(() => stop("LocalManagedRootRequired"))
  { policy, run, managed, }
}

///|
fn local_sdk_product_host_settings(
  parent : String,
  roles : @run_host.ClientLocalProductSDKSettings,
  runtime : LocalPackagedRuntime,
) -> LocalHostSettings {
  let (principal, connection) = @run_host.client_local_product_default_control()
  {
    account_file: roles.account,
    account_id: principal,
    principal,
    connection,
    state_parent: parent,
    state_name: @run_host.client_local_journal_state_directory(),
    managed_root: parent,
    sqlite_library: runtime.sqlite,
    signature_library: runtime.crypto,
    ttl_ms: roles.journal_ttl_ms,
    record_limit: roles.journal_record_limit,
    snapshot_bytes: roles.journal_snapshot_bytes,
    installation_files: roles.file_names(),
    source_file: None,
    source_configurations: [],
    source_check_namespaces: (None, None),
    run_file: Some(roles.compute),
    read_file: Some(roles.sdk_read),
    run_policy_profile_file: Some(roles.profile),
    reviewer_file: None,
    initial_host_signing: None,
    model_http_installations: None,
    upstream_model_outputs: None,
    model_registered_sdk_installations: None,
    model_authorization_file: None,
    source_acquisition_answering_authorities: [],
    read_answering_authorities: [],
    calendar_table: None,
    effect_http_installation: None,
  }
}

///|
fn LocalCommandPreparationOriginal::prepare_sdk_product_journal(
  self : LocalCommandPreparationOriginal,
  parent : String,
  source_path : String,
  roles : @run_host.ClientLocalProductSDKSettings,
  initialize : Bool,
  explicit_adopt~ : Bool = false,
) -> Unit raise ClientStop {
  ignore(
    command_preparation_result(
      self.prepare_adoption(
        @local_host.native_local_sdk_adoption_input(parent, source_path, roles),
        initialize || explicit_adopt,
        explicit_adopt~,
        retained_sdk_read=!initialize && !explicit_adopt,
        initialization=@local_host.SharedGenesis,
      ),
      stage=Some("adoption-open"),
    ),
  )
  command_preparation_result(
    self.prepare_adopted_journal({
      initialize_signing: false,
      ttl_ms: roles.journal_ttl_ms,
      max_records: roles.journal_record_limit,
      max_snapshot_bytes: roles.journal_snapshot_bytes,
      initial_host_signing: None,
    }),
    stage=Some("journal-open"),
  )
}

///|
// Open an ordinary saved Result through the same adopted Journal and
// Publication owners. The standard installation's settings are selected
// by their Common roles; the adopted SDK read describes the original Run.
async fn LocalCommandPreparationOriginal::execute_adopted_saved_result(
  self : LocalCommandPreparationOriginal,
  parent : String,
  runtime : LocalPackagedRuntime,
  child : @argparse.Matches,
) -> String raise ClientStop {
  let directory = @env.current_dir().unwrap_or_else(() => {
    stop("ProjectConfigurationDirectoryUnavailable")
  })
  let delivery = local_result_delivery_selection(child, directory)
  if delivery.files.is_empty() {
    local_result_stdout_only(child)
  }
  ignore(local_result_format(child))
  guard self.native_storage.publication_snapshot_bytes is Some(_) &&
    self.native_storage.journal_shared_wal_bytes > 0L else {
    stop("LocalPublicationOriginalStorageUnavailable")
  }
  let quote = local_host_metadata_price(
    local_host_metadata_units(9L, 42L, 5L, 2L * parent.length().to_int64()),
  )
  command_preparation_result(
    self.prepare_host_metadata(quote, quote),
    stage=Some("adopted-result-metadata"),
  )
  let roles = @run_host.client_local_product_sdk_settings()
  let source_path = parent + "/source"
  let settings = local_sdk_product_host_settings(parent, roles, runtime)
  self.prepare_sdk_product_journal(parent, source_path, roles, false)
  if !delivery.files.is_empty() {
    return self.present_command((host, capture) => {
      let (original, settings, crypto) = self.prepare_adopted_result_in_read(
        host, capture, settings, roles, runtime, child,
      )
      original.file_presentation(settings, crypto, delivery, "", "")
    })
  }
  self.read_saved_stdout((host, capture) => {
    let (original, settings, crypto) = self.prepare_adopted_result_in_read(
      host, capture, settings, roles, runtime, child,
    )
    original.select_saved_result(
      settings.principal,
      local_result_format(child),
      _ => local_generation_cid(crypto),
    )
  })
}

///|
fn LocalCommandPreparationOriginal::prepare_adopted_result_in_read(
  self : Self,
  host : @local_host.NativeLocalHostConnection,
  capture : @local_host.NativeLocalJournalCapture,
  settings : LocalHostSettings,
  roles : @run_host.ClientLocalProductSDKSettings,
  runtime : LocalPackagedRuntime,
  child : @argparse.Matches,
) -> (LocalCommandResultOriginal, LocalHostSettings, @local_crypto.Library) raise ClientStop {
  guard self.host is Some(physical) &&
    self.pair is Some(pair) &&
    physical.borrow_local_host_sqlite(pair) is Ok(sqlite) else {
    stop("LocalBusinessOriginalUnavailable")
  }
  let crypto = command_preparation_result(
    self.library(true),
    stage=Some("result-Crypto"),
  )
  let adopted = self.adopted_result_settings(capture, roles, runtime)
  let (principal, connection) = adopted.policy.subjects()
  let settings = { ..settings, principal, connection, }
  let original = self.prepare_original_result(
    host,
    capture,
    settings,
    roles.compute,
    runtime,
    sqlite,
    child,
    adopted=Some(adopted),
    preparation=SelectForSavedRead,
  )
  (original, settings, crypto)
}
