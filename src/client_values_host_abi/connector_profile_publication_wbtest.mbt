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

///|
test "fresh connector publication loses its original opening when a retained root appears" {
  let root = "/publisher"
  let state = root + "/" + @host.client_local_journal_state_directory()
  let journal = state + "/" + @host.client_local_journal_database_filename()
  let paths : Array[String] = []
  let uncertain = Ref(false)
  let inspect = path => {
    if uncertain.val && path == root + "/requests" {
      -1
    } else if paths.contains(path) {
      1
    } else {
      0
    }
  }
  assert_true(fresh_connector_publication_current(root, inspect))
  uncertain.val = true
  assert_false(fresh_connector_publication_current(root, inspect))
  uncertain.val = false
  paths.push(root + "/requests")
  assert_false(fresh_connector_publication_current(root, inspect))
  paths.push(state)
  assert_true(fresh_connector_publication_current(root, inspect))
  paths.push(journal)
  assert_false(fresh_connector_publication_current(root, inspect))
}
