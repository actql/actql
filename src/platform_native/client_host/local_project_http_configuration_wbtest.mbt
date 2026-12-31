///|
fn project_http_configuration_definition(
  selected : NativeLocalProjectHttpConfiguration,
  connector_id : String,
) -> @local.InstalledHttpSourceDefinition raise {
  project_http_configuration_admission(selected, connector_id).definition
}

///|
fn project_http_configuration_admission(
  selected : NativeLocalProjectHttpConfiguration,
  connector_id : String,
) -> @local.InstalledHttpSourceAdmission raise {
  let wire : Json = {
    "version": selected.registration.site_version,
    "apiOrigin": selected.connection.origin,
    "credentialAuthorityId": "test-store",
    "credentialKeyId": "test-source-key",
    "credentialPrivateKeyPath": "/test/source-key.pem",
    "environment": "test",
    "journalRoot": "/test/store",
    "namespaceId": "test",
    "siteGeneration": 0,
    "siteKey": "test-source",
  }
  let cursor = native_local_operator_settings_cursor(
    None,
    wire.stringify(),
    max_input_bytes=65536,
  )
  let site = @local.admit_installed_http_source_site_with_fields(
    cursor,
    selected.registration.site_version,
    selected.registration.site_fields,
    origin=selected.reader.origin,
  ).unwrap()
  selected
  .admit({ principal: "local-cli", site, managed_root: None, }, connector_id, (
    _,
    _,
  ) => true)
  .unwrap()
}

///|
test "project HTTP settings use the registered declaration and the adopted connector ID" {
  let document =
    #|{"version":"actql-connectors/0.1","connections":{"work_calendar":{"connector":"calendar","credentials":{"token":{"path":"./token"}}}}}
  let connections = @host.admit_client_project_connections(document).unwrap()
  guard prepare_native_local_project_http_configuration(
      connections,
      0,
      "/project",
      (_, _) => true,
    )
    is Ok(selected) else {
    fail("Calendar configuration should produce the installed read declaration")
  }
  assert_eq(selected.connection.connection_alias, "work_calendar")
  assert_eq(selected.connection.origin, "https://www.googleapis.com")
  assert_true(selected.connection.token is File("/project/token"))
  let definition = project_http_configuration_definition(
    selected, "installed-calendar",
  )
  assert_eq(
    selected.registration.site_version,
    "actql-installed-calendar-site/0.1",
  )
  assert_eq(definition.connector_id, "installed-calendar")
  assert_eq(definition.declaration.views.map(view => view.resource), [
    "calendars",
  ])
  assert_true(
    prepare_native_local_project_http_configuration(
      connections,
      0,
      "/project",
      (_, _) => false,
    )
    is Err(ProjectHttpConstructionCapacity),
  )
}

///|
test "project HTTP settings report an uninstalled connector at its original field" {
  let document =
    #|{"version":"actql-connectors/0.1","connections":{"work_calendar":{"connector":"uninstalled","credentials":{"token":{"env":"CALENDAR_TOKEN"}}}}}
  let connections = @host.admit_client_project_connections(document).unwrap()
  assert_true(
    prepare_native_local_project_http_configuration(
      connections,
      0,
      "/project",
      (_, _) => true,
    )
    is Err(
      ProjectHttpConnection(
        { path: "connections.work_calendar.connector", reason: Invalid, },
      ),
    ),
  )
}

