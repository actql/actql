///|
// Physical listing only. The common Host owns Source selection, RowRead,
// allowance and the closure that checks the selected Project in its Read.
pub(all) struct NativeLocalProjectDirectory {
  list : async (() -> Bool, (String, String, Int64, Int64, Int32) -> Bool) -> Bool noraise
  close : async () -> Bool noraise
  retry_close : () -> Bool
}

///|
pub(all) struct NativeLocalProjectDirectoryLimits {
  depth : Int32
  path_bytes : Int32
  entries : Int32
  files : Int32
  select_file : (String) -> Result[Bool, Unit]
  file_bytes : Int32
  read_bytes : Int32
  examined_bytes : Int32
  duration_ms : Int32
}

///|
pub type NativeLocalProjectDirectoryOpen = (
  String,
  Bool,
  () -> Bool,
  NativeLocalProjectDirectoryLimits,
) -> NativeLocalProjectDirectory

///|
pub type NativeLocalProjectFiles = NativeLocalProjectDirectoryOpen

///|
priv struct NativeLocalAdoptedProjectFiles {
  directory : String
  project : NativeLocalSelectedFile
  connectors : NativeLocalSelectedFile
}

///|
fn NativeLocalJournalCapture::owner_project_text(
  self : Self,
  selected : NativeLocalSelectedFile,
) -> Result[String, Unit] {
  self
  .selected_configuration_in_original_read(selected.name)
  .map_err(_ => ())
  .bind(body => {
    guard body == selected.body &&
      self.fund_saved_result_read_metadata(
        body.length().to_int64() * 2L,
        body.length().to_int64() * 2L,
      ) else {
      return Err(())
    }
    Ok(@utf8.decode(body)) catch {
      _ => Err(())
    }
  })
}

///|
/// Recheck the selected installation files under the same entered Host Read.
/// The adopted Root and its selected-file scratch allowance already own I/O.
fn NativeLocalJournalCapture::owner_project_current(
  self : Self,
  selected : NativeLocalAdoptedProjectFiles,
) -> Bool {
  guard self.check_original_read_lifetime() is Ok(_) &&
    self.opening is JournalAcquired(host) &&
    host.session.source_path == selected.directory &&
    host.session.source_root.private_ownership() is Ok(owner) &&
    owner == host.session.source_ownership else {
    return false
  }
  let check = (file : NativeLocalSelectedFile) => {
    guard host.session.selected_configuration(file.name) is Ok(body) &&
      body == file.body else {
      return false
    }
    match
      local_adoption_read(
        host.session.source_root,
        file.name,
        file.generation.size,
      ) {
      Ok((body, generation)) =>
        generation == file.generation && body == file.body
      Err(issue) => {
        ignore(host.session.retain_read_issue(issue))
        false
      }
    }
  }
  check(selected.project) && check(selected.connectors)
}

///|
priv struct NativeLocalProjectListingCatalog {
  catalog : @host.ClientProjectLocalFileCatalog
  content_version : Bool
}

///|
priv struct NativeLocalProjectListingCheck {
  check : @host.ClientProjectLocalFileCheck
  catalogs : Array[NativeLocalProjectListingCatalog]
  current : () -> Bool
}

///|
priv enum NativeLocalProjectFileDeclaration {
  SelectedProjectFileDeclaration(
    NativeLocalProjectSourceSelection,
    NativeLocalPreparedProjectFiles,
  )
  AdoptedProjectListingDeclaration(NativeLocalProjectListingCheck)
}

///|
const PROJECT_FILE_LISTING_RESPONSE_BYTES : Int32 = 1048576

///|
// Each emitted ResourceRef carries four full CIDs. Use that lower bound on
// its wire extent to quote the number of rows in a bounded response.
let project_file_listing_limits : @rows.LocalFileSourceDeclarationLimits = {
  max_files: PROJECT_FILE_LISTING_RESPONSE_BYTES /
  (4 * ("sha256:".length() + 64)),
  max_entries: 100000,
  max_pages: 1,
  max_attempts: 1,
  max_listing_bytes: PROJECT_FILE_LISTING_RESPONSE_BYTES,
  max_duration_ms: 30000,
  max_path_bytes: 4096,
  max_page_bytes: PROJECT_FILE_LISTING_RESPONSE_BYTES,
}

