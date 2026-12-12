///|
#external
pub type NodeEffectRetirementDirectory

///|
#external
pub type NodeEffectRetirementFiles

///|
#external
priv type NodeEffectRetirementFileObservation

///|
extern "js" fn NodeEffectRetirementFiles::inspect_file(
  self : Self,
  directory : NodeEffectRetirementDirectory,
  name : String,
) -> NodeEffectRetirementFileObservation = "(self, directory, name) => self.inspectFileGeneration(directory, name)"

///|
extern "js" fn NodeEffectRetirementFiles::inspect_directory(
  self : Self,
  directory : NodeEffectRetirementDirectory,
  name : String,
) -> NodeEffectRetirementFileObservation = "(self, directory, name) => self.inspectFileDirectory(directory, name)"

///|
extern "js" fn NodeEffectRetirementFileObservation::status(
  self : Self,
) -> Int32 = "self => self.status"

///|
extern "js" fn NodeEffectRetirementFileObservation::device_text(
  self : Self,
) -> String = "self => self.device.toString()"

///|
extern "js" fn NodeEffectRetirementFileObservation::inode_text(
  self : Self,
) -> String = "self => self.inode.toString()"

///|
extern "js" fn NodeEffectRetirementFileObservation::size_text(
  self : Self,
) -> String = "self => self.size.toString()"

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
extern "js" fn NodeEffectRetirementFiles::remove_area(
  self : Self,
  directory : NodeEffectRetirementDirectory,
  name : String,
  device : String,
  inode : String,
) -> Int32 = "(self, directory, name, device, inode) => self.removeEmptyDirectory(directory, name, BigInt(device), BigInt(inode)).status"

///|
extern "js" fn NodeEffectRetirementFiles::remove_file(
  self : Self,
  directory : NodeEffectRetirementDirectory,
  name : String,
  device : String,
  inode : String,
  size : String,
) -> Int32 = "(self, directory, name, device, inode, size) => self.reclaimFileGeneration(directory, name, BigInt(device), BigInt(inode), BigInt(size)).status"

///|
extern "js" fn NodeEffectRetirementFiles::sync(
  self : Self,
  directory : NodeEffectRetirementDirectory,
) -> Int32 = "(self, directory) => self.syncFileRoot(directory).status"

///|
fn effect_retirement_files_pending() -> Unit {
  @node_journal.abort_write(
    node_publication_coded_error("EffectCaptureCleanupPending"),
  )
}

///|
fn observed_effect_retirement_generation(
  observation : NodeEffectRetirementFileObservation,
) -> @payload.PublicationPayloadGeneration? {
  match observation.status() {
    0 =>
      Some({
        device: @string.parse_uint64(observation.device_text()) catch {
          _ => {
            effect_retirement_files_pending()
            return None
          }
        },
        inode: @string.parse_uint64(observation.inode_text()) catch {
          _ => {
            effect_retirement_files_pending()
            return None
          }
        },
        size: @string.parse_int64(observation.size_text()) catch {
          _ => {
            effect_retirement_files_pending()
            return None
          }
        },
      })
    1 => None
    _ => {
      effect_retirement_files_pending()
      None
    }
  }
}

///|
fn remove_effect_retirement_generation(
  files : NodeEffectRetirementFiles,
  directory : NodeEffectRetirementDirectory,
  name : String,
  physical : @payload.PublicationPayloadGeneration,
) -> Unit {
  if files.remove_file(
      directory,
      name,
      physical.device.to_string(),
      physical.inode.to_string(),
      physical.size.to_string(),
    ) !=
    0 {
    effect_retirement_files_pending()
  }
}

///|
fn planned_effect_retirement_generation(
  files : NodeEffectRetirementFiles,
  directory : NodeEffectRetirementDirectory,
  name : String,
  record : @payload.PublicationPayloadRecord,
  committed : Bool,
  strict_identity : Bool,
) -> @payload.PublicationPayloadGeneration? {
  guard observed_effect_retirement_generation(
      files.inspect_file(directory, name),
    )
    is Some(actual) else {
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
    files, root, stage_name, record, false, strict_identity,
  )
  let committed = planned_effect_retirement_generation(
    files, root, committed_name, record, true, strict_identity,
  )
  if allocation is Some(value) {
    let name = @payload.publication_payload_allocation_name(value)
    let observed = observed_effect_retirement_generation(
      files.inspect_directory(root, name),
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
        if observed_effect_retirement_generation(
            files.inspect_file(directory, file_name),
          )
          is Some(file) {
          if @payload.publication_payload_record_ownership(record)
            is Some(original) &&
            (original.device != file.device || original.inode != file.inode) {
            effect_retirement_files_pending()
            return
          }
          remove_effect_retirement_generation(files, directory, file_name, file)
        }
      })
      if files.remove_area(root, name, device, inode) != 0 {
        effect_retirement_files_pending()
        return
      }
    }
  }
  if stage is Some(actual) {
    remove_effect_retirement_generation(files, root, stage_name, actual)
  }
  if committed is Some(actual) {
    remove_effect_retirement_generation(files, root, committed_name, actual)
  }
  if files.sync(root) != 0 {
    effect_retirement_files_pending()
  }
}
