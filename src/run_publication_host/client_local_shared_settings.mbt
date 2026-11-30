///|
/// Physical observations made by the retained installation owner.
pub(all) struct ClientLocalSharedSettingsCustody {
  initialization : Bytes
  configuration : Bytes
  journal : Bytes
  configuration_generation : (UInt64, UInt64, Int64)
  journal_generation : (UInt64, UInt64, Int64)
}

///|
/// Existing physical and Account originals lent with this settings manifest.
pub(all) struct ClientLocalSharedSettingsContext {
  account : @authorization.AdmittedAccountConfiguration
  account_original : Bytes
  physical : ClientLocalInitializationPhysical
  installation : ClientLocalJournalInstallationOriginal
  managed : ClientLocalOriginalManagedRoot
}

///|
/// Bounded targets from the original adoption. This is preflight DATA.
struct ClientLocalSharedSettingsCandidates {
  context : ClientLocalSharedSettingsContext
  manifest : Bytes
  adoption : ClientJournalPhysicalExactRow
  files : Array[ClientLocalOriginalConfigurationFile]
}

///|
/// One original file opened through the held source directory.
pub(all) struct ClientLocalSharedSettingsFile {
  source_root : (UInt64, UInt64)
  original : ClientLocalOriginalConfigurationFile
  body : Bytes
}

///|
/// Configuration file custody established inside the original Read. This
/// holder carries neither a decoded role nor an authorization decision.
struct ClientLocalSharedSettingsOriginal {
  context : ClientLocalSharedSettingsContext
  manifest : Bytes
  files : Array[(String, Bytes)]
}

///|
/// Exact preimages for the freshly observed shared source files. This
/// retains no database claim, COMMIT or physical return.
struct ClientLocalSharedFirstSettingsOriginal {
  original : ClientLocalSharedSettingsOriginal
  initialization : Bytes
}

///|
pub fn client_local_shared_first_settings_originals(
  first : ClientLocalSharedFirstSettingsOriginal,
) -> (ClientLocalSharedSettingsOriginal, Bytes) {
  (first.original, first.initialization)
}

///|
/// Existing record coordinates and exact gen-zero bodies for the shared
/// initializer. The caller attaches these to its original first Write.
pub fn client_local_shared_first_settings_writes(
  first : ClientLocalSharedFirstSettingsOriginal,
) -> Array[ClientJournalPhysicalMutation] {
  let write = (key, body) => {
    target: { namespace_name: CLIENT_LOCAL_SETTINGS_NAMESPACE, key, },
    expected_revision: None,
    body,
  }
  let result = [
    write(CLIENT_LOCAL_SETTINGS_MANIFEST_KEY, first.original.manifest),
  ]
  for (name, body) in first.original.files {
    result.push(write(CLIENT_LOCAL_SETTINGS_FILE_KEY_PREFIX + name, body))
  }
  result
}

///|
pub fn client_local_shared_settings_original_manifest(
  original : ClientLocalSharedSettingsOriginal,
) -> Bytes {
  original.manifest
}

///|
pub fn client_local_shared_settings_original_context(
  original : ClientLocalSharedSettingsOriginal,
) -> ClientLocalSharedSettingsContext {
  original.context
}

///|
pub fn client_local_shared_settings_operator_file_names(
  original : ClientLocalSharedSettingsOriginal,
) -> Array[String] {
  original.files.filter_map(file => {
    if shared_settings_files.contains(file.0) {
      None
    } else {
      Some(file.0)
    }
  })
}

///|
pub fn client_local_shared_settings_original_body(
  original : ClientLocalSharedSettingsOriginal,
  name : String,
) -> Bytes? {
  original.files.iter().find_first(file => file.0 == name).map(file => file.1)
}

///|
pub(all) enum ClientLocalSharedSettingsIssue[E] {
  ChangedSharedSettings
  SharedSettingsObservation(E)
}

///|
/// The original caller's active Read and funded original-file receiver.
pub(all) struct ClientLocalSharedSettingsReadPort[Store, E] {
  current : (Store) -> Result[Unit, E]
  count_rows : (Store, String, Int) -> Result[Int, E]
  match_exact : (Store, Array[ClientJournalPhysicalExactRow]) -> Result[Bool, E]
  read_file : (Store, ClientLocalOriginalConfigurationFile) -> Result[
    ClientLocalSharedSettingsFile,
    E,
  ]
  fund_rows : (Store, Int) -> Result[Unit, E]
  fund_contents : (Store, Int64) -> Result[Unit, E]
}

///|
/// The existing standard Local adoption's complete settings inventory.
/// Account custody is held separately under the same installation.
pub fn client_local_standard_settings_file_names() -> Array[String] {
  [
    "compute.json", "environment.json", "result-policy.json",
    "retention-policy.json", "retention.json", "run-policy-profile.json",
    "sdk-read.json", "store.json",
  ]
}

