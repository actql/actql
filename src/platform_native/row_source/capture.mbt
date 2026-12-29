///|
/// One explicitly selected read-only physical projection. These are DATA,
/// not a Source installation, Account decision, Run or permission to read.
/// The trusted Host retains and authorizes the selected declaration and path.
pub(all) struct NativeRelationFileSelection {
  directory : String
  name : String
  resource : String
  items_path : Array[String]
  key_path : Array[String]?
  primary_identity : String
}

///|
/// Selected physical decoder bounds. Independent diagnostics enforce their
/// finite component envelope; a managed caller funds its actual selected profile.
pub(all) struct NativeRelationFileLimits {
  page : @rows.RowPageLimits
  max_work : Int32
  chunk_bytes : Int32
  diagnostic_ceiling : Int32
}

///|
pub(all) enum NativeRelationFileIssue {
  InvalidInput
  Unavailable
  ForeignOriginal
  Capacity
  FileLimit
  Filesystem(@files.NativeFilesystemIssue)
  Execution(@arena.InstalledArenaRetainedExecutionIssue)
  Resource(@resources.LedgerIssue)
  Row(@rows.RowHostIssue)
  Document(@rows.RowSourceIssue)
  Mapping(@rows.RowMappingIssue)
  ManagedRead(@local.ClientInstalledSourceReadIssue)
  Content(@publication.GeneratedContentReferenceIssue)
  Store(@store.NativePublicationStoreIssue)
  Lookup(@publication_host.ClientKeyedRequestIssue)
}

///|
priv enum NativeRelationFileAcquisition {
  FileQueryAcquisition(@rows.RowAcquisition)
  FileInputAcquisition(@rows.RowInputAcquisition)
  ManagedFileKeyedAcquisition(
    @rows.RowKeyedAcquisition,
    @local.ClientInstalledKeyedSourceRead,
    NativeRelationFilePreparedProvider,
    @admitted.ReferenceIssuer,
  )
  InstalledRows(
    @local.ClientInstalledOriginalSourceRead,
    @execution.ExecutionCapacity,
    NativeRelationFileListingProvider?,
  )
}

///|
priv enum FileCapturePhase {
  Prepared
  Reading
  Received
  RawResponse
  Listing
  ContentReady
  KeyedPage
  Parsed
  Capturing
  Captured
  Failed
  Closing
  Closed
}

///|
/// All partial construction and cleanup stay with this same original. The
/// caller retains this object and its supplied physical domain until close
/// succeeds and all escaped capture aliases have been retired.
struct NativeRelationFileCapture {
  mut original : NativeRelationFileCapture?
  mut arena : @arena.InstalledArenaHost?
  mut execution : @arena.InstalledArenaRetainedExecution?
  mut ledger : @resources.Ledger?
  mut metadata : @resources.CapacityReservation?
  mut selection : NativeRelationFileSelection?
  limits : NativeRelationFileLimits
  mut declaration : @rows.RowDeclaration?
  mut acquisition : NativeRelationFileAcquisition?
  root_primitives : @files.LocalRootPrimitives?
  mut content : NativeRelationFileContent?
  mut response_provider : NativeRelationFilePreparedProvider?
  mut run : @rows.RowRun?
  mut responses : @rows.RowRunResponseBorrow?
  mut listing_rows : NativeFileListingRows?
  mut root : @files.Root?
  mut rejected_root : @files.NativeRootOpenFailure?
  mut observation : @files.NativeFileObservation?
  mut reader : @files.Reader?
  mut rejected_reader : @files.NativeReaderOpenFailure?
  mut buffer : FixedArray[Byte]?
  mut bytes : Bytes?
  mut document : @rows.RelationDocument?
  mut target : @rows.RelationTargetDocument?
  mut query_remainder : @execution.ExecutionCapacity?
  mut charge : @rows.RowPageCharge?
  mut keyed_result : @rows.RowKeyedSourceCapture?
  mut result : @rows.RowSourceCapture?
  mut offset : Int32
  mut listing_started_ms : Int64
  mut listing_last_ms : Int64
  mut transport_complete : Bool
  mut transport_retired : Bool
  mut transient_retired : Bool
  mut phase : FileCapturePhase
  mut advancing : Bool
  mut failure : NativeRelationFileFailure?
}

///|
/// The first issue is immutable. An acquired owner remains available only for
/// its original cleanup; returning this carrier never acknowledges retirement.
struct NativeRelationFileFailure {
  issue : NativeRelationFileIssue
  owner : NativeRelationFileCapture?
}

///|
pub fn NativeRelationFileFailure::issue(self : Self) -> NativeRelationFileIssue {
  self.issue
}

///|
/// Return the failed child's transport without retiring its original RowRun.
pub fn NativeRelationFileFailure::close_transport_for_cleanup(
  self : Self,
) -> Result[Bool, NativeRelationFileIssue] {
  match self.owner {
    None => Ok(true)
    Some(owner) => owner.close_transport_for_cleanup()
  }
}

///|
pub fn NativeRelationFileFailure::retry_cleanup(
  self : Self,
) -> Result[Bool, NativeRelationFileIssue] {
  match self.owner {
    None => Ok(true)
    Some(owner) => owner.close()
  }
}

///|
priv suberror FileCaptureStop {
  FileCaptureStop(NativeRelationFileIssue)
}

///|
fn[T] file_require(
  value : Result[T, NativeRelationFileIssue],
) -> T raise FileCaptureStop {
  match value {
    Ok(value) => value
    Err(issue) => raise FileCaptureStop(issue)
  }
}

///|
fn NativeRelationFileCapture::fail(
  self : Self,
  issue : NativeRelationFileIssue,
) -> NativeRelationFileFailure {
  match self.failure {
    Some(failure) => failure
    None => {
      // Successful original close already severed every physical child. A
      // reentrant late error must not revive a retired native cleanup owner.
      if !self.same() {
        return { issue, owner: None, }
      }
      if self.content is Some(content) &&
        !content.io_complete &&
        content.input is Some(input) {
        @publication_host.fail_client_keyed_request_io(input.request)
      }
      let failure = { issue, owner: Some(self), }
      self.failure = Some(failure)
      self.phase = Failed
      failure
    }
  }
}

///|
fn NativeRelationFileCapture::same(self : Self) -> Bool {
  self.original is Some(original) && physical_equal(original, self)
}

///|
// Reuse the actual RowRun's normal-use state after callbacks. Pending native
// cleanup can retain a stopped RowRun/Reader; that is never a new I/O permit.
fn NativeRelationFileCapture::normal_original(self : Self) -> Bool {
  self.same() &&
  (match self.run {
    Some(run) => @rows.row_run_normal_available(run)
    None => self.phase is Prepared
  })
}

