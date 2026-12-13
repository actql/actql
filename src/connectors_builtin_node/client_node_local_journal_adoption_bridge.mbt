///|
/// The initialization selected by Common and its original canonical bytes.
struct ClientNodeLocalJournalInstallation {
  installation : @publication_host.ClientLocalJournalInstallationOriginal
  initialization : Bytes
  account_bytes : Int64
  settings : @publication_host.ClientLocalJournalSettingsOriginal
}

///|
fn node_local_journal_fixed_identity(
  words : FixedArray[Double],
  start : Int32,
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
  settings : @publication_host.ClientLocalJournalSettingsOriginal,
  nonce : String,
  source_file : String,
  source_path : String,
  state_name : String,
  words : FixedArray[Double],
  select_initialization : (Bytes) -> Bytes,
) -> Result[
  ClientNodeLocalJournalInstallation,
  @publication_host.ClientLocalJournalAdoptionIssue,
] {
  guard account.state is @authorization.Admitted(original) &&
    words.length() == 18 &&
    node_local_journal_fixed_identity(words, 0) is Some(parent) &&
    node_local_journal_fixed_identity(words, 4) is Some(root) &&
    node_local_journal_fixed_identity(words, 8) is Some(source_root) &&
    node_local_journal_fixed_identity(words, 12)
    is Some((source_dev, source_ino)) &&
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
  let settings_original = settings.manifest()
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
    settings,
  })
}

///|
/// Compare custody from the live installation owner. The continuation receives
/// only the Common-selected singleton; it cannot classify a CommitUnknown.
#export_name("clientSelectNodeLocalJournalAdoption")
pub fn client_select_node_local_journal_adoption(
  selected : ClientNodeLocalJournalInstallation,
  requested : String,
  words : FixedArray[Double],
  observe : (Bytes, Bytes) -> (String, Bytes, Bytes, Bytes),
  visit : (String, String, Double, Double, Bytes) -> Bool,
) -> Result[
  @publication_host.ClientLocalJournalFirstAdoption?,
  @publication_host.ClientLocalJournalAdoptionIssue,
] {
  guard words.length() == 16 &&
    node_local_journal_fixed_identity(words, 0) is Some(state) &&
    node_local_journal_fixed_identity(words, 4)
    is Some((config_dev, config_ino)) &&
    client_node_submission_nonnegative_word64(words[8], words[9])
    is Some(config_size) &&
    node_local_journal_fixed_identity(words, 10) is Some((db_dev, db_ino)) &&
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
  @publication_host.select_client_local_combined_store_adoption(
    selected.installation,
    state,
    config,
    (db_dev, db_ino, db_size),
    config_body,
    journal_body,
    observation,
    first_settings=Some(selected.settings),
  ).bind(selected => {
    let (adoption, _) = selected
    let (first, exact) = match adoption {
      @publication_host.InitializeOriginal(first) =>
        (Some(first), first.exact_row())
      @publication_host.ObserveRetainedOriginal(row) => (None, row)
    }
    let target = @publication_host.client_local_journal_adoption_point()
    let bound = @publication_host.client_journal_physical_split_word64(
      target.max_body_bytes.reinterpret_as_uint64(),
    )
    if visit(
        exact.namespace_name,
        exact.row.key,
        bound.low.to_double(),
        bound.high.to_double(),
        exact.row.body,
      ) {
      Ok(first)
    } else {
      Err(@publication_host.ChangedOriginal)
    }
  })
}

///|
/// Borrow the shared first-installation mutations inside the original Write.
#export_name("clientVisitNodeLocalJournalFirstWrite")
pub fn client_visit_node_local_journal_first_write(
  first : @publication_host.ClientLocalJournalFirstAdoption,
  selected : ClientNodeLocalJournalInstallation,
  authentication_key : Bytes,
  mutation : (String, String, Bool, Double, Double, Bytes) -> Bool,
) -> Bool {
  guard @publication_host.prepare_client_local_journal_first_write(
      first, authentication_key,
    )
    is Ok((genesis, installation)) else {
    return false
  }
  let write = (row : @publication_host.ClientJournalPhysicalMutation) => {
    client_visit_node_submission_mutation(
      row.target.namespace_name,
      row.target.key,
      row.expected_revision,
      row.body,
      mutation,
    )
  }
  genesis.all(write) &&
  installation.all(write) &&
  client_visit_node_submission_mutation(
    @publication_host.CLIENT_CONTENT_EVIDENCE_STARTUP_NAMESPACE,
    @publication_host.CLIENT_CONTENT_EVIDENCE_STARTUP_KEY,
    None,
    node_content_evidence_startup_body(selected, first.exact_row().row.body),
    mutation,
  )
}

