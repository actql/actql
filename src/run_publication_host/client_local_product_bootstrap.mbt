///|
const PRODUCT_DEFAULT_LOCAL_PRINCIPAL : String = "local-cli"

///|
const PRODUCT_DEFAULT_LOCAL_CONNECTION : String = "local"

///|
/// File roles of the installed Local SDK contract. The Account is a separate
/// original. The manifest and its committed adoption authenticate these roles.
pub(all) struct ClientLocalProductSDKSettings {
  account : String
  compute : String
  environment : String
  result_policy : String
  retention_policy : String
  retention : String
  profile : String
  sdk_read : String
  file_read : String
  store : String
  journal_ttl_ms : Double
  journal_record_limit : Int32
  journal_snapshot_bytes : Int64
}

///|
pub fn client_local_product_sdk_settings() -> ClientLocalProductSDKSettings {
  {
    account: "account.json",
    compute: "compute.json",
    environment: "environment.json",
    result_policy: "result-policy.json",
    retention_policy: "retention-policy.json",
    retention: "retention.json",
    profile: "run-policy-profile.json",
    sdk_read: "sdk-read.json",
    file_read: "file-read.json",
    store: "store.json",
    journal_ttl_ms: 86400000.0,
    journal_record_limit: 1024,
    journal_snapshot_bytes: 8388608L,
  }
}

///|
pub fn ClientLocalProductSDKSettings::file_names(
  self : ClientLocalProductSDKSettings,
  include_file_read~ : Bool = true,
) -> Array[String] {
  let names = [
    self.compute,
    self.environment,
    self.result_policy,
    self.retention_policy,
    self.retention,
    self.profile,
    self.sdk_read,
    self.store,
  ]
  if include_file_read {
    names.push(self.file_read)
  }
  names
}

///|
/// The installed product principal, used for the protected default Account.
/// Accounts installed with a standard profile have their own control tuple.
pub fn client_local_product_default_control() -> (String, String) {
  (PRODUCT_DEFAULT_LOCAL_PRINCIPAL, PRODUCT_DEFAULT_LOCAL_CONNECTION)
}

///|
/// Installed source-free bootstrap metadata, never an adopted Host or grant.
/// Existing physical adoption must persist these exact originals once. Restore
/// uses retained originals and must not call this factory to replace them.
pub(all) struct ClientLocalProductBootstrapOriginals {
  common : ClientLocalProductCommonOriginals
  environment : String
  compute : String
}

///|
pub(all) struct ClientLocalProductSDKBootstrapOriginals {
  original : ClientLocalProductBootstrapOriginals
  profile : ClientLocalRunPolicyProfile
  read : @publication.LocalSDKResultReadSelection
  file_read : String?
}

///|
#derive(Eq, Debug)
pub(all) enum ClientLocalProductBootstrapProfile {
  StandardLocal
  ConfiguredHost
  ConfiguredHttpsHost
}

///|
pub fn ClientLocalProductBootstrapProfile::account_byte_limit(
  self : ClientLocalProductBootstrapProfile,
) -> Int32 {
  match self {
    StandardLocal => 65536
    // The installed Account construction bounds the physical copy.
    ConfiguredHost | ConfiguredHttpsHost => 2147483647
  }
}

///|
/// Maximum physical copies of the existing Local source assets at adoption.
pub fn ClientLocalProductBootstrapProfile::source_file_byte_limit(
  self : ClientLocalProductBootstrapProfile,
) -> (String) -> Int32 {
  let roles = client_local_product_sdk_settings()
  name => {
    if name == roles.account {
      self.account_byte_limit()
    } else if name == roles.profile ||
      name == roles.sdk_read ||
      name == roles.file_read {
      LOCAL_POLICY_JSON_BYTES
    } else {
      65536
    }
  }
}