///|
fn NativeRelationFileCapture::current(
  self : Self,
  content_request~ : @publication_host.ClientKeyedRequest? = None,
) -> Bool {
  guard self.normal_original() &&
    self.failure is None &&
    !(self.phase is Closing) &&
    !(self.phase is Closed) &&
    self.arena is Some(arena) &&
    self.execution is Some(execution) &&
    self.ledger is Some(ledger) else {
    return false
  }
  guard arena.borrow_domain_retained_execution_ledger(execution) is Ok(original) &&
    physical_equal(original, ledger) else {
    return false
  }
  if self.acquisition
    is Some(ManagedFileKeyedAcquisition(acquisition, read, _, _)) {
    guard @local.check_installed_keyed_source_read_ledger(
        read,
        ledger,
        content_request~,
      )
      is Ok(_) else {
      return false
    }
    return self.normal_original() &&
      self.failure is None &&
      !(self.phase is Closing) &&
      !(self.phase is Closed) &&
      self.ledger is Some(retained) &&
      physical_equal(retained, ledger) &&
      self.acquisition
      is Some(ManagedFileKeyedAcquisition(actual, original_read, _, _)) &&
      physical_equal(actual, acquisition) &&
      physical_equal(original_read, read) &&
      @local.installed_keyed_source_read_acquisition_matches(read, acquisition)
  }
  if self.acquisition is Some(InstalledRows(selected, provider, _) as original) {
    guard @local.installed_original_source_read(selected) is Some(read) &&
      @local.check_installed_source_read_ledger(read, ledger) is Ok(_) else {
      return false
    }
    // The parent callback may retire the child. Compare retained originals
    // after it returns, without borrowing a second physical Read.
    return self.normal_original() &&
      self.failure is None &&
      !(self.phase is Closing) &&
      !(self.phase is Closed) &&
      self.ledger is Some(retained) &&
      physical_equal(retained, ledger) &&
      self.acquisition is Some(active) &&
      physical_equal(active, original) &&
      file_read_provider_matches(selected, provider)
  }
  self.normal_original()
}

///|
/// A Store return can leave the physical Read while its Source children are
/// still live. Check every borrower before entering cleanup on their behalf.
/// A closed child has already dropped its execution and needs no new entry.
pub fn enter_original_file_source_cleanup(
  arena : @arena.InstalledArenaHost,
  execution : @arena.InstalledArenaRetainedExecution,
  captures : Array[NativeRelationFileCapture],
  failures : Array[NativeRelationFileFailure],
) -> Result[Unit, NativeRelationFileIssue] {
  let mut pending = false
  fn check(owner : NativeRelationFileCapture) -> Bool {
    if owner.phase is Closed {
      return true
    }
    pending = true
    owner.same() &&
    owner.arena is Some(host) &&
    physical_equal(host, arena) &&
    owner.execution is Some(original) &&
    physical_equal(original, execution)
  }
  for owner in captures {
    if !check(owner) {
      return Err(ForeignOriginal)
    }
  }
  for failure in failures {
    if failure.owner is Some(owner) && !check(owner) {
      return Err(ForeignOriginal)
    }
  }
  if !pending {
    return Ok(())
  }
  let placement = match
    arena.observe_domain_retained_execution_scope(execution) {
    Ok(value) => Ok(value)
    Err(_) => arena.observe_domain_retained_execution_cleanup_scope(execution)
  }
  match placement {
    Err(issue) => Err(Execution(issue))
    Ok(@resources.RetainedReadEntered) => Ok(())
    Ok(@resources.RetainedReadUnentered) =>
      arena
      .enter_domain_retained_execution_cleanup(execution)
      .map_err(issue => Execution(issue))
  }
}

///|
fn NativeRelationFileCapture::cleanup_entered(self : Self) -> Bool {
  guard self.same() &&
    self.arena is Some(arena) &&
    self.execution is Some(execution) else {
    return false
  }
  arena.observe_domain_retained_execution_scope(execution)
  is Ok(@resources.RetainedReadEntered) ||
  arena.observe_domain_retained_execution_cleanup_scope(execution)
  is Ok(@resources.RetainedReadEntered)
}

///|
/// Only the actual transport's completion and the same original attempt are
/// observed here. This verifier supplies no Account or journal authorization.
fn NativeRelationFileCapture::verify(
  self : Self,
  attempt : @rows.RowAttempt,
) -> Bool {
  self.current() &&
  self.transport_complete &&
  self.transport_retired &&
  self.run is Some(run) &&
  physical_equal(@rows.row_run_attempt(run), attempt)
}

///|
fn file_capture_text(value : String, maximum : Int32) -> Bool {
  !value.is_empty() && value.length() <= maximum && !value.contains("\u{0000}")
}

///|
/// Bound only trusted selection DATA; this issues no original or permission.
pub fn native_relation_file_input_valid(
  value : NativeRelationFileSelection,
  limits : NativeRelationFileLimits,
) -> Bool {
  // The independent component keeps its original finite fixture envelope.
  // An admitted managed Source instead funds its selected profile below.
  file_capture_selected_input_valid(value, limits) &&
  limits.page.max_bytes <= 65536
}

///|
// Same physical implementation shape. A managed original must quote/fund the
// actual supplied byte ceiling before allocation; component maxima are not a
// second normal Source policy. All other implemented protocol bounds remain.
fn file_capture_selected_input_valid(
  value : NativeRelationFileSelection,
  limits : NativeRelationFileLimits,
  prepared_query~ : Bool = false,
) -> Bool {
  file_capture_text(value.directory, 4096) &&
  file_capture_text(value.name, 64) &&
  !value.name.contains("/") &&
  !value.name.contains("\\") &&
  value.name != "." &&
  value.name != ".." &&
  file_capture_text(value.resource, 4096) &&
  file_capture_text(value.primary_identity, 4096) &&
  value.items_path.length() > 0 &&
  value.items_path.length() <= 16 &&
  value.items_path.all(item => file_capture_text(item, 4096)) &&
  (match value.key_path {
    None => true
    Some(path) =>
      path.length() > 0 &&
      path.length() <= 16 &&
      path.all(item => file_capture_text(item, 4096))
  }) &&
  limits.page.max_bytes > 0 &&
  limits.page.max_nodes > 0 &&
  (prepared_query || limits.page.max_nodes <= 8192) &&
  limits.page.max_depth > 0 &&
  limits.page.max_depth <= 32 &&
  limits.page.max_rows > 0 &&
  limits.max_work > 0 &&
  limits.max_work <= 20000000 &&
  limits.chunk_bytes > 0 &&
  limits.chunk_bytes <= 65536 &&
  limits.diagnostic_ceiling > 0 &&
  limits.diagnostic_ceiling <= 4096
}

