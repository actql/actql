///|
priv type NativeObservedFileStat

///|
/// Actual current file facts owned by the same Root, never restored from a
/// public generation/CID. This is not private-key installation custody or a
/// complete named-namespace/package/authority witness.
struct NativeFileObservation {
  root : Root
  name : String
  stat : NativeObservedFileStat
}

///|
#borrow(root, name)
extern "C" fn observe_file_ffi(
  root : Root,
  name : Bytes,
  length : Int32,
) -> NativeObservedFileStat = "actql_native_filesystem_observe_file"

///|
#borrow(stat)
extern "C" fn observed_file_kind_ffi(stat : NativeObservedFileStat) -> Int32 = "actql_native_filesystem_observed_file_kind"

///|
#borrow(stat)
extern "C" fn observed_file_device_ffi(stat : NativeObservedFileStat) -> UInt64 = "actql_native_filesystem_observed_file_device"

///|
#borrow(stat)
extern "C" fn observed_file_inode_ffi(stat : NativeObservedFileStat) -> UInt64 = "actql_native_filesystem_observed_file_inode"

///|
#borrow(stat)
extern "C" fn observed_file_size_ffi(stat : NativeObservedFileStat) -> Int64 = "actql_native_filesystem_observed_file_size"

///|
#borrow(stat)
extern "C" fn observed_file_mode_ffi(stat : NativeObservedFileStat) -> Int32 = "actql_native_filesystem_observed_file_mode"

///|
#borrow(root, name, stat)
extern "C" fn observed_file_current_ffi(
  root : Root,
  name : Bytes,
  length : Int32,
  stat : NativeObservedFileStat,
) -> Int32 = "actql_native_filesystem_observed_file_current"

///|
#borrow(root, reader, stat)
extern "C" fn observed_file_reader_ffi(
  root : Root,
  reader : Reader,
  stat : NativeObservedFileStat,
) -> Bool = "actql_native_filesystem_observed_file_reader"

///|
fn observed_file_issue(root : Root, kind : Int32) -> NativeFilesystemIssue {
  match kind {
    1 => GenerationMismatch
    3 => Cleanup(decode_diagnostic_message(root_error_ffi(root)))
    _ => Read(decode_diagnostic_message(root_error_ffi(root)))
  }
}

///|
pub fn Root::observe_file(
  self : Root,
  name : String,
) -> Result[NativeFileObservation, NativeFilesystemIssue] {
  if !valid_object_name(name) {
    return Err(InvalidName)
  }
  self.observe_named_file(name)
}

///|
/// Observe one ordinary file basename relative to the already opened Root.
pub fn Root::observe_file_component(
  self : Root,
  name : String,
) -> Result[NativeFileObservation, NativeFilesystemIssue] {
  if !valid_file_component(name) {
    return Err(InvalidName)
  }
  self.observe_named_file(name)
}

///|
fn Root::observe_named_file(
  self : Root,
  name : String,
) -> Result[NativeFileObservation, NativeFilesystemIssue] {
  let bytes = @utf8.encode(name)
  let stat = observe_file_ffi(self, bytes, bytes.length())
  let kind = observed_file_kind_ffi(stat)
  if kind == 0 {
    Ok({ root: self, name, stat, })
  } else {
    Err(observed_file_issue(self, kind))
  }
}

///|
pub fn NativeFileObservation::generation(
  self : NativeFileObservation,
) -> Result[NativeFileGeneration, NativeFilesystemIssue] {
  Ok({
    device: observed_file_device_ffi(self.stat),
    inode: observed_file_inode_ffi(self.stat),
    size: observed_file_size_ffi(self.stat),
  })
}

///|
/// Exact permission/special mode bits observed, not permission to use the file.
pub fn NativeFileObservation::mode(
  self : NativeFileObservation,
) -> Result[Int32, NativeFilesystemIssue] {
  Ok(observed_file_mode_ffi(self.stat))
}

///|
pub fn NativeFileObservation::check_current(
  self : NativeFileObservation,
) -> Result[Unit, NativeFilesystemIssue] {
  let name = @utf8.encode(self.name)
  let kind = observed_file_current_ffi(
    self.root,
    name,
    name.length(),
    self.stat,
  )
  if kind == 0 {
    Ok(())
  } else {
    Err(observed_file_issue(self.root, kind))
  }
}

