///|
// Damage the installed SQLite file through a second connection. Keep the
// resulting bytes private while checking that a refused open never repairs it.
#cfg(target="js")
extern "js" fn damage_issued_epoch_store(path : String, loss : String) -> Unit =
  #| (path, loss) => {
  #|   const { DatabaseSync } = process.getBuiltinModule('node:sqlite');
  #|   const db = new DatabaseSync(path);
  #|   try {
  #|     if (loss === 'schema') {
  #|       db.exec('DROP INDEX actql_client_run_definition_unique');
  #|     } else {
  #|       const change = loss === 'authority'
  #|         ? 'DELETE FROM actql_records'
  #|         : "UPDATE actql_records SET body = X'00'";
  #|       const result = db.prepare(change + " WHERE namespace = 'client_submission_epoch' AND record_key = 'authority'").run();
  #|       if (result.changes !== 1) throw new Error('expected one original epoch authority');
  #|     }
  #|   } finally { db.close(); }
  #| }

///|
// SQLite checkpoints on the last close. Compare the closed file immediately
// before and after the attempted recovery, including its physical identity.
#cfg(target="js")
extern "js" fn hold_closed_epoch_store(path : String) -> () -> Bool =
  #| path => {
  #|   const fs = process.getBuiltinModule('node:fs');
  #|   const original = fs.readFileSync(path);
  #|   const { dev, ino } = fs.statSync(path, { bigint: true });
  #|   return () => {
  #|     const after = fs.statSync(path, { bigint: true });
  #|     return dev === after.dev && ino === after.ino && original.equals(fs.readFileSync(path));
  #|   };
  #| }

///|
#cfg(target="js")
test "An adopted SDK refuses missing epoch custody, a damaged key and a missing Run index without repair" {
  let (parent, _, _) = product_staging_test_roots()
  let filesystem = @node_filesystem.node_local_filesystem()
  for loss in ["authority", "key", "schema"] {
    let path = parent + "/sdk-installation-" + loss
    let opens : Array[Bool] = []
    let open_journal = (filename, fresh, limit) => {
      opens.push(fresh)
      @local_journal.open_host_journal(filename, fresh, limit)
    }
    exercise_initial_recovery_open(path, parent, filesystem, open_journal, (
      result,
      journal,
      _,
      _,
    ) => assert_true(result is Ok(None) && journal is Some(_)))
    let filename = path +
      "/" +
      @host.client_local_journal_state_directory() +
      "/" +
      @host.client_local_journal_database_filename()
    let db = @local_journal.open_host_journal(filename, false, 65536L).unwrap()
    let authority = open_native_client_epoch_authority(
      db,
      epoch_test_crypto(),
      100.0,
    ).unwrap()
    let scope = "sha256:" + "a".repeat(64)
    let epoch = authority.issue_epoch(scope, true, 1000.0).unwrap()
    damage_issued_epoch_store(filename, loss)
    if loss == "authority" {
      assert_true(
        authority.verify_epoch_with_operations(
          epoch,
          scope,
          true,
          1001.0,
          operations=standalone_journal_access(db),
        )
        is Err(CustodyLost),
      )
    }
    db.close_checked().unwrap()
    let unchanged = hold_closed_epoch_store(filename)
    exercise_initial_recovery_open(path, parent, filesystem, open_journal, (
      result,
      journal,
      close,
      active,
    ) => {
      assert_true(journal is None)
      if loss == "schema" {
        assert_true(
          result
          is Err(
            AdoptedSdkObservation(
              Physical(
                @sqlite.Physical("Local Journal SQLite profile unavailable"),
              ),
            ),
          ),
        )
      } else {
        assert_true(
          result
          is Err(
            AdoptedSdkJournal(
              AdoptionJournal(
                JournalAdoption(DatabasePending(_, Epoch(CustodyLost))),
              ),
            ),
          ),
        )
      }
      close().unwrap()
      assert_false(active())
    })
    assert_eq(opens, [true, false])
    assert_true(unchanged())
  }
}
