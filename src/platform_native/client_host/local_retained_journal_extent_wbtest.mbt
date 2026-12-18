///|
#cfg(target="js")
extern "js" fn resize_retained_journal_fixture(
  path : String,
  bytes : Int32,
) -> Unit =
  #| (path, bytes) => process.getBuiltinModule('node:fs').truncateSync(path, bytes)

///|
#cfg(target="js")
test "configured HTTPS observes the original WAL before opening SQLite" {
  let (path, root_opening, custody) = product_staging_test_roots()
  let filename = @host.client_local_journal_database_filename()
  let database_path = path + "/" + filename
  let wal_path = database_path + "-wal"
  let maximum = @host.CONFIGURED_HTTPS_JOURNAL_STORAGE_BYTES.to_int()
  assert_true(create_epoch_test_database_file(database_path))
  resize_retained_journal_fixture(database_path, maximum - 1)
  let state = local_adoption_open_private_root(path, custody, root_opening~).unwrap()
  defer state.close().unwrap()
  let database = state.inspect_generation(filename).unwrap().unwrap()
  check_configured_https_journal_extent(state, database).unwrap()
  assert_true(create_epoch_test_database_file(wal_path))
  resize_retained_journal_fixture(wal_path, 1)
  check_configured_https_journal_extent(state, database).unwrap()
  resize_retained_journal_fixture(wal_path, 2)
  assert_true(
    check_configured_https_journal_extent(state, database)
    is Err(Physical(CapacityExceeded)),
  )
  assert_eq(state.inspect_generation(filename).unwrap(), Some(database))
}
