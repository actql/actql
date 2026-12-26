///|
test "Native saved file request measures the same original canonical subtrees before text construction" {
  let before = @canonical.from_json(
    { "id": "e\u0301", "Name": "日😀" },
    64,
    8,
    4096,
    data_keys=true,
  )
  let target = @canonical.from_json("row", 64, 8, 4096, data_keys=true)
  let value = @canonical.from_json(
    { "NextStep": "a\n\"\\b", "metadata": [1, 2] },
    64,
    8,
    4096,
    data_keys=true,
  )
  let measure = @encode.measuring_writer(4096, 64, 8)
  emit_file_request(
    measure,
    "binding",
    "mapping",
    target,
    Some(value),
    before,
    "version",
  )
  let (bytes, nodes, depth) = @encode.finish_measurement_usage(measure)
  let wire = file_request_wire(
    "binding",
    "mapping",
    target,
    Some(value),
    before,
    "version",
    4096,
    64,
    8,
  ).unwrap()
  assert_eq(
    wire, "{\"before\":{\"Name\":\"日😀\",\"id\":\"e\u0301\"},\"binding\":\"binding\",\"mapping\":\"mapping\",\"target\":\"row\",\"value\":{\"NextStep\":\"a\\n\\\"\\\\b\",\"metadata\":[1,2]},\"version\":\"version\"}",
  )
  assert_eq(bytes, @utf8.encode(wire).length())
  assert_eq(nodes, 13)
  assert_eq(depth, 3)
  assert_true(bytes < 4096)
  assert_true(
    file_request_wire(
      "binding",
      "mapping",
      target,
      Some(value),
      before,
      "version",
      bytes - 1,
      64,
      8,
    )
    is Err(_),
  )
  let removal = file_request_wire(
    "binding",
    "mapping",
    target,
    None,
    before,
    "version",
    4096,
    64,
    8,
  ).unwrap()
  let expected =
    #|{"before":{"Name":"日😀","id":"é"},"binding":"binding","mapping":"mapping","target":"row","version":"version"}
  assert_eq(removal, expected)
  let measuring_removal = @encode.measuring_writer(4096, 64, 8)
  emit_file_request(
    measuring_removal,
    "binding",
    "mapping",
    target,
    None,
    before,
    "version",
  )
  let (delete_bytes, _, _) = @encode.finish_measurement_usage(measuring_removal)
  assert_eq(delete_bytes, @utf8.encode(expected).length())
  assert_true(
    file_request_wire(
      "binding",
      "mapping",
      target,
      None,
      before,
      "version",
      delete_bytes - 1,
      64,
      8,
    )
    is Err(_),
  )
}

///|
test "Native saved file create request uses the assigned key without a before image or version" {
  let value = @canonical.from_json(
    { "Name": "日😀" },
    8,
    3,
    256,
    data_keys=true,
  )
  let key = "33cbd34e407306183290fe3d37d1093e2abe0f21521250a9cc587293255f5743"
  let expected = "{\"binding\":\"binding\",\"mapping\":\"mapping\",\"target\":\"" +
    key +
    "\",\"value\":{\"Name\":\"日😀\"}}"
  let bytes = @utf8.encode(expected).length()
  let result = file_insert_request_wire(
    "binding",
    "mapping",
    key,
    value,
    bytes,
    8,
    3,
    ordered_target=None,
  )
  assert_eq(result.unwrap(), expected)
  assert_true(
    file_insert_request_wire(
      "binding",
      "mapping",
      key,
      value,
      bytes - 1,
      8,
      3,
      ordered_target=None,
    )
    is Err(_),
  )
}

///|
test "Native ordered file insert request keeps a bounded typed array without a before image" {
  let key = @canonical.from_json(
    ["west", "9223372036854775807"],
    16,
    4,
    256,
    data_keys=true,
  )
  let value = @canonical.from_json(
    { "Name": "日" },
    16,
    4,
    256,
    data_keys=true,
  )
  let expected =
    #|{"binding":"binding","mapping":"mapping","target":["west","9223372036854775807"],"value":{"Name":"日"}}
  let bytes = @utf8.encode(expected).length()
  let request = (limit, target) => {
    file_insert_request_wire(
      "binding",
      "mapping",
      "",
      value,
      limit,
      16,
      4,
      ordered_target=Some(target),
    )
  }
  assert_eq(request(bytes, key).unwrap(), expected)
  assert_true(request(bytes - 1, key) is Err(_))
  assert_true(request(bytes, value) is Err(_))
}

///|
test "Native file CREATE preview binds duplicate values to distinct original insert requests" {
  let after =
    #|{"state":"present","value":{"group":"inserted","value":null}}
  let rows = @publication.derive_effect_create_row_inventory(
    [after, after],
    2,
    4096,
    64,
    8,
  ).unwrap()
  let original : @installed_effect.InstalledFileEffectCreateIdentity = {
    run_definition_cid: "sha256:" + "b".repeat(64),
    installation_cid: "sha256:" + "a".repeat(64),
    effect_identity_cid: "sha256:" + "c".repeat(64),
    mapping_cid: "sha256:" + "d".repeat(64),
  }
  let pending = "sha256:" + "0".repeat(64)
  // Independent SHA-256 vectors for the four-field physical requests.
  let requests = [
    "sha256:23a00a374859db7ccb0c94132175f032c8028b8036c329a8a8e62b1f51009056", "sha256:49fb10fef1da246e539ca472e1217ea4e8905c623779be4421a728171be86dc7",
  ]
  // Independent storage keys from the original create-key preimages.
  let keys = [
    "973740aaf232245c9e8f35a268d6e76efee6a8f11132ce710797c17594c80824", "d70eeda4a220489fc61367246147375979a9ca8b51d5f3e0eeb761d2f93ea44e",
  ]
  for index, (_, correlation) in rows {
    let { change, request_cid, storage_key, } = (file_effect_codec.create_preview)(
      @json.parse(after),
      @json.parse(correlation),
      original,
      pending,
      file_projection_test_limits,
    ).unwrap()
    assert_eq(request_cid, requests[index])
    assert_eq(storage_key, keys[index])
    guard change is Object(fields) else { fail("Expected a CREATE row") }
    assert_eq(fields["before"], { "state": "absent" })
    assert_eq(fields["target_guard"], { "state": "not_applicable" })
    assert_eq(fields["after"], @json.parse(after))
    assert_eq(fields["intended_changes"], fields["after"])
    let expected : Json = {
      "content_cid": "sha256:b4be31ec2536048c8e50bc1e32a84ec7c891a944e6c18c4253b166abd6eb000b",
      "occurrence": Json::number(index.to_double()),
    }
    assert_eq(fields["target_row_identity"], expected)
  }
}
