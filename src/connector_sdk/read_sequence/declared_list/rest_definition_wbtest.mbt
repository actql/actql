///|
fn definition_from_source(
  source : String,
  origin~ : String = "https://example.test",
) -> Result[RestListDefinition, RestListDefinitionIssue] {
  let body =
    $|{"version":"actql-rest-connector/0.1","id":"inventory","origin":"\{origin}","auth":{"kind":"bearer"},"connection":{},"sources":{"items":\{source}}}
  admit_rest_list_definition(@utf8.encode(body), resource="items")
}

///|
test "REST declaration supplies fixed query and continuation data with a default column path" {
  let source =
    #|{"read":{"method":"GET","path":"/v1/items","sizeParameter":"limit","fixed":[["sort","id"],["fixed","é東京"]],"versionHeader":{"name":"api-version","value":"2026-03-11"}},"pagination":{"kind":"cursor","items":["records"],"next":["page","cursor"],"parameter":"after","pageLimit":15},"fields":[{"name":"id","type":"string","nullable":false},{"name":"in_stock","at":["inStock"],"type":"boolean","nullable":false}],"uniqueKey":"id"}
  let selected = definition_from_source(source).unwrap()
  assert_eq(selected.connector, "inventory")
  assert_eq(selected.origin, "https://example.test")
  assert_eq(selected.list.request.operation, "inventory:items:list")
  assert_eq(selected.list.request.fixed, [
    ("sort", "id"),
    ("fixed", "é東京"),
  ])
  assert_eq(selected.list.request.cursor_arg, Some("after"))
  assert_eq(selected.version_header, Some(("api-version", "2026-03-11")))
  assert_eq(selected.page_limit, Some(15))
  assert_eq(column_names(selected.list), ["id", "in_stock"])
  assert_true(selected.list.columns[0].source is At(["id"]))
  assert_true(selected.list.columns[1].source is At(["inStock"]))
  assert_true(selected.list.cursor is TokenAt(["page", "cursor"]))
  let query = request_query(selected.list.request, 2, Some(""))
  assert_eq(query, [
    ("sort", "id"),
    ("fixed", "é東京"),
    ("limit", "2"),
    ("after", ""),
  ])
  query[1] = ("fixed", "changed")
  assert_eq(request_query(selected.list.request, 1, Some("é+東京")), [
    ("sort", "id"),
    ("fixed", "é東京"),
    ("limit", "1"),
    ("after", "é+東京"),
  ])
}

///|
test "REST declaration refuses ambiguous request and identity data before installation" {
  let read =
    #|{"method":"GET","path":"/v1/items"}
  let fields =
    #|[{"name":"id","type":"string","nullable":false}]
  let page =
    #|{"kind":"single","items":["records"]}
  let valid =
    $|{"read":\{read},"pagination":\{page},"fields":\{fields},"uniqueKey":"id"}
  assert_true(
    definition_from_source(valid, origin="https://example.test:443")
    is Err(InvalidConnector),
  )
  let duplicate =
    $|{"read":\{read},"pagination":\{page},"fields":\{fields},"uniqueKey":"id","uniqueKey":"other"}
  assert_true(definition_from_source(duplicate) is Err(InvalidDocument))
  let other_key =
    $|{"read":\{read},"pagination":\{page},"fields":\{fields},"uniqueKey":"other"}
  assert_true(definition_from_source(other_key) is Err(InvalidFields))
  let bad_read =
    #|{"method":"GET","path":"/v1/items","fixed":[["limit","5"],["limit","15"]]}
  let ambiguous =
    $|{"read":\{bad_read},"pagination":\{page},"fields":\{fields},"uniqueKey":"id"}
  assert_true(definition_from_source(ambiguous) is Err(InvalidRequest))
  let credential_header =
    #|{"method":"GET","path":"/v1/items","versionHeader":{"name":"authorization","value":"Bearer supplied"}}
  let forbidden =
    $|{"read":\{credential_header},"pagination":\{page},"fields":\{fields},"uniqueKey":"id"}
  assert_true(definition_from_source(forbidden) is Err(InvalidRequest))
  for
    bad_read in [
      (
        #|{"method":"POST","path":"/x"}
      ),
      (
        #|{"method":"GET","path":"/x","body":{}}
      ),
      (
        #|{"method":"GET","path":"//example.test/x"}
      ),
      (
        #|{"method":"GET","path":"/a%2Fb"}
      ),
      (
        #|{"method":"GET","path":"/a/../b"}
      ),
      (
        #|{"method":"GET","path":"/a/."}
      ),
      (
        #|{"method":"GET","path":"/東京"}
      ),
      (
        #|{"method":"GET","path":"/x{y}"}
      ),
      (
        #|{"method":"GET","path":"/x","versionHeader":{"name":"api-version","value":"value\r\nline"}}
      ),
    ] {
    let invalid =
      $|{"read":\{bad_read},"pagination":\{page},"fields":\{fields},"uniqueKey":"id"}
    assert_true(definition_from_source(invalid) is Err(InvalidRequest))
  }
  let cursor_page =
    #|{"kind":"cursor","items":["records"],"next":["next"],"parameter":"after"}
  for
    bad_read in [
      (
        #|{"method":"GET","path":"/x","sizeParameter":"after"}
      ),
      (
        #|{"method":"GET","path":"/x","sizeParameter":"limit","fixed":[["after","next"]]}
      ),
      (
        #|{"method":"GET","path":"/x","sizeParameter":"limit","fixed":[["limit","2"]]}
      ),
    ] {
    let invalid =
      $|{"read":\{bad_read},"pagination":\{cursor_page},"fields":\{fields},"uniqueKey":"id"}
    assert_true(definition_from_source(invalid) is Err(InvalidRequest))
  }
}

