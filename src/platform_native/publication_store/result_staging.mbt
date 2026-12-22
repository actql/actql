///|
const RESULT_STAGING_NAMESPACE : String = @payload.PUBLICATION_RESULT_STAGING_NAMESPACE

///|
fn read_result_staging_record(
  key : String,
  row : @sqlite.NativeJournalValue,
) -> Result[
  @payload.PublicationResultStagingRecord,
  NativePublicationStoreIssue,
] {
  @payload.PublicationResultStagingRecord::decode(key, row.revision, row.body).map_err(_ => {
      StateCollision
    },
  )
}

///|
struct NativeStagedResult {
  store : Store
  record : @payload.PublicationResultStagingRecord
  writer : @filesystem.Writer
  output : @run_host.PublicationOutputExport?
  mut reserved_bytes : Int64
}

///|
fn Store::reserve_staging_allocation(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  generation : String,
  directory : String,
  reservation : String,
  record_stage : () -> Result[Unit, NativePublicationStoreIssue],
) -> Result[Unit, NativePublicationStoreIssue] {
  self.with_payload_admission_transaction(() => {
    let read = write.read_access()
    // The existing Store lock serializes allocation. A different owner can
    // never finance a new file with a previously admitted reservation.
    match load_record(read, generation) {
      Err(Database(@sqlite.NotFound)) => ()
      Err(issue) => return Err(issue)
      Ok(_) => return Err(RecoveryRequired)
    }
    match
      read.read_header(
        @payload.publication_payload_allocation_namespace(),
        generation,
      ) {
      Err(@sqlite.NotFound) => ()
      Err(issue) => return Err(Database(issue))
      Ok(_) => return Err(RecoveryRequired)
    }
    match
      write.reserve_capacity_in_transaction(
        "publication_payload",
        reservation,
        0L,
        1L,
        self.capacity_bytes,
        self.max_objects,
      ) {
      Ok(true) => ()
      Ok(false) => return Err(RecoveryRequired)
      Err(issue) => return Err(Database(issue))
    }
    record_stage().bind(_ => {
      record_allocation(write, self, generation, {
        name: directory,
        identity: None,
      })
    })
  })
}

///|
fn Store::record_staging_directory(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  generation : String,
  directory : String,
) -> Result[Unit, NativePublicationStoreIssue] {
  filesystem(self.root.create_directory(directory)).bind(identity => {
    let allocation = { name: directory, identity: Some(identity), }
    self.pending_allocations[generation] = allocation
    record_allocation(write, self, generation, allocation).map(_ => {
      ignore(self.pending_allocations.remove(generation))
    })
  })
}

///|
/// Admit one staging object before opening its private file. Grow its keyed
/// byte reservation only when an append would cross the reserved extent.
pub fn Store::begin_result_staging(
  self : Store,
  run : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  generation : String,
  index_key : String,
  max_bytes : Int64,
  output : @run_host.PublicationOutputExport,
) -> Result[NativeStagedResult, NativePublicationStoreIssue] {
  self.begin_staged_result(
    run,
    attempt,
    generation,
    index_key,
    max_bytes,
    output~,
  )
}

