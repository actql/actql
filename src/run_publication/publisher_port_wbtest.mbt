///|
test "publication commit consults the original attempt only after a lost response" {
  let observations = Ref(0)
  let confirm = () => {
    observations.val += 1
    Ok(42)
  }
  assert_eq(
    confirm_publication_store_commit(
      Committed(7),
      confirm_attempt=Some(confirm),
    ),
    Ok(7),
  )
  assert_eq(
    confirm_publication_store_commit(
      Refused("refused"),
      confirm_attempt=Some(confirm),
    ),
    Err("refused"),
  )
  assert_eq(
    confirm_publication_store_commit(
      DefiniteIndexConflict("different"),
      confirm_attempt=Some(confirm),
    ),
    Err("different"),
  )
  assert_eq(observations.val, 0)
  assert_eq(
    confirm_publication_store_commit(
      Unknown("lost"),
      confirm_attempt=Some(confirm),
    ),
    Ok(42),
  )
  assert_eq(observations.val, 1)
  assert_eq(
    (
      confirm_publication_store_commit(
        Unknown("lost"),
        confirm_attempt=Some(() => Err("unproven")),
      ) : Result[Int32, String]),
    Err("lost"),
  )
  assert_eq(
    (
      confirm_publication_store_commit(
        Unknown("lost"),
        confirm_attempt=Some(() => Err("close failed")),
        retain_failure=(primary, cleanup) => primary + ": " + cleanup,
      ) : Result[Int32, String]),
    Err("lost: close failed"),
  )
}

///|
// The existing cursor fixture isolates admitted contract references. Its
// index is not a full completed Run chain or a physical Store acceptance.
test "publisher port projects six original facts and reevaluates all stages" {
  let fixture = commit_cursor_fixture(["answer"]).reference_inputs
  let original = project_publication_request_context(fixture.request).unwrap()
  assert_eq(original.namespace_id, "local")
  assert_eq(original.authority_scope_cid, inventory_fixture_cid("3"))
  assert_eq(original.run_definition_cid, fixture.run_definition.identity)
  assert_eq(original.publication_policy_cid, inventory_fixture_cid("4"))
  assert_eq(original.publication_target_cid, inventory_fixture_cid("5"))
  assert_eq(original.publication_request_cid, fixture.request.identity)
  let facts : Array[PublicationPublisherAuthorization] = []
  let fence_calls = Ref(0)
  let store = inventory_fixture_cid("a")
  let port = install_publication_publisher_port(
    fixture.request,
    fixture.attempt,
    store,
    () => {
      fence_calls.val += 1
      true
    },
    fact => {
      facts.push(fact)
      true
    },
  ).unwrap()
  assert_eq(facts.length(), 0)
  for stage in [Request, Commit, ReturnCommitted] {
    port
    .check(
      fixture.request,
      fixture.attempt,
      store,
      stage,
      if stage == Request {
        None
      } else {
        Some(fixture.index_entry)
      },
    )
    .unwrap()
  }
  assert_eq(fence_calls.val, 7)
  assert_eq(facts.map(fact => fact.stage), [
    "request", "commit", "return_committed",
  ])
  for index, fact in facts {
    assert_eq(fact, {
      stage: ["request", "commit", "return_committed"][index],
      namespace_id: "local",
      authority_scope_cid: inventory_fixture_cid("3"),
      run_definition_cid: fixture.run_definition.identity,
      publication_request_cid: fixture.request.identity,
      public_index_entry_cid: if index == 0 {
        None
      } else {
        Some(fixture.index_entry.identity)
      },
    })
  }
}

