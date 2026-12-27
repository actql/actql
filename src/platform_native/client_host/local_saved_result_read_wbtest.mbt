///|
test "saved Result description refuses a changed head or named record before using its Manifest grant" {
  let head : @host.ClientJournalPhysicalExactRow = {
    namespace_name: @publication.PUBLICATION_STORE_INDEX_NAMESPACE,
    row: { key: "original-head", revision: 0L, body: b"publication-a", },
  }
  let record : @host.ClientJournalPhysicalExactRow = {
    namespace_name: @publication.COMMITTED_RESULT_RECORD_NAMESPACE,
    row: { key: "original-result", revision: 0L, body: b"selected-a", },
  }
  let clock = prepare_native_saved_result_clock(
    "sha256:" + "6".repeat(64),
    "2026-12-06T01:00:00.001Z",
    _ => Ok(None),
  ).unwrap()
  let grant = @host.prepare_client_manifest_read_use(
    "manifest_read_grant",
    "sha256:" + "7".repeat(64),
    "{}",
    "same-description",
    1L,
    _ => true,
  ).unwrap()
  let plan = prepare_saved_result_description_write_plan(
    clock,
    [head, record],
    grant,
    _ => Ok(None),
    _ => false,
  ).unwrap()
  let rows = [head, record]
  let writes : Array[String] = []
  fn stage() -> Result[Unit, NativeClientRunJournalIssue] {
    plan.stage(
      guards => {
        if guards.length() == rows.length() &&
          guards.all(expected => {
            rows.any(row => {
              row.namespace_name == expected.namespace_name &&
              row.row.key == expected.row.key &&
              row.row.revision == expected.row.revision &&
              row.row.body == expected.row.body
            })
          }) {
          Ok(())
        } else {
          Err(CustodyLost)
        }
      },
      _ => Err(CustodyLost),
      mutation => {
        writes.push(mutation.target.namespace_name)
        Ok(true)
      },
      _ => Ok(false),
      CustodyLost,
    )
  }
  for index, original in [head, record] {
    rows[index] = { ..original, row: { ..original.row, revision: 1L, }, }
    assert_true(stage() is Err(CustodyLost))
    assert_true(writes.is_empty())
    let body = if index == 0 { b"publication-b" } else { b"selected-b" }
    rows[index] = { ..original, row: { ..original.row, body, }, }
    assert_true(stage() is Err(CustodyLost))
    assert_true(writes.is_empty())
    rows[index] = original
  }
  stage().unwrap()
  assert_eq(writes, [
    "trusted_clock", "publication_contract", "manifest_read_grant_use",
  ])
}

