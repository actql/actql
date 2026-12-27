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

///|
test "SDK startup bounds the installation and charges routes across providers" {
  assert_eq(@startup.startup_registered_sdk_route_budget(0, 0), 0)
  assert_eq(@startup.startup_registered_sdk_route_budget(64, 0), 64)
  assert_eq(@startup.startup_registered_sdk_route_budget(65, 0), 0)
  assert_eq(@startup.startup_registered_sdk_route_budget(2, -1), 0)
  assert_eq(@startup.startup_registered_sdk_route_budget(2, 33), 31)
  assert_eq(@startup.startup_registered_sdk_route_budget(2, 64), 0)
  assert_eq(@startup.startup_registered_sdk_route_budget(2, 65), 0)
  let routes : FixedArray[@startup.StartupRegisteredSdkRoute] = FixedArray::makei(
    64,
    i => {
      selector: i.to_string(),
      operation: "structured_generate",
      adapter: "supported",
      model: "supported",
    },
  )
  assert_true(@startup.validate_startup_registered_sdk_routes("63", routes))
  assert_false(
    @startup.validate_startup_registered_sdk_routes(
      "63",
      FixedArray::makei(65, i => { ..routes[0], selector: i.to_string(), }),
    ),
  )
}

///|
test "installation checks provider identity before routes and spends each adapter closure once" {
  let first : @startup.StartupSdkRegistration = {
    provider: "one",
    adapter: "external",
    images: true,
  }
  let second = { ..first, provider: "two", }
  let bundled = { ..second, adapter: "builtin", images: false, }
  let seen : Array[Int32] = []
  let inspected : Array[Int32] = []
  let admit = fn(
    other : @startup.StartupSdkRegistration,
    count : Int32,
    same : Bool,
  ) {
    seen.clear()
    inspected.clear()
    @startup.admit_startup_sdk_installation(
      2,
      "builtin",
      i => if i == 0 { first } else { other },
      (i, remaining) => {
        seen.push(remaining)
        if i == 0 {
          33
        } else {
          count
        }
      },
      (a, b) => a == 0 && b == 1 && same,
      i => {
        inspected.push(i)
        true
      },
    )
  }
  assert_true(admit(second, 31, true))
  assert_eq(seen, [64, 31])
  assert_eq(inspected, [0])
  assert_false(admit(first, 1, true))
  assert_eq(seen, [64])
  assert_false(admit(second, 32, true))
  assert_false(admit(second, 31, false))
  assert_eq(inspected, [0])
  assert_true(admit(bundled, 31, false))
  assert_eq(inspected, [0])
  assert_false(admit({ ..bundled, images: true, }, 1, true))
  assert_false(admit({ ..second, images: false, }, 1, true))
  assert_true(admit({ ..second, adapter: "other", }, 1, false))
  assert_eq(inspected, [0, 1])
}
