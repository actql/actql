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

///|
test "credential headers share final origin fields across wire and Node observations" {
  let declared = credential_response_header_names(["etag", "link"]).unwrap()
  let capture = declared.capture()
  for
    line in [
      b"HTTP/1.1 103 Early Hints\r\n", b"Link: early\r\n", b"\r\n", b"HTTP/1.1 200 OK\r\n",
      b"ETag: first \t\r\n", b"etag: duplicate\r\n", b"LINK: page1\r\n", b" \tpart  \r\n",
      b"link: page2\r\n", b"\r\n", b"Link: trailer\r\n",
    ] {
    capture.accept(line)
  }
  let native = capture.observed().unwrap()
  let node = declared
    .observe_fields([
      ("ETag", "first"),
      ("etag", "duplicate"),
      ("LINK", "page1 part"),
      ("link", "page2"),
    ])
    .unwrap()
  for observed in [native, node] {
    assert_eq(observed.length(), 2)
    assert_eq(observed[0].value, "first")
    assert_eq(observed[0].occurrences, 2)
    assert_eq(observed[1].value, "page1 part, page2")
    assert_eq(observed[1].occurrences, 2)
  }
}

///|
test "native credential capture refuses embedded NUL in a declared field" {
  let capture = credential_response_header_names(["etag"]).unwrap().capture()
  capture.accept(b"HTTP/1.1 200 OK\r\n")
  capture.accept(b"ETag: cannot\x00be truncated\r\n")
  assert_true(capture.observed() is None)
}

///|
test "combined fields retain Link lists, single opaque tags and complete retry dates" {
  let names = credential_response_header_names(["link", "etag", "retry-after"]).unwrap()
  let links = "</items?page=2>; rel=\"next\", </items?page=5>; rel=\"last\""
  let date = "Sat, 01 Jan 2000 00:00:00 GMT"
  let observed = names
    .observe_fields(
      [("Link", links), ("ETag", "W/\"a,b\""), ("Retry-After", date)],
      combined=true,
    )
    .unwrap()
  assert_eq(observed.map(h => h.value), [links, "W/\"a,b\"", date])
  assert_eq(retry_after_delay_ms(observed, 946684799000L), Some(1000L))
  for
    entry in [
      ("etag", "\"a\", \"b\""),
      ("retry-after", "1, 4"),
      ("retry-after", date + ", 4"),
      ("retry-after", date + ", " + date),
    ] {
    assert_true(names.observe_fields([entry], combined=true) is None)
  }
}