///|
/// Project the existing SDK bootstrap originals onto their source filesystem
/// roles. The physical installer owns each exclusive creation and generation.
pub fn ClientLocalProductSDKBootstrapOriginals::source_files(
  self : ClientLocalProductSDKBootstrapOriginals,
) -> Array[(String, Bytes)] {
  let roles = client_local_product_sdk_settings()
  let common = self.original.common
  let files = [
    (roles.account, common.account),
    (roles.compute, @utf8.encode(self.original.compute)),
    (roles.environment, @utf8.encode(self.original.environment)),
  ]
  if self.file_read is Some(file_read) {
    files.push((roles.file_read, @utf8.encode(file_read)))
  }
  files.push((roles.result_policy, common.result_policy))
  files.push((roles.retention_policy, common.retention_policy))
  files.push((roles.retention, common.retention_dependencies))
  files.push(
    (
      roles.profile,
      @utf8.encode(client_local_run_policy_profile_wire(self.profile)),
    ),
  )
  files.push(
    (
      roles.sdk_read,
      @utf8.encode(@publication.local_sdk_result_read_selection_wire(self.read)),
    ),
  )
  files.push((roles.store, common.store))
  files
}

///|
/// Explicit new first-adoption selection. Restoring seven-file material must
/// never invoke this issuer to add missing profile/read originals.
pub fn client_local_product_sdk_bootstrap_originals(
  configuration_root : String,
  observed_at : String,
) -> Result[
  ClientLocalProductSDKBootstrapOriginals,
  ClientLocalProductConfigurationIssue,
] {
  product_sdk_bootstrap_originals(
    configuration_root,
    observed_at,
    RequestedOriginal,
  )
}

///|
/// Use the exact installed Local Account in the existing SDK bootstrap. Its
/// admitted policy selects no additional template, grants or bootstrap profile.
pub fn client_local_product_sdk_bootstrap_with_account(
  configuration_root : String,
  observed_at : String,
  account : Bytes,
  prepare : (@authorization.AccountConfigurationConstruction) -> Bool,
) -> Result[
  ClientLocalProductSDKBootstrapOriginals,
  ClientLocalProductConfigurationIssue,
] {
  guard account.length() > 0 && account.length() <= 65536 else {
    return Err(ConfigurationLimit)
  }
  let body = @utf8.decode(account) catch { _ => return Err(UnsupportedAsset) }
  match
    @authorization.admit_account_configuration_json_prepared(body, prepare) {
    None => return Err(ConfigurationLimit)
    Some(Ok(original)) if original.account_id() ==
      PRODUCT_DEFAULT_LOCAL_PRINCIPAL &&
      original.bootstrap_profile() is None &&
      original.retains_original_bytes(account) => ()
    Some(_) => return Err(UnsupportedAsset)
  }
  product_sdk_bootstrap_originals(
    configuration_root,
    observed_at,
    RequestedOriginal,
    protected_account=Some(account),
  )
}

///|
// Node's existing standard Account factory issues lowercase version-four UUIDs.
fn product_standard_local_account_id(value : String) -> Bool {
  if value.length() != 42 ||
    !value.has_prefix("local-") ||
    value[20] != '4' ||
    !(value[25] == '8' ||
    value[25] == '9' ||
    value[25] == 'a' ||
    value[25] == 'b') {
    return false
  }
  for index in 6..<42 {
    let c = value[index]
    if index == 14 || index == 19 || index == 24 || index == 29 {
      if c != '-' {
        return false
      }
    } else if !((c >= '0' && c <= '9') || (c >= 'a' && c <= 'f')) {
      return false
    }
  }
  true
}

///|
pub fn client_local_product_account_is_standard(
  account : @authorization.AdmittedAccountConfiguration,
) -> Bool {
  account.bootstrap_profile() ==
  Some(@authorization.local_standard_profile_identity())
}

///|
fn product_standard_bootstrap_account_matches_control(
  account : @authorization.AdmittedAccountConfiguration,
  principal : String,
  control_connection : String,
) -> Bool {
  product_standard_local_account_id(account.account_id()) &&
  client_local_product_account_is_standard(account) &&
  @authorization.evaluate_account(account, {
    principal,
    connection: control_connection,
    resource: "run",
    operation: "submit",
  })
  is @authorization.Allow(_)
}