///|
fn Store::begin_staged_result(
  self : Store,
  run : @publication.PublicationContract,
  attempt : @publication.PublicationContract,
  generation : String,
  index_key : String,
  max_bytes : Int64,
  output? : @run_host.PublicationOutputExport,
) -> Result[NativeStagedResult, NativePublicationStoreIssue] {
  let run_cid = @publication.publication_contract_identity(run)
  guard self.uses_combined_publication() &&
    !self.closed &&
    !self.retiring &&
    @publication.publication_attempt_run_definition(attempt) == Some(run_cid) else {
    return Err(InvalidConfiguration)
  }
  guard @payload.PublicationResultStagingRecord::prepare(
      run_cid,
      @publication.publication_contract_identity(attempt),
      generation,
      index_key,
      Int64::min(max_bytes, self.capacity_bytes),
    )
    is Ok(record) else {
    return Err(InvalidConfiguration)
  }
  self
  .with_write(write => {
    let usage = match self.capacity_usage_in_scope(write.read_access()) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let available = self.capacity_bytes - usage.reserved_bytes
    if available < 1L {
      return Err(Database(@sqlite.CapacityExceeded))
    }
    self
    .reserve_staging_allocation(
      write,
      generation,
      record.directory(),
      record.reservation(),
      () => {
        put_publication_contract(write, run)
        .bind(_ => put_publication_contract(write, attempt))
        .bind(_ => mark_cancellable_save_allocated(write, run))
        .bind(_ => {
          database(
            write.insert(RESULT_STAGING_NAMESPACE, generation, record.encode()),
          ).map(_ => ())
        })
      },
    )
    .bind(_ => {
      self.record_staging_directory(write, generation, record.directory())
    })
    .bind(_ => filesystem(self.root.open_child(record.directory())))
    .bind(area => {
      filesystem(area.create_writer(ALLOCATION_FILE, record.max_bytes))
    })
    .map(writer => {
      observe(self, "result-stage-created")
      { store: self, record, writer, output, reserved_bytes: 0L, }
    })
  })
  .map(staged => {
    self.active_writers[staged.record.reservation()] = true
    staged
  })
}

///|
fn Store::grow_staging_reservation(
  self : Store,
  key : String,
  max_bytes : Int64,
  previous : Int64,
  needed : Int64,
) -> Result[Int64, NativePublicationStoreIssue] {
  self.with_write(write => {
    let next = Ref(previous)
    self
    .with_payload_admission_transaction(() => {
      let usage = match self.capacity_usage_in_scope(write.read_access()) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      guard usage.reserved_bytes >= previous else { return Err(StateCollision) }
      let available = self.capacity_bytes - (usage.reserved_bytes - previous)
      if needed > available {
        return Err(Database(@sqlite.CapacityExceeded))
      }
      let doubled = previous + Int64::min(previous, max_bytes - previous)
      next.val = Int64::min(available, Int64::max(needed, doubled))
      // Resize the exact original under the same transaction. A refusal
      // rolls back the release and leaves every other writer's claim intact.
      match
        self.database.release_capacity_in_transaction(
          "publication_payload", key, previous, 1L,
        ) {
        Ok(true) => ()
        Ok(false) => return Err(RecoveryRequired)
        Err(issue) => return Err(Database(issue))
      }
      match
        write.reserve_capacity_in_transaction(
          "publication_payload",
          key,
          next.val,
          1L,
          self.capacity_bytes,
          self.max_objects,
        ) {
        Ok(true) => Ok(())
        Ok(false) => Err(RecoveryRequired)
        Err(issue) => Err(Database(issue))
      }
    })
    .map(_ => next.val)
  })
}

///|
fn NativeStagedResult::append(
  self : Self,
  bytes : Bytes,
) -> Result[Unit, NativePublicationStoreIssue] {
  guard self.store.active_writers.contains(self.record.reservation()) else {
    return Err(Closed)
  }
  let previous = self.writer.written()
  let size = bytes.length().to_int64()
  if size > self.record.max_bytes - previous {
    // Keep the physical writer's existing per-Result size refusal.
    return filesystem(self.writer.append(bytes))
  }
  let needed = previous + size
  if needed > self.reserved_bytes {
    match
      self.store.grow_staging_reservation(
        self.record.reservation(),
        self.record.max_bytes,
        self.reserved_bytes,
        needed,
      ) {
      Ok(reserved) => self.reserved_bytes = reserved
      Err(issue) => return Err(issue)
    }
  }
  filesystem(self.writer.append(bytes)).map(_ => {
    observe(self.store, "result-stage-written")
  })
}

///|
/// Take the next canonical batch from this writer's original checked export.
/// Only accepted bytes advance the caller's cancellation cadence.
pub fn[Issue] NativeStagedResult::append_exported(
  self : Self,
  chunk_limit : () -> Int32,
  observed : (Int32) -> Result[Unit, Issue],
) -> Result[Result[Bool, Issue], NativePublicationStoreIssue] {
  guard self.output is Some(output) else { return Err(InvalidConfiguration) }
  guard output.take_mirrored_payload() is Some(bytes) else {
    return Ok(Ok(false))
  }
  let mut offset = 0
  while offset < bytes.length() {
    let count = Int32::min(bytes.length() - offset, chunk_limit())
    guard count > 0 else { return Err(InvalidConfiguration) }
    let chunk = if count == bytes.length() {
      bytes
    } else {
      bytes[offset:offset + count].to_owned()
    }
    if self.append(chunk) is Err(issue) {
      return Err(issue)
    }
    offset += count
    if observed(count) is Err(issue) {
      return Ok(Err(issue))
    }
  }
  Ok(Ok(true))
}

