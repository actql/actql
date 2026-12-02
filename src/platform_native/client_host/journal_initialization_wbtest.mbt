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
  let result : Result[Unit, NativeClientRunJournalIssue] = match
    database.install_client_run_definition_schema(1024L) {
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
