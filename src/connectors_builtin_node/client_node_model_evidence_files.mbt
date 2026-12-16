///|
const MODEL_EVIDENCE_FILE_REFERENCE_BYTES = 68

///|
const ORIGINAL_MODEL_STATE_KEY_BYTES = 215

///|
struct ClientNodeModelEvidenceFiles {
  root : String
  parent : String
  layout : ModelEvidenceFileLayout
  record_maximum : Int32
  capacity : ClientNodePublicationCapacity
  journal : @node_journal.Journal
  mut state : ModelEvidenceFileStoreState
  mut recovery_directory : NodeModelEvidenceDirectory?
  mut original_file_close : (() -> Unit)?
}

///|
priv enum ModelEvidenceFileLayout {
  PublicationEvidenceFiles
  OriginalModelStateFiles
}

///|
fn ModelEvidenceFileLayout::directory(self : Self) -> String {
  match self {
    PublicationEvidenceFiles => ".model-evidence"
    OriginalModelStateFiles => "private-store"
  }
}

///|
fn ModelEvidenceFileLayout::record_namespace(self : Self) -> String {
  match self {
    PublicationEvidenceFiles => model_evidence_namespace
    OriginalModelStateFiles =>
      @publication_host.CLIENT_MODEL_RESOURCE_CUT_NAMESPACE
  }
}

///|
fn ModelEvidenceFileLayout::maximum(self : Self) -> Int32 {
  let extent = match self {
    PublicationEvidenceFiles => @publication.ModelInput
    OriginalModelStateFiles => @publication.OriginalModelState
  }
  @publication.private_evidence_record_bytes(extent.limit(), extent~).unwrap()
}

///|
priv enum ModelEvidenceFileStoreState {
  EvidenceFilesUninitialized
  EvidenceFilesReady
  EvidenceFilesCleanupPending
}

///|
priv enum ModelEvidenceWriteDisposition {
  KeepPublishedEvidenceFiles
  RemovePublishedEvidenceFiles
}

///|
priv struct NodeModelEvidenceFileReference {
  bytes : Int32
  digest : String
}

///|
fn model_evidence_hash_text(value : StringView) -> Bool {
  value.length() == 64 &&
  value.iter().all(ch => ('0' <= ch && ch <= '9') || ('a' <= ch && ch <= 'f'))
}

///|
fn NodeModelEvidenceFileReference::encode(self : Self) -> Bytes {
  Bytes::from_array([
    self.bytes.to_byte(),
    (self.bytes >> 8).to_byte(),
    (self.bytes >> 16).to_byte(),
    (self.bytes >> 24).to_byte(),
  ]) +
  @utf8.encode(self.digest)
}

///|
fn NodeModelEvidenceFileReference::decode(
  body : Bytes,
  maximum : Int32,
) -> Self? {
  guard body.length() == MODEL_EVIDENCE_FILE_REFERENCE_BYTES else {
    return None
  }
  let bytes = body[0].to_int() |
    (body[1].to_int() << 8) |
    (body[2].to_int() << 16) |
    (body[3].to_int() << 24)
  let digest = @utf8.decode(body[4:]) catch { _ => return None }
  guard bytes > 0 && bytes <= maximum && model_evidence_hash_text(digest[:]) else {
    return None
  }
  Some({ bytes, digest, })
}

///|
fn model_evidence_file_name(key : String) -> String? {
  if key.has_prefix("sha256:") && model_evidence_hash_text(key[7:]) {
    return Some("leaf-" + key[7:].to_owned())
  }
  let prefix = "captured-input:sha256:"
  guard key.has_prefix(prefix) else { return None }
  let input = key[prefix.length():]
  guard input.length() == 136 &&
    input[64:72] == ":sha256:" &&
    model_evidence_hash_text(input[:64]) &&
    model_evidence_hash_text(input[72:]) else {
    return None
  }
  Some("input-" + input[:64].to_owned() + "-" + input[72:].to_owned())
}