///|
let project_file_max_body_bytes : Int32 = 16777216

///|
// A single directory response must fit the existing wire and value
// envelopes. The number of paths examined by the directory is independent.
let project_file_listing_input_limits : @rows.RowInputLimits = {
  let declaration = project_file_listing_limits
  let input = @local.installed_row_input_policy(
    declaration.max_files,
    declaration.max_page_bytes,
    declaration.max_page_bytes,
    16,
    declaration.max_files,
  )
  let page = input.page
  {
    ..input,
    page: {
      ..page,
      max_nodes: Int32::min(page.max_nodes, input.retention.max_nodes),
    },
  }
}

///|
fn project_file_lookup_policy() -> Json {
  local_file_lookup_policy(
    project_file_listing_limits.max_page_bytes.to_int64(),
    @host.CLIENT_LOCAL_RUN_DEFINITION_LIFETIME_MS,
  )
}

///|
fn NativeLocalJournalCapture::read_project_connections_in_original_read(
  self : Self,
) -> Result[
  (@host.ClientProjectConnections, NativeLocalAdoptedProjectFiles)?,
  NativeLocalAdoptionIssue,
] {
  guard self.check_original_read_lifetime() is Ok(_) &&
    self.opening is JournalAcquired(host) else {
    return Err(CustodyLost)
  }
  let installation = host.session.settings.files
  guard installation
    .iter()
    .find_first(file => file.name == NATIVE_REGISTERED_MODEL_PROJECT_FILE)
    is Some(project_original) else {
    return Ok(None)
  }
  guard self.owner_project_text(project_original) is Ok(project_text) &&
    native_local_select_project_metadata(project_text, None)
    is Ok((project, profile, named_profile)) else {
    return Err(CustodyLost)
  }
  guard !named_profile &&
    profile is None &&
    project.mock_catalog_file() is None &&
    project.mock_data_file() is None &&
    project.mock_answer_count() == 0 &&
    project.lock_file() is None &&
    project.connectors_file() is Some(path) else {
    return Ok(None)
  }
  guard registered_project_installation_file(path) is Some(name) &&
    installation.iter().find_first(file => file.name == name)
    is Some(connector_original) &&
    self.owner_project_text(connector_original) is Ok(connections) else {
    return Err(CustodyLost)
  }
  let selected : NativeLocalAdoptedProjectFiles = {
    directory: host.session.source_path,
    project: project_original,
    connectors: connector_original,
  }
  guard @host.client_project_connections_admission_construction_inventory(
      connections,
    )
    is Some(inventory) else {
    return Err(CustodyLost)
  }
  self
  .fund_project_read_construction(inventory, false)
  .bind(_ => {
    guard @host.admit_client_project_connections(connections) is Ok(connections) &&
      connections.retained_inventory() is Some(retained) else {
      return Err(CustodyLost)
    }
    self
    .fund_project_read_construction(retained, true)
    .map(_ => Some((connections, selected)))
  })
}

