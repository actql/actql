///|
#external
pub type NodeRootReaderFile

///|
#external
pub type NodeRootReaderObservation

///|
#external
pub type NodeRootReaderGeneration

///|
/// Retain the original metadata wire order and decimal strings used for a
/// Local File version, without incorporating the device or inode.
#export_name("clientNodeRootFileMetadataVersion")
pub fn client_node_root_file_metadata_version(
  size : Int64,
  modified_seconds : Int64,
  modified_nanos : Int64,
) -> String {
  let wire = @physical.project_file_metadata_version_wire(
    size, modified_seconds, modified_nanos,
  )
  "sha256:" + @sha.hex_bytes(@crypto.sha256(wire))
}

///|
extern "js" fn NodeRootReaderGeneration::device(self : Self) -> String =
  #| self => typeof self.device === 'bigint' ? '' + self.device : ''

///|
extern "js" fn NodeRootReaderGeneration::inode(self : Self) -> String =
  #| self => typeof self.inode === 'bigint' ? '' + self.inode : ''

///|
extern "js" fn NodeRootReaderGeneration::size(self : Self) -> String =
  #| self => typeof self.size === 'bigint' ? '' + self.size : ''

///|
extern "js" fn NodeRootReaderObservation::device(self : Self) -> String = "self => '' + self.metadata.dev"

///|
extern "js" fn NodeRootReaderObservation::inode(self : Self) -> String = "self => '' + self.metadata.ino"

///|
extern "js" fn NodeRootReaderObservation::size(self : Self) -> String = "self => '' + self.metadata.size"

///|
extern "js" fn node_root_reader_generation_changed() -> NodeRootReaderObservation =
  #| () => { throw Object.assign(new Error('LocalFileOriginalChanged'), {code: 'LocalFileOriginalChanged'}); }

///|
#export_name("clientReopenNodeRootFile")
pub fn client_reopen_node_root_file(
  expected : NodeRootReaderGeneration,
  open : () -> NodeRootReaderFile,
  stat : (NodeRootReaderFile) -> NodeRootReaderObservation,
) -> NodeRootReaderObservation {
  // The addon admits only regular files. The owner's open registers custody
  // before stat; its original close path handles a rejected descriptor.
  match
    @physical.reopen_exact_file(
      {
        device: expected.device(),
        inode: expected.inode(),
        size: expected.size(),
      },
      () => Ok(open()),
      file => {
        let observed = stat(file)
        Ok(
          (
            Some({
              device: observed.device(),
              inode: observed.inode(),
              size: observed.size(),
            }),
            observed,
          ),
        )
      },
      _ => (),
    ) {
    Ok(observation) => observation
    Err(_) => node_root_reader_generation_changed()
  }
}

///|
#export_name("clientNodeRootFileWindow")
pub fn client_node_root_file_window(size : Double) -> Bool {
  size > 0.0 && size <= 65536.0
}

///|
/// The original JS descriptors have already been checked for safe integers.
#export_name("clientNodeRootReadLimits")
pub fn client_node_root_read_limits(
  entries : Double,
  depth : Double,
  path_bytes : Double,
  files : Double,
  file_bytes : Double,
  read_bytes : Double,
) -> Bool {
  depth > 0.0 &&
  depth <= 128.0 &&
  path_bytes > 0.0 &&
  path_bytes <= 4096.0 &&
  files > 0.0 &&
  files <= entries &&
  file_bytes >= 0.0 &&
  file_bytes <= read_bytes
}

///|
/// A second pass is checked before borrowing the descriptor. Each pass
/// advances the same counter only when the original reader requests it.
#export_name("clientNodeRootTransferFits")
pub fn client_node_root_transfer_fits(
  used : Double,
  bytes : Double,
  per_file : Double,
  total : Double,
  two_passes : Bool,
) -> Bool {
  let remaining = total - used
  bytes >= 0.0 &&
  bytes <= per_file &&
  bytes <= remaining &&
  (!two_passes || bytes <= remaining - bytes)
}

///|
#export_name("clientProjectFileReadPathComponents")
pub fn client_project_file_read_path_components(
  path : String,
  path_bytes : Int32,
  depth : Int32,
) -> FixedArray[String] {
  guard !path.is_empty() &&
    path.length() <= path_bytes &&
    @utf8.encode(path).length() <= path_bytes else {
    return []
  }
  let parts = []
  for part in path.split("/") {
    let name = part.to_owned()
    guard parts.length() <= depth &&
      !name.is_empty() &&
      name != "." &&
      name != ".." &&
      !name.contains("\u0000") &&
      !@physical.is_publication_store_owner_artifact(name) else {
      return []
    }
    parts.push(name)
  }
  FixedArray::from_array(parts)
}
