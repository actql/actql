///|
pub(all) struct NativeDirectoryListingLimits {
  max_entries : Int32
  max_files : Int32
  max_depth : Int32
  max_path_bytes : Int32
  max_examined_bytes : Int32
  max_file_bytes : Int64
  max_read_bytes : Int64
  max_duration_ms : Int64
}

///|
pub(all) struct NativeDirectoryListingItem {
  path : String
  metadata : @files.NativeFileListingMetadata
  version : String
}

///|
priv struct NativeListingDirectory {
  root : @files.Root
  prefix : String
}

///|
struct NativeDirectoryListing {
  directories : Array[NativeListingDirectory]
  current : () -> Bool
  now_ms : () -> Int64
  limits : NativeDirectoryListingLimits
  content_version : Bool
  started : Int64
  mut observed : Int64
  buffer : Bytes
  mut examined : Int32
  mut examined_bytes : Int32
  mut files : Int32
  mut read_bytes : Int64
  mut reader : @files.Reader?
  mut rejected_root : @files.NativeRootOpenFailure?
  mut rejected_reader : @files.NativeReaderOpenFailure?
  mut opened : Bool
  mut finished : Bool
  mut stopping : Bool
}

///|
/// The caller has already bound this Root to the admitted Source read and
/// funded the walker. The same original remains responsible for every child.
pub fn new_native_directory_listing(
  root : @files.Root,
  limits : NativeDirectoryListingLimits,
  current : () -> Bool,
  now_ms : () -> Int64,
  content_version~ : Bool = false,
) -> NativeDirectoryListing {
  let started = now_ms()
  {
    directories: [{ root, prefix: "", }],
    current,
    now_ms,
    limits,
    content_version,
    started,
    observed: started,
    buffer: Bytes::make(Int32::max(0, limits.max_path_bytes), 0),
    examined: 0,
    examined_bytes: 0,
    files: 0,
    read_bytes: 0L,
    reader: None,
    rejected_root: None,
    rejected_reader: None,
    opened: false,
    finished: false,
    stopping: false,
  }
}

///|
priv suberror NativeDirectoryListingStop {
  NativeDirectoryListingStop(NativeRelationFileIssue)
}

///|
fn[T] listing_filesystem(
  value : Result[T, @files.NativeFilesystemIssue],
) -> T raise NativeDirectoryListingStop {
  match value {
    Ok(value) => value
    Err(issue) => raise NativeDirectoryListingStop(Filesystem(issue))
  }
}

///|
fn NativeDirectoryListing::check(
  self : Self,
) -> Unit raise NativeDirectoryListingStop {
  if self.stopping || !(self.current)() || self.stopping {
    raise NativeDirectoryListingStop(Unavailable)
  }
  let now = (self.now_ms)()
  if now < self.observed ||
    self.started < 0L ||
    now - self.started > self.limits.max_duration_ms {
    raise NativeDirectoryListingStop(FileLimit)
  }
  self.observed = now
}

///|
fn NativeDirectoryListing::file_item(
  self : Self,
  directory : @files.Root,
  name : String,
  path : String,
) -> NativeDirectoryListingItem raise NativeDirectoryListingStop {
  if self.files >= self.limits.max_files {
    raise NativeDirectoryListingStop(FileLimit)
  }
  self.files += 1
  let generation = listing_filesystem(directory.inspect_file_generation(name)).unwrap_or_else(() => {
      raise NativeDirectoryListingStop(Filesystem(GenerationMismatch))
    },
  )
  let reader = match directory.open_file_reader_with_custody(name, generation) {
    Ok(reader) => reader
    Err(failure) => {
      self.rejected_reader = Some(failure)
      raise NativeDirectoryListingStop(Filesystem(failure.issue()))
    }
  }
  self.reader = Some(reader)
  let metadata = listing_filesystem(reader.listing_metadata())
  if metadata.size != generation.size {
    raise NativeDirectoryListingStop(Filesystem(GenerationMismatch))
  }
  let version = if self.content_version {
    if metadata.size < 0L ||
      metadata.size > self.limits.max_file_bytes ||
      metadata.size > self.limits.max_read_bytes - self.read_bytes {
      raise NativeDirectoryListingStop(FileLimit)
    }
    let hash = @sha.hasher()
    let mut end = false
    while !end {
      self.check()
      let chunk = listing_filesystem(reader.next(65536))
      @sha.update(hash, chunk.bytes) catch {
        _ => raise NativeDirectoryListingStop(FileLimit)
      }
      self.read_bytes += chunk.bytes.length().to_int64()
      end = chunk.eof
    }
    listing_filesystem(reader.finish())
    "sha256:" +
    (@sha.finish_hex(hash) catch {
      _ => raise NativeDirectoryListingStop(FileLimit)
    })
  } else {
    @rows.local_file_metadata_version(
      metadata.size,
      metadata.modified_seconds,
      metadata.modified_nanos.to_int64(),
      @sha.digest,
    )
  }
  listing_filesystem(reader.close())
  self.reader = None
  self.check()
  { path, metadata, version, }
}

