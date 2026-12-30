///|
#cfg(not(target="js"))
type Root

///|
#cfg(not(target="js"))
type Lock

///|
#cfg(not(target="js"))
type Writer

///|
#cfg(not(target="js"))
type Reader

///|
#cfg(not(target="js"))
pub fn Root::close(_self : Root) -> Result[Unit, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn open_root(
  _path : String,
  diagnostic_ceiling~ : Int32? = None,
) -> Result[Root, NativeFilesystemIssue] {
  if diagnostic_ceiling is Some(limit) && limit <= 0 {
    return Err(InvalidLimit)
  }
  Err(UnsupportedTarget)
}

///|
pub fn open_private_root(
  _path : String,
  diagnostic_ceiling~ : Int32? = None,
) -> Result[Root, NativeFilesystemIssue] {
  if diagnostic_ceiling is Some(limit) && limit <= 0 {
    return Err(InvalidLimit)
  }
  Err(UnsupportedTarget)
}

///|
pub fn open_private_root_with_custody(
  _path : String,
  diagnostic_ceiling~ : Int32? = None,
) -> Result[Root, NativeRootOpenFailure] {
  if diagnostic_ceiling is Some(limit) && limit <= 0 {
    return Err({ original_issue: InvalidLimit, root: None, })
  }
  Err({ original_issue: UnsupportedTarget, root: None, })
}

///|
#cfg(not(target="js"))
pub fn Root::private_ownership(
  _self : Root,
) -> Result[NativeFileOwnership, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn Root::private_read_ownership(
  _self : Root,
) -> Result[NativeFileOwnership, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn Root::require_current_private_read(
  _self : Root,
) -> Result[Unit, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn Root::bootstrap_parent_ownership(
  _self : Root,
) -> Result[NativeFileOwnership, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn Root::lock_original_directory(
  _self : Root,
  _original : NativeFileOwnership,
  shared~ : Bool = false,
) -> Result[Unit, NativeFilesystemIssue] {
  ignore(shared)
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn Root::acquire_lock(
  _self : Root,
  _name : String,
) -> Result[Lock, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn Lock::close(_self : Lock) -> Bool {
  false
}

///|
#cfg(not(target="js"))
pub fn Root::create_writer(
  _self : Root,
  staging_name : String,
  max_bytes : Int64,
) -> Result[Writer, NativeFilesystemIssue] {
  ignore(staging_name)
  ignore(max_bytes)
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn Writer::append(
  _self : Writer,
  chunk : Bytes,
  length? : Int32,
) -> Result[Unit, NativeFilesystemIssue] {
  ignore(chunk)
  ignore(length)
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn Writer::seal(
  _self : Writer,
  final_name : String,
) -> Result[NativeFileGeneration, NativeFilesystemIssue] {
  ignore(final_name)
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn Writer::adopt_name(
  _self : Writer,
  _target : Root,
  _name : String,
) -> Result[Unit, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn Root::create_directory(
  _self : Root,
  _name : String,
  on_incomplete? : (NativeFileOwnership?) -> Unit,
) -> Result[NativeFileOwnership, NativeFilesystemIssue] {
  ignore(on_incomplete)
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn Root::inspect_directory(
  _self : Root,
  _name : String,
) -> Result[NativeFileOwnership?, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn Root::remove_directory(
  _self : Root,
  _name : String,
  _identity : NativeFileOwnership,
) -> Result[Bool, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn Root::open_child(
  _self : Root,
  _name : String,
) -> Result[Root, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn Writer::cancel(_self : Writer) -> Result[Unit, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn Writer::written(_self : Writer) -> Int64 {
  0L
}

///|
#cfg(not(target="js"))
pub fn Writer::is_sealed(_self : Writer) -> Bool {
  false
}

///|
#cfg(not(target="js"))
pub fn Writer::cleanup_pending(_self : Writer) -> Bool {
  false
}

///|
#cfg(not(target="js"))
pub fn Writer::ownership(_self : Writer) -> NativeFileOwnership {
  { device: 0UL, inode: 0UL, }
}

///|
#cfg(not(target="js"))
pub fn Root::verify_generation(
  _self : Root,
  name : String,
  generation : NativeFileGeneration,
) -> Bool {
  ignore(name)
  ignore(generation)
  false
}

///|
#cfg(not(target="js"))
pub fn Root::inspect_generation(
  _self : Root,
  _name : String,
) -> Result[NativeFileGeneration?, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn Root::sync_directory(
  _self : Root,
) -> Result[Unit, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn Root::reclaim_generation(
  _self : Root,
  name : String,
  generation : NativeFileGeneration,
) -> Result[Unit, NativeFilesystemIssue] {
  ignore(name)
  ignore(generation)
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn Root::open_reader(
  _self : Root,
  name : String,
  generation : NativeFileGeneration,
) -> Result[Reader, NativeFilesystemIssue] {
  ignore(name)
  ignore(generation)
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn Root::open_reader_with_custody(
  _self : Root,
  _name : String,
  _generation : NativeFileGeneration,
) -> Result[Reader, NativeReaderOpenFailure] {
  Err(reader_open_failure(UnsupportedTarget))
}

///|
#cfg(not(target="js"))
pub fn Reader::next(
  _self : Reader,
  max_bytes : Int32,
) -> Result[NativeFileChunk, NativeFilesystemIssue] {
  ignore(max_bytes)
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn Reader::finish(_self : Reader) -> Result[Unit, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn Reader::close(_self : Reader) -> Result[Unit, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
#warnings("-unused_value")
fn retain_native_import() -> Unit {
  ignore(@utf8.encode(""))
}

///|
pub fn open_root_with_custody(
  _path : String,
  diagnostic_ceiling~ : Int32? = None,
) -> Result[Root, NativeRootOpenFailure] {
  if diagnostic_ceiling is Some(limit) && limit <= 0 {
    return Err({ original_issue: InvalidLimit, root: None, })
  }
  Err({ original_issue: UnsupportedTarget, root: None, })
}

///|
#cfg(not(target="js"))
pub fn Root::acquire_lock_with_custody(
  _self : Root,
  _name : String,
) -> Result[Lock, NativeLockOpenFailure] {
  Err({
    original_issue: UnsupportedTarget,
    lock: None,
    advisory_port_absent: false,
  })
}

///|
#cfg(not(target="js"))
pub fn Root::acquire_exclusive_lock_with_custody(
  _self : Root,
  _name : String,
) -> Result[Lock, NativeLockOpenFailure] {
  Err({
    original_issue: UnsupportedTarget,
    lock: None,
    advisory_port_absent: false,
  })
}

///|
#cfg(not(target="js"))
pub fn Lock::close_checked(_self : Lock) -> Result[Unit, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn Root::create_file_writer_with_custody(
  _self : Root,
  _staging_name : String,
  _max_bytes : Int64,
) -> Result[Writer, NativeWriterOpenFailure] {
  Err({ original_issue: UnsupportedTarget, writer: None, })
}

///|
#cfg(not(target="js"))
pub fn Writer::link_staging_retaining_name(
  _self : Writer,
  _target : Root,
  _name : String,
) -> Result[NativeFileGeneration, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn Root::reclaim_file_generation(
  _self : Root,
  _name : String,
  _generation : NativeFileGeneration,
) -> Result[Unit, NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}

///|
#cfg(not(target="js"))
pub fn[E] Root::scan_file_names(
  _self : Root,
  _maximum : Int64,
  _visit : (String) -> Result[Unit, E],
) -> Result[Result[Unit, E], NativeFilesystemIssue] {
  Err(UnsupportedTarget)
}
