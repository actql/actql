///|
#external
pub type NodeRootDirectoryLoan

///|
#external
pub type NodeBorrowedFileStat

///|
pub extern "js" fn NodeRootDirectoryLoan::stat(
  self : Self,
  name : String,
) -> NodeBorrowedFileStat = "(self, name) => self.stat(name)"

///|
extern "js" fn NodeBorrowedFileStat::errno(self : Self) -> Int32 = "self => typeof self === 'number' ? self : 0"

///|
pub extern "js" fn NodeBorrowedFileStat::mode(self : Self) -> Int32 = "self => self.mode"

///|
extern "js" fn NodeBorrowedFileStat::linked(self : Self) -> Bool = "self => self.links > 0n"

///|
extern "js" fn NodeBorrowedFileStat::device_text(self : Self) -> String = "self => self.device.toString()"

///|
extern "js" fn NodeBorrowedFileStat::inode_text(self : Self) -> String = "self => self.inode.toString()"

///|
extern "js" fn NodeBorrowedFileStat::size_text(self : Self) -> String = "self => self.size.toString()"

///|
extern "js" fn NodeRootDirectoryLoan::unlink(
  self : Self,
  name : String,
) -> Int32 = "(self, name) => self.unlink(name)"

///|
extern "js" fn NodeRootDirectoryLoan::rmdir(
  self : Self,
  name : String,
) -> Int32 = "(self, name) => self.rmdir(name)"

///|
pub extern "js" fn NodeRootDirectoryLoan::sync(self : Self) -> Int32 = "self => self.sync()"

///|
extern "js" fn node_filesystem_errno(name : String) -> Int32 = "name => process.getBuiltinModule('node:os').constants.errno[name]"

///|
fn node_file_result(code : Int32) -> Result[Unit, Int32] {
  if code == 0 {
    Ok(())
  } else {
    Err(code)
  }
}

///|
pub fn node_file_missing(code : Int32) -> Bool {
  code == node_filesystem_errno("ENOENT")
}

///|
fn node_directory_occupied(code : Int32) -> Bool {
  code == node_filesystem_errno("ENOTEMPTY") ||
  code == node_filesystem_errno("EEXIST")
}

///|
// Internal reclamation names retain the same bounded ASCII spelling as the
// native file retirement operation. Ordinary file observations use OS names.
pub fn valid_retirement_name(name : String) -> Bool {
  !name.is_empty() &&
  name.length() <= 128 &&
  name != "." &&
  name != ".." &&
  name
  .iter()
  .all(character => {
    (character >= 'a' && character <= 'z') ||
    (character >= 'A' && character <= 'Z') ||
    (character >= '0' && character <= '9') ||
    character == '-' ||
    character == '_' ||
    character == '.'
  })
}

///|
pub fn node_stat_generation(
  observation : NodeBorrowedFileStat,
) -> Result[@payload.PublicationPayloadGeneration, Int32] {
  guard observation.errno() == 0 else { return Err(observation.errno()) }
  let device = @string.parse_uint64(observation.device_text()) catch {
    _ => return Err(-1)
  }
  let inode = @string.parse_uint64(observation.inode_text()) catch {
    _ => return Err(-1)
  }
  let size = @string.parse_int64(observation.size_text()) catch {
    _ => return Err(-1)
  }
  Ok({ device, inode, size, })
}

///|
#export_name("clientReclaimNodeRootFile")
pub fn client_reclaim_node_root_file(
  directory : NodeRootDirectoryLoan,
  name : String,
  device : UInt64,
  inode : UInt64,
  size : Int64,
) -> Int32 {
  guard valid_retirement_name(name) && size >= 0L else { return 1 }
  let result = @file_reclamation.reclaim_file(
    () => {
      let observation = directory.stat(name)
      let observed = node_stat_generation(observation).map(actual => {
        (observation.mode() == 0x8000, actual.device, actual.inode, actual.size)
      })
      match
        @physical.select_file_removal(
          (device, inode, size),
          observed,
          node_file_missing,
        ) {
        Ok(AlreadyAbsent) => Ok(false)
        Ok(RemoveOriginal) => Ok(true)
        Ok(DifferentGeneration) => Err(-1)
        Err(error) => Err(error)
      }
    },
    () => node_file_result(directory.unlink(name)),
    () => node_file_result(directory.sync()),
  )
  match result {
    Ok(_) => 0
    Err(-1) => 1
    Err(error) => -error
  }
}

///|
#export_name("clientRemoveNodeRootDirectory")
pub fn client_remove_node_root_directory(
  directory : NodeRootDirectoryLoan,
  name : String,
  device : UInt64,
  inode : UInt64,
) -> Int32 {
  guard valid_retirement_name(name) else { return 1 }
  let result = @directory_removal.remove_exact_directory(
    (device, inode),
    () => {
      let observation = directory.stat(name)
      node_stat_generation(observation).map(actual => {
        (observation.mode() == 0x4000, actual.device, actual.inode)
      })
    },
    () => node_file_result(directory.rmdir(name)),
    () => node_file_result(directory.sync()),
    node_file_missing,
    node_directory_occupied,
  )
  match result {
    Ok(true) => 0
    Ok(false) => 3
    Err(DirectoryChanged) => 1
    Err(InspectFailed(error) | RemoveFailed(error) | ParentSyncFailed(error)) =>
      -error
  }
}
