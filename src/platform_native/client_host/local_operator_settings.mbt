///|
pub(all) suberror NativeLocalOperatorSettingsIssue {
  NativeLocalOperatorSettingsIssue(String)
}

///|
fn[T] operator_settings_stop(
  issue : String,
) -> T raise NativeLocalOperatorSettingsIssue {
  raise NativeLocalOperatorSettingsIssue(issue)
}

///|
fn fund_operator_settings(
  funding : ((Int64, Int64) -> Bool)?,
  retained : Int64,
  execution : Int64,
) -> Unit raise NativeLocalOperatorSettingsIssue {
  if funding is Some(prepare) && !prepare(retained, execution) {
    operator_settings_stop("LocalCommandPreparationLayoutUnavailable")
  }
}

///|
/// The three files named by one explicitly installed HTTP Effect. These
/// locators are supplied by the adopted Operator configuration. The issuer
/// must already be selected as an ordinary installation file.
pub struct NativeLocalHttpEffectFiles {
  profile : String
  site : String
  publication : String
  issuer : String?
}

///|
fn local_http_effect_files_selected(
  names : Array[String],
  effect : NativeLocalHttpEffectFiles,
) -> Bool {
  let selected = [effect.profile, effect.site, effect.publication]
  let allowed = name => {
    name != "host.json" && local_adoption_name(name) && names.contains(name)
  }
  effect.profile != effect.site &&
  effect.profile != effect.publication &&
  effect.site != effect.publication &&
  selected.all(allowed) &&
  (match effect.issuer {
    None => true
    Some(issuer) => allowed(issuer) && !selected.contains(issuer)
  })
}

///|
fn local_http_effect_installations_selected(
  names : Array[String],
  effects : Array[NativeLocalHttpEffectFiles],
) -> Bool {
  if effects.is_empty() || effects.length() > names.length() {
    return false
  }
  for index, effect in effects {
    if !local_http_effect_files_selected(names, effect) {
      return false
    }
    for earlier in 0..<index {
      if effects[earlier].profile == effect.profile {
        return false
      }
    }
  }
  true
}

///|
fn NativeLocalHttpEffectFiles::selects_document(
  self : Self,
  name : String,
) -> Bool {
  name == self.profile || name == self.site || name == self.publication
}

///|
fn local_operator_http_effect_installations(
  value : @decode.Cursor,
  names : Array[String],
  funding : ((Int64, Int64) -> Bool)?,
) -> Array[NativeLocalHttpEffectFiles] raise NativeLocalOperatorSettingsIssue {
  let invalid = "InvalidLocalHttpEffectInstallation"
  let select = fn(
    cursor : @decode.Cursor,
    depth : Int32,
  ) -> NativeLocalHttpEffectFiles raise NativeLocalOperatorSettingsIssue {
    let fields = native_local_operator_settings_object(
      funding,
      cursor,
      ["profile_file", "site_file", "publication_file", "issuer_file"],
      depth,
      invalid,
    )
    let issuer = match @decode.lookup(fields, "issuer_file") {
      None => None
      Some(original) =>
        match @decode.text(original) {
          Ok(name) => Some(name)
          Err(_) => operator_settings_stop(invalid)
        }
    }
    {
      profile: local_settings_text(fields, "profile_file"),
      site: local_settings_text(fields, "site_file"),
      publication: local_settings_text(fields, "publication_file"),
      issuer,
    }
  }
  let effects = match @decode.array_length(value) {
    None => {
      operator_settings_array_prepare(funding, 1)
      [select(value, 3)]
    }
    Some(count) => {
      guard count > 0 && count <= names.length() else {
        operator_settings_stop(invalid)
      }
      operator_settings_array_prepare(funding, count)
      let items = @decode.elements(value).unwrap_or_else(() => {
        operator_settings_stop(invalid)
      })
      let effects = Array(capacity=count)
      for item in items {
        operator_settings_fields_prepare(funding)
        effects.push(select(item, 4))
      }
      effects
    }
  }
  guard local_http_effect_installations_selected(names, effects) else {
    operator_settings_stop(invalid)
  }
  effects
}

///|
pub struct NativeLocalSourceNamespaceSelection {
  name : String
  profiles : Array[String]
}

///|
pub(all) struct LocalHostSettings {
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
  upstream_model_outputs : String?
  source_file : String?
  source_configurations : Array[String]
  source_check_namespaces : (
    NativeLocalSourceNamespaceSelection?,
    NativeLocalSourceNamespaceSelection?,
  )
  run_file : String?
  read_file : String?
  run_policy_profile_file : String?
  reviewer_file : String?
  initial_host_signing : (String, String, String)?
  model_http_installations : Array[LocalModelHttpInstallationSettings]?
  model_registered_sdk_installations : Array[
    LocalRegisteredModelInstallationSettings,
  ]?
  effect_http_installation : Array[NativeLocalHttpEffectFiles]?
  model_authorization_file : String?
  source_acquisition_answering_authorities : Array[(String, Array[String])]
  read_answering_authorities : Array[String]
  calendar_table : String?
}

///|
pub fn LocalHostSettings::selected_model_installation_count(
  self : Self,
) -> Int32 {
  self.model_http_installations.map(items => items.length()).unwrap_or(0) +
  self.model_registered_sdk_installations
  .map(items => items.length())
  .unwrap_or(0)
}

