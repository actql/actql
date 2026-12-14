///|
test "recognized filesystem platforms agree with the selected Native images" {
  inspect(
    @startup.compiled_platform_name(1) ==
    @startup.node_files_platform_name("darwin", "arm64"),
    content="true",
  )
  inspect(
    @startup.compiled_platform_name(2) ==
    @startup.node_files_platform_name("linux", "x64"),
    content="true",
  )
  inspect(
    @startup.node_files_platform_name("darwin", "x64") is Some("darwin-x64"),
    content="true",
  )
  inspect(
    @startup.node_files_platform_name("linux", "arm64") is None,
    content="true",
  )
  inspect(@startup.compiled_platform_name(0) is None, content="true")
}
