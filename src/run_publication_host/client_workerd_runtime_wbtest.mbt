///|
test "Workerd checks every linked original without granting a native runtime" {
  let source = "a".repeat(40)
  let json = runtime_test_manifest(platform="workerd")
  guard json is Object(root) else { abort("runtime") }
  root["libraries"] = Json::array([])
  root["licenses"] = Json::array([])
  guard root.get("assets") is Some(Array(members)) else { abort("assets") }
  let (query, evidence) = workerd_query_originals()
  for (role, wire) in [("query", query), ("query-evidence", evidence)] {
    let bytes = @utf8.encode(wire)
    members.push(
      product_object([
        ("role", Json::string(role)),
        ("path", Json::string("data/" + role + ".json")),
        ("bytes", Json::number(bytes.length().to_double())),
        ("sha256", Json::string(@sha.hex(bytes))),
      ]),
    )
  }
  let original = json.stringify()
  let digest = @sha.hex(@utf8.encode(original))
  let admitted = admit_client_workerd_runtime(original, source, digest).unwrap()
  assert_eq(admitted.wire, original)
  assert_eq(admitted.query_contracts, (query, evidence))
  assert_true(
    admit_client_native_local_runtime(original, source, "workerd", digest)
    is Err(InvalidIdentity),
  )
  assert_true(
    admit_client_workerd_runtime(original, "b".repeat(40), digest)
    is Err(InvalidIdentity),
  )
  assert_true(
    admit_client_workerd_runtime(original + " ", source, digest)
    is Err(InvalidIdentity),
  )
  let admit = fn() {
    let wire = json.stringify()
    admit_client_workerd_runtime(wire, source, @sha.hex(@utf8.encode(wire)))
  }
  for entry in members {
    guard entry is Object(fields) else { abort("member") }
    let hash = fields.get("sha256").unwrap()
    fields["sha256"] = Json::string("0".repeat(64))
    assert_true(admit() is Err(InvalidMember))
    fields["sha256"] = hash
  }
  root["platform"] = Json::string("linux-x64-gnu")
  assert_true(
    runtime_test_admit(json, platform="linux-x64-gnu") is Err(InvalidManifest),
  )
  assert_true(admit() is Err(InvalidIdentity))
  root["platform"] = Json::string("workerd")
  root["libraries"] = Json::array([Json::string("sqlite")])
  assert_true(admit() is Err(InvalidManifest))
  root["libraries"] = Json::array([])
  ignore(members.pop())
  assert_true(admit() is Err(InvalidClosure))
  ignore(members.pop())
  assert_true(admit() is Err(InvalidMember))
}
