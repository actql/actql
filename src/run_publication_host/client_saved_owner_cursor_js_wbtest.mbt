///|
type OwnerCursorTestKeys

///|
extern "js" fn owner_cursor_test_keys() -> OwnerCursorTestKeys =
  #| () => process.getBuiltinModule('node:crypto').generateKeyPairSync('ed25519')

///|
extern "js" fn OwnerCursorTestKeys::sign(self : Self, claim : Bytes) -> String =
  #| (keys, claim) => process.getBuiltinModule('node:crypto')
  #|   .sign(null, claim, keys.privateKey).toString('base64url')

///|
extern "js" fn OwnerCursorTestKeys::verify(
  self : Self,
  claim : Bytes,
  signature : Bytes,
) -> Bool =
  #| (keys, claim, signature) => process.getBuiltinModule('node:crypto')
  #|   .verify(null, claim, keys.publicKey, signature)

///|
fn saved_owner_test_cursor_key(
  keys : OwnerCursorTestKeys,
) -> ClientSavedOwnerCursorKey {
  {
    sign: bytes => Some(keys.sign(bytes)),
    verify: (bytes, seal) => {
      let signature = @base64.decode(seal, url_safe=true) catch {
        _ => return false
      }
      signature.length() == 64 &&
      @base64.encode(signature, padding=false, url_safe=true) == seal &&
      keys.verify(bytes, signature)
    },
  }
}

///|
test "Saved Owner retains the same authenticated cursor prefix and rejects foreign and expired claims" {
  let (run, prepared, _, _) = direct_effect_test_plan()
  let authority = "sha256:" + "a".repeat(64)
  let definition = @publication.publication_contract_identity(run.definition)
  let namespace_id = "namespace-e\u0301"
  let run_ref : Json = {
    "namespaceId": namespace_id,
    "authorityScopeCid": authority,
    "runDefinitionCid": definition,
  }
  let keys = owner_cursor_test_keys()
  let request : Map[String, Json] = {
    "ref": run_ref,
    "maxEntries": 1,
    "maxWireBytes": 65536,
  }
  let observe = now => {
    let reply = client_saved_owner_observations(
      Json::object(request),
      { "status": "running" },
      7L,
      prepared.entries[:],
      now,
      Some(saved_owner_test_cursor_key(keys)),
    ).unwrap()
    @json.parse(reply)
  }
  let reply = observe(1000.0)
  assert_eq(owner_observation_field(reply, "consistency"), "non_atomic")
  assert_eq(owner_observation_field(reply, "ordering"), "owner_local")
  assert_eq(owner_observation_field(reply, "ref"), run_ref)
  assert_eq(owner_observation_get(reply, "revision"), None)
  guard owner_observation_field(reply, "owners") is Array([run_view, effect]) else {
    fail("expected the saved Run and Effect observations")
  }
  assert_eq(owner_observation_field(run_view, "history"), {
    "kind": "not_provided",
  })
  assert_eq(owner_observation_field(run_view, "snapshot"), {
    "revision": 7,
    "value": { "status": "running" },
  })
  let history = owner_observation_field(effect, "history")
  assert_eq(owner_observation_field(history, "entries"), [
    { "revision": 1, "entryCid": prepared.entries[0].cid, "state": "prepared" },
  ])
  let cursor = owner_observation_field(history, "cursor")
  guard owner_observation_field(cursor, "value") is String(token) else {
    fail("expected the saved cursor")
  }
  let owner = owner_observation_field(cursor, "owner")
  let owner_key = owner_observation_key(owner)
  let position = signed_saved_owner_position(
    token,
    run_ref,
    owner_key,
    300999.0,
    saved_owner_test_cursor_key(keys),
  ).unwrap()
  assert_eq(owner_observation_field(position, "revision"), 1)
  let expiry = 301000.0
  assert_eq(
    signed_saved_owner_position(
      token,
      run_ref,
      owner_key,
      expiry,
      saved_owner_test_cursor_key(keys),
    ),
    Err("cursor_expired"),
  )
  request["cursors"] = Json::array([cursor])
  for _ in 0..<2 {
    guard owner_observation_field(observe(300999.0), "owners")
      is Array([_, view]) else {
      fail("expected the same Effect Owner")
    }
    assert_true(
      owner_observation_field(
        owner_observation_field(view, "history"),
        "entries",
      )
      is Array([]),
    )
  }
  let other = "sha256:" + "e".repeat(64)
  let foreign_ref = (field, value) => {
    let fields = {
      "namespaceId": Json::string(namespace_id),
      "authorityScopeCid": Json::string(authority),
      "runDefinitionCid": Json::string(definition),
    }
    fields[field] = Json::string(value)
    Json::object(fields)
  }
  for
    requested in [
      foreign_ref("namespaceId", "namespace-é"),
      foreign_ref("authorityScopeCid", other),
      foreign_ref("runDefinitionCid", other),
    ] {
    assert_eq(
      signed_saved_owner_position(
        token,
        requested,
        owner_key,
        expiry,
        saved_owner_test_cursor_key(keys),
      ),
      Err("cursor_mismatch"),
    )
  }
  request["ref"] = foreign_ref("runDefinitionCid", other)
  guard owner_observation_field(observe(1001.0), "owners") is Array([_, view]) else {
    fail("expected the same Effect snapshot with no matching cursor")
  }
  assert_eq(owner_observation_field(view, "history"), {
    "kind": "cursor_mismatch",
  })
  assert_eq(
    owner_observation_field(view, "snapshot"),
    owner_observation_field(effect, "snapshot"),
  )
  guard owner is Object(fields) else {
    fail("expected the Effect Owner identity")
  }
  for
    (field, value) in [
      ("kind", "delivery"),
      ("scopeCid", other),
      ("streamCid", other),
    ] {
    let changed = fields.copy()
    changed[field] = Json::string(value)
    assert_eq(
      signed_saved_owner_position(
        token,
        run_ref,
        owner_observation_key(Json::object(changed)),
        expiry,
        saved_owner_test_cursor_key(keys),
      ),
      Err("cursor_mismatch"),
    )
  }
  guard token.split(".").collect() is [body, seal] else {
    fail("expected a signed token")
  }
  let claim = @json.parse(@utf8.decode(@base64.decode(body, url_safe=true)))
  guard claim is Object(fields) else { fail("expected a signed claim") }
  fields["position"] = { "generation": other, "revision": 2, "entryCid": other }
  let altered = @base64.encode(
    @utf8.encode(claim.stringify()),
    padding=false,
    url_safe=true,
  )
  for
    invalid in [
      body.to_owned(),
      altered + "." + seal.to_owned(),
      token + "x",
      "x".repeat(8193),
    ] {
    assert_eq(
      signed_saved_owner_position(
        invalid,
        run_ref,
        owner_key,
        1001.0,
        saved_owner_test_cursor_key(keys),
      ),
      Err("cursor_mismatch"),
    )
  }
  assert_eq(
    signed_saved_owner_position(
      token,
      run_ref,
      owner_key,
      1001.0,
      saved_owner_test_cursor_key(owner_cursor_test_keys()),
    ),
    Err("cursor_mismatch"),
  )
}
