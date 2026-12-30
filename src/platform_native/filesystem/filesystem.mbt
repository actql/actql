///|
pub(all) enum NativeFilesystemIssue {
  UnsupportedTarget
  InvalidName
  InvalidLimit
  RootOpen(String)
  Lock(String)
  WriterCreate(String)
  CapacityExceeded
  WriterClosed
  Write(String)
  Conflict
  GenerationMismatch
  InvalidReadSize
  IncompleteRead
  ReaderClosed
  Read(String)
  Seal(String)
  Cleanup(String)
  AdvisoryLockHeld
  DirectoryCreationRefused(NativeDirectoryCreationRefusal)
}

///|
/// A refusal known to have acquired no child directory.
pub(all) enum NativeDirectoryCreationRefusal {
  PermissionDenied
  ReadOnlyFilesystem
  NoSpace
  QuotaExceeded
}

///|
/// Report the cause without exposing a physical path or the Provider's error text.
pub fn NativeDirectoryCreationRefusal::diagnostic(
  self : Self,
) -> (String, String) {
  match self {
    PermissionDenied =>
      ("PermissionDenied", "The Store directory did not permit creation.")
    ReadOnlyFilesystem => ("ReadOnlyFilesystem", "The filesystem is read-only.")
    NoSpace => ("NoSpace", "The filesystem has no free space.")
    QuotaExceeded => ("QuotaExceeded", "The filesystem quota was exceeded.")
  }
}

///|
#derive(Eq, Debug)
pub(all) struct NativeFileGeneration {
  device : UInt64
  inode : UInt64
  size : Int64
}

///|
/// Stable ownership acquired by one successful exclusive file creation. File
/// length is deliberately excluded because a staging allocation grows while
/// the same owner writes it.
#derive(Eq, Debug)
pub(all) struct NativeFileOwnership {
  device : UInt64
  inode : UInt64
}

///|
pub(all) struct NativeFileChunk {
  bytes : Bytes
  eof : Bool
}

///|
/// Expected immediate member shape for a physical directory comparison only.
/// It is not namespace custody, authority or an admitted package descriptor.
#derive(Eq, Debug)
pub(all) enum NativeDirectoryMemberKind {
  File
  Directory
}

///|
pub(all) struct NativeDirectoryMember {
  name : String
  kind : NativeDirectoryMemberKind
}

///|
/// Refusal from the existing Reader constructor, with the same rejected Reader
/// retained when its close result was not acknowledged. It never admits reads.
struct NativeReaderOpenFailure {
  original_issue : NativeFilesystemIssue
  mut reader : Reader?
}

///|
pub fn NativeReaderOpenFailure::issue(
  self : NativeReaderOpenFailure,
) -> NativeFilesystemIssue {
  self.original_issue
}

///|
pub fn NativeReaderOpenFailure::retry_cleanup(
  self : NativeReaderOpenFailure,
) -> Result[Unit, NativeFilesystemIssue] {
  guard self.reader is Some(reader) else { return Ok(()) }
  match reader.close() {
    Ok(_) => {
      self.reader = None
      Ok(())
    }
    Err(issue) => Err(issue)
  }
}

///|
fn reader_open_failure(
  issue : NativeFilesystemIssue,
) -> NativeReaderOpenFailure {
  { original_issue: issue, reader: None, }
}

///|
/// The same rejected directory object, distinct from read authority or an
/// admitted Root. Successful cleanup retires only its original descriptor.
struct NativeRootOpenFailure {
  original_issue : NativeFilesystemIssue
  mut root : Root?
}

///|
pub fn NativeRootOpenFailure::issue(
  self : NativeRootOpenFailure,
) -> NativeFilesystemIssue {
  self.original_issue
}

///|
pub fn NativeRootOpenFailure::retry_cleanup(
  self : NativeRootOpenFailure,
) -> Result[Unit, NativeFilesystemIssue] {
  guard self.root is Some(original) else { return Ok(()) }
  match original.close() {
    Ok(_) => {
      self.root = None
      Ok(())
    }
    Err(issue) => Err(issue)
  }
}

///|
/// A rejected Lock retains the actual constructor object and primary refusal.
/// Unknown close stays with this same object; it never retries a raw FD.
struct NativeLockOpenFailure {
  original_issue : NativeFilesystemIssue
  mut lock : Lock?
  advisory_port_absent : Bool
}

///|
pub fn NativeLockOpenFailure::issue(
  self : NativeLockOpenFailure,
) -> NativeFilesystemIssue {
  self.original_issue
}

///|
pub fn NativeLockOpenFailure::retry_cleanup(
  self : NativeLockOpenFailure,
) -> Result[Unit, NativeFilesystemIssue] {
  guard self.lock is Some(original) else { return Ok(()) }
  match original.close_checked() {
    Ok(_) => {
      self.lock = None
      Ok(())
    }
    Err(issue) => Err(issue)
  }
}

///|
/// The installed environment retains this same filesystem operation table.
pub type LocalRootPrimitives = @local_primitives.LocalFilesystemPrimitives[
  NativeFilesystemIssue,
]

///|
pub type LocalOrdinaryFileWrite = @local_primitives.LocalOrdinaryFileWrite[
  NativeFilesystemIssue,
]

///|
/// Open a Root from the caller's entered Native Read or the operation table
/// supplied by the installed environment. Neither provides Host authority.
pub fn open_root_in_current_read_context_with_custody(
  path : String,
  diagnostic_ceiling : Int32,
  private_root~ : Bool = false,
  primitives? : LocalRootPrimitives,
) -> Result[Root, NativeRootOpenFailure] {
  guard diagnostic_ceiling > 0 else {
    return Err({ original_issue: InvalidLimit, root: None, })
  }
  match primitives {
    None => open_entered_read_root(path, diagnostic_ceiling, private_root)
    Some(port) =>
      open_installed_root(path, diagnostic_ceiling, private_root, port)
  }
}
