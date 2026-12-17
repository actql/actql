///|
test "SQLite primary failure survives later current and leave failures unchanged" {
  let primary : InstalledArenaSqliteIssue = Library(
    @sqlite.LibraryLoad("original loader failure"),
  )
  let selected = first_sqlite_issue(None, primary)
  let after_current = first_sqlite_issue(
    selected,
    Domain(@bootstrap.Bootstrap(@bootstrap.Closing)),
  )
  let after_leave = first_sqlite_issue(
    after_current,
    Domain(@bootstrap.Bootstrap(@bootstrap.ReadersPending)),
  )
  assert_true(
    after_leave is Some(original) && physical_equal(original, primary),
  )
}
