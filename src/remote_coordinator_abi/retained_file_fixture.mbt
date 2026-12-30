///|
// Physical fixture ports. The file and each descriptor stay with the same
// retained-task owner used by Native. This package is staged for the tests.
struct RetainedFixtureRoot {
  root : @filesystem.Root
  holdings : @resources.SharedCapacity
  read_buffers : @resources.SharedCapacity
}

///|
struct RetainedFixtureFile {
  file : @retained.NativeRetainedTaskFile
  reservation : RetainedFixtureReservation
  hash : @sha.Hasher
}

///|
struct RetainedFixtureReservation {
  root : RetainedFixtureRoot
  holding : @resources.SharedAllocation
}

///|
struct RetainedFixtureReader {
  reader : @retained.NativeRetainedTaskReader
  buffer : @resources.SharedAllocation
}

///|
#export_name("coordinatorRetainedFixtureOpen")
pub fn coordinator_retained_fixture_open(
  path : String,
  capacity : Int64,
  buffer_capacity : Int64,
) -> Result[RetainedFixtureRoot, String] {
  guard capacity > 0L &&
    buffer_capacity > 0L &&
    capacity <= 9223372036854775807L - buffer_capacity else {
    return Err("InvalidFixtureExtent")
  }
  guard @resources.create_ledger({
      planning_work: 0,
      attempts: 1,
      holdings: 0,
      transfer_bytes: 0L,
      retained_bytes: capacity,
      execution_bytes: capacity + buffer_capacity,
    })
    is Ok(ledger) &&
    @resources.reserve_shared_workspace_capacity(ledger, capacity, capacity)
    is Ok(holdings) &&
    @resources.reserve_shared_workspace_capacity(ledger, 0L, buffer_capacity)
    is Ok(read_buffers) else {
    return Err("InvalidFixtureExtent")
  }
  @filesystem.open_root_in_current_read_context_with_custody(
    path,
    128,
    private_root=true,
    primitives=@node.node_local_filesystem(),
  )
  .map(root => { root, holdings, read_buffers, })
  .map_err(failure => {
    match failure.retry_cleanup() {
      Ok(_) => "FixtureRootUnavailable"
      Err(_) => "FixtureRootCleanupPending"
    }
  })
}

///|
#export_name("coordinatorRetainedFixtureReserved")
pub fn coordinator_retained_fixture_reserved(
  owner : RetainedFixtureRoot,
) -> Int64 {
  @resources.shared_capacity_usage(owner.holdings).allocated
}

///|
#export_name("coordinatorRetainedFixtureReadReserved")
pub fn coordinator_retained_fixture_read_reserved(
  owner : RetainedFixtureRoot,
) -> Int64 {
  @resources.shared_capacity_usage(owner.read_buffers).allocated
}

///|
#export_name("coordinatorRetainedFixtureReserve")
pub fn coordinator_retained_fixture_reserve(
  owner : RetainedFixtureRoot,
  bytes : Int64,
) -> Result[RetainedFixtureReservation, String] {
  @resources.allocate_shared_capacity(owner.holdings, bytes)
  .map(holding => { root: owner, holding, })
  .map_err(_ => "StoreCapacity")
}

///|
#export_name("coordinatorRetainedFixtureReturn")
pub fn coordinator_retained_fixture_return(
  reservation : RetainedFixtureReservation,
) -> Result[Unit, String] {
  return_fixture_allocation(reservation.holding)
}

///|
fn return_fixture_allocation(
  allocation : @resources.SharedAllocation,
) -> Result[Unit, String] {
  @resources.retire_shared_capacity(allocation)
  .bind(_ => @resources.release_shared_capacity(allocation))
  .map_err(_ => "FixtureCapacityReturnPending")
}

///|
pub(all) struct RetainedFixtureFileOpen {
  file : RetainedFixtureFile?
  failure : @filesystem.NativeWriterOpenFailure?
}

///|
#export_name("coordinatorRetainedFixtureStart")
pub fn coordinator_retained_fixture_start(
  reservation : RetainedFixtureReservation,
  occurrence : String,
) -> Result[RetainedFixtureFileOpen, String] {
  let reserved = @resources.shared_allocation_usage(reservation.holding).bytes
  match
    @retained.begin_native_retained_task_file_in_root(
      reservation.root.root,
      occurrence,
      reserved,
    ) {
    Ok(file) =>
      Ok({
        file: Some({ file, reservation, hash: @sha.hasher(), }),
        failure: None,
      })
    Err(WriterOpening(failure)) => Ok({ file: None, failure: Some(failure), })
    Err(InvalidMaximum) => Err("InvalidFixtureExtent")
  }
}

