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
pub fn NativeLocalCarrierSnapshots::task(
  self : Self,
  checked_task : Int32,
) -> @local.LocalCarrierSnapshotStorage {
  {
    released: () => {
      self.pending
      .get(checked_task)
      .map(stage => stage.release_confirmed())
      .unwrap_or(true)
    },
    round_trip: (operation, current) => {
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
          operation.maximum_bytes,
        ) {
        Ok(value) => value
        Err(issue) => return Err(native_carrier_store_issue(issue))
      }
      self.pending[checked_task] = stage
      round_trip_local_carrier_stage(stage, operation, current).map(_ => {
        ignore(self.pending.remove(checked_task))
      })
    },
  }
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
    if !current() {
      return Err(@local.Fenced)
    }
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
    Ok(@utf8.decode(Bytes::from_array(bytes[:]))) catch {
      _ => Err(@local.Driver(CarrierSnapshot(SnapshotForeignGeneration)))
    }
  })
}

///|
fn round_trip_local_carrier_stage(
  stage : @publication_store.NativeCarrierSnapshotStage,
  operation : @local_driver.LocalManagedSnapshot,
  current : () -> Bool,
) -> Result[Unit, @local.LocalValuesExecutionIssue] {
  // The task driver already owns the per-turn work checks for save and reload.
  // The file port cannot start Compute, complete the task or select a new slot.
  let quantum = 32
  if stage.open() is Err(issue) {
    return Err(native_carrier_store_issue(issue))
  }
  while true {
    if !current() {
      return Err(@local.Fenced)
    }
    let progress = match (operation.advance_save)(quantum) {
      Ok(value) => value
      Err(issue) => return Err(@local.Driver(issue))
    }
    let part = match (operation.take_output)() {
      Ok(value) => @utf8.encode(value)
      Err(issue) => return Err(@local.Driver(issue))
    }
    if part.length() > operation.maximum_frame_bytes {
      return Err(@local.Driver(CarrierSnapshot(SnapshotByteLimit)))
    }
    if !part.is_empty() && stage.append(part) is Err(issue) {
      return Err(native_carrier_store_issue(issue))
    }
    if progress.complete {
      break
    }
  }
  let content = match (operation.content)() {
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
  if (operation.release_source)(content.cid) is Err(issue) {
    return Err(@local.Driver(issue))
  }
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
  if !current() {
    return Err(@local.Fenced)
  }
  if (operation.begin_reload)(text, () => stage.available()) is Err(issue) {
    return Err(@local.Driver(issue))
  }
  while true {
    if !current() {
      return Err(@local.Fenced)
    }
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