///|
/// Bind explicit operator settings to the already selected Local state parent.
/// The adoption owner still verifies the original files and current Account.
pub fn LocalHostSettings::retained_adoption_input(
  self : Self,
  parent_path : String,
  source_path : String,
  configuration_files : Array[String],
) -> Result[NativeLocalExistingAdoptionInput, NativeLocalAdoptionIssue] {
  guard self.state_parent == parent_path &&
    self.state_name == @host.client_local_journal_state_directory() &&
    self.managed_root == parent_path else {
    return Err(CustodyLost)
  }
  Ok({
    parent_path,
    state_name: self.state_name,
    source_path,
    source_name: self.account_file,
    account_id: self.account_id,
    configuration_files,
    managed_root_path: Some(
      parent_path + "/" + @host.client_local_publication_results_directory(),
    ),
  })
}

///|
/// Select the files named by the adopted operator configuration.
pub fn LocalHostSettings::selected_configuration_names(
  self : Self,
  configuration_name : String,
  environment_name : String,
) -> Array[String] raise NativeLocalOperatorSettingsIssue {
  let names = [configuration_name, environment_name]
  for name in self.installation_files {
    if names.contains(name) || name == self.account_file {
      operator_settings_stop("InvalidLocalInstallationSelection")
    }
    names.push(name)
  }
  if self.initial_host_signing is Some(_) && !names.contains("host.json") {
    names.push("host.json")
  }
  names
}

///|
/// Explicit operator configuration is read only from the selected root. No
/// document, URI or failed Remote negotiation can select an embedded engine.
pub fn native_local_check_environment_selection(
  text : String,
) -> (String, String) raise NativeLocalOperatorSettingsIssue {
  let source = match
    @source.parse_json_bytes_preserving(@utf8.encode(text), {
      max_input_bytes: 65536,
      max_nodes: 4096,
      max_depth: 16,
    }) {
    Ok(value) => value
    Err(_) => operator_settings_stop("InvalidLocalConfiguration")
  }
  let root = match
    @decode.admit(source, {
      max_nodes: 4096,
      max_depth: 16,
      max_string_bytes: 65536,
      max_total_string_bytes: 65536,
    }) {
    Ok(value) => value
    Err(_) => operator_settings_stop("InvalidLocalConfiguration")
  }
  let object = match
    @decode.closed_object(root, [
      "version", "native", "state_dir", "account_config",
    ]) {
    Ok(value) => value
    Err(_) => operator_settings_stop("InvalidLocalConfiguration")
  }
  let text_field = fn(object, key) {
    @decode.lookup(object, key).bind(value => @decode.text(value).to_option())
  }
  guard text_field(object, "version") == Some("actql-config/0.1") &&
    @decode.lookup(object, "native") is Some(native) else {
    operator_settings_stop("InvalidLocalConfiguration")
  }
  if @decode.lookup(object, "state_dir") is Some(value) &&
    @decode.text(value) is Err(_) {
    operator_settings_stop("InvalidLocalConfiguration")
  }
  let native = match
    @decode.closed_object(native, ["check_environment", "local", "source"]) {
    Ok(value) => value
    Err(_) => operator_settings_stop("InvalidLocalConfiguration")
  }
  guard @decode.lookup(native, "check_environment") is Some(environment) else {
    operator_settings_stop("InvalidLocalConfiguration")
  }
  local_check_environment_original(environment)
}

///|
/// Classify the exact admitted configuration body, before choosing any
/// installed Source or Store. A configuration-only input supplies no ports.
pub fn native_local_check_environment_only(
  root : @decode.Cursor,
) -> (String, String)? raise NativeLocalOperatorSettingsIssue {
  guard @decode.closed_object(root, ["version", "native"]) is Ok(object) &&
    @decode.lookup(object, "native") is Some(native) &&
    @decode.closed_object(native, ["check_environment"]) is Ok(fields) &&
    @decode.lookup(fields, "check_environment") is Some(environment) else {
    return None
  }
  let version = @decode.lookup(object, "version").bind(value => {
    @decode.text(value).to_option()
  })
  guard version == Some("actql-config/0.1") else {
    operator_settings_stop("InvalidLocalConfiguration")
  }
  Some(local_check_environment_original(environment))
}

///|
fn local_check_environment_original(
  environment : @decode.Cursor,
) -> (String, String) raise NativeLocalOperatorSettingsIssue {
  let environment = local_check_environment_fields(environment)
  let text_field = name => {
    @decode.lookup(environment, name).bind(value => {
      @decode.text(value).to_option()
    })
  }
  guard text_field("file") is Some(file) &&
    !file.is_empty() &&
    text_field("evidence_bundle_cid") is Some(cid) else {
    operator_settings_stop("InvalidLocalConfiguration")
  }
  (file, cid)
}

///|
fn local_check_environment_fields(
  environment : @decode.Cursor,
) -> @decode.ObjectView raise NativeLocalOperatorSettingsIssue {
  match
    @decode.closed_object(environment, [
      "file", "evidence_bundle_cid", "calendar_table",
    ]) {
    Ok(value) => value
    Err(_) => operator_settings_stop("InvalidLocalConfiguration")
  }
}

///|
pub(all) struct LocalModelHttpInstallationSettings {
  task_id : String
  files : NativeModelHttpConfigurationFiles
  provider_id : String
  response_profile_cid : String
  execution_file : String?
  policy_file : String?
}

