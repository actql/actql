///|
test "credential request target admits the exact bounded path and query" {
  assert_true(valid_credential_request_target("/"))
  assert_true(
    valid_credential_request_target("/api/search?q=%2f%20&cursor=A%2B"),
  )
  let target = "/?q=" + "a".repeat(2044)
  assert_true(valid_credential_request_target(target))
  assert_false(valid_credential_request_target(target + "a"))
  for
    refused in [
      "", "//example.test", "https://example.test/x", "/a#fragment", "/a\\b", "/a?x= ",
      "/a?x=\n", "/a?x=\u{0}", "/a?x=é", "/a?x=%", "/a?x=%0", "/a?x=%0z",
    ] {
    assert_false(valid_credential_request_target(refused))
  }
}

///|
test "credential query construction preserves ordered encoding and the whole target budget" {
  let path = "/items"
  let query = [("key", "é/😀!'()*"), ("key", "a b,c"), ("empty", "")]
  let expected = "/items?key=%C3%A9%2F%F0%9F%98%80%21%27%28%29%2A&key=a%20b%2Cc&empty="
  assert_eq(
    credential_query_target(path, query[:], expected.length()).unwrap().text(),
    expected,
  )
  assert_true(
    credential_query_target(path, query[:], expected.length() - 1) is None,
  )
  assert_true(credential_query_target(path, [("", "value")], 2048) is None)
  let exact = "/items?key=original%2b"
  assert_eq(
    credential_query_target(exact, [], exact.length()).unwrap().text(),
    exact,
  )
  assert_true(credential_query_target(exact, query[:], 2048) is None)
  assert_true(credential_query_target(path, [], path.length() - 1) is None)
  let full = [("q", "a".repeat(2039))]
  assert_eq(
    credential_query_target(path, full[:], 2049).unwrap().text().length(),
    2048,
  )
  assert_true(
    credential_query_target(path, [("q", "a".repeat(2040))], 2049) is None,
  )
}

///|
test "credential request bytes retain the operation bounds and the whole transport ceiling" {
  assert_true(valid_credential_request_bytes(Get, 0, 0))
  assert_false(valid_credential_request_bytes(Get, 1, 1024))
  assert_false(valid_credential_request_bytes(Delete, 1, 1024))
  assert_true(valid_credential_request_bytes(Post, 0, 0))
  assert_true(valid_credential_request_bytes(Patch, 10, 10))
  assert_false(valid_credential_request_bytes(Patch, 11, 10))
  assert_true(valid_credential_request_bytes(Put, 1048576, 1048576))
  assert_false(valid_credential_request_bytes(Put, 1048577, 1048577))
  assert_false(valid_credential_request_bytes(Post, 0, 1048577))
  assert_false(valid_credential_request_bytes(Post, -1, 20))
  assert_false(valid_credential_request_bytes(Post, 0, -1))
}

///|
test "credential header declarations preserve both reserve and size checks" {
  assert_true(
    admit_credential_request_headers([
      ("accept", "application/json"),
      ("x-provider", "a b"),
    ])
    is Ok(_),
  )
  let name = "x".repeat(64)
  assert_true(
    admit_credential_request_headers([(name, "v".repeat(1024))]) is Ok(_),
  )
  assert_true(
    admit_credential_request_headers([(name, "v".repeat(1025))])
    is Err(InvalidRequestHeaders),
  )
  assert_true(
    admit_credential_request_headers([("x-repeat", "one"), ("x-repeat", "two")])
    is Err(InvalidRequestHeaders),
  )
  for value in ["", "\tx", "x\r\ny", "x ", " x", "é"] {
    assert_true(
      admit_credential_request_headers([("x-provider", value)])
      is Err(InvalidRequestHeaders),
    )
  }
  for invalid in ["", "-leading", "Upper", "under_score", "x\n", name + "x"] {
    assert_true(
      admit_credential_request_headers([(invalid, "value")])
      is Err(InvalidRequestHeaders),
    )
    assert_false(valid_credential_response_header_names([invalid]))
  }
  for
    reserved in [
      "authorization", "proxy-authorization", "cookie", "set-cookie", "host", "x-cybozu-api-token",
      "x-cybozu-authorization", "content-length", "content-type", "transfer-encoding",
      "connection", "upgrade", "keep-alive", "te", "trailer", "expect", "proxy-connection",
      "forwarded", "x-forwarded-for", "x-forwarded-host", "x-forwarded-proto",
    ] {
    assert_true(
      admit_credential_request_headers([(reserved, "value")])
      is Err(ReservedRequestHeader),
    )
    assert_false(valid_credential_response_header_names([reserved]))
  }
  let names = Array::makei(16, index => "x-\{index}")
  let headers = names.map(name => (name, "a"))
  assert_true(admit_credential_request_headers(headers) is Ok(_))
  assert_true(valid_credential_response_header_names(names))
  assert_false(valid_credential_response_header_names(["etag", "etag"]))
  names.push("x-extra")
  headers.push(("x-extra", "a"))
  assert_false(valid_credential_response_header_names(names))
  assert_true(
    admit_credential_request_headers(headers) is Err(InvalidRequestHeaders),
  )
}

