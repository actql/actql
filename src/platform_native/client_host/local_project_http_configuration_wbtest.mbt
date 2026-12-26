///|
fn project_http_configuration_definition(
  selected : NativeLocalProjectHttpConfiguration,
  connector_id : String,
) -> @local.InstalledHttpSourceDefinition raise {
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
  .unwrap().definition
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
test "a Slack project connection admits the registered workspace views" {
  let document =
    #|{"version":"actql-connectors/0.1","connections":{"team":{"connector":"slack","workspace_id":"T-123","credentials":{"token":{"env":"SLACK_TOKEN"}}}}}
  let connections = @host.admit_client_project_connections(document).unwrap()
  let selected = prepare_native_local_project_http_configuration(
    connections,
    0,
    "/project",
    (_, _) => true,
  ).unwrap()
  assert_eq(selected.connection.connection_alias, "team")
  assert_eq(selected.connection.origin, "https://slack.com")
  assert_true(selected.connection.token is Environment("SLACK_TOKEN"))
  let definition = project_http_configuration_definition(
    selected, "installed-slack",
  )
  assert_eq(definition.connector_id, "installed-slack")
  let resources = definition.declaration.views.map(view => view.resource)
  assert_eq(resources.length(), 4)
  assert_true(
    ["channels", "conversations", "messages", "users"].all(resource => {
      resources.contains(resource)
    }),
  )
}

///|
test "Slack project connections report the workspace field before Site admission" {
  for
    (field, issue) in [
      ("", @host.ClientProjectHttpConnectionRefusal::Required),
      ("\"workspace_id\":\"T\\r123\",", Invalid),
    ] {
    let document = "{\"version\":\"actql-connectors/0.1\",\"connections\":{\"team\":{\"connector\":\"slack\"," +
      field +
      "\"credentials\":{\"token\":{\"env\":\"SLACK_TOKEN\"}}}}}"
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
          { path: "connections.team.workspace_id", reason, },
        ),
      ) &&
      reason == issue,
    )
  }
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
  let base_wire = @host.client_local_product_assets().environment
  guard @json.parse(base_wire) is Object(base_fields) &&
    base_fields.get("evidence_bundle_cid") is Some(String(evidence)) else {
    fail("Original Product Check Environment")
  }
  let base = @host.admit_client_check_environment(
    base_wire,
    evidence,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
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
  for (wire, allowed) in [(standard, true), (authored, false)] {
    let account = @authorization.admit_account_configuration_json(wire).unwrap()
    let check = @host.prepare_funded_client_project_read_check(
      base,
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
    ).unwrap()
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
  }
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
  let definition = project_http_configuration_definition(selected, "installed-harbor")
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
