///|
// The original Adoption constructor owns the acquisition order, original
// selection and refusal paths. Transport adapters do not reproduce this body.
fn begin_native_local_host_adoption_original(
  parent_path : String,
  state_name : String,
  source_path : String,
  source_name : String,
  account_id : String,
  crypto : @crypto.Library,
  configuration_files~ : Array[String] = [],
  model_configurations~ : Array[NativeLocalModelConfigurationSelection]? = None,
  effect_http~ : Array[NativeLocalHttpEffectFiles]? = None,
  model_authorization~ : NativeLocalModelAuthorizationOriginal? = None,
  managed_root_path~ : String? = None,
  existing_only~ : Bool = false,
  custody~ : NativeLocalAdoptionOpenFailure? = None,
  root_opening~ : NativeLocalAdoptionRootOpening = LegacyPrivateRoots,
  staged_product~ : NativeLocalStagedProduct? = None,
  operator_host~ : NativeLocalOperatorHostOriginal? = None,
  construction~ : ((@authorization.AccountConfigurationConstruction) -> Bool)? = None,
  canonical_journal~ : Bool = false,
  journal_open~ : NativeLocalJournalOpen? = None,
  journal_adoption_open~ : NativeLocalJournalAdoptionOpen? = None,
  source_originals~ : NativeLocalInstalledSources? = None,
  source_documents~ : Array[String] = [],
  retained_sdk_read~ : Bool = false,
  read_effective_account? : (Bytes) -> Int32,
  retained_product~ : NativeLocalRetainedProductOpening? = None,
  selected_calendar~ : Bool = false,
  initialization~ : NativeLocalJournalInitialization = WithOperationCustody,
) -> Result[NativeLocalAdoptionSession, NativeLocalAdoptionIssue] {
  if !local_adoption_name(state_name) ||
    !local_adoption_name(source_name) ||
    account_id.is_empty() ||
    source_path.length() > 4096 {
    return Err(InvalidInput)
  }
  if canonical_journal &&
    (
      journal_open is None ||
      !(root_opening is CurrentOriginalReadRoots(_, _)) ||
      state_name != @host.client_local_journal_state_directory()
    ) {
    return Err(InvalidInput)
  }
  let borrowed = match retained_product {
    None => None
    Some(original) => {
      guard canonical_journal &&
        existing_only &&
        staged_product is None &&
        original.parent_path == parent_path &&
        original.settings is Some(_) &&
        original.db is Some(_) &&
        original.physical is Some(physical) &&
        physical.initialization_physical.state_name == state_name &&
        physical.initialization_physical.source_path == source_path &&
        physical.initialization_physical.source_file == source_name else {
        return Err(CustodyLost)
      }
      Some((original, physical))
    }
  }
  let source_root = match borrowed {
    Some((original, _)) =>
      match original.acquisition.source_root {
        Some(root) => root
        None => return Err(CustodyLost)
      }
    None =>
      match
        local_adoption_open_private_root(source_path, custody, root_opening~) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
  }
  if borrowed is None && custody is Some(original) {
    original.source_root = Some(source_root)
  }
  let source_ownership = match source_root.private_ownership() {
    Ok(value) => value
    Err(issue) => return Err(Filesystem(issue))
  }
  let (source_body, source_generation) = match borrowed {
    Some((_, physical)) =>
      (physical.account_original, physical.source_generation)
    None =>
      match
        local_account_read(
          source_root,
          source_name,
          None,
          construction,
          retain=true,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
  }
  let configuration = match borrowed {
    Some((_, physical)) => physical.account
    None =>
      match local_account_decode(source_body, construction) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
  }
  // Construction can span several synchronous reservations. The admitted
  // bytes still belong to this exact selected Root/generation after it ends.
  guard source_root.private_ownership() is Ok(current_source) &&
    current_source == source_ownership &&
    source_root.verify_generation(source_name, source_generation) else {
    return Err(SourceChanged)
  }
  let operator_host = match operator_host {
    Some(original) =>
      match original.bind_operator_account(source_body, construction) {
        Ok(bound) => Some(bound)
        Err(issue) => return Err(issue)
      }
    None => None
  }
  let standard_saved_account = retained_sdk_read &&
    canonical_journal &&
    existing_only &&
    configuration.bootstrap_profile() ==
    Some(@authorization.local_standard_profile_identity())
  if configuration.account_id() != account_id && !standard_saved_account {
    return Err(ForeignAccount)
  }
  if canonical_journal && !configuration.retains_original_bytes(source_body) {
    return Err(SourceChanged)
  }
  // Only the actual installer may join the selected finite Mock original.
  // Ordinary/manual adoption still refuses a named but uninstalled profile.
  if !standard_saved_account &&
    configuration.bootstrap_profile() is Some(profile) {
    guard canonical_journal &&
      profile == @authorization.local_mock_profile_identity() &&
      source_name == "account.json" &&
      (staged_product is Some(_) || existing_only) else {
      return Err(UninstalledBootstrapProfile)
    }
  }
  let parent = match borrowed {
    Some((original, _)) =>
      match original.acquisition.parent {
        Some(root) => root
        None => return Err(CustodyLost)
      }
    None =>
      match
        local_adoption_open_private_root(parent_path, custody, root_opening~) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
  }
  if borrowed is None && custody is Some(original) {
    original.parent = Some(parent)
  }
  let parent_ownership = match parent.private_ownership() {
    Ok(value) => value
    Err(issue) => return Err(Filesystem(issue))
  }
  let lock = if canonical_journal {
    None
  } else {
    match local_adoption_acquire_lock(parent, custody) {
      Ok(value) => Some(value)
      Err(issue) => return Err(issue)
    }
  }
  if custody is Some(original) {
    original.lock = lock
  }
  let original = match parent.inspect_directory(state_name) {
    Ok(value) => value
    Err(issue) => return Err(Filesystem(issue))
  }
  let configuration_files = match borrowed {
    Some((original, _)) if original.settings
      is Some((_, @host.SdkProduct(names) | @host.SdkEffectProduct(names), _)) =>
      names
    _ => configuration_files
  }
  fn select_settings(managed_path : String?) {
    select_native_local_configuration(
      source_root,
      source_name,
      configuration_files,
      managed_path,
      crypto,
      custody~,
      root_opening~,
      operator_host~,
      model_configurations~,
      effect_http~,
      model_authorization~,
      construction~,
      selected_calendar~,
      source_documents~,
      unavailable_source=borrowed.bind(pair => {
        pair.0.unavailable_source.map(source => source.0)
      }),
    )
  }
  // Fresh legacy adoption can select settings and open any supplied managed
  // root before creating state.
  let fresh_legacy_settings = if !canonical_journal &&
    original is None &&
    !existing_only {
    match select_settings(managed_root_path) {
      Ok(value) => Some(value)
      Err(issue) => return Err(issue)
    }
  } else {
    None
  }
  let created = match original {
    Some(_) if staged_product is Some(_) => return Err(AmbiguousInitialization)
    Some(value) => value
    None if existing_only => return Err(CustodyLost)
    None =>
      match parent.create_directory(state_name) {
        Ok(value) => value
        Err(issue) => return Err(Filesystem(issue))
      }
  }
  let root = match borrowed {
    Some((_, physical)) => physical.state
    None =>
      match local_adoption_open_child(parent, state_name, custody) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
  }
  if borrowed is None && custody is Some(original) {
    original.root = Some(root)
  }
  guard root.private_ownership() is Ok(current) &&
    current == created &&
    parent.private_ownership() is Ok(current_parent) &&
    current_parent == parent_ownership else {
    return Err(CustodyLost)
  }
  if canonical_journal && borrowed is None {
    // Existing operations share the retained directory. Initialization still
    // owns it exclusively, and the Journal serializes the original writes.
    match root.lock_original_directory(created, shared=existing_only) {
      Ok(_) => ()
      Err(issue) => return Err(Filesystem(issue))
    }
  }
  let managed_path = if canonical_journal {
    let results = @host.client_local_publication_results_directory()
    let path = parent_path + "/" + results
    if managed_root_path != Some(path) {
      return Err(InvalidInput)
    }
    match parent.inspect_directory(results) {
      Ok(Some(_)) => ()
      Ok(None) if original is None && !existing_only =>
        match parent.create_directory(results) {
          Ok(_) => ()
          Err(issue) => return Err(Filesystem(issue))
        }
      Ok(None) => return Err(CustodyLost)
      Err(issue) => return Err(Filesystem(issue))
    }
    Some(path)
  } else {
    managed_root_path
  }
  let settings = match fresh_legacy_settings {
    Some(value) => value
    None =>
      match select_settings(managed_path) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
  }
  let linked_effect_sources = []
  if effect_http is Some(effects) {
    guard construction is Some(prepare) else { return Err(ConfigurationLimit) }
    for effect in effects {
      match
        select_local_operator_linked_effect_source(
          effect, settings, source_path, source_body, prepare,
        ) {
        Ok(Some(linked)) => linked_effect_sources.push(linked)
        Ok(None) => ()
        Err(issue) => return Err(issue)
      }
    }
  }
  if borrowed is Some((original, _)) &&
    !(original.settings is Some((body, _, _)) && body == settings.manifest) {
    return Err(SourceChanged)
  }
  if staged_product is Some(staged) &&
    !staged.matches_selection(
      parent,
      parent_ownership,
      source_ownership,
      (source_name, source_body, source_generation),
      settings,
    ) {
    return Err(SourceChanged)
  }
  let saved_account = if standard_saved_account {
    guard read_effective_account is Some(read) else {
      return Err(ForeignAccount)
    }
    match
      open_native_local_saved_account(
        parent, source_name, source_body, custody, construction, read,
      ) {
      Ok(account) => Some(account)
      Err(issue) => return Err(issue)
    }
  } else {
    None
  }
  match parent.sync_directory() {
    Ok(_) => ()
    Err(issue) => return Err(Filesystem(issue))
  }
  let retained = match original {
    None => None
    Some(_) =>
      match local_adoption_read(root, "initialization.json", 8192L) {
        Ok(value) => Some(value)
        Err(issue) => return Err(issue)
      }
  }
  let nonce = match retained {
    None =>
      match crypto.random_bytes(32) {
        Ok(value) => epoch_hex(value)
        Err(issue) => return Err(Crypto(issue))
      }
    Some((body, _)) =>
      match @host.client_local_initialization_record_nonce(body) {
        Ok(value) => value
        Err(@host.Encoding) => return Err(Encoding)
        Err(_) => return Err(CustodyLost)
      }
  }
  let physical : @host.ClientLocalInitializationPhysical = {
    nonce,
    parent: (parent_ownership.device, parent_ownership.inode),
    root: (created.device, created.inode),
    source_root: (source_ownership.device, source_ownership.inode),
    source_file: source_name,
    source_path,
    source_generation: (
      source_generation.device,
      source_generation.inode,
      source_generation.size,
    ),
    state_name,
  }
  let journal_installation = match
    @host.prepare_client_local_journal_installation(
      configuration,
      source_body,
      settings.manifest,
      physical,
      retained_initialization=retained.map(value => value.0),
      settings_manifest=Some(settings.original.manifest_original()),
      selected_state_name=if canonical_journal {
        @host.client_local_journal_state_directory()
      } else {
        state_name
      },
    ) {
    Ok(value) => value
    Err(@host.ChangedOriginal) if retained is Some(_) =>
      return Err(SourceChanged)
    Err(_) => return Err(CustodyLost)
  }
  let intent_body = journal_installation.initialization_body()
  let intent_generation = match retained {
    None =>
      match local_adoption_write(root, "initialization.json", intent_body) {
        Ok(generation) => generation
        Err(issue) => return Err(issue)
      }
    Some((_, generation)) => generation
  }
  let intent_cid = "sha256:" + @sha.hex(intent_body)
  let content_evidence_key = match (initialization, borrowed, saved_account) {
    (ConfiguredHttpsGenesis(_, _, _), _, _) => None
    (_, Some((opening, _)), _) if opening.configured_https_policy is Some(_) =>
      None
    (_, Some((opening, _)), Some(account)) if opening.settings
      is Some((_, @host.SdkProduct(_), _)) => {
      let store_name = @host.client_local_product_sdk_settings().store
      guard settings.files.iter().find_first(file => file.name == store_name)
        is Some(store) &&
        @host.client_local_product_store_authority_for_original(
          source_path,
          account.principal,
          store.body,
        )
        is Ok(authority) else {
        return Err(ContentEvidenceKeyUnavailable)
      }
      match
        open_native_retained_standard_content_evidence_key(
          parent, journal_installation, authority, crypto, custody,
        ) {
        Ok(value) => Some(value)
        Err(issue) => return Err(issue)
      }
    }
    _ =>
      match
        open_native_content_evidence_key(
          root,
          journal_installation,
          settings.manifest_cid,
          crypto,
          fresh=original is None,
        ) {
        Ok(value) => Some(value)
        Err(issue) => return Err(issue)
      }
  }
  if borrowed is Some((original, _)) {
    // The successful Session now owns these exact descriptors. The caller's
    // opening still holds SQLite until the Journal takes responsibility.
    original.acquisition.root = None
    original.acquisition.parent = None
    original.acquisition.source_root = None
  }
  Ok({
    parent,
    parent_path,
    root,
    source_root,
    source_path,
    source_ownership,
    lock,
    source_name,
    source_generation,
    source_body,
    saved_account,
    configuration,
    settings,
    funded_journal_settings: source_documents,
    linked_effect_sources,
    source_originals,
    existing_only,
    initial_signing_eligible: Ref(original is None),
    initial_signing_failure: Ref(None),
    root_ownership: created,
    content_evidence_key,
    state_path: parent_path + "/" + state_name,
    intent_body,
    intent_generation,
    intent_cid,
    journal_installation,
    canonical_journal: if canonical_journal {
      Some(journal_installation)
    } else {
      None
    },
    journal_open,
    journal_adoption_open,
    root_primitives: match root_opening {
      CurrentOriginalReadRoots(_, primitives) => primitives
      LegacyPrivateRoots => None
    },
    retained_product,
    operator_settings: None,
    operator_run: None,
    preparation_signer: None,
    initialization,
    closed: false,
    close_pending: false,
    read_cleanup: None,
    lock_close_attempted: false,
    journal_open_failure: None,
  })
}

///|
/// Retain the checked operator configuration on its adopted Session. The
/// original Snapshot still supplies runtime, policy and Effect authorization.
pub fn NativeLocalAdoptionSession::retain_operator_configuration(
  self : Self,
  name : String,
  body : Bytes,
  settings : LocalHostSettings,
  environment : String,
  evidence : String,
  run : NativeLocalOperatorRunOriginal?,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard self.operator_settings is None &&
    self.selected_configuration(name) is Ok(original) &&
    original == body else {
    return Err(CustodyLost)
  }
  match (settings.run_file, run) {
    (None, None) => ()
    (Some(file), Some(selected)) => {
      guard settings.installation_files.contains(file) &&
        self.selected_configuration(file) is Ok(bytes) &&
        selected.select(file, bytes) is Some(_) else {
        return Err(CustodyLost)
      }
    }
    _ => return Err(CustodyLost)
  }
  self.operator_run = run
  self.operator_settings = Some((settings, environment, evidence))
  Ok(())
}

///|
/// Both explicit adoption and retained-product opening keep the selected
/// operator settings on the original Session.
fn NativeLocalAdoptionSession::effect_reviewer_file(self : Self) -> String? {
  self.operator_settings.bind(selection => selection.0.reviewer_file)
}
