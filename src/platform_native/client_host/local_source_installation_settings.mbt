///|
fn[T] read_source_setting(
  read : () -> T raise @local.InstalledSourceSettingsIssue,
) -> T raise NativeLocalOperatorSettingsIssue {
  read() catch {
    InvalidInstallation =>
      operator_settings_stop("InvalidLocalSourceInstallation")
    InvalidLimits => operator_settings_stop("InvalidLocalSourceLimits")
  }
}

///|
fn source_setting(
  object : @decode.ObjectView,
  name : String,
) -> @decode.Cursor raise NativeLocalOperatorSettingsIssue {
  read_source_setting(() => @local.installed_source_setting(object, name))
}

///|
fn source_object(
  object : @decode.ObjectView,
  name : String,
  keys : Array[String],
) -> @decode.ObjectView raise NativeLocalOperatorSettingsIssue {
  read_source_setting(() => @local.installed_source_object(object, name, keys))
}

///|
fn source_count(
  object : @decode.ObjectView,
  name : String,
) -> Int32 raise NativeLocalOperatorSettingsIssue {
  read_source_setting(() => @local.installed_source_count(object, name))
}

///|
fn source_bytes(
  object : @decode.ObjectView,
  name : String,
) -> Int64 raise NativeLocalOperatorSettingsIssue {
  read_source_setting(() => @local.installed_source_bytes(object, name))
}

///|
fn source_text(
  object : @decode.ObjectView,
  name : String,
) -> String raise NativeLocalOperatorSettingsIssue {
  read_source_setting(() => @local.installed_source_text(object, name))
}

///|
fn source_cid(
  object : @decode.ObjectView,
  name : String,
) -> String raise NativeLocalOperatorSettingsIssue {
  read_source_setting(() => @local.installed_source_cid(object, name))
}

///|
const NATIVE_LOCAL_SOURCE_CONFIGURATION_BYTES : Int32 = 65536

///|
fn local_source_installation_cursor(
  body : String,
  funding : ((Int64, Int64) -> Bool)?,
  operator_configuration : Bool,
  max_input_bytes : Int32,
) -> @decode.Cursor raise NativeLocalOperatorSettingsIssue {
  let root = native_local_operator_settings_object(
    funding,
    native_local_operator_settings_cursor(
      funding,
      body,
      max_input_bytes~,
      max_nodes=8192,
    ),
    if operator_configuration {
      ["version", "native", "state_dir", "account_config"]
    } else {
      ["version", "native"]
    },
    0,
    "InvalidLocalSourceInstallation",
  )
  if source_text(root, "version") != "actql-config/0.1" {
    operator_settings_stop("InvalidLocalSourceInstallation")
  }
  let native = native_local_operator_settings_object(
    funding,
    source_setting(root, "native"),
    if operator_configuration {
      ["check_environment", "local", "source"]
    } else {
      ["source"]
    },
    1,
    "InvalidLocalSourceInstallation",
  )
  source_setting(native, "source")
}

///|
// The resident Source omits a discriminator. An explicit kind must be known.
fn local_source_installation_kind(
  source : @decode.Cursor,
  funding : ((Int64, Int64) -> Bool)?,
) -> String? raise NativeLocalOperatorSettingsIssue {
  let invalid = "InvalidLocalDeclaredFileSourceInstallation"
  let count = @decode.object_length(source).unwrap_or_else(() => {
    operator_settings_stop(invalid)
  })
  // Inspect the discriminator on the original index with the same bound as
  // the resident Source's closed field list.
  if count > resident_source_installation_fields.length() {
    operator_settings_stop(invalid)
  }
  let fields = @shape.scale_collection_construction_extent(
    @decode.indexed_field_construction_extent(),
    count.to_int64(),
  ).unwrap_or_else(() => {
    operator_settings_stop("LocalCommandPreparationLayoutUnavailable")
  })
  let selection = operator_metadata_price(
    operator_metadata_units(
      fields.record_headers + 6L,
      fields.reference_slots + 10L,
      fields.scalar_words + 8L,
      0L,
    ),
  )
  fund_operator_settings(funding, 0L, selection)
  for index in 0..<count {
    if @decode.field_at(source, index) is Some(("kind", value)) {
      return Some(
        @decode.text(value).unwrap_or_else(() => operator_settings_stop(invalid)),
      )
    }
  }
  None
}