///|
test "saved Result START guards the single borrowed clock row" {
  let key = "sha256:" + "1".repeat(64)
  let prior : @host.ClientJournalPhysicalRow = {
    key,
    revision: 2L,
    body: b"2026-12-06T01:00:00.000Z",
  }
  let reads = Ref(0)
  let read = (target : @host.ClientJournalPhysicalBodyTarget) => {
    reads.val += 1
    if target.key.key == key && target.key.namespace_name == "trusted_clock" {
      Ok(Some(prior))
    } else {
      Err(@publication_store.StateCollision)
    }
  }
  let next = prepare_native_saved_result_clock(
    key, "2026-12-06T01:00:00.001Z", read,
  ).unwrap()
  assert_eq(reads.val, 1)
  assert_eq(next.guards.length(), 1)
  assert_eq(next.guards[0].row.body, prior.body)
  assert_eq(next.guards[0].row.revision, 2L)
  assert_eq(next.mutations.length(), 1)
  assert_true(next.mutations[0].expected_revision is Some(2L))
  let publication : @host.ClientJournalPhysicalExactRow = {
    namespace_name: @publication.PUBLICATION_STORE_INDEX_NAMESPACE,
    row: { key: "publication", revision: 0L, body: b"original index", },
  }
  let evidence : @host.ClientJournalPhysicalMutation = {
    target: {
      namespace_name: @publication.PUBLICATION_STORE_READ_EVIDENCE_NAMESPACE,
      key: "original attempt",
    },
    expected_revision: None,
    body: b"original read evidence",
  }
  let confirm = () => ()
  let (start, start_confirmation) = plan_native_saved_result_write_clock(
    { guards: [publication], mutations: [evidence], exact_replacement: None, },
    Some((next, confirm)),
  )
  assert_eq(start.guards.map(row => row.namespace_name), [
    publication.namespace_name,
    "trusted_clock",
  ])
  assert_eq(start.mutations.length(), 2)
  assert_true(start.mutations[0].target == next.mutations[0].target)
  assert_true(start.mutations[1].target == evidence.target)
  assert_eq(start.mutations.map(mutation => mutation.body), [
    b"2026-12-06T01:00:00.001Z",
    evidence.body,
  ])
  assert_true(start_confirmation is Some(_))
  let terminal : @host.ClientJournalPhysicalWritePlan = {
    guards: [],
    mutations: [
      {
        target: {
          namespace_name: "delivery_record_head",
          key: "original attempt",
        },
        expected_revision: Some(0L),
        body: b"terminal record",
      },
    ],
    exact_replacement: None,
  }
  let (settled, terminal_confirmation) = plan_native_saved_result_write_clock(
    terminal,
    Some((next, confirm)),
  )
  assert_eq(settled.guards.length(), 0)
  assert_eq(settled.mutations.length(), 1)
  assert_true(settled.mutations[0].target == terminal.mutations[0].target)
  assert_true(terminal_confirmation is None)
  assert_eq(reads.val, 1)
  let same = prepare_native_saved_result_clock(
    key, "2026-12-06T01:00:00.000Z", read,
  ).unwrap()
  assert_eq(same.guards.length(), 1)
  assert_eq(same.mutations.length(), 0)
  assert_true(
    prepare_native_saved_result_clock(key, "2026-12-06T00:59:59.999Z", read)
    is Err(@publication_store.ClockRegression),
  )
  assert_eq(reads.val, 3)
  let recorded = next.mutations[0]
  let newer = prepare_native_saved_result_clock(
    key,
    "2026-12-06T01:00:00.002Z",
    target => {
      reads.val += 1
      guard target.key == recorded.target else {
        return Err(@publication_store.StateCollision)
      }
      Ok(
        Some({
          key,
          revision: recorded.successor_revision(),
          body: recorded.body,
        }),
      )
    },
  ).unwrap()
  assert_eq(reads.val, 4)
  assert_eq(newer.guards[0].row.revision, 3L)
  assert_eq(newer.guards[0].row.body, recorded.body)
  assert_eq(newer.mutations[0].expected_revision, Some(3L))

  let clock_point = recorded.target
  let clock_row = Ref(prior)
  let staged : Array[(String, String)] = []
  fn stage(plan : @host.ClientJournalPhysicalWritePlan) {
    fn matches(exact : @host.ClientJournalPhysicalExactRow) {
      if exact.namespace_name == clock_point.namespace_name {
        (exact.row.key, exact.row.revision, exact.row.body) ==
        (clock_row.val.key, clock_row.val.revision, clock_row.val.body)
      } else {
        (
          exact.namespace_name,
          exact.row.key,
          exact.row.revision,
          exact.row.body,
        ) ==
        (
          publication.namespace_name,
          publication.row.key,
          publication.row.revision,
          publication.row.body,
        )
      }
    }
    plan.stage(
      guards => {
        if guards.iter().all(matches) {
          Ok(())
        } else {
          Err("changed original")
        }
      },
      _ => abort("The clock plan must not replace an exact row"),
      change => {
        if change.target == clock_point {
          guard change.expected_revision == Some(clock_row.val.revision) else {
            return Ok(false)
          }
          clock_row.val = {
            key,
            revision: change.successor_revision(),
            body: change.body,
          }
        }
        staged.push((change.target.namespace_name, change.target.key))
        Ok(true)
      },
      exact => Ok(matches(exact)),
      "changed original",
    )
  }
  let later_first = prepare_native_saved_result_clock(
    key, "2026-12-06T01:00:00.002Z", read,
  ).unwrap()
  assert_eq(stage(later_first), Ok(()))
  assert_true(stage(start) is Err("changed original"))
  assert_eq(staged, [(clock_point.namespace_name, key)])
  assert_eq(clock_row.val.revision, 3L)
  assert_eq(clock_row.val.body, b"2026-12-06T01:00:00.002Z")

  clock_row.val = prior
  staged.clear()
  assert_eq(stage(start), Ok(()))
  assert_eq(stage(newer), Ok(()))
  assert_eq(stage(settled), Ok(()))
  assert_eq(staged, [
    (clock_point.namespace_name, key),
    (evidence.target.namespace_name, evidence.target.key),
    (clock_point.namespace_name, key),
    (
      terminal.mutations[0].target.namespace_name,
      terminal.mutations[0].target.key,
    ),
  ])
  assert_eq(clock_row.val.revision, 4L)
  assert_eq(clock_row.val.body, b"2026-12-06T01:00:00.002Z")
}

///|
test "saved Result START refuses a missing or rolled-back confirmed clock" {
  let clock = "sha256:" + "1".repeat(64)
  let owner = @host.ClientPublicationClockConfirmation::new()
  owner.confirm(clock, "2026-12-06T01:00:00.000Z")
  let earlier : @host.ClientJournalPhysicalRow = {
    key: clock,
    revision: 2L,
    body: b"2026-12-06T00:59:59.999Z",
  }
  let reads = Ref(0)
  for prior in [None, Some(earlier)] {
    let read = (target : @host.ClientJournalPhysicalBodyTarget) => {
      reads.val += 1
      if target.key.namespace_name == "trusted_clock" && target.key.key == clock {
        Ok(prior)
      } else {
        Err(@publication_store.StateCollision)
      }
    }
    assert_true(
      prepare_native_saved_result_clock(
        clock,
        "2026-12-06T01:00:00.001Z",
        read,
        clock_owner=Some(owner),
      )
      is Err(@publication_store.ClockRegression),
    )
  }
  assert_eq(reads.val, 2)
}

