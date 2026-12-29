///|
let captured_content_namespace : String = @run_host.CLIENT_CAPTURED_CONTENT_NAMESPACE

///|
// Physical child custody of the EXISTING Store. Common keeps the original
// Run/keyed request/ContentRef. No separate Root, Ledger or permission exists.
struct CapturedContentCustody {
  store : Store
  original : CapturedPayloadOriginal
  holding : String
  key : String
  staging : String
  name : String
  wire : String
  digest : String
  bytes : Int64
  intent : Bytes
  retired_record : Bytes
  mut registered : Bool
  mut attempted : Bool
  mut intent_owned : Bool
  mut reservation_attempted : Bool
  mut committed : Bool
  mut verified : Bool
  mut closed : Bool
  mut generation : @filesystem.NativeFileGeneration?
  mut writer : @filesystem.Writer?
  mut failed_writer : @filesystem.NativeWriterOpenFailure?
  mut reader : @filesystem.Reader?
  mut failed_reader : @filesystem.NativeReaderOpenFailure?
}

///|
// Closed metadata purposes share the same Store file/capacity/cleanup owner.
// A raw lookup payload cannot supply ContentRef custody.
priv enum CapturedPayloadOriginal {
  Content(@publication.CapturedContentReference)
  Generated(@publication.GeneratedContentReference)
  SavedGenerated(@publication.StoredGeneratedContentReference)
  LookupRaw(LookupRawCustody)
}

///|
fn captured_content_record(
  holding : String,
  wire : String,
  state : @run_host.ClientCapturedContentCustodyState,
  max_bytes : Int32,
) -> Result[Bytes, NativePublicationStoreIssue] {
  match
    @run_host.client_captured_content_custody_body(
      holding, wire, state, max_bytes,
    ) {
    Some(body) => Ok(body)
    None => Err(InvalidConfiguration)
  }
}

///|
fn captured_content_mark(
  generation : @filesystem.NativeFileGeneration,
) -> (String, String, String) {
  (
    generation.device.to_string(),
    generation.inode.to_string(),
    generation.size.to_string(),
  )
}

///|
fn captured_content_generation(
  body : Bytes,
  holding : String,
  wire : String,
  max_bytes : Int32,
  raw? : LookupRawCustody,
) -> Result[@filesystem.NativeFileGeneration, NativePublicationStoreIssue] {
  let limit = match raw {
    None => captured_content_record_bound(wire, max_bytes)
    Some(lookup) => lookup.extent.record_bound(max_bytes)
  }
  guard limit is Some(bound) else { return Err(StateCollision) }
  match
    @run_host.read_client_captured_content_record(holding, 1L, body, bound) {
    Some(CapturedContentSealed(observed, device, inode, size)) => {
      let matches = match raw {
        None => observed == wire
        Some(lookup) => lookup.restore_descriptor(observed)
      }
      if matches {
        Ok({ device, inode, size, })
      } else {
        Err(StateCollision)
      }
    }
    _ => Err(StateCollision)
  }
}

///|
/// Pure preparation only. Retain the returned child and its constructor
/// backing in the SAME Source owner BEFORE persist/restore can acquire I/O.
/// Store quota is disk/object custody, never funding for these live controls.
pub fn Store::prepare_captured_content_custody(
  self : Store,
  original : @publication.CapturedContentReference,
  holding : String,
) -> Result[CapturedContentCustody, NativePublicationStoreIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  let (authority, _, digest, count) = @publication.captured_content_reference_storage(
    original,
  )
  guard authority == self.authority_cid && count >= 0 else {
    return Err(StateCollision)
  }
  let wire = @publication.captured_content_reference_wire(original)
  self.prepare_captured_payload_custody(
    Content(original),
    holding,
    wire,
    digest,
    count.to_int64(),
  )
}

///|
/// Keep the completed encoder's candidate and the admitted Run's holding on
/// the existing Content Store owner. The caller funds construction and keeps
/// the original current and publication policy checks through issuance.
pub fn Store::prepare_generated_content_custody(
  self : Store,
  original : @publication.GeneratedContentReference,
  holding : String,
) -> Result[CapturedContentCustody, NativePublicationStoreIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  let (authority, _, digest, count) = @publication.generated_content_reference_storage(
    original,
  )
  guard authority == self.authority_cid && count >= 0 else {
    return Err(StateCollision)
  }
  self.prepare_captured_payload_custody(
    Generated(original),
    holding,
    @publication.generated_content_reference_wire(original),
    digest,
    count.to_int64(),
  )
}