///|
// The approval binding uses the same visible Catalog as initial admission.
// Construct the physical Site only for the original Source execution.
fn NativeLocalJournalCapture::prepare_project_listing_check(
  journal : Self,
  environment : @checked.CheckEnvironment,
  principal : String,
  visibility : ((String, String) -> Bool)?,
) -> Result[NativeLocalProjectListingCheck?, NativeLocalFilePreparationIssue] {
  let visible = visibility.unwrap_or((connection, resource) => {
    journal.authorize_in_original_read({
      principal,
      connection,
      resource,
      operation: "read",
    })
    is Ok(@authorization.Allow(_))
  })
  let (connections, selected) = match
    journal.read_project_connections_in_original_read() {
    Ok(Some(value)) => value
    Ok(None) => return Ok(None)
    Err(_) => return Err(Environment)
  }
  let current = () => journal.owner_project_current(selected)
  let catalogs = match
    journal.prepare_project_file_catalogs(connections, selected.directory, connection => {
      visible(connection, "files") && current()
    }) {
    Ok(catalogs) => catalogs
    Err(issue) => return Err(issue)
  }
  if catalogs.is_empty() {
    return Ok(None)
  }
  guard journal.configuration_in_original_read() is Ok(account) &&
    journal.opening is JournalAcquired(host) else {
    return Err(Environment)
  }
  let store_targets = match
    journal.project_file_store_check_targets(
      catalogs,
      host.adoption_cid,
      account,
      principal,
      visibility.unwrap_or((_, _) => true),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard store_targets.is_empty() || current() else { return Err(Environment) }
  journal
  .prepare_project_catalog_check(
    environment,
    catalogs,
    account,
    principal,
    store_targets~,
    visible=(connection, resource) => {
      (resource == "files" || resource == "contents") &&
      visible(connection, resource)
    },
  )
  .map(check => Some({ check, catalogs, current, }))
}

///|
fn NativeLocalJournalCapture::prepare_project_catalog_check(
  journal : Self,
  environment : @checked.CheckEnvironment,
  catalogs : Array[NativeLocalProjectListingCatalog],
  account : @authorization.AdmittedAccountConfiguration,
  principal : String,
  visible~ : (String, String) -> Bool,
  store_targets~ : Array[@host.ClientProjectLocalFileStoreTarget],
) -> Result[@host.ClientProjectLocalFileCheck, NativeLocalFilePreparationIssue] {
  @host.prepare_funded_client_project_local_file_check(
    environment,
    catalogs.map(binding => binding.catalog),
    account,
    principal,
    units => {
      journal
      .fund_project_read_construction(units, true)
      .map_err(issue => NativeLocalFilePreparationIssue::Authority(issue))
    },
    _ => Environment,
    lookup_policy=Some(project_file_lookup_policy()),
    prepare_working=Some((units, placement) => {
      journal
      .fund_project_read_construction(units, false, placement=Some(placement))
      .map_err(issue => Authority(issue))
    }),
    visible~,
    store_targets~,
  )
}

///|
fn NativeLocalJournalCapture::prepare_project_file_catalogs(
  journal : Self,
  connections : @host.ClientProjectConnections,
  directory : String,
  iceberg_visible : (String) -> Bool,
) -> Result[
  Array[NativeLocalProjectListingCatalog],
  NativeLocalFilePreparationIssue,
] {
  let catalogs : Array[NativeLocalProjectListingCatalog] = []
  for index in 0..<connections.count() {
    guard connections.at(index) is Some((connection, "local", _)) else {
      continue
    }
    let entry = match
      connections.funded_local_files(
        index,
        project_file_listing_limits.max_path_bytes,
        32,
        units => {
          journal
          .fund_project_read_construction(units, true)
          .map_err(issue => NativeLocalFilePreparationIssue::Authority(issue))
        },
        code => {
          if code is @host.LocalIcebergUnsupported &&
            iceberg_visible(connection) {
            LocalIcebergUnsupported(connection)
          } else {
            Environment
          }
        },
        working=Some(units => {
          journal
          .fund_project_read_construction(units, false)
          .map_err(issue => NativeLocalFilePreparationIssue::Authority(issue))
        }),
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    guard native_local_project_absolute_path(
        directory,
        entry.root,
        ordinary_file=true,
        ordinary_directory=true,
      )
      is Some(root) &&
      entry.catalog_specification_capacity(root, project_file_listing_limits)
      is Ok(cost) else {
      return Err(Environment)
    }
    if journal.reserve_saved_result_read_metadata(cost, cost) is Err(issue) {
      return Err(Authority(issue))
    }
    guard entry.prepare_catalog_specification(root, project_file_listing_limits)
      is Ok(specification) &&
      specification.construction_capacity() is Ok(capacity) else {
      return Err(Environment)
    }
    if journal.reserve_saved_result_read_metadata(capacity, capacity)
      is Err(issue) {
      return Err(Authority(issue))
    }
    guard specification.issue() is Ok(original) else { return Err(Environment) }
    let catalog = match
      original.bind_content_profile(
        (peak, retained) => {
          journal
          .fund_project_read_construction(peak, false)
          .bind(_ => journal.fund_project_read_construction(retained, true))
          .map_err(issue => NativeLocalFilePreparationIssue::Authority(issue))
        },
        Environment,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    catalogs.push({ catalog, content_version: entry.content_version, })
  }
  Ok(catalogs)
}

///|
/// Project Check aliases from the selected File Catalog in the active Read.
/// This static projection does not create a Source reader or open a data root.
pub fn NativeLocalJournalCapture::prepare_selected_project_file_check(
  journal : Self,
  selection : NativeLocalProjectSourceSelection,
  environment : @checked.CheckEnvironment,
  principal : String,
  installed : NativeLocalInstalledSources?,
  visibility~ : ((String, String) -> Bool)? = None,
) -> Result[
  (
    @checked.CheckEnvironment,
    @source_publication.PreparedPublishedQueryEnvironment,
    String,
  )?,
  NativeLocalFilePreparationIssue,
] {
  journal
  .prepare_selected_project_files(
    selection, environment, principal, installed, visibility,
  )
  .map(original => {
    original.map(value => {
      let check = value.check
      (check.environment, check.prepared, check.publication)
    })
  })
}

///|
priv struct NativeLocalPreparedProjectFiles {
  check : @host.ClientProjectLocalFileCheck
  catalogs : Array[NativeLocalProjectListingCatalog]
  account : @authorization.AdmittedAccountConfiguration
  standard_account : NativeLocalStandardProjectAccount?
}

///|
fn NativeLocalJournalCapture::prepare_selected_project_files(
  journal : Self,
  selection : NativeLocalProjectSourceSelection,
  environment : @checked.CheckEnvironment,
  principal : String,
  installed : NativeLocalInstalledSources?,
  visibility : ((String, String) -> Bool)?,
) -> Result[NativeLocalPreparedProjectFiles?, NativeLocalFilePreparationIssue] {
  guard journal.opening is JournalAcquired(host) &&
    selection.adoption_cid == host.adoption_cid else {
    return Err(Environment)
  }
  // An excluded directory contributes no File declarations to the selected
  // Project. The Project's independently selected HTTP sources remain usable.
  guard native_project_directory_access(installed, Some(selection.connections))
    is DirectoryAvailable else {
    return Ok(None)
  }
  guard journal.configuration_in_original_read() is Ok(current) else {
    return Err(Environment)
  }
  let visible = visibility.unwrap_or((_, _) => true)
  let catalog_visible = original_read_resource_visibility(
    Some(journal.read_account_memo(current)),
    principal,
  )
  let catalogs = match
    journal.prepare_project_file_catalogs(
      selection.connections,
      selection.directory,
      connection => {
        catalog_visible(connection, "files") && visible(connection, "files")
      },
    ) {
    Ok(catalogs) => catalogs
    Err(issue) => return Err(issue)
  }
  if catalogs.is_empty() {
    return Ok(None)
  }
  let standard_account = if visibility is None &&
    selection.standard_account == Some(current.configuration_cid()) {
    Some(NativeLocalStandardProjectAccount::{
      original_cid: current.configuration_cid(),
    })
  } else {
    None
  }
  let account = if standard_account is Some(_) {
    let views = catalogs
      .iter()
      .flat_map(binding => {
        let declaration = binding.catalog.declaration
        declaration.views
        .iter()
        .map(view => (declaration.connector_id, view.resource))
      })
    let count = catalogs
      .iter()
      .fold(init=0L, (count, binding) => {
        count + binding.catalog.declaration.views.length().to_int64()
      })
    match journal.prepare_standard_project_source_account(count, views) {
      Ok(account) => account
      Err(issue) => return Err(Authority(issue))
    }
  } else {
    current
  }
  let store_targets = match
    journal.project_file_store_check_targets(
      catalogs,
      selection.selection_cid,
      current,
      principal,
      visible,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  journal
  .prepare_project_catalog_check(
    environment,
    catalogs,
    account,
    principal,
    visible~,
    store_targets~,
  )
  .map(check => Some({ check, catalogs, account, standard_account, }))
}

///|
/// Keep the complete logical inventory in the original Read ledger. The
/// codecs allocate text and wire buffers separately from records and arrays,
/// so their combined tariff is not the requested Native contiguous span.
fn NativeLocalJournalCapture::fund_project_read_construction(
  self : Self,
  units : @execution.PreparationRepresentationUnits,
  retain_output : Bool,
  placement~ : @execution.PreparationRepresentationUnits? = None,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard @execution.preparation_representation_cost(units) is Some(bytes) &&
    native_read_construction_placement(placement.unwrap_or(units)) is Some(raw) else {
    return Err(ConfigurationLimit)
  }
  self
  .with_original_journal_queries((_, queries) => {
    queries
    .reserve_metadata_construction(bytes, bytes, raw, retain_output~)
    .map_err(issue => Journal(issue))
  })
  .map(_ => ())
}

///|
// Text, reference and scalar storage, and wire buffers are separate allocations
// even when their complete inventories overlap in the original Read ledger.
fn native_read_construction_placement(
  placement : @execution.PreparationRepresentationUnits,
) -> Int64? {
  guard @execution.checked_preparation_add_product(
      placement.reference_slots,
      placement.scalar_words,
      1L,
    )
    is Some(slots) &&
    @resources.managed_text_reference_placement(
      placement.owned_utf16_units,
      reference_slots=slots,
    )
    is Some(text_or_array) else {
    return None
  }
  Some(
    Int64::max(
      text_or_array,
      Int64::max(
        @resources.managed_record_placement(
          placement.reference_slots,
          placement.scalar_words,
        ),
        @resources.managed_byte_buffer_placement(placement.owned_wire_bytes),
      ),
    ),
  )
}

///|
fn native_project_listing_sources(
  original : NativeLocalProjectFiles,
  catalogs : Array[NativeLocalProjectListingCatalog],
  journal : NativeLocalJournalCapture,
  scope : String,
  project_current : () -> Bool,
  physical_workspace : Int64,
  account~ : @authorization.AdmittedAccountConfiguration? = None,
  standard_account~ : NativeLocalStandardProjectAccount? = None,
  primitives~ : @filesystem.LocalRootPrimitives? = None,
) -> Result[NativeLocalSiteSources, Unit] {
  let limits = project_file_listing_limits
  let bytes = limits.max_page_bytes.to_int64()
  let working = @rows.row_listing_response_workspace(limits.max_page_bytes) +
    physical_workspace
  guard @rows.row_listing_report_inventory(
      limits.max_files.to_int64(),
      bytes,
      bytes,
    )
    is Some(report) &&
    @execution.preparation_representation_cost(
      @row_file.native_file_listing_rows_inventory(),
    )
    is Some(driver) &&
    @execution.execution_capacity(
      @execution.execution_capacity_retained_bytes(report) + driver,
      @execution.execution_capacity_execution_bytes(report) + driver,
    )
    is Some(report) else {
    return Err(())
  }
  let select = source => {
    catalogs
    .iter()
    .filter_map(binding => {
      match @rows.row_declaration_view(binding.catalog.declaration, source) {
        Some({ resource: "files", .. }) => Some((binding, false))
        Some({ resource: "contents", .. }) => Some((binding, true))
        _ => None
      }
    })
    .next()
  }
  Ok({
    collections: [],
    describe: source => {
      select(source).map(pair => {
        let (binding, content) = pair
        {
          connection: binding.catalog.declaration.connector_id,
          account,
          declaration: binding.catalog.declaration,
          provider: None,
          standard_account,
          installation: None,
          file_geometry: None,
          listing_report: if content {
            None
          } else {
            Some(report)
          },
          input_limits: project_file_listing_input_limits,
          transfer_bytes: bytes,
          execution_bytes: working,
        }
      })
    },
    read: async fn(input) noraise {
      let { source, occurrence, current, .. } = input
      guard select(source) is Some((binding, false)) &&
        current() &&
        input.begin_file_row_read(binding.catalog.declaration) is Some(selected) else {
        return project_file_read_refused()
      }
      let stopped = Ref(true)
      let nonce = "project-file-listing-" + occurrence.index().to_string()
      let run = match
        selected.start(
          input,
          nonce,
          _ => stopped.val,
          bytes,
          working,
          listing=true,
        ) {
        Ok(run) => run
        Err(issue) => {
          let refusal = project_file_read_refused(read=Some(selected.read))
          return { ..refusal, failure: Some(issue), }
        }
      }
      receive_project_directory(
        original,
        binding,
        scope,
        selected,
        run,
        stopped,
        current,
        () => {
          input
          .http_access()
          .with_original_read(journal, authorized => {
            authorized() && project_current()
          })
          is Ok(true)
        },
      )
    },
    read_keyed: async fn(input) noraise {
      guard select(input.source) is Some((binding, true)) else {
        return {
          capture: None,
          close: () => true,
          stopped: true,
          failure: None,
        }
      }
      read_project_file_content(
        input, binding, journal, scope, project_current, primitives,
      )
    },
  })
}

///|
fn project_file_read_refused(
  read~ : @local.ClientInstalledSourceRead? = None,
) -> NativeLocalSiteReadOutcome {
  {
    capture: None,
    close: () => {
      match read {
        Some(original) => @local.retire_installed_source_read(original) is Ok(_)
        None => true
      }
    },
    stopped: true,
    failure: None,
  }
}

///|
async fn receive_project_directory(
  original : NativeLocalProjectFiles,
  binding : NativeLocalProjectListingCatalog,
  scope : String,
  selected : NativeLocalFileRowRead,
  run : @rows.RowRun,
  stopped : Ref[Bool],
  current : () -> Bool,
  check_project : () -> Bool,
) -> NativeLocalSiteReadOutcome noraise {
  let allowed = () => current() && selected.current()
  let limits = project_file_listing_limits
  let page_limits = project_file_listing_input_limits.page
  let known : Set[String] = Set([])
  let issuer = @values.bind_reference_issuer(
    (_, wire) => known.contains(wire),
    _ => true,
  )
  guard @row_file.prepare_native_file_listing_rows(
      run,
      page_limits,
      issuer,
      () => selected.borrow(run),
      _ => (),
      () => stopped.val,
    )
    is Ok(listing) &&
    listing.begin_request() is Ok(_) &&
    listing.begin_response() is Ok(_) &&
    @rows.row_run_listing_walk_counts(run) is Ok((files, entries)) &&
    files <= page_limits.max_rows.to_int64() &&
    entries <= limits.max_entries.to_int64() &&
    allowed() else {
    return project_file_read_refused(read=Some(selected.read))
  }
  let physical = original(
    binding.catalog.directory(),
    binding.content_version,
    allowed,
    {
      depth: 32,
      path_bytes: limits.max_path_bytes,
      entries: entries.to_int(),
      files: files.to_int(),
      select_file: path => {
        guard allowed() else { return Err(()) }
        if @filesystem.is_project_file_store_staging_path(path) {
          return Ok(false)
        }
        @rows.select_row_run_listing_path(run, path).map_err(_ => ())
      },
      file_bytes: project_file_max_body_bytes,
      read_bytes: 67108864,
      examined_bytes: limits.max_listing_bytes,
      duration_ms: limits.max_duration_ms,
    },
  )
  stopped.val = false
  let close = () => {
    if !stopped.val && (physical.retry_close)() {
      stopped.val = true
    }
    stopped.val && selected.retire()
  }
  let items : Array[Json] = []
  let mut page_bytes = 64
  let started = native_file_monotonic_now()
  let observed = (physical.list)(check_project, (
    path,
    version,
    size,
    seconds,
    nanos,
  ) => {
    guard allowed() &&
      items.length() < page_limits.max_rows &&
      @values.epoch_parts_timestamp(seconds, nanos) is Some(modified) else {
      return false
    }
    let resource = project_file_resource(binding, scope, path)
    let wire = resource.stringify()
    let item : Json = {
      "resource": resource,
      "version": version,
      "name": path,
      "path": path,
      "size": size.to_string(),
      "modified_time": modified,
      "media_type": project_file_media_type(path),
      "size_bytes": if size <= 9007199254740991L {
        Json::number(size.to_double())
      } else {
        Json::null()
      },
      "modified_at": modified,
    }
    let extent = @utf8.encode(item.stringify()).length() + 1
    guard extent <= page_limits.max_bytes - page_bytes else { return false }
    page_bytes += extent
    known.insert(wire)
    items.push(item)
    true
  })
  let closed = (physical.close)()
  stopped.val = closed
  let refusal : NativeLocalSiteReadOutcome = {
    capture: None,
    close,
    stopped: closed,
    failure: None,
  }
  guard observed && closed && allowed() else { return refusal }
  let body : Json = {
    "items": Json::array(items),
    "request_token": Json::null(),
    "next_token": Json::null(),
  }
  let page = @utf8.encode(body.stringify())
  let now = native_file_monotonic_now()
  guard started >= 0L &&
    now >= started &&
    listing.charge(page) is Ok(charge) &&
    listing.begin_page(charge, page, now - started) is Ok(_) else {
    return refusal
  }
  complete_native_file_listing(
    selected.selection,
    run,
    listing,
    started,
    refusal,
    allowed,
  )
}

///|
async fn complete_native_file_listing(
  selected : @local.ClientInstalledOriginalSourceRead,
  run : @rows.RowRun,
  listing : @row_file.NativeFileListingRows,
  started : Int64,
  refusal : NativeLocalSiteReadOutcome,
  allowed : () -> Bool,
) -> NativeLocalSiteReadOutcome noraise {
  let mut last = started
  while allowed() {
    let now = native_file_monotonic_now()
    if now < last {
      return refusal
    }
    last = now
    match listing.advance_page(64, now - started) {
      Ok(true) =>
        return match
          @local.capture_installed_received_rows(
            selected,
            run,
            allowed,
            () => true,
            RetainListing,
          ) {
          Ok(capture) => { ..refusal, capture: Some(capture), }
          Err(NotCurrent) => refusal
          Err(Read(issue)) =>
            {
              ..refusal,
              failure: Some(native_file_source_read_failure(issue)),
            }
          Err(Row(issue)) =>
            { ..refusal, failure: Some(native_file_row_failure(issue)), }
        }
      Ok(false) => ()
      Err(Source(ListingLimit(ListingEvidence))) =>
        return { ..refusal, failure: Some(FileListingEvidenceLimit), }
      Err(_) => return refusal
    }
  }
  refusal
}

///|
fn NativeLocalJournalCapture::prepare_project_file_declaration(
  journal : Self,
  environment : @checked.CheckEnvironment,
  principal : String,
  visibility : ((String, String) -> Bool)?,
  selected_sources : (String, NativeLocalInstalledSources?)?,
) -> Result[NativeLocalProjectFileDeclaration?, NativeLocalFilePreparationIssue] {
  guard journal.opening is JournalAcquired(host) else {
    return Err(Environment)
  }
  let installed = match selected_sources {
    Some((_, installed)) => installed
    None =>
      host.session.retained_product.bind(product => product.operator_source)
  }
  let selection = match journal.project_source_selection_in_original_read() {
    Ok(value) => value
    Err(issue) => return Err(Authority(issue))
  }
  if selected_sources is Some((cid, _)) &&
    selection.map(original => original.selection_cid) != Some(cid) {
    return Err(Authority(CustodyLost))
  }
  if selection is Some(selection) {
    return journal
      .prepare_selected_project_files(
        selection, environment, principal, installed, visibility,
      )
      .map(project => {
        project.map(original => {
          SelectedProjectFileDeclaration(selection, original)
        })
      })
  }
  if installed is Some(_) {
    return Ok(None)
  }
  journal
  .prepare_project_listing_check(environment, principal, visibility)
  .map(project => {
    project.map(original => AdoptedProjectListingDeclaration(original))
  })
}

///|
/// Borrow the same declaration as initial Project File preparation, without
/// opening a Source directory or establishing a new Project selection.
pub fn NativeLocalJournalCapture::prepare_current_project_file_environment_in_original_read(
  journal : Self,
  environment : @checked.CheckEnvironment,
  principal : String,
) -> Result[@checked.CheckEnvironment, NativeLocalFilePreparationIssue] {
  journal
  .prepare_project_file_declaration(environment, principal, None, None)
  .map(project => {
    match project {
      Some(SelectedProjectFileDeclaration(_, original)) =>
        original.check.environment
      Some(AdoptedProjectListingDeclaration(original)) =>
        original.check.environment
      None => environment
    }
  })
}

///|
pub fn NativeLocalFileRun::prepare_project_directory(
  self : Self,
  journal : NativeLocalJournalCapture,
  environment : @checked.CheckEnvironment,
  principal : String,
  scope : String,
  open_directory : NativeLocalProjectDirectoryOpen,
  visibility~ : ((String, String) -> Bool)? = None,
  physical_workspace~ : Int64 = 0L,
  selected_sources~ : (String, NativeLocalInstalledSources?)? = None,
) -> Result[
  (
    @checked.CheckEnvironment,
    @source_publication.PreparedPublishedQueryEnvironment,
    String,
  )?,
  NativeLocalFilePreparationIssue,
] {
  guard journal.opening is JournalAcquired(host) else {
    return Err(Environment)
  }
  let declaration = match
    journal.prepare_project_file_declaration(
      environment, principal, visibility, selected_sources,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if declaration is Some(SelectedProjectFileDeclaration(selection, project)) {
    return self
      .bind_selected_project_files(
        journal, principal, scope, open_directory, physical_workspace, selection,
        project,
      )
      .map(value => Some(value))
  }
  guard declaration is Some(AdoptedProjectListingDeclaration(project)) else {
    return Ok(None)
  }
  native_project_listing_sources(
    open_directory,
    project.catalogs,
    journal,
    scope,
    project.current,
    physical_workspace,
    primitives=host.session.root_primitives,
  )
  .map_err(_ => Environment)
  .map(site => {
    self.project_site = combine_native_local_site_sources([site])
    let check = project.check
    Some((check.environment, check.prepared, check.publication))
  })
}

///|
fn project_file_media_type(name : String) -> String {
  let dot = name.rev_find(".")
  let extension = match dot {
    Some(index) => name[index + 1:].to_owned().to_lower()
    None => ""
  }
  match extension {
    "txt" => "text/plain"
    "md" => "text/markdown"
    "csv" => "text/csv"
    "json" => "application/json"
    "jsonl" => "application/x-ndjson"
    "pdf" => "application/pdf"
    "png" => "image/png"
    "jpg" | "jpeg" => "image/jpeg"
    "xml" => "application/xml"
    _ => "application/octet-stream"
  }
}

///|
/// Use the selection already checked by this Read. Only a real File
/// declaration needs a directory reader or File issuer inventory.
fn NativeLocalFileRun::bind_selected_project_files(
  self : Self,
  journal : NativeLocalJournalCapture,
  principal : String,
  scope : String,
  open_directory : NativeLocalProjectDirectoryOpen,
  physical_workspace : Int64,
  selection : NativeLocalProjectSourceSelection,
  project : NativeLocalPreparedProjectFiles,
) -> Result[
  (
    @checked.CheckEnvironment,
    @source_publication.PreparedPublishedQueryEnvironment,
    String,
  ),
  NativeLocalFilePreparationIssue,
] {
  guard journal.opening is JournalAcquired(host) else {
    return Err(Environment)
  }
  let current = () => {
    journal.with_original_journal_queries((host, queries) => {
      Ok(
        host.project_source_selection_is_current(
          selection.selection_cid,
          queries.operation_access().reads,
        ),
      )
    })
    is Ok(true)
  }
  let directory = native_project_listing_sources(
    open_directory,
    project.catalogs,
    journal,
    scope,
    current,
    physical_workspace,
    account=Some(project.account),
    standard_account=project.standard_account,
    primitives=host.session.root_primitives,
  ).map_err(_ => Environment)
  return directory.bind(directory => {
    let csv = native_project_csv_sources(
      journal,
      project,
      principal,
      host.session.root_primitives,
    )
    self.project_site = combine_native_local_site_sources([directory, csv])
    self.project_file_selection = Some(selection.selection_cid)
    self.recovered_project_listings = Some({
      selection: selection.selection_cid,
      catalogs: project.catalogs,
    })
    let check = project.check
    // Return the original Project publication. The final request combines
    // it with declarations and any selected REST publication exactly once.
    Ok((check.environment, check.prepared, check.publication))
  })
}
