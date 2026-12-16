///|
/// Synchronous file operations lent by one installed Local environment.
/// The Host owns the descriptor lifetime, names and generation matching.
/// Environments without Local directories do not supply this capability.
pub(all) struct LocalFilesystemPrimitives {
  real_path : (String) -> Result[String, NativeFilesystemIssue]
  open_read : (String) -> Result[Int32, NativeFilesystemIssue]
  open_advisory_lock : ((String, Bool, Bool) -> Result[
    Int32,
    NativeFilesystemIssue,
  ])?
  descriptor_info : (Int32) -> Result[
    @physical_operations.FileInformation,
    NativeFilesystemIssue,
  ]
  name_info : (String) -> Result[
    @physical_operations.FileInformation?,
    NativeFilesystemIssue,
  ]
  sync : (Int32) -> Result[Unit, NativeFilesystemIssue]
  sync_directory : (String) -> Result[Unit, NativeFilesystemIssue]
  read_at : (Int32, Int64, Int32) -> Result[Bytes, NativeFilesystemIssue]
  close : (Int32) -> Result[Unit, NativeFilesystemIssue]
  create_exclusive : (String, UInt32) -> Result[Int32, NativeFilesystemIssue]
  write_at : (Int32, Int64, Bytes, Int32, Int32) -> Result[
    Int32,
    NativeFilesystemIssue,
  ]
  link_exclusive : (String, String) -> Result[Unit, NativeFilesystemIssue]
  unlink : (String) -> Result[Unit, NativeFilesystemIssue]
  mkdir : (String, UInt32) -> Result[Unit, NativeFilesystemIssue]
  rmdir : (String) -> Result[Bool, NativeFilesystemIssue]
  effective_user : UInt32
  read_effective_account : (Bytes) -> Int32
}

///|
struct Root {
  primitives : LocalFilesystemPrimitives
  path : String
  private : Bool
  diagnostic_ceiling : Int32
  original : NativeFileOwnership
  mut directory_lock_attempted : Bool
  mut directory_lock : Lock?
  mut closed : Bool
}

///|
struct Reader {
  root : Root
  descriptor : Int32
  generation : NativeFileGeneration
  mut position : Int64
  mut finished : Bool
  mut closed : Bool
  mut close_failure : NativeFilesystemIssue?
}

///|
fn local_mode_is(
  info : @physical_operations.FileInformation,
  kind : UInt32,
) -> Bool {
  (info.mode & 0o170000U) == kind
}

///|
fn local_owner(
  info : @physical_operations.FileInformation,
) -> NativeFileOwnership {
  { device: info.device, inode: info.inode, }
}

///|
fn local_generation(
  info : @physical_operations.FileInformation,
) -> NativeFileGeneration {
  { device: info.device, inode: info.inode, size: info.size, }
}

///|
fn valid_local_root_path(path : String) -> Bool {
  guard path.has_prefix("/") && path.length() > 1 && path.length() <= 4096 else {
    return false
  }
  let mut first = true
  for part in path.split("/") {
    if first {
      first = false
    } else if part.is_empty() ||
      part == "." ||
      part == ".." ||
      part.contains("\u0000") {
      return false
    }
  }
  true
}

///|
/// Keep the canonical directory identity. Node does not need to keep a
/// directory descriptor after selecting it; an operation such as fsync
/// acquires and closes its own short-lived descriptor.
pub fn open_managed_local_root(
  primitives : LocalFilesystemPrimitives,
  path : String,
  private~ : Bool,
  diagnostic_ceiling~ : Int32,
) -> Result[Root, NativeRootOpenFailure] {
  guard diagnostic_ceiling > 0 else {
    return Err({ original_issue: InvalidLimit, root: None, })
  }
  guard valid_local_root_path(path) else {
    return Err({ original_issue: InvalidName, root: None, })
  }
  (primitives.real_path)(path)
  .bind(canonical => {
    observe_local_directory(primitives, canonical, private).map(original => {
      primitives,
      path: canonical,
      private,
      diagnostic_ceiling,
      original,
      directory_lock_attempted: false,
      directory_lock: None,
      closed: false,
    })
  })
  .map_err(issue => { original_issue: issue, root: None, })
}

///|
fn observe_local_directory(
  primitives : LocalFilesystemPrimitives,
  path : String,
  require_private : Bool,
) -> Result[NativeFileOwnership, NativeFilesystemIssue] {
  (primitives.name_info)(path).bind(observed => {
    guard observed is Some(info) &&
      local_mode_is(info, 0o040000U) &&
      info.links > 0UL &&
      (
        !require_private ||
        (
          info.owner == primitives.effective_user &&
          (info.mode & 0o777U) == 0o700U
        )
      ) else {
      return Err(GenerationMismatch)
    }
    Ok(local_owner(info))
  })
}

