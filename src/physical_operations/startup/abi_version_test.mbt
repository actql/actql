///|
fn decimal(text : String) -> Double {
  @string.parse_double(text) catch {
    _ => panic()
  }
}

///|
test "startup ABI grammar keeps decimal components and the original optional patch" {
  for valid in ["2.34", "26.0.1", "01.002.000", "9".repeat(400) + ".0"] {
    assert_true(@startup.valid_abi_version(valid))
  }
  for
    invalid in [
      "", "2", ".2", "2.", "2..3", "2.3.", "2.3.4.5", "2.3\n", "２.3", "2.3-beta",
    ] {
    assert_false(@startup.valid_abi_version(invalid))
  }
}

///|
test "installed library ABI reports the first refused library and stops reading requirements" {
  let observed : Array[Int32] = []
  let required = ["2.30", "2.34.1", "2.53"]
  let index = @startup.first_unsupported_library_abi(
    "2.34",
    required.length(),
    position => {
      observed.push(position)
      required[position]
    },
    decimal,
  )
  assert_eq(index, 1)
  assert_eq(observed, [0, 1])
  assert_eq(
    @startup.first_unsupported_library_abi("2.34.1", 1, _ => "2.34.1", decimal),
    -1,
  )
}

///|
test "executable Linux and Darwin compare their existing ABI components" {
  let linux = "linux-x64-gnu"
  let darwin = "darwin-arm64"
  assert_true(
    @startup.installed_executable_abi_available(
      linux, "2.34.1", "2.34", decimal,
    ),
  )
  assert_false(
    @startup.installed_executable_abi_available(
      linux, "2.33.9", "2.34", decimal,
    ),
  )
  assert_false(
    @startup.installed_executable_abi_available(
      linux, "2.35", "2.34.0", decimal,
    ),
  )
  assert_true(
    @startup.installed_executable_abi_available(
      darwin, "26.0.1", "26.0", decimal,
    ),
  )
  assert_false(
    @startup.installed_executable_abi_available(
      darwin, "26.0", "26.0.1", decimal,
    ),
  )
}
