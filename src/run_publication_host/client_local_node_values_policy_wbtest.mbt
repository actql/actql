///|
fn verify_node_values_original_finite_policy(
  issued : String,
  admit : (String) -> ClientLocalNodeValuesAdmission raise,
) -> Unit raise {
  let principal = "owner"
  let connection = "node-control"
  let subjects : @authorization.LocalStandardAccountSubjects = {
    account_id: "local-ff286fb0-edf2-42b4-a656-f57898d21339",
    principal,
    control_connection: connection,
    configured_connections: [],
    model_tasks: [],
    request_target: None,
    signing_key_resource: None,
  }
  let wire = @authorization.local_standard_account_configuration(subjects).unwrap()
  let account = @authorization.admit_account_configuration_json(wire).unwrap()
  let bytes = @utf8.encode(wire)
  let root = "/private/node-values-policy"
  let configured = client_local_product_sdk_bootstrap_with_standard_account(
    root + "/source",
    issued,
    account,
    bytes,
    principal,
    connection,
  ).unwrap()
  fn install(
    account : @authorization.AdmittedAccountConfiguration,
    bytes : Bytes,
  ) {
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
    let settings = b"selected settings"
    let init = client_local_initialization_body(
      account, bytes, settings, physical,
    ).unwrap()
    let installation = select_client_local_journal_installation(
      account, bytes, settings, physical, init,
    ).unwrap()
    let configuration = client_local_configuration_custody_body(
      init,
      (1UL, 6UL, bytes.length().to_int64()),
    ).unwrap()
    let adoption = client_local_journal_custody_body(
      init,
      configuration,
      (1UL, 7UL),
    ).unwrap()
    (installation, adoption)
  }
  let (installation, adoption) = install(account, bytes)
  let profile_wire = @utf8.encode(
    client_local_run_policy_profile_wire(configured.profile),
  )
  let read_wire = @utf8.encode(
    @publication.local_sdk_result_read_selection_wire(configured.read),
  )
  let (selected, data_policy) = select_client_local_node_values_installed_policy(
    installation,
    configured.original.common,
    profile_wire,
    read_wire,
    principal,
    Some(connection),
    adoption,
  ).unwrap()
  assert_eq(
    data_policy,
    "sha256:" + @sha.hex(configured.original.common.result_policy),
  )
  let target = "selected-realization"
  let current_wire = @authorization.local_standard_account_configuration({
    ..subjects,
    request_target: Some((connection, target)),
  }).unwrap()
  let current = @authorization.admit_account_configuration_json(current_wire).unwrap()
  assert_true(
    client_local_node_values_allows_submission(selected, current, target),
  )
  assert_false(
    client_local_node_values_allows_submission(selected, current, "other"),
  )
  assert_false(
    client_local_node_values_allows_submission(selected, account, target),
  )
  let scope = client_local_authority_scope_body(
    account,
    "sha256:" + @sha.hex(adoption),
    principal,
    connection,
  ).unwrap()
  assert_eq(
    client_local_node_values_installed_scope_cid(selected),
    "sha256:" + @sha.hex(scope),
  )
  assert_true(
    select_client_local_node_values_installed_policy(
      installation,
      configured.original.common,
      profile_wire,
      read_wire,
      principal,
      Some(connection),
      adoption,
      bootstrap=ConfiguredHost,
      current_account=Some(current),
    )
    is Err(InvalidOriginal),
  )
  let installed_wire =
    #|{"version":"actql-execution-account-config/0.1","account_id":"configured-account","entries":[]}
  let live_wire =
    #|{"version":"actql-execution-account-config/0.1","account_id":"configured-account","entries":[{"entry_id":"submit","outcome":"allow","principal":{"any_of":["owner"]},"connection":{"any_of":["node-control"]},"resource":{"any_of":["source-free-values"]},"operation":{"any_of":["write"]},"exclusions":[]}]}
  let installed_account = @authorization.admit_account_configuration_json(
    installed_wire,
  ).unwrap()
  let live_account = @authorization.admit_account_configuration_json(live_wire).unwrap()
  let installed_bytes = @utf8.encode(installed_wire)
  let installed_sdk = client_local_product_sdk_bootstrap_with_installed_account(
    root + "/source",
    issued,
    installed_account,
    installed_bytes,
    principal,
    connection,
    ConfiguredHost,
  ).unwrap()
  let names = installed_sdk.source_files().map(file => file.0)
  assert_eq(names, [
    "account.json", "compute.json", "environment.json", "result-policy.json", "retention-policy.json",
    "retention.json", "run-policy-profile.json", "sdk-read.json", "store.json",
  ])
  let (installed_store, installed_adoption) = install(
    installed_account, installed_bytes,
  )
  let source_scope = "sha256:" + @sha.hex(@utf8.encode("local-source-scope"))
  let (configured_policy, _) = select_client_local_node_values_installed_policy(
    installed_store,
    installed_sdk.original.common,
    @utf8.encode(client_local_run_policy_profile_wire(installed_sdk.profile)),
    @utf8.encode(
      @publication.local_sdk_result_read_selection_wire(installed_sdk.read),
    ),
    principal,
    Some(connection),
    installed_adoption,
    bootstrap=ConfiguredHost,
    local_source_scope=Some(source_scope),
    current_account=Some(live_account),
  ).unwrap()
  let installed_adoption_cid = "sha256:" + @sha.hex(installed_adoption)
  let installed_scope = client_local_authority_scope_body(
    installed_account, installed_adoption_cid, principal, connection,
  ).unwrap()
  let different_scope = client_local_authority_scope_body(
    live_account, installed_adoption_cid, principal, connection,
  ).unwrap()
  assert_true(
    configured_policy.matches_configured_run_scope(
      "sha256:" + @sha.hex(installed_scope),
    ),
  )
  assert_eq(
    configured_policy.referenced_scope("sha256:" + @sha.hex(installed_scope)),
    CurrentScope,
  )
  assert_eq(
    configured_policy.referenced_scope(source_scope),
    RetainedSourceScope,
  )
  assert_false(configured_policy.retained_https_read_only())
  assert_true(configured_policy.allows_operation("submit-intent"))
  let retained_https = client_local_product_sdk_bootstrap_with_installed_account(
    root + "/source",
    issued,
    installed_account,
    installed_bytes,
    principal,
    connection,
    ConfiguredHttpsHost,
  ).unwrap()
  let profile = client_local_run_policy_profile_wire(retained_https.profile)
  let sdk_read = @utf8.encode(
    @publication.local_sdk_result_read_selection_wire(retained_https.read),
  )
  let (https_policy, _) = select_client_local_node_values_installed_policy(
    installed_store,
    retained_https.original.common,
    @utf8.encode(profile),
    sdk_read,
    principal,
    Some(connection),
    installed_adoption,
    bootstrap=ConfiguredHttpsHost,
    https_scope=Some(source_scope),
    current_account=Some(live_account),
  ).unwrap()
  assert_eq(
    https_policy.configured_https_adoption_account(
      installed_account, installed_adoption_cid,
    ),
    Some("configured-account"),
  )
  assert_eq(
    https_policy.configured_https_adoption_account(
      live_account, installed_adoption_cid,
    ),
    None,
  )
  assert_eq(
    https_policy.configured_https_adoption_account(
      installed_account, source_scope,
    ),
    None,
  )
  let select_for_local_read = (wire, reader, site, current) => {
    select_client_local_node_values_installed_policy(
      installed_store,
      retained_https.original.common,
      @utf8.encode(wire),
      sdk_read,
      reader,
      Some(site),
      installed_adoption,
      bootstrap=ConfiguredHost,
      retained_other_transport_scope=Some(source_scope),
      current_account=Some(current),
    )
  }
  let (read_only, _) = select_for_local_read(
    profile, principal, connection, live_account,
  ).unwrap()
  assert_true(read_only.retained_https_read_only())
  assert_eq(
    read_only.configured_https_adoption_account(
      installed_account, installed_adoption_cid,
    ),
    None,
  )
  assert_eq(read_only.saved_policy().0, retained_https.profile)
  assert_eq(read_only.referenced_scope(source_scope), CurrentScope)
  assert_true(read_only.allows_operation("read"))
  assert_true(read_only.allows_operation("reconcile"))
  for
    operation in [
      "submit-intent", "submit-named-intent", "restart-intent", "resolve", "cancel",
    ] {
    assert_false(read_only.allows_operation(operation))
  }
  assert_false(
    client_local_node_values_allows_submission(
      read_only, live_account, "source-free-values",
    ),
  )
  assert_true(
    select_for_local_read(profile, "foreign", connection, live_account)
    is Err(InvalidOriginal),
  )
  assert_true(
    select_for_local_read(profile, principal, "foreign", live_account)
    is Err(InvalidOriginal),
  )
  assert_true(
    select_for_local_read(profile, principal, connection, account)
    is Err(InvalidOriginal),
  )
  assert_true(
    select_for_local_read(profile + " ", principal, connection, live_account)
    is Err(ForeignProfile),
  )
  assert_false(
    configured_policy.matches_configured_run_scope(
      "sha256:" + @sha.hex(different_scope),
    ),
  )
  assert_eq(
    configured_policy.referenced_scope("sha256:" + @sha.hex(different_scope)),
    ForeignScope,
  )
  assert_true(RetainedSourceScope.read_action("wait") is CheckRetainedRunRead)
  assert_true(
    RetainedSourceScope.read_action("result-describe")
    is CheckRetainedResultConnection,
  )
  assert_true(RetainedSourceScope.read_action("cancel") is DenyRetainedRead)
  assert_true(CurrentScope.read_action("cancel") is CheckInstalledRead)
  assert_true(ForeignScope.submission_action(true) is DenyReferencedSubmission)
  assert_true(ForeignScope.submission_action(false) is CheckCurrentSubmission)
  assert_true(
    RetainedSourceScope.submission_action(true) is CheckRetainedSubmission,
  )

  assert_true(
    select_client_local_node_values_installed_policy(
      installation,
      configured.original.common,
      profile_wire,
      read_wire,
      "foreign",
      None,
      adoption,
    )
    is Err(InvalidOriginal),
  )
  assert_true(
    select_client_local_node_values_installed_policy(
      installation,
      configured.original.common,
      profile_wire,
      read_wire,
      principal,
      Some("foreign-connection"),
      adoption,
    )
    is Err(InvalidOriginal),
  )
  let retention = issue_client_local_run_retention_policy(
    configured.profile,
    issued,
  ).unwrap()
  let first = admit(client_local_node_values_installed_scope_cid(selected))
  let (_, reference, request, definition, _, _) = client_local_node_values_admission_originals(
    first,
  )
  let original = bind_client_local_node_values_policy(
    first, selected, retention,
  ).unwrap()
  let body = client_local_run_policy_original_body(original)
  assert_true(
    @utf8.decode(body).contains("actql-local-run-policy-original/0.1"),
  )
  assert_eq(
    @publication.result_retention_available_until(retention),
    Ok("2026-10-13T00:00:00.000Z"),
  )
  let read_cid = @publication.local_sdk_result_read_selection_cid(selected.read)
  let restored = admit_client_local_run_policy_original(
    body,
    selected.profile,
    reference,
    request,
    definition,
    selected.adoption_cid,
    read_cid,
  ).unwrap()
  assert_eq(client_local_run_policy_original_body(restored), body)
  assert_eq(
    @publication.publication_contract_identity(
      client_local_run_policy_original_retention(restored),
    ),
    @publication.publication_contract_identity(retention),
  )
  let shifted = issue_client_local_run_retention_policy(
    configured.profile,
    "2026-10-12T00:00:00.001Z",
  ).unwrap()
  assert_true(
    bind_client_local_node_values_policy(first, selected, shifted)
    is Err(InvalidOriginal),
  )
  assert_true(
    admit_client_local_run_policy_original(
      body,
      selected.profile,
      reference,
      request,
      definition,
      "sha256:" + "1".repeat(64),
      read_cid,
    )
    is Err(InvalidOriginal),
  )
  let unrelated_dependency = client_local_run_policy_retention_bodies(
      selected.profile,
      configured.original.common.retention_dependencies,
    ).unwrap()[0]
  verify_node_values_first_write(
    first, selected, unrelated_dependency, retention,
  )
  verify_node_infer_first_write(selected, issued)
}

