///|
/// A bounded installation descriptor, never an adoption or execution permit.
/// Its fields use the existing formal Native Local runtime recipe.
pub struct ClientNativeLocalRuntime {
  wire : String
  source_sha : String
  platform : String
  members : Array[ClientNativeLocalRuntimeMember]
}

///|
pub(all) struct ClientNativeLocalRuntimeMember {
  role : String
  path : String
  bytes : Int64
  sha256 : String
}

///|
#derive(Eq, Debug)
pub(all) enum ClientNativeLocalRuntimeIssue {
  InvalidIdentity
  InvalidManifest
  InvalidMember
  InvalidClosure
  CapacityExceeded
}

///|
priv suberror ProductRuntimeFailure {
  ProductRuntimeFailure(ClientNativeLocalRuntimeIssue)
}

///|
fn[T] runtime_refuse(
  issue : ClientNativeLocalRuntimeIssue,
) -> T raise ProductRuntimeFailure {
  raise ProductRuntimeFailure(issue)
}

///|
fn runtime_hex(value : String, length : Int32) -> Bool {
  value.length() == length &&
  value.iter().all(c => (c >= 'a' && c <= 'f') || (c >= '0' && c <= '9'))
}

///|
fn runtime_filename(value : String) -> Bool {
  if value.is_empty() || value.length() > 128 {
    return false
  }
  let chars = value.iter().to_array()
  let alnum = fn(c) {
    (c >= 'A' && c <= 'Z') || (c >= 'a' && c <= 'z') || (c >= '0' && c <= '9')
  }
  alnum(chars[0]) &&
  chars.all(c => alnum(c) || c == '_' || c == '.' || c == '-')
}

///|
fn runtime_object(
  cursor : @decode.Cursor,
  keys : Array[String],
) -> @decode.ObjectView raise ProductRuntimeFailure {
  let object = @decode.closed_object(cursor, keys).unwrap_or_else(() => {
    runtime_refuse(InvalidManifest)
  })
  for key in keys {
    if @decode.lookup(object, key) is None {
      runtime_refuse(InvalidManifest)
    }
  }
  object
}

///|
fn runtime_text(
  object : @decode.ObjectView,
  key : String,
) -> String raise ProductRuntimeFailure {
  let value = @decode.lookup(object, key).unwrap_or_else(() => {
    runtime_refuse(InvalidManifest)
  })
  @decode.text(value).unwrap_or_else(() => runtime_refuse(InvalidManifest))
}

///|
fn runtime_elements(
  object : @decode.ObjectView,
  key : String,
  min : Int32,
  max : Int32,
) -> Array[@decode.Cursor] raise ProductRuntimeFailure {
  let value = @decode.lookup(object, key).unwrap_or_else(() => {
    runtime_refuse(InvalidManifest)
  })
  let values = @decode.elements(value).unwrap_or_else(() => {
    runtime_refuse(InvalidManifest)
  })
  if values.length() < min || values.length() > max {
    runtime_refuse(InvalidManifest)
  }
  values
}

///|
fn runtime_member(
  object : @decode.ObjectView,
  role : String,
  prefix : String,
  limit : Int64,
) -> ClientNativeLocalRuntimeMember raise ProductRuntimeFailure {
  let path = runtime_text(object, "path")
  let parts = path.split("/").to_array()
  let hash = runtime_text(object, "sha256")
  let bytes = @decode.lookup(object, "bytes")
    .bind(value => @decode.safe_integer(value).to_option())
    .unwrap_or_else(() => runtime_refuse(InvalidMember))
  if parts.length() != 2 ||
    parts[0] != prefix ||
    !runtime_filename(parts[1].to_owned()) ||
    !runtime_hex(hash, 64) ||
    bytes < 1L ||
    bytes > limit {
    runtime_refuse(InvalidMember)
  }
  { role, path, bytes, sha256: hash, }
}

