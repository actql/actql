///|
test "a projected query retains the original child path and selected rows" {
  let fixed = fixture_declared_http_list().list
  let list = {
    ..fixed,
    request: {
      ..fixed.request,
      fixed: [("q", "find title")],
      size_arg: None,
      cursor_arg: None,
    },
    columns: fixed.columns + [@list.column("title", StringType, ["title"])],
  }
  let limits = {
    ..installed_json_source_reader_policy(0, 0).unwrap().limits,
    target_bytes: 64,
  }
  let original_title = @contract.primitive(StringType, nullable=true)
  let read : InstalledProjectedHttpRead = {
    columns: ["title"],
    column_contract: _ => Some(original_title),
    limits,
    bounds: installed_projected_read_bounds(limits, 1024),
  }
  let describe = { operation: "describe", path: "/v1/describe", body: b"", }
  let descriptions = Ref(0)
  let metadata_bounds : Ref[@source.ParseLimits?] = Ref(None)
  let codec = prepared_http_list_codec(read, {
    observations: [],
    verification: None,
    request: describe,
    pagination: DeclaredTarget,
    keys: NormalizeKeys,
    wire_limits: None,
    binding: ProjectResponse((response, bounds) => {
      if response.body() != b"original description" {
        return Err(InvalidResponse)
      }
      metadata_bounds.val = Some(bounds)
      descriptions.val += 1
      Ok(list)
    }),
  })
  let metadata = (codec.request)(None, 2L).unwrap().unwrap()
  assert_eq(metadata.path, describe.path)
  assert_true(
    (codec.consume)(
      metadata,
      accepted_list_fixture(b"original description"),
      2L,
    ).map(result => result.projection)
    is Ok(Observation),
  )
  assert_eq(
    metadata_bounds.val,
    Some({
      max_input_bytes: limits.response_bytes,
      max_nodes: limits.response_nodes,
      max_depth: limits.response_depth,
    }),
  )
  let initial = (codec.request)(None, 2L).unwrap().unwrap()
  assert_eq(initial.path, "/v1/entries?q=find%20title")
  let original =
    #|{"entries":[{"id":"one","title":"visible"}],"more":true,"cursor":"/v1/entries/child%2B?x=%2b"}
  guard (codec.consume)(
      initial,
      accepted_list_fixture(@utf8.encode(original)),
      2L,
    ).map(result => result.projection)
    is Ok(
      TypedRows(
        {
          columns: ["title"],
          rows: [[title]],
          row_keys,
          position: Cursor(locator),
        },
      ),
    ) else {
    fail("The original data page was not projected")
  }
  assert_true(title.value is @admitted.Text("visible"))
  assert_true(physical_equal(title.contract, original_title))
  assert_eq(row_keys, Some(["one"]))
  let next = (codec.request)(Some(locator), 1L).unwrap().unwrap()
  assert_eq(next.path, "/v1/entries/child%2B?x=%2b")
  assert_eq(next.operation, initial.operation)
  assert_eq(descriptions.val, 1)
  let short = {
    ..read,
    limits: { ..read.limits, target_bytes: next.path.length() - 1, },
  }
  assert_true(
    short.declared_query_request(list.request, Some(locator), 1L)
    is Err(InvalidResponse),
  )
  let empty = accepted_list_fixture(
    b"{\"entries\":[],\"more\":false,\"cursor\":null}",
  )
  guard (codec.consume)(next, empty, 1L).map(result => result.projection)
    is Ok(TypedRows({ rows: [], row_keys, position: Done, .. })) else {
    fail("the terminal empty page must retain an empty result")
  }
  assert_eq(row_keys, Some([]))
}