///|
pub(all) struct LocalRegisteredModelInstallationSettings {
  task_id : String
  provider_id : String
  response_profile : String
  response_profile_cid : String
  execution_file : String
  policy_file : String
}

///|
fn local_model_installation_identity(
  fields : @decode.ObjectView,
) -> (String, String, String) raise NativeLocalOperatorSettingsIssue {
  let task = local_settings_text(fields, "task_id")
  let provider = local_settings_text(fields, "provider_id")
  let profile = local_settings_text(fields, "response_profile_cid")
  if task.length() > 128 ||
    task.contains("\u{0}") ||
    provider.length() > 128 ||
    provider.contains("\u{0}") ||
    profile.length() != 71 ||
    !profile.has_prefix("sha256:") {
    operator_settings_stop("InvalidLocalModelHttpInstallation")
  }
  (task, provider, profile)
}

///|
fn local_model_selected_file(
  fields : @decode.ObjectView,
  key : String,
  installation_files : Array[String],
  excluded : Array[String],
) -> String? raise NativeLocalOperatorSettingsIssue {
  match @decode.lookup(fields, key) {
    None => None
    Some(_) => {
      let name = local_settings_text(fields, key)
      if !installation_files.contains(name) || excluded.contains(name) {
        operator_settings_stop("LocalModelHttpOriginalNotSelected")
      }
      Some(name)
    }
  }
}

///|
fn local_settings_text(
  object : @decode.ObjectView,
  key : String,
) -> String raise NativeLocalOperatorSettingsIssue {
  @local.client_local_operator_settings_text(object, key).unwrap_or_else(() => {
    operator_settings_stop("InvalidLocalHostConfiguration")
  })
}

