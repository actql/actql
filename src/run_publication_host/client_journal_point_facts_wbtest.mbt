///|
fn accept_point_fact_test_extent(_ : Int64) -> Result[Unit, String] {
  Ok(())
}

///|
test "Journal facts keep only a complete original point or its absence" {
  let database : ClientJournalPhysicalDatabaseIdentity = {
    device: 3UL,
    inode: 5UL,
  }
  let physical = bind_client_journal_physical_connection(database)
  let mark = physical.observe_read_stamp(database, 17U).unwrap()
  let facts = bind_client_journal_fact_generation(physical)
  let initial = facts.admit_read(mark).unwrap()
  let key : ClientJournalPhysicalKey = {
    namespace_name: "cancellations",
    key: "run",
  }
  let absent : Result[ClientJournalPhysicalRow?, String] = Ok(None)
  let fact = retain_client_journal_point_fact(initial, ReadKey(key), absent).unwrap()
  let equivalent = facts.admit_read(mark).unwrap()
  assert_true(
    fact.lookup(equivalent, key, _ => Err("unexpected body extent"))
    is Ok(PointObserved(None)),
  )
  assert_true(
    fact.lookup(
      equivalent,
      { ..key, namespace_name: "adoptions", },
      accept_point_fact_test_extent,
    )
    is Ok(PointUnobserved),
  )
  assert_true(
    retain_client_journal_point_fact(initial, ReadAfter(key), absent) is None,
  )
  assert_true(
    retain_client_journal_point_fact(initial, ReadKey(key), Err("SQLite busy"))
    is None,
  )
  let occupied : ClientJournalPhysicalRow = {
    key: "other-run",
    revision: 0L,
    body: b"body",
  }
  let mismatch : Result[ClientJournalPhysicalRow?, String] = Ok(Some(occupied))
  assert_true(
    retain_client_journal_point_fact(initial, ReadKey(key), mismatch) is None,
  )
  let changed = physical.observe_read_stamp(database, 18U).unwrap()
  assert_true(
    fact.lookup(
      facts.admit_read(changed).unwrap(),
      key,
      accept_point_fact_test_extent,
    )
    is Ok(PointUnobserved),
  )
  // Returning to a raw value observed before cannot revive an earlier fact.
  assert_true(
    fact.lookup(
      facts.admit_read(mark).unwrap(),
      key,
      accept_point_fact_test_extent,
    )
    is Ok(PointUnobserved),
  )
}

///|
test "Journal facts bind known own bytes to the mark inside their write" {
  let database : ClientJournalPhysicalDatabaseIdentity = {
    device: 3UL,
    inode: 5UL,
  }
  let physical = bind_client_journal_physical_connection(database)
  let mark = physical.observe_read_stamp(database, 17U).unwrap()
  let peer = physical.observe_read_stamp(database, 18U).unwrap()
  let facts = bind_client_journal_fact_generation(physical)
  let key : ClientJournalPhysicalKey = { namespace_name: "runs", key: "run", }
  let row : ClientJournalPhysicalRow = {
    key: "run",
    revision: 2L,
    body: b"owner",
  }
  let known : Result[ClientJournalPhysicalRow?, String] = Ok(Some(row))
  let before = facts.admit_read(mark).unwrap()
  let write = facts.begin_write(mark).unwrap()
  let foreign = bind_client_journal_fact_generation(physical)
    .begin_write(mark)
    .unwrap()
  assert_true(
    facts.finish_write(foreign, Commit, TransactionAcknowledged) is None,
  )
  assert_true(facts.admit_read(mark) is None)
  let ack = facts.finish_write(write, Commit, TransactionAcknowledged).unwrap()
  assert_true(
    facts.finish_write(write, Commit, TransactionAcknowledged) is None,
  )
  assert_false(before.same_original_data(ack))
  let saved = retain_client_journal_point_fact(ack, ReadKey(key), known).unwrap()
  guard saved.lookup(
      facts.admit_read(mark).unwrap(),
      key,
      accept_point_fact_test_extent,
    )
    is Ok(PointObserved(Some(observed))) else {
    fail("missing acknowledged own value")
  }
  assert_true(physical_equal(row, observed))
  let current = facts.admit_read(mark).unwrap()
  let mut seen = -1L
  assert_true(
    saved.lookup(current, key, extent => {
      seen = extent
      Err("body exceeds bound")
    })
    is Err("body exceeds bound"),
  )
  assert_eq(seen, 5L)
  assert_true(
    saved.lookup(
      facts.admit_read(peer).unwrap(),
      key,
      accept_point_fact_test_extent,
    )
    is Ok(PointUnobserved),
  )
  assert_true(
    retain_client_journal_point_fact(ack, ReadKey(key), known) is None,
  )
}