///|
test "external REST admission checks every named source in the same document" {
  fn source(read, pagination, key) {
    (
      $|{"read":\{read},"pagination":\{pagination},"fields":[{"name":"\{key}","type":"string","nullable":false}],"uniqueKey":"\{key}"}
    )
  }
  fn document(sources) {
    (
      $|{"version":"actql-rest-connector/0.1","id":"harbor","origin":"https://harbor.test","auth":{"kind":"bearer"},"sources":\{sources}}
    )
  }
  let single =
    #|{"kind":"single","items":["berths"]}
  let cursor =
    #|{"kind":"cursor","items":["inspections"],"next":["next"],"parameter":"after"}
  let berths_read =
    #|{"method":"GET","path":"/v2/berths"}
  let inspections_read =
    #|{"method":"GET","path":"/v2/inspections","sizeParameter":"limit"}
  let berths = source(berths_read, single, "berth_id")
  let inspections = source(inspections_read, cursor, "inspection_id")
  let wire = @utf8.encode(
    document(
      (
        $|{"berths":\{berths},"inspections":\{inspections}}
      ),
    ),
  )
  let definitions = admit_external_rest_list_definitions(wire).unwrap()
  assert_eq(definitions.map(item => item.list.resource), [
    "berths", "inspections",
  ])
  assert_eq(definitions.map(item => item.list.request.path), [
    "/v2/berths", "/v2/inspections",
  ])
  assert_eq(definitions.map(item => item.list.request.operation), [
    "harbor:berths:list", "harbor:inspections:list",
  ])
  assert_true(definitions[0].list.cursor is Single)
  assert_true(definitions[1].list.cursor is TokenAt(["next"]))
  assert_eq(definitions[0].origin, definitions[1].origin)
  assert_true(
    admit_rest_list_definition(wire, external=true) is Err(InvalidResource),
  )
  let transformed = @utf8.encode(
    document(
      (
        $|{"berths":\{berths},"inspections":\{inspections}}
      ),
    ).replace(old="\"sources\":", new="\"transform\":\"rows.mjs\",\"sources\":"),
  )
  assert_true(
    admit_external_rest_list_definitions(transformed)
    is Err(TransformRequiresSingleSource),
  )
  assert_true(
    admit_rest_list_definition(transformed, resource="berths", external=true)
    is Err(TransformRequiresSingleSource),
  )
  let bad = source(inspections_read, "{}", "inspection_id")
  assert_true(
    admit_external_rest_list_definitions(
      @utf8.encode(
        document(
          (
            $|{"berths":\{berths},"inspections":\{bad}}
          ),
        ),
      ),
    )
    is Err(InvalidPagination),
  )
  assert_true(
    admit_external_rest_list_definitions(@utf8.encode(document("{}")))
    is Err(InvalidResource),
  )
}

///|
test "an external REST transform receives only rows and uses the original continuation" {
  let definition =
    #|{"version":"actql-rest-connector/0.1","id":"harbor","origin":"https://harbor.test","auth":{"kind":"bearer"},"transform":"rows.mjs","sources":{"berths":{"read":{"method":"GET","path":"/v1/berths","sizeParameter":"limit"},"pagination":{"kind":"cursor","items":["berths"],"next":["next"],"parameter":"cursor"},"fields":[{"name":"id","type":"string","nullable":false}],"uniqueKey":"id"}}}
  let selected = admit_rest_list_definition(
    @utf8.encode(definition),
    external=true,
  ).unwrap()
  assert_eq(selected.transform, Some("rows.mjs"))
  assert_true(
    admit_rest_list_definition(@utf8.encode(definition)) is Err(InvalidDocument),
  )
  let body = b"{\"berths\":[{\"label\":\"a\"}],\"next\":\"original-cursor\"}"
  let limits : DecodeLimits = {
    max_bytes: 256,
    max_nodes: 32,
    max_depth: 8,
    max_rows: 2,
    max_cursor_bytes: 32,
    max_value_nodes: 16,
    max_value_text_bytes: 64,
  }
  let received = Ref("")
  let page = read_response(
    selected.list,
    (),
    body,
    limits,
    transform=Some(rows => {
      received.val = rows
      Some("[{\"id\":\"decoded-a\"}]")
    }),
  ).unwrap()
  assert_eq(received.val, "[{\"label\":\"a\"}]")
  assert_eq(page.next_cursor, Some("original-cursor"))
  assert_eq(page_keys(page).to_owned(), ["decoded-a"])
  assert_true(
    read_response(
      selected.list,
      (),
      body,
      limits,
      transform=Some(_ => Some("[{\"id\":42}]")),
    )
    is Err(InvalidCell("id")),
  )
  assert_true(
    read_response(
      selected.list,
      (),
      body,
      limits,
      transform=Some(_ => Some("[{\"id\":\"a\"},{\"id\":\"a\"}]")),
    )
    is Err(DuplicateKey("a")),
  )
}