///|
fn model_evidence_file_key(name : String) -> String? {
  let key = if name.has_prefix("leaf-") {
    "sha256:" + name[5:].to_owned()
  } else if name.has_prefix("input-") && name.length() == 135 && name[70] == '-' {
    "captured-input:sha256:" +
    name[6:70].to_owned() +
    ":sha256:" +
    name[71:].to_owned()
  } else {
    return None
  }
  guard model_evidence_file_name(key) == Some(name) else { return None }
  Some(key)
}

///|
fn ModelEvidenceFileLayout::file_name(self : Self, key : String) -> String? {
  match self {
    PublicationEvidenceFiles => model_evidence_file_name(key)
    OriginalModelStateFiles => {
      guard key.length() == ORIGINAL_MODEL_STATE_KEY_BYTES &&
        key[71] == ':' &&
        key[143] == ':' &&
        @publication.valid_contract_cid(key[:71].to_owned()) &&
        @publication.valid_contract_cid(key[72:143].to_owned()) &&
        @publication.valid_contract_cid(key[144:].to_owned()) else {
        return None
      }
      Some(key.replace(old=":", new="-"))
    }
  }
}

///|
fn ModelEvidenceFileLayout::file_key(self : Self, name : String) -> String? {
  match self {
    PublicationEvidenceFiles => model_evidence_file_key(name)
    OriginalModelStateFiles => {
      guard name.length() == ORIGINAL_MODEL_STATE_KEY_BYTES else { return None }
      let key = name.replace(old="-", new=":")
      guard self.file_name(key) == Some(name) else { return None }
      Some(key)
    }
  }
}

///|
#module("node:fs")
extern "js" fn node_create_model_evidence_directory(
  path : String,
  mode : Int32,
) -> Unit = "mkdirSync"

///|
extern "js" fn NodeContentFileMark::is_directory(self : Self) -> Bool = "value => value.isDirectory()"

///|
extern "js" fn NodeContentFileMark::is_file(self : Self) -> Bool = "value => value.isFile()"

///|
extern "js" fn node_open_model_evidence_file(path : String) -> Int32 =
  #|path => {
  #|  const fs = process.getBuiltinModule('node:fs');
  #|  return fs.openSync(path, fs.constants.O_RDONLY | fs.constants.O_NOFOLLOW);
  #|}

///|
#module("node:fs")
extern "js" fn node_read_model_evidence_bytes(
  fd : Int32,
  buffer : Bytes,
  offset : Int32,
  length : Int32,
) -> Int32 = "readSync"

///|
fn node_read_model_evidence_once(
  fd : Int32,
  buffer : Bytes,
  offset : Int32,
  length : Int32,
) -> Result[Int32, @node_journal.HostError] {
  @node_journal.attempt(() => {
    node_read_model_evidence_bytes(fd, buffer, offset, length)
  })
}

///|
#external
priv type NodeModelEvidenceDirectory

///|
#module("node:fs")
extern "js" fn node_open_model_evidence_directory(
  path : String,
) -> NodeModelEvidenceDirectory = "opendirSync"

///|
extern "js" fn NodeModelEvidenceDirectory::next(
  self : Self,
  entry : (String) -> String?,
) -> String? = "(dir, entry) => { const next = dir.readSync(); return next === null ? undefined : entry(next.name); }"

///|
extern "js" fn NodeModelEvidenceDirectory::close(self : Self) -> Unit = "dir => dir.closeSync()"

///|
fn node_model_evidence_file_failure() -> @node_journal.HostError {
  node_publication_coded_error("ModelEvidenceFileUnavailable")
}

///|
fn model_evidence_directory_exists(path : String) -> Bool {
  match @node_journal.attempt(() => node_content_mark_at(path)) {
    Ok(mark) if mark.is_directory() => true
    Err(cause) if node_content_missing(cause) => false
    _ => {
      @node_journal.abort_write(node_model_evidence_file_failure())
      false
    }
  }
}

///|
fn ensure_model_evidence_directory(parent : String, name : String) -> String {
  let path = node_content_path(parent, name)
  if !model_evidence_directory_exists(path) {
    node_create_model_evidence_directory(path, 0o700)
    node_content_sync_directory(parent)
  }
  path
}

