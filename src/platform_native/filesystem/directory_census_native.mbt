///|
#borrow(root, frame)
extern "C" fn directory_census_ffi(
  root : Root,
  frame : Bytes,
  length : Int32,
  count : Int32,
) -> Int32 = "actql_native_filesystem_directory_census"

///|
#borrow(root, frame)
extern "C" fn command_directory_census_ffi(
  root : Root,
  frame : Bytes,
  length : Int32,
  count : Int32,
) -> Int32 = "actql_native_filesystem_command_directory_census"

///|
#borrow(root)
extern "C" fn open_directory_stream_ffi(root : Root) -> Int32 = "actql_native_filesystem_open_directory_stream"

///|
#borrow(root, name)
extern "C" fn read_directory_name_ffi(
  root : Root,
  name : Bytes,
  capacity : Int32,
) -> Int32 = "actql_native_filesystem_read_directory_name"

///|
#borrow(root)
extern "C" fn close_directory_stream_ffi(root : Root) -> Int32 = "actql_native_filesystem_close_directory_stream"

///|
/// The stream remains owned by its original Root until close is acknowledged.
struct NativeFileNameCursor {
  root : Root
  buffer : Bytes
  mut closed : Result[Unit, NativeFilesystemIssue]?
}

///|
pub fn Root::open_file_name_cursor(
  self : Root,
) -> Result[NativeFileNameCursor, NativeFilesystemIssue] {
  match open_directory_stream_ffi(self) {
    0 => Ok({ root: self, buffer: Bytes::make(255, b'\x00'), closed: None, })
    3 => Err(Cleanup(decode_diagnostic_message(root_error_ffi(self))))
    _ => Err(Read(decode_diagnostic_message(root_error_ffi(self))))
  }
}

///|
/// The name is borrowed until the next step on this cursor.
pub fn NativeFileNameCursor::next(
  self : Self,
) -> Result[BytesView?, NativeFilesystemIssue] {
  guard self.closed is None else { return Err(GenerationMismatch) }
  let buffer = self.buffer
  match read_directory_name_ffi(self.root, buffer, buffer.length()) {
    0 => Ok(None)
    -2 => Err(InvalidName)
    -1 => Err(Read(decode_diagnostic_message(root_error_ffi(self.root))))
    size => Ok(Some(buffer[:size]))
  }
}

///|
pub fn NativeFileNameCursor::close(
  self : Self,
) -> Result[Unit, NativeFilesystemIssue] {
  if self.closed is Some(outcome) {
    return outcome
  }
  let outcome = if close_directory_stream_ffi(self.root) == 0 {
    Ok(())
  } else {
    Err(Cleanup(decode_diagnostic_message(root_error_ffi(self.root))))
  }
  self.closed = Some(outcome)
  outcome
}

///|
/// Visit immediate names in the pinned directory with bounded memory.
pub fn[E] Root::scan_file_names(
  self : Root,
  maximum : Int64,
  visit : (String) -> Result[Unit, E],
) -> Result[Result[Unit, E], NativeFilesystemIssue] {
  guard maximum >= 0L else { return Err(InvalidLimit) }
  self
  .open_file_name_cursor()
  .bind(cursor => {
    let scanned = visit_file_name_stream(maximum, () => cursor.next(), visit)
    cursor.close().bind(_ => scanned)
  })
}

///|
// Census-only directory spelling required by the selected npm scope route.
// It does not change Writer/Reader/Store object names or select a package.
fn valid_census_member_name(entry : NativeDirectoryMember) -> Bool {
  valid_object_name(entry.name) ||
  (entry.kind == Directory && entry.name == "@actql")
}

///|
/// Compare a bounded expected set against this same opened Root. Unknown names
/// are not accumulated. This does not verify the Root's named namespace, file
/// modes/bytes/hashes or provide a complete-product witness or permission.
/// Entries use the formal inventory's ASCII name order, not Core shortlex.
/// The caller must retain the same Root on cleanup error until its actual ACK.
pub fn Root::check_directory_members(
  self : Root,
  expected : Array[NativeDirectoryMember],
  command_preparation~ : Bool = false,
) -> Result[Unit, NativeFilesystemIssue] {
  // Existing product inventory intake ceilings only; not workspace funding.
  if expected.length() > (8192 - 5) / 5 {
    return Err(CapacityExceeded)
  }
  let mut size = 0
  for entry in expected {
    if !valid_census_member_name(entry) {
      return Err(InvalidName)
    }
    if size > 65536 - entry.name.length() - 2 {
      return Err(CapacityExceeded)
    }
    size += entry.name.length() + 2
  }
  let frame : Array[Byte] = []
  for entry in expected {
    frame.push(
      match entry.kind {
        File => b'f'
        Directory => b'd'
      },
    )
    for byte in @utf8.encode(entry.name) {
      frame.push(byte)
    }
    frame.push(b'\x00')
  }
  let bytes = Bytes::from_array(frame)
  let observed = if command_preparation {
    command_directory_census_ffi(self, bytes, bytes.length(), expected.length())
  } else {
    directory_census_ffi(self, bytes, bytes.length(), expected.length())
  }
  match observed {
    0 => Ok(())
    1 => Err(GenerationMismatch)
    2 => Err(CapacityExceeded)
    3 => Err(Cleanup(decode_diagnostic_message(root_error_ffi(self))))
    4 => Err(InvalidName)
    _ => Err(Read(decode_diagnostic_message(root_error_ffi(self))))
  }
}
