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
test "a returned successor observation permits a fresh stamp for only the original Write" {
  let database : ClientJournalPhysicalDatabaseIdentity = {
    device: 3UL,
    inode: 5UL,
  }
  let physical = bind_client_journal_physical_connection(database)
  let mark = physical.observe_read_stamp(database, 17U).unwrap()
  let facts = bind_client_journal_fact_generation(physical)
  let before = facts.admit_read(mark).unwrap()
  let write = facts.begin_write(mark).unwrap()
  let foreign = bind_client_journal_fact_generation(physical)
    .begin_write(mark)
    .unwrap()
  facts.finish_observed_write(foreign)
  assert_true(facts.admit_read(mark) is None)
  facts.finish_observed_write(write)
  let current = facts.admit_read(mark).unwrap()
  assert_false(current.same_original_data(before))
  facts.finish_observed_write(write)
  assert_true(current.same_original_data(facts.admit_read(mark).unwrap()))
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

///|
test "installed Journal facts follow the same physical identity and returned generation" {
  let originals = fn() {
    select_client_local_journal_installation(
      local_scope_test_account(),
      initialization_fixture_account(),
      b"{\"files\":[],\"managed_root\":null,\"version\":\"actql-native-local-configuration-selection/0.1\"}",
      initialization_fixture_physical(),
      initialization_fixture_body(),
    ).unwrap()
  }
  let installation = originals()
  let foreign = originals()
  let database : ClientJournalPhysicalDatabaseIdentity = {
    device: 3UL,
    inode: 5UL,
  }
  let physical = bind_client_journal_physical_connection(database)
  let facts = bind_client_journal_fact_generation(physical)
  let first = physical.observe_read_stamp(database, 17U).unwrap()
  let stamp = facts.admit_read(first).unwrap()
  assert_false(stamp.installation_rows_current(installation))
  assert_true(stamp.retain_installation_rows_after_return(installation))
  let same = facts.admit_read(first).unwrap()
  assert_true(same.installation_rows_current(installation))
  assert_false(same.installation_rows_current(foreign))
  let changed = facts
    .admit_read(physical.observe_read_stamp(database, 18U).unwrap())
    .unwrap()
  assert_false(changed.installation_rows_current(installation))
  assert_false(same.retain_installation_rows_after_return(installation))
  assert_true(changed.retain_installation_rows_after_return(installation))
  facts.invalidate()
  assert_false(changed.installation_rows_current(installation))
  let returned = facts.admit_read(first).unwrap()
  assert_true(returned.retain_installation_rows_after_return(installation))
  let written = facts.begin_write(first).unwrap()
  let committed = facts
    .finish_write(written, Commit, TransactionAcknowledged)
    .unwrap()
  assert_false(committed.installation_rows_current(installation))
  let other = bind_client_journal_physical_connection(database)
  assert_true(
    facts.admit_read(other.observe_read_stamp(database, 17U).unwrap()) is None,
  )
  assert_false(committed.retain_installation_rows_after_return(installation))
}

///|
test "installation rows follow the original guest Reader and its actual return" {
  let select = () => {
    select_client_local_journal_installation(
      local_scope_test_account(),
      initialization_fixture_account(),
      b"{\"files\":[],\"managed_root\":null,\"version\":\"actql-native-local-configuration-selection/0.1\"}",
      initialization_fixture_physical(),
      initialization_fixture_body(),
    ).unwrap()
  }
  let installation = select()
  let foreign = select()
  let database : ClientJournalPhysicalDatabaseIdentity = {
    device: 3UL,
    inode: 5UL,
  }
  let connection = bind_client_journal_physical_connection(database)
  let generation = bind_client_journal_fact_generation(connection)
  let physical = connection.observe_read_stamp(database, 17U).unwrap()
  let stamp = generation.admit_read(physical).unwrap()
  let mut calls = 0
  let observe = () => {
    calls += 1
    Ok(())
  }
  let refused = () => {
    calls += 1
    Err("inventory")
  }
  assert_eq(
    stamp.observe_installation_rows_in_read(
      installation, 1L, 0L, observe, "scope",
    ),
    Ok(()),
  )
  assert_eq(
    stamp.observe_installation_rows_in_read(
      installation, 1L, 0L, refused, "scope",
    ),
    Ok(()),
  )
  assert_eq(
    stamp.observe_installation_rows_in_read(foreign, 1L, 0L, refused, "scope"),
    Err("inventory"),
  )
  assert_eq(
    stamp.observe_installation_rows_in_read(
      installation, 2L, 1L, refused, "scope",
    ),
    Ok(()),
  )
  assert_eq(
    stamp.observe_installation_rows_in_read(
      installation, 3L, 0L, refused, "scope",
    ),
    Err("inventory"),
  )
  assert_eq(
    stamp.observe_installation_rows_in_read(
      installation, 3L, 3L, observe, "scope",
    ),
    Err("scope"),
  )
  assert_eq(calls, 3)
  let changed = generation
    .admit_read(connection.observe_read_stamp(database, 18U).unwrap())
    .unwrap()
  assert_eq(
    changed.observe_installation_rows_in_read(
      installation, 4L, 2L, refused, "scope",
    ),
    Err("inventory"),
  )
  assert_eq(
    stamp.observe_installation_rows_in_read(
      installation, 4L, 2L, observe, "scope",
    ),
    Err("scope"),
  )
  assert_eq(calls, 4)

  // Installation-only proof cannot cover the physical epoch point. The same
  // Read can acquire it, and the next Read needs that exact successful return.
  assert_eq(
    changed.observe_installation_rows_in_read(
      installation, 5L, 2L, observe, "scope",
    ),
    Ok(()),
  )
  assert_eq(
    changed.observe_installation_rows_in_read(
      installation,
      6L,
      5L,
      refused,
      "scope",
      epoch_pinned=true,
    ),
    Err("inventory"),
  )
  assert_eq(
    changed.observe_installation_rows_in_read(
      installation,
      6L,
      5L,
      observe,
      "scope",
      epoch_pinned=true,
    ),
    Ok(()),
  )
  assert_eq(
    changed.observe_installation_rows_in_read(
      installation,
      7L,
      6L,
      refused,
      "scope",
      epoch_pinned=true,
    ),
    Ok(()),
  )
  assert_eq(
    changed.observe_installation_rows_in_read(
      installation,
      8L,
      0L,
      refused,
      "scope",
      epoch_pinned=true,
    ),
    Err("inventory"),
  )
  assert_eq(calls, 8)
}

///|
test "Read points follow the returned scope and invalidate per database" {
  let journal_file : ClientJournalPhysicalDatabaseIdentity = {
    device: 3UL,
    inode: 5UL,
  }
  let publication_file : ClientJournalPhysicalDatabaseIdentity = {
    device: 3UL,
    inode: 6UL,
  }
  let journal = bind_client_journal_physical_connection(journal_file)
  let publication = bind_client_journal_physical_connection(publication_file)
  let journal_generation = bind_client_journal_fact_generation(journal)
  let publication_generation = bind_client_journal_fact_generation(publication)
  let journal_mark = journal.observe_read_stamp(journal_file, 7U).unwrap()
  let publication_mark = publication
    .observe_read_stamp(publication_file, 7U)
    .unwrap()
  let journal_stamp = journal_generation.admit_read(journal_mark).unwrap()
  let publication_stamp = publication_generation
    .admit_read(publication_mark)
    .unwrap()
  let key : ClientJournalPhysicalKey = { namespace_name: "data", key: "row", }
  let row : ClientJournalPhysicalRow = { key: "row", revision: 0L, body: b"x", }
  let observed : Result[ClientJournalPhysicalRow?, String] = Ok(Some(row))
  let run = retain_client_journal_read_point(
    journal_stamp,
    11L,
    ReadKey(key),
    observed,
  ).unwrap()
  let index = retain_client_journal_read_point(
    publication_stamp,
    12L,
    ReadKey(key),
    observed,
  ).unwrap()
  let extent = accept_point_fact_test_extent
  assert_true(
    run.lookup(journal_stamp, 11L, 0L, key, extent) is Ok(PointObserved(_)),
  )
  assert_true(
    run.lookup(journal_stamp, 13L, 11L, key, extent) is Ok(PointObserved(_)),
  )
  assert_true(
    run.lookup(journal_stamp, 13L, 0L, key, extent) is Ok(PointUnobserved),
  )
  assert_true(
    run.lookup(journal_stamp, 13L, 12L, key, extent) is Ok(PointUnobserved),
  )
  assert_true(
    index.lookup(journal_stamp, 14L, 12L, key, extent) is Ok(PointUnobserved),
  )
  let changed = journal.observe_read_stamp(journal_file, 8U).unwrap()
  let after = journal_generation.admit_read(changed).unwrap()
  assert_true(run.lookup(after, 13L, 11L, key, extent) is Ok(PointUnobserved))
  assert_true(
    index.lookup(publication_stamp, 14L, 12L, key, extent)
    is Ok(PointObserved(_)),
  )
  let reopened = bind_client_journal_physical_connection(publication_file)
  let reopened_mark = reopened.observe_read_stamp(publication_file, 7U).unwrap()
  let reopened_stamp = bind_client_journal_fact_generation(reopened)
    .admit_read(reopened_mark)
    .unwrap()
  assert_true(
    index.lookup(reopened_stamp, 14L, 12L, key, extent) is Ok(PointUnobserved),
  )
  let committed = publication_generation.begin_write(publication_mark).unwrap()
  let ack = publication_generation
    .finish_write(committed, Commit, TransactionAcknowledged)
    .unwrap()
  assert_true(index.lookup(ack, 14L, 12L, key, extent) is Ok(PointUnobserved))
  assert_true(run.lookup(after, 13L, 11L, key, extent) is Ok(PointUnobserved))
  let write = publication_generation.begin_write(publication_mark).unwrap()
  let unknown = client_journal_transaction_disposition(
    Commit,
    ReturnedFailure(StepConfirmed),
    Some(NoActiveTransaction),
  )
  assert_true(
    publication_generation.finish_write(write, Commit, unknown) is None,
  )
  assert_true(
    index.lookup(publication_stamp, 14L, 12L, key, extent)
    is Ok(PointUnobserved),
  )
  assert_true(publication_generation.admit_read(publication_mark) is None)
  let fresh_run = retain_client_journal_read_point(
    after,
    13L,
    ReadKey(key),
    observed,
  ).unwrap()
  assert_true(
    fresh_run.lookup(after, 15L, 13L, key, extent) is Ok(PointObserved(_)),
  )
}

///|
test "Read points survive intervening confirmed reads of the same data" {
  let file : ClientJournalPhysicalDatabaseIdentity = {
    device: 7UL,
    inode: 9UL,
  }
  let connection = bind_client_journal_physical_connection(file)
  let owner = bind_client_journal_fact_generation(connection)
  let physical = connection.observe_read_stamp(file, 4U).unwrap()
  let stamp = owner.admit_read_with_return(physical, 3L, 0L).unwrap()
  let key : ClientJournalPhysicalKey = { namespace_name: "data", key: "row", }
  let row : ClientJournalPhysicalRow = { key: "row", revision: 0L, body: b"x", }
  let observed : Result[ClientJournalPhysicalRow?, String] = Ok(Some(row))
  let point = retain_client_journal_read_point(
    stamp,
    3L,
    ReadKey(key),
    observed,
  ).unwrap()
  ignore(owner.admit_read_with_return(physical, 7L, 3L).unwrap())
  let later = owner.admit_read_with_return(physical, 9L, 7L).unwrap()
  let extent = accept_point_fact_test_extent
  assert_true(point.lookup(later, 9L, 7L, key, extent) is Ok(PointObserved(_)))
  assert_true(point.lookup(later, 10L, 8L, key, extent) is Ok(PointUnobserved))
  let unreturned = owner.admit_read_with_return(physical, 10L, 0L).unwrap()
  assert_true(
    point.lookup(unreturned, 10L, 0L, key, extent) is Ok(PointUnobserved),
  )
  let subsequent = owner.admit_read_with_return(physical, 11L, 10L).unwrap()
  assert_true(
    point.lookup(subsequent, 11L, 10L, key, extent) is Ok(PointUnobserved),
  )
  let peer = connection.observe_read_stamp(file, 5U).unwrap()
  let peer_stamp = owner.admit_read_with_return(peer, 12L, 11L).unwrap()
  assert_true(
    point.lookup(peer_stamp, 12L, 11L, key, extent) is Ok(PointUnobserved),
  )
  assert_true(owner.admit_read_with_return(peer, 12L, 10L) is None)
}

///|
test "retained selections belong to their original mark" {
  let database : ClientJournalPhysicalDatabaseIdentity = {
    device: 3UL,
    inode: 5UL,
  }
  let physical = bind_client_journal_physical_connection(database)
  let facts = bind_client_journal_fact_generation(physical)
  let mark = physical.observe_read_stamp(database, 17U).unwrap()
  let before = facts.admit_read(mark).unwrap()
  let retained = retain_client_journal_selection("result", before, "value")
  assert_eq(retained.read("result", before), Some("value"))
  assert_eq(retained.read("other", before), None)
  let same_raw = bind_client_journal_fact_generation(physical)
    .admit_read(mark)
    .unwrap()
  assert_eq(retained.read("result", same_raw), None)

  let write = facts.begin_write(mark).unwrap()
  let after = facts
    .finish_write(write, Commit, TransactionAcknowledged)
    .unwrap()
  assert_false(retained.is_current())
  assert_eq(retained.read("result", after), None)
}

///|
test "point selection checks retained rows and absences on every return" {
  let points = new_client_journal_point_selection()
  let present = { namespace_name: "runs", key: "run", }
  let absent = { namespace_name: "runs", key: "unpublished", }
  let original = { key: "run", revision: 2L, body: b"original", }
  points.retain(present, Some(original))
  points.retain(absent, None)
  let mut matches = 0
  assert_true(
    points.matches((key, row) => {
      matches += 1
      match row {
        Some(row) =>
          key == present && row.revision == 2L && row.body == b"original"
        None => key == absent
      }
    }),
  )
  assert_eq(matches, 2)
  // A same-connection write does not need to change SQLite's physical mark.
  assert_false(points.matches((key, _) => key != absent))
}
