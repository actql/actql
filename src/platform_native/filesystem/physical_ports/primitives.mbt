///|
/// Synchronous file operations lent by one installed Local environment.
/// The Host owns the descriptor lifetime, names and generation matching.
/// Environments without Local directories do not supply this capability.
pub(all) struct LocalFilesystemPrimitives[Issue] {
  real_path : (String) -> Result[String, Issue]
  open_read : (String) -> Result[Int32, Issue]
  open_advisory_lock : ((String, Bool, Bool) -> Result[Int32, Issue])?
  descriptor_info : (Int32) -> Result[
    @physical_operations.FileInformation,
    Issue,
  ]
  name_info : (String) -> Result[@physical_operations.FileInformation?, Issue]
  set_mode : (Int32, UInt32) -> Result[Unit, Issue]
  sync : (Int32) -> Result[Unit, Issue]
  sync_directory : (String) -> Result[Unit, Issue]
  read_at : (Int32, Int64, Int32) -> Result[Bytes, Issue]
  close : (Int32) -> Result[Unit, Issue]
  create_exclusive : (String, UInt32) -> Result[Int32, Issue]
  ordinary_file_write : LocalOrdinaryFileWrite[Issue]?
  write_at : (Int32, Int64, Bytes, Int32, Int32) -> Result[Int32, Issue]
  link_exclusive : (String, String) -> Result[Unit, Issue]
  rename : (String, String) -> Result[Unit, Issue]
  unlink : (String) -> Result[Unit, Issue]
  mkdir : (String, UInt32) -> Result[Unit, Issue]
  rmdir : (String) -> Result[Bool, Issue]
  open_directory : (String) -> Result[LocalDirectoryStream[Issue], Issue]
  effective_user : UInt32
  private_file_platform : Byte
  read_effective_account : (Bytes) -> Int32
}

///|
/// Physical layout from the same installed descriptor implementation.
pub(all) struct LocalOrdinaryFileWriteLayout {
  native_original_bytes : Int64
  max_root_bytes : Int32
  max_name_bytes : Int32
  max_depth : Int32
  write_quantum_bytes : Int32
}

///|
/// An inert physical child until start. The caller retains close before
/// entering start, including when a named acquisition fails partway.
pub(all) struct LocalOrdinaryFileWriter[Issue] {
  start : () -> Result[Unit, Issue]
  append : (Bytes) -> Result[Unit, Issue]
  read_staging : (Int32, Int32) -> Result[Bytes, Issue]
  publish : (() -> Bool) -> Result[(UInt64, UInt64, Int64), Issue]
  close : () -> Bool
}

///|
/// Root path, relative path, temporary component, byte extent, overwrite,
/// adopted device and inode, and the original caller's currentness fence.
pub(all) struct LocalOrdinaryFileWrite[Issue] {
  layout : LocalOrdinaryFileWriteLayout
  prepare : (String, String, String, Int64, Bool, UInt64, UInt64, () -> Bool) -> Result[
    LocalOrdinaryFileWriter[Issue],
    Issue,
  ]
}

///|
/// One installed directory stream, held by the caller until close returns.
pub(all) struct LocalDirectoryStream[Issue] {
  read_name : () -> Result[Bytes?, Issue]
  close : () -> Result[Unit, Issue]
}
