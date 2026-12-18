///|
struct PrivateFileProjection {
  observation : NativeFileObservation
  original : Bytes
}

///|
extern "js" fn local_private_file_projection_platform() -> Int32 =
  #| () => process.platform === 'darwin' ? 1 : process.platform === 'linux' ? 2 : 0

///|
fn native_compatible_private_file_original(
  root : Root,
  name : String,
) -> Result[(NativeFileObservation, Bytes), NativeFilesystemIssue] {
  let platform = local_private_file_projection_platform()
  guard platform > 0 else { return Err(UnsupportedTarget) }
  let name_bytes = @utf8.encode(name)
  guard name_bytes.length() <= private_file_projection_name_limit else {
    return Err(InvalidName)
  }
  root
  .private_ownership()
  .bind(parent => {
    root
    .observe_file(name)
    .bind(observation => {
      let file = observation.stat
      guard file.owner == root.primitives.effective_user &&
        (file.mode & 0o077U) == 0U &&
        file.links == 1UL &&
        file.size > 0L &&
        file.size <= 8192L else {
        return Err(GenerationMismatch)
      }
      let fields : FixedArray[UInt64] = [
        parent.device,
        parent.inode,
        file.device,
        file.inode,
        file.mode.to_uint64(),
        file.owner.to_uint64(),
        file.group.to_uint64(),
        file.size.reinterpret_as_uint64(),
        file.modified.seconds.reinterpret_as_uint64(),
        file.modified.nanoseconds.to_uint64(),
        file.changed.seconds.reinterpret_as_uint64(),
        file.changed.nanoseconds.to_uint64(),
      ]
      Ok(
        (
          observation,
          encode_private_file_projection_original({
            platform: platform.to_byte(),
            fields,
            name: name_bytes,
          }),
        ),
      )
    })
  })
}

///|
/// Explicit installation admission captures the existing private file facts.
pub fn Root::adopt_private_file_projection(
  self : Root,
  name : String,
) -> Result[PrivateFileProjection, NativeFilesystemIssue] {
  native_compatible_private_file_original(self, name).map(pair => {
    observation: pair.0,
    original: pair.1,
  })
}

///|
/// Accept only the original packet for this privately owned directory and
/// file generation. A same-name replacement cannot become the original.
pub fn Root::restore_private_file_projection(
  self : Root,
  original : Bytes,
) -> Result[PrivateFileProjection, NativeFilesystemIssue] {
  guard decode_private_file_projection_original(original) is Some(facts) else {
    return Err(GenerationMismatch)
  }
  let name = @utf8.decode(facts.name) catch { _ => return Err(InvalidName) }
  native_compatible_private_file_original(self, name).bind(pair => {
    if pair.1 == original {
      Ok({ observation: pair.0, original, })
    } else {
      Err(GenerationMismatch)
    }
  })
}

///|
pub fn PrivateFileProjection::export_original(
  self : Self,
) -> Result[Bytes, NativeFilesystemIssue] {
  self.observation.root
  .private_ownership()
  .bind(_ => self.observation.check_current().map(_ => self.original))
}

///|
/// Lend the same checked descriptor. An unsuccessful open keeps custody in
/// the existing failure carrier until its descriptor return is confirmed.
pub fn PrivateFileProjection::open_reader_with_custody(
  self : Self,
) -> Result[Reader, NativeReaderOpenFailure] {
  self.observation.root
  .private_ownership()
  .map_err(reader_open_failure)
  .bind(_ => self.observation.open_reader_with_custody())
}

///|
/// Verify that a bounded read consumed the entire original descriptor and path.
pub fn PrivateFileProjection::check_reader(
  self : Self,
  reader : Reader,
) -> Result[Unit, NativeFilesystemIssue] {
  guard reader.position == self.observation.stat.size else {
    return Err(IncompleteRead)
  }
  self.observation.root
  .private_ownership()
  .bind(_ => self.observation.check_reader(reader))
}