///|
pub(all) enum NativeRelationFilePlan {
  QueryPlan(@planning.QueryRequirement, @rows.RowAcquisition)
  WholePlan(@rows.RowInputAcquisition)
  InstalledPlan(
    @local.ClientInstalledOriginalSourceRead,
    @execution.ExecutionCapacity,
    NativeRelationFileListingProvider?,
  )
}

///|
fn file_read_provider_matches(
  selected : @local.ClientInstalledOriginalSourceRead,
  provider : @execution.ExecutionCapacity,
) -> Bool {
  match selected {
    OriginalQueryRead(read, _, acquisition, _) =>
      @local.installed_source_read_provider_matches(read, acquisition, provider)
    OriginalWholeRead(read, _, acquisition, capacity) =>
      @local.installed_whole_source_read_capacity_matches(
        read, capacity, acquisition, provider,
      )
    SourceOccurrenceMismatch => false
  }
}

///|
/// A scoped component supplies its checked acquisition. Installed reads
/// retain the Plan-selected provider, including the original listing issuer.
pub fn prepare_native_relation_file_capture(
  arena : @arena.InstalledArenaHost,
  execution : @arena.InstalledArenaRetainedExecution,
  declaration : @rows.RowDeclaration,
  plan : NativeRelationFilePlan,
  nonce : String,
  selection : NativeRelationFileSelection,
  limits : NativeRelationFileLimits,
  prepared_provider~ : NativeRelationFilePreparedProvider? = None,
) -> Result[NativeRelationFileCapture, NativeRelationFileFailure] {
  let invalid = Err(NativeRelationFileFailure::{
    issue: InvalidInput,
    owner: None,
  })
  let foreign = Err(NativeRelationFileFailure::{
    issue: ForeignOriginal,
    owner: None,
  })
  if !file_capture_text(nonce, 128) {
    return invalid
  }
  let (original, data, bounds, prepared, listing) = match plan {
    InstalledPlan(selected, provider, listing) => {
      guard file_read_provider_matches(selected, provider) else {
        return foreign
      }
      match listing {
        Some(value) => {
          guard physical_equal(value.declaration, declaration) &&
            physical_equal(value.capacity, provider) else {
            return foreign
          }
          (
            InstalledRows(selected, provider, listing),
            value.physical.selection,
            value.physical.limits,
            Some(value.physical),
            true,
          )
        }
        None => {
          if prepared_provider is Some(value) &&
            (
              !physical_equal(value.declaration, declaration) ||
              !physical_equal(value.capacity, provider) ||
              !file_capture_provider_matches(value, selection, limits)
            ) {
            return foreign
          }
          guard file_capture_selected_input_valid(
            selection,
            limits,
            prepared_query=selected is OriginalQueryRead(_) &&
              prepared_provider is Some(_),
          ) else {
            return invalid
          }
          (
            InstalledRows(selected, provider, None),
            selection,
            limits,
            prepared_provider,
            false,
          )
        }
      }
    }
    QueryPlan(_, acquisition) =>
      (FileQueryAcquisition(acquisition), selection, limits, None, false)
    WholePlan(acquisition) =>
      (FileInputAcquisition(acquisition), selection, limits, None, false)
  }
  if !(plan is InstalledPlan(_)) &&
    !native_relation_file_input_valid(selection, limits) {
    return invalid
  }
  let (source, checked) = match plan {
    QueryPlan(requirement, acquisition)
    | InstalledPlan(OriginalQueryRead(_, requirement, acquisition, _), _, _) => {
      if @rows.row_acquisition_is_listing(acquisition) != listing {
        return invalid
      }
      if plan is InstalledPlan(_) &&
        @rows.row_acquisition_measures_file_query(acquisition) &&
        prepared is None {
        return foreign
      }
      (
        @planning.query_requirement_source(requirement).0,
        @rows.check_row_acquisition_original(
          acquisition, declaration, requirement,
        ),
      )
    }
    WholePlan(acquisition)
    | InstalledPlan(OriginalWholeRead(_, _, acquisition, _), _, _) => {
      if @rows.row_input_acquisition_is_listing(acquisition) != listing {
        return invalid
      }
      (
        @rows.row_input_acquisition_facts(acquisition).source_ref,
        @rows.check_row_input_acquisition_declaration(acquisition, declaration),
      )
    }
    InstalledPlan(SourceOccurrenceMismatch, _, _) => return foreign
  }
  if checked is Err(issue) {
    return Err({ issue: Row(issue), owner: None, })
  }
  prepare_native_relation_file_capture_original(
    arena,
    execution,
    declaration,
    source,
    original,
    nonce,
    data,
    bounds,
    prepared_provider=prepared,
  )
}

