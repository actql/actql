///|
pub fn Writer::seal_file(
  _self : Writer,
  _name : String,
) -> Result[NativeFileGeneration, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Root::inspect_file_generation(
  _self : Root,
  _name : String,
) -> Result[NativeFileGeneration?, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Root::verify_file_generation(
  _self : Root,
  _name : String,
  _generation : NativeFileGeneration,
) -> Bool {
  false
}

///|
pub fn Root::open_file_reader_with_custody(
  _self : Root,
  _name : String,
  _generation : NativeFileGeneration,
) -> Result[Reader, NativeReaderOpenFailure] {
  Err(reader_open_failure(UnsupportedTarget))
}

///|
pub fn Root::open_directory_entries(
  _self : Root,
) -> Result[Unit, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Root::read_directory_entry(
  _self : Root,
  _buffer : Bytes,
) -> Result[String?, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Root::close_directory_entries(
  _self : Root,
) -> Result[Unit, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Root::directory_entry_kind(
  _self : Root,
  _name : String,
) -> Result[NativeDirectoryEntryKind, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Reader::listing_metadata(
  _self : Reader,
) -> Result[NativeFileListingMetadata, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}
