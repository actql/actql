///|
#module("node:path")
extern "js" fn node_content_path(parent : String, name : String) -> String = "join"

///|
#module("node:fs")
extern "js" fn node_content_open(
  path : String,
  flags : String,
  mode : Int32,
) -> Int32 = "openSync"

///|
#module("node:fs")
extern "js" fn node_content_close(fd : Int32) -> Unit = "closeSync"

///|
#module("node:fs")
extern "js" fn node_content_fsync(fd : Int32) -> Unit = "fsyncSync"

///|
fn node_content_sync_once(fd : Int32) -> Result[Unit, @node_journal.HostError] {
  @node_journal.attempt(() => node_content_fsync(fd))
}

///|
extern "js" fn node_content_file_error_code(
  cause : @node_journal.HostError,
) -> String? = "cause => cause?.code"

///|
fn node_content_sync(fd : Int32) -> Unit {
  match
    @physical.sync_handle(fd, node_content_sync_once, cause => {
      node_content_file_error_code(cause) == Some("EINTR")
    }) {
    Ok(_) => ()
    Err(cause) => @node_journal.abort_write(cause)
  }
}

///|
#module("node:fs")
extern "js" fn node_content_unlink(path : String) -> Unit = "unlinkSync"

///|
pub(all) struct ClientNodePublicationCapacity {
  bytes : Int64
  objects : Int64
}

///|
struct ClientNodeGeneratedContentStore {
  journal : @node_journal.Journal
  root : String
  authority : String
  remaining_capacity : () -> ClientNodePublicationCapacity
  max_reservations : Int64
  current : () -> Unit
}

///|
#export_name("clientBindNodeGeneratedContentStore")
pub fn client_bind_node_generated_content_store(
  journal : @node_journal.Journal,
  root : String,
  authority : String,
  remaining_capacity : () -> ClientNodePublicationCapacity,
  max_reservations : Int64,
  current : () -> Unit,
) -> ClientNodeGeneratedContentStore {
  { journal, root, authority, remaining_capacity, max_reservations, current, }
}

///|
let node_content_namespace : String = @publication_host.CLIENT_CAPTURED_CONTENT_NAMESPACE

///|
let node_content_quota_namespace = "publication_payload"

///|
let node_content_record_limit = 65536

///|
#external
priv type NodeContentFileMark

///|
extern "js" fn node_content_file_mark(fd : Int32) -> NodeContentFileMark =
  #|fd => process.getBuiltinModule("node:fs").fstatSync(fd, {bigint: true})

///|
extern "js" fn node_content_mark_at(path : String) -> NodeContentFileMark =
  #|path => process.getBuiltinModule("node:fs").lstatSync(path, {bigint: true})

///|
extern "js" fn NodeContentFileMark::device(self : Self) -> Int64 = "mark => mark.dev"

///|
extern "js" fn NodeContentFileMark::inode(self : Self) -> Int64 = "mark => mark.ino"

///|
extern "js" fn NodeContentFileMark::size(self : Self) -> Int64 = "mark => mark.size"

///|
#module("node:fs")
extern "js" fn node_content_link(from : String, to : String) -> Unit = "linkSync"

///|
extern "js" fn node_content_missing(cause : @node_journal.HostError) -> Bool =
  #|cause => cause?.code === 'ENOENT'

///|
extern "js" fn node_content_usage(
  rows : @node_journal.WriteRows,
  namespace_name : String,
  visit : (Bool, Int64, Int64, Int64, Int64) -> Unit,
) -> Unit =
  #|(rows, namespace, visit) => {
  #|  const usage = rows.namespaceUsage(namespace);
  #|  const total = rows.storeUsage(1n);
  #|  visit(usage !== undefined, usage?.bytes ?? 0n, usage?.objects ?? 0n,
  #|    usage?.reservations ?? 0n, total.reservations);
  #|}

