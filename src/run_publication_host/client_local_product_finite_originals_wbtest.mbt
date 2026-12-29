///|
// Independently authored literal, not product output.
let finite_read_selection_fixture = "{\"native\":{\"result_read\":{\"connection\":\"local\",\"data_policy_cids\":[\"sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563\"],\"enabled\":true,\"formats\":[\"csv\",\"json\",\"jsonl\"],\"max_bytes\":536870912,\"max_uses\":1,\"principal\":\"local-cli\",\"purpose\":\"cli-read\",\"result_selection\":{\"authority\":\"original_result_read\",\"kind\":\"requested_original_result\"},\"retention_file\":\"retention.json\",\"run_file\":\"run.json\",\"run_policy_profile_cid\":\"sha256:1f4fe66d15e3cb0b6e2515d6f3734202d404fabf980c4939e0b41faef5be2243\",\"sink\":\"stdout\",\"store_file\":\"store.json\"}},\"version\":\"actql-config/0.1\"}"

///|
let finite_material_selection_fixture = "{\"native\":{\"result_read\":{\"connection\":\"local\",\"data_policy_cids\":[\"sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563\"],\"enabled\":true,\"formats\":[\"json\"],\"max_bytes\":536870912,\"max_uses\":1,\"principal\":\"local-cli\",\"purpose\":\"cli-table\",\"result_selection\":{\"authority\":\"original_result_read\",\"kind\":\"requested_original_result\"},\"retention_file\":\"retention.json\",\"run_file\":\"run.json\",\"run_policy_profile_cid\":\"sha256:1f4fe66d15e3cb0b6e2515d6f3734202d404fabf980c4939e0b41faef5be2243\",\"sink\":\"material\",\"store_file\":\"store.json\"}},\"version\":\"actql-config/0.1\"}"

///|
// Independently authored File selection; no stdout or Material grant is reused.
let finite_file_selection_fixture = "{\"native\":{\"result_read\":{\"connection\":\"local\",\"data_policy_cids\":[\"sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563\"],\"enabled\":true,\"formats\":[\"csv\",\"json\",\"jsonl\"],\"max_bytes\":536870912,\"max_uses\":1,\"principal\":\"local-cli\",\"purpose\":\"cli-file\",\"result_selection\":{\"authority\":\"original_result_read\",\"kind\":\"requested_original_result\"},\"retention_file\":\"retention.json\",\"run_file\":\"run.json\",\"run_policy_profile_cid\":\"sha256:1f4fe66d15e3cb0b6e2515d6f3734202d404fabf980c4939e0b41faef5be2243\",\"sink\":\"file\",\"store_file\":\"store.json\"}},\"version\":\"actql-config/0.1\"}"

///|
test "explicit finite install adds profile within existing selected limits" {
  let originals = client_local_product_finite_originals(
    "/Users/operator/.actql-local",
    "/product/lib/sqlite.dylib",
    "/product/lib/crypto.dylib",
    "2026-10-12T00:00:00.000Z",
    product_test_assets(),
  ).unwrap()
  assert_eq(originals.length(), 10)
  assert_eq(
    product_test_original(originals, "read.json"),
    finite_read_selection_fixture,
  )
  assert_eq(
    product_test_original(originals, "profile.json"),
    run_profile_fixture,
  )
  assert_eq(
    product_test_original(originals, "material-read.json"),
    finite_material_selection_fixture,
  )
  assert_eq(
    product_test_original(originals, "file-read.json"),
    finite_file_selection_fixture,
  )
  let read = product_asset_value(product_test_original(originals, "read.json")).unwrap()
  let fields = product_test_field(read, ["native", "result_read"])
  assert_eq(
    product_test_text(product_test_field(fields, ["run_policy_profile_cid"])),
    "sha256:1f4fe66d15e3cb0b6e2515d6f3734202d404fabf980c4939e0b41faef5be2243",
  )
  assert_true(@canonical.object_field(fields, "expires_at") is None)
  for
    (role, original) in [
      ("run_file", "run.json"),
      ("retention_file", "retention.json"),
      ("store_file", "store.json"),
    ] {
    assert_eq(product_test_text(product_test_field(fields, [role])), original)
  }
  for
    (key, literal) in [
      ("principal", "local-cli"),
      ("connection", "local"),
      ("purpose", "cli-read"),
      ("sink", "stdout"),
    ] {
    assert_eq(product_test_text(product_test_field(fields, [key])), literal)
  }
  let config = product_asset_value(
    product_test_original(originals, "config.json"),
  ).unwrap()
  assert_eq(
    product_test_text(
      product_test_field(config, ["native", "local", "run_policy_profile_file"]),
    ),
    "profile.json",
  )
  let selected = product_test_field(config, [
    "native", "local", "installation_files",
  ])
  guard selected is @canonical.Array(values) else {
    fail("selected originals missing")
  }
  assert_eq(@canonical.array_count(values), 7)
  let legacy = product_test_originals()
  let legacy_account = product_test_original(legacy, "account.json")
  assert_true(legacy_account.contains("\"entry_id\":\"local-result-read\""))
  assert_true(
    legacy_account.contains("\"resource\":{\"any_of\":[\"result/answer\"]}"),
  )
  assert_eq(
    product_test_original(originals, "account.json"),
    legacy_account
    .replace(
      old="\"entry_id\":\"local-result-read\"",
      new="\"entry_id\":\"local-result-original-read\"",
    )
    .replace(
      old="\"resource\":{\"any_of\":[\"result/answer\"]}",
      new="\"resource\":{\"any_of\":[\"result\"]}",
    ),
  )
  for name in ["environment.json", "retention.json", "store.json"] {
    assert_eq(
      product_test_original(originals, name),
      product_test_original(legacy, name),
    )
  }
  // The finite profile changes only its declared object quota. All other
  // Run configuration bytes, policies, manifests and deadlines remain exact.
  let legacy_run = product_test_original(legacy, "run.json")
  assert_eq(legacy_run.split("\"store_objects\":8").to_array().length(), 2)
  assert_eq(
    product_test_original(originals, "run.json"),
    legacy_run.replace_all(
      old="\"store_objects\":8",
      new="\"store_objects\":100000",
    ),
  )
  assert_eq(legacy.length(), 7)
  assert_false(legacy.any(value => value.0 == "profile.json"))
  assert_false(legacy.any(value => value.0 == "file-read.json"))
  assert_true(
    product_test_original(legacy, "read.json").contains(
      "\"expires_at\":\"2026-10-13T00:00:00.000Z\"",
    ),
  )
}

