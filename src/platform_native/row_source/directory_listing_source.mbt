///|
priv enum NativeDirectoryListingSourcePhase {
  Unopened
  Paging(NativeDirectoryListing)
  TransportComplete
  Capturing
  CaptureReturned
  Refused(NativeRelationFileIssue)
  Closing
  Closed
  ClosedAfterCapture
}

///|
priv struct NativeDirectoryListedFile {
  reference : @admitted.ReferenceValue
  name : String
  version : String
  media_type : String
  size : Int64
  generation : @files.NativeOrdinaryFileGeneration
}

///|
/// Physical directory transport of one installed Source Read. The caller
/// owns the already selected and funded RowRun, its output and its retention.
struct NativeDirectoryListingSource {
  run : @rows.RowRun
  borrow : @rows.RowRunResponseBorrow
  ledger : @resources.Ledger
  path : String
  limits : @rows.RowPageLimits
  max_entries : Int
  inventory_bytes : Int
  diagnostic_ceiling : Int
  before_root : () -> Result[Unit, NativeRelationFileIssue]
  ports : NativeDirectoryListingPorts
  stopped : Ref[Bool]
  mut root : @files.Root?
  mut rejected_root : @files.NativeRootOpenFailure?
  mut files : Map[String, NativeDirectoryListedFile]?
  mut file_readers : Int
  mut retiring_files : Bool
  mut phase : NativeDirectoryListingSourcePhase
  mut advancing : Bool
}

///|
/// Bind the physical cleanup observer before any directory I/O. The installer
/// supplies currentness, the selected Root path, and the original Reader's
/// funding callbacks. There is no additional Run, Read or reservation here.
pub fn prepare_native_directory_listing_source(
  borrow : @rows.RowRunResponseBorrow,
  ledger : @resources.Ledger,
  path : String,
  limits : @rows.RowPageLimits,
  max_entries : Int,
  inventory_bytes : Int,
  diagnostic_ceiling : Int,
  before_root : () -> Result[Unit, NativeRelationFileIssue],
  ports : NativeDirectoryListingPorts,
) -> Result[NativeDirectoryListingSource, NativeRelationFileIssue] {
  if @rows.check_row_run_response_borrow_ledger(borrow, ledger) is Err(issue) {
    return Err(Row(issue))
  }
  let stopped = Ref(false)
  match @rows.bind_row_run_response_borrow_cleanup(borrow, () => stopped.val) {
    Err(issue) => return Err(Row(issue))
    Ok(_) => ()
  }
  if path.is_empty() ||
    max_entries < 0 ||
    max_entries > 100000 ||
    inventory_bytes < 0 ||
    diagnostic_ceiling <= 0 {
    // Binding succeeded on this Read and this constructor opened nothing.
    // The original observer must still let the caller retire the RowRun.
    stopped.val = true
    return Err(InvalidInput)
  }
  let (run, _) = match @rows.row_run_response_original(borrow) {
    Ok(original) => original
    Err(issue) => {
      // This call bound the observer and acquired no physical child.
      stopped.val = true
      return Err(Row(issue))
    }
  }
  Ok({
    run,
    borrow,
    ledger,
    path,
    limits,
    max_entries,
    inventory_bytes,
    diagnostic_ceiling,
    before_root,
    ports,
    stopped,
    root: None,
    rejected_root: None,
    files: None,
    file_readers: 0,
    retiring_files: false,
    phase: Unopened,
    advancing: false,
  })
}

///|
/// Verify the exact attempt for Query evidence only after its terminal page
/// and actual Root return. Generic close of a refused transport remains a
/// cleanup acknowledgement and cannot supply this success proof.
pub fn NativeDirectoryListingSource::verifies_transport(
  self : Self,
  attempt : @rows.RowAttempt,
) -> Bool {
  self.transport_complete() &&
  self.stopped.val &&
  !self.retiring_files &&
  physical_equal(@rows.row_run_attempt(self.run), attempt) &&
  (self.ports.current)() &&
  self.transport_complete() &&
  !self.retiring_files
}

///|
fn NativeDirectoryListingSource::transport_complete(self : Self) -> Bool {
  self.phase is (TransportComplete | Capturing | CaptureReturned)
}

///|
fn NativeDirectoryListingSource::can_lend_files(self : Self) -> Bool {
  self.phase is (CaptureReturned | ClosedAfterCapture) && !self.retiring_files
}

///|
fn NativeDirectoryListingSource::current(self : Self) -> Bool {
  if !(self.phase is Unopened || self.phase is Paging(_)) {
    return false
  }
  (self.ports.current)() && (self.phase is Unopened || self.phase is Paging(_))
}