///|
fn node_content_evidence_startup_body(
  selected : ClientNodeLocalJournalInstallation,
  adoption : Bytes,
) -> Bytes {
  // The initialization original comes from the same physical sidecar, not
  // the pending row. Its nonce and the adoption both belong to this root.
  @sha.digest(
    b"actql-node-content-evidence-startup\x00" +
    @sha.digest(selected.initialization) +
    @sha.digest(adoption),
  )
}

///|
fn node_content_evidence_startup_unavailable() -> @node_journal.HostError {
  node_publication_coded_error("PrivateEvidenceKeyUnavailable")
}

///|
fn node_content_evidence_startup_pending(
  rows : @node_journal.ReadRows,
  selected : ClientNodeLocalJournalInstallation,
  adoption : Bytes,
) -> Result[Bool, @node_journal.HostError] {
  let namespace_name = @publication_host.CLIENT_CONTENT_EVIDENCE_STARTUP_NAMESPACE
  let key = @publication_host.CLIENT_CONTENT_EVIDENCE_STARTUP_KEY
  let size = @publication_host.CLIENT_CONTENT_EVIDENCE_STARTUP_BYTES.to_int64()
  match
    rows
    .record_reader()
    .read(namespace_name, key, size, extent => extent == size) {
    Ok(None) => Ok(false)
    Ok(Some({ revision: 0L, body, })) if body ==
      node_content_evidence_startup_body(selected, adoption) => {
      let target = @publication_host.client_local_journal_adoption_point().key
      if rows.matches_exact(target.namespace_name, target.key, 0L, adoption) {
        Ok(true)
      } else {
        Err(node_content_evidence_startup_unavailable())
      }
    }
    _ => Err(node_content_evidence_startup_unavailable())
  }
}

///|
#external
type NodeContentEvidenceStartupPlan

///|
extern "js" fn node_content_evidence_startup_plan(
  mode : String,
  complete : Bool,
) -> NodeContentEvidenceStartupPlan = "(mode, complete) => ({mode, complete})"

///|
#export_name("clientPlanNodeContentEvidenceStartup")
pub fn client_plan_node_content_evidence_startup(
  rows : @node_journal.ReadRows,
  selected : ClientNodeLocalJournalInstallation,
  adoption : Bytes,
  kind : String,
  can_finish : Bool,
) -> Result[NodeContentEvidenceStartupPlan, @node_journal.HostError] {
  node_content_evidence_startup_pending(rows, selected, adoption).bind(pending => {
    match
      @publication_host.plan_client_content_evidence_startup(
        kind, pending, can_finish,
      ) {
      Some(mode) => Ok(node_content_evidence_startup_plan(mode, pending))
      None => Err(node_content_evidence_startup_unavailable())
    }
  })
}

///|
#export_name("clientCompleteNodeContentEvidenceStartup")
pub fn client_complete_node_content_evidence_startup(
  rows : @node_journal.WriteRows,
  selected : ClientNodeLocalJournalInstallation,
  adoption : Bytes,
) -> Result[Unit, @node_journal.HostError] {
  let writer = rows.record_writer()
  let target = @publication_host.client_local_journal_adoption_point().key
  guard writer.matches(target.namespace_name, target.key, {
      revision: 0L,
      body: adoption,
    }) &&
    writer.remove_exact(
      @publication_host.CLIENT_CONTENT_EVIDENCE_STARTUP_NAMESPACE,
      @publication_host.CLIENT_CONTENT_EVIDENCE_STARTUP_KEY,
      {
        revision: 0L,
        body: node_content_evidence_startup_body(selected, adoption),
      },
    ) else {
    return Err(node_content_evidence_startup_unavailable())
  }
  Ok(())
}

