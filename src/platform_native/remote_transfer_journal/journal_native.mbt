///|
struct NativeRemoteTransferJournalOpenFailure {
  original_issue : NativeRemoteTransferJournalIssue
  mut database : @sqlite.NativeSqliteOpenFailure?
}

///|
pub fn NativeRemoteTransferJournalOpenFailure::issue(
  self : NativeRemoteTransferJournalOpenFailure,
) -> NativeRemoteTransferJournalIssue {
  self.original_issue
}

///|
pub fn NativeRemoteTransferJournalOpenFailure::retry_cleanup(
  self : NativeRemoteTransferJournalOpenFailure,
) -> Result[Unit, NativeRemoteTransferJournalIssue] {
  guard self.database is Some(original) else { return Ok(()) }
  match original.retry_cleanup() {
    Ok(_) => {
      self.database = None
      Ok(())
    }
    Err(issue) => Err(Physical(issue))
  }
}

///|
struct Journal {
  database : @sqlite.Database
  max_chunks : Int32
  max_manifest_bytes : Int32
  max_referenced_bytes : Int64
  max_destination_readers : Int64
  mut closed : Bool
  mut retiring : Bool
  mut destination_record_admission : DestinationRecordAdmission?
}

///|
fn[T] Journal::abort_write(
  self : Journal,
  result : Result[T, NativeRemoteTransferJournalIssue],
) -> Result[T, NativeRemoteTransferJournalIssue] {
  match self.database.rollback_journal_write() {
    Ok(_) => result
    Err(cleanup) => {
      let original = match result {
        Ok(_) => None
        Err(issue) => Some(issue)
      }
      Err(TransactionStop(original, cleanup))
    }
  }
}

///|
/// Private scalar interpretation of one exact persisted record. This is not a
/// reader, material, or authority validation result. The Journal's immutable
/// limits bind admission policy, and its Database bounds the retained body.
priv struct DestinationRecordAdmission {
  key : String
  body : Bytes
  revision : Int64
  request_cid : String
  attempt_state : Int32
  integrity_state : Int32
  destination_material_available : Int32
}

///|
fn destination_reader_body(
  request : @transfer.RemoteTransferRequest,
  receipt : @transfer.RemoteTransferDestinationReceipt,
  reader_id : String,
  active : Bool,
) -> Bytes {
  let state = if active { "active" } else { "released" }
  @utf8.encode(
    "1\n" +
    @transfer.request_cid(request) +
    "\n" +
    @transfer.destination_receipt_cid(receipt) +
    "\n" +
    reader_id +
    "\n" +
    state,
  )
}

///|
fn destination_reader_matches(
  body : Bytes,
  request : @transfer.RemoteTransferRequest,
  receipt : @transfer.RemoteTransferDestinationReceipt,
  reader_id : String,
  active : Bool,
) -> Bool {
  body == destination_reader_body(request, receipt, reader_id, active)
}

///|
fn destination_material_body(
  receipt : @transfer.RemoteTransferDestinationReceipt,
  phase : NativeRemoteDestinationMaterialPhase,
) -> Bytes {
  let code = match phase {
    DestinationMaterialActive => "active"
    DestinationMaterialReclaiming => "reclaiming"
    DestinationMaterialReleased => "released"
  }
  @utf8.encode("1\n" + @transfer.destination_receipt_cid(receipt) + "\n" + code)
}

///|
fn parse_destination_material(
  value : @sqlite.NativeJournalValue,
  receipt : @transfer.RemoteTransferDestinationReceipt,
) -> NativeRemoteDestinationMaterialPhase? {
  if value.body == destination_material_body(receipt, DestinationMaterialActive) {
    Some(DestinationMaterialActive)
  } else if value.body ==
    destination_material_body(receipt, DestinationMaterialReclaiming) {
    Some(DestinationMaterialReclaiming)
  } else if value.body ==
    destination_material_body(receipt, DestinationMaterialReleased) {
    Some(DestinationMaterialReleased)
  } else {
    None
  }
}

///|
fn destination_allocation_key(
  request : @transfer.RemoteTransferRequest,
  use_id : String,
  index : Int32,
) -> Result[String, NativeRemoteTransferJournalIssue] {
  if index < 0 {
    return Err(Protocol(@transfer.InvalidTransfer))
  }
  if @transfer.request_projection(request)[1] == "direct" {
    let occurrence = match @transfer.request_journal_identity(request) {
      Ok(value) => value
      Err(issue) => return Err(Protocol(issue))
    }
    return Ok(occurrence + "-direct-" + index.to_string())
  }
  let store_use = match @transfer.prepare_store_use(request, use_id) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  Ok(@transfer.store_use_cid(store_use) + "-" + index.to_string())
}

///|
fn destination_allocation_body(
  staging_name : String,
  final_name : String,
  phase : NativeRemoteDestinationAllocationPhase,
) -> Bytes {
  let (code, device, inode, size) = match phase {
    DestinationAllocationIntent => ("intent", "", "", "")
    DestinationAllocationStagingOwned(value) =>
      ("owned", value.device.to_string(), value.inode.to_string(), "")
    DestinationAllocationSealed(value) =>
      (
        "sealed",
        value.device.to_string(),
        value.inode.to_string(),
        value.size.to_string(),
      )
    DestinationAllocationReused(value) =>
      (
        "reused",
        value.device.to_string(),
        value.inode.to_string(),
        value.size.to_string(),
      )
    DestinationAllocationReclaimingOwned(value) =>
      ("reclaim-owned", value.device.to_string(), value.inode.to_string(), "")
    DestinationAllocationReclaimingSealed(value) =>
      (
        "reclaim-sealed",
        value.device.to_string(),
        value.inode.to_string(),
        value.size.to_string(),
      )
    DestinationAllocationReleased => ("released", "", "", "")
  }
  @utf8.encode(
    "1\n" +
    staging_name +
    "\n" +
    final_name +
    "\n" +
    code +
    "\n" +
    device +
    "\n" +
    inode +
    "\n" +
    size,
  )
}

