///|
// Physical projection of the existing filesystem Owner, not an authority or
// compatibility issuer. Only this whole-member reader can construct it.
struct NativeLocalPackagedRuntime {
  mut manifest : @host.ClientNativeLocalRuntime?
  mut assets : @host.ClientLocalProductAssets?
  mut installed_contracts : @local.ClientInstalledSequenceContracts?
  mut query_contracts : (String, String)?
  roots : Array[@filesystem.Root]
  directories : Array[@filesystem.NativeDirectoryObservation]
  witnesses : Array[@filesystem.NativeFileObservation]
  mut reader : @filesystem.Reader?
  mut reader_open_failure : @filesystem.NativeReaderOpenFailure?
  mut root_open_failure : @filesystem.NativeRootOpenFailure?
  mut verification : NativeLocalRuntimeVerification?
  original_read : (@arena.InstalledArenaHost, @arena.InstalledArenaOriginalRead)?
  mut original_resources : @arena.InstalledArenaLocalHostResources?
  command_preparation : Bool
  mut selection : (String, String, String, String)?
  mut product : NativeLocalPackagedProductObservation?
  mut read_scope_entered : Bool
  mut sqlite : String
  mut crypto : String
  mut command_sqlite_member : @filesystem.NativeObservedComponentMember?
  mut command_crypto_member : @filesystem.NativeObservedComponentMember?
  mut command_model_http_member : @filesystem.NativeObservedComponentMember?
  mut model_http_load : Result[
    NativeLocalLoadedModelHttp,
    @http.NativeHttpLibraryLoadError,
  ]?
  mut ready : Bool
  mut closed : Bool
}

///|
// This exists only for the selected Model component. The command returns
// each acquired Call before asking this Library to acknowledge retirement.
priv struct NativeLocalLoadedModelHttp {
  library : @http.Library
  mut calls : NativeClientModelHttpCall?
  mut stopping : Bool
}

///|
pub(all) enum NativeLocalPackagedRuntimeIssue {
  InvalidInput
  InvalidManifest
  Changed
  Limit
  Physical(@filesystem.NativeFilesystemIssue)
  OriginalReadUnavailable
  OriginalRead(@arena.InstalledArenaOriginalReadIssue)
  CleanupPending
  OriginalHostResources(@arena.InstalledArenaLocalHostResourcesIssue)
}

///|
/// On cleanup failure the same opaque projection retains the open reader and
/// roots. Callers must retry its close rather than declaring completion.
pub(all) enum NativeLocalPackagedRuntimeOpenIssue {
  Refused(NativeLocalPackagedRuntimeIssue)
  Pending(NativeLocalPackagedRuntime, NativeLocalPackagedRuntimeIssue)
}

///|
priv suberror LocalRuntimeStop {
  LocalRuntimeStop(NativeLocalPackagedRuntimeIssue)
}

///|
// Stronger command selection never issues coverage. The same entry must have
// admitted its complete finite envelope before the first covered Root/helper.
extern "C" fn local_runtime_command_original_available() -> Bool = "actql_native_command_platform_available"

///|
#borrow(runtime, sqlite)
extern "C" fn local_runtime_member_read_current(
  runtime : NativeLocalPackagedRuntime,
  sqlite : @filesystem.NativeObservedComponentMember,
) -> Bool = "actql_native_filesystem_component_runtime_read_current"

///|
fn[T] local_runtime_stop(
  issue : NativeLocalPackagedRuntimeIssue,
) -> T raise LocalRuntimeStop {
  raise LocalRuntimeStop(issue)
}

///|
fn[T] local_runtime_result(
  result : Result[T, NativeLocalPackagedRuntimeIssue],
) -> T raise LocalRuntimeStop {
  match result {
    Ok(value) => value
    Err(issue) => local_runtime_stop(issue)
  }
}

///|
fn local_runtime_read_begin(
  runtime : NativeLocalPackagedRuntime,
  cleanup~ : Bool = false,
) -> Result[Unit, NativeLocalPackagedRuntimeIssue] {
  if !cleanup && runtime.closed {
    return Err(Changed)
  }
  if runtime.read_scope_entered {
    return Err(CleanupPending)
  }
  match local_runtime_enter_read(runtime, cleanup) {
    Err(issue) => Err(issue)
    Ok(_) => {
      // The retained SQLite witness belongs to this Runtime and the physical
      // Read entered above, whether this is the consumer or the Journal's loan.
      if !cleanup && runtime.original_read is Some(_) {
        guard runtime.command_sqlite_member is Some(sqlite) &&
          local_runtime_member_read_current(runtime, sqlite) else {
          return local_runtime_read_finish(
            runtime,
            Err(OriginalReadUnavailable),
          )
        }
      }
      Ok(())
    }
  }
}