///|
fn NativeDirectoryListing::open_child(
  self : Self,
  directory : NativeListingDirectory,
  name : String,
  path : String,
) -> Unit raise NativeDirectoryListingStop {
  if self.directories.length() > self.limits.max_depth {
    raise NativeDirectoryListingStop(FileLimit)
  }
  match directory.root.open_file_directory_with_custody(name) {
    Ok(root) => {
      self.directories.push({ root, prefix: path + "/", })
      listing_filesystem(root.open_directory_entries())
    }
    Err(failure) => {
      self.rejected_root = Some(failure)
      raise NativeDirectoryListingStop(Filesystem(failure.issue()))
    }
  }
}

///|
pub fn NativeDirectoryListing::open(
  self : Self,
) -> Result[Unit, NativeRelationFileIssue] {
  if self.stopping || self.opened || self.directories.length() != 1 {
    return Err(Unavailable)
  }
  try {
    self.check()
    listing_filesystem(self.directories[0].root.open_directory_entries())
    self.opened = true
    Ok(())
  } catch {
    NativeDirectoryListingStop(issue) => {
      self.stopping = true
      Err(issue)
    }
  }
}

///|
fn NativeDirectoryListing::advance(
  self : Self,
) -> NativeDirectoryListingItem? raise NativeDirectoryListingStop {
  while !self.directories.is_empty() {
    self.check()
    let directory = self.directories.last().unwrap()
    let entry = listing_filesystem(
      directory.root.read_directory_entry(self.buffer),
    )
    match entry {
      None => {
        listing_filesystem(directory.root.close_directory_entries())
        listing_filesystem(directory.root.close())
        self.directories.pop() |> ignore
      }
      Some("." | "..") => ()
      Some(name) => {
        let path = directory.prefix + name
        guard @scalar.admit_utf8_length(
            name,
            self.limits.max_examined_bytes - self.examined_bytes,
          )
          is Ok(bytes) &&
          @scalar.admit_utf8_length(path, self.limits.max_path_bytes) is Ok(_) &&
          self.examined < self.limits.max_entries else {
          raise NativeDirectoryListingStop(FileLimit)
        }
        self.examined += 1
        self.examined_bytes += bytes
        if !@sqlite_format.is_publication_owner_file(name) {
          match listing_filesystem(directory.root.directory_entry_kind(name)) {
            EntryDirectory => self.open_child(directory, name, path)
            EntryFile => return Some(self.file_item(directory.root, name, path))
            EntryOther => ()
          }
        }
      }
    }
  }
  self.finished = true
  None
}

///|
pub fn NativeDirectoryListing::next(
  self : Self,
) -> Result[NativeDirectoryListingItem?, NativeRelationFileIssue] {
  if self.stopping || !self.opened {
    return Err(Unavailable)
  }
  if self.finished {
    return Ok(None)
  }
  Ok(self.advance()) catch {
    NativeDirectoryListingStop(issue) => {
      self.stopping = true
      Err(issue)
    }
  }
}

///|
/// Close children before their original directory. Preserve the first
/// unacknowledged child in the original walker for the caller's cleanup.
pub fn NativeDirectoryListing::close(
  self : Self,
) -> Result[Unit, NativeRelationFileIssue] {
  self.stopping = true
  try {
    if self.rejected_reader is Some(failure) {
      listing_filesystem(failure.retry_cleanup())
      self.rejected_reader = None
    }
    if self.reader is Some(reader) {
      listing_filesystem(reader.close())
      self.reader = None
    }
    if self.rejected_root is Some(failure) {
      listing_filesystem(failure.retry_cleanup())
      self.rejected_root = None
    }
    while self.directories.last() is Some(directory) {
      listing_filesystem(directory.root.close_directory_entries())
      listing_filesystem(directory.root.close())
      self.directories.pop() |> ignore
    }
    Ok(())
  } catch {
    NativeDirectoryListingStop(issue) => Err(issue)
  }
}