///|
fn parse_destination_allocation(
  key : String,
  value : @sqlite.NativeJournalValue,
) -> Result[NativeRemoteDestinationAllocation, NativeRemoteTransferJournalIssue] {
  let body = @utf8.decode(value.body) catch { _ => return Err(StateCollision) }
  let fields = body.split("\n").to_array()
  if fields.length() != 7 ||
    fields[0] != "1" ||
    fields[1].is_empty() ||
    fields[2].is_empty() {
    return Err(StateCollision)
  }
  let ownership = fn() -> Result[
    @filesystem.NativeFileOwnership,
    NativeRemoteTransferJournalIssue,
  ] {
    guard destination_allocation_u64(fields[4].to_owned()) is Some(device) else {
      return Err(StateCollision)
    }
    guard destination_allocation_u64(fields[5].to_owned()) is Some(inode) else {
      return Err(StateCollision)
    }
    Ok({ device, inode, })
  }
  let generation = fn() -> Result[
    @filesystem.NativeFileGeneration,
    NativeRemoteTransferJournalIssue,
  ] {
    let owned = match ownership() {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    guard destination_allocation_i64(fields[6].to_owned()) is Some(size) else {
      return Err(StateCollision)
    }
    if size < 0L {
      return Err(StateCollision)
    }
    Ok({ device: owned.device, inode: owned.inode, size, })
  }
  let phase = match fields[3] {
    "intent" => DestinationAllocationIntent
    "owned" =>
      match ownership() {
        Ok(value) => DestinationAllocationStagingOwned(value)
        Err(issue) => return Err(issue)
      }
    "sealed" =>
      match generation() {
        Ok(value) => DestinationAllocationSealed(value)
        Err(issue) => return Err(issue)
      }
    "reused" =>
      match generation() {
        Ok(value) => DestinationAllocationReused(value)
        Err(issue) => return Err(issue)
      }
    "reclaim-owned" =>
      match ownership() {
        Ok(value) => DestinationAllocationReclaimingOwned(value)
        Err(issue) => return Err(issue)
      }
    "reclaim-sealed" =>
      match generation() {
        Ok(value) => DestinationAllocationReclaimingSealed(value)
        Err(issue) => return Err(issue)
      }
    "released" => DestinationAllocationReleased
    _ => return Err(StateCollision)
  }
  Ok({
    key,
    staging_name: fields[1].to_owned(),
    final_name: fields[2].to_owned(),
    revision: value.revision,
    phase,
  })
}

///|
fn Journal::replace_destination_allocation(
  self : Journal,
  current : NativeRemoteDestinationAllocation,
  phase : NativeRemoteDestinationAllocationPhase,
) -> Result[NativeRemoteDestinationAllocation, NativeRemoteTransferJournalIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  if self.database.transaction_fenced() {
    return Err(TransactionFenced)
  }
  let body = destination_allocation_body(
    current.staging_name,
    current.final_name,
    phase,
  )
  match
    self.database.compare_exchange(
      "remote_transfer_destination_allocation",
      current.key,
      current.revision,
      body,
    ) {
    Ok(revision) if revision == current.revision + 1L =>
      Ok({ ..current, revision, phase, })
    Ok(_) | Err(@sqlite.Collision) => Err(StateCollision)
    Err(issue) => Err(Physical(issue))
  }
}

///|
fn receipt_storage_body(
  receipt : @transfer.RemoteTransferDestinationReceipt,
) -> Result[Bytes, NativeRemoteTransferJournalIssue] {
  let body = match @transfer.destination_receipt_json(receipt) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  journal_bytes(@transfer.destination_receipt_cid(receipt) + "\n" + body) |> Ok
}

///|
fn admit_stored_receipt(
  bytes : Bytes,
  request : @transfer.RemoteTransferRequest,
) -> Result[
  @transfer.RemoteTransferDestinationReceipt,
  NativeRemoteTransferJournalIssue,
] {
  let mut separator = -1
  for index, byte in bytes {
    if byte == (10 : Byte) && separator < 0 {
      separator = index
    }
  }
  if separator <= 0 || separator + 1 >= bytes.length() {
    return Err(StateCollision)
  }
  let cid_bytes : Array[Byte] = []
  let body_bytes : Array[Byte] = []
  for index, byte in bytes {
    if index < separator {
      cid_bytes.push(byte)
    } else if index > separator {
      body_bytes.push(byte)
    }
  }
  let cid = @utf8.decode(Bytes::from_array(cid_bytes)) catch {
    _ => return Err(StateCollision)
  }
  let body = @utf8.decode(Bytes::from_array(body_bytes)) catch {
    _ => return Err(StateCollision)
  }
  match @transfer.admit_destination_receipt_json(body, request, cid) {
    Ok(value) => Ok(value)
    Err(issue) => Err(Protocol(issue))
  }
}

///|
pub fn open_journal(
  library : @sqlite.Library,
  path : String,
  max_record_bytes : Int64,
  max_chunks : Int32,
  max_manifest_bytes : Int32,
  max_referenced_bytes : Int64,
  max_destination_readers~ : Int64 = 1024L,
) -> Result[Journal, NativeRemoteTransferJournalIssue] {
  match
    open_journal_with_custody(
      library,
      path,
      max_record_bytes,
      max_chunks,
      max_manifest_bytes,
      max_referenced_bytes,
      max_destination_readers~,
    ) {
    Ok(value) => Ok(value)
    Err(RefusedBeforeAcquisition(issue)) => Err(issue)
    Err(CleanupRequired(failure)) => {
      // Legacy issue-only API has no pending-custody return port. New bounded
      // caller composition uses the explicit entrance; this is not funding.
      ignore(failure.retry_cleanup())
      Err(failure.issue())
    }
  }
}

///|
pub fn open_journal_with_custody(
  library : @sqlite.Library,
  path : String,
  max_record_bytes : Int64,
  max_chunks : Int32,
  max_manifest_bytes : Int32,
  max_referenced_bytes : Int64,
  max_destination_readers~ : Int64 = 1024L,
) -> Result[Journal, NativeRemoteTransferJournalOpenError] {
  if max_record_bytes < 0L ||
    max_chunks < 0 ||
    max_manifest_bytes < 0 ||
    max_referenced_bytes < 0L ||
    max_destination_readers < 1L {
    return Err(RefusedBeforeAcquisition(Protocol(@transfer.InvalidTransfer)))
  }
  match library.open_database_with_custody(path, max_record_bytes) {
    Ok(database) =>
      Ok({
        database,
        max_chunks,
        max_manifest_bytes,
        max_referenced_bytes,
        max_destination_readers,
        closed: false,
        retiring: false,
        destination_record_admission: None,
      })
    Err(original) =>
      Err(
        CleanupRequired({
          original_issue: Physical(original.issue()),
          database: Some(original),
        }),
      )
  }
}

///|
fn Journal::restore_value(
  self : Journal,
  value : @sqlite.NativeJournalValue,
) -> Result[@transfer.RemoteTransferRecord, NativeRemoteTransferJournalIssue] {
  let durable = match
    @transfer.admit_durable_remote_transfer_record(
      value.body,
      self.max_chunks,
      self.max_manifest_bytes,
      self.max_referenced_bytes,
    ) {
    Ok(record) => record
    Err(issue) => return Err(Protocol(issue))
  }
  if value.revision !=
    @transfer.durable_remote_transfer_record_revision(durable).to_int64() {
    return Err(StateCollision)
  }
  match @transfer.restore_durable_remote_transfer_record(durable) {
    Ok(record) => Ok(record)
    Err(issue) => Err(Protocol(issue))
  }
}

///|
fn Journal::existing(
  self : Journal,
  request : @transfer.RemoteTransferRequest,
  value : @sqlite.NativeJournalValue,
) -> Result[@transfer.RemoteTransferRecord, NativeRemoteTransferJournalIssue] {
  let record = match self.restore_value(value) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if @transfer.record_request_identity(record) == @transfer.request_cid(request) {
    Ok(record)
  } else {
    Err(StateCollision)
  }
}

///|
fn Journal::restore_store_use_value(
  self : Journal,
  value : @sqlite.NativeJournalValue,
) -> Result[
  @transfer.RemoteTransferStoreUseRecord,
  NativeRemoteTransferJournalIssue,
] {
  let durable = match
    @transfer.admit_durable_remote_transfer_store_use_record(
      value.body,
      self.max_chunks,
      self.max_manifest_bytes,
      self.max_referenced_bytes,
    ) {
    Ok(record) => record
    Err(issue) => return Err(Protocol(issue))
  }
  if value.revision !=
    @transfer.durable_remote_transfer_store_use_revision(durable).to_int64() {
    return Err(StateCollision)
  }
  match @transfer.restore_durable_remote_transfer_store_use_record(durable) {
    Ok(record) => Ok(record)
    Err(issue) => Err(Protocol(issue))
  }
}

///|
pub fn Journal::accept(
  self : Journal,
  request : @transfer.RemoteTransferRequest,
) -> Result[
  (NativeRemoteTransferAdmission, @transfer.RemoteTransferRecord),
  NativeRemoteTransferJournalIssue,
] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  if self.database.transaction_fenced() {
    return Err(TransactionFenced)
  }
  let key = match @transfer.request_journal_identity(request) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  match self.database.read("remote_transfer", key) {
    Ok(value) =>
      match self.existing(request, value) {
        Ok(record) => Ok((ExistingTransfer, record))
        Err(issue) => Err(issue)
      }
    Err(@sqlite.NotFound) => {
      let record = @transfer.open_record(request)
      let body = match @transfer.remote_transfer_record_durable_json(record) {
        Ok(value) => journal_bytes(value)
        Err(issue) => return Err(Protocol(issue))
      }
      match self.database.begin_journal_write() {
        Ok(_) => ()
        Err(issue) => return Err(Physical(issue.issue))
      }
      match self.database.read("remote_transfer", key) {
        Ok(value) => {
          match self.abort_write(Ok(())) {
            Ok(_) => ()
            Err(issue) => return Err(issue)
          }
          return match self.existing(request, value) {
            Ok(existing) => Ok((ExistingTransfer, existing))
            Err(issue) => Err(issue)
          }
        }
        Err(@sqlite.NotFound) => ()
        Err(issue) => return self.abort_write(Err(Physical(issue)))
      }
      match self.database.insert("remote_transfer", key, body) {
        Ok(0L) => ()
        Ok(_) | Err(@sqlite.Collision) =>
          return self.abort_write(Err(StateCollision))
        Err(issue) => return self.abort_write(Err(Physical(issue)))
      }
      match self.database.commit_journal_write() {
        Ok(_) => Ok((NewTransfer, record))
        Err(issue) => Err(TransactionCommit(issue))
      }
    }
    Err(issue) => Err(Physical(issue))
  }
}

