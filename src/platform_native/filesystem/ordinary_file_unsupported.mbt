///|
type NativeOrdinaryStageObservation

///|
#cfg(not(target="js"))
pub fn Writer::seal_file(
  _self : Writer,
  _name : String,
) -> Result[NativeFileGeneration, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Writer::publish_ordinary_file(
  _self : Writer,
  _directory : NativeDirectoryObservation,
  _name : String,
  _overwrite : Bool,
  _current : () -> Bool,
  verified_staging~ : NativeOrdinaryStageObservation? = None,
  before_rename~ : () -> Bool = () => true,
) -> Result[NativeFileGeneration, NativeFilesystemIssue] {
  ignore(verified_staging)
  ignore(before_rename)
  Err(UnsupportedTarget)
}

///|
pub fn Writer::observe_ordinary_staging(
  _self : Writer,
) -> Result[NativeOrdinaryStageObservation, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Writer::read_ordinary_staging(
  _self : Writer,
  _offset : Int32,
  _length : Int32,
) -> Result[Bytes, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn Root::inspect_file_generation(
  _self : Root,
  _name : String,
) -> Result[NativeFileGeneration?, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn Root::verify_file_generation(
  _self : Root,
  _name : String,
  _generation : NativeFileGeneration,
) -> Bool {
  false
}

///|
#cfg(not(target="js"))
pub fn Root::open_file_reader_with_custody(
  _self : Root,
  _name : String,
  _generation : NativeFileGeneration,
) -> Result[Reader, NativeReaderOpenFailure] {
  Err(reader_open_failure(UnsupportedTarget))
}