///|
fn local_runtime_enter_read(
  runtime : NativeLocalPackagedRuntime,
  cleanup : Bool,
) -> Result[Unit, NativeLocalPackagedRuntimeIssue] {
  if runtime.original_resources is Some(resources) {
    guard runtime.original_read is Some((host, original)) else {
      return Err(OriginalReadUnavailable)
    }
    if !cleanup {
      match host.observe_local_host_consuming_read_scope(resources, original) {
        Err(issue) => return Err(OriginalHostResources(issue))
        // The original Journal owns this already entered frame. Runtime
        // observations neither reenter it nor acknowledge its eventual leave.
        Ok(@arena.ReadEntered) => return Ok(())
        Ok(@arena.ReadUnentered) => ()
      }
    }
    let entered = if cleanup {
      host.enter_local_host_cleanup(resources, @arena.HostRead)
    } else {
      host.enter_local_host_phase(resources, @arena.HostRead)
    }
    return match entered {
      Err(issue) => Err(OriginalHostResources(issue))
      Ok(_) => {
        runtime.read_scope_entered = true
        Ok(())
      }
    }
  }
  match runtime.original_read {
    None => Ok(())
    Some((host, original)) => {
      let result = if cleanup {
        host.enter_domain_original_read_cleanup(original)
      } else {
        host.enter_domain_original_read(original)
      }
      match result {
        Err(issue) => Err(OriginalRead(issue))
        Ok(_) => {
          runtime.read_scope_entered = true
          Ok(())
        }
      }
    }
  }
}

///|
// Keep a failed leave with this same runtime. Normal operations cannot enter
// again; close retries that original leave before starting cleanup.
fn[T] local_runtime_read_finish(
  runtime : NativeLocalPackagedRuntime,
  result : Result[T, NativeLocalPackagedRuntimeIssue],
) -> Result[T, NativeLocalPackagedRuntimeIssue] {
  if runtime.read_scope_entered {
    guard runtime.original_read is Some((host, original)) else {
      return Err(CleanupPending)
    }
    let left = match runtime.original_resources {
      Some(resources) =>
        host
        .leave_local_host_phase(resources)
        .map_err(issue => OriginalHostResources(issue))
      None =>
        host
        .leave_domain_original_read(original)
        .map_err(issue => OriginalRead(issue))
    }
    match left {
      Err(issue) => return Err(issue)
      Ok(_) => runtime.read_scope_entered = false
    }
  }
  result
}

///|
fn local_runtime_empty(
  original_read : (@arena.InstalledArenaHost, @arena.InstalledArenaOriginalRead)?,
  original_resources~ : @arena.InstalledArenaLocalHostResources? = None,
  command_preparation~ : Bool = false,
) -> NativeLocalPackagedRuntime {
  {
    manifest: None,
    assets: None,
    installed_contracts: None,
    query_contracts: None,
    roots: [],
    directories: [],
    witnesses: [],
    reader: None,
    reader_open_failure: None,
    root_open_failure: None,
    verification: None,
    original_read,
    original_resources,
    command_preparation,
    selection: None,
    product: None,
    read_scope_entered: false,
    sqlite: "",
    crypto: "",
    command_sqlite_member: None,
    command_crypto_member: None,
    command_model_http_member: None,
    model_http_load: None,
    ready: false,
    closed: false,
  }
}

///|
fn local_runtime_path_valid(root_path : String) -> Bool {
  root_path.has_prefix("/") &&
  root_path.length() <= 4096 &&
  !root_path.contains("\u{0000}") &&
  !root_path.has_suffix("/") &&
  !root_path.contains("//") &&
  !root_path.split("/").any(part => part == "." || part == "..")
}

///|
// Retain the acquired Root before observing its namespace so that even a
// failed temporary namespace close stays with the original cleanup carrier.
fn local_runtime_retain_root(
  runtime : NativeLocalPackagedRuntime,
  root : @filesystem.Root,
) -> Unit raise LocalRuntimeStop {
  runtime.roots.push(root)
  if runtime.original_resources is Some(_) {
    root.require_current_original_read().map_err(issue => Physical(issue))
    |> local_runtime_result
  }
  let original = root.observe_directory().map_err(issue => Physical(issue))
    |> local_runtime_result
  runtime.directories.push(original)
}

///|
fn local_runtime_read_member(
  runtime : NativeLocalPackagedRuntime,
  root : @filesystem.Root,
  name : String,
  bytes : Int64,
  hash : String,
  collect : Bool,
  expected_mode~ : Int32? = None,
  allow_empty~ : Bool = false,
) -> String raise LocalRuntimeStop {
  let original = local_runtime_observe_member(
    root,
    name,
    bytes,
    collect,
    expected_mode~,
    allow_empty~,
  )
  let body = local_runtime_read_observed_member(
    runtime,
    original,
    bytes,
    Some(hash),
    collect,
  )
  runtime.witnesses.push(original)
  body
}