///|
// The operator-selected configuration retains declarations and a payload
// locator. The original Run Read still has to admit the Source and open it.
fn local_declared_file_source_installation(
  source : @decode.Cursor,
  funding : ((Int64, Int64) -> Bool)?,
) -> (@host.ClientProjectConnections, @host.ClientProjectCatalog, String) raise NativeLocalOperatorSettingsIssue {
  let invalid = "InvalidLocalDeclaredFileSourceInstallation"
  let selected = native_local_operator_settings_object(
    funding,
    source,
    ["kind", "connections", "catalog", "data_file"],
    2,
    invalid,
  )
  let connections_wire = source_text(selected, "connections")
  let catalog_wire = source_text(selected, "catalog")
  let data_file = source_text(selected, "data_file")
  guard @scalar.admit_utf8_length(data_file, 4096) is Ok(_) &&
    local_declared_file_source_path(data_file) else {
    operator_settings_stop("InvalidLocalSourceLocation")
  }
  guard @host.client_project_connections_admission_construction_inventory(
      connections_wire,
    )
    is Some(connections_cost) &&
    @host.client_project_catalog_admission_construction_inventory(catalog_wire)
    is Some(catalog_cost) &&
    @execution.compose_preparation_representation([
      connections_cost,
      catalog_cost,
      operator_metadata_units(5L, 9L, 2L, 0L),
    ])
    is Some(inventory) else {
    operator_settings_stop("LocalCommandPreparationLayoutUnavailable")
  }
  let prepared = operator_metadata_price(inventory)
  fund_operator_settings(funding, prepared, prepared)
  let connections = @host.admit_client_project_connections(connections_wire).unwrap_or_else(() => {
      operator_settings_stop(invalid)
    },
  )
  let catalog = @host.admit_client_project_catalog(catalog_wire).unwrap_or_else(() => {
      operator_settings_stop(invalid)
    },
  )
  (connections, catalog, data_file)
}

///|
fn local_declared_file_source_path(path : String) -> Bool {
  if !path.has_prefix("/") || path.length() < 2 {
    return false
  }
  let mut segment = 1
  for index in 1..<(path.length() + 1) {
    if index == path.length() || path[index] == '/' {
      let length = index - segment
      if length == 0 ||
        (length == 1 && path[segment] == '.') ||
        (length == 2 && path[segment] == '.' && path[segment + 1] == '.') {
        return false
      }
      segment = index + 1
    } else if path[index] == '\u{0000}' {
      return false
    }
  }
  true
}

///|
pub(all) struct NativeLocalResidentSourceBinding {
  source_ref : String
  source_contract_cid : String
  database_file : String
  memory_bytes : Int64
  database_schema : String
  table : String
  acquisition_planning : @native_engine.RegisteredNativeQueryPlanning?
}

///|
pub(all) struct NativeLocalSourceQueryAlias {
  name : String
  source_ref : String
  view_cid : String
  schema_cid : String
}

///|
pub(all) struct NativeLocalResidentSourceSettings {
  sources : Array[NativeLocalResidentSourceBinding]
  query_aliases : Array[NativeLocalSourceQueryAlias]
  source_engine : @native_engine.RegisteredNativeSourceEngine
  query_contract_body : String
  evidence_contract_body : String
  ledger : @resources.LedgerLimits
  compute : @native_engine.RegisteredNativeComputeSettings
}

///|
/// The selected file and exact bytes remain part of the Native adoption.
/// Neither the decoded settings nor the physical locator grants Source use.
pub(all) struct NativeLocalDeclaredFileSourceOriginal {
  name : String
  body : Bytes
  material : (
    @host.ClientProjectConnections,
    @host.ClientProjectCatalog,
    String,
  )
}

///|
pub fn NativeLocalDeclaredFileSourceOriginal::select(
  self : Self,
  file : String,
  body : Bytes,
) -> (@host.ClientProjectConnections, @host.ClientProjectCatalog, String)? {
  if file == self.name && body == self.body {
    Some(self.material)
  } else {
    None
  }
}

///|
pub(all) struct NativeLocalResidentSourceSettingsOriginal {
  binding : NativeLocalRuntimeSourceOriginal
  settings : NativeLocalResidentSourceSettings
}

///|
/// The adopted Source holds its original provider wire and the selected Site
/// name. These originals cannot open a file or issue a Site grant.
pub struct NativeLocalHttpsSiteSourceOriginal {
  name : String
  body : Bytes
  sites : Array[NativeLocalHttpsSiteSelection]
}

///|
pub struct NativeLocalHttpsSiteSelection {
  profile_wire : String
  profile_version : String?
  query_aliases : Array[NativeLocalSourceQueryAlias]
  connector_id : String?
  site_file : String
}

///|
/// Only the adoption decoder can construct an installation. The three
/// profile projections borrow the admitted document; resolving a profile
/// neither opens the Source nor grants access to it.
pub struct NativeLocalSourceInstallation {
  priv profile : NativeSourceInstallationProfile
}

///|
priv enum NativeSourceInstallationProfile {
  FileProfile(NativeLocalDeclaredFileSourceOriginal)
  SiteProfile(NativeLocalHttpsSiteSourceOriginal)
  EngineProfile(NativeLocalResidentSourceSettingsOriginal)
}

///|
pub fn NativeLocalSourceInstallation::registered_engine(
  self : Self,
) -> NativeLocalResidentSourceSettingsOriginal? {
  if self.profile is EngineProfile(engine) {
    Some(engine)
  } else {
    None
  }
}