///|
/// Resolve the original standard control tuple against the actual Local
/// caller. The caller supplies the Account and SDK read selection already
/// joined to this installation's exact retained source and settings. Current
/// per-operation Account permission remains a separate observation.
pub fn client_local_product_standard_installation_control(
  installation : ClientLocalJournalInstallationOriginal,
  account : @authorization.AdmittedAccountConfiguration,
  read : @publication.LocalSDKResultReadSelection,
  observed_principal : String,
) -> Result[(String, String), ClientLocalProductConfigurationIssue] {
  client_local_product_named_installation_control(
    installation,
    account,
    read,
    observed_principal,
    StandardLocal,
    None,
    None,
  )
}

///|
fn client_local_product_named_installation_control(
  installation : ClientLocalJournalInstallationOriginal,
  account : @authorization.AdmittedAccountConfiguration,
  read : @publication.LocalSDKResultReadSelection,
  observed_principal : String,
  profile : ClientLocalProductBootstrapProfile,
  expected_connection : String?,
  current_account : @authorization.AdmittedAccountConfiguration?,
) -> Result[(String, String), ClientLocalProductConfigurationIssue] {
  let (principal, connection, _, _, _, _, _) = @publication.local_sdk_result_read_selection_parameters(
    read,
  )
  guard principal == observed_principal &&
    account.configuration_cid() == installation.account_configuration_cid &&
    @publication.local_sdk_result_read_selection_uses_requested_named_authority(
      read,
    ) else {
    return Err(UnsupportedAsset)
  }
  let matches = match profile {
    StandardLocal =>
      (expected_connection is None || expected_connection == Some(connection)) &&
      product_standard_bootstrap_account_matches_control(
        account, principal, connection,
      )
    ConfiguredHost | ConfiguredHttpsHost =>
      // The operator's Account is live. Its grants may change without a new
      // installation, including changing a submit grant to a refusal.
      !client_local_product_account_is_standard(account) &&
      expected_connection == Some(connection) &&
      current_account is Some(current) &&
      current.account_id() == account.account_id()
  }
  if matches {
    Ok((principal, connection))
  } else {
    Err(UnsupportedAsset)
  }
}

///|
/// Admit the stored installed-original SDK read for this adopted Account.
/// The Mock profile needs the exact original Result role from that Account.
/// This observes installed data; every actual Result still needs current auth.
pub fn admit_client_local_product_installed_sdk_read(
  installation : ClientLocalJournalInstallationOriginal,
  read_wire : String,
  profile_cid : String,
  result_policy_cid : String,
) -> Result[
  @publication.LocalSDKResultReadSelection,
  ClientLocalProductConfigurationIssue,
] {
  let account = installation.account
  let (principal, connection) = client_local_product_default_control()
  guard account.account_id() == principal else { return Err(UnsupportedAsset) }
  let mock = account.bootstrap_profile() ==
    Some(@authorization.local_mock_profile_identity())
  if account.bootstrap_profile() is Some(_) &&
    (
      !mock ||
      !@authorization.local_account_has_installed_original_result_read_role(
        account, principal, connection,
      )
    ) {
    return Err(UnsupportedAsset)
  }
  guard @publication.admit_local_sdk_result_read_selection(
      read_wire,
      profile_cid,
      result_policy_cid,
      principal~,
      connection~,
      permits_accepted_run_policy=mock,
    )
    is Ok(read) &&
    @publication.local_sdk_result_read_selection_uses_installed_result_authority(
      read,
    ) else {
    return Err(UnsupportedAsset)
  }
  Ok(read)
}

