///|
#borrow(writer, root)
extern "C" fn replacement_writer_state_ffi(
  writer : Writer,
  root : Root,
) -> UInt32 = "actql_native_filesystem_replacement_writer_state"

///|
#borrow(lock, root)
extern "C" fn replacement_lock_state_ffi(lock : Lock, root : Root) -> UInt32 = "actql_native_filesystem_replacement_lock_state"

///|
#borrow(root, original)
extern "C" fn replacement_root_current_ffi(
  root : Root,
  original : NativeObservedFileStat,
) -> Bool = "actql_native_filesystem_replacement_root_current"

///|
extern "C" fn replacement_effective_owner_ffi() -> UInt32 = "actql_native_filesystem_replacement_effective_owner"

///|
#borrow(writer, name)
extern "C" fn compare_staging_name_ffi(writer : Writer, name : Bytes) -> Int32 = "actql_native_filesystem_compare_staging_name"

///|
#borrow(lock, name)
extern "C" fn compare_replacement_lock_name_ffi(
  lock : Lock,
  name : Bytes,
) -> Int32 = "actql_native_filesystem_compare_replacement_lock_name"

///|
#borrow(original, out)
extern "C" fn replacement_original_stat_ffi(
  original : NativeObservedFileStat,
  out : FixedArray[UInt64],
) -> Bool = "actql_native_filesystem_replacement_original_stat"

///|
#borrow(root, name, out)
extern "C" fn replacement_name_stat_ffi(
  root : Root,
  name : Bytes,
  out : FixedArray[UInt64],
) -> Bool = "actql_native_filesystem_replacement_name_stat"

///|
#borrow(writer, out)
extern "C" fn replacement_staging_stat_ffi(
  writer : Writer,
  out : FixedArray[UInt64],
) -> Bool = "actql_native_filesystem_replacement_staging_stat"

///|
#borrow(writer, out)
extern "C" fn replacement_staging_name_stat_ffi(
  writer : Writer,
  out : FixedArray[UInt64],
) -> Bool = "actql_native_filesystem_replacement_staging_name_stat"

///|
#borrow(lock, out)
extern "C" fn replacement_lock_stat_ffi(
  lock : Lock,
  out : FixedArray[UInt64],
) -> Bool = "actql_native_filesystem_replacement_lock_stat"

///|
#borrow(writer)
extern "C" fn latch_replacement_ffi(writer : Writer) -> Unit = "actql_native_filesystem_latch_replacement"

///|
#borrow(writer)
extern "C" fn replacement_chmod_once_ffi(
  writer : Writer,
  mode : UInt32,
) -> Int32 = "actql_native_filesystem_replacement_chmod_once"

///|
#borrow(writer)
extern "C" fn replacement_sync_staging_once_ffi(writer : Writer) -> Int32 = "actql_native_filesystem_replacement_sync_staging_once"

///|
#borrow(writer)
extern "C" fn replacement_close_once_ffi(writer : Writer) -> Int32 = "actql_native_filesystem_replacement_close_once"

///|
#borrow(writer, target)
extern "C" fn replacement_rename_once_ffi(
  writer : Writer,
  target : Bytes,
  overwrite : Bool,
) -> Int32 = "actql_native_filesystem_replacement_rename_once"

///|
#borrow(writer)
extern "C" fn record_replacement_rename_ffi(writer : Writer) -> Unit = "actql_native_filesystem_record_replacement_rename"

///|
#borrow(writer)
extern "C" fn record_replacement_seal_ffi(writer : Writer) -> Unit = "actql_native_filesystem_record_replacement_seal"

///|
fn read_replacement_observation(
  out : FixedArray[UInt64],
) -> @file_replacement.ObservedFile {
  {
    regular: out[0] != 0UL,
    info: {
      device: out[1],
      inode: out[2],
      mode: out[3].to_uint(),
      owner: out[4].to_uint(),
      group: out[5].to_uint(),
      links: out[6],
      size: out[7].reinterpret_as_int64(),
      modified: {
        seconds: out[8].reinterpret_as_int64(),
        nanoseconds: out[9].to_int(),
      },
      changed: {
        seconds: out[10].reinterpret_as_int64(),
        nanoseconds: out[11].to_int(),
      },
    },
  }
}

///|
fn replacement_generation_matches(
  file : @file_replacement.ObservedFile,
  generation : NativeFileGeneration,
) -> Bool {
  file.regular &&
  file.info.size >= 0L &&
  file.info.device == generation.device &&
  file.info.inode == generation.inode &&
  file.info.size == generation.size
}