///|
pub fn NativeLocalSourceInstallation::declared_file(
  self : Self,
) -> NativeLocalDeclaredFileSourceOriginal? {
  if self.profile is FileProfile(file) {
    Some(file)
  } else {
    None
  }
}

///|
fn NativeLocalSourceInstallation::from_file(
  file : NativeLocalDeclaredFileSourceOriginal,
) -> Self {
  { profile: FileProfile(file), }
}

///|
fn NativeLocalSourceInstallation::from_site(
  site : NativeLocalHttpsSiteSourceOriginal,
) -> Self {
  { profile: SiteProfile(site), }
}

///|
fn NativeLocalSourceInstallation::append_source_bindings(
  self : Self,
  bindings : Array[(String, String)],
) -> Unit {
  if self.profile is EngineProfile(installed) {
    for binding in installed.settings.sources {
      bindings.push((binding.source_ref, binding.source_contract_cid))
    }
  }
}

///|
#derive(Eq)
priv enum NativeLocalRowReadBinding {
  FileView(String, String, String, String)
  SiteView(String, String, String)
}

///|
/// Keep every selected Source original in its own entry. The entry owns only
/// the adopted data; physical capabilities are borrowed from the current Read.
pub struct NativeLocalInstalledSources {
  priv originals : Array[NativeLocalSourceInstallation]
  priv row_read_bindings : Map[String, NativeLocalRowReadBinding]?
}

///|
pub fn NativeLocalInstalledSources::empty() -> Self {
  { originals: [], row_read_bindings: None, }
}

///|
pub(all) enum NativeProjectDirectoryAccess {
  DirectoryNotRequired
  DirectoryAvailable
  DirectoryExcluded
}

///|
/// An external Source installation owns the namespace. A Project directory
/// can contribute declarations only while all the adopted Sources are files.
///
/// Unselected legacy projects may need a directory. A selected HTTP-only
/// inventory never opens one, even when other installations exclude File.
pub fn native_project_directory_access(
  installed : NativeLocalInstalledSources?,
  connections : @host.ClientProjectConnections?,
) -> NativeProjectDirectoryAccess {
  if connections is Some(selected) {
    let needs_directory = for index in 0..<selected.count() {
      if selected.at(index) is Some((_, "local", _)) {
        break true
      }
    } nobreak {
      false
    }
    if !needs_directory {
      return DirectoryNotRequired
    }
  }
  if installed is Some(sources) &&
    !sources.originals.all(source => source.profile is FileProfile(_)) {
    DirectoryExcluded
  } else {
    DirectoryAvailable
  }
}

///|
pub fn NativeLocalInstalledSources::configuration_originals(
  self : Self,
) -> Array[(String, Bytes)] {
  self.originals.map(source => source.original_configuration())
}

///|
pub fn NativeLocalInstalledSources::declared_file(
  self : Self,
) -> NativeLocalDeclaredFileSourceOriginal? {
  for source in self.originals {
    if source.profile is FileProfile(original) {
      return Some(original)
    }
  }
  None
}

///|
pub fn NativeLocalInstalledSources::https_site(
  self : Self,
) -> NativeLocalHttpsSiteSourceOriginal? {
  for source in self.originals {
    if source.profile is SiteProfile(original) {
      return Some(original)
    }
  }
  None
}

///|
pub fn NativeLocalInstalledSources::resident(
  self : Self,
) -> NativeLocalResidentSourceSettingsOriginal? {
  for source in self.originals {
    if source.profile is EngineProfile(original) {
      return Some(original)
    }
  }
  None
}

///|
pub fn NativeLocalInstalledSources::file_originals_current(
  self : Self,
  capture : NativeLocalJournalCapture,
  names : Array[String],
) -> Bool {
  self.originals.all(source => {
    match source.profile {
      FileProfile(original) =>
        names.contains(original.name) &&
        capture.declared_file_source_current(original)
      _ => true
    }
  })
}

///|
pub fn NativeLocalInstalledSources::configuration_file(
  self : Self,
  name : String,
) -> NativeLocalDeclaredFileSourceOriginal? {
  self.originals
  .iter()
  .filter_map(source => source.declared_file())
  .find_first(file => file.name == name)
}

///|
pub fn NativeLocalInstalledSources::catalog_aliases_visible(
  self : Self,
  visible : (String) -> Bool,
) -> Bool {
  self.originals.all(source => {
    match source.profile {
      EngineProfile(original) =>
        original.settings.query_aliases.all(entry => visible(entry.source_ref))
      _ => true
    }
  })
}

///|
fn NativeLocalInstalledSources::catalog_source_bindings(
  self : Self,
) -> Array[(String, String)] {
  let bindings = []
  for source in self.originals {
    source.append_source_bindings(bindings)
  }
  bindings
}

