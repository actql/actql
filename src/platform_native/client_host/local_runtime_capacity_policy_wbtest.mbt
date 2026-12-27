///|
fn runtime_operator_fixture(wire : String) -> String raise {
  let limit = Int32::max(65536, @utf8.encode(wire).length())
  let source = @source.parse_json_bytes_preserving(@utf8.encode(wire), {
    max_input_bytes: limit,
    max_nodes: 8192,
    max_depth: 64,
  }).unwrap()
  let complete = @canonical.from_source(source, 8192, 64, limit)
  let body = @canonical.object_without_field(complete, "evidence_bundle_cid").unwrap()
  let cid = @canonical.cid_value(body, limit, 8192, 64)
  let issued = @canonical.object_with_string_field(
    body, "evidence_bundle_cid", cid,
  ).unwrap()
  @canonical.stringify_value(issued, limit, 8192, 64)
}

///|
test "Funded Source inventory verifies the entire Environment beyond a single file allowance" {
  let installed = @host.client_local_product_assets().environment
  let field = "\"command_contracts\":[]"
  let contract_text = "\"" + "a".repeat(24000) + "\""
  let inventory = runtime_operator_fixture(
    installed.replace(
      old=field,
      new="\"command_contracts\":[" +
        contract_text +
        "," +
        contract_text +
        "," +
        contract_text +
        "]",
    ),
  )
  assert_true(inventory.length() > local_runtime_environment_max_bytes)
  assert_true(local_runtime_capacity_environment_original(inventory) is None)
  assert_true(
    local_runtime_capacity_environment_original(inventory, funded_source=true)
    is Some(_),
  )
  let stale = inventory.replace(
    old=contract_text,
    new="\"" + "b".repeat(24000) + "\"",
  )
  assert_true(
    local_runtime_capacity_environment_original(stale, funded_source=true)
    is None,
  )
}

///|
fn runtime_with_explicit_relation_ceiling(
  wire : String,
  ceiling : String,
) -> String raise {
  let capacity = "\"capacity\":{"
  let field = "\"max_relation_output_rows\":"
  assert_true(wire.contains(capacity))
  assert_false(wire.contains(field))
  let changed = wire.replace(old=capacity, new=capacity + field + ceiling + ",")
  assert_true(changed.contains(field + ceiling + ","))
  changed
}

///|
test "Runtime binding accepts explicit finite operator capacity without replacing installed policy" {
  let installed = @host.client_local_product_assets().environment
  let operator = runtime_operator_fixture(
    runtime_with_explicit_relation_ceiling(installed, "100000"),
  )
  assert_true(operator != installed)
  assert_true(
    local_runtime_capacity_environment_compatible(operator, installed),
  )
  assert_true(
    local_runtime_capacity_environment_compatible(installed, operator),
  )
}

///|
test "Runtime binding rejects noncapacity Environment and policy changes" {
  let installed = @host.client_local_product_assets().environment
  for
    (old, new) in [
      ("\"command_contracts\":[]", "\"command_contracts\":[{}]"),
      ("\"max_input_codepoints\":4096", "\"max_input_codepoints\":4095"),
    ] {
    assert_true(installed.contains(old))
    let changed = runtime_operator_fixture(installed.replace(old~, new~))
    assert_false(
      local_runtime_capacity_environment_compatible(changed, installed),
    )
  }
}

///|
test "Runtime binding isolates only the adopted Calendar selection" {
  let installed = @host.client_local_product_assets().environment
  let authored = runtime_operator_fixture(
    installed.replace(
      old="\"capacity\":{",
      new="\"calendar\":{\"version\":\"actql-calendar-selection/0.1\"},\"capacity\":{",
    ),
  )
  assert_true(
    local_runtime_capacity_environment_compatible(
      authored,
      installed,
      selected_calendar=true,
    ),
  )
  assert_false(
    local_runtime_capacity_environment_compatible(authored, installed),
  )
  let changed = runtime_operator_fixture(
    authored.replace(
      old="\"max_input_codepoints\":4096",
      new="\"max_input_codepoints\":4095",
    ),
  )
  assert_false(
    local_runtime_capacity_environment_compatible(
      changed,
      installed,
      selected_calendar=true,
    ),
  )
}