///|
/// Bounded canonical encoder and hash workspace for the accepted Source read.
pub fn client_local_accepted_source_read_selection_capacity(
  read : @publication.LocalSDKResultReadSelection,
) -> (Int64, Int64)? {
  // Both canonical wires have the same bounded literals and adopted profile.
  // The accepted-policy flag replaces the singleton fixed SHA-256 CID array.
  let (_, connection, _, _, _, _, _) = @publication.local_sdk_result_read_selection_parameters(
    read,
  )
  let units = @publication.local_sdk_result_read_selection_wire(read).length()
  // A non-ASCII control connection can take three octets per UTF-16 unit.
  let bytes = if connection == "local" { units } else { 3 * units }
  guard @encode.text_writer_construction_inventory(bytes, 32, 4) is Some(writer) &&
    @encode.hash_writer_live_key_inventory(0, 0) is Some(hash) else {
    return None
  }
  guard @execution.preparation_representation_cost({
      record_headers: 5L,
      reference_slots: 10L,
      scalar_words: 4L,
      owned_utf16_units: bytes.to_int64() + 71L,
      owned_wire_bytes: 0L,
    })
    is Some(retained) &&
    @execution.preparation_representation_cost({
      record_headers: writer.record_headers + hash.record_headers + 12L,
      reference_slots: writer.reference_slots + hash.reference_slots + 20L,
      scalar_words: writer.scalar_words + hash.scalar_words + 16L,
      owned_utf16_units: writer.owned_utf16_units +
      hash.owned_utf16_units +
      135L,
      owned_wire_bytes: hash.owned_wire_bytes + 4L * bytes.to_int64(),
    })
    is Some(scratch) else {
    return None
  }
  Some((retained, scratch))
}

///|
/// Derive the existing accepted-Run SDK wire after the caller selects the
/// original capture or Model and funds this construction. No read grant.
pub fn issue_client_local_accepted_source_read_selection(
  profile : ClientLocalRunPolicyProfile,
  read : @publication.LocalSDKResultReadSelection,
) -> Result[
  @publication.LocalSDKResultReadSelection,
  @publication.LocalSDKReadSelectionIssue,
] {
  let (_, connection, _, _, _, max_bytes, _) = @publication.local_sdk_result_read_selection_parameters(
    read,
  )
  @publication.issue_local_sdk_result_read_selection(
    client_local_run_policy_profile_cid(profile),
    @publication.local_sdk_result_read_selection_data_policy_cid(read),
    connection~,
    accepted_run_policy=true,
    full_stream=max_bytes == @publication.LOCAL_SDK_RESULT_STREAM_BYTES,
  )
}

///|
/// Verify the named SDK read against the original adopted and current Account.
/// The transport supplies the bounded, current Account bytes and physical
/// caller observation. Per-operation permission is still checked by the reader.
pub fn admit_client_local_product_retained_standard_sdk_control(
  installation : ClientLocalJournalInstallationOriginal,
  account : @authorization.AdmittedAccountConfiguration,
  read_wire : String,
  profile_cid : String,
  result_policy_cid : String,
  connection : String,
  observed_principal : String,
  live_account : Bytes,
) -> Result[
  (String, String, @publication.LocalSDKResultReadSelection),
  ClientLocalProductConfigurationIssue,
] {
  guard account.retains_original_bytes(live_account) &&
    @publication.admit_local_sdk_result_read_selection(
      read_wire,
      profile_cid,
      result_policy_cid,
      principal=observed_principal,
      connection~,
      requested_named=true,
    )
    is Ok(read) else {
    return Err(UnsupportedAsset)
  }
  client_local_product_standard_installation_control(
    installation, account, read, observed_principal,
  ).map(control => (control.0, control.1, read))
}

///|
/// Assemble the first installed SDK originals for the standard Local Account
/// selected by the Host. Keep that Account's exact admitted bytes, including
/// its control subjects. Retained installations read their original material.
pub fn client_local_product_sdk_bootstrap_with_standard_account(
  configuration_root : String,
  observed_at : String,
  account : @authorization.AdmittedAccountConfiguration,
  account_original : Bytes,
  principal : String,
  control_connection : String,
) -> Result[
  ClientLocalProductSDKBootstrapOriginals,
  ClientLocalProductConfigurationIssue,
] {
  client_local_product_sdk_bootstrap_with_installed_account(
    configuration_root,
    observed_at,
    account,
    account_original,
    principal,
    control_connection,
    StandardLocal,
  )
}

