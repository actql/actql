///|
test "explicit SDK bootstrap adds bounded read originals with the exact installed Account role" {
  let root = "/private/local"
  let at = "2026-10-12T00:00:00.000Z"
  let old = client_local_product_bootstrap_originals(root, at).unwrap()
  let fresh = client_local_product_sdk_bootstrap_originals(root, at).unwrap()
  let wire = @utf8.decode(fresh.original.common.account)
  let expected =
    #|{"account_id":"local-cli","entries":[{"connection":{"any_of":["local"]},"entry_id":"local-result-original-read","exclusions":[],"operation":{"any_of":["read"]},"outcome":"allow","principal":{"any_of":["local-cli"]},"resource":{"any_of":["result"]}},{"connection":{"any_of":["local"]},"entry_id":"local-run-control","exclusions":[],"operation":{"any_of":["cancel","publish","read","submit"]},"outcome":"allow","principal":{"any_of":["local-cli"]},"resource":{"any_of":["run"]}}],"version":"actql-execution-account-config/0.1"}
  assert_eq(wire, expected)
  assert_eq(
    @authorization.account_configuration_cid_json(wire),
    Ok(
      "sha256:aaa4d96c987f84530038f7a3e41fec16e094a8df585a5ec604d69bab646fb78e",
    ),
  )
  let installed = @authorization.admit_account_configuration_json(wire).unwrap()
  let legacy = @authorization.admit_account_configuration_json(
    @utf8.decode(old.common.account),
  ).unwrap()
  let named : @authorization.AccessTuple = {
    principal: "local-cli",
    connection: "local",
    resource: "result/before_change",
    operation: "read",
  }
  assert_eq(
    @authorization.local_result_read_authority_resource(installed, named, true),
    Some("result"),
  )
  assert_eq(
    @authorization.local_result_read_authority_resource(legacy, named, true),
    None,
  )
  assert_eq(
    @authorization.local_result_read_authority_resource(installed, named, false),
    None,
  )
  assert_eq(
    @authorization.local_result_read_authority_resource(
      legacy,
      { ..named, resource: "result/answer", },
      false,
    ),
    Some("result/answer"),
  )
  assert_eq(
    fresh.original.common.retention_dependencies,
    old.common.retention_dependencies,
  )
  assert_eq(fresh.original.common.retention_policy, old.common.retention_policy)
  assert_eq(fresh.original.common.store, old.common.store)
  assert_eq(fresh.original.common.result_policy, old.common.result_policy)
  let original = @json.parse(old.environment)
  let selected = @json.parse(fresh.original.environment)
  guard original is Object(original_fields) &&
    original_fields.get("host_policy_profile") is Some(Object(original_host)) &&
    original_host.get("capacity") is Some(Object(original_capacity)) &&
    selected is Object(selected_fields) &&
    selected_fields.get("evidence_bundle_cid") is Some(String(evidence)) &&
    selected_fields.get("host_policy_profile") is Some(Object(selected_host)) &&
    selected_host.get("capacity") is Some(Object(selected_capacity)) else {
    fail("expected the ordinary SDK checking environment")
  }
  assert_true(
    admit_client_check_environment_wire(fresh.original.environment, evidence)
    is Some(_),
  )
  assert_eq(
    original_capacity.get("max_artifact_rows"),
    Some(Json::number(1000)),
  )
  assert_eq(
    original_capacity.get("max_model_request_bytes_per_item"),
    Some(Json::number(1000)),
  )
  assert_eq(
    selected_capacity.get("max_model_request_bytes_per_item"),
    Some(Json::number(65536)),
  )
  assert_true(
    client_local_product_sdk_environment_matches(
      old.environment,
      old.environment,
    ),
  )
  assert_true(
    client_local_product_sdk_environment_matches(
      old.environment,
      fresh.original.environment,
    ),
  )
  let (foreign, _) = client_local_product_default_environment(
    old.environment,
    ordinary=true,
    model_request_bytes=65537L,
  ).unwrap()
  assert_false(
    client_local_product_sdk_environment_matches(old.environment, foreign),
  )
  let (before_graph_defaults, _) = product_default_environment(
    old.environment,
    true,
    STANDARD_MODEL_REQUEST_BYTES,
    false,
  ).unwrap()
  assert_true(
    client_local_product_sdk_environment_matches(
      old.environment,
      before_graph_defaults,
    ),
  )
  for
    key in [
      "max_graph_construction_edges", "max_graph_construction_input_rows", "max_graph_construction_nodes",
    ] {
    assert_eq(original_capacity.get(key), None)
    assert_eq(selected_capacity.get(key), Some(Json::number(1000)))
    original_capacity[key] = Json::number(1000)
  }
  original_capacity["max_model_request_bytes_per_item"] = Json::number(65536)
  ignore(original_capacity.remove("max_artifact_rows"))
  assert_eq(selected_capacity.get("max_artifact_rows"), None)
  ignore(original_fields.remove("evidence_bundle_cid"))
  ignore(selected_fields.remove("evidence_bundle_cid"))
  assert_eq(selected, original)
  assert_eq(fresh.original.compute, old.compute)
  assert_eq(
    client_local_run_policy_profile_cid(fresh.profile),
    "sha256:1f4fe66d15e3cb0b6e2515d6f3734202d404fabf980c4939e0b41faef5be2243",
  )
  assert_eq(
    @publication.local_sdk_result_read_selection_cid(fresh.read),
    "sha256:d43d3f7fd92a6df814c534d0f96cb25939b58e47217f61a5d5473e218f276448",
  )
  assert_eq(
    @publication.local_sdk_result_read_selection_parameters(fresh.read).5,
    536870912L,
  )
  assert_true(
    @utf8.encode(client_local_run_policy_profile_wire(fresh.profile)).length() <=
    8192,
  )
  assert_true(
    @utf8.encode(@publication.local_sdk_result_read_selection_wire(fresh.read)).length() <=
    8192,
  )
}