///|
fn local_runtime_observe_member(
  root : @filesystem.Root,
  name : String,
  bytes : Int64,
  collect : Bool,
  expected_mode~ : Int32? = None,
  allow_empty~ : Bool = false,
) -> @filesystem.NativeFileObservation raise LocalRuntimeStop {
  let original = root.observe_file(name).map_err(issue => Physical(issue))
    |> local_runtime_result
  let generation = original.generation().map_err(issue => Physical(issue))
    |> local_runtime_result
  if bytes < (if allow_empty { 0L } else { 1L }) ||
    generation.size != bytes ||
    bytes > 67108864L ||
    (collect && bytes > 65536L) {
    local_runtime_stop(Limit)
  }
  if expected_mode is Some(mode) &&
    (original.mode().map_err(issue => Physical(issue)) |> local_runtime_result) !=
    mode {
    local_runtime_stop(Changed)
  }
  original
}

///|
fn local_runtime_read_observed_member(
  runtime : NativeLocalPackagedRuntime,
  original : @filesystem.NativeFileObservation,
  bytes : Int64,
  hash : String?,
  collect : Bool,
) -> String raise LocalRuntimeStop {
  let reader = match original.open_reader_with_custody() {
    Ok(reader) => reader
    Err(failure) => {
      runtime.reader_open_failure = Some(failure)
      local_runtime_stop(Physical(failure.issue()))
    }
  }
  runtime.reader = Some(reader)
  native_timing_count(16)
  // Hash every member through the shared bounded incremental implementation.
  // Physical failures retain this original Reader for the existing cleanup.
  let hasher = hash.map(_ => @sha.hasher())
  // Reader.next returns owned immutable Bytes, independently of its C scratch.
  // Keep a complete metadata chunk directly. Short reads use one destination
  // bounded by the admitted size, rather than growing a byte-at-a-time Array.
  let mut retained : Bytes? = if collect && bytes == 0L {
    Some(b"")
  } else {
    None
  }
  let mut partial : FixedArray[Byte]? = None
  let mut copied = 0
  let mut done = false
  while !done {
    let chunk = reader.next(65536).map_err(issue => Physical(issue))
      |> local_runtime_result
    if !chunk.bytes.is_empty() && hasher is Some(hasher) {
      // Attribute the digest transform separately from Reader and component
      // preparation. Empty EOF chunks add no digest work.
      native_timing_begin(31)
      defer native_timing_end(31)
      @sha.update(hasher, chunk.bytes) catch {
        _ => local_runtime_stop(Limit)
      }
    }
    if collect && !chunk.bytes.is_empty() {
      let length = chunk.bytes.length()
      if length > bytes.to_int() - copied {
        local_runtime_stop(Limit)
      }
      if copied == 0 && length == bytes.to_int() {
        retained = Some(chunk.bytes)
      } else {
        let body = partial.unwrap_or_else(() => {
          let body : FixedArray[Byte] = FixedArray::make(bytes.to_int(), 0)
          partial = Some(body)
          body
        })
        body.blit_from_bytes(copied, chunk.bytes, 0, length)
      }
      copied += length
    }
    done = chunk.eof
  }
  // Compare the real opened Reader with the same full original stat before
  // acknowledging finish. On refusal runtime still retains this exact Reader.
  original.check_reader(reader).map_err(issue => Physical(issue))
  |> local_runtime_result
  reader.finish().map_err(issue => Physical(issue)) |> local_runtime_result
  runtime.reader = None
  if hasher is Some(hasher) && hash is Some(hash) {
    let digest = {
      native_timing_begin(31)
      defer native_timing_end(31)
      @sha.finish_hex(hasher) catch {
        _ => local_runtime_stop(Limit)
      }
    }
    if digest != hash {
      local_runtime_stop(Changed)
    }
  }
  original.check_current().map_err(issue => Physical(issue))
  |> local_runtime_result
  if collect {
    if copied.to_int64() != bytes {
      local_runtime_stop(Changed)
    }
    let body = retained.unwrap_or_else(() => {
      Bytes::from_array(
        partial.unwrap_or_else(() => local_runtime_stop(Changed)),
      )
    })
    @utf8.decode(body) catch {
      _ => local_runtime_stop(InvalidManifest)
    }
  } else {
    ""
  }
}

///|
/// Same finite recipe and bounded no-follow/generation-pinned reads as the
/// existing packaged CLI. This observes files; it does not adopt configuration,
/// load a library, grant authority, acquire a Source or create a Run.
pub fn open_native_local_packaged_runtime(
  root_path : String,
  source_sha : String,
  platform : String,
  manifest_sha256 : String,
) -> Result[NativeLocalPackagedRuntime, NativeLocalPackagedRuntimeOpenIssue] {
  if !local_runtime_path_valid(root_path) {
    return Err(Refused(InvalidInput))
  }
  let root = match @filesystem.open_root(root_path) {
    Ok(value) => value
    Err(issue) => return Err(Refused(Physical(issue)))
  }
  let runtime = local_runtime_empty(None)
  local_runtime_finish_open(
    runtime,
    local_runtime_capture(
      runtime, root, root_path, source_sha, platform, manifest_sha256,
    ),
  )
}