///|
pub fn LocalHostSettings::admit_source_originals(
  self : Self,
  configuration_name : String,
  read : (String) -> Bytes raise,
  funding? : (Int64, Int64) -> Bool,
  retained_read~ : NativeLocalRetainedProductOpening? = None,
) -> NativeLocalInstalledSources raise {
  let unavailable = retained_read.bind(opening => {
    opening.unavailable_source.map(source => source.0.name)
  })
  let originals = []
  let seen : Set[String] = Set([])
  for name in self.source_configurations {
    if seen.contains(name) {
      operator_settings_stop("LocalSourceOriginalNotSelected")
    }
    seen.insert(name)
    if unavailable == Some(name) &&
      self.source_file == Some(name) &&
      name != configuration_name {
      continue
    }
    let original = admit_native_local_source_original(
      name,
      read(name),
      operator_configuration=name == configuration_name,
      funding?,
    )
    if !original.site_file_is_selected(self.installation_files) ||
      (
        original.profile is SiteProfile(site) &&
        site.sites.any(selection => {
          self.source_configurations.contains(selection.site_file)
        })
      ) {
      operator_settings_stop("LocalSourceOriginalNotSelected")
    }
    originals.push(original)
  }
  let row_read_bindings = if unavailable is None &&
    !self.source_acquisition_answering_authorities.is_empty() {
    let map_price = operator_metadata_price(
      operator_metadata_units(1L, 2L, 2L, 0L),
    )
    fund_operator_settings(funding, map_price, map_price)
    let row_read_bindings = Map([])
    for original in originals {
      original.collect_row_read_bindings(row_read_bindings, funding)
    }
    for selection in self.source_acquisition_answering_authorities {
      let reference = selection.0
      let resident = originals.any(source => {
        source.profile is EngineProfile(original) &&
        original.settings.sources.any(binding => binding.source_ref == reference)
      })
      if !resident && !row_read_bindings.contains(reference) {
        operator_settings_stop(
          "InvalidLocalSourceAcquisitionAnsweringAuthority",
        )
      }
    }
    Some(row_read_bindings)
  } else {
    None
  }
  { originals, row_read_bindings, }
}

///|
/// Only adopted declarations may name a decision subject. The File scope
/// binds the data path and catalog. A Site alias selects a checked view
/// and its own installed Site document in the current settings manifest.
fn NativeLocalSourceInstallation::collect_row_read_bindings(
  self : Self,
  bindings : Map[String, NativeLocalRowReadBinding],
  funding : ((Int64, Int64) -> Bool)?,
) -> Unit raise NativeLocalOperatorSettingsIssue {
  let add = fn(
    reference : String,
    binding : NativeLocalRowReadBinding,
  ) -> Unit raise NativeLocalOperatorSettingsIssue {
    let price = operator_metadata_price(operator_metadata_units(2L, 8L, 1L, 0L))
    fund_operator_settings(funding, price, price)
    if bindings.get(reference) is Some(previous) && previous != binding {
      operator_settings_stop("InvalidLocalSourceAcquisitionAnsweringAuthority")
    }
    bindings[reference] = binding
  }
  if self.profile is SiteProfile(site) {
    for profile in site.sites {
      for entry in profile.query_aliases {
        add(
          entry.source_ref,
          SiteView(profile.site_file, entry.view_cid, entry.schema_cid),
        )
      }
    }
  } else if self.profile is FileProfile(file) {
    let (connections, catalog, data_file) = file.material
    let path_price = operator_metadata_price(
      operator_metadata_units(3L, 2L, 0L, data_file.length().to_int64() + 1L),
    )
    fund_operator_settings(funding, path_price, path_price)
    guard native_local_input_file_location("/", data_file)
      is Some((directory, name)) else {
      operator_settings_stop("LocalSourceOriginalNotSelected")
    }
    for index in 0..<catalog.count() {
      guard catalog.mock_source_at(connections, index)
        is Some((connection, provider, wire)) &&
        @rows.relation_public_projection_construction_inventory(wire)
        is Some(projection) else {
        operator_settings_stop("LocalSourceOriginalNotSelected")
      }
      let price = operator_metadata_price(projection)
      fund_operator_settings(funding, price, price)
      guard local_native_file_source_declaration(
          connection,
          provider,
          catalog.original_wire(),
          wire,
          data_file,
        )
        is Ok((_, declaration, _, scope)) else {
        operator_settings_stop("LocalSourceOriginalNotSelected")
      }
      for view in declaration.views {
        add(view.source_ref, FileView(directory, name, view.view_cid, scope))
      }
    }
  }
}

///|
fn NativeLocalSourceInstallation::original_configuration(
  self : Self,
) -> (String, Bytes) {
  match self.profile {
    FileProfile(file) => (file.name, file.body)
    SiteProfile(site) => (site.name, site.body)
    EngineProfile({ binding, .. }) => (binding.name, binding.body)
  }
}

///|
pub fn NativeLocalSourceInstallation::site_file_is_selected(
  self : Self,
  installation_files : Array[String],
) -> Bool {
  match self.profile {
    SiteProfile(source) =>
      source.sites.all(site => installation_files.contains(site.site_file))
    _ => true
  }
}

