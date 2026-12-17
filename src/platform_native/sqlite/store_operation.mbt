///|
/// The same original supplies every Store flight and return. The scoped
/// provider keeps its opaque C handle, and the fixed Journal supplies its
/// existing managed operations.
enum NativeStoreOperationOriginal {
  Scoped(
    @operation_ports.ScopedStoreOperation,
    @operation_ports.ScopedStorePorts,
  )
  Managed(@operation_ports.ManagedStorePorts)
}

///|
/// Bind operations to the physical handle already issued by the scoped
/// provider. The caller retains the same handle for all subsequent uses.
pub fn scoped_store_operation(
  original : @operation_ports.ScopedStoreOperation,
  operations : @operation_ports.ScopedStorePorts,
) -> NativeStoreOperationOriginal {
  Scoped(original, operations)
}

///|
/// Choose the already-open fixed Journal before assembling its Store route.
pub fn Database::managed_store_operation(
  self : Database,
  operations : @operation_ports.ManagedStorePorts,
) -> Result[NativeStoreOperationOriginal, NativeSqliteIssue] {
  guard self is Pinned(_) else { return Err(OperationRoutingBefore(-1)) }
  Ok(Managed(operations))
}

///|
fn scoped_store_reply(code : Int32) -> Result[Unit, NativeSqliteIssue] {
  if code == 0 {
    Ok(())
  } else {
    Err(Physical("original Store operation routing unavailable (\{code})"))
  }
}

///|
fn managed_store_reply(code : Int32) -> Result[Unit, NativeSqliteIssue] {
  if code == 0 {
    Ok(())
  } else {
    Err(OperationRoutingBefore(code))
  }
}

///|
pub fn NativeStoreOperationOriginal::activate(
  self : NativeStoreOperationOriginal,
) -> Result[Unit, NativeSqliteIssue] {
  match self {
    Scoped(original, port) => scoped_store_reply((port.activate)(original))
    Managed(port) => managed_store_reply((port.route)(-1))
  }
}

///|
pub fn NativeStoreOperationOriginal::enter_store(
  self : NativeStoreOperationOriginal,
) -> Result[Unit, NativeSqliteIssue] {
  match self {
    Scoped(original, port) => scoped_store_reply((port.enter)(original, 0))
    Managed(port) => managed_store_reply((port.route)(0))
  }
}

///|
pub fn NativeStoreOperationOriginal::enter_cleanup(
  self : NativeStoreOperationOriginal,
) -> Result[Unit, NativeSqliteIssue] {
  match self {
    Scoped(original, port) => scoped_store_reply((port.enter)(original, 1))
    Managed(port) => managed_store_reply((port.route)(4))
  }
}

///|
/// A retired or failed ordinary scope can only enter its original cleanup.
pub fn NativeStoreOperationOriginal::enter_cleanup_work(
  self : NativeStoreOperationOriginal,
) -> Result[Unit, NativeSqliteIssue] {
  match self {
    Scoped(original, port) =>
      scoped_store_reply((port.enter_recovery)(original))
    Managed(port) => {
      let tag = if (port.cleanup_only)() { 4 } else { 0 }
      managed_store_reply((port.route)(tag))
    }
  }
}

///|
pub fn NativeStoreOperationOriginal::leave_store(
  self : NativeStoreOperationOriginal,
) -> Result[Unit, NativeSqliteIssue] {
  match self {
    Scoped(original, port) => scoped_store_reply((port.leave)(original))
    Managed(port) => managed_store_reply((port.route)(3))
  }
}

///|
/// Detach routing metadata only after the physical provider has returned it.
pub fn NativeStoreOperationOriginal::close_checked(
  self : NativeStoreOperationOriginal,
) -> Result[Unit, NativeSqliteIssue] {
  match self {
    Scoped(original, port) => scoped_store_reply((port.close)(original))
    Managed(port) =>
      if (port.pending)() {
        Err(OperationRoutingBefore(-1))
      } else {
        Ok(())
      }
  }
}

