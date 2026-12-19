///|
const CARRIER_STAGE_TAG : String = "carrier|"

///|
const CARRIER_STAGE_OCCURRENCE : String = "graph"

///|
/// Private names in an allocation owned by one original Run and checked task.
/// The snapshot has no public Result index or publication receipt.
priv struct CarrierStagingRecord {
  run : String
  task : Int32
  generation : String
  max_bytes : Int64
}

///|
fn CarrierStagingRecord::prepare(
  run : String,
  task : Int32,
  max_bytes : Int64,
) -> Result[Self, NativePublicationStoreIssue] {
  guard @payload.PayloadDigest::admit(run) is Some(_) &&
    task >= 0 &&
    max_bytes > 0L else {
    return Err(InvalidConfiguration)
  }
  let identity = CARRIER_STAGE_TAG + run + "|" + task.to_string()
  let generation = "sha256:" + @sha.hex(@utf8.encode(identity))
  Ok({ run, task, generation, max_bytes, })
}

///|
fn CarrierStagingRecord::directory(self : Self) -> String {
  "alloc-" + self.generation[7:].to_owned() + "-1"
}

///|
fn CarrierStagingRecord::reservation(self : Self) -> String {
  "stage-" + self.generation[7:].to_owned()
}

///|
fn CarrierStagingRecord::encode(self : Self) -> Bytes {
  @utf8.encode(
    CARRIER_STAGE_TAG +
    self.run +
    "|" +
    self.task.to_string() +
    "|" +
    self.max_bytes.to_string(),
  )
}

///|
fn has_carrier_staging_prefix(body : Bytes) -> Bool {
  body.has_prefix(b"carrier|"[:])
}

///|
fn read_carrier_staging_record(
  generation : String,
  row : @sqlite.NativeJournalValue,
) -> Result[CarrierStagingRecord, NativePublicationStoreIssue] {
  // Marker, one SHA-256 CID, two separators and the longest decimal extents.
  guard row.revision == 0L && row.body.length() <= 8 + 71 + 2 + 10 + 19 else {
    return Err(StateCollision)
  }
  let fields = @utf8.decode_lossy(row.body).split("|").collect()
  guard fields.length() == 4 &&
    @scalar.read_decimal_int64(fields[2].to_owned()) is Ok(task) &&
    task >= 0L &&
    task <= 2147483647L &&
    @scalar.read_decimal_int64(fields[3].to_owned()) is Ok(maximum) &&
    CarrierStagingRecord::prepare(fields[1].to_owned(), task.to_int(), maximum)
    is Ok(record) &&
    record.generation == generation &&
    record.encode() == row.body else {
    return Err(StateCollision)
  }
  Ok(record)
}

///|
fn Store::recover_carrier_staging(
  self : Store,
  write : @sqlite.NativeStoreWrite,
  record : CarrierStagingRecord,
  row : @sqlite.NativeJournalValue,
) -> Result[Unit, NativePublicationStoreIssue] {
  let recovered = match
    self.reclaim_staging_allocation(
      write,
      record.generation,
      record.directory(),
      files=[
        "stage-" + CARRIER_STAGE_OCCURRENCE,
        "output-" + CARRIER_STAGE_OCCURRENCE,
      ],
    ) {
    Ok(Some(allocation)) => allocation
    Ok(None) => return Err(CleanupPending)
    Err(issue) => return Err(issue)
  }
  self.release_staging_records(
    write.read_access(),
    record.generation,
    record.reservation(),
    record.max_bytes,
    row,
    Some(recovered),
  )
}

///|
priv enum CarrierStagingPhase {
  Unopened
  Pending
  Writing
  Sealed
  Released
}