///|
test "a project REST alias uses the Account's physical connection" {
  let document =
    #|{"version":"actql-connectors/0.1","connections":{"work_calendar":{"connector":"calendar","credentials":{"token":{"env":"CALENDAR_TOKEN"}}}}}
  let original = @host.admit_client_project_connections(document).unwrap()
  guard prepare_native_local_project_http_configuration(
      original,
      0,
      "/project",
      (_, _) => true,
    )
    is Ok(selected) else {
    fail("Calendar declaration must be prepared before checking the alias")
  }
  let table =
    #|{"conversion_law":"actql-calendar-boundaries/0.1","coverage_end_ms":253402300800000,"coverage_start_ms":-62135596800000,"tzdb_version":"test-fixture","version":"actql-tzdb-table/0.1","zones":{"UTC":{"initial_offset_seconds":0,"transitions":[]}}}
  let bytes = @utf8.encode(table)
  let calendar_pin = "sha256:" + @sha.hex(bytes)
  let base_wire = runtime_operator_fixture(
    @host.client_local_product_assets().environment.replace(
      old="\"capacity\":{",
      new="\"calendar\":{\"conversion_law\":\"actql-calendar-boundaries/0.1\",\"table_bytes_cid\":\"" +
        calendar_pin +
        "\",\"tzdb_version\":\"test-fixture\",\"version\":\"actql-calendar-selection/0.1\"},\"capacity\":{",
    ),
  )
  guard @json.parse(base_wire) is Object(base_fields) &&
    base_fields.get("evidence_bundle_cid") is Some(String(evidence)) else {
    fail("Original Product Check Environment")
  }
  let original_wire = @host.admit_client_check_environment_wire(
    base_wire, evidence,
  ).unwrap()
  let original = @host.admit_local_relation_check_environment_from_wire(
    original_wire,
    tea=true,
    calendar=true,
  ).unwrap()
  let base = @checked.checking_environment_with_calendar_artifact(
    original,
    bytes,
    {
      max_bytes: 1000,
      max_nodes: 100,
      max_depth: 8,
      max_zones: 1,
      max_transitions: 0,
    },
    max_selection_work=10000,
  ).unwrap()
  let base_profile = @checked.checking_environment_profile_selection(base)
  let base_calendar = @checked.checking_environment_calendar_profile(base).unwrap()
  let definition = project_http_configuration_definition(
    selected, "installed-calendar",
  )
  let physical = "calendar:installed-calendar"
  let standard = @authorization.local_standard_account_configuration({
    account_id: "local-cli",
    principal: "local-cli",
    control_connection: "local",
    configured_connections: [physical],
    model_tasks: [],
    request_target: None,
    signing_key_resource: None,
  }).unwrap()
  let authored =
    #|{"version":"actql-execution-account-config/0.1","account_id":"local-cli","entries":[{"entry_id":"alias-only","outcome":"allow","principal":{"any_of":["local-cli"]},"connection":{"any_of":["work_calendar"]},"resource":{"any_of":["calendars"]},"operation":{"any_of":["read"]},"exclusions":[]}]}
  let resume_binding = (
    environment : @checked.CheckEnvironment,
    account_cid : String,
  ) => {
    @host.client_checkpoint_installation_resume_binding({
      owner_principal: "local-cli",
      account_id: Some("local-cli"),
      configuration_cid: Some(account_cid),
      source_configuration_cid: None,
      effect_target: None,
      effect_targets: None,
      sources: None,
      site_key: "actql-remote-host",
      realization_key: "source-free-values",
      environment_cid: @checked.checking_environment_cid(environment),
      authority_scope_cid: "sha256:" + "a".repeat(64),
    }).unwrap()
  }
  let read_check = (environment, account) => {
    @host.prepare_funded_client_project_read_check(
      environment,
      [selected],
      entry => {
        query_alias: entry.connection.connection_alias,
        connection: physical,
        declaration: definition.declaration,
        short_listing_alias: false,
      },
      _ => account,
      "local-cli",
      _ => Ok(()),
      issue => issue,
    )
  }
  let bindings = []
  for (wire, allowed) in [(standard, true), (authored, false)] {
    let account = @authorization.admit_account_configuration_json(wire).unwrap()
    let check = read_check(base, account).unwrap()
    assert_true(
      @checked.checking_environment_profile_selection(check.environment) ==
      base_profile,
    )
    let extended_wire = @checked.checking_environment_wire(check.environment)
    assert_false(physical_equal(original_wire, extended_wire))
    let selected_calendar = @checked.checking_environment_calendar_profile(
      check.environment,
    ).unwrap()
    assert_true(
      physical_equal(
        @environment.calendar_selection_environment(
          @environment.selected_calendar_selection(selected_calendar),
        ),
        extended_wire,
      ),
    )
    assert_true(
      physical_equal(
        @environment.selected_calendar_profile(selected_calendar),
        @environment.selected_calendar_profile(base_calendar),
      ),
    )
    guard @json.parse(check.publication) is Object(fields) &&
      fields.get("aliases") is Some(Array(aliases)) else {
      fail("Project Source must publish checked aliases")
    }
    if allowed {
      assert_eq(aliases.length(), 1)
      guard aliases[0] is Object(binding) else { fail("Published alias") }
      assert_eq(
        binding.get("name"),
        Some(Json::string("work_calendar.calendars")),
      )
    } else {
      assert_eq(aliases.length(), 0)
    }
    assert_true(account.retains_original_bytes(@utf8.encode(wire)))
    bindings.push(
      resume_binding(check.environment, account.configuration_cid()),
    )
  }
  let account = @authorization.admit_account_configuration_json(standard).unwrap()
  let same_bytes = @host.admit_client_check_environment_wire(
    base_wire, evidence,
  ).unwrap()
  let wrong_owner = @checked.checking_environment(
    same_bytes,
    base_profile.expressions,
    base_profile.operations,
    calendar=Some(base_calendar),
  )
  assert_true(read_check(wrong_owner, account) is Err(InvalidCheckEnvironment))
  let pending : @checkpoint.ResumeIntentView = {
    state: ResumePending,
    generation: 0L,
    claimant: "",
    lease_expires_ms: 0L,
  }
  let claim = current => {
    @checkpoint.decide_resume_claim(
      pending,
      "worker",
      1000L,
      500L,
      bindings[0],
      current,
    )
  }
  assert_true(claim(bindings[0]) is Ok(ClaimIntent(1L, 1500L)))
  assert_true(claim(bindings[1]) is Ok(ClaimInvalidated(1L)))
  assert_true(
    claim(resume_binding(base, account.configuration_cid()))
    is Ok(ClaimInvalidated(1L)),
  )
}

