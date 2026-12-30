///|
/// This is the physical backing of the existing task finalization scope.
/// The common DAG keeps the checked slot, carrier and next-task decision.
struct NativeLocalCarrierSnapshots {
  store : @publication_store.Store
  run : @publication.PublicationContract
  pending : Map[Int32, @publication_store.NativeCarrierSnapshotStage]
}

///|
pub fn NativeLocalCarrierSnapshots::new(
  store : @publication_store.Store,
  run : @publication.PublicationContract,
) -> NativeLocalCarrierSnapshots {
  { store, run, pending: Map([]), }
}

///|
fn native_local_carrier_snapshot_ports(
  store : @publication_store.Store?,
  definition : @publication.PublicationContract,
  local_module : @local_driver.LocalDispatchModule?,
  graph_snapshots : Bool,
  relation_snapshots : @set.Set[Int32],
) -> (
  (Int32) -> @local.LocalCarrierSnapshotStorage?,
  NativeLocalCarrierSnapshots,
)? {
  guard store is Some(store) && store.uses_combined_publication() else {
    return None
  }
  let carrier_snapshots = local_module
    .map(@local_driver.local_dispatch_has_carrier_path)
    .unwrap_or(false)
  if !graph_snapshots && !carrier_snapshots && relation_snapshots.is_empty() {
    return None
  }
  let snapshots = NativeLocalCarrierSnapshots::new(store, definition)
  Some(
    (
      index => {
        let required_relation = relation_snapshots.contains(index)
        if graph_snapshots ||
          required_relation ||
          local_module
          .map(installed => {
            @local_driver.local_dispatch_carrier_path(installed, index)
          })
          .unwrap_or(false) {
          Some(snapshots.task(index, required_relation~))
        } else {
          None
        }
      },
      snapshots,
    ),
  )
}

///|
pub fn NativeLocalCarrierSnapshots::task(
  self : Self,
  checked_task : Int32,
  required_relation~ : Bool = false,
) -> @local.LocalCarrierSnapshotStorage {
  {
    required_relation,
    released: () => {
      self.pending
      .get(checked_task)
      .map(stage => stage.release_confirmed())
      .unwrap_or(true)
    },
    round_trip: (operation, current) => {
      self.with_stage(checked_task, operation.maximum_bytes, current, stage => {
        round_trip_local_carrier_stage(stage, operation, current)
      })
    },
    round_trip_relation: (operation, current) => {
      self.with_stage(checked_task, operation.frames.maxBytes, current, stage => {
        round_trip_local_relation_stage(stage, operation, current)
      })
    },
  }
}

///|
fn NativeLocalCarrierSnapshots::with_stage(
  self : Self,
  checked_task : Int32,
  maximum_bytes : Int32,
  current : () -> Bool,
  use_stage : (@publication_store.NativeCarrierSnapshotStage) -> Result[
    Unit,
    @local.LocalValuesExecutionIssue,
  ],
) -> Result[Unit, @local.LocalValuesExecutionIssue] {
  if !current() {
    return Err(@local.Fenced)
  }
  if self.pending.contains(checked_task) {
    return Err(@local.Driver(CarrierSnapshot(SnapshotAlreadyClaimed)))
  }
  let stage = match
    self.store.prepare_carrier_snapshot_stage(
      self.run,
      checked_task,
      maximum_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(native_carrier_store_issue(issue))
  }
  self.pending[checked_task] = stage
  use_stage(stage).map(_ => ignore(self.pending.remove(checked_task)))
}

///|
/// A stop retries only physical returns of the already acquired stages.
pub fn NativeLocalCarrierSnapshots::retry_cleanup(self : Self) -> Bool {
  let mut returned = true
  for _, stage in self.pending {
    if stage.release() is Err(_) {
      returned = false
    }
  }
  if returned {
    self.pending.clear()
  }
  returned
}

///|
/// Return the physical stages on their existing Store. A work that has
/// already returned its Journal Read lends only the returned-execution Read
/// for that return, then restores the same cleanup frame for its other children.
fn NativeLocalCarrierSnapshots::retry_cleanup_in_original_operation(
  self : Self,
  operation : NativeLocalStoreOperation,
) -> Bool {
  if self.pending.is_empty() {
    return true
  }
  let receiver = operation.receiver
  guard operation.bridge is Some(bridge) &&
    self.store.matches_original_operation(bridge) else {
    return false
  }
  let capture = receiver.capture
  if capture.original_read_is_entered() {
    return self.retry_cleanup()
  }
  guard receiver.domain is StoreBusinessDomain(execution) &&
    receiver.original is Some(original) &&
    operation.pending_scope() is Ok(false) &&
    original.host.observe_domain_retained_execution_cleanup_scope(execution)
    is Ok(@resources.RetainedReadEntered) &&
    original.host.leave_domain_retained_execution(execution) is Ok(_) else {
    return false
  }
  let returned = operation.with_returned_business_stop_read(() => {
    capture.with_original_read(_ => self.retry_cleanup())
  })
  let (active, resumed) = original.host.resume_domain_retained_execution_cleanup(
    execution,
  )
  active && resumed is Ok(_) && returned is Ok(true)
}