///|
fn NativeStagedResult::seal_staged_payload(
  self : Self,
  request : @payload.PublicationPayloadRequest,
  digest : String,
) -> Result[NativePublicationPayloadInfo, NativePublicationStoreIssue] {
  let record = self.record
  let bytes = @payload.publication_payload_request_max_bytes(request)
  guard record.matches_payload(request) &&
    allocation_name(request, 1L) == record.directory() &&
    @payload.PayloadDigest::admit(digest) is Some(_) &&
    bytes == self.writer.written() &&
    bytes <= self.reserved_bytes else {
    return Err(StateCollision)
  }
  let store = self.store
  let writer = match
    store.with_payload_writer(write => {
      store.begin_payload_in_scope(write, request, staged=self)
    }) {
    Ok(writer) => writer
    Err(issue) => return Err(issue)
  }
  ignore(store.active_writers.remove(record.reservation()))
  // Return the original Store operation before observing the Run journal.
  match
    store.with_write(write => {
      writer.seal_in_scope(write, physical_digest=digest)
    }) {
    Ok(info) if info.generation.size == bytes => Ok(info)
    Ok(_) => Err(StateCollision)
    Err(issue) =>
      match writer.cancel() {
        Ok(_) => Err(issue)
        Err(cleanup) => Err(OperationCleanup(Some(issue), cleanup))
      }
  }
}

///|
/// Seal the bytes accepted from this writer's original canonical export.
/// An unresolved publication acknowledgement still uses recovery verification.
pub fn NativeStagedResult::seal(
  self : Self,
  request : @payload.PublicationPayloadRequest,
  max_row_depth : Int32,
) -> Result[NativePublicationPayloadInfo, NativePublicationStoreIssue] {
  guard self.output is Some(output) &&
    output.staged_payload_digest(request, self.writer.written(), max_row_depth)
    is Ok(digest) else {
    return Err(StateCollision)
  }
  self
  .seal_staged_payload(request, digest)
  .map(info => {
    let record = self.record
    self.store.verified_result_staging[record.generation] = (
      record.attempt,
      false,
    )
    observe(self.store, "result-stage-sealed")
    info
  })
}

///|
fn result_staging_public_body(
  record : @payload.PublicationResultStagingRecord,
  index_cid : String,
  info : NativePublicationPayloadInfo,
) -> Bytes {
  record.encode_committed(
    index_cid,
    info.object_name,
    info.generation.size,
    info.physical_digest,
  )
}

///|
fn Store::confirm_result_staging_for_publication(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  bindings : Array[@publication.PublicationContract],
  run : String,
  attempt : String,
  index_key : String,
  index_cid : String,
) -> Result[Unit, NativePublicationStoreIssue] {
  let read = write.read_access()
  for binding in bindings {
    let facts = match
      @publication.project_durable_result_binding_read(binding) {
      Ok(value) => value
      Err(issue) => return Err(DeliveryIssuance(issue))
    }
    let key = facts.material_generation_cid
    let row = match
      read.read_with_body_limit(RESULT_STAGING_NAMESPACE, key, 1024L) {
      Ok(value) => value
      Err(@sqlite.NotFound) => continue
      Err(issue) => return Err(Database(issue))
    }
    let record = match read_result_staging_record(key, row) {
      Ok(record) => record
      Err(issue) => return Err(issue)
    }
    let info = match self.inspect_payload_in_scope(read, key) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    guard record.run == run &&
      record.attempt == attempt &&
      record.index_key == index_key &&
      info.publication_attempt_cid == attempt else {
      return Err(RecoveryRequired)
    }
    let body = result_staging_public_body(record, index_cid, info)
    match
      @payload.publication_result_staging_commit_needed(
        row.revision,
        row.body,
        body,
      ) {
      Ok(true) => ()
      Ok(false) => continue
      Err(_) => return Err(StateCollision)
    }
    match write.compare_exchange(RESULT_STAGING_NAMESPACE, key, 0L, body) {
      Ok(1L) => ()
      Ok(_) => return Err(StateCollision)
      Err(issue) => return Err(Database(issue))
    }
  }
  Ok(())
}

