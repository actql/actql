///|
// Existing legacy diagnostics construct a fresh generic database, sometimes
// after the epoch row. Install the real constraint in an actual transaction;
// this bounded fixture adapter is not an operational supplier or authority.
fn initialize_native_client_run_journal(
  database : @sqlite.Database,
) -> Result[Unit, NativeClientRunJournalIssue] {
  let owned = match database.transaction_state() {
    Ok(@sqlite.NoActiveSqliteTransaction) => true
    Ok(@sqlite.ActiveSqliteTransaction) => false
    Err(issue) => return Err(Physical(issue))
  }
  if owned {
    match client_journal_transaction_operation(database, JournalBegin, None) {
      Ok(_) => ()
      Err(failure) => return Err(JournalStepFailed(failure, None))
    }
  }
  let schema = if database.uses_pinned_local_journal() {
    // A fixed test Journal gets its catalog when the database is created.
    Ok(())
  } else {
    database.install_client_run_definition_schema(1024L)
  }
  let result : Result[Unit, NativeClientRunJournalIssue] = match schema {
    Err(issue) => Err(Physical(issue))
    Ok(_) => seed_test_journal_counters(database, Run)
  }
  if !owned {
    return result
  }
  match result {
    Ok(_) =>
      match
        client_journal_transaction_operation(database, JournalCommit, None) {
        Ok(_) => Ok(())
        Err(failure) => {
          database.fence_transactions()
          Err(JournalStepFailed(failure, None))
        }
      }
    Err(issue) =>
      match
        client_journal_transaction_operation(database, JournalRollback, None) {
        Ok(_) => Err(issue)
        Err(failure) => {
          database.fence_transactions()
          Err(JournalStepFailed(failure, Some(issue)))
        }
      }
  }
}

///|
fn initialize_test_pinned_journal_catalog(database : @sqlite.Database) -> Unit {
  database.begin_immediate().unwrap()
  database.initialize_local_journal_catalog().unwrap()
  database.commit().unwrap()
}

///|
fn seed_test_journal_counters(
  database : @sqlite.Database,
  group : @host.ClientJournalGenesisCounters,
) -> Result[Unit, NativeClientRunJournalIssue] {
  for mutation in @host.client_journal_genesis_counter_writes(group) {
    match
      database.insert(
        mutation.target.namespace_name,
        mutation.target.key,
        mutation.body,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(Physical(issue))
    }
  }
  Ok(())
}

///|
fn reject_nonempty_test_journal(
  database : @sqlite.Database,
) -> Result[Unit, NativeClientRunJournalIssue] {
  match
    check_native_journal_bootstrap_empty(database, None, canonical_catalog=true) {
    Err(CustodyLost) => Err(CustodyLost)
    Err(Physical(issue)) => Err(Physical(issue))
    _ => Ok(())
  }
}

///|
#cfg(target="native")
fn open_test_backend_journal(name : String) -> (@sqlite.Database, () -> Unit) {
  (epoch_test_database(name), () => ())
}

///|
#cfg(target="js")
extern "js" fn create_test_pinned_journal_directory() -> String =
  #| () => {
  #|   const fs = process.getBuiltinModule('node:fs');
  #|   const path = process.getBuiltinModule('node:path');
  #|   const os = process.getBuiltinModule('node:os');
  #|   const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'actql-client-journal-'));
  #|   fs.writeFileSync(path.join(dir, 'journal.sqlite3'), '', { flag: 'wx', mode: 0o600 });
  #|   return dir;
  #| }

///|
#cfg(target="js")
extern "js" fn remove_test_pinned_journal_directory(path : String) -> Unit =
  #| path => process.getBuiltinModule('node:fs').rmSync(path, { recursive: true })

///|
#cfg(target="native")
fn prepare_test_pinned_journal_path(name : String) -> (String, () -> Unit) {
  let top = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap()
  let root = @filesystem.open_root(top).unwrap()
  let filename = name + ".sqlite3"
  root.create_writer(name + "-stage", 0L).unwrap().seal(filename).unwrap()
  |> ignore
  root.close().unwrap()
  (top + "/" + filename, () => ())
}

///|
#cfg(target="js")
fn prepare_test_pinned_journal_path(_name : String) -> (String, () -> Unit) {
  let dir = create_test_pinned_journal_directory()
  (dir + "/journal.sqlite3", () => remove_test_pinned_journal_directory(dir))
}

///|
#cfg(target="js")
fn open_test_backend_journal(name : String) -> (@sqlite.Database, () -> Unit) {
  open_test_pinned_journal(name)
}

///|
fn open_test_pinned_journal(name : String) -> (@sqlite.Database, () -> Unit) {
  let (path, cleanup) = prepare_test_pinned_journal_path(name)
  match @local_journal.open_host_journal(path, true, 65536L) {
    Ok(database) => {
      initialize_test_pinned_journal_catalog(database)
      (
        database,
        () => {
          database.close_checked() |> ignore
          cleanup()
        },
      )
    }
    Err(_) => {
      cleanup()
      abort("open test pinned Journal")
    }
  }
}

///|
test "a preparation continuation borrows the same fixed Journal only after idle Store return" {
  let (database, cleanup) = open_test_pinned_journal("preparation-continuation")
  defer cleanup()
  let operation = () => {
    database
    .managed_store_operation({
      route: _ => 0,
      read_current: () => true,
      pending: () => false,
      cleanup_only: () => false,
      prepare_publication: (_, _, _, _) => 0,
      prepare_delivery: _ => 0,
      prepare_workspace: (_, _, _, _) => 0,
    })
    .unwrap()
  }
  let observation = operation()
  let continuation = operation()
  database.bind_original_store_operation(observation).unwrap()
  assert_true(database.return_borrowed_store_operation(continuation) is Err(_))
  database.begin_deferred().unwrap()
  assert_true(database.return_borrowed_store_operation(observation) is Err(_))
  assert_true(database.matches_original_store_operation(observation))
  database.rollback().unwrap()
  database.return_borrowed_store_operation(observation).unwrap()
  observation.close_checked().unwrap()
  database.bind_original_store_operation(continuation).unwrap()
  database.fence_transactions()
  assert_true(database.return_borrowed_store_operation(continuation) is Err(_))
  assert_true(database.matches_original_store_operation(continuation))
  continuation.close_checked().unwrap()
  database.return_pinned_store_operation(continuation).unwrap()
}