///|
test "credential HTTP admission refuses an empty write for either physical body shape" {
  for present in [false, true] {
    for verb in ["POST", "PUT", "PATCH"] {
      assert_true(
        client_credential_http_admission(
          verb,
          "/test?x=a%20b",
          present,
          0.0,
          1048576.0,
          None,
          () => ([], []),
        )
        is Err(InvalidOperation),
      )
    }
  }
  assert_true(
    client_credential_http_admission(
      "GET",
      "/test?x=a%20b",
      false,
      0.0,
      0.0,
      None,
      () => ([], []),
    )
    is Ok(_),
  )
  assert_true(
    client_credential_http_admission(
      "PATCH",
      "/test",
      true,
      4.0,
      10.0,
      Some((11.0, "application/json")),
      () => ([], []),
    )
    is Err(InvalidOperation),
  )
}

///|
test "declared read targets admit exact paths and one original encoded child" {
  let child = path => {
    let target = credential_request_target(path).unwrap()
    CredentialReadTarget::{ route: ChildPath, target, }
  }
  let configured = "/records"
  let encoded_target = "/records/t%2F%2B?cursor=original%2B"
  assert_true(child(encoded_target).matches_path(configured))
  assert_eq(child(encoded_target).target.text(), encoded_target)
  for
    other in [
      "/records", "/records/", "/records-other/t", "/records/a/b", "/records/%2e.",
      "/records/..",
    ] {
    assert_false(child(other).matches_path(configured))
  }
  let exact = { ..child("/records?cursor=next"), route: ExactPath, }
  assert_true(exact.matches_path(configured))
  assert_false(
    { ..child(encoded_target), route: ExactPath, }.matches_path(configured),
  )
  let parent_or_child = path => { ..child(path), route: ExactOrChildPath, }
  for path in ["/records", "/records?q=a%20b", encoded_target] {
    let target = parent_or_child(path)
    assert_true(target.matches_path(configured))
    assert_eq(target.target.text(), path)
  }
  for path in ["/records/", "/records-other/t", "/records/a/b", "/records/%2e."] {
    assert_false(parent_or_child(path).matches_path(configured))
  }
}

///|
test "an exact metadata request with a query binds its entire original target" {
  let installed = "/records?fields=id%2Cname"
  fn read(text) {
    let target = credential_request_target(text).unwrap()
    CredentialReadTarget::{ route: ExactPath, target, }
  }
  let original = read(installed)
  assert_true(original.matches_path(installed))
  assert_eq(original.target.text(), installed)
  for
    changed in [
      "/other?fields=id%2Cname",
      "/records/child?fields=id%2Cname",
      "/records",
      "/records?fields=id%2cname",
      "/records?fields=name%2Cid",
      installed + "&more=1",
      installed + "?extra",
    ] {
    assert_false(read(changed).matches_path(installed))
  }
  assert_false({ ..original, route: ChildPath, }.matches_path(installed))
  assert_false({ ..original, route: ExactOrChildPath, }.matches_path(installed))
}

