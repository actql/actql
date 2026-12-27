///|
#cfg(target="js")
test "linked assets need a pinned Read and reject a native path or a changed manifest" {
  let scoped = open_fixed_test_read_resources()
  let (host, read, pair) = scoped.originals().unwrap()
  let open = fn(path, platform, command, supplied) {
    open_native_local_packaged_runtime_in_original_read(
      Some((host, read)),
      path,
      "a".repeat(40),
      platform,
      "01".repeat(32),
      4096,
      command_preparation=command,
      original_resources=supplied,
      workerd_wire="{}",
    )
  }
  assert_true(
    open("/native", "workerd", false, Some(pair)) is Err(Refused(InvalidInput)),
  )
  assert_true(
    open("", "darwin-arm64", false, Some(pair)) is Err(Refused(InvalidInput)),
  )
  assert_true(
    open("", "workerd", true, Some(pair)) is Err(Refused(InvalidInput)),
  )
  assert_true(open("", "workerd", false, None) is Err(Refused(InvalidInput)))
  assert_true(
    open("", "workerd", false, Some(pair)) is Err(Refused(InvalidManifest)),
  )
  // The failed opening has already entered cleanup. Only return remains.
  assert_true(
    host.require_local_host_consuming_read_current(pair, read) is Err(_),
  )
  scoped.close().unwrap()
  assert_true(
    open("", "workerd", false, Some(pair))
    is Err(Refused(OriginalHostResources(_))),
  )
}

///|
#cfg(target="js")
test "linked sequence contracts share original Read lifetime without issuing a native library selection" {
  let scoped = open_fixed_test_read_resources()
  let (host, read, pair) = scoped.originals().unwrap()
  let runtime = local_runtime_empty(
    Some((host, read)),
    original_resources=Some(pair),
  )
  let assets = @host.client_local_product_assets()
  host.enter_local_host_phase(pair, HostRead).unwrap()
  runtime.read_scope_entered = true
  // Isolate the identity projection from manifest admission. The terminal
  // newline distinguishes the borrowed wire from reserialized JSON.
  let linked_wire = "{\"platform\":\"workerd\"}\n"
  runtime.linked_manifest = Some(
    (linked_wire, @sha.hex(@utf8.encode(linked_wire))),
  )
  local_runtime_finish_open(
    runtime,
    local_runtime_install_assets(runtime, assets, None),
  ).unwrap()
  |> ignore
  assert_eq(runtime.installed_assets().unwrap().0.registry, assets.registry)
  assert_true(runtime.manifest() is Err(InvalidManifest))
  let expected = "sha256:5c560358827a159da230d802357da704adda81ec48afc3878c77c63c3a07cbd8"
  assert_eq(runtime.runtime_bundle_cid().unwrap(), expected)
  runtime.check_current().unwrap()
  assert_eq(runtime.runtime_bundle_cid().unwrap(), expected)
  runtime.close().unwrap()
  assert_true(runtime.installed_assets() is Err(_))
  assert_true(runtime.runtime_bundle_cid() is Err(_))
  scoped.close().unwrap()
}
