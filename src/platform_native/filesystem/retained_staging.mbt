///|
#cfg(any(target="native", target="js"))
fn link_retaining_staging(
  prepare : () -> Result[Unit, NativeFilesystemIssue],
  close_retaining : () -> Result[Unit, NativeFilesystemIssue],
  link : () -> Result[Unit, NativeFilesystemIssue],
  confirm : () -> Result[Unit, NativeFilesystemIssue],
  sync_target : () -> Result[Unit, NativeFilesystemIssue],
) -> Result[Unit, NativeFilesystemIssue] {
  // Close the original descriptor even if preparation failed. Both names
  // belong to recovery until the caller knows the Journal outcome.
  let prepared = prepare()
  close_retaining()
  .bind(_ => prepared)
  .bind(_ => link())
  .bind(_ => confirm())
  .bind(_ => sync_target())
}
