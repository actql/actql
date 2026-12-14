///|
pub(all) enum DirectoryRemovalFailure[Issue] {
  DirectoryChanged
  InspectFailed(Issue)
  RemoveFailed(Issue)
  ParentSyncFailed(Issue)
}

///|
/// Remove an exact empty directory and confirm the parent when removal succeeds
/// or the initial lookup finds no entry. A name that disappears during removal
/// returns success immediately. A nonempty directory returns false.
pub fn[Issue] remove_exact_directory(
  identity : (UInt64, UInt64),
  inspect_once : () -> Result[(Bool, UInt64, UInt64), Issue],
  remove_once : () -> Result[Unit, Issue],
  sync_parent_once : () -> Result[Unit, Issue],
  missing : (Issue) -> Bool,
  occupied : (Issue) -> Bool,
) -> Result[Bool, DirectoryRemovalFailure[Issue]] {
  match inspect_once() {
    Ok((true, device, inode)) if (device, inode) == identity =>
      match remove_once() {
        Ok(_) => ()
        Err(error) if missing(error) => return Ok(true)
        Err(error) if occupied(error) => return Ok(false)
        Err(error) => return Err(RemoveFailed(error))
      }
    Ok(_) => return Err(DirectoryChanged)
    Err(error) if missing(error) => ()
    Err(error) => return Err(InspectFailed(error))
  }
  match sync_parent_once() {
    Ok(_) => Ok(true)
    Err(error) => Err(ParentSyncFailed(error))
  }
}
