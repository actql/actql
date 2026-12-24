///|
fn source_setting(
  object : @decode.ObjectView,
  name : String,
) -> @decode.Cursor raise NativeLocalOperatorSettingsIssue {
  @decode.lookup(object, name).unwrap_or_else(() => {
    operator_settings_stop("InvalidLocalSourceInstallation")
  })
}

///|
fn source_object(
  object : @decode.ObjectView,
  name : String,
  keys : Array[String],
) -> @decode.ObjectView raise NativeLocalOperatorSettingsIssue {
  @decode.closed_object(source_setting(object, name), keys).unwrap_or_else(() => {
    operator_settings_stop("InvalidLocalSourceInstallation")
  })
}

///|
fn source_integer(
  object : @decode.ObjectView,
  name : String,
  maximum~ : Int64 = 2147483647L,
) -> Int64 raise NativeLocalOperatorSettingsIssue {
  guard @decode.safe_integer(source_setting(object, name)) is Ok(value) &&
    value >= 0L &&
    value <= maximum else {
    operator_settings_stop("InvalidLocalSourceLimits")
  }
  value
}

///|
fn source_count(
  object : @decode.ObjectView,
  name : String,
) -> Int32 raise NativeLocalOperatorSettingsIssue {
  source_integer(object, name).to_int()
}

///|
fn source_bytes(
  object : @decode.ObjectView,
  name : String,
) -> Int64 raise NativeLocalOperatorSettingsIssue {
  source_integer(object, name, maximum=536870912L)
}

///|
fn source_text(
  object : @decode.ObjectView,
  name : String,
) -> String raise NativeLocalOperatorSettingsIssue {
  guard @decode.text(source_setting(object, name)) is Ok(value) &&
    !value.is_empty() else {
    operator_settings_stop("InvalidLocalSourceInstallation")
  }
  value
}

///|
fn source_cid(
  object : @decode.ObjectView,
  name : String,
) -> String raise NativeLocalOperatorSettingsIssue {
  let value = source_text(object, name)
  if value.length() != 71 || !value.has_prefix("sha256:") {
    operator_settings_stop("InvalidLocalSourceInstallation")
  }
  for index in 7..<71 {
    let unit = value[index].to_int()
    if !((unit >= 48 && unit <= 57) || (unit >= 97 && unit <= 102)) {
      operator_settings_stop("InvalidLocalSourceInstallation")
    }
  }
  value
}

///|
fn source_value_limits(
  object : @decode.ObjectView,
) -> @execution.ValueLimits raise NativeLocalOperatorSettingsIssue {
  {
    max_nodes: source_count(object, "max_nodes"),
    max_text_bytes: source_count(object, "max_text_bytes"),
    max_depth: source_count(object, "max_depth"),
    max_work: source_count(object, "max_work"),
  }
}

///|
fn source_rates(
  cursor : @decode.Cursor,
) -> Array[@cost.WorkRate] raise NativeLocalOperatorSettingsIssue {
  guard @decode.elements(cursor) is Ok(elements) else {
    operator_settings_stop("InvalidLocalSourceInstallation")
  }
  elements.map(element => {
    let object = @decode.closed_object(element, [
      "work_slots", "fixed_ms", "per_row_ms", "per_wire_byte_ms", "per_pair_ms",
    ]).unwrap_or_else(() => {
      operator_settings_stop("InvalidLocalSourceInstallation")
    })
    guard @decode.elements(source_setting(object, "work_slots")) is Ok(slots) &&
      slots.length() <= 8 else {
      operator_settings_stop("InvalidLocalSourceInstallation")
    }
    let numbers : Array[Int32] = []
    for slot in slots {
      guard @decode.safe_integer(slot) is Ok(value) &&
        value >= 0L &&
        value < 8L &&
        !numbers.contains(value.to_int()) else {
        operator_settings_stop("InvalidLocalSourceInstallation")
      }
      numbers.push(value.to_int())
    }
    let coefficient = fn(
      name : String,
    ) -> Int64? raise NativeLocalOperatorSettingsIssue {
      match @decode.lookup(object, name) {
        None => None
        Some(value) if @decode.is_null(value) => None
        Some(_) => Some(source_integer(object, name, maximum=9007199254740991L))
      }
    }
    {
      work_slots: numbers,
      fixed_ms: coefficient("fixed_ms"),
      per_row_ms: coefficient("per_row_ms"),
      per_wire_byte_ms: coefficient("per_wire_byte_ms"),
      per_pair_ms: coefficient("per_pair_ms"),
    }
  })
}