///|
fn runtime_envelope(
  wire : String,
  source_sha : String,
  platform : String,
  manifest_sha256 : String,
) -> @decode.ObjectView raise ProductRuntimeFailure {
  if !runtime_hex(source_sha, 40) || !runtime_hex(manifest_sha256, 64) {
    runtime_refuse(InvalidIdentity)
  }
  let bytes = @utf8.encode(wire)
  if bytes.length() > 65536 {
    runtime_refuse(CapacityExceeded)
  }
  if @sha.hex(bytes) != manifest_sha256 {
    runtime_refuse(InvalidIdentity)
  }
  let source = @source.parse_json_bytes_preserving(bytes, {
    max_input_bytes: 65536,
    max_nodes: 8192,
    max_depth: 64,
  }).unwrap_or_else(() => runtime_refuse(InvalidManifest))
  let cursor = @decode.admit(source, {
    max_nodes: 8192,
    max_depth: 64,
    max_string_bytes: 65536,
    max_total_string_bytes: 65536,
  }).unwrap_or_else(() => runtime_refuse(InvalidManifest))
  let root = runtime_object(cursor, [
    "sourceSha", "platform", "libraries", "assets", "licenses",
  ])
  if runtime_text(root, "sourceSha") != source_sha ||
    runtime_text(root, "platform") != platform {
    runtime_refuse(InvalidIdentity)
  }
  root
}

///|
fn runtime_assets(
  root : @decode.ObjectView,
) -> Array[ClientNativeLocalRuntimeMember] raise ProductRuntimeFailure {
  let assets = []
  let asset_roles : Array[String] = []
  for item in runtime_elements(root, "assets", 5, 8) {
    let object = runtime_object(item, ["role", "path", "bytes", "sha256"])
    let role = runtime_text(object, "role")
    if ![
        "environment", "registry", "values", "fragment", "ordered", "result-policy",
        "query", "query-evidence",
      ].contains(role) ||
      asset_roles.contains(role) {
      runtime_refuse(InvalidMember)
    }
    let entry = runtime_member(object, role, "data", 65536L)
    if entry.path != "data/" + role + ".json" {
      runtime_refuse(InvalidMember)
    }
    asset_roles.push(role)
    assets.push(entry)
  }
  if !["environment", "registry", "values", "fragment", "result-policy"].all(role => {
      asset_roles.contains(role)
    }) ||
    asset_roles.contains("query") != asset_roles.contains("query-evidence") {
    runtime_refuse(InvalidClosure)
  }
  assets
}

///|
fn runtime_originals_match(
  members : Array[ClientNativeLocalRuntimeMember],
  assets : ClientLocalProductAssets,
  query_contracts : (String, String)?,
) -> Bool {
  // Packaged asset bytes must match this exact original manifest, not merely
  // another accepted registry or a freshly generated replacement body.
  for entry in members {
    let body = match entry.role {
      "environment" => Some(assets.environment)
      "registry" => Some(assets.registry)
      "values" => Some(assets.values)
      "fragment" => Some(assets.fragment)
      "ordered" => assets.ordered
      "result-policy" => Some(assets.result_policy)
      "query" => query_contracts.map(value => value.0)
      "query-evidence" => query_contracts.map(value => value.1)
      _ => None
    }
    if entry.path.has_prefix("data/") {
      guard body is Some(wire) else { return false }
      let bytes = @utf8.encode(wire)
      if bytes.length().to_int64() != entry.bytes ||
        @sha.hex(bytes) != entry.sha256 {
        return false
      }
    }
  }
  if assets.ordered is Some(_) && !members.any(entry => entry.role == "ordered") {
    return false
  }
  if query_contracts is Some(_) && !members.any(entry => entry.role == "query") {
    return false
  }
  true
}