///|
extern "js" fn node_content_add_reservation(
  rows : @node_journal.WriteRows,
  namespace_name : String,
  key : String,
  bytes : Int64,
) -> Unit = "(rows, namespace, key, bytes) => rows.insertReservation({namespace, key}, {bytes, objects: 1n})"

///|
extern "js" fn node_content_resize_reservation(
  rows : @node_journal.WriteRows,
  namespace_name : String,
  key : String,
  before : Int64,
  after : Int64,
) -> Unit = "(rows, namespace, key, before, after) => rows.replaceReservation({namespace, key}, {bytes: before, objects: 1n}, {bytes: after, objects: 1n})"

///|
extern "js" fn node_content_remove_reservation(
  rows : @node_journal.WriteRows,
  namespace_name : String,
  key : String,
  bytes : Int64,
) -> Unit = "(rows, namespace, key, bytes) => rows.removeReservation({namespace, key}, {bytes, objects: 1n})"

///|
extern "js" fn node_content_insert_usage(
  rows : @node_journal.WriteRows,
  namespace_name : String,
  bytes : Int64,
  objects : Int64,
  reservations : Int64,
) -> Unit = "(rows, namespace, bytes, objects, reservations) => rows.insertNamespaceUsage(namespace, {bytes, objects, reservations})"

///|
extern "js" fn node_content_replace_usage(
  rows : @node_journal.WriteRows,
  namespace_name : String,
  bytes : Int64,
  objects : Int64,
  reservations : Int64,
  next_bytes : Int64,
  next_objects : Int64,
  next_reservations : Int64,
) -> Unit =
  #|(rows, namespace, bytes, objects, reservations, nextBytes, nextObjects, nextReservations) =>
  #|  rows.replaceNamespaceUsage(namespace, {bytes, objects, reservations},
  #|    {bytes: nextBytes, objects: nextObjects, reservations: nextReservations})

///|
extern "js" fn node_content_replace_total(
  rows : @node_journal.WriteRows,
  count : Int64,
  next : Int64,
) -> Unit =
  #|(rows, count, next) => rows.replaceStoreUsage(1n,
  #|  {reservations: count, records: null, payloadBytes: null},
  #|  {reservations: next, records: null, payloadBytes: null})

///|
fn node_content_refusal() -> @node_journal.HostError {
  node_publication_coded_error("LocalGeneratedContentUnavailable")
}

///|
fn node_content_abort() -> Unit {
  @node_journal.abort_write(node_content_refusal())
}

///|
struct ClientNodeGeneratedContentHolding {
  store : ClientNodeGeneratedContentStore
  holding : String
  encoder : @publication.ContentByteEncoder
  plan : @publication_host.ClientCapturedContentStoragePlan
  max_bytes : Int64
  mut written : Int64
  mut reserved : Int64?
  mut fd : Int32?
  mut file : NodeContentFileMark?
  mut staged : Bool
  mut linked : Bool
  mut final_record : (Bytes, Bytes)?
}

///|
#export_name("clientPrepareNodeGeneratedContent")
pub fn client_prepare_node_generated_content(
  store : ClientNodeGeneratedContentStore,
  run : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  encoder : @publication.ContentByteEncoder,
) -> Result[ClientNodeGeneratedContentHolding, @node_journal.HostError] {
  guard @publication_host.client_serialization_byte_holding_cid(
      run,
      definition,
      store.authority,
    )
    is Some(holding) else {
    return Err(node_content_refusal())
  }
  // The original cell can be pending before an admitted reference exists.
  guard @publication_host.prepare_client_captured_content_storage(
      holding, "", node_content_record_limit,
    )
    is Ok(plan) else {
    return Err(node_content_refusal())
  }
  let (_, max_bytes) = @publication.content_byte_generation_limits(encoder)
  Ok({
    store,
    holding,
    encoder,
    plan,
    max_bytes: max_bytes.to_int64(),
    written: 0L,
    reserved: None,
    fd: None,
    file: None,
    staged: false,
    linked: false,
    final_record: None,
  })
}

