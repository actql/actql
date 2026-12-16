///|
priv struct LocalHostSettings {
  account_file : String
  account_id : String
  principal : String
  connection : String
  state_parent : String
  state_name : String
  managed_root : String
  sqlite_library : String
  signature_library : String
  ttl_ms : Double
  record_limit : Int32
  snapshot_bytes : Int64
  installation_files : Array[String]
  source_file : String?
  run_file : String?
  read_file : String?
  run_policy_profile_file : String?
  reviewer_file : String?
  initial_host_signing : (String, String, String)?
  model_http_installations : Array[LocalModelHttpInstallationSettings]?
}

///|
priv struct LocalModelHttpInstallationSettings {
  task_id : String
  files : @local_host.NativeModelHttpConfigurationFiles
  provider_id : String
  response_profile_cid : String
  execution_file : String?
  policy_file : String?
}

///|
fn local_settings_text(
  object : @decode.ObjectView,
  key : String,
) -> String raise ClientStop {
  @local_values.client_local_operator_settings_text(object, key).unwrap_or_else(() => {
      stop("InvalidLocalHostConfiguration")
    },
  )
}

///|
// The operator's protected settings select only already adopted documents.
// Credential bytes remain in the private file named by the installation.
fn local_model_http_installation_settings(
  cursor : @decode.Cursor,
  installation_files : Array[String],
) -> LocalModelHttpInstallationSettings raise ClientStop {
  let child = @decode.indexed_child_construction_extent()
  let retained = local_host_metadata_price(
    local_host_metadata_units(4L, 12L, 1L, 0L),
  )
  let execution = local_host_metadata_price(
    local_host_metadata_units(
      20L + 9L * child.record_headers,
      45L + 9L * child.reference_slots,
      12L + 9L * child.scalar_words,
      0L,
    ),
  )
  local_host_metadata_prepare(retained, execution)
  let fields = local_host_settings_object(
    cursor,
    [
      "task_id", "provider_id", "credential_installation", "installation_revision",
      "configuration_contract", "response_profile", "response_profile_cid", "execution_file",
      "run_policy_file",
    ],
    4,
    "InvalidLocalModelHttpInstallation",
  )
  let provider_id = local_settings_text(fields, "provider_id")
  let task_id = local_settings_text(fields, "task_id")
  let setting = local_settings_text(fields, "credential_installation")
  let installation_revision = local_settings_text(
    fields, "installation_revision",
  )
  let configuration_contract = local_settings_text(
    fields, "configuration_contract",
  )
  let response_profile = local_settings_text(fields, "response_profile")
  let response_profile_cid = local_settings_text(fields, "response_profile_cid")
  if task_id.length() > 128 ||
    task_id.contains("\u{0}") ||
    provider_id.length() > 128 ||
    provider_id.contains("\u{0}") ||
    response_profile_cid.length() != 71 ||
    !response_profile_cid.has_prefix("sha256:") ||
    setting == installation_revision ||
    setting == configuration_contract ||
    setting == response_profile ||
    installation_revision == configuration_contract ||
    installation_revision == response_profile ||
    configuration_contract == response_profile {
    stop("InvalidLocalModelHttpInstallation")
  }
  let configuration_files = [
    setting, installation_revision, configuration_contract, response_profile,
  ]
  for name in configuration_files {
    if !installation_files.contains(name) {
      stop("LocalModelHttpOriginalNotSelected")
    }
  }
  let selected_file = fn(key : String) -> String? raise ClientStop {
    match @decode.lookup(fields, key) {
      None => None
      Some(_) => {
        let name = local_settings_text(fields, key)
        if !installation_files.contains(name) ||
          configuration_files.contains(name) {
          stop("LocalModelHttpOriginalNotSelected")
        }
        Some(name)
      }
    }
  }
  let execution_file = selected_file("execution_file")
  let policy_file = selected_file("run_policy_file")
  if policy_file is Some(_) && policy_file == execution_file {
    stop("LocalModelHttpOriginalNotSelected")
  }
  {
    task_id,
    files: {
      setting,
      installation_revision,
      configuration_contract,
      response_profile,
    },
    provider_id,
    response_profile_cid,
    execution_file,
    policy_file,
  }
}