///|
fn runtime_assemble(
  wire : String,
  source_sha : String,
  platform : String,
  manifest_sha256 : String,
) -> ClientNativeLocalRuntime raise ProductRuntimeFailure {
  if platform != "darwin-arm64" && platform != "linux-x64-gnu" {
    runtime_refuse(InvalidIdentity)
  }
  let root = runtime_envelope(wire, source_sha, platform, manifest_sha256)
  let members : Array[ClientNativeLocalRuntimeMember] = []
  let paths : Array[String] = []
  let mut total = 0L
  let append = fn(
    entry : ClientNativeLocalRuntimeMember,
  ) -> Unit raise ProductRuntimeFailure {
    if paths.contains(entry.path) {
      runtime_refuse(InvalidMember)
    }
    total += entry.bytes
    if total > 67108864L {
      runtime_refuse(CapacityExceeded)
    }
    paths.push(entry.path)
    members.push(entry)
  }
  let licenses : Array[String] = []
  for item in runtime_elements(root, "licenses", 1, 8) {
    let object = runtime_object(item, ["path", "bytes", "sha256"])
    let entry = runtime_member(object, "license", "licenses", 1048576L)
    licenses.push(entry.path)
    append(entry)
  }
  let library_names : Array[String] = []
  let library_roles : Array[String] = []
  let used_licenses : Array[String] = []
  let dependencies : Array[String] = []
  let remote_http_path = "lib/" +
    @startup.runtime_http_library_name(platform, false)
  let model_http_path = "lib/" +
    @startup.runtime_http_library_name(platform, true)
  for item in runtime_elements(root, "libraries", 2, 8) {
    let object = runtime_object(item, [
      "role", "path", "bytes", "sha256", "license", "dependencies", "abi",
    ])
    let role = runtime_text(object, "role")
    if role != "sqlite" &&
      role != "crypto" &&
      role != "dependency" &&
      role != "remote-http" &&
      role != "model-http" {
      runtime_refuse(InvalidMember)
    }
    if role != "dependency" {
      if library_roles.contains(role) {
        runtime_refuse(InvalidMember)
      }
      library_roles.push(role)
    }
    let entry = runtime_member(object, role, "lib", 67108864L)
    if role == "remote-http" {
      if entry.path != remote_http_path {
        runtime_refuse(InvalidMember)
      }
    } else if role == "model-http" {
      if entry.path != model_http_path {
        runtime_refuse(InvalidMember)
      }
    } else {
      if entry.path == remote_http_path || entry.path == model_http_path {
        runtime_refuse(InvalidMember)
      }
      library_names.push(entry.path.split("/").to_array()[1].to_owned())
    }
    let license = runtime_text(object, "license")
    if !licenses.contains(license) {
      runtime_refuse(InvalidClosure)
    }
    used_licenses.push(license)
    let declared : Array[String] = []
    for value in runtime_elements(object, "dependencies", 0, 8) {
      let name = @decode.text(value).unwrap_or_else(() => {
        runtime_refuse(InvalidClosure)
      })
      if declared.contains(name) {
        runtime_refuse(InvalidClosure)
      }
      declared.push(name)
      if role == "remote-http" || role == "model-http" {
        if !@startup.runtime_system_dependency(platform, name, true) {
          runtime_refuse(InvalidClosure)
        }
      } else {
        dependencies.push(name)
      }
    }
    let key = @startup.library_abi_key(platform)
    let abi = runtime_object(@decode.lookup(object, "abi").unwrap(), [key])
    if !@startup.valid_abi_version(runtime_text(abi, key)) {
      runtime_refuse(InvalidManifest)
    }
    append(entry)
  }
  if !library_roles.contains("sqlite") ||
    !library_roles.contains("crypto") ||
    !licenses.all(path => used_licenses.contains(path)) {
    runtime_refuse(InvalidClosure)
  }
  if !dependencies.all(name => {
      library_names.contains(name) ||
      @startup.runtime_system_dependency(platform, name, false)
    }) {
    runtime_refuse(InvalidClosure)
  }
  for entry in runtime_assets(root) {
    append(entry)
  }
  { wire, source_sha, platform, members, }
}

