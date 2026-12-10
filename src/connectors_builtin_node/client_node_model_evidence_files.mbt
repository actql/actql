///|
const MODEL_EVIDENCE_FILE_REFERENCE_BYTES = 68

///|
struct ClientNodeModelEvidenceFiles {
  root : String
  result_root : String
  capacity : ClientNodePublicationCapacity
  journal : @node_journal.Journal
  mut state : ModelEvidenceFileStoreState
}

///|
priv enum ModelEvidenceFileStoreState {
  EvidenceFilesUninitialized
  EvidenceFilesReady
  EvidenceFilesCleanupPending
}

///|
priv enum ModelEvidenceWriteDisposition {
  KeepCommittedEvidenceFiles
  DiscardUncommittedEvidenceFiles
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
fn ClientNodeModelEvidenceFiles::read(
  self : Self,
  key : String,
  reference : NodeModelEvidenceFileReference,
) -> Result[Bytes, @node_journal.HostError] {
  let unavailable = node_model_evidence_file_failure()
  guard model_evidence_file_name(key) is Some(name) else {
    return Err(unavailable)
  }
  @node_journal.attempt(() => {
    let fd = node_open_model_evidence_file(node_content_path(self.root, name))
    defer node_content_close(fd)
    let mark = node_content_file_mark(fd)
    if !mark.is_file() || mark.size() != reference.bytes.to_int64() {
      @node_journal.abort_write(unavailable)
    }
    let body = Bytes::make(reference.bytes, b'\x00')
    for offset = 0; offset < reference.bytes; {
      let received = node_read_model_evidence_bytes(
        fd,
        body,
        offset,
        reference.bytes - offset,
      )
      if received <= 0 {
        @node_journal.abort_write(unavailable)
      }
      continue offset + received
    }
    if @sha.hex(body) != reference.digest {
      @node_journal.abort_write(unavailable)
    }
    body
  })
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
    model_evidence_file_name(key) is Some(name) else {
    return Err(node_model_evidence_file_failure())
  }
  let directory = self.files.pending()
  let staged = node_content_path(directory, name)
  @node_journal.attempt(() => {
    if self.files.state is EvidenceFilesUninitialized {
      ignore(
        ensure_model_evidence_directory(
          self.files.result_root,
          ".model-evidence",
        ),
      )
      ignore(ensure_model_evidence_directory(self.files.root, "pending"))
      self.files.state = EvidenceFilesReady
    }
    let fd = node_content_open(staged, "wx", 0o600)
    self.pending.push(name)
    defer node_content_close(fd)
    for offset = 0; offset < body.length(); {
      let written = node_write_content_block(
        fd,
        body,
        offset,
        body.length() - offset,
      )
      if written <= 0 {
        @node_journal.abort_write(node_model_evidence_file_failure())
      }
      continue offset + written
    }
    node_content_sync(fd)
    let reference : NodeModelEvidenceFileReference = {
      bytes: body.length(),
      digest: @sha.hex(body),
    }
    reference.encode()
  })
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
fn NodeModelEvidenceFilesWrite::finish(
  self : Self,
  disposition : ModelEvidenceWriteDisposition,
) -> Unit {
  if self.pending.is_empty() {
    return
  }
  let directory = self.files.pending()
  let result = @node_journal.attempt(() => {
    // Make the removal of the published name durable before forgetting its
    // pending name. Otherwise a restart could lose the cleanup witness.
    if disposition is DiscardUncommittedEvidenceFiles {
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
fn ClientNodeModelEvidenceFiles::recover(self : Self) -> Unit {
  let pending = self.pending()
  let entries = node_open_model_evidence_directory(pending)
  defer entries.close()
  for count = 0L
      entries.next(name => Some(name)) is Some(name)
      count = count + 1L {
    guard count < self.capacity.objects &&
      model_evidence_file_key(name) is Some(key) else {
      @node_journal.abort_write(node_model_evidence_file_failure())
      return
    }
    let original = self.journal.read((rows, _) => {
      let read = client_bind_node_publication_read(
        rows.record_reader(),
        extent => extent <= MODEL_EVIDENCE_FILE_REFERENCE_BYTES.to_int64(),
        None,
      )
      read.point(
        model_evidence_namespace,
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
        NodeModelEvidenceFileReference::decode(
          row.body,
          @publication.private_evidence_record_bytes(
            @publication.ModelInput.limit(),
            extent=@publication.ModelInput,
          ).unwrap(),
        )
        is Some(reference) &&
        self.read(key, reference) is Ok(_) => ()
      _ => {
        @node_journal.abort_write(node_model_evidence_file_failure())
        return
      }
    }
    remove_model_evidence_file(node_content_path(pending, name))
  }
  node_content_sync_directory(pending)
}

///|
#export_name("clientBindNodeModelEvidenceFiles")
pub fn client_bind_node_model_evidence_files(
  journal : @node_journal.Journal,
  result_root : String,
  capacity : ClientNodePublicationCapacity,
) -> Result[ClientNodeModelEvidenceFiles, @node_journal.HostError] {
  @node_journal.attempt(() => {
    let root = node_content_path(result_root, ".model-evidence")
    let files : ClientNodeModelEvidenceFiles = {
      root,
      result_root,
      capacity,
      journal,
      state: EvidenceFilesUninitialized,
    }
    if model_evidence_directory_exists(root) {
      ignore(ensure_model_evidence_directory(root, "pending"))
      files.recover()
      files.state = EvidenceFilesReady
    }
    files
  })
}

///|
fn ClientNodeModelEvidenceFiles::reserve(
  self : Self,
  rows : @node_journal.WriteRows,
  amount : (Int64, Int64),
  max_reservations : Int64,
  fund~ : () -> Bool = () => true,
) -> Result[Unit, @model.ModelCallEntryJournalIssue] {
  let namespace_name = model_evidence_namespace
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
      (self.capacity.bytes, self.capacity.objects),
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