///|
/// Trusted installed supplier only. This borrows the same joined original;
/// it creates no Ledger, budget, profile or read authority. The outer owner
/// retains it through all Runtime/asset aliases and closes it only afterward.
/// Missing supply never falls back to the legacy Root constructor.
pub fn open_native_local_packaged_runtime_in_original_read(
  original_read : (@arena.InstalledArenaHost, @arena.InstalledArenaOriginalRead)?,
  root_path : String,
  source_sha : String,
  platform : String,
  manifest_sha256 : String,
  diagnostic_ceiling : Int32,
  command_preparation~ : Bool = false,
  verification_root~ : String? = None,
) -> Result[NativeLocalPackagedRuntime, NativeLocalPackagedRuntimeOpenIssue] {
  guard original_read is Some((host, original)) else {
    return Err(Refused(OriginalReadUnavailable))
  }
  if !local_runtime_path_valid(root_path) || diagnostic_ceiling <= 0 {
    return Err(Refused(InvalidInput))
  }
  if command_preparation && !local_runtime_command_original_available() {
    return Err(Refused(OriginalReadUnavailable))
  }
  match host.enter_domain_original_read(original) {
    Err(issue) => return Err(Refused(OriginalRead(issue)))
    Ok(_) => ()
  }
  // The Runtime itself is managed by this context. Its close acknowledges its
  // Roots/readers, not its own last alias or the outer original-read carrier.
  let runtime = local_runtime_empty(original_read, command_preparation~)
  runtime.read_scope_entered = true
  let result = match
    @filesystem.open_root_in_current_read_context_with_custody(
      root_path, diagnostic_ceiling,
    ) {
    Ok(root) =>
      local_runtime_capture(
        runtime,
        root,
        root_path,
        source_sha,
        platform,
        manifest_sha256,
        verification_root=if command_preparation {
          verification_root.map(path => (path, diagnostic_ceiling))
        } else {
          None
        },
      )
    Err(failure) => {
      let issue : NativeLocalPackagedRuntimeIssue = Physical(failure.issue())
      runtime.root_open_failure = Some(failure)
      Err(issue)
    }
  }
  local_runtime_finish_open(runtime, result)
}

///|
/// The same already claimed Host pair owns every Read phase in this Runtime.
/// The caller retains all three originals; no available-pair read, replacement
/// consumer or legacy Root is selected when this entrance refuses.
pub fn open_native_local_packaged_runtime_in_original_host_resources(
  original : (
    @arena.InstalledArenaHost,
    @arena.InstalledArenaOriginalRead,
    @arena.InstalledArenaLocalHostResources,
  )?,
  root_path : String,
  source_sha : String,
  platform : String,
  manifest_sha256 : String,
  diagnostic_ceiling : Int32,
) -> Result[NativeLocalPackagedRuntime, NativeLocalPackagedRuntimeOpenIssue] {
  guard original is Some((host, read, resources)) else {
    return Err(Refused(OriginalReadUnavailable))
  }
  if !local_runtime_path_valid(root_path) || diagnostic_ceiling <= 0 {
    return Err(Refused(InvalidInput))
  }
  match host.require_local_host_consuming_read_current(resources, read) {
    Err(issue) => return Err(Refused(OriginalHostResources(issue)))
    Ok(_) => ()
  }
  match host.enter_local_host_phase(resources, @arena.HostRead) {
    Err(issue) => return Err(Refused(OriginalHostResources(issue)))
    Ok(_) => ()
  }
  let runtime = local_runtime_empty(
    Some((host, read)),
    original_resources=Some(resources),
  )
  runtime.read_scope_entered = true
  let result = match
    @filesystem.open_root_in_current_read_context_with_custody(
      root_path, diagnostic_ceiling,
    ) {
    Ok(root) =>
      local_runtime_capture(
        runtime, root, root_path, source_sha, platform, manifest_sha256,
      )
    Err(failure) => {
      runtime.root_open_failure = Some(failure)
      Err(Physical(failure.issue()))
    }
  }
  local_runtime_finish_open(runtime, result)
}