///|
fn ClientNodeModelEvidenceFiles::pending(self : Self) -> String {
  node_content_path(self.root, "pending")
}

///|
fn ClientNodeModelEvidenceFiles::ensure_directories(self : Self) -> Unit {
  if self.state is EvidenceFilesUninitialized {
    ignore(
      ensure_model_evidence_directory(self.parent, self.layout.directory()),
    )
    ignore(ensure_model_evidence_directory(self.root, "pending"))
    self.state = EvidenceFilesReady
  }
}

///|
fn read_model_evidence_file_exact(
  fd : Int32,
  bytes : Int32,
  unavailable : @node_journal.HostError,
) -> Bytes {
  let mark = node_content_file_mark(fd)
  if !mark.is_file() || mark.size() != bytes.to_int64() {
    @node_journal.abort_write(unavailable)
  }
  let body = Bytes::make(bytes, b'\x00')
  match
    @physical.read_exact(fd, body, node_read_model_evidence_once, cause => {
      node_content_file_error_code(cause) == Some("EINTR")
    }) {
    Ok(_) => body
    Err(ShortRead) => {
      @node_journal.abort_write(unavailable)
      body
    }
    Err(ReadSystem(cause)) => {
      @node_journal.abort_write(cause)
      body
    }
  }
}

///|
fn sync_model_evidence_file(
  fd : Int32,
  body : Bytes,
  unavailable : @node_journal.HostError,
) -> Unit {
  node_write_file_all(fd, body[:], () => unavailable)
  node_content_sync(fd)
}

///|
fn remove_model_evidence_file(path : String) -> Unit {
  match @node_journal.attempt(() => node_content_unlink(path)) {
    Ok(_) => ()
    Err(cause) if node_content_missing(cause) => ()
    Err(cause) => @node_journal.abort_write(cause)
  }
}

///|
fn ClientNodeModelEvidenceFiles::discard_unpublished(
  self : Self,
  name : String,
) -> Unit {
  let selected = node_content_path(self.root, name)
  match @node_journal.attempt(() => node_content_mark_at(selected)) {
    Err(cause) if node_content_missing(cause) => ()
    Ok(mark) => {
      let pending = node_content_mark_at(
        node_content_path(self.pending(), name),
      )
      if !mark.is_file() ||
        !pending.is_file() ||
        mark.device() != pending.device() ||
        mark.inode() != pending.inode() {
        @node_journal.abort_write(node_model_evidence_file_failure())
      }
      node_content_unlink(selected)
    }
    Err(cause) => @node_journal.abort_write(cause)
  }
}

///|
extern "js" fn node_model_evidence_original_close_port() -> @node_sqlite.SqliteInspectionFileClose = "() => process.getBuiltinModule('node:fs').closeSync"

///|
fn ClientNodeModelEvidenceFiles::close_original_file(self : Self) -> Bool {
  guard self.original_file_close is Some(close) else { return true }
  if @node_journal.attempt(close) is Ok(_) {
    self.original_file_close = None
    true
  } else {
    false
  }
}

///|
fn[T] ClientNodeModelEvidenceFiles::with_file(
  self : Self,
  open : () -> Int32,
  operate : (Int32) -> T,
) -> Result[T, @node_journal.HostError] {
  if self.layout is PublicationEvidenceFiles {
    return @node_journal.attempt(() => {
      let fd = open()
      defer node_content_close(fd)
      operate(fd)
    })
  }
  let pending = node_publication_coded_error("PublicationStoreCleanupPending")
  guard self.original_file_close is None else { return Err(pending) }
  // Capture the close method before opening the descriptor. After a close
  // with no acknowledgement the retained operation must never reissue the
  // syscall on a descriptor number another operation could have reused.
  let port = node_model_evidence_original_close_port()
  @node_journal.attempt(open).bind(fd => {
    self.original_file_close = Some(
      @node_sqlite.client_retain_sqlite_inspection_file_close(fd, port),
    )
    let result = @node_journal.attempt(() => operate(fd))
    if self.close_original_file() {
      result
    } else {
      Err(pending)
    }
  })
}