///|
test "projected lists observe preparation before rows and verify at the declared boundary" {
  let fixture = fixture_declared_http_list().list
  let list = {
    ..fixture,
    request: { ..fixture.request, size_arg: None, cursor_arg: None, },
  }
  let limits = installed_json_source_reader_policy(0, 0).unwrap().limits
  let read : InstalledProjectedHttpRead = {
    columns: ["id"],
    column_contract: _ => Some(@contract.primitive(StringType, nullable=false)),
    limits,
    bounds: installed_projected_read_bounds(limits, 1024),
  }
  let first_page = accepted_list_fixture(
    b"{\"entries\":[{\"id\":\"one\"}],\"more\":true,\"cursor\":\"/v1/entries/next\"}",
  )
  let empty_page = accepted_list_fixture(
    b"{\"entries\":[],\"more\":false,\"cursor\":null}",
  )
  let original_schema = accepted_list_fixture(b"{\"original\":\"schema\"}")
  for every_page in [false, true] {
    let trace : Array[String] = []
    let observation = fn(name, expected) -> InstalledHttpListObservation {
      {
        request: { operation: name, path: "/v1/" + name, body: b"", },
        observe: input => {
          guard @decode.nonempty_text_field(input.root, "original")
            is Some(value) &&
            value == expected else {
            return Err(InvalidResponse)
          }
          trace.push(name)
          Ok(())
        },
      }
    }
    let verify = observation("verify", "schema")
    let codec = prepared_http_list_codec(read, {
      observations: [observation("account", "account")],
      request: { operation: "schema", path: "/v1/schema", body: b"", },
      verification: Some(
        if every_page {
          AfterEveryPage(verify)
        } else {
          AfterFinalPage(verify)
        },
      ),
      pagination: DeclaredTarget,
      keys: NormalizeKeys,
      wire_limits: None,
      binding: AdoptedColumns(list, input => {
        guard @decode.nonempty_text_field(input.root, "original")
          is Some("schema") else {
          return Err(InvalidResponse)
        }
        trace.push("schema")
        Ok(())
      }),
    })
    let account = (codec.request)(None, 1L).unwrap().unwrap()
    assert_eq(account.operation, "account")
    assert_true(
      (codec.consume)(account, accepted_list_fixture(b"wrong account"), 1L).map(result => {
          result.projection
        },
      )
      is Err(InvalidResponse),
    )
    assert_eq(trace, [])
    assert_true(
      (codec.consume)(
        account,
        accepted_list_fixture(b"{\"original\":\"account\"}"),
        1L,
      ).map(result => result.projection)
      is Ok(Observation),
    )
    let schema = (codec.request)(None, 1L).unwrap().unwrap()
    assert_eq(schema.operation, "schema")
    assert_true(
      (codec.consume)(schema, original_schema, 1L).map(result => {
        result.projection
      })
      is Ok(Observation),
    )
    let initial = (codec.request)(None, 1L).unwrap().unwrap()
    guard (codec.consume)(initial, first_page, 1L).map(result => {
        result.projection
      })
      is Ok(TypedRows({ rows: [[_]], row_keys: Some(["one"]), position, .. })) else {
      fail("expected the first original row")
    }
    let locator = match position {
      Cursor(locator) if !every_page => locator
      Verify(request, NextAfterVerification(Some(locator))) if every_page => {
        assert_eq(request.path, verify.request.path)
        assert_true(
          (codec.consume)(request, original_schema, 0L).map(result => {
            result.projection
          })
          is Ok(Verified),
        )
        locator
      }
      _ => fail("unexpected continuation")
    }
    let next = (codec.request)(Some(locator), 0L).unwrap().unwrap()
    assert_eq(next.path, "/v1/entries/next")
    guard (codec.consume)(next, empty_page, 0L).map(result => result.projection)
      is Ok(
        TypedRows(
          { rows: [], position: Verify(request, FinishAfterVerification), .. },
        ),
      ) else {
      fail("the empty terminal page still requires verification")
    }
    assert_true(
      (codec.consume)(
        request,
        accepted_list_fixture(b"{\"original\":\"wrong schema\"}"),
        0L,
      ).map(result => result.projection)
      is Err(InvalidResponse),
    )
    assert_true(
      (codec.consume)(request, original_schema, 0L).map(result => {
        result.projection
      })
      is Ok(Verified),
    )
    assert_eq(
      trace,
      if every_page {
        ["account", "schema", "verify", "verify"]
      } else {
        ["account", "schema", "verify"]
      },
    )
  }
}