///|
fn prepare_native_relation_file_capture_original(
  arena : @arena.InstalledArenaHost,
  execution : @arena.InstalledArenaRetainedExecution,
  declaration : @rows.RowDeclaration,
  source_ref : String,
  original : NativeRelationFileAcquisition,
  nonce : String,
  selection : NativeRelationFileSelection,
  limits : NativeRelationFileLimits,
  prepared_provider~ : NativeRelationFilePreparedProvider? = None,
  content~ : NativeRelationFileContentInput? = None,
  root_primitives? : @files.LocalRootPrimitives,
) -> Result[NativeRelationFileCapture, NativeRelationFileFailure] {
  let listing = match original {
    InstalledRows(_, _, Some(_)) => true
    _ => false
  }
  let ledger = match arena.borrow_domain_retained_execution_ledger(execution) {
    Ok(value) => value
    Err(issue) => return Err({ issue: Execution(issue), owner: None, })
  }
  let (metadata_retained, metadata_execution) = match
    file_capture_construction_capacity(
      selection,
      limits,
      original,
      prepared_provider,
      content,
      None,
    ) {
    Some(value) => value
    None => return Err({ issue: Capacity, owner: None, })
  }
  let metadata = match
    @resources.reserve_capacity(ledger, metadata_retained, metadata_execution) {
    Ok(value) => value
    Err(issue) => return Err({ issue: Resource(issue), owner: None, })
  }
  let selected = {
    ..selection,
    items_path: selection.items_path.copy(),
    key_path: selection.key_path.map(path => path.copy()),
  }
  let owner : NativeRelationFileCapture = {
    original: None,
    arena: Some(arena),
    execution: Some(execution),
    ledger: Some(ledger),
    metadata: Some(metadata),
    selection: Some(selected),
    limits,
    declaration: Some(declaration),
    acquisition: Some(original),
    root_primitives,
    content: content.map(input => native_relation_file_content(input)),
    response_provider: prepared_provider,
    run: None,
    responses: None,
    listing_rows: None,
    root: None,
    rejected_root: None,
    observation: None,
    reader: None,
    rejected_reader: None,
    buffer: None,
    bytes: None,
    document: None,
    target: None,
    query_remainder: None,
    charge: None,
    keyed_result: None,
    result: None,
    offset: 0,
    listing_started_ms: -1L,
    listing_last_ms: -1L,
    transport_complete: false,
    transport_retired: false,
    transient_retired: false,
    phase: Prepared,
    advancing: false,
    failure: None,
  }
  owner.original = Some(owner)
  try {
    let public_resource = match original {
      ManagedFileKeyedAcquisition(acquisition, _, _, _) =>
        @rows.row_keyed_acquisition_resource(acquisition)
      InstalledRows(_, _, Some(listing)) => listing.resource
      _ => selected.resource
    }
    guard @rows.row_declaration_view(declaration, source_ref) is Some(view) &&
      view.resource == public_resource else {
      raise FileCaptureStop(ForeignOriginal)
    }
    let capacity = match original {
      ManagedFileKeyedAcquisition(_, _, provider, _) => provider.capacity
      InstalledRows(_, _, Some(listing)) => listing.capacity
      _ =>
        match prepared_provider {
          Some(original) => original.capacity
          None => {
            let contract = file_require(
              @rows.relation_document_projection_contract(
                declaration,
                selected.resource,
                selected.primary_identity,
                limits.page,
              ).map_err(issue => Mapping(issue)),
            )
            let capacity = file_capture_provider_capacity(
              selected, limits, contract,
            ).unwrap_or_else(() => raise FileCaptureStop(Capacity))
            capacity
          }
        }
    }
    let run = match original {
      ManagedFileKeyedAcquisition(acquisition, read, _, _) =>
        file_require(
          @local.start_installed_keyed_source_read_rows(
            read,
            acquisition,
            nonce,
            attempt => owner.verify(attempt),
            limits.page.max_bytes.to_int64(),
            limits.page.max_bytes.to_int64(),
            _ => owner.transport_retired && owner.transient_retired,
          ).map_err(issue => ManagedRead(issue)),
        )
      FileQueryAcquisition(acquisition) =>
        file_require(
          @rows.start_accounted_provider_row_acquisition(
            acquisition,
            Some(capacity),
            nonce,
            attempt => owner.verify(attempt),
            ledger,
            limits.page.max_bytes.to_int64(),
            limits.page.max_bytes.to_int64(),
          ).map_err(issue => Row(issue)),
        )
      FileInputAcquisition(acquisition) =>
        file_require(
          @rows.start_accounted_row_input_acquisition(
            acquisition,
            Some(capacity),
            nonce,
            attempt => owner.verify(attempt),
            ledger,
            limits.page.max_bytes.to_int64(),
            limits.page.max_bytes.to_int64(),
          ).map_err(issue => Row(issue)),
        )
      InstalledRows(selected, provider, _) => {
        if @execution.execution_capacity_retained_bytes(provider) <
          @execution.execution_capacity_retained_bytes(capacity) ||
          @execution.execution_capacity_execution_bytes(provider) <
          @execution.execution_capacity_execution_bytes(capacity) {
          raise FileCaptureStop(ForeignOriginal)
        }
        let transport = if owner.measures_file_query() ||
          owner.projected_file_input() is Some(_) {
          0L
        } else {
          limits.page.max_bytes.to_int64()
        }
        file_require(
          @local.start_installed_original_source_rows(
            selected,
            ledger,
            nonce,
            attempt => owner.verify(attempt),
            transport,
            transport,
            listing~,
            response_capacity=listing,
          ).map_err(issue => ManagedRead(issue)),
        )
      }
    }
    owner.run = Some(run)
    // An original Resource callback may have entered cleanup during start.
    // Keep the returned child for that cleanup; never revive normal work.
    if !owner.same() || !(owner.phase is Prepared) || owner.failure is Some(_) {
      raise FileCaptureStop(Unavailable)
    }
    if original is ManagedFileKeyedAcquisition(_, _, _, issuer) {
      let issuer = match owner.content {
        Some(content) => {
          let selected = owner.content_issuer()
          content.issuer = Some(selected)
          @admitted.bind_reference_domains(issuer, selected)
        }
        None => issuer
      }
      file_require(
        @rows.begin_keyed_row_run(run, reference_issuer=Some(issuer)).map_err(issue => {
          Row(issue)
        }),
      )
    } else if original is InstalledRows(selected, _, Some(provider)) {
      let borrow = () => {
        @local.borrow_installed_original_source_rows(selected, run)
      }
      let rows = file_require(
        prepare_native_file_listing_rows(
          run,
          limits.page,
          provider.issuer,
          borrow,
          responses => owner.responses = Some(responses),
          () => owner.transport_retired && owner.transient_retired,
        ).map_err(issue => Row(issue)),
      )
      owner.listing_rows = Some(rows)
    } else {
      let document = owner
        .projected_file_input()
        .bind(@rows.row_input_projected_document_limits)
      file_require(
        @rows.begin_row_run_with_page_limits(
          run,
          document.map(original => original.page).unwrap_or(limits.page),
          document
          .map(original => original.max_rows)
          .unwrap_or(limits.page.max_rows),
        ).map_err(issue => Row(issue)),
      )
      let borrowed = match original {
        ManagedFileKeyedAcquisition(_, _, _, _) =>
          raise FileCaptureStop(InvalidInput)
        FileQueryAcquisition(acquisition) =>
          @rows.borrow_row_run_responses(run, acquisition)
        FileInputAcquisition(acquisition) =>
          @rows.borrow_row_input_run_responses(run, acquisition)
        InstalledRows(selected, _, _) =>
          @local.borrow_installed_original_source_rows(selected, run)
      }
      let responses = file_require(borrowed.map_err(issue => Row(issue)))
      owner.responses = Some(responses)
      file_require(
        @rows.bind_row_run_response_borrow_cleanup(responses, () => {
          owner.transport_retired && owner.transient_retired
        }).map_err(issue => Row(issue)),
      )
    }
    if listing {
      let clock = match original {
        InstalledRows(_, _, Some(provider)) => provider.now_ms
        _ => None
      }
      if clock is Some(now_ms) {
        let now = now_ms()
        if now < 0L {
          raise FileCaptureStop(Unavailable)
        }
        owner.listing_started_ms = now
        owner.listing_last_ms = now
      }
      file_require(
        owner.listing_rows.unwrap().begin_request().map_err(issue => Row(issue)),
      )
    }
    Ok(owner)
  } catch {
    FileCaptureStop(issue) => Err(owner.fail(issue))
  }
}

///|
fn NativeRelationFileCapture::projected_file_input(
  self : Self,
) -> @rows.RowInputAcquisition? {
  guard self.acquisition
    is Some(InstalledRows(OriginalWholeRead(_, _, acquisition, _), _, None)) &&
    @rows.row_input_projected_document_limits(acquisition) is Some(_) else {
    return None
  }
  Some(acquisition)
}

