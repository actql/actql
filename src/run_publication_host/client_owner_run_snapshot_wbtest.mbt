///|
fn read_current_run_owner(
  state : Json,
  cursors : Array[Json],
) -> (Json, Json) raise {
  let request : Json = {
    "ref": {
      "namespaceId": "ns",
      "authorityScopeCid": "sha256:" + "a".repeat(64),
      "runDefinitionCid": "sha256:" + "b".repeat(64),
    },
    "maxEntries": 8,
    "maxWireBytes": 8192,
    "cursors": cursors,
  }
  let wire = client_saved_owner_observations(
    request,
    state,
    7L,
    [],
    1000.0,
    None,
  ).unwrap()
  let reply = @json.parse(wire)
  guard owner_observation_field(reply, "owners") is Array([view]) &&
    owner_observation_field(reply, "revisionVector") is Array([version]) else {
    fail("expected a single Run and its revision vector")
  }
  assert_eq(owner_observation_get(reply, "unmatchedCursors"), None)
  assert_eq(owner_observation_field(view, "snapshot"), {
    "revision": 7,
    "value": state,
  })
  assert_eq(
    owner_observation_field(version, "owner"),
    owner_observation_field(view, "ownerRef"),
  )
  (view, version)
}

///|
test "A current-only Run rejects a history cursor and retains the current snapshot" {
  let cursor : Json = {
    "owner": {
      "kind": "run",
      "scopeCid": "sha256:" + "a".repeat(64),
      "streamCid": "sha256:" + "b".repeat(64),
    },
    "value": "not-a-cursor",
  }
  let (view, version) = read_current_run_owner({ "status": "running" }, [cursor])
  assert_eq(owner_observation_field(view, "history"), {
    "kind": "cursor_mismatch",
  })
  assert_eq(owner_observation_get(version, "historyHead"), None)
}

///|
test "The Run snapshot CID changes independently of the control revision" {
  // Independently hash the canonical actql-owner-snapshot/0.1 envelopes.
  for
    (status, expected) in [
      (
        "running", "sha256:a95e61def30f1cebcbebaa507ffaad53045a72d42b42400465887a6df0b2183e",
      ),
      (
        "needs_reconciliation", "sha256:b905e37107069b92b1a1c939c0bd32e2bd33e6ced50ca6a8093d9a9bd877aa0b",
      ),
    ] {
    let (_, version) = read_current_run_owner(
      { "status": status, "control": { "revision": 7 } },
      [],
    )
    assert_eq(
      owner_observation_field(version, "snapshotCid"),
      Json::string(expected),
    )
    assert_eq(owner_observation_get(version, "snapshotRevision"), None)
  }
}

///|
test "Run snapshots preserve data keys, decomposed Unicode and each newline form" {
  let identities : Array[String] = []
  for
    data in (
      [
        { "e\u0301": "e\u0301\r\n" },
        { "é": "e\u0301\r\n" },
        { "e\u0301": "é\r\n" },
        { "e\u0301": "e\u0301\r" },
        { "e\u0301": "e\u0301\n" },
      ] : Array[Json]) {
    let (_, version) = read_current_run_owner({ "data": data }, [])
    guard owner_observation_field(version, "snapshotCid") is String(cid) else {
      fail("missing snapshot identity")
    }
    assert_false(identities.contains(cid))
    identities.push(cid)
  }
}