///|
#export_name("coordinatorRetainedFixtureReturnOpening")
pub fn coordinator_retained_fixture_return_opening(
  failure : @filesystem.NativeWriterOpenFailure,
) -> Result[Unit, String] {
  failure.retry_cleanup().map_err(_ => "FixtureWriterCleanupPending")
}

///|
#export_name("coordinatorRetainedFixtureAppend")
pub fn coordinator_retained_fixture_append(
  held : RetainedFixtureFile,
  bytes : Bytes,
) -> Result[Unit, String] {
  held.file
  .append_bytes(bytes)
  .map_err(_ => "FixtureWriteUnavailable")
  .bind(_ => {
    try {
      @sha.update(held.hash, bytes)
      Ok(())
    } catch {
      _ => Err("StoreIdentityMismatch")
    }
  })
}

///|
#export_name("coordinatorRetainedFixtureSeal")
pub fn coordinator_retained_fixture_seal(
  held : RetainedFixtureFile,
  bytes : Int32,
  claimed : String,
) -> Result[String, String] {
  let actual = try "sha256:" + @sha.finish_hex(held.hash) catch {
    _ => return Err("StoreIdentityMismatch")
  }
  if !claimed.is_empty() && actual != claimed {
    return Err("StoreIdentityMismatch")
  }
  held.file
  .seal(actual, bytes)
  .map_err(_ => "StoreIdentityMismatch")
  .bind(_ => {
    @resources.reconcile_unborrowed_shared_allocation_after_cleanup(
      held.reservation.root.holdings,
      held.reservation.holding,
      @resources.shared_allocation_usage(held.reservation.holding).bytes,
      bytes.to_int64(),
    )
    .map_err(_ => "FixtureCapacityReturnPending")
    .map(_ => actual)
  })
}

///|
#export_name("coordinatorRetainedFixtureStop")
pub fn coordinator_retained_fixture_stop(held : RetainedFixtureFile) -> Unit {
  held.file.stop_use()
}

///|
#export_name("coordinatorRetainedFixtureRelease")
pub fn coordinator_retained_fixture_release(
  held : RetainedFixtureFile,
) -> Result[Unit, String] {
  held.file
  .release()
  .map_err(issue => {
    match issue {
      Filesystem(GenerationMismatch) => "RetainedPathReplaced"
      _ => "FixtureWriterCleanupPending"
    }
  })
}

///|
#export_name("coordinatorRetainedFixtureOpenReader")
pub fn coordinator_retained_fixture_open_reader(
  held : RetainedFixtureFile,
  maximum : Int64,
) -> Result[RetainedFixtureReader, String] {
  let buffer = @resources.allocate_shared_capacity(
    held.reservation.root.read_buffers,
    maximum,
  ).map_err(_ => "StoreReadCapacity")
  buffer.bind(buffer => {
    match held.file.open_reader() {
      Ok(reader) => Ok({ reader, buffer, })
      Err(_) =>
        return_fixture_allocation(buffer).bind(_ => Err("RetainedUnavailable"))
    }
  })
}

///|
#export_name("coordinatorRetainedFixtureNext")
pub fn coordinator_retained_fixture_next(
  reader : RetainedFixtureReader,
  maximum : Int32,
) -> Result[@filesystem.NativeFileChunk, String] {
  reader.reader.next(maximum).map_err(_ => "RetainedBodyChanged")
}

///|
#export_name("coordinatorRetainedFixtureFinishReader")
pub fn coordinator_retained_fixture_finish_reader(
  reader : RetainedFixtureReader,
) -> Result[Unit, String] {
  reader.reader
  .finish()
  .map_err(_ => "RetainedBodyChanged")
  .bind(_ => return_fixture_allocation(reader.buffer))
}

///|
#export_name("coordinatorRetainedFixtureReturnReader")
pub fn coordinator_retained_fixture_return_reader(
  reader : RetainedFixtureReader,
) -> Result[Unit, String] {
  reader.reader
  .close()
  .map_err(_ => "FixtureReaderCleanupPending")
  .bind(_ => return_fixture_allocation(reader.buffer))
}

///|
#export_name("coordinatorRetainedFixtureClose")
pub fn coordinator_retained_fixture_close(
  owner : RetainedFixtureRoot,
) -> Result[Unit, String] {
  owner.root
  .close()
  .map_err(_ => "FixtureRootCleanupPending")
  .bind(_ => {
    @resources.close_shared_capacity(owner.read_buffers)
    .bind(_ => @resources.settle_shared_capacity(owner.read_buffers))
    .bind(_ => @resources.close_shared_capacity(owner.holdings))
    .bind(_ => @resources.settle_shared_capacity(owner.holdings))
    .map_err(_ => "FixtureCapacityReturnPending")
  })
}