///|
fn Store::reclaim_staging_allocation(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  generation : String,
  name : String,
  files~ : Array[String] = [ALLOCATION_FILE],
) -> Result[@sqlite.NativeJournalValue?, NativePublicationStoreIssue] {
  if self.pending_allocations.get(generation) is Some(original) {
    match
      record_allocation(write, self, generation, original, cleanup_owned=true) {
      Ok(_) => ignore(self.pending_allocations.remove(generation))
      Err(issue) => return Err(issue)
    }
  }
  let read = write.read_access()
  let allocation = match
    read.read_with_body_limit(
      @payload.publication_payload_allocation_namespace(),
      generation,
      256L,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Database(issue))
  }
  // A writer can only have opened after the directory identity was recorded.
  // A name without that acknowledgement gives no authority over the directory.
  if allocation.body == allocation_body({ name, identity: None, }) {
    return match self.root.inspect_directory(name) {
      Ok(None) =>
        filesystem(self.root.sync_directory()).map(_ => Some(allocation))
      Ok(Some(_)) | Err(@filesystem.GenerationMismatch) => Ok(None)
      Err(issue) => Err(Filesystem(issue))
    }
  }
  let directory = match filesystem(self.root.inspect_directory(name)) {
    Ok(Some(identity)) => identity
    Ok(None) =>
      return filesystem(self.root.sync_directory()).map(_ => Some(allocation))
    Err(issue) => return Err(issue)
  }
  guard allocation.body == allocation_body({ name, identity: Some(directory), }) else {
    return Err(RecoveryRequired)
  }
  let area = match filesystem(self.root.open_child(name)) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  for filename in files {
    match filesystem(area.inspect_generation(filename)) {
      Ok(None) => ()
      Ok(Some(file)) =>
        if filesystem(area.reclaim_generation(filename, file)) is Err(issue) {
          return Err(issue)
        }
      Err(issue) => return Err(issue)
    }
  }
  match filesystem(self.root.remove_directory(name, directory)) {
    Ok(true) =>
      filesystem(self.root.sync_directory()).map(_ => Some(allocation))
    Ok(false) => Err(CleanupPending)
    Err(issue) => Err(issue)
  }
}

