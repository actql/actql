///|
test "Native configured inventory retains all seventeen unique output selections" {
  let argv = ["result", "original-run"]
  for index in 0..<17 {
    argv.push("--deliver")
    argv.push(
      "result-" +
      index.to_string() +
      "=json:file-" +
      index.to_string() +
      ".json",
    )
  }
  let selected = local_result_delivery_selection(
    result_command_child(argv),
    "/project",
  )
  assert_eq(selected.files.length(), 17)
  for index, file in selected.files {
    assert_eq(file.result_name, Some("result-" + index.to_string()))
    assert_eq(file.path, "/project/file-" + index.to_string() + ".json")
  }
  argv.push("--deliver")
  argv.push("foreign=json:./file-16.json")
  let duplicate = result_command_child(argv)
  let refused = try {
    ignore(local_result_delivery_selection(duplicate, "/project"))
    "unexpected acceptance"
  } catch {
    ClientStop(issue) => issue
  }
  assert_eq(refused, "ConflictingLocalResultDestination")
}

///|
test "Native configured inventory admits thirty-three selected Source estimates without opening a provider" {
  // This tracked fixture is declaration DATA. No DuckDB library/database is
  // opened during the installation's declaration validation.
  let fixture = text_file(
    @env.current_dir().unwrap() + "/scripts/fixtures/native-local-cli",
    "source-installation.json",
    65536L,
  )
  let value = @json.parse(fixture) catch { _ => fail("fixture JSON required") }
  guard value is Object(root) &&
    root.get("native") is Some(Object(native)) &&
    native.get("source") is Some(Object(source)) else {
    fail("original Source fixture required")
  }
  let profile = @json.parse(
    "{\"local_rates\":[],\"native_rates\":[],\"native_capacity\":{\"transfer_bytes\":0,\"retained_bytes\":0,\"execution_bytes\":0}}",
  ) catch {
    _ => fail("independent profile fixture required")
  }
  source["estimates"] = Json::array(Array::make(33, profile))
  let wire = value.stringify()
  assert_true(wire.length() < 65536)
  guard local_prepare_source_installation("source.json", wire).registered_engine()
    is Some(original) else {
    fail("expected the selected Resident Source")
  }
  let settings = original.settings
  assert_eq(settings.sources.length(), 1)
  assert_eq(settings.sources[0].source_ref, "connector://crm/main/r#v")
  assert_eq(
    settings.sources[0].source_contract_cid,
    "sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3",
  )
}

