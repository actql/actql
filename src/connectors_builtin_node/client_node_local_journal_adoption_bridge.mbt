///|
/// The initialization selected by Common and its original canonical bytes.
struct ClientNodeLocalJournalInstallation {
  installation : @publication_host.ClientLocalJournalInstallationOriginal
  initialization : Bytes
  account_bytes : Int64
}

///|
fn node_local_journal_identity(
  words : Array[Double],
  start : Int,
) -> (UInt64, UInt64)? {
  client_journal_read_stamp_identity(
    words[start],
    words[start + 1],
    words[start + 2],
    words[start + 3],
  ).map(value => (value.device, value.inode))
}

///|
/// Let the same Host currentness boundary stage or read its initialization
/// file, then require the bytes physically observed on that boundary.
#export_name("clientSelectNodeLocalJournalInstallation")
pub fn client_select_node_local_journal_installation(
  account : AuthorizationAccount,
  account_original : Bytes,
  settings_original : Bytes,
  nonce : String,
  source_file : String,
  source_path : String,
  state_name : String,
  words : Array[Double],
  select_initialization : (Bytes) -> Bytes,
) -> Result[
  ClientNodeLocalJournalInstallation,
  @publication_host.ClientLocalJournalAdoptionIssue,
] {
  guard account.state is @authorization.Admitted(original) &&
    words.length() == 18 &&
    node_local_journal_identity(words, 0) is Some(parent) &&
    node_local_journal_identity(words, 4) is Some(root) &&
    node_local_journal_identity(words, 8) is Some(source_root) &&
    node_local_journal_identity(words, 12) is Some((source_dev, source_ino)) &&
    client_node_submission_nonnegative_word64(words[16], words[17])
    is Some(source_size) else {
    return Err(@publication_host.ChangedOriginal)
  }
  let physical : @publication_host.ClientLocalInitializationPhysical = {
    nonce,
    parent,
    root,
    source_root,
    source_file,
    source_path,
    source_generation: (source_dev, source_ino, source_size),
    state_name,
  }
  if state_name != "state" {
    return Err(@publication_host.ForeignState)
  }
  guard @publication_host.client_local_initialization_body(
      original, account_original, settings_original, physical,
    )
    is Ok(expected) else {
    return Err(@publication_host.ChangedOriginal)
  }
  let initialization = select_initialization(expected)
  @publication_host.select_client_local_journal_installation(
    original, account_original, settings_original, physical, initialization,
  ).map(installation => {
    installation,
    initialization,
    account_bytes: account_original.length().to_int64(),
  })
}

///|
/// Compare custody from the live installation owner. The continuation receives
/// only the Common-selected singleton; it cannot classify a CommitUnknown.
#export_name("clientSelectNodeLocalJournalAdoption")
pub fn client_select_node_local_journal_adoption(
  selected : ClientNodeLocalJournalInstallation,
  requested : String,
  words : Array[Double],
  observe : (Bytes, Bytes) -> (String, Bytes, Bytes, Bytes),
  visit : (Bool, String, String, Double, Double, Bytes) -> Bool,
) -> Result[Unit, @publication_host.ClientLocalJournalAdoptionIssue] {
  guard words.length() == 16 &&
    node_local_journal_identity(words, 0) is Some(state) &&
    node_local_journal_identity(words, 4) is Some((config_dev, config_ino)) &&
    client_node_submission_nonnegative_word64(words[8], words[9])
    is Some(config_size) &&
    node_local_journal_identity(words, 10) is Some((db_dev, db_ino)) &&
    client_node_submission_nonnegative_word64(words[14], words[15])
    is Some(db_size) else {
    return Err(@publication_host.ChangedOriginal)
  }
  if state !=
    @publication_host.client_local_journal_installation_state(
      selected.installation,
    ) {
    return Err(@publication_host.ForeignState)
  }
  guard (requested == "fresh" || requested == "retained") &&
    (requested != "fresh" || db_size == 0L) &&
    config_size == selected.account_bytes else {
    return Err(@publication_host.ChangedOriginal)
  }
  let config = (config_dev, config_ino, config_size)
  guard @publication_host.client_local_configuration_custody_body(
      selected.initialization,
      config,
    )
    is Ok(expected_config) &&
    @publication_host.client_local_journal_custody_body(
      selected.initialization,
      expected_config,
      (db_dev, db_ino),
    )
    is Ok(expected_journal) else {
    return Err(@publication_host.ChangedOriginal)
  }
  let (mode, config_body, journal_body, marker) = observe(
    expected_config, expected_journal,
  )
  let observation : @publication_host.ClientLocalJournalBootstrapObservation = match
    mode {
    "fresh" if requested == "fresh" && marker.is_empty() =>
      FirstFile((db_dev, db_ino))
    "retained" if requested == "retained" => RetainedMarker(marker)
    "unknown" => CommitUnknown
    _ => return Err(@publication_host.ChangedOriginal)
  }
  @publication_host.select_client_local_journal_adoption(
    selected.installation,
    state,
    config,
    (db_dev, db_ino, db_size),
    config_body,
    journal_body,
    observation,
  ).bind(adoption => {
    let (initialize, exact) = match adoption {
      @publication_host.InitializeOriginal(row) => (true, row)
      @publication_host.ObserveRetainedOriginal(row) => (false, row)
    }
    let target = @publication_host.client_local_journal_adoption_point()
    let bound = @publication_host.client_journal_physical_split_word64(
      target.max_body_bytes.reinterpret_as_uint64(),
    )
    if visit(
        initialize,
        exact.namespace_name,
        exact.row.key,
        bound.low.to_double(),
        bound.high.to_double(),
        exact.row.body,
      ) {
      Ok(())
    } else {
      Err(@publication_host.ChangedOriginal)
    }
  })
}

