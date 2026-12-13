///|
/// A timestamp in seconds and nanoseconds. Wall time is Unix time. Monotonic
/// time is relative to the backend clock origin and compares within one clock.
pub(all) struct PhysicalTime {
  seconds : Int64
  nanoseconds : Int32
}

///|
/// Raw descriptor or directory-entry observation. Generation matching and
/// ownership decisions belong to the caller.
pub(all) struct FileInformation {
  device : UInt64
  inode : UInt64
  mode : UInt32
  owner : UInt32
  group : UInt32
  links : UInt64
  size : Int64
  modified : PhysicalTime
  changed : PhysicalTime
}

///|
pub(all) struct FilesystemInformation {
  type_name : String?
  type_number : Int64?
  flags : UInt64?
  block_size : UInt64
}

///|
pub(all) enum FileAccessMode {
  ReadOnly
  WriteOnly
  ReadWrite
}

///|
pub(all) enum FileLockMode {
  Shared
  Exclusive
}

///|
pub(all) enum FileHandle[Directory, File, Listing] {
  DirectoryHandle(Directory)
  FileHandle(File)
  ListingHandle(Listing)
}

///|
/// One observation per operation. Path and basename arguments are OS bytes.
/// A child or file open uses its supplied directory and does not follow a
/// final symlink. Opening a listing does not consume the supplied directory
/// handle. Listing returns the name bytes, or None at end of input.
///
/// Read uses a caller-owned writable buffer, byte offset and length. Write
/// borrows the bytes. Positional read additionally takes the file offset.
/// Success is the actual transferred length, including zero. Failure is the
/// original OS or backend failure. An exclusive rename or temporary create
/// must use the OS primitive that makes the exclusivity atomic.
/// Creation takes permission bits, lock takes a nonblocking flag, and each
/// rename and link takes source directory/name before destination.
pub(all) struct FileOperations[Directory, File, Listing, Failure] {
  open_root : (Bytes) -> Result[Directory, Failure]
  open_child : (Directory, Bytes) -> Result[Directory, Failure]
  open_file : (Directory, Bytes, FileAccessMode) -> Result[File, Failure]
  descriptor_info : (FileHandle[Directory, File, Listing]) -> Result[
    FileInformation,
    Failure,
  ]
  name_info : (Directory, Bytes) -> Result[FileInformation, Failure]
  filesystem_info : (Directory) -> Result[FilesystemInformation, Failure]
  begin_listing : (Directory) -> Result[Listing, Failure]
  next_entry : (Listing) -> Result[Bytes?, Failure]
  read : (File, Bytes, Int32, Int32) -> Result[Int32, Failure]
  create_temporary : (Directory, Bytes, UInt32) -> Result[File, Failure]
  write : (File, Bytes, Int32, Int32) -> Result[Int32, Failure]
  read_at : (File, Bytes, Int32, Int32, Int64) -> Result[Int32, Failure]
  sync : (File) -> Result[Unit, Failure]
  sync_parent : (Directory) -> Result[Unit, Failure]
  mkdir : (Directory, Bytes, UInt32) -> Result[Unit, Failure]
  lock : (Directory, FileLockMode, Bool) -> Result[Unit, Failure]
  unlock : (Directory) -> Result[Unit, Failure]
  rename_exclusive : (Directory, Bytes, Directory, Bytes) -> Result[
    Unit,
    Failure,
  ]
  rename_replace : (Directory, Bytes, Directory, Bytes) -> Result[Unit, Failure]
  link : (Directory, Bytes, Directory, Bytes) -> Result[Unit, Failure]
  unlink : (Directory, Bytes) -> Result[Unit, Failure]
  rmdir : (Directory, Bytes) -> Result[Unit, Failure]
  close : (FileHandle[Directory, File, Listing]) -> Result[Unit, Failure]
}

///|
pub(all) enum FileWriteFailure[Failure] {
  NoProgress
  System(Failure)
}

///|
/// The caller has already admitted the buffer and borrowed the original
/// descriptor. A short successful write advances by exactly the observed
/// count. A zero count or backend failure ends this transfer.
pub fn[File, Failure] write_all(
  file : File,
  bytes : BytesView,
  write : (File, Bytes, Int32, Int32) -> Result[Int32, Failure],
) -> Result[Unit, FileWriteFailure[Failure]] {
  let body = bytes.data()
  let end = bytes.start_offset() + bytes.length()
  for offset = bytes.start_offset(); offset < end; {
    let remaining = end - offset
    match write(file, body, offset, remaining) {
      Ok(written) if written > 0 && written <= remaining =>
        continue offset + written
      Ok(_) => return Err(NoProgress)
      Err(error) => return Err(System(error))
    }
  }
  Ok(())
}

///|
/// Repeat the same physical operation only when its backend reports an
/// interruption. A successful transfer, including zero bytes at EOF, is final.
pub fn[Value, Failure] retry_interrupted(
  perform : () -> Result[Value, Failure],
  interrupted : (Failure) -> Bool,
) -> Result[Value, Failure] {
  for ;; {
    match perform() {
      Err(failure) if interrupted(failure) => continue
      outcome => return outcome
    }
  }
}

///|
pub(all) enum FileReadFailure[Failure] {
  ShortRead
  ReadSystem(Failure)
}

///|
/// Fill an already admitted buffer, advancing only by the observed count.
pub fn[File, Failure] read_exact(
  file : File,
  buffer : Bytes,
  read : (File, Bytes, Int32, Int32) -> Result[Int32, Failure],
  interrupted : (Failure) -> Bool,
) -> Result[Unit, FileReadFailure[Failure]] {
  for offset = 0; offset < buffer.length(); {
    let remaining = buffer.length() - offset
    match
      retry_interrupted(
        () => read(file, buffer, offset, remaining),
        interrupted,
      ) {
      Ok(received) if received > 0 && received <= remaining =>
        continue offset + received
      Ok(_) => return Err(ShortRead)
      Err(failure) => return Err(ReadSystem(failure))
    }
  }
  Ok(())
}

///|
/// Confirm durability through the supplied file or directory's original
/// descriptor. Repeating fsync after EINTR does not repeat the earlier write
/// or namespace mutation.
pub fn[Handle, Failure] sync_handle(
  handle : Handle,
  sync_once : (Handle) -> Result[Unit, Failure],
  interrupted : (Failure) -> Bool,
) -> Result[Unit, Failure] {
  retry_interrupted(() => sync_once(handle), interrupted)
}

///|
/// Admit a non-empty read within the original file size. Callers handle EOF
/// separately and still confirm the generation when they finish reading.
pub fn advance_file_read_offset(
  position : Int64,
  generation_size : Int64,
  count : Int32,
) -> Int64? {
  if position < 0L ||
    count <= 0 ||
    position > generation_size ||
    count.to_int64() > generation_size - position {
    None
  } else {
    Some(position + count.to_int64())
  }
}
