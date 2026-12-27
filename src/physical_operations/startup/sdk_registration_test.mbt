///|
test "SDK startup admits only distinct bounded selectors with an original default and capability" {
  let original : @startup.StartupRegisteredSdkRoute = {
    selector: "selected",
    operation: "structured_generate",
    adapter: "supported",
    model: "unsupported",
  }
  let alternate = { ..original, selector: "alternate", model: "experimental", }
  assert_true(
    @startup.validate_startup_registered_sdk_routes("selected", [
      original, alternate,
    ]),
  )
  assert_false(
    @startup.validate_startup_registered_sdk_routes("absent", [
      original, alternate,
    ]),
  )
  assert_false(
    @startup.validate_startup_registered_sdk_routes("selected", [
      original, original,
    ]),
  )
  assert_false(
    @startup.validate_startup_registered_sdk_routes("", [
      { ..original, selector: "", },
    ]),
  )
  assert_false(
    @startup.validate_startup_registered_sdk_routes("selected", [
      { ..original, operation: "read", },
    ]),
  )
  assert_false(
    @startup.validate_startup_registered_sdk_routes("selected", [
      { ..original, adapter: "unknown", },
    ]),
  )
  assert_false(
    @startup.validate_startup_registered_sdk_routes("selected", [
      { ..original, model: "unknown", },
    ]),
  )
  let boundary = "x".repeat(256)
  assert_true(
    @startup.validate_startup_registered_sdk_routes(boundary, [
      { ..original, selector: boundary, },
    ]),
  )
  let over = boundary + "x"
  assert_false(
    @startup.validate_startup_registered_sdk_routes(over, [
      { ..original, selector: over, },
    ]),
  )
}
