///|
/// Required isolated fixture, not an environment-missing success. Tests below
/// distinguish real constructor calls from an injected post-open refusal.
fn store_open_custody_fixture(name : String) -> (@sqlite.Library, String) {
  let path = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap()
  let parent = @filesystem.open_root(path, diagnostic_ceiling=Some(256)).unwrap()
  parent.create_directory(name).unwrap() |> ignore
  parent.close().unwrap()
  (
    @sqlite.load_library(
      @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY").unwrap(),
      diagnostic_ceiling=Some(256),
    ).unwrap(),
    path + "/" + name,
  )
}

///|
#borrow(database)
extern "C" fn legacy_store_open_fail_close(
  database : @legacy_handle.LegacyDatabase,
  failures : Int32,
) -> Unit = "actql_native_sqlite_test_fail_close"

///|
fn store_open_fail_close(database : @sqlite.Database, failures : Int32) -> Unit {
  legacy_store_open_fail_close(
    database.legacy_sqlite_original().unwrap(),
    failures,
  )
}

///|
#borrow(database)
extern "C" fn legacy_store_open_drop_capacity(
  database : @legacy_handle.LegacyDatabase,
) -> Bool = "actql_native_sqlite_test_drop_capacity"

///|
fn store_open_drop_capacity(database : @sqlite.Database) -> Bool {
  legacy_store_open_drop_capacity(database.legacy_sqlite_original().unwrap())
}

///|
test "publication root mismatch retains only descriptor cleanup before any database access" {
  let (library, path) = store_open_custody_fixture("store-open-foreign-root")
  let parents = @filesystem.open_root(
    @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap(),
    diagnostic_ceiling=Some(256),
  ).unwrap()
  let foreign = parents.private_ownership().unwrap()
  parents.close().unwrap()
  let opened = open_store_owned_with_custody(
    StandaloneJournal(library),
    path,
    native_payload_cid("store-open-foreign-root"),
    128L,
    4L,
    4096L,
    false,
    diagnostic_ceiling=Some(256),
    root_ownership=Some(foreign),
  )
  guard opened is Err(CleanupRequired(failure)) else {
    fail("foreign publication root did not preserve its cleanup")
  }
  assert_true(failure.issue() is StateCollision)
  assert_true(failure.lock is None && failure.database is None)
  let root = failure.root.unwrap()
  assert_true(root.private_ownership().unwrap() != foreign)
  assert_true(
    root.inspect_generation(".actql-publication.lock").unwrap() is None,
  )
  assert_true(
    root.inspect_generation(".actql-publication.sqlite3").unwrap() is None,
  )
  failure.retry_cleanup().unwrap()
  assert_true(failure.root is None)
  assert_true(root.private_ownership() is Err(@filesystem.RootOpen(_)))
}

///|
test "Store preparation cleanup keeps original Root and lock while database close is pending" {
  let (library, path) = store_open_custody_fixture("store-open-pending")
  let original = open_store_with_custody(
    library,
    path,
    native_payload_cid("store-open-pending-authority"),
    128L,
    4L,
    4096L,
    diagnostic_ceiling=Some(256),
  ).unwrap()
  original.database.insert("original", "input", b"unchanged").unwrap() |> ignore
  store_open_fail_close(original.database, 1)
  // Inject an unavailable identity observation after a genuine preparation.
  // The production factory and cleanup methods own these same real handles.
  let failure = store_open_failure(
    StateCollision,
    root=Some(original.root),
    lock=original.lock,
    database=Some(original.database),
  )
  assert_true(failure.retry_cleanup() is Err(Database(@sqlite.Physical(_))))
  assert_true(physical_equal(failure.database.unwrap(), original.database))
  assert_true(physical_equal(failure.lock.unwrap(), original.lock.unwrap()))
  assert_true(physical_equal(failure.root.unwrap(), original.root))
  assert_true(failure.issue() is StateCollision)
  failure.retry_cleanup().unwrap()
  assert_true(failure.database is None)
  assert_true(failure.lock is None)
  assert_true(failure.root is None)
  failure.retry_cleanup().unwrap()
  assert_true(failure.issue() is StateCollision)
  let restored = open_store_owned_with_custody(
    StandaloneJournal(library),
    path,
    native_payload_cid("store-open-pending-authority"),
    128L,
    4L,
    4096L,
    true,
    diagnostic_ceiling=Some(256),
  ).unwrap()
  assert_eq(
    restored.database.read("original", "input").unwrap().body,
    b"unchanged",
  )
  restored.database.close_checked().unwrap()
  assert_true(restored.lock.unwrap().close())
  restored.root.close().unwrap()
}