///|
pub fn Journal::require(
  self : Journal,
  request : @transfer.RemoteTransferRequest,
) -> Result[@transfer.RemoteTransferRecord, NativeRemoteTransferJournalIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  if self.database.transaction_fenced() {
    return Err(TransactionFenced)
  }
  let key = match @transfer.request_journal_identity(request) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  match self.database.read("remote_transfer", key) {
    Ok(value) => self.existing(request, value)
    Err(issue) => Err(Physical(issue))
  }
}

///|
pub fn Journal::accept_store_use(
  self : Journal,
  request : @transfer.RemoteTransferRequest,
  use_id : String,
) -> Result[
  (NativeRemoteTransferAdmission, @transfer.RemoteTransferStoreUseRecord),
  NativeRemoteTransferJournalIssue,
] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  if self.database.transaction_fenced() {
    return Err(TransactionFenced)
  }
  let store_use = match @transfer.prepare_store_use(request, use_id) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  let key = @transfer.store_use_cid(store_use)
  match self.database.read("remote_transfer_store_use", key) {
    Ok(value) =>
      match self.restore_store_use_value(value) {
        Ok(record) => Ok((ExistingTransfer, record))
        Err(issue) => Err(issue)
      }
    Err(@sqlite.NotFound) => {
      let record = @transfer.open_store_use(store_use)
      let body = match
        @transfer.remote_transfer_store_use_record_durable_json(record) {
        Ok(value) => journal_bytes(value)
        Err(issue) => return Err(Protocol(issue))
      }
      match self.database.begin_journal_write() {
        Ok(_) => ()
        Err(issue) => return Err(Physical(issue.issue))
      }
      match self.database.read("remote_transfer_store_use", key) {
        Ok(value) => {
          match self.abort_write(Ok(())) {
            Ok(_) => ()
            Err(issue) => return Err(issue)
          }
          return match self.restore_store_use_value(value) {
            Ok(existing) => Ok((ExistingTransfer, existing))
            Err(issue) => Err(issue)
          }
        }
        Err(@sqlite.NotFound) => ()
        Err(issue) => return self.abort_write(Err(Physical(issue)))
      }
      match self.database.insert("remote_transfer_store_use", key, body) {
        Ok(0L) => ()
        Ok(_) | Err(@sqlite.Collision) =>
          return self.abort_write(Err(StateCollision))
        Err(issue) => return self.abort_write(Err(Physical(issue)))
      }
      match self.database.commit_journal_write() {
        Ok(_) => Ok((NewTransfer, record))
        Err(issue) => Err(TransactionCommit(issue))
      }
    }
    Err(issue) => Err(Physical(issue))
  }
}

///|
pub fn Journal::require_store_use(
  self : Journal,
  store_use : @transfer.RemoteTransferStoreUse,
) -> Result[
  @transfer.RemoteTransferStoreUseRecord,
  NativeRemoteTransferJournalIssue,
] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  if self.database.transaction_fenced() {
    return Err(TransactionFenced)
  }
  match
    self.database.read(
      "remote_transfer_store_use",
      @transfer.store_use_cid(store_use),
    ) {
    Ok(value) => self.restore_store_use_value(value)
    Err(issue) => Err(Physical(issue))
  }
}

