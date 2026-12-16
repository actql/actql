///|
// The same defaults as the installed Local File connector. Nonempty
// directory names also spend the existing listing byte allowance.
let local_project_listing_bytes : Int32 = 16777216

///|
let local_project_listing_limits : @row_host.LocalFileSourceDeclarationLimits = {
  max_files: local_project_listing_bytes / 126,
  max_entries: local_project_listing_bytes,
  max_pages: 64,
  max_attempts: 64,
  max_listing_bytes: local_project_listing_bytes,
  max_duration_ms: 30000,
  max_path_bytes: 4096,
  max_page_bytes: 1048576,
}

///|
fn LocalCommandPreparationOriginal::fund_project_file_inventory(
  self : Self,
  inventory : @execution.PreparationRepresentationUnits,
) -> Result[Unit, LocalCommandPreparationIssue] {
  guard @execution.preparation_representation_cost(inventory) is Some(bytes) else {
    return Err(CommandUnavailable)
  }
  self.prepare_host_metadata(bytes, bytes)
}

///|
fn local_project_file_catalogs(
  owner : LocalCommandPreparationOriginal,
  project : LocalProjectConfiguration,
  path : String,
  wire : String,
) -> Array[@run_host.ClientProjectLocalFileCatalog]? raise ClientStop {
  let inventory = @run_host.client_project_connections_admission_construction_inventory(
    wire,
  ).unwrap_or_else(() => stop("InvalidProjectBindings"))
  command_preparation_result(owner.fund_project_file_inventory(inventory))
  let connections = @run_host.admit_client_project_connections(wire).unwrap_or_else(() => {
      stop("InvalidProjectBindings")
    },
  )
  let catalogs = []
  let location = local_product_selected_location(
    Some(local_project_absolute_path(project.directory, path)),
    None,
  )
  for index in 0..<connections.count() {
    guard connections.at(index) is Some((_, "local", _)) else { continue }
    let files = command_preparation_result(
      connections.funded_local_files(
        index,
        local_project_listing_limits.max_path_bytes,
        32,
        units => owner.fund_project_file_inventory(units),
        _ => CommandUnavailable,
      ),
    )
    let root = local_project_absolute_path(
      location.parent_path,
      files.root,
      ordinary_directory=true,
    )
    let limits = local_project_listing_limits
    let bytes = files
      .catalog_specification_capacity(root, limits)
      .unwrap_or_else(() => stop("LocalProjectBindingsUnavailable"))
    command_preparation_result(owner.prepare_host_metadata(bytes, bytes))
    let pending = files
      .prepare_catalog_specification(
        root,
        limits,
        listing_pages=Some(local_project_listing_bytes / 47),
      )
      .unwrap_or_else(() => stop("LocalProjectBindingsUnavailable"))
    let bytes = pending
      .construction_capacity()
      .unwrap_or_else(() => stop("LocalProjectBindingsUnavailable"))
    command_preparation_result(owner.prepare_host_metadata(bytes, bytes))
    catalogs.push(
      pending
      .issue()
      .unwrap_or_else(() => stop("LocalProjectBindingsUnavailable")),
    )
  }
  if catalogs.is_empty() {
    None
  } else {
    Some(catalogs)
  }
}

///|
fn LocalCommandPreparationOriginal::prepare_project_file_check(
  self : Self,
  base : @checked.CheckEnvironment,
  capture : @local_host.NativeLocalJournalCapture,
  principal : String,
  catalogs : Array[@run_host.ClientProjectLocalFileCatalog],
) -> @checked.CheckEnvironment raise ClientStop {
  let account = local_host_result(capture.configuration_in_original_read())
  let check = command_preparation_result(
    @run_host.prepare_funded_client_project_local_file_check(
      base,
      catalogs,
      account,
      principal,
      inventory => self.fund_project_file_inventory(inventory),
      _ => CommandUnavailable,
    ),
  )
  self.project_file_check = Some(check)
  check.environment
}

///|
fn LocalCommandPreparationOriginal::project_directory_listing(
  self : Self,
  connector : String,
  resource : String,
) -> (
  @row_host.RowDeclaration,
  @row_file.NativeRelationFileListingProvider,
  @row_file.NativeRelationFileLimits,
)? raise ClientStop {
  guard resource == "files" &&
    self.project_file_check is Some(check) &&
    self.project.bind(project => project.file_catalogs) is Some(catalogs) &&
    catalogs
    .iter()
    .find_first(catalog => catalog.declaration.connector_id == connector)
    is Some(catalog) &&
    self.journal is Some(capture) else {
    return None
  }
  let authority = local_host_result(
    capture.authority_scope_cid_in_original_read(check.principal, connector),
  )
  let known : Set[String] = Set([])
  let issuer = @admitted.bind_reference_issuer(
    (contract, wire) => {
      contract.shape is @contract.ResourceRef(resource_kind="file") &&
      known.contains(wire)
    },
    _ => !self.closing && !self.closed,
  )
  let contract = local_file_reference_contract().unwrap_or_else(() => {
    stop("LocalSourceInputSelectionUnavailable")
  })
  let issue_resource = path => {
    local_issue_listed_file(
      catalog.scope_cid,
      authority,
      path,
      known,
      issuer,
      contract,
    )
  }
  let defaults = local_project_listing_limits
  let limits : @row_file.NativeRelationFileLimits = {
    page: {
      max_rows: 256,
      max_bytes: defaults.max_page_bytes,
      max_nodes: 8192,
      max_depth: 32,
    },
    max_work: local_project_mock_file_limits().max_work,
    chunk_bytes: 65536,
    diagnostic_ceiling: 4096,
  }
  let walk : @row_file.NativeDirectoryListingLimits = {
    max_entries: defaults.max_entries,
    max_files: defaults.max_files,
    max_depth: 32,
    max_path_bytes: defaults.max_path_bytes,
    max_examined_bytes: defaults.max_listing_bytes,
    max_file_bytes: 16777216L,
    max_read_bytes: 67108864L,
    max_duration_ms: defaults.max_duration_ms.to_int64(),
  }
  let provider = @row_file.prepare_native_relation_directory_listing_provider(
    catalog.declaration,
    resource,
    catalog.resolved_root(),
    limits,
    walk,
    catalog.content_version(),
    issuer,
    issue_resource,
    local_status_watch_now,
  ).unwrap_or_else(() => stop("LocalSourceInputSelectionUnavailable"))
  Some((catalog.declaration, provider, limits))
}

///|
fn local_issue_listed_file(
  scope : String,
  authority : String,
  path : String,
  known : Set[String],
  issuer : @admitted.ReferenceIssuer,
  contract : @contract.Contract,
) -> Result[@admitted.CheckedValue, @row_file.NativeRelationFileIssue] {
  guard local_project_mock_file_cid({
      "root_scope": Json::string(scope),
      "path": Json::string(path),
    })
    is Ok(cid) &&
    local_project_mock_relation_wire({
      "$actql_ref": "resource",
      "version": "actql-resource-ref/0.1",
      "provider_namespace": "local",
      "resource_kind": "file",
      "provider_identity_cid": Json::string(scope),
      "authority_scope_cid": Json::string(authority),
      "boundary_cid": Json::string(scope),
      "identity_cid": Json::string(cid),
    })
    is Ok(wire) else {
    return Err(InvalidInput)
  }
  known.insert(wire)
  @admitted.issue_reference(issuer, contract, wire, {
    max_bytes: @utf8.encode(wire).length(),
    max_nodes: 9,
    max_depth: 1,
    max_text_units: wire.length(),
  }).map_err(_ => @row_file.InvalidInput)
}
