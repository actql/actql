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
