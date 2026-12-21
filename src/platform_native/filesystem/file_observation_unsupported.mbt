///|
#cfg(not(target="js"))
type NativeFileObservation

///|
#cfg(not(target="js"))
pub fn Writer::replace_observed_file(
  _self : Writer,
  _original : NativeFileObservation,
  _lock : Lock,
) -> Result[NativeFileGeneration, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn Root::observe_file(
  _self : Root,
  _name : String,
) -> Result[NativeFileObservation, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn NativeFileObservation::generation(
  _self : NativeFileObservation,
) -> Result[NativeFileGeneration, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn NativeFileObservation::mode(
  _self : NativeFileObservation,
) -> Result[Int32, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn NativeFileObservation::check_current(
  _self : NativeFileObservation,
) -> Result[Unit, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn NativeFileObservation::open_reader_with_custody(
  _self : NativeFileObservation,
) -> Result[Reader, NativeReaderOpenFailure] {
  Err(reader_open_failure(UnsupportedTarget))
}

///|
#cfg(not(target="js"))
pub fn NativeFileObservation::check_reader(
  _self : NativeFileObservation,
  _reader : Reader,
) -> Result[Unit, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
type NativeObservedComponentMember

///|
pub fn NativeFileObservation::command_component_member(
  _self : NativeFileObservation,
  _kind : Int32,
  _source : String,
  _manifest : String,
  _declared_sha256 : String,
) -> Result[NativeObservedComponentMember, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn Root::observe_file_component(
  _self : Root,
  _name : String,
) -> Result[NativeFileObservation, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn NativeFileObservation::modified(
  _self : Self,
) -> Result[(Int64, Int32), NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn Root::directory_entry_kind(
  _self : Root,
  _name : String,
) -> Result[NativeDirectoryMemberKind?, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}
