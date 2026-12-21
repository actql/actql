///|
// Physical listing only. The common Host owns Source selection, RowRead,
// allowance and the closure that checks the selected Project in its Read.
pub(all) struct NativeLocalProjectDirectory {
  list : async (
    () -> Bool,
    (String, String, Int64, Int64, Int32, String) -> Bool,
  ) -> Bool noraise
  close : async () -> Bool noraise
  retry_close : () -> Bool
}

///|
pub(all) struct NativeLocalProjectDirectoryLimits {
  depth : Int32
  path_bytes : Int32
  entries : Int32
  files : Int32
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
pub struct NativeLocalProjectFiles {
  priv directory : String
  priv open : NativeLocalProjectDirectoryOpen
  priv primitives : @local_primitives.LocalFilesystemPrimitives[
    @filesystem.NativeFilesystemIssue,
  ]
  priv mut read_failure : @bounded_files.NativeBoundedTextFailure?
}

///|
pub fn native_local_project_files(
  directory : String,
  primitives : @local_primitives.LocalFilesystemPrimitives[
    @filesystem.NativeFilesystemIssue,
  ],
  open : NativeLocalProjectDirectoryOpen,
) -> NativeLocalProjectFiles? {
  guard native_local_project_absolute_path(
      directory,
      ".",
      ordinary_file=true,
      ordinary_directory=true,
    ) ==
    Some(directory) else {
    return None
  }
  Some({ directory, primitives, open, read_failure: None, })
}

///|
pub fn NativeLocalProjectFiles::return_read(self : Self) -> Bool {
  if self.read_failure is Some(failure) {
    if failure.retry_cleanup() is Err(_) {
      return false
    }
    self.read_failure = None
  }
  true
}

///|
fn NativeLocalProjectFiles::project_text(
  self : Self,
  journal : NativeLocalJournalCapture,
  location : (String, String),
  retain_output~ : Bool = true,
) -> Result[@bounded_files.NativeBoundedTextOriginal?, Unit] {
  guard journal.check_original_read_lifetime() is Ok(_) && self.return_read() else {
    return Err(())
  }
  let (root, name) = location
  match
    @bounded_files.read_project_text_in_current_read(
      root,
      name,
      4096,
      bytes => {
        journal.fund_saved_result_read_metadata(
          8L * bytes + 65536L,
          8L * bytes + 65536L,
          retain_output~,
        )
      },
      primitives=Some(self.primitives),
    ) {
    Ok(original) => Ok(Some(original))
    Err(failure) => {
      self.read_failure = Some(failure)
      if !self.return_read() {
        Err(())
      } else if failure.issue() is @bounded_files.Missing {
        Ok(None)
      } else {
        Err(())
      }
    }
  }
}

///|
fn NativeLocalProjectFiles::find_project(
  self : Self,
  journal : NativeLocalJournalCapture,
  retain_output~ : Bool = true,
) -> Result[((String, String), @bounded_files.NativeBoundedTextOriginal)?, Unit] {
  let mut directory = self.directory
  while directory != "/" {
    let location = (directory, "actql.config.json")
    match self.project_text(journal, location, retain_output~) {
      Ok(Some(text)) => return Ok(Some((location, text)))
      Ok(None) =>
        match native_local_project_parent(directory) {
          Some(parent) => directory = parent
          None => return Ok(None)
        }
      Err(issue) => return Err(issue)
    }
  } nobreak {
    Ok(None)
  }
}

///|
fn NativeLocalProjectFiles::project_documents_current(
  self : Self,
  journal : NativeLocalJournalCapture,
  project : ((String, String), @bounded_files.NativeBoundedTextOriginal),
  connectors : ((String, String), @bounded_files.NativeBoundedTextOriginal),
) -> Bool {
  guard self.find_project(journal, retain_output=false)
    is Ok(Some((location, current))) &&
    location == project.0 &&
    project.1.same_project_file(current) else {
    return false
  }
  match self.project_text(journal, connectors.0, retain_output=false) {
    Ok(Some(current)) => connectors.1.same_project_file(current)
    _ => false
  }
}

///|
priv struct NativeLocalProjectListingCatalog {
  catalog : @host.ClientProjectLocalFileCatalog
  content_version : Bool
}

///|
priv struct NativeLocalProjectListings {
  check : @host.ClientProjectLocalFileCheck
  site : NativeLocalSiteSources
}

///|
let project_file_listing_limits : @rows.LocalFileSourceDeclarationLimits = {
  max_files: 256,
  max_entries: 100000,
  max_pages: 1,
  max_attempts: 1,
  max_listing_bytes: 1048576,
  max_duration_ms: 30000,
  max_path_bytes: 4096,
  max_page_bytes: 1048576,
}

///|
fn NativeLocalJournalCapture::prepare_project_listings(
  journal : Self,
  original : NativeLocalProjectFiles,
  environment : @checked.CheckEnvironment,
  principal : String,
  scope : String,
  visible : (String, String) -> Bool,
) -> Result[NativeLocalProjectListings?, Unit] {
  let (project_location, project_text) = match original.find_project(journal) {
    Ok(None) => return Ok(None)
    Ok(Some(project)) => project
    Err(issue) => return Err(issue)
  }
  guard native_local_select_project_metadata(project_text.wire(), None)
    is Ok((project, profile, named_profile)) else {
    return Err(())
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
  guard native_local_input_file_location(
      project_location.0,
      path,
      ordinary_file=false,
    )
    is Some(location) else {
    return Err(())
  }
  let connector_text = match original.project_text(journal, location) {
    Ok(Some(text)) => text
    Ok(None) => return Err(())
    Err(issue) => return Err(issue)
  }
  let connections = connector_text.wire()
  let fund_metadata = (units, retain_output) => {
    guard @execution.preparation_representation_cost(units) is Some(bytes) &&
      journal.fund_saved_result_read_metadata(bytes, bytes, retain_output~) else {
      return Err(())
    }
    Ok(())
  }
  let fund = units => fund_metadata(units, true)
  guard @host.client_project_connections_admission_construction_inventory(
      connections,
    )
    is Some(inventory) &&
    fund(inventory) is Ok(_) &&
    @host.admit_client_project_connections(connections) is Ok(connections) else {
    return Err(())
  }
  let catalogs : Array[NativeLocalProjectListingCatalog] = []
  for index in 0..<connections.count() {
    guard connections.at(index) is Some((_, "local", _)) else { continue }
    guard connections.funded_local_files(
        index,
        project_file_listing_limits.max_path_bytes,
        32,
        fund,
        _ => (),
      )
      is Ok(entry) &&
      native_local_project_absolute_path(
        location.0,
        entry.root,
        ordinary_file=true,
        ordinary_directory=true,
      )
      is Some(root) &&
      entry.catalog_specification_capacity(root, project_file_listing_limits)
      is Ok(specification) &&
      journal.fund_saved_result_read_metadata(specification, specification) &&
      entry.prepare_catalog_specification(root, project_file_listing_limits)
      is Ok(specification) &&
      specification.construction_capacity() is Ok(capacity) &&
      journal.fund_saved_result_read_metadata(capacity, capacity) &&
      specification.issue() is Ok(catalog) else {
      return Err(())
    }
    catalogs.push({ catalog, content_version: entry.content_version, })
  }
  if catalogs.is_empty() {
    return Ok(None)
  }
  guard journal.configuration_in_original_read() is Ok(account) else {
    return Err(())
  }
  @host.prepare_funded_client_project_local_file_check(
    environment,
    catalogs.map(binding => binding.catalog),
    account,
    principal,
    fund,
    _ => (),
    prepare_working=Some(units => fund_metadata(units, false)),
    visible=(connection, resource) => {
      resource == "files" && visible(connection, resource)
    },
  ).bind(check => {
    let current = () => {
      original.project_documents_current(
        journal,
        (project_location, project_text),
        (location, connector_text),
      )
    }
    native_project_listing_sources(original, catalogs, journal, scope, current).map(site => {
        Some({ check, site, })
      },
    )
  })
}

///|
fn native_project_listing_sources(
  original : NativeLocalProjectFiles,
  catalogs : Array[NativeLocalProjectListingCatalog],
  journal : NativeLocalJournalCapture,
  scope : String,
  project_current : () -> Bool,
) -> Result[NativeLocalSiteSources, Unit] {
  let limits = project_file_listing_limits
  let bytes = limits.max_page_bytes.to_int64()
  guard @rows.row_listing_report_inventory(
      limits.max_files.to_int64(),
      bytes,
      bytes,
    )
    is Some(report) else {
    return Err(())
  }
  let select = source => {
    catalogs
    .iter()
    .find_first(binding => {
      @rows.row_declaration_view(binding.catalog.declaration, source)
      is Some({ resource: "files", .. })
    })
  }
  Ok({
    describe: source => {
      select(source).map(binding => {
        connection: binding.catalog.declaration.connector_id,
        declaration: binding.catalog.declaration,
        provider: None,
        listing_report: Some(report),
        input_limits: @local.installed_row_input_policy(
          limits.max_files,
          limits.max_page_bytes,
          4096,
          16,
          limits.max_files,
        ),
        transfer_bytes: bytes,
        execution_bytes: 4L * bytes,
      })
    },
    read: async fn(
      source,
      prepared,
      request,
      slot,
      managed,
      ledger,
      current,
      in_original_read,
    ) noraise {
      guard select(source) is Some(binding) && current() else {
        return project_listing_refused()
      }
      let catalog = binding.catalog
      guard @local.begin_installed_original_source_read(
          managed,
          prepared,
          request,
          catalog.declaration,
          slot.occurrence,
          coordinates=Some((slot.subject.stage, slot.subject.input, slot.task)),
        )
        is Ok(selected) else {
        return project_listing_refused()
      }
      let stopped = Ref(true)
      let nonce = "project-file-listing-" + slot.occurrence.to_string()
      let stop = _ => stopped.val
      let (read, run, borrow) = match selected {
        @local.OriginalQueryRead(read, _, acquisition, _) => {
          guard @local.start_installed_source_read_listing_rows(
              read,
              acquisition,
              Some(report),
              nonce,
              stop,
              bytes,
              4L * bytes,
            )
            is Ok(run) else {
            return project_listing_refused(read=Some(read))
          }
          (read, run, () => @rows.borrow_row_run_responses(run, acquisition))
        }
        @local.OriginalWholeRead(read, _, acquisition, capacity) => {
          guard @local.check_installed_whole_listing_capacity(
              capacity, acquisition,
            ) &&
            @local.start_installed_whole_source_read_rows(
              read,
              acquisition,
              nonce,
              stop,
              bytes,
              4L * bytes,
              expected_ledger=Some(ledger),
            )
            is Ok(run) else {
            return project_listing_refused(read=Some(read))
          }
          (
            read,
            run,
            () => @rows.borrow_row_input_run_responses(run, acquisition),
          )
        }
        _ => return project_listing_refused()
      }
      receive_project_directory(
        original,
        binding,
        scope,
        read,
        run,
        borrow,
        stopped,
        current,
        () => in_original_read(journal, project_current),
      )
    },
    read_keyed: fn(_) { { capture: None, close: () => true, stopped: true, } },
  })
}

///|
fn project_listing_refused(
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
  read : @local.ClientInstalledSourceRead,
  run : @rows.RowRun,
  borrow : () -> Result[@rows.RowRunResponseBorrow, @rows.RowHostIssue],
  stopped : Ref[Bool],
  current : () -> Bool,
  check_project : () -> Bool,
) -> NativeLocalSiteReadOutcome noraise {
  let allowed = () => {
    current() && @local.check_installed_source_read_current(read) is Ok(_)
  }
  let limits = project_file_listing_limits
  let known : Set[String] = Set([], capacity=limits.max_files)
  let issuer = @values.bind_reference_issuer(
    (_, wire) => known.contains(wire),
    _ => true,
  )
  guard @rows.begin_row_run_with_page_limits(
      run,
      {
        max_bytes: limits.max_page_bytes,
        max_nodes: 4096,
        max_depth: 16,
        max_rows: limits.max_files,
      },
      limits.max_files,
      reference_issuer=Some(issuer),
    )
    is Ok(_) &&
    borrow() is Ok(responses) &&
    @rows.bind_row_run_response_borrow_cleanup(responses, () => stopped.val)
    is Ok(_) &&
    @rows.begin_row_run_response_attempt(responses) is Ok(_) &&
    @rows.begin_row_run_listing_request(run, None, 0L) is Ok(_) &&
    allowed() else {
    return project_listing_refused(read=Some(read))
  }
  let physical = (original.open)(
    binding.catalog.directory(),
    binding.content_version,
    allowed,
    {
      depth: 32,
      path_bytes: limits.max_path_bytes,
      entries: limits.max_entries,
      files: limits.max_files,
      file_bytes: 16777216,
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
    stopped.val && @local.retire_installed_source_read(read) is Ok(_)
  }
  let items : Array[Json] = []
  let mut page_bytes = 64
  let started = @env.now().reinterpret_as_int64()
  let observed = (physical.list)(check_project, (
    path,
    version,
    size,
    seconds,
    nanos,
    media,
  ) => {
    guard allowed() &&
      items.length() < limits.max_files &&
      @values.epoch_parts_timestamp(seconds, nanos) is Some(modified) else {
      return false
    }
    let boundary = binding.catalog.scope_cid
    let identity : Json = { "path": path, "root_scope": boundary }
    let resource : Json = {
      "$actql_ref": "resource",
      "authority_scope_cid": scope,
      "boundary_cid": boundary,
      "identity_cid": "sha256:" + @sha.hex(@utf8.encode(identity.stringify())),
      "provider_identity_cid": boundary,
      "provider_namespace": "local",
      "resource_kind": "file",
      "version": "actql-resource-ref/0.1",
    }
    let wire = resource.stringify()
    let item : Json = {
      "resource": resource,
      "version": version,
      "name": path,
      "path": path,
      "size": size.to_string(),
      "modified_time": modified,
      "media_type": media,
      "size_bytes": if size <= 9007199254740991L {
        Json::number(size.to_double())
      } else {
        Json::null()
      },
      "modified_at": modified,
    }
    let extent = @utf8.encode(item.stringify()).length() + 1
    guard extent <= limits.max_page_bytes - page_bytes else { return false }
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
  let elapsed = @env.now().reinterpret_as_int64() - started
  guard @rows.begin_row_run_listing_page(
      run,
      @utf8.encode(body.stringify()),
      elapsed,
    )
    is Ok(_) else {
    return refusal
  }
  while allowed() {
    match @rows.advance_row_run_listing_page(run, 64, elapsed) {
      Ok(ListingPageComplete(..)) => break
      Ok(ListingPageContinue(..)) => ()
      Err(_) => return refusal
    }
  }
  guard allowed() &&
    @rows.finish_row_run(run) is Ok(_) &&
    @rows.begin_row_capture(run) is Ok(_) else {
    return refusal
  }
  while allowed() {
    match @rows.advance_row_capture(run, 64) {
      Ok((true, _)) =>
        return { ..refusal, capture: @rows.capture_row_run(run).to_option(), }
      Ok((false, _)) => ()
      Err(_) => return refusal
    }
  }
  refusal
}
