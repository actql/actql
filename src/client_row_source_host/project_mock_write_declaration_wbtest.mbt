///|
test "Mock writable selection is UPDATE-only and preserves explicit nulls" {
  let write : Json = {
    "operation": "update",
    "resource": "Account",
    "primary_identity": "id",
    "permission": "write",
    "observe_permission": "read",
    "aliases": ["a"],
    "writable_fields": ["a", "b"],
    "update_fields": ["b"],
    "write_null_fields": ["b"],
  }
  guard write is Object(body) else { fail("object") }
  let (names, selected) = project_mock_write_fields(body, "update").unwrap()
  assert_eq(names, ["a", "b"])
  assert_eq(selected, ["b"])
  let sources = project_mock_write_sources(write, selected)
  assert_eq(sources.length(), 1)
  assert_eq(sources[0].target, "b")
  assert_eq(sources[0].null_behavior, "write_null")
  for operation in ["create", "upsert", "delete"] {
    assert_true(project_mock_write_fields(body, operation) is None)
  }
  body["write_null_fields"] = ["b", "b"]
  assert_true(project_mock_write_fields(body, "update") is None)
  body["write_null_fields"] = ["c"]
  assert_true(project_mock_write_fields(body, "update") is None)
  assert_true(project_mock_write_names(Some(["a", ""])) is None)
  assert_true(project_mock_write_names(Some(["a", "a"])) is None)
  assert_true(project_mock_write_names(Some(["a", "b\u{0000}"])) is None)
}