///|
test "one asynchronous read can bind only nonoverlapping declared routes" {
  let jobs = credential_request_target("/v2/projects/p/jobs").unwrap()
  let queries = credential_request_target("/v2/projects/p/queries").unwrap()
  let job = credential_request_target("/v2/projects/p/jobs/one").unwrap()
  assert_false(credential_read_routes_overlap(ExactPath, jobs, ChildPath, jobs))
  assert_false(
    credential_read_routes_overlap(ChildPath, jobs, ChildPath, queries),
  )
  assert_true(credential_read_routes_overlap(ExactPath, job, ChildPath, jobs))
  assert_true(credential_read_routes_overlap(ChildPath, jobs, ExactPath, job))
  assert_true(
    credential_read_routes_overlap(ExactOrChildPath, jobs, ChildPath, jobs),
  )
}

///|
test "credential exchange binds the admitted header sequence, target and body" {
  let declared = [("accept", "application/custom"), ("if-match", "v1")]
  let original = effect_http_original(
    "https://host", "https://host", "/a?q=x", "PATCH", "selected", "{}", 2.0, declared,
  ).unwrap()
  declared.clear()
  let names = FixedArray::from_array(["accept", "if-match", "content-type"])
  let values = FixedArray::from_array([
    "application/custom", "v1", "application/json",
  ])
  assert_true(
    original.matches(
      "https://host/a?q=x", "selected", "PATCH", names, values, "{}",
    ),
  )
  assert_false(
    original.matches("https://host/a", "selected", "PATCH", names, values, "{}"),
  )
  assert_false(
    original.matches(
      "https://host/a?q=x", "selected", "PATCH", names, values, "[]",
    ),
  )
  assert_false(
    original.matches(
      "https://host/a?q=x", "other", "PATCH", names, values, "{}",
    ),
  )
  assert_false(
    original.matches(
      "https://host/a?q=x", "selected", "PUT", names, values, "{}",
    ),
  )
  values[1] = "v2"
  assert_false(
    original.matches(
      "https://host/a?q=x", "selected", "PATCH", names, values, "{}",
    ),
  )
  let authorization = original.bind_authentication(rest_bearer_auth()).unwrap()
  assert_eq(
    authorization("token", 5.0),
    Some(("authorization", "Bearer token")),
  )
  assert_eq(authorization("bad token", 32.0), None)
  assert_eq(authorization("token", 4.0), None)
  let custom = original
    .bind_authentication(rest_auth("x-api-key", "").unwrap())
    .unwrap()
  assert_eq(custom("token", 5.0), Some(("x-api-key", "token")))
  assert_true(
    original.bind_authentication(rest_auth("accept", "").unwrap()) is None,
  )
  assert_true(
    effect_http_original(
      "https://host",
      "https://host",
      "/",
      "POST",
      "s",
      "é",
      1.0,
      [],
    )
    is None,
  )
  assert_true(
    effect_http_original(
      "https://host",
      "https://foreign",
      "/",
      "POST",
      "s",
      "{}",
      2.0,
      [],
    )
    is None,
  )
  assert_true(
    effect_http_original(
      "https://host",
      "https://host",
      "/",
      "DELETE",
      "s",
      "",
      1.0,
      [],
    )
    is None,
  )
  assert_eq(credential_exchange_headers([], Delete), [
    ("accept", "application/json"),
  ])
  assert_eq(credential_exchange_headers([("x-source", "v1")], Post), [
    ("x-source", "v1"),
    ("accept", "application/json"),
    ("content-type", "application/json"),
  ])
  assert_true(credential_token_fits("!~", 2.0))
  for value in ["", "abc", "a ", "a\n", "\u007f", "é"] {
    assert_false(credential_token_fits(value, 2.0))
  }
}

///|
test "Model credential reference and registered request header ceiling keep their original bounds" {
  let last_name = "_" + "A".repeat(255)
  assert_true(valid_model_http_credential_environment(last_name))
  assert_true(valid_model_http_credential_environment("TOKEN_1"))
  for name in ["", "1TOKEN", "Token", "TOKEN_É", last_name + "A"] {
    assert_false(valid_model_http_credential_environment(name))
  }
  assert_true(registered_sdk_request_header_count_valid(1.0))
  assert_true(registered_sdk_request_header_count_valid(64.0))
  for count in [0.0, -1.0, 1.5, 65.0, 2147483648.0] {
    assert_false(registered_sdk_request_header_count_valid(count))
  }
}