///|
/// The existing Store owns reservation and recovery. The same retained file
/// owns physical write, verified read and return within that allocation.
struct NativeCarrierSnapshotStage {
  store : Store
  run : @publication.PublicationContract
  record : CarrierStagingRecord
  mut phase : CarrierStagingPhase
  mut admitted : Bool
  mut area : @filesystem.Root?
  mut failed_area : @filesystem.NativeRootOpenFailure?
  mut file : @retained_file.NativeRetainedTaskFile?
  mut failed_file : @filesystem.NativeWriterOpenFailure?
  mut written : Int64
  mut reserved : Int64
}

///|
/// The caller keeps this owner before starting I/O. A failed open can have
/// acquired the original child Root or Writer and still needs retirement.
pub fn Store::prepare_carrier_snapshot_stage(
  self : Store,
  run : @publication.PublicationContract,
  task : Int32,
  maximum : Int32,
) -> Result[NativeCarrierSnapshotStage, NativePublicationStoreIssue] {
  guard self.uses_combined_publication() &&
    !self.closed &&
    !self.retiring &&
    @publication.run_definition_run_id(run) is Ok(_) else {
    return Err(InvalidConfiguration)
  }
  CarrierStagingRecord::prepare(
    @publication.publication_contract_identity(run),
    task,
    Int64::min(maximum.to_int64(), self.capacity_bytes),
  ).map(record => {
    store: self,
    run,
    record,
    phase: Unopened,
    admitted: false,
    area: None,
    failed_area: None,
    file: None,
    failed_file: None,
    written: 0L,
    reserved: 0L,
  })
}

///|
pub fn NativeCarrierSnapshotStage::open(
  self : Self,
) -> Result[Unit, NativePublicationStoreIssue] {
  guard self.phase is Unopened else { return Err(Closed) }
  self.phase = Pending
  let store = self.store
  let record = self.record
  store
  .with_write(write => {
    store
    .reserve_staging_allocation(
      write,
      record.generation,
      record.directory(),
      record.reservation(),
      () => {
        put_publication_contract(write, self.run).bind(_ => {
          database(
            write.insert(
              RESULT_STAGING_NAMESPACE,
              record.generation,
              record.encode(),
            ),
          ).map(_ => ())
        })
      },
    )
    .bind(_ => {
      self.admitted = true
      store.active_writers[record.reservation()] = true
      store.record_staging_directory(
        write,
        record.generation,
        record.directory(),
      )
    })
    .bind(_ => {
      match store.root.open_child_with_custody(record.directory()) {
        Ok(area) => {
          self.area = Some(area)
          match
            @retained_file.begin_native_retained_task_file_in_root(
              area,
              CARRIER_STAGE_OCCURRENCE,
              record.max_bytes,
            ) {
            Ok(file) => {
              self.file = Some(file)
              Ok(())
            }
            Err(WriterOpening(failure)) => {
              self.failed_file = Some(failure)
              Err(Filesystem(failure.issue()))
            }
            Err(InvalidMaximum) => Err(InvalidConfiguration)
          }
        }
        Err(failure) => {
          self.failed_area = Some(failure)
          Err(Filesystem(failure.issue()))
        }
      }
    })
  })
  .map(_ => self.phase = Writing)
}

///|
fn carrier_file_issue(
  issue : @retained_file.NativeRetainedTaskFileIssue,
) -> NativePublicationStoreIssue {
  match issue {
    Filesystem(issue) => Filesystem(issue)
    ContentMismatch | Hash(_) => DigestMismatch
    InvalidLimit => InvalidConfiguration
    InvalidState => StateCollision
  }
}