///|
/// Durably bind one destination request to its single admitted Store use.
/// The binding is fixed before destination capacity or physical I/O starts.
pub fn Journal::bind_destination_use(
  self : Journal,
  request : @transfer.RemoteTransferRequest,
  use_id : String,
) -> Result[Bool, NativeRemoteTransferJournalIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  if self.database.transaction_fenced() {
    return Err(TransactionFenced)
  }
  match @transfer.prepare_store_use(request, use_id) {
    Ok(_) => ()
    Err(issue) => return Err(Protocol(issue))
  }
  let request_key = match @transfer.request_journal_identity(request) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  let body = @utf8.encode(use_id)
  match self.database.begin_journal_write() {
    Ok(_) => ()
    Err(issue) => return Err(Physical(issue.issue))
  }
  match self.database.read("remote_transfer", request_key) {
    Ok(value) =>
      match self.existing(request, value) {
        Ok(_) => ()
        Err(issue) => return self.abort_write(Err(issue))
      }
    Err(issue) => return self.abort_write(Err(Physical(issue)))
  }
  let newly_bound = match
    self.database.read("remote_transfer_destination_use", request_key) {
    Ok(value) => {
      if value.revision != 0L || value.body != body {
        return self.abort_write(Err(StateCollision))
      }
      false
    }
    Err(@sqlite.NotFound) =>
      match
        self.database.insert(
          "remote_transfer_destination_use", request_key, body,
        ) {
        Ok(0L) => true
        Ok(_) | Err(@sqlite.Collision) =>
          return self.abort_write(Err(StateCollision))
        Err(issue) => return self.abort_write(Err(Physical(issue)))
      }
    Err(issue) => return self.abort_write(Err(Physical(issue)))
  }
  match self.database.commit_journal_write() {
    Ok(_) => Ok(newly_bound)
    Err(issue) => Err(TransactionCommit(issue))
  }
}

///|
pub fn Journal::reserve_destination_holding(
  self : Journal,
  request : @transfer.RemoteTransferRequest,
  max_bytes : Int64,
  max_objects : Int64,
) -> Result[Bool, NativeRemoteTransferJournalIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  if self.database.transaction_fenced() {
    return Err(TransactionFenced)
  }
  let mut bytes = 0L
  let lengths = @transfer.request_chunk_byte_lengths(request)
  for length in lengths {
    if length < 0L || bytes > 9223372036854775807L - length {
      return Err(Protocol(@transfer.InvalidTransfer))
    }
    bytes = bytes + length
  }
  match
    self.database.reserve_capacity(
      "remote_transfer_destination",
      @transfer.request_cid(request),
      bytes,
      lengths.length().to_int64(),
      max_bytes,
      max_objects,
    ) {
    Ok(value) => Ok(value)
    Err(issue) => Err(Physical(issue))
  }
}

///|
pub fn Journal::release_destination_holding(
  self : Journal,
  request : @transfer.RemoteTransferRequest,
) -> Result[Bool, NativeRemoteTransferJournalIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  if self.database.transaction_fenced() {
    return Err(TransactionFenced)
  }
  let mut bytes = 0L
  let lengths = @transfer.request_chunk_byte_lengths(request)
  for length in lengths {
    if length < 0L || bytes > 9223372036854775807L - length {
      return Err(Protocol(@transfer.InvalidTransfer))
    }
    bytes = bytes + length
  }
  match
    self.database.release_capacity(
      "remote_transfer_destination",
      @transfer.request_cid(request),
      bytes,
      lengths.length().to_int64(),
    ) {
    Ok(value) => Ok(value)
    Err(issue) => Err(Physical(issue))
  }
}

///|
pub fn Journal::destination_capacity_usage(
  self : Journal,
) -> Result[@sqlite.NativeCapacityUsage, NativeRemoteTransferJournalIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  if self.database.transaction_fenced() {
    return Err(TransactionFenced)
  }
  match self.database.capacity_usage("remote_transfer_destination") {
    Ok(value) => Ok(value)
    Err(issue) => Err(Physical(issue))
  }
}

///|
pub fn Journal::prepare_destination_allocation(
  self : Journal,
  request : @transfer.RemoteTransferRequest,
  use_id : String,
  index : Int32,
  staging_name : String,
  final_name : String,
) -> Result[NativeRemoteDestinationAllocation, NativeRemoteTransferJournalIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  if self.database.transaction_fenced() {
    return Err(TransactionFenced)
  }
  if staging_name.is_empty() || final_name.is_empty() {
    return Err(StateCollision)
  }
  let key = match destination_allocation_key(request, use_id, index) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match self.database.read("remote_transfer_destination_allocation", key) {
    Ok(value) => {
      let existing = match parse_destination_allocation(key, value) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      if existing.staging_name == staging_name &&
        existing.final_name == final_name {
        Ok(existing)
      } else {
        Err(StateCollision)
      }
    }
    Err(@sqlite.NotFound) => {
      let body = destination_allocation_body(
        staging_name,
        final_name,
        DestinationAllocationIntent,
      )
      match
        self.database.insert(
          "remote_transfer_destination_allocation", key, body,
        ) {
        Ok(revision) =>
          Ok({
            key,
            staging_name,
            final_name,
            revision,
            phase: DestinationAllocationIntent,
          })
        Err(@sqlite.Collision) => Err(StateCollision)
        Err(issue) => Err(Physical(issue))
      }
    }
    Err(issue) => Err(Physical(issue))
  }
}

///|
/// Read one existing destination allocation without creating an intent.
pub fn Journal::inspect_destination_allocation(
  self : Journal,
  request : @transfer.RemoteTransferRequest,
  use_id : String,
  index : Int32,
) -> Result[NativeRemoteDestinationAllocation, NativeRemoteTransferJournalIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  if self.database.transaction_fenced() {
    return Err(TransactionFenced)
  }
  let key = match destination_allocation_key(request, use_id, index) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match self.database.read("remote_transfer_destination_allocation", key) {
    Ok(value) => parse_destination_allocation(key, value)
    Err(issue) => Err(Physical(issue))
  }
}

///|
/// Observes an allocation without turning absence into a cleanup failure.
pub fn Journal::inspect_destination_allocation_if_present(
  self : Journal,
  request : @transfer.RemoteTransferRequest,
  use_id : String,
  index : Int32,
) -> Result[
  NativeRemoteDestinationAllocation?,
  NativeRemoteTransferJournalIssue,
] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  if self.database.transaction_fenced() {
    return Err(TransactionFenced)
  }
  let key = match destination_allocation_key(request, use_id, index) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match self.database.read("remote_transfer_destination_allocation", key) {
    Ok(value) =>
      match parse_destination_allocation(key, value) {
        Ok(allocation) => Ok(Some(allocation))
        Err(issue) => Err(issue)
      }
    Err(@sqlite.NotFound) => Ok(None)
    Err(issue) => Err(Physical(issue))
  }
}

///|
pub fn Journal::record_destination_allocation_owned(
  self : Journal,
  current : NativeRemoteDestinationAllocation,
  ownership : @filesystem.NativeFileOwnership,
) -> Result[NativeRemoteDestinationAllocation, NativeRemoteTransferJournalIssue] {
  if current.phase != DestinationAllocationIntent {
    return Err(StateCollision)
  }
  self.replace_destination_allocation(
    current,
    DestinationAllocationStagingOwned(ownership),
  )
}