///|
test "local publisher decides namespace in Common and checks both physical boundaries" {
  let fixture = commit_cursor_fixture(["answer"]).reference_inputs
  let store = inventory_fixture_cid("a")
  let checks = Ref(0)
  let require_current = () => {
    checks.val += 1
    true
  }
  let port = install_publication_publisher_port(
    fixture.request,
    fixture.attempt,
    store,
    require_current,
    authorize_local_publication_namespace,
  ).unwrap()
  for stage in [Request, Commit, ReturnCommitted] {
    let index = if stage is Request { None } else { Some(fixture.index_entry) }
    port.check(fixture.request, fixture.attempt, store, stage, index).unwrap()
  }
  assert_eq(checks.val, 7)
  let foreign_request = commit_cursor_reseal(
    fixture.request,
    "namespace_id",
    "other",
  )
  let foreign_attempt = commit_cursor_reseal(
    fixture.attempt,
    "publication_request_cid",
    foreign_request.identity,
  )
  let foreign = install_publication_publisher_port(
    foreign_request, foreign_attempt, store, require_current, authorize_local_publication_namespace,
  ).unwrap()
  assert_eq(
    foreign.check(foreign_request, foreign_attempt, store, Request, None),
    Err(AccessDenied),
  )
  assert_eq(checks.val, 10)
}

///|
test "publisher port rejects copied intent foreign scope and Store before authorization" {
  let fixture = commit_cursor_fixture(["answer"]).reference_inputs
  let store = inventory_fixture_cid("a")
  let calls = Ref(0)
  let port = install_publication_publisher_port(
    fixture.request,
    fixture.attempt,
    store,
    () => true,
    _ => {
      calls.val += 1
      true
    },
  ).unwrap()
  let copy = admit_publication_contract(
    "publication_request",
    publication_contract_json(fixture.request),
    65536,
    4096,
    32,
  ).unwrap()
  assert_eq(copy.identity, fixture.request.identity)
  assert_eq(
    port.check(copy, fixture.attempt, store, Request, None),
    Err(ForeignRequest),
  )
  let attempt_copy = admit_publication_contract(
    "publication_attempt",
    publication_contract_json(fixture.attempt),
    65536,
    4096,
    32,
  ).unwrap()
  assert_eq(
    port.check(fixture.request, attempt_copy, store, Request, None),
    Err(ForeignRequest),
  )
  assert_eq(
    port.check(
      fixture.request,
      fixture.attempt,
      inventory_fixture_cid("b"),
      Request,
      None,
    ),
    Err(InvalidStore),
  )
  assert_eq(
    port.check(
      fixture.request,
      fixture.attempt,
      store,
      Request,
      Some(fixture.index_entry),
    ),
    Err(ReferenceMismatch),
  )
  assert_eq(
    port.check(fixture.request, fixture.attempt, store, Commit, None),
    Err(ReferenceMismatch),
  )
  for
    (field, value) in [
      ("namespace_id", "another-namespace"),
      ("authority_scope_cid", inventory_fixture_cid("b")),
      ("run_definition_cid", inventory_fixture_cid("b")),
      ("publication_request_cid", inventory_fixture_cid("b")),
      ("publication_attempt_cid", inventory_fixture_cid("b")),
    ] {
    let foreign = commit_cursor_reseal(fixture.index_entry, field, value)
    assert_eq(
      port.check(fixture.request, fixture.attempt, store, Commit, Some(foreign)),
      Err(ReferenceMismatch),
    )
  }
  assert_eq(calls.val, 0)
}

///|
#derive(Eq, Debug)
priv enum PublicationRequestDriveTestIssue {
  RequestAuthority(PublicationPublisherIssue)
  StorageUnknown
  StorageConflict
  StorageRefused
}