///|
fn local_model_http_installation_selections(
  cursor : @decode.Cursor,
  installation_files : Array[String],
) -> Array[LocalModelHttpInstallationSettings] raise ClientStop {
  guard @decode.array_length(cursor) is Some(count) &&
    count > 0 &&
    count <= @run_host.client_local_model_configuration_limit() else {
    stop("InvalidLocalModelHttpInstallation")
  }
  let slots = count.to_int64()
  let read = @shape.scale_collection_construction_extent(
    @decode.indexed_child_construction_extent(),
    slots,
  ).unwrap_or_else(() => stop("LocalCommandPreparationLayoutUnavailable"))
  let retained = local_host_metadata_price(
    local_host_metadata_units(4L + slots, 4L + 2L * slots, 5L, 0L),
  )
  let working = local_host_metadata_price(
    local_host_metadata_units(
      4L + slots + read.record_headers,
      4L + 2L * slots + read.reference_slots,
      5L + read.scalar_words,
      0L,
    ),
  )
  local_host_metadata_prepare(retained, working)
  let selections : Array[LocalModelHttpInstallationSettings] = Array(
    capacity=count,
  )
  for index in 0..<count {
    let selected = local_model_http_installation_settings(
      @decode.element_at(cursor, index).unwrap(),
      installation_files,
    )
    for prior in selections {
      if prior.task_id == selected.task_id ||
        prior.files.setting == selected.files.setting {
        stop("InvalidLocalModelHttpInstallation")
      }
    }
    selections.push(selected)
  }
  selections
}

///|
// The actual Journal policy uses the existing Int count representation. This
// conversion grants no storage and does not reserve future record capacity.
fn local_host_journal_record_limit(records : Int64) -> Int32? {
  @local_values.client_local_operator_journal_record_limit(records)
}