///|
pub fn Journal::record_destination_allocation_sealed(
  self : Journal,
  current : NativeRemoteDestinationAllocation,
  generation : @filesystem.NativeFileGeneration,
) -> Result[NativeRemoteDestinationAllocation, NativeRemoteTransferJournalIssue] {
  guard current.phase is DestinationAllocationStagingOwned(ownership) else {
    return Err(StateCollision)
  }
  if generation.device != ownership.device ||
    generation.inode != ownership.inode {
    return Err(StateCollision)
  }
  self.replace_destination_allocation(
    current,
    DestinationAllocationSealed(generation),
  )
}

///|
pub fn Journal::record_destination_allocation_reused(
  self : Journal,
  current : NativeRemoteDestinationAllocation,
  generation : @filesystem.NativeFileGeneration,
) -> Result[NativeRemoteDestinationAllocation, NativeRemoteTransferJournalIssue] {
  if current.phase != DestinationAllocationIntent {
    return Err(StateCollision)
  }
  self.replace_destination_allocation(
    current,
    DestinationAllocationReused(generation),
  )
}

///|
pub fn Journal::begin_destination_allocation_reclaim(
  self : Journal,
  current : NativeRemoteDestinationAllocation,
) -> Result[NativeRemoteDestinationAllocation, NativeRemoteTransferJournalIssue] {
  match current.phase {
    DestinationAllocationStagingOwned(value) =>
      self.replace_destination_allocation(
        current,
        DestinationAllocationReclaimingOwned(value),
      )
    DestinationAllocationSealed(value) =>
      self.replace_destination_allocation(
        current,
        DestinationAllocationReclaimingSealed(value),
      )
    DestinationAllocationReclaimingOwned(_)
    | DestinationAllocationReclaimingSealed(_)
    | DestinationAllocationReleased => Ok(current)
    DestinationAllocationReused(_) =>
      self.replace_destination_allocation(
        current,
        DestinationAllocationReleased,
      )
    DestinationAllocationIntent => Err(RecoveryRequired)
  }
}

///|
pub fn Journal::release_destination_allocation_intent(
  self : Journal,
  current : NativeRemoteDestinationAllocation,
) -> Result[NativeRemoteDestinationAllocation, NativeRemoteTransferJournalIssue] {
  if current.phase != DestinationAllocationIntent {
    return Err(StateCollision)
  }
  self.replace_destination_allocation(current, DestinationAllocationReleased)
}

///|
pub fn Journal::finish_destination_allocation_reclaim(
  self : Journal,
  current : NativeRemoteDestinationAllocation,
) -> Result[NativeRemoteDestinationAllocation, NativeRemoteTransferJournalIssue] {
  match current.phase {
    DestinationAllocationReclaimingOwned(_)
    | DestinationAllocationReclaimingSealed(_) =>
      self.replace_destination_allocation(
        current,
        DestinationAllocationReleased,
      )
    DestinationAllocationReleased => Ok(current)
    _ => Err(StateCollision)
  }
}

///|
pub fn Journal::commit_destination_receipt(
  self : Journal,
  receipt : @transfer.RemoteTransferDestinationReceipt,
  request : @transfer.RemoteTransferRequest,
) -> Result[
  @transfer.RemoteTransferDestinationReceipt,
  NativeRemoteTransferJournalIssue,
] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  if self.database.transaction_fenced() {
    return Err(TransactionFenced)
  }
  let key = match @transfer.request_journal_identity(request) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  let body = match receipt_storage_body(receipt) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  // Refuse a receipt for another request before it can occupy this key.
  let admitted = match admit_stored_receipt(body, request) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match self.database.begin_journal_write() {
    Ok(_) => ()
    Err(issue) => return Err(Physical(issue.issue))
  }
  match self.database.read("remote_transfer_destination_receipt", key) {
    Ok(value) => {
      match self.abort_write(Ok(())) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
      if value.revision != 0L || value.body != body {
        return Err(StateCollision)
      }
      Ok(admitted)
    }
    Err(@sqlite.NotFound) => {
      match
        self.database.insert("remote_transfer_destination_receipt", key, body) {
        Ok(0L) => ()
        Ok(_) | Err(@sqlite.Collision) =>
          return self.abort_write(Err(StateCollision))
        Err(issue) => return self.abort_write(Err(Physical(issue)))
      }
      match self.database.commit_journal_write() {
        Ok(_) => Ok(admitted)
        Err(issue) => Err(TransactionCommit(issue))
      }
    }
    Err(issue) => self.abort_write(Err(Physical(issue)))
  }
}

///|
pub fn Journal::inspect_destination_receipt(
  self : Journal,
  request : @transfer.RemoteTransferRequest,
) -> Result[
  @transfer.RemoteTransferDestinationReceipt?,
  NativeRemoteTransferJournalIssue,
] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  if self.database.transaction_fenced() {
    return Err(TransactionFenced)
  }
  let key = match @transfer.request_journal_identity(request) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  match self.database.read("remote_transfer_destination_receipt", key) {
    Ok(value) =>
      if value.revision == 0L {
        match admit_stored_receipt(value.body, request) {
          Ok(receipt) => Ok(Some(receipt))
          Err(issue) => Err(issue)
        }
      } else {
        Err(StateCollision)
      }
    Err(@sqlite.NotFound) => Ok(None)
    Err(issue) => Err(Physical(issue))
  }
}

///|
fn Journal::require_committed_destination(
  self : Journal,
  request : @transfer.RemoteTransferRequest,
  receipt : @transfer.RemoteTransferDestinationReceipt,
) -> Result[String, NativeRemoteTransferJournalIssue] {
  let key = match @transfer.request_journal_identity(request) {
    Ok(value) => value
    Err(issue) => {
      self.destination_record_admission = None
      return Err(Protocol(issue))
    }
  }
  let stored = match
    self.database.read("remote_transfer_destination_receipt", key) {
    Ok(value) => value
    Err(issue) => {
      self.destination_record_admission = None
      return Err(Physical(issue))
    }
  }
  let admitted = match admit_stored_receipt(stored.body, request) {
    Ok(value) => value
    Err(issue) => {
      self.destination_record_admission = None
      return Err(issue)
    }
  }
  if @transfer.destination_receipt_cid(admitted) !=
    @transfer.destination_receipt_cid(receipt) {
    self.destination_record_admission = None
    return Err(StateCollision)
  }
  let transfer = match self.database.read("remote_transfer", key) {
    Ok(value) => value
    Err(issue) => {
      self.destination_record_admission = None
      return Err(Physical(issue))
    }
  }
  // Read before reuse, including inside a transaction that may later roll back.
  // SQLite returns owned bytes. No restored record or mutable manifest escapes
  // through this one-entry memo; those are re-admitted by their existing paths.
  let admission = match self.destination_record_admission {
    Some(previous) if previous.key == key &&
      previous.revision == transfer.revision &&
      previous.body == transfer.body => previous
    _ => {
      self.destination_record_admission = None
      let record = match self.existing(request, transfer) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let state = @transfer.record_projection(record)
      let value : DestinationRecordAdmission = {
        key,
        body: transfer.body,
        revision: transfer.revision,
        request_cid: @transfer.record_request_identity(record),
        attempt_state: state[1],
        integrity_state: state[3],
        destination_material_available: state[8],
      }
      self.destination_record_admission = Some(value)
      value
    }
  }
  if admission.request_cid != @transfer.request_cid(request) {
    self.destination_record_admission = None
    return Err(StateCollision)
  }
  if admission.attempt_state != 2 ||
    admission.integrity_state != 1 ||
    admission.destination_material_available != 1 {
    self.destination_record_admission = None
    return Err(RecoveryRequired)
  }
  Ok(key)
}