///|
fn NativeRelationFileCapture::measures_file_query(self : Self) -> Bool {
  self.acquisition
  is Some(InstalledRows(OriginalQueryRead(_, _, acquisition, _), _, None)) &&
  @rows.row_acquisition_measures_file_query(acquisition)
}

///|
fn file_response_capacity_peak(
  left : @execution.ExecutionCapacity,
  right : @execution.ExecutionCapacity,
) -> @execution.ExecutionCapacity? {
  @execution.execution_capacity(
    Int64::max(
      @execution.execution_capacity_retained_bytes(left),
      @execution.execution_capacity_retained_bytes(right),
    ),
    Int64::max(
      @execution.execution_capacity_execution_bytes(left),
      @execution.execution_capacity_execution_bytes(right),
    ),
  )
}

///|
fn NativeRelationFileCapture::open_file(
  self : Self,
) -> Unit raise FileCaptureStop {
  let selection = self.selection.unwrap()
  if self.content is Some(content) {
    let input = content.input.unwrap()
    let wire = file_require(
      @sourceviews.keyed_row_request_wire(
        input.original_request,
        input.reference_limits.max_bytes,
        input.reference_limits.max_nodes,
        input.reference_limits.max_depth,
      ).map_err(issue => Lookup(@publication_host.Wire(issue))),
    )
    let request_bytes = @utf8.encode(wire).length().to_int64()
    let now = file_require(self.content_clock(input))
    file_require(
      @publication_host.observe_client_keyed_request_attempt(
        input.request,
        request_bytes,
        now,
      ).map_err(issue => Lookup(issue)),
    )
  }
  match self.acquisition {
    Some(ManagedFileKeyedAcquisition(acquisition, _, _, _)) =>
      file_require(
        @rows.begin_keyed_row_run_response_attempt(
          self.run.unwrap(),
          acquisition,
        ).map_err(issue => Row(issue)),
      )
    Some(InstalledRows(_, _, Some(_))) =>
      file_require(
        self.listing_rows.unwrap().begin_response().map_err(issue => Row(issue)),
      )
    _ =>
      file_require(
        @rows.begin_row_run_response_attempt(self.responses.unwrap()).map_err(issue => {
          Row(issue)
        }),
      )
  }
  let root = match
    @files.open_root_in_current_read_context_with_custody(
      selection.directory,
      self.limits.diagnostic_ceiling,
      primitives?=self.root_primitives,
    ) {
    Ok(root) => {
      self.root = Some(root)
      root
    }
    Err(failure) => {
      self.rejected_root = Some(failure)
      raise FileCaptureStop(Filesystem(failure.issue()))
    }
  }
  let observation = file_require(
    root.observe_file(selection.name).map_err(issue => Filesystem(issue)),
  )
  self.observation = Some(observation)
  let generation = file_require(
    observation.generation().map_err(issue => Filesystem(issue)),
  )
  let projected = self
    .projected_file_input()
    .bind(@rows.row_input_projected_document_limits)
  if generation.size < 0L {
    raise FileCaptureStop(FileLimit)
  }
  if generation.size >
    projected
    .map(original => original.page.max_bytes)
    .unwrap_or(self.limits.page.max_bytes)
    .to_int64() {
    let issue = if self.acquisition
      is Some(InstalledRows(OriginalQueryRead(_, _, _, _), _, None)) {
      NativeRelationFileIssue::Row(Physical(TransferLimit))
    } else {
      FileLimit
    }
    raise FileCaptureStop(issue)
  }
  let measured_query = self.measures_file_query()
  if projected is Some(_) || measured_query {
    let capacity = match
      self.response_provider.bind(provider => {
        file_projected_read_capacity(provider, generation.size.to_int()).bind(capacity => {
          if measured_query {
            file_response_capacity_peak(provider.capacity, capacity)
          } else {
            Some(capacity)
          }
        })
      }) {
      Some(value) => value
      None => raise FileCaptureStop(Capacity)
    }
    file_require(
      @rows.grow_row_run_response_construction_capacity(
        self.responses.unwrap(),
        capacity,
      ).map_err(issue => Row(issue)),
    )
    if !self.current() {
      raise FileCaptureStop(Unavailable)
    }
  }
  let reader = match observation.open_reader_with_custody() {
    Ok(reader) => {
      self.reader = Some(reader)
      reader
    }
    Err(failure) => {
      self.rejected_reader = Some(failure)
      raise FileCaptureStop(Filesystem(failure.issue()))
    }
  }
  ignore(reader)
  self.buffer = Some(FixedArray::make(generation.size.to_int(), 0))
  self.phase = Reading
}

///|
fn NativeRelationFileCapture::read_chunk(
  self : Self,
) -> Unit raise FileCaptureStop {
  let reader = self.reader.unwrap()
  let buffer = self.buffer.unwrap()
  let run = self.run.unwrap()
  let chunk = file_require(
    reader.next(self.limits.chunk_bytes).map_err(issue => Filesystem(issue)),
  )
  // Received bytes remain spent even if the next extent/generation check,
  // actual close, or caller cancellation prevents document admission. The
  // same Reader and original buffer retain the complete ordered prefix; a
  // chunk ticket alone is neither that correspondence nor Source authority.
  match self.charge {
    Some(charge) =>
      file_require(
        @rows.extend_row_run_page_charge(run, charge, chunk.bytes).map_err(issue => {
          Row(issue)
        }),
      )
    None =>
      self.charge = Some(
        file_require(
          @rows.charge_row_run_page(run, chunk.bytes).map_err(issue => {
            Row(issue)
          }),
        ),
      )
  }
  match self.responses {
    Some(original) =>
      file_require(
        @rows.check_row_run_response_borrow_current(original).map_err(issue => {
          Row(issue)
        }),
      )
    None =>
      if !self.retained_keyed_original() {
        raise FileCaptureStop(Unavailable)
      }
  }
  if self.content is Some(content) {
    let input = content.input.unwrap()
    let now = file_require(self.content_clock(input))
    file_require(
      @publication_host.observe_client_keyed_response(
        input.request,
        chunk.bytes.length().to_int64(),
        chunk.bytes.length().to_int64(),
        now,
      ).map_err(issue => Lookup(issue)),
    )
  }
  if chunk.bytes.length() > buffer.length() - self.offset ||
    (chunk.bytes.is_empty() && !chunk.eof) {
    raise FileCaptureStop(FileLimit)
  }
  buffer.blit_from_bytes(self.offset, chunk.bytes, 0, chunk.bytes.length())
  self.offset += chunk.bytes.length()
  if chunk.eof {
    if self.offset != buffer.length() {
      raise FileCaptureStop(FileLimit)
    }
    file_require(
      self.observation
      .unwrap()
      .check_reader(reader)
      .map_err(issue => Filesystem(issue)),
    )
    file_require(reader.finish().map_err(issue => Filesystem(issue)))
    file_require(reader.close().map_err(issue => Filesystem(issue)))
    self.reader = None
    file_require(self.root.unwrap().close().map_err(issue => Filesystem(issue)))
    self.root = None
    self.observation = None
    self.bytes = Some(Bytes::from_array(buffer))
    self.buffer = None
    self.transport_complete = true
    self.transport_retired = true
    self.phase = Received
  }
}

