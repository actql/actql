///|
#external
pub type NodeEffectRetirementDirectory

///|
#external
pub type NodeEffectRetirementFiles

///|
#external
priv type NodeFileStat

///|
extern "js" fn NodeEffectRetirementDirectory::stat(
  self : Self,
  name : String,
) -> NodeFileStat = "(self, name) => self.stat(name)"

///|
extern "js" fn NodeFileStat::errno(self : Self) -> Int32 = "self => typeof self === 'number' ? self : 0"

///|
extern "js" fn NodeFileStat::mode(self : Self) -> Int32 = "self => self.mode"

///|
extern "js" fn NodeFileStat::linked(self : Self) -> Bool = "self => self.links > 0n"

///|
extern "js" fn NodeFileStat::device_text(self : Self) -> String = "self => self.device.toString()"

///|
extern "js" fn NodeFileStat::inode_text(self : Self) -> String = "self => self.inode.toString()"

///|
extern "js" fn NodeFileStat::size_text(self : Self) -> String = "self => self.size.toString()"

///|
extern "js" fn NodeEffectRetirementDirectory::unlink(
  self : Self,
  name : String,
) -> Int32 = "(self, name) => self.unlink(name)"

///|
extern "js" fn NodeEffectRetirementDirectory::rmdir(
  self : Self,
  name : String,
) -> Int32 = "(self, name) => self.rmdir(name)"

///|
extern "js" fn NodeEffectRetirementDirectory::sync(self : Self) -> Int32 = "self => self.sync()"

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
fn node_file_missing(code : Int32) -> Bool {
  code == node_filesystem_errno("ENOENT")
}

///|
fn node_directory_occupied(code : Int32) -> Bool {
  code == node_filesystem_errno("ENOTEMPTY") ||
  code == node_filesystem_errno("EEXIST")
}

///|
extern "js" fn NodeEffectRetirementFiles::with_area(
  self : Self,
  directory : NodeEffectRetirementDirectory,
  name : String,
  device : String,
  inode : String,
  action : (NodeEffectRetirementDirectory) -> Unit,
) -> Unit = "(self, directory, name, device, inode, use) => self.withArea(directory, name, BigInt(device), BigInt(inode), use)"

///|
fn effect_retirement_files_pending() -> Unit {
  @node_journal.abort_write(
    node_publication_coded_error("EffectCaptureCleanupPending"),
  )
}

///|
// Internal reclamation names retain the same bounded ASCII spelling as the
// native file retirement operation. Ordinary file observations use OS names.
fn valid_retirement_name(name : String) -> Bool {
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
fn node_stat_generation(
  observation : NodeFileStat,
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
fn observed_effect_retirement_generation(
  directory : NodeEffectRetirementDirectory,
  name : String,
  is_directory~ : Bool = false,
) -> @payload.PublicationPayloadGeneration? {
  if is_directory && !valid_retirement_name(name) {
    effect_retirement_files_pending()
    return None
  }
  let observation = directory.stat(name)
  match node_stat_generation(observation) {
    Ok(generation) if is_directory && observation.mode() == 0x4000 =>
      Some({ ..generation, size: 0L, })
    Ok(generation) if !is_directory &&
      observation.mode() == 0x8000 &&
      generation.size >= 0L => Some(generation)
    Err(error) if node_file_missing(error) => None
    _ => {
      effect_retirement_files_pending()
      None
    }
  }
}

///|
#export_name("clientReclaimNodeRootFile")
pub fn client_reclaim_node_root_file(
  directory : NodeEffectRetirementDirectory,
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
fn remove_effect_retirement_generation(
  directory : NodeEffectRetirementDirectory,
  name : String,
  physical : @payload.PublicationPayloadGeneration,
) -> Unit {
  if client_reclaim_node_root_file(
      directory,
      name,
      physical.device,
      physical.inode,
      physical.size,
    ) !=
    0 {
    effect_retirement_files_pending()
  }
}

///|
#export_name("clientRemoveNodeRootDirectory")
pub fn client_remove_node_root_directory(
  directory : NodeEffectRetirementDirectory,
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

///|
fn planned_effect_retirement_generation(
  directory : NodeEffectRetirementDirectory,
  name : String,
  record : @payload.PublicationPayloadRecord,
  committed : Bool,
  strict_identity : Bool,
) -> @payload.PublicationPayloadGeneration? {
  guard observed_effect_retirement_generation(directory, name) is Some(actual) else {
    return None
  }
  guard @payload.publication_payload_record_ownership(record) is Some(owner) else {
    return None
  }
  let expected = @payload.publication_payload_record_generation(record)
  if actual.device != owner.device || actual.inode != owner.inode {
    if strict_identity || (committed && expected is Some(_)) {
      effect_retirement_files_pending()
    }
    return None
  }
  if expected is Some(expected_generation) && actual != expected_generation {
    effect_retirement_files_pending()
    return None
  }
  Some(actual)
}

///|
fn remove_effect_retirement_files(
  files : NodeEffectRetirementFiles,
  root : NodeEffectRetirementDirectory,
  record : @payload.PublicationPayloadRecord,
  allocation : @payload.PublicationPayloadAllocation?,
  strict_identity~ : Bool = false,
) -> Unit {
  let request = @payload.publication_payload_record_request(record)
  let stage_name = @payload.publication_payload_staging_name(request)
  let committed_name = @payload.publication_payload_object_name(request)
  let stage = planned_effect_retirement_generation(
    root, stage_name, record, false, strict_identity,
  )
  let committed = planned_effect_retirement_generation(
    root, committed_name, record, true, strict_identity,
  )
  if allocation is Some(value) {
    let name = @payload.publication_payload_allocation_name(value)
    let observed = observed_effect_retirement_generation(
      root,
      name,
      is_directory=true,
    )
    if observed is Some(area) {
      guard @payload.publication_payload_allocation_ownership(value)
        is Some(owner) &&
        area.device == owner.device &&
        area.inode == owner.inode else {
        effect_retirement_files_pending()
        return
      }
      let device = owner.device.to_string()
      let inode = owner.inode.to_string()
      files.with_area(root, name, device, inode, directory => {
        let file_name = @payload.PUBLICATION_PAYLOAD_ALLOCATION_FILE
        if observed_effect_retirement_generation(directory, file_name)
          is Some(file) {
          if @payload.publication_payload_record_ownership(record)
            is Some(original) &&
            (original.device != file.device || original.inode != file.inode) {
            effect_retirement_files_pending()
            return
          }
          remove_effect_retirement_generation(directory, file_name, file)
        }
      })
      if client_remove_node_root_directory(
          root,
          name,
          owner.device,
          owner.inode,
        ) !=
        0 {
        effect_retirement_files_pending()
        return
      }
    }
  }
  if stage is Some(actual) {
    remove_effect_retirement_generation(root, stage_name, actual)
  }
  if committed is Some(actual) {
    remove_effect_retirement_generation(root, committed_name, actual)
  }
  if root.sync() != 0 {
    effect_retirement_files_pending()
  }
}