///|
fn ClientNodeModelEvidenceFiles::read(
  self : Self,
  key : String,
  reference : NodeModelEvidenceFileReference,
  on_corrupt~ : () -> Unit = () => (),
) -> Result[Bytes, @node_journal.HostError] {
  let unavailable = node_model_evidence_file_failure()
  guard self.layout.file_name(key) is Some(name) else {
    return Err(unavailable)
  }
  self
  .with_file(
    () => node_open_model_evidence_file(node_content_path(self.root, name)),
    fd => read_model_evidence_file_exact(fd, reference.bytes, unavailable),
  )
  .bind(body => {
    if @sha.hex(body) == reference.digest {
      Ok(body)
    } else {
      on_corrupt()
      Err(unavailable)
    }
  })
}

///|
fn ClientNodeModelEvidenceFiles::read_committed(
  self : Self,
  rows : @node_journal.ReadRows,
  key : String,
  maximum : Int32,
  cover : (Int64) -> Bool,
  observe_reference~ : ((@publication_host.ClientJournalPhysicalExactRow) -> Unit)? = None,
  on_corrupt~ : () -> Unit = () => (),
  before_read~ : (Int32) -> Unit = _ => (),
) -> Bytes? {
  let read = client_bind_node_publication_read(
    rows.record_reader(),
    cover,
    None,
  )
  guard read.point(
      self.layout.record_namespace(),
      key,
      MODEL_EVIDENCE_FILE_REFERENCE_BYTES.to_int64(),
    )
    is Ok(Some(row)) &&
    row.revision == 0L &&
    NodeModelEvidenceFileReference::decode(
      row.body,
      maximum.min(self.record_maximum),
    )
    is Some(reference) &&
    cover(7L * reference.bytes.to_int64() + 512L) else {
    return None
  }
  before_read(reference.bytes)
  guard self.read(key, reference, on_corrupt~) is Ok(body) else { return None }
  if observe_reference is Some(observe) {
    observe({ namespace_name: self.layout.record_namespace(), row, })
  }
  Some(body)
}

///|
priv struct NodeModelEvidenceFilesWrite {
  files : ClientNodeModelEvidenceFiles
  pending : Array[String]
}

///|
fn ClientNodeModelEvidenceFiles::begin(
  self : Self,
) -> NodeModelEvidenceFilesWrite {
  { files: self, pending: [], }
}

///|
fn NodeModelEvidenceFilesWrite::stage(
  self : Self,
  key : String,
  body : Bytes,
) -> Result[Bytes, @node_journal.HostError] {
  guard !(self.files.state is EvidenceFilesCleanupPending) &&
    body.length() > 0 &&
    body.length() <= self.files.record_maximum &&
    self.files.layout.file_name(key) is Some(name) else {
    return Err(node_model_evidence_file_failure())
  }
  let directory = self.files.pending()
  let staged = node_content_path(directory, name)
  self.files.with_file(
    () => {
      self.files.ensure_directories()
      let fd = node_content_open(staged, "wx", 0o600)
      self.pending.push(name)
      fd
    },
    fd => {
      sync_model_evidence_file(fd, body, node_model_evidence_file_failure())
      let reference : NodeModelEvidenceFileReference = {
        bytes: body.length(),
        digest: @sha.hex(body),
      }
      reference.encode()
    },
  )
}

///|
fn NodeModelEvidenceFilesWrite::seal(
  self : Self,
) -> Result[Unit, @node_journal.HostError] {
  @node_journal.attempt(() => {
    let directory = self.files.pending()
    // Publish only after the pending names survive a crash. The Journal cannot
    // commit a reference until the final names are also durable.
    node_content_sync_directory(directory)
    for name in self.pending {
      node_content_link(
        node_content_path(directory, name),
        node_content_path(self.files.root, name),
      )
    }
    node_content_sync_directory(self.files.root)
  })
}

