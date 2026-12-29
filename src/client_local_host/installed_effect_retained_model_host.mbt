///|
/// Cleanup of this original parent's captured consumers also works when a
/// fallible Host constructor never returned its wrapper. Revocation forbids
/// new work, not retirement. Pending children retain the same parent for retry.
pub fn retire_installed_effect_captured_consumers(
  owner : ClientInstalledManagedRun,
) -> Result[Bool, ClientInstalledManagedRunIssue] {
  guard owner.original is Some(original) && physical_equal(owner, original) else {
    return Err(ForeignOriginal)
  }
  if owner.source_free_opening || owner.effect_operation_opening {
    return Ok(false)
  }
  Ok(
    match owner.source_free_captured {
      Some(run) => @strategy.retire_captured_task_consumers(run)
      None => true
    },
  )
}