///|
fn NativeRelationFileCapture::admit_response(
  self : Self,
  elapsed_ms : Int64?,
) -> Unit raise FileCaptureStop {
  let run = self.run.unwrap()
  let bytes = self.bytes.unwrap()
  if self.content is Some(content) {
    // Keep the original fully received physical bytes, before projection can
    // replace self.bytes by a derived ContentRef row. The receive/Content
    // reservation already backs these bytes and this additional digest slot.
    if content.raw_snapshot is None && content.raw_snapshot_cid is None {
      content.raw_snapshot = Some(bytes)
      content.raw_snapshot_cid = Some("sha256:" + @sha.hex(bytes))
    } else if !(content.raw_snapshot is Some(original) &&
      physical_equal(original, bytes) &&
      content.raw_snapshot_cid is Some(_)) {
      raise FileCaptureStop(ForeignOriginal)
    }
  }
  match self.responses {
    Some(original) =>
      file_require(
        @rows.check_row_run_response_borrow_current(original).map_err(issue => {
          Row(issue)
        }),
      )
    None =>
      if !self.retained_keyed_original() {
        raise FileCaptureStop(Unavailable)
      }
  }
  // Every Reader chunk extended this same original ticket. Its complete byte
  // count must match the completed document; admission never charges it again.
  guard self.charge is Some(_) else { raise FileCaptureStop(Unavailable) }
  match self.acquisition {
    Some(InstalledRows(_, _, None)) if self.response_provider is Some(provider) &&
      self.responses is Some(original) => {
      self.query_remainder = file_require(
        provider.accept_original_file_rows(
          original,
          self.charge.unwrap(),
          bytes,
        ),
      )
      self.charge = None
      file_require(@rows.finish_row_run(run).map_err(issue => Row(issue)))
      self.bytes = None
      self.phase = Parsed
      return
    }
    Some(InstalledRows(_, _, Some(listing))) => {
      guard elapsed_ms is Some(elapsed) && self.responses is Some(original) else {
        raise FileCaptureStop(InvalidInput)
      }
      let page = file_require(
        listing.project_file_listing(original, bytes, current=() => {
          self.current()
        }),
      )
      file_require(
        self.listing_rows
        .unwrap()
        .begin_page(self.charge.unwrap(), page, elapsed)
        .map_err(issue => Row(issue)),
      )
      self.charge = None
      self.bytes = Some(page)
      self.phase = Listing
      return
    }
    _ => ()
  }
  if self.responses is None && self.response_provider is Some(provider) {
    guard self.content is Some(content) &&
      content.input is Some(input) &&
      self.metadata is Some(metadata) &&
      self.ledger is Some(ledger) else {
      raise FileCaptureStop(Unavailable)
    }
    let (retained, execution) = file_capture_construction_capacity(
      self.selection.unwrap(),
      self.limits,
      self.acquisition.unwrap(),
      Some(provider),
      Some(input),
      Some(bytes.length()),
      raw_storage=content.raw_custody.map(custody => RetainStorage(custody)),
    ).unwrap_or_else(() => raise FileCaptureStop(Capacity))
    file_require(
      @resources.grow_capacity_reservation(
        ledger, metadata, retained, execution,
      ).map_err(issue => Resource(issue)),
    )
    // A successful grow remains on this same owner even after reentrant close.
    if !self.current() {
      raise FileCaptureStop(Unavailable)
    }
  }
  if self.content is Some(content) && content.raw_retention is Some(_) {
    if content.raw_response is None {
      content.phase = PrepareRawResponse
      self.phase = RawResponse
      return
    }
    guard content.raw_response is Some(original) &&
      content.raw_custody is Some(custody) &&
      custody.matches_lookup_raw_confirmed(original.metadata) else {
      raise FileCaptureStop(Unavailable)
    }
  }
  let document = file_require(
    @rows.admit_relation_document(bytes, self.limits.page, self.limits.max_work).map_err(issue => {
        Document(issue)
      },
    ),
  )
  self.document = Some(document)
  if self.acquisition is Some(ManagedFileKeyedAcquisition(_, _, _, _)) {
    // The SAME Source resolves its nominal Resource, projects exact bytes and
    // confirms original Store custody before returning its typed Content page.
    self.phase = ContentReady
    return
  }
  let selected = self.selection.unwrap()
  let document = self.document.unwrap()
  let declaration = self.declaration.unwrap()
  let admitted = match self.response_provider {
    Some(provider) => provider.project_file_rows_document(document)
    None =>
      @rows.project_relation_target_document(
        document,
        declaration,
        selected.resource,
        selected.items_path,
        selected.key_path,
        selected.primary_identity,
        [],
      )
  }
  let target = file_require(admitted.map_err(issue => Document(issue)))
  self.target = Some(target)
  let accepted = match self.acquisition.unwrap() {
    FileQueryAcquisition(acquisition)
    | InstalledRows(OriginalQueryRead(_, _, acquisition, _), _, None) =>
      @rows.accept_charged_relation_document(
        run,
        self.charge.unwrap(),
        acquisition,
        self.target.unwrap(),
        self.limits.max_work,
      )
    FileInputAcquisition(acquisition)
    | InstalledRows(OriginalWholeRead(_, _, acquisition, _), _, None) =>
      @rows.accept_charged_relation_input_document(
        run,
        self.charge.unwrap(),
        acquisition,
        self.target.unwrap(),
        self.limits.max_work,
      )
    _ => raise FileCaptureStop(InvalidInput)
  }
  file_require(accepted.map_err(issue => Row(issue))) |> ignore
  self.charge = None
  file_require(@rows.finish_row_run(run).map_err(issue => Row(issue)))
  // Only this adapter's private construction originals are discarded. The
  // admitted input owns its typed values; these marks are neither transport
  // cleanup nor acknowledgements that the physical Read has retired.
  if !@rows.discard_relation_target_document_original(self.target.unwrap()) {
    raise FileCaptureStop(ForeignOriginal)
  }
  self.target = None
  if !@rows.discard_relation_document_original(self.document.unwrap()) {
    raise FileCaptureStop(ForeignOriginal)
  }
  self.document = None
  self.bytes = None
  // The next call, after these local aliases have returned, observes retirement.
  self.phase = Parsed
}

