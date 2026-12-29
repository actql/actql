///|
/// The Local STORE selection keeps the same installed Effect identity as
/// the checker and the approval's target original. The open Root and its
/// physical return stay with the Work that supplied the observation.
priv struct NativeLocalProjectFileStoreInstallation {
  catalog : @host.ClientProjectLocalFileCatalog
  original : @rows.LocalFileStoreTargetIdentity
  binding : String
  root_identity : @filesystem.NativeFileOwnership
  root_cid : String
  account_configuration_cid : String
  project : NativeLocalFileStoreProjectOriginal
  authority : @authorization.AccessTuple
  authority_scope : String
}

///|
/// Use whichever Project original already supplied this installation's files.
/// The retained-file form stays tied to the adopted source directory and
/// exact generations rather than electing a second Project.
priv enum NativeLocalFileStoreProjectOriginal {
  ProjectSelection(String)
  AdoptedProjectFiles(String, NativeLocalAdoptedProjectFiles)
}

///|
fn NativeLocalFileStoreProjectOriginal::cid(self : Self) -> String {
  match self {
    ProjectSelection(cid) | AdoptedProjectFiles(cid, _) => cid
  }
}

///|
fn NativeLocalFileStoreProjectOriginal::current(
  self : Self,
  capture : NativeLocalJournalCapture,
  host : NativeLocalHostConnection,
  reads : NativeClientJournalReadAccess,
) -> Bool {
  match self {
    ProjectSelection(cid) =>
      host.project_source_selection_is_current(cid, reads)
    AdoptedProjectFiles(cid, files) =>
      host.adoption_cid == cid &&
      read_client_journal_value(
        host.database,
        "client_local_settings",
        local_project_source_selection_key,
        Some(reads),
      )
      is Err(@sqlite.NotFound) &&
      capture.owner_project_current(files)
  }
}

///|
fn NativeLocalFileStoreProjectOriginal::current_in_original_read(
  self : Self,
  capture : NativeLocalJournalCapture,
) -> Bool {
  capture.with_current_adoption_material_in_original_read((host, _, operations) => {
    Ok(self.current(capture, host, operations.reads))
  })
  is Ok(true)
}

///|
fn NativeLocalFileStoreProjectOriginal::dispatch_in_original_read(
  self : Self,
  capture : NativeLocalJournalCapture,
  dispatch : () -> Result[
    NativeClientEffectRowDispatchAction,
    NativeLocalInitialHostAttestationIssue,
  ],
) -> Result[
  NativeClientEffectRowDispatchAction,
  NativeLocalInitialHostAttestationIssue,
] {
  // Restoring Content left the previous Read. Only the current Project
  // can enter dispatch in this Read, before a Writer can start.
  guard self.current_in_original_read(capture) else {
    return Err(HostAttestationUnavailable)
  }
  dispatch()
}

