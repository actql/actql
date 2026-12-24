///|
priv struct NativeLocalSelectedFile {
  name : String
  generation : @filesystem.NativeFileGeneration
  body : Bytes
  content_cid : String
  original : @host.ClientLocalJournalSettingsFile
}

///|
priv struct NativeLocalManagedRoot {
  path : String
  root : @filesystem.Root
  ownership : @filesystem.NativeFileOwnership
}

///|
// Installation originals are configuration, not a Program or a Run permit.
// They use the same exclusive adoption and existing physical journal.
priv struct NativeLocalConfigurationSelection {
  files : Array[NativeLocalSelectedFile]
  managed : NativeLocalManagedRoot?
  manifest : Bytes
  manifest_cid : String
  original : @host.ClientLocalJournalSettingsOriginal
  operator_host : NativeLocalOperatorHostOriginal?
  placement_host : @host.ClientHostSignerConfiguration?
  model_providers : Array[String]?
  selected_calendar : Bool
}

///|
// Capture can check the maximum shape before its first copy. The actual
// selector partitions the same inventory using the two admitted locator files.
fn local_adoption_configuration_count_supported(
  names : Array[String],
  models : Array[NativeLocalModelConfigurationSelection]?,
  effect_http~ : Array[NativeLocalHttpEffectFiles]? = None,
  model_authorization~ : NativeLocalModelAuthorizationOriginal? = None,
  file_site_placement~ : Bool? = Some(false),
) -> Bool {
  if effect_http is Some(effects) &&
    !local_http_effect_installations_selected(names, effects) {
    return false
  }
  let host = names.contains("host.json")
  let model_signing_files = if models is Some(_) {
    local_model_signing_configuration_count(
      names,
      model_authorization,
      [],
      effect_http,
    )
  } else {
    0
  }
  let allowed = match models {
    None => 0
    Some(models) => {
      if models.is_empty() ||
        models.length() > @host.client_local_model_configuration_limit() {
        return false
      }
      for index, model in models {
        guard model.files is PortableModelFiles(current) else { continue }
        for prior in 0..<index {
          if models[prior].files is PortableModelFiles(original) &&
            original.setting == current.setting {
            return false
          }
        }
      }
      Int32::min(
        @host.client_local_model_configuration_file_limit(models.length()),
        names.length() - model_signing_files - (if host { 1 } else { 0 }),
      )
    }
  }
  let model_bindings = models.map(values => values.length()).unwrap_or(0)
  let supported = placement => {
    @host.client_local_configuration_file_count_supported(
      names.length(),
      host,
      allowed,
      model_bindings,
      http_effect=effect_http is Some(_),
      model_signing_files~,
      file_site_placement=placement,
    )
  }
  match file_site_placement {
    Some(placement) => supported(placement)
    // Preparation can bound the name snapshot before it borrows host.json.
    None => supported(false) || supported(true)
  }
}

///|
fn local_model_signing_configuration_count(
  names : Array[String],
  authorization : NativeLocalModelAuthorizationOriginal?,
  http_files : Array[String],
  effect_http : Array[NativeLocalHttpEffectFiles]?,
) -> Int32 {
  guard authorization is Some(original) &&
    original.separately_counted_files.all(file => {
      names.contains(file) &&
      !http_files.contains(file) &&
      !(effect_http is Some(effects) &&
      effects.any(effect => effect.selects_document(file)))
    }) else {
    return 0
  }
  original.separately_counted_files.length()
}

///|
fn read_native_local_configuration_file(
  source : @filesystem.Root,
  name : String,
  crypto : @crypto.Library,
  construction : ((@authorization.AccountConfigurationConstruction) -> Bool)?,
  selected_source_document~ : Bool = false,
) -> Result[NativeLocalSelectedFile, NativeLocalAdoptionIssue] {
  if selected_source_document && construction is None {
    return Err(ConfigurationLimit)
  }
  let maximum = if selected_source_document { None } else { Some(65536L) }
  match local_account_read(source, name, maximum, construction, retain=true) {
    Err(issue) => Err(issue)
    Ok((body, generation)) =>
      select_native_local_configuration_file(
        name,
        body,
        generation,
        crypto,
        max_bytes=maximum,
      )
  }
}

