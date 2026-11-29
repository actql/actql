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
  max_work : Int
  chunk_bytes : Int
  diagnostic_ceiling : Int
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
priv enum NativeKeyedPhysicalProvider {
  KeyedDocument(NativeRelationFilePreparedProvider)
  KeyedListed(NativeDirectoryListingSource)
}

///|
priv enum NativeRelationFileAcquisition {
  FileQueryAcquisition(@rows.RowAcquisition)
  FileInputAcquisition(@rows.RowInputAcquisition)
  ManagedFileKeyedAcquisition(
    @rows.RowKeyedAcquisition,
    @local.ClientInstalledKeyedSourceRead,
    NativeKeyedPhysicalProvider,
    @admitted.ReferenceIssuer
  )
  ManagedFileQueryAcquisition(
    @rows.RowAcquisition,
    @local.ClientInstalledSourceRead,
    @execution.ExecutionCapacity
  )
  ManagedFileQueryListingAcquisition(
    @rows.RowAcquisition,
    @local.ClientInstalledSourceRead,
    NativeRelationFileListingProvider
  )
  ManagedFileInputAcquisition(
    @rows.RowInputAcquisition,
    @local.ClientInstalledSourceRead,
    @local.ClientInstalledWholeSourceCapacity,
    @execution.ExecutionCapacity
  )
  ManagedFileListingAcquisition(
    @rows.RowInputAcquisition,
    @local.ClientInstalledSourceRead,
    @local.ClientInstalledWholeSourceCapacity,
    NativeRelationFileListingProvider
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
  mut content : NativeRelationFileContent?
  mut response_provider : NativeRelationFilePreparedProvider?
  mut run : @rows.RowRun?
  mut responses : @rows.RowRunResponseBorrow?
  mut root : @files.Root?
  mut rejected_root : @files.NativeRootOpenFailure?
  mut observation : NativeFileReadObservation?
  mut listed_file : NativeListedFileRead?
  mut reader : @files.Reader?
  mut rejected_reader : @files.NativeReaderOpenFailure?
  mut buffer : FixedArray[Byte]?
  mut bytes : Bytes?
  mut document : @rows.RelationDocument?
  mut target : @rows.RelationTargetDocument?
  mut charge : @rows.RowPageCharge?
  mut keyed_result : @rows.RowKeyedSourceCapture?
  mut result : @rows.RowSourceCapture?
  mut offset : Int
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
fn NativeRelationFileCapture::current(self : Self) -> Bool {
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
    guard @local.check_installed_keyed_source_read_ledger(read, ledger) is Ok(_) else {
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
  if self.acquisition
    is Some(ManagedFileQueryAcquisition(acquisition, read, provider)) {
    guard @local.check_installed_source_read_ledger(read, ledger) is Ok(_) else {
      return false
    }
    return self.normal_original() &&
      self.failure is None &&
      !(self.phase is Closing) &&
      !(self.phase is Closed) &&
      self.ledger is Some(retained) &&
      physical_equal(retained, ledger) &&
      self.acquisition
      is Some(
        ManagedFileQueryAcquisition(actual, original_read, original_provider)
      ) &&
      physical_equal(actual, acquisition) &&
      physical_equal(original_read, read) &&
      physical_equal(original_provider, provider) &&
      @local.installed_source_read_provider_matches(read, acquisition, provider)
  }
  if self.acquisition
    is Some(ManagedFileQueryListingAcquisition(acquisition, read, provider)) {
    guard @local.check_installed_source_read_ledger(read, ledger) is Ok(_) else {
      return false
    }
    return self.normal_original() &&
      self.failure is None &&
      !(self.phase is Closing) &&
      !(self.phase is Closed) &&
      self.ledger is Some(retained) &&
      physical_equal(retained, ledger) &&
      self.acquisition
      is Some(
        ManagedFileQueryListingAcquisition(
          actual,
          original_read,
          original_provider
        )
      ) &&
      physical_equal(actual, acquisition) &&
      physical_equal(original_read, read) &&
      physical_equal(original_provider, provider) &&
      @local.installed_source_read_provider_matches(
        read,
        acquisition,
        provider.capacity,
      )
  }
  if self.acquisition
    is Some(ManagedFileInputAcquisition(acquisition, read, selected, provider)) {
    guard @local.check_installed_source_read_ledger(read, ledger) is Ok(_) else {
      return false
    }
    // Parent currentness can synchronously retire the Native holder. This
    // final fence observes retained references only, without another callback.
    return self.normal_original() &&
      self.failure is None &&
      !(self.phase is Closing) &&
      !(self.phase is Closed) &&
      self.ledger is Some(retained) &&
      physical_equal(retained, ledger) &&
      self.acquisition
      is Some(
        ManagedFileInputAcquisition(
          actual,
          original_read,
          original_capacity,
          original_provider
        )
      ) &&
      physical_equal(actual, acquisition) &&
      physical_equal(original_read, read) &&
      physical_equal(original_capacity, selected) &&
      physical_equal(original_provider, provider) &&
      @local.installed_whole_source_read_capacity_matches(
        read, selected, acquisition, provider,
      )
  }
  if self.acquisition
    is Some(
      ManagedFileListingAcquisition(acquisition, read, selected, provider)
    ) {
    guard @local.check_installed_source_read_ledger(read, ledger) is Ok(_) else {
      return false
    }
    return self.normal_original() &&
      self.failure is None &&
      !(self.phase is Closing) &&
      !(self.phase is Closed) &&
      self.ledger is Some(retained) &&
      physical_equal(retained, ledger) &&
      self.acquisition
      is Some(
        ManagedFileListingAcquisition(
          actual,
          original_read,
          original_capacity,
          original_provider
        )
      ) &&
      physical_equal(actual, acquisition) &&
      physical_equal(original_read, read) &&
      physical_equal(original_capacity, selected) &&
      physical_equal(original_provider, provider) &&
      @local.installed_whole_source_read_capacity_matches(
        read,
        selected,
        acquisition,
        provider.capacity,
      )
  }
  self.normal_original()
}

///|
fn NativeRelationFileCapture::cleanup_entered(self : Self) -> Bool {
  guard self.same() &&
    self.arena is Some(arena) &&
    self.execution is Some(execution) else {
    return false
  }
  arena.observe_domain_retained_execution_scope(execution)
  is Ok(@bootstrap.BackedReadEntered) ||
  arena.observe_domain_retained_execution_cleanup_scope(execution)
  is Ok(@bootstrap.BackedReadEntered)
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
fn file_capture_text(value : String, maximum : Int) -> Bool {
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
  native_file_capture_protocol_limits_valid(limits)
}

///|
fn native_file_capture_protocol_limits_valid(
  limits : NativeRelationFileLimits,
) -> Bool {
  limits.page.max_bytes > 0 &&
  limits.page.max_nodes > 0 &&
  limits.page.max_nodes <= 8192 &&
  limits.page.max_depth > 0 &&
  limits.page.max_depth <= 32 &&
  limits.page.max_rows > 0 &&
  limits.page.max_rows <= 100 &&
  limits.max_work > 0 &&
  limits.max_work <= 20000000 &&
  limits.chunk_bytes > 0 &&
  limits.chunk_bytes <= 65536 &&
  limits.diagnostic_ceiling > 0 &&
  limits.diagnostic_ceiling <= 4096
}

///|
/// Trusted caller assembly only. The checked inputs and physical execution
/// were already retained and funded by their Owners. This adapter takes no
/// caller Ledger, permission callback or Node admission. It reserves its
/// complete next constructor before opening a Root or receiving file bytes.
pub fn prepare_native_relation_file_capture(
  arena : @arena.InstalledArenaHost,
  execution : @arena.InstalledArenaRetainedExecution,
  declaration : @rows.RowDeclaration,
  requirement : @planning.QueryRequirement,
  acquisition : @rows.RowAcquisition,
  nonce : String,
  selection : NativeRelationFileSelection,
  limits : NativeRelationFileLimits,
) -> Result[NativeRelationFileCapture, NativeRelationFileFailure] {
  if !file_capture_text(nonce, 128) ||
    !native_relation_file_input_valid(selection, limits) ||
    @rows.row_acquisition_is_listing(acquisition) {
    return Err({ issue: InvalidInput, owner: None, })
  }
  match
    @rows.check_row_acquisition_original(acquisition, declaration, requirement) {
    Err(issue) => return Err({ issue: Row(issue), owner: None, })
    Ok(_) => ()
  }
  prepare_native_relation_file_capture_original(
    arena,
    execution,
    declaration,
    @planning.query_requirement_source(requirement).0,
    FileQueryAcquisition(acquisition),
    nonce,
    Some(selection),
    limits,
  )
}

///|
/// Consume a Query read issued by the SAME installed Plan on the Native
/// execution's original Ledger. No new Run, Root, Ledger or child is issued.
pub fn prepare_native_managed_relation_file_query_capture(
  arena : @arena.InstalledArenaHost,
  execution : @arena.InstalledArenaRetainedExecution,
  declaration : @rows.RowDeclaration,
  read : @local.ClientInstalledSourceRead,
  acquisition : @rows.RowAcquisition,
  provider : @execution.ExecutionCapacity,
  nonce : String,
  selection : NativeRelationFileSelection,
  limits : NativeRelationFileLimits,
  prepared_provider? : NativeRelationFilePreparedProvider? = None,
) -> Result[NativeRelationFileCapture, NativeRelationFileFailure] {
  if !file_capture_text(nonce, 128) ||
    !file_capture_selected_input_valid(selection, limits) ||
    @rows.row_acquisition_is_listing(acquisition) ||
    !@local.installed_source_read_provider_matches(read, acquisition, provider) {
    return Err({ issue: ForeignOriginal, owner: None, })
  }
  if prepared_provider is Some(original) &&
    (
      !physical_equal(original.declaration, declaration) ||
      !physical_equal(original.capacity, provider) ||
      !file_capture_provider_matches(original, selection, limits)
    ) {
    return Err({ issue: ForeignOriginal, owner: None, })
  }
  let requirement = @rows.row_acquisition_requirement(acquisition)
  match
    @rows.check_row_acquisition_original(acquisition, declaration, requirement) {
    Err(issue) => return Err({ issue: Row(issue), owner: None, })
    Ok(_) => ()
  }
  prepare_native_relation_file_capture_original(
    arena,
    execution,
    declaration,
    @planning.query_requirement_source(requirement).0,
    ManagedFileQueryAcquisition(acquisition, read, provider),
    nonce,
    Some(selection),
    limits,
    prepared_provider~,
  )
}

///|
/// Listing uses its original issuer, clock and supplementary reservation;
/// Query selection never turns it into a raw row or whole-input acquisition.
pub fn prepare_native_managed_relation_file_query_listing_capture(
  arena : @arena.InstalledArenaHost,
  execution : @arena.InstalledArenaRetainedExecution,
  read : @local.ClientInstalledSourceRead,
  acquisition : @rows.RowAcquisition,
  provider : NativeRelationFileListingProvider,
  nonce : String,
) -> Result[NativeRelationFileCapture, NativeRelationFileFailure] {
  if !file_capture_text(nonce, 128) ||
    !@rows.row_acquisition_is_listing(acquisition) ||
    !@local.installed_source_read_provider_matches(
      read,
      acquisition,
      provider.capacity,
    ) {
    return Err({ issue: ForeignOriginal, owner: None, })
  }
  let requirement = @rows.row_acquisition_requirement(acquisition)
  match
    @rows.check_row_acquisition_original(
      acquisition,
      provider.declaration,
      requirement,
    ) {
    Err(issue) => return Err({ issue: Row(issue), owner: None, })
    Ok(_) => ()
  }
  prepare_native_relation_file_capture_original(
    arena,
    execution,
    provider.declaration,
    @planning.query_requirement_source(requirement).0,
    ManagedFileQueryListingAcquisition(acquisition, read, provider),
    nonce,
    Some(provider.physical.selection),
    provider.physical.limits,
    prepared_provider=Some(provider.physical),
  )
}

///|
/// Open the original whole-Source acquisition on the SAME entered Native
/// execution/Ledger. Its owner retains every partial file/response through ACK.
/// The caller still supplies its actual checked Plan and current read authority.
pub fn prepare_native_relation_file_input_capture(
  arena : @arena.InstalledArenaHost,
  execution : @arena.InstalledArenaRetainedExecution,
  declaration : @rows.RowDeclaration,
  acquisition : @rows.RowInputAcquisition,
  nonce : String,
  selection : NativeRelationFileSelection,
  limits : NativeRelationFileLimits,
) -> Result[NativeRelationFileCapture, NativeRelationFileFailure] {
  if !file_capture_text(nonce, 128) ||
    !native_relation_file_input_valid(selection, limits) ||
    @rows.row_input_acquisition_is_listing(acquisition) {
    return Err({ issue: InvalidInput, owner: None, })
  }
  match
    @rows.check_row_input_acquisition_declaration(acquisition, declaration) {
    Err(issue) => return Err({ issue: Row(issue), owner: None, })
    Ok(_) => ()
  }
  prepare_native_relation_file_capture_original(
    arena,
    execution,
    declaration,
    @rows.row_input_acquisition_facts(acquisition).source_ref,
    FileInputAcquisition(acquisition),
    nonce,
    Some(selection),
    limits,
  )
}

///|
/// Consume the SAME Plan-selected read/acquisition/provider and the Native
/// execution's original Ledger. No read, Run, Root or accounting view is issued.
/// The caller retains the read with its managed Run before calling this entry.
pub fn prepare_native_managed_relation_file_input_capture(
  arena : @arena.InstalledArenaHost,
  execution : @arena.InstalledArenaRetainedExecution,
  declaration : @rows.RowDeclaration,
  read : @local.ClientInstalledSourceRead,
  selected : @local.ClientInstalledWholeSourceCapacity,
  provider : @execution.ExecutionCapacity,
  nonce : String,
  selection : NativeRelationFileSelection,
  limits : NativeRelationFileLimits,
  prepared_provider? : NativeRelationFilePreparedProvider? = None,
) -> Result[NativeRelationFileCapture, NativeRelationFileFailure] {
  if prepared_provider is Some(original) &&
    (
      !physical_equal(original.declaration, declaration) ||
      !physical_equal(original.capacity, provider) ||
      !file_capture_provider_matches(original, selection, limits)
    ) {
    return Err({ issue: ForeignOriginal, owner: None, })
  }
  let acquisition = @local.installed_whole_source_acquisition(selected)
  if !file_capture_text(nonce, 128) ||
    !file_capture_selected_input_valid(selection, limits) ||
    @rows.row_input_acquisition_is_listing(acquisition) {
    return Err({ issue: InvalidInput, owner: None, })
  }
  if !@local.installed_whole_source_read_capacity_matches(
      read, selected, acquisition, provider,
    ) {
    return Err({ issue: ForeignOriginal, owner: None, })
  }
  match
    @rows.check_row_input_acquisition_declaration(acquisition, declaration) {
    Err(issue) => return Err({ issue: Row(issue), owner: None, })
    Ok(_) => ()
  }
  prepare_native_relation_file_capture_original(
    arena,
    execution,
    declaration,
    @rows.row_input_acquisition_facts(acquisition).source_ref,
    ManagedFileInputAcquisition(acquisition, read, selected, provider),
    nonce,
    Some(selection),
    limits,
    prepared_provider~,
  )
}

///|
/// Consume the SAME checked listing read and Plan provider. The Source's
/// issuer is retained by its installation owner, not manufactured from rows.
/// A bound Host clock drives ordinary advance. Without one, the explicit
/// advance_listing protocol requires elapsed DATA from the original Host clock.
pub fn prepare_native_managed_relation_file_listing_capture(
  arena : @arena.InstalledArenaHost,
  execution : @arena.InstalledArenaRetainedExecution,
  read : @local.ClientInstalledSourceRead,
  selected : @local.ClientInstalledWholeSourceCapacity,
  provider : NativeRelationFileListingProvider,
  nonce : String,
) -> Result[NativeRelationFileCapture, NativeRelationFileFailure] {
  let acquisition = @local.installed_whole_source_acquisition(selected)
  if !file_capture_text(nonce, 128) ||
    !@rows.row_input_acquisition_is_listing(acquisition) {
    return Err({ issue: InvalidInput, owner: None, })
  }
  if !@local.installed_whole_source_read_capacity_matches(
      read,
      selected,
      acquisition,
      provider.capacity,
    ) {
    return Err({ issue: ForeignOriginal, owner: None, })
  }
  match
    @rows.check_row_input_acquisition_declaration(
      acquisition,
      provider.declaration,
    ) {
    Err(issue) => return Err({ issue: Row(issue), owner: None, })
    Ok(_) => ()
  }
  prepare_native_relation_file_capture_original(
    arena,
    execution,
    provider.declaration,
    @rows.row_input_acquisition_facts(acquisition).source_ref,
    ManagedFileListingAcquisition(acquisition, read, selected, provider),
    nonce,
    Some(provider.physical.selection),
    provider.physical.limits,
    prepared_provider=Some(provider.physical),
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
  selection : NativeRelationFileSelection?,
  limits : NativeRelationFileLimits,
  prepared_provider? : NativeRelationFilePreparedProvider? = None,
  content? : NativeRelationFileContentInput? = None,
) -> Result[NativeRelationFileCapture, NativeRelationFileFailure] {
  let listing = match original {
    ManagedFileListingAcquisition(_, _, _, _)
    | ManagedFileQueryListingAcquisition(_, _, _) => true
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
  let selected = selection.map(selection => {
    ..selection,
    items_path: selection.items_path.copy(),
    key_path: selection.key_path.map(path => path.copy()),
  })
  let owner : NativeRelationFileCapture = {
    original: None,
    arena: Some(arena),
    execution: Some(execution),
    ledger: Some(ledger),
    metadata: Some(metadata),
    selection: selected,
    limits,
    declaration: Some(declaration),
    acquisition: Some(original),
    content: content.map(input => native_relation_file_content(input)),
    response_provider: prepared_provider,
    run: None,
    responses: None,
    root: None,
    rejected_root: None,
    observation: None,
    listed_file: None,
    reader: None,
    rejected_reader: None,
    buffer: None,
    bytes: None,
    document: None,
    target: None,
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
      ManagedFileListingAcquisition(_, _, _, listing)
      | ManagedFileQueryListingAcquisition(_, _, listing) => listing.resource
      _ => selected.unwrap().resource
    }
    guard @rows.row_declaration_view(declaration, source_ref) is Some(view) &&
      view.resource == public_resource else {
      raise FileCaptureStop(ForeignOriginal)
    }
    let capacity = match original {
      ManagedFileKeyedAcquisition(_, _, _, _) => None
      ManagedFileListingAcquisition(_, _, _, listing)
      | ManagedFileQueryListingAcquisition(_, _, listing) =>
        Some(listing.capacity)
      _ =>
        match prepared_provider {
          Some(original) => Some(original.capacity)
          None => {
            let selected = selected.unwrap()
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
            Some(capacity)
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
            capacity,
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
            capacity,
            nonce,
            attempt => owner.verify(attempt),
            ledger,
            limits.page.max_bytes.to_int64(),
            limits.page.max_bytes.to_int64(),
          ).map_err(issue => Row(issue)),
        )
      ManagedFileQueryAcquisition(acquisition, read, provider) =>
        file_require(
          @local.start_installed_source_read_provider_rows(
            read,
            acquisition,
            Some(provider),
            nonce,
            attempt => owner.verify(attempt),
            limits.page.max_bytes.to_int64(),
            limits.page.max_bytes.to_int64(),
          ).map_err(issue => ManagedRead(issue)),
        )
      ManagedFileQueryListingAcquisition(acquisition, read, provider) =>
        file_require(
          @local.start_installed_source_read_listing_rows(
            read,
            acquisition,
            Some(provider.capacity),
            nonce,
            attempt => owner.verify(attempt),
            limits.page.max_bytes.to_int64(),
            limits.page.max_bytes.to_int64(),
            response_capacity=provider.physical.response_measured,
          ).map_err(issue => ManagedRead(issue)),
        )
      ManagedFileInputAcquisition(acquisition, read, selected, provider) => {
        if !@local.installed_whole_source_read_capacity_matches(
            read, selected, acquisition, provider,
          ) ||
          @execution.execution_capacity_retained_bytes(provider) <
          @execution.execution_capacity_retained_bytes(capacity.unwrap()) ||
          @execution.execution_capacity_execution_bytes(provider) <
          @execution.execution_capacity_execution_bytes(capacity.unwrap()) {
          raise FileCaptureStop(ForeignOriginal)
        }
        file_require(
          @local.start_installed_whole_source_read_rows(
            read,
            acquisition,
            nonce,
            attempt => owner.verify(attempt),
            limits.page.max_bytes.to_int64(),
            limits.page.max_bytes.to_int64(),
            expected_ledger=Some(ledger),
          ).map_err(issue => ManagedRead(issue)),
        )
      }
      ManagedFileListingAcquisition(acquisition, read, _, _) =>
        file_require(
          @local.start_installed_whole_source_read_rows(
            read,
            acquisition,
            nonce,
            attempt => owner.verify(attempt),
            limits.page.max_bytes.to_int64(),
            limits.page.max_bytes.to_int64(),
            expected_ledger=Some(ledger),
          ).map_err(issue => ManagedRead(issue)),
        )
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
    } else {
      file_require(
        @rows.begin_row_run_with_page_limits(
          run,
          limits.page,
          limits.page.max_rows,
          reference_issuer=match original {
            ManagedFileListingAcquisition(_, _, _, listing)
            | ManagedFileQueryListingAcquisition(_, _, listing) =>
              Some(listing.issuer)
            _ => None
          },
        ).map_err(issue => Row(issue)),
      )
      let borrowed = match original {
        ManagedFileKeyedAcquisition(_, _, _, _) =>
          raise FileCaptureStop(InvalidInput)
        FileQueryAcquisition(acquisition)
        | ManagedFileQueryAcquisition(acquisition, _, _)
        | ManagedFileQueryListingAcquisition(acquisition, _, _) =>
          @rows.borrow_row_run_responses(run, acquisition)
        FileInputAcquisition(acquisition)
        | ManagedFileInputAcquisition(acquisition, _, _, _)
        | ManagedFileListingAcquisition(acquisition, _, _, _) =>
          @rows.borrow_row_input_run_responses(run, acquisition)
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
        ManagedFileListingAcquisition(_, _, _, provider)
        | ManagedFileQueryListingAcquisition(_, _, provider) => provider.now_ms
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
        @rows.begin_row_run_listing_request(run, None, 0L).map_err(issue => {
          Row(issue)
        }),
      )
    }
    Ok(owner)
  } catch {
    FileCaptureStop(issue) => Err(owner.fail(issue))
  }
}

///|
fn NativeRelationFileCapture::open_file(
  self : Self,
) -> Unit raise FileCaptureStop {
  let directory = match self.acquisition {
    Some(ManagedFileKeyedAcquisition(_, _, KeyedListed(listing), _)) => {
      guard self.content is Some(content) &&
        content.raw_retention is Some(_) &&
        content.input is Some(input) &&
        self.listed_file is None &&
        keyed_file_request_keys(input.original_request)
        is Some((_, reference, version)) else {
        raise FileCaptureStop(ForeignOriginal)
      }
      let loan = file_require(listing.borrow_file_keys(reference, version))
      // Retain the original loan for cleanup even if its current callback
      // stopped this capture. No physical attempt has started yet.
      self.listed_file = Some(loan)
      guard self.phase is Prepared && self.retained_keyed_original() else {
        raise FileCaptureStop(Unavailable)
      }
      listing.path
    }
    _ => self.selection.unwrap().directory
  }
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
  if self.listed_file is Some(loan) {
    file_require(loan.check_current())
    guard self.phase is Prepared && self.retained_keyed_original() else {
      raise FileCaptureStop(Unavailable)
    }
  }
  match self.acquisition {
    Some(ManagedFileKeyedAcquisition(acquisition, _, _, _)) =>
      file_require(
        @rows.begin_keyed_row_run_response_attempt(
          self.run.unwrap(),
          acquisition,
        ).map_err(issue => Row(issue)),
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
      directory,
      self.limits.diagnostic_ceiling,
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
  let observation = match self.listed_file {
    Some(loan) => {
      let observed = file_require(
        NativeFileReadObservation::from_listed_file(loan, root),
      )
      guard self.phase is Prepared && self.retained_keyed_original() else {
        raise FileCaptureStop(Unavailable)
      }
      observed
    }
    None =>
      RelationDocumentFile(
        file_require(
          root
          .observe_file(self.selection.unwrap().name)
          .map_err(issue => Filesystem(issue)),
        ),
      )
  }
  self.observation = Some(observation)
  let bytes = file_require(observation.size())
  if bytes < 0L || bytes > self.limits.page.max_bytes.to_int64() {
    raise FileCaptureStop(FileLimit)
  }
  if self.listed_file is Some(loan) && bytes != loan.file.unwrap().size {
    raise FileCaptureStop(Filesystem(@files.GenerationMismatch))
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
  self.buffer = Some(FixedArray::make(bytes.to_int(), 0))
  self.phase = Reading
}

///|
fn NativeRelationFileCapture::check_listed_read_current(
  self : Self,
  observation : NativeFileReadObservation,
) -> Unit raise FileCaptureStop {
  if observation is ListedOrdinaryFile(_, _) {
    file_require(observation.check_listed_current())
    guard self.phase is Reading &&
      self.retained_keyed_original() &&
      self.observation is Some(original) &&
      physical_equal(original, observation) else {
      raise FileCaptureStop(Unavailable)
    }
  }
}

///|
fn NativeRelationFileCapture::read_chunk(
  self : Self,
) -> Unit raise FileCaptureStop {
  let reader = self.reader.unwrap()
  let buffer = self.buffer.unwrap()
  let run = self.run.unwrap()
  let observation = self.observation.unwrap()
  self.check_listed_read_current(observation)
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
  self.check_listed_read_current(observation)
  buffer.blit_from_bytes(self.offset, chunk.bytes, 0, chunk.bytes.length())
  self.offset += chunk.bytes.length()
  if chunk.eof {
    if self.offset != buffer.length() {
      raise FileCaptureStop(FileLimit)
    }
    file_require(observation.check_reader(reader))
    if observation is ListedOrdinaryFile(_, _) &&
      (!(self.phase is Reading) || !self.retained_keyed_original()) {
      raise FileCaptureStop(Unavailable)
    }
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
  if self.response_provider is Some(provider) &&
    provider.response_measured &&
    self.responses is Some(original) {
    let capacity = match self.acquisition {
      Some(ManagedFileListingAcquisition(_, _, _, _))
      | Some(ManagedFileQueryListingAcquisition(_, _, _)) =>
        file_listing_provider_capacity(provider, Some(bytes.length()))
      _ =>
        file_capture_provider_capacity(
          provider.selection,
          provider.limits,
          @rows.relation_document_prepared_contract(provider.prepared_contract),
          prepared_contract=Some(provider.prepared_contract),
          response_bytes=Some(bytes.length()),
          ordered_projection=provider.ordered_key is Some(_),
        )
    }
    let capacity = capacity.unwrap_or_else(() => raise FileCaptureStop(Capacity))
    file_require(
      @rows.grow_row_run_response_capacity(original, capacity).map_err(issue => {
        Row(issue)
      }),
    )
    if !self.current() {
      raise FileCaptureStop(Unavailable)
    }
  }
  if self.responses is None &&
    self.response_provider is Some(provider) &&
    provider.response_measured {
    guard self.content is Some(content) &&
      content.input is Some(input) &&
      self.metadata is Some(metadata) &&
      self.ledger is Some(ledger) else {
      raise FileCaptureStop(Unavailable)
    }
    let (retained, execution) = file_capture_construction_capacity(
      self.selection,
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
  if self.listed_file is Some(loan) {
    file_require(loan.check_current())
    guard self.retained_keyed_original() &&
      self.transport_complete &&
      self.transport_retired &&
      self.content is Some(content) &&
      content.raw_response is Some(original) &&
      content.raw_custody is Some(custody) &&
      custody.matches_lookup_raw_confirmed(original.metadata) else {
      raise FileCaptureStop(Unavailable)
    }
    self.phase = ContentReady
    return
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
  match self.acquisition {
    Some(ManagedFileListingAcquisition(_, _, _, listing))
    | Some(ManagedFileQueryListingAcquisition(_, _, listing)) => {
      guard elapsed_ms is Some(elapsed) else {
        raise FileCaptureStop(InvalidInput)
      }
      let body = file_require(
        project_native_relation_file_listing_page(
          listing.physical,
          document,
          listing.fields,
          identity => {
            let issued = (listing.issue_resource)(identity)
            // No normal work follows an issuer refusal. Keep that first Result;
            // a later current failure must not replace or rebox the original.
            if issued is Err(_) {
              return issued
            }
            if !self.current() {
              return Err(Unavailable)
            }
            issued
          },
        ),
      )
      if !self.current() {
        raise FileCaptureStop(Unavailable)
      }
      file_require(
        @rows.begin_charged_row_run_listing_page(
          run,
          self.charge.unwrap(),
          body,
          elapsed,
        ).map_err(issue => Row(issue)),
      )
      self.charge = None
      self.bytes = Some(body)
      self.phase = Listing
      return
    }
    _ => ()
  }
  let selected = self.selection.unwrap()
  let document = self.document.unwrap()
  let declaration = self.declaration.unwrap()
  let admitted = match
    self.response_provider.bind(provider => provider.ordered_key) {
    Some(key) =>
      @rows.project_relation_target_document_with_key(
        document,
        declaration,
        selected.resource,
        selected.items_path,
        selected.key_path,
        [],
        key,
      ).map(@rows.relation_ordered_target_document)
    None =>
      @rows.project_relation_target_document(
        document,
        declaration,
        selected.resource,
        selected.items_path,
        selected.key_path,
        selected.primary_identity,
        [],
        prepared_contract=self.response_provider.map(provider => {
          provider.prepared_contract
        }),
      )
  }
  let target = file_require(admitted.map_err(issue => Document(issue)))
  self.target = Some(target)
  let accepted = match self.acquisition.unwrap() {
    FileQueryAcquisition(acquisition)
    | ManagedFileQueryAcquisition(acquisition, _, _) =>
      @rows.accept_charged_relation_document(
        run,
        self.charge.unwrap(),
        acquisition,
        self.target.unwrap(),
        self.limits.max_work,
      )
    FileInputAcquisition(acquisition)
    | ManagedFileInputAcquisition(acquisition, _, _, _) =>
      @rows.accept_charged_relation_input_document(
        run,
        self.charge.unwrap(),
        acquisition,
        self.target.unwrap(),
        self.limits.max_work,
      )
    ManagedFileListingAcquisition(_, _, _, _)
    | ManagedFileQueryListingAcquisition(_, _, _)
    | ManagedFileKeyedAcquisition(_, _, _, _) =>
      raise FileCaptureStop(InvalidInput)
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
  quantum : Int,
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
    Some(ManagedFileListingAcquisition(_, _, _, provider))
    | Some(ManagedFileQueryListingAcquisition(_, _, provider)) =>
      provider.now_ms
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
  quantum : Int,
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
    Some(ManagedFileListingAcquisition(_, _, _, provider))
    | Some(ManagedFileQueryListingAcquisition(_, _, provider)) =>
      provider.now_ms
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
  quantum : Int,
  elapsed_ms : Int64?,
) -> Result[Bool, NativeRelationFileFailure] {
  if !self.same() {
    return Err({ issue: ForeignOriginal, owner: None, })
  }
  if self.failure is Some(failure) {
    return Err(failure)
  }
  let listing = match self.acquisition {
    Some(ManagedFileListingAcquisition(_, _, _, _))
    | Some(ManagedFileQueryListingAcquisition(_, _, _)) => true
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
            if self.document is Some(document) {
              if !@rows.discard_relation_document_original(document) {
                raise FileCaptureStop(ForeignOriginal)
              }
              self.document = None
            } else if self.listed_file is None {
              raise FileCaptureStop(ForeignOriginal)
            }
            self.bytes = None
            self.phase = Parsed
          }
        }
      Listing => {
        let poll = file_require(
          @rows.advance_row_run_listing_page(
            self.run.unwrap(),
            quantum,
            elapsed_ms.unwrap(),
          ).map_err(issue => Row(issue)),
        )
        match poll {
          @rows.ListingPageContinue(_) => ()
          @rows.ListingPageComplete(..) => {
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
      }
      Parsed => {
        self.transient_retired = true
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
            | Some(ManagedFileQueryAcquisition(_, _, _)) =>
              if self.response_provider is Some(provider) {
                // The SAME prepared Contract and actual completed response
                // select the returned-Value/backing recipe. Values/text remain
                // funded even though they now also belong to the Row input.
                // The Common cut independently confirms the original reader
                // observer and both current fences; fields/EOF are not ACKs.
                let remaining = file_provider_completed_query_capacity(
                  provider,
                  self.offset,
                ).unwrap_or_else(() => raise FileCaptureStop(Capacity))
                file_require(
                  @rows.complete_row_run_response_construction_capacity(
                    self.responses.unwrap(),
                    remaining,
                  ).map_err(issue => Row(issue)),
                )
              }
            Some(FileInputAcquisition(_))
            | Some(ManagedFileInputAcquisition(_, _, _, _)) =>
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
/// Close the actual Reader/open-failure before its Root, then the original
/// accounted RowRun. No failed close, cancellation or process exit is an ACK.
pub fn NativeRelationFileCapture::close(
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
      if content.custody is Some(custody) &&
        !file_require(custody.retry_cleanup().map_err(issue => Store(issue))) {
        raise FileCaptureStop(Unavailable)
      }
      if content.raw_custody is Some(custody) &&
        !file_require(custody.retry_cleanup().map_err(issue => Store(issue))) {
        raise FileCaptureStop(Unavailable)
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
    if self.listed_file is Some(loan) {
      loan.return_after_cleanup()
      self.listed_file = None
    }
    self.transport_retired = true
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
      Some(ManagedFileInputAcquisition(_, read, _, _))
      | Some(ManagedFileListingAcquisition(_, read, _, _))
      | Some(ManagedFileQueryAcquisition(_, read, _))
      | Some(ManagedFileQueryListingAcquisition(_, read, _)) =>
        file_require(
          @local.retire_installed_source_read(read).map_err(issue => {
            ManagedRead(issue)
          }),
        )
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