///|
/// Observe the admitted receipt's material phase without taking a reader or
/// creating a material record. A committed receipt can precede its first reader.
pub fn Journal::inspect_destination_material(
  self : Journal,
  request : @transfer.RemoteTransferRequest,
  receipt : @transfer.RemoteTransferDestinationReceipt,
) -> Result[
  NativeRemoteDestinationMaterialPhase,
  NativeRemoteTransferJournalIssue,
] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  if self.database.transaction_fenced() {
    return Err(TransactionFenced)
  }
  let key = match self.require_committed_destination(request, receipt) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match self.database.read("remote_transfer_destination_material", key) {
    Ok(value) =>
      match parse_destination_material(value, receipt) {
        Some(DestinationMaterialReleased) =>
          match
            self.database.read_capacity(
              "remote_transfer_destination",
              @transfer.request_cid(request),
            ) {
            Err(@sqlite.NotFound) => Ok(DestinationMaterialReleased)
            Ok(_) => Ok(DestinationMaterialReclaiming)
            Err(issue) => Err(Physical(issue))
          }
        Some(phase) => Ok(phase)
        None => Err(StateCollision)
      }
    // The committed receipt exists before its first reader. Only an existing
    // material row can record the transition to reclaiming or released.
    Err(@sqlite.NotFound) => Ok(DestinationMaterialActive)
    Err(issue) => Err(Physical(issue))
  }
}

///|
fn Journal::ensure_destination_material_active(
  self : Journal,
  key : String,
  receipt : @transfer.RemoteTransferDestinationReceipt,
) -> Result[Unit, NativeRemoteTransferJournalIssue] {
  match self.database.read("remote_transfer_destination_material", key) {
    Ok(value) =>
      match parse_destination_material(value, receipt) {
        Some(DestinationMaterialActive) => Ok(())
        Some(_) => Err(RecoveryRequired)
        None => Err(StateCollision)
      }
    Err(@sqlite.NotFound) =>
      match
        self.database.insert(
          "remote_transfer_destination_material",
          key,
          destination_material_body(receipt, DestinationMaterialActive),
        ) {
        Ok(0L) => Ok(())
        Ok(_) | Err(@sqlite.Collision) => Err(StateCollision)
        Err(issue) => Err(Physical(issue))
      }
    Err(issue) => Err(Physical(issue))
  }
}

///|
fn Journal::active_destination_reader_exists(
  self : Journal,
  request : @transfer.RemoteTransferRequest,
) -> Result[Bool, NativeRemoteTransferJournalIssue] {
  let prefix = @transfer.request_cid(request) + ":"
  let mut cursor = prefix
  while true {
    let entry = match
      self.database.scan_after("remote_transfer_destination_reader", cursor) {
      Ok(value) => value
      Err(@sqlite.NotFound) => return Ok(false)
      Err(issue) => return Err(Physical(issue))
    }
    cursor = entry.key
    if !entry.key.has_prefix(prefix) {
      return Ok(false)
    }
    let body = @utf8.decode(entry.body) catch {
      _ => return Err(StateCollision)
    }
    let fields = body.split("\n").to_array()
    if fields.length() != 5 ||
      fields[0] != "1" ||
      fields[1] != @transfer.request_cid(request) ||
      (fields[4] != "active" && fields[4] != "released") {
      return Err(StateCollision)
    }
    if fields[4] == "active" {
      return Ok(true)
    }
  } nobreak {
    Ok(false)
  }
}

///|
/// Atomically pins one committed destination material for an exact consumer
/// occurrence. The pin is independent from the Transfer's physical holding.
pub fn Journal::acquire_destination_reader(
  self : Journal,
  request : @transfer.RemoteTransferRequest,
  receipt : @transfer.RemoteTransferDestinationReceipt,
  reader_id : String,
) -> Result[Bool, NativeRemoteTransferJournalIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  if self.database.transaction_fenced() {
    return Err(TransactionFenced)
  }
  let reader_key = match destination_reader_key(request, reader_id) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  // The bounded claim helper owns its own SQLite transaction. Establish and
  // validate the active material first, commit that preflight, claim the
  // occurrence, and then revalidate under the reader CAS transaction below.
  match self.database.begin_journal_write() {
    Ok(_) => ()
    Err(issue) => return Err(Physical(issue.issue))
  }
  let preflight_key = match
    self.require_committed_destination(request, receipt) {
    Ok(value) => value
    Err(issue) => return self.abort_write(Err(issue))
  }
  match self.ensure_destination_material_active(preflight_key, receipt) {
    Ok(_) => ()
    Err(issue) => return self.abort_write(Err(issue))
  }
  match self.database.commit_journal_write() {
    Ok(_) => ()
    Err(issue) => return Err(TransactionCommit(issue))
  }
  let claim_scope = "remote_transfer_reader_" + @transfer.request_cid(request)
  match
    self.database.claim_ordinal(
      claim_scope,
      reader_key,
      self.max_destination_readers,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Physical(issue))
  }
  match self.database.begin_journal_write() {
    Ok(_) => ()
    Err(issue) => return Err(Physical(issue.issue))
  }
  let material_key = match
    self.require_committed_destination(request, receipt) {
    Ok(value) => value
    Err(issue) => return self.abort_write(Err(issue))
  }
  match self.ensure_destination_material_active(material_key, receipt) {
    Ok(_) => ()
    Err(issue) => return self.abort_write(Err(issue))
  }
  let body = destination_reader_body(request, receipt, reader_id, true)
  let acquired = match
    self.database.read("remote_transfer_destination_reader", reader_key) {
    Ok(value) => {
      if value.revision != 0L || value.body != body {
        return self.abort_write(Err(StateCollision))
      }
      false
    }
    Err(@sqlite.NotFound) =>
      match
        self.database.insert(
          "remote_transfer_destination_reader", reader_key, body,
        ) {
        Ok(0L) => true
        Ok(_) | Err(@sqlite.Collision) =>
          return self.abort_write(Err(StateCollision))
        Err(issue) => return self.abort_write(Err(Physical(issue)))
      }
    Err(issue) => return self.abort_write(Err(Physical(issue)))
  }
  match self.database.commit_journal_write() {
    Ok(_) => Ok(acquired)
    Err(issue) => Err(TransactionCommit(issue))
  }
}