///|
/// Preserve the exact Account selected by the installed Host. The result is
/// configuration material, with no operation authorization.
pub fn client_local_product_sdk_bootstrap_with_installed_account(
  configuration_root : String,
  observed_at : String,
  account : @authorization.AdmittedAccountConfiguration,
  account_original : Bytes,
  principal : String,
  control_connection : String,
  profile : ClientLocalProductBootstrapProfile,
) -> Result[
  ClientLocalProductSDKBootstrapOriginals,
  ClientLocalProductConfigurationIssue,
] {
  guard account_original.length() > 0 &&
    account_original.length() <= profile.account_byte_limit() else {
    return Err(ConfigurationLimit)
  }
  guard account.retains_original_bytes(account_original) else {
    return Err(UnsupportedAsset)
  }
  if profile is StandardLocal {
    guard product_standard_bootstrap_account_matches_control(
      account, principal, control_connection,
    ) else {
      return Err(UnsupportedAsset)
    }
  }
  let wire = @utf8.decode(account_original) catch {
    _ => return Err(UnsupportedAsset)
  }
  product_sdk_bootstrap_originals(
    configuration_root,
    observed_at,
    RequestedNamedOriginal,
    installed_account=Some({ wire, principal, control_connection, }),
    bootstrap=profile,
  )
}

///|
/// First-adoption metadata for the selected Mock Account and target subjects.
pub fn client_local_product_sdk_mock_bootstrap_originals(
  configuration_root : String,
  observed_at : String,
  subjects : @authorization.LocalMockAccountSubjects,
  targets : Array[(String, String)],
  prepare : (@authorization.AccountConfigurationConstruction) -> Bool,
  accepted_run_policy~ : Bool = false,
) -> Result[
  ClientLocalProductSDKBootstrapOriginals,
  ClientLocalProductConfigurationIssue,
] {
  product_sdk_bootstrap_originals(
    configuration_root,
    observed_at,
    RequestedOriginal,
    mock=Some(subjects),
    mock_preparation=Some((targets, prepare)),
    mock_accepted_run_policy=accepted_run_policy,
  )
}