///|
let shared_settings_files : Array[String] = [
  "compute.json", "environment.json", "result-policy.json", "retention-policy.json",
  "retention.json", "run-policy-profile.json", "runtime.json", "sdk-read.json", "store.json",
]

///|
pub fn client_local_shared_settings_manifest_point() -> ClientJournalPhysicalBodyTarget {
  {
    key: {
      namespace_name: CLIENT_LOCAL_SETTINGS_NAMESPACE,
      key: CLIENT_LOCAL_SETTINGS_MANIFEST_KEY,
    },
    max_body_bytes: 8192L,
  }
}

///|
fn shared_settings_text(object : @decode.ObjectView, key : String) -> String? {
  @decode.required(object, key)
  .to_option()
  .bind(value => @decode.text(value).to_option())
}

///|
fn[T : @string.FromStr + Show] shared_settings_scalar(wire : String) -> T? {
  if wire.is_empty() || wire.length() > 20 {
    return None
  }
  let value : T = @string.from_str(wire) catch { _ => return None }
  if Show::to_string(value) == wire {
    Some(value)
  } else {
    None
  }
}

///|
// Shared candidates must also be usable by the existing Python file owner.
fn shared_settings_name(name : String) -> Bool {
  if name.is_empty() || name.length() > 128 || name == "." || name == ".." {
    return false
  }
  for index in 0..<name.length() {
    let c = name[index]
    if !((c >= 'a' && c <= 'z') ||
      (c >= 'A' && c <= 'Z') ||
      (c >= '0' && c <= '9') ||
      c == '-' ||
      c == '.' ||
      c == '_') {
      return false
    }
  }
  true
}

///|
fn shared_settings_extent_fits(name : String, size : Int64) -> Bool {
  size >= 0L &&
  size <= 65536L &&
  (
    !(name == "sdk-read.json" || name == "run-policy-profile.json") ||
    size <= 8192L
  )
}

///|
fn shared_settings_name_is_ordinary(name : String) -> Bool {
  shared_settings_name(name) &&
  name != "host.json" &&
  name != "effect-host-attestation.json" &&
  name != "effect-reviewer.json"
}

///|
fn shared_settings_file(
  cursor : @decode.Cursor,
) -> ClientLocalOriginalConfigurationFile? {
  guard @decode.closed_object(cursor, [
      "content_cid", "device", "inode", "name", "size",
    ])
    is Ok(fields) &&
    shared_settings_text(fields, "content_cid") is Some(content_cid) &&
    valid_client_request_cid(content_cid) &&
    shared_settings_text(fields, "name") is Some(name) &&
    shared_settings_name_is_ordinary(name) &&
    shared_settings_text(fields, "device").bind(shared_settings_scalar)
    is Some(device) &&
    shared_settings_text(fields, "inode").bind(shared_settings_scalar)
    is Some(inode) &&
    shared_settings_text(fields, "size").bind(shared_settings_scalar)
    is Some(size) &&
    shared_settings_extent_fits(name, size) else {
    return None
  }
  Some({ content_cid, device, inode, name, size, })
}

///|
fn read_shared_settings_manifest(
  body : Bytes,
) -> (
  Array[ClientLocalOriginalConfigurationFile],
  ClientLocalOriginalManagedRoot,
  Bytes,
)? {
  guard @source.parse_json_bytes_preserving(body, {
      max_input_bytes: 8192,
      max_nodes: 128,
      max_depth: 4,
    })
    is Ok(source) &&
    @decode.admit(source, {
      max_nodes: 128,
      max_depth: 4,
      max_string_bytes: 8192,
      max_total_string_bytes: 8192,
    })
    is Ok(cursor) &&
    @decode.closed_object(cursor, ["files", "managed_root", "version"])
    is Ok(fields) &&
    shared_settings_text(fields, "version") ==
    Some(CLIENT_LOCAL_SETTINGS_MANIFEST_VERSION) &&
    @decode.required(fields, "files") is Ok(files_cursor) &&
    @decode.elements(files_cursor) is Ok(items) &&
    items.length() == shared_settings_files.length() + 3 &&
    @decode.required(fields, "managed_root") is Ok(root) &&
    @decode.closed_object(root, ["device", "inode", "path"]) is Ok(root) &&
    shared_settings_text(root, "device").bind(shared_settings_scalar)
    is Some(device) &&
    shared_settings_text(root, "inode").bind(shared_settings_scalar)
    is Some(inode) &&
    shared_settings_text(root, "path") is Some(path) &&
    !path.is_empty() &&
    path.length() <= 4096 else {
    return None
  }
  let files : Array[ClientLocalOriginalConfigurationFile] = Array(
    capacity=items.length(),
  )
  for index in 0..<items.length() {
    guard shared_settings_file(items[index]) is Some(file) &&
      (index == 0 || files[index - 1].name.lexical_compare(file.name) < 0) else {
      return None
    }
    files.push(file)
  }
  let managed = { device, inode, path, }
  guard shared_settings_files.all(name => files.any(file => file.name == name)) &&
    encode_client_local_configuration_selection(
      files,
      Some(managed),
      8192,
      128,
      4,
    )
    is Ok(exact) &&
    exact == body else {
    return None
  }
  Some((files, managed, exact))
}