///|
test "publication drive observes the original commit before selecting an attempt" {
  let fixture = commit_cursor_fixture(["answer"]).reference_inputs
  let store = inventory_fixture_cid("a")
  let fresh = issue_publication_attempt(
    fixture.request,
    fixture.run_definition,
    "new-attempt",
    inventory_fixture_cid("b"),
    None,
    "2026-09-18T00:00:01.001Z",
    65536,
    4096,
    32,
  ).unwrap()
  let trace : Array[String] = []
  let live = Ref(true)
  let permitted = Ref(true)
  let original_attempt_bound = Ref(false)
  fn drive(
    observation : () -> Result[
      (PublicationContract, PublicationContract, String)?,
      PublicationRequestDriveTestIssue,
    ],
  ) -> Result[String, PublicationRequestDriveTestIssue] {
    trace.clear()
    drive_publication_publisher_request(
      fixture.request,
      store,
      () => live.val,
      authorization => {
        trace.push(authorization.stage)
        permitted.val
      },
      issue => RequestAuthority(issue),
      () => {
        trace.push("physical observation")
        observation()
      },
      () => {
        trace.push("issue attempt")
        Ok(fresh)
      },
      (port, attempt) => {
        trace.push("commit continuation")
        original_attempt_bound.val = physical_equal(
            port.request,
            fixture.request,
          ) &&
          physical_equal(port.attempt, fresh) &&
          physical_equal(attempt, fresh)
        Ok("fresh")
      },
    )
  }
  assert_eq(
    drive(() => Ok(Some((fixture.attempt, fixture.index_entry, "stored")))),
    Ok("stored"),
  )
  assert_eq(trace, ["request", "physical observation", "return_committed"])
  assert_eq(
    drive(() => Ok(Some((fresh, fixture.index_entry, "foreign")))),
    Err(RequestAuthority(ReferenceMismatch)),
  )
  assert_eq(trace, ["request", "physical observation"])
  assert_eq(drive(() => Err(StorageUnknown)), Err(StorageUnknown))
  assert_eq(trace, ["request", "physical observation"])
  permitted.val = false
  assert_eq(drive(() => Ok(None)), Err(RequestAuthority(AccessDenied)))
  assert_eq(trace, ["request"])
  permitted.val = true
  assert_eq(
    drive(() => {
      live.val = false
      Ok(None)
    }),
    Err(RequestAuthority(NotCurrent)),
  )
  assert_eq(trace, ["request", "physical observation"])
  live.val = true
  assert_eq(drive(() => Ok(None)), Ok("fresh"))
  assert_true(original_attempt_bound.val)
  assert_eq(trace, [
    "request", "physical observation", "issue attempt", "commit continuation",
  ])
}

///|
test "only a definite index conflict reobserves the earlier actual commit" {
  let fixture = commit_cursor_fixture(["answer"]).reference_inputs
  let fresh = issue_publication_attempt(
    fixture.request,
    fixture.run_definition,
    "fresh",
    inventory_fixture_cid("b"),
    None,
    "2026-09-18T00:00:01.001Z",
    65536,
    4096,
    32,
  ).unwrap()
  let proposed = commit_cursor_reseal(
    fixture.index_entry,
    "publication_attempt_cid",
    fresh.identity,
  )
  let store = inventory_fixture_cid("a")
  let trace : Array[String] = []
  let live = Ref(true)
  let port = install_publication_publisher_port(
    fixture.request,
    fresh,
    store,
    () => live.val,
    authorization => {
      trace.push(authorization.stage)
      true
    },
  ).unwrap()
  fn drive(
    physical : () -> PublicationPublisherPhysicalCommit[
      String,
      PublicationRequestDriveTestIssue,
    ],
    observe : () -> Result[
      (PublicationContract, PublicationContract, String)?,
      PublicationRequestDriveTestIssue,
    ],
  ) -> Result[String, PublicationRequestDriveTestIssue] {
    trace.clear()
    port.drive_commit(
      fixture.request,
      fresh,
      store,
      proposed,
      issue => RequestAuthority(issue),
      () => {
        trace.push("original commit")
        physical()
      },
      () => {
        trace.push("retained index")
        observe()
      },
    )
  }
  fn stored() -> Result[
    (PublicationContract, PublicationContract, String)?,
    PublicationRequestDriveTestIssue,
  ] {
    Ok(Some((fixture.attempt, fixture.index_entry, "stored")))
  }
  assert_eq(drive(() => Committed("committed"), stored), Ok("committed"))
  assert_eq(trace, ["commit", "original commit"])
  assert_eq(drive(() => Unknown(StorageUnknown), stored), Err(StorageUnknown))
  assert_eq(trace, ["commit", "original commit"])
  assert_eq(drive(() => Refused(StorageRefused), stored), Err(StorageRefused))
  assert_eq(trace, ["commit", "original commit"])
  assert_eq(
    drive(() => DefiniteIndexConflict(StorageConflict), stored),
    Ok("stored"),
  )
  assert_eq(trace, [
    "commit", "original commit", "retained index", "return_committed",
  ])
  assert_eq(
    drive(() => DefiniteIndexConflict(StorageConflict), () => Ok(None)),
    Err(StorageConflict),
  )
  assert_eq(trace, ["commit", "original commit", "retained index"])
  assert_eq(
    drive(() => DefiniteIndexConflict(StorageConflict), () => {
      Ok(Some((fresh, fixture.index_entry, "mismatched")))
    }),
    Err(RequestAuthority(ReferenceMismatch)),
  )
  assert_eq(trace, ["commit", "original commit", "retained index"])
  assert_eq(
    drive(
      () => {
        live.val = false
        DefiniteIndexConflict(StorageConflict)
      },
      stored,
    ),
    Err(RequestAuthority(NotCurrent)),
  )
  assert_eq(trace, ["commit", "original commit"])
}