///|
/// Admit installation data under the existing recipe bounds. This does not
/// prove the files, loader ABI, adoption, current policy or execution authority.
pub fn admit_client_native_local_runtime(
  wire : String,
  source_sha : String,
  platform : String,
  manifest_sha256 : String,
) -> Result[ClientNativeLocalRuntime, ClientNativeLocalRuntimeIssue] {
  Ok(runtime_assemble(wire, source_sha, platform, manifest_sha256)) catch {
    ProductRuntimeFailure(issue) => Err(issue)
  }
}

///|
pub fn client_native_local_runtime_members(
  value : ClientNativeLocalRuntime,
) -> Array[ClientNativeLocalRuntimeMember] {
  value.members.copy()
}

///|
pub fn client_native_local_runtime_original(
  value : ClientNativeLocalRuntime,
) -> String {
  value.wire
}

///|
pub const CLIENT_NATIVE_LOCAL_UPSTREAM_MODEL_OUTPUTS_FILE : String = "upstream-model-outputs.json"

///|
/// Keep the exact runtime manifest among the existing selected originals.
/// This is still first-adoption input, not a restoration or permission issuer.
fn assemble_client_native_local_product_originals(
  configuration_root : String,
  sqlite_library : String,
  signature_library : String,
  observed_at : String,
  assets : ClientLocalProductAssets,
  runtime : ClientNativeLocalRuntime,
  finite_run_profile~ : Bool = false,
  shared_journal~ : Bool = false,
  mock~ : @authorization.LocalMockAccountSubjects? = None,
  mock_preparation~ : (
    Array[(String, String)],
    (@authorization.AccountConfigurationConstruction) -> Bool,
  )? = None,
  host_configuration~ : String? = None,
  query_contracts~ : (String, String)? = None,
  upstream_model_outputs~ : Bytes? = None,
  declared_file~ : (ClientProjectConnections, ClientProjectCatalog, String)? = None,
) -> Result[Array[(String, Bytes)], ClientLocalProductConfigurationIssue] {
  try {
    if !runtime_originals_match(runtime.members, assets, query_contracts) {
      return Err(UnsupportedAsset)
    }
    let originals = product_require(
      if finite_run_profile {
        client_local_product_finite_originals(
          configuration_root,
          sqlite_library,
          signature_library,
          observed_at,
          assets,
          shared_journal~,
          mock~,
          mock_preparation~,
        )
      } else {
        client_local_product_originals(
          configuration_root, sqlite_library, signature_library, observed_at, assets,
        )
      },
    )
    // Trusted first-install Mock selection only. The Account already contains
    // this explicit Sign tuple; retaining it grants no key use or permission.
    let initial_host_signing = match (mock, host_configuration) {
      (Some(subjects), Some(wire)) if finite_run_profile &&
        subjects.signing_key_resource is Some(resource) => {
        let configuration = match
          admit_client_host_signer_configuration(wire, {
            max_wire_bytes: 65536,
            max_nodes: 1024,
            max_depth: 16,
            max_signers: 64,
          }) {
          Ok(value) if !value.has_explicit_signers() => value
          _ => return Err(UnsupportedAsset)
        }
        ignore(configuration)
        Some((subjects.principal, subjects.control_connection, resource))
      }
      (_, Some(_)) => return Err(UnsupportedAsset)
      _ => None
    }
    if upstream_model_outputs is Some(body) {
      guard finite_run_profile &&
        mock is Some(_) &&
        body.length() > 0 &&
        body.length() <= 65536 else {
        return Err(ConfigurationLimit)
      }
      originals.push((CLIENT_NATIVE_LOCAL_UPSTREAM_MODEL_OUTPUTS_FILE, body))
    }
    for index, (name, bytes) in originals {
      if name == "config.json" {
        let wire = @utf8.decode(bytes) catch {
          _ => return Err(ConfigurationLimit)
        }
        let config = @json.parse(wire) catch {
          _ => return Err(ConfigurationLimit)
        }
        guard config is Object(root) &&
          root.get("native") is Some(Object(native)) &&
          native.get("local") is Some(Object(settings)) else {
          return Err(ConfigurationLimit)
        }
        let selected = [
          "read.json", "run.json", "retention.json", "store.json", "runtime.json",
        ]
        if finite_run_profile {
          selected.push("profile.json")
          selected.push("material-read.json")
          selected.push("file-read.json")
        }
        if finite_run_profile && mock is Some(subjects) {
          let (principal, _) = client_local_product_default_control()
          if subjects.principal == principal {
            settings["effect_review_readers"] = product_texts([principal])
          }
        }
        if initial_host_signing is Some((principal, connection, resource)) {
          settings["initial_host_signing"] = product_object([
            ("principal", Json::string(principal)),
            ("connection", Json::string(connection)),
            ("resource", Json::string(resource)),
          ])
        }
        if declared_file is Some((connections, catalog, data_file)) {
          // The selected configuration already owns these original declarations.
          settings["source_file"] = Json::string(name)
          native["source"] = product_object([
            ("kind", Json::string("declared_file")),
            ("connections", Json::string(connections.original_wire())),
            ("catalog", Json::string(catalog.original_wire())),
            ("data_file", Json::string(data_file)),
          ])
        }
        if upstream_model_outputs is Some(_) {
          selected.push(CLIENT_NATIVE_LOCAL_UPSTREAM_MODEL_OUTPUTS_FILE)
          settings["upstream_model_outputs"] = Json::string(
            CLIENT_NATIVE_LOCAL_UPSTREAM_MODEL_OUTPUTS_FILE,
          )
        }
        settings["installation_files"] = product_texts(selected)
        originals[index] = (
          name,
          @utf8.encode(product_require(product_wire(config))),
        )
      }
    }
    // The separate physical operator selection supplies host.json, including
    // its actual file generation, when the settings manifest is assembled.
    originals.push(("runtime.json", @utf8.encode(runtime.wire)))
    Ok(originals)
  } catch {
    ProductConfigurationFailure(issue) => Err(issue)
  }
}

