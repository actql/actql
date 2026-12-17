///|
#borrow(library, receiver)
extern "C" fn raw_prepare_store_operation_ffi(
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
) -> @operation_ports.ScopedStoreOperation = "actql_native_sqlite_prepare_store_operation_with_publication_construction"

///|
fn prepare_store_operation_ffi(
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
) -> @sqlite.NativeStoreOperationOriginal {
  @sqlite.scoped_store_operation(
    raw_prepare_store_operation_ffi(
      library, receiver, route, construction, preparation, publication,
    ),
    @scoped_operation.ports,
  )
}

///|
fn prepare_original_store_operation_bridge(
  capture : NativeLocalJournalCapture,
  domain : LocalStoreOperationDomain,
  runtime : NativeLocalPackagedRuntime,
  backing : NativeLocalStoreOperationBacking,
) -> Result[NativeLocalStoreOperation, NativeLocalStoreOperationIssue] {
  guard backing is ScopedLibrary(library) else {
    return Err(StoreOperationUnavailable)
  }
  let control_clear = match capture.original_resources {
    Some(original) => original.read.physical_control_scope_clear()
    None => @bootstrap.command_backing_control_scope_clear()
  }
  if !control_clear {
    return Err(StoreOperationUnavailable)
  }
  let receiver = native_local_store_operation_receiver(
    capture,
    domain,
    runtime,
    library=Some(library),
  )
  let bridge = prepare_store_operation_ffi(
    library,
    receiver,
    fn(original, library, tag) { original.route(Some(library), tag) },
    fn(original, library, target) {
      original.prepare_delivery_window(Some(library), target)
    },
    fn(original, library, row, frame, schema_units, nodes) {
      original.prepare_delivery_workspace(
        Some(library),
        row,
        frame,
        schema_units,
        nodes,
      )
    },
    fn(original, library, retained, execution, contiguous, retained_output) {
      original.prepare_publication_construction(
        Some(library),
        retained,
        execution,
        contiguous,
        retained_output,
      )
    },
  )
  Ok({ receiver, bridge: Some(bridge), })
}
