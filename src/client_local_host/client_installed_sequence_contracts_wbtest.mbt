///|
test "installed sequence contracts are directly admitted independent originals" {
  let assets = @publication_host.client_local_product_assets()
  let original = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let other = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  assert_false(physical_equal(original, other))
  assert_true(
    prepare_installed_sequence_contracts("{}", "{}", None, None)
    is Err(Unsupported),
  )
  let before = original.original.value
  let after = original.original.value
  assert_true(physical_equal(before, after))
  assert_false(
    client_local_sequence_selection_matches(
      original,
      assets.values + " ",
      Some(assets.fragment),
      assets.ordered,
    ),
  )
  assert_true(
    client_local_sequence_selection_matches(
      original,
      assets.values,
      None,
      assets.ordered,
    ),
  )
  assert_false(
    client_local_sequence_selection_matches(
      original,
      assets.values,
      Some(assets.fragment),
      Some("{}"),
    ),
  )
}

///|
test "shared Compute checks the exact original wires before reusing the installed token" {
  let assets = @publication_host.client_local_product_assets()
  let installed = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let wire = @publication_host.client_local_product_compute_original(
    assets.registry,
    assets.values,
    assets.fragment,
    assets.ordered,
  ).unwrap()
  let original = admit_client_local_shared_compute_original(
    @utf8.encode(wire),
    assets.registry,
    assets.values,
    assets.fragment,
    assets.ordered,
    Some(installed),
  ).unwrap()
  assert_true(physical_equal(original, installed))
  assert_true(
    admit_client_local_shared_compute_original(
      @utf8.encode(wire + " "),
      assets.registry,
      assets.values,
      assets.fragment,
      assets.ordered,
      Some(installed),
    )
    is Err(Unsupported),
  )
  assert_true(
    admit_client_local_shared_compute_original(
      @utf8.encode(wire),
      assets.registry + " ",
      assets.values,
      assets.fragment,
      assets.ordered,
      Some(installed),
    )
    is Err(Unsupported),
  )
  let narrower = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    None,
    None,
  ).unwrap()
  let checked = admit_client_local_shared_compute_original(
    @utf8.encode(wire),
    assets.registry,
    assets.values,
    assets.fragment,
    assets.ordered,
    Some(narrower),
  ).unwrap()
  assert_false(physical_equal(checked, narrower))
}

///|
test "shared Run consumes the existing Native document and exact SDK Compute original" {
  let assets = @publication_host.client_local_product_assets()
  let root = "/private/local"
  let at = "2026-10-12T00:00:00.000Z"
  let originals = @publication_host.client_local_product_finite_originals(
    root, "/private/lib/sqlite.dylib", "/private/lib/crypto.dylib", at, assets,
  ).unwrap()
  let run = originals.iter().find_first(entry => entry.0 == "run.json").unwrap().1
  let node = @source.parse_json_bytes_preserving(run, {
    max_input_bytes: 65536,
    max_nodes: 8192,
    max_depth: 64,
  }).unwrap()
  let cursor = @decode.admit(node, {
    max_nodes: 8192,
    max_depth: 64,
    max_string_bytes: 65536,
    max_total_string_bytes: 65536,
  }).unwrap()
  let sdk = @publication_host.client_local_product_sdk_bootstrap_originals(
    root, at,
  ).unwrap()
  let legacy = admit_client_local_run_installation_data(cursor).unwrap()
  assert_eq(legacy.source_free.unwrap().values_max_rows, None)
  let token = legacy.source_free.unwrap().installed_contracts
  let shared = admit_client_local_shared_run_installation_data(
    cursor,
    @utf8.encode(sdk.original.compute),
    Some(token),
  ).unwrap()
  assert_eq(shared.store_authority_cid, legacy.store_authority_cid)
  assert_eq(shared.retention_policy_wire, legacy.retention_policy_wire)
  assert_true(
    physical_equal(shared.source_free.unwrap().installed_contracts, token),
  )
  assert_true(
    admit_client_local_shared_run_installation_data(
      cursor,
      @utf8.encode(sdk.original.compute + " "),
      Some(token),
    )
    is Err(InvalidLocalValuesInstalledContracts),
  )
}

///|
test "selected Run original bounds explicit Values rows to a positive signed 32-bit integer" {
  let assets = @publication_host.client_local_product_assets()
  let originals = @publication_host.client_local_product_finite_originals(
    "/private/local",
    "/private/lib/sqlite.dylib",
    "/private/lib/crypto.dylib",
    "2026-10-12T00:00:00.000Z",
    assets,
  ).unwrap()
  let run = originals.iter().find_first(entry => entry.0 == "run.json").unwrap().1
  let original = @utf8.decode(run)
  let admit = (rows : String) => {
    let text = original.replace(
      old="\"source_free\":{",
      new="\"source_free\":{\"values_max_rows\":" + rows + ",",
    )
    let node = @source.parse_json_bytes_preserving(@utf8.encode(text), {
      max_input_bytes: 65536,
      max_nodes: 8192,
      max_depth: 64,
    }).unwrap()
    let cursor = @decode.admit(node, {
      max_nodes: 8192,
      max_depth: 64,
      max_string_bytes: 65536,
      max_total_string_bytes: 65536,
    }).unwrap()
    admit_client_local_run_installation_data(cursor)
  }
  for rows in [1, 10001, 100000, 2147483647] {
    assert_eq(
      admit(rows.to_string()).unwrap().source_free.unwrap().values_max_rows,
      Some(rows),
    )
  }
  for rows in ["null", "0", "-1", "1.5", "2147483648", "\"121\""] {
    assert_true(admit(rows) is Err(InvalidLocalRunLimits))
  }
}

///|
test "required sequence preparation retains exact installed nominal owner" {
  let prepared = result_envelope_fixture()
  let assets = @publication_host.client_local_product_assets()
  let original = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let other = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let sequence = prepare_installed_managed_source_free_with_contracts(
    prepared,
    original,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
    retained_output=true,
    provider_factory=_ => [],
  ).unwrap()
  assert_true(physical_equal(sequence.installed_contracts, original))
  assert_true(
    installed_source_free_preparation_matches(
      sequence,
      Pure(prepared),
      original,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
    ),
  )
  assert_false(
    installed_source_free_preparation_matches(
      sequence,
      Pure(prepared),
      other,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
    ),
  )
  assert_true(
    prepare_installed_managed_source_free_with_contracts(
      prepared,
      original,
      assets.values + " ",
      Some(assets.fragment),
      assets.ordered,
      retained_output=true,
      provider_factory=_ => [],
    )
    is Err(Unsupported),
  )
}

///|
test "optional prefix capabilities are selected from the same installed bundle" {
  let assets = @publication_host.client_local_product_assets()
  let original = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  assert_true(
    client_local_sequence_selection_matches(original, assets.values, None, None),
  )
  assert_false(
    client_local_sequence_selection_matches(
      original,
      assets.values,
      Some("{}"),
      None,
    ),
  )
  assert_false(
    client_local_sequence_selection_matches(
      original,
      assets.values,
      None,
      Some("{}"),
    ),
  )
  let prepared = result_envelope_fixture()
  assert_true(
    prepare_client_local_sequences_owned(
      Pure(prepared),
      original,
      assets.values,
      None,
      None,
    ).to_option()
    is Some(_),
  )
}
