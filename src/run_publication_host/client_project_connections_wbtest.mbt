///|
test "project connections retain exact selected value spans and original order" {
  let first = "{ \"connector\" : \"notion\", \"databases\":{}, \"credentials\":{\"integration_token\":{\"env\":\"N\\u004fTION\"}} }"
  let second = "{\"connector\":\"future-connector\",\"original\":\"é😀\"}"
  let wire = " \n{\"version\":\"actql-connectors/0.1\",\"connections\":{\"café😀\":" +
    first +
    ",\"second\":" +
    second +
    "}}\n"
  let original = admit_client_project_connections(wire).unwrap()
  assert_eq(original.original_wire(), wire)
  assert_eq(original.count(), 2)
  assert_eq(original.at(0), Some(("café😀", "notion", first)))
  assert_eq(original.at(1), Some(("second", "future-connector", second)))
  assert_eq(original.at(-1), None)
  assert_eq(original.at(2), None)
}

///|
test "project connections reject invalid unused members and duplicate originals" {
  let valid = "\"valid\":{\"connector\":\"notion\"}"
  for
    entry in [
      "null", "[]", "false", "{}", "{\"connector\":null}", "{\"connector\":false}",
      "{\"connector\":\"\"}", "{\"connector\":\"a\\u0000b\"}", "{\"connector\":\"notion\",\"connector\":\"notion\"}",
      "{\"connector\":\"notion\",\"credentials\":{\"x\":1,\"x\":2}}",
    ] {
    assert_true(
      admit_client_project_connections(
        "{\"version\":\"actql-connectors/0.1\",\"connections\":{" +
        valid +
        ",\"unused\":" +
        entry +
        "}}",
      )
      is Err(InvalidBindings),
    )
  }
  for
    wire in [
      "null", "[]", "{}", "{\"version\":\"unsupported\",\"connections\":{}}", "{\"version\":\"actql-connectors/0.1\",\"connections\":null}",
      "{\"version\":\"actql-connectors/0.1\",\"connections\":[]}", "{\"version\":\"actql-connectors/0.1\",\"connections\":{},\"allow\":true}",
      "{\"version\":\"actql-connectors/0.1\",\"connections\":{\"x\":{\"connector\":\"a\"},\"x\":{\"connector\":\"b\"}}}",
      "{\"version\":\"actql-connectors/0.1\",\"connections\":{\"\":{\"connector\":\"a\"}}}",
    ] {
    assert_true(admit_client_project_connections(wire) is Err(InvalidBindings))
  }
}

///|
test "project connections preserve original wire geometry without a source-free fallback" {
  let wire = "{\"version\":\"actql-connectors/0.1\",\"connections\":{\"n\":{\"connector\":\"notion\"}}}"
  let exact = wire + String::make(65536 - wire.length(), ' ')
  assert_eq(
    admit_client_project_connections(exact).unwrap().original_wire(),
    exact,
  )
  assert_eq(
    admit_client_project_connections(exact + " ").unwrap().original_wire(),
    exact + " ",
  )
  assert_true(
    admit_client_source_free_project_bindings(Some(wire), None)
    is Err(BindingsUnavailable),
  )
  let empty = "{\"version\":\"actql-connectors/0.1\",\"connections\":{}}"
  assert_eq(admit_client_project_connections(empty).unwrap().count(), 0)
  assert_true(
    admit_client_source_free_project_bindings(Some(empty), None) is Ok(_),
  )
}

///|
test "selected Local root and version stay on the exact original connection ordinal" {
  let wire =
    #| {"version":"actql-connectors/0.1","connections":{
    #|  "other":{"connector":"notion","root":"./foreign","version":"content"},
    #|  "source":{"connector":"local","root":"../input-e\u0301","tables":{}},
    #|  "output":{"connector":"local","root":"./output","version":"content"},
    #|  "invalid":{"connector":"local","root":"./bad\u0000path"},
    #|  "unsupported":{"connector":"local","root":"./output","version":null}
    #| }}
  let original = admit_client_project_connections(wire).unwrap()
  assert_eq(original.local_file_at(0), NotLocal)
  assert_eq(original.local_file_at(1), LocalFile("../input-é", false))
  assert_true(original.at(1).unwrap().2.contains("input-e\\u0301"))
  assert_eq(original.local_file_at(2), LocalFile("./output", true))
  assert_eq(original.local_file_at(3), InvalidRoot)
  assert_eq(original.local_file_at(4), UnsupportedVersion)
  assert_eq(original.local_file_at(5), NotLocal)
  assert_eq(original.original_wire(), wire)
  let selected = original.local_files(1, 4096, 16).unwrap()
  assert_eq(selected.root, "../input-é")
  assert_false(selected.content_version)
  assert_true(
    original.local_files(4, 4096, 16) is Err(LocalFilesVersionUnavailable),
  )
}