///|
// Finite physical settings are selected by the operator, never by a Program.
// Limits are explicit; no existing Owner budget is silently increased.
fn local_host_settings(text : String) -> LocalHostSettings raise ClientStop {
  // Count the bounded typed decode, not consumers of these immutable fields.
  native_timing_count(27)
  let cursor = local_host_settings_cursor(text)
  local_host_settings_fields_prepare()
  let root = local_host_settings_object(
    cursor,
    ["version", "native", "state_dir", "account_config"],
    0,
    "InvalidLocalHostConfiguration",
  )
  guard local_settings_text(root, "version") == "actql-config/0.1" &&
    @decode.lookup(root, "native") is Some(native) else {
    stop("InvalidLocalHostConfiguration")
  }
  let native = local_host_settings_object(
    native,
    ["check_environment", "local"],
    1,
    "InvalidLocalHostConfiguration",
  )
  guard @decode.lookup(native, "local") is Some(fields) else {
    stop("LocalHostConfigurationRequired")
  }
  let fields = local_host_settings_object(
    fields,
    @local_values.client_local_operator_settings_keys(),
    2,
    "InvalidLocalHostConfiguration",
  )
  let number = fn(key : String) -> Int64 raise ClientStop {
    guard @decode.lookup(fields, key) is Some(value) &&
      @decode.safe_integer(value) is Ok(value) else {
      stop("InvalidLocalHostConfiguration")
    }
    value
  }
  let ttl = number("submission_ttl_ms")
  let records = local_host_journal_record_limit(number("journal_record_limit")).unwrap_or_else(() => {
      stop("InvalidLocalHostLimits")
    },
  )
  let snapshot = number("journal_snapshot_bytes")
  if ttl < 1L || ttl > 86400000L || snapshot < 1L || snapshot > 536870912L {
    stop("InvalidLocalHostLimits")
  }
  let selected_files = @decode.lookup(fields, "installation_files")
  let count = match selected_files {
    None => 0
    Some(files) =>
      @decode.array_length(files).unwrap_or_else(() => {
        stop("InvalidLocalInstallationSelection")
      })
  }
  local_host_settings_array_prepare(count)
  let installation_files = @local_values.client_local_operator_installation_files(
    selected_files,
  ).unwrap_or_else(() => stop("InvalidLocalInstallationSelection"))
  let initial_host_signing = match
    @decode.lookup(fields, "initial_host_signing") {
    None => None
    Some(value) => {
      let selected = local_host_settings_object(
        value,
        ["principal", "connection", "resource"],
        3,
        "InvalidInitialHostSigningSelection",
      )
      let principal = local_settings_text(selected, "principal")
      let connection = local_settings_text(selected, "connection")
      let resource = local_settings_text(selected, "resource")
      for text in [principal, connection, resource] {
        if text.length() > 256 || text.contains("\u{0}") {
          stop("InvalidInitialHostSigningSelection")
        }
      }
      Some((principal, connection, resource))
    }
  }
  let settings : LocalHostSettings = {
    account_file: local_settings_text(root, "account_config"),
    account_id: local_settings_text(fields, "account_id"),
    principal: local_settings_text(fields, "principal"),
    connection: local_settings_text(fields, "connection"),
    state_parent: local_settings_text(fields, "state_parent"),
    state_name: local_settings_text(fields, "state_name"),
    managed_root: local_settings_text(fields, "managed_root"),
    sqlite_library: local_settings_text(fields, "sqlite_library"),
    signature_library: local_settings_text(fields, "signature_library"),
    ttl_ms: ttl.to_double(),
    record_limit: records,
    snapshot_bytes: snapshot,
    installation_files,
    initial_host_signing,
    model_http_installations: match
      @decode.lookup(fields, "model_http_installations") {
      None => None
      Some(value) =>
        Some(
          local_model_http_installation_selections(value, installation_files),
        )
    },
    run_policy_profile_file: match
      @decode.lookup(fields, "run_policy_profile_file") {
      None => None
      Some(_) => Some(local_settings_text(fields, "run_policy_profile_file"))
    },
    reviewer_file: match @decode.lookup(fields, "reviewer_file") {
      None => None
      Some(_) => Some(local_settings_text(fields, "reviewer_file"))
    },
    read_file: match @decode.lookup(fields, "read_file") {
      None => None
      Some(_) => Some(local_settings_text(fields, "read_file"))
    },
    run_file: match @decode.lookup(fields, "run_file") {
      None => None
      Some(_) => Some(local_settings_text(fields, "run_file"))
    },
    source_file: match @decode.lookup(fields, "source_file") {
      None => None
      Some(_) => Some(local_settings_text(fields, "source_file"))
    },
  }
  if settings.principal.length() > 512 || settings.connection.length() > 512 {
    stop("InvalidLocalHostConfiguration")
  }
  if settings.reviewer_file is Some(file) &&
    !settings.installation_files.contains(file) {
    stop("LocalReviewerOriginalNotSelected")
  }
  if settings.run_policy_profile_file is Some(file) &&
    !settings.installation_files.contains(file) {
    stop("LocalRunPolicyProfileNotSelected")
  }
  if @decode.lookup(root, "state_dir") is Some(value) {
    guard @decode.text(value) is Ok(path) &&
      path == settings.state_parent + "/" + settings.state_name else {
      stop("ConflictingLocalHostState")
    }
  }
  settings
}

///|
fn local_runtime_binding_issue(
  issue : @local_host.NativeLocalRuntimeBindingIssue,
) -> String {
  match issue {
    EnvironmentMismatch => "PackagedLocalRuntimeEnvironmentMismatch"
    SourceOriginalChanged => "PackagedLocalRuntimeSourceChanged"
    InstalledAssetsMismatch => "PackagedLocalRuntimeAssetsMismatch"
  }
}

