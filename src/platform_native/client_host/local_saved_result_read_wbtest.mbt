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
}

///|
test "saved Result START refuses a missing required clock without staging a write" {
  let clock = "sha256:" + "1".repeat(64)
  let reads = Ref(0)
  let read = (target : @host.ClientJournalPhysicalBodyTarget) => {
    reads.val += 1
    if target.key.namespace_name == "trusted_clock" && target.key.key == clock {
      Ok(None)
    } else {
      Err(@publication_store.StateCollision)
    }
  }
  assert_true(
    prepare_native_saved_result_clock(
      clock,
      "2026-12-06T01:00:00.000Z",
      read,
      require_existing=true,
    )
    is Err(@publication_store.ClockRegression),
  )
  assert_eq(reads.val, 1)
}