///|
fn NodeModelEvidenceFilesWrite::stage_removal(
  self : Self,
  key : String,
  reference : NodeModelEvidenceFileReference,
) -> Result[Unit, @node_journal.HostError] {
  let unavailable = node_model_evidence_file_failure()
  guard self.files.state is EvidenceFilesReady &&
    self.files.layout.file_name(key) is Some(name) else {
    return Err(unavailable)
  }
  let directory = self.files.pending()
  let selected = node_content_path(self.files.root, name)
  let pending = node_content_path(directory, name)
  self.files.with_file(() => node_open_model_evidence_file(selected), fd => {
    let original = node_content_file_mark(fd)
    let body = read_model_evidence_file_exact(fd, reference.bytes, unavailable)
    if @sha.hex(body) != reference.digest {
      @node_journal.abort_write(unavailable)
    }
    node_content_link(selected, pending)
    self.pending.push(name)
    let linked = node_content_mark_at(pending)
    if !linked.is_file() ||
      linked.device() != original.device() ||
      linked.inode() != original.inode() {
      @node_journal.abort_write(unavailable)
    }
  })
}

///|
fn NodeModelEvidenceFilesWrite::finish(
  self : Self,
  disposition : ModelEvidenceWriteDisposition,
) -> Unit {
  if self.pending.is_empty() || self.files.original_file_close is Some(_) {
    return
  }
  let directory = self.files.pending()
  let result = @node_journal.attempt(() => {
    // Make the removal of the published name durable before forgetting its
    // pending name. Otherwise a restart could lose the cleanup witness.
    if disposition is RemovePublishedEvidenceFiles {
      for name in self.pending {
        self.files.discard_unpublished(name)
      }
      node_content_sync_directory(self.files.root)
    }
    for name in self.pending {
      remove_model_evidence_file(node_content_path(directory, name))
    }
    node_content_sync_directory(directory)
  })
  if result is Ok(_) {
    self.pending.clear()
  } else {
    self.files.state = EvidenceFilesCleanupPending
  }
}

///|
fn ClientNodeModelEvidenceFiles::recover(
  self : Self,
  opening~ : (Int64, Int64)? = None,
  page~ : Int64? = None,
  fund~ : (Int64) -> Bool = _ => true,
) -> Bool {
  let pending = self.pending()
  let entries = node_open_model_evidence_directory(pending)
  if self.layout is OriginalModelStateFiles {
    self.recovery_directory = Some(entries)
  }
  defer {
    entries.close()
    self.recovery_directory = None
  }
  let mut opened_bytes = 0L
  let mut finished = false
  let limit = page.unwrap_or(self.capacity.objects + 1L)
  for count in 0L..<limit {
    guard entries.next(name => Some(name)) is Some(name) else {
      finished = true
      break
    }
    guard count < self.capacity.objects &&
      self.layout.file_key(name) is Some(key) else {
      @node_journal.abort_write(node_model_evidence_file_failure())
      return false
    }
    if opening is Some((max_wire, max_entries)) {
      // Admitted file names are ASCII, so code units are also physical bytes.
      opened_bytes += name.length().to_int64()
      if count >= max_entries || opened_bytes > max_wire {
        let issue = if count >= max_entries {
          "PublicationStoreBootstrapEntriesLimit"
        } else {
          "PublicationStoreBootstrapWireLimit"
        }
        @node_journal.abort_write(node_publication_coded_error(issue))
      }
    }
    let original = self.journal.read((rows, _) => {
      let read = client_bind_node_publication_read(
        rows.record_reader(),
        extent => extent <= MODEL_EVIDENCE_FILE_REFERENCE_BYTES.to_int64(),
        None,
      )
      read.point(
        self.layout.record_namespace(),
        key,
        MODEL_EVIDENCE_FILE_REFERENCE_BYTES.to_int64(),
      )
    })
    match original {
      Ok(Ok(None)) => {
        self.discard_unpublished(name)
        node_content_sync_directory(self.root)
      }
      Ok(Ok(Some(row))) if row.revision == 0L &&
        NodeModelEvidenceFileReference::decode(row.body, self.record_maximum)
        is Some(reference) &&
        fund(reference.bytes.to_int64()) &&
        self.read(key, reference) is Ok(_) => ()
      _ => {
        @node_journal.abort_write(node_model_evidence_file_failure())
        return false
      }
    }
    remove_model_evidence_file(node_content_path(pending, name))
  }
  node_content_sync_directory(pending)
  finished
}

