///|
/// Borrow the already staged configuration and the original Journal marker
/// from the initializing Host. No new file or Journal Read selects the policy.
fn NativeLocalAdoptionSession::select_initial_configured_https_policy(
  self : Self,
  principal : String,
  connection : String,
  scope : String,
  marker : Bytes,
) -> Result[
  @host.ClientLocalNodeValuesInstalledPolicy,
  NativeLocalAdoptionIssue,
] {
  guard self.canonical_journal is Some(installation) else {
    return Err(CustodyLost)
  }
  let roles = @host.client_local_product_sdk_settings()
  let selected = name => {
    self.settings.files
    .iter()
    .find_first(file => file.name == name)
    .map(file => file.body)
  }
  guard selected(roles.retention) is Some(retention_dependencies) &&
    selected(roles.retention_policy) is Some(retention_policy) &&
    selected(roles.store) is Some(store) &&
    selected(roles.result_policy) is Some(result_policy) &&
    selected(roles.profile) is Some(profile) &&
    selected(roles.sdk_read) is Some(read) else {
    return Err(CustodyLost)
  }
  @host.select_client_local_node_values_installed_policy(
    installation,
    {
      account: self.source_body,
      retention_dependencies,
      retention_policy,
      store,
      result_policy,
    },
    profile,
    read,
    principal,
    Some(connection),
    marker,
    bootstrap=ConfiguredHttpsHost,
    https_scope=Some(scope),
    current_account=Some(self.configuration),
  )
  .map(value => value.0)
  .map_err(_ => CustodyLost)
}

///|
/// Explicit first installation uses the existing Product writer and initial
/// adoption. The caller retains both captures before any physical acquisition.
pub fn NativeLocalRetainedProductOpening::open_initial_configured_https_journal(
  self : Self,
  parent_directory : String,
  name : String,
  principal : String,
  connection : String,
  scope : String,
  account_original : Bytes,
  observed_at : String,
  ttl_ms : Double,
  max_records : Int32,
  max_snapshot_bytes : Int64,
  max_retained_intent_bytes : Int64,
  read_effective_account : (Bytes) -> Int32,
  retain : (NativeLocalAdoptionCapture) -> Unit,
) -> Result[
  (NativeLocalJournalCapture, @host.ClientLocalNodeValuesInstalledPolicy),
  NativeLocalAdoptionCaptureIssue,
] {
  self
  .open_initial_product_journal(
    parent_directory,
    name,
    ConfiguredHttpsGenesis(principal, connection, scope),
    (source, prepare_account) => {
      local_account_decode(account_original, Some(prepare_account)).bind(account => {
        @host.client_local_product_sdk_bootstrap_with_installed_account(
          source,
          observed_at,
          account,
          account_original,
          principal,
          connection,
          ConfiguredHttpsHost,
        )
        .map(files => (files, account.account_id()))
        .map_err(_ => NativeLocalAdoptionIssue::InvalidInput)
      })
    },
    (ttl_ms, max_records, max_snapshot_bytes, Some(max_retained_intent_bytes)),
    read_effective_account,
    retain,
  )
  .bind(journal => {
    guard journal.opening is JournalAcquired(owner) &&
      owner.configured_https_policy is Some(policy) else {
      return Err(AdoptionOriginal(CustodyLost))
    }
    Ok((journal, policy))
  })
}

///|
fn NativeLocalRetainedProductOpening::open_initial_sdk_journal(
  self : Self,
  observed_at : String,
  protected_account : Bytes?,
  read_effective_account : (Bytes) -> Int32,
  retain : (NativeLocalAdoptionCapture) -> Unit,
) -> Result[NativeLocalJournalCapture, NativeLocalAdoptionCaptureIssue] {
  let path = self.parent_path
  guard path.rev_find("/") is Some(separator) && separator > 0 else {
    return Err(AdoptionOriginal(InvalidInput))
  }
  let roles = @host.client_local_product_sdk_settings()
  self.open_initial_product_journal(
    path[:separator].to_owned(),
    path[separator + 1:].to_owned(),
    if self.mock_project is Some(_) {
      WithOperationCustody
    } else {
      SharedGenesis
    },
    (source, prepare) => {
      let (account_id, _) = @host.client_local_product_default_control()
      let selected = match (self.mock_project, protected_account) {
        (Some(_), Some(_)) => return Err(InvalidInput)
        (None, Some(account)) =>
          @host.client_local_product_sdk_bootstrap_with_account(
            source, observed_at, account, prepare,
          )
        (Some(project), None) =>
          @host.client_local_product_sdk_mock_bootstrap_originals(
            source,
            observed_at,
            project.subjects,
            project.targets,
            prepare,
            accepted_run_policy=true,
          )
        (None, None) =>
          @host.client_local_product_sdk_bootstrap_originals(
            source, observed_at,
          )
      }
      selected
      .map(files => (files, account_id))
      .map_err(_ => NativeLocalAdoptionIssue::InvalidInput)
    },
    (
      roles.journal_ttl_ms,
      roles.journal_record_limit,
      roles.journal_snapshot_bytes,
      None,
    ),
    read_effective_account,
    retain,
  )
}

