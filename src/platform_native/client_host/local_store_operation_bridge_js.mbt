///|
/// Use the captured pinned Journal and the existing MoonBit scope receiver.
/// This preparation performs no Store open, activation or authority check.
pub fn prepare_native_local_pinned_store_operation(
  capture : NativeLocalJournalCapture,
  execution : @arena.InstalledArenaRetainedExecution,
  runtime : NativeLocalPackagedRuntime,
) -> Result[NativeLocalStoreOperation, NativeLocalStoreOperationIssue] {
  prepare_pinned_store_operation(
    capture,
    StoreBusinessDomain(execution),
    runtime,
  )
}

///|
pub fn prepare_native_local_pinned_observation_operation(
  capture : NativeLocalJournalCapture,
  runtime : NativeLocalPackagedRuntime,
) -> Result[NativeLocalStoreOperation, NativeLocalStoreOperationIssue] {
  prepare_pinned_store_operation(capture, StoreRunObservationDomain, runtime)
}

///|
fn prepare_pinned_store_operation(
  capture : NativeLocalJournalCapture,
  domain : LocalStoreOperationDomain,
  runtime : NativeLocalPackagedRuntime,
) -> Result[NativeLocalStoreOperation, NativeLocalStoreOperationIssue] {
  guard capture.opening is JournalAcquired(host) &&
    host.database.uses_pinned_local_journal() &&
    capture.original_resources is Some(original) &&
    original.read.physical_control_scope_clear() else {
    return Err(StoreOperationUnavailable)
  }
  let receiver = native_local_store_operation_receiver(
    capture,
    domain,
    runtime,
    pinned_database=Some(host.database),
  )
  let pending = () => {
    receiver.origin is Some(_) ||
    receiver.phase != StoreRouteIdle ||
    (
      original.store_operation is Some(operation) &&
      physical_equal(operation, receiver)
    )
  }
  let read_current = () => {
    receiver.ready &&
    !receiver.closed &&
    !receiver.closing &&
    !receiver.cleanup &&
    receiver.primary is None &&
    receiver.phase == StoreRouteRead &&
    original.active_phase is Some(@arena.HostRead) &&
    original.store_operation is Some(operation) &&
    physical_equal(operation, receiver)
  }
  let bridge = @sqlite.managed_pinned_store_operation(
    tag => receiver.route(None, tag),
    read_current,
    pending,
    () => receiver.closing || receiver.primary is Some(_),
    () => !pending(),
    (retained, execution, contiguous, output) => {
      receiver.prepare_publication_construction(
        None,
        retained,
        execution,
        contiguous,
        if output {
          1
        } else {
          0
        },
      )
    },
    target => receiver.prepare_delivery_window(None, target),
    (row, frame, schema_units, nodes) => {
      receiver.prepare_delivery_workspace(None, row, frame, schema_units, nodes)
    },
  )
  Ok({ receiver, bridge: Some(bridge), })
}