///|
fn local_host_issue(issue : @local_host.NativeLocalAdoptionIssue) -> String {
  match issue {
    SourceChanged => "LocalConfigurationChanged"
    CustodyLost => "LocalHostCustodyLost"
    ContentEvidenceKeyUnavailable => "ContentEvidenceKeyUnavailable"
    Journal(Checkpoint(Expired)) => "CheckpointExpired"
    AmbiguousInitialization | TransactionUnknown => "LocalAdoptionUnknown"
    issue if issue.requires_transaction_reconciliation() =>
      "LocalAdoptionUnknown"
    Journal(RuntimeBinding(cause)) => local_runtime_binding_issue(cause)
    InstallationReadTransactionFailure(Journal(RuntimeBinding(cause)), _) =>
      local_runtime_binding_issue(cause)
    ForeignAccount => "ForeignLocalAccount"
    Fenced => "LocalHostFenced"
    _ => "LocalHostAdoptionRefused"
  }
}

///|
fn[T] local_host_result(
  value : Result[T, @local_host.NativeLocalAdoptionIssue],
) -> T raise ClientStop {
  match value {
    Ok(value) => value
    Err(issue) => stop(local_host_issue(issue))
  }
}

///|
async fn execute_native_local_adoption(
  matches : @argparse.Matches,
  operation : String,
  child : @argparse.Matches,
  preparation~ : LocalCommandPreparationOriginal? = None,
  preparation_runtime~ : LocalPackagedRuntime? = None,
  configuration_original~ : (String, LocalHostSettings)? = None,
) -> String raise ClientStop {
  native_timing_begin(12)
  defer native_timing_end(12)
  guard preparation is Some(original) else {
    guard command_preparation_invocation.val is Some(owner) else {
      stop("ExplicitLocalConfigurationRequiresOriginalSupplier")
    }
    return owner.execute_operator_command(matches, operation, child)
  }
  let root = required(matches, "config-root")
  let name = required(matches, "config-file")
  let input_root = local_document_root(matches, root)
  // Refuse an untrusted discovery root before loading configuration-selected
  // physical libraries. The adoption Owner rechecks all original generations.
  let selected_root = command_preparation_result(
    original.select_configuration_root(root),
    stage=Some("configuration-root"),
  )
  let root_ownership = selected_root
    .private_ownership()
    .unwrap_or_else(() => stop("LocalConfigurationRootUntrusted"))
  // The selected Product path already read and decoded this exact body. Its
  // original Session still compares the bytes before opening the Journal.
  let (configuration, settings) = match configuration_original {
    Some(configured) => configured
    None => {
      let body = local_host_configuration_text_file(root, name)
      (body, local_host_settings(body))
    }
  }
  if local_project_explicit_operator_selected(matches) {
    guard original.project is Some(project) &&
      local_product_selected_location(Some(project.state_directory), None)
      is { parent_path, directory_name, } &&
      parent_path == settings.state_parent &&
      directory_name == settings.state_name else {
      stop("ConflictingLocalHostState")
    }
    if project.profile == Some("mock") &&
      matches.subcommand is Some(("check" | "run", _)) &&
      !(settings.model_http_installations is Some([_])) {
      stop("LocalOriginalModelHttpEffectUnavailable")
    }
  }
  if configuration_original is None && preparation_runtime is Some(runtime) {
    if settings.sqlite_library != runtime.sqlite ||
      settings.signature_library != runtime.crypto ||
      !settings.installation_files.contains("runtime.json") {
      stop("PackagedLocalRuntimeChanged")
    }
    local_product_require_same_runtime_wire(
      text_file(root, "runtime.json", 65536L),
      @run_host.client_native_local_runtime_original(runtime.manifest),
    )
  }
  let (environment_file, evidence_cid) = local_configuration(configuration)
  let environment = text_file(root, environment_file, 65536L)
  let check_environment = local_command_check_environment(
    operation, child, environment, evidence_cid,
  )
  guard selected_root.private_ownership() is Ok(current) &&
    current == root_ownership else {
    stop("LocalConfigurationRootUntrusted")
  }
  if optional(matches, "host-config") is Some(_) &&
    settings.initial_host_signing is None {
    stop("LocalConfiguredHostInstallationUnavailable")
  }
  if settings.initial_host_signing is Some(_) {
    ignore(original.select_operator_host(matches, false))
  }
  let profile = original.project.bind(project => project.profile)
  // Portable Model projects report the connection after admitting their
  // installed bindings in local_command_project_environment.
  if profile != Some("mock") &&
    !(original.project is Some(project) && project.portable_model is Some(_)) &&
    local_project_execution_operation(operation) {
    local_project_report_connection(profile, "LOCAL", settings.connection)
  }
  // The operator selects installation originals separately from submitted
  // Program data. Their bytes and generations join the same adoption intent;
  // naming a file installs no Source, Policy, credential or execution grant.
  if settings.model_http_installations is Some(models) {
    let installed = settings.installation_files
    let host_file = settings.initial_host_signing is Some(_) ||
      installed.contains("host.json")
    let add_host = settings.initial_host_signing is Some(_) &&
      !installed.contains("host.json")
    let count = installed.length() + 2 + (if add_host { 1 } else { 0 })
    let allowed = Int32::min(
      @run_host.client_local_model_configuration_file_limit(models.length()),
      count - (if host_file { 1 } else { 0 }),
    )
    if !@run_host.client_local_configuration_file_count_supported(
        count,
        host_file,
        allowed,
        models.length(),
      ) {
      stop("LocalModelHttpConfigurationLimit")
    }
    // The command's distinct input vector and the selected Model descriptor
    // are live through the next capture's separately funded snapshot.
    let bindings = models.length().to_int64()
    let inventory = local_host_metadata_price(
      local_host_metadata_units(
        10L + bindings,
        32L + 2L * count.to_int64() + 6L * bindings,
        18L,
        0L,
      ),
    )
    local_host_metadata_prepare(inventory, inventory)
  }
  let selected_files = [name, environment_file]
  for file in settings.installation_files {
    if selected_files.contains(file) || file == settings.account_file {
      stop("InvalidLocalInstallationSelection")
    }
    selected_files.push(file)
  }
  // Retain the actual operator Host file separately from the eight existing
  // implementation originals. Its name supplies no signer or Account grant.
  if settings.initial_host_signing is Some(_) &&
    !selected_files.contains("host.json") {
    selected_files.push("host.json")
  }
  let (selected_source, declared_file_source, resident_source) = match
    settings.source_file {
    None => (None, None, None)
    Some(file) => {
      if !settings.installation_files.contains(file) {
        stop("LocalSourceOriginalNotSelected")
      }
      let text = text_file(root, file, 65536L)
      let installation = local_prepare_source_installation(text)
      // Give the parsed identity the same captured file name and bytes that
      // adoption reads. The identity alone cannot authorize a Source.
      let binding = local_host_metadata_price(
        local_host_metadata_units(4L, 8L, 2L, 0L),
      )
      local_host_metadata_prepare(binding, binding)
      let body = @utf8.encode(text)
      let selected = Some((file, body))
      match installation {
        DeclaredFile(material) =>
          (selected, Some({ name: file, body, material, }), None)
        Resident(settings) => {
          let binding : @local_host.NativeLocalRuntimeSourceOriginal = {
            name: file,
            body,
            sources: settings.sources.map(source => {
              (source.source_ref, source.source_contract_cid)
            }),
          }
          (selected, None, Some({ binding, settings, }))
        }
      }
    }
  }
  let (selected_run, run_original) = match settings.run_file {
    None => (None, None)
    Some(file) => {
      if !settings.installation_files.contains(file) {
        stop("LocalRunOriginalNotSelected")
      }
      let original = local_command_run_installation_original(
        file,
        text_file(root, file, 65536L),
      )
      (Some((file, original.body)), Some(original))
    }
  }
  let selected_read = match settings.read_file {
    None => None
    Some(file) => {
      if !settings.installation_files.contains(file) {
        stop("LocalReadPolicyOriginalNotSelected")
      }
      let body = text_file(root, file, 65536L)
      ignore(local_read_installation_or_stop(body))
      Some((file, @utf8.encode(body)))
    }
  }
  let selected_reviewer = local_selected_effect_reviewer_original(
    root, settings,
  )
  if !local_command_preparation_operation_selected(
      matches,
      operation,
      original.business is Some(_),
      retained_stream_selected=original.native_storage.publication_snapshot_bytes
        is Some(_),
    ) {
    stop("LocalCommandPreparationOperationUnavailable")
  }
  let additional : Array[(String, Bytes)] = []
  for
    selected in [
      selected_source, selected_run, selected_read, selected_reviewer,
    ] {
    if selected is Some(value) {
      additional.push(value)
    }
  }
  original.execute_adopted_command(
    operation,
    root,
    {
      configuration_name: name,
      configuration_body: @utf8.encode(configuration),
      settings,
      environment_name: environment_file,
      environment_body: @utf8.encode(environment),
      environment: check_environment,
      run_original,
      declared_file_source,
      resident_source,
    },
    selected_files,
    additional,
    input_root,
    child,
    public_run=matches.subcommand is Some(("run", _)),
    preparation_runtime~,
  )
}

