///|
// The launcher supplies installation metadata, never execution authority.
// Every file still passes the existing no-follow generation-pinned Owner.
priv struct LocalPackagedRuntime {
  manifest : @run_host.ClientNativeLocalRuntime
  sqlite : String
  crypto : String
  assets : @run_host.ClientLocalProductAssets
  installed_contracts : @local_values.ClientInstalledSequenceContracts
  physical : @local_host.NativeLocalPackagedRuntime
}

///|
// A location is operator-selected metadata, never configuration custody or
// authority. The existing installation Owner still creates/restores its exact
// original child and refuses an existing child without its original witness.
priv struct LocalProductLocation {
  parent_path : String
  directory_name : String
}

///|
fn local_product_selected_location(
  state_directory : String?,
  home : String?,
) -> LocalProductLocation raise ClientStop {
  match state_directory {
    None => {
      let home = home.unwrap_or_else(() => stop("LocalProductHomeUnavailable"))
      if !local_product_path(home) {
        stop("LocalProductHomeUnavailable")
      }
      { parent_path: home, directory_name: ".actql-local", }
    }
    Some(path) => {
      // The project loader resolves paths relative to the selected config.
      // Keep this physical boundary explicit rather than interpreting a path
      // relative to HOME or repairing an existing installation elsewhere.
      if !local_product_path(path) || path.contains("\\") {
        stop("InvalidLocalStateDirectory")
      }
      let parts = path.split("/").to_array()
      let directory_name = parts[parts.length() - 1].to_owned()
      if directory_name.length() > 128 {
        stop("InvalidLocalStateDirectory")
      }
      let mut parent_path = ""
      let parent_end = parts.length() - 1
      for index in 1..<parent_end {
        parent_path += "/" + parts[index].to_owned()
      }
      if parent_path.is_empty() {
        parent_path = "/"
      }
      { parent_path, directory_name, }
    }
  }
}

///|
// An explicit original state directory does not consult or copy HOME. The
// absent selection obtains exactly one bounded original before path validation.
fn local_product_location_with_home(
  state_directory : String?,
  read_home : () -> String? raise ClientStop,
) -> LocalProductLocation raise ClientStop {
  let home = match state_directory {
    Some(_) => None
    None => read_home()
  }
  local_product_selected_location(state_directory, home)
}

///|
fn local_product_original_location(
  state_directory : String?,
) -> LocalProductLocation raise ClientStop {
  local_product_location_with_home(state_directory, local_product_bounded_home)
}

///|
fn local_product_operation(operation : String) -> Bool {
  [
    "adopt", "connect", "upgrade-policy", "lookup-policy-upgrade", "check", "explain",
    "new-submission", "lookup-submission", "lookup-request", "checkpoint-state",
    "lookup-preparation-grant", "lookup-preparation-raw", "lookup-cancellation",
    "cancel", "delivery-attempt", "read", "result", "start", "aql", "sql", "run",
    "status", "approve", "reject", "reconcile",
  ].contains(operation)
}

///|
fn local_product_path(path : String) -> Bool {
  if !path.has_prefix("/") ||
    path.length() < 2 ||
    path.length() > 4096 ||
    path.has_suffix("/") ||
    path.contains("\u{0000}") {
    return false
  }
  let parts = path.split("/").to_array()
  for index in 1..<parts.length() {
    if parts[index].is_empty() || parts[index] == "." || parts[index] == ".." {
      return false
    }
  }
  true
}

///|
fn local_product_context(
  wire : String,
) -> (String, String, String, String) raise ClientStop {
  if @utf8.encode(wire).length() > 8192 {
    stop("PackagedLocalRuntimeInvalid")
  }
  let object = @decode.closed_object(local_input_cursor(wire), [
    "root", "sourceSha", "platform", "manifestSha256",
  ]).unwrap_or_else(() => stop("PackagedLocalRuntimeInvalid"))
  let get = fn(key : String) -> String raise ClientStop {
    @decode.lookup(object, key)
    .bind(value => @decode.text(value).to_option())
    .unwrap_or_else(() => stop("PackagedLocalRuntimeInvalid"))
  }
  let root = get("root")
  if !local_product_path(root) {
    stop("PackagedLocalRuntimeInvalid")
  }
  (root, get("sourceSha"), get("platform"), get("manifestSha256"))
}

///|
fn local_packaged_runtime_from_physical(
  physical : @local_host.NativeLocalPackagedRuntime,
) -> LocalPackagedRuntime raise ClientStop {
  errdefer (if physical.close() is Err(_) {
    stop("PackagedLocalRuntimeCleanupPending")
  })
  let manifest = physical
    .manifest()
    .unwrap_or_else(() => stop("PackagedLocalRuntimeChanged"))
  let (assets, installed_contracts) = physical
    .installed_assets()
    .unwrap_or_else(() => stop("PackagedLocalRuntimeChanged"))
  let (sqlite, crypto) = physical
    .library_paths()
    .unwrap_or_else(() => stop("PackagedLocalRuntimeChanged"))
  { manifest, sqlite, crypto, assets, installed_contracts, physical, }
}

///|
async fn execute_native_local_product(
  matches : @argparse.Matches,
  operation : String,
) -> String raise ClientStop {
  guard command_preparation_invocation.val is Some(original) else {
    stop("PackagedLocalRuntimeUnavailable")
  }
  original.execute_product_command(matches, operation)
}

///|
// The current opaque package was admitted independently. Equal wire metadata
// preserves its original path; old or malformed state never selects freshness.
fn local_product_require_same_runtime_wire(
  original : String,
  current : String,
) -> Unit raise ClientStop {
  if original != current {
    stop("HistoricalLocalRuntimeUnavailable")
  }
}