///|
fn NativeDirectoryListingSource::open(
  self : Self,
) -> Result[@files.NativeDirectoryObservation, NativeRelationFileIssue] {
  match self.check_opening_current() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let root = match
    @files.open_root_in_current_read_context_with_custody(
      self.path,
      self.diagnostic_ceiling,
    ) {
    Ok(root) => {
      self.root = Some(root)
      root
    }
    Err(failure) => {
      self.rejected_root = Some(failure)
      return Err(Filesystem(failure.issue()))
    }
  }
  match self.check_opening_current() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  root.observe_directory().map_err(issue => Filesystem(issue))
}

///|
fn NativeDirectoryListingSource::check_opening_current(
  self : Self,
) -> Result[Unit, NativeRelationFileIssue] {
  if !self.current() {
    return Err(Unavailable)
  }
  @rows.check_row_run_response_borrow_current(self.borrow).map_err(issue => {
    Row(issue)
  })
}

///|
fn native_directory_file_table_extent(count : Int) -> Int64? {
  // The bounded Map construction includes both bucket arrays during resize.
  // Retain that bound as rows are added. Entry values borrow the original
  // issued reference, its canonical wire, and the selected version and media type.
  guard @shape.map_construction_extent(1L, count.to_int64()) is Some(map) else {
    return None
  }
  @execution.preparation_representation_cost({
    record_headers: map.record_headers + 1L,
    reference_slots: map.reference_slots + 1L,
    scalar_words: map.scalar_words + 1L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  })
}

///|
fn NativeDirectoryListingSource::project_and_hold_file(
  self : Self,
  name : String,
  file : @files.NativeOrdinaryFileObservation,
  metadata : @files.NativeOrdinaryFileMetadata,
) -> Result[(@admitted.ReferenceValue, String, String), NativeRelationFileIssue] {
  try {
    file_require(self.check_opening_current())
    let (value, version, media_type) = file_require(
      (self.ports.project_file)(name, file, metadata),
    )
    guard value.value is @admitted.Reference(reference) &&
      value.contract.shape is @contract.ResourceRef(resource_kind="file") &&
      @admitted.reference_available(reference) else {
      raise FileCaptureStop(ForeignOriginal)
    }
    file_require(self.check_opening_current())
    let wire = @admitted.reference_wire(reference)
    let count = match self.files {
      Some(files) => {
        if files.contains(wire) {
          raise FileCaptureStop(ForeignOriginal)
        }
        files.length()
      }
      None => 0
    }
    if count >= self.max_entries {
      raise FileCaptureStop(FileLimit)
    }
    let table_before = if self.files is None {
      Some(0L)
    } else {
      native_directory_file_table_extent(count)
    }
    guard @files.native_filesystem_read_layout() is Some(layout) &&
      layout.observation_payload_bytes > 0L &&
      layout.external_object_overhead_bytes > 0L &&
      native_directory_file_table_extent(count + 1) is Some(after) &&
      table_before is Some(before) &&
      @execution.preparation_representation_cost({
        // One listed File, one detached generation, and the retained name
        // backing shared by these records. The stat itself is a C external.
        record_headers: 2L,
        reference_slots: 7L,
        scalar_words: 1L,
        owned_utf16_units: name.length().to_int64(),
        owned_wire_bytes: layout.observation_payload_bytes +
        layout.external_object_overhead_bytes,
      })
      is Some(held) else {
      raise FileCaptureStop(Capacity)
    }
    file_require((self.ports.before_file_hold)(after - before + held))
    file_require(self.check_opening_current())
    let generation = file_require(
      file.remember_generation().map_err(issue => Filesystem(issue)),
    )
    let files = match self.files {
      Some(files) => files
      None => {
        let files : Map[String, NativeDirectoryListedFile] = Map([])
        self.files = Some(files)
        files
      }
    }
    files[wire] = {
      reference,
      name,
      version,
      media_type,
      size: metadata.size,
      generation,
    }
    Ok((reference, version, media_type))
  } catch {
    FileCaptureStop(issue) => Err(issue)
  }
}

///|
/// The checked request gets one borrow from its listing after the listing
/// transport closes. The keyed capture funds this holder and returns it
/// after its own physical Reader/Root duties and local aliases have returned.
priv struct NativeListedFileRead {
  mut listing : NativeDirectoryListingSource?
  mut file : NativeDirectoryListedFile?
}