///|
fn source_dispatch_limits(
  object : @decode.ObjectView,
) -> @dispatch.TaskDispatchLimits raise NativeLocalOperatorSettingsIssue {
  let capacity = source_object(object, "capacity", [
    "contract_cid", "max_rows", "max_value_bytes",
  ])
  let execution = source_object(object, "local_execution", [
    "rows", "max_work", "max_frames",
  ])
  let rows = source_object(execution, "rows", [
    "max_rows", "metadata_entries", "retained_entries", "operation_entries", "input_values",
    "output_values",
  ])
  let value_keys = ["max_nodes", "max_text_bytes", "max_depth", "max_work"]
  let guards = source_object(object, "guards", [
    "max_work", "max_bytes", "max_nodes", "max_depth",
  ])
  let query = source_object(object, "native_query", [
    "max_entries", "max_sql_bytes", "expressions",
  ])
  let expressions = source_object(query, "expressions", [
    "max_nodes", "max_work", "max_depth", "max_literal_nodes", "max_literal_text_bytes",
  ])
  let join = source_object(object, "join_validation", [
    "max_rows", "max_work", "max_entries",
  ])
  let native = source_object(object, "native", [
    "values", "demand", "physical", "retention", "metadata_work", "completion_entries",
    "completion_name_bytes",
  ])
  let wire_keys = ["max_work", "max_bytes", "max_nodes", "max_depth"]
  let values = source_object(native, "values", wire_keys)
  let demand = source_object(native, "demand", wire_keys)
  let physical = source_object(native, "physical", [
    "max_rows", "max_cells", "max_nodes", "max_text_bytes",
  ])
  let transport = source_object(object, "transport", [
    "max_bytes", "max_nodes", "max_rows", "max_text_bytes",
  ])
  {
    input_entries: source_count(object, "input_entries"),
    input_name_bytes: source_count(object, "input_name_bytes"),
    candidate_work: source_count(object, "candidate_work"),
    capacity: {
      contract_cid: source_cid(capacity, "contract_cid"),
      max_rows: source_count(capacity, "max_rows"),
      max_value_bytes: source_count(capacity, "max_value_bytes"),
      common_fragment: None,
    },
    local_execution: {
      rows: {
        max_rows: source_count(rows, "max_rows"),
        metadata_entries: source_count(rows, "metadata_entries"),
        retained_entries: source_count(rows, "retained_entries"),
        operation_entries: source_count(rows, "operation_entries"),
        input_values: source_value_limits(
          source_object(rows, "input_values", value_keys),
        ),
        output_values: source_value_limits(
          source_object(rows, "output_values", value_keys),
        ),
      },
      max_work: source_count(execution, "max_work"),
      max_frames: source_count(execution, "max_frames"),
    },
    guards: {
      max_work: source_count(guards, "max_work"),
      max_bytes: source_count(guards, "max_bytes"),
      max_nodes: source_count(guards, "max_nodes"),
      max_depth: source_count(guards, "max_depth"),
    },
    native_query: {
      max_entries: source_count(query, "max_entries"),
      max_sql_bytes: source_count(query, "max_sql_bytes"),
      expressions: {
        max_nodes: source_count(expressions, "max_nodes"),
        max_work: source_count(expressions, "max_work"),
        max_depth: source_count(expressions, "max_depth"),
        max_literal_nodes: source_count(expressions, "max_literal_nodes"),
        max_literal_text_bytes: source_count(
          expressions, "max_literal_text_bytes",
        ),
      },
    },
    join_validation: {
      max_rows: source_count(join, "max_rows"),
      max_work: source_count(join, "max_work"),
      max_entries: source_count(join, "max_entries"),
    },
    native: {
      values: {
        max_work: source_count(values, "max_work"),
        max_bytes: source_count(values, "max_bytes"),
        max_nodes: source_count(values, "max_nodes"),
        max_depth: source_count(values, "max_depth"),
      },
      demand: {
        max_work: source_count(demand, "max_work"),
        max_bytes: source_count(demand, "max_bytes"),
        max_nodes: source_count(demand, "max_nodes"),
        max_depth: source_count(demand, "max_depth"),
      },
      physical: {
        max_rows: source_count(physical, "max_rows"),
        max_cells: source_count(physical, "max_cells"),
        max_nodes: source_count(physical, "max_nodes"),
        max_text_bytes: source_count(physical, "max_text_bytes"),
      },
      retention: source_value_limits(
        source_object(native, "retention", value_keys),
      ),
      metadata_work: source_count(native, "metadata_work"),
      completion_entries: source_count(native, "completion_entries"),
      completion_name_bytes: source_count(native, "completion_name_bytes"),
    },
    transport: {
      max_bytes: source_count(transport, "max_bytes"),
      max_nodes: source_count(transport, "max_nodes"),
      max_rows: source_count(transport, "max_rows"),
      max_text_bytes: source_count(transport, "max_text_bytes"),
    },
  }
}