///|
fn native_carrier_store_issue(
  issue : @publication_store.NativePublicationStoreIssue,
) -> @local.LocalValuesExecutionIssue {
  match issue {
    Database(@sqlite.CapacityExceeded) =>
      Driver(CarrierSnapshot(SnapshotByteLimit))
    DigestMismatch => Driver(CarrierSnapshot(SnapshotForeignGeneration))
    _ => Driver(CarrierSnapshot(SnapshotUnavailable))
  }
}

///|
fn native_carrier_read_issue(
  issue : @retained_file.NativeRetainedTaskFileIssue,
) -> @local.LocalValuesExecutionIssue {
  match issue {
    ContentMismatch => Driver(CarrierSnapshot(SnapshotForeignGeneration))
    _ => Driver(CarrierSnapshot(SnapshotUnavailable))
  }
}

///|
fn read_local_carrier_snapshot(
  stage : @publication_store.NativeCarrierSnapshotStage,
  extent : Int32,
  frame : Int32,
  current : () -> Bool,
) -> Result[String, @local.LocalValuesExecutionIssue] {
  if !current() {
    return Err(@local.Fenced)
  }
  let reader = match stage.open_reader() {
    Ok(value) => value
    Err(issue) => return Err(native_carrier_store_issue(issue))
  }
  // The installed Graph provider already reserves the bounded snapshot
  // workspace. Allocate only the sealed extent and use the physical read cap.
  let bytes = FixedArray::make(extent, b'\x00')
  let mut received = 0
  while true {
    let part = match reader.next(Int32::min(frame, 1048576)) {
      Ok(value) => value
      Err(issue) => return Err(native_carrier_read_issue(issue))
    }
    let count = part.bytes.length()
    if count > extent - received {
      return Err(@local.Driver(CarrierSnapshot(SnapshotByteLimit)))
    }
    bytes.blit_from_bytes(received, part.bytes, 0, count)
    received += count
    if part.eof {
      break
    }
  }
  guard received == extent else {
    return Err(@local.Driver(CarrierSnapshot(SnapshotForeignGeneration)))
  }
  reader
  .finish()
  .map_err(native_carrier_read_issue)
  .bind(_ => {
    if !current() {
      return Err(@local.Fenced)
    }
    Ok(@utf8.decode(Bytes::from_array(bytes[:]))) catch {
      _ => Err(@local.Driver(CarrierSnapshot(SnapshotForeignGeneration)))
    }
  })
}

///|
fn save_local_task_snapshot(
  stage : @publication_store.NativeCarrierSnapshotStage,
  frame_bytes : Int32,
  advance : (Int32) -> Result[
    @local_driver.LocalManagedAdvance,
    @local_driver.LocalDispatchIssue,
  ],
  take_output : () -> Result[String, @local_driver.LocalDispatchIssue],
  content_identity : () -> Result[
    @carrier_runtime.SnapshotContent,
    @local_driver.LocalDispatchIssue,
  ],
  current : () -> Bool,
) -> Result[@carrier_runtime.SnapshotContent, @local.LocalValuesExecutionIssue] {
  // Both snapshot formats are written by their original task operation.
  let quantum = 32
  if stage.open() is Err(issue) {
    return Err(native_carrier_store_issue(issue))
  }
  while true {
    let progress = match advance(quantum) {
      Ok(value) => value
      Err(issue) => return Err(@local.Driver(issue))
    }
    let part = match take_output() {
      Ok(value) => @utf8.encode(value)
      Err(issue) => return Err(@local.Driver(issue))
    }
    if part.length() > frame_bytes {
      return Err(@local.Driver(CarrierSnapshot(SnapshotByteLimit)))
    }
    if !part.is_empty() && stage.append(part) is Err(issue) {
      return Err(native_carrier_store_issue(issue))
    }
    if progress.complete {
      break
    }
  }
  let content = match content_identity() {
    Ok(value) => value
    Err(issue) => return Err(@local.Driver(issue))
  }
  if !current() {
    return Err(@local.Fenced)
  }
  if stage.seal(content.cid, content.bytes) is Err(issue) {
    return Err(native_carrier_store_issue(issue))
  }
  if !current() {
    return Err(@local.Fenced)
  }
  Ok(content)
}

