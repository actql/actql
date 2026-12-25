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
    #|{"read":{"method":"GET","path":"/v1/items","sizeParameter":"limit","fixed":[["sort","id"]],"versionHeader":{"name":"api-version","value":"2026-03-11"}},"pagination":{"kind":"cursor","items":["records"],"next":["page","cursor"],"parameter":"after","pageLimit":15},"fields":[{"name":"id","type":"string","nullable":false},{"name":"in_stock","at":["inStock"],"type":"boolean","nullable":false}],"uniqueKey":"id"}
  let selected = definition_from_source(source).unwrap()
  assert_eq(selected.connector, "inventory")
  assert_eq(selected.origin, "https://example.test")
  assert_eq(selected.list.request.operation, "inventory:items:list")
  assert_eq(selected.list.request.fixed, [("sort", "id")])
  assert_eq(selected.list.request.cursor_arg, Some("after"))
  assert_eq(selected.version_header, Some(("api-version", "2026-03-11")))
  assert_eq(selected.page_limit, Some(15))
  assert_eq(column_names(selected.list), ["id", "in_stock"])
  assert_true(selected.list.columns[0].source is At(["id"]))
  assert_true(selected.list.columns[1].source is At(["inStock"]))
  assert_true(selected.list.cursor is TokenAt(["page", "cursor"]))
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
}