///|
test "registered SDK credential positions retain distinct authorization and exact field limits" {
  let selected = registered_sdk_credential_header_position(
    -1, 1, "authorization", "Bearer placeholder", "Authorization", "Bearer placeholder",
  )
  assert_eq(selected, 1)
  assert_eq(
    registered_sdk_credential_header_position(
      selected, 3, "authorization", "Bearer placeholder", "AUTHORIZATION", "Bearer placeholder",
    ),
    -2,
  )
  assert_eq(
    registered_sdk_credential_header_position(
      -1, 1, "authorization", "Bearer placeholder", "Authorization", "Bearer other",
    ),
    -2,
  )
  assert_eq(
    registered_sdk_credential_header_position(
      -1, 1, "authorization", "Bearer placeholder", "accept", "text/plain",
    ),
    -1,
  )
  assert_eq(
    registered_sdk_credential_replacement(
      "secret", 6.0, "Bearer x", "Bearer ", 25.0, 30.0,
    ),
    Some("Bearer secret"),
  )
  assert_eq(
    registered_sdk_credential_replacement(
      "secret", 6.0, "Bearer x", "Bearer ", 25.0, 29.0,
    ),
    None,
  )
  assert_eq(
    registered_sdk_credential_replacement(
      "secret", 5.0, "Bearer x", "Bearer ", 25.0, 30.0,
    ),
    None,
  )
  let last_header = "x" + "-".repeat(63)
  let last_prefix = "A" + "_0-".repeat(5) + " "
  let last_placeholder = "~".repeat(64)
  assert_true(
    registered_sdk_credential_wire_position_valid(
      "authorization", "Bearer ", "token", 1.0,
    ),
  )
  assert_true(
    registered_sdk_credential_wire_position_valid(
      last_header, last_prefix, last_placeholder, 4096.0,
    ),
  )
  assert_true(
    registered_sdk_credential_wire_position_valid(
      "x-api-key", "", "token", 4096.0,
    ),
  )
  for
    header in [
      "",
      "Authorization",
      "0token",
      "x_token",
      last_header + "-",
      "connection",
      "content-length",
      "expect",
      "host",
      "proxy-authorization",
      "proxy-connection",
      "te",
      "trailer",
      "transfer-encoding",
      "upgrade",
    ] {
    assert_false(
      registered_sdk_credential_wire_position_valid(
        header, "Bearer ", "token", 4096.0,
      ),
    )
  }
  for
    prefix in [
      " ",
      "Bearer",
      "Bearer  ",
      "1Name ",
      "Náme ",
      "N+ ",
      "A" + "b".repeat(16) + " ",
    ] {
    assert_false(
      registered_sdk_credential_wire_position_valid(
        "authorization", prefix, "token", 4096.0,
      ),
    )
  }
  for placeholder in ["", last_placeholder + "!", "two tokens", "token\n", "é"] {
    assert_false(
      registered_sdk_credential_wire_position_valid(
        "authorization", "", placeholder, 4096.0,
      ),
    )
  }
  for maximum in [0.0, -1.0, 1.5, 4097.0] {
    assert_false(
      registered_sdk_credential_wire_position_valid(
        "authorization", "", "token", maximum,
      ),
    )
  }
}

///|
test "the original HTTP request shares exact body and header capacity" {
  assert_true(model_http_request_limits_fit(2147483647.0, 4096.0, 64.0))
  assert_false(model_http_request_limits_fit(2147483648.0, 4096.0, 64.0))
  assert_false(model_http_request_limits_fit(1.0, 0.0, 64.0))
  assert_false(model_http_request_limits_fit(1.0, 4096.0, 65.0))
  assert_eq(model_http_request_bounded_total(8.0, 0.0, 0.0), 0.0)
  assert_eq(model_http_request_bounded_total(8.0, 5.0, 3.0), 8.0)
  assert_eq(model_http_request_bounded_total(8.0, 5.0, 4.0), -1.0)
  assert_eq(model_http_request_bounded_total(64.0, 0.0, 64.0), 64.0)
  assert_eq(model_http_request_bounded_total(64.0, 0.0, 65.0), -1.0)
}