///|
test "configured Runtime binding isolates the adopted Provider declarations from packaged defaults" {
  let installed = @host.client_local_product_assets().environment
  let original = "\"model_task_contracts\":[]"
  assert_true(installed.contains(original))
  let selected = runtime_operator_fixture(
    installed.replace(
      old=original,
      new="\"model_task_contracts\":[{\"connector_id\":\"models/http\"}]",
    ),
  )
  assert_true(
    local_runtime_configured_model_environment_compatible(selected, installed, [
      "models/http",
    ]),
  )
  assert_false(
    local_runtime_capacity_environment_compatible(selected, installed),
  )
  assert_false(
    local_runtime_configured_model_environment_compatible(selected, installed, [
      "models/foreign",
    ]),
  )
  assert_false(
    local_runtime_configured_model_environment_compatible(selected, selected, [
      "models/http",
    ]),
  )
  let substituted = runtime_operator_fixture(
    selected.replace(
      old="\"command_contracts\":[]",
      new="\"command_contracts\":[{}]",
    ),
  )
  assert_false(
    local_runtime_configured_model_environment_compatible(
      substituted,
      installed,
      ["models/http"],
    ),
  )
}

///|
test "configured Runtime binding retains two selected Providers and refuses a foreign declaration" {
  let installed = @host.client_local_product_assets().environment
  let original = "\"model_task_contracts\":[]"
  assert_true(installed.contains(original))
  let selected = runtime_operator_fixture(
    installed.replace(
      old=original,
      new="\"model_task_contracts\":[{\"connector_id\":\"models/source\"},{\"connector_id\":\"models/derived\"}]",
    ),
  )
  assert_true(
    local_runtime_configured_model_environment_compatible(selected, installed, [
      "models/source", "models/derived",
    ]),
  )
  assert_false(
    local_runtime_configured_model_environment_compatible(selected, installed, [
      "models/source", "models/foreign",
    ]),
  )
  let foreign = runtime_operator_fixture(
    selected.replace(old="models/derived", new="models/foreign"),
  )
  assert_false(
    local_runtime_configured_model_environment_compatible(foreign, installed, [
      "models/source", "models/derived",
    ]),
  )
}

///|
test "adoption inventory counts distinct Providers and rejects duplicate physical settings" {
  let selection = fn(
    provider : String,
    setting : String,
  ) -> NativeLocalModelConfigurationSelection {
    {
      provider_id: provider,
      files: PortableModelFiles({
        setting,
        installation_revision: "revision.json",
        configuration_contract: "contract.json",
        response_profile: "profile.json",
      }),
      execution: None,
      policy: None,
      limits: { max_bytes: 8192, max_nodes: 16, max_depth: 4, max_members: 16, },
      system_ca_supported: false,
    }
  }
  let original = selection("models/source", "source.json")
  let distinct = selection("models/derived", "derived.json")
  let same_provider = selection("models/source", "derived.json")
  let duplicate = selection("models/derived", "source.json")
  let names = ["source.json", "derived.json"]
  assert_true(
    local_adoption_configuration_supported(names, Some([original, distinct])),
  )
  assert_true(
    local_adoption_configuration_supported(
      names,
      Some([original, same_provider]),
    ),
  )
  assert_false(
    local_adoption_configuration_supported(names, Some([original, duplicate])),
  )
  assert_false(
    local_adoption_configuration_supported(
      names,
      Some([original, distinct, selection("models/third", "third.json")]),
    ),
  )
}

///|
test "Runtime binding rejects stale Environment self identity" {
  let installed = @host.client_local_product_assets().environment
  // Change the policy while keeping the installed Environment's self CID.
  let changed = runtime_with_explicit_relation_ceiling(installed, "100000")
  assert_false(
    local_runtime_capacity_environment_compatible(changed, installed),
  )
  assert_false(local_runtime_capacity_environment_compatible("{}", installed))
}

///|
test "Runtime binding rejects invalid finite capacities and unsupported capacity version" {
  let installed = @host.client_local_product_assets().environment
  let wrong_version = installed.replace(
    old="actql-capacity-host-policy/0.1",
    new="actql-capacity-host-policy/other",
  )
  assert_true(wrong_version != installed)
  for
    wire in [
      runtime_with_explicit_relation_ceiling(installed, "-1"),
      runtime_with_explicit_relation_ceiling(installed, "0.5"),
      wrong_version,
    ] {
    let changed = runtime_operator_fixture(wire)
    assert_false(
      local_runtime_capacity_environment_compatible(changed, installed),
    )
  }
}

