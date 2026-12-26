///|
test "Owner budgets reject invalid requests and cap acquisitions at the installed limits" {
  for (entries, bytes) in [(0.0, 8192.0), (1.5, 8192.0), (1.0, 1023.0)] {
    assert_true(
      client_owner_observation_limits(8.0, 8192.0, entries, bytes) is [],
    )
  }
  guard client_owner_observation_limits(8.0, 8192.0, 10000.0, 90000.0)
    is [8, installed] &&
    client_owner_observation_limits(8.0, 8192.0, 2.0, 4096.0) is [2, requested] else {
    fail("expected the tighter entry and byte limits")
  }
  assert_eq(installed, 8192)
  assert_eq(requested, 4096)
  assert_eq(
    client_owner_observation_acquisition_bytes(installed, 350) -
    client_owner_observation_acquisition_bytes(requested, 350),
    4096,
  )
}

///|
test "An Owner drops its page before its snapshot and drops only the corresponding vector facts" {
  let run_ref : Json = {
    "namespaceId": "ns",
    "authorityScopeCid": "sha256:" + "a".repeat(64),
    "runDefinitionCid": "sha256:" + "b".repeat(64),
  }
  let owner : Json = {
    "kind": "effect",
    "scopeCid": "sha256:" + "c".repeat(64),
    "streamCid": "sha256:" + "d".repeat(64),
  }
  let entry = "sha256:" + "1".repeat(64)
  let head : Json = { "generation": entry, "revision": 1, "entryCid": entry }
  let snapshot : Json = { "value": { "text": "é".repeat(250) }, "revision": 1 }
  let page : Json = {
    "kind": "page",
    "entries": [{ "revision": 1, "entryCid": entry, "state": "prepared" }],
    "cursor": { "owner": owner, "value": "x".repeat(512) },
  }
  let project = bytes => {
    saved_owner_observation_projection(
      owner,
      snapshot,
      page,
      Some(head),
      run_ref,
      bytes,
    ).unwrap()
  }
  let (full, version) = project(8192)
  assert_eq(owner_observation_field(full, "history"), page)
  assert_eq(owner_observation_field(version, "historyHead"), head)
  let (current, reduced) = project(1300)
  let limited : Json = { "kind": "limit_exceeded" }
  assert_eq(owner_observation_field(current, "history"), limited)
  assert_eq(owner_observation_field(current, "snapshot"), snapshot)
  guard owner_observation_field(version, "snapshotCid") is String(cid) else {
    fail("missing original snapshot identity")
  }
  assert_eq(reduced, { "owner": owner, "snapshotCid": cid })
  let (small, minimum) = project(800)
  assert_eq(owner_observation_field(small, "history"), limited)
  assert_eq(owner_observation_field(small, "snapshotProblem"), limited)
  assert_eq(owner_observation_get(small, "snapshot"), None)
  assert_eq(minimum, { "owner": owner })
}

///|
#cfg(target="js")
test "The composite UTF-8 budget includes the Run, Effect, revision vector and signed cursor" {
  let (run, prepared, _, _) = direct_effect_test_plan()
  let run_ref : Json = {
    "namespaceId": "ns",
    "authorityScopeCid": "sha256:" + "a".repeat(64),
    "runDefinitionCid": @publication.publication_contract_identity(
      run.definition,
    ),
  }
  let signing = saved_owner_test_cursor_key(owner_cursor_test_keys())
  let signed = Ref(0)
  let key : ClientSavedOwnerCursorKey = {
    ..signing,
    sign: claim => {
      signed.val += 1
      (signing.sign)(claim)
    },
  }
  let observe = (entries, bytes) => {
    client_saved_owner_observations(
      { "ref": run_ref, "maxEntries": entries, "maxWireBytes": bytes },
      { "status": "running", "data": "é".repeat(3000) },
      7L,
      prepared.entries[:],
      1000.0,
      Some(key),
    )
  }
  for (entries, bytes) in [(0.0, 4096), (1.5, 4096), (1.0, 1023)] {
    assert_eq(observe(entries, bytes), Err("ClientOwnerObservationLimit"))
  }
  assert_eq(signed.val, 0)
  for limit in [65536, 4096] {
    let wire = observe(1.0, limit).unwrap()
    assert_true(@utf8.encode(wire).length() <= limit)
    let response = @json.parse(wire)
    assert_eq(owner_observation_field(response, "consistency"), "non_atomic")
    guard owner_observation_field(response, "owners")
      is Array([current, effect]) &&
      owner_observation_field(response, "revisionVector")
      is Array([run_vector, effect_vector]) else {
      fail("expected Run and Effect observations with their own vector entries")
    }
    let history = owner_observation_field(effect, "history")
    assert_true(
      owner_observation_field(effect_vector, "snapshotCid") is String(_),
    )
    if limit == 65536 {
      assert_eq(signed.val, 1)
      assert_true(owner_observation_get(current, "snapshot") is Some(_))
      assert_true(owner_observation_get(run_vector, "snapshotCid") is Some(_))
      assert_true(owner_observation_get(history, "cursor") is Some(_))
      assert_true(
        owner_observation_get(effect_vector, "historyHead") is Some(_),
      )
    } else {
      assert_eq(owner_observation_get(current, "snapshot"), None)
      assert_eq(owner_observation_field(current, "snapshotProblem"), {
        "kind": "limit_exceeded",
      })
      assert_eq(owner_observation_get(run_vector, "snapshotCid"), None)
      assert_eq(history, { "kind": "limit_exceeded" })
      assert_eq(owner_observation_get(effect_vector, "historyHead"), None)
    }
  }
}