///|
fn shared_settings_roots_distinct(
  physical : ClientLocalInitializationPhysical,
  managed : ClientLocalOriginalManagedRoot,
) -> Bool {
  let identity = (managed.device, managed.inode)
  identity != physical.parent &&
  identity != physical.root &&
  identity != physical.source_root
}

///|
fn shared_settings_file_matches(
  file : ClientLocalSharedSettingsFile,
  target : ClientLocalOriginalConfigurationFile,
  source_root : (UInt64, UInt64),
) -> Bool {
  let actual = file.original
  file.source_root == source_root &&
  actual.name == target.name &&
  actual.device == target.device &&
  actual.inode == target.inode &&
  actual.size == target.size &&
  actual.content_cid == target.content_cid &&
  file.body.length().to_int64() == target.size &&
  "sha256:" + @sha.hex(file.body) == target.content_cid
}

///|
/// Prepare the immutable settings and initialization preimages of the
/// selected shared profile. The caller already owns all twelve observed
/// files; this performs no first-file selection or storage mutation.
pub fn seal_client_local_shared_settings_original(
  account : @authorization.AdmittedAccountConfiguration,
  account_original : Bytes,
  physical : ClientLocalInitializationPhysical,
  managed : ClientLocalOriginalManagedRoot,
  files : Array[ClientLocalSharedSettingsFile],
) -> Result[
  ClientLocalSharedFirstSettingsOriginal,
  ClientLocalJournalAdoptionIssue,
] {
  if files.length() != shared_settings_files.length() + 3 ||
    managed.path.is_empty() ||
    managed.path.length() > 4096 ||
    !shared_settings_roots_distinct(physical, managed) ||
    !account.retains_original_bytes(account_original) {
    return Err(ChangedOriginal)
  }
  let ordered = files.copy()
  ordered.sort_by((left, right) => {
    left.original.name.lexical_compare(right.original.name)
  })
  let metadata : Array[ClientLocalOriginalConfigurationFile] = []
  let bodies : Array[(String, Bytes)] = []
  for index in 0..<ordered.length() {
    let file = ordered[index]
    let target = file.original
    if !shared_settings_name_is_ordinary(target.name) ||
      target.name == physical.source_file ||
      (index > 0 && target.name == ordered[index - 1].original.name) ||
      !shared_settings_extent_fits(target.name, target.size) ||
      !shared_settings_file_matches(file, target, physical.source_root) {
      return Err(ChangedOriginal)
    }
    metadata.push(target)
    bodies.push((target.name, file.body))
  }
  guard shared_settings_files.all(name => {
      metadata.any(file => file.name == name)
    }) &&
    encode_client_local_configuration_selection(
      metadata,
      Some(managed),
      8192,
      128,
      4,
    )
    is Ok(manifest) &&
    client_local_initialization_body(
      account, account_original, manifest, physical,
    )
    is Ok(initialization) else {
    return Err(ChangedOriginal)
  }
  select_client_local_journal_installation(
    account, account_original, manifest, physical, initialization,
  ).map(installation => {
    original: {
      context: { account, account_original, physical, installation, managed, },
      manifest,
      files: bodies,
    },
    initialization,
  })
}

///|
/// Select the only bounded candidate list for the shared retained settings.
/// It is valid only for the supplied installation markers and adoption row.
pub fn select_client_local_shared_settings_candidates(
  account : @authorization.AdmittedAccountConfiguration,
  account_original : Bytes,
  physical : ClientLocalInitializationPhysical,
  custody : ClientLocalSharedSettingsCustody,
  adoption : ClientJournalPhysicalRow?,
  manifest : ClientJournalPhysicalRow?,
) -> Result[
  ClientLocalSharedSettingsCandidates,
  ClientLocalJournalAdoptionIssue,
] {
  guard manifest is Some(manifest) &&
    manifest.key == CLIENT_LOCAL_SETTINGS_MANIFEST_KEY &&
    manifest.revision == 0L &&
    manifest.body.length() <= 8192 &&
    read_shared_settings_manifest(manifest.body)
    is Some((files, managed, exact)) &&
    shared_settings_roots_distinct(physical, managed) &&
    !files.any(file => file.name == physical.source_file) else {
    return Err(ChangedOriginal)
  }
  let installation = match
    select_client_local_journal_installation(
      account,
      account_original,
      exact,
      physical,
      custody.initialization,
    ) {
    Ok(installation) => installation
    Err(issue) => return Err(issue)
  }
  let selected = match
    select_client_local_journal_adoption(
      installation,
      physical.root,
      custody.configuration_generation,
      custody.journal_generation,
      custody.configuration,
      custody.journal,
      RetainedMarker(custody.journal),
    ) {
    Ok(selected) => selected
    Err(issue) => return Err(issue)
  }
  guard selected is ObserveRetainedOriginal(expected) &&
    confirm_client_local_journal_adoption(selected, adoption) else {
    return Err(ChangedOriginal)
  }
  Ok({
    context: { account, account_original, physical, installation, managed, },
    manifest: exact,
    adoption: expected,
    files,
  })
}

