///|
// Borrow the actual current whole-package observation. This is neither an
// authority nor another adoption Owner; the Host retains its original files.
priv struct NativeLocalRuntimeBinding {
  current : NativeLocalPackagedRuntime
  installed_assets : (
    @host.ClientLocalProductAssets,
    @local.ClientInstalledSequenceContracts,
  )
  files : Array[NativeLocalSelectedFile]
  pair : @host.ClientNativeLocalScalarRuntimePair?
  principal : String
  connection : String
  scope : String
}

///|
fn local_runtime_original_assets(
  environment : Bytes,
  run : Bytes,
) -> Result[@host.ClientLocalProductAssets, NativeClientRunJournalIssue] {
  let source = match
    @source.parse_json_bytes_preserving(run, {
      max_input_bytes: 65536,
      max_nodes: 8192,
      max_depth: 64,
    }) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  let cursor = match
    @decode.admit(source, {
      max_nodes: 8192,
      max_depth: 64,
      max_string_bytes: 65536,
      max_total_string_bytes: 65536,
    }) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  try {
    let root = read_policy_decoded(
      @decode.closed_object(cursor, ["native", "version"]),
    )
    if read_policy_text(root, "version", 32) != "actql-config/0.1" {
      return Err(CustodyLost)
    }
    let native = read_policy_decoded(
      @decode.closed_object(read_policy_field(root, "native"), ["run"]),
    )
    let fields = read_policy_decoded(
      @decode.closed_object(
        read_policy_field(native, "run"),
        @host.client_local_run_installation_fields(),
      ),
    )
    let values = read_policy_decoded(
      @decode.closed_object(
        read_policy_field(fields, "source_free"),
        @host.client_local_run_source_free_fields(),
      ),
    )
    let environment = @utf8.decode(environment) catch {
      _ => return Err(CustodyLost)
    }
    Ok({
      environment,
      registry: read_policy_text(values, "registry", 65536),
      values: read_policy_text(values, "values", 65536),
      fragment: read_policy_text(values, "fragment", 65536),
      ordered: Some(read_policy_text(values, "ordered", 65536)),
      result_policy: read_policy_text(values, "result_policy_wire", 8192),
    })
  } catch {
    LocalReadPolicyStop(_) => Err(CustodyLost)
  }
}

///|
priv enum NativeLocalRuntimeModelProjection {
  PreserveModels
  RequireEmptyPackagedModels
  SelectConfiguredModels(Array[String])
}

///|
// Checking data added by an explicitly adopted Model installation is separate
// from the packaged runtime's default declarations. An empty packaged
// inventory allows declarations for the bounded selected Providers.
// The original checking, Model admission and dispatch owners still validate
// the complete selected declaration and its installed profile.
fn local_runtime_model_environment_context(
  body : @canonical.CanonicalValue,
  projection : NativeLocalRuntimeModelProjection,
) -> @canonical.CanonicalValue? {
  if projection is PreserveModels {
    return Some(body)
  }
  guard @canonical.object_field(body, "model_task_contracts")
    is Some(@canonical.Array(tasks)) else {
    return None
  }
  match projection {
    RequireEmptyPackagedModels =>
      if @canonical.array_count(tasks) != 0 {
        return None
      }
    SelectConfiguredModels(providers) =>
      for index in 0..<@canonical.array_count(tasks) {
        guard @canonical.array_at(tasks, index) is Some(task) &&
          @canonical.object_field(task, "connector_id")
          is Some(@canonical.String(connector)) &&
          providers.contains(connector) else {
          return None
        }
      }
    PreserveModels => ()
  }
  @canonical.object_without_field(body, "model_task_contracts")
}

///|
let local_runtime_environment_max_bytes = 65536

///|
let local_runtime_environment_max_nodes = 8192

///|
let local_runtime_environment_max_depth = 64