///|
/// Validate an existing borrow without creating a material, reader claim or
/// reservation. All observations share one journal transaction.
pub fn Journal::validate_destination_reader(
  self : Journal,
  request : @transfer.RemoteTransferRequest,
  receipt : @transfer.RemoteTransferDestinationReceipt,
  reader_id : String,
) -> Result[Unit, NativeRemoteTransferJournalIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  if self.database.transaction_fenced() {
    return Err(TransactionFenced)
  }
  let reader_key = match destination_reader_key(request, reader_id) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match self.database.begin_journal_write() {
    Ok(_) => ()
    Err(issue) => return Err(Physical(issue.issue))
  }
  let checked = self.validate_destination_reader_snapshot(
    request, receipt, reader_key, reader_id,
  )
  match checked {
    Err(issue) => self.abort_write(Err(issue))
    Ok(_) =>
      match self.database.commit_journal_write() {
        Ok(_) => Ok(())
        Err(issue) => Err(TransactionCommit(issue))
      }
  }
}

///|
fn Journal::validate_destination_reader_snapshot(
  self : Journal,
  request : @transfer.RemoteTransferRequest,
  receipt : @transfer.RemoteTransferDestinationReceipt,
  reader_key : String,
  reader_id : String,
) -> Result[Unit, NativeRemoteTransferJournalIssue] {
  let key = match self.require_committed_destination(request, receipt) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match self.database.read("remote_transfer_destination_material", key) {
    Ok(value) =>
      match parse_destination_material(value, receipt) {
        Some(DestinationMaterialActive) => ()
        Some(_) => return Err(RecoveryRequired)
        None => return Err(StateCollision)
      }
    Err(@sqlite.NotFound) => return Err(RecoveryRequired)
    Err(issue) => return Err(Physical(issue))
  }
  match self.database.read("remote_transfer_destination_reader", reader_key) {
    Ok(value) =>
      if value.revision == 0L &&
        destination_reader_matches(
          value.body,
          request,
          receipt,
          reader_id,
          true,
        ) {
        Ok(())
      } else if destination_reader_matches(
          value.body,
          request,
          receipt,
          reader_id,
          false,
        ) {
        Err(RecoveryRequired)
      } else {
        Err(StateCollision)
      }
    Err(@sqlite.NotFound) => Err(RecoveryRequired)
    Err(issue) => Err(Physical(issue))
  }
}

///|
pub fn Journal::release_destination_reader(
  self : Journal,
  request : @transfer.RemoteTransferRequest,
  receipt : @transfer.RemoteTransferDestinationReceipt,
  reader_id : String,
) -> Result[Bool, NativeRemoteTransferJournalIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  if self.database.transaction_fenced() {
    return Err(TransactionFenced)
  }
  let reader_key = match destination_reader_key(request, reader_id) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match self.database.begin_journal_write() {
    Ok(_) => ()
    Err(issue) => return Err(Physical(issue.issue))
  }
  let value = match
    self.database.read("remote_transfer_destination_reader", reader_key) {
    Ok(value) => value
    Err(issue) => return self.abort_write(Err(Physical(issue)))
  }
  let active = destination_reader_matches(
    value.body,
    request,
    receipt,
    reader_id,
    true,
  )
  let released = destination_reader_matches(
    value.body,
    request,
    receipt,
    reader_id,
    false,
  )
  if !active && !released {
    return self.abort_write(Err(StateCollision))
  }
  if released {
    return self.abort_write(Ok(false))
  }
  let next = destination_reader_body(request, receipt, reader_id, false)
  match
    self.database.compare_exchange(
      "remote_transfer_destination_reader",
      reader_key,
      value.revision,
      next,
    ) {
    Ok(revision) if revision == value.revision + 1L => ()
    Ok(_) | Err(@sqlite.Collision) =>
      return self.abort_write(Err(StateCollision))
    Err(issue) => return self.abort_write(Err(Physical(issue)))
  }
  match self.database.commit_journal_write() {
    Ok(_) => Ok(true)
    Err(issue) => Err(TransactionCommit(issue))
  }
}

///|
pub fn Journal::begin_destination_material_reclaim(
  self : Journal,
  request : @transfer.RemoteTransferRequest,
  receipt : @transfer.RemoteTransferDestinationReceipt,
) -> Result[Bool, NativeRemoteTransferJournalIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  if self.database.transaction_fenced() {
    return Err(TransactionFenced)
  }
  match self.database.begin_journal_write() {
    Ok(_) => ()
    Err(issue) => return Err(Physical(issue.issue))
  }
  let key = match self.require_committed_destination(request, receipt) {
    Ok(value) => value
    Err(issue) => return self.abort_write(Err(issue))
  }
  let value = match
    self.database.read("remote_transfer_destination_material", key) {
    Ok(value) => value
    Err(@sqlite.NotFound) => {
      match self.ensure_destination_material_active(key, receipt) {
        Ok(_) => ()
        Err(issue) => return self.abort_write(Err(issue))
      }
      match self.database.read("remote_transfer_destination_material", key) {
        Ok(value) => value
        Err(issue) => return self.abort_write(Err(Physical(issue)))
      }
    }
    Err(issue) => return self.abort_write(Err(Physical(issue)))
  }
  match parse_destination_material(value, receipt) {
    Some(DestinationMaterialReclaiming) => return self.abort_write(Ok(false))
    Some(DestinationMaterialReleased) =>
      // The same cleanup Owner can resume after a lost completion reply. The
      // reader admission boundary still rejects this released material.
      return self.abort_write(Ok(false))
    Some(DestinationMaterialActive) => ()
    None => return self.abort_write(Err(StateCollision))
  }
  match self.active_destination_reader_exists(request) {
    Ok(true) => return self.abort_write(Err(MaterialInUse))
    Ok(false) => ()
    Err(issue) => return self.abort_write(Err(issue))
  }
  let body = destination_material_body(receipt, DestinationMaterialReclaiming)
  match
    self.database.compare_exchange(
      "remote_transfer_destination_material",
      key,
      value.revision,
      body,
    ) {
    Ok(revision) if revision == value.revision + 1L => ()
    Ok(_) | Err(@sqlite.Collision) =>
      return self.abort_write(Err(StateCollision))
    Err(issue) => return self.abort_write(Err(Physical(issue)))
  }
  match self.database.commit_journal_write() {
    Ok(_) => Ok(true)
    Err(issue) => Err(TransactionCommit(issue))
  }
}

