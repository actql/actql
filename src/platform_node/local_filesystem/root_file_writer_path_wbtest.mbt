///|
test "Node File writer uses different names for a user destination and its internal stage" {
  let staged = ".actql-store-" + "a".repeat(64)
  assert_eq(client_project_file_write_path_components("nested/é", staged), [
    "nested", "é",
  ])
  assert_true(
    client_project_file_write_path_components("nested/" + staged, ".temporary").is_empty(),
  )
  assert_eq(
    client_project_file_write_path_components(staged + "/é", ".temporary"),
    [staged, "é"],
  )
  assert_true(
    client_project_file_write_path_components("nested/file", "file").is_empty(),
  )
  assert_true(
    client_project_file_write_path_components("nested/file", "nested/file").is_empty(),
  )
}