///|
test "existing Store failed-open custody refuses missing schema without repair" {
  let (library, path) = store_open_custody_fixture("store-open-schema")
  let authority = native_payload_cid("store-open-schema-authority")
  let original = open_store_with_custody(
    library,
    path,
    authority,
    128L,
    4L,
    4096L,
    diagnostic_ceiling=Some(256),
  ).unwrap()
  original.database.insert("original", "input", b"original").unwrap() |> ignore
  assert_true(store_open_drop_capacity(original.database))
  original.database.close_checked().unwrap()
  assert_true(original.lock.unwrap().close())
  original.root.close().unwrap()
  let failure = match
    open_store_owned_with_custody(
      StandaloneJournal(library),
      path,
      authority,
      128L,
      4L,
      4096L,
      true,
      diagnostic_ceiling=Some(256),
    ) {
    Err(CleanupRequired(value)) => value
    Err(RefusedBeforeAcquisition(_)) => {
      fail("acquired Store failure lost its original cleanup custody")
      return
    }
    Ok(_) => {
      fail("lost original schema was initialized or repaired")
      return
    }
  }
  assert_true(failure.issue() is Database(@sqlite.DatabaseOpen(_)))
  assert_true(failure.failed_database is Some(_))
  assert_true(failure.lock is Some(_))
  assert_true(failure.root is Some(_))
  failure.retry_cleanup().unwrap()
  failure.retry_cleanup().unwrap()
  assert_true(failure.issue() is Database(@sqlite.DatabaseOpen(_)))
  let inspection = library.open_inspection_database(
    path + "/.actql-publication.sqlite3",
    4096L,
  )
  assert_eq(inspection.read("original", "input").unwrap().body, b"original")
  assert_true(inspection.inspection_status() is Err(@sqlite.DatabaseOpen(_)))
  inspection.close_checked().unwrap()
}

///|
test "Store configuration refusal starts no partial owner and keeps the primary issue" {
  let (library, path) = store_open_custody_fixture("store-open-invalid")
  let failure = match
    open_store_with_custody(
      library,
      path,
      native_payload_cid("store-open-invalid-authority"),
      -1L,
      4L,
      4096L,
      diagnostic_ceiling=Some(256),
    ) {
    Err(RefusedBeforeAcquisition(issue)) => issue
    Err(CleanupRequired(_)) => {
      fail("configuration refusal acquired cleanup responsibility")
      return
    }
    Ok(_) => {
      fail("invalid Store capacity was admitted")
      return
    }
  }
  assert_true(failure is InvalidConfiguration)
  let root = @filesystem.open_root(path).unwrap()
  assert_eq(
    root.inspect_generation(".actql-publication.sqlite3").unwrap(),
    None,
  )
  root.close().unwrap()
}

///|
test "Native Store entrance rejects the wrong results inode before creating its flock" {
  let (_, path) = store_open_custody_fixture("publication-entrance-before-lock")
  let parent = @filesystem.open_private_root(path).unwrap()
  let authority = parent.private_ownership().unwrap()
  let owner = parent.create_directory("original").unwrap()
  ignore(parent.create_directory("results").unwrap())
  let attempt = reserve_native_publication_store_entrance(
    parent,
    authority,
    "results",
    path + "/results",
    owner,
  )
  guard attempt is Err(CleanupRequired(failure)) else {
    fail("the wrong results inode reached the flock acquisition")
  }
  assert_true(failure.issue() is StateCollision)
  assert_true(failure.lock is None && failure.failed_lock is None)
  assert_true(failure.root.unwrap().check_directory_members([]) is Ok(_))
  failure.retry_cleanup().unwrap()
  parent.close().unwrap()
}

///|
test "Native Store entrance rejects a reopened directory with different ownership before writing" {
  let (library, path) = store_open_custody_fixture(
    "publication-entrance-foreign",
  )
  let parent = @filesystem.open_private_root(path).unwrap()
  let authority = parent.private_ownership().unwrap()
  let owner = parent.create_directory("results").unwrap()
  let wrong = parent.create_directory("other").unwrap()
  let store_path = path + "/other"
  // Keep the requested path equal so it cannot hide an ownership mismatch.
  let entrance = reserve_native_publication_store_entrance(
    parent, authority, "results", store_path, owner,
  ).unwrap()
  let opened = open_store_owned_with_custody(
    StandaloneJournal(library),
    store_path,
    native_payload_cid("publication-entrance-foreign"),
    128L,
    4L,
    4096L,
    false,
    root_ownership=Some(wrong),
    entrance=Some(entrance),
  )
  guard opened is Err(CleanupRequired(failure)) else {
    fail("a different directory received the original publication lock")
  }
  assert_true(failure.issue() is StateCollision)
  assert_true(failure.lock is None && failure.database is None)
  let other = failure.root.unwrap()
  assert_true(other.check_directory_members([]) is Ok(_))
  assert_true(entrance.held is Some(_))
  failure.retry_cleanup().unwrap()
  entrance.close().unwrap()
  parent.close().unwrap()
}

