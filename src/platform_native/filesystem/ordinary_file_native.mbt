///|
// An ordinary path's basename, not an internal Store object identifier. Keep
// exact Unicode and whitespace; the actual filesystem decides its name limit.
// Traversal, separators and NUL cannot name one child of this original Root.
fn valid_file_component(name : String) -> Bool {
  if name.is_empty() || name == "." || name == ".." {
    return false
  }
  for character in name.iter() {
    if character == '/' || character.to_int() == 0 {
      return false
    }
  }
  true
}

///|
/// Seal to one ordinary basename through the same exclusive link, original
/// generation and pending-cleanup path. This never replaces an existing name.
pub fn Writer::seal_file(
  self : Writer,
  name : String,
) -> Result[NativeFileGeneration, NativeFilesystemIssue] {
  if !valid_file_component(name) {
    return Err(InvalidName)
  }
  self.seal_named_file(name)
}

///|
pub fn Root::inspect_file_generation(
  self : Root,
  name : String,
) -> Result[NativeFileGeneration?, NativeFilesystemIssue] {
  if !valid_file_component(name) {
    return Err(InvalidName)
  }
  self.inspect_named_file_generation(name)
}

///|
pub fn Root::verify_file_generation(
  self : Root,
  name : String,
  generation : NativeFileGeneration,
) -> Bool {
  if !valid_file_component(name) {
    return false
  }
  self.verify_named_file_generation(name, generation)
}

///|
/// The same exact generation and entered-read constructor. Failed acquisition
/// retains its original Reader and cleanup issue; the name issues no authority.
pub fn Root::open_file_reader_with_custody(
  self : Root,
  name : String,
  generation : NativeFileGeneration,
) -> Result[Reader, NativeReaderOpenFailure] {
  if !valid_file_component(name) {
    return Err(reader_open_failure(InvalidName))
  }
  self.open_named_file_reader_with_custody(name, generation)
}

///|
#borrow(root)
extern "C" fn open_directory_entries_ffi(root : Root) -> Int32 = "actql_native_filesystem_open_directory_entries"

///|
#borrow(root, output)
extern "C" fn read_directory_entry_ffi(
  root : Root,
  output : Bytes,
  capacity : Int32,
) -> Int32 = "actql_native_filesystem_read_directory_entry"

///|
#borrow(root)
extern "C" fn close_directory_entries_ffi(root : Root) -> Int32 = "actql_native_filesystem_close_directory_entries"

///|
/// Borrow the descriptor of the original current Root. The caller still
/// supplies its admitted filename, traversal, byte, and time bounds.
pub fn Root::open_directory_entries(
  self : Root,
) -> Result[Unit, NativeFilesystemIssue] {
  guard root_read_available_ffi(self) else {
    return Err(Read("Directory read scope was refused"))
  }
  let status = open_directory_entries_ffi(self)
  if status == 0 {
    Ok(())
  } else {
    Err(Read("open directory: OS error \{status}"))
  }
}

///|
/// Read at most one directory entry into the caller's reusable buffer.
pub fn Root::read_directory_entry(
  self : Root,
  buffer : Bytes,
) -> Result[String?, NativeFilesystemIssue] {
  guard root_read_available_ffi(self) else {
    return Err(Read("Directory read scope was refused"))
  }
  let count = read_directory_entry_ffi(self, buffer, buffer.length())
  if count == 0 {
    return Ok(None)
  }
  if count < 0 {
    return Err(Read("read directory: OS error \{-count}"))
  }
  Ok(Some(@utf8.decode(buffer[:count]))) catch {
    _ => Err(InvalidName)
  }
}

///|
/// A failed close consumes the stream and keeps its uncertainty on the Root.
pub fn Root::close_directory_entries(
  self : Root,
) -> Result[Unit, NativeFilesystemIssue] {
  let status = close_directory_entries_ffi(self)
  if status == 0 {
    Ok(())
  } else {
    Err(Cleanup(decode_diagnostic_message(root_error_ffi(self))))
  }
}

///|
#borrow(root, name)
extern "C" fn directory_entry_mode_ffi(
  root : Root,
  name : Bytes,
  length : Int32,
) -> Int32 = "actql_native_filesystem_directory_entry_mode"

///|
pub fn Root::directory_entry_kind(
  self : Root,
  name : String,
) -> Result[NativeDirectoryEntryKind, NativeFilesystemIssue] {
  guard valid_file_component(name) else { return Err(InvalidName) }
  guard root_read_available_ffi(self) else {
    return Err(Read("Directory read scope was refused"))
  }
  let bytes = @utf8.encode(name)
  let mode = directory_entry_mode_ffi(self, bytes, bytes.length())
  guard mode >= 0 else {
    return Err(Read("inspect directory entry: OS error \{-mode}"))
  }
  // Darwin and Linux use the same file type bits in st_mode.
  match mode & 0xF000 {
    0x8000 => Ok(EntryFile)
    0x4000 => Ok(EntryDirectory)
    _ => Ok(EntryOther)
  }
}

///|
#borrow(reader, output)
extern "C" fn read_file_metadata_ffi(
  reader : Reader,
  output : FixedArray[UInt64],
) -> Int32 = "actql_native_filesystem_read_file_metadata"

///|
pub fn Reader::listing_metadata(
  self : Reader,
) -> Result[NativeFileListingMetadata, NativeFilesystemIssue] {
  guard reader_read_available_ffi(self) else {
    return Err(Read("File metadata scope was refused"))
  }
  let observed = FixedArray::make(12, 0UL)
  let status = read_file_metadata_ffi(self, observed)
  if status != 0 {
    return Err(Read("inspect acquired file: OS error \{status}"))
  }
  if observed[6] == 0UL || observed[9] >= 1000000000UL {
    return Err(GenerationMismatch)
  }
  Ok({
    size: observed[7].reinterpret_as_int64(),
    modified_seconds: observed[8].reinterpret_as_int64(),
    modified_nanos: observed[9].to_int(),
  })
}
