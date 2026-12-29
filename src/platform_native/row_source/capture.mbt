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
  ManagedFileKeyedAcquisition(
    @rows.RowKeyedAcquisition,
    @local.ClientInstalledKeyedSourceRead,
    NativeRelationFilePreparedProvider,
    @admitted.ReferenceIssuer,
  )
}

///|
priv enum FileCapturePhase {
  Prepared
  Reading
  Received
  RawResponse
  ContentReady
  KeyedPage
  Parsed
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
  mut acquisition : NativeRelationFileAcquisition?
  root_primitives : @files.LocalRootPrimitives?
  mut content : NativeRelationFileContent?
  mut response_provider : NativeRelationFilePreparedProvider?
  mut run : @rows.RowRun?
  mut root : @files.Root?
  mut rejected_root : @files.NativeRootOpenFailure?
  mut observation : @files.NativeFileObservation?
  mut reader : @files.Reader?
  mut rejected_reader : @files.NativeReaderOpenFailure?
  mut buffer : FixedArray[Byte]?
  mut bytes : Bytes?
  mut document : @rows.RelationDocument?
  mut charge : @rows.RowPageCharge?
  mut keyed_result : @rows.RowKeyedSourceCapture?
  mut offset : Int32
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
  false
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
fn prepare_original_keyed_file_capture(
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
    acquisition: Some(original),
    root_primitives,
    content: content.map(input => native_relation_file_content(input)),
    response_provider: prepared_provider,
    run: None,
    root: None,
    rejected_root: None,
    observation: None,
    reader: None,
    rejected_reader: None,
    buffer: None,
    bytes: None,
    document: None,
    charge: None,
    keyed_result: None,
    offset: 0,
    transport_complete: false,
    transport_retired: false,
    transient_retired: false,
    phase: Prepared,
    advancing: false,
    failure: None,
  }
  owner.original = Some(owner)
  try {
    let ManagedFileKeyedAcquisition(acquisition, read, _, issuer) = original
    let public_resource = @rows.row_keyed_acquisition_resource(acquisition)
    guard @rows.row_declaration_view(declaration, source_ref) is Some(view) &&
      view.resource == public_resource else {
      raise FileCaptureStop(ForeignOriginal)
    }
    let run = file_require(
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
    owner.run = Some(run)
    // An original Resource callback may have entered cleanup during start.
    // Keep the returned child for that cleanup; never revive normal work.
    if !owner.same() || !(owner.phase is Prepared) || owner.failure is Some(_) {
      raise FileCaptureStop(Unavailable)
    }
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
    Ok(owner)
  } catch {
    FileCaptureStop(issue) => Err(owner.fail(issue))
  }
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
    None => raise FileCaptureStop(Unavailable)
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
  if generation.size < 0L ||
    generation.size > self.limits.page.max_bytes.to_int64() {
    raise FileCaptureStop(FileLimit)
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
  if !self.retained_keyed_original() {
    raise FileCaptureStop(Unavailable)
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
) -> Unit raise FileCaptureStop {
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
  if !self.retained_keyed_original() {
    raise FileCaptureStop(Unavailable)
  }
  // Every Reader chunk extended this same original ticket. Its complete byte
  // count must match the completed document; admission never charges it again.
  guard self.charge is Some(_) else { raise FileCaptureStop(Unavailable) }
  if self.response_provider is Some(provider) {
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
  // The SAME Source resolves its nominal Resource, projects exact bytes and
  // confirms original Store custody before returning its typed Content page.
  self.phase = ContentReady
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
  if quantum <= 0 || !self.current() {
    return Err(self.fail(Unavailable))
  }
  try {
    match self.phase {
      Prepared => self.open_file()
      Reading => self.read_chunk()
      Received => self.admit_response()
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
      Parsed => {
        self.transient_retired = true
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
            @publication_host.finish_client_keyed_request_io(input.request, now).map_err(issue => {
                Lookup(issue)
              },
            ),
          )
          content.io_complete = true
          if !self.retained_keyed_original() {
            raise FileCaptureStop(Unavailable)
          }
          file_require(self.retire_keyed_content_construction(content))
        }
        self.phase = Captured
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
      None => ()
    }
    self.run = None
    self.keyed_result = None
    self.charge = None
    self.response_provider = None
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
