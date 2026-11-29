///|
priv type NativeObservedDirectoryStat

///|
/// Named namespace facts captured only through the existing opened Root.
/// This transient physical value is not restoration, authority or compatibility.
struct NativeDirectoryObservation {
  root : Root
  stat : NativeObservedDirectoryStat
}

///|
#borrow(root)
extern "C" fn observe_directory_ffi(root : Root) -> NativeObservedDirectoryStat = "actql_native_filesystem_observe_directory"

///|
#borrow(stat)
extern "C" fn observed_directory_kind_ffi(
  stat : NativeObservedDirectoryStat,
) -> Int = "actql_native_filesystem_observed_directory_kind"

///|
#borrow(root, stat)
extern "C" fn observed_directory_current_ffi(
  root : Root,
  stat : NativeObservedDirectoryStat,
) -> Int = "actql_native_filesystem_observed_directory_current"

///|
#borrow(stat)
extern "C" fn observed_directory_device_ffi(
  stat : NativeObservedDirectoryStat,
) -> UInt64 = "actql_native_filesystem_observed_directory_device"

///|
#borrow(stat)
extern "C" fn observed_directory_inode_ffi(
  stat : NativeObservedDirectoryStat,
) -> UInt64 = "actql_native_filesystem_observed_directory_inode"

///|
fn directory_observation_issue(
  root : Root,
  kind : Int,
) -> NativeFilesystemIssue {
  if kind == 3 {
    Cleanup(decode_diagnostic_message(root_error_ffi(root)))
  } else {
    GenerationMismatch
  }
}

///|
/// Check the Root's retained path by a bounded no-follow walk, compare the actual
/// named directory and opened Root, and acknowledge all temporary closes.
pub fn Root::observe_directory(
  self : Root,
) -> Result[NativeDirectoryObservation, NativeFilesystemIssue] {
  let stat = observe_directory_ffi(self)
  let kind = observed_directory_kind_ffi(stat)
  if kind == 0 {
    Ok({ root: self, stat, })
  } else {
    Err(directory_observation_issue(self, kind))
  }
}

///|
pub fn NativeDirectoryObservation::check_current(
  self : NativeDirectoryObservation,
) -> Result[Unit, NativeFilesystemIssue] {
  let kind = observed_directory_current_ffi(self.root, self.stat)
  if kind == 0 {
    Ok(())
  } else {
    Err(directory_observation_issue(self.root, kind))
  }
}