///|
/// Reissue the exact occurrence the physical listing already held before it
/// sent this page. The value-admission layer checks live authority after this
/// lookup. No path, observed text or copied envelope can mint a replacement.
pub fn NativeDirectoryListingSource::reissue_listed_file_reference(
  self : Self,
  contract : @contract.Contract,
  wire : String,
) -> @admitted.ReferenceValue? {
  guard !self.retiring_files &&
    self.files is Some(files) &&
    files.get(wire) is Some(file) &&
    @admitted.reference_compatible(file.reference, contract) else {
    return None
  }
  Some(file.reference)
}

///|
// Geometry access stays callback-free. The actual borrow additionally checks
// currentness before the keyed owner can open anything.
fn NativeDirectoryListingSource::original_listed_file(
  self : Self,
  reference : @admitted.ReferenceValue,
  version : String,
) -> NativeDirectoryListedFile? {
  guard self.can_lend_files() &&
    self.files is Some(files) &&
    files.get(@admitted.reference_wire(reference)) is Some(original) &&
    @admitted.reference_same_issuer(original.reference, reference) &&
    original.version == version else {
    return None
  }
  Some(original)
}

///|
fn NativeDirectoryListingSource::borrow_file_keys(
  self : Self,
  reference : @admitted.ReferenceValue,
  version : String,
) -> Result[NativeListedFileRead, NativeRelationFileIssue] {
  if !self.can_lend_files() {
    return Err(Unavailable)
  }
  guard self.files is Some(files) &&
    self.original_listed_file(reference, version) is Some(original) else {
    return Err(ForeignOriginal)
  }
  if !(self.ports.current)() ||
    !@admitted.reference_available(original.reference) ||
    !(self.ports.current)() ||
    !self.can_lend_files() ||
    !(self.files is Some(current) && physical_equal(current, files)) {
    return Err(Unavailable)
  }
  if self.file_readers >= self.max_entries {
    return Err(FileLimit)
  }
  self.file_readers += 1
  Ok({ listing: Some(self), file: Some(original), })
}

///|
fn NativeListedFileRead::check_current(
  self : Self,
) -> Result[Unit, NativeRelationFileIssue] {
  guard self.listing is Some(listing) &&
    self.file is Some(original) &&
    !listing.retiring_files &&
    (listing.ports.current)() &&
    @admitted.reference_available(original.reference) &&
    (listing.ports.current)() &&
    !listing.retiring_files &&
    self.file is Some(retained) &&
    physical_equal(retained, original) else {
    return Err(Unavailable)
  }
  Ok(())
}

///|
fn NativeListedFileRead::observe_file(
  self : Self,
  root : @files.Root,
) -> Result[@files.NativeOrdinaryFileObservation, NativeRelationFileIssue] {
  try {
    file_require(self.check_current())
    let original = self.file.unwrap()
    let directory = file_require(
      root.observe_directory().map_err(issue => Filesystem(issue)),
    )
    let observed = file_require(
      directory
      .observe_ordinary_file(original.name)
      .map_err(issue => Filesystem(issue)),
    )
    file_require(
      observed
      .check_original_generation(original.generation)
      .map_err(issue => Filesystem(issue)),
    )
    file_require(self.check_current())
    Ok(observed)
  } catch {
    FileCaptureStop(issue) => Err(issue)
  }
}

///|
fn NativeListedFileRead::return_after_cleanup(self : Self) -> Unit {
  if self.listing is Some(original) {
    original.file_readers -= 1
    self.file = None
    self.listing = None
  }
}

///|
/// Stop new File borrows and retain the table until every keyed capture
/// returns. This does not acknowledge a pending physical Root close.
pub fn NativeDirectoryListingSource::retire_file_generations(
  self : Self,
) -> Bool {
  if !(self.phase is (Closed | ClosedAfterCapture)) {
    return false
  }
  self.retiring_files = true
  if self.file_readers != 0 {
    return false
  }
  self.files = None
  true
}

///|
// Keep the original Root or failed-open custody until its own close returns.
// The bound RowRun observer sees only this scalar acknowledgement.
fn NativeDirectoryListingSource::retire_root(
  self : Self,
) -> Unit raise FileCaptureStop {
  if self.root is Some(root) {
    file_require(root.close().map_err(issue => Filesystem(issue)))
    self.root = None
  }
  if self.rejected_root is Some(failure) {
    file_require(failure.retry_cleanup().map_err(issue => Filesystem(issue)))
    self.rejected_root = None
  }
  self.stopped.val = true
}

