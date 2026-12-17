///|
fn prepare_original_store_operation_bridge(
  capture : NativeLocalJournalCapture,
  domain : LocalStoreOperationDomain,
  runtime : NativeLocalPackagedRuntime,
  backing : NativeLocalStoreOperationBacking,
) -> Result[NativeLocalStoreOperation, NativeLocalStoreOperationIssue] {
  guard backing is PinnedJournal else { return Err(StoreOperationUnavailable) }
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
  let bridge = @sqlite.managed_pinned_store_operation({
    route: tag => receiver.route(None, tag),
    read_current,
    pending,
    cleanup_only: () => receiver.closing || receiver.primary is Some(_),
    close_original: () => !pending(),
    prepare_publication: (retained, execution, contiguous, output) => {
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
    prepare_delivery: target => receiver.prepare_delivery_window(None, target),
    prepare_workspace: (row, frame, schema_units, nodes) => {
      receiver.prepare_delivery_workspace(None, row, frame, schema_units, nodes)
    },
  })
  Ok({ receiver, bridge: Some(bridge), })
}
