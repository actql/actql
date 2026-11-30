///|
test "Common read codec preserves original Native key bytes and independent CID" {
  let wire = encode_client_local_read_preimage([
    ("account_configuration_cid", Text("ctx")),
    ("adoption_cid", Text("adoption")),
  ]).unwrap()
  assert_eq(
    wire, "{\"account_configuration_cid\":\"ctx\",\"adoption_cid\":\"adoption\"}",
  )
  assert_eq(
    "sha256:" + @sha.hex(@utf8.encode(wire)),
    "sha256:407392a85e946d47afdce28c156c231dc242bdbc44d648707323571ccc0da8ce",
  )
}

///|
test "Common read codec keeps original ordered key and output refusals" {
  for
    fields in [
      [
        ("adoption_cid", Text("adoption")),
        ("account_configuration_cid", Text("ctx")),
      ],
      [("b", Text("x")), ("a", Text("y"))],
      [("a", Text("x")), ("a", Text("y"))],
      [(String::from_array([(0xd800).unsafe_to_char()]), Text("x"))],
    ] {
    assert_true(encode_client_local_read_preimage(fields) is Err(Encoding))
  }
  assert_true(
    encode_client_local_read_preimage([("a", Text("x".repeat(16384)))])
    is Err(CapacityExceeded),
  )
}

///|
test "Common read codec preserves SDK purpose sink Unicode CRLF and all value families" {
  let wire = encode_client_local_read_preimage([
    ("decisions", AllowedReads("answer")),
    ("domain", Text("python_local_read.egress_admission")),
    ("max_bytes", Quantity(65536)),
    ("policies", Texts(["sha256:" + "a".repeat(64)])),
    ("purpose", Text("python-local-read")),
    ("sink", Text("sdk-rows")),
    ("unicode", Text("e\u{0301}\r\n😀")),
  ]).unwrap()
  // Independently encoded/hashes of literal fixtures, not copied from Core.
  assert_eq(
    wire, "{\"decisions\":[{\"operation\":\"read\",\"outcome\":\"allow\",\"resource\":\"run\"},{\"operation\":\"read\",\"outcome\":\"allow\",\"resource\":\"result/answer\"}],\"domain\":\"python_local_read.egress_admission\",\"max_bytes\":65536,\"policies\":[\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\"],\"purpose\":\"python-local-read\",\"sink\":\"sdk-rows\",\"unicode\":\"é\\r\\n😀\"}",
  )
  assert_eq(
    @sha.hex(@utf8.encode(wire)),
    "ce4d4467bafb2a9bee5f79e535486496d7ace3711e7bd738404c89f668c99ba9",
  )
}

///|
test "original read dependencies are saved metadata without replacing body or expiry" {
  let profile = client_local_run_policy_profile(product_common_test_originals()).unwrap()
  let original = admit_client_local_run_policy_original(
    @utf8.encode(local_run_policy_packet_fixture),
    profile,
    local_run_policy_packet_reference(),
    local_run_policy_packet_request(),
    local_run_policy_packet_definition(),
    "sha256:" + "a".repeat(64),
    "sha256:" + "f".repeat(64),
  ).unwrap()
  assert_eq(
    client_local_run_policy_original_read_dependencies(original).unwrap(),
    ("sha256:" + "a".repeat(64), "sha256:" + "f".repeat(64)),
  )
  assert_eq(
    client_local_run_policy_original_read_expires_at(original),
    "2026-10-14T00:00:00.001Z",
  )
  assert_eq(
    client_local_run_policy_original_body(original),
    @utf8.encode(local_run_policy_packet_fixture),
  )
}