///|
/// Prepare only a read of the exact stored generated holding. Its canonical
/// reference was readmitted by Common from the original Run, with no encoder.
pub fn Store::prepare_saved_generated_content_custody(
  self : Store,
  original : @publication.StoredGeneratedContentReference,
  holding : String,
) -> Result[CapturedContentCustody, NativePublicationStoreIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  let (_, authority, _, digest, count) = @publication.stored_generated_content_reference_storage(
    original,
  )
  guard authority == self.authority_cid && count >= 0 else {
    return Err(StateCollision)
  }
  self.prepare_captured_payload_custody(
    SavedGenerated(original),
    holding,
    @publication.stored_generated_content_reference_wire(original),
    digest,
    count.to_int64(),
  )
}

///|
/// The authenticated Source caller supplies its original raw metadata and
/// private holding. Only persist/confirm on this SAME owner establish byte
/// custody; a kind, CID or Store quota is not Source permission or memory.
pub fn Store::prepare_lookup_raw_custody(
  self : Store,
  original : @publication.PublicationContract,
  holding : String,
  protection : NativeLookupRawProtection,
) -> Result[CapturedContentCustody, NativePublicationStoreIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  guard physical_equal(self, protection.store) &&
    @publication.lookup_raw_response_content(original) is Some((digest, count)) &&
    lookup_raw_extent(original, count) is Some(extent) else {
    return Err(StateCollision)
  }
  if extent.record_bound(self.max_record_bytes) is None {
    guard @publication.valid_contract_cid(holding) else {
      return Err(StateCollision)
    }
    return Err(Database(CapacityExceeded))
  }
  // Pending and retired records carry only the already public holding key.
  // The terminal gets the authenticated descriptor after the last file leaf.
  self.prepare_captured_payload_custody(
    LookupRaw({
      original,
      extent,
      protection: Some(protection),
      descriptor: None,
    }),
    holding,
    holding,
    digest,
    count,
  )
}

///|
fn Store::prepare_captured_payload_custody(
  self : Store,
  original : CapturedPayloadOriginal,
  holding : String,
  wire : String,
  digest : String,
  count : Int64,
) -> Result[CapturedContentCustody, NativePublicationStoreIssue] {
  let plan = match
    @run_host.prepare_client_captured_content_storage(
      holding,
      wire,
      self.max_record_bytes,
    ) {
    Ok(value) => value
    Err(CapturedContentHoldingInvalid) => return Err(StateCollision)
    Err(CapturedContentRecordEncoding) => return Err(InvalidConfiguration)
  }
  Ok({
    store: self,
    original,
    holding,
    key: plan.quota_key,
    staging: plan.staging_name,
    name: plan.file_name,
    wire,
    digest,
    bytes: count,
    intent: plan.pending,
    retired_record: plan.retired,
    registered: false,
    attempted: false,
    intent_owned: false,
    reservation_attempted: false,
    committed: false,
    verified: false,
    closed: false,
    generation: None,
    writer: None,
    failed_writer: None,
    reader: None,
    failed_reader: None,
  })
}

///|
fn CapturedContentCustody::register(
  self : Self,
) -> Result[Unit, NativePublicationStoreIssue] {
  if self.closed || self.attempted || self.store.closed || self.store.retiring {
    return Err(RecoveryRequired)
  }
  if self.store.active_writers.contains(self.key) {
    return Err(RecoveryRequired)
  }
  self.store.active_writers[self.key] = true
  self.registered = true
  self.attempted = true
  Ok(())
}

///|
/// Synchronous, fixed Native backing for one encoder already funded by its
/// original Run. It consumes only the bytes returned by that encoder.
struct NativeGeneratedContentOutput {
  backing : @publication.GeneratedContentBacking
}

///|
pub fn start_native_generated_content_output(
  encoder : @publication.ContentByteEncoder,
) -> Result[NativeGeneratedContentOutput, NativePublicationStoreIssue] {
  Ok({ backing: @publication.start_generated_content_backing(encoder), })
}