///|
fn local_source_installation_cursor(
  body : String,
  funding : ((Int64, Int64) -> Bool)?,
  operator_configuration : Bool,
) -> @decode.Cursor raise NativeLocalOperatorSettingsIssue {
  let root = native_local_operator_settings_object(
    funding,
    native_local_operator_settings_cursor(
      funding,
      body,
      max_input_bytes=65536,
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
  acquisition_planning : @local.InstalledDuckDBPlanning?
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
  engine_registration : String
  engine_library : String
  query_contract_body : String
  evidence_contract_body : String
  fragment_contract_body : String
  installed_contracts : @local.ClientInstalledSequenceContracts
  values_body : String
  ledger : @resources.LedgerLimits
  dispatch : @dispatch.TaskDispatchLimits
  estimates : Array[@dispatch.DispatchEstimateProfile]
  search : @strategy.SearchLimits
  imports : @source_native.NativeComputeImportLimits
  transfer_bytes : Int64
  execution_bytes : Int64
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
  additional : Array[(String, String)]
  settings : NativeLocalResidentSourceSettings
}

///|
fn NativeLocalResidentSourceSettingsOriginal::with_compute_contracts(
  self : Self,
  product : @local.ClientInstalledSequenceContracts,
) -> Self {
  let original = self.settings
  let contracts = @local.installed_source_compute_contracts(
    original.installed_contracts,
    product,
  )
  let (values, fragment, _) = @local.installed_sequence_bodies(contracts)
  guard fragment is Some(fragment) else { return self }
  {
    ..self,
    settings: {
      ..original,
      installed_contracts: contracts,
      values_body: values,
      fragment_contract_body: fragment,
    },
  }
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
pub(all) enum NativeLocalSourceInstallation {
  DeclaredFile(NativeLocalDeclaredFileSourceOriginal)
  Resident(NativeLocalResidentSourceSettingsOriginal)
  HttpsSite(NativeLocalHttpsSiteSourceOriginal)
}

///|
/// Keep every selected Source original in its own entry. The entry owns only
/// the adopted data; physical capabilities are borrowed from the current Read.
pub struct NativeLocalInstalledSources {
  priv originals : Array[NativeLocalSourceInstallation]
}

///|
pub fn NativeLocalInstalledSources::empty() -> Self {
  { originals: [], }
}

///|
/// An external Source installation owns the namespace. A Project directory
/// can contribute declarations only while all the adopted Sources are files.
pub fn NativeLocalInstalledSources::allows_project_directory(
  self : Self,
) -> Bool {
  self.originals.all(source => source is DeclaredFile(_))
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
    if source is DeclaredFile(original) {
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
    if source is HttpsSite(original) {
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
    if source is Resident(original) {
      return Some(original)
    }
  }
  None
}

///|
fn NativeLocalInstalledSources::catalog_source_bindings(
  self : Self,
) -> Array[(String, String)] {
  let bindings = []
  for source in self.originals {
    if source is Resident(original) {
      let binding = original.binding
      bindings.push((binding.source_ref, binding.source_contract_cid))
      bindings.append(original.additional)
    }
  }
  bindings
}

///|
pub fn LocalHostSettings::admit_source_originals(
  self : Self,
  configuration_name : String,
  read : (String) -> Bytes raise,
  funding? : (Int64, Int64) -> Bool,
) -> NativeLocalInstalledSources raise {
  let originals = []
  let seen : Set[String] = Set([])
  for name in self.source_configurations {
    if seen.contains(name) {
      operator_settings_stop("LocalSourceOriginalNotSelected")
    }
    seen.insert(name)
    let original = admit_native_local_source_original(
      name,
      read(name),
      operator_configuration=name == configuration_name,
      funding?,
    )
    if !original.site_file_is_selected(self.installation_files) ||
      (
        original is HttpsSite(site) &&
        site.sites.any(selection => {
          self.source_configurations.contains(selection.site_file)
        })
      ) {
      operator_settings_stop("LocalSourceOriginalNotSelected")
    }
    originals.push(original)
  }
  { originals, }
}

///|
fn NativeLocalSourceInstallation::original_configuration(
  self : Self,
) -> (String, Bytes) {
  match self {
    DeclaredFile(file) => (file.name, file.body)
    Resident(resident) => (resident.binding.name, resident.binding.body)
    HttpsSite(site) => (site.name, site.body)
  }
}

///|
pub fn NativeLocalSourceInstallation::site_file_is_selected(
  self : Self,
  installation_files : Array[String],
) -> Bool {
  match self {
    HttpsSite(source) =>
      source.sites.all(site => installation_files.contains(site.site_file))
    _ => true
  }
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
  if body.length() > 65536 {
    operator_settings_stop("LocalInputNotAdmitted")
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
  let source = local_source_installation_cursor(
    text, funding, operator_configuration,
  )
  let kind = local_source_installation_kind(source, funding)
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
      return DeclaredFile({
        name,
        body,
        material: local_declared_file_source_installation(source, funding),
      })
    Some("https_site") =>
      return HttpsSite({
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
  let width = (settings.sources.length() - 1).to_int64()
  if width > 0L {
    let extra_cost = operator_metadata_price(
      operator_metadata_units(width, 3L * width, 0L, 0L),
    )
    fund_operator_settings(funding, extra_cost, extra_cost)
  }
  let additional = []
  for index in 1..<settings.sources.length() {
    let source_settings = settings.sources[index]
    additional.push(
      (source_settings.source_ref, source_settings.source_contract_cid),
    )
  }
  Resident({
    binding: {
      name,
      body,
      source_ref: primary.source_ref,
      source_contract_cid: primary.source_contract_cid,
    },
    additional,
    settings,
  })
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
      local_resident_duckdb_planning(cursor, body, funding)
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
fn local_resident_duckdb_planning(
  cursor : @decode.Cursor,
  body : Bytes,
  funding : ((Int64, Int64) -> Bool)?,
) -> @local.InstalledDuckDBPlanning raise NativeLocalOperatorSettingsIssue {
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
      tree.record_headers + nodes,
      tree.reference_slots + 3L * nodes,
      tree.scalar_words + 2L * nodes,
      tree.owned_utf16_units,
    ),
  )
  let wire = operator_metadata_price(operator_metadata_units(2L, 2L, 0L, bytes))
  fund_operator_settings(funding, retained, retained + wire)
  let policy = @json.parse(@utf8.decode(body[span.start_byte:span.end_byte])) catch {
    _ => operator_settings_stop(invalid)
  }
  @local.check_installed_duckdb_planning(policy).unwrap_or_else(() => {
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
    is Some(_) else {
    operator_settings_stop("InvalidLocalSourceInstallation")
  }
  let sources = [local_resident_source_binding(source, body, funding)]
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
      sources.push(local_resident_source_binding(binding, body, funding))
    }
  }
  let contracts = source_object(source, "contracts", [
    "query", "evidence", "fragment", "registry", "values",
  ])
  let query_contract_body = source_text(contracts, "query")
  let evidence_contract_body = source_text(contracts, "evidence")
  let fragment_contract_body = source_text(contracts, "fragment")
  let registry = source_text(contracts, "registry")
  let values_body = source_text(contracts, "values")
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
  let installed_contracts = @local.prepare_installed_sequence_contracts(
    registry,
    values_body,
    Some(fragment_contract_body),
    None,
  ).unwrap_or_else(() => {
    operator_settings_stop("InvalidLocalSourceInstalledContracts")
  })
  {
    sources,
    query_aliases: local_resident_source_query_aliases(source, sources, funding),
    engine_registration,
    engine_library,
    query_contract_body,
    evidence_contract_body,
    fragment_contract_body,
    installed_contracts,
    values_body,
    ledger,
    dispatch: compute.dispatch,
    estimates: compute.estimates,
    search: compute.search,
    imports: compute.imports,
    transfer_bytes: compute.transfer_bytes,
    execution_bytes: compute.execution_bytes,
  }
}

///|
priv struct NativeLocalRegisteredComputeSettings {
  engine_registration : String
  engine_library : String
  dispatch : @dispatch.TaskDispatchLimits
  estimates : Array[@dispatch.DispatchEstimateProfile]
  search : @strategy.SearchLimits
  imports : @source_native.NativeComputeImportLimits
  transfer_bytes : Int64
  execution_bytes : Int64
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
  engine_registration : String,
  engine_library : String,
  planning_work : Int32,
) -> NativeLocalRegisteredComputeSettings raise NativeLocalOperatorSettingsIssue {
  let dispatch = source_dispatch_limits(
    source_object(source, "dispatch", [
      "input_entries", "input_name_bytes", "candidate_work", "capacity", "local_execution",
      "guards", "native_query", "join_validation", "native", "transport",
    ]),
  )
  let profiles = @decode.elements(source_setting(source, "estimates")).unwrap_or_else(() => {
      operator_settings_stop("InvalidLocalSourceInstallation")
    },
  )
  let estimates = profiles.map(local_source_dispatch_estimate)
  let search = source_object(source, "search", [
    "max_offers", "max_strategies", "max_work", "max_revisions",
  ])
  let defaults = @strategy.SearchLimits::from_planning_work(planning_work)
  let limit = (field, fallback) => {
    match @decode.field(search, field) {
      Missing | ExplicitNull => fallback
      Present(_) => source_count(search, field)
    }
  }
  let search : @strategy.SearchLimits = {
    max_offers: limit("max_offers", defaults.max_offers),
    max_strategies: limit("max_strategies", defaults.max_strategies),
    max_work: limit("max_work", defaults.max_work),
    max_revisions: limit("max_revisions", defaults.max_revisions),
  }
  let imports = source_object(source, "imports", [
    "max_rows", "max_cells", "max_parameters", "max_sql_bytes", "max_batch_rows",
  ])
  let imports : @source_native.NativeComputeImportLimits = {
    max_rows: source_count(imports, "max_rows"),
    max_cells: source_count(imports, "max_cells"),
    max_parameters: source_count(imports, "max_parameters"),
    max_sql_bytes: source_count(imports, "max_sql_bytes"),
    max_batch_rows: source_count(imports, "max_batch_rows"),
  }
  let transfer_bytes = source_bytes(source, "transfer_bytes")
  let execution_bytes = source_bytes(source, "execution_bytes")
  {
    engine_registration,
    engine_library,
    dispatch,
    estimates,
    search,
    imports,
    transfer_bytes,
    execution_bytes,
  }
}

///|
fn native_local_registered_compute_settings(
  original : @decode.Cursor,
) -> NativeLocalRegisteredComputeSettings raise NativeLocalOperatorSettingsIssue {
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
fn local_source_dispatch_estimate(
  profile : @decode.Cursor,
) -> @dispatch.DispatchEstimateProfile raise NativeLocalOperatorSettingsIssue {
  let profile = @decode.closed_object(profile, [
    "local_rates", "native_rates", "native_capacity", "output_rows_per_mille",
  ]).unwrap_or_else(() => {
    operator_settings_stop("InvalidLocalSourceInstallation")
  })
  let capacity = source_object(profile, "native_capacity", [
    "transfer_bytes", "retained_bytes", "execution_bytes",
  ])
  let output_rows_per_mille = match
    @decode.lookup(profile, "output_rows_per_mille") {
    None => None
    Some(value) if @decode.is_null(value) => None
    Some(_) =>
      Some(
        source_integer(profile, "output_rows_per_mille", maximum=1000L).to_int(),
      )
  }
  {
    local_rates: source_rates(source_setting(profile, "local_rates")),
    native_rates: source_rates(source_setting(profile, "native_rates")),
    native_capacity: {
      transfer_bytes: source_bytes(capacity, "transfer_bytes"),
      retained_bytes: source_bytes(capacity, "retained_bytes"),
      execution_bytes: source_bytes(capacity, "execution_bytes"),
    },
    output_rows_per_mille,
  }
}

///|
pub fn NativeLocalResidentSourceBinding::physical_source(
  self : Self,
  settings : NativeLocalResidentSourceSettings,
  physical : @resident.ResidentSourcePhysical,
  store_path : String,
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
    fragment_contract_body: settings.fragment_contract_body,
    ledger: settings.ledger,
  }
}

///|
pub fn NativeLocalResidentSourceSettings::physical_configuration(
  self : Self,
  source : @resident.ResidentSourceConfiguration,
) -> @resident.ResidentSourceComputeConfiguration {
  {
    source,
    installed_contracts: self.installed_contracts,
    values_body: self.values_body,
    dispatch: self.dispatch,
    estimates: self.estimates,
    search: self.search,
    imports: self.imports,
    transfer_bytes: self.transfer_bytes,
    execution_bytes: self.execution_bytes,
    retained: None,
  }
}

///|
/// Build the selected installation's physical Source ports on the Host.
fn NativeLocalResidentSourceSettingsOriginal::native_bindings(
  self : Self,
  root : String,
) -> Result[
  (
    @resident.ResidentSourceComputeConfiguration,
    Array[@resident.ResidentSourceConfiguration],
  ),
  Unit,
] {
  let settings = self.settings
  guard @native_engine.installed_native_source_engine(
      settings.engine_registration,
    )
    is Some(load) &&
    load(settings.engine_library) is Some(physical) else {
    return Err(())
  }
  let sources = settings.sources.map(source => {
    source.physical_source(settings, physical, root)
  })
  Ok((settings.physical_configuration(sources[0]), sources))
}

///|
pub fn NativeLocalResidentSourceSettingsOriginal::engine_registration(
  self : Self,
) -> String {
  self.settings.engine_registration
}

///|
/// Bind each installation to the captured operator file and the same physical
/// reader. The original Run checks that custody before starting acquisition.
pub fn NativeLocalResidentSourceSettingsOriginal::cooperative_bindings(
  self : Self,
  root : String,
  read : @resident.ResidentCooperativeSourceRead,
) -> Result[
  (
    @resident.ResidentSourceComputeConfiguration,
    Array[NativeLocalCooperativeResidentSourceInstallation],
  ),
  NativeClientSourceWorkIssue,
] {
  let settings = self.settings
  let physical = @resident.Cooperative(read)
  let bindings = []
  for source_settings in settings.sources {
    let source = source_settings.physical_source(settings, physical, root)
    match
      bind_cooperative_resident_source_installation(
        {
          ..self.binding,
          source_ref: source_settings.source_ref,
          source_contract_cid: source_settings.source_contract_cid,
        },
        source,
      ) {
      Ok(binding) => bindings.push(binding)
      Err(issue) => return Err(issue)
    }
  }
  guard bindings.get(0) is Some(first) else { return Err(Configuration) }
  Ok((settings.physical_configuration(first.source), bindings))
}