///|
/// Observe the same original's outstanding physical scope duty.
pub fn NativeStoreOperationOriginal::pending_scope(
  self : NativeStoreOperationOriginal,
) -> Result[Bool, NativeSqliteIssue] {
  match self {
    Scoped(original, port) =>
      match (port.pending)(original) {
        0 => Ok(false)
        1 => Ok(true)
        code =>
          Err(
            Physical("original Store scope observation unavailable (\{code})"),
          )
      }
    Managed(port) => Ok((port.pending)())
  }
}

///|
pub fn NativeStoreOperationOriginal::primary_code(
  self : NativeStoreOperationOriginal,
) -> Int32 {
  match self {
    Scoped(original, port) => (port.primary)(original)
    Managed(_) => -1
  }
}

///|
pub fn NativeStoreOperationOriginal::cleanup_code(
  self : NativeStoreOperationOriginal,
) -> Int32 {
  match self {
    Scoped(original, port) => (port.cleanup)(original)
    Managed(_) => -1
  }
}

///|
/// The managed receiver can leave or enter cleanup after it was constructed.
fn[T] with_managed_store_read(
  port : @operation_ports.ManagedStorePorts,
  call : () -> Result[T, NativeSqliteIssue],
) -> Result[T, NativeSqliteIssue] {
  guard (port.read_current)() else { return Err(OperationRoutingBefore(-1)) }
  call()
}

///|
pub fn NativeStoreOperationOriginal::has_publication_constructor(
  self : NativeStoreOperationOriginal,
) -> Result[Bool, NativeSqliteIssue] {
  match self {
    Scoped(original, port) =>
      match (port.publication_constructor)(original) {
        0 => Ok(false)
        1 => Ok(true)
        code =>
          Err(
            Physical("original publication constructor unavailable (\{code})"),
          )
      }
    Managed(port) => with_managed_store_read(port, () => Ok(true))
  }
}

///|
/// The currently entered original Read retains any funded output.
pub fn NativeStoreOperationOriginal::prepare_publication_construction(
  self : NativeStoreOperationOriginal,
  retained : Int64,
  execution : Int64,
  contiguous : Int64,
  retained_output : Bool,
) -> Result[Unit, NativeSqliteIssue] {
  match self {
    Scoped(original, port) => {
      let output = if retained_output { 1 } else { 0 }
      scoped_store_reply(
        (port.prepare_publication)(
          original, retained, execution, contiguous, output,
        ),
      )
    }
    Managed(port) =>
      with_managed_store_read(port, () => {
        managed_store_reply(
          (port.prepare_publication)(
            retained, execution, contiguous, retained_output,
          ),
        )
      })
  }
}

///|
pub fn NativeStoreOperationOriginal::has_delivery_constructor(
  self : NativeStoreOperationOriginal,
) -> Result[Bool, NativeSqliteIssue] {
  match self {
    Scoped(original, port) =>
      match (port.delivery_constructor)(original) {
        0 => Ok(false)
        1 => Ok(true)
        _ => Err(Physical("original Store delivery unavailable"))
      }
    Managed(port) => with_managed_store_read(port, () => Ok(true))
  }
}

///|
pub fn NativeStoreOperationOriginal::prepare_delivery_window(
  self : NativeStoreOperationOriginal,
  target : Int32,
) -> Result[Unit, NativeSqliteIssue] {
  match self {
    Scoped(original, port) =>
      scoped_store_reply((port.prepare_delivery)(original, target))
    Managed(port) =>
      with_managed_store_read(port, () => {
        managed_store_reply((port.prepare_delivery)(target))
      })
  }
}

///|
pub fn NativeStoreOperationOriginal::prepare_delivery_workspace(
  self : NativeStoreOperationOriginal,
  row : Int32,
  frame : Int32,
  schema_units : Int32,
  nodes : Int32,
) -> Result[Unit, NativeSqliteIssue] {
  match self {
    Scoped(original, port) =>
      scoped_store_reply(
        (port.prepare_workspace)(original, row, frame, schema_units, nodes),
      )
    Managed(port) =>
      with_managed_store_read(port, () => {
        managed_store_reply(
          (port.prepare_workspace)(row, frame, schema_units, nodes),
        )
      })
  }
}