///|
/// One bounded physical/semantic phase. Failure fences normal work permanently;
/// the returned original may only finish its child-first cleanup.
pub fn NativeRelationFileCapture::advance(
  self : Self,
  quantum : Int32,
) -> Result[Bool, NativeRelationFileFailure] {
  if !self.same() {
    return Err({ issue: ForeignOriginal, owner: None, })
  }
  if self.failure is Some(failure) {
    return Err(failure)
  }
  if self.advancing {
    return Err(self.fail(Unavailable))
  }
  self.advancing = true
  defer {
    self.advancing = false
  }
  let clock = match self.acquisition {
    Some(InstalledRows(_, _, Some(provider))) => provider.now_ms
    _ => None
  }
  if clock is Some(now_ms) {
    let now = now_ms()
    // A clock is a trusted Host port, but its callback may still reenter.
    // Never mutate an original that was closed/failed during that boundary.
    if !self.same() {
      return Err({ issue: ForeignOriginal, owner: None, })
    }
    if self.failure is Some(failure) {
      return Err(failure)
    }
    if now < 0L || self.listing_started_ms < 0L || now < self.listing_last_ms {
      return Err(self.fail(Unavailable))
    }
    if self.phase is Closing || self.phase is Closed {
      return Err(self.fail(Unavailable))
    }
    self.listing_last_ms = now
    return self.advance_original(quantum, Some(now - self.listing_started_ms))
  }
  self.advance_original(quantum, None)
}

///|
/// Actual elapsed milliseconds from the original Host monotonic observation.
/// This is protocol DATA, not currentness, permission or a replacement clock.
pub fn NativeRelationFileCapture::advance_listing(
  self : Self,
  quantum : Int32,
  elapsed_ms : Int64,
) -> Result[Bool, NativeRelationFileFailure] {
  if !self.same() {
    return Err({ issue: ForeignOriginal, owner: None, })
  }
  if self.failure is Some(failure) {
    return Err(failure)
  }
  if self.advancing {
    return Err(self.fail(Unavailable))
  }
  self.advancing = true
  defer {
    self.advancing = false
  }
  // A bound original clock cannot be replaced by caller-supplied elapsed DATA.
  let clock = match self.acquisition {
    Some(InstalledRows(_, _, Some(provider))) => provider.now_ms
    _ => None
  }
  if clock is Some(_) {
    return Err(self.fail(InvalidInput))
  }
  self.advance_original(quantum, Some(elapsed_ms))
}

///|
fn NativeRelationFileCapture::advance_original(
  self : Self,
  quantum : Int32,
  elapsed_ms : Int64?,
) -> Result[Bool, NativeRelationFileFailure] {
  if !self.same() {
    return Err({ issue: ForeignOriginal, owner: None, })
  }
  if self.failure is Some(failure) {
    return Err(failure)
  }
  let listing = match self.acquisition {
    Some(InstalledRows(_, _, Some(_))) => true
    _ => false
  }
  if listing != (elapsed_ms is Some(_)) ||
    (elapsed_ms is Some(elapsed) && elapsed < 0L) {
    return Err(self.fail(InvalidInput))
  }
  if quantum <= 0 || !self.current() {
    return Err(self.fail(Unavailable))
  }
  try {
    match self.phase {
      Prepared => self.open_file()
      Reading => self.read_chunk()
      Received => self.admit_response(elapsed_ms)
      RawResponse =>
        if self.content is Some(content) {
          file_require(self.advance_raw_response(content))
        }
      ContentReady =>
        if self.content is Some(content) {
          file_require(self.advance_content(content))
        }
      KeyedPage =>
        match
          file_require(
            @rows.advance_row_run_keyed_page(self.run.unwrap(), quantum).map_err(issue => {
                Row(issue)
              },
            ),
          ) {
          @rows.KeyedPageContinue(..) => ()
          @rows.KeyedPageComplete(..) => {
            file_require(
              @rows.finish_row_run(self.run.unwrap()).map_err(issue => {
                Row(issue)
              }),
            )
            if !@rows.discard_relation_document_original(self.document.unwrap()) {
              raise FileCaptureStop(ForeignOriginal)
            }
            self.document = None
            self.bytes = None
            self.phase = Parsed
          }
        }
      Listing =>
        match
          file_require(
            self.listing_rows
            .unwrap()
            .advance(quantum, elapsed_ms.unwrap())
            .map_err(issue => Row(issue)),
          ) {
          ListingPending => ()
          ListingPageReturned => {
            self.bytes = None
            self.transient_retired = true
          }
          ListingCaptured(capture) => {
            self.result = Some(capture)
            self.phase = Captured
          }
        }
      Parsed => {
        self.transient_retired = true
        if self.projected_file_input() is Some(_) {
          file_require(
            @rows.retire_row_run_response_workspace(self.responses.unwrap()).map_err(issue => {
                Row(issue)
              },
            ),
          )
        }
        if self.acquisition is Some(ManagedFileKeyedAcquisition(_, _, _, _)) {
          self.keyed_result = Some(
            file_require(
              @rows.retain_keyed_row_run(self.run.unwrap()).map_err(issue => {
                Row(issue)
              }),
            ),
          )
          if self.content is Some(content) {
            let input = content.input.unwrap()
            let now = file_require(self.content_clock(input))
            file_require(
              @publication_host.finish_client_keyed_request_io(
                input.request,
                now,
              ).map_err(issue => Lookup(issue)),
            )
            content.io_complete = true
            if !self.retained_keyed_original() {
              raise FileCaptureStop(Unavailable)
            }
            file_require(self.retire_keyed_content_construction(content))
          }
          self.phase = Captured
        } else {
          file_require(
            @rows.begin_row_capture(self.run.unwrap()).map_err(issue => {
              Row(issue)
            }),
          )
          self.phase = Capturing
        }
      }
      Capturing => {
        let (done, _) = file_require(
          @rows.advance_row_capture(self.run.unwrap(), quantum).map_err(issue => {
            Row(issue)
          }),
        )
        if done {
          let capture = file_require(
            @rows.capture_row_run(self.run.unwrap()).map_err(issue => Row(issue)),
          )
          self.result = Some(capture)
          self.phase = Captured
          match self.acquisition {
            Some(FileQueryAcquisition(_))
            | Some(InstalledRows(OriginalQueryRead(_, _, _, _), _, None)) =>
              if self.query_remainder is Some(remaining) {
                file_require(
                  @rows.complete_row_run_response_construction_capacity(
                    self.responses.unwrap(),
                    remaining,
                  ).map_err(issue => Row(issue)),
                )
              }
            Some(FileInputAcquisition(_))
            | Some(InstalledRows(OriginalWholeRead(_, _, _, _), _, None)) =>
              // The original transport and document/target constructors have
              // retired across earlier advances. The receiver's input holding
              // backs the transferred Values; this holder keeps its separate
              // metadata reservation. Return only provider R/E and page E
              // through the SAME reader borrow and original cleanup observer.
              file_require(
                @rows.retire_row_run_response_workspace(self.responses.unwrap()).map_err(issue => {
                    Row(issue)
                  },
                ),
              )
            _ => ()
          }
        }
      }
      Captured => ()
      Failed | Closing | Closed => raise FileCaptureStop(Unavailable)
    }
    Ok(self.phase is Captured)
  } catch {
    FileCaptureStop(issue) => Err(self.fail(issue))
  }
}