///|
fn Store::recover_result_staging_row(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  record : @payload.PublicationResultStagingRecord,
  row : @sqlite.NativeJournalValue,
) -> Result[Bool, NativePublicationStoreIssue] {
  let read = write.read_access()
  let publication = match
    self.read_combined_publication_head(read, record.index_key, {
      wire_bytes: self.max_record_bytes,
      nodes: 128,
      depth: 12,
    }) {
    Ok((head, _)) if head.attempt_cid() == record.attempt =>
      Some(head.index_cid())
    Ok(_) | Err(Database(@sqlite.NotFound)) => None
    Err(issue) => return Err(issue)
  }
  let retired_allocation = match publication {
    Some(index_cid) => {
      let info = match self.inspect_payload_in_scope(read, record.generation) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      guard info.publication_attempt_cid == record.attempt &&
        @payload.publication_result_staging_recovery_matches(
          row.revision,
          row.body,
          Some(() => result_staging_public_body(record, index_cid, info)),
        ) else {
        return Err(StateCollision)
      }
      if self.verified_result_staging.get(record.generation) !=
        Some((record.attempt, true)) {
        // COMMIT has already won here. Check the original recovery scope
        // throughout the read and retain the receipt if that scope is lost.
        let current = () => {
          require_store_open(self) is Ok(_) &&
          read.belongs_to(self.database) &&
          (
            self.operation_original is None ||
            (
              self.operation_original is Some(original) &&
              read.matches_original_store_operation(original) &&
              original.pending_scope() is Ok(true)
            )
          )
        }
        match self.verify_recovered_payload_digest_in_scope(info, current) {
          // The matched public row owns this file and its final reservation.
          // Its reader reports corruption independently of receipt retirement.
          Ok(_) | Err(DigestMismatch) => ()
          Err(issue) => return Err(issue)
        }
      }
      None
    }
    None => {
      // The receipt and public row share one Write. A receipt alone is a
      // collision, never evidence that this generation may be deleted.
      guard @payload.publication_result_staging_recovery_matches(
        row.revision,
        row.body,
        None,
      ) else {
        return Err(StateCollision)
      }
      let cleanup = match load_record(read, record.generation) {
        Ok(payload) => {
          guard record.matches_payload(
            @payload.publication_payload_record_request(payload),
          ) else {
            return Err(StateCollision)
          }
          reclaim_record(write, self, payload).map(_ => None)
        }
        Err(Database(@sqlite.NotFound)) =>
          self.reclaim_staging_allocation(
            write,
            record.generation,
            record.directory(),
          )
        Err(issue) => Err(issue)
      }
      match cleanup {
        Ok(allocation) => allocation
        Err(issue) => return Err(issue)
      }
    }
  }
  self
  .release_staging_records(
    read,
    record.generation,
    record.reservation(),
    record.max_bytes,
    row,
    retired_allocation,
  )
  .map(_ => {
    ignore(self.verified_result_staging.remove(record.generation))
    publication is None
  })
}

///|
fn Store::release_staging_records(
  self : Store,
  read : @sqlite.NativeStoreRead,
  generation : String,
  key : String,
  max_bytes : Int64,
  row : @sqlite.NativeJournalValue,
  retired_allocation : @sqlite.NativeJournalValue?,
) -> Result[Unit, NativePublicationStoreIssue] {
  self.with_payload_admission_transaction(() => {
    // Only an unpromoted stage whose private directory is durably absent
    // relinquishes its allocation row. Keep the exact row until this commit.
    if retired_allocation is Some(allocation) {
      match
        self.database.remove_exact(
          @payload.publication_payload_allocation_namespace(),
          generation,
          allocation.revision,
          allocation.body,
        ) {
        Ok(_) => ()
        Err(issue) => return Err(Database(issue))
      }
    }
    match read.read_capacity("publication_payload", key) {
      Ok(usage) if usage.reserved_objects == 1L &&
        usage.reserved_bytes <= max_bytes =>
        match
          self.database.release_capacity_in_transaction(
            "publication_payload",
            key,
            usage.reserved_bytes,
            1L,
          ) {
          Ok(true) => ()
          Ok(false) => return Err(RecoveryRequired)
          Err(issue) => return Err(Database(issue))
        }
      Ok(_) => return Err(StateCollision)
      Err(@sqlite.NotFound) => ()
      Err(issue) => return Err(Database(issue))
    }
    database(
      self.database.remove_exact(
        RESULT_STAGING_NAMESPACE,
        generation,
        row.revision,
        row.body,
      ),
    )
  })
}

///|
/// The same process may retire the receipt after its original COMMIT return.
/// A reopened Store has no acknowledgement and must re-read the durable file.
pub fn Store::note_result_publication_acknowledgement(
  self : Store,
  generations : Array[String],
  attempt : String,
) -> Unit {
  for generation in generations {
    if self.verified_result_staging.get(generation) == Some((attempt, false)) {
      self.verified_result_staging[generation] = (attempt, true)
    }
  }
}

///|
/// Every sealed generation already has a durable staging original for the
/// exact attempt. Closing may transfer those records, but never a still-live
/// allocation or a writer whose only cleanup information is in this Store.
pub fn Store::defer_unconfirmed_publication_cleanup(
  self : Store,
  generations : Array[String],
  attempt : String,
) -> Bool {
  guard self.uses_combined_publication() &&
    self.database.original_transaction_fenced() &&
    !self.closed &&
    !self.retiring &&
    self.payload_admission_failure is None &&
    self.pending_allocations.is_empty() &&
    self.pending_writers.is_empty() &&
    self.active_writers.is_empty() &&
    generations.all(generation => {
      self.verified_result_staging.get(generation) is Some((original, _)) &&
      original == attempt
    }) else {
    return false
  }
  self.deferred_publication_close = true
  true
}