///|
pub fn NativeCarrierSnapshotStage::append(
  self : Self,
  bytes : Bytes,
) -> Result[Unit, NativePublicationStoreIssue] {
  guard self.phase is Writing && self.file is Some(file) else {
    return Err(Closed)
  }
  let extent = bytes.length().to_int64()
  if extent > self.record.max_bytes - self.written {
    return Err(Database(@sqlite.CapacityExceeded))
  }
  let needed = self.written + extent
  if needed > self.reserved {
    match
      self.store.grow_staging_reservation(
        self.record.reservation(),
        self.record.max_bytes,
        self.reserved,
        needed,
      ) {
      Ok(reserved) => self.reserved = reserved
      Err(Database(@sqlite.CapacityExceeded)) =>
        return Err(Database(@sqlite.CapacityExceeded))
      Err(issue) => {
        self.phase = Pending
        return Err(issue)
      }
    }
  }
  match file.append_bytes(bytes) {
    Ok(_) => {
      self.written = needed
      Ok(())
    }
    Err(issue) => {
      self.phase = Pending
      Err(carrier_file_issue(issue))
    }
  }
}

///|
pub fn NativeCarrierSnapshotStage::seal(
  self : Self,
  cid : String,
  bytes : Int32,
) -> Result[Unit, NativePublicationStoreIssue] {
  guard self.phase is Writing && self.file is Some(file) else {
    return Err(Closed)
  }
  self.phase = Pending
  file
  .seal(cid, bytes)
  .map_err(carrier_file_issue)
  .map(_ => self.phase = Sealed)
}

///|
pub fn NativeCarrierSnapshotStage::available(self : Self) -> Bool {
  self.phase is Sealed && self.file is Some(file) && file.available()
}

///|
pub fn NativeCarrierSnapshotStage::open_reader(
  self : Self,
) -> Result[
  @retained_file.NativeRetainedTaskReader,
  NativePublicationStoreIssue,
] {
  guard self.phase is Sealed && self.file is Some(file) else {
    return Err(Closed)
  }
  file.open_reader().map_err(carrier_file_issue)
}

///|
pub fn NativeCarrierSnapshotStage::release_confirmed(self : Self) -> Bool {
  self.phase is Released
}

///|
fn NativeCarrierSnapshotStage::return_physical(
  self : Self,
) -> Result[Unit, NativePublicationStoreIssue] {
  if self.failed_area is Some(failure) {
    if filesystem(failure.retry_cleanup()) is Err(issue) {
      return Err(issue)
    }
    self.failed_area = None
  }
  if self.failed_file is Some(failure) {
    if filesystem(failure.retry_cleanup()) is Err(issue) {
      return Err(issue)
    }
    self.failed_file = None
  }
  if self.file is Some(file) {
    file.stop_use()
    if file
      .reclaim_readers()
      .bind(_ => file.release())
      .map_err(carrier_file_issue)
      is Err(issue) {
      return Err(issue)
    }
    self.file = None
  }
  if self.area is Some(area) {
    if filesystem(area.close()) is Err(issue) {
      return Err(issue)
    }
    self.area = None
  }
  Ok(())
}

///|
pub fn NativeCarrierSnapshotStage::release(
  self : Self,
) -> Result[Unit, NativePublicationStoreIssue] {
  if self.phase is Unopened || self.phase is Released {
    self.phase = Released
    return Ok(())
  }
  self.phase = Pending
  let store = self.store
  let record = self.record
  if !self.admitted {
    // The Store holds any unresolved admission transaction. An unconfirmed
    // reservation cannot authorize this owner to unlink an existing stage.
    if store.payload_admission_failure is Some(_) {
      return Err(CleanupPending)
    }
    self.phase = Released
    return Ok(())
  }
  store
  .with_write(
    write => {
      self
      .return_physical()
      .bind(_ => {
        match
          write.read_access().read(RESULT_STAGING_NAMESPACE, record.generation) {
          Ok(row) if row.revision == 0L && row.body == record.encode() =>
            store.recover_carrier_staging(write, record, row)
          Ok(_) => Err(StateCollision)
          Err(@sqlite.NotFound) => Ok(())
          Err(issue) => Err(Database(issue))
        }
      })
    },
    cleanup_work=true,
    physical_cleanup=true,
  )
  .map(_ => {
    ignore(store.active_writers.remove(record.reservation()))
    self.phase = Released
  })
}
