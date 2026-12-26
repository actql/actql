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
    4096,
    64,
    8,
    false,
    false,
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
    4096,
    64,
    8,
    false,
    false,
  ).unwrap()
  let absent = (file_effect_codec.preview_request)(
    "binding",
    "mapping",
    Json::string("row"),
    {},
    {},
    "version",
    4096,
    64,
    8,
    false,
    false,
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
    (file_effect_codec.outcome)(identity, Some(key), 4096, 64, 8),
    Some(expected),
  )
  assert_eq(
    (file_effect_codec.outcome)(
      identity,
      Some(key),
      expected.length() - 1,
      64,
      8,
    ),
    None,
  )
  assert_eq(
    (file_effect_codec.outcome)("west", None, 4096, 64, 8),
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
    4096,
    64,
    8,
    false,
    true,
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
    4096,
    64,
    8,
    false,
    false,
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
      4096,
      64,
      8,
      false,
      true,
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
      4096,
      64,
      8,
      false,
      true,
    )
    is Err(_),
  )
}

///|
test "the registered delete codec omits a value and refuses conflicting insert data" {
  let request = file_effect_codec.preview_request
  let before : Json = { "id": "A" }
  let expected =
    #|{"before":{"id":"A"},"binding":"binding","mapping":"mapping","target":"A","version":"v"}
  let bytes = expected.length()
  assert_eq(
    request(
      "binding",
      "mapping",
      "A",
      Json::null(),
      before,
      "v",
      bytes,
      32,
      8,
      true,
      false,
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
      bytes - 1,
      32,
      8,
      true,
      false,
    )
    is Err(_),
  )
  assert_true(
    request(
      "binding", "mapping", "A", before, before, "v", 4096, 32, 8, true, false,
    )
    is Err(_),
  )
  assert_true(
    request(
      "binding",
      "mapping",
      ["A"],
      before,
      Json::null(),
      "",
      4096,
      32,
      8,
      true,
      true,
    )
    is Err(_),
  )
}
