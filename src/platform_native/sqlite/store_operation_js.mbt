///|
/// The pinned Journal already owns the connection. The managed wrapper does
/// not own a Library, a second phase machine, or authorization state.
struct NativeStoreOperationOriginal {
  route : (Int32) -> Int32
  read_current : () -> Bool
  pending : () -> Bool
  cleanup_only : () -> Bool
  close_original : () -> Bool
  prepare_publication : (Int64, Int64, Int64, Bool) -> Int32
  prepare_delivery : (Int32) -> Int32
  prepare_workspace : (Int32, Int32, Int32, Int32) -> Int32
}

///|
pub fn managed_pinned_store_operation(
  route : (Int32) -> Int32,
  read_current : () -> Bool,
  pending : () -> Bool,
  cleanup_only : () -> Bool,
  close_original : () -> Bool,
  prepare_publication : (Int64, Int64, Int64, Bool) -> Int32,
  prepare_delivery : (Int32) -> Int32,
  prepare_workspace : (Int32, Int32, Int32, Int32) -> Int32,
) -> NativeStoreOperationOriginal {
  {
    route,
    read_current,
    pending,
    cleanup_only,
    close_original,
    prepare_publication,
    prepare_delivery,
    prepare_workspace,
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
  self : Self,
) -> Result[Unit, NativeSqliteIssue] {
  managed_store_reply((self.route)(-1))
}

///|
pub fn NativeStoreOperationOriginal::enter_store(
  self : Self,
) -> Result[Unit, NativeSqliteIssue] {
  managed_store_reply((self.route)(0))
}

///|
pub fn NativeStoreOperationOriginal::enter_cleanup(
  self : Self,
) -> Result[Unit, NativeSqliteIssue] {
  managed_store_reply((self.route)(4))
}

///|
pub fn NativeStoreOperationOriginal::enter_cleanup_work(
  self : Self,
) -> Result[Unit, NativeSqliteIssue] {
  if (self.cleanup_only)() {
    self.enter_cleanup()
  } else {
    self.enter_store()
  }
}

///|
pub fn NativeStoreOperationOriginal::leave_store(
  self : Self,
) -> Result[Unit, NativeSqliteIssue] {
  managed_store_reply((self.route)(3))
}

///|
pub fn NativeStoreOperationOriginal::pending_scope(
  self : Self,
) -> Result[Bool, NativeSqliteIssue] {
  Ok((self.pending)())
}

///|
pub fn NativeStoreOperationOriginal::close_checked(
  self : Self,
) -> Result[Unit, NativeSqliteIssue] {
  if (self.close_original)() {
    Ok(())
  } else {
    Err(OperationRoutingBefore(-1))
  }
}

///|
fn NativeStoreOperationOriginal::require_managed_store_read(
  self : Self,
) -> Result[Unit, NativeSqliteIssue] {
  if (self.read_current)() {
    Ok(())
  } else {
    Err(OperationRoutingBefore(-1))
  }
}

///|
pub fn NativeStoreOperationOriginal::has_publication_constructor(
  self : Self,
) -> Result[Bool, NativeSqliteIssue] {
  self.require_managed_store_read().map(_ => true)
}

///|
pub fn NativeStoreOperationOriginal::prepare_publication_construction(
  self : Self,
  retained : Int64,
  execution : Int64,
  contiguous : Int64,
  retained_output : Bool,
) -> Result[Unit, NativeSqliteIssue] {
  self
  .require_managed_store_read()
  .bind(_ => {
    managed_store_reply(
      (self.prepare_publication)(
        retained, execution, contiguous, retained_output,
      ),
    )
  })
}

///|
pub fn NativeStoreOperationOriginal::has_delivery_constructor(
  self : Self,
) -> Result[Bool, NativeSqliteIssue] {
  self.require_managed_store_read().map(_ => true)
}

///|
pub fn NativeStoreOperationOriginal::prepare_delivery_window(
  self : Self,
  target : Int32,
) -> Result[Unit, NativeSqliteIssue] {
  self
  .require_managed_store_read()
  .bind(_ => managed_store_reply((self.prepare_delivery)(target)))
}

///|
pub fn NativeStoreOperationOriginal::prepare_delivery_workspace(
  self : Self,
  row : Int32,
  frame : Int32,
  schema_units : Int32,
  nodes : Int32,
) -> Result[Unit, NativeSqliteIssue] {
  self
  .require_managed_store_read()
  .bind(_ => {
    managed_store_reply(
      (self.prepare_workspace)(row, frame, schema_units, nodes),
    )
  })
}

///|
/// A managed constructor still pays the logical quote, but has no Native span.
pub fn publication_construction_block_bound(
  slots : Int32,
  nodes : Int32,
  bytes : Int32,
) -> Int64 {
  if slots >= 0 && nodes >= 0 && bytes >= 0 {
    0L
  } else {
    -1L
  }
}