///|
/// Project the same authorized installation for Check and Work without
/// touching the physical directory. Its stamped Root has a separate CID.
fn native_project_file_store_binding(
  catalog : @host.ClientProjectLocalFileCatalog,
  project_selection_cid : String,
  runtime_cid : String,
  authority_scope : String,
) -> Result[
  (@rows.LocalFileStoreTargetIdentity, String, (String, String)),
  NativeLocalFileWriteInstallationIssue,
] {
  let declaration = catalog.declaration
  guard @rows.local_file_store_target_identity(declaration) is Some(original) &&
    original.root == catalog.directory() else {
    return Err(ForeignOriginal)
  }
  let source_scope = match
    local_project_mock_file_cid({
      "catalog_scope_cid": Json::string(catalog.scope_cid),
      "catalog_version_cid": Json::string(catalog.version_cid),
      "project_selection_cid": Json::string(project_selection_cid),
    }) {
    Ok(value) => value
    Err(issue) => return Err(Source(issue))
  }
  let (binding, owner) = match
    native_local_row_effect_installation(
      declaration,
      source_scope,
      authority_scope,
      runtime_cid,
      declaration.connector_id,
      [Json::string(original.mapping_cid)],
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  Ok((original, binding, owner))
}

///|
/// Only a selected Project and an explicit files.write tuple can add the
/// authored STORE alias. Static Check borrows no destination descriptor.
fn NativeLocalJournalCapture::project_file_store_check_targets(
  self : Self,
  catalogs : Array[NativeLocalProjectListingCatalog],
  selection_cid : String,
  account : @authorization.AdmittedAccountConfiguration,
  principal : String,
  visible : (String, String) -> Bool,
) -> Result[
  Array[@host.ClientProjectLocalFileStoreTarget],
  NativeLocalFilePreparationIssue,
] {
  guard self.opening is JournalAcquired(host) else { return Err(Environment) }
  let supported = match host.session.root_primitives {
    Some(primitives) => primitives.ordinary_file_write is Some(_)
    None => @filesystem.native_filesystem_write_layout() is Some(_)
  }
  guard supported &&
    host.packaged_runtime is Some(runtime) &&
    runtime.current.runtime_bundle_cid() is Ok(runtime_cid) else {
    return Ok([])
  }
  let targets = []
  for listing in catalogs {
    let catalog = listing.catalog
    let connection = catalog.declaration.connector_id
    let permission = @host.client_project_local_file_store_access(
      principal, connection,
    )
    guard visible(connection, permission.resource) &&
      @authorization.evaluate_account(account, permission)
      is @authorization.Allow(_) else {
      continue
    }
    if self.fund_project_read_construction(
        {
          record_headers: 18L,
          reference_slots: 80L,
          scalar_words: 8L,
          owned_utf16_units: (
            catalog.directory().length().to_int64() +
            connection.length().to_int64()
          ) *
          6L +
          2048L,
          owned_wire_bytes: 0L,
        },
        true,
      )
      is Err(_) {
      return Err(Environment)
    }
    let scope = match
      self.authority_scope_cid_in_original_read(principal, connection) {
      Ok(value) => value
      Err(issue) => return Err(Authority(issue))
    }
    guard native_project_file_store_binding(
        catalog, selection_cid, runtime_cid, scope,
      )
      is Ok((_, binding, owner)) &&
      catalog.select_store_target(account, principal, binding, owner.0)
      is Some(target) else {
      return Err(Environment)
    }
    targets.push(target)
  }
  Ok(targets)
}

///|
/// Pin the same installed target to the observed physical Root for this Run.
fn native_project_file_store_installation(
  catalog : @host.ClientProjectLocalFileCatalog,
  selected_root : @filesystem.NativeFileOwnership,
  project : NativeLocalFileStoreProjectOriginal,
  runtime_cid : String,
  authority_scope : String,
  principal : String,
  account : @authorization.AdmittedAccountConfiguration,
) -> Result[
  NativeLocalProjectFileStoreInstallation,
  NativeLocalFileWriteInstallationIssue,
] {
  let (original, binding, owner) = match
    native_project_file_store_binding(
      catalog,
      project.cid(),
      runtime_cid,
      authority_scope,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let root_cid = match
    local_project_mock_file_cid({
      "installation_cid": Json::string(binding),
      "device": Json::string(selected_root.device.to_string()),
      "inode": Json::string(selected_root.inode.to_string()),
    }) {
    Ok(value) => value
    Err(issue) => return Err(Source(issue))
  }
  guard catalog.select_store_target(account, principal, binding, owner.0)
    is Some(_) else {
    return Err(Authority(Journal(AuthorizationDenied)))
  }
  Ok({
    catalog,
    original,
    binding,
    root_identity: selected_root,
    root_cid,
    account_configuration_cid: account.configuration_cid(),
    project,
    authority: @host.client_project_local_file_store_access(
      principal,
      catalog.declaration.connector_id,
    ),
    authority_scope,
  })
}

///|
fn NativeLocalProjectFileStoreInstallation::account_allows_write(
  self : Self,
  journal : NativeLocalJournalCapture,
  host : NativeLocalHostConnection,
  material : NativeLocalAdoptionMaterial,
) -> Bool {
  @host.client_local_adopted_current_account(material, host.database)
  is Ok(account) &&
  account.configuration_cid() == self.account_configuration_cid &&
  journal.operation_account(host, material, self.authority)
  is Ok(@authorization.Allow(_))
}

///|
/// Recheck the installed Project and the same Account tuple before entering a
/// new physical attempt. A saved approval cannot issue this write permission.
fn NativeLocalProjectFileStoreInstallation::current_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
) -> Bool {
  journal.with_current_adoption_material_in_original_read((
    host,
    material,
    operations,
  ) => {
    Ok(
      self.project.current(journal, host, operations.reads) &&
      self.account_allows_write(journal, host, material) &&
      journal.operation_scope(
        host,
        material,
        self.authority.principal,
        self.authority.connection,
      )
      is Ok(scope) &&
      scope == self.authority_scope,
    )
  })
  is Ok(true)
}

///|
fn native_project_store_resource_wire(
  catalog : @host.ClientProjectLocalFileCatalog,
  original : @rows.LocalFileStoreTargetIdentity,
  authority_scope : String,
) -> Result[String, @rows.RowHostIssue] {
  local_project_mock_relation_wire({
    "$actql_ref": "resource",
    "authority_scope_cid": Json::string(authority_scope),
    "boundary_cid": Json::string(catalog.declaration.catalog_cid),
    "identity_cid": Json::string(original.resource_identity_cid),
    "provider_identity_cid": Json::string(catalog.scope_cid),
    "provider_namespace": "local",
    "resource_kind": "file_collection",
    "version": "actql-resource-ref/0.1",
  })
}

///|
fn NativeLocalProjectFileStoreInstallation::resource_wire(
  self : Self,
  authority_scope : String,
) -> Result[String, @rows.RowHostIssue] {
  native_project_store_resource_wire(
    self.catalog,
    self.original,
    authority_scope,
  )
}

///|
/// Lend the installed collection to the same captured occurrence. Only the
/// original publication's Mapping and Command may consume that reference.
fn NativeLocalProjectFileStorePlan::bind_captured_target(
  self : Self,
  inputs : @strategy.CapturedEffectInputs,
  member_index : Int32,
  authority_scope : String,
  current : () -> Bool,
  max_work : Int32,
) -> @strategy.CapturedEffectCommandTarget? {
  guard current() &&
    @strategy.captured_effect_published_store_binding(
      inputs, member_index, max_work,
    )
    is Ok(Some(pair)) else {
    return None
  }
  let mapping = @environment.store_command_mapping(pair)
  let command = @environment.store_command_target(pair)
  let declaration = self.catalog.declaration
  guard @rows.local_file_store_target_identity(declaration) is Some(original) &&
    @environment.mapping_shape_target(mapping) == original.target_ref &&
    @environment.mapping_shape_cid(mapping) == original.mapping_cid &&
    @environment.command_target_cid(command) == original.command_cid &&
    @rows.local_file_store_declaration_wires(declaration)
    is Some((_, mapping_wire, _)) &&
    native_project_store_resource_wire(self.catalog, original, authority_scope)
    is Ok(resource_wire) else {
    return None
  }
  let original = @source_publication.prepare_adopted_published_store_command_from_binding(
    pair,
    catalog => {
      let (_, _, catalog_cid) = @environment.catalog_identity(catalog)
      guard catalog_cid == declaration.catalog_cid else {
        return Err(Publication)
      }
      Ok({
        command_ref: @environment.command_target_id(command),
        mapping_member_cid: "sha256:" + @sha.hex(@utf8.encode(mapping_wire)),
        resource_kind: "file_collection",
        resource_wire,
      })
    },
  ).to_option()
  guard original.bind(value => value.issue_checked(current)) is Some(checked) else {
    return None
  }
  @strategy.bind_captured_effect_command_target(
    inputs, member_index, pair, checked, max_work,
  ).to_option()
}

///|
priv struct NativeLocalProjectFileStoreCapture {
  preview : NativeLocalRegisteredEffectPreviewTarget
  requests : Array[NativeLocalProjectFileStoreRequest]
}

///|
type NativeLocalProjectFileStoreRequest = @publication.EffectStoreCommandRequest

///|
fn NativeLocalProjectFileStoreInstallation::prepare_request(
  self : Self,
  resource_wire : String,
  proposal : String,
  max_request_bytes : Int32,
) -> NativeLocalProjectFileStoreRequest? {
  let limits = native_checkpoint_limits()
  let selected = @publication.prepare_effect_store_command_request(
    self.binding,
    self.original.command_cid,
    resource_wire,
    proposal,
    max_request_bytes,
    limits.max_nodes,
    limits.max_depth,
  )
  guard selected is Some(request) &&
    !request.overwrite &&
    !@filesystem.is_project_file_store_staging_path(request.relative_path) else {
    return None
  }
  Some(request)
}

///|
/// Prepare the Command's request facts without entering a writer or issuing
/// approval. The shared Preview verifies these rows against the captured plan.
fn NativeLocalProjectFileStoreInstallation::capture_proposal_rows(
  self : Self,
  runtime_cid : String,
  authority_scope : String,
  proposals : Array[(String, String)],
  max_request_bytes : Int32,
  current : () -> Bool,
) -> NativeLocalProjectFileStoreCapture? {
  guard current() && self.resource_wire(authority_scope) is Ok(resource_wire) else {
    return None
  }
  let paths = Array(capacity=proposals.length())
  let requests = Array(capacity=proposals.length())
  let identities : Array[Json] = Array(capacity=proposals.length())
  let rows : Array[NativeLocalRegisteredEffectPreviewRow] = Array(
    capacity=proposals.length(),
  )
  for (identity, proposal) in proposals {
    guard identity == resource_wire &&
      current() &&
      self.prepare_request(resource_wire, proposal, max_request_bytes)
      is Some(request) else {
      return None
    }
    requests.push(request)
    paths.push(request.relative_path)
    identities.push(Json(request.canonical_request_cid))
    rows.push({
      identity_wire: identity,
      proposal_wire: proposal,
      before_wire: None,
      version_cid: None,
    })
  }
  guard project_file_store_footprint(paths) is Some(footprint) &&
    local_project_mock_file_cid(
      @installed_effect.installed_row_effect_capability_value(
        self.catalog.declaration.connector_registration,
        self.catalog.declaration.connector_version,
        runtime_cid,
        self.binding,
        self.catalog.declaration.connector_id,
        self.authority.resource,
        self.original.command_cid,
        self.authority.operation,
        identities,
      ),
    )
    is Ok(capability) &&
    current() else {
    return None
  }
  Some({
    preview: {
      commit_policy: SignedReview,
      binding: self.binding,
      connection: self.authority.connection,
      resource: self.authority.resource,
      permissions: [self.authority.operation],
      capability,
      footprint: footprint.stringify(),
      rows: FixedArray::from_array(rows),
    },
    requests,
  })
}

///|
fn NativeLocalProjectFileStoreInstallation::matches_root(
  self : Self,
  device : UInt64,
  inode : UInt64,
) -> Bool {
  self.root_identity.device == device && self.root_identity.inode == inode
}

///|
/// The existing File STORE boundary conservatively compares basenames across
/// roots. Unicode or ambiguous aliases keep that same boundary opaque.
fn project_file_store_footprint(paths : Array[String]) -> Json? {
  let provider_namespace = "local"
  guard local_project_mock_file_cid({
      "provider_namespace": Json(provider_namespace),
      "resource_kind": "file",
      "boundary": "filesystem-directory-entries",
    })
    is Ok(boundary) &&
    local_project_mock_file_cid({
      "provider_namespace": Json(provider_namespace),
      "resource_kind": "file",
      "identity": "portable-ascii-basename-casefolded",
    })
    is Ok(scheme) else {
    return None
  }
  let alphanumeric = (character : Char) => {
    (character >= 'a' && character <= 'z') ||
    (character >= '0' && character <= '9')
  }
  let targets : Array[Json] = Array(capacity=paths.length())
  let seen : Set[String] = Set([], capacity=paths.length())
  let mut exact = true
  for path in paths {
    let start = path.rev_find("/").map(index => index + 1).unwrap_or(0)
    let name = path[start:].to_owned()
    if name.iter().any(character => character.to_int() > 127) {
      exact = false
      break
    }
    let basename = name.to_lower()
    guard basename.iter().next() is Some(first) &&
      alphanumeric(first) &&
      !basename.has_suffix(".") &&
      basename
      .iter()
      .all(character => {
        alphanumeric(character) || character is ('.' | '_' | '-')
      }) &&
      local_project_mock_file_cid({ "basename": Json(basename) }) is Ok(target) &&
      !seen.contains(target) else {
      exact = false
      break
    }
    seen.insert(target)
    targets.push(Json(target))
  }
  Some({
    "kind": Json(if exact { "exact_targets" } else { "opaque" }),
    "provider_boundary_cid": Json(boundary),
    "provider_namespace": Json(provider_namespace),
    "resource_kind": "file_collection",
    "resource_identity_scheme_cid": Json(scheme),
    "provider_object_identity_cids": if exact {
      Json::array(targets)
    } else {
      []
    },
  })
}

///|
/// The approved attempt owns one physical Writer in the exact selected
/// directory. Its return remains registered with the caller before it writes.
priv struct NativeLocalProjectFileStoreWriter {
  request : NativeLocalProjectFileStoreRequest
  current : () -> Bool
  append : (Bytes) -> Result[Unit, @filesystem.NativeFilesystemIssue]
  read_staging : (Int32, Int32) -> Result[
    Bytes,
    @filesystem.NativeFilesystemIssue,
  ]
  publish : () -> Result[
    @filesystem.NativeFileGeneration,
    @filesystem.NativeFilesystemIssue,
  ]
}

///|
/// Physical staging uses the original continuation and its own descriptor
/// checks. Only entry and the atomic rename reopen the full write authority.
fn NativeLocalEffectResumeOriginal::file_store_work_live(
  self : Self,
  controlled : NativeLocalStoreOperation,
) -> Bool {
  let receiver = controlled.receiver
  self.action is Some(Claimed(claim)) &&
  @env.now().reinterpret_as_int64() < claim.acknowledged_expiry_ms &&
  !self.retired &&
  !self.host.closed &&
  !self.host.journal.fenced &&
  !receiver.closing &&
  !receiver.closed &&
  !receiver.cleanup &&
  receiver.primary is None &&
  !(receiver.source_control is Some(control) && control.stop_requested)
}

///|
/// Admit the original Command request again only through its saved Preview
/// row and fresh dispatch. The writer checks both the resumed claim and the
/// distinct files.write tuple on the same Run's original Read.
fn NativeLocalEffectResumeOriginal::open_approved_project_file_writer(
  self : Self,
  dispatch : NativeClientEffectDispatchClaim,
  controlled : NativeLocalStoreOperation,
  installation : NativeLocalProjectFileStoreInstallation,
  member_index : Int32,
  ordinal : Int32,
  temporary : String,
  max_bytes : Int64,
  max_request_bytes : Int32,
  cleanup : NativeLocalHttpSourceCleanup,
) -> Result[
  NativeLocalProjectFileStoreWriter,
  NativeLocalFileWriteInstallationIssue,
] {
  let live = () => self.file_store_work_live(controlled)
  let write_current = () => {
    live() &&
    self.authority_current(dispatch=Some(dispatch), require_uncancelled=true) &&
    installation.current_in_original_read(controlled.receiver.capture)
  }
  let before_rename = () => {
    self.with_approved_effect_read(() => Ok(write_current()), controlled~)
    is Ok(true)
  }
  let original = self.with_approved_effect_read(
    () => {
      guard physical_equal(dispatch.journal, self.host.journal) &&
        dispatch.request == self.request &&
        write_current() &&
        self.application_original_in_original_read() is Ok(original) &&
        @publication.effect_preview_member_kind(original.preview, member_index) ==
        Some("command") &&
        original.ordered_row_key(member_index, ordinal) is Some(key) &&
        @effect.effect_dispatch_key_cid(key) ==
        dispatch.dispatching.dispatch_key_cid &&
        installation.resource_wire(
          @host.client_request_authority_scope_cid(self.request),
        )
        is Ok(resource_wire) &&
        @publication.effect_preview_ordered_row_correlation_wire(
          original.preview,
          member_index,
          ordinal,
        ) ==
        Some(resource_wire) &&
        @publication.effect_preview_ordered_row_intended_changes_wire(
          original.preview,
          member_index,
          ordinal,
        )
        is Some(changes) &&
        installation.prepare_request(resource_wire, changes, max_request_bytes)
        is Some(request) &&
        dispatch.dispatching.canonical_request_cid ==
        request.canonical_request_cid else {
        return Err(HostAttestationUnavailable)
      }
      Ok(request)
    },
    controlled~,
  )
  guard original is Ok(request) else { return Err(ForeignOriginal) }
  installation.open_writer(
    live,
    before_rename,
    request,
    temporary,
    max_bytes,
    cleanup,
    self.host.session.root_primitives,
  )
}

///|
/// The installed Node port and Native Root owner lend the same writer shape.
fn NativeLocalProjectFileStoreInstallation::open_writer(
  self : Self,
  current : () -> Bool,
  before_rename : () -> Bool,
  request : NativeLocalProjectFileStoreRequest,
  temporary : String,
  max_bytes : Int64,
  cleanup : NativeLocalHttpSourceCleanup,
  primitives : @filesystem.LocalRootPrimitives?,
) -> Result[
  NativeLocalProjectFileStoreWriter,
  NativeLocalFileWriteInstallationIssue,
] {
  guard primitives is Some(physical) else {
    return self.open_native_writer(
      current, before_rename, request, temporary, max_bytes, cleanup,
    )
  }
  guard physical.ordinary_file_write is Some(port) && current() else {
    return Err(ForeignOriginal)
  }
  let issue = (cause : @filesystem.NativeFilesystemIssue) => {
    NativeLocalFileWriteInstallationIssue::Authority(Filesystem(cause))
  }
  let child = match
    (port.prepare)(
      self.original.root,
      request.relative_path,
      temporary,
      max_bytes,
      request.overwrite,
      self.root_identity.device,
      self.root_identity.inode,
      current,
    ) {
    Ok(value) => value
    Err(cause) => return Err(issue(cause))
  }
  cleanup.retain(child.close)
  (child.start)()
  .map_err(issue)
  .map(_ => {
    request,
    current,
    append: child.append,
    read_staging: child.read_staging,
    publish: () => {
      (child.publish)(before_rename).map(pair => {
        let (device, inode, size) = pair
        @filesystem.NativeFileGeneration::{ device, inode, size, }
      })
    },
  })
}

///|
/// The existing immutable Content owner supplies bytes in its own checked
/// Read. A refused Read or staging append leaves the same children for return.
fn NativeLocalProjectFileStoreWriter::write_approved_content(
  self : Self,
  custody : @publication_store.CapturedContentCustody,
  original : @publication_store.NativeEffectContentOriginal,
  reference : @values.ReferenceValue,
  chunk_bytes : Int32,
) -> Result[
  (@filesystem.NativeFileGeneration, String),
  @publication_store.NativePublicationStoreIssue,
] {
  guard chunk_bytes > 0 &&
    @values.reference_wire(reference) == self.request.content_wire else {
    return Err(RecoveryRequired)
  }
  custody
  .stage_effect_content(
    original,
    reference,
    chunk_bytes,
    self.current,
    self.append,
  )
  .bind(_ => {
    let sha = @sha.hasher()
    let mut offset = 0
    if self.request.content_byte_count == 0 {
      guard (self.read_staging)(0, 0) is Ok(bytes) && bytes.is_empty() else {
        return Err(RecoveryRequired)
      }
    }
    while offset < self.request.content_byte_count {
      let count = Int32::min(
        chunk_bytes,
        self.request.content_byte_count - offset,
      )
      guard (self.current)() else { return Err(RecoveryRequired) }
      let bytes = match (self.read_staging)(offset, count) {
        Ok(value) if value.length() == count => value
        Ok(_) => return Err(RecoveryRequired)
        Err(issue) => return Err(Filesystem(issue))
      }
      @sha.update(sha, bytes) catch {
        _ => return Err(RecoveryRequired)
      }
      offset += count
    }
    let observed = @sha.finish_hex(sha) catch {
      _ => return Err(RecoveryRequired)
    }
    guard "sha256:" + observed == self.request.content_cid && (self.current)() else {
      return Err(RecoveryRequired)
    }
    (self.publish)()
    .map_err(issue => @publication_store.Filesystem(issue))
    .map(generation => (generation, observed))
  })
}

///|
/// Called under the existing claimed Effect attempt. No Source authority,
/// unapproved proposal or path alone can select the retained installation.
fn NativeLocalProjectFileStoreInstallation::open_native_writer(
  self : Self,
  current : () -> Bool,
  before_rename : () -> Bool,
  request : NativeLocalProjectFileStoreRequest,
  temporary : String,
  max_bytes : Int64,
  cleanup : NativeLocalHttpSourceCleanup,
) -> Result[
  NativeLocalProjectFileStoreWriter,
  NativeLocalFileWriteInstallationIssue,
] {
  let components = request.components
  guard components.last() is Some(name) && current() else {
    return Err(ForeignOriginal)
  }
  let physical = (issue : @filesystem.NativeFilesystemIssue) => {
    NativeLocalFileWriteInstallationIssue::Authority(Filesystem(issue))
  }
  let selected = match cleanup.open_root(self.original.root, 512, false, None) {
    Ok(root) => root
    Err(issue) => return Err(Authority(issue))
  }
  let observed = match selected.observe_directory() {
    Ok(value) => value
    Err(issue) => return Err(physical(issue))
  }
  guard observed.identity() is Ok(identity) &&
    self.matches_root(identity.device, identity.inode) &&
    current() else {
    return Err(ForeignOriginal)
  }
  if observed.lock_for_file_store() is Err(issue) {
    return Err(physical(issue))
  }
  let mut parent = selected
  let parent_count = components.length() - 1
  for index in 0..<parent_count {
    guard current() && observed.check_current() is Ok(_) else {
      return Err(ForeignOriginal)
    }
    match parent.open_directory_component_with_custody(components[index]) {
      Ok(child) => {
        cleanup.retain(() => child.close() is Ok(_))
        parent = child
      }
      Err(failure) => {
        cleanup.retain(() => failure.retry_cleanup() is Ok(_))
        return Err(physical(failure.issue()))
      }
    }
  }
  let destination = match parent.observe_directory() {
    Ok(value) => value
    Err(issue) => return Err(physical(issue))
  }
  guard current() &&
    observed.check_current() is Ok(_) &&
    destination.check_current() is Ok(_) else {
    return Err(ForeignOriginal)
  }
  match parent.create_file_writer_with_custody(temporary, max_bytes) {
    Ok(original) => {
      cleanup.retain(() => original.cancel() is Ok(_))
      let root_current = () => current() && observed.check_current() is Ok(_)
      let mut sampled : @filesystem.NativeOrdinaryStageObservation? = None
      Ok({
        request,
        current,
        append: bytes => {
          guard root_current() else { return Err(GenerationMismatch) }
          destination.check_current().bind(_ => original.append(bytes))
        },
        read_staging: (offset, length) => {
          guard root_current() else { return Err(GenerationMismatch) }
          if sampled is None {
            match original.observe_ordinary_staging() {
              Ok(value) => sampled = Some(value)
              Err(issue) => return Err(issue)
            }
          }
          original.read_ordinary_staging(offset, length)
        },
        publish: () => {
          original.publish_ordinary_file(
            destination,
            name,
            request.overwrite,
            root_current,
            verified_staging=sampled,
            before_rename~,
          )
        },
      })
    }
    Err(failure) => {
      cleanup.retain(() => failure.retry_cleanup() is Ok(_))
      Err(physical(failure.issue()))
    }
  }
}

///|
/// Open the selected Root only for a current write grant. The same cleanup
/// owner is retained by the caller before this function enters the filesystem.
fn NativeLocalJournalCapture::select_project_file_store_target_in_original_read(
  self : Self,
  catalog : @host.ClientProjectLocalFileCatalog,
  project : NativeLocalFileStoreProjectOriginal,
  project_current : () -> Bool,
  principal : String,
  cleanup : NativeLocalHttpSourceCleanup,
) -> Result[
  NativeLocalProjectFileStoreInstallation?,
  NativeLocalFileWriteInstallationIssue,
] {
  let connection = catalog.declaration.connector_id
  let access = @host.client_project_local_file_store_access(
    principal, connection,
  )
  let account = match self.authorize_in_original_read(access) {
    Ok(@authorization.Allow(_)) =>
      match self.configuration_in_original_read() {
        Ok(account) => account
        Err(issue) => return Err(Authority(issue))
      }
    Ok(_) => return Ok(None)
    Err(issue) => return Err(Authority(issue))
  }
  guard self.opening is JournalAcquired(host) &&
    host.packaged_runtime is Some(runtime) &&
    runtime.current.runtime_bundle_cid() is Ok(runtime_cid) &&
    project_current() else {
    return Err(ForeignOriginal)
  }
  let physical = match host.session.root_primitives {
    Some(primitives) => primitives.ordinary_file_write is Some(_)
    None => @filesystem.native_filesystem_write_layout() is Some(_)
  }
  if !physical {
    return Err(Authority(Filesystem(UnsupportedTarget)))
  }
  let scope = match
    self.authority_scope_cid_in_original_read(principal, connection) {
    Ok(scope) => scope
    Err(issue) => return Err(Authority(issue))
  }
  let root = match
    cleanup.open_root(
      catalog.directory(),
      512,
      false,
      host.session.root_primitives,
    ) {
    Ok(root) => root
    Err(issue) => return Err(Authority(issue))
  }
  let ownership = match
    root.observe_directory().bind(observation => observation.identity()) {
    Ok(ownership) => ownership
    Err(issue) => return Err(Authority(Filesystem(issue)))
  }
  guard project_current() &&
    self.authorize_in_original_read(access) is Ok(@authorization.Allow(_)) &&
    self.configuration_in_original_read() is Ok(current_account) &&
    current_account.configuration_cid() == account.configuration_cid() else {
    return Err(ForeignOriginal)
  }
  native_project_file_store_installation(
    catalog, ownership, project, runtime_cid, scope, principal, account,
  ).map(installation => Some(installation))
}

///|
/// A returned Writer observation keeps the precise selected operation through
/// the original Journal's local outcome receipt path.
priv struct NativeLocalProjectFileStoreAcknowledgment {
  dispatch : NativeClientEffectDispatchClaim
  receipt : @publication.EffectStoreOperationReceipt
}

///|
fn NativeLocalEffectResumeOriginal::observe_approved_project_file_store(
  self : Self,
  installation : NativeLocalProjectFileStoreInstallation,
  controlled : NativeLocalStoreOperation,
  dispatch : NativeClientEffectDispatchClaim,
  original : NativeLocalSavedEffectApprovalOriginal,
  member_index : Int32,
  ordinal : Int32,
  temporary : String,
  reference : @values.ReferenceValue,
  custody : @publication_store.CapturedContentCustody,
  content : @publication_store.NativeEffectContentOriginal,
  cleanup : NativeLocalHttpSourceCleanup,
  max_request_bytes : Int32,
) -> Result[
  NativeLocalProjectFileStoreAcknowledgment?,
  NativeLocalInitialHostAttestationIssue,
] {
  let limits = native_client_effect_storage_profile.receipt
  guard self.record.checkpoint is Some(checkpoint) &&
    checkpoint.resolution_cid is Some(resolution) &&
    @publication.prepare_effect_store_operation(
      original.preview,
      member_index,
      ordinal,
      {
        installation_cid: installation.binding,
        root_cid: installation.root_cid,
        authorization_context_cid: @host.client_request_authority_scope_cid(
          self.request,
        ),
        account_configuration_cid: installation.account_configuration_cid,
        resolution_cid: resolution,
      },
      dispatch.dispatching.cid,
      dispatch.dispatching.canonical_request_cid,
      max_request_bytes,
      limits.max_nodes,
      limits.max_depth,
    )
    is Ok(operation) else {
    return Err(HostAttestationUnavailable)
  }
  let written = self
    .open_approved_project_file_writer(
      dispatch,
      controlled,
      installation,
      member_index,
      ordinal,
      temporary,
      operation.content_byte_count.to_int64(),
      max_request_bytes,
      cleanup,
    )
    .map(writer => {
      writer.write_approved_content(
        custody, content, reference, terminal_content_read_bytes,
      )
    })
  let evidence = match written {
    Ok(Ok((generation, digest))) =>
      @publication.StorePublished(
        device=generation.device,
        inode=generation.inode,
        size=generation.size,
        physical_sha256=digest,
      )
    Ok(Err(Filesystem(@filesystem.Conflict))) => @publication.StoreConflict
    _ => return Ok(None)
  }
  @publication.prepare_effect_store_operation_receipt(
    operation,
    evidence,
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  )
  .map_err(_ => HostAttestationUnavailable)
  .map(receipt => Some({ dispatch, receipt, }))
}

///|
fn NativeLocalEffectResumeOriginal::retain_project_file_store_acknowledgment(
  self : Self,
  controlled : NativeLocalStoreOperation,
  original : NativeLocalSavedEffectApprovalOriginal,
  member_index : Int32,
  ordinal : Int32,
  locator : @effect.LogicalItemLocator,
  key : @effect.EffectDispatchKey,
  acknowledgment : NativeLocalProjectFileStoreAcknowledgment,
) -> Result[Unit, NativeLocalInitialHostAttestationIssue] {
  let receipt = acknowledgment.receipt
  let response : @host.ClientEffectJournalResponse = {
    metadata: @utf8.encode(
      @publication.effect_store_operation_receipt_wire(receipt),
    ),
    body: b"",
    protocol: @host.StoreOriginal(receipt),
  }
  self.with_saved_effect_receipt_read(acknowledgment.dispatch, controlled, (
    operations,
    current,
  ) => {
    acknowledgment.dispatch.journal.record_effect_local_response_with_operations(
      acknowledgment.dispatch,
      original.preview,
      member_index,
      ordinal,
      locator,
      key,
      receipt.operation.canonical_request_cid,
      response,
      current,
      operations,
    )
  })
}

///|
priv struct NativeLocalProjectFileStoreInput {
  reference : @values.ReferenceValue
  custody : @publication_store.CapturedContentCustody
  original : @publication_store.NativeEffectContentOriginal
}

///|
/// The existing saved-row state decides whether the Writer may enter. Reading
/// a confirmed response or receipt does not borrow the original Content again.
async fn NativeLocalEffectResumeOriginal::drive_saved_project_file_store_row(
  self : Self,
  installation : NativeLocalProjectFileStoreInstallation,
  controlled : NativeLocalStoreOperation,
  original : NativeLocalSavedEffectApprovalOriginal,
  member_index : Int32,
  ordinal : Int32,
  request : NativeLocalProjectFileStoreRequest,
  saved : NativeSavedRegisteredEffectRow,
  temporary : String,
  max_request_bytes : Int32,
  source : () -> NativeLocalProjectFileStoreInput?,
  cleanup : NativeLocalHttpSourceCleanup,
  before_writer : () -> Bool,
  retain_response : (() -> Bool) -> Unit,
) -> Result[
  NativeFileEffectRowTerminal?,
  NativeLocalInitialHostAttestationIssue,
] {
  self.drive_saved_registered_effect_row(
    original,
    controlled,
    member_index,
    ordinal,
    request.canonical_request_cid,
    native_client_effect_storage_profile.response_bytes,
    saved,
    fn(locator, key, basis) {
      // Restoring the input can open the original physical Content reader.
      guard self.with_approved_effect_read(
          () => {
            let capture = controlled.receiver.capture
            if capture.with_current_adoption_material_in_original_read((
                host,
                material,
                _,
              ) => {
                Ok(installation.account_allows_write(capture, host, material))
              })
              is Ok(true) {
              Ok(())
            } else {
              Err(HostAttestationUnavailable)
            }
          },
          controlled~,
        )
        is Ok(_) &&
        source() is Some(input) &&
        @values.reference_wire(input.reference) == request.content_wire &&
        @values.reference_available(input.reference) else {
        return Err(HostAttestationUnavailable)
      }
      let action = self.with_approved_effect_read(
        () => {
          installation.project.dispatch_in_original_read(
            controlled.receiver.capture,
            () => {
              self.dispatch_row(
                original.preview,
                member_index,
                ordinal,
                locator,
                key,
                basis,
              )
            },
          )
        },
        controlled~,
      )
      guard action is Ok(DispatchRecorded(dispatch)) else {
        return match action {
          Err(issue) => Err(issue)
          _ => Ok(None)
        }
      }
      let observed = if before_writer() {
        self.observe_approved_project_file_store(
          installation,
          controlled,
          dispatch,
          original,
          member_index,
          ordinal,
          temporary,
          input.reference,
          input.custody,
          input.original,
          cleanup,
          max_request_bytes,
        )
      } else {
        Ok(None)
      }
      match observed {
        Ok(Some(acknowledgment)) => {
          let confirmed = Ref(false)
          let save = () => {
            self.retain_project_file_store_acknowledgment(
              controlled, original, member_index, ordinal, locator, key, acknowledgment,
            )
          }
          retain_response(() => {
            if !confirmed.val {
              confirmed.val = save() is Ok(_)
            }
            confirmed.val
          })
          save().map(_ => {
            confirmed.val = true
            Some(dispatch)
          })
        }
        Err(issue) => Err(issue)
        Ok(None) =>
          self.with_saved_effect_receipt_read(dispatch, controlled, (
            operations,
            _current,
          ) => {
            dispatch.journal
            .record_effect_row_unknown_with_operations(
              dispatch,
              operations,
              complete_only_if_cancelled=true,
            )
            .map(_ => None)
          })
      }
    },
    fn(_, response) {
      guard response.protocol is @host.StoreOriginal(receipt) &&
        receipt.operation.binding.root_cid == installation.root_cid &&
        receipt.operation.binding.account_configuration_cid ==
        installation.account_configuration_cid else {
        return Err(HostAttestationUnavailable)
      }
      Ok(receipt.typed_outcome_wire)
    },
  )
}

///|
/// The checked operation retains its adopted Catalog and the existing
/// descriptor-based capacity recipe. No destination is open during planning.
priv struct NativeLocalProjectFileStorePlan {
  catalog : @host.ClientProjectLocalFileCatalog
  project : NativeLocalFileStoreProjectOriginal
  runtime_cid : String
  binding : String
  principal : String
  demand : @local.ClientInstalledEffectOperationDemand
  application_capacity : @execution.ExecutionCapacity
}

///|
/// Keep the original command, its recovery discriminator and the reopening
/// reader together. The Host owns the Read, the writer and the cleanup lease.
priv struct NativeRegisteredStoreOperation {
  recovery_kind : String
  catalogs : (NativeLocalJournalCapture) -> Result[
    NativeLocalProjectFileStoreCatalogs?,
    NativeLocalAdoptionIssue,
  ]
  plan : (
    NativeLocalJournalCapture,
    NativeLocalProjectFileStoreCatalogs,
    @host.PreparedClientEffectComputation,
    NativeRegisteredEffectDescriptor,
    String,
  ) -> Result[NativeLocalProjectFileStorePlan?, NativeLocalAdoptionIssue]
  reopen : (
    NativeLocalJournalCapture,
    NativeLocalProjectFileStoreCatalogs,
    NativeEffectApplicationEvidence,
    Int32,
    @host.EffectConnectorRecovery,
    String,
    NativeLocalHttpSourceCleanup,
    () -> Bool,
  ) -> Result[
    (
      NativeLocalProjectFileStoreInstallation,
      @execution.ExecutionCapacity,
      Array[NativeRegisteredEffectRow],
    ),
    NativeLocalSavedEffectAnswerIssue,
  ]
}

///|
let registered_store_operation : NativeRegisteredStoreOperation = {
  recovery_kind: "local_file_store",
  catalogs: NativeLocalJournalCapture::prepare_project_file_store_catalogs,
  plan: NativeLocalJournalCapture::prepare_project_file_store_plan,
  reopen: NativeLocalJournalCapture::prepare_saved_project_file_store_member,
}

///|
fn select_registered_store_operation(
  saved : @host.EffectConnectorRecovery,
) -> NativeRegisteredStoreOperation? {
  if saved.kind == registered_store_operation.recovery_kind {
    Some(registered_store_operation)
  } else {
    None
  }
}

///|
priv struct NativeLocalProjectFileStoreCatalogs {
  project : NativeLocalFileStoreProjectOriginal
  catalogs : Array[NativeLocalProjectListingCatalog]
  runtime_cid : String
  physical_bytes : Int64
  depth : Int32
}

///|
fn NativeLocalJournalCapture::prepare_project_file_store_catalogs(
  self : Self,
) -> Result[NativeLocalProjectFileStoreCatalogs?, NativeLocalAdoptionIssue] {
  guard self.opening is JournalAcquired(host) &&
    host.packaged_runtime is Some(runtime) &&
    runtime.current.runtime_bundle_cid() is Ok(runtime_cid) else {
    return Ok(None)
  }
  let layout = match host.session.root_primitives {
    Some(primitives) =>
      primitives.ordinary_file_write.map(port => {
        (port.layout.native_original_bytes, port.layout.max_depth)
      })
    None =>
      @filesystem.native_filesystem_write_layout().bind(write => {
        @filesystem.native_filesystem_read_layout().map(read => {
          (
            Int64::max(write.writer_payload_bytes, read.root_payload_bytes) +
            write.external_object_overhead_bytes,
            130,
          )
        })
      })
  }
  guard layout is Some((physical_bytes, depth)) else { return Ok(None) }
  let (connections, directory, project) = match
    self.project_source_selection_in_original_read() {
    Ok(Some(selection)) =>
      (
        selection.connections,
        selection.directory,
        ProjectSelection(selection.selection_cid),
      )
    Ok(None) =>
      match
        self.read_project_connections_in_original_read(
          units => self.fund_project_read_construction(units, true),
          units => self.fund_project_read_construction(units, false),
        ) {
        Ok(Some((connections, files))) =>
          (
            connections,
            files.directory,
            AdoptedProjectFiles(host.adoption_cid, files),
          )
        Ok(None) => return Ok(None)
        Err(_) => return Err(CustodyLost)
      }
    Err(issue) => return Err(issue)
  }
  let catalogs = match
    self.prepare_project_file_catalogs(connections, directory, _ => false) {
    Ok(value) => value
    Err(Authority(issue)) => return Err(issue)
    Err(_) => return Err(CustodyLost)
  }
  Ok(Some({ project, catalogs, runtime_cid, physical_bytes, depth, }))
}

///|
fn NativeLocalJournalCapture::prepare_project_file_store_plan(
  self : Self,
  owner : NativeLocalProjectFileStoreCatalogs,
  prepared : @host.PreparedClientEffectComputation,
  descriptor : NativeRegisteredEffectDescriptor,
  principal : String,
) -> Result[NativeLocalProjectFileStorePlan?, NativeLocalAdoptionIssue] {
  let { project, catalogs, runtime_cid, physical_bytes, depth, } = owner
  // The member descriptor names the Command contract. The original selected
  // publication separately retains the STORE's Mapping and target.
  guard @host.prepared_client_effect_target_member(
      prepared,
      descriptor.stage,
      descriptor.id,
    )
    is Some(selected) &&
    catalogs
    .iter()
    .find_first(listing => {
      @rows.local_file_store_target_identity(listing.catalog.declaration)
      is Some(target) &&
      target.target_ref == selected.target_ref &&
      target.mapping_cid == selected.mapping_cid &&
      target.command_cid == descriptor.mapping_cid
    })
    is Some(listing) else {
    return Ok(None)
  }
  let catalog = listing.catalog
  let access = @host.client_project_local_file_store_access(
    principal,
    catalog.declaration.connector_id,
  )
  match self.authorize_in_original_read(access) {
    Ok(@authorization.Allow(_)) => ()
    Ok(_) => return Err(Journal(AuthorizationDenied))
    Err(issue) => return Err(issue)
  }
  guard self.authority_scope_cid_in_original_read(principal, access.connection)
    is Ok(scope) &&
    native_project_file_store_binding(
      catalog,
      project.cid(),
      runtime_cid,
      scope,
    )
    is Ok((_, binding, _)) else {
    return Err(CustodyLost)
  }

  let bounds = native_client_effect_storage_profile.receipt
  let controls = @local.installed_local_file_store_control_wire_bound()
  let request_bytes = bounds.max_wire_bytes
  guard @local.installed_local_file_store_recipe_capacities(
      bounds.max_wire_bytes,
      bounds.max_nodes,
      bounds.max_depth,
      bounds.max_wire_bytes,
      bounds.max_nodes,
      bounds.max_depth,
      request_bytes,
      bounds.max_wire_bytes,
      bounds.max_wire_bytes,
      native_client_effect_storage_profile.response_bytes,
      bounds.max_nodes,
      bounds.max_depth,
      physical_bytes,
      project_file_listing_limits.max_path_bytes,
      1024,
      128,
      depth,
      terminal_content_read_bytes,
      control_wire_bytes=Some(controls),
      control_response_bytes=Some(bounds.max_wire_bytes),
    )
    is Ok(recipe) &&
    @local.prepare_installed_effect_host_input_capture_recipe_extent(
      "files.write",
      [
        recipe.capture_fixed,
        recipe.capture_row,
        recipe.request,
        recipe.physical,
        recipe.application_controls,
        recipe.effect_id,
      ],
      bounds.max_wire_bytes,
      bounds.max_nodes,
      bounds.max_depth,
    )
    is Ok(capture) &&
    @local.prepare_installed_effect_operation_extent(
      "files.write",
      recipe.request,
      0L,
      false,
    )
    is Ok(request_extent) &&
    @local.prepare_installed_effect_operation_extent(
      "files.write",
      recipe.physical,
      0L,
      true,
    )
    is Ok(writer) &&
    @local.prepare_installed_effect_operation_demand_with_controls(
      prepared,
      descriptor.stage,
      descriptor.id,
      [capture],
      [request_extent, writer],
      recipe.review_row_controls,
    )
    is Ok(demand) &&
    // Approved application still acquires the original Writer and full
    // saved-response window before its first physical dispatch.
    saved_effect_file_next_phase_capacity(
      recipe.physical,
      recipe.application_controls,
    )
    is Some(application_capacity) else {
    return Err(ConfigurationLimit)
  }
  Ok(
    Some({
      catalog,
      project,
      runtime_cid,
      binding,
      principal,
      demand,
      application_capacity,
    }),
  )
}

///|
fn NativeLocalProjectFileStorePlan::select_in_original_read(
  self : Self,
  capture : NativeLocalJournalCapture,
  cleanup : NativeLocalHttpSourceCleanup,
) -> Result[
  NativeLocalProjectFileStoreInstallation?,
  NativeLocalFileWriteInstallationIssue,
] {
  let current = () => self.project.current_in_original_read(capture)
  capture
  .select_project_file_store_target_in_original_read(
    self.catalog,
    self.project,
    current,
    self.principal,
    cleanup,
  )
  .bind(selected => {
    if selected is Some(installation) && installation.binding != self.binding {
      Err(ForeignOriginal)
    } else {
      Ok(selected)
    }
  })
}

///|
/// The saved Review owns the exact installation and row request identities.
/// A cold open never lends authority to a replacement Root from current DATA.
fn NativeLocalProjectFileStoreInstallation::seal_store_recovery(
  self : Self,
  capture : NativeLocalProjectFileStoreCapture,
  keys : FixedArray[@effect.EffectDispatchKey],
) -> @host.EffectConnectorRecovery raise NativeLocalFileEffectTargetIssue {
  guard keys.length() == capture.requests.length() else {
    raise RequestUnavailable
  }
  let rows : Array[Json] = []
  for index, request in capture.requests {
    rows.push([
      Json(@effect.effect_dispatch_key_cid(keys[index])),
      Json(request.canonical_request_cid),
    ])
  }
  let body : Json = {
    "version": "actql-native-local-file-store-recovery/0.1",
    "installation_cid": Json(self.binding),
    "project_selection_cid": Json(self.project.cid()),
    "root_cid": Json(self.root_cid),
    "account_configuration_cid": Json(self.account_configuration_cid),
    "rows": Json::array(rows),
  }
  guard local_project_mock_relation_wire(body) is Ok(wire) &&
    @scalar.utf8_length_within(wire, native_checkpoint_limits().max_wire_bytes)
    is Some(_) else {
    raise RequestUnavailable
  }
  {
    kind: registered_store_operation.recovery_kind,
    observation_cid: "sha256:" + @sha.hex(@utf8.encode(wire)),
    wire,
  }
}

///|
/// Reopen the exact installation from the signed Review before borrowing a
/// row. A new Project binding, Account or Root cannot supply a saved request.
fn NativeLocalJournalCapture::prepare_saved_project_file_store_member(
  self : Self,
  catalogs : NativeLocalProjectFileStoreCatalogs,
  evidence : NativeEffectApplicationEvidence,
  member_index : Int32,
  recovery : @host.EffectConnectorRecovery,
  principal : String,
  cleanup : NativeLocalHttpSourceCleanup,
  current : () -> Bool,
) -> Result[
  (
    NativeLocalProjectFileStoreInstallation,
    @execution.ExecutionCapacity,
    Array[NativeRegisteredEffectRow],
  ),
  NativeLocalSavedEffectAnswerIssue,
] {
  let unavailable = SavedEffectAnswerResume(HostAttestationUnavailable)
  let limits = evidence.wire_limits
  let preview = evidence.preview
  let prepared = evidence.materials.prepared
  let headers = @checked.effect_program_static_headers(
    @host.prepared_client_effect_computation_candidate(prepared),
  )
  guard current() &&
    evidence.materials.request is Some(identity) &&
    @syntax.effect_header_at(headers, member_index) is Some(header) &&
    @publication.effect_preview_member_identity(preview, member_index)
    is Some(member_cid) &&
    @publication.effect_preview_member_source_binding_cid(preview, member_index)
    is Some(binding_cid) &&
    @publication.effect_preview_row_count(preview, member_index) is Some(count) &&
    @scalar.utf8_length_within(recovery.wire, limits.max_wire_bytes)
    is Some(bytes) else {
    return Err(unavailable)
  }
  let stage = @syntax.effect_header_stage(header)
  let id = @syntax.effect_header_id(header)
  let max_work = @host.client_standard_effect_computation_limits().effects.max_work
  guard @host.client_effect_member_descriptor(prepared, stage, id, max_work)
    is Ok((index, _, "command", target, mapping_ref, mapping_cid, _, _, _)) &&
    index == member_index else {
    return Err(unavailable)
  }
  let plan = match
    self.prepare_project_file_store_plan(
      catalogs,
      prepared,
      { stage, id, kind: "command", target, mapping_ref, mapping_cid, },
      principal,
    ) {
    Ok(Some(value)) => value
    Ok(None) => return Err(unavailable)
    Err(issue) => return Err(SavedEffectAnswerAdoption(issue))
  }
  match
    self.fund_project_read_construction(
      {
        record_headers: 4L + 5L * count.to_int64(),
        reference_slots: 12L + 18L * count.to_int64(),
        scalar_words: 3L + 2L * count.to_int64(),
        owned_utf16_units: 3L * bytes.to_int64(),
        owned_wire_bytes: 2L * bytes.to_int64(),
      },
      true,
    ) {
    Ok(_) => ()
    Err(_) => return Err(SavedEffectAnswerAdoption(ConfigurationLimit))
  }
  let body = @utf8.encode(recovery.wire)
  guard recovery.observation_cid == "sha256:" + @sha.hex(body) &&
    @source.parse_json_bytes_preserving(body, {
      max_input_bytes: limits.max_wire_bytes,
      max_nodes: limits.max_nodes,
      max_depth: limits.max_depth,
    })
    is Ok(node) else {
    return Err(unavailable)
  }
  let wire = @canonical.from_source(
    node,
    limits.max_nodes,
    limits.max_depth,
    limits.max_wire_bytes,
    data_keys=true,
  ) catch {
    _ => return Err(unavailable)
  }
  guard @canonical.object_field_count(wire) == Some(6) &&
    @canonical.object_field(wire, "version")
    is Some(@canonical.String("actql-native-local-file-store-recovery/0.1")) &&
    @canonical.object_field(wire, "project_selection_cid")
    is Some(@canonical.String(selection_cid)) &&
    selection_cid == plan.project.cid() &&
    @canonical.object_field(wire, "installation_cid")
    is Some(@canonical.String(installation_cid)) &&
    installation_cid == binding_cid &&
    @canonical.object_field(wire, "root_cid")
    is Some(@canonical.String(root_cid)) &&
    @canonical.object_field(wire, "account_configuration_cid")
    is Some(@canonical.String(account_cid)) &&
    @canonical.object_field(wire, "rows") is Some(@canonical.Array(saved_rows)) &&
    @canonical.array_count(saved_rows) == count &&
    current() &&
    plan.select_in_original_read(self, cleanup) is Ok(Some(installation)) &&
    installation.binding == installation_cid &&
    installation.root_cid == root_cid &&
    installation.account_configuration_cid == account_cid &&
    installation.resource_wire(
      @host.client_request_authority_scope_cid(identity),
    )
    is Ok(resource) else {
    return Err(unavailable)
  }
  let rows = Array(capacity=count)
  for ordinal in 0..<count {
    guard current() &&
      @publication.effect_preview_ordered_row_identity(
        preview, member_index, ordinal,
      )
      is Some(row_cid) &&
      @publication.effect_preview_row_index(preview, member_index, row_cid)
      is Some(source_index) &&
      retained_effect_ordered_row_key(
        preview,
        evidence.row_keys,
        member_index,
        ordinal,
      )
      is Some(key) &&
      @publication.effect_preview_ordered_row_correlation_wire(
        preview, member_index, ordinal,
      ) ==
      Some(resource) &&
      @publication.effect_preview_ordered_row_intended_changes_wire(
        preview, member_index, ordinal,
      )
      is Some(changes) &&
      installation.prepare_request(resource, changes, limits.max_wire_bytes)
      is Some(request) &&
      @canonical.array_at(saved_rows, source_index)
      is Some(@canonical.Array(saved)) &&
      @canonical.array_count(saved) == 2 &&
      @canonical.array_at(saved, 0) is Some(@canonical.String(dispatch)) &&
      dispatch == @effect.effect_dispatch_key_cid(key) &&
      @canonical.array_at(saved, 1) is Some(@canonical.String(saved_request)) &&
      saved_request == request.canonical_request_cid else {
      return Err(unavailable)
    }
    rows.push(
      RegisteredStoreRow(
        {
          original_membership_cid: member_cid,
          dispatch_key_cid: dispatch,
          canonical_request_cid: saved_request,
        },
        request,
      ),
    )
  }
  Ok((installation, plan.application_capacity, rows))
}

///|
/// Restore the original signed STORE input from the same captured holding.
/// Provenance selects its inverse before opening the physical reader.
fn NativeLocalEffectResumeOriginal::restore_saved_store_input(
  self : Self,
  original : NativeLocalSavedEffectApprovalOriginal,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  ledger : @resources.Ledger,
  input : NativeLocalProjectFileStoreRequest,
  cleanup : NativeLocalHttpSourceCleanup,
) -> NativeLocalProjectFileStoreInput? {
  let definition = original.materials.run_definition
  guard @publication.run_definition_namespace(definition) is Some(namespace_id) &&
    store.custody_location() is Ok((store_authority, device, inode)) &&
    self.record.publication_binding is Some(original_store) &&
    installed_publication_binding(namespace_id, store_authority, device, inode)
    is Ok(current_store) &&
    current_store == original_store else {
    return None
  }
  let wire = original.wire_limits
  let limits : @values.ReferenceLimits = {
    max_bytes: wire.max_wire_bytes,
    max_nodes: wire.max_nodes,
    max_depth: wire.max_depth,
    max_text_units: wire.max_wire_bytes,
  }
  let current = () => self.file_store_work_live(operation)
  let read_allowed = self.with_approved_effect_read(
      () => Ok(self.authority_current()),
      controlled=operation,
    )
    is Ok(true)
  guard read_allowed && current() else { return None }
  let restored : (@publication_store.NativeEffectContentOriginal, String) = match
    @host.prepare_client_saved_store_content_capture(
      definition,
      namespace_id,
      store_authority,
      @host.client_request_authority_scope_cid(self.request),
      input.content_wire,
      limits,
    ) {
    Ok(Some((captured, saved_holding))) => {
      let (_, _, digest, size) = @publication.captured_content_reference_storage(
        captured,
      )
      guard @publication.captured_content_reference_identity(captured) ==
        input.content_ref_cid &&
        digest == input.content_cid &&
        size == input.content_byte_count else {
        return None
      }
      (Captured(captured), saved_holding)
    }
    Ok(None) => {
      guard @host.client_effect_allowed_serialization_run(
          original.materials.allowed,
        )
        is Ok(compiled) &&
        native_generated_content_binding(
          compiled,
          definition,
          self.request,
          namespace_id,
          store_authority,
        )
        is Ok(binding) &&
        @host.client_serialization_byte_holding_cid(
          compiled, definition, store_authority,
        )
        is Some(derived_holding) &&
        @publication.captured_content_generation_storage_fixed(
          original.captured,
          definition,
          store_authority,
          0,
        )
        is Some((saved_holding, saved_reference, saved_digest, saved_size, _)) &&
        derived_holding == saved_holding &&
        @publication.prepare_stored_generated_content_reference(
          input.content_wire,
          binding,
          limits,
        )
        is Ok(saved) &&
        @publication.stored_generated_content_reference_storage(saved)
        is (reference, _, _, digest, size) &&
        reference == saved_reference &&
        digest == saved_digest &&
        size.to_int64() == saved_size else {
        return None
      }
      (SavedGenerated(saved), saved_holding)
    }
    Err(_) => return None
  }
  let (candidate, holding) = restored
  let layout = match candidate {
    Captured(saved) =>
      store.captured_content_custody_construction_inventory(
        terminal_content_read_bytes,
        candidate=Some(saved),
      )
    SavedGenerated(saved) =>
      store.saved_generated_content_custody_construction_inventory(
        terminal_content_read_bytes, saved,
      )
    Generated(_) => return None
  }
  guard layout is Some(layout) &&
    @execution.preparation_representation_cost(layout) is Some(bytes) &&
    @resources.reserve_capacity(ledger, bytes, bytes) is Ok(reservation) else {
    return None
  }
  cleanup.retain(() => @resources.settle_capacity(ledger, reservation) is Ok(_))
  let prepared = match candidate {
    Captured(saved) => store.prepare_captured_content_custody(saved, holding)
    SavedGenerated(saved) =>
      store.prepare_saved_generated_content_custody(saved, holding)
    Generated(_) => return None
  }
  guard prepared is Ok(custody) else { return None }
  cleanup.retain(() => custody.retry_cleanup() is Ok(true))
  guard custody.restore() is Ok(_) &&
    current() &&
    custody.confirm(terminal_content_read_bytes) is Ok(_) &&
    current() else {
    return None
  }
  let available = () => {
    current() &&
    (match candidate {
      Captured(saved) => custody.matches_confirmed(saved)
      SavedGenerated(saved) => custody.matches_saved_generated_confirmed(saved)
      Generated(_) => false
    })
  }
  let issuer = @values.bind_reference_issuer(
    (_, wire) => wire == input.content_wire && available(),
    _ => available(),
  )
  let issued = match candidate {
    Captured(saved) =>
      @publication.issue_captured_content_reference(saved, issuer, limits)
    SavedGenerated(saved) =>
      @publication.issue_stored_generated_content_reference(
        saved, issuer, limits,
      )
    Generated(_) => return None
  }
  guard issued is Ok({ value: @values.Reference(reference), .. }) else {
    return None
  }
  Some({ reference, custody, original: candidate, })
}

///|
/// The original frontier and dispatch ACK own the physical attempt. A saved
/// receipt or response spends no attempt and never reopens the Content.
async fn NativeLocalSavedEffectFileWork::drive_registered_store_attempt(
  self : Self,
  continuation : NativeLocalEffectResumeOriginal,
  original : NativeLocalSavedEffectApprovalOriginal,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  ledger : @resources.Ledger,
  installation : NativeLocalProjectFileStoreInstallation,
  member_index : Int32,
  ordinal : Int32,
  dispatch_key_cid : String,
  request : NativeLocalProjectFileStoreRequest,
  saved : NativeSavedRegisteredEffectRow,
  owner : NativeLocalHttpSourceCleanup,
) -> Result[NativeFileEffectRowTerminal?, NativeLocalSavedEffectAnswerIssue] noraise {
  let attempt = if saved is RegisteredUnsent {
    match @resources.reserve_attempt(ledger, 0L, 0L, 0L) {
      Ok(reservation) => {
        self.reservation = Some(reservation)
        Some(reservation)
      }
      Err(issue) => return Err(SavedEffectAnswerApplication(Resource(issue)))
    }
  } else {
    None
  }
  let cleanup = NativeLocalHttpSourceCleanup::new()
  let return_child = () => cleanup.close()
  owner.retain(return_child)
  let result = continuation.drive_saved_project_file_store_row(
    installation,
    operation,
    original,
    member_index,
    ordinal,
    request,
    saved,
    @filesystem.project_file_store_staging_name(dispatch_key_cid),
    original.wire_limits.max_wire_bytes,
    () => {
      continuation.restore_saved_store_input(
        original, operation, store, ledger, request, cleanup,
      )
    },
    cleanup,
    () => {
      attempt is Some(reservation) &&
      @resources.consume_reserved_attempt(ledger, reservation) is Ok(_)
    },
    retain_response => cleanup.retain(retain_response),
  ) catch {
    _ => Err(HostAttestationUnavailable)
  }
  if !return_child() {
    return Err(SavedEffectAnswerAdoption(OriginalResourceScopePending))
  }
  guard owner.returns.last() is Some(last) && physical_equal(last, return_child) else {
    return Err(SavedEffectAnswerAdoption(CustodyLost))
  }
  ignore(owner.returns.pop())
  let returned = self.return_registered_effect_transfer(ledger, () => true)
  result
  .bind(value => returned.map(_ => value))
  .map_err(issue => SavedEffectAnswerResume(issue))
}
