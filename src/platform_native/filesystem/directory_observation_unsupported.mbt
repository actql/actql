///|
type NativeDirectoryObservation

///|
type NativeDirectoryInventory

///|
type NativeDirectoryEntry

///|
pub fn Root::observe_directory(
  _self : Root,
) -> Result[NativeDirectoryObservation, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativeDirectoryObservation::check_current(
  _self : NativeDirectoryObservation,
) -> Result[Unit, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativeDirectoryObservation::identity(
  _self : NativeDirectoryObservation,
) -> Result[NativeFileOwnership, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativeDirectoryObservation::capture_command_entries(
  _self : NativeDirectoryObservation,
  _max_entries : Int,
  _max_bytes : Int,
  _before_capture : (Int, Int) -> Result[Unit, NativeFilesystemIssue],
) -> Result[NativeDirectoryInventory, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativeDirectoryInventory::check_current(
  _self : NativeDirectoryInventory,
) -> Result[Unit, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativeDirectoryInventory::next(
  _self : NativeDirectoryInventory,
  _before_name : (Int) -> Result[Unit, NativeFilesystemIssue],
) -> Result[NativeDirectoryEntry?, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativeDirectoryEntry::facts(
  _self : NativeDirectoryEntry,
) -> Result[(String, NativeDirectoryEntryKind), NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativeDirectoryEntry::observe_file(
  _self : NativeDirectoryEntry,
) -> Result[NativeOrdinaryFileObservation, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}
