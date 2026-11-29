///|
priv enum NativeFileStoreTransferPhase {
  StoreTransferReady
  StoreTransferStaging
  StoreTransferWaitingSource
  StoreTransferCopied
  StoreTransferStaged
  StoreTransferPublishing
  StoreTransferDone
  StoreTransferClosing
  StoreTransferClosed
}

///|
pub(all) enum NativeFileStoreTransferOutcome {
  StoreOutputUnpublished
  StoreOutputPublished(@files.NativeFileGeneration)
  StoreOutputUnknown
}

///|
/// Physical output child of one already admitted Effect row. The caller
/// retains the destination Root and original Content custody through close.
/// The current check must enforce its exact dispatch and target authority.
struct NativeFileStoreTransfer {
  root : @files.Root
  expected_directory : @files.NativeFileOwnership
  target : String
  staging : String
  mut dispatch_cid : String?
  original : @publication.CapturedContentReference
  custody : @store.CapturedContentCustody
  chunk_bytes : Int
  mut current : (() -> Bool)?
  ledger : @resources.Ledger
  reservation : @resources.CapacityReservation
  transfer : @resources.Reservation
  retained_bytes : Int64
  execution_bytes : Int64
  content_bytes : Int64
  received : Ref[Int64]
  mut submitted : Int64
  mut transfer_accounted : Bool
  mut phase : NativeFileStoreTransferPhase
  mut directory : @files.NativeDirectoryObservation?
  mut writer : @files.Writer?
  mut failed_writer : @files.NativeWriterOpenFailure?
  mut output : NativeFileStoreTransferOutcome
}

///|
fn native_file_store_transfer_capacity(
  diagnostics : Int,
  target_bytes : Int,
  staging_bytes : Int,
  source_retained : Int64,
  source_execution : Int64,
) -> (Int64, Int64)? {
  guard diagnostics > 0 &&
    @files.native_directory_observation_payload_bytes() is Some(directory) &&
    @files.native_filesystem_write_layout() is Some(writer) &&
    writer.writer_payload_bytes > 0L &&
    writer.external_object_overhead_bytes > 0L else {
    return None
  }
  let names = target_bytes.to_int64() + staging_bytes.to_int64() + 2L
  let diagnostics = diagnostics.to_int64()
  // The caller holds the original Root, Content, names, dispatch CID and callback.
  // The writer and directory observation may both remain after a refusal.
  guard @execution.preparation_representation_cost({
      record_headers: 13L,
      reference_slots: 28L,
      scalar_words: 21L,
      owned_utf16_units: 4L * diagnostics,
      owned_wire_bytes: writer.writer_payload_bytes +
      directory +
      2L * writer.external_object_overhead_bytes +
      names +
      3L * (diagnostics + 1L),
    })
    is Some(destination) &&
    @execution.preparation_representation_cost({
      record_headers: 16L,
      reference_slots: 24L,
      scalar_words: 16L,
      owned_utf16_units: 4L * diagnostics,
      // One encoded-name frontier, original bounded diagnostics and the
      // C namespace walk's one path copy (capped by the Root implementation).
      owned_wire_bytes: names + 3L * (diagnostics + 1L) + 4097L,
    })
    is Some(destination_scratch) &&
    @execution.checked_preparation_add_product(destination, source_retained, 1L)
    is Some(retained) &&
    // Count writer + source reader/verification together. The directory
    // walk and name encoding return before the Store read window is opened.
    @execution.checked_preparation_add_product(
      destination,
      Int64::max(destination_scratch, source_execution),
      1L,
    )
    is Some(execution) else {
    return None
  }
  Some((retained, execution))
}

///|
let native_file_store_target_max_bytes : Int = 1024

///|
let native_file_store_staging_max_bytes : Int = 128

///|
let native_file_store_chunk_max_bytes : Int = 65536