///|
fn NativeLocalSourceInstallation::uses_funded_site_inventory_file(
  self : Self,
) -> Bool {
  self.profile is SiteProfile(site) &&
  site.body.length() > NATIVE_LOCAL_SOURCE_CONFIGURATION_BYTES
}

///|
/// Decode the selected operator file for initial adoption.
pub fn admit_native_local_source_installation(
  name : String,
  text : String,
  operator_configuration~ : Bool = false,
  funding? : (Int64, Int64) -> Bool,
) -> NativeLocalSourceInstallation raise NativeLocalOperatorSettingsIssue {
  prepare_native_local_source_installation(
    name,
    text,
    None,
    funding,
    operator_configuration,
  )
}

///|
/// Decode the bytes retained by the selected Local Journal Read.
pub fn admit_native_local_source_original(
  name : String,
  body : Bytes,
  operator_configuration~ : Bool = false,
  funding? : (Int64, Int64) -> Bool,
) -> NativeLocalSourceInstallation raise NativeLocalOperatorSettingsIssue {
  if body.length() > NATIVE_LOCAL_SOURCE_CONFIGURATION_BYTES &&
    (funding is None || operator_configuration) {
    operator_settings_stop("LocalSourceConfigurationByteLimit")
  }
  let text_bytes = operator_metadata_price(
    operator_metadata_units(1L, 1L, 1L, body.length().to_int64()),
  )
  fund_operator_settings(funding, text_bytes, text_bytes)
  let text = @utf8.decode(body) catch {
    _ => operator_settings_stop("LocalInputNotAdmitted")
  }
  prepare_native_local_source_installation(
    name,
    text,
    Some(body),
    funding,
    operator_configuration,
  )
}

///|
fn prepare_native_local_source_installation(
  name : String,
  text : String,
  retained_body : Bytes?,
  funding : ((Int64, Int64) -> Bool)?,
  operator_configuration : Bool,
) -> NativeLocalSourceInstallation raise NativeLocalOperatorSettingsIssue {
  // A selected external inventory can use the bytes already measured and
  // funded by the original Read. Inline operator settings keep their bound.
  let max_input_bytes = match (retained_body, funding) {
    (Some(body), Some(_)) if !operator_configuration =>
      Int32::max(NATIVE_LOCAL_SOURCE_CONFIGURATION_BYTES, body.length())
    _ => NATIVE_LOCAL_SOURCE_CONFIGURATION_BYTES
  }
  let source = local_source_installation_cursor(
    text, funding, operator_configuration, max_input_bytes,
  )
  let kind = local_source_installation_kind(source, funding)
  if max_input_bytes > NATIVE_LOCAL_SOURCE_CONFIGURATION_BYTES &&
    !(kind is Some("https_site") &&
    @decode.lookup_original_field(source, "sites") is Some(_)) {
    operator_settings_stop("LocalSourceConfigurationByteLimit")
  }
  if operator_configuration &&
    kind != Some("declared_file") &&
    kind != Some("https_site") {
    operator_settings_stop("InvalidLocalDeclaredFileSourceInstallation")
  }
  let binding_cost = operator_metadata_price(
    operator_metadata_units(4L, 8L, 2L, 0L),
  )
  fund_operator_settings(funding, binding_cost, binding_cost)
  let body = retained_body.unwrap_or_else(() => @utf8.encode(text))
  match kind {
    Some("declared_file") =>
      return NativeLocalSourceInstallation::from_file({
        name,
        body,
        material: local_declared_file_source_installation(source, funding),
      })
    Some("https_site") =>
      return NativeLocalSourceInstallation::from_site({
        name,
        body,
        sites: native_https_site_selections(source, name, funding),
      })
    Some(_) =>
      operator_settings_stop("InvalidLocalDeclaredFileSourceInstallation")
    None => ()
  }
  let settings = local_resident_source_installation(source, body, funding)
  let primary = settings.sources[0]
  {
    profile: EngineProfile({
      binding: {
        name,
        body,
        source_ref: primary.source_ref,
        source_contract_cid: primary.source_contract_cid,
      },
      settings,
    }),
  }
}