///|
test "Native Store entrance hands the same held flock to the Store until close" {
  let (library, path) = store_open_custody_fixture("publication-entrance")
  let parent = @filesystem.open_private_root(path).unwrap()
  let authority = parent.private_ownership().unwrap()
  let owner = parent.create_directory("results").unwrap()
  let store_path = path + "/results"
  let entrance = reserve_native_publication_store_entrance(
    parent, authority, "results", store_path, owner,
  ).unwrap()
  let original = entrance.held.unwrap()
  parent.close().unwrap()
  let competitor = @filesystem.open_root(store_path).unwrap()
  assert_true(
    competitor.acquire_lock(publication_store_lock_name)
    is Err(@filesystem.AdvisoryLockHeld),
  )
  let store = open_store_owned_with_custody(
    StandaloneJournal(library),
    store_path,
    native_payload_cid("publication-entrance"),
    128L,
    4L,
    4096L,
    false,
    root_ownership=Some(owner),
    entrance=Some(entrance),
  ).unwrap()
  assert_true(physical_equal(store.lock.unwrap(), original))
  assert_true(entrance.held is None)
  entrance.close().unwrap()
  assert_true(
    competitor.acquire_lock(publication_store_lock_name)
    is Err(@filesystem.AdvisoryLockHeld),
  )
  assert_true(store.close() is Ok(true))
  let succeeding = competitor
    .acquire_lock_with_custody(publication_store_lock_name)
    .unwrap()
  succeeding.close_checked().unwrap()
  competitor.close().unwrap()
}

///|
test "Native approval returns its exact flock to the continuation without an unlocked interval" {
  let (library, path) = store_open_custody_fixture("approval-writer")
  let parent = @filesystem.open_private_root(path).unwrap()
  let owner = parent.create_directory("results").unwrap()
  let store_path = path + "/results"
  let entrance = reserve_native_publication_store_entrance(
    parent,
    parent.private_ownership().unwrap(),
    "results",
    store_path,
    owner,
  ).unwrap()
  let lock = entrance.held.unwrap()
  parent.close().unwrap()
  let competitor = @filesystem.open_root(store_path).unwrap()
  let open = existing => {
    open_store_owned_with_custody(
      StandaloneJournal(library),
      store_path,
      native_payload_cid("approval-writer"),
      128L,
      4L,
      4096L,
      existing,
      root_ownership=Some(owner),
      entrance=Some(entrance),
    ).unwrap()
  }
  let observation = open(false)
  assert_true(observation.close(return_writer_to=Some(entrance)).unwrap())
  assert_true(physical_equal(entrance.held.unwrap(), lock))
  assert_true(
    competitor.acquire_lock(publication_store_lock_name)
    is Err(@filesystem.AdvisoryLockHeld),
  )
  let resumed = open(true)
  assert_true(physical_equal(resumed.lock.unwrap(), lock))
  assert_true(entrance.held is None)
  assert_true(resumed.close().unwrap())
  competitor
  .acquire_lock(publication_store_lock_name)
  .unwrap()
  .close_checked()
  .unwrap()
  competitor.close().unwrap()
}

///|
test "a publication Store rejects an explicit zero object limit before acquisition" {
  let (library, path) = store_open_custody_fixture(
    "store-open-zero-object-limit",
  )
  let opened = open_store_owned_with_custody(
    StandaloneJournal(library),
    path,
    native_payload_cid("store-open-zero-object-limit"),
    128L,
    0L,
    4096L,
    false,
  )
  assert_true(opened is Err(RefusedBeforeAcquisition(InvalidConfiguration)))
  let root = @filesystem.open_root(path).unwrap()
  assert_true(
    root.inspect_generation(".actql-publication.lock").unwrap() is None,
  )
  assert_true(
    root.inspect_generation(".actql-publication.sqlite3").unwrap() is None,
  )
  root.close().unwrap()
}
