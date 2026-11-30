///|
/// Settings metadata admitted from the original shared installation. The
/// physical Runtime, actual Publisher and current Account remain independent.
pub struct ClientLocalSharedSettingsData {
  configuration : String
  principal : String
  connection : String
  run_file : String
  read_file : String
  run : ClientLocalRunInstallationData
  read : ClientLocalReadPurposeData
  sdk_profile : @publication_host.ClientLocalRunPolicyProfile
  sdk_read : @publication.LocalSDKResultReadSelection
  installation : @publication_host.ClientLocalJournalInstallationOriginal
  publication_parent_path : String
  publication_managed_root : @publication_host.ClientLocalOriginalManagedRoot
  manifest : Bytes
}

///|
fn select_shared_operator_data(
  original : @publication_host.ClientLocalSharedSettingsOriginal,
) -> ClientLocalSharedOperatorData? {
  let names = @publication_host.client_local_shared_settings_operator_file_names(
    original,
  )
  let mut selected : ClientLocalSharedOperatorData? = None
  for name in names {
    guard @publication_host.client_local_shared_settings_original_body(
        original, name,
      )
      is Some(body) else {
      return None
    }
    if local_shared_operator_data(name, body) is Some(operator) {
      if selected is Some(_) ||
        !names.contains(operator.run) ||
        !names.contains(operator.read) {
        return None
      }
      selected = Some(operator)
    }
  }
  selected
}

///|
fn shared_settings_run_cursor(body : Bytes) -> @decode.Cursor? {
  guard @source.parse_json_bytes_preserving(body, {
      max_input_bytes: 65536,
      max_nodes: 8192,
      max_depth: 64,
    })
    is Ok(source) else {
    return None
  }
  @decode.admit(source, {
    max_nodes: 8192,
    max_depth: 64,
    max_string_bytes: 65536,
    max_total_string_bytes: 65536,
  }).to_option()
}

///|
fn shared_publication_location_matches(
  state_parent : String,
  operator_managed : String,
  manifest_managed : String,
) -> Bool {
  operator_managed == state_parent &&
  manifest_managed ==
  state_parent +
  "/" +
  @publication_host.client_local_publication_results_directory()
}

///|
priv struct ClientLocalSharedSettingsRoles {
  operator : ClientLocalSharedOperatorData
  run : ClientLocalRunInstallationData
  read : ClientLocalReadPurposeData
  sdk_profile : @publication_host.ClientLocalRunPolicyProfile
  result_policy_cid : String
}

///|
fn admit_client_local_shared_settings_roles(
  operator : ClientLocalSharedOperatorData,
  account : @authorization.AdmittedAccountConfiguration,
  account_original : Bytes,
  physical : @publication_host.ClientLocalInitializationPhysical,
  managed : @publication_host.ClientLocalOriginalManagedRoot,
  body : (String) -> Bytes?,
  run : ClientLocalRunInstallationData,
) -> ClientLocalSharedSettingsRoles? {
  guard operator.account_file == physical.source_file &&
    operator.account_id == account.account_id() &&
    operator.state_name == physical.state_name &&
    operator.state_parent + "/source" == physical.source_path &&
    shared_publication_location_matches(
      operator.state_parent,
      operator.managed_root,
      managed.path,
    ) &&
    operator.environment == "environment.json" &&
    operator.profile == "run-policy-profile.json" &&
    operator.run != operator.read &&
    operator.run != operator.name &&
    operator.read != operator.name &&
    [
      operator.run,
      operator.read,
      operator.profile,
      "retention.json",
      "store.json",
      "runtime.json",
    ].all(name => operator.installation_files.contains(name)) &&
    run.source_free is Some(values) &&
    body(operator.read) is Some(read_body) &&
    body(operator.environment) is Some(environment_body) &&
    body(operator.profile) is Some(profile_body) &&
    body("retention.json") is Some(retention_dependencies) &&
    body("store.json") is Some(store) &&
    run.namespace_id == "local" &&
    run.store_name ==
    @publication_host.client_local_publication_results_directory() &&
    @publication_host.client_local_product_store_authority_for_original(
      physical.source_path,
      operator.principal,
      store,
    )
    is Ok(store_cid) &&
    store_cid == run.store_authority_cid else {
    return None
  }
  let read_wire = @utf8.decode(read_body) catch { _ => return None }
  let environment_wire = @utf8.decode(environment_body) catch {
    _ => return None
  }
  let profile_wire = @utf8.decode(profile_body) catch { _ => return None }
  let originals : @publication_host.ClientLocalProductCommonOriginals = {
    account: account_original,
    retention_dependencies,
    retention_policy: @utf8.encode(run.retention_policy_wire),
    store,
    result_policy: @utf8.encode(values.result_policy_wire),
  }
  guard @publication_host.admit_local_relation_check_environment(
      environment_wire,
      operator.environment_cid,
    )
    is Some(_) &&
    @publication_host.admit_client_local_run_policy_profile(
      profile_wire, originals,
    )
    is Ok(sdk_profile) &&
    admit_client_local_read_purpose_data(read_wire) is Ok(read) &&
    read.enabled &&
    read.sink is Stdout &&
    read.formats.contains("jsonl") &&
    read.principal == operator.principal &&
    read.connection == operator.connection &&
    read.expiry is AcceptedRunProfile(read_roles) &&
    read_roles.run_file == operator.run &&
    read_roles.retention_file == "retention.json" &&
    read_roles.store_file == "store.json" &&
    read_roles.profile_cid ==
    @publication_host.client_local_run_policy_profile_cid(sdk_profile) else {
    return None
  }
  Some({
    operator,
    run,
    read,
    sdk_profile,
    result_policy_cid: values.result_policy_cid,
  })
}