///|
// Compare the admitted checking data without replacing the packaged runtime.
// The established capacity policy and the scoped Model projection are checked
// separately. The remaining original Environment members stay identical.
fn local_runtime_capacity_environment_original(
  wire : String,
  model~ : NativeLocalRuntimeModelProjection = PreserveModels,
  selected_calendar~ : Bool = false,
  expected_cid~ : String? = None,
  preserve_capacity~ : Bool = false,
  funded_source~ : Bool = false,
) -> @canonical.CanonicalValue? {
  if !funded_source && wire.length() > local_runtime_environment_max_bytes {
    return None
  }
  let bytes = @utf8.encode(wire)
  let limit = if funded_source {
    Int32::max(local_runtime_environment_max_bytes, bytes.length())
  } else {
    local_runtime_environment_max_bytes
  }
  let source = match
    @source.parse_json_bytes_preserving(bytes, {
      max_input_bytes: limit,
      max_nodes: local_runtime_environment_max_nodes,
      max_depth: local_runtime_environment_max_depth,
    }) {
    Ok(value) => value
    Err(_) => return None
  }
  try {
    let value = @canonical.from_source(source, 8192, 64, limit)
    guard @canonical.object_field(value, "evidence_bundle_cid")
      is Some(@canonical.String(identity)) &&
      (expected_cid is None || expected_cid == Some(identity)) &&
      @canonical.object_without_field(value, "evidence_bundle_cid")
      is Some(body) &&
      @canonical.cid_value(body, limit, 8192, 64) == identity &&
      @canonical.object_field(body, "host_policy_profile") is Some(profile) &&
      @canonical.object_field(profile, "capacity") is Some(capacity) &&
      @canonical.object_without_field(profile, "capacity") is Some(other_policy) else {
      return None
    }
    // The adopted Project selects and pins this table under the original Read.
    // The packaged runtime still owns every other checking policy field.
    let other_policy = if selected_calendar {
      match @canonical.object_without_field(other_policy, "calendar") {
        Some(policy) => policy
        None => return None
      }
    } else {
      other_policy
    }
    let capacity_wire = @canonical.stringify_value(capacity, 65536, 8192, 64)
    let capacity_cid = @canonical.cid_value(capacity, 65536, 8192, 64)
    guard @capacity_policy.admit(@utf8.encode(capacity_wire), capacity_cid, {
        max_bytes: 65536,
        max_nodes: 8192,
        max_depth: 64,
      })
      is Ok(_) &&
      local_runtime_model_environment_context(body, model) is Some(body) &&
      @canonical.object_with_replaced_fields(body, [
        (
          "host_policy_profile",
          if preserve_capacity {
            profile
          } else {
            other_policy
          },
        ),
      ])
      is Some(context) else {
      return None
    }
    Some(context)
  } catch {
    _ => None
  }
}

///|
// The prior admission authenticates the complete bytes, including all
// members and the evidence CID. The current Read still owns selection.
fn local_runtime_check_environment_is_original(
  wire : @environment.WireEnvironment,
  file : NativeLocalSelectedFile,
) -> Bool {
  let (bytes, _, _) = @environment.emission_geometry(wire)
  !file.unavailable &&
  bytes == file.body.length() &&
  bytes.to_int64() == file.generation.size &&
  @environment.original_content_cid(wire) == file.content_cid
}

///|
fn local_runtime_checked_capacity_matches(
  wire : @environment.WireEnvironment,
  requested : Json,
) -> Bool {
  guard @environment.read_capacity(wire, {
      max_bytes: 4096,
      max_nodes: 64,
      max_depth: 4,
    })
    is Ok(capacity) else {
    return false
  }
  try {
    let proposed = @canonical.from_json(requested, 64, 4, 4096)
    @capacity_policy.cid(@environment.capacity_policy(capacity)) ==
    @canonical.cid_value(proposed, 4096, 64, 4)
  } catch {
    _ => false
  }
}

///|
// The SDK can select the adopted capacity data by exact identity. Its
// caller-supplied policy cannot override the current Operator original.
fn local_runtime_selected_capacity_matches(
  wire : String,
  requested : Json,
) -> Bool {
  try {
    guard @json.parse(wire) is Object(environment) &&
      environment.get("host_policy_profile") is Some(Object(profile)) &&
      profile.get("capacity") is Some(capacity) else {
      return false
    }
    local_runtime_canonical_capacity_matches(
      @canonical.from_json(capacity, 64, 4, 4096),
      requested,
    )
  } catch {
    _ => false
  }
}

///|
fn local_runtime_canonical_capacity_matches(
  selected : @canonical.CanonicalValue,
  requested : Json,
) -> Bool {
  try {
    let proposed = @canonical.from_json(requested, 64, 4, 4096)
    @canonical.cid_value(selected, 4096, 64, 4) ==
    @canonical.cid_value(proposed, 4096, 64, 4)
  } catch {
    _ => false
  }
}

