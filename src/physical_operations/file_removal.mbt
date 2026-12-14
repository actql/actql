///|
pub(all) enum FileRemovalDecision {
  AlreadyAbsent
  RemoveOriginal
  DifferentGeneration
}

///|
/// Match the observed kind, device, inode, and size against the original file.
/// Absence is an acknowledgement only for the lookup, before attempting removal.
pub fn[Failure] select_file_removal(
  generation : (UInt64, UInt64, Int64),
  observed : Result[(Bool, UInt64, UInt64, Int64), Failure],
  missing : (Failure) -> Bool,
) -> Result[FileRemovalDecision, Failure] {
  match observed {
    Err(error) if missing(error) => Ok(AlreadyAbsent)
    Err(error) => Err(error)
    Ok((true, device, inode, size)) if size >= 0L &&
      (device, inode, size) == generation => Ok(RemoveOriginal)
    Ok(_) => Ok(DifferentGeneration)
  }
}

///|
/// An absent original requires no unlink. An inspection or unlink refusal
/// leaves acknowledgement and any later durability step with the caller.
pub fn[Issue] unlink_observed_file(
  inspect_original : () -> Result[Bool, Issue],
  unlink_once : () -> Result[Unit, Issue],
) -> Result[Unit, Issue] {
  match inspect_original() {
    Ok(true) => unlink_once()
    Ok(false) => Ok(())
    Err(issue) => Err(issue)
  }
}