///|
/// The checked STORE plan's per-row maximum uses the actual Native layout
/// of the destination writer and the original Content reader together.
/// The selected file policy bounds both transfer directions. Cold apply
/// still resolves the actual same-row payload and its own durable fence.
pub fn native_file_store_operation_extent(
  store_diagnostics : Int,
  destination_diagnostics : Int,
  chunk_bytes : Int,
  max_file_bytes : Int64,
) -> Result[
  @local.ClientInstalledEffectOperationExtent,
  NativeRelationFileIssue,
] {
  if chunk_bytes < 1 ||
    chunk_bytes > native_file_store_chunk_max_bytes ||
    max_file_bytes < 0L {
    return Err(InvalidInput)
  }
  let window = Int64::max(
    1L,
    Int64::min(chunk_bytes.to_int64(), max_file_bytes),
  )
  guard @store.native_captured_content_staging_reader_bound(
      store_diagnostics,
      window.to_int(),
    )
    is Some((source_retained, source_execution)) &&
    native_file_store_transfer_capacity(
      destination_diagnostics, native_file_store_target_max_bytes, native_file_store_staging_max_bytes,
      source_retained, source_execution,
    )
    is Some((retained, execution)) &&
    @execution.execution_capacity(retained, execution) is Some(capacity) &&
    @execution.checked_preparation_add_product(0L, max_file_bytes, 2L)
    is Some(transfer) else {
    return Err(Capacity)
  }
  @local.prepare_installed_effect_operation_extent(
    "files.write", capacity, transfer, true,
  ).map_err(_ => Capacity)
}

///|
// The destination Writer, exact name, native named-directory walk and
// returned diagnostic occupy this context. Source Reader/chunk backing
// belongs to its original Store scope and is funded there.
fn native_file_store_destination_contiguous_bytes(
  diagnostics : Int,
  target_bytes : Int,
  staging_bytes : Int,
) -> Int64? {
  guard diagnostics > 0 &&
    @files.native_filesystem_write_layout() is Some(writer) &&
    @files.native_filesystem_read_layout() is Some(read) &&
    @files.native_directory_observation_payload_bytes() is Some(directory) &&
    writer.writer_payload_bytes > 0L &&
    writer.external_object_overhead_bytes > 0L &&
    read.acquisition_payload_bytes > 0L else {
    return None
  }
  let (header, unit, terminator, _, _) = @bootstrap.native_managed_value_layout()
  if header <= 0L || unit != 2L || terminator != unit {
    return None
  }
  let native = Int64::max(
      writer.writer_payload_bytes,
      Int64::max(read.acquisition_payload_bytes, directory),
    ) +
    writer.external_object_overhead_bytes
  let units = Int::max(diagnostics, Int::max(target_bytes, staging_bytes)).to_int64()
  Some(Int64::max(native, Int64::max(4097L, header + (units + 1L) * unit)))
}

