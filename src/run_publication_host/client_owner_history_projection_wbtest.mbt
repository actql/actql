///|
#cfg(target="js")
test "A saved Effect cursor orders only its own history when the Run skips a revision" {
  let (run, prepared, _, _) = direct_effect_test_plan()
  let request : Map[String, Json] = {
    "ref": {
      "namespaceId": "ns",
      "authorityScopeCid": "sha256:" + "a".repeat(64),
      "runDefinitionCid": @publication.publication_contract_identity(
        run.definition,
      ),
    },
    "maxEntries": 8,
    "maxWireBytes": 65536,
  }
  let key = saved_owner_test_cursor_key(owner_cursor_test_keys())
  let observe = revision => {
    let wire = client_saved_owner_observations(
      Json::object(request),
      { "status": "running" },
      revision,
      prepared.entries[:],
      1000.0,
      Some(key),
    ).unwrap()
    let reply = @json.parse(wire)
    guard owner_observation_field(reply, "owners") is Array([current, effect]) else {
      fail("expected the current Run and its Effect")
    }
    assert_eq(owner_observation_field(current, "history"), {
      "kind": "not_provided",
    })
    assert_eq(owner_observation_field(current, "snapshot"), {
      "revision": revision.to_double(),
      "value": { "status": "running" },
    })
    assert_eq(owner_observation_field(reply, "consistency"), "non_atomic")
    assert_eq(owner_observation_field(reply, "ordering"), "owner_local")
    assert_eq(owner_observation_get(reply, "revision"), None)
    let history = owner_observation_field(effect, "history")
    assert_eq(owner_observation_field(history, "kind"), "page")
    (reply, history)
  }
  let (_, first) = observe(7L)
  let cursor = owner_observation_field(first, "cursor")
  request["cursors"] = [cursor]
  let (advanced, page) = observe(9L)
  assert_eq(owner_observation_get(advanced, "unmatchedCursors"), None)
  assert_eq(owner_observation_field(page, "entries"), [])
  // A cursor for a different stream is unavailable without disclosing why.
  let foreign : Json = {
    "owner": {
      "kind": "effect",
      "scopeCid": prepared.entries[0].logical_request_scope_cid,
      "streamCid": "sha256:" + "e".repeat(64),
    },
    "value": "foreign",
  }
  request["cursors"] = [foreign]
  let (unbound, retained) = observe(9L)
  assert_eq(owner_observation_field(unbound, "unmatchedCursors"), [
    { "index": 0, "kind": "unavailable" },
  ])
  assert_eq(owner_observation_field(retained, "entries"), [
    { "revision": 1, "entryCid": prepared.entries[0].cid, "state": "prepared" },
  ])
}

///|
test "An Effect page cannot advance a cursor past a different advertised head" {
  let (_, prepared, _, _) = direct_effect_test_plan()
  let stream = client_effect_owner_inventory(prepared.entries[:], 65536).streams[0]
  let after = Json::null()
  let page = stream.history(after, 1, 65536)
  assert_true(owner_history_page(page, after, 1) is Some(_))
  guard page is Object(fields) else { fail("expected an Effect page") }
  fields["head"] = { "revision": 1, "entryCid": "sha256:" + "2".repeat(64) }
  assert_eq(owner_history_page(page, after, 1), None)
}