///|
fn NativeLocalRetainedProductOpening::open_initial_product_journal(
  self : Self,
  parent_directory : String,
  name : String,
  initialization : NativeLocalJournalInitialization,
  select_configuration : (
    String,
    (@authorization.AccountConfigurationConstruction) -> Bool,
  ) -> Result[
    (@host.ClientLocalProductSDKBootstrapOriginals, String),
    NativeLocalAdoptionIssue,
  ],
  limits : (Double, Int32, Int64, Int64?),
  read_effective_account : (Bytes) -> Int32,
  retain : (NativeLocalAdoptionCapture) -> Unit,
) -> Result[NativeLocalJournalCapture, NativeLocalAdoptionCaptureIssue] {
  guard !self.attempted &&
    !self.sdk_adoption_started &&
    parent_directory + "/" + name == self.parent_path else {
    return Err(AdoptionOriginal(UninstalledBootstrapProfile))
  }
  self.sdk_adoption_started = true
  let resources = self.resources
  let source = self.parent_path + "/source"
  let roles = @host.client_local_product_sdk_settings()
  let prepared = resources.stage(@arena.HostRead, () => {
    let prepare_account = units => resources.prepare_account_construction(units)
    let construction = Some(prepare_account)
    let input = native_local_sdk_adoption_input(self.parent_path, source, roles)
    // Select under this opening's Read before staging any configuration.
    // This opening retains the staged material and the single Journal duty.
    select_configuration(source, prepare_account).bind(selected => {
      let (files, account_id) = selected
      prepare_native_local_product_configuration_capture_in_current_read_context(
        parent_directory,
        name,
        self.diagnostic_ceiling,
        root_primitives?=self.root_primitives,
      ).bind(product => {
        self.initial_product = Some(product)
        if (initialization is SharedGenesis || self.mock_project is Some(_)) &&
          self.acquisition.parent is Some(root) {
          product.original.root = Some(root)
          self.acquisition.parent = None
        }
        product
        .stage_installation_configuration(files.source_files())
        .bind(_ => {
          prepare_native_local_initial_adoption_capture_in_current_read_context(
            {
              ..input,
              account_id,
              configuration_files: roles.file_names(
                include_file_read=files.file_read is Some(_),
              ),
            },
            self.crypto,
            self.diagnostic_ceiling,
            root_primitives?=self.root_primitives,
            construction~,
          ).map(adoption => {
            retain(adoption)
            (
              adoption,
              adoption.open(
                product=Some(product),
                construction~,
                canonical_journal=true,
                journal_open=Some(self.journal_open),
                read_effective_account~,
                initialization~,
              ),
            )
          })
        })
      })
    })
  })
  let (adoption, reply) = match prepared {
    Ok(value) => value
    Err(issue) => return Err(AdoptionOriginal(issue))
  }
  if reply.issue() is Some(issue) {
    return Err(issue)
  }
  let (ttl_ms, max_records, max_snapshot_bytes, max_retained_intent_bytes) = limits
  let journal = match
    adoption.capture_journal_with_original_resources(
      resources.host,
      resources.pair,
      resources.read,
      ttl_ms,
      max_records,
      max_snapshot_bytes,
      max_retained_intent_bytes?,
      metadata_retained=resources.metadata_retained(),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if journal.open().issue() is Some(issue) {
    return Err(AdoptionJournal(issue))
  }
  Ok(journal)
}