///|
test "publisher port current fences reject revocation without replacing original custody" {
  let fixture = commit_cursor_fixture(["answer"]).reference_inputs
  let store = inventory_fixture_cid("a")
  let current = Ref(true)
  let revoke_in_callback = Ref(false)
  let calls = Ref(0)
  let original_request = publication_contract_json(fixture.request)
  let original_attempt = publication_contract_json(fixture.attempt)
  let port = install_publication_publisher_port(
    fixture.request,
    fixture.attempt,
    store,
    () => current.val,
    _ => {
      calls.val += 1
      if revoke_in_callback.val {
        current.val = false
      }
      true
    },
  ).unwrap()
  current.val = false
  for stage in [Request, Commit, ReturnCommitted] {
    let index = if stage == Request { None } else { Some(fixture.index_entry) }
    assert_eq(
      port.check(fixture.request, fixture.attempt, store, stage, index),
      Err(NotCurrent),
    )
  }
  assert_eq(calls.val, 0)
  current.val = true
  revoke_in_callback.val = true
  assert_eq(
    port.check(
      fixture.request,
      fixture.attempt,
      store,
      Commit,
      Some(fixture.index_entry),
    ),
    Err(NotCurrent),
  )
  assert_eq(calls.val, 1)
  assert_eq(publication_contract_json(fixture.request), original_request)
  assert_eq(publication_contract_json(fixture.attempt), original_attempt)
  assert_true(physical_equal(port.request, fixture.request))
  assert_true(physical_equal(port.attempt, fixture.attempt))
}

///|
test "publisher port keeps publisher denial separate from current Run Source access" {
  let fixture = commit_cursor_fixture(["answer"]).reference_inputs
  let store = inventory_fixture_cid("a")
  let permitted = Ref(true)
  let calls = Ref(0)
  let port = install_publication_publisher_port(
    fixture.request,
    fixture.attempt,
    store,
    () => true,
    _ => {
      calls.val += 1
      permitted.val
    },
  ).unwrap()
  port.check(fixture.request, fixture.attempt, store, Request, None).unwrap()
  permitted.val = false
  assert_eq(
    port.check(
      fixture.request,
      fixture.attempt,
      store,
      Commit,
      Some(fixture.index_entry),
    ),
    Err(AccessDenied),
  )
  assert_eq(
    port.check(
      fixture.request,
      fixture.attempt,
      store,
      ReturnCommitted,
      Some(fixture.index_entry),
    ),
    Err(AccessDenied),
  )
  assert_eq(calls.val, 3)
}

///|
test "publisher port return committed permits original request retry after separate validation" {
  let fixture = commit_cursor_fixture(["answer"]).reference_inputs
  let store = inventory_fixture_cid("a")
  let calls = Ref(0)
  let port = install_publication_publisher_port(
    fixture.request,
    fixture.attempt,
    store,
    () => true,
    _ => {
      calls.val += 1
      true
    },
  ).unwrap()
  // A previously committed attempt can differ from the retry's attempt. This
  // scope check does not validate that attempt or accept its durable chain.
  let earlier = commit_cursor_reseal(
    fixture.index_entry,
    "publication_attempt_cid",
    inventory_fixture_cid("b"),
  )
  assert_eq(
    port.check(fixture.request, fixture.attempt, store, Commit, Some(earlier)),
    Err(ReferenceMismatch),
  )
  port
  .check(
    fixture.request,
    fixture.attempt,
    store,
    ReturnCommitted,
    Some(earlier),
  )
  .unwrap()
  assert_eq(calls.val, 1)
  assert_true(
    install_publication_publisher_port(
      fixture.request,
      fixture.attempt,
      "not-a-CID",
      () => true,
      _ => true,
    )
    is Err(InvalidStore),
  )
}