///|
fn fund_local_runtime_capacity_match(
  operations : NativeClientJournalOperationAccess,
) -> Bool {
  // The selected capacity component and the caller's requested policy
  // can coexist. Both keep the existing 4 KiB, 64 node, depth 4 bound.
  fund_local_runtime_environment_comparison(
    4096,
    4096,
    64,
    4,
    4096,
    operations,
    canonical_copies=2L,
  )
}

///|
fn local_runtime_capacity_environment_context(
  wire : String,
  model~ : NativeLocalRuntimeModelProjection = PreserveModels,
  selected_calendar~ : Bool = false,
) -> String? {
  guard local_runtime_capacity_environment_original(
      wire,
      model~,
      selected_calendar~,
    )
    is Some(context) else {
    return None
  }
  Some(@canonical.stringify_value(context, 65536, 8192, 64)) catch {
    _ => None
  }
}

///|
fn local_runtime_capacity_environment_compatible(
  original : String,
  installed : String,
  selected_calendar~ : Bool = false,
) -> Bool {
  match
    (
      local_runtime_capacity_environment_context(original, selected_calendar~),
      local_runtime_capacity_environment_context(installed),
    ) {
    (Some(original), Some(installed)) => original == installed
    _ => false
  }
}

///|
// The comparisons are sequential. The first normalized context String
// overlaps the second parse/writer, while the trees and writer scratch do
// not escape either side. The original Environment bodies stay borrowed.
fn fund_local_runtime_configured_environment(
  original : String,
  installed : String,
  operations : NativeClientJournalOperationAccess,
  source~ : Bool = false,
) -> Bool {
  let text = Int32::max(original.length(), installed.length())
  if text < 1 {
    return false
  }
  // Measure the complete authored inventory before parsing either original.
  // Individual declarations and the packaged policy keep their own bounds.
  let limit = if source {
    guard @scalar.utf8_length_within(original, 2147483518) is Some(left) &&
      @scalar.utf8_length_within(installed, 2147483518) is Some(right) else {
      return false
    }
    Int32::max(local_runtime_environment_max_bytes, Int32::max(left, right))
  } else {
    if text > local_runtime_environment_max_bytes {
      return false
    }
    local_runtime_environment_max_bytes
  }
  let bytes = Int64::min(limit.to_int64(), 3L * text.to_int64()).to_int()
  let nodes = Int32::min(local_runtime_environment_max_nodes, bytes)
  let depth = Int32::min(local_runtime_environment_max_depth, nodes)
  fund_local_runtime_environment_comparison(
    bytes,
    limit,
    nodes,
    depth,
    text,
    operations,
    source~,
  )
}

///|
fn fund_local_runtime_environment_comparison(
  bytes : Int32,
  limit : Int32,
  nodes : Int32,
  depth : Int32,
  text : Int32,
  operations : NativeClientJournalOperationAccess,
  source~ : Bool = false,
  canonical_copies~ : Int64 = if source { 2L } else { 1L },
  retained_members? : @execution.PreparationRepresentationUnits,
) -> Bool {
  let source_index_nodes = if source { nodes.to_int64() } else { 0L }
  guard @model.portable_model_http_configuration_construction_extent(
      bytes,
      limit,
      nodes,
      depth,
      normalize_keys=true,
    )
    is Some(parser) &&
    @canonical.source_conversion_construction_extent(
      nodes, nodes, nodes, nodes, depth, text,
    )
    is Some(canonical) &&
    @encode.text_writer_construction_inventory(limit, nodes, depth)
    is Some(writer) &&
    @execution.compose_preparation_representation([
      parser,
      {
        record_headers: canonical_copies * canonical.retained.record_headers +
        canonical.scratch.record_headers,
        reference_slots: canonical_copies * canonical.retained.reference_slots +
        canonical.scratch.reference_slots,
        scalar_words: canonical_copies * canonical.retained.scalar_words +
        canonical.scratch.scalar_words,
        owned_utf16_units: canonical_copies * canonical.retained_utf16_units +
        canonical.scratch_utf16_units,
        owned_wire_bytes: 0L,
      },
      {
        // Root projections share the existing values and keys. A Source
        // comparison also indexes canonical member identities on one section.
        record_headers: writer.record_headers +
        64L +
        3L * nodes.to_int64() +
        4L * source_index_nodes,
        reference_slots: writer.reference_slots +
        96L +
        9L * nodes.to_int64() +
        12L * source_index_nodes,
        scalar_words: writer.scalar_words + 64L + 4L * source_index_nodes,
        owned_utf16_units: writer.owned_utf16_units +
        2L * limit.to_int64() +
        71L * source_index_nodes,
        owned_wire_bytes: 3L * text.to_int64() + limit.to_int64(),
      },
    ])
    is Some(working) else {
    return false
  }
  let working = match retained_members {
    Some(members) => {
      guard @execution.compose_preparation_representation([working, members])
        is Some(combined) else {
        return false
      }
      combined
    }
    None => working
  }
  fund_native_model_http_configuration(
    operations,
    {
      record_headers: 0L,
      reference_slots: 0L,
      scalar_words: 0L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    },
    working,
  )
  is Ok(_)
}