///|
test "Native configured Source keeps each distinct retained database binding" {
  let fixture = text_file(
    @env.current_dir().unwrap() + "/scripts/fixtures/native-local-cli",
    "source-installation.json",
    65536L,
  )
  let original = @json.parse(fixture) catch {
    _ => fail("fixture JSON required")
  }
  guard original is Object(root) &&
    root.get("native") is Some(Object(native)) &&
    native.get("source") is Some(Object(source)) else {
    fail("original Source fixture required")
  }
  let secondary_ref = "connector://crm/other/r#v"
  let secondary_cid = "sha256:" + "b".repeat(64)
  let secondary = {
    "source_ref": Json::string(secondary_ref),
    "source_contract_cid": Json::string(secondary_cid),
    "database_file": Json::string("other-records.duckdb"),
    "memory_bytes": Json::number(8192),
    "schema": Json::string("main"),
    "table": Json::string("other_records"),
  }
  source["additional_sources"] = Json::array([Json::object(secondary)])
  let alias_schema = "sha256:" + "c".repeat(64)
  source["query_aliases"] = Json::array([
    Json::object({
      "name": Json::string("fixture.other"),
      "source_ref": Json::string(secondary_ref),
      "schema_contract_cid": Json::string(alias_schema),
    }),
  ])
  let selected = original.stringify()
  guard local_prepare_source_installation("source.json", selected).registered_engine()
    is Some(adopted) else {
    fail("expected both selected Sources")
  }
  let retained_body = @utf8.encode(selected)
  guard @local_host.admit_native_local_source_original(
      "source.json", retained_body,
    ).registered_engine()
    is Some(reopened) else {
    fail("expected the adopted Source to use the same decoder")
  }
  assert_eq(adopted.binding.body, retained_body)
  assert_eq(reopened.binding.body, retained_body)
  assert_eq(reopened.binding.source_ref, adopted.binding.source_ref)
  assert_eq(
    reopened.binding.source_contract_cid,
    adopted.binding.source_contract_cid,
  )
  assert_eq(
    adopted.settings.sources.map(source => {
      (source.source_ref, source.source_contract_cid)
    }),
    [
      (reopened.binding.source_ref, reopened.binding.source_contract_cid),
      (secondary_ref, secondary_cid),
    ],
  )
  let settings = reopened.settings
  assert_eq(settings.sources.length(), 2)
  assert_eq(settings.sources[0].source_ref, "connector://crm/main/r#v")
  let additional = settings.sources[1]
  assert_eq(
    (additional.source_ref, additional.source_contract_cid),
    (secondary_ref, secondary_cid),
  )
  assert_eq(additional.database_file, "other-records.duckdb")
  assert_eq(additional.memory_bytes, 8192L)
  assert_eq(additional.table, "other_records")
  assert_eq(settings.query_aliases.length(), 1)
  let query_alias = settings.query_aliases[0]
  assert_eq(query_alias.name, "fixture.other")
  assert_eq(query_alias.source_ref, secondary_ref)
  assert_eq(query_alias.view_cid, secondary_cid)
  assert_eq(query_alias.schema_cid, alias_schema)

  secondary["database_file"] = Json::string("../foreign.duckdb")
  let refused = try {
    ignore(
      local_prepare_source_installation("source.json", original.stringify()),
    )
    "unexpected acceptance"
  } catch {
    ClientStop(issue) => issue
  }
  assert_eq(refused, "InvalidLocalSourceLocation")
}

///|
fn declared_file_source_fixture(source : Map[String, Json]) -> String {
  Json::object({
    "version": Json::string("actql-config/0.1"),
    "native": Json::object({ "source": Json::object(source) }),
  }).stringify()
}

///|
test "Native adopts protected File declarations without opening the payload" {
  let connections = "{\"version\":\"actql-connectors/0.1\",\"connections\":{\"shared\":{\"connector\":\"file\"}}}"
  let catalog = "{\"connections\":{\"shared\":{\"files\":{}}}}"
  let path = "/operator-selected/data/original.json"
  let source : Map[String, Json] = {
    "kind": Json::string("declared_file"),
    "connections": Json::string(connections),
    "catalog": Json::string(catalog),
    "data_file": Json::string(path),
  }
  let wire = declared_file_source_fixture(source)
  let body = @utf8.encode(wire)
  guard local_prepare_source_installation("source.json", wire).declared_file()
    is Some(original) else {
    fail("expected the selected File declaration")
  }
  let (admitted_connections, admitted_catalog, admitted_path) = original
    .select("source.json", @utf8.encode(wire))
    .unwrap()
  assert_eq(admitted_connections.original_wire(), connections)
  assert_eq(admitted_catalog.original_wire(), catalog)
  assert_eq(admitted_path, path)
  assert_true(original.select("foreign-source.json", body) is None)
  assert_true(original.select("source.json", @utf8.encode(wire + " ")) is None)
  for
    (field, changed, expected) in [
      (
        "kind",
        Json::string("mock"),
        "InvalidLocalDeclaredFileSourceInstallation",
      ),
      ("kind", Json::null(), "InvalidLocalDeclaredFileSourceInstallation"),
      (
        "catalog",
        Json::string("{\"unsupported\":true}"),
        "InvalidLocalDeclaredFileSourceInstallation",
      ),
      (
        "data_file",
        Json::string("/other/../data"),
        "InvalidLocalSourceLocation",
      ),
      ("data_file", Json::string("data.json"), "InvalidLocalSourceLocation"),
      ("data_file", Json::string("/other/"), "InvalidLocalSourceLocation"),
      ("data_file", Json::string("/other//data"), "InvalidLocalSourceLocation"),
      (
        "data_file",
        Json::string("/other\u{0000}/data"),
        "InvalidLocalSourceLocation",
      ),
      (
        "extra",
        Json::boolean(true),
        "InvalidLocalDeclaredFileSourceInstallation",
      ),
    ] {
    let foreign = source.copy()
    foreign[field] = changed
    let refused = try {
      ignore(
        local_prepare_source_installation(
          "source.json",
          declared_file_source_fixture(foreign),
        ),
      )
      "unexpected acceptance"
    } catch {
      ClientStop(issue) => issue
    }
    assert_eq(refused, expected)
  }
}

