///|
fn sdk_deletion_fence_fixture() -> LocalSDKDeliveryDeletionFence {
  let run = "sha256:" + "a".repeat(64)
  let authority = "sha256:" + "b".repeat(64)
  local_sdk_delivery_deletion_fence_coordinates("local", authority, run).unwrap()
}

///|
test "delivery availability admits only absence at the original bounded point" {
  let fence = sdk_deletion_fence_fixture()
  let target = fence.target()
  let calls = []
  let mut checks = 0
  let result = fence.require_available(
    (key, limit) => {
      calls.push((key.namespace_name, key.key, limit))
      Ok(None)
    },
    () => {
      checks += 1
      Ok(())
    },
    "unavailable",
    "changed",
  )
  assert_eq(result, Ok(()))
  assert_eq(calls, [
    (target.namespace_name, target.key, fence.body(false).length()),
  ])
  assert_eq(checks, 2)
}

///|
test "delivery refuses both deletion generations and malformed marker originals" {
  let fence = sdk_deletion_fence_fixture()
  let key = fence.target().key
  let starting = fence.body(false)
  let retired = fence.body(true)
  for
    (revision, body, expected) in [
      (0L, starting, "unavailable"),
      (1L, retired, "unavailable"),
      (1L, starting, "changed"),
      (0L, retired, "changed"),
      (2L, retired, "changed"),
    ] {
    assert_eq(
      fence.require_available(
        (_, _) => Ok(Some({ key, revision, body, })),
        () => Ok(()),
        "unavailable",
        "changed",
      ),
      Err(expected),
    )
    assert_eq(
      fence.require_available(
        (_, _) => Ok(Some({ key, revision, body, })),
        () => Ok(()),
        "unavailable",
        "changed",
        retired=Some("reclaimed"),
      ),
      Err(
        if revision == 1L && body == retired {
          "reclaimed"
        } else {
          expected
        },
      ),
    )
  }
  assert_eq(
    fence.require_available(
      (_, _) => Ok(Some({ key: key + "x", revision: 0L, body: starting, })),
      () => Ok(()),
      "unavailable",
      "changed",
    ),
    Err("changed"),
  )
}

///|
test "delivery availability preserves original permission and return refusals" {
  let fence = sdk_deletion_fence_fixture()
  let mut reads = 0
  let mut checks = 0
  let read = (_, _) => {
    reads += 1
    Ok(None)
  }
  assert_eq(
    fence.require_available(read, () => Err("entry"), "unavailable", "changed"),
    Err("entry"),
  )
  assert_eq(reads, 0)
  assert_eq(
    fence.require_available(
      read,
      () => {
        checks += 1
        if checks == 1 {
          Ok(())
        } else {
          Err("return")
        }
      },
      "unavailable",
      "changed",
    ),
    Err("return"),
  )
  assert_eq(reads, 1)
  assert_eq(
    fence.require_available(
      (_, _) => Err("physical"),
      () => Ok(()),
      "unavailable",
      "changed",
    ),
    Err("physical"),
  )
}

///|
test "delivery absence borrows only the exact returned Publication Read" {
  let fence = sdk_deletion_fence_fixture()
  let target = fence.target()
  let db : ClientJournalPhysicalDatabaseIdentity = { device: 3UL, inode: 5UL, }
  let connection = bind_client_journal_physical_connection(db)
  let owner = bind_client_journal_fact_generation(connection)
  let version = connection.observe_read_stamp(db, 9U).unwrap()
  let check = () => Ok(())
  let mut reads = 0
  let empty = (_, _) => {
    reads += 1
    Ok(None)
  }
  let found = (_, _) => {
    reads += 1
    Ok(Some({ key: target.key, revision: 0L, body: fence.body(false), }))
  }
  let first = owner.admit_read_with_return(version, 1L, 0L).unwrap()
  let prior = fence
    .require_available_with_original_read(
      empty,
      check,
      "deleted",
      "invalid",
      active=Some((1L, first, 0L)),
    )
    .unwrap()
  assert_true(prior is Some(_))
  let next = owner.admit_read_with_return(version, 2L, 1L).unwrap()
  let borrowed = fence
    .require_available_with_original_read(
      found,
      check,
      "deleted",
      "invalid",
      predecessor=Some((2L, next, 1L)),
      prior~,
    )
    .unwrap()
  assert_true(physical_equal(borrowed, prior))
  assert_eq(reads, 1)
  // An equally numbered Read on another physical connection must read.
  let other_connection = bind_client_journal_physical_connection(db)
  let other = bind_client_journal_fact_generation(other_connection)
  let other_mark = other_connection.observe_read_stamp(db, 9U).unwrap()
  let other_read = other.admit_read_with_return(other_mark, 2L, 1L).unwrap()
  assert_true(
    fence.require_available_with_original_read(
      found,
      check,
      "deleted",
      "invalid",
      active=Some((2L, other_read, 1L)),
      prior~,
    )
    is Err("deleted"),
  )
  let changed = connection.observe_read_stamp(db, 10U).unwrap()
  let changed_read = owner.admit_read_with_return(changed, 3L, 2L).unwrap()
  assert_true(
    fence.require_available_with_original_read(
      found,
      check,
      "deleted",
      "invalid",
      active=Some((3L, changed_read, 2L)),
      prior~,
    )
    is Err("deleted"),
  )
  let renewed = fence
    .require_available_with_original_read(
      empty,
      check,
      "deleted",
      "invalid",
      active=Some((3L, changed_read, 2L)),
    )
    .unwrap()
  let lost_return = owner.admit_read_with_return(changed, 4L, 0L).unwrap()
  assert_true(
    fence.require_available_with_original_read(
      found,
      check,
      "deleted",
      "invalid",
      active=Some((4L, lost_return, 0L)),
      prior=renewed,
    )
    is Err("deleted"),
  )
  assert_eq(reads, 5)
}