///|
fn select_native_local_host_file(
  source : @filesystem.Root,
  crypto : @crypto.Library,
  operator : NativeLocalOperatorHostOriginal?,
  construction : ((@authorization.AccountConfigurationConstruction) -> Bool)?,
) -> Result[NativeLocalSelectedFile, NativeLocalAdoptionIssue] {
  match operator {
    None =>
      read_native_local_configuration_file(
        source, "host.json", crypto, construction,
      )
    Some(original) =>
      original
      .check_current()
      .bind(_ => {
        select_native_local_configuration_file(
          "host.json",
          original.body,
          original.generation,
          crypto,
        )
      })
  }
}

///|
fn select_native_local_configuration_file(
  name : String,
  body : Bytes,
  generation : @filesystem.NativeFileGeneration,
  crypto : @crypto.Library,
  max_bytes~ : Int64? = Some(65536L),
) -> Result[NativeLocalSelectedFile, NativeLocalAdoptionIssue] {
  @host.select_client_local_journal_settings_file(
    name,
    body,
    (generation.device, generation.inode, generation.size),
    bytes => local_adoption_digest(crypto, bytes),
    InvalidInput,
    max_bytes~,
  ).map(original => {
    name,
    generation,
    body,
    content_cid: original.description().content_cid,
    original,
  })
}