///|
test "Native borrows a File declaration from the selected configuration original" {
  let source = {
    "kind": Json::string("declared_file"),
    "connections": Json::string(
      "{\"version\":\"actql-connectors/0.1\",\"connections\":{\"shared\":{\"connector\":\"file\"}}}",
    ),
    "catalog": Json::string("{\"connections\":{\"shared\":{\"files\":{}}}}"),
    "data_file": Json::string("/selected/original.json"),
  }
  let wire = local_reviewer_cli_configuration
    .replace_all(
      old="\"local\":",
      new="\"source\":" + Json::object(source).stringify() + ",\"local\":",
    )
    .replace_all(
      old="\"installation_files\":",
      new="\"source_file\":\"chosen.json\",\"installation_files\":",
    )
  let settings = local_host_settings(wire, configuration_name="chosen.json")
  assert_eq(settings.source_file, Some("chosen.json"))
  assert_eq(settings.installation_files, ["reviewer.json"])
  let original = local_prepare_source_installation(
    "chosen.json",
    wire,
    operator_configuration=true,
  )
  guard original.declared_file() is Some(file) else {
    fail("expected the adopted File")
  }
  assert_eq(file.name, "chosen.json")
  assert_eq(file.body, @utf8.encode(wire))
  let refused = try {
    ignore(local_host_settings(wire, configuration_name="different.json"))
    "unexpected acceptance"
  } catch {
    ClientStop(issue) => issue
  }
  assert_eq(refused, "LocalSourceOriginalNotSelected")
}

///|
test "Native configured inventory preserves nine explicit installation originals and supplied policy" {
  let names = Array::makei(9, index => {
    "\"original-" + index.to_string() + ".json\""
  })
  let wire = local_reviewer_cli_configuration.replace_all(
    old="[\"reviewer.json\"]",
    new="[" + names.join(",") + "]",
  )
  let selected = local_host_settings(wire)
  assert_eq(selected.installation_files.length(), 9)
  assert_eq(selected.installation_files[8], "original-8.json")
  assert_eq(selected.record_limit, 8)
  assert_eq(selected.snapshot_bytes, 8388608L)
  assert_eq(selected.principal, "original-client")
  assert_eq(selected.connection, "original-cli")
  let refused = try {
    ignore(
      local_host_settings(
        wire.replace_all(old="\"original-8.json\"", new="\"original-0.json\""),
      ),
    )
    "unexpected acceptance"
  } catch {
    ClientStop(issue) => issue
  }
  assert_eq(refused, "InvalidLocalInstallationSelection")
}

