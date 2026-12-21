///|
fn resident_cid(fill : String) -> String {
  "sha256:" + fill.repeat(64)
}

///|
fn resident_delegation() -> @remote_resident_site.ResidentSiteDelegation {
  {
    coordinator_authority: "cloud-coordinator",
    site_key: "resident-site",
    runtime_bundle_cid: resident_cid("a"),
    connector_registration: "local",
    connector_revision: "local/1",
    strategy_revision: "strategy/1",
    grant_cid: resident_cid("4"),
    evidence_issuer_capability_cid: resident_cid("b"),
    budget_cids: [resident_cid("3")],
  }
}

///|
fn resident_request(
  coordinator : String,
  generation : Int32,
  runtime : String,
  connector_revision : String,
  budget : String,
  issuer : String,
  grant : String,
) -> @remote.DispatchRequest {
  @remote.prepare_dispatch_request(
    coordinator,
    resident_cid("0"),
    "task-a",
    1,
    "dispatch-a",
    "resident-site",
    generation,
    runtime,
    "local",
    connector_revision,
    "strategy/1",
    resident_cid("1"),
    resident_cid("2"),
    budget,
    issuer,
    grant,
  ).unwrap()
}

///|
test "resident delegation admits only dispatches inside every delegated scope" {
  let delegation = resident_delegation()
  let check = fn(request) {
    @remote_resident_site.check_resident_dispatch_delegation(
      delegation, request, 2,
    )
  }
  let good = resident_request(
    "cloud-coordinator",
    2,
    resident_cid("a"),
    "local/1",
    resident_cid("3"),
    resident_cid("b"),
    resident_cid("4"),
  )
  assert_true(check(good) is Ok(_))
  assert_true(
    check(
      resident_request(
        "other-coordinator",
        2,
        resident_cid("a"),
        "local/1",
        resident_cid("3"),
        resident_cid("b"),
        resident_cid("4"),
      ),
    )
    is Err(ForeignCoordinator),
  )
  assert_true(
    check(
      resident_request(
        "cloud-coordinator",
        1,
        resident_cid("a"),
        "local/1",
        resident_cid("3"),
        resident_cid("b"),
        resident_cid("4"),
      ),
    )
    is Err(StaleGeneration),
  )
  assert_true(
    check(
      resident_request(
        "cloud-coordinator",
        2,
        resident_cid("c"),
        "local/1",
        resident_cid("3"),
        resident_cid("b"),
        resident_cid("4"),
      ),
    )
    is Err(ForeignRuntime),
  )
  assert_true(
    check(
      resident_request(
        "cloud-coordinator",
        2,
        resident_cid("a"),
        "local/2",
        resident_cid("3"),
        resident_cid("b"),
        resident_cid("4"),
      ),
    )
    is Err(ForeignConnector),
  )
  // A matching grant alone is not enough.
  assert_true(
    check(
      resident_request(
        "cloud-coordinator",
        2,
        resident_cid("a"),
        "local/1",
        resident_cid("3"),
        resident_cid("e"),
        resident_cid("4"),
      ),
    )
    is Err(ForeignIssuer),
  )
  assert_true(
    check(
      resident_request(
        "cloud-coordinator",
        2,
        resident_cid("a"),
        "local/1",
        resident_cid("3"),
        resident_cid("b"),
        resident_cid("5"),
      ),
    )
    is Err(ForeignGrant),
  )
  assert_true(
    check(
      resident_request(
        "cloud-coordinator",
        2,
        resident_cid("a"),
        "local/1",
        resident_cid("9"),
        resident_cid("b"),
        resident_cid("4"),
      ),
    )
    is Err(UnsupportedBudget),
  )
}

///|
test "resident accepted queue is bounded and reserves an attempt once" {
  assert_true(@remote_resident_site.ResidentAcceptedQueue::new(0) is None)
  let queue = @remote_resident_site.ResidentAcceptedQueue::new(2).unwrap()
  assert_true(queue.reserve("attempt-a") is Ok(_))
  assert_true(queue.reserve("attempt-a") is Ok(_))
  assert_true(queue.reserve("attempt-b") is Ok(_))
  assert_true(queue.reserve("attempt-c") is Err(QueueFull))
  assert_eq(queue.length(), 2)
  assert_eq(queue.next(), Some("attempt-a"))
  assert_true(queue.remove("attempt-a"))
  assert_false(queue.remove("attempt-a"))
  assert_true(queue.reserve("attempt-c") is Ok(_))
  assert_eq(queue.next(), Some("attempt-b"))
}

///|
test "resident clock renders ISO 8601 UTC timestamps" {
  assert_eq(
    @remote_resident_site.resident_utc_timestamp(0L),
    Some("1970-01-01T00:00:00.000Z"),
  )
  // 2026-09-30T00:00:00.000Z, independently: 20726 days after the epoch.
  assert_eq(
    @remote_resident_site.resident_utc_timestamp(20726L * 86400000L),
    Some("2026-09-30T00:00:00.000Z"),
  )
  assert_eq(
    @remote_resident_site.resident_utc_timestamp(951782400000L + 86399999L),
    Some("2000-02-29T23:59:59.999Z"),
  )
  assert_eq(@remote_resident_site.resident_utc_timestamp(-1L), None)
}

///|
test "Resident poll and dispatch use the same generation and execution scope" {
  let delegation = resident_delegation()
  let request = resident_request(
    delegation.coordinator_authority,
    2,
    delegation.runtime_bundle_cid,
    delegation.connector_revision,
    resident_cid("3"),
    delegation.evidence_issuer_capability_cid,
    delegation.grant_cid,
  )
  let scope = @remote.dispatch_request_site_admission_scope(request)
  let query = @remote.prepare_remote_site_admission_query(scope, "query-a", 10L).unwrap()
  guard @remote.remote_site_admission_query_current_scope(query, 9L)
    is Some(polled) else {
    fail("current admission must carry its exact installed scope")
    return
  }
  assert_true(
    @remote_resident_site.check_resident_execution_scope(delegation, polled, 2)
    is Ok(_),
  )
  assert_true(
    @remote_resident_site.check_resident_dispatch_delegation(
      delegation, request, 2,
    )
    is Ok(_),
  )
  assert_true(
    @remote_resident_site.check_resident_execution_scope(delegation, polled, 3)
    is Err(StaleGeneration),
  )
  assert_true(
    @remote_resident_site.check_resident_dispatch_delegation(
      delegation, request, 3,
    )
    is Err(StaleGeneration),
  )
  assert_true(
    @remote.remote_site_admission_query_current_scope(query, 10L) is None,
  )
}