///|
fn local_runtime_capture(
  runtime : NativeLocalPackagedRuntime,
  root : @filesystem.Root,
  root_path : String,
  source_sha : String,
  platform : String,
  manifest_sha256 : String,
  verification_root~ : (String, Int32)? = None,
) -> Result[NativeLocalPackagedRuntime, NativeLocalPackagedRuntimeIssue] {
  let result = try {
    local_runtime_retain_root(runtime, root)
    let generation = local_runtime_result(
      root
      .inspect_generation("local-runtime.json")
      .map_err(issue => Physical(issue)),
    ).unwrap_or_else(() => local_runtime_stop(Changed))
    let wire = local_runtime_read_member(
      runtime,
      root,
      "local-runtime.json",
      generation.size,
      manifest_sha256,
      true,
    )
    let manifest = @host.admit_client_native_local_runtime(
        wire, source_sha, platform, manifest_sha256,
      ).map_err(_ => InvalidManifest)
      |> local_runtime_result
    runtime.manifest = Some(manifest)
    runtime.selection = Some((root_path, source_sha, platform, manifest_sha256))
    // The existing admitted member Owner emits licenses, libraries, then
    // assets. Retain each group's original parent once, not once per file.
    // This is capture-local Root reuse, never a cached current/Allow result.
    let mut parent_name = ""
    let mut parent = root
    let members = @host.client_native_local_runtime_members(manifest)
    for entry in members {
      let parts = entry.path.split("/").map(part => part.to_owned()).to_array()
      if parts[0] != parent_name {
        parent = match runtime.original_read {
          None =>
            root.open_child(parts[0]).map_err(issue => Physical(issue))
            |> local_runtime_result
          Some(_) =>
            match root.open_child_with_custody(parts[0]) {
              Ok(value) => value
              Err(failure) => {
                runtime.root_open_failure = Some(failure)
                local_runtime_stop(Physical(failure.issue()))
              }
            }
        }
        local_runtime_retain_root(runtime, parent)
        parent_name = parts[0]
      }
      let original = local_runtime_observe_member(
        parent,
        parts[1],
        entry.bytes,
        parts[0] == "data",
      )
      runtime.witnesses.push(original)
    }
    let record = local_runtime_generation_record(
      runtime, verification_root, manifest_sha256, members,
    )
    let reuse = match (runtime.verification, record) {
      (Some(owner), Some(record)) =>
        local_runtime_read_verification(runtime, owner, record)
      _ => false
    }
    let bodies : Map[String, String] = Map([])
    for index, entry in members {
      let original = runtime.witnesses[index + 1]
      let collect = entry.path.has_prefix("data/")
      let body = local_runtime_read_observed_member(
        runtime,
        original,
        entry.bytes,
        if reuse {
          None
        } else {
          Some(entry.sha256)
        },
        collect,
      )
      if collect {
        bodies[entry.role] = body
      }
      let command_kind = match entry.role {
        "sqlite" => 1
        "crypto" => 2
        "model-http" => 3
        _ => 0
      }
      if runtime.original_read is Some(_) && command_kind != 0 {
        let component = original
          .command_component_member(
            command_kind,
            source_sha,
            manifest_sha256,
            entry.sha256,
          )
          .map_err(issue => Physical(issue))
          |> local_runtime_result
        if !local_runtime_bind_command_member(runtime, component) {
          local_runtime_stop(Changed)
        }
        match command_kind {
          1 => runtime.command_sqlite_member = Some(component)
          2 => runtime.command_crypto_member = Some(component)
          _ => runtime.command_model_http_member = Some(component)
        }
      }
      if entry.role == "sqlite" {
        runtime.sqlite = root_path + "/" + entry.path
      }
      if entry.role == "crypto" {
        runtime.crypto = root_path + "/" + entry.path
      }
    }
    let assets : @host.ClientLocalProductAssets = {
      environment: bodies.get("environment").unwrap(),
      registry: bodies.get("registry").unwrap(),
      values: bodies.get("values").unwrap(),
      fragment: bodies.get("fragment").unwrap(),
      ordered: bodies.get("ordered"),
      result_policy: bodies.get("result-policy").unwrap(),
    }
    let installed_contracts = match
      @local.prepare_installed_sequence_contracts(
        assets.registry,
        assets.values,
        Some(assets.fragment),
        assets.ordered,
      ) {
      Ok(value) => value
      Err(_) => local_runtime_stop(InvalidManifest)
    }
    runtime.assets = Some(assets)
    runtime.installed_contracts = Some(installed_contracts)
    runtime.query_contracts = match
      (bodies.get("query"), bodies.get("query-evidence")) {
      (Some(query), Some(evidence)) => Some((query, evidence))
      (None, None) => None
      _ => local_runtime_stop(InvalidManifest)
    }
    runtime.ready = true
    match runtime.local_runtime_check_originals() {
      Ok(_) => {
        if runtime.verification is Some(owner) {
          if reuse {
            local_runtime_close_verification(runtime) |> local_runtime_result
          } else {
            owner.pending = record
          }
        }
        Ok(runtime)
      }
      Err(issue) => Err(issue)
    }
  } catch {
    LocalRuntimeStop(issue) => Err(issue)
  }
  result
}