///|
/// Return captured namespace identity only after checking the same opened and
/// named directory. These scalars provide no Host or output authorization.
pub fn NativeDirectoryObservation::identity(
  self : NativeDirectoryObservation,
) -> Result[NativeFileOwnership, NativeFilesystemIssue] {
  match self.check_current() {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  Ok({
    device: observed_directory_device_ffi(self.stat),
    inode: observed_directory_inode_ffi(self.stat),
  })
}

///|
#borrow(root)
extern "C" fn command_directory_workspace_ffi(root : Root) -> Int = "actql_native_filesystem_command_directory_inventory_workspace"

///|
extern "C" fn command_directory_stamp_bytes_ffi() -> Int = "actql_native_filesystem_command_directory_inventory_stamp_bytes"

///|
#borrow(root, output)
extern "C" fn capture_command_directory_entries_ffi(
  root : Root,
  output : Bytes,
  capacity : Int,
  maximum : Int,
) -> Int = "actql_native_filesystem_command_directory_inventory"

///|
#borrow(root, frame)
extern "C" fn command_directory_inventory_current_ffi(
  root : Root,
  frame : Bytes,
) -> Int = "actql_native_filesystem_command_directory_inventory_current"

///|
/// One in-process inventory of the selected directory. Its generation and
/// entry backing stay together, including across response page boundaries.
struct NativeDirectoryInventory {
  directory : NativeDirectoryObservation
  frame : Bytes
  end : Int
  mut offset : Int
  mut advancing : Bool
}

///|
struct NativeDirectoryEntry {
  inventory : NativeDirectoryInventory
  name : String
  kind : NativeDirectoryEntryKind
}

///|
fn command_directory_issue(root : Root, issue : Int) -> NativeFilesystemIssue {
  match issue {
    -2 => CapacityExceeded
    -3 => Cleanup(decode_diagnostic_message(root_error_ffi(root)))
    -4 => InvalidLimit
    -5 => GenerationMismatch
    -6 => UnsupportedTarget
    _ => Read(decode_diagnostic_message(root_error_ffi(root)))
  }
}

///|
/// Capture immediate entries of this selected directory. The caller funds the
/// output backing (including the private stamp) and bounded kernel workspace
/// before acquisition. The physical walk closes before returning this value.
pub fn NativeDirectoryObservation::capture_command_entries(
  self : NativeDirectoryObservation,
  max_entries : Int,
  max_bytes : Int,
  before_capture : (Int, Int) -> Result[Unit, NativeFilesystemIssue],
) -> Result[NativeDirectoryInventory, NativeFilesystemIssue] {
  if max_entries < 0 || max_entries > 100000 || max_bytes < 0 {
    return Err(InvalidLimit)
  }
  let workspace = command_directory_workspace_ffi(self.root)
  if workspace <= 0 {
    return Err(UnsupportedTarget)
  }
  let stamp = command_directory_stamp_bytes_ffi()
  if stamp <= 0 || max_bytes > 2147483647 - stamp {
    return Err(InvalidLimit)
  }
  match before_capture(max_bytes + stamp, workspace) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  match self.check_current() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let output = Bytes::make(max_bytes + stamp, 0)
  let size = capture_command_directory_entries_ffi(
    self.root,
    output,
    max_bytes,
    max_entries,
  )
  if size < 0 || size > max_bytes {
    return Err(command_directory_issue(self.root, size))
  }
  let inventory : NativeDirectoryInventory = {
    directory: self,
    frame: output,
    end: stamp + size,
    offset: stamp,
    advancing: false,
  }
  inventory.check_current().map(_ => inventory)
}

///|
/// The caller checks again before admitting an encoded page from these entries.
pub fn NativeDirectoryInventory::check_current(
  self : NativeDirectoryInventory,
) -> Result[Unit, NativeFilesystemIssue] {
  let directory = self.directory
  if directory.check_current() is Err(issue) {
    return Err(issue)
  }
  let status = command_directory_inventory_current_ffi(
    directory.root,
    self.frame,
  )
  if status == 0 {
    Ok(())
  } else {
    Err(command_directory_issue(directory.root, status))
  }
}

///|
/// Charge the name decoder and returned entry before advancing this inventory.
/// The callback receives the exact UTF-8 width. A refused step consumes no entry.
pub fn NativeDirectoryInventory::next(
  self : NativeDirectoryInventory,
  before_name : (Int) -> Result[Unit, NativeFilesystemIssue],
) -> Result[NativeDirectoryEntry?, NativeFilesystemIssue] {
  if self.advancing {
    return Err(GenerationMismatch)
  }
  if self.check_current() is Err(issue) {
    return Err(issue)
  }
  if self.offset == self.end {
    return Ok(None)
  }
  let kind = match self.frame[self.offset] {
    b'f' => FileEntry
    b'd' => DirectoryEntry
    b'o' => OtherEntry
    _ => return Err(GenerationMismatch)
  }
  let start = self.offset + 1
  let mut end = start
  while end < self.end && self.frame[end] != b'\x00' {
    end += 1
  }
  if start == end || end == self.end {
    return Err(InvalidName)
  }
  self.advancing = true
  defer {
    self.advancing = false
  }
  if before_name(end - start) is Err(issue) {
    return Err(issue)
  }
  if self.check_current() is Err(issue) {
    return Err(issue)
  }
  let name = @utf8.decode(self.frame[start:end], ignore_bom=true) catch {
    _ => return Err(InvalidName)
  }
  if !valid_file_component(name) {
    return Err(InvalidName)
  }
  self.offset = end + 1
  Ok(Some({ inventory: self, name, kind, }))
}

///|
pub fn NativeDirectoryEntry::facts(
  self : NativeDirectoryEntry,
) -> Result[(String, NativeDirectoryEntryKind), NativeFilesystemIssue] {
  Ok((self.name, self.kind))
}

///|
pub fn NativeDirectoryEntry::observe_file(
  self : NativeDirectoryEntry,
) -> Result[NativeOrdinaryFileObservation, NativeFilesystemIssue] {
  if self.kind != FileEntry {
    return Err(GenerationMismatch)
  }
  if self.inventory.check_current() is Err(issue) {
    return Err(issue)
  }
  self.inventory.directory.observe_ordinary_file(self.name)
}