///|
fn Root::observe_ownership(
  self : Root,
  require_private : Bool,
) -> Result[NativeFileOwnership, NativeFilesystemIssue] {
  guard !self.closed else { return Err(GenerationMismatch) }
  observe_local_directory(self.primitives, self.path, require_private).bind(observed => {
    if observed == self.original {
      Ok(observed)
    } else {
      Err(GenerationMismatch)
    }
  })
}

///|
pub fn Root::private_ownership(
  self : Root,
) -> Result[NativeFileOwnership, NativeFilesystemIssue] {
  self.observe_ownership(true)
}

///|
pub fn Root::bootstrap_parent_ownership(
  self : Root,
) -> Result[NativeFileOwnership, NativeFilesystemIssue] {
  self.private_ownership()
}

///|
pub fn Root::require_current_original_read(
  self : Root,
) -> Result[Unit, NativeFilesystemIssue] {
  self.observe_ownership(self.private).map(_ => ())
}

///|
pub fn Root::close(self : Root) -> Result[Unit, NativeFilesystemIssue] {
  self.closed = true
  if self.directory_lock is Some(lock) {
    match lock.close_checked() {
      Err(issue) => return Err(issue)
      Ok(_) => self.directory_lock = None
    }
  }
  Ok(())
}

///|
fn Root::child_path(
  self : Root,
  name : String,
  ordinary~ : Bool = false,
) -> Result[String, NativeFilesystemIssue] {
  guard (if ordinary {
    valid_file_component(name)
  } else {
    valid_object_name(name)
  }) else {
    return Err(InvalidName)
  }
  self.require_current_original_read().map(_ => self.path + "/" + name)
}

///|
pub fn Root::open_child_with_custody(
  self : Root,
  name : String,
) -> Result[Root, NativeRootOpenFailure] {
  self
  .child_path(name)
  .bind(path => {
    observe_local_directory(self.primitives, path, self.private).map(original => {
      primitives: self.primitives,
      path,
      private: self.private,
      diagnostic_ceiling: self.diagnostic_ceiling,
      original,
      directory_lock_attempted: false,
      directory_lock: None,
      closed: false,
    })
  })
  .map_err(issue => { original_issue: issue, root: None, })
}

///|
pub fn Root::open_child(
  self : Root,
  name : String,
) -> Result[Root, NativeFilesystemIssue] {
  match self.open_child_with_custody(name) {
    Ok(value) => Ok(value)
    Err(failure) => failure.retry_cleanup().bind(_ => Err(failure.issue()))
  }
}

///|
pub fn Root::inspect_directory(
  self : Root,
  name : String,
) -> Result[NativeFileOwnership?, NativeFilesystemIssue] {
  self
  .child_path(name)
  .bind(self.primitives.name_info)
  .bind(value => {
    match value {
      None => Ok(None)
      Some(info) if local_mode_is(info, 0o040000U) =>
        Ok(Some(local_owner(info)))
      Some(_) => Err(GenerationMismatch)
    }
  })
}

///|
pub fn Root::inspect_generation(
  self : Root,
  name : String,
) -> Result[NativeFileGeneration?, NativeFilesystemIssue] {
  self.inspect_local_file(name, false)
}

///|
fn Root::inspect_local_file(
  self : Root,
  name : String,
  ordinary : Bool,
) -> Result[NativeFileGeneration?, NativeFilesystemIssue] {
  self
  .child_path(name, ordinary~)
  .bind(self.primitives.name_info)
  .bind(value => {
    match value {
      None => Ok(None)
      Some(info) if local_mode_is(info, 0o100000U) =>
        Ok(Some(local_generation(info)))
      Some(_) => Err(GenerationMismatch)
    }
  })
}

///|
pub fn Root::inspect_file_generation(
  self : Root,
  name : String,
) -> Result[NativeFileGeneration?, NativeFilesystemIssue] {
  self.inspect_local_file(name, true)
}

///|
pub fn Root::verify_generation(
  self : Root,
  name : String,
  generation : NativeFileGeneration,
) -> Bool {
  self.inspect_generation(name) is Ok(Some(actual)) && actual == generation
}

///|
pub fn Root::verify_file_generation(
  self : Root,
  name : String,
  generation : NativeFileGeneration,
) -> Bool {
  self.inspect_file_generation(name) is Ok(Some(actual)) && actual == generation
}