///|
test "explicit SDK metadata does not contain an adoption-time read expiry" {
  let first = client_local_product_sdk_bootstrap_originals(
    "/private/local", "2026-10-12T00:00:00.000Z",
  ).unwrap()
  let later = client_local_product_sdk_bootstrap_originals(
    "/private/local", "2026-10-13T00:00:00.001Z",
  ).unwrap()
  assert_eq(
    client_local_run_policy_profile_wire(first.profile),
    client_local_run_policy_profile_wire(later.profile),
  )
  assert_eq(
    @publication.local_sdk_result_read_selection_wire(first.read),
    @publication.local_sdk_result_read_selection_wire(later.read),
  )
  assert_false(
    @publication.local_sdk_result_read_selection_wire(first.read).contains(
      "expires_at",
    ),
  )
}

///|
test "standard SDK bootstrap keeps the selected Node Account and results Store originals" {
  let root = "/private/standard-node"
  let at = "2026-10-12T00:00:00.000Z"
  let subjects : @authorization.LocalStandardAccountSubjects = {
    account_id: "local-ff286fb0-edf2-42b4-a656-f57898d21339",
    principal: "owner",
    control_connection: "node-control",
    configured_connections: ["source"],
    model_tasks: [],
    request_target: None,
    signing_key_resource: None,
  }
  let wire = @authorization.local_standard_account_configuration(subjects).unwrap()
  let account = @authorization.admit_account_configuration_json(wire).unwrap()
  let bytes = @utf8.encode(wire)
  let fresh = client_local_product_sdk_bootstrap_with_standard_account(
    root,
    at,
    account,
    bytes,
    subjects.principal,
    subjects.control_connection,
  ).unwrap()
  assert_eq(fresh.original.common.account, bytes)
  let expected_store =
    #|{"version":"actql-local-store-owner/0.1","root":"/private/standard-node/results","principalId":"owner"}
  let store = fresh.original.common.store
  assert_eq(store, @utf8.encode(expected_store))
  assert_eq(
    client_local_product_store_authority_for_original(
      root,
      subjects.principal,
      store,
    ),
    Ok(product_cid(expected_store)),
  )
  let read_wire = @publication.local_sdk_result_read_selection_wire(fresh.read)
  let (principal, connection, _, _, _, _, _) = @publication.local_sdk_result_read_selection_parameters(
    fresh.read,
  )
  assert_eq(
    (principal, connection),
    (subjects.principal, subjects.control_connection),
  )
  assert_true(read_wire.contains("\"principal\":\"owner\""))
  assert_true(read_wire.contains("\"connection\":\"node-control\""))
  let profile = client_local_run_policy_profile_cid(fresh.profile)
  let policy = product_cid(@utf8.decode(fresh.original.common.result_policy))
  let read_bytes = @utf8.encode(read_wire)
  assert_eq(
    @publication.local_sdk_requested_named_result_read_candidate_connection(
      read_bytes,
    ),
    Some(connection),
  )
  assert_eq(
    @publication.local_sdk_requested_named_result_read_candidate_connection(
      @utf8.encode(
        read_wire.replace_all(
          old="named_result_read",
          new="original_result_read",
        ),
      ),
    ),
    None,
  )
  let retained = @publication.admit_local_sdk_result_read_selection(
    read_wire,
    profile,
    policy,
    principal~,
    connection~,
    requested_named=true,
  ).unwrap()
  assert_eq(retained, fresh.read)
  assert_eq(
    @publication.admit_local_sdk_result_read_selection(
      read_wire,
      profile,
      policy,
      connection~,
      requested_named=true,
    ),
    Err(ForeignOriginal),
  )
  assert_eq(
    @publication.admit_local_sdk_result_read_selection(
      read_wire,
      profile,
      policy,
      principal~,
      connection="source",
      requested_named=true,
    ),
    Err(ForeignOriginal),
  )
  assert_eq(
    @publication.admit_local_sdk_result_read_selection(
      read_wire,
      profile,
      policy,
      principal~,
      connection~,
    ),
    Err(ForeignOriginal),
  )
  assert_true(
    @publication.local_sdk_result_read_selection_accepts_name(
      retained, "another-result",
    ),
  )
  assert_false(
    @publication.local_sdk_result_read_selection_uses_installed_result_authority(
      retained,
    ),
  )
  assert_eq(
    @authorization.local_result_read_authority_resource(
      account,
      {
        principal,
        connection,
        operation: "read",
        resource: "result/another-result",
      },
      false,
    ),
    Some("result/another-result"),
  )
  let physical : ClientLocalInitializationPhysical = {
    nonce: "0".repeat(64),
    parent: (1UL, 2UL),
    root: (1UL, 3UL),
    source_root: (1UL, 4UL),
    source_file: "account.json",
    source_path: root + "/source",
    source_generation: (1UL, 5UL, bytes.length().to_int64()),
    state_name: client_local_journal_state_directory(),
  }
  let settings = @utf8.encode("typed-settings-test")
  let initialization = client_local_initialization_body(
    account, bytes, settings, physical,
  ).unwrap()
  let installation = select_client_local_journal_installation(
    account, bytes, settings, physical, initialization,
  ).unwrap()
  assert_eq(
    client_local_product_standard_installation_control(
      installation,
      account,
      retained,
      subjects.principal,
    ),
    Ok((principal, connection)),
  )
  assert_eq(
    admit_client_local_product_retained_standard_sdk_control(
      installation, account, read_wire, profile, policy, connection, principal, bytes,
    ).map(control => {
      (
        control.0,
        control.1,
        @publication.local_sdk_result_read_selection_cid(control.2),
      )
    }),
    Ok(
      (
        principal,
        connection,
        @publication.local_sdk_result_read_selection_cid(retained),
      ),
    ),
  )
  assert_eq(
    admit_client_local_product_retained_standard_sdk_control(
      installation, account, read_wire, profile, policy, connection, "another", bytes,
    ),
    Err(UnsupportedAsset),
  )
  let foreign_wire = @authorization.local_standard_account_configuration({
    ..subjects,
    configured_connections: ["other-source"],
  }).unwrap()
  let foreign = @authorization.admit_account_configuration_json(foreign_wire).unwrap()
  assert_eq(
    admit_client_local_product_retained_standard_sdk_control(
      installation,
      account,
      read_wire,
      profile,
      policy,
      connection,
      principal,
      @utf8.encode(foreign_wire),
    ),
    Err(UnsupportedAsset),
  )
  assert_eq(
    client_local_product_standard_installation_control(
      installation,
      foreign,
      retained,
      subjects.principal,
    ),
    Err(UnsupportedAsset),
  )
  let same_contract = client_local_product_sdk_bootstrap_originals(root, at).unwrap()
  assert_eq(fresh.original.environment, same_contract.original.environment)
  assert_eq(fresh.original.compute, same_contract.original.compute)
  assert_eq(
    fresh.original.common.retention_dependencies,
    same_contract.original.common.retention_dependencies,
  )
  assert_eq(
    fresh.original.common.retention_policy,
    same_contract.original.common.retention_policy,
  )
  assert_eq(
    fresh.original.common.result_policy,
    same_contract.original.common.result_policy,
  )
  assert_true(
    client_local_product_sdk_bootstrap_with_standard_account(
      root,
      at,
      account,
      @utf8.encode(wire + "\n"),
      subjects.principal,
      subjects.control_connection,
    )
    is Err(UnsupportedAsset),
  )
  assert_true(
    client_local_product_sdk_bootstrap_with_standard_account(
      root,
      at,
      account,
      bytes,
      subjects.principal,
      "source",
    )
    is Err(UnsupportedAsset),
  )
  assert_true(
    client_local_product_sdk_bootstrap_with_standard_account(
      root,
      at,
      account,
      bytes,
      "another",
      subjects.control_connection,
    )
    is Err(UnsupportedAsset),
  )
  assert_eq(
    client_local_product_store_authority_for_original(root, "another", store),
    Err(UnsupportedAsset),
  )
  assert_eq(
    client_local_product_store_authority_for_original(
      "/private/other-root",
      subjects.principal,
      store,
    ),
    Err(UnsupportedAsset),
  )
  assert_eq(
    client_local_product_store_authority_for_original(
      root,
      subjects.principal,
      @utf8.encode(expected_store + "\n"),
    ),
    Err(UnsupportedAsset),
  )
}