///|
fn native_https_site_selections(
  source : @decode.Cursor,
  name : String,
  funding : ((Int64, Int64) -> Bool)?,
) -> Array[NativeLocalHttpsSiteSelection] raise NativeLocalOperatorSettingsIssue {
  let invalid = "InvalidLocalHttpsSiteSourceInstallation"
  match @decode.lookup_original_field(source, "sites") {
    None => [native_https_site_selection(source, name, funding, single=true)]
    Some(_) => {
      let fields = native_local_operator_settings_object(
        funding,
        source,
        ["kind", "sites"],
        2,
        invalid,
      )
      guard @decode.lookup(fields, "sites") is Some(sites) &&
        @decode.array_length(sites) is Some(count) &&
        count > 0 else {
        operator_settings_stop(invalid)
      }
      let slots = count.to_int64()
      let read = @shape.scale_collection_construction_extent(
        @decode.indexed_child_construction_extent(),
        slots,
      ).unwrap_or_else(() => {
        operator_settings_stop("LocalCommandPreparationLayoutUnavailable")
      })
      let retained = operator_metadata_price(
        operator_metadata_units(1L, slots, 0L, 0L),
      )
      let working = operator_metadata_price(
        operator_metadata_units(
          read.record_headers,
          read.reference_slots,
          read.scalar_words,
          0L,
        ),
      )
      fund_operator_settings(funding, retained, retained + working)
      let selected = Array(capacity=count)
      for index in 0..<count {
        guard @decode.element_at(sites, index) is Some(site) else {
          operator_settings_stop(invalid)
        }
        selected.push(native_https_site_selection(site, name, funding))
      }
      selected
    }
  }
}

///|
fn native_https_site_selection(
  source : @decode.Cursor,
  name : String,
  funding : ((Int64, Int64) -> Bool)?,
  single~ : Bool = false,
) -> NativeLocalHttpsSiteSelection raise NativeLocalOperatorSettingsIssue {
  let invalid = "InvalidLocalHttpsSiteSourceInstallation"
  let fields = if single {
    ["kind", "profile_wire", "site_file"]
  } else {
    ["profile_wire", "site_file"]
  }
  let selected = native_local_operator_settings_object(
    funding, source, fields, 2, invalid,
  )
  let profile_wire = source_text(selected, "profile_wire")
  let site_file = source_text(selected, "site_file")
  guard local_adoption_name(site_file) &&
    site_file != name &&
    site_file != "host.json" else {
    operator_settings_stop(invalid)
  }
  let (query_aliases, connector_id, profile_version) = native_https_site_profile_selection(
    profile_wire, funding,
  )
  { profile_wire, profile_version, query_aliases, connector_id, site_file, }
}

///|
fn native_https_site_profile_selection(
  profile : String,
  funding : ((Int64, Int64) -> Bool)?,
) -> (Array[NativeLocalSourceQueryAlias], String?, String?) raise NativeLocalOperatorSettingsIssue {
  let invalid = "InvalidLocalHttpsSiteSourceInstallation"
  let source = native_local_operator_settings_cursor(
    funding,
    profile,
    max_input_bytes=65536,
  )
  guard @decode.object_length(source) is Some(_) else {
    operator_settings_stop(invalid)
  }
  let profile_version = @decode.lookup_original_field(source, "version").bind(cursor => {
    match @decode.text(cursor) {
      Ok(version) => Some(version)
      Err(_) => None
    }
  })
  if profile_version is Some(version) {
    let bytes = 2L * version.length().to_int64()
    fund_operator_settings(funding, bytes, bytes)
  }
  let connector_id = match
    @decode.lookup_original_field(source, "connectorId") {
    Some(cursor) =>
      match @decode.text(cursor) {
        Ok(value) if !value.is_empty() => {
          let bytes = 2L * value.length().to_int64()
          fund_operator_settings(funding, bytes, bytes)
          Some(value)
        }
        _ => None
      }
    None => None
  }
  guard @decode.lookup_original_field(source, "queryAliases") is Some(aliases) else {
    return ([], connector_id, profile_version)
  }
  guard @decode.array_length(aliases) is Some(count) && count <= 1024 else {
    operator_settings_stop(invalid)
  }
  let entries = Array(capacity=count)
  let size = count.to_int64()
  let structure = operator_metadata_price(
    operator_metadata_units(size + 1L, 5L * size, 0L, 0L),
  )
  fund_operator_settings(funding, structure, structure)
  for index in 0..<count {
    guard @decode.element_at(aliases, index) is Some(entry) else {
      operator_settings_stop(invalid)
    }
    let fields = native_local_operator_settings_object(
      funding,
      entry,
      ["name", "sourceRef", "sourceViewContractCid", "schemaContractCid"],
      4,
      invalid,
    )
    let name = source_text(fields, "name")
    let source_ref = source_text(fields, "sourceRef")
    let view_cid = source_text(fields, "sourceViewContractCid")
    let schema_cid = source_text(fields, "schemaContractCid")
    let units = name.length().to_int64() +
      source_ref.length().to_int64() +
      view_cid.length().to_int64() +
      schema_cid.length().to_int64()
    fund_operator_settings(funding, 2L * units, 2L * units)
    entries.push({ name, source_ref, view_cid, schema_cid, })
  }
  (entries, connector_id, profile_version)
}