///|
/// Encode settings selected by the original file and results directory loans.
#export_name("clientProjectNodeLocalSettings")
pub fn client_project_node_local_settings(
  files : FixedArray[(String, Bytes, FixedArray[Double])],
  managed_path : String,
  managed_identity : FixedArray[Double],
  digest : (Bytes) -> String,
  visit : ((String, String, Bytes) -> Bool)?,
) -> Result[
  @publication_host.ClientLocalJournalSettingsOriginal,
  @publication_host.ClientLocalOriginalCodecIssue,
] {
  guard files.length() == 8 &&
    managed_identity.length() == 4 &&
    node_local_journal_fixed_identity(managed_identity, 0)
    is Some((device, inode)) else {
    return Err(InvalidOriginal)
  }
  let originals : Array[@publication_host.ClientLocalJournalSettingsFile] = []
  for file in files {
    let (name, body, words) = file
    guard words.length() == 6 &&
      node_local_journal_fixed_identity(words, 0) is Some((device, inode)) &&
      client_node_submission_nonnegative_word64(words[4], words[5])
      is Some(size) &&
      size > 0L else {
      return Err(InvalidOriginal)
    }
    match
      @publication_host.select_client_local_journal_settings_file(
        name,
        body,
        (device, inode, size),
        bytes => Ok(digest(bytes)),
        @publication_host.ClientLocalOriginalCodecIssue::InvalidOriginal,
      ) {
      Ok(original) => originals.push(original)
      Err(issue) => return Err(issue)
    }
  }
  let settings = match
    @publication_host.prepare_client_local_journal_settings_original(
      originals,
      Some({ device, inode, path: managed_path, }),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if visit is Some(visit) {
    for row in settings.rows() {
      if !visit(row.target.namespace_name, row.target.key, row.body) {
        return Err(ConfigurationLimit)
      }
    }
  }
  Ok(settings)
}

///|
struct ClientNodeLocalAccountSubject {
  principal : String
  configured : (String, @authorization.AdmittedAccountConfiguration)?
  bootstrap : @publication_host.ClientLocalProductBootstrapProfile
  https_scope : String?
  retained_other_transport_scope : String?
  local_source_scope : String?
  source_submission : Bool
  checkpoint_connection : String?
}

///|
#export_name("clientSelectNodeLocalAccountSubject")
pub fn client_select_node_local_account_subject(
  principal : String,
  connection : String?,
  account : AuthorizationAccount?,
  https_scope : String?,
  local_source_scope : String?,
  source_submission : Bool,
  retained_other_transport_scope : String?,
) -> Result[
  (ClientNodeLocalAccountSubject, (String) -> Int32),
  @publication_host.ClientLocalProductConfigurationIssue,
] {
  let (configured, bootstrap) = match (connection, account, https_scope) {
    (None, None, None) => (None, @publication_host.StandardLocal)
    (
      Some(connection),
      Some({ state: @authorization.Admitted(account), .. }),
      scope,
    ) if !@publication_host.client_local_product_account_is_standard(account) =>
      (
        Some((connection, account)),
        if scope is Some(_) {
          @publication_host.ConfiguredHttpsHost
        } else {
          @publication_host.ConfiguredHost
        },
      )
    _ => return Err(UnsupportedAsset)
  }
  Ok(
    (
      {
        principal,
        configured,
        bootstrap,
        https_scope,
        retained_other_transport_scope,
        local_source_scope,
        source_submission,
        checkpoint_connection: None,
      },
      bootstrap.source_file_byte_limit(),
    ),
  )
}

///|
/// Accountless HTTPS can use the retained installation's Checkpoints without
/// adopting its saved Account as a current dispatch authority.
#export_name("clientSelectNodeRetainedHttpsCheckpointSubject")
pub fn client_select_node_retained_https_checkpoint_subject(
  principal : String,
  connection : String,
  scope : String,
) -> (ClientNodeLocalAccountSubject, (String) -> Int32) {
  let bootstrap = @publication_host.ConfiguredHttpsHost
  (
    {
      principal,
      configured: None,
      bootstrap,
      https_scope: Some(scope),
      retained_other_transport_scope: None,
      local_source_scope: None,
      source_submission: false,
      checkpoint_connection: Some(connection),
    },
    bootstrap.source_file_byte_limit(),
  )
}

///|
/// Select the original standard Source profile only from the admitted stored
/// Account. The installed policy still binds its principal and Account CID.
#export_name("clientSelectNodeRetainedStandardSourceSubject")
pub fn client_select_node_retained_standard_source_subject(
  retained : AuthorizationAccount,
  principal : String,
  scope : String,
) -> (ClientNodeLocalAccountSubject, (String) -> Int32)? {
  guard retained.state is @authorization.Admitted(account) &&
    @publication_host.client_local_product_account_is_standard(account) else {
    return None
  }
  match
    client_select_node_local_account_subject(
      principal,
      None,
      None,
      None,
      Some(scope),
      true,
      None,
    ) {
    Ok(subject) => Some(subject)
    Err(_) => None
  }
}

///|
#export_name("clientVisitNodeLocalSource")
pub fn client_visit_node_local_source(
  root : String,
  observed_at : String,
  account : AuthorizationAccount,
  account_original : Bytes,
  subject : ClientNodeLocalAccountSubject,
  standard_connection : String?,
  visit : (String, Bytes) -> Bool,
) -> Result[Bytes?, @publication_host.ClientLocalProductConfigurationIssue] {
  guard account.state is @authorization.Admitted(original) else {
    return Err(UnsupportedAsset)
  }
  let (connection, current_account) = match
    (subject.configured, standard_connection) {
    (None, Some(connection)) => (connection, Some(account_original))
    (Some((connection, current)), None) if physical_equal(current, original) =>
      (connection, None)
    _ => return Err(UnsupportedAsset)
  }
  let selected = match
    @publication_host.client_local_product_sdk_bootstrap_with_installed_account(
      root,
      observed_at,
      original,
      account_original,
      subject.principal,
      connection,
      subject.bootstrap,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  for (name, body) in selected.source_files() {
    if !visit(name, body) {
      return Err(ConfigurationLimit)
    }
  }
  Ok(current_account)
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
pub type ClientNodeValuesPolicySelection = Result[
  (
    @publication_host.ClientLocalNodeValuesInstalledPolicy,
    String,
    String,
    String,
    String,
    Bool,
    String?,
    Bool,
  ),
  @publication_host.ClientLocalRunPolicyProfileIssue,
]

///|
#export_name("clientSelectNodeValuesInstalledPolicy")
pub fn client_select_node_values_installed_policy(
  selected : ClientNodeLocalJournalInstallation,
  originals : FixedArray[Bytes],
  subject : ClientNodeLocalAccountSubject,
  adoption : Bytes,
) -> ClientNodeValuesPolicySelection {
  guard originals.length() == 7 else { return Err(InvalidOriginal) }
  let (connection, current_account) = match subject.configured {
    None => (subject.checkpoint_connection, None)
    Some((connection, current)) => (Some(connection), Some(current))
  }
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
    subject.principal,
    connection,
    adoption,
    bootstrap=subject.bootstrap,
    https_scope=subject.https_scope,
    retained_other_transport_scope=subject.retained_other_transport_scope,
    local_source_scope=subject.local_source_scope,
    source_submission=subject.source_submission,
    current_account~,
    accountless_checkpoints=subject.checkpoint_connection is Some(_),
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
      policy.account_file(),
      policy.retained_https_read_only(),
    )
  })
}