///|
// Observe the original journal only. A missing record cannot authorize a new
// submission, preparation, acquisition or physical start. The epoch Owner
// authenticates the original token, including after its admission expiry.
fn local_submission_lookup(
  host : @local_host.NativeLocalHostConnection,
  settings : LocalHostSettings,
  crypto : @local_crypto.Library,
  input_root : String,
  child : @argparse.Matches,
  capture~ : @local_host.NativeLocalJournalCapture? = None,
) -> String raise ClientStop {
  local_submission_lookup_selected(
    host,
    settings,
    crypto,
    () => {
      @local_host.admit_native_client_submission_reference(
        text_file(input_root, required(child, "submission-ref-file"), 4096L),
      ).unwrap_or_else(() => stop("InvalidSubmissionRef"))
    },
    capture~,
  )
}

///|
fn local_request_lookup(
  host : @local_host.NativeLocalHostConnection,
  settings : LocalHostSettings,
  crypto : @local_crypto.Library,
  child : @argparse.Matches,
  capture~ : @local_host.NativeLocalJournalCapture? = None,
) -> String raise ClientStop {
  if capture is Some(original) {
    let scope = local_host_result(
      original.authority_scope_cid_in_original_read(
        settings.principal,
        settings.connection,
      ),
    )
    let observed = original
      .lookup_submitted_intent_by_request_id_in_original_read(
        settings.principal,
        settings.connection,
        scope,
        required(child, "request-id"),
        @env.now().to_double(),
      )
      .unwrap_or_else(() => stop("LocalRequestLookupUnavailable"))
      .unwrap_or_else(() => stop("LocalRequestHistoryUnavailable"))
    guard observed is @local_host.Submitted(record) else {
      stop("LocalRequestHistoryUnavailable")
    }
    // The same Owner already checked RunRead and Submit around its one clock
    // and selected row. Keep that admitted row; do not look it up a second time.
    return local_submission_lookup_reply(
      host,
      settings,
      crypto,
      @local_host.native_client_submitted_intent_reference(record),
      scope,
      observed,
      capture~,
    )
  }
  let scope = local_host_result(
    host.authority_scope_cid(settings.principal, settings.connection, crypto),
  )
  let reply = local_submission_lookup_selected(host, settings, crypto, () => {
    let reference = host
      .lookup_submission_reference_by_request_id(
        crypto,
        settings.principal,
        settings.connection,
        required(child, "request-id"),
        @env.now().to_double(),
      )
      .unwrap_or_else(() => stop("LocalRequestLookupUnavailable"))
    reference.unwrap_or_else(() => stop("LocalRequestHistoryUnavailable"))
  })
  // Independent compatibility entrance retains its original read boundary.
  if !local_run_operation_allowed(host, settings, crypto, scope, "read") {
    stop("LocalRequestReadAuthorizationDenied")
  }
  reply
}