///|
/// Encode settings selected by the original file and results directory loans.
#export_name("clientProjectNodeLocalSettings")
pub fn client_project_node_local_settings(
  files : Array[(String, Bytes, Array[Double])],
  managed_path : String,
  managed_identity : Array[Double],
  visit : (String, String, Bytes) -> Bool,
) -> Result[Bytes, @publication_host.ClientLocalOriginalCodecIssue] {
  guard files.length() == 8 &&
    managed_identity.length() == 4 &&
    node_local_journal_identity(managed_identity, 0) is Some((device, inode)) else {
    return Err(InvalidOriginal)
  }
  let originals : Array[(String, Bytes, UInt64, UInt64, Int64)] = []
  for index in 0..<files.length() {
    let (name, body, words) = files[index]
    guard words.length() == 6 &&
      node_local_journal_identity(words, 0) is Some((device, inode)) &&
      client_node_submission_nonnegative_word64(words[4], words[5])
      is Some(size) &&
      size > 0L &&
      (index == 0 || files[index - 1].0.lexical_compare(name) < 0) else {
      return Err(InvalidOriginal)
    }
    originals.push((name, body, device, inode, size))
  }
  let (manifest, rows) = match
    @publication_host.client_local_configuration_storage_rows(originals, {
      device,
      inode,
      path: managed_path,
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  for row in rows {
    if !visit(row.target.namespace_name, row.target.key, row.body) {
      return Err(ConfigurationLimit)
    }
  }
  Ok(manifest)
}

///|
#export_name("clientVisitNodeLocalStandardSource")
pub fn client_visit_node_local_standard_source(
  root : String,
  observed_at : String,
  account : AuthorizationAccount,
  account_original : Bytes,
  principal : String,
  control_connection : String,
  visit : (String, Bytes) -> Bool,
) -> Result[Unit, @publication_host.ClientLocalProductConfigurationIssue] {
  guard account.state is @authorization.Admitted(original) else {
    return Err(UnsupportedAsset)
  }
  let selected = match
    @publication_host.client_local_product_sdk_bootstrap_with_standard_account(
      root, observed_at, original, account_original, principal, control_connection,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let original = selected.original
  for
    (name, body) in [
      ("account.json", original.common.account),
      ("compute.json", @utf8.encode(original.compute)),
      ("environment.json", @utf8.encode(original.environment)),
      ("result-policy.json", original.common.result_policy),
      ("retention-policy.json", original.common.retention_policy),
      ("retention.json", original.common.retention_dependencies),
      (
        "run-policy-profile.json",
        @utf8.encode(
          @publication_host.client_local_run_policy_profile_wire(
            selected.profile,
          ),
        ),
      ),
      (
        "sdk-read.json",
        @utf8.encode(
          @publication.local_sdk_result_read_selection_wire(selected.read),
        ),
      ),
      ("store.json", original.common.store),
    ] {
    if !visit(name, body) {
      return Err(ConfigurationLimit)
    }
  }
  Ok(())
}

///|
#export_name("clientSelectNodeLocalStoreAuthority")
pub fn client_select_node_local_store_authority(
  root : String,
  principal : String,
  store : Bytes,
) -> Result[String, @publication_host.ClientLocalProductConfigurationIssue] {
  @publication_host.client_local_product_store_authority_for_original(
    root, principal, store,
  )
}

///|
#export_name("clientSelectNodeValuesInstalledPolicy")
pub fn client_select_node_values_installed_policy(
  selected : ClientNodeLocalJournalInstallation,
  originals : Array[Bytes],
  principal : String,
  connection : String?,
  adoption : Bytes,
) -> Result[
  (
    @publication_host.ClientLocalNodeValuesInstalledPolicy,
    String,
    String,
    String,
    String,
    Bool,
  ),
  @publication_host.ClientLocalRunPolicyProfileIssue,
] {
  guard originals.length() == 7 else { return Err(InvalidOriginal) }
  @publication_host.select_client_local_node_values_installed_policy(
    selected.installation,
    {
      account: originals[0],
      retention_dependencies: originals[1],
      retention_policy: originals[2],
      store: originals[3],
      result_policy: originals[4],
    },
    originals[5],
    originals[6],
    principal,
    connection,
    adoption,
  ).map(value => {
    let (policy, data_policy) = value
    let (principal, connection, named_result) = @publication_host.client_local_node_values_installed_control(
      policy,
    )
    (
      policy,
      data_policy,
      @publication_host.client_local_node_values_installed_scope_cid(policy),
      principal,
      connection,
      named_result,
    )
  })
}