///|
#export_name("clientNodeValuesPolicyAllowsOperation")
pub fn client_node_values_policy_allows_operation(
  policy : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  operation : String,
) -> Bool {
  policy.allows_operation(operation)
}

///|
#export_name("clientNodeAccountlessHttpsMetadata")
pub fn client_node_accountless_https_metadata(
  database : Bool,
  has_host_signing : () -> Bool,
  settings : () -> String,
  has_old_marker : () -> Bool,
) -> String {
  match
    @publication_host.select_client_local_node_accountless_https_metadata(
      database, has_host_signing, settings, has_old_marker,
    ) {
    @publication_host.NoAccountlessMetadata => "none"
    @publication_host.EmptyAccountlessMetadata => "empty"
    @publication_host.RetainedAccountlessCheckpoints => "retained"
  }
}

///|
#export_name("clientNodeAccountlessHttpsOperation")
pub fn client_node_accountless_https_operation(operation : String) -> Bool {
  @publication_host.client_local_node_accountless_https_operation(operation)
}

///|
#export_name("clientNodeModelPreparesBeforeWrite")
pub fn client_node_model_prepares_before_write(
  combined_model : Bool,
  retained_effect_root : Bool,
  mock_installation : Bool,
  configured_source_model : Bool,
  explicit_source_namespace : Bool,
  providers_exist : Bool,
  has_validation_only_provider : () -> Bool,
) -> Bool {
  @publication_host.client_local_node_model_prepares_before_write(
    combined_model, retained_effect_root, mock_installation, configured_source_model,
    explicit_source_namespace, providers_exist, has_validation_only_provider,
  )
}

