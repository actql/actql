///|
test "startup image paths and dependency names use the admitted package spelling" {
  for
    path in [
      "", "/", "lib/", "/lib/main.js", "lib//main.js", "./main.js", "lib/../main.js",
      "lib\\main.js",
    ] {
    assert_false(@initial_control_bootstrap.concrete_startup_image_path(path))
  }
  assert_true(
    @initial_control_bootstrap.concrete_startup_image_path("lib/部品.js"),
  )
  assert_eq(
    @initial_control_bootstrap.startup_image_dependency_name(
      "@module/package/subpath",
    ),
    "@module/package",
  )
  assert_eq(
    @initial_control_bootstrap.startup_image_dependency_name("package/subpath"),
    "package",
  )
  assert_eq(
    @initial_control_bootstrap.startup_image_dependency_name("@module"),
    "",
  )
  assert_eq(
    @initial_control_bootstrap.startup_image_dependency_name("./other.js"),
    "",
  )
  assert_eq(
    @initial_control_bootstrap.startup_image_dependency_name("node:fs"),
    "",
  )
  assert_true(
    @initial_control_bootstrap.startup_image_file_specifier("../main.js"),
  )
  assert_false(
    @initial_control_bootstrap.startup_image_file_specifier("@module/package"),
  )
}

///|
test "startup module format inherits the closest captured package" {
  let visited = []
  let package_type = directory => {
    visited.push(directory)
    match directory {
      "lib/" => "commonjs"
      "" => "module"
      _ => ""
    }
  }
  assert_eq(
    @initial_control_bootstrap.startup_image_module_format(
      "lib/app/main.js", package_type,
    ),
    "commonjs",
  )
  assert_eq(visited, ["lib/app/", "lib/"])
  visited.clear()
  assert_eq(
    @initial_control_bootstrap.startup_image_module_format(
      "bundled/app.js", package_type,
    ),
    "module",
  )
  assert_eq(visited, ["bundled/", ""])
  visited.clear()
  assert_eq(
    @initial_control_bootstrap.startup_image_module_format(
      "lib/a.mjs", package_type,
    ),
    "module",
  )
  assert_eq(
    @initial_control_bootstrap.startup_image_module_format(
      "lib/a.cjs", package_type,
    ),
    "commonjs",
  )
  assert_eq(
    @initial_control_bootstrap.startup_image_module_format(
      "lib/a.json", package_type,
    ),
    "json",
  )
  assert_eq(
    @initial_control_bootstrap.startup_image_module_format(
      "lib/a.node", package_type,
    ),
    "",
  )
  assert_true(visited.is_empty())
}

///|
test "startup image delivery verifies the current original before marking it delivered" {
  let calls = []
  let offer = (selected, covered, has_format) => {
    @initial_control_bootstrap.admit_startup_image_delivery(
      selected,
      () => {
        calls.push("covered")
        covered
      },
      () => calls.push("current"),
      () => {
        calls.push("format")
        has_format
      },
      () => calls.push("delivered"),
    )
  }
  assert_eq(offer(true, true, true), "")
  assert_eq(calls, ["current", "format", "delivered"])
  calls.clear()
  assert_eq(offer(true, true, false), "UncapturedInitialControlImageDomain")
  assert_eq(calls, ["current", "format"])
  calls.clear()
  assert_eq(offer(false, true, false), "UncapturedInitialControlImage")
  assert_eq(offer(false, false, false), "")
  assert_eq(calls, ["covered", "covered"])
}