///|
fn ClientNodeGeneratedContentHolding::write(
  self : ClientNodeGeneratedContentHolding,
  change : (@node_journal.WriteRows) -> Unit,
  confirm : (@node_journal.ReadRows) -> Bool,
) -> Result[Unit, @node_journal.HostError] {
  @node_journal.attempt(self.store.current).bind(_ => {
    match self.store.journal.write((rows, _) => change(rows), () => ()) {
      Ok(_) => Ok(())
      Err(cause) =>
        match self.store.journal.recover(cause, confirm) {
          Ok(true) => Ok(())
          _ => Err(cause)
        }
    }
  })
}

///|
fn ClientNodeGeneratedContentHolding::resize(
  self : ClientNodeGeneratedContentHolding,
  rows : @node_journal.WriteRows,
  used : Int64,
  objects : Int64,
  count : Int64,
  before : Int64,
  after : Int64,
) -> Unit {
  guard @capacity_arithmetic.journal_reservation_totals_after(
      (count, used, objects),
      Some((before, 1L)),
      Some((after, 1L)),
    )
    is Ok((next_count, next_bytes, next_objects)) else {
    node_content_abort()
    return
  }
  node_content_resize_reservation(
    rows,
    node_content_quota_namespace,
    self.plan.quota_key,
    before,
    after,
  )
  node_content_replace_usage(
    rows, node_content_quota_namespace, used, objects, count, next_bytes, next_objects,
    next_count,
  )
}

///|
fn ClientNodeGeneratedContentHolding::reserve(
  self : ClientNodeGeneratedContentHolding,
  required : Int64,
) -> Result[Unit, @node_journal.HostError] {
  let before = self.reserved.unwrap_or(0L)
  if self.reserved is Some(_) && required <= before {
    return Ok(())
  }
  let wanted = Int64::min(self.max_bytes, Int64::max(required, 2L * before))
  let mut reserved = required
  self
  .write(
    rows => {
      node_content_usage(rows, node_content_quota_namespace, (
        present,
        used,
        objects,
        count,
        total,
      ) => {
        let capacity = (self.store.remaining_capacity)()
        guard @capacity_arithmetic.journal_reservation_fits(
          (used, objects),
          (required - before, if self.reserved is None { 1L } else { 0L }),
          (capacity.bytes, capacity.objects),
        ) else {
          @node_journal.abort_write(
            node_publication_coded_error("PublicationStoreCapacity"),
          )
          return
        }
        // Allocate spare room when available without refusing a smaller write
        // that still fits. Return any unused bytes at seal.
        reserved = before + Int64::min(wanted - before, capacity.bytes - used)
        if self.reserved is Some(_) {
          self.resize(rows, used, objects, count, before, reserved)
          return
        }
        guard @capacity_arithmetic.journal_reservation_fits(
          (total, 0L),
          (1L, 0L),
          (self.store.max_reservations, 0L),
        ) else {
          @node_journal.abort_write(
            node_publication_coded_error("PublicationStoreCapacity"),
          )
          return
        }
        guard @capacity_arithmetic.journal_reservation_totals_after(
            (count, used, objects),
            None,
            Some((reserved, 1L)),
          )
          is Ok((next_count, next_bytes, next_objects)) else {
          node_content_abort()
          return
        }
        node_content_add_reservation(
          rows,
          node_content_quota_namespace,
          self.plan.quota_key,
          reserved,
        )
        if present {
          node_content_replace_usage(
            rows, node_content_quota_namespace, used, objects, count, next_bytes,
            next_objects, next_count,
          )
        } else {
          node_content_insert_usage(
            rows, node_content_quota_namespace, next_bytes, next_objects, next_count,
          )
        }
        node_content_replace_total(rows, total, total + 1L)
        rows.insert(node_content_namespace, self.holding, self.plan.pending)
      })
    },
    rows => {
      rows.matches_exact(
        node_content_namespace,
        self.holding,
        0L,
        self.plan.pending,
      ) &&
      node_read_publication_reservation(
        rows,
        node_content_quota_namespace,
        self.plan.quota_key,
        None,
        (bytes, objects) => Some({ bytes, objects, }),
      )
      is Some(capacity) &&
      capacity.bytes == reserved &&
      capacity.objects == 1L
    },
  )
  .map(_ => self.reserved = Some(reserved))
}

