///|
test "project HTTP settings use the registered declaration and the adopted connector ID" {
  let document =
    #|{"version":"actql-connectors/0.1","connections":{"work_calendar":{"connector":"calendar","credentials":{"token":{"path":"./token"}}}}}
  let connections = @host.admit_client_project_connections(document).unwrap()
  guard prepare_native_local_project_rest_configuration(
      connections,
      0,
      "/project",
      "installed-calendar",
      (_, _) => true,
    )
    is Ok(selected) else {
    fail("Calendar configuration should produce the installed read declaration")
  }
  assert_eq(selected.connection.connection_alias, "work_calendar")
  assert_eq(selected.connection.origin, "https://www.googleapis.com")
  assert_true(selected.connection.token is File("/project/token"))
  assert_eq(selected.site_version, "actql-installed-calendar-site/0.1")
  assert_eq(selected.definition.connector_id, "installed-calendar")
  assert_eq(selected.definition.declaration.views.map(view => view.resource), [
    "calendars",
  ])
  assert_true(
    prepare_native_local_project_rest_configuration(
      connections,
      0,
      "/project",
      "installed-calendar",
      (_, _) => false,
    )
    is Err(RestConstructionCapacity),
  )
}

///|
test "project HTTP settings report an uninstalled connector at its original field" {
  let document =
    #|{"version":"actql-connectors/0.1","connections":{"work_calendar":{"connector":"uninstalled","credentials":{"token":{"env":"CALENDAR_TOKEN"}}}}}
  let connections = @host.admit_client_project_connections(document).unwrap()
  assert_true(
    prepare_native_local_project_rest_configuration(
      connections,
      0,
      "/project",
      "installed-calendar",
      (_, _) => true,
    )
    is Err(
      RestConnection(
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
  guard prepare_native_local_project_rest_configuration(
      original,
      0,
      "/project",
      "installed-calendar",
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
        declaration: entry.definition.declaration,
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