///|
fn local_submission_lookup_selected(
  host : @local_host.NativeLocalHostConnection,
  settings : LocalHostSettings,
  crypto : @local_crypto.Library,
  select_reference : () -> @local_host.NativeClientSubmissionReference raise ClientStop,
  capture~ : @local_host.NativeLocalJournalCapture? = None,
) -> String raise ClientStop {
  let authorized = match capture {
    Some(original) =>
      original.authorize_in_original_read({
        principal: settings.principal,
        connection: settings.connection,
        resource: "run",
        operation: "submit",
      })
    None =>
      host.authorize({
        principal: settings.principal,
        connection: settings.connection,
        resource: "run",
        operation: "submit",
      })
  }
  guard authorized is Ok(Allow(_)) else {
    stop("LocalSubmissionAuthorizationDenied")
  }
  let reference = select_reference()
  let scope = local_host_result(
    match capture {
      Some(original) =>
        original.authority_scope_cid_in_original_read(
          settings.principal,
          settings.connection,
        )
      None =>
        host.authority_scope_cid(
          settings.principal,
          settings.connection,
          crypto,
        )
    },
  )
  let observed = match capture {
    Some(original) =>
      original
      .lookup_submitted_intent_in_original_read(
        settings.principal,
        settings.connection,
        scope,
        reference,
        @env.now().to_double(),
      )
      .unwrap_or_else(() => stop("LocalSubmissionLookupUnavailable"))
    None => {
      let journal = local_host_result(host.run_journal())
      let epoch = local_host_result(host.epoch_authority())
      let observed = journal
        .lookup_submitted_intent(
          epoch,
          reference,
          scope,
          true,
          @env.now().to_double(),
        )
        .unwrap_or_else(() => stop("LocalSubmissionLookupUnavailable"))
      guard host.authorize({
          principal: settings.principal,
          connection: settings.connection,
          resource: "run",
          operation: "submit",
        })
        is Ok(Allow(_)) else {
        stop("LocalSubmissionAuthorizationDenied")
      }
      observed
    }
  }
  local_submission_lookup_reply(
    host,
    settings,
    crypto,
    reference,
    scope,
    observed,
    capture~,
  )
}