///|
test "an external Project selects the common REST reader and reports a required SDK transform" {
  let document =
    #|{"version":"actql-connectors/0.1","connections":{"dock":{"connector":"harbor","definition":"./connector.json","credentials":{"token":{"env":"HARBOR_TOKEN"}}}}}
  let wire =
    #|{"version":"actql-rest-connector/0.1","id":"harbor","origin":"https://harbor.test","auth":{"kind":"bearer"},"sources":{"berths":{"read":{"method":"GET","path":"/v1/berths","sizeParameter":"limit"},"pagination":{"kind":"cursor","items":["berths"],"next":["next"],"parameter":"cursor"},"fields":[{"name":"id","type":"string","nullable":false}],"uniqueKey":"id"}}}
  let connections = @host.admit_client_project_connections(document).unwrap()
  assert_eq(
    connections
    .funded_http_definition_path(0, "/project", _ => Ok(()), issue => issue)
    .unwrap(),
    Some("/project/connector.json"),
  )
  let selected = prepare_native_local_project_http_configuration(
    connections,
    0,
    "/project",
    (_, _) => true,
    definition=Some(wire),
  ).unwrap()
  assert_eq(selected.connection.origin, "https://harbor.test")
  assert_true(selected.connection.token is Environment("HARBOR_TOKEN"))
  let definition = project_http_configuration_definition(
    selected, "installed-harbor",
  )
  assert_eq(definition.declaration.views[0].resource, "berths")
  assert_eq(definition.operations[0].name, "harbor:berths:list")
  let transform = wire.replace(
    old="\"sources\":",
    new="\"transform\":\"transform.mjs\",\"sources\":",
  )
  assert_true(
    prepare_native_local_project_http_configuration(
      connections,
      0,
      "/project",
      (_, _) => true,
      definition=Some(transform),
    )
    is Err(
      ProjectHttpConnection(
        { path: "connections.dock.definition", reason: TransformRequiresSdk, },
      ),
    ),
  )
  let decoded = prepare_native_local_project_http_configuration(
    connections,
    0,
    "/project",
    (_, _) => true,
    definition=Some(transform),
    transform=Some(rows => Some(rows)),
  ).unwrap()
  let restored = prepare_native_local_project_http_configuration(
    connections,
    0,
    "/project",
    (_, _) => true,
    definition=Some(transform),
    restoring=true,
  ).unwrap()
  assert_eq(decoded.definition_cid, restored.definition_cid)
  assert_eq(
    project_http_configuration_definition(decoded, "installed-harbor").declaration.views.map(view => {
        view.resource
      },
    ),
    project_http_configuration_definition(restored, "installed-harbor").declaration.views.map(view => {
        view.resource
      },
    ),
  )
}