///|
fn replacement_lock_matches(
  root : Root,
  lock : Lock,
  lock_name : Bytes,
  out : FixedArray[UInt64],
) -> Bool {
  // Same rooted, ready and live lock, with its exclusive named path still held.
  guard replacement_lock_state_ffi(lock, root) == 63U &&
    compare_replacement_lock_name_ffi(lock, lock_name) == 0 &&
    replacement_lock_stat_ffi(lock, out) else {
    return false
  }
  let held = read_replacement_observation(out)
  held.regular &&
  held.info.links == 1UL &&
  held.info.owner == replacement_effective_owner_ffi() &&
  (held.info.mode & 0o7777U) == 0o600U &&
  replacement_name_stat_ffi(root, lock_name, out) &&
  held.same_file(read_replacement_observation(out))
}

///|
fn Writer::replacement_os_result(
  self : Writer,
  operation : Bytes,
  error : Int32,
) -> Result[Unit, NativeFilesystemIssue] {
  if error == 0 {
    Ok(())
  } else {
    writer_record_cleanup_error_ffi(self, operation, error)
    Err(Write(writer_message(self)))
  }
}

///|
/// Replace the same observed ordinary file under its already held same-Root
/// exclusive lock. The caller has admitted its original durable claim.
/// Once mutation starts, this Writer can only finish or retire its original staging.
pub fn Writer::replace_observed_file(
  self : Writer,
  original : NativeFileObservation,
  lock : Lock,
) -> Result[NativeFileGeneration, NativeFilesystemIssue] {
  let root = original.root
  let state = replacement_writer_state_ffi(self, root)
  // Ready with an open descriptor and staging entry, before any terminal or cleanup work.
  guard (state & 255U) == 7U else { return Err(WriterClosed) }
  guard (state & 256U) != 0U &&
    (replacement_lock_state_ffi(lock, root) & 15U) == 15U &&
    replacement_root_current_ffi(root, original.stat) &&
    valid_file_component(original.name) else {
    return Err(GenerationMismatch)
  }
  let target = @utf8.encode(original.name + "\u{0000}")
  let lock_name = @utf8.encode(original.name + ".actql-write.lock\u{0000}")
  let out = FixedArray::make(12, 0UL)
  guard compare_staging_name_ffi(self, target) != 0 &&
    replacement_original_stat_ffi(original.stat, out) else {
    return Err(GenerationMismatch)
  }
  let saved = read_replacement_observation(out)
  guard replacement_name_stat_ffi(root, target, out) else {
    return Err(GenerationMismatch)
  }
  let current = read_replacement_observation(out)
  guard saved.same_file(current) &&
    current.info.links == 1UL &&
    current.info.owner == replacement_effective_owner_ffi() &&
    (current.info.mode & 0o200U) != 0U &&
    replacement_lock_matches(root, lock, lock_name, out) else {
    return Err(GenerationMismatch)
  }
  let generation : NativeFileGeneration = {
    device: writer_device_ffi(self),
    inode: writer_inode_ffi(self),
    size: writer_written_ffi(self),
  }
  guard replacement_staging_stat_ffi(self, out) else {
    return Err(GenerationMismatch)
  }
  let staging = read_replacement_observation(out)
  let named_staging_matches = () => {
    replacement_staging_name_stat_ffi(self, out) &&
    replacement_generation_matches(
      read_replacement_observation(out),
      generation,
    )
  }
  guard staging.info.links == 1UL &&
    replacement_generation_matches(staging, generation) &&
    named_staging_matches() else {
    return Err(GenerationMismatch)
  }

  latch_replacement_ffi(self)
  let result = @file_replacement.replace_admitted_file({
    prepare_staging: () => {
      let operation = b"prepare observed file replacement\x00"
      self
      .replacement_os_result(
        operation,
        replacement_chmod_once_ffi(self, current.info.mode & 0o777U),
      )
      .bind(_ => {
        self.replacement_os_result(
          operation,
          replacement_sync_staging_once_ffi(self),
        )
      })
    },
    close_staging: () => {
      if replacement_close_once_ffi(self) == 0 {
        Ok(())
      } else {
        Err(Write(writer_message(self)))
      }
    },
    recheck_originals: () => {
      guard replacement_name_stat_ffi(root, target, out) &&
        saved.same_file(read_replacement_observation(out)) &&
        replacement_lock_matches(root, lock, lock_name, out) &&
        named_staging_matches() else {
        return Err(GenerationMismatch)
      }
      Ok(())
    },
    rename_once: () => {
      self.replacement_os_result(
        b"replace observed file\x00",
        replacement_rename_once_ffi(self, target, true),
      )
    },
    record_rename: () => record_replacement_rename_ffi(self),
    sync_parent_once: () => {
      self.replacement_os_result(
        b"sync observed file replacement\x00",
        writer_sync_cleanup_root_once_ffi(self),
      )
    },
    check_replacement: () => {
      guard replacement_name_stat_ffi(root, target, out) &&
        replacement_generation_matches(
          read_replacement_observation(out),
          generation,
        ) else {
        return Err(GenerationMismatch)
      }
      Ok(())
    },
  })
  result.map(_ => {
    record_replacement_seal_ffi(self)
    generation
  })
}