///|
fn ClientNodeGeneratedContentHolding::open_staging(
  self : ClientNodeGeneratedContentHolding,
) -> Int32 {
  if self.fd is Some(fd) {
    return fd
  }
  let fd = node_content_open(
    node_content_path(self.store.root, self.plan.staging_name),
    "wx",
    0o600,
  )
  self.fd = Some(fd)
  self.staged = true
  self.file = Some(node_content_file_mark(fd))
  fd
}

///|
fn ClientNodeGeneratedContentHolding::close_staging(
  self : ClientNodeGeneratedContentHolding,
) -> Unit {
  if self.fd is Some(fd) {
    self.fd = None
    node_content_close(fd)
  }
}

///|
#module("node:fs")
extern "js" fn node_write_content_block(
  fd : Int32,
  body : Bytes,
  offset : Int32,
  length : Int32,
) -> Int32 = "writeSync"

///|
fn node_write_file_once(
  fd : Int32,
  body : Bytes,
  offset : Int32,
  length : Int32,
) -> Result[Int32, @node_journal.HostError] {
  @node_journal.attempt(() => node_write_content_block(fd, body, offset, length))
}

///|
fn node_write_file_all(
  fd : Int32,
  bytes : BytesView,
  unavailable : () -> @node_journal.HostError,
) -> Unit {
  match @physical.write_all(fd, bytes, node_write_file_once) {
    Ok(_) => ()
    Err(System(cause)) => @node_journal.abort_write(cause)
    Err(NoProgress) => @node_journal.abort_write(unavailable())
  }
}

///|
fn ClientNodeGeneratedContentHolding::append(
  self : ClientNodeGeneratedContentHolding,
  bytes : BytesView,
) -> Result[Unit, @node_journal.HostError] {
  let required = self.written + bytes.length().to_int64()
  self
  .reserve(required)
  .bind(_ => {
    @node_journal.attempt(() => {
      let fd = self.open_staging()
      node_write_file_all(fd, bytes, node_content_refusal)
      self.written = required
    })
  })
}

///|
fn ClientNodeGeneratedContentHolding::same_file(
  self : ClientNodeGeneratedContentHolding,
  observed : NodeContentFileMark,
) -> Bool {
  self.file is Some(original) &&
  original.device() == observed.device() &&
  original.inode() == observed.inode()
}

///|
fn node_content_sync_directory(path : String) -> Unit {
  let fd = node_content_open(path, "r", 0)
  defer node_content_close(fd)
  node_content_sync(fd)
}

///|
fn ClientNodeGeneratedContentHolding::seal_file(
  self : ClientNodeGeneratedContentHolding,
  wire : String,
) -> Result[Bytes, @node_journal.HostError] {
  let root = self.store.root
  let staged = node_content_path(root, self.plan.staging_name)
  let destination = node_content_path(root, self.plan.file_name)
  @node_journal.attempt(() => {
    node_content_sync(self.open_staging())
    self.close_staging()
    node_content_link(staged, destination)
    self.linked = true
    node_content_unlink(staged)
    self.staged = false
    node_content_sync_directory(root)
    node_content_mark_at(destination)
  }).bind(mark => {
    guard self.same_file(mark) &&
      mark.size() == self.written &&
      @publication_host.client_captured_content_custody_body(
        self.holding,
        wire,
        SealedContent(
          (
            mark.device().to_string(),
            mark.inode().to_string(),
            mark.size().to_string(),
          ),
        ),
        node_content_record_limit,
      )
      is Some(body) else {
      return Err(node_content_refusal())
    }
    Ok(body)
  })
}