///|
fn local_runtime_configured_model_environment_compatible(
  original : String,
  installed : String,
  providers : Array[String],
  selected_calendar~ : Bool = false,
) -> Bool {
  match
    (
      local_runtime_capacity_environment_context(
        original,
        model=SelectConfiguredModels(providers),
        selected_calendar~,
      ),
      local_runtime_capacity_environment_context(
        installed,
        model=RequireEmptyPackagedModels,
      ),
    ) {
    (Some(original), Some(installed)) => original == installed
    _ => false
  }
}

///|
// Private synchronous access preserves the original current/Account/selected
// file operations while an acquired Journal routes each SQL call through its
// own SQLite phase. It is never stored in the binding or accepted publicly.
priv struct NativeLocalRuntimeBindingAccess {
  runtime_current : (NativeLocalPackagedRuntime) -> Bool
  scope : (String, String) -> Result[String, NativeLocalAdoptionIssue]
  read_allowed : (String, String) -> Bool
  selected : (String) -> Result[
    NativeLocalSelectedFile,
    NativeClientRunJournalIssue,
  ]
}

///|
// Only the three closed Runtime binding callers use this synchronous frame.
// Retain one exact principal/connection projection and the bounded
// constructor selections, not an Allow shared with another operation. Every
// getter still observes original lifetime; the caller owns its full entry and
// return fences. Cutting these references is not a physical cleanup ACK.
fn[T] with_local_runtime_binding_frame(
  source : NativeLocalRuntimeBindingAccess,
  current : () -> Bool,
  operation : (NativeLocalRuntimeBindingAccess) -> T,
) -> T {
  let active = Ref(true)
  let scope : Ref[(String, String, Result[String, NativeLocalAdoptionIssue])?] = Ref(
    None,
  )
  // The existing port has the fixed resource=run, operation=read purpose.
  let read : Ref[(String, String, Bool)?] = Ref(None)
  let selected : Array[
    (String, Result[NativeLocalSelectedFile, NativeClientRunJournalIssue]),
  ] = []
  let clear = () => {
    scope.val = None
    read.val = None
    selected.clear()
  }
  let live = () => {
    if active.val && current() {
      true
    } else {
      active.val = false
      clear()
      false
    }
  }
  let access : NativeLocalRuntimeBindingAccess = {
    runtime_current: runtime => live() && (source.runtime_current)(runtime),
    scope: (principal, connection) => {
      if !live() {
        return Err(CustodyLost)
      }
      if scope.val is Some((original_principal, original_connection, value)) &&
        principal == original_principal &&
        connection == original_connection {
        return value
      }
      let value = (source.scope)(principal, connection)
      scope.val = Some((principal, connection, value))
      value
    },
    read_allowed: (principal, connection) => {
      if !live() {
        return false
      }
      if read.val is Some((original_principal, original_connection, value)) &&
        principal == original_principal &&
        connection == original_connection {
        return value
      }
      let value = (source.read_allowed)(principal, connection)
      read.val = Some((principal, connection, value))
      value
    },
    selected: name => {
      if !live() {
        return Err(CustodyLost)
      }
      for (original_name, value) in selected {
        if name == original_name {
          return value
        }
      }
      let value = (source.selected)(name)
      // The Runtime constructor selects its three originals and, for a
      // configured Source environment, the already adopted Source file.
      if selected.length() < 4 {
        selected.push((name, value))
      }
      value
    },
  }
  let result = operation(access)
  active.val = false
  clear()
  result
}