///|
fn configured_source_environment_fixture(
  wire : String,
) -> @canonical.CanonicalValue raise {
  let source = @source.parse_json_bytes_preserving(@utf8.encode(wire), {
    max_input_bytes: 65536,
    max_nodes: 8192,
    max_depth: 64,
  }).unwrap()
  @canonical.from_source(source, 8192, 64, 65536)
}

///|
test "Site construction keeps the adopted lookup component with the packaged evidence" {
  let packaged =
    #|{"command_contracts":[],"evidence_bundle_cid":"fixture","host_policy_profile":{"capacity":{}}}
  let lookup = configured_source_environment_fixture(
    (
      #|{"max_network_attempts_per_request":3,"max_request_bytes_per_attempt":4096,"max_total_decoded_response_bytes":49152,"max_total_duration_ms":30000,"max_total_request_bytes":73728,"max_total_response_bytes":49152,"version":"actql-lookup-execution-policy/0.1"}
    ),
  )
  let expected_body = @canonical.object_with_replaced_fields(
    @canonical.object_without_field(
      configured_source_environment_fixture(packaged),
      "evidence_bundle_cid",
    ).unwrap(),
    [
      (
        "host_policy_profile",
        @canonical.object_set_field(
          configured_source_environment_fixture("{\"capacity\":{}}"),
          "lookup_execution",
          lookup,
        ).unwrap(),
      ),
    ],
  ).unwrap()
  let (wire, bytes) = native_local_site_base_with_lookup(packaged, lookup).unwrap()
  assert_eq(bytes, wire.length().to_int64() * 2L)
  let actual = configured_source_environment_fixture(wire)
  assert_eq(
    local_runtime_source_member_text(actual, "evidence_bundle_cid"),
    Some(@canonical.cid_value(expected_body, 65536, 8192, 64)),
  )
  assert_true(
    native_local_site_base_with_lookup(wire, lookup) == Some((wire, 0L)),
  )
  let foreign = @canonical.object_with_replaced_fields(lookup, [
    (
      "max_total_decoded_response_bytes",
      @canonical.from_json(Json::number(49151), 8, 1, 32),
    ),
  ]).unwrap()
  assert_true(native_local_site_base_with_lookup(wire, foreign) is None)
}

