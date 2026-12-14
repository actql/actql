///|
/// Observations retained by the admitted writer across seal attempts.
pub(all) struct FileSealProgress {
  staging_open : Bool
  staging_present : Bool
  final_present : Bool
}

///|
/// Each step returns the original failure. The writer records acknowledged
/// close, link, and unlink outcomes as they occur so a later attempt starts
/// from the retained progress.
pub(all) struct FileSealSteps[Issue] {
  sync_staging : () -> Result[Unit, Issue]
  check_staging_generation : () -> Result[Unit, Issue]
  close_staging : () -> Result[Unit, Issue]
  link_final_exclusive : () -> Result[Unit, Issue]
  check_final_generation : () -> Result[Unit, Issue]
  remove_owned_staging : () -> Result[Unit, Issue]
  sync_parent : () -> Result[Unit, Issue]
  recheck_final_generation : () -> Result[Unit, Issue]
}

///|
/// Seal after writer admission and final-name validation. The caller must
/// refuse an unconfirmed earlier close before entering and acknowledge the
/// seal only after the final generation check succeeds.
pub fn[Issue] seal_admitted_file(
  progress : FileSealProgress,
  staging_unavailable : () -> Issue,
  steps : FileSealSteps[Issue],
) -> Result[Unit, Issue] {
  if progress.staging_open {
    if (steps.sync_staging)() is Err(issue) {
      return Err(issue)
    }
    if (steps.check_staging_generation)() is Err(issue) {
      return Err(issue)
    }
    if (steps.close_staging)() is Err(issue) {
      return Err(issue)
    }
  }
  finish_file_seal(
    progress.staging_present,
    progress.final_present,
    staging_unavailable,
    steps.link_final_exclusive,
    steps.check_final_generation,
    steps.remove_owned_staging,
    steps.sync_parent,
    steps.recheck_final_generation,
  )
}

///|
/// Complete the link, exact-generation checks and directory durability after
/// the caller has prepared the staged file to its backend's close boundary.
pub fn[Issue] finish_file_seal(
  staging_present : Bool,
  final_present : Bool,
  staging_unavailable : () -> Issue,
  link_final_exclusive : () -> Result[Unit, Issue],
  check_final_generation : () -> Result[Unit, Issue],
  remove_owned_staging : () -> Result[Unit, Issue],
  sync_parent : () -> Result[Unit, Issue],
  recheck_final_generation : () -> Result[Unit, Issue],
) -> Result[Unit, Issue] {
  if !final_present {
    guard staging_present else { return Err(staging_unavailable()) }
    if link_final_exclusive() is Err(issue) {
      return Err(issue)
    }
  }
  if check_final_generation() is Err(issue) {
    return Err(issue)
  }
  if staging_present {
    if remove_owned_staging() is Err(issue) {
      return Err(issue)
    }
  }
  sync_parent().bind(_ => recheck_final_generation())
}

///|
/// Give an open staging file its next name. Once removal of the old name
/// succeeds, a later acknowledgement or sync failure belongs to that same
/// adoption. Only a refusal before removal calls the original cleanup owner.
pub fn[Issue] adopt_staging_name(
  link_exclusive : () -> Result[Unit, Issue],
  verify_link : () -> Result[Unit, Issue],
  remove_private_name : () -> Result[Unit, Issue],
  reject_link : () -> Unit,
  acknowledge : () -> Result[Unit, Issue],
) -> Result[Unit, Issue] {
  if link_exclusive() is Err(issue) {
    return Err(issue)
  }
  if verify_link().bind(_ => remove_private_name()) is Err(issue) {
    reject_link()
    return Err(issue)
  }
  acknowledge()
}