///|
fn shared_settings_data(
  roles : ClientLocalSharedSettingsRoles,
  sdk_read : @publication.LocalSDKResultReadSelection,
  original : @publication_host.ClientLocalSharedSettingsOriginal,
) -> ClientLocalSharedSettingsData {
  let context = @publication_host.client_local_shared_settings_original_context(
    original,
  )
  let operator = roles.operator
  {
    configuration: operator.name,
    principal: operator.principal,
    connection: operator.connection,
    run_file: operator.run,
    read_file: operator.read,
    run: roles.run,
    read: roles.read,
    sdk_profile: roles.sdk_profile,
    sdk_read,
    installation: context.installation,
    publication_parent_path: operator.managed_root,
    publication_managed_root: context.managed,
    manifest: @publication_host.client_local_shared_settings_original_manifest(
      original,
    ),
  }
}

///|
/// Validate the existing documents from the bounded original loan. Neither
/// the declaration nor the selected SDK Read role authorizes stdout.
fn admit_client_local_shared_settings_data(
  original : @publication_host.ClientLocalSharedSettingsOriginal,
  installed : ClientInstalledSequenceContracts?,
) -> ClientLocalSharedSettingsData? {
  let context = @publication_host.client_local_shared_settings_original_context(
    original,
  )
  let body = name => {
    @publication_host.client_local_shared_settings_original_body(original, name)
  }
  guard select_shared_operator_data(original) is Some(operator) &&
    body("compute.json") is Some(compute) &&
    body(operator.run).bind(shared_settings_run_cursor) is Some(run_cursor) &&
    admit_client_local_shared_run_installation_data(
      run_cursor, compute, installed,
    )
    is Ok(run) &&
    run.source_free is Some(values) &&
    body("retention-policy.json") ==
    Some(@utf8.encode(run.retention_policy_wire)) &&
    body("result-policy.json") == Some(@utf8.encode(values.result_policy_wire)) &&
    body("sdk-read.json") is Some(sdk_read_body) &&
    admit_client_local_shared_settings_roles(
      operator,
      context.account,
      context.account_original,
      context.physical,
      context.managed,
      body,
      run,
    )
    is Some(roles) else {
    return None
  }
  let sdk_wire = @utf8.decode(sdk_read_body) catch { _ => return None }
  guard @publication.admit_local_sdk_result_read_selection(
      sdk_wire,
      @publication_host.client_local_run_policy_profile_cid(roles.sdk_profile),
      roles.result_policy_cid,
      principal=operator.principal,
      connection=operator.connection,
    )
    is Ok(sdk_read) &&
    @publication.local_sdk_result_read_selection_uses_installed_result_authority(
      sdk_read,
    ) else {
    return None
  }
  Some(shared_settings_data(roles, sdk_read, original))
}

///|
/// Select the actual shared Publication Store after the owner opens the child
/// under the original parent and observes the database. The manifest names the
/// actual child; the retained Store declaration supplies the authority CID.
pub fn select_client_local_shared_publication_store(
  settings : ClientLocalSharedSettingsData,
  observed_authority_cid : String,
  physical : @publication_host.ClientLocalPublicationStorePhysical,
) -> Result[
  @publication_host.ClientLocalPublicationStoreOriginal,
  @publication_host.ClientLocalPublicationStoreIssue,
] {
  let managed = settings.publication_managed_root
  if physical.managed_root != (managed.device, managed.inode) {
    return Err(@publication_host.ClientLocalPublicationStoreIssue::ForeignStore)
  }
  @publication_host.select_client_local_publication_store(
    settings.installation,
    settings.run.namespace_id,
    settings.run.store_authority_cid,
    observed_authority_cid,
    physical,
  )
}

///|
/// Run the shared DATA admission within one borrowed live Journal Read. The
/// caller supplies the physical operations; the Common decoder determines
/// every role before the final current check and the Host's physical return.
pub fn[Store, E] confirm_client_local_shared_settings_data(
  candidates : @publication_host.ClientLocalSharedSettingsCandidates,
  store : Store,
  managed : @publication_host.ClientLocalOriginalManagedRoot,
  port : @publication_host.ClientLocalSharedSettingsReadPort[Store, E],
  installed : ClientInstalledSequenceContracts?,
) -> Result[
  ClientLocalSharedSettingsData,
  @publication_host.ClientLocalSharedSettingsIssue[E],
] {
  @publication_host.with_client_local_shared_settings_original(
    candidates,
    store,
    managed,
    port,
    original => {
      match admit_client_local_shared_settings_data(original, installed) {
        Some(value) => Ok(value)
        None => Err(@publication_host.ChangedSharedSettings)
      }
    },
  )
}
