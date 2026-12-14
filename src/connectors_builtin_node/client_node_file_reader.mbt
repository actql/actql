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