///|
#export_name("clientPersistNodeGeneratedContent")
pub fn ClientNodeGeneratedContentHolding::client_persist_node_generated_content(
  self : ClientNodeGeneratedContentHolding,
  candidate : @publication.GeneratedContentReference,
  available : () -> Bool,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  max_text_units : Int32,
) -> Result[@admitted.CheckedValue, @node_journal.HostError] {
  let (authority, _, _, size) = @publication.generated_content_reference_storage(
    candidate,
  )
  guard authority == self.store.authority &&
    size.to_int64() == self.written &&
    @publication.generated_content_reference_completion_for(
      candidate,
      self.encoder,
    )
    is Some(_) else {
    return Err(node_content_refusal())
  }
  let wire = @publication.generated_content_reference_wire(candidate)
  guard @publication_host.client_captured_content_custody_body(
      self.holding,
      wire,
      RetiredContent,
      node_content_record_limit,
    )
    is Some(retired) else {
    return Err(node_content_refusal())
  }
  self
  .reserve(self.written)
  .bind(_ => self.seal_file(wire))
  .bind(body => {
    let before = self.reserved.unwrap_or(0L)
    self
    .write(
      rows => {
        let writer = rows.record_writer()
        if !writer.matches(node_content_namespace, self.holding, {
            revision: 0L,
            body: self.plan.pending,
          }) ||
          !writer.stage(node_content_namespace, self.holding, Some(0L), body) {
          node_content_abort()
        }
        if before != self.written {
          node_content_usage(rows, node_content_quota_namespace, (
            _,
            used,
            objects,
            count,
            _,
          ) => self.resize(rows, used, objects, count, before, self.written))
        }
      },
      rows => rows.matches_exact(node_content_namespace, self.holding, 1L, body),
    )
    .map(_ => {
      self.reserved = Some(self.written)
      self.final_record = Some((body, retired))
    })
  })
  .bind(_ => {
    let issuer = @admitted.bind_reference_issuer(
      (_, observed) => observed == wire && available(),
      observed => observed == wire && available(),
    )
    @publication.issue_generated_content_reference(candidate, issuer, {
      max_bytes,
      max_nodes,
      max_depth,
      max_text_units,
    }).map_err(_ => node_content_refusal())
  })
}

///|
fn ClientNodeGeneratedContentHolding::remove_file(
  self : ClientNodeGeneratedContentHolding,
  name : String,
) -> Unit {
  let path = node_content_path(self.store.root, name)
  match @node_journal.attempt(() => node_content_mark_at(path)) {
    Ok(mark) if self.same_file(mark) => node_content_unlink(path)
    Err(cause) if node_content_missing(cause) => ()
    _ => node_content_abort()
  }
}

///|
fn release_node_content_reservation(
  rows : @node_journal.WriteRows,
  key : String,
  bytes : Int64,
) -> Unit {
  node_content_usage(rows, node_content_quota_namespace, (
    present,
    used_bytes,
    objects,
    count,
    total,
  ) => {
    guard present &&
      used_bytes >= bytes &&
      objects >= 1L &&
      count >= 1L &&
      total >= 1L &&
      (count != 1L || (used_bytes == bytes && objects == 1L)) else {
      node_content_abort()
      return
    }
    guard @capacity_arithmetic.journal_reservation_totals_after(
        (count, used_bytes, objects),
        Some((bytes, 1L)),
        None,
      )
      is Ok((next_count, next_bytes, next_objects)) else {
      node_content_abort()
      return
    }
    node_content_remove_reservation(
      rows, node_content_quota_namespace, key, bytes,
    )
    if next_count == 0L {
      node_content_remove_usage(
        rows, node_content_quota_namespace, used_bytes, objects,
      )
    } else {
      node_content_replace_usage(
        rows, node_content_quota_namespace, used_bytes, objects, count, next_bytes,
        next_objects, next_count,
      )
    }
    node_content_replace_total(rows, total, total - 1L)
  })
}

