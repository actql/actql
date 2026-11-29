///|
type NativeFileObservation

///|
pub fn Writer::replace_observed_file(
  _self : Writer,
  _original : NativeFileObservation,
  _lock : Lock,
) -> Result[NativeFileGeneration, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Root::observe_file(
  _self : Root,
  _name : String,
) -> Result[NativeFileObservation, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativeFileObservation::generation(
  _self : NativeFileObservation,
) -> Result[NativeFileGeneration, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativeFileObservation::mode(
  _self : NativeFileObservation,
) -> Result[Int, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativeFileObservation::check_current(
  _self : NativeFileObservation,
) -> Result[Unit, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativeFileObservation::open_reader_with_custody(
  _self : NativeFileObservation,
) -> Result[Reader, NativeReaderOpenFailure] {
  Err(reader_open_failure(UnsupportedTarget))
}

///|
pub fn NativeFileObservation::check_reader(
  _self : NativeFileObservation,
  _reader : Reader,
) -> Result[Unit, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
type NativeOrdinaryFileObservation

///|
type NativeOrdinaryFileGeneration

///|
pub fn NativeDirectoryObservation::observe_ordinary_file(
  _self : NativeDirectoryObservation,
  _name : String,
) -> Result[NativeOrdinaryFileObservation, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativeOrdinaryFileObservation::metadata(
  _self : NativeOrdinaryFileObservation,
) -> Result[NativeOrdinaryFileMetadata, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativeOrdinaryFileObservation::check_current(
  _self : NativeOrdinaryFileObservation,
) -> Result[Unit, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativeOrdinaryFileObservation::remember_generation(
  _self : NativeOrdinaryFileObservation,
) -> Result[NativeOrdinaryFileGeneration, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativeOrdinaryFileObservation::check_original_generation(
  _self : NativeOrdinaryFileObservation,
  _original : NativeOrdinaryFileGeneration,
) -> Result[Unit, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NativeOrdinaryFileObservation::open_reader_with_custody(
  _self : NativeOrdinaryFileObservation,
) -> Result[Reader, NativeReaderOpenFailure] {
  Err(reader_open_failure(UnsupportedTarget))
}

///|
pub fn NativeOrdinaryFileObservation::check_reader(
  _self : NativeOrdinaryFileObservation,
  _reader : Reader,
) -> Result[Unit, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
type NativeObservedComponentMember

///|
pub fn NativeFileObservation::command_component_member(
  _self : NativeFileObservation,
  _kind : Int,
  _source : String,
  _manifest : String,
  _digest : String,
) -> Result[NativeObservedComponentMember, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}