///|
// The operator's protected settings select only already adopted documents.
// Credential bytes remain in the private file named by the installation.
fn local_model_http_installation_settings(
  funding : ((Int64, Int64) -> Bool)?,
  fields : @decode.ObjectView,
  installation_files : Array[String],
) -> LocalModelHttpInstallationSettings raise NativeLocalOperatorSettingsIssue {
  let child = @decode.indexed_child_construction_extent()
  let retained = operator_metadata_price(
    operator_metadata_units(4L, 12L, 1L, 0L),
  )
  let execution = operator_metadata_price(
    operator_metadata_units(
      20L + 9L * child.record_headers,
      45L + 9L * child.reference_slots,
      12L + 9L * child.scalar_words,
      0L,
    ),
  )
  fund_operator_settings(funding, retained, execution)
  let (task_id, provider_id, response_profile_cid) = local_model_installation_identity(
    fields,
  )
  let setting = local_settings_text(fields, "credential_installation")
  let installation_revision = local_settings_text(
    fields, "installation_revision",
  )
  let configuration_contract = local_settings_text(
    fields, "configuration_contract",
  )
  let response_profile = local_settings_text(fields, "response_profile")
  if setting == installation_revision ||
    setting == configuration_contract ||
    setting == response_profile ||
    installation_revision == configuration_contract ||
    installation_revision == response_profile ||
    configuration_contract == response_profile {
    operator_settings_stop("InvalidLocalModelHttpInstallation")
  }
  let configuration_files = [
    setting, installation_revision, configuration_contract, response_profile,
  ]
  for name in configuration_files {
    if !installation_files.contains(name) {
      operator_settings_stop("LocalModelHttpOriginalNotSelected")
    }
  }
  let execution_file = local_model_selected_file(
    fields, "execution_file", installation_files, configuration_files,
  )
  let policy_file = local_model_selected_file(
    fields, "run_policy_file", installation_files, configuration_files,
  )
  if policy_file is Some(_) && policy_file == execution_file {
    operator_settings_stop("LocalModelHttpOriginalNotSelected")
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
fn local_registered_model_installation_settings(
  funding : ((Int64, Int64) -> Bool)?,
  fields : @decode.ObjectView,
  installation_files : Array[String],
) -> LocalRegisteredModelInstallationSettings raise NativeLocalOperatorSettingsIssue {
  let child = @decode.indexed_child_construction_extent()
  let retained = operator_metadata_price(
    operator_metadata_units(1L, 6L, 0L, 0L),
  )
  let working = operator_metadata_price(
    operator_metadata_units(
      16L + 7L * child.record_headers,
      35L + 7L * child.reference_slots,
      10L + 7L * child.scalar_words,
      0L,
    ),
  )
  fund_operator_settings(funding, retained, working)
  for
    key in [
      "credential_installation", "installation_revision", "configuration_contract",
    ] {
    if @decode.lookup(fields, key) is Some(_) {
      operator_settings_stop("InvalidLocalModelHttpInstallation")
    }
  }
  let (task_id, provider_id, response_profile_cid) = local_model_installation_identity(
    fields,
  )
  guard local_model_selected_file(
      fields,
      "response_profile",
      installation_files,
      [],
    )
    is Some(response_profile) &&
    local_model_selected_file(fields, "execution_file", installation_files, [
      response_profile,
    ])
    is Some(execution_file) &&
    local_model_selected_file(fields, "run_policy_file", installation_files, [
      response_profile, execution_file,
    ])
    is Some(policy_file) else {
    operator_settings_stop("LocalModelHttpOriginalNotSelected")
  }
  {
    task_id,
    provider_id,
    response_profile,
    response_profile_cid,
    execution_file,
    policy_file,
  }
}

///|
fn local_model_http_installation_selections(
  funding : ((Int64, Int64) -> Bool)?,
  cursor : @decode.Cursor,
  installation_files : Array[String],
) -> (
  Array[LocalModelHttpInstallationSettings]?,
  Array[LocalRegisteredModelInstallationSettings]?,
) raise NativeLocalOperatorSettingsIssue {
  guard @decode.array_length(cursor) is Some(count) &&
    count > 0 &&
    count <= @host.client_local_model_configuration_limit() else {
    operator_settings_stop("InvalidLocalModelHttpInstallation")
  }
  let slots = count.to_int64()
  let read = @shape.scale_collection_construction_extent(
    @decode.indexed_child_construction_extent(),
    slots,
  ).unwrap_or_else(() => {
    operator_settings_stop("LocalCommandPreparationLayoutUnavailable")
  })
  let retained = operator_metadata_price(
    operator_metadata_units(7L + slots, 10L + 4L * slots, 8L, 0L),
  )
  let working = operator_metadata_price(
    operator_metadata_units(
      7L + slots + read.record_headers,
      10L + 4L * slots + read.reference_slots,
      8L + read.scalar_words,
      0L,
    ),
  )
  fund_operator_settings(funding, retained, working)
  let portable : Array[LocalModelHttpInstallationSettings] = Array(
    capacity=count,
  )
  let registered : Array[LocalRegisteredModelInstallationSettings] = Array(
    capacity=count,
  )
  let tasks : Array[String] = Array(capacity=count)
  for index in 0..<count {
    let item = @decode.element_at(cursor, index).unwrap()
    let fields = native_local_operator_settings_object(
      funding,
      item,
      [
        "transport", "task_id", "provider_id", "credential_installation", "installation_revision",
        "configuration_contract", "response_profile", "response_profile_cid", "execution_file",
        "run_policy_file",
      ],
      4,
      "InvalidLocalModelHttpInstallation",
    )
    let task = match @decode.lookup(fields, "transport") {
      None => {
        let selected = local_model_http_installation_settings(
          funding, fields, installation_files,
        )
        if portable.any(prior => prior.files.setting == selected.files.setting) {
          operator_settings_stop("InvalidLocalModelHttpInstallation")
        }
        portable.push(selected)
        selected.task_id
      }
      Some(kind) => {
        guard @decode.text(kind) == Ok("registered_sdk") else {
          operator_settings_stop("InvalidLocalModelHttpInstallation")
        }
        let selected = local_registered_model_installation_settings(
          funding, fields, installation_files,
        )
        registered.push(selected)
        selected.task_id
      }
    }
    if tasks.contains(task) {
      operator_settings_stop("InvalidLocalModelHttpInstallation")
    }
    tasks.push(task)
  }
  (
    if portable.is_empty() {
      None
    } else {
      Some(portable)
    },
    if registered.is_empty() {
      None
    } else {
      Some(registered)
    },
  )
}

///|
// The actual Journal policy uses the existing Int count representation. This
// conversion grants no storage and does not reserve future record capacity.
fn local_host_journal_record_limit(records : Int64) -> Int32? {
  @local.client_local_operator_journal_record_limit(records)
}

///|
fn local_operator_answering_authorities(
  values : @decode.Cursor,
  funding : ((Int64, Int64) -> Bool)?,
  invalid : String,
) -> Array[String] raise NativeLocalOperatorSettingsIssue {
  guard @decode.array_length(values) is Some(count) else {
    operator_settings_stop(invalid)
  }
  // Fund both the original slots and the answering-authority owner's sorted list.
  operator_settings_array_prepare(funding, count)
  operator_settings_array_prepare(funding, count)
  guard @decode.elements(values) is Ok(values) else {
    operator_settings_stop(invalid)
  }
  let names : Array[String] = []
  for value in values {
    guard @decode.text(value) is Ok(name) else {
      operator_settings_stop(invalid)
    }
    names.push(name)
  }
  guard @authorization.admit_decision_answering_authorities(names)
    is Ok(authorities) else {
    operator_settings_stop(invalid)
  }
  authorities
}

///|
fn local_source_acquisition_answering_authorities(
  fields : @decode.ObjectView,
  funding : ((Int64, Int64) -> Bool)?,
) -> Array[(String, Array[String])] raise NativeLocalOperatorSettingsIssue {
  guard @decode.lookup(fields, "source_acquisition_answering_authorities")
    is Some(cursor) else {
    return []
  }
  let invalid = "InvalidLocalSourceAcquisitionAnsweringAuthority"
  guard @decode.array_length(cursor) is Some(count) else {
    operator_settings_stop(invalid)
  }
  operator_settings_array_prepare(funding, count)
  guard @decode.elements(cursor) is Ok(entries) else {
    operator_settings_stop(invalid)
  }
  let scopes = @shape.key_admission()
  let selected : Array[(String, Array[String])] = []
  for entry in entries {
    let fields = native_local_operator_settings_object(
      funding,
      entry,
      ["source_ref", "answering_authorities"],
      4,
      invalid,
    )
    let source = local_settings_text(fields, "source_ref")
    guard !source.contains("\u{0}") &&
      @shape.admit_key(scopes, source) &&
      @decode.lookup(fields, "answering_authorities") is Some(values) else {
      operator_settings_stop(invalid)
    }
    let authorities = local_operator_answering_authorities(
      values, funding, invalid,
    )
    selected.push((source, authorities))
  }
  selected
}

///|
// Finite physical settings are selected by the operator, never by a Program.
// Limits are explicit; no existing Owner budget is silently increased.
pub fn admit_native_local_operator_settings(
  cursor : @decode.Cursor,
  configuration_name~ : String = "config.json",
  funding~ : ((Int64, Int64) -> Bool)? = None,
) -> LocalHostSettings raise NativeLocalOperatorSettingsIssue {
  admit_native_local_operator_with_effect_review_readers(
    cursor, configuration_name, funding,
  ).0
}

///|
fn local_source_check_namespace(
  fields : @decode.ObjectView,
  key : String,
  funding : ((Int64, Int64) -> Bool)?,
) -> NativeLocalSourceNamespaceSelection? raise NativeLocalOperatorSettingsIssue {
  let invalid = "InvalidLocalSourceNamespace"
  match @decode.field(fields, key) {
    Missing => None
    ExplicitNull => operator_settings_stop(invalid)
    Present(value) => {
      let declaration = native_local_operator_settings_object(
        funding,
        value,
        ["name", "profilePaths"],
        3,
        invalid,
      )
      let name = local_settings_text(declaration, "name")
      guard !name.contains("\u{0}") &&
        @scalar.admit_utf8_length(name, 256) is Ok(_) &&
        @decode.lookup(declaration, "profilePaths") is Some(paths) &&
        @decode.array_length(paths) is Some(count) &&
        count <= 128 else {
        operator_settings_stop(invalid)
      }
      operator_settings_array_prepare(funding, count)
      operator_settings_array_prepare(funding, count)
      guard @decode.elements(paths) is Ok(paths) else {
        operator_settings_stop(invalid)
      }
      let names = @shape.key_admission()
      let profiles = Array(capacity=count)
      for path in paths {
        guard @decode.text(path) is Ok(value) &&
          local_adoption_name(value) &&
          @shape.admit_key(names, value) else {
          operator_settings_stop(invalid)
        }
        profiles.push(value)
      }
      Some({ name, profiles, })
    }
  }
}

///|
fn local_effect_review_readers(
  fields : @decode.ObjectView,
  funding : ((Int64, Int64) -> Bool)?,
) -> Array[String] raise NativeLocalOperatorSettingsIssue {
  let invalid = "InvalidLocalEffectReviewReaders"
  let cursor = match @decode.field(fields, "effect_review_readers") {
    Missing => return []
    Present(value) => value
    ExplicitNull => operator_settings_stop(invalid)
  }
  guard @decode.array_length(cursor) is Some(count) else {
    operator_settings_stop(invalid)
  }
  operator_settings_array_prepare(funding, count)
  guard @decode.elements(cursor) is Ok(entries) else {
    operator_settings_stop(invalid)
  }
  let labels = @shape.key_admission()
  let readers : Array[String] = []
  for entry in entries {
    guard @decode.text(entry) is Ok(reader) &&
      !reader.is_empty() &&
      reader.length() <= 512 &&
      !reader.contains("\u{0}") &&
      @shape.admit_key(labels, reader) else {
      operator_settings_stop(invalid)
    }
    readers.push(reader)
  }
  readers
}

///|
fn admit_native_local_operator_with_effect_review_readers(
  cursor : @decode.Cursor,
  configuration_name : String,
  funding : ((Int64, Int64) -> Bool)?,
) -> (LocalHostSettings, Array[String]) raise NativeLocalOperatorSettingsIssue {
  operator_settings_fields_prepare(funding)
  let root = native_local_operator_settings_object(
    funding,
    cursor,
    ["version", "native", "state_dir", "account_config"],
    0,
    "InvalidLocalHostConfiguration",
  )
  guard local_settings_text(root, "version") == "actql-config/0.1" &&
    @decode.lookup(root, "native") is Some(native) else {
    operator_settings_stop("InvalidLocalHostConfiguration")
  }
  let native = native_local_operator_settings_object(
    funding,
    native,
    ["check_environment", "local", "source"],
    1,
    "InvalidLocalHostConfiguration",
  )
  guard @decode.lookup(native, "local") is Some(fields) else {
    operator_settings_stop("LocalHostConfigurationRequired")
  }
  let fields = native_local_operator_settings_object(
    funding,
    fields,
    @local.client_local_operator_settings_keys(),
    2,
    "InvalidLocalHostConfiguration",
  )
  let number = fn(
    key : String,
  ) -> Int64 raise NativeLocalOperatorSettingsIssue {
    guard @decode.lookup(fields, key) is Some(value) &&
      @decode.safe_integer(value) is Ok(value) else {
      operator_settings_stop("InvalidLocalHostConfiguration")
    }
    value
  }
  let ttl = number("submission_ttl_ms")
  let records = local_host_journal_record_limit(number("journal_record_limit")).unwrap_or_else(() => {
      operator_settings_stop("InvalidLocalHostLimits")
    },
  )
  let snapshot = number("journal_snapshot_bytes")
  if ttl < 1L || ttl > 86400000L || snapshot < 1L || snapshot > 536870912L {
    operator_settings_stop("InvalidLocalHostLimits")
  }
  let selected_files = @decode.lookup(fields, "installation_files")
  let count = match selected_files {
    None => 0
    Some(files) =>
      @decode.array_length(files).unwrap_or_else(() => {
        operator_settings_stop("InvalidLocalInstallationSelection")
      })
  }
  operator_settings_array_prepare(funding, count)
  let installation_files = @local.client_local_operator_installation_files(
    selected_files,
  ).unwrap_or_else(() => {
    operator_settings_stop("InvalidLocalInstallationSelection")
  })
  let initial_host_signing = match
    @decode.lookup(fields, "initial_host_signing") {
    None => None
    Some(value) => {
      let selected = native_local_operator_settings_object(
        funding,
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
          operator_settings_stop("InvalidInitialHostSigningSelection")
        }
      }
      Some((principal, connection, resource))
    }
  }
  let effect_http_installation = match
    @decode.lookup(fields, "effect_http_installation") {
    None => None
    Some(value) =>
      Some(
        local_operator_http_effect_installations(
          value, installation_files, funding,
        ),
      )
  }
  let (model_http_installations, model_registered_sdk_installations) = match
    @decode.lookup(fields, "model_http_installations") {
    None => (None, None)
    Some(value) =>
      local_model_http_installation_selections(
        funding, value, installation_files,
      )
  }
  let calendar_table = match @decode.lookup(native, "check_environment") {
    None => None
    Some(original) => {
      let check = local_check_environment_fields(original)
      match @decode.lookup(check, "calendar_table") {
        None => None
        Some(value) => {
          guard @decode.text(value) is Ok(file) &&
            local_adoption_name(file) &&
            installation_files.contains("host.json") &&
            !installation_files.contains(file) &&
            file != configuration_name &&
            file != local_settings_text(root, "account_config") &&
            @decode.lookup(check, "file").bind(value => {
              @decode.text(value).to_option()
            }) !=
            Some(file) else {
            operator_settings_stop("InvalidLocalCalendarSelection")
          }
          Some(file)
        }
      }
    }
  }
  let source_file = match @decode.lookup(fields, "source_file") {
    None => None
    Some(_) => Some(local_settings_text(fields, "source_file"))
  }
  let inline_source = @decode.lookup(native, "source")
  let source_configurations = match (source_file, inline_source) {
    (None, None) => []
    (Some(file), None) if file != configuration_name &&
      installation_files.contains(file) => [file]
    (Some(file), Some(_)) if file == configuration_name => [file]
    (Some(file), Some(_)) if installation_files.contains(file) =>
      [file, configuration_name]
    _ => operator_settings_stop("LocalSourceOriginalNotSelected")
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
    upstream_model_outputs: match
      @decode.field(fields, "upstream_model_outputs") {
      Missing => None
      Present(_) => {
        let file = local_settings_text(fields, "upstream_model_outputs")
        if file == configuration_name || !installation_files.contains(file) {
          operator_settings_stop("LocalModelOutputPolicyOriginalNotSelected")
        }
        Some(file)
      }
      ExplicitNull => operator_settings_stop("InvalidLocalHostConfiguration")
    },
    calendar_table,
    read_answering_authorities: match
      @decode.lookup(fields, "read_answering_authorities") {
      None => []
      Some(values) =>
        local_operator_answering_authorities(
          values, funding, "InvalidLocalReadAnsweringAuthority",
        )
    },
    source_acquisition_answering_authorities: local_source_acquisition_answering_authorities(
      fields, funding,
    ),
    initial_host_signing,
    effect_http_installation,
    model_authorization_file: match
      @decode.lookup(fields, "model_authorization_file") {
      None => None
      Some(_) => {
        let file = local_settings_text(fields, "model_authorization_file")
        if !installation_files.contains(file) {
          operator_settings_stop("LocalModelAuthorizationOriginalNotSelected")
        }
        Some(file)
      }
    },
    model_http_installations,
    model_registered_sdk_installations,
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
    source_file,
    source_configurations,
    source_check_namespaces: (
      local_source_check_namespace(fields, "sourceNamespace", funding),
      local_source_check_namespace(fields, "sourceSelectorNamespace", funding),
    ),
  }
  if settings.principal.length() > 512 || settings.connection.length() > 512 {
    operator_settings_stop("InvalidLocalHostConfiguration")
  }
  if settings.reviewer_file is Some(file) &&
    !settings.installation_files.contains(file) {
    operator_settings_stop("LocalReviewerOriginalNotSelected")
  }
  if settings.run_policy_profile_file is Some(file) &&
    !settings.installation_files.contains(file) {
    operator_settings_stop("LocalRunPolicyProfileNotSelected")
  }
  if @decode.lookup(root, "state_dir") is Some(value) {
    guard @decode.text(value) is Ok(path) &&
      path == settings.state_parent + "/" + settings.state_name else {
      operator_settings_stop("ConflictingLocalHostState")
    }
  }
  (settings, local_effect_review_readers(fields, funding))
}

///|
fn operator_metadata_units(
  headers : Int64,
  references : Int64,
  words : Int64,
  text : Int64,
) -> @execution.PreparationRepresentationUnits {
  {
    record_headers: headers,
    reference_slots: references,
    scalar_words: words,
    owned_utf16_units: text,
    owned_wire_bytes: 0L,
  }
}

///|
fn operator_metadata_price(
  units : @execution.PreparationRepresentationUnits,
) -> Int64 raise NativeLocalOperatorSettingsIssue {
  @execution.preparation_representation_cost(units).unwrap_or_else(() => {
    operator_settings_stop("LocalCommandPreparationLayoutUnavailable")
  })
}

///|
// Installed control DATA. Limits1H3W, ready-geometry/Node Some2H2R2W and original
// resource-error/Err wrappers2H2R2W precede variable construction.
pub let native_local_operator_settings_entry_bytes : Int64 = {
  let source = @source.json_source_preflight_control_extent()
  @execution.preparation_representation_cost({
    record_headers: source.record_headers + 5L,
    reference_slots: source.reference_slots + 4L,
    scalar_words: source.scalar_words + 7L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }).unwrap()
}

///|
fn operator_metadata_parser_quote(
  geometry : @source.JsonSourceGeometry,
) -> (Int64, Int64)? {
  let nodes = Int32::max(1, geometry.node_upper)
  let depth = Int32::max(1, Int32::min(64, geometry.depth_upper))
  let fields = Int32::min(geometry.fields, nodes - 1)
  let objects = Int32::min(geometry.objects, nodes)
  let arrays = Int32::min(geometry.arrays, nodes - objects)
  // Preserve the existing non-normalizing parser. Actual preflight nodes,
  // fields and containers size the tree; text bytes never price node counts.
  guard @source.json_shaped_construction_extent(
      Int32::max(1, geometry.input_bytes),
      nodes,
      depth,
      fields,
      objects + arrays,
      objects,
      fields,
      Int32::min(geometry.quoted_tokens, nodes),
      normalize_keys=false,
    )
    is Some(source) &&
    @decode.admission_construction_inventory(
      nodes, fields, objects, arrays, depth,
    )
    is Some(index) &&
    @source.json_index_borrowed_construction_extent(
      nodes,
      fields,
      geometry.quoted_raw_utf16_units.to_int64(),
      keep_spans=true,
      string_nodes=Some(
        Int32::min(
          nodes,
          Int32::max(0, geometry.quoted_tokens - geometry.fields),
        ),
      ),
    )
    is Some(borrowed) else {
    return None
  }
  let retained = @execution.compose_preparation_representation([
    operator_metadata_units(
      borrowed.record_headers,
      borrowed.reference_slots,
      borrowed.scalar_words,
      borrowed.owned_utf16_units,
    ),
    operator_metadata_units(
      index.indexed.record_headers,
      index.indexed.reference_slots,
      index.indexed.scalar_words,
      0L,
    ),
  ])
  let working = @execution.compose_preparation_representation([
    operator_metadata_units(
      source.record_headers,
      source.reference_slots,
      source.scalar_words,
      source.owned_utf16_units,
    ),
    operator_metadata_units(
      index.indexed.record_headers,
      index.indexed.reference_slots,
      index.indexed.scalar_words,
      0L,
    ),
    operator_metadata_units(
      index.keys.record_headers,
      index.keys.reference_slots,
      index.keys.scalar_words,
      0L,
    ),
    operator_metadata_units(
      index.ancestry.record_headers,
      index.ancestry.reference_slots,
      index.ancestry.scalar_words,
      0L,
    ),
    operator_metadata_units(
      index.controls.record_headers,
      index.controls.reference_slots,
      index.controls.scalar_words,
      0L,
    ),
  ])
  guard retained is Some(retained) &&
    working is Some(working) &&
    @execution.preparation_representation_cost(retained) is Some(r) &&
    @execution.preparation_representation_cost(working) is Some(e) else {
    return None
  }
  Some((r, Int64::max(e, native_local_operator_settings_entry_bytes)))
}

///|
pub fn native_local_operator_settings_cursor(
  funding : ((Int64, Int64) -> Bool)?,
  text : String,
  max_input_bytes~ : Int32 = 2147483646,
  max_nodes~ : Int32 = 2147483646,
) -> @decode.Cursor raise NativeLocalOperatorSettingsIssue {
  fund_operator_settings(
    funding, 0L, native_local_operator_settings_entry_bytes,
  )
  // These are Int/String rejection bounds, not an allocated future maximum.
  // The SAME Source preflight observes actual bytes before the grammar phase.
  let bytes = Int64::min(2147483646L, 3L * text.length().to_int64()).to_int()
  let preflight = @source.start_json_source_preflight(
    text,
    {
      max_input_bytes: Int32::min(max_input_bytes, Int32::max(1, bytes)),
      max_nodes: Int32::min(max_nodes, Int32::max(1, text.length())),
      max_depth: 64,
    },
    data_keys=true,
  ).unwrap_or_else(() => operator_settings_stop("LocalInputNotAdmitted"))
  let mut observed : @source.JsonSourceGeometry? = None
  while observed is None {
    match @source.advance_json_source_preflight(preflight, 4096).unwrap() {
      @source.JsonSourceContinue(..) => ()
      @source.JsonSourceReady(geometry, ..) => observed = Some(geometry)
      @source.JsonSourceFailed(_) => {
        @source.cancel_json_source_preflight(preflight)
        operator_settings_stop("LocalInputNotAdmitted")
      }
    }
  }
  let geometry = observed.unwrap()
  guard operator_metadata_parser_quote(geometry) is Some((r, e)) else {
    @source.cancel_json_source_preflight(preflight)
    operator_settings_stop("LocalCommandPreparationLayoutUnavailable")
  }
  // Publish refusal before dropping the SAME staged parser. The Read owner,
  // not a parser/Data destructor, keeps physical cleanup responsibility.
  if funding is Some(prepare) && !prepare(r, e) {
    @source.cancel_json_source_preflight(preflight)
    operator_settings_stop("LocalCommandPreparationLayoutUnavailable")
  }
  let parser = @source.take_json_source_parser(preflight).unwrap()
  let mut parsed_source : @source.Node? = None
  while parsed_source is None {
    match @source.advance_json_parse(parser, 4096).unwrap() {
      @source.JsonParseContinue(..) => ()
      @source.JsonParseComplete(parsed, ..) => parsed_source = Some(parsed.node)
      @source.JsonParseFailed(_) =>
        operator_settings_stop("LocalInputNotAdmitted")
    }
  }
  let source = parsed_source.unwrap()
  @decode.admit(source, {
    max_nodes: Int32::max(1, geometry.node_upper),
    max_depth: 64,
    max_string_bytes: Int32::max(1, geometry.input_bytes),
    max_total_string_bytes: Int32::max(1, geometry.input_bytes),
  }).unwrap_or_else(() => operator_settings_stop("LocalInputNotAdmitted"))
}

///|
pub fn native_local_operator_settings_object(
  funding : ((Int64, Int64) -> Bool)?,
  cursor : @decode.Cursor,
  keys : Array[String],
  path_depth : Int32,
  invalid : String,
) -> @decode.ObjectView raise NativeLocalOperatorSettingsIssue {
  if funding is Some(_) {
    let units = @decode.closed_object_construction_extent(
      cursor,
      keys.length(),
      path_depth,
    ).unwrap_or_else(() => {
      operator_settings_stop("LocalCommandPreparationLayoutUnavailable")
    })
    let bytes = operator_metadata_price(
      operator_metadata_units(
        units.record_headers,
        units.reference_slots,
        units.scalar_words,
        0L,
      ),
    )
    fund_operator_settings(funding, bytes, bytes)
  }
  @decode.closed_object(cursor, keys).unwrap_or_else(() => {
    operator_settings_stop(invalid)
  })
}

///|
// Call-expanded fixed schema work includes lookup/element wrappers, text and
// six numeric Result alternatives, the number closure, four allowed-key
// arrays and the optional signing validation array. The reader list itself is
// quoted separately from the actual retained count.
fn operator_settings_fields_prepare(
  funding : ((Int64, Int64) -> Bool)?,
) -> Unit raise NativeLocalOperatorSettingsIssue {
  if funding is None {
    return
  }
  let calls = @shape.scale_collection_construction_extent(
    @decode.indexed_child_construction_extent(),
    36L,
  ).unwrap()
  let body = @shape.collection_construction_extent({
    records: 27L,
    record_references: 32L,
    record_words: 25L,
    reference_arrays: 6L,
    reference_items: 34L,
    scalar_arrays: 0L,
    scalar_items: 0L,
    maps: 0L,
    map_entries: 0L,
  }).unwrap()
  let issue = @decode.issue_path_construction_extent(4L).unwrap()
  let bytes = operator_metadata_price(
    operator_metadata_units(
      calls.record_headers + body.record_headers + issue.record_headers,
      calls.reference_slots + body.reference_slots + issue.reference_slots,
      calls.scalar_words + body.scalar_words + issue.scalar_words,
      0L,
    ),
  )
  fund_operator_settings(funding, 0L, bytes)
}

///|
// Before elements() copies Cursor wrappers, and before the result Array or
// LocalHostSettings/caller pair are constructed. Original Strings/Spans stay borrowed
// from the funded immutable index; this quote adds no second text copy.
fn operator_settings_array_prepare(
  funding : ((Int64, Int64) -> Bool)?,
  count : Int32,
) -> Unit raise NativeLocalOperatorSettingsIssue {
  if funding is None {
    return
  }
  let n = count.to_int64()
  let retained = @shape.collection_construction_extent({
    records: 9L,
    record_references: 28L,
    record_words: 9L,
    reference_arrays: 1L,
    reference_items: n,
    scalar_arrays: 0L,
    scalar_items: 0L,
    maps: 0L,
    map_entries: 0L,
  }).unwrap()
  let working = @shape.collection_construction_extent({
    records: 9L,
    record_references: 28L,
    record_words: 9L,
    reference_arrays: 2L,
    reference_items: 2L * n,
    scalar_arrays: 0L,
    scalar_items: 0L,
    maps: 0L,
    map_entries: 0L,
  }).unwrap()
  let names = @shape.key_admission_construction_extent(1, count).unwrap()
  let child = @decode.indexed_child_construction_extent()
  let calls = @shape.scale_collection_construction_extent(child, n).unwrap()
  let r = operator_metadata_price(
    operator_metadata_units(
      retained.record_headers,
      retained.reference_slots,
      retained.scalar_words,
      0L,
    ),
  )
  let e = operator_metadata_price(
    operator_metadata_units(
      working.record_headers + calls.record_headers + names.record_headers,
      working.reference_slots + calls.reference_slots + names.reference_slots,
      working.scalar_words + calls.scalar_words + names.scalar_words,
      0L,
    ),
  )
  fund_operator_settings(funding, r, e)
}