///|
/// Bind the selected basename and internal staging name to one physical
/// child before acquisition. The caller funds this child, the same Store read
/// window and the terminal/Unknown response before entering the Effect row.
pub fn prepare_native_file_store_transfer(
  root : @files.Root,
  expected_directory : @files.NativeFileOwnership,
  target : String,
  staging : String,
  original : @publication.CapturedContentReference,
  custody : @store.CapturedContentCustody,
  chunk_bytes : Int,
  current : () -> Bool,
  ledger : @resources.Ledger,
  fund : (Int64, Int64, Int64) -> Result[
    @resources.CapacityReservation,
    @resources.LedgerIssue,
  ],
) -> Result[NativeFileStoreTransfer, NativeRelationFileIssue] {
  // The installed path selector owns any parent path, which is already
  // resolved in root. The selected target must name one child of that Root.
  if target.is_empty() ||
    target == "." ||
    target == ".." ||
    target == staging ||
    target.contains("/") ||
    target.contains("\u{0000}") ||
    chunk_bytes < 1 ||
    chunk_bytes > native_file_store_chunk_max_bytes {
    return Err(InvalidInput)
  }
  guard @scalar.admit_utf8_length(target, native_file_store_target_max_bytes)
    is Ok(target_bytes) &&
    @scalar.admit_utf8_length(staging, native_file_store_staging_max_bytes)
    is Ok(staging_bytes) &&
    staging_bytes > 0 else {
    return Err(InvalidInput)
  }
  // A shape-valid target still needs the current dispatch and its same
  // entered Root before asking the caller to grow a reservation.
  if !current() {
    return Err(ForeignOriginal)
  }
  match root.require_current_original_read() {
    Ok(_) => ()
    Err(issue) => return Err(Filesystem(issue))
  }
  let (_, _, _, content_bytes) = @publication.captured_content_reference_storage(
    original,
  )
  let window = Int::max(1, Int::min(chunk_bytes, content_bytes))
  guard root.diagnostic_ceiling() is Some(diagnostics) &&
    custody.staging_reader_capacity(original, window) is Some(_) &&
    native_file_store_transfer_capacity(
      diagnostics, target_bytes, staging_bytes, 0L, 0L,
    )
    is Some((retained_bytes, execution_bytes)) &&
    native_file_store_destination_contiguous_bytes(
      diagnostics, target_bytes, staging_bytes,
    )
    is Some(raw) else {
    return Err(Capacity)
  }
  let reservation = match fund(retained_bytes, execution_bytes, raw) {
    Ok(value) => value
    Err(issue) => return Err(Resource(issue))
  }
  // Funding can return after the currentness boundary changed. The caller
  // still owns that original capacity and its cleanup. Admit no IO attempt.
  if !current() {
    return Err(ForeignOriginal)
  }
  match root.require_current_original_read() {
    Ok(_) => ()
    Err(issue) => return Err(Filesystem(issue))
  }
  if !@resources.capacity_reservation_covers(
      ledger, reservation, retained_bytes, execution_bytes,
    ) {
    return Err(Capacity)
  }
  let content_bytes = content_bytes.to_int64()
  // The original Content length bounds both the physical read and write.
  // Reserve the same row's one eventual attempt before acquisition.
  let transfer = match
    @resources.reserve_attempt(ledger, 2L * content_bytes, 0L, 0L) {
    Ok(value) => value
    Err(issue) => return Err(Resource(issue))
  }
  Ok({
    root,
    expected_directory,
    target,
    staging,
    dispatch_cid: None,
    original,
    custody,
    chunk_bytes: window,
    current: Some(current),
    ledger,
    reservation,
    transfer,
    retained_bytes,
    execution_bytes,
    content_bytes,
    received: Ref(0L),
    submitted: 0L,
    transfer_accounted: false,
    phase: StoreTransferReady,
    directory: None,
    writer: None,
    failed_writer: None,
    output: StoreOutputUnpublished,
  })
}

///|
/// The caller passes the just-returned funded original dispatch. Before this
/// handoff the prepared transfer may only be closed, with its attempt unused.
pub fn NativeFileStoreTransfer::bind_original_dispatch(
  self : Self,
  dispatch_cid : String,
) -> Result[Unit, NativeRelationFileIssue] {
  guard self.phase is StoreTransferReady &&
    self.dispatch_cid is None &&
    dispatch_cid.length() == 71 &&
    dispatch_cid.has_prefix("sha256:") &&
    self.current is Some(current) &&
    current() else {
    return Err(ForeignOriginal)
  }
  self.dispatch_cid = Some(dispatch_cid)
  Ok(())
}

///|
fn NativeFileStoreTransfer::account_transfer(
  self : Self,
) -> Result[Unit, NativeRelationFileIssue] {
  if self.transfer_accounted {
    return Ok(())
  }
  let received = self.received.val
  if received < 0L ||
    received > self.content_bytes ||
    self.submitted < 0L ||
    self.submitted > received {
    return Err(InvalidInput)
  }
  let actual = received + self.submitted
  if actual > 0L {
    match @resources.charge_transfer(self.ledger, self.transfer, actual) {
      Ok(_) => ()
      Err(issue) => return Err(Resource(issue))
    }
  }
  self.transfer_accounted = true
  Ok(())
}

