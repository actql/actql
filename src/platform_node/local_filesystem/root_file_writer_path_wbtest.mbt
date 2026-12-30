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

///|
test "root file transfer budgets count each pass and preserve the exact byte boundary" {
  assert_true(client_node_root_read_limits(8, 128, 4096, 8, 44, 100))
  assert_false(client_node_root_read_limits(8, 128, 4096, 9, 44, 100))
  assert_false(client_node_root_read_limits(8, 128, 4096, 8, 45, 44))
  assert_true(client_node_root_file_window(65536))
  assert_false(client_node_root_file_window(65537))
  assert_true(client_node_root_transfer_fits(12, 44, 44, 100, true))
  assert_false(client_node_root_transfer_fits(13, 44, 44, 100, true))
  assert_false(client_node_root_transfer_fits(0, 45, 44, 100, false))
  assert_true(client_node_root_transfer_fits(56, 44, 100, 100, false))
  assert_false(client_node_root_transfer_fits(57, 44, 100, 100, false))
}

///|
test "root reader bounds relative names by directory depth and UTF-8 length" {
  assert_eq(client_project_file_read_path_components("a/é", 4, 1), ["a", "é"])
  for path in ["a/éx", "a/b/c", "../x", "a//x", "/x", "a/."] {
    assert_eq(client_project_file_read_path_components(path, 4, 1), [])
  }
  assert_eq(client_project_file_read_path_components("a/b/c", 5, 1), [])
  assert_eq(
    client_project_file_read_path_components(
      ".ACTQL-publication-owner.sqlite3", 4096, 1,
    ),
    [],
  )
}