///|
test "standard and protected local-cli SDK bootstrap keep distinct Account admission" {
  let root = "/private/standard-node"
  let at = "2026-10-12T00:00:00.000Z"
  let originals = client_local_product_sdk_bootstrap_originals(root, at).unwrap()
  let account_bytes = originals.original.common.account
  let selected = client_local_product_sdk_bootstrap_with_account(
    root,
    at,
    account_bytes,
    _ => true,
  ).unwrap()
  assert_eq(selected.original.common.account, account_bytes)
  assert_eq(selected.original.common.store, originals.original.common.store)
  let wire = @utf8.decode(account_bytes)
  let old = @authorization.admit_account_configuration_json(wire).unwrap()
  assert_true(
    client_local_product_sdk_bootstrap_with_standard_account(
      root, at, old, account_bytes, "local-cli", "local",
    )
    is Err(UnsupportedAsset),
  )
  let standard_wire = @authorization.local_standard_account_configuration({
    account_id: "local-ff286fb0-edf2-42b4-a656-f57898d21339",
    principal: "owner",
    control_connection: "local",
    configured_connections: [],
    model_tasks: [],
    request_target: None,
    signing_key_resource: None,
  }).unwrap()
  assert_true(
    client_local_product_sdk_bootstrap_with_account(
      root,
      at,
      @utf8.encode(standard_wire),
      _ => true,
    )
    is Err(UnsupportedAsset),
  )
}