///|
/// Issue first-adoption metadata from the same selected Project Catalogs.
/// The new Account is scoped to exact declared read tuples and one disjoint
/// Host control connection. Reopen uses the retained adopted originals.
pub fn client_local_product_sdk_file_bootstrap_originals(
  configuration_root : String,
  observed_at : String,
  catalogs : Array[ClientProjectLocalFileCatalog],
  prepare : (@authorization.AccountConfigurationConstruction) -> Bool,
) -> Result[
  ClientLocalProductSDKBootstrapOriginals,
  ClientLocalProductConfigurationIssue,
] {
  let mut rows = 0L
  for catalog in catalogs {
    rows += catalog.declaration.views.length().to_int64()
  }
  if rows < 1L || rows > 2147483647L {
    return Err(ConfigurationLimit)
  }
  let vector : @authorization.AccountConfigurationConstructionUnits = {
    record_headers: 4L + rows,
    reference_slots: 8L + 4L * rows,
    scalar_words: 8L + 2L * rows,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
  guard prepare({ retained: vector, execution: vector, }) else {
    return Err(ConfigurationLimit)
  }
  let sources : Array[(String, String)] = Array(capacity=rows.to_int())
  for catalog in catalogs {
    for view in catalog.declaration.views {
      sources.push((catalog.project_files.connection, view.resource))
    }
  }
  match
    @authorization.local_standard_file_account_configuration_prepared(
      sources, prepare,
    ) {
    Some(Ok(account)) =>
      product_sdk_bootstrap_originals(
        configuration_root,
        observed_at,
        RequestedOriginal,
        file_account=Some(account),
      )
    Some(Err(_)) => Err(UnsupportedAsset)
    None => Err(ConfigurationLimit)
  }
}

///|
fn product_sdk_bootstrap_originals(
  configuration_root : String,
  observed_at : String,
  scope : @publication.LocalSDKResultReadScope,
  mock~ : @authorization.LocalMockAccountSubjects? = None,
  mock_preparation~ : (
    Array[(String, String)],
    (@authorization.AccountConfigurationConstruction) -> Bool,
  )? = None,
  mock_accepted_run_policy~ : Bool = false,
  file_account~ : (String, String)? = None,
  protected_account~ : Bytes? = None,
  installed_account~ : ProductInstalledBootstrapAccount? = None,
  bootstrap~ : ClientLocalProductBootstrapProfile = StandardLocal,
) -> Result[
  ClientLocalProductSDKBootstrapOriginals,
  ClientLocalProductConfigurationIssue,
] {
  let baseline = match
    product_bootstrap_originals(
      configuration_root,
      observed_at,
      scope is (RequestedOriginal | RequestedNamedOriginal),
      mock~,
      mock_preparation~,
      file_account~,
      installed_account~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let ordinary = bootstrap is (StandardLocal | ConfiguredHttpsHost) &&
    scope is (RequestedOriginal | RequestedNamedOriginal)
  let baseline = if ordinary {
    match
      client_local_product_default_environment(
        baseline.environment,
        ordinary=true,
      ) {
      Ok((environment, _)) => { ..baseline, environment, }
      Err(issue) => return Err(issue)
    }
  } else {
    baseline
  }
  let original = match protected_account {
    Some(account) => { ..baseline, common: { ..baseline.common, account, }, }
    None => baseline
  }
  let profile = match
    client_local_run_policy_profile_with_result(original.common, bootstrap~) {
    Ok((value, _)) => value
    Err(_) => return Err(InvalidResultPolicy)
  }
  let policy = @utf8.decode(original.common.result_policy) catch {
    _ => return Err(InvalidResultPolicy)
  }
  let connection = match (installed_account, file_account) {
    (Some(account), _) => account.control_connection
    (None, Some((control, _))) => control
    (None, None) => "local"
  }
  let read = match
    @publication.issue_local_sdk_result_read_selection(
      client_local_run_policy_profile_cid(profile),
      product_cid(policy),
      scope~,
      principal=installed_account
        .map(account => account.principal)
        .unwrap_or("local-cli"),
      connection~,
      accepted_run_policy=file_account is Some(_) || mock_accepted_run_policy,
      full_stream=ordinary,
    ) {
    Ok(value) => value
    Err(_) => return Err(ConfigurationLimit)
  }
  if scope is RequestedOriginal {
    product_installed_read_original(
      profile,
      client_local_product_sdk_settings().compute,
      Some(read),
      "file",
      "cli-file",
    ).map(file_read => { original, profile, read, file_read: Some(file_read), })
  } else {
    Ok({ original, profile, read, file_read: None, })
  }
}

///|
/// Use the same packaged assets and original metadata Owner as Native Local,
/// without Native library paths, a CLI configuration or Python-built policies.
pub fn client_local_product_bootstrap_originals(
  configuration_root : String,
  observed_at : String,
) -> Result[
  ClientLocalProductBootstrapOriginals,
  ClientLocalProductConfigurationIssue,
] {
  product_bootstrap_originals(configuration_root, observed_at, false)
}

///|
fn product_bootstrap_originals(
  configuration_root : String,
  observed_at : String,
  original_result_read : Bool,
  mock~ : @authorization.LocalMockAccountSubjects? = None,
  mock_preparation~ : (
    Array[(String, String)],
    (@authorization.AccountConfigurationConstruction) -> Bool,
  )? = None,
  file_account~ : (String, String)? = None,
  installed_account~ : ProductInstalledBootstrapAccount? = None,
) -> Result[
  ClientLocalProductBootstrapOriginals,
  ClientLocalProductConfigurationIssue,
] {
  let assets = client_local_product_assets()
  let common = match
    product_common_bootstrap_originals(
      configuration_root,
      observed_at,
      assets,
      original_result_read,
      mock~,
      mock_preparation~,
      file_account~,
      installed_account~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let compute = match
    client_local_product_compute_original(
      assets.registry,
      assets.values,
      assets.fragment,
      assets.ordered,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok({ common, environment: assets.environment, compute, })
}

///|
/// Encode the existing SDK Compute original. The Host still owns original
/// contract admission, installation custody and current authority.
pub fn client_local_product_compute_original(
  registry : String,
  values : String,
  fragment : String,
  ordered : String?,
) -> Result[String, ClientLocalProductConfigurationIssue] {
  product_wire(
    product_object([
      ("registry", Json::string(registry)),
      ("values", Json::string(values)),
      ("fragment", Json::string(fragment)),
      (
        "ordered",
        match ordered {
          Some(value) => Json::string(value)
          None => Json::null()
        },
      ),
    ]),
  )
}