///|
#export_name("clientNodeValuesMatchesReferenceReadScope")
pub fn client_node_values_matches_reference_read_scope(
  policy : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  scope : String,
) -> Bool {
  policy.referenced_scope(scope)
  is (@publication_host.CurrentScope | @publication_host.RetainedSourceScope)
}

///|
#export_name("clientNodeValuesReferenceReadAction")
pub fn client_node_values_reference_read_action(
  policy : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  scope : String,
  operation : String,
) -> String {
  match policy.referenced_scope(scope).read_action(operation) {
    @publication_host.CheckInstalledRead => "installed"
    @publication_host.CheckRetainedRunRead => "run"
    @publication_host.CheckRetainedResultConnection => "result"
    @publication_host.DenyRetainedRead => "denied"
  }
}

///|
#export_name("clientNodeValuesReferenceSubmissionAction")
pub fn client_node_values_reference_submission_action(
  policy : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  scope : String,
  local_connection : Bool,
) -> String {
  match policy.referenced_scope(scope).submission_action(local_connection) {
    @publication_host.CheckCurrentSubmission => "current"
    @publication_host.CheckRetainedSubmission => "retained"
    @publication_host.DenyReferencedSubmission => "denied"
  }
}

///|
#export_name("clientNodeValuesSubmissionCurrent")
pub fn client_node_values_submission_current(
  retained : Bool,
  read_current : () -> Bool,
  admission_current : () -> Bool,
) -> () -> Bool {
  if retained {
    read_current
  } else {
    admission_current
  }
}

///|
#export_name("clientAuthorizeNodeLocalSubmission")
pub fn client_authorize_node_local_submission(
  selected : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  current : AuthorizationAccount,
  named_realization : String,
) -> Bool {
  guard current.state is @authorization.Admitted(account) else { return false }
  @publication_host.client_local_node_values_allows_submission(
    selected, account, named_realization,
  )
}

///|
#export_name("clientRequireNodePublishedResult")
pub fn client_require_node_published_result(
  policy : @publication_host.ClientLocalNodeValuesInstalledPolicy,
) -> @publication_host.ClientLocalNodeValuesInstalledPolicy {
  policy.require_published_result()
}

///|
#export_name("clientNodeDeciderRequest")
pub fn client_node_decider_request(
  prepared : @publication_host.PreparedClientProgram,
  authority_scope_cid : String,
  request_id : String,
  intent : @publication_host.ClientSubmittedIntent,
) -> @publication_host.ClientRequestIdentity? {
  let input_intent = if @publication_host.prepared_client_acquisition_count(
      prepared,
    ) ==
    0 {
    @publication_host.source_free_caller_input_intent_cid()
  } else {
    @publication_host.client_submitted_intent_cid(intent)
  }
  client_program_request_identity(
    prepared, authority_scope_cid, request_id, input_intent,
  )
}

