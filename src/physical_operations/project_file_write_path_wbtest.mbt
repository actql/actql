///|
test "Project File write limits count exact UTF-8 path bytes, component bytes, and depth" {
  let component = "é".repeat(512)
  assert_eq(@utf8.encode(component).length(), 1024)
  for size in [1023, 1024, 1025] {
    let name = if size == 1023 {
      "é".repeat(511) + "x"
    } else if size == 1024 {
      component
    } else {
      component + "x"
    }
    assert_eq(@utf8.encode(name).length(), size)
    assert_eq(project_file_write_path_components(name) is Some(_), size <= 1024)
    assert_eq(valid_project_file_write_temporary_name(name), size <= 1024)
  }
  let prefix = (component + "/").repeat(3)
  for size in [4095, 4096, 4097] {
    let path = prefix + "x".repeat(size - 3075)
    assert_eq(@utf8.encode(path).length(), size)
    assert_eq(project_file_write_path_components(path) is Some(_), size <= 4096)
  }
  for depth in [127, 128, 129] {
    let path = "x/".repeat(depth - 1) + "x"
    assert_eq(
      project_file_write_path_components(path).map(parts => parts.length()),
      if depth <= 128 {
        Some(depth)
      } else {
        None
      },
    )
  }
  assert_eq(
    project_file_write_path_components("é/e\u{0301}"),
    Some(["é", "e\u{0301}"]),
  )
}

///|
test "Project File write refuses traversal, empty components, and owner artifacts" {
  for
    path in [
      "", "/", "/x", "./x", "x//y", "x/", "x/.", "x/../y", "x\u{0000}y", ".actql-publication-owner.sqlite3/x",
      "x/.ACTQL-Publication-Owner.SQLite3-Journal",
    ] {
    assert_true(project_file_write_path_components(path) is None)
  }
  for
    name in [
      "", ".", "..", "x/y", "x\u{0000}y", ".ACTQL-Publication-Owner.SQLite3", ".actql-publication-owner.sqlite3-journal",
    ] {
    assert_false(valid_project_file_write_temporary_name(name))
  }
}