///|
test "configured SDK bootstrap keeps the selected Account bytes and control subject" {
  let wire =
    #|{"version":"actql-execution-account-config/0.1","account_id":"configured-account","entries":[]}
  let original = wire + " ".repeat(1_000_001)
  let account = @authorization.admit_account_configuration_json(original).unwrap()
  let bytes = @utf8.encode(original)
  let source = client_local_product_sdk_bootstrap_with_installed_account(
    "/project/.actql/source",
    "2026-12-07T00:00:00.000Z",
    account,
    bytes,
    "host-owner",
    "configured-site",
    ConfiguredHost,
  ).unwrap()
  assert_eq(source.original.common.account, bytes)
  assert_eq(
    @publication.local_sdk_result_read_selection_parameters(source.read).5,
    536870912L,
  )
  let https = client_local_product_sdk_bootstrap_with_installed_account(
    "/project/.actql/source",
    "2026-12-07T00:00:00.000Z",
    account,
    bytes,
    "host-owner",
    "configured-site",
    ConfiguredHttpsHost,
  ).unwrap()
  assert_eq(https.original.common.account, bytes)
  assert_eq(https.original.common.store, source.original.common.store)
  assert_eq(
    https.original.common.retention_policy,
    source.original.common.retention_policy,
  )
  assert_eq(
    https.original.common.result_policy,
    source.original.common.result_policy,
  )
  assert_eq(https.original.environment, source.original.environment)
  let (https_principal, https_connection, _, _, _, https_bytes, https_uses) = @publication.local_sdk_result_read_selection_parameters(
    https.read,
  )
  assert_eq(
    (https_principal, https_connection, https_bytes, https_uses),
    (
      "host-owner",
      "configured-site",
      @publication.LOCAL_SDK_RESULT_STREAM_BYTES,
      1,
    ),
  )
  let (principal, connection, _, _, _, _, _) = @publication.local_sdk_result_read_selection_parameters(
    source.read,
  )
  assert_eq((principal, connection), ("host-owner", "configured-site"))
  assert_true(
    client_local_product_sdk_bootstrap_with_installed_account(
      "/project/.actql/source",
      "2026-12-07T00:00:00.000Z",
      account,
      b"",
      principal,
      connection,
      ConfiguredHost,
    )
    is Err(ConfigurationLimit),
  )
  assert_true(
    client_local_product_sdk_bootstrap_with_installed_account(
      "/project/.actql/source",
      "2026-12-07T00:00:00.000Z",
      account,
      @utf8.encode(wire),
      principal,
      connection,
      ConfiguredHost,
    )
    is Err(UnsupportedAsset),
  )
}

