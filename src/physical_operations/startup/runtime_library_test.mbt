///|
test "installed runtime keeps HTTP image names separate and rejects unknown platforms" {
  assert_eq(
    @startup.runtime_http_library_name("darwin-arm64", false),
    "libcurl.4.dylib",
  )
  assert_eq(
    @startup.runtime_http_library_name("darwin-arm64", true),
    "libcurl-model.4.dylib",
  )
  assert_eq(
    @startup.runtime_http_library_name("linux-x64-gnu", false),
    "libcurl.so.4",
  )
  assert_eq(
    @startup.runtime_http_library_name("linux-x64-gnu", true),
    "libcurl-model.so.4",
  )
  assert_eq(@startup.runtime_http_library_name("unsupported", false), "")
}

///|
test "installed runtime admits extra system dependencies only for the selected HTTP image" {
  for
    (platform, ordinary, http) in [
      (
        "darwin-arm64", "/usr/lib/libSystem.B.dylib", "/System/Library/Frameworks/LDAP.framework/Versions/A/LDAP",
      ),
      ("linux-x64-gnu", "libc.so.6", "libgcc_s.so.1"),
    ] {
    assert_true(@startup.runtime_system_dependency(platform, ordinary, false))
    assert_true(@startup.runtime_system_dependency(platform, ordinary, true))
    assert_false(@startup.runtime_system_dependency(platform, http, false))
    assert_true(@startup.runtime_system_dependency(platform, http, true))
    assert_false(
      @startup.runtime_system_dependency(platform, "libcurl.so.4", true),
    )
  }
  assert_false(
    @startup.runtime_system_dependency("unsupported", "libc.so.6", true),
  )
}
