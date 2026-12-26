///|
let file_projection_test_limits : @checkpoint.WireLimits = {
  max_wire_bytes: 4096,
  max_nodes: 64,
  max_depth: 8,
}

///|
// Independent literal six-field JSON preimage; not a target observation or ACK.
test "Native warm and saved Mock request projection preserves the complete original" {
  let actual = (file_effect_codec.preview_request)(
    "sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa",
    "sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb",
    Json::string("row-1"),
    {
      "NextStep": Json::string("e\u{0301}\r\nnext"),
      "StageName": Json::string("Negotiation"),
    },
    {
      "Id": Json::string("row-1"),
      "NextStep": Json::null(),
      "StageName": Json::string("Proposal"),
    },
    "sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc",
    file_projection_test_limits,
    Update,
  ).unwrap()
  assert_eq(
    actual, "{\"before\":{\"Id\":\"row-1\",\"NextStep\":null,\"StageName\":\"Proposal\"},\"binding\":\"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\",\"mapping\":\"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\",\"target\":\"row-1\",\"value\":{\"NextStep\":\"é\\r\\nnext\",\"StageName\":\"Negotiation\"},\"version\":\"sha256:cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc\"}",
  )
  assert_eq(
    @sha.text_hex(actual).unwrap(),
    "fdbcec5d66a4062a94e1965de632b43f931d2586cb06a17f2a43fdc1edc8eca1",
  )
}

///|
test "Native Mock request projection preserves explicit null and omitted fields distinctly" {
  let present = (file_effect_codec.preview_request)(
    "binding",
    "mapping",
    Json::string("row"),
    { "field": Json::null() },
    {},
    "version",
    file_projection_test_limits,
    Update,
  ).unwrap()
  let absent = (file_effect_codec.preview_request)(
    "binding",
    "mapping",
    Json::string("row"),
    {},
    {},
    "version",
    file_projection_test_limits,
    Update,
  ).unwrap()
  assert_true(present != absent)
  assert_eq(
    present, "{\"before\":{},\"binding\":\"binding\",\"mapping\":\"mapping\",\"target\":\"row\",\"value\":{\"field\":null},\"version\":\"version\"}",
  )
}

///|
test "Native saved Mock outcomes retain the ordered file key as an array" {
  let key = @canonical.from_json(
    ["west", "9223372036854775807"],
    64,
    8,
    4096,
    data_keys=true,
  )
  let expected =
    #|{"result":{"id":["west","9223372036854775807"]},"state":"applied"}
  let identity = "[\"west\",\"9223372036854775807\"]"
  assert_eq(
    (file_effect_codec.outcome)(
      identity,
      Some(key),
      file_projection_test_limits,
    ),
    Some(expected),
  )
  assert_eq(
    (file_effect_codec.outcome)(identity, Some(key), {
      ..file_projection_test_limits,
      max_wire_bytes: expected.length() - 1,
    }),
    None,
  )
  assert_eq(
    (file_effect_codec.outcome)("west", None, file_projection_test_limits),
    Some("{\"result\":{\"id\":\"west\"},\"state\":\"applied\"}"),
  )
}

///|
test "Native UPSERT request differentiates completed absence from the guarded original row" {
  let identity : Json = ["west", "9223372036854775807"]
  let value : Json = { "Name": "After" }
  let absent = (file_effect_codec.preview_request)(
    "binding",
    "mapping",
    identity,
    value,
    Json::null(),
    "",
    file_projection_test_limits,
    Insert,
  ).unwrap()
  assert_eq(
    absent, "{\"binding\":\"binding\",\"mapping\":\"mapping\",\"target\":[\"west\",\"9223372036854775807\"],\"value\":{\"Name\":\"After\"}}",
  )
  let present = (file_effect_codec.preview_request)(
    "binding",
    "mapping",
    identity,
    value,
    { "Name": "Before" },
    "version",
    file_projection_test_limits,
    Update,
  ).unwrap()
  assert_eq(
    present, "{\"before\":{\"Name\":\"Before\"},\"binding\":\"binding\",\"mapping\":\"mapping\",\"target\":[\"west\",\"9223372036854775807\"],\"value\":{\"Name\":\"After\"},\"version\":\"version\"}",
  )
  assert_true(
    (file_effect_codec.preview_request)(
      "binding",
      "mapping",
      identity,
      value,
      Json::null(),
      "version",
      file_projection_test_limits,
      Insert,
    )
    is Err(_),
  )
  assert_true(
    (file_effect_codec.preview_request)(
      "binding",
      "mapping",
      Json::string("west"),
      value,
      Json::null(),
      "",
      file_projection_test_limits,
      Insert,
    )
    is Err(_),
  )
}

///|
test "the registered delete codec omits values and rejects a supplied value" {
  let request = file_effect_codec.preview_request
  let before : Json = { "id": "A" }
  let expected =
    #|{"before":{"id":"A"},"binding":"binding","mapping":"mapping","target":"A","version":"v"}
  let bytes = expected.length()
  let limits : @checkpoint.WireLimits = {
    max_wire_bytes: bytes,
    max_nodes: 32,
    max_depth: 8,
  }
  assert_eq(
    request(
      "binding",
      "mapping",
      "A",
      Json::null(),
      before,
      "v",
      limits,
      Delete,
    ).unwrap(),
    expected,
  )
  assert_true(
    request(
      "binding",
      "mapping",
      "A",
      Json::null(),
      before,
      "v",
      { ..limits, max_wire_bytes: bytes - 1, },
      Delete,
    )
    is Err(_),
  )
  assert_true(
    request(
      "binding",
      "mapping",
      "A",
      before,
      before,
      "v",
      { ..limits, max_wire_bytes: 4096, },
      Delete,
    )
    is Err(_),
  )
}