///|
test "restore the installed CLI Account's original control in the Node Values policy" {
  let root = "/private/node-retained-cli"
  let source = root + "/source"
  let configured = client_local_product_sdk_bootstrap_originals(
    source, "2026-10-12T00:00:00.000Z",
  ).unwrap()
  let originals = configured.original.common
  let bytes = originals.account
  let account = @authorization.admit_account_configuration_json(
    @utf8.decode(bytes),
  ).unwrap()
  let physical : ClientLocalInitializationPhysical = {
    nonce: "0".repeat(64),
    parent: (1UL, 2UL),
    root: (1UL, 3UL),
    source_root: (1UL, 4UL),
    source_file: "account.json",
    source_path: source,
    source_generation: (1UL, 5UL, bytes.length().to_int64()),
    state_name: client_local_journal_state_directory(),
  }
  let settings = b"original SDK settings"
  let initialization = client_local_initialization_body(
    account, bytes, settings, physical,
  ).unwrap()
  let installation = select_client_local_journal_installation(
    account, bytes, settings, physical, initialization,
  ).unwrap()
  let configuration = client_local_configuration_custody_body(
    initialization,
    (1UL, 6UL, bytes.length().to_int64()),
  ).unwrap()
  let adoption = client_local_journal_custody_body(
    initialization,
    configuration,
    (1UL, 7UL),
  ).unwrap()
  let profile = @utf8.encode(
    client_local_run_policy_profile_wire(configured.profile),
  )
  let sdk_read = @utf8.encode(
    @publication.local_sdk_result_read_selection_wire(configured.read),
  )
  let (selected, _) = select_client_local_node_values_installed_policy(
    installation,
    originals,
    profile,
    sdk_read,
    "actual-os-user",
    None,
    adoption,
  ).unwrap()
  let (principal, connection) = client_local_product_default_control()
  assert_eq(
    client_local_node_values_installed_control(selected),
    (principal, connection, false),
  )
  assert_true(
    client_local_node_values_allows_submission(
      selected, account, "unused-realization",
    ),
  )
  let scope = client_local_authority_scope_body(
    account,
    "sha256:" + @sha.hex(adoption),
    principal,
    connection,
  ).unwrap()
  assert_eq(
    client_local_node_values_installed_scope_cid(selected),
    "sha256:" + @sha.hex(scope),
  )
  assert_true(
    select_client_local_node_values_installed_policy(
      installation,
      originals,
      profile,
      sdk_read,
      "actual-os-user",
      Some("other"),
      adoption,
    )
    is Err(InvalidOriginal),
  )
  let transport_scope = "sha256:" + @sha.hex(b"fresh HTTPS")
  fn reopen(
    caller : String,
    peer : String,
    current : @authorization.AdmittedAccountConfiguration,
    wire : Bytes,
    restore : Bool,
  ) -> Result[
    (ClientLocalNodeValuesInstalledPolicy, String),
    ClientLocalRunPolicyProfileIssue,
  ] {
    select_client_local_node_values_installed_policy(
      installation,
      originals,
      wire,
      sdk_read,
      caller,
      Some(peer),
      adoption,
      bootstrap=ConfiguredHttpsHost,
      restore_https_installation=restore,
      https_scope=Some(transport_scope),
      current_account=Some(current),
    )
  }
  let (mounted, _) = reopen(principal, connection, account, profile, true).unwrap()
  assert_false(selected.uses_restored_local_result_authority())
  assert_true(mounted.uses_restored_local_result_authority())
  let named : @authorization.AccessTuple = {
    principal,
    connection,
    resource: "result/calendars",
    operation: "read",
  }
  let current = @authorization.AccountDecisionMemo::new(account)
  assert_true(current.evaluate(named) is Deny(NoMatch))
  assert_eq(
    current.local_result_read_authority_resource(
      named,
      mounted.uses_restored_local_result_authority(),
    ),
    Some("result"),
  )
  assert_eq(mounted.saved_policy(), selected.saved_policy())
  assert_eq(mounted.referenced_scope("sha256:" + @sha.hex(scope)), CurrentScope)
  assert_eq(mounted.referenced_scope(transport_scope), ForeignScope)
  assert_eq(
    mounted.configured_https_adoption_account(
      account,
      "sha256:" + @sha.hex(adoption),
    ),
    Some(account.account_id()),
  )
  assert_eq(
    mounted.configured_https_adoption_account(account, transport_scope),
    None,
  )
  assert_eq(
    selected.configured_https_adoption_account(
      account,
      "sha256:" + @sha.hex(adoption),
    ),
    None,
  )
  assert_true(
    client_local_node_values_allows_submission(
      mounted, account, "unused-realization",
    ),
  )
  let denied = @authorization.admit_account_configuration_json(
    (
      #|{"version":"actql-execution-account-config/0.1","account_id":"local-cli","entries":[]}
    ),
  ).unwrap()
  assert_eq(
    @authorization.AccountDecisionMemo::new(denied).local_result_read_authority_resource(
      named,
      mounted.uses_restored_local_result_authority(),
    ),
    None,
  )
  let foreign = @authorization.admit_account_configuration_json(
    (
      #|{"version":"actql-execution-account-config/0.1","account_id":"other","entries":[]}
    ),
  ).unwrap()
  assert_false(
    client_local_node_values_allows_submission(
      mounted, denied, "unused-realization",
    ),
  )
  assert_true(
    reopen(principal, connection, foreign, profile, true)
    is Err(InvalidOriginal),
  )
  assert_true(
    reopen("other", connection, account, profile, true) is Err(InvalidOriginal),
  )
  assert_true(
    reopen(principal, "other", account, profile, true) is Err(InvalidOriginal),
  )
  assert_true(
    reopen(
      principal,
      connection,
      account,
      @utf8.encode(@utf8.decode(profile) + " "),
      true,
    )
    is Err(ForeignProfile),
  )
  assert_true(
    reopen(principal, connection, account, profile, false)
    is Err(ForeignProfile),
  )
}