///|
fn local_runtime_finish_open(
  runtime : NativeLocalPackagedRuntime,
  result : Result[NativeLocalPackagedRuntime, NativeLocalPackagedRuntimeIssue],
) -> Result[NativeLocalPackagedRuntime, NativeLocalPackagedRuntimeOpenIssue] {
  match local_runtime_read_finish(runtime, result) {
    Ok(value) => Ok(value)
    Err(issue) =>
      if runtime.close() is Ok(_) {
        Err(Refused(issue))
      } else {
        Err(Pending(runtime, issue))
      }
  }
}

///|
/// Verify both original named directories and opened file witnesses. An open
/// fd in a renamed package is not the package currently at its original path.
pub fn NativeLocalPackagedRuntime::check_current(
  self : NativeLocalPackagedRuntime,
) -> Result[Unit, NativeLocalPackagedRuntimeIssue] {
  match local_runtime_read_begin(self) {
    Err(issue) => {
      self.ready = false
      return Err(issue)
    }
    Ok(_) => ()
  }
  let result = local_runtime_read_finish(
    self,
    self.local_runtime_check_originals(),
  )
  if result is Err(_) {
    // A failed actual observation spends this admitted snapshot. Restoring a
    // cheap lifetime alone cannot revive its metadata; close keeps all duties.
    self.ready = false
  }
  result
}

///|
/// Join the same already admitted Runtime Read to its same-Host consuming pair.
/// No Root, manifest, child, claim or byte allowance is recreated. The original
/// available Read may have observed the selected SQLite path before its one
/// consuming claim; every Runtime alias remains in that original inventory.
/// This exchange is one-shot and retains the pair even if its lifetime check
/// fails. Missing/foreign originals never select legacy reads.
pub fn NativeLocalPackagedRuntime::bind_original_host_resources(
  self : NativeLocalPackagedRuntime,
  resources : @arena.InstalledArenaLocalHostResources,
) -> Result[Unit, NativeLocalPackagedRuntimeIssue] {
  if !self.ready ||
    self.closed ||
    self.read_scope_entered ||
    self.original_resources is Some(_) ||
    self.reader is Some(_) ||
    self.reader_open_failure is Some(_) ||
    self.root_open_failure is Some(_) {
    return Err(Changed)
  }
  guard self.original_read is Some((host, read)) else {
    return Err(OriginalReadUnavailable)
  }
  match host.require_local_host_consuming_read_current(resources, read) {
    Err(issue) => return Err(OriginalHostResources(issue))
    Ok(_) => ()
  }
  self.original_resources = Some(resources)
  // Joining the same acquired Read to its consuming pair changes no package
  // file. The command keeps the observed immutable package and actual lifetime;
  // the separate unscoped constructor retains its explicit current check.
  if self.command_preparation {
    self.local_runtime_require_live()
  } else {
    self.check_current()
  }
}

