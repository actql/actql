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
pub using @startup {
  type ClientNativeLocalRuntimeMember,
  type ClientNativeLocalRuntimeIssue,
}

///|
using @startup {
  type ProductRuntimeFailure,
  runtime_refuse,
  runtime_hex,
  runtime_object,
  runtime_text,
  runtime_elements,
  runtime_assets,
}

///|
fn runtime_envelope(
  wire : String,
  source_sha : String,
  platform : String,
  manifest_sha256 : String,
) -> @decode.Cursor raise ProductRuntimeFailure {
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
  @startup.decode_runtime_manifest_envelope(bytes, source_sha, platform)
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
  if @startup.runtime_http_library_name(platform, false) == "" {
    runtime_refuse(InvalidIdentity)
  }
  let root = runtime_envelope(wire, source_sha, platform, manifest_sha256)
  let members = @startup.native_runtime_manifest_members(root, platform)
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
    failure => Err(@startup.native_runtime_manifest_issue(failure))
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