///|
fn native_local_runtime_binding_access(
  host : NativeLocalHostConnection,
) -> NativeLocalRuntimeBindingAccess {
  {
    runtime_current: runtime => runtime.check_current() is Ok(_),
    scope: (principal, connection) => {
      host.authority_scope_cid(principal, connection, host.epoch.crypto)
    },
    read_allowed: (principal, connection) => {
      host.authorize({
        principal,
        connection,
        resource: "run",
        operation: "read",
      })
      is Ok(@authorization.Allow(_))
    },
    selected: name => local_run_policy_selected(host, name),
  }
}

///|
// Binding installation metadata does not read a Run or Result. Their actual
// consumers retain the independent Account authorization at the operation.
fn local_runtime_binding_current_with_access(
  binding : NativeLocalRuntimeBinding,
  access : NativeLocalRuntimeBindingAccess,
) -> Bool {
  if !(access.runtime_current)(binding.current) ||
    !((access.scope)(binding.principal, binding.connection) is Ok(scope) &&
    scope == binding.scope) {
    return false
  }
  for file in binding.files {
    if !((access.selected)(file.name) is Ok(current) &&
      current.generation == file.generation &&
      current.content_cid == file.content_cid &&
      current.body == file.body) {
      return false
    }
  }
  (access.runtime_current)(binding.current)
}

///|
fn local_runtime_binding_current(
  host : NativeLocalHostConnection,
  binding : NativeLocalRuntimeBinding,
) -> Bool {
  local_runtime_binding_current_with_access(
    binding,
    native_local_runtime_binding_access(host),
  )
}

///|
// The frozen pair is descriptor metadata. This implementation has no admitted
// historical operational witness; a caller cannot enable it with DATA or a CID.
fn require_local_historical_runtime_implementation() -> Result[
  Unit,
  NativeClientRunJournalIssue,
] {
  Err(UnsupportedPreparation)
}

///|
// Only the immutable interpretation is reusable. The caller has to acquire
// the current scope and selected files again and finish the ordinary bind.
fn NativeLocalRuntimeBinding::matches_model_environment_original(
  self : Self,
  current : NativeLocalPackagedRuntime,
  principal : String,
  connection : String,
  scope : String,
  files : Array[NativeLocalSelectedFile],
  installed_environment : String,
) -> Bool {
  if !physical_equal(self.current, current) ||
    self.principal != principal ||
    self.connection != connection ||
    self.scope != scope ||
    self.installed_assets.0.environment != installed_environment ||
    self.files.length() != files.length() {
    return false
  }
  for index, selected in files {
    let original = self.files[index]
    if original.name != selected.name ||
      original.generation != selected.generation ||
      original.content_cid != selected.content_cid ||
      original.body != selected.body {
      return false
    }
  }
  true
}