///|
// Projection of the same checked original. It creates no preparation or Run;
// a retained Run joins only its original Journal record, never current files.
fn local_submission_lookup_reply(
  host : @local_host.NativeLocalHostConnection,
  settings : LocalHostSettings,
  crypto : @local_crypto.Library,
  reference : @local_host.NativeClientSubmissionReference,
  scope : String,
  observed : @local_host.NativeClientSubmittedIntentLookup,
  capture~ : @local_host.NativeLocalJournalCapture? = None,
) -> String raise ClientStop {
  let reference_json = @json.parse(
    @local_host.native_client_submission_reference_wire(reference),
  ) catch {
    _ => stop("InvalidSubmissionRef")
  }
  let fields : Map[String, Json] = Map([
    ("kind", Json::string("local_submission_lookup")),
    ("submissionRef", reference_json),
    (
      "requestId",
      Json::string(@local_host.native_client_submission_request_id(reference)),
    ),
  ])
  match observed {
    UnresolvedSubmissionHistory =>
      fields.set("history", Json::string("unresolved"))
    Submitted(record) => {
      fields.set("history", Json::string("retained"))
      fields.set(
        "intentCid",
        Json::string(
          @run_host.client_submitted_intent_cid(
            @local_host.native_client_submitted_intent(record),
          ),
        ),
      )
      fields.set(
        "revision",
        Json::string(
          @local_host.native_client_submitted_intent_revision(record).to_string(),
        ),
      )
      match @local_host.native_client_submitted_run_admission(record) {
        None =>
          match
            @local_host.native_client_submitted_preparation_problem(record) {
            None => fields.set("phase", Json::string("preparing"))
            Some((code, classification)) => {
              fields.set("phase", Json::string("preparation_failed"))
              fields.set(
                "problem",
                Json::object(
                  Map::from_array([
                    ("code", Json::string(code)),
                    ("classification", Json::string(classification)),
                  ]),
                ),
              )
            }
          }
        Some(admission) => {
          // Resolve the original durable Run rather than rebuilding a reference
          // from current settings or treating admission revision as control.
          let run = match capture {
            Some(original) =>
              original
              .lookup_submitted_run_in_original_read(
                settings.principal,
                settings.connection,
                scope,
                admission,
              )
              .unwrap_or_else(() => stop("LocalOriginalRunUnavailable"))
            None => {
              let journal = local_host_result(host.run_journal())
              let (_, run) = local_resolve_admitted_run(
                journal,
                admission,
                scope,
                () => local_submit_allowed(host, settings, crypto, scope),
              )
              if !local_submit_allowed(host, settings, crypto, scope) {
                stop("LocalSubmissionAuthorizationDenied")
              }
              run
            }
          }
          let definition = @local_host.native_client_run_definition(run)
          fields.set("ref", local_original_run_reference(definition, scope))
          fields.set(
            "controlRevision",
            Json::string(
              @local_host.native_client_run_record_revision(run).to_string(),
            ),
          )
          fields.set("phase", Json::string("ready"))
          fields.set(
            "runDefinitionCid",
            Json::string(
              @local_host.native_client_submitted_run_definition_cid(admission),
            ),
          )
          fields.set(
            "admittedRevision",
            Json::string(
              @local_host.native_client_submitted_run_admission_revision(
                admission,
              ).to_string(),
            ),
          )
        }
      }
    }
  }
  encode_request_json(Json::object(fields), 4096)
}