///|
/// The caller accounts for returned work before interpreting a failure. No
/// provisional strings or mutable array aliases leave this bounded port.
pub fn NativeGeneratedContentOutput::advance(
  self : Self,
  quantum : Int32,
) -> (Result[Bool, @publication.ContentSerializationIssue], Int32) {
  self.backing.advance(quantum)
}

///|
/// Captured Source and lookup bytes use the original whole-body entry point.
pub fn CapturedContentCustody::persist(
  self : Self,
  bytes : Bytes,
) -> Result[Unit, NativePublicationStoreIssue] {
  guard self.original is Content(_) || self.original is LookupRaw(_) else {
    return Err(RecoveryRequired)
  }
  self.persist_extent(bytes, bytes.length())
}

///|
pub fn CapturedContentCustody::matches_generated_selection(
  self : Self,
  store : Store,
  candidate : @publication.GeneratedContentReference,
  holding : String,
) -> Bool {
  self.original is Generated(selected) &&
  physical_equal(selected, candidate) &&
  physical_equal(self.store, store) &&
  self.holding == holding &&
  !self.closed
}

///|
/// Consume a checked generated byte extent from the same nominal encoder as
/// the candidate. Only this synchronous Store call borrows the backing.
pub fn CapturedContentCustody::persist_generated_output(
  self : Self,
  output : NativeGeneratedContentOutput,
) -> Result[Unit, NativePublicationStoreIssue] {
  self.persist_generated_backing(output.backing)
}

///|
pub fn CapturedContentCustody::persist_generated_backing(
  self : Self,
  backing : @publication.GeneratedContentBacking,
) -> Result[Unit, NativePublicationStoreIssue] {
  guard self.original is Generated(candidate) else {
    return Err(StateCollision)
  }
  backing
  .with_generated_bytes(candidate, (bytes, count) => {
    self.persist_extent(bytes, count)
  })
  .unwrap_or(Err(StateCollision))
}

///|
fn CapturedContentCustody::persist_extent(
  self : Self,
  bytes : Bytes,
  count : Int32,
) -> Result[Unit, NativePublicationStoreIssue] {
  guard count.to_int64() == self.bytes &&
    @sha.hex_prefix(bytes, count) is Some(digest) &&
    "sha256:" + digest == self.digest else {
    return Err(DigestMismatch)
  }
  match self.register() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  self.store.with_write(fn(store_write) {
    self.persist_in_scope(store_write, bytes, count)
  })
}