///|
/// Open through the existing Reader constructor, then compare the actual opened
/// file to the same full original stat. A rejected Reader keeps its own cleanup
/// carrier, including a missing close acknowledgement.
pub fn NativeFileObservation::open_reader_with_custody(
  self : NativeFileObservation,
) -> Result[Reader, NativeReaderOpenFailure] {
  if self.check_current() is Err(issue) {
    return Err(reader_open_failure(issue))
  }
  let generation = match self.generation() {
    Ok(value) => value
    Err(issue) => return Err(reader_open_failure(issue))
  }
  match self.root.open_file_reader_with_custody(self.name, generation) {
    Err(failure) => Err(failure)
    Ok(reader) => {
      let matches = observed_file_reader_ffi(self.root, reader, self.stat)
      let issue = match self.check_current() {
        Err(issue) => Some(issue)
        Ok(_) => if matches { None } else { Some(GenerationMismatch) }
      }
      match issue {
        None => Ok(reader)
        Some(issue) => {
          let failure = reader_open_failure(issue)
          if reader.close() is Err(_) {
            failure.reader = Some(reader)
          }
          Err(failure)
        }
      }
    }
  }
}

///|
/// Compare the same reader after bounded consumption, before its finish/close.
pub fn NativeFileObservation::check_reader(
  self : NativeFileObservation,
  reader : Reader,
) -> Result[Unit, NativeFilesystemIssue] {
  if self.check_current() is Err(issue) {
    return Err(issue)
  }
  if observed_file_reader_ffi(self.root, reader, self.stat) {
    Ok(())
  } else {
    Err(GenerationMismatch)
  }
}

///|
/// Private command-loader observation. It carries existing Root/stat aliases,
/// not an initial operational original or permission to call the loader.
type NativeObservedComponentMember

///|
#borrow(root, stat, name, source, manifest, digest)
extern "C" fn observed_component_member_ffi(
  root : Root,
  stat : NativeObservedFileStat,
  name : Bytes,
  length : Int32,
  kind : Int32,
  source : Bytes,
  manifest : Bytes,
  digest : Bytes,
) -> NativeObservedComponentMember = "actql_native_filesystem_observed_component_member"

///|
/// Internal Runtime assembly only. This projection couples physical file
/// correspondence with the admitted manifest's declared digest. The trusted entry
/// still admits its original initial envelope before any selected load.
pub fn NativeFileObservation::command_component_member(
  self : NativeFileObservation,
  kind : Int32,
  source : String,
  manifest : String,
  declared_sha256 : String,
) -> Result[NativeObservedComponentMember, NativeFilesystemIssue] {
  match self.check_current() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let name = @utf8.encode(self.name)
  Ok(
    observed_component_member_ffi(
      self.root,
      self.stat,
      name,
      name.length(),
      kind,
      @utf8.encode(source),
      @utf8.encode(manifest),
      @utf8.encode(declared_sha256),
    ),
  )
}

///|
#borrow(stat)
extern "C" fn observed_file_mtime_seconds_ffi(
  stat : NativeObservedFileStat,
) -> Int64 = "actql_native_filesystem_observed_file_mtime_seconds"

///|
#borrow(stat)
extern "C" fn observed_file_mtime_nanos_ffi(
  stat : NativeObservedFileStat,
) -> Int32 = "actql_native_filesystem_observed_file_mtime_nanos"

///|
pub fn NativeFileObservation::modified(
  self : Self,
) -> Result[(Int64, Int32), NativeFilesystemIssue] {
  Ok(
    (
      observed_file_mtime_seconds_ffi(self.stat),
      observed_file_mtime_nanos_ffi(self.stat),
    ),
  )
}

///|
#borrow(root, name)
extern "C" fn directory_entry_kind_ffi(
  root : Root,
  name : Bytes,
  length : Int32,
) -> Int32 = "actql_native_filesystem_directory_entry_kind"

///|
/// Passive classification does not follow a symbolic link or select a file.
pub fn Root::directory_entry_kind(
  self : Root,
  name : String,
) -> Result[NativeDirectoryMemberKind?, NativeFilesystemIssue] {
  guard valid_file_component(name) else { return Err(InvalidName) }
  let encoded = @utf8.encode(name)
  match directory_entry_kind_ffi(self, encoded, encoded.length()) {
    0 => Ok(None)
    1 => Ok(Some(Directory))
    2 => Ok(Some(File))
    _ => Err(GenerationMismatch)
  }
}