///|
extern "js" fn node_content_remove_usage(
  rows : @node_journal.WriteRows,
  namespace_name : String,
  bytes : Int64,
  objects : Int64,
) -> Unit = "(rows, namespace, bytes, objects) => rows.removeNamespaceUsage(namespace, {bytes, objects, reservations: 1n})"

///|
// The Write loan already exposes the same reservation reader within its original transaction.
extern "js" fn node_content_write_as_read(
  rows : @node_journal.WriteRows,
) -> @node_journal.ReadRows = "rows => rows"

///|
fn unlink_unfinished_node_content(path : String) -> Unit {
  if @node_journal.attempt(() => node_content_unlink(path)) is Err(cause) &&
    !node_content_missing(cause) {
    @node_journal.abort_write(cause)
  }
}

///|
/// Retire unsealed holdings under the retained publisher's exclusive opening
/// and original SQLite Write. An interrupted cleanup still has its reservation.
#export_name("clientRecoverNodeGeneratedContent")
pub fn client_recover_node_generated_content(
  journal : @node_journal.Journal,
  root : String,
) -> Result[Unit, @node_journal.HostError] {
  journal
  .write(
    (rows, _) => {
      let writer = rows.record_writer()
      let next = writer.scan_pending_content(node_content_record_limit)
      let mut last = ""
      while true {
        let (holding, body) = match next(last) {
          Ok(Some(value)) => value
          Ok(None) => break
          Err(_) => {
            node_content_abort()
            return
          }
        }
        guard @publication_host.client_pending_captured_content_storage(
            holding, body, node_content_record_limit,
          )
          is Some(plan) &&
          node_read_publication_reservation(
            node_content_write_as_read(rows),
            node_content_quota_namespace,
            plan.quota_key,
            None,
            (bytes, objects) => Some({ bytes, objects, }),
          )
          is Some(capacity) &&
          capacity.objects == 1L else {
          node_content_abort()
          return
        }
        guard writer.stage(
          node_content_namespace,
          holding,
          Some(0L),
          plan.retired,
        ) else {
          node_content_abort()
          return
        }
        release_node_content_reservation(rows, plan.quota_key, capacity.bytes)
        unlink_unfinished_node_content(
          node_content_path(root, plan.staging_name),
        )
        unlink_unfinished_node_content(node_content_path(root, plan.file_name))
        last = holding
      }
      if last != "" {
        node_content_sync_directory(root)
      }
    },
    () => (),
  )
  .map(_ => ())
}

///|
#export_name("clientRetireNodeGeneratedContent")
pub fn ClientNodeGeneratedContentHolding::client_retire_node_generated_content(
  self : ClientNodeGeneratedContentHolding,
) -> Result[Unit, @node_journal.HostError] {
  guard self.reserved is Some(bytes) else { return Ok(()) }
  let (revision, original, retired) = match self.final_record {
    Some((body, retired)) => (1L, body, retired)
    None => (0L, self.plan.pending, self.plan.retired)
  }
  self
  .write(
    rows => {
      self.close_staging()
      let writer = rows.record_writer()
      if !writer.matches(node_content_namespace, self.holding, {
          revision,
          body: original,
        }) {
        node_content_abort()
      }
      if self.staged {
        self.remove_file(self.plan.staging_name)
      }
      if self.linked {
        self.remove_file(self.plan.file_name)
      }
      if self.staged || self.linked {
        node_content_sync_directory(self.store.root)
        self.staged = false
        self.linked = false
      }
      release_node_content_reservation(rows, self.plan.quota_key, bytes)
      if !writer.stage(
          node_content_namespace,
          self.holding,
          Some(revision),
          retired,
        ) {
        node_content_abort()
      }
    },
    rows => {
      rows.matches_exact(
        node_content_namespace,
        self.holding,
        revision + 1L,
        retired,
      )
    },
  )
  .map(_ => self.reserved = None)
}