///|
test "installed SDK Mock uses the exact adopted original Result role" {
  let (principal, connection) = client_local_product_default_control()
  let subjects : @authorization.LocalMockAccountSubjects = {
    account_id: principal,
    principal,
    control_connection: connection,
    sources: [("salesforce", "accounts")],
    model_tasks: [],
    request_target: None,
    update_target: None,
    signing_key_resource: None,
  }
  let source = "/project/.actql/source"
  let sdk = client_local_product_sdk_mock_bootstrap_originals(
    source,
    "2026-11-01T00:00:00.000Z",
    subjects,
    [],
    _ => true,
  ).unwrap()
  let read_wire = @publication.local_sdk_result_read_selection_wire(sdk.read)
  let ordinary = client_local_product_sdk_bootstrap_originals(
    source, "2026-11-01T00:00:00.000Z",
  ).unwrap()
  assert_eq(sdk.original.environment, ordinary.original.environment)
  assert_eq(
    @publication.local_sdk_result_read_selection_parameters(sdk.read).5,
    @publication.LOCAL_SDK_RESULT_STREAM_BYTES,
  )
  let profile = client_local_run_policy_profile_cid(sdk.profile)
  let policy = sdk.profile.result_policy_cid
  let settings = @utf8.encode("exact settings")
  fn install(account_body : Bytes) {
    let physical : ClientLocalInitializationPhysical = {
      nonce: "0".repeat(64),
      parent: (1UL, 2UL),
      root: (1UL, 3UL),
      source_root: (1UL, 4UL),
      source_file: "account.json",
      source_path: source,
      source_generation: (1UL, 5UL, account_body.length().to_int64()),
      state_name: client_local_journal_state_directory(),
    }
    let wire = @utf8.decode(account_body) catch { _ => panic() }
    let account = @authorization.admit_account_configuration_json(wire).unwrap()
    let initialization = client_local_initialization_body(
      account, account_body, settings, physical,
    ).unwrap()
    select_client_local_journal_installation(
      account, account_body, settings, physical, initialization,
    ).unwrap()
  }
  let original = install(sdk.original.common.account)
  let selected = admit_client_local_product_installed_sdk_read(
    original, read_wire, profile, policy,
  ).unwrap()
  assert_eq(
    @publication.local_sdk_result_read_selection_wire(selected),
    read_wire,
  )
  let narrow = @publication.issue_local_sdk_result_read_selection(
    profile, policy,
  ).unwrap()
  let narrow_wire = @publication.local_sdk_result_read_selection_wire(narrow)
  assert_eq(
    admit_client_local_product_installed_sdk_read(
      original, narrow_wire, profile, policy,
    ),
    Ok(narrow),
  )
  let fixed_stdout = client_local_default_stdout_read_original(
    sdk.profile,
    "compute.json",
    sdk_read=Some(selected),
  ).unwrap()
  let live_project = client_local_product_sdk_mock_bootstrap_originals(
    source,
    "2026-11-01T00:00:00.000Z",
    subjects,
    [],
    _ => true,
    accepted_run_policy=true,
  ).unwrap()
  let accepted_stdout = client_local_default_stdout_read_original(
    sdk.profile,
    "compute.json",
    sdk_read=Some(live_project.read),
  ).unwrap()
  assert_true(
    fixed_stdout.contains("\"data_policy_cids\":[\"" + policy + "\"]"),
  )
  assert_true(accepted_stdout.contains("\"accepted_run_policy\":true"))
  assert_false(accepted_stdout.contains("\"data_policy_cids\""))
  let live_read = @publication.local_sdk_result_read_selection_wire(
    live_project.read,
  )
  assert_eq(
    admit_client_local_product_installed_sdk_read(
      original, live_read, profile, policy,
    ),
    Ok(live_project.read),
  )
  let ordinary_read = @publication.local_sdk_result_read_selection_wire(
    ordinary.read,
  )
  assert_true(
    @publication.local_sdk_result_read_selection_uses_accepted_run_policy(
      ordinary.read,
    ),
  )
  assert_true(
    ordinary.file_read.unwrap().contains("\"accepted_run_policy\":true"),
  )
  assert_false(ordinary.file_read.unwrap().contains("\"data_policy_cids\""))
  assert_eq(
    admit_client_local_product_installed_sdk_read(
      install(ordinary.original.common.account),
      ordinary_read,
      client_local_run_policy_profile_cid(ordinary.profile),
      ordinary.profile.result_policy_cid,
    ),
    Ok(ordinary.read),
  )
  let no_role = @utf8.encode(
    (@utf8.decode(ordinary.original.common.account) catch { _ => panic() }).replace(
      old="local-result-original-read",
      new="local-result-explicit-read",
    ),
  )
  assert_true(
    admit_client_local_product_installed_sdk_read(
      install(no_role),
      ordinary_read,
      client_local_run_policy_profile_cid(ordinary.profile),
      ordinary.profile.result_policy_cid,
    )
    is Err(UnsupportedAsset),
  )
  let named = @authorization.local_mock_account_configuration(subjects).unwrap()
  let named_original = install(@utf8.encode(named))
  assert_true(
    admit_client_local_product_installed_sdk_read(
      named_original, read_wire, profile, policy,
    )
    is Err(UnsupportedAsset),
  )
  assert_true(
    admit_client_local_product_installed_sdk_read(
      original,
      read_wire + " ",
      profile,
      policy,
    )
    is Err(UnsupportedAsset),
  )
}