///|
fn NativeLocalPackagedRuntime::local_runtime_check_originals(
  self : NativeLocalPackagedRuntime,
) -> Result[Unit, NativeLocalPackagedRuntimeIssue] {
  match self.local_runtime_require_live() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  // Count actual full package-witness passes after the cheap lifetime gate,
  // separately from metadata accesses and individual filesystem operations.
  native_timing_count(59)
  if self.original_resources is Some(_) {
    for root in self.roots {
      match root.require_current_original_read() {
        Err(issue) => return Err(Physical(issue))
        Ok(_) => ()
      }
    }
  }
  for directory in self.directories {
    match directory.check_current() {
      Err(issue) => return Err(Physical(issue))
      Ok(_) => ()
    }
  }
  for original in self.witnesses {
    match original.check_current() {
      Err(issue) => return Err(Physical(issue))
      Ok(_) => ()
    }
  }
  match self.local_runtime_product_current() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  if self.original_read is Some((host, original)) {
    let current = match self.original_resources {
      Some(resources) =>
        host
        .require_local_host_consuming_read_current(resources, original)
        .map_err(issue => OriginalHostResources(issue))
      None =>
        host
        .require_domain_original_read_current(original)
        .map_err(issue => OriginalRead(issue))
    }
    match current {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
  }
  Ok(())
}

///|
// The already admitted immutable metadata keeps the same actual Read/Library
// lifetime. Pure getters do not walk package witnesses or rehash its members.
fn NativeLocalPackagedRuntime::local_runtime_require_live(
  self : NativeLocalPackagedRuntime,
) -> Result[Unit, NativeLocalPackagedRuntimeIssue] {
  if !self.ready ||
    self.closed ||
    self.reader is Some(_) ||
    self.reader_open_failure is Some(_) ||
    self.root_open_failure is Some(_) {
    return Err(Changed)
  }
  if self.original_read is Some((host, original)) {
    let current = match self.original_resources {
      Some(resources) =>
        host
        .require_local_host_consuming_read_current(resources, original)
        .map_err(issue => OriginalHostResources(issue))
      None =>
        host
        .require_domain_original_read_current(original)
        .map_err(issue => OriginalRead(issue))
    }
    match current {
      Err(issue) => {
        self.ready = false
        return Err(issue)
      }
      Ok(_) => ()
    }
  }
  Ok(())
}

///|
pub fn NativeLocalPackagedRuntime::manifest(
  self : NativeLocalPackagedRuntime,
) -> Result[@host.ClientNativeLocalRuntime, NativeLocalPackagedRuntimeIssue] {
  match local_runtime_read_begin(self) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let result = self
    .local_runtime_require_live()
    .bind(_ => {
      match self.manifest {
        Some(value) => Ok(value)
        None => Err(InvalidManifest)
      }
    })
  local_runtime_read_finish(self, result)
}

///|
pub fn NativeLocalPackagedRuntime::assets(
  self : NativeLocalPackagedRuntime,
) -> Result[@host.ClientLocalProductAssets, NativeLocalPackagedRuntimeIssue] {
  match local_runtime_read_begin(self) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let result = self
    .local_runtime_require_live()
    .bind(_ => {
      match self.assets {
        Some(value) => Ok(value)
        None => Err(InvalidManifest)
      }
    })
  local_runtime_read_finish(self, result)
}

///|
/// The same immutable installed DATA admitted by this physical Runtime owner.
/// Current-file checks and cleanup remain on that owner; this grants no Run.
pub fn NativeLocalPackagedRuntime::installed_assets(
  self : NativeLocalPackagedRuntime,
) -> Result[
  (@host.ClientLocalProductAssets, @local.ClientInstalledSequenceContracts),
  NativeLocalPackagedRuntimeIssue,
] {
  match local_runtime_read_begin(self) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let result = self
    .local_runtime_require_live()
    .bind(_ => {
      match (self.assets, self.installed_contracts) {
        (Some(assets), Some(contracts)) => Ok((assets, contracts))
        _ => Err(InvalidManifest)
      }
    })
  local_runtime_read_finish(self, result)
}

///|
/// Optional original Query protocol members of this SAME physical Runtime.
/// No default body or repository lookup substitutes for a missing old profile.
/// The strings remain borrowed immutable DATA, not Source/Account authority.
pub fn NativeLocalPackagedRuntime::query_contract_assets(
  self : NativeLocalPackagedRuntime,
) -> Result[(String, String)?, NativeLocalPackagedRuntimeIssue] {
  match local_runtime_read_begin(self) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let result = self.local_runtime_require_live().map(_ => self.query_contracts)
  local_runtime_read_finish(self, result)
}

///|
pub fn NativeLocalPackagedRuntime::library_paths(
  self : NativeLocalPackagedRuntime,
) -> Result[(String, String), NativeLocalPackagedRuntimeIssue] {
  match local_runtime_read_begin(self) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let current = if self.command_preparation {
    self.local_runtime_require_live()
  } else {
    self.local_runtime_check_originals()
  }
  let result = current.map(_ => (self.sqlite, self.crypto))
  local_runtime_read_finish(self, result)
}

///|
/// Success is recorded after each actual close. A failed reader/root remains
/// held by this projection for retry; successful roots are never closed twice.
pub fn NativeLocalPackagedRuntime::close(
  self : NativeLocalPackagedRuntime,
) -> Result[Unit, NativeLocalPackagedRuntimeIssue] {
  if self.closed {
    return Ok(())
  }
  if self.read_scope_entered {
    match local_runtime_read_finish(self, Ok(())) {
      Err(_) => return Err(CleanupPending)
      Ok(_) => ()
    }
  }
  if self.close_model_http_calls() is Err(_) {
    return Err(CleanupPending)
  }
  match local_runtime_read_begin(self, cleanup=true) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let result = local_runtime_read_finish(
    self,
    self.local_runtime_close_originals(),
  )
  if result is Ok(_) {
    self.closed = true
  }
  result
}

///|
// Root/Reader acknowledgement only. The outer installer must drop this
// Runtime and every escaped asset/result alias before closing original_read.
// Closing that carrier here would try to retire our own live managed receiver.
fn NativeLocalPackagedRuntime::local_runtime_close_originals(
  self : NativeLocalPackagedRuntime,
) -> Result[Unit, NativeLocalPackagedRuntimeIssue] {
  self.ready = false
  match self.model_http_load {
    Some(Ok(loaded)) =>
      if loaded.calls is Some(_) || loaded.library.close_checked() is Err(_) {
        return Err(CleanupPending)
      }
    Some(Err(@http.CleanupRequired(failure))) =>
      if failure.retry_cleanup() is Err(_) {
        return Err(CleanupPending)
      }
    Some(Err(@http.RefusedBeforeAcquisition(_))) | None => ()
  }
  self.model_http_load = None
  if self.reader_open_failure is Some(failure) {
    if failure.retry_cleanup() is Err(_) {
      return Err(CleanupPending)
    }
    self.reader_open_failure = None
  }
  if self.reader is Some(reader) {
    if reader.close() is Err(_) {
      return Err(CleanupPending)
    }
    self.reader = None
  }
  if self.root_open_failure is Some(failure) {
    if failure.retry_cleanup() is Err(_) {
      return Err(CleanupPending)
    }
    self.root_open_failure = None
  }
  if local_runtime_close_verification(self) is Err(_) {
    return Err(CleanupPending)
  }
  while !self.roots.is_empty() {
    let root = self.roots[self.roots.length() - 1]
    if root.close() is Err(_) {
      return Err(CleanupPending)
    }
    ignore(self.roots.pop())
  }
  // Drop transient observations/material only after every original physical
  // close is acknowledged. Pending cleanup above keeps the same references.
  self.witnesses.clear()
  self.directories.clear()
  self.manifest = None
  self.assets = None
  self.installed_contracts = None
  self.query_contracts = None
  self.selection = None
  self.product = None
  self.sqlite = ""
  self.crypto = ""
  Ok(())
}

///|
#borrow(runtime, component)
extern "C" fn local_runtime_bind_command_member(
  runtime : NativeLocalPackagedRuntime,
  component : @filesystem.NativeObservedComponentMember,
) -> Bool = "actql_native_client_bind_component_runtime"

///|
/// The exact two already hashed members of this same retained Runtime. These
/// observations cannot issue initial control coverage or permit a load without
/// the original trusted command bootstrap. Retain this Runtime through all
/// component users; normal close/current rules remain unchanged.
pub fn NativeLocalPackagedRuntime::command_library_members(
  self : NativeLocalPackagedRuntime,
) -> Result[
  (
    @filesystem.NativeObservedComponentMember,
    @filesystem.NativeObservedComponentMember,
  ),
  NativeLocalPackagedRuntimeIssue,
] {
  let current = if self.command_preparation {
    self.local_runtime_require_live()
  } else {
    self.check_current()
  }
  match current {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard self.command_sqlite_member is Some(sqlite) &&
    self.command_crypto_member is Some(crypto) else {
    return Err(Changed)
  }
  Ok((sqlite, crypto))
}

///|
pub(all) enum NativeLocalModelHttpIssue {
  Runtime(NativeLocalPackagedRuntimeIssue)
  Unavailable
  Load(@http.NativeHttpIssue)
}

///|
/// Borrow one command-owned Library. Subsequent attempts reuse this exact
/// result; each entered call must use its own Client under the same Read.
/// The Runtime keeps the Library or its first load failure through close.
/// Only Model preparation should request this optional component.
pub fn NativeLocalPackagedRuntime::borrow_model_http_library(
  self : NativeLocalPackagedRuntime,
  diagnostic_ceiling : Int32,
) -> Result[@http.Library, NativeLocalModelHttpIssue] {
  guard self.command_model_http_member is Some(component) else {
    return Err(Unavailable)
  }
  match local_runtime_read_begin(self) {
    Err(issue) => return Err(Runtime(issue))
    Ok(_) => ()
  }
  let result = self
    .local_runtime_check_originals()
    .bind(_ => {
      if self.model_http_load is Some(original) {
        return Ok(original)
      }
      // Retain the Model-only list head and load result before opening curl.
      guard self.original_read is Some((host, read)) &&
        @execution.preparation_representation_cost({
          record_headers: 3L,
          reference_slots: 4L,
          scalar_words: 1L,
          owned_utf16_units: 0L,
          owned_wire_bytes: 0L,
        })
        is Some(cost) else {
        return Err(OriginalReadUnavailable)
      }
      let (header, _, _, _, pointer) = @bootstrap.native_managed_value_layout()
      host
      .prepare_domain_original_read_retained_construction(
        read,
        cost,
        cost,
        header + 3L * pointer,
      )
      .map_err(issue => NativeLocalPackagedRuntimeIssue::OriginalRead(issue))
      .map(_ => {
        let original = @http.load_command_model_library_with_custody(
          component, diagnostic_ceiling,
        ).map(library => { library, calls: None, stopping: false, })
        self.model_http_load = Some(original)
        original
      })
    })
  let left = local_runtime_read_finish(self, Ok(()))
  match result {
    Err(issue) => Err(Runtime(issue))
    Ok(Err(@http.RefusedBeforeAcquisition(issue))) => Err(Load(issue))
    Ok(Err(@http.CleanupRequired(failure))) => Err(Load(failure.issue()))
    Ok(Ok(loaded)) =>
      if loaded.stopping {
        Err(Unavailable)
      } else {
        left.map(_ => loaded.library).map_err(issue => Runtime(issue))
      }
  }
}