///|
/// Use the existing Run-acceptance subject for a callback. The original
/// checked request supplies the intent and scope, never the callback result.
#export_name("clientNodeRunDeciderSubject")
pub fn client_node_run_decider_subject(
  request : @publication_host.ClientRequestIdentity,
  namespace_id : String,
  site_key : String,
  realization_key : String,
) -> String raise @encode.EncodeFailure {
  let writer = @encode.writer(8192, 64, 4)
  @encode.begin_object(writer)
  for
    (key, value) in [
      (
        "authority_scope_cid",
        @publication_host.client_request_authority_scope_cid(request),
      ),
      (
        "intent_fingerprint_cid",
        @publication_host.client_request_intent_cid(request),
      ),
      (
        "logical_request_scope_cid",
        @publication_host.client_request_scope_cid(request),
      ),
      ("namespace_id", namespace_id),
      ("realization_key", realization_key),
      ("site_key", site_key),
      ("version", "actql-remote-run-acceptance-request/0.1"),
    ] {
    @encode.key(writer, key)
    @encode.string_value(writer, value)
  }
  @encode.end_object(writer)
  "sha256:" + @sha.hex(@utf8.encode(@encode.finish(writer)))
}

///|
/// Bind the installed read subject to the exact request and occurrence,
/// including the DuckDB profile whose read gate supplies no preimage CID.
#export_name("clientNodeSourceDeciderSubject")
pub fn client_node_source_decider_subject(
  request : @publication_host.ClientRequestIdentity,
  stage : Int32,
  input : Int32,
  task : Int32,
  source_ref : String,
  subject : String,
) -> String raise @encode.EncodeFailure {
  let writer = @encode.writer(8192, 64, 4)
  @encode.begin_object(writer)
  for
    (key, value) in [
      ("input", input.to_string()),
      (
        "intent_fingerprint_cid",
        @publication_host.client_request_intent_cid(request),
      ),
      (
        "logical_request_scope_cid",
        @publication_host.client_request_scope_cid(request),
      ),
      ("read_subject_cid", subject),
      ("source_ref", source_ref),
      ("stage", stage.to_string()),
      ("task", task.to_string()),
      ("version", "actql-installed-source-decision-subject/0.1"),
    ] {
    @encode.key(writer, key)
    @encode.string_value(writer, value)
  }
  @encode.end_object(writer)
  "sha256:" + @sha.hex(@utf8.encode(@encode.finish(writer)))
}

///|
/// Delegate is a durable refusal at preparation, never permission to start.
#export_name("clientProjectNodeLocalModelPreparation")
pub fn client_project_node_local_model_preparation(
  selected : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  current : AuthorizationAccount,
  named_realization : String,
) -> Result[Bool, String] {
  project_node_local_preparation(selected, current, named_realization, _ => {
    Ok(false)
  })
}

///|
/// The signed Host retains the original preparation refusal for a denied
/// submission so the same failure can be observed after the response.
#export_name("clientProjectNodeLocalSignedPreparation")
pub fn client_project_node_local_signed_preparation(
  selected : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  current : AuthorizationAccount,
  named_realization : String,
) -> Result[Bool, String] {
  project_node_local_preparation(selected, current, named_realization, reason => {
    Err(@authorization.deny_reason_error_code(reason))
  })
}

///|
fn project_node_local_preparation(
  selected : @publication_host.ClientLocalNodeValuesInstalledPolicy,
  current : AuthorizationAccount,
  named_realization : String,
  denied : (@authorization.DenyReason) -> Result[Bool, String],
) -> Result[Bool, String] {
  guard current.state is @authorization.Admitted(account) else {
    return Ok(false)
  }
  match
    @publication_host.client_local_node_values_submission_decision(
      selected, account, named_realization,
    ) {
    Some(@authorization.Allow(_)) => Ok(true)
    Some(@authorization.Delegate(_)) =>
      Err(@authorization.DELEGATION_UNAVAILABLE_CODE)
    Some(@authorization.Deny(reason)) => denied(reason)
    None => Ok(false)
  }
}