///|
fn NativeFileStoreTransfer::require_current(
  self : Self,
) -> Unit raise FileCaptureStop {
  guard self.dispatch_cid is Some(_) &&
    self.current is Some(current) &&
    current() else {
    raise FileCaptureStop(ForeignOriginal)
  }
  if !@resources.capacity_reservation_covers(
      self.ledger,
      self.reservation,
      self.retained_bytes,
      self.execution_bytes,
    ) {
    raise FileCaptureStop(Capacity)
  }
  match self.root.require_current_original_read() {
    Ok(_) => ()
    Err(issue) => raise FileCaptureStop(Filesystem(issue))
  }
}

///|
/// Open the private staging writer inside its own original business scope.
/// No Store call or namespace publication occurs in this frame.
pub fn NativeFileStoreTransfer::begin_staging(
  self : Self,
) -> Result[Unit, NativeRelationFileIssue] {
  guard self.phase is StoreTransferReady else { return Err(Unavailable) }
  self.phase = StoreTransferStaging
  let staged = try {
    self.require_current()
    let directory = match self.root.observe_directory() {
      Ok(value) => value
      Err(issue) => raise FileCaptureStop(Filesystem(issue))
    }
    match directory.identity() {
      Ok(value) if value == self.expected_directory => ()
      Ok(_) => raise FileCaptureStop(ForeignOriginal)
      Err(issue) => raise FileCaptureStop(Filesystem(issue))
    }
    self.directory = Some(directory)
    match @resources.consume_reserved_attempt(self.ledger, self.transfer) {
      Ok(_) => ()
      Err(issue) => raise FileCaptureStop(Resource(issue))
    }
    let writer = match
      self.root.create_writer_with_custody(self.staging, self.content_bytes) {
      Ok(value) => value
      Err(failure) => {
        self.failed_writer = Some(failure)
        raise FileCaptureStop(Filesystem(failure.issue()))
      }
    }
    self.writer = Some(writer)
    Ok(())
  } catch {
    FileCaptureStop(issue) => Err(issue)
  }
  self.phase = if staged is Ok(_) {
    StoreTransferWaitingSource
  } else {
    StoreTransferDone
  }
  staged
}

///|
/// The original Run observation Store enters its own Read. Its verified
/// chunks append to this exact already-open private writer. The caller has
/// returned the destination business scope first and retains both children.
pub fn NativeFileStoreTransfer::copy_from_original_store(
  self : Self,
  current : () -> Bool,
) -> Result[Unit, NativeRelationFileIssue] {
  guard self.phase is StoreTransferWaitingSource &&
    self.writer is Some(writer) &&
    current() else {
    return Err(ForeignOriginal)
  }
  self.phase = StoreTransferStaging
  let copied = self.custody.stage_original_content(
    self.original,
    writer,
    self.chunk_bytes,
    self.received,
  )
  // Capture the physically written prefix even on a refused Store return.
  self.submitted = writer.written()
  match copied {
    Err(issue) => {
      self.phase = StoreTransferDone
      Err(Store(issue))
    }
    Ok(_) if current() => {
      self.phase = StoreTransferCopied
      Ok(())
    }
    Ok(_) => {
      self.phase = StoreTransferDone
      Err(ForeignOriginal)
    }
  }
}

///|
/// Return to the same destination scope to account actual transfer before
/// publishing. A rejected transfer retains the original child for cleanup.
pub fn NativeFileStoreTransfer::finish_staging(
  self : Self,
) -> Result[Unit, NativeRelationFileIssue] {
  guard self.phase is StoreTransferCopied else { return Err(Unavailable) }
  let result = try {
    self.require_current()
    self.account_transfer()
  } catch {
    FileCaptureStop(issue) => Err(issue)
  }
  self.phase = if result is Ok(_) {
    StoreTransferStaged
  } else {
    StoreTransferDone
  }
  result
}