///|
#export_name("clientBindNodeModelEvidenceFiles")
pub fn client_bind_node_model_evidence_files(
  journal : @node_journal.Journal,
  result_root : String,
  capacity : ClientNodePublicationCapacity,
) -> Result[ClientNodeModelEvidenceFiles, @node_journal.HostError] {
  bind_model_evidence_files(
    journal,
    result_root,
    capacity,
    PublicationEvidenceFiles,
  )
}

///|
fn bind_model_evidence_files(
  journal : @node_journal.Journal,
  parent : String,
  capacity : ClientNodePublicationCapacity,
  layout : ModelEvidenceFileLayout,
  opening~ : (Int64, Int64)? = None,
) -> Result[ClientNodeModelEvidenceFiles, @node_journal.HostError] {
  open_model_evidence_files(
    model_evidence_files(journal, parent, capacity, layout),
    opening~,
  )
}

///|
fn open_model_evidence_files(
  files : ClientNodeModelEvidenceFiles,
  opening~ : (Int64, Int64)? = None,
) -> Result[ClientNodeModelEvidenceFiles, @node_journal.HostError] {
  @node_journal.attempt(() => {
    files.require_recovery_directory_closed()
    if model_evidence_directory_exists(files.root) {
      if files.layout is OriginalModelStateFiles {
        assert_original_model_state_file_layout(files.root)
      }
      ignore(ensure_model_evidence_directory(files.root, "pending"))
      ignore(files.recover(opening~))
      files.state = EvidenceFilesReady
    }
    files
  })
}

///|
fn model_evidence_files(
  journal : @node_journal.Journal,
  parent : String,
  capacity : ClientNodePublicationCapacity,
  layout : ModelEvidenceFileLayout,
) -> ClientNodeModelEvidenceFiles {
  {
    root: node_content_path(parent, layout.directory()),
    parent,
    layout,
    record_maximum: layout.maximum(),
    capacity,
    journal,
    state: EvidenceFilesUninitialized,
    recovery_directory: None,
    original_file_close: None,
  }
}

///|
fn assert_original_model_state_file_layout(root : String) -> Unit {
  if !(@node_journal.attempt(() => {
      node_content_mark_at(node_content_path(root, "delivery-attempts.sqlite3"))
    })
    is Err(cause) &&
    node_content_missing(cause)) {
    @node_journal.abort_write(
      node_publication_coded_error("LegacyHostRootFormat"),
    )
  }
}

///|
let original_model_state_capacity : ClientNodePublicationCapacity = {
  bytes: 1_073_741_824L,
  objects: 100_000L,
}

///|
#export_name("clientPrepareNodeOriginalModelRecoveryFiles")
pub fn client_prepare_node_original_model_recovery_files(
  journal : @node_journal.Journal,
  checkpoints : String,
) -> ClientNodeModelEvidenceFiles {
  model_evidence_files(
    journal,
    checkpoints,
    original_model_state_capacity,
    OriginalModelStateFiles,
  )
}

///|
fn ClientNodeModelEvidenceFiles::require_recovery_directory_closed(
  self : Self,
) -> Unit {
  if self.recovery_directory is Some(_) || self.original_file_close is Some(_) {
    @node_journal.abort_write(
      node_publication_coded_error("PublicationStoreCleanupPending"),
    )
  }
}

///|
#export_name("clientCheckNodeOriginalModelRecoveryDirectory")
pub fn client_check_node_original_model_recovery_directory(
  files : ClientNodeModelEvidenceFiles,
) -> Result[Unit, @node_journal.HostError] {
  @node_journal.attempt(() => files.require_recovery_directory_closed())
}