///|
test "Native Model installation inventory accepts distinct providers with distinct Task and credential originals" {
  let first =
    #|{"task_id":"model-task:producer.v1","provider_id":"models/producer","credential_installation":"a-credential.json","installation_revision":"a-revision.json","configuration_contract":"a-contract.json","response_profile":"a-profile.json","response_profile_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}
  let second =
    #|{"task_id":"model-task:receiver.v1","provider_id":"models/receiver","credential_installation":"b-credential.json","installation_revision":"b-revision.json","configuration_contract":"b-contract.json","response_profile":"b-profile.json","response_profile_cid":"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"}
  let files =
    #|["a-credential.json","a-revision.json","a-contract.json","a-profile.json","b-credential.json","b-revision.json","b-contract.json","b-profile.json"]
  let selected = fn(second : String) {
    local_reviewer_cli_configuration.replace_all(
      old="[\"reviewer.json\"]",
      new=files + ",\"model_http_installations\":[" + first + "," + second + "]",
    )
  }
  for provider in ["models/receiver", "models/producer"] {
    let settings = local_host_settings(
      selected(second.replace_all(old="models/receiver", new=provider)),
    )
    let models = settings.model_http_installations.unwrap()
    assert_eq(models.length(), 2)
    assert_eq(
      (models[0].task_id, models[0].provider_id, models[0].files.setting),
      ("model-task:producer.v1", "models/producer", "a-credential.json"),
    )
    assert_eq(
      (models[1].task_id, models[1].provider_id, models[1].files.setting),
      ("model-task:receiver.v1", provider, "b-credential.json"),
    )
  }
  for
    (original, duplicate) in [
      ("model-task:receiver.v1", "model-task:producer.v1"),
      ("b-credential.json", "a-credential.json"),
    ] {
    let refused = try {
      ignore(
        local_host_settings(
          selected(second.replace_all(old=original, new=duplicate)),
        ),
      )
      "unexpected acceptance"
    } catch {
      ClientStop(issue) => issue
    }
    assert_eq(refused, "InvalidLocalModelHttpInstallation")
  }
}

///|
test "Native Local keeps the original packaged Runtime refusal in its public diagnostic" {
  assert_eq(
    local_host_issue(Journal(RuntimeBinding(EnvironmentMismatch))),
    "PackagedLocalRuntimeEnvironmentMismatch",
  )
  assert_eq(
    local_host_issue(Journal(RuntimeBinding(SourceOriginalChanged))),
    "PackagedLocalRuntimeSourceChanged",
  )
  assert_eq(
    local_host_issue(Journal(RuntimeBinding(InstalledAssetsMismatch))),
    "PackagedLocalRuntimeAssetsMismatch",
  )
  assert_eq(
    local_host_issue(
      InstallationReadTransactionFailure(
        Journal(RuntimeBinding(EnvironmentMismatch)),
        CustodyLost,
      ),
    ),
    "PackagedLocalRuntimeEnvironmentMismatch",
  )
  assert_eq(local_host_issue(Journal(ForeignRun)), "LocalHostAdoptionRefused")
}

///|
test "only saved Run reads may use a retained but unavailable Source original" {
  for
    (argv, saved) in [
      (["status", "--run-id", "original"], true),
      (["result", "original", "--result", "answer"], true),
      (["explain", "--run", "original"], true),
      (["explain", "current.sql"], false),
      (["new-submission", "--request-id", "new"], false),
      (["cancel", "original"], false),
      (["reconcile", "original"], false),
    ] {
    guard command().parse(argv=argv[:], env=Map([])).subcommand
      is Some((operation, child)) else {
      fail("missing Local command")
    }
    assert_eq(
      local_command_source_access(operation, child) is SavedRunRead,
      saved,
    )
  }
  let refused : Result[Unit, LocalCommandPreparationIssue] = Err(
    CommandAdoption(SourceOriginalUnavailable),
  )
  let code = try {
    command_preparation_result(refused, stage=Some("retained-installation"))
    "unexpected success"
  } catch {
    ClientStop(message) => message
  }
  assert_eq(code, "LocalSourceOriginalUnavailable")
  assert_eq(local_host_issue(SourceOriginalUnavailable), code)
  assert_eq(local_host_issue(SourceChanged), "LocalConfigurationChanged")
}
