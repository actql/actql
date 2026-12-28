///|
#export_name("clientIsNodeStoreOwnerArtifact")
pub fn client_is_node_store_owner_artifact(name : String) -> Bool {
  @physical.is_publication_store_owner_artifact(name)
}

///|
/// A refused path has no components. Accepted paths are always nonempty.
#export_name("clientProjectFileWritePathComponents")
pub fn client_project_file_write_path_components(
  path : String,
  temporary_name : String,
) -> FixedArray[String] {
  guard @physical.project_file_write_path_components(path) is Some(components) &&
    @physical.valid_project_file_write_temporary_name(temporary_name) &&
    !@filesystem.is_project_file_store_staging_path(path) &&
    components[components.length() - 1] != temporary_name else {
    return []
  }
  FixedArray::from_array(components)
}

///|
#external
pub type NodeRootWriterLoan

///|
extern "js" fn NodeRootWriterLoan::write_once(
  self : Self,
  offset : Int32,
  length : Int32,
) -> Int32 = "(self, offset, length) => self.writeOnce(offset, length)"

///|
extern "js" fn NodeRootWriterLoan::record_write(
  self : Self,
  confirmed : Int32,
  system_error : Int32,
) -> Unit = "(self, confirmed, error) => self.recordWrite(confirmed, error)"

///|
#export_name("clientWriteNodeRootFile")
pub fn client_write_node_root_file(
  bytes : Bytes,
  quantum : Int32,
  before_write : (Int32) -> Unit,
  borrow : (Int32, Int32, (NodeRootWriterLoan) -> Unit) -> Unit,
) -> Unit {
  guard quantum > 0 && quantum <= 65536 else {
    node_file_operation_failure("LocalFileWriteFailed")
    return
  }
  let interrupted = node_filesystem_errno("EINTR")
  let io_failure = node_filesystem_errno("EIO")
  for offset = 0; offset < bytes.length(); {
    let length = quantum.min(bytes.length() - offset)
    before_write(length)
    borrow(offset, length, loan => {
      match
        @physical.write_all_with_progress(
          loan,
          bytes[offset:offset + length],
          (handle, _, position, remaining) => {
            let count = handle.write_once(position - offset, remaining)
            if count < 0 {
              Err(-count)
            } else {
              Ok(count)
            }
          },
          interrupted=Some(error => error == interrupted),
        ) {
        Ok(_) => loan.record_write(length, 0)
        Err((_, issue)) => {
          let error = match issue {
            NoProgress => io_failure
            System(error) => error
          }
          loan.record_write(0, error)
          node_file_operation_failure("LocalFileWriteFailed")
        }
      }
    })
    continue offset + length
  }
}

///|
#external
pub type NodeRootCleanupLoan

///|
extern "js" fn NodeRootCleanupLoan::descriptor_stat(
  self : Self,
) -> NodeBorrowedFileStat = "self => self.descriptorStat()"

///|
extern "js" fn NodeRootCleanupLoan::name_stat(
  self : Self,
) -> NodeBorrowedFileStat = "self => self.nameStat()"

///|
extern "js" fn NodeRootCleanupLoan::unlink_once(self : Self) -> Int32 = "self => self.unlinkOnce()"

///|
extern "js" fn NodeRootCleanupLoan::unlinked(self : Self) -> Bool = "self => self.unlinked"

///|
extern "js" fn NodeRootCleanupLoan::sync_once(self : Self) -> Int32 = "self => self.syncOnce()"

///|
fn cleanup_node_root_file(loan : NodeRootCleanupLoan) -> Int32 {
  let result = @file_reclamation.reclaim_file(
    () => {
      if loan.unlinked() {
        return Ok(false)
      }
      let original = loan.descriptor_stat()
      let named = loan.name_stat()
      node_stat_generation(original).bind(expected => {
        node_stat_generation(named).bind(observed => {
          if expected.device == observed.device &&
            expected.inode == observed.inode &&
            original.mode() == named.mode() &&
            named.linked() {
            Ok(true)
          } else {
            Err(node_filesystem_errno("ESTALE"))
          }
        })
      })
    },
    () => node_file_result(loan.unlink_once()),
    () => node_file_result(loan.sync_once()),
  )
  match result {
    Ok(_) => 0
    Err(error) => error
  }
}

///|
#external
pub type NodeRootPublicationLoan

///|
extern "js" fn NodeRootPublicationLoan::sync_file(self : Self) -> Int32 = "self => self.syncFile()"

///|
extern "js" fn NodeRootPublicationLoan::sync_parent(self : Self) -> Int32 = "self => self.syncParent()"

///|
extern "js" fn NodeRootPublicationLoan::rename_once(
  self : Self,
  overwrite : Bool,
) -> Int32 = "(self, overwrite) => self.renameOnce(overwrite)"

///|
extern "js" fn NodeRootPublicationLoan::record_rename(self : Self) -> Unit = "self => self.recordRename()"

///|
extern "js" fn node_file_operation_failure(code : String) -> Unit = "code => { throw Object.assign(new Error(code), {code}) }"

///|
#export_name("clientPublishNodeRootFile")
pub fn client_publish_node_root_file(
  loan : NodeRootPublicationLoan,
  overwrite : Bool,
  before_rename : () -> Bool,
) -> Unit {
  if loan.sync_file() != 0 {
    node_file_operation_failure("LocalFileSyncFailed")
    return
  }
  let result = @file_replacement.publish_renamed_file(
    () => {
      guard before_rename() else { return Err("LocalFileOriginalChanged") }
      let error = loan.rename_once(overwrite)
      if error == 0 {
        Ok(())
      } else if error == node_filesystem_errno("EEXIST") {
        Err("LocalFileDestinationExists")
      } else {
        Err("LocalFilePublishFailed")
      }
    },
    () => loan.record_rename(),
    () => {
      if loan.sync_parent() == 0 {
        Ok(())
      } else {
        Err("LocalFilePublishDurabilityUnknown")
      }
    },
  )
  if result is Err(code) {
    node_file_operation_failure(code)
  }
}

///|
#external
pub type NodeRootCloseOutcome

///|
extern "js" fn node_root_pending_close() -> NodeRootCloseOutcome = "() => Object.freeze({outcome: 'pending', errno: 0})"

///|
#export_name("clientCloseNodeRootFile")
pub fn client_close_node_root_file(
  borrow : ((NodeRootCleanupLoan) -> Int32) -> Int32,
  close : () -> NodeRootCloseOutcome,
) -> NodeRootCloseOutcome {
  let error = borrow(cleanup_node_root_file)
  if error == 0 {
    close()
  } else {
    node_root_pending_close()
  }
}