///|
#export_name("clientCloseNodeOriginalModelRecoveryDirectory")
pub fn client_close_node_original_model_recovery_directory(
  files : ClientNodeModelEvidenceFiles,
) -> Bool {
  guard files.close_original_file() else { return false }
  match files.recovery_directory {
    None => true
    Some(directory) =>
      @node_journal.attempt(() => {
        directory.close()
        files.recovery_directory = None
      })
      is Ok(_)
  }
}

///|
#export_name("clientBindNodeOriginalModelStateFiles")
pub fn client_bind_node_original_model_state_files(
  files : ClientNodeModelEvidenceFiles,
  max_wire_bytes : Int64,
  max_entries : Int64,
) -> Result[ClientNodeModelEvidenceFiles, @node_journal.HostError] {
  let contract_bytes = @utf8.encode(original_model_store_contract_wire())
    .length()
    .to_int64()
  guard max_wire_bytes >= contract_bytes else {
    return Err(
      node_publication_coded_error("PublicationStoreBootstrapWireLimit"),
    )
  }
  guard files.layout is OriginalModelStateFiles else {
    return Err(node_model_evidence_file_failure())
  }
  open_model_evidence_files(
    files,
    opening=Some((max_wire_bytes - contract_bytes, max_entries)),
  )
}

///|
fn ClientNodeModelEvidenceFiles::reserve(
  self : Self,
  rows : @node_journal.WriteRows,
  amount : (Int64, Int64),
  max_reservations : Int64,
  fund~ : () -> Bool = () => true,
) -> Result[Unit, @model.ModelCallEntryJournalIssue] {
  reserve_node_model_file_capacity(
    rows,
    self.layout.record_namespace(),
    self.capacity,
    amount,
    max_reservations,
    fund,
  )
}

///|
fn reserve_node_model_file_capacity(
  rows : @node_journal.WriteRows,
  namespace_name : String,
  capacity : ClientNodePublicationCapacity,
  amount : (Int64, Int64),
  max_reservations : Int64,
  fund : () -> Bool,
) -> Result[Unit, @model.ModelCallEntryJournalIssue] {
  let key = "store"
  let (bytes, objects) = amount
  guard read_node_journal_capacity(rows, namespace_name) is Some(usage) &&
    !usage.records_present &&
    !usage.payload_bytes_present else {
    return Err(@model.ForeignOriginal)
  }
  let prior = observe_node_model_scope(delivery_read_loan(rows), {
    namespace_name,
    key,
  })
  let (before_bytes, before_objects, before_count) = match
    (usage.in_namespace, prior) {
    (None, None) => (0L, 0L, 0L)
    (Some(previous), Some(reservation)) if previous.count == 1L &&
      previous.bytes == reservation.bytes &&
      previous.objects == reservation.objects =>
      (previous.bytes, previous.objects, 1L)
    _ => return Err(@model.ForeignOriginal)
  }
  guard @capacity_arithmetic.journal_reservation_fits(
      (before_bytes, before_objects),
      amount,
      (capacity.bytes, capacity.objects),
    ) &&
    (before_count == 1L || usage.total < max_reservations) &&
    fund() else {
    return Err(@model.Limit)
  }
  let next_bytes = before_bytes + bytes
  let next_objects = before_objects + objects
  if before_count == 0L {
    insert_node_delivery_reservation(
      rows, namespace_name, key, next_bytes, next_objects,
    )
    insert_node_delivery_namespace_usage(
      rows, namespace_name, next_bytes, next_objects, 1L,
    )
    advance_node_delivery_total(rows, usage.total, usage.total + 1L)
  } else {
    replace_node_journal_reservation(
      rows, namespace_name, key, before_bytes, before_objects, next_bytes, next_objects,
    )
    advance_node_delivery_namespace_usage(
      rows, namespace_name, before_bytes, before_objects, 1L, next_bytes, next_objects,
      1L,
    )
  }
  Ok(())
}
