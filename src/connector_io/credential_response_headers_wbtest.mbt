///|
test "credential response observation retains declared order and original multiplicities" {
  let names = [
    "retry-after", "etag", "x-ratelimit-remaining", "content-encoding",
  ]
  let declaration = credential_response_header_names(names).unwrap()
  names[0] = "authorization"
  let projected = declaration.names()
  projected[0] = "set-cookie"
  let observed = declaration
    .observe([
      (3, "identity"),
      (1, "first"),
      (1, "second"),
      (0, "30"),
      (3, "gzip"),
      (0, "50"),
    ])
    .unwrap()
  assert_eq(
    observed.map(field => (field.name, field.value, field.occurrences)),
    [
      ("retry-after", "30", 2),
      ("etag", "first", 2),
      ("content-encoding", "identity, gzip", 2),
    ],
  )
  assert_true(declaration.observe([(4, "unexpected")]) is None)
  assert_true(declaration.observe([(-1, "unexpected")]) is None)
}

///|
test "credential response observation refuses values and totals beyond their UTF-8 extents" {
  let names = Array::makei(9, index => "x-\{index}")
  let declaration = credential_response_header_names(names).unwrap()
  let maximum = "é".repeat(512)
  let admitted = Array::makei(8, index => (index, maximum))
  assert_true(declaration.observe(admitted) is Some(_))
  admitted.push((8, "x"))
  assert_true(declaration.observe(admitted) is None)
  assert_true(declaration.observe([(0, maximum + "x")]) is None)
  assert_true(declaration.observe([(0, maximum), (0, "")]) is None)
}