///|
test "finite install profile is stable across adoption time without renewing originals" {
  let first = client_local_product_finite_originals(
    "/Users/operator/.actql-local",
    "/product/lib/sqlite.dylib",
    "/product/lib/crypto.dylib",
    "2026-10-12T00:00:00.000Z",
    product_test_assets(),
  ).unwrap()
  let second = client_local_product_finite_originals(
    "/Users/operator/.actql-local",
    "/product/lib/sqlite.dylib",
    "/product/lib/crypto.dylib",
    "2026-10-13T00:00:00.001Z",
    product_test_assets(),
  ).unwrap()
  assert_eq(product_test_original(first, "profile.json"), run_profile_fixture)
  assert_eq(product_test_original(second, "profile.json"), run_profile_fixture)
  assert_eq(
    product_test_original(first, "read.json"),
    product_test_original(second, "read.json"),
  )
  assert_eq(
    product_test_original(first, "file-read.json"),
    product_test_original(second, "file-read.json"),
  )
  assert_true(
    product_test_original(first, "run.json") !=
    product_test_original(second, "run.json"),
  )
  assert_true(
    product_test_original(first, "run.json").contains(
      "2026-10-13T00:00:00.000Z",
    ),
  )
}

///|
test "SDK defaults use the accepted Run policy and preserve explicit finite selections" {
  let sdk = client_local_product_sdk_bootstrap_originals(
    "/Users/operator/.actql-local/source", "2026-10-12T00:00:00.000Z",
  ).unwrap()
  let expected = finite_read_selection_fixture.replace(
    old="\"run_file\":\"run.json\"",
    new="\"run_file\":\"compute.json\"",
  )
  assert_eq(
    client_local_default_stdout_read_original(sdk.profile, "compute.json"),
    Ok(expected),
  )
  assert_eq(
    client_local_default_stdout_read_original(sdk.profile, "run.json"),
    Ok(finite_read_selection_fixture),
  )
  assert_true(
    client_local_default_stdout_read_original(sdk.profile, "sdk-read.json")
    is Err(UnsupportedAsset),
  )
  assert_eq(
    @publication.local_sdk_result_read_selection_parameters(sdk.read).2,
    "python-local-read",
  )
  let stdout = client_local_default_stdout_read_original(
    sdk.profile,
    "compute.json",
    sdk_read=Some(sdk.read),
  ).unwrap()
  let file = sdk.file_read.unwrap()
  for
    (wire, sink, purpose) in [
      (stdout, "stdout", "cli-read"),
      (file, "file", "cli-file"),
    ] {
    let read = product_test_field(product_asset_value(wire).unwrap(), [
      "native", "result_read",
    ])
    assert_true(
      @canonical.object_field(read, "accepted_run_policy")
      is Some(@canonical.Bool(true)),
    )
    assert_true(@canonical.object_field(read, "data_policy_cids") is None)
    assert_eq(
      product_test_text(product_test_field(read, ["run_file"])),
      "compute.json",
    )
    assert_eq(product_test_text(product_test_field(read, ["sink"])), sink)
    assert_eq(product_test_text(product_test_field(read, ["purpose"])), purpose)
  }
}