///|
pub fn client_local_shared_settings_candidate_files(
  candidates : ClientLocalSharedSettingsCandidates,
) -> Array[ClientLocalOriginalConfigurationFile] {
  candidates.files.copy()
}

///|
/// Run inside one live Journal Read on the original adapter. The Host supplies
/// its current fence, funded exact-row matcher, and a bounded physical count
/// including any unexpected or empty key. The count stops at the supplied
/// sentinel. The content reservation covers the retained loans and the
/// existing Native and SDK codec work before any file copy. The setup
/// observation alone cannot produce this loan. The shared DATA owner uses
/// the verified originals before the final current check and physical return.
pub fn[Store, E, T] with_client_local_shared_settings_original(
  candidates : ClientLocalSharedSettingsCandidates,
  store : Store,
  managed : ClientLocalOriginalManagedRoot,
  port : ClientLocalSharedSettingsReadPort[Store, E],
  consume : (ClientLocalSharedSettingsOriginal) -> Result[
    T,
    ClientLocalSharedSettingsIssue[E],
  ],
) -> Result[T, ClientLocalSharedSettingsIssue[E]] {
  match (port.current)(store) {
    Ok(_) => ()
    Err(issue) => return Err(SharedSettingsObservation(issue))
  }
  if managed.device != candidates.context.managed.device ||
    managed.inode != candidates.context.managed.inode ||
    managed.path != candidates.context.managed.path {
    return Err(ChangedSharedSettings)
  }
  match (port.fund_rows)(store, 2) {
    Ok(_) => ()
    Err(issue) => return Err(SharedSettingsObservation(issue))
  }
  let settings_row : ClientJournalPhysicalExactRow = {
    namespace_name: CLIENT_LOCAL_SETTINGS_NAMESPACE,
    row: {
      key: CLIENT_LOCAL_SETTINGS_MANIFEST_KEY,
      revision: 0L,
      body: candidates.manifest,
    },
  }
  match (port.match_exact)(store, [candidates.adoption, settings_row]) {
    Ok(true) => ()
    Ok(false) => return Err(ChangedSharedSettings)
    Err(issue) => return Err(SharedSettingsObservation(issue))
  }
  for
    (namespace_name, rows) in [
      (candidates.adoption.namespace_name, 1),
      (settings_row.namespace_name, candidates.files.length() + 1),
    ] {
    match (port.count_rows)(store, namespace_name, rows + 1) {
      Ok(actual) if actual == rows => ()
      Ok(_) => return Err(ChangedSharedSettings)
      Err(issue) => return Err(SharedSettingsObservation(issue))
    }
  }
  let file_extent = candidates.files.fold(init=0L, (sum, file) => {
    sum + file.size
  })
  match (port.fund_contents)(store, file_extent) {
    Ok(_) => ()
    Err(issue) => return Err(SharedSettingsObservation(issue))
  }
  let bodies : Array[(String, Bytes)] = []
  for target in candidates.files {
    let file = match (port.read_file)(store, target) {
      Ok(file) => file
      Err(issue) => return Err(SharedSettingsObservation(issue))
    }
    if !shared_settings_file_matches(
        file,
        target,
        candidates.context.physical.source_root,
      ) {
      return Err(ChangedSharedSettings)
    }
    bodies.push((target.name, file.body))
  }
  match
    check_client_journal_retained_configuration(
      Some((store, rows) => {
        (port.match_exact)(store, rows).map_err(issue => {
          SharedSettingsObservation(issue)
        })
      }),
      store,
      bodies,
      None,
      bodies.length(),
      8,
      (originals, position) => originals[position],
      (store, positions) => {
        (port.fund_rows)(store, positions).map_err(issue => {
          SharedSettingsObservation(issue)
        })
      },
      ChangedSharedSettings,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let value = match
    consume({
      context: candidates.context,
      manifest: candidates.manifest,
      files: bodies,
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  (port.current)(store)
  .map(_ => value)
  .map_err(issue => SharedSettingsObservation(issue))
}
