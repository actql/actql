///|
pub fn Root::check_directory_members(
  _self : Root,
  _expected : Array[NativeDirectoryMember],
  command_preparation~ : Bool = false,
) -> Result[Unit, NativeFilesystemIssue] {
  ignore(command_preparation)
  Err(UnsupportedTarget)
}

///|
type NativeFileNameCursor

///|
pub fn Root::open_file_name_cursor(
  _self : Root,
) -> Result[NativeFileNameCursor, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativeFileNameCursor::next(
  _self : Self,
) -> Result[BytesView?, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativeFileNameCursor::close(
  _self : Self,
) -> Result[Unit, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}
