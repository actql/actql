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
pub(all) suberror ProductRuntimeFailure {
  ProductRuntimeFailure(ClientNativeLocalRuntimeIssue)
  RuntimeHttpMemberRole
}

///|
pub fn native_runtime_manifest_issue(
  failure : ProductRuntimeFailure,
) -> ClientNativeLocalRuntimeIssue {
  match failure {
    ProductRuntimeFailure(issue) => issue
    RuntimeHttpMemberRole => InvalidMember
  }
}

///|
pub fn[T] runtime_refuse(
  issue : ClientNativeLocalRuntimeIssue,
) -> T raise ProductRuntimeFailure {
  raise ProductRuntimeFailure(issue)
}

///|
pub fn runtime_hex(value : String, length : Int32) -> Bool {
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
pub fn runtime_object(
  cursor : @decode.Cursor,
  keys : Array[String],
) -> @decode.Cursor raise ProductRuntimeFailure {
  // Every allowed key is required. Exact length and presence of every
  // distinct expected key also reject duplicates without a second index.
  if @decode.object_length(cursor) != Some(keys.length()) ||
    !keys.all(key => @decode.lookup_original_field(cursor, key) is Some(_)) {
    runtime_refuse(InvalidManifest)
  }
  cursor
}

///|
pub fn runtime_text(
  object : @decode.Cursor,
  key : String,
) -> String raise ProductRuntimeFailure {
  let value = @decode.lookup_original_field(object, key).unwrap_or_else(() => {
    runtime_refuse(InvalidManifest)
  })
  @decode.text(value).unwrap_or_else(() => runtime_refuse(InvalidManifest))
}

///|
pub fn runtime_elements(
  object : @decode.Cursor,
  key : String,
  min : Int32,
  max : Int32,
) -> Array[@decode.Cursor] raise ProductRuntimeFailure {
  let value = @decode.lookup_original_field(object, key).unwrap_or_else(() => {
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
  object : @decode.Cursor,
  role : String,
  prefix : String,
  limit : Int64,
) -> ClientNativeLocalRuntimeMember raise ProductRuntimeFailure {
  let path = runtime_text(object, "path")
  let parts = path.split("/").to_array()
  let hash = runtime_text(object, "sha256")
  let bytes = @decode.lookup_original_field(object, "bytes")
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
pub fn decode_runtime_manifest_envelope(
  bytes : Bytes,
  source_sha : String,
  platform : String,
) -> @decode.Cursor raise ProductRuntimeFailure {
  if bytes.length() > 65536 {
    runtime_refuse(CapacityExceeded)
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
pub fn runtime_assets(
  root : @decode.Cursor,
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
pub fn native_runtime_manifest_members(
  root : @decode.Cursor,
  platform : String,
) -> Array[ClientNativeLocalRuntimeMember] raise ProductRuntimeFailure {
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
  let remote_http_path = "lib/" + runtime_http_library_name(platform, false)
  let model_http_path = "lib/" + runtime_http_library_name(platform, true)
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
        raise RuntimeHttpMemberRole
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
        if !runtime_system_dependency(platform, name, true) {
          runtime_refuse(InvalidClosure)
        }
      } else {
        dependencies.push(name)
      }
    }
    let key = library_abi_key(platform)
    let abi = runtime_object(
      @decode.lookup_original_field(object, "abi").unwrap(),
      [key],
    )
    if !valid_abi_version(runtime_text(abi, key)) {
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
      runtime_system_dependency(platform, name, false)
    }) {
    runtime_refuse(InvalidClosure)
  }
  for entry in runtime_assets(root) {
    append(entry)
  }
  members
}