///|
fn round_trip_local_carrier_stage(
  stage : @publication_store.NativeCarrierSnapshotStage,
  operation : @local_driver.LocalManagedSnapshot,
  current : () -> Bool,
) -> Result[Unit, @local.LocalValuesExecutionIssue] {
  let content = match
    save_local_task_snapshot(
      stage,
      operation.maximum_frame_bytes,
      operation.advance_save,
      operation.take_output,
      operation.content,
      current,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if (operation.release_source)(content.cid) is Err(issue) {
    return Err(@local.Driver(issue))
  }
  let quantum = 32
  let text = match
    read_local_carrier_snapshot(
      stage,
      content.bytes,
      operation.maximum_frame_bytes,
      current,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if (operation.begin_reload)(text, () => stage.available()) is Err(issue) {
    return Err(@local.Driver(issue))
  }
  while true {
    match (operation.advance_reload)(quantum) {
      Ok(progress) => if progress.complete { break }
      Err(issue) => return Err(@local.Driver(issue))
    }
  }
  if stage.release() is Err(issue) {
    return Err(native_carrier_store_issue(issue))
  }
  if !current() {
    return Err(@local.Fenced)
  }
  (operation.finish)().map_err(issue => @local.Driver(issue))
}

///|
fn round_trip_local_relation_stage(
  stage : @publication_store.NativeCarrierSnapshotStage,
  operation : @local_driver.LocalManagedRelationSnapshot,
  current : () -> Bool,
) -> Result[Unit, @local.LocalValuesExecutionIssue] {
  let limits = operation.frames
  let content = match
    save_local_task_snapshot(
      stage,
      limits.maxFrameBytes,
      operation.advance_save,
      operation.take_output,
      operation.content,
      current,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if (operation.release_source)(content.cid, () => stage.available())
    is Err(issue) {
    return Err(@local.Driver(issue))
  }
  if (operation.begin_reload)() is Err(issue) {
    return Err(@local.Driver(issue))
  }
  // The original task has funded reload using this sealed extent. The
  // existing row framer consumes it without holding a second whole body.
  let frames = match
    @publication.prepare_durable_result_row_frames(
      content.bytes.to_int64(),
      limits.maxRows.to_int64(),
      limits.maxRowBytes,
      limits.maxDepth,
      limits.maxFrameBytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(native_relation_snapshot_frame_issue(issue))
  }
  defer @publication.cancel_durable_result_row_frames(frames)
  let reader = match stage.open_reader() {
    Ok(value) => value
    Err(issue) => return Err(native_carrier_store_issue(issue))
  }
  let chunk_bytes = Int32::min(limits.maxFrameBytes, 1048576)
  while true {
    let part = match reader.next(chunk_bytes) {
      Ok(value) => value
      Err(issue) => return Err(native_carrier_read_issue(issue))
    }
    let rows = match
      @publication.feed_durable_result_row_frames(frames, part.bytes) {
      Ok(value) => value
      Err(issue) => return Err(native_relation_snapshot_frame_issue(issue))
    }
    for row in rows {
      if (operation.append_reload)(row) is Err(issue) {
        return Err(@local.Driver(issue))
      }
    }
    if part.eof {
      break
    }
  }
  if reader.finish() is Err(issue) {
    return Err(native_carrier_read_issue(issue))
  }
  if @publication.finish_durable_result_row_frames(frames) is Err(issue) {
    return Err(native_relation_snapshot_frame_issue(issue))
  }
  if !current() {
    return Err(@local.Fenced)
  }
  if (operation.finish_reload)() is Err(issue) {
    return Err(@local.Driver(issue))
  }
  if stage.release() is Err(issue) {
    return Err(native_carrier_store_issue(issue))
  }
  while !(operation.cleanup_references)(32) {
    if !current() {
      return Err(@local.Fenced)
    }
  }
  if !current() {
    return Err(@local.Fenced)
  }
  (operation.finish)().map_err(issue => @local.Driver(issue))
}

///|
fn native_relation_snapshot_frame_issue(
  issue : @publication.DurableResultRowFrameIssue,
) -> @local.LocalValuesExecutionIssue {
  match issue {
    DurableRowFrameByteLimit
    | DurableRowFrameRowLimit
    | DurableRowFrameRowSizeLimit
    | DurableRowFrameDepthLimit => Driver(CarrierSnapshot(SnapshotByteLimit))
    _ => Driver(CarrierSnapshot(SnapshotForeignGeneration))
  }
}