///|
fn prepare_model_configuration_locators(
  original : NativeLocalSelectedFile,
  limits : @environment.Limits,
  prepare : (@authorization.AccountConfigurationConstruction) -> Bool,
) -> Bool {
  guard native_model_http_configuration_parse(
      original.body.length(),
      limits.max_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    is Some(working) else {
    return false
  }
  // Only bounded locator strings may escape parsing into the inventory. The
  // source bytes themselves were already covered by the selected-file read.
  prepare({
    retained: {
      ..local_account_construction_zero,
      record_headers: 4L,
      owned_utf16_units: Int32::min(512, original.body.length()).to_int64(),
    },
    execution: {
      record_headers: working.record_headers + 4L,
      reference_slots: working.reference_slots + 4L,
      scalar_words: working.scalar_words,
      owned_utf16_units: working.owned_utf16_units,
      owned_wire_bytes: working.owned_wire_bytes,
    },
  })
}

///|
fn read_model_configuration_selection(
  source : @filesystem.Root,
  names : Array[String],
  account_name : String,
  model : NativeLocalModelConfigurationSelection,
  crypto : @crypto.Library,
  prepare : (@authorization.AccountConfigurationConstruction) -> Bool,
  loaded : Array[NativeLocalSelectedFile],
  project : NativeLocalRegisteredModelProject?,
) -> Result[Array[String], NativeLocalAdoptionIssue] {
  let selected = Array(
    capacity=@host.client_local_model_configuration_file_limit(1),
  )
  let files = match model.files {
    PortableModelFiles(files) =>
      [
        Some(files.setting),
        Some(files.installation_revision),
        Some(files.configuration_contract),
        Some(files.response_profile),
        model.execution,
        model.policy,
      ]
    RegisteredModelFiles(profile, task) => {
      guard model.execution is Some(_) &&
        model.policy is Some(_) &&
        project.bind(value => value.registered_task_file(task))
        is Some(task_file) else {
        return Err(InvalidInput)
      }
      [Some(profile), model.execution, model.policy, Some(task_file)]
    }
  }
  for file in files {
    if file is Some(name) {
      if name == "host.json" || !names.contains(name) || selected.contains(name) {
        return Err(InvalidInput)
      }
      selected.push(name)
    }
  }
  if model.files is PortableModelFiles(files) {
    let setting = match
      read_model_configuration_locator(
        source,
        files.setting,
        crypto,
        prepare,
        loaded,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if !prepare_model_configuration_locators(
        setting,
        { max_bytes: 8192, max_nodes: 16, max_depth: 4, max_members: 16, },
        prepare,
      ) {
      return Err(ConfigurationLimit)
    }
    let original = match
      local_preparation_installation_selection(setting.body) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    // Portable credential bytes stay outside the authenticated file inventory.
    if original.credential_file == account_name ||
      names.contains(original.credential_file) ||
      selected.contains(original.provider_file) ||
      original.provider_file == "host.json" ||
      !names.contains(original.provider_file) {
      return Err(InvalidInput)
    }
    selected.push(original.provider_file)
  }
  if model.policy is Some(name) {
    let file = match
      read_model_configuration_locator(source, name, crypto, prepare, loaded) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if !prepare_model_configuration_locators(file, model.limits, prepare) {
      return Err(ConfigurationLimit)
    }
    guard native_model_http_run_policy_selection(file.body, model.limits)
      is Some(policy) else {
      return Err(InvalidInput)
    }
    for name in [policy.retention, policy.metadata, policy.clock, policy.data] {
      if name == "host.json" || !names.contains(name) {
        return Err(InvalidInput)
      }
      if !selected.contains(name) {
        selected.push(name)
      }
    }
  }
  Ok(selected)
}

///|
fn prepare_registered_model_configuration_project(
  source : @filesystem.Root,
  names : Array[String],
  crypto : @crypto.Library,
  prepare : (@authorization.AccountConfigurationConstruction) -> Bool,
  loaded : Array[NativeLocalSelectedFile],
) -> Result[NativeLocalRegisteredModelProject, NativeLocalAdoptionIssue] {
  let fund = (retained, execution) => {
    prepare({
      retained: {
        ..local_account_construction_zero,
        owned_wire_bytes: retained,
      },
      execution: {
        ..local_account_construction_zero,
        owned_wire_bytes: execution,
      },
    })
  }
  read_native_registered_model_project(
    name => {
      guard name != "host.json" && names.contains(name) else {
        return Err(InvalidInput)
      }
      read_model_configuration_locator(source, name, crypto, prepare, loaded).bind(file => {
          registered_project_text(file.body, fund)
        },
      )
    },
    fund,
  )
}

///|
// The same retained locator body rejoins the final configuration inventory.
// A shared policy is selected twice by name but read from disk once.
fn read_model_configuration_locator(
  source : @filesystem.Root,
  name : String,
  crypto : @crypto.Library,
  prepare : (@authorization.AccountConfigurationConstruction) -> Bool,
  loaded : Array[NativeLocalSelectedFile],
) -> Result[NativeLocalSelectedFile, NativeLocalAdoptionIssue] {
  if loaded.iter().find_first(file => file.name == name) is Some(file) {
    return Ok(file)
  }
  read_native_local_configuration_file(source, name, crypto, Some(prepare)).map(file => {
      loaded.push(file)
      file
    },
  )
}

///|
fn quote_model_configuration_inventory(
  count : Int32,
  bindings : Int32,
  prepare : (@authorization.AccountConfigurationConstruction) -> Bool,
) -> Bool {
  let slots = count.to_int64()
  let models = bindings.to_int64()
  // Sorted names, the retained exact file vector and its manifest projection
  // coexist. Preloaded locators rejoin the same vector. The existing adoption
  // receiver retains the bounded Provider vector, CIDs and generation records.
  let retained : @authorization.AccountConfigurationConstructionUnits = {
    record_headers: 6L + 2L * slots,
    reference_slots: 14L + 5L * slots + models,
    scalar_words: 3L + 6L * slots,
    owned_utf16_units: 71L * slots,
    owned_wire_bytes: 0L,
  }
  prepare({
    retained,
    execution: {
      ..retained,
      record_headers: retained.record_headers + 40L + 4L * models + 2L * slots,
      reference_slots: retained.reference_slots +
      96L +
      16L * models +
      8L * slots,
      scalar_words: retained.scalar_words + 40L + 4L * models + 6L * slots,
      owned_utf16_units: retained.owned_utf16_units + 136L,
    },
  })
}

///|
fn quote_local_configuration_manifest(
  count : Int32,
  model_files : Int32,
  model_bindings : Int32,
  http_effect : Bool,
  model_signing_files : Int32,
  prepare : (@authorization.AccountConfigurationConstruction) -> Bool,
) -> Bool {
  guard @host.client_local_configuration_selection_limits(
      model_files,
      model_bindings,
      http_effect~,
      model_signing_files~,
    )
    is Some((bytes, nodes, depth)) &&
    @encode.text_writer_construction_inventory(bytes, nodes, depth)
    is Some(writer) else {
    return false
  }
  // File generation scalar strings, returned Bytes and the manifest digest
  // overlap the Common text writer at this existing metadata boundary.
  let retained : @authorization.AccountConfigurationConstructionUnits = {
    ..local_account_construction_zero,
    record_headers: 2L,
    owned_utf16_units: 71L,
    owned_wire_bytes: bytes.to_int64(),
  }
  prepare({
    retained,
    execution: {
      record_headers: writer.record_headers + 14L + 3L * count.to_int64(),
      reference_slots: writer.reference_slots + 22L,
      scalar_words: writer.scalar_words + 12L,
      owned_utf16_units: writer.owned_utf16_units +
      152L +
      60L * count.to_int64(),
      owned_wire_bytes: 2L * bytes.to_int64(),
    },
  })
}

///|
fn quote_native_local_settings_original(
  count : Int32,
  prepare : (@authorization.AccountConfigurationConstruction) -> Bool,
) -> Bool {
  let count = count.to_int64()
  // The selected bodies and CID strings are borrowed by the common
  // descriptors. The wrappers and copied vector remain with the selection.
  let retained : @authorization.AccountConfigurationConstructionUnits = {
    ..local_account_construction_zero,
    record_headers: 2L + 2L * count,
    reference_slots: 3L + 6L * count,
    scalar_words: 3L * count,
  }
  prepare({
    retained,
    execution: {
      ..retained,
      record_headers: retained.record_headers + 2L,
      reference_slots: retained.reference_slots + 2L * count,
    },
  })
}

///|
fn select_native_local_configuration(
  source : @filesystem.Root,
  account_name : String,
  names : Array[String],
  managed_path : String?,
  crypto : @crypto.Library,
  custody~ : NativeLocalAdoptionOpenFailure? = None,
  root_opening~ : NativeLocalAdoptionRootOpening = LegacyPrivateRoots,
  operator_host~ : NativeLocalOperatorHostOriginal? = None,
  model_configurations~ : Array[NativeLocalModelConfigurationSelection]? = None,
  effect_http~ : Array[NativeLocalHttpEffectFiles]? = None,
  model_authorization~ : NativeLocalModelAuthorizationOriginal? = None,
  construction~ : ((@authorization.AccountConfigurationConstruction) -> Bool)? = None,
  selected_calendar~ : Bool = false,
  selected_sources~ : (NativeLocalInstalledSources, String)? = None,
) -> Result[NativeLocalConfigurationSelection, NativeLocalAdoptionIssue] {
  if !local_adoption_configuration_count_supported(
      names,
      model_configurations,
      effect_http~,
      model_authorization~,
      file_site_placement=None,
    ) {
    return Err(ConfigurationLimit)
  }
  if operator_host is Some(_) && !names.contains("host.json") {
    return Err(InvalidInput)
  }
  if construction is Some(prepare) &&
    !quote_native_local_settings_original(names.length(), prepare) {
    return Err(ConfigurationLimit)
  }
  let extended_host = names.contains("host.json") &&
    names.length() > @host.CLIENT_LOCAL_ORDINARY_HOST_FILE_LIMIT
  let file_construction = if model_configurations is Some(_) ||
    effect_http is Some(_) ||
    extended_host {
    guard construction is Some(_) else { return Err(ConfigurationLimit) }
    construction
  } else {
    None
  }
  if model_configurations is Some(models) {
    guard file_construction is Some(prepare) &&
      quote_model_configuration_inventory(
        names.length(),
        models.length(),
        prepare,
      ) else {
      return Err(ConfigurationLimit)
    }
  }
  let names = names.copy()
  names.sort_by((left, right) => left.lexical_compare(right))
  for index, name in names {
    if !local_adoption_name(name) ||
      name == account_name ||
      (index > 0 && name == names[index - 1]) {
      return Err(InvalidInput)
    }
  }
  let host_file = if extended_host {
    match
      select_native_local_host_file(
        source, crypto, operator_host, file_construction,
      ) {
      Ok(file) => Some(file)
      Err(issue) => return Err(issue)
    }
  } else {
    None
  }
  let placement_host = host_file.bind(file => {
    match admit_native_local_public_host_configuration(file.body) {
      Ok(config) if config.selects_file_site_placement() => Some(config)
      _ => None
    }
  })
  let has_registered = model_configurations is Some(models) &&
    models.any(model => model.files is RegisteredModelFiles(_, _))
  let loaded = model_configurations.map(models => {
    Array(capacity=2 * models.length() + (if has_registered { 2 } else { 0 }))
  })
  let http_files = match (model_configurations, loaded, file_construction) {
    (None, None, _) => []
    (Some(models), Some(loaded), Some(prepare)) => {
      let selected = Array(
        capacity=Int32::min(
          names.length(),
          @host.client_local_model_configuration_file_limit(models.length()),
        ),
      )
      let registered_project = if has_registered {
        match
          prepare_registered_model_configuration_project(
            source, names, crypto, prepare, loaded,
          ) {
          Ok(value) => {
            selected.push(NATIVE_REGISTERED_MODEL_PROJECT_FILE)
            selected.push(value.registry_file)
            Some(value)
          }
          Err(issue) => return Err(issue)
        }
      } else {
        None
      }
      for model in models {
        match
          read_model_configuration_selection(
            source, names, account_name, model, crypto, prepare, loaded, registered_project,
          ) {
          Err(issue) => return Err(issue)
          Ok(files) =>
            for file in files {
              if !selected.contains(file) {
                selected.push(file)
              }
            }
        }
      }
      if effect_http is Some(effects) &&
        effects.any(effect => {
          selected.any(file => effect.selects_document(file))
        }) {
        return Err(InvalidInput)
      }
      selected
    }
    _ => return Err(ConfigurationLimit)
  }
  let model_files = http_files.length()
  let model_bindings = model_configurations
    .map(values => values.length())
    .unwrap_or(0)
  let model_signing_files = if model_bindings > 0 {
    local_model_signing_configuration_count(
      names, model_authorization, http_files, effect_http,
    )
  } else {
    0
  }
  if !@host.client_local_configuration_file_count_supported(
      names.length(),
      names.contains("host.json"),
      model_files,
      model_bindings,
      http_effect=effect_http is Some(_),
      model_signing_files~,
      file_site_placement=placement_host is Some(_),
    ) {
    return Err(ConfigurationLimit)
  }
  let additional : Array[String] = []
  if (selected_sources, construction) is (Some((sources, path)), Some(prepare)) {
    let fund = (retained, execution) => {
      prepare({
        retained: {
          ..local_account_construction_zero,
          owned_wire_bytes: retained,
        },
        execution: {
          ..local_account_construction_zero,
          owned_wire_bytes: execution,
        },
      })
    }
    for original in sources.originals {
      if original is HttpsSite(site) {
        match site.additional_configuration_names(path, names, fund) {
          Ok(value) =>
            for name in value {
              if !additional.contains(name) {
                additional.push(name)
              }
            }
          Err(issue) => return Err(issue)
        }
      }
    }
  }
  let files = Array(capacity=names.length())
  for name in names {
    let file : NativeLocalSelectedFile = if loaded.bind(files => {
        files.iter().find_first(file => file.name == name)
      })
      is Some(value) {
      value
    } else if name == "host.json" {
      match host_file {
        Some(file) => file
        None =>
          match
            select_native_local_host_file(
              source, crypto, operator_host, file_construction,
            ) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
      }
    } else {
      match
        read_native_local_configuration_file(
          source,
          name,
          crypto,
          if additional.contains(name) {
            construction
          } else {
            file_construction
          },
          selected_source_document=additional.contains(name),
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
    }
    files.push(file)
  }
  if model_signing_files > 0 && model_authorization is Some(original) {
    guard files.iter().find_first(file => file.name == original.name)
      is Some(file) &&
      file.body == original.body else {
      return Err(SourceChanged)
    }
  }
  let managed = match managed_path {
    None => None
    Some(path) => {
      if path.length() > 4096 {
        return Err(InvalidInput)
      }
      let root = match
        local_adoption_open_private_root(path, custody, root_opening~) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      if custody is Some(original) {
        original.managed = Some(root)
      }
      let ownership = match root.private_ownership() {
        Ok(value) => value
        Err(issue) => return Err(Filesystem(issue))
      }
      Some({ path, root, ownership, })
    }
  }
  if file_construction is Some(prepare) &&
    !quote_local_configuration_manifest(
      files.length(),
      model_files,
      model_bindings,
      effect_http is Some(_),
      model_signing_files,
      prepare,
    ) {
    return Err(ConfigurationLimit)
  }
  let original_managed : @host.ClientLocalOriginalManagedRoot? = managed.map(root => {
    device: root.ownership.device,
    inode: root.ownership.inode,
    path: root.path,
  })
  let original = match
    @host.prepare_client_local_journal_settings_original(
      files.map(file => file.original),
      original_managed,
      model_files~,
      model_bindings~,
      http_effect=effect_http is Some(_),
      model_signing_files~,
      file_site_placement=placement_host is Some(_),
    ) {
    Ok(value) => value
    Err(@host.ConfigurationLimit) => return Err(ConfigurationLimit)
    Err(_) => return Err(Encoding)
  }
  let manifest = original.manifest()
  let manifest_cid = match local_adoption_digest(crypto, manifest) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let source_construction = if additional.is_empty() {
    file_construction
  } else {
    construction
  }
  if source_construction is Some(prepare) {
    let largest = files
      .iter()
      .fold(init=0L, fn(maximum, file) {
        Int64::max(maximum, file.generation.size)
      })
    // The same later current observation can read one file again with all
    // retained bodies and the manifest live. Reserve that overlap once.
    if !prepare(local_account_file_read_construction(largest, false)) {
      return Err(ConfigurationLimit)
    }
  }
  Ok({
    files,
    managed,
    manifest,
    manifest_cid,
    original,
    operator_host,
    placement_host,
    selected_calendar,
    model_providers: model_configurations.map(models => {
      models.map(model => model.provider_id)
    }),
  })
}

///|
fn NativeLocalConfigurationSelection::check_source(
  self : NativeLocalConfigurationSelection,
  source : @filesystem.Root,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  if self.managed is Some(managed) {
    guard managed.root.private_ownership() is Ok(current) &&
      current == managed.ownership else {
      return Err(CustodyLost)
    }
  }
  for file in self.files {
    if file.name == "host.json" && self.operator_host is Some(original) {
      match original.check_current() {
        Ok(_) => continue
        Err(issue) => return Err(issue)
      }
    }
    let exact_extent = self.model_providers is Some(_) ||
      file.generation.size > 65536L
    if exact_extent && !source.verify_generation(file.name, file.generation) {
      return Err(SourceChanged)
    }
    let maximum = if exact_extent { file.generation.size } else { 65536L }
    let (body, generation) = match
      local_adoption_read(source, file.name, maximum) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if generation != file.generation || body != file.body {
      return Err(SourceChanged)
    }
  }
  Ok(())
}

///|
fn NativeLocalConfigurationSelection::check_retained(
  self : NativeLocalConfigurationSelection,
  database : @sqlite.Database,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard database.read("client_local_settings", "manifest") is Ok(original) &&
    original.revision == 0L &&
    original.body == self.manifest else {
    return Err(CustodyLost)
  }
  for file in self.files {
    guard database.read("client_local_settings", "file:" + file.name)
      is Ok(original) &&
      original.revision == 0L &&
      original.body == file.body else {
      return Err(CustodyLost)
    }
  }
  // Check exactly the selected installation originals.
  Ok(())
}

///|
/// Return an original selected configuration file, never a discovered file or
/// a fresh Provider observation. This transfers no current execution authority.
pub fn NativeLocalHostConnection::selected_configuration(
  self : NativeLocalHostConnection,
  name : String,
) -> Result[Bytes, NativeLocalAdoptionIssue] {
  match self.check_binding() {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  for file in self.session.settings.files {
    if file.name == name {
      return Ok(file.body)
    }
  }
  Err(InvalidInput)
}

///|
// Immutable DATA after the enclosing original current check. Exact file/body
// correspondence is mandatory; this projection observes no role or permission.
fn NativeLocalHostConnection::selected_configuration_cid_after_current(
  self : NativeLocalHostConnection,
  name : String,
  body : Bytes,
) -> Result[String, NativeLocalAdoptionIssue] {
  for file in self.session.settings.files {
    if file.name == name {
      if file.body != body {
        return Err(CustodyLost)
      }
      return Ok(file.content_cid)
    }
  }
  Err(CustodyLost)
}

///|
pub fn NativeLocalHostConnection::managed_root_path(
  self : NativeLocalHostConnection,
) -> Result[String?, NativeLocalAdoptionIssue] {
  self
  .check_binding()
  .map(_ => self.session.settings.managed.map(root => root.path))
}

///|
/// Stable admission scope from real adopted Host/account and selected caller.
/// Observing or advancing a Run does not change this configuration identity.
pub fn NativeLocalHostConnection::authority_scope_cid(
  self : NativeLocalHostConnection,
  principal : String,
  connection : String,
  crypto : @crypto.Library,
  capture~ : NativeLocalJournalCapture? = None,
) -> Result[String, NativeLocalAdoptionIssue] {
  if capture is Some(owner) {
    guard owner.opening is JournalAcquired(host) &&
      physical_equal(host, self) &&
      physical_equal(owner.crypto, crypto) else {
      return Err(CustodyLost)
    }
    // The same entered Read already retains the immutable account/adoption
    // scope. It is DATA only: every role decision and physical/current fence
    // remains with its original caller, and a selected stale Read refuses.
    return owner.authority_scope_cid_in_original_read(principal, connection)
  }
  let material = match self.adopted_current_material() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  // Binding just checked the full current Host and admitted these originals.
  // This pure projection has no callback or I/O boundary requiring its
  // current port again; keep the existing canonical scope construction.
  let body = match
    @host.client_local_authority_scope_body(
      material.account,
      material.adoption_cid,
      principal,
      connection,
    ) {
    Ok(value) => value
    Err(issue) => return Err(local_current_material_issue(@host.Scope(issue)))
  }
  local_adoption_digest(crypto, body)
}

///|
/// The existing account Owner makes the decision after every binding check.
/// Adoption and a reference never grant a matching account permission.
pub fn NativeLocalHostConnection::authorize(
  self : NativeLocalHostConnection,
  request : @authorization.AccessTuple,
) -> Result[@authorization.AccountOutcome, NativeLocalAdoptionIssue] {
  native_timing_count(22)
  let material = match self.adopted_current_material() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  // Evaluate this tuple independently after the same full current admission.
  // No callback, I/O or write separates binding from the pure Account Owner.
  Ok(@authorization.evaluate_account(material.account, request))
}

///|
/// Select captured configuration DATA before journal finalization. This does
/// not observe current files or authorize protected work; journal staging
/// validates the original installation before acquiring its database.
pub fn NativeLocalAdoptionSession::selected_configuration(
  self : NativeLocalAdoptionSession,
  name : String,
) -> Result[Bytes, NativeLocalAdoptionIssue] {
  if self.closed || self.close_pending {
    return Err(Closed)
  }
  if self.read_cleanup is Some(issue) {
    return Err(issue)
  }
  if self.initial_signing_failure.val is Some(failure) {
    return Err(failure.issue())
  }
  for file in self.settings.files {
    if file.name == name {
      return Ok(file.body)
    }
  }
  Err(InvalidInput)
}
