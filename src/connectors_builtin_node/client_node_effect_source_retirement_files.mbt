///|
pub type NodeEffectRetirementDirectory = @node_filesystem.NodeRootDirectoryLoan

///|
#external
pub type NodeEffectRetirementFiles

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
fn observed_effect_retirement_generation(
  directory : NodeEffectRetirementDirectory,
  name : String,
  is_directory~ : Bool = false,
) -> @payload.PublicationPayloadGeneration? {
  if is_directory && !@node_filesystem.valid_retirement_name(name) {
    effect_retirement_files_pending()
    return None
  }
  let observation = directory.stat(name)
  match @node_filesystem.node_stat_generation(observation) {
    Ok(generation) if is_directory && observation.mode() == 0x4000 =>
      Some({ ..generation, size: 0L, })
    Ok(generation) if !is_directory &&
      observation.mode() == 0x8000 &&
      generation.size >= 0L => Some(generation)
    Err(error) if @node_filesystem.node_file_missing(error) => None
    _ => {
      effect_retirement_files_pending()
      None
    }
  }
}

///|
fn remove_effect_retirement_generation(
  directory : NodeEffectRetirementDirectory,
  name : String,
  physical : @payload.PublicationPayloadGeneration,
) -> Unit {
  if @node_filesystem.client_reclaim_node_root_file(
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
      if @node_filesystem.client_remove_node_root_directory(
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