///|
// Advance the original listing and close its Root after the terminal page.
fn NativeDirectoryListingSource::advance_transport(
  self : Self,
  quantum : Int,
  elapsed_ms : Int64,
) -> Result[Unit, NativeRelationFileIssue] {
  if self.phase is Refused(issue) {
    return Err(issue)
  }
  if self.phase is (Closing | Closed | ClosedAfterCapture) {
    return Err(Unavailable)
  }
  self.advancing = true
  defer {
    self.advancing = false
  }
  try {
    let listing = match self.phase {
      Paging(original) => original
      Unopened => {
        let ports = { ..self.ports, current: () => self.current(), }
        let original = file_require(
          start_native_directory_listing(
            self.borrow,
            self.before_root,
            () => self.open(),
            self.max_entries,
            self.inventory_bytes,
            self.limits,
            ports,
            (name, file, metadata) => {
              self.project_and_hold_file(name, file, metadata)
            },
            elapsed_ms,
          ),
        )
        guard self.phase is Unopened else { raise FileCaptureStop(Unavailable) }
        self.phase = Paging(original)
        original
      }
      _ => raise FileCaptureStop(Unavailable)
    }
    let done = file_require(listing.advance(quantum, elapsed_ms))
    guard self.phase is Paging(original) && physical_equal(original, listing) else {
      raise FileCaptureStop(Unavailable)
    }
    if done {
      self.retire_root()
      self.phase = TransportComplete
    }
    Ok(())
  } catch {
    FileCaptureStop(issue) => {
      @rows.abort_row_run(self.run)
      self.phase = Refused(issue)
      self.files = None
      Err(issue)
    }
  }
}

///|
/// Advance this directory's same Query through its terminal physical page
/// and completed Row capture. Return the original capture once. The
/// installed Read still owns shutdown and successful capture keeps each
/// listed File generation until its actual keyed readers have returned.
pub fn NativeDirectoryListingSource::advance_capture(
  self : Self,
  quantum : Int,
  elapsed_ms : Int64,
) -> Result[@rows.RowSourceCapture?, NativeRelationFileIssue] {
  if self.advancing || self.phase is CaptureReturned {
    return Err(Unavailable)
  }
  if quantum <= 0 || elapsed_ms < 0L {
    return Err(InvalidInput)
  }
  if !self.transport_complete() {
    // Leave the original physical quantum before starting Core capture.
    return self.advance_transport(quantum, elapsed_ms).map(_ => None)
  }
  self.advancing = true
  defer {
    self.advancing = false
  }
  let attempt = @rows.row_run_attempt(self.run)
  try {
    if !self.verifies_transport(attempt) {
      raise FileCaptureStop(Unavailable)
    }
    if self.phase is TransportComplete {
      file_require(
        @rows.begin_row_capture(self.run).map_err(issue => Row(issue)),
      )
      if !(self.phase is TransportComplete) {
        raise FileCaptureStop(Unavailable)
      }
      self.phase = Capturing
      return Ok(None)
    }
    guard self.phase is Capturing else { raise FileCaptureStop(Unavailable) }
    let (done, _) = file_require(
      @rows.advance_row_capture(self.run, quantum).map_err(issue => Row(issue)),
    )
    if !(self.phase is Capturing) {
      raise FileCaptureStop(Unavailable)
    }
    if !done {
      return Ok(None)
    }
    let capture = file_require(
      @rows.capture_row_run(self.run).map_err(issue => Row(issue)),
    )
    if !(self.phase is Capturing) ||
      !self.verifies_transport(attempt) ||
      !(self.phase is Capturing) {
      raise FileCaptureStop(Unavailable)
    }
    self.phase = CaptureReturned
    Ok(Some(capture))
  } catch {
    FileCaptureStop(issue) => {
      @rows.abort_row_run(self.run)
      if self.transport_complete() {
        self.phase = Refused(issue)
      }
      Err(issue)
    }
  }
}

///|
/// Stop this physical Source only. The installed Read owner closes its own
/// RowRun after the transport acknowledgement and any output aliases return.
pub fn NativeDirectoryListingSource::close(
  self : Self,
) -> Result[Bool, NativeRelationFileIssue] {
  if self.phase is (Closed | ClosedAfterCapture) {
    return Ok(true)
  }
  if self.phase is CaptureReturned {
    // Capture was returned only after the original Root acknowledged close.
    self.phase = ClosedAfterCapture
    return Ok(true)
  }
  // A reentrant close changes the phase before cleanup can run. The
  // physical acknowledgement still belongs to this original Root.
  let abort_capture = self.phase is Capturing
  self.phase = Closing
  if self.advancing {
    return Ok(false)
  }
  if !self.stopped.val {
    self.files = None
    @rows.abort_row_run(self.run)
  } else if abort_capture {
    @rows.abort_row_run(self.run)
  }
  try {
    self.retire_root()
    self.phase = Closed
    Ok(true)
  } catch {
    FileCaptureStop(issue) => Err(issue)
  }
}
