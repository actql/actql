///|
test "selected packages and unloaded facades cover the same original census" {
  let dependency : @startup.StartupPackageEdge = {
    name: "transport",
    index: () => 0,
    local_link: () => false,
  }
  let sdk : @startup.StartupPackageEdge = {
    name: "@actql/provider-ai-sdk",
    index: () => 1,
    local_link: () => false,
  }
  let local_link : @startup.StartupPackageEdge = {
    name: "@actql/local-node",
    index: () => abort("an explicit local edge has no external package index"),
    local_link: () => true,
  }
  let names = ["transport", "@actql/provider-ai-sdk", "sdk-dependency"]
  let children : FixedArray[FixedArray[@startup.StartupPackageEdge]] = [
    [],
    [
      local_link,
      { name: "sdk-dependency", index: () => 2, local_link: () => false, },
    ],
    [],
  ]
  let check = (public_node : FixedArray[@startup.StartupPackageEdge]?) => {
    @startup.validate_startup_package_coverage(
      names.length(),
      index => index == 0,
      index => names[index],
      index => children[index],
      Some(sdk),
      public_node,
    )
  }
  assert_eq(
    @startup.startup_package_edge_index(names.length(), dependency, index => {
      names[index]
    }),
    0,
  )
  assert_true(check(Some([local_link, dependency])))
  assert_false(check(Some([dependency])))
  children[1] = [local_link]
  assert_false(check(Some([local_link, dependency])))
}