///|
fn CapturedContentCustody::persist_in_scope(
  self : Self,
  store_write : @sqlite.NativeStoreWrite,
  bytes : Bytes,
  count : Int32,
) -> Result[Unit, NativePublicationStoreIssue] {
  match
    store_write.insert(captured_content_namespace, self.holding, self.intent) {
    Ok(0L) => self.intent_owned = true
    Ok(_) => return Err(StateCollision)
    Err(@sqlite.Collision) => {
      // A fresh Source capture can have the same ContentRef as an earlier
      // capture in this Run. Require the exact sealed record and quota before
      // opening its bytes in confirm. Never write or reserve them a second
      // time, or reuse an unresolved record or raw-response attempt.
      guard self.original is Content(_) else { return Err(RecoveryRequired) }
      return match self.confirm_record_in_scope(store_write.read_access()) {
        Err(StateCollision) => Err(RecoveryRequired)
        result => result
      }
    }
    Err(issue) => return Err(Database(issue))
  }
  self.reservation_attempted = true
  (match
    database(
      store_write.reserve_capacity(
        "publication_payload",
        self.key,
        self.bytes,
        1L,
        self.store.capacity_bytes,
        self.store.max_objects,
      ),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  })
  |> ignore
  match self.store.root.create_writer_with_custody(self.staging, self.bytes) {
    Ok(writer) => self.writer = Some(writer)
    Err(failure) => {
      self.failed_writer = Some(failure)
      return Err(Filesystem(failure.issue()))
    }
  }
  let writer = self.writer.unwrap()
  let wire = match self.original {
    LookupRaw(raw) => {
      guard raw.extent.record_bound(
          self.store.max_record_bytes,
          owner=writer.ownership(),
        )
        is Some(_) else {
        return Err(Database(CapacityExceeded))
      }
      match raw.write(writer, bytes) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
    }
    _ =>
      match filesystem(writer.append(bytes, length=count)) {
        Ok(_) => self.wire
        Err(issue) => return Err(issue)
      }
  }
  let generation = match filesystem(writer.seal(self.name)) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  self.generation = Some(generation)
  if generation.size != self.bytes {
    return Err(DigestMismatch)
  }
  let terminal = match
    captured_content_record(
      self.holding,
      wire,
      SealedContent(captured_content_mark(generation)),
      self.store.max_record_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  // The successful original CAS establishes this terminal once. Only an
  // ambiguous failure or saved restore needs the checked record readback.
  let committed = allocation_prepare(self.store, "captured-content-terminal", fn() {
    database(
      store_write.compare_exchange(
        captured_content_namespace,
        self.holding,
        0L,
        terminal,
      ),
    )
  })
  match committed {
    Ok(1L) => self.committed = true
    Ok(_) => return Err(StateCollision)
    Err(issue) => return Err(issue)
  }
  match
    allocation_prepare(self.store, "captured-content-terminal-return", fn() {
      // The successful seal has closed the descriptor and synced the final
      // name and staging unlink. The terminal CAS changes only SQLite.
      // Recheck custody without syncing the unchanged parent again.
      match filesystem(self.store.root.inspect_generation(self.name)) {
        Ok(Some(found)) if found == generation => Ok(())
        Ok(_) => Err(StateCollision)
        Err(issue) => Err(issue)
      }
    }) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  self.writer = None
  Ok(())
}

///|
fn CapturedContentCustody::confirm_record_in_scope(
  self : Self,
  store_read : @sqlite.NativeStoreRead,
) -> Result[Unit, NativePublicationStoreIssue] {
  let stored = match
    database(store_read.read(captured_content_namespace, self.holding)) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if stored.revision != 1L {
    return Err(RecoveryRequired)
  }
  let generation = match
    captured_content_generation(
      stored.body,
      self.holding,
      self.wire,
      self.store.max_record_bytes,
      raw?=match self.original {
        LookupRaw(raw) => Some(raw)
        _ => None
      },
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if generation.size != self.bytes {
    return Err(StateCollision)
  }
  if self.generation is Some(original) && original != generation {
    return Err(StateCollision)
  }
  let quota = match store_read.read_capacity("publication_payload", self.key) {
    Ok(value) => value
    Err(issue) => return Err(Database(issue))
  }
  if quota.reserved_bytes != self.bytes || quota.reserved_objects != 1L {
    return Err(RecoveryRequired)
  }
  self.generation = Some(generation)
  self.committed = true
  Ok(())
}

///|
/// Restore only this same Common-admitted saved candidate/holding. No provider
/// access, request, expiry renewal, writer or second physical holding exists.
pub fn CapturedContentCustody::restore(
  self : Self,
) -> Result[Unit, NativePublicationStoreIssue] {
  match self.register() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  self.store.with_read(fn(store_read) {
    self.confirm_record_in_scope(store_read)
  })
}

///|
/// Verify the actual retained object before ReferenceIssuer can use it. The
/// caller backs the selected bounded read window before entering this method.
pub fn CapturedContentCustody::confirm(
  self : Self,
  chunk_bytes : Int32,
) -> Result[Unit, NativePublicationStoreIssue] {
  guard !self.verified else { return Err(RecoveryRequired) }
  self.verify_original_bytes(chunk_bytes, () => true, None)
}

///|
/// Lend the admitted Content to an approved attempt's staging writer only.
/// The caller must wait for this validation and Reader return before publish.
pub fn CapturedContentCustody::stage_effect_content(
  self : Self,
  original : NativeEffectContentOriginal,
  reference : @admitted.ReferenceValue,
  chunk_bytes : Int32,
  current : () -> Bool,
  stage : (Bytes) -> Result[Unit, @filesystem.NativeFilesystemIssue],
) -> Result[Unit, NativePublicationStoreIssue] {
  let retained = match original {
    Captured(candidate) => self.matches_confirmed(candidate)
    Generated(candidate) => self.matches_generated_confirmed(candidate)
    SavedGenerated(candidate) =>
      self.matches_saved_generated_confirmed(candidate)
  }
  guard retained &&
    @admitted.reference_wire(reference) == self.wire &&
    @admitted.reference_available(reference) &&
    current() else {
    return Err(RecoveryRequired)
  }
  self
  .verify_original_bytes(chunk_bytes, current, Some(stage))
  .bind(_ => {
    if current() && @admitted.reference_available(reference) {
      Ok(())
    } else {
      Err(RecoveryRequired)
    }
  })
}

///|
fn CapturedContentCustody::verify_original_bytes(
  self : Self,
  chunk_bytes : Int32,
  current : () -> Bool,
  stage : ((Bytes) -> Result[Unit, @filesystem.NativeFilesystemIssue])?,
) -> Result[Unit, NativePublicationStoreIssue] {
  if self.closed ||
    !self.committed ||
    chunk_bytes <= 0 ||
    self.reader is Some(_) ||
    self.failed_reader is Some(_) {
    return Err(RecoveryRequired)
  }
  match stage {
    None =>
      self.store.with_read(_ => {
        self
        .open_original_verification_reader()
        .bind(reader => {
          self.verify_open_original_bytes(reader, chunk_bytes, current, None)
        })
      })
    Some(_) =>
      // Confirm and open the same generation while the Store owns its Read.
      // Account and dispatch checks need the returned Journal route. The
      // registered file descriptor remains with this custody until it closes.
      self.store
      .with_read(store_read => {
        self
        .confirm_record_in_scope(store_read)
        .bind(_ => self.open_original_verification_reader())
      })
      .bind(reader => {
        self.verify_open_original_bytes(reader, chunk_bytes, current, stage)
      })
  }
}

///|
fn CapturedContentCustody::open_original_verification_reader(
  self : Self,
) -> Result[@filesystem.Reader, NativePublicationStoreIssue] {
  guard self.generation is Some(generation) else {
    return Err(RecoveryRequired)
  }
  match self.store.root.open_reader_with_custody(self.name, generation) {
    Ok(reader) => {
      self.reader = Some(reader)
      Ok(reader)
    }
    Err(failure) => {
      self.failed_reader = Some(failure)
      Err(Filesystem(failure.issue()))
    }
  }
}

///|
fn CapturedContentCustody::verify_open_original_bytes(
  self : Self,
  reader : @filesystem.Reader,
  chunk_bytes : Int32,
  current : () -> Bool,
  stage : ((Bytes) -> Result[Unit, @filesystem.NativeFilesystemIssue])?,
) -> Result[Unit, NativePublicationStoreIssue] {
  guard current() else { return Err(RecoveryRequired) }
  let hash = @sha.hasher()
  let received = match self.original {
    LookupRaw(raw) =>
      match raw.read_digest(reader, chunk_bytes, hash) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
    _ => {
      let mut received = 0L
      while true {
        guard current() else { return Err(RecoveryRequired) }
        let chunk = match filesystem(reader.next(chunk_bytes)) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        received += chunk.bytes.length().to_int64()
        if received > self.bytes {
          return Err(DigestMismatch)
        }
        @sha.update(hash, chunk.bytes) catch {
          _ => return Err(DigestMismatch)
        }
        if stage is Some(append) && !chunk.bytes.is_empty() {
          guard current() else { return Err(RecoveryRequired) }
          if filesystem(append(chunk.bytes)) is Err(issue) {
            return Err(issue)
          }
        }
        if chunk.eof {
          break
        }
      }
      received
    }
  }
  match filesystem(reader.finish()) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let digest = ("sha256:" + @sha.finish_hex(hash)) catch {
    _ => return Err(DigestMismatch)
  }
  if received != self.bytes || digest != self.digest {
    return Err(DigestMismatch)
  }
  match filesystem(reader.close()) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  self.reader = None
  self.verified = true
  Ok(())
}

///|
fn CapturedContentCustody::confirmed_bytes_current(self : Self) -> Bool {
  self.verified &&
  self.committed &&
  !self.store.closed &&
  !self.store.retiring &&
  self.reader is None &&
  self.failed_reader is None
}

///|
/// Callback-free custody correspondence. The Source still checks its original
/// current/Account/Run before issuance.
pub fn CapturedContentCustody::matches_confirmed(
  self : Self,
  original : @publication.CapturedContentReference,
) -> Bool {
  self.original is Content(retained) &&
  physical_equal(retained, original) &&
  self.confirmed_bytes_current()
}

///|
/// A physical receipt belongs to the exact generated candidate it verified.
/// Current scope and policy still belong to the original Content issuer.
pub fn CapturedContentCustody::matches_generated_confirmed(
  self : Self,
  original : @publication.GeneratedContentReference,
) -> Bool {
  self.original is Generated(retained) &&
  physical_equal(retained, original) &&
  self.confirmed_bytes_current()
}

///|
/// Reverification of saved bytes supplies only this stored candidate's
/// physical observation. The original issuer still checks live read access.
pub fn CapturedContentCustody::matches_saved_generated_confirmed(
  self : Self,
  original : @publication.StoredGeneratedContentReference,
) -> Bool {
  self.original is SavedGenerated(retained) &&
  physical_equal(retained, original) &&
  self.confirmed_bytes_current()
}

///|
/// Pure original-purpose correspondence after actual byte verification.
/// This cannot authorize another Source call or create a ContentRef.
pub fn CapturedContentCustody::matches_lookup_raw_confirmed(
  self : Self,
  original : @publication.PublicationContract,
) -> Bool {
  self.original is LookupRaw(retained) &&
  physical_equal(retained.original, original) &&
  self.confirmed_bytes_current()
}

///|
/// Keep committed bytes for their original durable holding. Partial bytes are
/// removed only by their acquired Writer; absence or a filename is never ACK.
pub fn CapturedContentCustody::retry_cleanup(
  self : Self,
) -> Result[Bool, NativePublicationStoreIssue] {
  self.retire_generated_or_close(discard=false)
}

///|
/// The command has returned its original Journal Read. A confirmed publication
/// only retires its own child through the same Store's final cleanup route.
pub fn CapturedContentCustody::finish_published_generated(
  self : Self,
) -> Result[Bool, NativePublicationStoreIssue] {
  guard self.original is Generated(_) && self.committed else {
    return Err(StateCollision)
  }
  self.retire_generated_or_close(discard=false, final_close=true)
}

///|
/// The command calls this only after proving its publication was never
/// entered. A sealed private holding then has no public Result borrower.
/// Before a deferred stop, only the exact live Store operation may retire
/// its confirmed generation without switching the parent to final cleanup.
pub fn CapturedContentCustody::abandon_unpublished_generated(
  self : Self,
  before_stop? : @sqlite.NativeStoreOperationOriginal,
) -> Result[Bool, NativePublicationStoreIssue] {
  guard self.original is Generated(_) else { return Err(StateCollision) }
  if before_stop is Some(original) {
    guard self.registered &&
      self.confirmed_bytes_current() &&
      self.store.matches_original_operation(original) else {
      return Err(StateCollision)
    }
  }
  self.retire_generated_or_close(discard=true, final_close=before_stop is None)
}

///|
fn CapturedContentCustody::retire_generated_or_close(
  self : Self,
  discard~ : Bool,
  final_close~ : Bool = false,
) -> Result[Bool, NativePublicationStoreIssue] {
  if self.closed {
    return Ok(true)
  }
  self.store.with_write(
    fn(store_write) {
      if self.failed_reader is Some(failure) {
        match filesystem(failure.retry_cleanup()) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        self.failed_reader = None
      }
      if self.reader is Some(reader) {
        match filesystem(reader.close()) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        self.reader = None
      }
      if self.intent_owned && !self.committed {
        let row = match
          database(
            store_write
            .read_access()
            .read(captured_content_namespace, self.holding),
          ) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        if row.revision == 1L && row.body != self.retired_record {
          // A CAS may have committed despite its returned error. Read the exact
          // terminal before deciding whether this original Writer may cancel.
          match self.confirm_record_in_scope(store_write.read_access()) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
        } else if row.revision != 0L && row.body != self.retired_record {
          return Err(StateCollision)
        }
      }
      if self.failed_writer is Some(failure) {
        match filesystem(failure.retry_cleanup()) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        self.failed_writer = None
      }
      if self.writer is Some(writer) {
        if self.committed {
          match filesystem(writer.close_retaining_files()) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
        } else {
          match filesystem(writer.cancel()) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
        }
        self.writer = None
      }
      if self.intent_owned && !self.committed {
        if self.reservation_attempted {
          // This exact original reservation is idempotent after release. No
          // runtime work, attempt or Source byte consumption is refunded.
          (match
            database(
              store_write.release_capacity(
                "publication_payload",
                self.key,
                self.bytes,
                1L,
              ),
            ) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          })
          |> ignore
        }
        match
          store_write.compare_exchange(
            captured_content_namespace,
            self.holding,
            0L,
            self.retired_record,
          ) {
          Ok(1L) => ()
          Err(@sqlite.Collision) => {
            let row = match
              database(
                store_write
                .read_access()
                .read(captured_content_namespace, self.holding),
              ) {
              Ok(value) => value
              Err(issue) => return Err(issue)
            }
            if row.body != self.retired_record || row.revision != 1L {
              return Err(StateCollision)
            }
          }
          Ok(_) => return Err(StateCollision)
          Err(issue) => return Err(Database(issue))
        }
      }
      if discard && self.committed {
        match self.reclaim_generated_in_scope(store_write) {
          Ok(_) => ()
          Err(issue) => return Err(issue)
        }
      }
      if self.registered {
        self.store.active_writers.remove(self.key) |> ignore
        self.registered = false
      }
      if self.original is LookupRaw(raw) {
        raw.protection = None
        raw.descriptor = None
      }
      self.closed = true
      Ok(true)
    },
    cleanup_work=true,
    final_close~,
  )
}

///|
/// Record the exact sealed generation before removing its file. Unknown
/// replies must observe the same row and inode before proceeding; a replaced
/// name is never removed. The original owner retains pending cleanup.
fn CapturedContentCustody::reclaim_generated_in_scope(
  self : Self,
  store_write : @sqlite.NativeStoreWrite,
) -> Result[Unit, NativePublicationStoreIssue] {
  guard self.original is Generated(_) &&
    self.intent_owned &&
    self.generation is Some(generation) else {
    return Err(StateCollision)
  }
  self.verified = false
  let row = match
    database(
      store_write.read_access().read(captured_content_namespace, self.holding),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if row.revision == 3L && row.body == self.retired_record {
    return Ok(())
  }
  if row.revision == 1L {
    guard captured_content_record(
        self.holding,
        self.wire,
        SealedContent(captured_content_mark(generation)),
        self.store.max_record_bytes,
      )
      is Ok(expected) &&
      expected == row.body else {
      return Err(StateCollision)
    }
  } else if row.revision != 2L {
    return Err(StateCollision)
  }
  // Compare against one canonical state at a time. Do not retain both
  // encoded records across the SQLite mutation.
  guard captured_content_record(
      self.holding,
      self.wire,
      RetiringContent(captured_content_mark(generation)),
      self.store.max_record_bytes,
    )
    is Ok(retiring) else {
    return Err(StateCollision)
  }
  if row.revision == 1L {
    match
      database(
        store_write.compare_exchange(
          captured_content_namespace,
          self.holding,
          1L,
          retiring,
        ),
      ) {
      Ok(2L) => ()
      Ok(_) => return Err(StateCollision)
      Err(issue) => return Err(issue)
    }
  } else if row.body != retiring {
    return Err(StateCollision)
  }
  match filesystem(self.store.root.reclaim_generation(self.name, generation)) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match
    database(
      store_write.release_capacity(
        "publication_payload",
        self.key,
        self.bytes,
        1L,
      ),
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  match
    database(
      store_write.compare_exchange(
        captured_content_namespace,
        self.holding,
        2L,
        self.retired_record,
      ),
    ) {
    Ok(3L) => Ok(())
    Ok(_) => Err(StateCollision)
    Err(issue) => Err(issue)
  }
}

///|
// Existing Store retirement may keep verified durable bytes, but must never
// silently discharge an unresolved captured-content allocation after restart.
// Only its retained original Writer can cancel a partial file. This scan
// creates neither a cleanup capability nor a new read of Source data.
fn recover_captured_content_records(
  store_write : @sqlite.NativeStoreWrite,
  store : Store,
) -> Result[Int32, NativePublicationStoreIssue] {
  let mut cursor = ""
  let mut retained = 0
  while true {
    let row = match
      store_write.read_access().scan_after(captured_content_namespace, cursor) {
      Ok(value) => value
      Err(@sqlite.NotFound) => break
      Err(issue) => return Err(Database(issue))
    }
    cursor = row.key
    match
      @run_host.read_client_captured_content_record(
        row.key,
        row.revision,
        row.body,
        store.max_record_bytes,
      ) {
      Some(CapturedContentSealed(_, _, _, _)) => retained += 1
      Some(CapturedContentRetired) => ()
      Some(CapturedContentCleanupPending) => return Err(CleanupPending)
      None => return Err(StateCollision)
    }
  }
  Ok(retained)
}