///|
test "publisher port installation requires original admitted request attempt and current Host" {
  let fixture = commit_cursor_fixture(["answer"]).reference_inputs
  let store = inventory_fixture_cid("a")
  assert_true(
    project_publication_request_context(fixture.run_definition)
    is Err(WrongContract),
  )
  assert_true(
    install_publication_publisher_port(
      fixture.request,
      fixture.index_entry,
      store,
      () => true,
      _ => true,
    )
    is Err(WrongContract),
  )
  let foreign = commit_cursor_reseal(
    fixture.attempt,
    "publication_request_cid",
    inventory_fixture_cid("b"),
  )
  assert_true(
    install_publication_publisher_port(
      fixture.request,
      foreign,
      store,
      () => true,
      _ => true,
    )
    is Err(ReferenceMismatch),
  )
  let other_run = commit_cursor_reseal(
    fixture.attempt,
    "run_definition_cid",
    inventory_fixture_cid("b"),
  )
  assert_true(
    install_publication_publisher_port(
      fixture.request,
      other_run,
      store,
      () => true,
      _ => true,
    )
    is Err(ReferenceMismatch),
  )
  let calls = Ref(0)
  assert_true(
    install_publication_publisher_port(
      fixture.request,
      fixture.attempt,
      store,
      () => false,
      _ => {
        calls.val += 1
        true
      },
    )
    is Err(NotCurrent),
  )
  assert_eq(calls.val, 0)
}

///|
test "split publisher return binds a definite conflict before the original lookup" {
  let fixture = commit_cursor_fixture(["answer"]).reference_inputs
  let store = inventory_fixture_cid("a")
  let current = Ref(true)
  let checks = Ref(0)
  let stages : Array[String] = []
  let port = install_publication_publisher_port(
    fixture.request,
    fixture.attempt,
    store,
    () => {
      checks.val += 1
      current.val
    },
    authorization => {
      stages.push(authorization.stage)
      true
    },
  ).unwrap()
  port.check(fixture.request, fixture.attempt, store, Request, None).unwrap()
  checks.val = 0
  let conflict : PublicationPublisherPhysicalCommit[String, String] = DefiniteIndexConflict(
    "conflict",
  )
  let copied_attempt = admit_publication_contract(
    "publication_attempt",
    publication_contract_json(fixture.attempt),
    65536,
    4096,
    32,
  ).unwrap()
  assert_eq(copied_attempt.identity, fixture.attempt.identity)
  assert_true(
    port.admit_physical_commit_result(
      fixture.request,
      copied_attempt,
      store,
      conflict,
    )
    is Err(ForeignRequest),
  )
  assert_true(
    port.admit_physical_commit_result(
      fixture.request,
      fixture.attempt,
      inventory_fixture_cid("b"),
      conflict,
    )
    is Err(InvalidStore),
  )
  assert_eq(checks.val, 0)
  let unknown : PublicationPublisherPhysicalCommit[String, String] = Unknown(
    "lost reply",
  )
  current.val = false
  assert_true(
    port.admit_physical_commit_result(
      fixture.request,
      fixture.attempt,
      store,
      unknown,
    )
    is Ok(Unknown("lost reply")),
  )
  assert_eq(checks.val, 0)
  assert_true(
    port.admit_physical_commit_result(
      fixture.request,
      fixture.attempt,
      store,
      conflict,
    )
    is Err(NotCurrent),
  )
  current.val = true
  assert_true(
    port.admit_physical_commit_result(
      fixture.request,
      fixture.attempt,
      store,
      conflict,
    )
    is Ok(DefiniteIndexConflict("conflict")),
  )
  assert_eq(checks.val, 2)
  assert_eq(stages, ["request"])
  port
  .check_observed_commit(
    fixture.request,
    fixture.attempt,
    store,
    fixture.attempt,
    fixture.index_entry,
  )
  .unwrap()
  assert_eq(stages, ["request", "return_committed"])
}