///|
test "Runtime admits only the acquired installation's additive Source evidence" {
  let view =
    #|{"connector_id":"crm/main","contract_cid":"view-original","view_id":"orders"}
  let snapshot =
    #|{"source_ref":"connector://crm/main/rows#orders","source_contract_cid":"source-original","source_view_contract_cid":"view-original","read_mode":"snapshot"}
  let catalog = "{\"connector_id\":\"crm/main\",\"commands\":[],\"source_views\":[" +
    view +
    "],\"contracts\":[{\"cid\":\"original-registry-entry\"}]}"
  let base =
    #|{"schema_snapshots":[{}],"connector_capabilities":[],"source_views":[],"connector_catalogs":[],"contract_registry":[],"command_contracts":[],"mapping_contracts":[]}
  let authored = "{\"schema_snapshots\":[{}," +
    snapshot +
    "],\"connector_capabilities\":[" +
    snapshot +
    "],\"source_views\":[" +
    view +
    "],\"connector_catalogs\":[" +
    catalog +
    "],\"contract_registry\":[{\"cid\":\"original-registry-entry\"}],\"command_contracts\":[],\"mapping_contracts\":[]}"
  let installed = configured_source_environment_fixture(base)
  let accepts = (text : String, reference : String, contract : String) => {
    local_runtime_source_installations_environment_compatible(
      configured_source_environment_fixture(text),
      installed,
      [(reference, contract)],
    )
  }
  let reference = "connector://crm/main/rows#orders"
  assert_true(accepts(authored, reference, "source-original"))
  let manifest =
    #|"connector_manifest":{"version":"actql-connectors/0.1","connectors":[{"connector":"fixture","connector_id":"crm/main","connector_version":"fixture/0.1"}]}
  let configured = authored.replace(
    old="\"mapping_contracts\":[]",
    new="\"mapping_contracts\":[]," + manifest,
  )
  assert_true(
    local_runtime_source_installations_environment_compatible(
      configured_source_environment_fixture(configured),
      installed,
      [],
      site_connectors=["crm/main"],
    ),
  )
  let command =
    #|{"command_id":"command:crm/main.upload","connector_id":"crm/main","contract_cid":"upload-original"}
  let manifest_cid = @canonical.cid_value(
    local_runtime_site_manifest_additions(
      configured_source_environment_fixture(configured),
      installed,
      Set(["crm/main"]),
    )
    .unwrap()
    .get("crm/main")
    .unwrap(),
    65536,
    8192,
    64,
  )
  let mapping = "{\"connector_manifest_cid\":\"" +
    manifest_cid +
    "\",\"target_ref\":\"connector://crm/main/objects\",\"store_command\":{\"catalog_cid\":\"site-catalog\",\"command_ref\":\"command:crm/main.upload\",\"command_contract_cid\":\"upload-original\"}}"
  let declared = configured
    .replace(
      old="\"commands\":[]",
      new="\"catalog_cid\":\"site-catalog\",\"commands\":[" + command + "]",
    )
    .replace(
      old="\"command_contracts\":[]",
      new="\"command_contracts\":[" + command + "]",
    )
    .replace(
      old="\"mapping_contracts\":[]",
      new="\"mapping_contracts\":[" + mapping + "]",
    )
  assert_true(
    local_runtime_source_installations_environment_compatible(
      configured_source_environment_fixture(declared),
      installed,
      [],
      site_connectors=["crm/main"],
    ),
  )
  for
    text in [
      authored,
      configured.replace(
        old="\"connector_id\":\"crm/main\"",
        new="\"connector_id\":\"different\"",
      ),
      configured.replace(old="\"commands\":[]", new="\"commands\":[{}]"),
      configured.replace(
        old="\"mapping_contracts\":[]",
        new="\"mapping_contracts\":[{}]",
      ),
      declared.replace(
        old="connector://crm/main/objects",
        new="connector://foreign/objects",
      ),
      declared.replace(
        old="\"command_contract_cid\":\"upload-original\"",
        new="\"command_contract_cid\":\"other\"",
      ),
      declared.replace(
        old="\"command_contracts\":[" + command + "]",
        new="\"command_contracts\":[]",
      ),
    ] {
    assert_false(
      local_runtime_source_installations_environment_compatible(
        configured_source_environment_fixture(text),
        installed,
        [],
        site_connectors=["crm/main"],
      ),
    )
  }

  assert_false(
    accepts(authored, "connector://crm/main/foreign#orders", "source-original"),
  )
  assert_false(accepts(authored, reference, "foreign-contract"))
  for
    (old, new) in [
      ("\"mapping_contracts\":[]", "\"mapping_contracts\":[{}]"),
      ("\"schema_snapshots\":[{},", "\"schema_snapshots\":["),
      ("\"commands\":[]", "\"commands\":[{}]"),
      (
        "\"connector_capabilities\":[" + snapshot,
        "\"connector_capabilities\":[" + snapshot + "," + snapshot,
      ),
      (
        "\"contract_registry\":[{\"cid\":\"original-registry-entry\"}]", "\"contract_registry\":[{\"cid\":\"foreign-registry-entry\"}]",
      ),
    ] {
    assert_false(
      accepts(authored.replace(old~, new~), reference, "source-original"),
    )
  }
}

