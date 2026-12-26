///|
test "Undisclosed and unknown cursors are indistinguishable and hidden streams share one slot" {
  let scope = "sha256:" + "a".repeat(64)
  let run = "run:" + scope + ":sha256:" + "b".repeat(64)
  let hidden = "effect:" + scope + ":sha256:" + "c".repeat(64)
  let foreign = "effect:" + scope + ":sha256:" + "d".repeat(64)
  let cursors : FixedArray[String] = [hidden, foreign, run]
  let one = client_owner_observation_disclose(
    ["run", "effect"],
    [0, 1],
    [run, hidden],
    cursors,
  )
  let both = client_owner_observation_disclose(
    ["run", "effect", "effect"],
    [0, 1, 1],
    [run, hidden, foreign],
    cursors,
  )
  assert_eq(@json.parse(one), { "selected": [0, 1], "unmatched": [0, 1] })
  assert_eq(@json.parse(both), @json.parse(one))
  // A later revocation must also remove that Owner from cursor matching.
  let revoked = client_owner_observation_disclose(
    ["run", "effect", "effect"],
    [0, 1, 2],
    [run, hidden, foreign],
    cursors,
  )
  assert_eq(@json.parse(revoked), @json.parse(one))
  let withdrawn = client_owner_observation_disclose(
    ["run", "effect"],
    [2, 0],
    [run, hidden],
    cursors,
  )
  assert_eq(@json.parse(withdrawn), { "selected": [1, 0], "unmatched": [1, 2] })
}

///|
test "Malformed Owner snapshot metadata fails before measuring the private value" {
  let measured = Ref(false)
  let issue = client_owner_observation_snapshot_problem(
    ["revision", "value"],
    () => 0.0 / 0.0,
    8192,
    () => {
      measured.val = true
      42.0
    },
  )
  assert_eq(issue, "acquisition_failed")
  assert_false(measured.val)
  assert_eq(
    client_owner_observation_snapshot_problem(
      ["revision", "value"],
      () => 1.0,
      8192,
      () => 8193.0,
    ),
    "limit_exceeded",
  )
}

///|
test "Certified history gaps keep the independent snapshot but provide no replay position" {
  let owner : Json = {
    "kind": "effect",
    "scopeCid": "sha256:" + "c".repeat(64),
    "streamCid": "sha256:" + "d".repeat(64),
  }
  let run_ref : Json = {
    "namespaceId": "ns",
    "authorityScopeCid": "sha256:" + "a".repeat(64),
    "runDefinitionCid": "sha256:" + "b".repeat(64),
  }
  let snapshot : Json = { "revision": 1, "value": { "state": "prepared" } }
  for kind in ["retention_expired", "history_unrecoverable", "limit_exceeded"] {
    assert_true(client_owner_observation_history_problem(kind))
    let problem : Json = { "kind": kind }
    let (view, vector) = saved_owner_observation_projection(
      owner,
      snapshot,
      problem,
      None,
      run_ref,
      8192,
    ).unwrap()
    assert_eq(owner_observation_field(view, "history"), problem)
    assert_eq(owner_observation_field(view, "snapshot"), snapshot)
    assert_true(owner_observation_field(vector, "snapshotCid") is String(_))
    assert_eq(owner_observation_get(vector, "historyHead"), None)
  }
  assert_false(client_owner_observation_history_problem("not_provided"))
  assert_false(client_owner_observation_history_problem("acquisition_failed"))
  let failed = client_owner_observation_history(
    "{\"kind\":\"page\",\"detail\":\"PRIVATE_FAILURE\"}", "null", 1, 8192,
  )
  assert_eq(@json.parse(failed), { "kind": "acquisition_failed" })
}

///|
test "Further Effect streams share one unavailable view without changing the visible Run or its budget" {
  let ledger = ["one", "two", "three", "four", "five"].map(row => {
    inventory_effect_entry(row~)
  })
  ledger.sort_by((a, b) => {
    a.logical_item_locator_cid.compare(b.logical_item_locator_cid)
  })
  let hidden = ledger[3]
  let cursor = stream => {
    (
      {
        "owner": {
          "kind": "effect",
          "scopeCid": hidden.logical_request_scope_cid,
          "streamCid": stream,
        },
        "value": "candidate",
      } : Json)
  }
  let request : Json = {
    "ref": {
      "namespaceId": "ns",
      "authorityScopeCid": "sha256:" + "a".repeat(64),
      "runDefinitionCid": "sha256:" + "b".repeat(64),
    },
    "cursors": [
      cursor(hidden.logical_item_locator_cid),
      cursor("sha256:" + "f".repeat(64)),
    ],
    "maxEntries": 1,
    "maxWireBytes": 16384,
  }
  let state : Json = { "status": "running", "data": "é".repeat(500) }
  let observe = count => {
    let wire = client_saved_owner_observations(
      request,
      state,
      7L,
      ledger[:count],
      1000.0,
      None,
    ).unwrap()
    assert_true(@utf8.encode(wire).length() <= 16384)
    assert_false(wire.contains(hidden.logical_item_locator_cid))
    @json.parse(wire)
  }
  let first = observe(4)
  assert_eq(observe(5), first)
  assert_eq(owner_observation_field(first, "unmatchedCursors"), [
    { "index": 0, "kind": "unavailable" },
    { "index": 1, "kind": "unavailable" },
  ])
  guard owner_observation_field(first, "owners") is Array(views) &&
    owner_observation_field(first, "revisionVector") is Array(versions) else {
    fail("expected current Run and disclosed Effect views")
  }
  assert_eq(views.length(), 5)
  assert_eq(versions.length(), 4)
  assert_eq(
    views.filter(view => {
      owner_observation_field(view, "kind") == Json::string("unavailable")
    }),
    [
      (
        {
          "kind": "unavailable",
          "owner": "effect",
          "problem": { "kind": "limit_exceeded" },
        } : Json),
    ],
  )
  let current = views
    .iter()
    .find_first(view => {
      owner_observation_field(view, "owner") == Json::string("run")
    })
    .unwrap()
  assert_eq(owner_observation_field(current, "snapshot"), {
    "revision": 7,
    "value": state,
  })
}