///|
test "prepared POST uses the original last identity and verifies an empty terminal page" {
  let list = fixture_declared_http_list().list
  let limits = installed_json_source_reader_policy(0, 0).unwrap().limits
  let limits = { ..limits, page_size: 1, page_rows: 1, }
  let read : InstalledProjectedHttpRead = {
    columns: ["id"],
    column_contract: _ => Some(@contract.primitive(StringType, nullable=false)),
    limits,
    bounds: installed_projected_read_bounds(limits, 1024),
  }
  let require_marker = fn(input : @list.PageInput) {
    guard @decode.nonempty_text_field(input.root, "e\u0301") is Some("exact") else {
      return Err(InvalidResponse)
    }
    Ok(())
  }
  let form : InstalledHttpSourceRequest = {
    operation: "form",
    path: "/v1/form",
    body: b"{\"app\":\"12\"}",
  }
  let codec = prepared_http_list_codec(read, {
    observations: [],
    request: form,
    verification: Some(
      AfterEveryPage({ request: form, observe: require_marker, }),
    ),
    binding: AdoptedColumns(list, require_marker),
    keys: PreserveKeys,
    wire_limits: None,
    pagination: OrderedJsonBody(
      (cursor, size) => {
        Ok([
          ("after", Text(cursor.unwrap_or(""))),
          ("size", Text(size.to_string())),
        ])
      },
      (value, prior) => value > prior,
      key_path=["id"],
      value_depth=16,
    ),
  })
  let original = accepted_list_fixture(
    b"{\"e\\u0301\":\"exact\",\"é\":\"different\"}",
  )
  assert_true(
    (codec.consume)(form, original, 1L).map(result => result.projection)
    is Ok(Observation),
  )
  let first = (codec.request)(None, 1L).unwrap().unwrap()
  assert_eq(first.body, b"{\"after\":\"\",\"size\":\"1\"}")
  let full = accepted_list_fixture(
    b"{\"entries\":[{\"id\":\"9007199254740993\"}]}",
  )
  guard (codec.consume)(first, full, 1L).map(result => result.projection)
    is Ok(
      TypedRows(
        { position: Verify(check, NextAfterVerification(Some(last))), .. },
      ),
    ) else {
    fail("expected the last original row key and Form verification")
  }
  assert_eq(last, "9007199254740993")
  assert_true(
    (codec.consume)(check, original, 0L).map(result => result.projection)
    is Ok(Verified),
  )
  let next = (codec.request)(Some(last), 0L).unwrap().unwrap()
  assert_eq(next.path, first.path)
  assert_eq(next.body, b"{\"after\":\"9007199254740993\",\"size\":\"1\"}")
  assert_true(
    (codec.consume)(next, full, 0L).map(result => result.projection) is Err(_),
  )
  guard (codec.consume)(next, accepted_list_fixture(b"{\"entries\":[]}"), 0L).map(result => {
        result.projection
      },
    )
    is Ok(
      TypedRows(
        { rows: [], position: Verify(final_check, FinishAfterVerification), .. },
      ),
    ) else {
    fail("expected terminal Form verification for the empty page")
  }
  assert_true(
    (codec.consume)(final_check, original, 0L).map(result => result.projection)
    is Ok(Verified),
  )
}

///|
test "prepared list keeps an ordered query and an opaque cursor on the original route" {
  let fixture = fixture_declared_http_list().list
  let list = {
    ..fixture,
    request: {
      ..fixture.request,
      fixed: [("filter", "first"), ("fields", "name,id")],
      size_arg: Some("limit"),
      cursor_arg: Some("after"),
    },
  }
  let limits = {
    ..installed_json_source_reader_policy(0, 0).unwrap().limits,
    page_size: 3,
    target_bytes: 128,
  }
  let read : InstalledProjectedHttpRead = {
    columns: ["id"],
    column_contract: _ => Some(@contract.primitive(StringType, nullable=false)),
    limits,
    bounds: installed_projected_read_bounds(limits, 0),
  }
  let metadata = { operation: "describe", path: "/v1/describe", body: b"", }
  let codec = prepared_http_list_codec(read, {
    observations: [],
    verification: None,
    request: metadata,
    pagination: DeclaredTarget,
    keys: NormalizeKeys,
    wire_limits: None,
    binding: ProjectResponse((_, _) => Ok(list)),
  })
  let initial = (codec.request)(None, 7L).unwrap().unwrap()
  assert_eq(initial.path, metadata.path)
  assert_true(
    (codec.consume)(initial, accepted_list_fixture(b"metadata"), 7L).map(result => {
      result.projection
    })
    is Ok(Observation),
  )
  let first = (codec.request)(None, 7L).unwrap().unwrap()
  assert_eq(first.path, "/v1/entries?filter=first&fields=name%2Cid&limit=3")
  let next = (codec.request)(Some("/opaque +é"), 1L).unwrap().unwrap()
  assert_eq(
    next.path,
    "/v1/entries?filter=first&fields=name%2Cid&limit=1&after=%2Fopaque%20%2B%C3%A9",
  )
  assert_eq(next.operation, first.operation)
  assert_true((codec.request)(Some("/opaque +é"), 0L) is Err(InvalidResponse))
}