///|
#borrow(writer)
extern "C" fn read_ordinary_staging_ffi(
  writer : Writer,
  offset : Int64,
  length : Int32,
) -> Bytes = "actql_native_filesystem_read_ordinary_staging"

///|
/// The same staging descriptor observed before the caller measured its bytes.
pub struct NativeOrdinaryStageObservation {
  slots : FixedArray[UInt64]
}

///|
pub fn Writer::observe_ordinary_staging(
  self : Writer,
) -> Result[NativeOrdinaryStageObservation, NativeFilesystemIssue] {
  let slots = FixedArray::make(12, 0UL)
  if replacement_staging_stat_ffi(self, slots) {
    Ok({ slots, })
  } else {
    Err(GenerationMismatch)
  }
}

///|
/// The ordinary Writer remains open while its caller checks the exact staged
/// extent. This does not open or lend a different named file.
pub fn Writer::read_ordinary_staging(
  self : Writer,
  offset : Int32,
  length : Int32,
) -> Result[Bytes, NativeFilesystemIssue] {
  if offset == 0 && length == 0 {
    let slots = FixedArray::make(12, 0UL)
    if replacement_staging_stat_ffi(self, slots) &&
      read_replacement_observation(slots).info.size == 0L {
      return Ok(b"")
    }
    return Err(GenerationMismatch)
  }
  let bytes = read_ordinary_staging_ffi(self, offset.to_int64(), length)
  if length > 0 && bytes.length() == length {
    Ok(bytes)
  } else {
    Err(
      Read("ordinary staging descriptor could not return its original extent"),
    )
  }
}

///|
/// Publish this Writer under its original directory through one atomic rename.
/// The caller owns the admitted Effect claim and the current write authority.
pub fn Writer::publish_ordinary_file(
  self : Writer,
  directory : NativeDirectoryObservation,
  name : String,
  overwrite : Bool,
  current : () -> Bool,
  verified_staging~ : NativeOrdinaryStageObservation? = None,
  before_rename~ : () -> Bool = () => true,
) -> Result[NativeFileGeneration, NativeFilesystemIssue] {
  let root = directory.root
  let state = replacement_writer_state_ffi(self, root)
  guard (state & 255U) == 7U else { return Err(WriterClosed) }
  guard (state & 256U) != 0U else { return Err(GenerationMismatch) }
  guard valid_file_component(name) else { return Err(InvalidName) }
  let target = @utf8.encode(name + "\u{0000}")
  guard compare_staging_name_ffi(self, target) != 0 else {
    return Err(InvalidName)
  }
  let generation : NativeFileGeneration = {
    device: writer_device_ffi(self),
    inode: writer_inode_ffi(self),
    size: writer_written_ffi(self),
  }
  let out = FixedArray::make(12, 0UL)
  let same_generation = () => {
    let value = read_replacement_observation(out)
    value.info.links == 1UL && replacement_generation_matches(value, generation)
  }
  let same_staging = () => {
    same_generation() &&
    verified_staging
    .map(observation => observation.slots == out)
    .unwrap_or(true)
  }
  let require_current = () => {
    if !current() {
      Err(GenerationMismatch)
    } else {
      directory.check_current()
    }
  }
  if require_current() is Err(issue) {
    return Err(issue)
  }
  guard replacement_writer_state_ffi(self, root) == state &&
    replacement_staging_stat_ffi(self, out) &&
    same_staging() else {
    return Err(GenerationMismatch)
  }
  latch_replacement_ffi(self)
  @file_replacement.replace_admitted_file({
    prepare_staging: () => {
      self.replacement_os_result(
        b"sync ordinary file staging\x00",
        replacement_sync_staging_once_ffi(self),
      )
    },
    close_staging: () => {
      if replacement_close_once_ffi(self) == 0 {
        Ok(())
      } else {
        Err(Write(writer_message(self)))
      }
    },
    recheck_originals: () => {
      guard before_rename() else { return Err(GenerationMismatch) }
      require_current().bind(_ => {
        if replacement_staging_name_stat_ffi(self, out) && same_staging() {
          Ok(())
        } else {
          Err(GenerationMismatch)
        }
      })
    },
    rename_once: () => {
      let result = replacement_rename_once_ffi(self, target, overwrite)
      if result == filesystem_existing_errno_ffi() {
        Err(Conflict)
      } else {
        self.replacement_os_result(b"publish ordinary file\x00", result)
      }
    },
    record_rename: () => record_replacement_rename_ffi(self),
    sync_parent_once: () => {
      self.replacement_os_result(
        b"sync ordinary file directory\x00",
        writer_sync_cleanup_root_once_ffi(self),
      )
    },
    check_replacement: () => {
      require_current().bind(_ => {
        if replacement_name_stat_ffi(root, target, out) && same_generation() {
          Ok(())
        } else {
          Err(GenerationMismatch)
        }
      })
    },
  }).map(_ => {
    record_replacement_seal_ffi(self)
    generation
  })
}