///|
// A common Run reference is projected only from the already-admitted original
// definition and currently verified authority. It grants no attach, dispatch,
// delivery or cancellation; each operation still uses its existing Owner.
fn local_original_run_reference(
  definition : @publication.PublicationContract,
  scope : String,
) -> Json raise ClientStop {
  // The definition already owns its admitted immutable fields. Projection
  // does not parse its wire again or obtain another current authorization.
  let run_namespace = @publication.publication_contract_run_definition_scope(
    definition,
  ).unwrap_or_else(() => stop("LocalOriginalRunUnavailable"))
  let reference = Json::object(
    Map([
      ("namespaceId", Json::string(run_namespace)),
      ("authorityScopeCid", Json::string(scope)),
      (
        "runDefinitionCid",
        Json::string(@publication.publication_contract_identity(definition)),
      ),
    ]),
  )
  if !wire_run_ref_shape(reference) {
    stop("LocalRunReferenceInvalid")
  }
  reference
}

///|
// Reply presentation only. The caller must obtain all fields through its same
// current adopted Host/capture; these strings cannot issue authority or a Run.
fn local_adoption_metadata_reply(
  adopted : Bool,
  account_id : String,
  configuration_cid : String,
  adoption_cid : String,
  child : @argparse.Matches,
) -> String raise ClientStop {
  if child.flags.get("json").unwrap_or(false) {
    encode_request_json(
      Json::object(
        Map([
          (
            "kind",
            Json::string(
              if adopted {
                "local_host_adopted"
              } else {
                "local_host_connected"
              },
            ),
          ),
          ("mode", Json::string("local")),
          ("accountId", Json::string(account_id)),
          ("accountConfigurationCid", Json::string(configuration_cid)),
          ("adoptionCid", Json::string(adoption_cid)),
        ]),
      ),
      4096,
    )
  } else {
    "Local Host " +
    (if adopted { "adopted" } else { "connected" }) +
    "; no Run has been admitted.\nAccount: " +
    account_id +
    "\nAdoption: " +
    adoption_cid
  }
}