///|
/// Existing absolute first-adoption profile. Restored installations retain
/// these bytes and are never silently converted to finite Run issuance.
pub fn client_native_local_product_originals(
  configuration_root : String,
  sqlite_library : String,
  signature_library : String,
  observed_at : String,
  assets : ClientLocalProductAssets,
  runtime : ClientNativeLocalRuntime,
  query_contracts~ : (String, String)? = None,
) -> Result[Array[(String, Bytes)], ClientLocalProductConfigurationIssue] {
  assemble_client_native_local_product_originals(
    configuration_root,
    sqlite_library,
    signature_library,
    observed_at,
    assets,
    runtime,
    query_contracts~,
  )
}

///|
/// Explicit first-adoption finite metadata using the same verified runtime
/// cohort. Physical adoption/current authority and per-Run acceptance remain
/// required. The original library/asset manifest and selected limits persist.
pub fn client_native_local_finite_product_originals(
  configuration_root : String,
  sqlite_library : String,
  signature_library : String,
  observed_at : String,
  assets : ClientLocalProductAssets,
  runtime : ClientNativeLocalRuntime,
  shared_journal~ : Bool = false,
  mock~ : @authorization.LocalMockAccountSubjects? = None,
  mock_preparation~ : (
    Array[(String, String)],
    (@authorization.AccountConfigurationConstruction) -> Bool,
  )? = None,
  host_configuration~ : String? = None,
  query_contracts~ : (String, String)? = None,
  upstream_model_outputs~ : Bytes? = None,
  declared_file~ : (ClientProjectConnections, ClientProjectCatalog, String)? = None,
) -> Result[Array[(String, Bytes)], ClientLocalProductConfigurationIssue] {
  assemble_client_native_local_product_originals(
    configuration_root,
    sqlite_library,
    signature_library,
    observed_at,
    assets,
    runtime,
    finite_run_profile=true,
    shared_journal~,
    mock~,
    mock_preparation~,
    host_configuration~,
    query_contracts~,
    declared_file~,
    upstream_model_outputs~,
  )
}
