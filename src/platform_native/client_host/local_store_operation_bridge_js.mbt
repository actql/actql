///|
fn prepare_original_store_operation_bridge(
  capture : NativeLocalJournalCapture,
  domain : LocalStoreOperationDomain,
  runtime : NativeLocalPackagedRuntime,
  backing : NativeLocalStoreOperationBacking,
) -> Result[NativeLocalStoreOperation, NativeLocalStoreOperationIssue] {
  guard backing is PinnedJournal else { return Err(StoreOperationUnavailable) }
  guard capture.opening is JournalAcquired(host) &&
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
  host.database
  .managed_store_operation({
    route: tag => receiver.route(None, tag),
    read_current: () => receiver.store_read_current(original),
    pending: () => receiver.store_scope_pending(Some(original)),
    cleanup_only: () => receiver.store_needs_cleanup(),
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
  .map(bridge => { receiver, bridge: Some(bridge), })
  .map_err(_ => StoreOperationUnavailable)
}