///|
/// Recheck the current dispatch and the same named Root immediately before
/// the sole exclusive publication attempt. The caller records the observed
/// outcome on the original Journal row, even if subsequent cleanup fails.
pub fn NativeFileStoreTransfer::publish(
  self : Self,
) -> Result[@files.NativeFileGeneration, NativeRelationFileIssue] {
  guard self.phase is StoreTransferStaged &&
    self.directory is Some(directory) &&
    self.writer is Some(writer) else {
    return Err(Unavailable)
  }
  self.phase = StoreTransferPublishing
  let result = try {
    self.require_current()
    match directory.check_current() {
      Ok(_) => ()
      Err(issue) => raise FileCaptureStop(Filesystem(issue))
    }
    match writer.seal_effect_file_once(self.target) {
      Ok(generation) => {
        self.output = StoreOutputPublished(generation)
        Ok(generation)
      }
      Err(@files.Conflict) => Err(Filesystem(@files.Conflict))
      Err(issue) => {
        self.output = StoreOutputUnknown
        Err(Filesystem(issue))
      }
    }
  } catch {
    FileCaptureStop(issue) => Err(issue)
  }
  self.phase = StoreTransferDone
  result
}

///|
pub fn NativeFileStoreTransfer::outcome(
  self : Self,
) -> NativeFileStoreTransferOutcome {
  self.output
}

///|
/// The original caller retains this exact child through durable receipt and
/// close. Read the generation saved by its exclusive publish, with the
/// original dispatch, Content and selected target. No filesystem observation
/// or current permission is inferred by this accessor.
pub fn NativeFileStoreTransfer::published_original_generation(
  self : Self,
  dispatch_cid : String,
  root : @files.Root,
  directory : @files.NativeFileOwnership,
  target : String,
  original : @publication.CapturedContentReference,
) -> @files.NativeFileGeneration? {
  guard self.output is StoreOutputPublished(generation) &&
    self.dispatch_cid == Some(dispatch_cid) &&
    physical_equal(self.root, root) &&
    self.expected_directory == directory &&
    self.target == target &&
    physical_equal(self.original, original) &&
    generation.size == self.content_bytes else {
    return None
  }
  Some(generation)
}

///|
/// Close this child's writer and settle its transfer reservation. The caller
/// owns the Root, Store reader cleanup, durable outcome and capacity backing.
pub fn NativeFileStoreTransfer::close(
  self : Self,
) -> Result[Unit, NativeRelationFileIssue] {
  if self.phase is StoreTransferClosed {
    return Ok(())
  }
  if self.phase is StoreTransferStaging ||
    self.phase is StoreTransferPublishing ||
    self.phase is StoreTransferClosing {
    return Err(Unavailable)
  }
  self.phase = StoreTransferClosing
  let result = self.close_original_transport()
  self.phase = if result is Ok(_) {
    // The returned child still carries its outcome. Its live current check
    // can hold the parent row and must retire after the original close ACK.
    self.current = None
    StoreTransferClosed
  } else {
    StoreTransferDone
  }
  result
}

///|
fn NativeFileStoreTransfer::close_original_transport(
  self : Self,
) -> Result[Unit, NativeRelationFileIssue] {
  if self.failed_writer is Some(failure) {
    match failure.retry_cleanup() {
      Ok(_) => self.failed_writer = None
      Err(issue) => return Err(Filesystem(issue))
    }
  }
  if self.writer is Some(writer) {
    let closed = if self.output is StoreOutputUnpublished {
      writer.cancel()
    } else {
      writer.close_retaining_files()
    }
    match closed {
      Ok(_) => self.writer = None
      Err(issue) => return Err(Filesystem(issue))
    }
  }
  self.directory = None
  match self.account_transfer() {
    Ok(_) =>
      @resources.settle_reservation(self.ledger, self.transfer).map_err(issue => {
        Resource(issue)
      })
    Err(issue) => Err(issue)
  }
}
