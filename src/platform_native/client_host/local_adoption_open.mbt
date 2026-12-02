///|
// This is the directory's authenticated manifest material, not an open Root.
fn retained_status_managed_original(
  manifest : @host.ClientLocalRetainedSettingsManifest,
  path : String,
  prepare : ((@authorization.AccountConfigurationConstruction) -> Bool)?,
) -> Result[@host.ClientLocalOriginalManagedRoot, NativeLocalAdoptionIssue] {
  let bindings = @host.client_local_model_configuration_limit()
  let files = @host.client_local_model_configuration_file_limit(bindings)
  let extent = manifest.original_bytes().length()
  guard prepare is Some(prepare) &&
    @host.client_local_configuration_selection_limits(files, bindings)
    is Some((bytes, nodes, depth)) &&
    native_model_http_configuration_parse(extent, bytes, nodes, depth)
    is Some(working) else {
    return Err(ConfigurationLimit)
  }
  if !prepare({
      retained: {
        ..local_account_construction_zero,
        record_headers: 2L,
        reference_slots: 1L,
        scalar_words: 2L,
        owned_utf16_units: extent.to_int64(),
      },
      execution: {
        record_headers: working.record_headers + 12L,
        reference_slots: working.reference_slots + 20L,
        scalar_words: working.scalar_words + 12L,
        owned_utf16_units: working.owned_utf16_units + 80L,
        owned_wire_bytes: working.owned_wire_bytes,
      },
    }) {
    return Err(ConfigurationLimit)
  }
  guard manifest.managed_root() is Ok(original) && original.path == path else {
    return Err(CustodyLost)
  }
  Ok(original)
}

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
  configuration_files? : Array[String] = [],
  model_configurations? : Array[NativeLocalModelConfigurationSelection]? = None,
  managed_root_path? : String? = None,
  existing_only? : Bool = false,
  custody? : NativeLocalAdoptionOpenFailure? = None,
  root_opening? : NativeLocalAdoptionRootOpening = LegacyPrivateRoots,
  staged_product? : NativeLocalStagedProduct? = None,
  operator_host? : NativeLocalOperatorHostOriginal? = None,
  construction? : ((@authorization.AccountConfigurationConstruction) -> Bool)? = None,
  canonical_journal? : Bool = false,
  retained_sdk_read? : Bool = false,
  retained_product? : NativeLocalRetainedProductOpening? = None,
  initialization? : NativeLocalJournalInitialization = WithOperationCustody,
) -> Result[NativeLocalAdoptionSession, NativeLocalAdoptionIssue] {
  if !local_adoption_name(state_name) ||
    !local_adoption_name(source_name) ||
    account_id.is_empty() ||
    source_path.length() > 4096 {
    return Err(InvalidInput)
  }
  if canonical_journal &&
    (
      !(root_opening is CurrentOriginalReadRoots(_)) ||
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
      is Some((_, Some(@host.SdkEffectProduct(names)))) => names
    _ => configuration_files
  }
  fn select_settings(
    managed_path : String?,
    retained_managed : @host.ClientLocalOriginalManagedRoot?,
  ) {
    select_native_local_configuration(
      source_root,
      source_name,
      configuration_files,
      managed_path,
      crypto,
      retained_managed~,
      custody~,
      root_opening~,
      operator_host~,
      model_configurations~,
      construction~,
    )
  }
  // Fresh legacy adoption can select settings and open any supplied managed
  // root before creating state.
  let fresh_legacy_settings = if !canonical_journal &&
    original is None &&
    !existing_only {
    match select_settings(managed_root_path, None) {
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
    match root.lock_original_directory(created) {
      Ok(_) => ()
      Err(issue) => return Err(Filesystem(issue))
    }
  }
  let (managed_path, retained_managed) = if canonical_journal {
    let results = @host.client_local_publication_results_directory()
    let path = parent_path + "/" + results
    if managed_root_path != Some(path) {
      return Err(InvalidInput)
    }
    match parent.inspect_directory(results) {
      Ok(Some(_)) => (Some(path), None)
      Ok(None) if original is None && !existing_only =>
        match parent.create_directory(results) {
          Ok(_) => (Some(path), None)
          Err(issue) => return Err(Filesystem(issue))
        }
      Ok(None) => {
        guard borrowed is Some((opening, _)) &&
          opening.reference_status &&
          opening.settings is Some((manifest, _)) else {
          return Err(CustodyLost)
        }
        match retained_status_managed_original(manifest, path, construction) {
          Ok(original) => (None, Some(original))
          Err(issue) => return Err(issue)
        }
      }
      Err(issue) => return Err(Filesystem(issue))
    }
  } else {
    (managed_root_path, None)
  }
  let settings = match fresh_legacy_settings {
    Some(value) => value
    None =>
      match select_settings(managed_path, retained_managed) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
  }
  if borrowed is Some((original, _)) &&
    !(original.settings is Some((manifest, _)) &&
    manifest.original_bytes() == settings.manifest) {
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
    match
      open_native_local_saved_account(
        parent, source_name, source_body, custody, construction,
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
  let content_cid = match local_adoption_digest(crypto, source_body) {
    Ok(value) => value
    Err(issue) => return Err(issue)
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
  let expected = match
    @host.client_local_initialization_record_body(
      configuration,
      physical,
      content_cid~,
      settings_cid=settings.manifest_cid,
    ) {
    Ok(value) => value
    Err(_) => return Err(Encoding)
  }
  let (intent_body, intent_generation) = match retained {
    None =>
      match local_adoption_write(root, "initialization.json", expected) {
        Ok(generation) => (expected, generation)
        Err(issue) => return Err(issue)
      }
    Some((body, generation)) => {
      if body != expected {
        return Err(SourceChanged)
      }
      (body, generation)
    }
  }
  let intent_cid = match local_adoption_digest(crypto, intent_body) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let journal_installation = match
    @host.select_client_local_journal_installation(
      configuration,
      source_body,
      settings.manifest,
      physical,
      intent_body,
      selected_state_name=if canonical_journal {
        @host.client_local_journal_state_directory()
      } else {
        state_name
      },
    ) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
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
    existing_only,
    initial_signing_eligible: Ref(original is None),
    initial_signing_failure: Ref(None),
    root_ownership: created,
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
    retained_product,
    initialization,
    closed: false,
    close_pending: false,
    read_cleanup: None,
    lock_close_attempted: false,
    journal_open_failure: None,
  })
}