///|
test "Journal facts distinguish rollback from lost reply or scope return" {
  let database : ClientJournalPhysicalDatabaseIdentity = {
    device: 3UL,
    inode: 5UL,
  }
  let physical = bind_client_journal_physical_connection(database)
  let mark = physical.observe_read_stamp(database, 17U).unwrap()
  let facts = bind_client_journal_fact_generation(physical)
  let before = facts.admit_read(mark).unwrap()
  let rolled_back = facts.begin_write(mark).unwrap()
  let rollback_ack = client_journal_transaction_disposition(
    Rollback,
    ReturnedSuccess,
    Some(NoActiveTransaction),
  )
  assert_true(facts.finish_write(rolled_back, Rollback, rollback_ack) is None)
  assert_true(before.same_original_data(facts.admit_read(mark).unwrap()))
  facts.invalidate()
  assert_false(before.same_original_data(facts.admit_read(mark).unwrap()))
  let unreturned = facts.begin_write(mark).unwrap()
  let lost = client_journal_transaction_disposition(
    Commit,
    ReturnedFailure(StepConfirmed),
    Some(NoActiveTransaction),
  )
  assert_true(facts.finish_write(unreturned, Commit, lost) is None)
  assert_true(facts.admit_read(mark) is None)
  assert_true(facts.begin_write(mark) is None)
}

///|
test "Journal facts reject a foreign connection even with identical file and mark" {
  let database : ClientJournalPhysicalDatabaseIdentity = {
    device: 3UL,
    inode: 5UL,
  }
  let physical = bind_client_journal_physical_connection(database)
  let mark = physical.observe_read_stamp(database, 17U).unwrap()
  let facts = bind_client_journal_fact_generation(physical)
  let before = facts.admit_read(mark).unwrap()
  let other = bind_client_journal_physical_connection(database)
  assert_true(
    facts.admit_read(other.observe_read_stamp(database, 17U).unwrap()) is None,
  )
  assert_false(before.same_original_data(facts.admit_read(mark).unwrap()))
}

///|
test "Journal facts cannot return bytes after extent admission retires their mark" {
  let database : ClientJournalPhysicalDatabaseIdentity = {
    device: 3UL,
    inode: 5UL,
  }
  let physical = bind_client_journal_physical_connection(database)
  let mark = physical.observe_read_stamp(database, 17U).unwrap()
  let facts = bind_client_journal_fact_generation(physical)
  let current = facts.admit_read(mark).unwrap()
  let key : ClientJournalPhysicalKey = { namespace_name: "runs", key: "run", }
  let row : ClientJournalPhysicalRow = {
    key: "run",
    revision: 0L,
    body: b"same",
  }
  let original : Result[ClientJournalPhysicalRow?, String] = Ok(Some(row))
  let fact = retain_client_journal_point_fact(current, ReadKey(key), original).unwrap()
  let mut seen = -1L
  let check : (Int64) -> Result[Unit, String] = extent => {
    seen = extent
    facts.invalidate()
    Ok(())
  }
  assert_true(fact.lookup(current, key, check) is Ok(PointUnobserved))
  assert_eq(seen, 4L)
}