///|
test "Runtime matches every added Source to the selected installation even when sources share a view" {
  let shared_view =
    #|{"connector_id":"crm/main","contract_cid":"view-shared","view_id":"orders"}
  let other_view =
    #|{"connector_id":"warehouse","contract_cid":"view-warehouse","view_id":"accounts"}
  let west =
    #|{"source_ref":"connector://crm/main/west#orders","source_contract_cid":"source-west","source_view_contract_cid":"view-shared","read_mode":"snapshot"}
  let east =
    #|{"source_ref":"connector://crm/main/east#orders","source_contract_cid":"source-east","source_view_contract_cid":"view-shared","read_mode":"snapshot"}
  let accounts =
    #|{"source_ref":"connector://warehouse/raw#accounts","source_contract_cid":"source-accounts","source_view_contract_cid":"view-warehouse","read_mode":"snapshot"}
  let crm = "{\"connector_id\":\"crm/main\",\"commands\":[],\"source_views\":[" +
    shared_view +
    "],\"contracts\":[{\"cid\":\"crm-original\"}]}"
  let warehouse = "{\"connector_id\":\"warehouse\",\"commands\":[],\"source_views\":[" +
    other_view +
    "],\"contracts\":[{\"cid\":\"warehouse-original\"}]}"
  let base =
    #|{"schema_snapshots":[{}],"connector_capabilities":[],"source_views":[],"connector_catalogs":[],"contract_registry":[],"mapping_contracts":[]}
  let evidence = [west, accounts, east].join(",")
  let authored = "{\"schema_snapshots\":[{}," +
    evidence +
    "],\"connector_capabilities\":[" +
    [east, west, accounts].join(",") +
    "],\"source_views\":[" +
    [other_view, shared_view].join(",") +
    "],\"connector_catalogs\":[" +
    [crm, warehouse].join(",") +
    "],\"contract_registry\":[{\"cid\":\"warehouse-original\"},{\"cid\":\"crm-original\"}],\"mapping_contracts\":[]}"
  let installed = configured_source_environment_fixture(base)
  let accepts = (wire : String, sources : Array[(String, String)]) => {
    local_runtime_source_installations_environment_compatible(
      configured_source_environment_fixture(wire),
      installed,
      sources,
    )
  }
  let west = ("connector://crm/main/west#orders", "source-west")
  let east = ("connector://crm/main/east#orders", "source-east")
  let accounts = ("connector://warehouse/raw#accounts", "source-accounts")
  let sources = [east, accounts, west]
  assert_true(accepts(authored, sources))
  assert_false(accepts(authored, [east, west]))
  assert_false(accepts(authored, [east, accounts, east]))
  assert_false(accepts(authored, [east, accounts, (west.0, east.1)]))
  assert_false(
    accepts(authored.replace(old=other_view, new=shared_view), sources),
  )
  assert_false(accepts(authored.replace(old=warehouse, new=crm), sources))
}

///|
test "Runtime admits exactly the catalog and manifest inventory of 129 adopted HTTPS Sites" {
  let views : Array[Json] = []
  let snapshots : Array[Json] = []
  let catalogs : Array[Json] = []
  let manifests : Array[Json] = []
  let connectors = Array::makei(129, index => "gh-source-" + index.to_string())
  for connector in connectors {
    let view_cid = "issues-" + connector
    let view : Json = {
      "connector_id": Json::string(connector),
      "contract_cid": Json::string(view_cid),
      "view_id": "issues",
    }
    views.push(view)
    snapshots.push({
      "source_ref": Json::string("connector://" + connector + "/issues#issues"),
      "source_contract_cid": Json::string("snapshot-" + connector),
      "source_view_contract_cid": Json::string(view_cid),
      "read_mode": "snapshot",
    })
    manifests.push({
      "connector_id": Json::string(connector),
      "connector": "github",
      "connector_version": "github/0.1",
    })
    catalogs.push({
      "connector_id": Json::string(connector),
      "source_views": Json::array([view]),
      "commands": [],
      "contracts": [],
    })
  }
  guard @json.parse(@host.client_local_product_assets().environment)
    is Object(installed) &&
    installed.get("host_policy_profile") is Some(profile) else {
    fail("installed Host Policy Profile")
  }
  let placeholder_cid = Json::string("sha256:" + "0".repeat(64))
  let configured = (catalogs : Array[Json]) => {
    let wire : Json = {
      "evidence_bundle_cid": placeholder_cid,
      "host_policy_profile": profile,
      "schema_snapshots": Json::array(snapshots),
      "connector_capabilities": Json::array(snapshots),
      "source_views": Json::array(views),
      "connector_catalogs": Json::array(catalogs),
      "contract_registry": [],
      "command_contracts": [],
      "mapping_contracts": [],
      "connector_manifest": {
        "version": "actql-connectors/0.1",
        "connectors": Json::array(manifests),
      },
    }
    local_runtime_capacity_environment_original(
      runtime_operator_fixture(wire.stringify()),
      funded_source=true,
    ).unwrap()
  }
  let packaged : Json = {
    "evidence_bundle_cid": placeholder_cid,
    "host_policy_profile": profile,
    "schema_snapshots": [],
    "connector_capabilities": [],
    "source_views": [],
    "connector_catalogs": [],
    "contract_registry": [],
    "command_contracts": [],
    "mapping_contracts": [],
  }
  let base = local_runtime_capacity_environment_original(
    runtime_operator_fixture(packaged.stringify()),
  ).unwrap()
  let accepts = (catalogs, site_connectors) => {
    local_runtime_source_installations_environment_compatible(
      configured(catalogs),
      base,
      [],
      site_connectors~,
    )
  }
  assert_true(accepts(catalogs, connectors))
  let missing_connector = connectors.copy()
  missing_connector.pop().unwrap() |> ignore
  assert_false(accepts(catalogs, missing_connector))
  let foreign_connector = connectors.copy()
  foreign_connector[128] = "gh-foreign"
  assert_false(accepts(catalogs, foreign_connector))
  let missing_catalog = catalogs.copy()
  missing_catalog.pop().unwrap() |> ignore
  assert_false(accepts(missing_catalog, connectors))
  let duplicate_catalog = catalogs.copy()
  duplicate_catalog[128] = duplicate_catalog[0]
  assert_false(accepts(duplicate_catalog, connectors))
}