///|
#cfg(target="native")
test "Result description keeps one clock revision and manifest use across commit reply loss" {
  let clock_key = "sha256:" + "6".repeat(64)
  let grant_cid = "sha256:" + "7".repeat(64)
  let before = b"2026-12-06T01:00:00.000Z"
  let at = "2026-12-06T01:00:00.001Z"
  let grant = @host.prepare_client_manifest_read_use(
    "manifest_read_grant",
    grant_cid,
    "{}",
    "same-description",
    1L,
    _ => true,
  ).unwrap()
  let write = (database : @sqlite.Database) => {
    let observe = (target : @host.ClientJournalPhysicalReadTarget) => {
      let observed = match target {
        @host.ReadKey(key) =>
          database
          .read_header(key.namespace_name, key.key)
          .map(header => (key.key, header))
        @host.ReadAfter(key) =>
          database.observe_scan_body_extent(key.namespace_name, key.key)
      }
      match observed {
        Ok((key, header)) =>
          Ok(
            Some(@host.ClientJournalPhysicalHeader::{
              key,
              revision: header.revision,
              body_bytes: header.body_bytes,
            }),
          )
        Err(@sqlite.NotFound) => Ok(None)
        Err(issue) => Err(issue)
      }
    }
    let match_row = (exact : @host.ClientJournalPhysicalExactRow) => {
      database.read(exact.namespace_name, exact.row.key) is Ok(row) &&
      row.revision == exact.row.revision &&
      row.body == exact.row.body
    }
    let clock = prepare_native_saved_result_clock(clock_key, at, target => {
      database
      .read(target.key.namespace_name, target.key.key)
      .map(value => {
        Some(@host.ClientJournalPhysicalRow::{
          key: target.key.key,
          revision: value.revision,
          body: value.body,
        })
      })
      .map_err(issue => @publication_store.Database(issue))
    }).unwrap()
    let plan = prepare_saved_result_description_write_plan(
      clock,
      [],
      grant,
      observe,
      exact => exact.iter().all(match_row),
    ).unwrap()
    let journal = open_native_client_run_journal(database, 8).unwrap()
    journal
    .transaction_with_reads(
      () => {
        plan.stage(
          guards => {
            if guards.iter().all(match_row) {
              Ok(())
            } else {
              Err(CustodyLost)
            }
          },
          _ => Err(CustodyLost),
          change => {
            let { namespace_name, key, } = change.target
            let saved = match change.expected_revision {
              None => database.insert(namespace_name, key, change.body)
              Some(revision) =>
                database.compare_exchange(
                  namespace_name,
                  key,
                  revision,
                  change.body,
                )
            }
            saved.map(_ => true).map_err(issue => Physical(issue))
          },
          exact => Ok(match_row(exact)),
          CustodyLost,
        )
      },
      reads=Some(standalone_journal_access(database).reads),
    )
    .map(_ => plan.mutations.length())
  }
  for committed in [false, true] {
    let name = "description-clock-and-use-" + committed.to_string()
    let database = epoch_test_database(name)
    initialize_native_client_run_journal(database).unwrap()
    assert_eq(database.insert("trusted_clock", clock_key, before).unwrap(), 0L)
    if committed {
      client_test_fail_commit_reply(database, 1)
    } else {
      client_test_fail_commit(database, 1)
    }
    assert_true(
      write(database) is Err(JournalStepFailed(step, None)) &&
      journal_test_original_commit_failure(step, committed),
    )
    if !committed {
      database.rollback().unwrap()
    }
    database.close_checked().unwrap()

    let reopened = epoch_test_database(name)
    defer reopened.close_checked().unwrap()
    let uses = "manifest_read_grant_use"
    let original_clock = reopened.read("trusted_clock", clock_key).unwrap()
    assert_eq(original_clock.revision, if committed { 1L } else { 0L })
    assert_eq(
      original_clock.body,
      if committed {
        @utf8.encode(at)
      } else {
        before
      },
    )
    assert_eq(reopened.scan_after(uses, "") is Ok(_), committed)
    assert_eq(
      reopened.read("publication_contract", grant_cid) is Ok(_),
      committed,
    )
    assert_eq(write(reopened).unwrap(), if committed { 0 } else { 3 })

    let saved_clock = reopened.read("trusted_clock", clock_key).unwrap()
    assert_eq((saved_clock.revision, saved_clock.body), (1L, @utf8.encode(at)))
    let saved_use = reopened.scan_after(uses, "").unwrap()
    assert_true(
      reopened.scan_after(uses, saved_use.key) is Err(@sqlite.NotFound),
    )
    assert_eq(saved_use.revision, 0L)
    assert_eq(write(reopened).unwrap(), 0)
    let repeated_clock = reopened.read("trusted_clock", clock_key).unwrap()
    let repeated_use = reopened.scan_after(uses, "").unwrap()
    assert_eq(
      (repeated_clock.revision, repeated_clock.body),
      (saved_clock.revision, saved_clock.body),
    )
    assert_eq(
      (repeated_use.key, repeated_use.revision, repeated_use.body),
      (saved_use.key, saved_use.revision, saved_use.body),
    )
  }
}
