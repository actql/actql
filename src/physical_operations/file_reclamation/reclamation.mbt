///|
/// Inspect once, unlink the exact generation if present, then sync the parent.
/// Inspection returns false for an absent name and an error for any refusal.
/// Sync is required even when inspection finds the name already absent.
pub fn[Issue] reclaim_file(
  inspect_original : () -> Result[Bool, Issue],
  unlink_once : () -> Result[Unit, Issue],
  sync_parent_once : () -> Result[Unit, Issue],
) -> Result[Unit, Issue] {
  match inspect_original() {
    Ok(true) => unlink_once().bind(_ => sync_parent_once())
    Ok(false) => sync_parent_once()
    Err(issue) => Err(issue)
  }
}