///|
pub fn Root::sync_directory(self : Root) -> Result[Unit, NativeFilesystemIssue] {
  self
  .require_current_original_read()
  .bind(_ => (self.primitives.sync_directory)(self.path))
}

///|
pub fn Root::open_reader(
  self : Root,
  name : String,
  generation : NativeFileGeneration,
) -> Result[Reader, NativeFilesystemIssue] {
  match self.open_reader_with_custody(name, generation) {
    Ok(reader) => Ok(reader)
    Err(failure) => failure.retry_cleanup().bind(_ => Err(failure.issue()))
  }
}

///|
pub fn Root::open_file_reader_with_custody(
  self : Root,
  name : String,
  generation : NativeFileGeneration,
) -> Result[Reader, NativeReaderOpenFailure] {
  self.open_local_reader(name, generation, true)
}

///|
pub fn Root::open_reader_with_custody(
  self : Root,
  name : String,
  generation : NativeFileGeneration,
) -> Result[Reader, NativeReaderOpenFailure] {
  self.open_local_reader(name, generation, false)
}

///|
fn Root::open_local_reader(
  self : Root,
  name : String,
  generation : NativeFileGeneration,
  ordinary : Bool,
) -> Result[Reader, NativeReaderOpenFailure] {
  guard generation.size >= 0L else {
    return Err(reader_open_failure(GenerationMismatch))
  }
  let descriptor = match
    self.child_path(name, ordinary~).bind(self.primitives.open_read) {
    Ok(value) => value
    Err(issue) => return Err(reader_open_failure(issue))
  }
  let reader : Reader = {
    root: self,
    generation,
    descriptor,
    position: 0L,
    finished: false,
    closed: false,
    close_failure: None,
  }
  match reader.require_generation() {
    Ok(_) => Ok(reader)
    Err(issue) => {
      let failure : NativeReaderOpenFailure = {
        original_issue: issue,
        reader: Some(reader),
      }
      ignore(failure.retry_cleanup())
      Err(failure)
    }
  }
}

///|
fn Reader::require_generation(
  self : Reader,
) -> Result[Unit, NativeFilesystemIssue] {
  guard !self.closed && self.close_failure is None else {
    return Err(ReaderClosed)
  }
  (self.root.primitives.descriptor_info)(self.descriptor).bind(info => {
    guard local_mode_is(info, 0o100000U) &&
      local_generation(info) == self.generation else {
      return Err(GenerationMismatch)
    }
    Ok(())
  })
}

///|
pub fn Reader::next(
  self : Reader,
  max_bytes : Int32,
) -> Result[NativeFileChunk, NativeFilesystemIssue] {
  guard max_bytes > 0 && max_bytes <= 1048576 else {
    return Err(InvalidReadSize)
  }
  guard !self.closed && self.close_failure is None else {
    return Err(ReaderClosed)
  }
  (self.root.primitives.read_at)(self.descriptor, self.position, max_bytes).bind(bytes => {
      if bytes.length() == 0 {
        return Ok({ bytes, eof: true, })
      }
      guard @physical_operations.advance_file_read_offset(
          self.position,
          self.generation.size,
          bytes.length(),
        )
        is Some(next) else {
        return Err(GenerationMismatch)
      }
      self.position = next
      Ok({ bytes, eof: false, })
    },
  )
}

///|
pub fn Reader::finish(self : Reader) -> Result[Unit, NativeFilesystemIssue] {
  if self.finished {
    return Ok(())
  }
  guard self.position == self.generation.size else {
    return Err(IncompleteRead)
  }
  self
  .require_generation()
  .bind(_ => self.close())
  .map(_ => self.finished = true)
}

///|
pub fn Reader::close(self : Reader) -> Result[Unit, NativeFilesystemIssue] {
  if self.closed {
    return Ok(())
  }
  if self.close_failure is Some(issue) {
    return Err(issue)
  }
  match (self.root.primitives.close)(self.descriptor) {
    Ok(_) => {
      self.closed = true
      Ok(())
    }
    Err(issue) => {
      self.close_failure = Some(issue)
      Err(issue)
    }
  }
}

///|
/// Bind one installed Local filesystem to the existing Host Root entrance.
pub fn managed_local_root_opener(
  primitives : LocalFilesystemPrimitives,
) -> LocalRootOpener {
  (path, private, diagnostic_ceiling) => {
    open_managed_local_root(primitives, path, private~, diagnostic_ceiling~)
  }
}
