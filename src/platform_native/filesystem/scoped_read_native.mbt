///|
/// Private constructor projection, never authority or a serialized pointer.
priv type ScopedReadAcquisition

///|
extern "C" fn current_read_available_ffi() -> Bool = "actql_native_filesystem_current_read_available"

///|
#borrow(root)
extern "C" fn root_is_scoped_ffi(root : Root) -> Bool = "actql_native_filesystem_root_is_scoped"

///|
#borrow(root)
extern "C" fn root_read_available_ffi(root : Root) -> Bool = "actql_native_filesystem_root_read_available"

///|
#borrow(reader)
extern "C" fn reader_read_available_ffi(reader : Reader) -> Bool = "actql_native_filesystem_reader_read_available"

///|
#borrow(path)
extern "C" fn acquire_current_root_ffi(
  path : Bytes,
  length : Int32,
  diagnostic_ceiling : Int32,
) -> ScopedReadAcquisition = "actql_native_filesystem_acquire_current_root"

///|
#borrow(path)
extern "C" fn acquire_current_private_root_ffi(
  path : Bytes,
  length : Int32,
  diagnostic_ceiling : Int32,
) -> ScopedReadAcquisition = "actql_native_filesystem_acquire_current_private_root"

///|
#borrow(root, name)
extern "C" fn acquire_scoped_child_root_ffi(
  root : Root,
  name : Bytes,
  length : Int32,
  ordinary : Bool,
) -> ScopedReadAcquisition = "actql_native_filesystem_acquire_scoped_child_root"

///|
#borrow(root, name)
extern "C" fn acquire_scoped_reader_ffi(
  root : Root,
  name : Bytes,
  length : Int32,
) -> ScopedReadAcquisition = "actql_native_filesystem_acquire_scoped_reader"

///|
#borrow(result)
extern "C" fn acquisition_status_ffi(result : ScopedReadAcquisition) -> Int32 = "actql_native_filesystem_acquisition_status"

///|
#borrow(result)
extern "C" fn acquisition_has_original_ffi(
  result : ScopedReadAcquisition,
) -> Bool = "actql_native_filesystem_acquisition_has_original"

///|
#borrow(result)
extern "C" fn acquisition_root_ffi(result : ScopedReadAcquisition) -> Root = "actql_native_filesystem_acquisition_root"

///|
#borrow(result)
extern "C" fn acquisition_reader_ffi(result : ScopedReadAcquisition) -> Reader = "actql_native_filesystem_acquisition_reader"

///|
fn scoped_read_refusal(
  status : Int32,
  reader~ : Bool = false,
) -> NativeFilesystemIssue {
  if status == -4 {
    CapacityExceeded
  } else if reader {
    Read("Current read scope was refused")
  } else {
    RootOpen("Current read scope was refused")
  }
}

///|
/// Check this same acquired Root against the caller's current original Read.
/// An unselected legacy Root is deliberately not a match, even inside a funded
/// scope. This observes physical binding only; it issues no capacity, Root,
/// permission, installation adoption or cleanup acknowledgement.
pub fn Root::require_current_original_read(
  self : Root,
) -> Result[Unit, NativeFilesystemIssue] {
  if !root_is_scoped_ffi(self) ||
    !root_ready_ffi(self) ||
    !root_read_available_ffi(self) {
    return Err(Read("Root is not bound to the current original read"))
  }
  Ok(())
}

///|
/// The caller must enter its original Native Domain before this whole managed
/// call, and revalidate Core/current permission independently. This entrance
/// never creates a read context or adopts a profile. Stock/missing scope refuses
/// before encoding or Root acquisition; a rejected Root retains original custody.
pub fn open_root_in_current_read_context_with_custody(
  path : String,
  diagnostic_ceiling : Int32,
) -> Result[Root, NativeRootOpenFailure] {
  open_current_root_with_custody(path, diagnostic_ceiling, private_root=false)
}

///|
/// Requires the same original current read as the generic Root entrance and
/// preserves every existing private namespace/owner/mode/ACL check. It issues
/// no context, capacity, filesystem permission or installation authority.
pub fn open_private_root_in_current_read_context_with_custody(
  path : String,
  diagnostic_ceiling : Int32,
) -> Result[Root, NativeRootOpenFailure] {
  open_current_root_with_custody(path, diagnostic_ceiling, private_root=true)
}