///|
fn Store::recover_result_staging(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  run? : String,
  retain_other_seals~ : Bool = false,
) -> Result[Int32, NativePublicationStoreIssue] {
  let mut cursor = ""
  let mut reclaimed = 0
  while true {
    let row = match
      write.read_access().scan_after(RESULT_STAGING_NAMESPACE, cursor) {
      Ok(value) => value
      Err(@sqlite.NotFound) => break
      Err(issue) => return Err(Database(issue))
    }
    cursor = row.key
    let value : @sqlite.NativeJournalValue = {
      revision: row.revision,
      body: row.body,
    }
    if has_carrier_staging_prefix(value.body) {
      let record = match read_carrier_staging_record(row.key, value) {
        Ok(record) => record
        Err(issue) => return Err(issue)
      }
      if run is Some(run) && record.run != run {
        continue
      }
      match self.recover_carrier_staging(write, record, value) {
        Ok(_) => reclaimed += 1
        Err(issue) => return Err(issue)
      }
      continue
    }
    let record = match read_result_staging_record(row.key, value) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    if run is Some(run) && record.run != run {
      continue
    }
    if retain_other_seals && value.revision == 0L {
      match load_record(write.read_access(), record.generation) {
        Ok(payload) if @payload.publication_payload_record_state(payload) ==
          @payload.Sealed => continue
        Ok(_) | Err(Database(@sqlite.NotFound)) => ()
        Err(issue) => return Err(issue)
      }
    }
    match self.recover_result_staging_row(write, record, value) {
      Ok(true) => reclaimed += 1
      Ok(false) => ()
      Err(issue) => return Err(issue)
    }
  }
  Ok(reclaimed)
}

///|
pub fn NativeStagedResult::cancel(
  self : Self,
) -> Result[Unit, NativePublicationStoreIssue] {
  let store = self.store
  let key = self.record.reservation()
  store.with_write(
    write => {
      if store.pending_writers.contains(key) {
        return retry_pending_writer(write, store, key).map(_ => ())
      }
      if !self.writer.is_sealed() &&
        filesystem(self.writer.cancel()) is Err(issue) {
        ignore(
          store.retain_pending_writer_for_key(key, {
            physical: self.writer,
            staged: Some(self.record),
            stopped: false,
            reclaimed: false,
          }),
        )
        return Err(issue)
      }
      ignore(store.active_writers.remove(key))
      store.cancel_staged_result_in_scope(write, self.record).map(_ => ())
    },
    physical_cleanup=true,
    cleanup_work=true,
  )
}

///|
/// Lend the already retained writer of this Run and generation. Only the
/// original cleanup's successful Store return can acknowledge reclamation.
pub fn Store::pending_result_writer_return(
  self : Self,
  run : String,
  generation : String,
) -> (() -> Bool)? {
  for key, pending in self.pending_writers {
    if pending.staged is Some(record) &&
      record.run == run &&
      record.generation == generation {
      return Some(() => {
        if pending.reclaimed {
          // A different cleanup may have returned this exact writer.
          // Its original Store scope must also have returned.
          !self.operation_body_active && !self.operation_return_pending
        } else {
          self.with_write(
            write => {
              retry_pending_writer(write, self, key, original=Some(pending))
            },
            physical_cleanup=true,
            cleanup_work=true,
          )
          is Ok(true)
        }
      })
    }
  }
  None
}

///|
fn Store::cancel_staged_result_in_scope(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  record : @payload.PublicationResultStagingRecord,
) -> Result[Bool, NativePublicationStoreIssue] {
  match
    write
    .read_access()
    .read_with_body_limit(RESULT_STAGING_NAMESPACE, record.generation, 1024L) {
    Ok(row) => self.recover_result_staging_row(write, record, row)
    Err(@sqlite.NotFound) => Ok(false)
    Err(issue) => Err(Database(issue))
  }
}
