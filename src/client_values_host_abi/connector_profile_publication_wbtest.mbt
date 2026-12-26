///|
test "connector publication sends a retired root to the retained Host before profile loading" {
  let root = "/publisher"
  let state = root + "/" + @host.client_local_journal_state_directory()
  let journal = state + "/" + @host.client_local_journal_database_filename()
  let retained = (paths : Array[String]) => {
    client_has_retained_connector_publication(root, path => paths.contains(path))
  }
  assert_false(retained([]))
  assert_true(retained([root + "/requests"]))
  assert_false(retained([state]))
  assert_true(retained([state, journal]))
}