///|
fn open_current_root_with_custody(
  path : String,
  diagnostic_ceiling : Int32,
  private_root~ : Bool,
) -> Result[Root, NativeRootOpenFailure] {
  if diagnostic_ceiling <= 0 {
    return Err({ original_issue: InvalidLimit, root: None, })
  }
  if !current_read_available_ffi() {
    return Err({ original_issue: scoped_read_refusal(-1), root: None, })
  }
  let encoded = @utf8.encode(path)
  let result = if private_root {
    acquire_current_private_root_ffi(
      encoded,
      encoded.length(),
      diagnostic_ceiling,
    )
  } else {
    acquire_current_root_ffi(encoded, encoded.length(), diagnostic_ceiling)
  }
  let status = acquisition_status_ffi(result)
  guard acquisition_has_original_ffi(result) else {
    return Err({ original_issue: scoped_read_refusal(status), root: None, })
  }
  let root = acquisition_root_ffi(result)
  if status != 0 {
    Err({ original_issue: scoped_read_refusal(status), root: Some(root), })
  } else if root_ready_ffi(root) {
    Ok(root)
  } else {
    Err({
      original_issue: RootOpen(decode_diagnostic_message(root_error_ffi(root))),
      root: Some(root),
    })
  }
}

///|
/// The caller holds the same original Domain around the whole managed call.
/// Every acquired child, including a failed open, retains its own context use
/// until original cleanup acknowledges it. No legacy allocation is substituted.
pub fn Root::open_child_with_custody(
  self : Root,
  name : String,
) -> Result[Root, NativeRootOpenFailure] {
  self.open_child_directory_with_custody(name, ordinary=false)
}

///|
/// Read one ordinary directory name under the original retained parent.
pub fn Root::open_file_directory_with_custody(
  self : Root,
  name : String,
) -> Result[Root, NativeRootOpenFailure] {
  self.open_child_directory_with_custody(name, ordinary=true)
}

///|
#borrow(root, name)
extern "C" fn open_child_file_directory_ffi(
  root : Root,
  name : Bytes,
  length : Int32,
) -> Root = "actql_native_filesystem_open_child_file_directory"

///|
fn Root::open_child_directory_with_custody(
  self : Root,
  name : String,
  ordinary~ : Bool,
) -> Result[Root, NativeRootOpenFailure] {
  if !(if ordinary {
      valid_file_component(name)
    } else {
      valid_object_name(name)
    }) {
    return Err({ original_issue: InvalidName, root: None, })
  }
  if !root_read_available_ffi(self) {
    return Err({ original_issue: scoped_read_refusal(-1), root: None, })
  }
  let encoded = @utf8.encode(name)
  let (child, status) = if root_is_scoped_ffi(self) {
    let result = acquire_scoped_child_root_ffi(
      self,
      encoded,
      encoded.length(),
      ordinary,
    )
    let status = acquisition_status_ffi(result)
    guard acquisition_has_original_ffi(result) else {
      return Err({ original_issue: scoped_read_refusal(status), root: None, })
    }
    (acquisition_root_ffi(result), status)
  } else if ordinary {
    (open_child_file_directory_ffi(self, encoded, encoded.length()), 0)
  } else {
    (open_child_root_ffi(self, encoded, encoded.length()), 0)
  }
  if status != 0 {
    Err({ original_issue: scoped_read_refusal(status), root: Some(child), })
  } else if root_ready_ffi(child) {
    Ok(child)
  } else {
    Err({
      original_issue: RootOpen(decode_diagnostic_message(root_error_ffi(child))),
      root: Some(child),
    })
  }
}

///|
fn open_scoped_reader_with_custody(
  root : Root,
  encoded : Bytes,
) -> Result[Reader, NativeReaderOpenFailure] {
  let result = acquire_scoped_reader_ffi(root, encoded, encoded.length())
  let status = acquisition_status_ffi(result)
  guard acquisition_has_original_ffi(result) else {
    return Err(reader_open_failure(scoped_read_refusal(status, reader=true)))
  }
  let reader = acquisition_reader_ffi(result)
  if status != 0 {
    return Err({
      original_issue: scoped_read_refusal(status, reader=true),
      reader: Some(reader),
    })
  }
  Ok(reader)
}
