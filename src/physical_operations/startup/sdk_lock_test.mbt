///|
test "external SDK lock selects the nearest installed slots and preserves optional peers" {
  let package_facts : FixedArray[@startup.StartupLockedPackage] = [
    {
      name: "@fixture/adapter",
      version: "1.0.0",
      required: ["helper", "@fixture/sdk", "optional-peer"],
      optional: _ => false,
      optional_peer: name => name == "optional-peer",
      dependencies: [
        { name: "helper", target: 1, },
        { name: "@fixture/sdk", target: 2, },
      ],
    },
    {
      name: "helper",
      version: "1.0.0",
      required: ["@fixture/sdk"],
      optional: _ => false,
      optional_peer: _ => false,
      dependencies: [{ name: "@fixture/sdk", target: 2, }],
    },
    {
      name: "@fixture/sdk",
      version: "2.0.0",
      required: [],
      optional: _ => false,
      optional_peer: _ => false,
      dependencies: [],
    },
  ]
  let slots : Map[String, @startup.StartupLockSlot] = {
    "": { name: Some("@fixture/adapter"), version: () => "1.0.0", },
    "node_modules/helper": { name: Some("helper"), version: () => "1.0.0", },
    "node_modules/@fixture/sdk": { name: None, version: () => "2.0.0", },
  }
  let check = () => {
    @startup.validate_startup_sdk_lock(
      3,
      package_facts.length(),
      index => package_facts[index],
      slot => slots.contains(slot),
      slot => slots[slot],
    )
  }
  assert_true(check())
  // A nearer entry is the actual lock selection. The hoisted equal-version
  // SDK is no longer an admissible fallback for this edge.
  slots["node_modules/helper/node_modules/@fixture/sdk"] = {
    name: None,
    version: () => "3.0.0",
  }
  assert_false(check())
  ignore(slots.remove("node_modules/helper/node_modules/@fixture/sdk"))
  // Losing the one admissible slot leaves both originally checked edges open.
  ignore(slots.remove("node_modules/@fixture/sdk"))
  assert_false(check())
}
