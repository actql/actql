///|
#borrow(library, receiver)
extern "C" fn prepare_store_operation_ffi(
  library : @sqlite.Library,
  receiver : NativeLocalStoreOperationReceiver,
  route : FuncRef[
    (NativeLocalStoreOperationReceiver, @sqlite.Library, Int32) -> Int32,
  ],
  construction : FuncRef[
    (NativeLocalStoreOperationReceiver, @sqlite.Library, Int32) -> Int32,
  ],
  preparation : FuncRef[
    (
      NativeLocalStoreOperationReceiver,
      @sqlite.Library,
      Int32,
      Int32,
      Int32,
      Int32,
    ) -> Int32,
  ],
  publication : FuncRef[
    (
      NativeLocalStoreOperationReceiver,
      @sqlite.Library,
      Int64,
      Int64,
      Int64,
      Int32,
    ) -> Int32,
  ],
) -> @sqlite.NativeStoreOperationOriginal = "actql_native_sqlite_prepare_store_operation_with_publication_construction"

///|
/// Construct routing custody only in the original outer control scope. The
/// receiver and bridge outlive individual Read/business entries, so neither
/// may be allocated in one of those child scopes. Activation separately checks
/// the existing actual Host/pair/Library/business/runtime originals.
pub fn prepare_native_local_store_operation(
  capture : NativeLocalJournalCapture,
  execution : @arena.InstalledArenaRetainedExecution,
  runtime : NativeLocalPackagedRuntime,
  library : @sqlite.Library,
) -> Result[NativeLocalStoreOperation, NativeLocalStoreOperationIssue] {
  prepare_native_local_store_operation_for_domain(
    capture,
    StoreBusinessDomain(execution),
    runtime,
    library,
  )
}

///|
/// Retain routing for original saved-Run metadata observation. Activation still
/// requires the same actual Host/pair, SQLite Library and runtime. This does
/// not create a Run, payload reader, grant, retained execution or new domain.
pub fn prepare_native_local_run_observation_store_operation(
  capture : NativeLocalJournalCapture,
  runtime : NativeLocalPackagedRuntime,
  library : @sqlite.Library,
) -> Result[NativeLocalStoreOperation, NativeLocalStoreOperationIssue] {
  prepare_native_local_store_operation_for_domain(
    capture,
    StoreRunObservationDomain,
    runtime,
    library,
  )
}

///|
fn prepare_native_local_store_operation_for_domain(
  capture : NativeLocalJournalCapture,
  domain : LocalStoreOperationDomain,
  runtime : NativeLocalPackagedRuntime,
  library : @sqlite.Library,
) -> Result[NativeLocalStoreOperation, NativeLocalStoreOperationIssue] {
  let control_clear = match capture.original_resources {
    Some(original) => original.read.physical_control_scope_clear()
    None => @bootstrap.command_backing_control_scope_clear()
  }
  if !control_clear {
    return Err(StoreOperationUnavailable)
  }
  let receiver = {
    capture,
    domain,
    runtime,
    library,
    original: None,
    ready: false,
    closing: false,
    closed: false,
    cleanup: false,
    origin: None,
    phase: StoreRouteIdle,
    business_pending: false,
    borrowed_read: false,
    reading_saved_result_chunk: false,
    observing_save_cancellation: false,
    return_acknowledged: false,
    primary: None,
    cleanup_issue: None,
    delivery_preparation_bytes: 0L,
    publication_preparation_bytes: 0L,
  }
  let bridge = prepare_store_operation_ffi(
    library,
    receiver,
    fn(original, library, tag) { original.route(library, tag) },
    fn(original, library, target) {
      original.prepare_delivery_window(library, target)
    },
    fn(original, library, row, frame, schema_units, nodes) {
      original.prepare_delivery_workspace(
        library, row, frame, schema_units, nodes,
      )
    },
    fn(original, library, retained, execution, contiguous, retained_output) {
      original.prepare_publication_construction(
        library, retained, execution, contiguous, retained_output,
      )
    },
  )
  Ok({ receiver, bridge: Some(bridge), })
}