///|
/// Report key progress for rounding a batched advance to the caller's units.
pub fn NativeRelationFileCapture::key_progress(self : Self) -> (Bool, Int64) {
  match self.run {
    Some(run) if self.phase is Capturing => @rows.row_capture_key_progress(run)
    _ => (false, 0L)
  }
}

///|
/// Report the real file transport boundary. The caller still owns the
/// currentness decision and the acquisition's separate completion.
pub fn NativeRelationFileCapture::transport_finished(self : Self) -> Bool {
  self.transport_complete && self.transport_retired
}

///|
/// Borrow the SAME completed capture. The caller cannot keep using it after
/// this owner closes; the Common captured source retains its original gate.
pub fn NativeRelationFileCapture::capture(
  self : Self,
) -> Result[@rows.RowSourceCapture, NativeRelationFileIssue] {
  guard self.current() && self.phase is Captured && self.result is Some(value) else {
    return Err(Unavailable)
  }
  Ok(value)
}

///|
/// Return the actual Reader and Root, retaining the original accounted RowRun.
/// A managed File Work waits for all its physical children before retiring Rows.
pub fn NativeRelationFileCapture::close_transport_for_cleanup(
  self : Self,
) -> Result[Bool, NativeRelationFileIssue] {
  if self.phase is Closed {
    return Ok(true)
  }
  if self.same() &&
    self.content is Some(content) &&
    !content.io_complete &&
    content.input is Some(input) {
    @publication_host.fail_client_keyed_request_io(input.request)
  }
  if self.same() && self.advancing {
    self.phase = Closing
    return Err(Unavailable)
  }
  if !self.cleanup_entered() {
    return Err(Unavailable)
  }
  self.phase = Closing
  try {
    if self.content is Some(content) {
      if content.input is Some(input) {
        file_require(
          input.store.reconcile_original_return().map_err(issue => Store(issue)),
        )
        |> ignore
      }
      if content.custody is Some(custody) {
        file_require(custody.retry_cleanup().map_err(issue => Store(issue)))
        |> ignore
      }
      if content.raw_custody is Some(custody) {
        file_require(custody.retry_cleanup().map_err(issue => Store(issue)))
        |> ignore
      }
      content.raw_custody = None
      content.raw_response = None
      content.raw_retention = None
      content.captured_page = None
      content.input = None
      content.bytes = None
      content.raw_snapshot = None
      content.raw_snapshot_cid = None
      content.candidate = None
      content.value = None
      content.issuer = None
      content.custody = None
      self.content = None
    }
    if self.reader is Some(reader) {
      file_require(reader.close().map_err(issue => Filesystem(issue)))
      self.reader = None
    }
    if self.rejected_reader is Some(failure) {
      file_require(failure.retry_cleanup().map_err(issue => Filesystem(issue)))
      self.rejected_reader = None
    }
    if self.root is Some(root) {
      file_require(root.close().map_err(issue => Filesystem(issue)))
      self.root = None
    }
    if self.rejected_root is Some(failure) {
      file_require(failure.retry_cleanup().map_err(issue => Filesystem(issue)))
      self.rejected_root = None
    }
    self.observation = None
    self.transport_retired = true
    Ok(true)
  } catch {
    FileCaptureStop(issue) => Err(issue)
  }
}

///|
/// Close the physical transport, then retire the original accounted RowRun.
pub fn NativeRelationFileCapture::close(
  self : Self,
) -> Result[Bool, NativeRelationFileIssue] {
  if self.phase is Closed {
    return Ok(true)
  }
  try {
    file_require(self.close_transport_for_cleanup()) |> ignore
    if self.target is Some(target) {
      if !@rows.discard_relation_target_document_original(target) {
        raise FileCaptureStop(ForeignOriginal)
      }
    }
    self.target = None
    if self.document is Some(document) {
      if !@rows.discard_relation_document_original(document) {
        raise FileCaptureStop(ForeignOriginal)
      }
    }
    self.document = None
    self.bytes = None
    self.buffer = None
    self.transient_retired = true
    match self.acquisition {
      Some(ManagedFileKeyedAcquisition(_, read, _, _)) =>
        file_require(
          @local.retire_installed_keyed_source_read(read).map_err(issue => {
            ManagedRead(issue)
          }),
        )
      Some(InstalledRows(selected, _, _)) => {
        guard @local.installed_original_source_read(selected) is Some(read) else {
          raise FileCaptureStop(ForeignOriginal)
        }
        file_require(
          @local.retire_installed_source_read(read).map_err(issue => {
            ManagedRead(issue)
          }),
        )
      }
      _ =>
        if self.run is Some(run) {
          file_require(
            @rows.close_accounted_row_run(run).map_err(issue => Row(issue)),
          )
        }
    }
    self.run = None
    self.keyed_result = None
    self.result = None
    self.charge = None
    self.responses = None
    self.listing_rows = None
    self.response_provider = None
    self.declaration = None
    self.acquisition = None
    self.selection = None
    if self.metadata is Some(token) {
      file_require(
        @resources.settle_capacity(self.ledger.unwrap(), token).map_err(issue => {
          Resource(issue)
        }),
      )
      self.metadata = None
    }
    self.ledger = None
    self.execution = None
    self.arena = None
    self.original = None
    self.failure = None
    self.phase = Closed
    Ok(true)
  } catch {
    FileCaptureStop(issue) => Err(issue)
  }
}

///|
/// Retire the same acquisition when its initial close has stopped the
/// RowRun but left a bounded input-reclamation cursor. A failed advance
/// retains the original close issue and does not acknowledge the child.
pub fn NativeRelationFileCapture::close_with_input_cleanup(
  self : Self,
  quantum : Int32,
) -> Result[Bool, NativeRelationFileIssue] {
  match self.close() {
    Err(ManagedRead(Acquisition(InvalidState)) as issue) =>
      if self.run is Some(run) &&
        @rows.advance_row_capture_cleanup(run, quantum) is Ok(true) {
        self.close()
      } else {
        Err(issue)
      }
    result => result
  }
}