///|
test "Runtime binds each mixed Source to its resident or Site original" {
  let resident_ref = "connector://crm/main/records#v"
  let configured = (with_site : Bool, with_resident : Bool) => {
    let views : Array[Json] = []
    let snapshots : Array[Json] = []
    let catalogs : Array[Json] = []
    let selections = []
    if with_site {
      selections.push(
        (
          "gh-hello", "issues", "connector://gh-hello/issues#issues", "github-original",
        ),
      )
    }
    if with_resident {
      selections.push(("crm/main", "v", resident_ref, "duckdb-original"))
    }
    for (connector, view_id, reference, contract) in selections {
      let view_cid = "view-" + connector
      let view : Json = {
        "connector_id": Json::string(connector),
        "contract_cid": Json::string(view_cid),
        "view_id": Json::string(view_id),
      }
      views.push(view)
      snapshots.push({
        "source_ref": Json::string(reference),
        "source_contract_cid": Json::string(contract),
        "source_view_contract_cid": Json::string(view_cid),
        "read_mode": "snapshot",
      })
      catalogs.push({
        "connector_id": Json::string(connector),
        "source_views": Json::array([view]),
        "commands": [],
        "contracts": [],
      })
    }
    let fields : Map[String, Json] = {
      "schema_snapshots": Json::array(snapshots),
      "connector_capabilities": Json::array(snapshots),
      "source_views": Json::array(views),
      "connector_catalogs": Json::array(catalogs),
      "contract_registry": [],
      "command_contracts": [],
      "mapping_contracts": [],
    }
    if with_site {
      fields["connector_manifest"] = {
        "version": "actql-connectors/0.1",
        "connectors": [
          {
            "connector_id": "gh-hello",
            "connector": "github",
            "connector_version": "github/0.1",
          },
        ],
      }
    }
    configured_source_environment_fixture(Json::object(fields).stringify())
  }
  let base = configured(false, false)
  let site = configured(true, false)
  let mixed = configured(true, true)
  let resident = [(resident_ref, "duckdb-original")]
  assert_true(
    local_runtime_source_installations_environment_compatible(
      mixed,
      base,
      resident,
      site_connectors=["gh-hello"],
    ),
  )
  assert_true(
    local_runtime_source_installations_environment_compatible(
      mixed, site, resident,
    ),
  )
  assert_false(
    local_runtime_source_installations_environment_compatible(
      mixed,
      base,
      [(resident_ref, "foreign")],
      site_connectors=["gh-hello"],
    ),
  )
  assert_false(
    local_runtime_source_installations_environment_compatible(
      mixed,
      base,
      resident,
      site_connectors=["crm/main"],
    ),
  )
  assert_false(
    local_runtime_source_installations_environment_compatible(mixed, base, [], site_connectors=[
      "gh-hello",
    ]),
  )
  assert_false(
    local_runtime_source_installations_environment_compatible(mixed, site, []),
  )
}