///|
test "read evidence shares the original closed UTF-8 wire and body limit" {
  let actual = encode_client_local_read_evidence_body(
    "{\"logical_request_scope_cid\":\"scope\"}", "auth\n\"host\"", "上限", "egress",
  ).unwrap()
  let expected =
    #|{"authorization_context":"auth\n\"host\"","data_ceiling":"上限","egress_admission":"egress","request":"{\"logical_request_scope_cid\":\"scope\"}"}
  assert_eq(actual, @utf8.encode(expected))
  assert_true(
    encode_client_local_read_evidence_body("scope", "x".repeat(65536), "", "")
    is Err(CapacityExceeded),
  )
}

///|
test "SDK read preimages preserve the original three wire bodies and identities" {
  let policy = "sha256:" + "b".repeat(64)
  let selection = @publication.issue_local_sdk_result_read_selection(
    "sha256:" + "a".repeat(64),
    policy,
  ).unwrap()
  let actual = encode_client_local_sdk_read_preimages(selection, {
    account_configuration_cid: "account-é",
    adoption_cid: "adopt",
    attempt_id: "attempt-1",
    authority_scope_cid: "scope",
    resource: "result",
    original_request_scope_cid: "request",
    result_name: "answer",
    run_definition_cid: "run-def",
    effective_data_policy_cid: policy,
    expires_at: "2026-10-14T00:00:00.001Z",
    material_generation_cid: "material",
    public_index_entry_cid: "index",
    result_artifact_cid: "artifact",
    result_definition_cid: "result-def",
    result_manifest_cid: "manifest",
  }).unwrap()
  // Wire bodies and SHA-256 are independent fixed vectors.
  let authorization =
    #|{"account_configuration_cid":"account-é","adoption_cid":"adopt","attempt_id":"attempt-1","authority_scope_cid":"scope","connection":"local","decisions":[{"operation":"read","outcome":"allow","resource":"run"},{"operation":"read","outcome":"allow","resource":"result"}],"domain":"python_local_read.authorization_context","format":"jsonl","original_request_scope_cid":"request","principal_id":"local-cli","purpose":"python-local-read","read_original_cid":"sha256:f88b1052c856579cd0d411eeb2de08f2f341d0467999056eda167d00488b751d","result_name":"answer","run_definition_cid":"run-def"}
  assert_eq(
    actual.authorization,
    (
      authorization, "sha256:f96627e2d1f5e70d42dbfea19c8a3c508e4d73f19afa4397eebab8a81c5416fd",
    ),
  )
  let ceiling =
    #|{"data_policy_cids":["sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"],"domain":"python_local_read.data_ceiling","expires_at":"2026-10-14T00:00:00.001Z","max_bytes":65536,"max_uses":1,"read_original_cid":"sha256:f88b1052c856579cd0d411eeb2de08f2f341d0467999056eda167d00488b751d"}
  assert_eq(
    actual.ceiling,
    (
      ceiling, "sha256:076c85530848660afbcde4f9978d0514e8517233f0b913019d91999c56022660",
    ),
  )
  let egress =
    #|{"attempt_id":"attempt-1","authority_scope_cid":"scope","authorization_context_cid":"sha256:f96627e2d1f5e70d42dbfea19c8a3c508e4d73f19afa4397eebab8a81c5416fd","data_ceiling_cid":"sha256:076c85530848660afbcde4f9978d0514e8517233f0b913019d91999c56022660","domain":"python_local_read.egress_admission","effective_data_policy_cid":"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","expires_at":"2026-10-14T00:00:00.001Z","format":"jsonl","material_generation_cid":"material","max_bytes":65536,"max_uses":1,"principal_id":"local-cli","public_index_entry_cid":"index","purpose":"python-local-read","read_original_cid":"sha256:f88b1052c856579cd0d411eeb2de08f2f341d0467999056eda167d00488b751d","result_artifact_cid":"artifact","result_definition_cid":"result-def","result_manifest_cid":"manifest","result_name":"answer","run_definition_cid":"run-def","sink":"sdk-rows"}
  assert_eq(
    actual.egress,
    (
      egress, "sha256:6c96fdb9ef77f898e7993cfe7d841ce0aebcd2faa05016fa37b93f7c9852a4e2",
    ),
  )
}