///|
fn NativeLocalHostConnection::bind_packaged_runtime_with_access(
  self : NativeLocalHostConnection,
  current : NativeLocalPackagedRuntime,
  principal : String,
  connection : String,
  environment_file : String,
  run_file : String,
  runtime_file : String,
  access : NativeLocalRuntimeBindingAccess,
  operations~ : NativeClientJournalOperationAccess,
  capacity_policy~ : Json? = None,
  checked_wire~ : @environment.WireEnvironment? = None,
) -> Result[Unit, NativeClientRunJournalIssue] {
  native_timing_begin(16)
  defer native_timing_end(16)
  let scope = match (access.scope)(principal, connection) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  if !((access.scope)(principal, connection) is Ok(current_scope) &&
    current_scope == scope) {
    return Err(AuthorizationDenied)
  }
  let files : Array[NativeLocalSelectedFile] = []
  for name in [environment_file, run_file, runtime_file] {
    if files.any(file => file.name == name) {
      return Err(CustodyLost)
    }
    match (access.selected)(name) {
      Ok(file) => files.push(file)
      Err(issue) => return Err(issue)
    }
  }
  if checked_wire is Some(wire) &&
    !local_runtime_check_environment_is_original(wire, files[0]) {
    return Err(RuntimeBinding(EnvironmentMismatch))
  }
  let original_wire = @utf8.decode(files[2].body) catch {
    _ => return Err(CustodyLost)
  }
  let original_assets = match
    local_runtime_original_assets(files[0].body, files[1].body) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let current_wire = match current.original_manifest_wire() {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  let installed_assets = match current.installed_assets() {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  let (assets, _) = installed_assets
  let selected_sources = self.session.source_originals.map(sources => {
    sources.originals
  })
  let unavailable_source = self.session.retained_product.bind(opening => {
    opening.unavailable_source
  })
  let compare_sites = original_wire == current_wire &&
    (
      selected_sources
      .map(sources => {
        sources.any(original => original.profile is SiteProfile(_))
      })
      .unwrap_or(false) ||
      unavailable_source is Some((_, { profile: SiteProfile(_), }))
    )
  if !compare_sites && capacity_policy is Some(requested) {
    let matches = match checked_wire {
      Some(wire) => {
        guard fund_local_runtime_capacity_match(operations) else {
          return Err(CapacityExceeded)
        }
        local_runtime_checked_capacity_matches(wire, requested)
      }
      None => {
        guard fund_local_runtime_configured_environment(
          original_assets.environment,
          original_assets.environment,
          operations,
        ) else {
          return Err(CapacityExceeded)
        }
        local_runtime_selected_capacity_matches(
          original_assets.environment,
          requested,
        )
      }
    }
    if !matches {
      return Err(RuntimeBinding(CapacityPolicyMismatch))
    }
  }
  let mut compared_model_environment = false
  let pair = if original_wire == current_wire {
    // The unchanged cohort is not a migration; preserve its original path.
    if original_assets.registry != assets.registry ||
      original_assets.values != assets.values ||
      original_assets.fragment != assets.fragment ||
      original_assets.ordered != assets.ordered ||
      original_assets.result_policy != assets.result_policy {
      return Err(RuntimeBinding(InstalledAssetsMismatch))
    }
    if compare_sites || original_assets.environment != assets.environment {
      let authored = original_assets.environment
      let installed = assets.environment
      let providers = self.session.settings.model_providers
      let selected_calendar = self.session.settings.selected_calendar
      let compatible = if compare_sites {
        false
      } else {
        match providers {
          None =>
            local_runtime_capacity_environment_compatible(
              authored,
              installed,
              selected_calendar~,
            )
          Some(providers) => {
            guard fund_local_runtime_configured_environment(
              authored, installed, operations,
            ) else {
              return Err(CapacityExceeded)
            }
            compared_model_environment = (
                self.compared_model_environment is Some(original) &&
                original.matches_model_environment_original(
                  current, principal, connection, scope, files, installed,
                )
              ) ||
              local_runtime_configured_model_environment_compatible(
                authored,
                installed,
                providers,
                selected_calendar~,
              )
            compared_model_environment
          }
        }
      }
      if !compatible {
        let source_originals = []
        let sources = []
        let site_connectors = []
        let originals = selected_sources
          .map(sources => sources.copy())
          .unwrap_or([])
        if unavailable_source is Some((_, original)) {
          originals.push(original)
        }
        for original in originals {
          if original.profile is FileProfile(_) {
            continue
          }
          source_originals.push(original.original_configuration())
          original.append_source_bindings(sources)
          if original.profile is SiteProfile(site) {
            for selection in site.sites {
              guard selection.connector_id is Some(connector) else {
                return Err(RuntimeBinding(EnvironmentMismatch))
              }
              site_connectors.push(connector)
            }
          }
        }
        guard !source_originals.is_empty() else {
          return Err(RuntimeBinding(EnvironmentMismatch))
        }
        for (name, body) in source_originals {
          guard !files.any(file => file.name == name) &&
            (access.selected)(name) is Ok(selected) &&
            selected.body == body else {
            return Err(RuntimeBinding(SourceOriginalChanged))
          }
          files.push(selected)
        }
        if site_connectors.is_empty() {
          guard fund_local_runtime_configured_environment(
            authored,
            installed,
            operations,
            source=true,
          ) else {
            return Err(CapacityExceeded)
          }
          let authored_model = providers
            .map(value => SelectConfiguredModels(value))
            .unwrap_or(PreserveModels)
          let packaged_model = if providers is Some(_) {
            RequireEmptyPackagedModels
          } else {
            PreserveModels
          }
          guard local_runtime_capacity_environment_original(
              authored,
              model=authored_model,
              funded_source=true,
              selected_calendar~,
            )
            is Some(authored) &&
            local_runtime_capacity_environment_original(
              installed,
              model=packaged_model,
            )
            is Some(installed) else {
            return Err(RuntimeBinding(EnvironmentMismatch))
          }
          let source_compatible = local_runtime_source_installations_environment_compatible(
            authored,
            installed,
            sources,
            site_connectors~,
          ) catch {
            _ => false
          }
          if !source_compatible {
            return Err(RuntimeBinding(EnvironmentMismatch))
          }
        } else {
          match
            local_runtime_configured_site_projection(
              authored,
              files[0].body.length(),
              checked_wire,
              installed,
              operations,
              providers,
              selected_calendar,
              sources,
              site_connectors,
              capacity_policy~,
            ) {
            Ok(true) => ()
            Ok(false) => return Err(RuntimeBinding(EnvironmentMismatch))
            Err(issue) => return Err(issue)
          }
        }
      }
    }
    None
  } else {
    guard current.manifest() is Ok(manifest) else { return Err(CustodyLost) }
    match require_local_historical_runtime_implementation() {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
    // Original adoption custody and the fixed receipt are independent inputs.
    let original = match
      @host.admit_client_native_local_runtime(
        original_wire, "109564ef9a4f8241096292843b875d4c81fbb6f3", "darwin-arm64",
        "80731853b15f4d600ef391b3778c734bc40bfb6caed246c0c145916b419e49bd",
      ) {
      Ok(value) => value
      Err(_) => return Err(CustodyLost)
    }
    match
      @host.inspect_client_native_local_scalar_runtime_pair(
        original, manifest, original_assets, assets,
      ) {
      Ok(value) => Some(value)
      Err(_) => return Err(CustodyLost)
    }
  }
  let binding = {
    current,
    installed_assets,
    files,
    pair,
    principal,
    connection,
    scope,
  }
  let retained = self.retain_packaged_runtime_original(binding, access)
  // Provider and Calendar selection belong to the immutable Host settings.
  // Record only the successful comparison of its first retained binding.
  if retained is Ok(_) &&
    compared_model_environment &&
    self.packaged_runtime is Some(original) &&
    physical_equal(original, binding) {
    self.compared_model_environment = Some(original)
  }
  retained
}

///|
fn NativeLocalHostConnection::retain_packaged_runtime_original(
  self : NativeLocalHostConnection,
  binding : NativeLocalRuntimeBinding,
  access : NativeLocalRuntimeBindingAccess,
) -> Result[Unit, NativeClientRunJournalIssue] {
  if !local_runtime_binding_current_with_access(binding, access) {
    return Err(AuthorizationDenied)
  }
  // Rebinding cannot replace another physical observation or original role set.
  if self.packaged_runtime is Some(previous) {
    if !physical_equal(previous.current, binding.current) ||
      previous.files.map(file => (file.name, file.generation, file.content_cid)) !=
      binding.files.map(file => (file.name, file.generation, file.content_cid)) ||
      previous.scope != binding.scope {
      return Err(ChangedIntent)
    }
  } else {
    self.packaged_runtime = Some(binding)
  }
  Ok(())
}

///|
fn NativeLocalHostConnection::runtime_policy_pair(
  self : NativeLocalHostConnection,
  scope : String,
  capture~ : NativeLocalJournalCapture? = None,
) -> Result[
  @host.ClientNativeLocalScalarRuntimePair?,
  NativeClientRunJournalIssue,
] {
  match self.packaged_runtime {
    None => Ok(None)
    Some(binding) =>
      if binding.scope != scope {
        Err(CustodyLost)
      } else if capture is Some(original) {
        original
        .with_current_adoption_material_in_original_read((host, material, _) => {
          if physical_equal(host, self) &&
            local_runtime_binding_current_with_access(
              binding,
              original.runtime_binding_access(host, material, None),
            ) {
            Ok(binding.pair)
          } else {
            Err(CustodyLost)
          }
        })
        .map_err(_ => CustodyLost)
      } else if local_runtime_binding_current(self, binding) {
        Ok(binding.pair)
      } else {
        Err(CustodyLost)
      }
  }
}
