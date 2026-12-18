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
  guard !self.attempted &&
    !self.sdk_adoption_started &&
    parent_directory + "/" + name == self.parent_path else {
    return Err(AdoptionOriginal(UninstalledBootstrapProfile))
  }
  self.sdk_adoption_started = true
  let resources = self.resources
  let source = self.parent_path + "/source"
  let prepared = resources.stage(@arena.HostRead, () => {
    let construction = Some(units => {
      resources.prepare_account_construction(units)
    })
    local_account_decode(account_original, construction).bind(account => {
      @host.client_local_product_sdk_bootstrap_with_installed_account(
        source,
        observed_at,
        account,
        account_original,
        principal,
        connection,
        ConfiguredHttpsHost,
      )
      .map_err(_ => NativeLocalAdoptionIssue::InvalidInput)
      .bind(files => {
        prepare_native_local_product_configuration_capture_in_current_read_context(
          parent_directory,
          name,
          self.diagnostic_ceiling,
          root_primitives?=self.root_primitives,
        ).bind(product => {
          self.configured_https_product = Some(product)
          product
          .stage_installation_configuration(files.source_files())
          .bind(_ => {
            let input = native_local_sdk_adoption_input(
              self.parent_path,
              source,
              @host.client_local_product_sdk_settings(),
            )
            prepare_native_local_initial_adoption_capture_in_current_read_context(
              {
                ..input,
                account_id: account.account_id(),
                configuration_files: @host.client_local_product_sdk_settings().file_names(
                  include_file_read=false,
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
                  initialization=ConfiguredHttpsGenesis(
                    principal, connection, scope,
                  ),
                ),
              )
            })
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
  let journal = match
    adoption.capture_journal_with_original_resources(
      resources.host,
      resources.pair,
      resources.read,
      ttl_ms,
      max_records,
      max_snapshot_bytes,
      max_retained_intent_bytes~,
      metadata_retained=resources.metadata_retained,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if journal.open().issue() is Some(issue) {
    return Err(AdoptionJournal(issue))
  }
  guard journal.opening is JournalAcquired(owner) &&
    owner.configured_https_policy is Some(policy) else {
    return Err(AdoptionOriginal(CustodyLost))
  }
  Ok((journal, policy))
}
