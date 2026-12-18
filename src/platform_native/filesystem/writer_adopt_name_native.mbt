///|
// The MoonBit runtime owns this C object and releases its prepared name.
priv type NativeAdoptedName

///|
#borrow(name)
extern "C" fn prepare_adopted_name_ffi(
  name : Bytes,
  length : Int32,
) -> NativeAdoptedName = "actql_native_filesystem_prepare_adopted_name"

///|
#borrow(adopted)
extern "C" fn adopted_name_available_ffi(adopted : NativeAdoptedName) -> Bool = "actql_native_filesystem_adopted_name_available"

///|
#borrow(writer)
extern "C" fn writer_original_root_ffi(writer : Writer) -> Root = "actql_native_filesystem_writer_original_root"

///|
#borrow(writer, target, name)
extern "C" fn link_adopted_name_once_ffi(
  writer : Writer,
  target : Root,
  name : Bytes,
) -> Int32 = "actql_native_filesystem_link_adopted_name_once"

///|
#borrow(writer, target, adopted)
extern "C" fn ack_adopted_name_ffi(
  writer : Writer,
  target : Root,
  adopted : NativeAdoptedName,
) -> Unit = "actql_native_filesystem_ack_adopted_name"

///|
#borrow(root)
extern "C" fn sync_adoption_root_once_ffi(root : Root) -> Int32 = "actql_native_filesystem_sync_adoption_root_once"

///|
/// Give an open staging file its public name under the original target Root.
/// The exclusive link and generation are confirmed before dropping its private
/// name. Root custody follows the new name before either durability check.
pub fn Writer::adopt_name(
  self : Writer,
  target : Root,
  name : String,
) -> Result[Unit, NativeFilesystemIssue] {
  guard valid_object_name(name) else { return Err(InvalidName) }
  let state = replacement_writer_state_ffi(self, target)
  // Ready, descriptor open and staging present. Cleanup, cancel and seal must
  // not have been acknowledged. The final-name reservation has its own owner.
  guard root_ready_ffi(target) && (state & 0x77U) == 7U else {
    return Err(WriterClosed)
  }
  let encoded = @utf8.encode(name + "\u{0000}")
  let adopted = prepare_adopted_name_ffi(encoded, encoded.length() - 1)
  guard adopted_name_available_ffi(adopted) else {
    writer_seal_message_ffi(self, b"adopted name allocation failed\x00")
    return Err(Write(writer_message(self)))
  }
  let same_root = (state & 0x100U) != 0U
  if same_root && compare_staging_name_ffi(self, encoded) == 0 {
    writer_seal_message_ffi(self, b"invalid adopted name\x00")
    return Err(Write(writer_message(self)))
  }
  writer_clear_seal_message_ffi(self)
  let origin = writer_original_root_ffi(self)
  let generation = (
    writer_device_ffi(self),
    writer_inode_ffi(self),
    self.written(),
  )
  let observation = FixedArray::make(4, 0UL)
  @file_seal.adopt_staging_name(
    () => {
      let error = link_adopted_name_once_ffi(self, target, encoded)
      if error == filesystem_existing_errno_ffi() {
        Err(Conflict)
      } else {
        self.replacement_os_result(b"link adopted name\x00", error)
      }
    },
    () => {
      let error = stat_reclaim_name_once_ffi(target, encoded, observation)
      match
        @physical_operations.select_file_removal(
          generation,
          writer_file_observation(error, observation),
          _ => false,
        ) {
        Ok(RemoveOriginal) => Ok(())
        Ok(_) => {
          writer_seal_message_ffi(self, b"adopted name generation changed\x00")
          Err(GenerationMismatch)
        }
        Err(issue) =>
          self.replacement_os_result(b"inspect adopted name\x00", issue)
      }
    },
    () => {
      let error = writer_stat_cleanup_name_once_ffi(self, false, observation)
      match
        @physical_operations.select_file_removal(
          generation,
          writer_file_observation(error, observation),
          issue => issue == filesystem_missing_errno_ffi(),
        ) {
        Ok(AlreadyAbsent) => Ok(())
        Ok(RemoveOriginal) =>
          self.replacement_os_result(
            b"remove owned file\x00",
            writer_remove_cleanup_name_once_ffi(self, false),
          )
        Ok(DifferentGeneration) => {
          writer_seal_message_ffi(self, b"owned file generation changed\x00")
          Err(GenerationMismatch)
        }
        Err(issue) =>
          self.replacement_os_result(b"inspect owned file\x00", issue)
      }
    },
    (
    // Before custody changes, preserve the original rollback of this link.
    ) => ignore(unlink_reclaim_name_once_ffi(target, encoded)),
    () => {
      ack_adopted_name_ffi(self, target, adopted)
      if !same_root {
        if self.replacement_os_result(
            b"sync allocation root\x00",
            sync_adoption_root_once_ffi(origin),
          )
          is Err(issue) {
          return Err(issue)
        }
      }
      self.replacement_os_result(
        b"sync Store root\x00",
        sync_adoption_root_once_ffi(target),
      )
    },
  )
}

///|
/// Publish an exclusive link while retaining the original staging name for
/// recovery. Reclamation of either name is the caller's responsibility.
pub fn Writer::link_staging_retaining_name(
  self : Writer,
  target : Root,
  name : String,
) -> Result[NativeFileGeneration, NativeFilesystemIssue] {
  guard valid_file_component(name) else { return Err(InvalidName) }
  let state = replacement_writer_state_ffi(self, target)
  guard root_ready_ffi(target) && (state & 0x77U) == 7U else {
    return Err(WriterClosed)
  }
  let generation = NativeFileGeneration::{
    device: writer_device_ffi(self),
    inode: writer_inode_ffi(self),
    size: self.written(),
  }
  let observed = FixedArray::make(4, 0UL)
  let encoded = @utf8.encode(name + "\u{0000}")
  link_retaining_staging(
    () => {
      self
      .check_seal_generation(
        (generation.device, generation.inode, generation.size),
        observed,
        writer_stat_staging_once_ffi(self, observed),
        b"inspect staging file\x00",
        b"staging file generation changed\x00",
      )
      .bind(_ => {
        self.seal_os_result(
          b"sync staging file\x00",
          writer_sync_staging_once_ffi(self),
        )
      })
    },
    () => self.close_retaining_files(),
    () => {
      let linked = link_adopted_name_once_ffi(self, target, encoded)
      if linked == filesystem_existing_errno_ffi() {
        return Err(Conflict)
      }
      self.seal_os_result(b"link retained staging file\x00", linked)
    },
    () => {
      self.check_seal_generation(
        (generation.device, generation.inode, generation.size),
        observed,
        stat_reclaim_name_once_ffi(target, encoded, observed),
        b"inspect linked staging file\x00",
        b"linked file generation changed\x00",
      )
    },
    () => target.sync_directory(),
  ).map(_ => generation)
}