///|
test "an external REST Site installs each named Source with only its original route" {
  let document =
    #|{"version":"actql-connectors/0.1","connections":{"dock":{"connector":"harbor","definition":"./connector.json","credentials":{"token":{"env":"HARBOR_TOKEN"}}}}}
  let wire =
    #|{"version":"actql-rest-connector/0.1","id":"harbor","origin":"https://harbor.test","auth":{"kind":"bearer"},"sources":{"berths":{"read":{"method":"GET","path":"/v1/berths"},"pagination":{"kind":"single","items":["berths"]},"fields":[{"name":"id","type":"string","nullable":false}],"uniqueKey":"id"},"inspections":{"read":{"method":"GET","path":"/v1/inspections","sizeParameter":"limit"},"pagination":{"kind":"cursor","items":["inspections"],"next":["next"],"parameter":"after"},"fields":[{"name":"inspection_id","type":"string","nullable":false}],"uniqueKey":"inspection_id"}}}
  let connections = @host.admit_client_project_connections(document).unwrap()
  let selected = prepare_native_local_project_http_configuration(
    connections,
    0,
    "/project",
    (_, _) => true,
    definition=Some(wire),
  ).unwrap()
  let admitted = project_http_configuration_admission(
    selected, "installed-harbor",
  )
  assert_eq(selected.connection.origin, "https://harbor.test")
  assert_true(selected.connection.token is Environment("HARBOR_TOKEN"))
  assert_eq(admitted.definition.connector_id, "installed-harbor")
  let views = admitted.definition.declaration.views
  assert_eq(views.length(), 2)
  assert_true(
    views.any(view => view.resource == "berths" && view.fields == ["id"]),
  )
  assert_true(
    views.any(view => {
      view.resource == "inspections" && view.fields == ["inspection_id"]
    }),
  )
  assert_true(admitted.definition.operations.is_empty())
  assert_eq(admitted.resource_operations.length(), 2)
  let berths = admitted.resource_operations.get("berths").unwrap()
  assert_eq(berths.length(), 1)
  assert_eq(berths[0].name, "harbor:berths:list")
  assert_true(berths[0].route is FixedPath("/v1/berths", ExactPath))
  let inspections = admitted.resource_operations.get("inspections").unwrap()
  assert_eq(inspections.length(), 1)
  assert_eq(inspections[0].name, "harbor:inspections:list")
  assert_true(inspections[0].route is FixedPath("/v1/inspections", ExactPath))
  guard admitted.definition.reader is Pages(prepare) else {
    fail("expected the original paged readers")
  }
  let mismatch = @local.installed_http_source_read_selection(
    SourceOccurrenceMismatch,
    views[0].source_ref,
    "foreign-invocation",
  )
  assert_true(prepare(mismatch) is Err(InvalidResponse))
  let transformed = wire.replace(
    old="\"sources\":",
    new="\"transform\":\"rows.mjs\",\"sources\":",
  )
  let issue : @host.ClientProjectHttpConnectionIssue = {
    path: "connections.dock.definition",
    reason: TransformRequiresSingleSource,
  }
  let decoder_calls = Ref(0)
  assert_true(
    prepare_native_local_project_http_configuration(
      connections,
      0,
      "/project",
      (_, _) => true,
      definition=Some(transformed),
      transform=Some(rows => {
        decoder_calls.val += 1
        Some(rows)
      }),
    )
    is Err(ProjectHttpConnection(actual)) &&
    actual == issue,
  )
  assert_eq(decoder_calls.val, 0)
  assert_eq(
    local_project_source_connection_code(issue),
    "connections.dock.definition transform requires exactly one Source",
  )
  let invalid = wire.replace(old="\"id\":\"harbor\"", new="\"id\":\"other\"")
  assert_true(
    prepare_native_local_project_http_configuration(
      connections,
      0,
      "/project",
      (_, _) => true,
      definition=Some(invalid),
    )
    is Err(
      ProjectHttpConnection(
        { path: "connections.dock.definition", reason: Invalid, },
      ),
    ),
  )
}

///|
test "adopted project reads extend only the original automatic Account" {
  let automatic = @authorization.admit_account_configuration_json(
    (
      #|{"version":"actql-execution-account-config/0.1","account_id":"local-cli","entries":[]}
    ),
  ).unwrap()
  let explicit = @authorization.admit_account_configuration_json(
    (
      #|{"version":"actql-execution-account-config/0.1","account_id":"local-cli","entries":[{"entry_id":"decline","outcome":"deny","principal":{"any_of":["local-cli"]},"connection":{"any_of":["calendar:physical"]},"resource":{"any_of":["calendars"]},"operation":{"any_of":["read"]},"exclusions":[]}]}
    ),
  ).unwrap()
  let selected = @authorization.admit_account_configuration_json(
    (
      #|{"version":"actql-execution-account-config/0.1","account_id":"local-cli","entries":[{"entry_id":"adopted","outcome":"allow","principal":{"any_of":["local-cli"]},"connection":{"any_of":["calendar:physical"]},"resource":{"any_of":["calendars"]},"operation":{"any_of":["read"]},"exclusions":[]}]}
    ),
  ).unwrap()
  let authority = NativeLocalSiteSourceAuthority::{
    connection: "calendar:physical",
    account: Some(selected),
    standard_account: Some({ original_cid: automatic.configuration_cid(), }),
    file_locator: None,
  }
  let tuple = @authorization.AccessTuple::{
    principal: "local-cli",
    connection: authority.connection,
    resource: "calendars",
    operation: "read",
  }
  let resolve = (account, target, site) => {
    project_site_read_outcome(
      account,
      site,
      @authorization.evaluate_account(account, target),
      () => @authorization.evaluate_account(selected, target),
    )
  }
  assert_true(
    resolve(automatic, tuple, Some(authority)) is @authorization.Allow(_),
  )
  assert_true(resolve(automatic, tuple, None) is @authorization.Deny(NoMatch))
  assert_true(
    resolve(automatic, { ..tuple, resource: "events", }, Some(authority))
    is @authorization.Deny(NoMatch),
  )
  assert_true(
    resolve(explicit, tuple, Some(authority))
    is @authorization.Deny(Explicit(_)),
  )
  assert_true(
    resolve(explicit, { ..tuple, operation: "create", }, Some(authority))
    is @authorization.Deny(NoMatch),
  )
}
