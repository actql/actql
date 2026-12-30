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

///|
test "ordinary package reuse retains the original ordered dependencies and release image" {
  let release : @startup.StartupPackageReleaseImage = {
    version: "0.0.3",
    bytes: 73.0,
    sha256: "original-release-image",
  }
  let manifest : @startup.StartupPackageFileImage = {
    path: "package.json",
    bytes: 80.0,
    sha256: "original-manifest",
    release: Some(release),
  }
  let edge : @startup.StartupPackageImageLink = {
    name: "transport",
    local_flag: -1,
  }
  let original : @startup.StartupPackageImage = {
    name: "@fixture/adapter",
    version: "0.0.0-development",
    release_version: Some("0.0.3"),
    files: 1,
    image: _ => manifest,
    edges: 1,
    edge: _ => edge,
  }
  assert_true(@startup.startup_same_package_image(original, original))
  assert_false(
    @startup.startup_same_package_image(original, {
      ..original,
      image: _ => { ..manifest, release: Some({ ..release, bytes: 74.0, }), },
    }),
  )
  assert_false(
    @startup.startup_same_package_image(original, {
      ..original,
      edge: _ => { ..edge, local_flag: 0, },
    }),
  )
}