///|
fn local_resident_source_binding(
  source : @decode.ObjectView,
  source_engine : @native_engine.RegisteredNativeSourceEngine,
  body : Bytes,
  funding : ((Int64, Int64) -> Bool)?,
) -> NativeLocalResidentSourceBinding raise NativeLocalOperatorSettingsIssue {
  let source_ref = source_text(source, "source_ref")
  let source_contract_cid = source_cid(source, "source_contract_cid")
  let database_file = source_text(source, "database_file")
  if !local_adoption_name(database_file) {
    operator_settings_stop("InvalidLocalSourceLocation")
  }
  let database_schema = source_text(source, "schema")
  let table = source_text(source, "table")
  let memory_bytes = source_bytes(source, "memory_bytes")
  let acquisition_planning = @decode.lookup(source, "acquisition_planning").map(cursor => {
      local_resident_source_planning(cursor, body, source_engine, funding)
    },
  )
  {
    source_ref,
    source_contract_cid,
    database_file,
    memory_bytes,
    database_schema,
    table,
    acquisition_planning,
  }
}

///|
fn local_resident_source_planning(
  cursor : @decode.Cursor,
  body : Bytes,
  source_engine : @native_engine.RegisteredNativeSourceEngine,
  funding : ((Int64, Int64) -> Bool)?,
) -> @native_engine.RegisteredNativeQueryPlanning raise NativeLocalOperatorSettingsIssue {
  let invalid = "InvalidLocalResidentSourceAcquisitionPlanning"
  let geometry = @decode.observe_subtree_construction_geometry(cursor)
  let span = @decode.cursor_span(cursor)
  let bytes = (span.end_byte - span.start_byte).to_int64()
  let tree = @source.json_tree_retained_construction_extent(
    geometry.nodes,
    geometry.fields,
    geometry.objects,
    geometry.arrays,
    geometry.total_utf16,
    keep_spans=false,
  ).unwrap_or_else(() => operator_settings_stop(invalid))
  let nodes = geometry.nodes.to_int64()
  // The existing planner retains typed estimates and their diagnostic JSON.
  // Reserve the projection and typed records before decoding the original span.
  let retained = operator_metadata_price(
    operator_metadata_units(
      tree.record_headers + nodes + 1L,
      tree.reference_slots + 3L * nodes + 1L,
      tree.scalar_words + 2L * nodes,
      tree.owned_utf16_units,
    ),
  )
  let wire = operator_metadata_price(operator_metadata_units(2L, 2L, 0L, bytes))
  fund_operator_settings(funding, retained, retained + wire)
  let policy = @json.parse(@utf8.decode(body[span.start_byte:span.end_byte])) catch {
    _ => operator_settings_stop(invalid)
  }
  (source_engine.admit_query_planning)(policy).unwrap_or_else(() => {
    operator_settings_stop(invalid)
  })
}

///|
fn local_resident_source_query_aliases(
  source : @decode.ObjectView,
  sources : Array[NativeLocalResidentSourceBinding],
  funding : ((Int64, Int64) -> Bool)?,
) -> Array[NativeLocalSourceQueryAlias] raise NativeLocalOperatorSettingsIssue {
  match @decode.lookup(source, "query_aliases") {
    None => []
    Some(entries) => {
      let invalid = "InvalidLocalResidentSourceQueryAlias"
      guard @decode.array_length(entries) is Some(count) && count <= 1024 else {
        operator_settings_stop(invalid)
      }
      let width = count.to_int64()
      let bytes = operator_metadata_price(
        operator_metadata_units(width, 4L * width, width, 0L),
      )
      fund_operator_settings(funding, bytes, bytes)
      let views : Map[String, String] = Map([])
      for binding in sources {
        views[binding.source_ref] = binding.source_contract_cid
      }
      @decode.elements(entries)
      .unwrap_or_else(() => operator_settings_stop(invalid))
      .map(entry => {
        let selected_alias = @decode.closed_object(entry, [
          "name", "source_ref", "schema_contract_cid",
        ]).unwrap_or_else(() => operator_settings_stop(invalid))
        let source_ref = source_text(selected_alias, "source_ref")
        guard views.get(source_ref) is Some(view_cid) else {
          operator_settings_stop(invalid)
        }
        {
          name: source_text(selected_alias, "name"),
          source_ref,
          view_cid,
          schema_cid: source_cid(selected_alias, "schema_contract_cid"),
        }
      })
    }
  }
}

///|
let resident_source_installation_fields : Array[String] = [
  "source_ref", "source_contract_cid", "engine", "database_file", "memory_bytes",
  "schema", "table", "contracts", "ledger", "dispatch", "estimates", "search", "imports",
  "transfer_bytes", "execution_bytes", "additional_sources", "query_aliases", "acquisition_planning",
]

