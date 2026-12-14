///|
pub(all) struct ObservedFile {
  regular : Bool
  info : @physical_operations.FileInformation
}

///|
/// Compare the complete file observation, including same-inode modifications.
pub fn ObservedFile::same_file(
  self : ObservedFile,
  current : ObservedFile,
) -> Bool {
  let original = self.info
  let observed = current.info
  current.regular &&
  observed.links > 0UL &&
  original.device == observed.device &&
  original.inode == observed.inode &&
  original.mode == observed.mode &&
  original.owner == observed.owner &&
  original.group == observed.group &&
  original.links == observed.links &&
  original.size == observed.size &&
  original.modified.seconds == observed.modified.seconds &&
  original.modified.nanoseconds == observed.modified.nanoseconds &&
  original.changed.seconds == observed.changed.seconds &&
  original.changed.nanoseconds == observed.changed.nanoseconds
}

///|
pub(all) struct FileReplacementSteps[Issue] {
  prepare_staging : () -> Result[Unit, Issue]
  close_staging : () -> Result[Unit, Issue]
  recheck_originals : () -> Result[Unit, Issue]
  rename_once : () -> Result[Unit, Issue]
  record_rename : () -> Unit
  sync_parent_once : () -> Result[Unit, Issue]
  check_replacement : () -> Result[Unit, Issue]
}

///|
/// Complete a replacement after admission and ownership checks. Record a
/// successful rename before attempting durability so cleanup owns only staging.
pub fn[Issue] replace_admitted_file(
  steps : FileReplacementSteps[Issue],
) -> Result[Unit, Issue] {
  if (steps.prepare_staging)() is Err(issue) {
    return Err(issue)
  }
  if (steps.close_staging)() is Err(issue) {
    return Err(issue)
  }
  if (steps.recheck_originals)() is Err(issue) {
    return Err(issue)
  }
  publish_renamed_file(
    steps.rename_once,
    steps.record_rename,
    steps.sync_parent_once,
  ).bind(_ => (steps.check_replacement)())
}

///|
/// The rename creates the publication outcome. Record it before following up
/// with durability so a failed sync cannot cause a second rename.
pub fn[Issue] publish_renamed_file(
  rename_once : () -> Result[Unit, Issue],
  record_rename : () -> Unit,
  sync_parent_once : () -> Result[Unit, Issue],
) -> Result[Unit, Issue] {
  rename_once().bind(_ => {
    record_rename()
    sync_parent_once()
  })
}