///|
pub fn Journal::finish_destination_material_reclaim(
  self : Journal,
  request : @transfer.RemoteTransferRequest,
  receipt : @transfer.RemoteTransferDestinationReceipt,
  physical_reclaimed : Bool,
) -> Result[Bool, NativeRemoteTransferJournalIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  if self.database.transaction_fenced() {
    return Err(TransactionFenced)
  }
  if !physical_reclaimed {
    return Err(RecoveryRequired)
  }
  let key = match @transfer.request_journal_identity(request) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  match self.database.begin_journal_write() {
    Ok(_) => ()
    Err(issue) => return Err(Physical(issue.issue))
  }
  match self.active_destination_reader_exists(request) {
    Ok(true) => return self.abort_write(Err(MaterialInUse))
    Ok(false) => ()
    Err(issue) => return self.abort_write(Err(issue))
  }
  let value = match
    self.database.read("remote_transfer_destination_material", key) {
    Ok(value) => value
    Err(issue) => return self.abort_write(Err(Physical(issue)))
  }
  let transitioned = match parse_destination_material(value, receipt) {
    Some(DestinationMaterialReleased) => false
    Some(DestinationMaterialReclaiming) => true
    Some(DestinationMaterialActive) =>
      return self.abort_write(Err(RecoveryRequired))
    None => return self.abort_write(Err(StateCollision))
  }
  if transitioned {
    let body = destination_material_body(receipt, DestinationMaterialReleased)
    match
      self.database.compare_exchange(
        "remote_transfer_destination_material",
        key,
        value.revision,
        body,
      ) {
      Ok(revision) if revision == value.revision + 1L => ()
      Ok(_) | Err(@sqlite.Collision) =>
        return self.abort_write(Err(StateCollision))
      Err(issue) => return self.abort_write(Err(Physical(issue)))
    }
    match self.database.commit_journal_write() {
      Ok(_) => ()
      Err(issue) => return Err(TransactionCommit(issue))
    }
  } else {
    match self.abort_write(Ok(())) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  let lengths = @transfer.request_chunk_byte_lengths(request)
  let mut bytes = 0L
  for length in lengths {
    if length < 0L || bytes > 9223372036854775807L - length {
      return Err(Protocol(@transfer.InvalidTransfer))
    }
    bytes += length
  }
  match
    self.database.release_capacity(
      "remote_transfer_destination",
      @transfer.request_cid(request),
      bytes,
      lengths.length().to_int64(),
    ) {
    Ok(_) => Ok(transitioned)
    Err(issue) => Err(Physical(issue))
  }
}

///|
pub fn Journal::commit_transition(
  self : Journal,
  transition : @transfer.RemoteTransferTransition,
) -> Result[Unit, NativeRemoteTransferJournalIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  if self.database.transaction_fenced() {
    return Err(TransactionFenced)
  }
  let key = match
    @transfer.remote_transfer_transition_journal_identity(transition) {
    Ok(value) => value
    Err(issue) => return Err(Protocol(issue))
  }
  let expected = @transfer.remote_transfer_transition_expected_revision(
    transition,
  )
  let body = match
    @transfer.remote_transfer_transition_durable_json(transition) {
    Ok(value) => journal_bytes(value)
    Err(issue) => return Err(Protocol(issue))
  }
  match self.database.begin_journal_write() {
    Ok(_) => ()
    Err(issue) => return Err(Physical(issue.issue))
  }
  let durable = match
    self.database.compare_exchange(
      "remote_transfer",
      key,
      expected.to_int64(),
      body,
    ) {
    Ok(revision) => revision == expected.to_int64() + 1L
    Err(@sqlite.Collision) =>
      match self.database.read("remote_transfer", key) {
        Ok(value) =>
          value.revision == expected.to_int64() + 1L && value.body == body
        Err(issue) => return self.abort_write(Err(Physical(issue)))
      }
    Err(issue) => return self.abort_write(Err(Physical(issue)))
  }
  if !durable {
    return self.abort_write(Err(StateCollision))
  }
  match self.database.commit_journal_write() {
    Ok(_) => ()
    Err(issue) => return Err(TransactionCommit(issue))
  }
  match @transfer.commit_transition(transition, true) {
    Ok(_) => Ok(())
    Err(issue) => Err(Protocol(issue))
  }
}

///|
pub fn Journal::commit_store_use_transition(
  self : Journal,
  transition : @transfer.RemoteTransferStoreUseTransition,
) -> Result[Unit, NativeRemoteTransferJournalIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  if self.database.transaction_fenced() {
    return Err(TransactionFenced)
  }
  let key = @transfer.remote_transfer_store_use_transition_journal_identity(
    transition,
  )
  let expected = @transfer.remote_transfer_store_use_transition_expected_revision(
    transition,
  )
  if expected < 0 {
    return Err(Protocol(@transfer.InvalidTransfer))
  }
  let body = match
    @transfer.remote_transfer_store_use_transition_durable_json(transition) {
    Ok(value) => journal_bytes(value)
    Err(issue) => return Err(Protocol(issue))
  }
  match self.database.begin_journal_write() {
    Ok(_) => ()
    Err(issue) => return Err(Physical(issue.issue))
  }
  let durable = match
    self.database.compare_exchange(
      "remote_transfer_store_use",
      key,
      expected.to_int64(),
      body,
    ) {
    Ok(revision) => revision == expected.to_int64() + 1L
    Err(@sqlite.Collision) =>
      match self.database.read("remote_transfer_store_use", key) {
        Ok(value) =>
          value.revision == expected.to_int64() + 1L && value.body == body
        Err(issue) => return self.abort_write(Err(Physical(issue)))
      }
    Err(issue) => return self.abort_write(Err(Physical(issue)))
  }
  if !durable {
    return self.abort_write(Err(StateCollision))
  }
  match self.database.commit_journal_write() {
    Ok(_) => ()
    Err(issue) => return Err(TransactionCommit(issue))
  }
  match @transfer.commit_store_use_transition(transition, true) {
    Ok(_) => Ok(())
    Err(issue) => Err(Protocol(issue))
  }
}

///|
pub fn Journal::recover_after(
  self : Journal,
  after_key : String,
) -> Result[RecoveredRemoteTransfer?, NativeRemoteTransferJournalIssue] {
  if self.closed {
    return Err(Closed)
  }
  if self.retiring {
    return Err(CleanupPending)
  }
  if self.database.transaction_fenced() {
    return Err(TransactionFenced)
  }
  match self.database.scan_after("remote_transfer", after_key) {
    Ok(entry) => {
      let record = match
        self.restore_value({ revision: entry.revision, body: entry.body, }) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      Ok(Some({ key: entry.key, record, }))
    }
    Err(@sqlite.NotFound) => Ok(None)
    Err(issue) => Err(Physical(issue))
  }
}

///|
pub fn Journal::close(self : Journal) -> Bool {
  self.close_checked() is Ok(_)
}

///|
/// Same original Database retirement. Failed close retains the scalar cache
/// and Journal, never marks Closed or admits new I/O during cleanup pending.
pub fn Journal::close_checked(
  self : Journal,
) -> Result[Unit, NativeRemoteTransferJournalIssue] {
  if self.closed {
    return Ok(())
  }
  self.retiring = true
  match self.database.close_checked() {
    Ok(_) => {
      self.destination_record_admission = None
      self.closed = true
      Ok(())
    }
    Err(issue) => Err(Physical(issue))
  }
}