///|
fn local_resident_source_installation(
  source : @decode.Cursor,
  body : Bytes,
  funding : ((Int64, Int64) -> Bool)?,
) -> NativeLocalResidentSourceSettings raise NativeLocalOperatorSettingsIssue {
  let source = @decode.closed_object(
    source, resident_source_installation_fields,
  ).unwrap_or_else(() => {
    operator_settings_stop("InvalidLocalSourceInstallation")
  })
  let (engine_registration, engine_library) = source_registered_engine(source)
  guard @native_engine.installed_native_source_engine(engine_registration)
    is Some(source_engine) else {
    operator_settings_stop("InvalidLocalSourceInstallation")
  }
  let sources = [
    local_resident_source_binding(source, source_engine, body, funding),
  ]
  if @decode.lookup(source, "additional_sources") is Some(additional) {
    let count = @decode.array_length(additional).unwrap_or_else(() => {
      operator_settings_stop("InvalidLocalSourceInstallation")
    })
    let width = count.to_int64()
    if count > 0 {
      let bytes = operator_metadata_price(
        operator_metadata_units(width, 8L * width, width, 0L),
      )
      fund_operator_settings(funding, bytes, bytes)
    }
    let members = @decode.elements(additional).unwrap_or_else(() => {
      operator_settings_stop("InvalidLocalSourceInstallation")
    })
    for entry in members {
      let binding = @decode.closed_object(entry, [
        "source_ref", "source_contract_cid", "database_file", "memory_bytes", "schema",
        "table", "acquisition_planning",
      ]).unwrap_or_else(() => {
        operator_settings_stop("InvalidLocalSourceInstallation")
      })
      sources.push(
        local_resident_source_binding(binding, source_engine, body, funding),
      )
    }
  }
  let contracts = source_object(source, "contracts", ["query", "evidence"])
  let query_contract_body = source_text(contracts, "query")
  let evidence_contract_body = source_text(contracts, "evidence")
  let ledger = source_object(source, "ledger", [
    "planning_work", "attempts", "holdings", "transfer_bytes", "retained_bytes",
    "execution_bytes",
  ])
  let ledger : @resources.LedgerLimits = {
    planning_work: source_count(ledger, "planning_work"),
    attempts: source_count(ledger, "attempts"),
    holdings: source_count(ledger, "holdings"),
    transfer_bytes: source_bytes(ledger, "transfer_bytes"),
    retained_bytes: source_bytes(ledger, "retained_bytes"),
    execution_bytes: source_bytes(ledger, "execution_bytes"),
  }
  let compute = source_registered_compute_policy(
    source,
    engine_registration,
    engine_library,
    ledger.planning_work,
  )
  {
    sources,
    query_aliases: local_resident_source_query_aliases(source, sources, funding),
    source_engine,
    query_contract_body,
    evidence_contract_body,
    ledger,
    compute,
  }
}

///|
fn source_registered_engine(
  source : @decode.ObjectView,
) -> (String, String) raise NativeLocalOperatorSettingsIssue {
  let engine = source_object(source, "engine", ["registration", "library"])
  (source_text(engine, "registration"), source_text(engine, "library"))
}

///|
fn source_registered_compute_policy(
  source : @decode.ObjectView,
  registration : String,
  library : String,
  planning_work : Int32,
) -> @native_engine.RegisteredNativeComputeSettings raise NativeLocalOperatorSettingsIssue {
  read_source_setting(() => {
    @native_engine.read_registered_native_compute_settings(
      source, registration, library, planning_work,
    )
  })
}

///|
fn native_local_registered_compute_settings(
  original : @decode.Cursor,
) -> @native_engine.RegisteredNativeComputeSettings raise NativeLocalOperatorSettingsIssue {
  let fields = @decode.closed_object(original, [
    "engine", "dispatch", "estimates", "search", "imports", "transfer_bytes", "execution_bytes",
  ]).unwrap_or_else(() => {
    operator_settings_stop("InvalidLocalComputeInstallation")
  })
  let (registration, library) = source_registered_engine(fields)
  guard @native_engine.installed_compute_engine_capability(registration)
    is Some(_) else {
    operator_settings_stop("InvalidLocalComputeInstallation")
  }
  let policy = @local.client_local_preparation_initial_limits(
    @local.client_local_resource_policy(),
  ).unwrap_or_else(() => {
    operator_settings_stop("InvalidLocalComputeInstallation")
  })
  source_registered_compute_policy(
    fields,
    registration,
    library,
    policy.planning_work,
  )
}

///|
pub fn NativeLocalResidentSourceBinding::physical_source(
  self : Self,
  settings : NativeLocalResidentSourceSettings,
  physical : @resident.ResidentSourcePhysical,
  store_path : String,
  fragment_contract_body : String,
) -> @resident.ResidentSourceConfiguration {
  {
    source_ref: self.source_ref,
    source_contract_cid: self.source_contract_cid,
    physical,
    retained_output_root: None,
    database_path: store_path + "/" + self.database_file,
    memory_bytes: self.memory_bytes,
    database_schema: self.database_schema,
    table: self.table,
    query_contract_body: settings.query_contract_body,
    evidence_contract_body: settings.evidence_contract_body,
    fragment_contract_body,
    ledger: settings.ledger,
  }
}

///|
pub fn NativeLocalResidentSourceSettingsOriginal::engine_registration(
  self : Self,
) -> String {
  self.settings.source_engine.registration
}
