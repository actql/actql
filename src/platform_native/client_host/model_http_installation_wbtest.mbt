///|
test "Native Model HTTP keeps the resolved route from the adopted provider" {
  let revision = "sha256:" + "1".repeat(64)
  let contract = "sha256:" + "2".repeat(64)
  let profile = "sha256:" + "3".repeat(64)
  let wire = "{\"adapter_kind\":\"portable-http\",\"api_mode\":\"chat-completions\",\"configuration_contract_cid\":\"" +
    contract +
    "\",\"credential_ref\":\"file:provider.key\",\"endpoint\":\"https://models.example/v1/chat/completions\",\"installation_revision_cid\":\"" +
    revision +
    "\",\"model_id\":\"deployed-model\",\"provider_id\":\"models/http\",\"response_profile_cid\":\"" +
    profile +
    "\",\"selector\":\"authored-alias\"}"
  let body = @utf8.encode(wire)
  let limits : @environment.Limits = {
    max_bytes: 1024,
    max_nodes: 16,
    max_depth: 4,
    max_members: 8,
  }
  let route = @model.read_portable_model_http_chat_file_route(
    body, "models/http", revision, contract, profile, "provider.key", limits,
  ).unwrap()
  assert_eq(route.selector, "authored-alias")
  assert_eq(route.model_id, "deployed-model")
  assert_eq(route.endpoint, "https://models.example/v1/chat/completions")
  let manifest = "a".repeat(64)
  let installed = native_model_http_installation_profile(
    manifest,
    route.endpoint,
    @model.portable_model_http_mode("chat-completions").unwrap(),
  )
  assert_eq(installed.endpoint, "https://models.example/v1/chat/completions")
  assert_eq(installed.build_artifact_cid, "sha256:" + manifest)
  assert_eq(installed.validator_artifact_cid, "sha256:" + manifest)
  assert_true(installed.sdk is None)
  assert_eq(installed.http_method, "POST")
  assert_false(installed.streaming)
  assert_eq(installed.completion_basis, "generation_finish")
  for mode in @model.portable_model_http_providers() {
    let selected = native_model_http_installation_profile(
      manifest,
      route.endpoint,
      mode,
    )
    assert_eq(selected.codec_id, mode.route().codec_id)
    assert_eq(selected.validator_id, mode.route().codec_id)
    assert_eq(selected.builder_id, mode.route().builder_id)
    assert_eq(selected.build_artifact_cid, installed.build_artifact_cid)
    assert_eq(selected.validator_artifact_cid, installed.validator_artifact_cid)
    assert_eq(selected.endpoint, installed.endpoint)
    assert_true(selected.sdk is None)
    assert_eq(selected.http_method, "POST")
    assert_false(selected.streaming)
    assert_eq(
      selected.completion_basis,
      if mode.decision() is Some(_) {
        "native_decision"
      } else {
        "generation_finish"
      },
    )
  }
  let replaced = native_model_http_installation_profile(
    "b".repeat(64),
    route.endpoint,
    @model.portable_model_http_mode("chat-completions").unwrap(),
  )
  assert_true(replaced.build_artifact_cid != installed.build_artifact_cid)
  assert_true(
    replaced.validator_artifact_cid != installed.validator_artifact_cid,
  )
}

///|
test "Native Model HTTP requires the Project provider to match the installed mode" {
  let kinds : Set[String] = Set(["mock"])
  for mode in @model.portable_model_http_providers() {
    kinds.insert(mode.route().project_provider_kind)
  }
  for mode in @model.portable_model_http_providers() {
    let route = mode.route()
    for kind in kinds {
      assert_eq(
        native_model_http_provider_matches(route.api_mode, kind),
        kind == route.project_provider_kind,
      )
    }
  }
  for kind in kinds {
    assert_false(native_model_http_provider_matches("unsupported", kind))
  }
}

///|
fn model_http_configuration_fixture_policy() -> String {
  (
    #|{"ca_path":"/etc/ssl/fixture.pem","connect_timeout_ms":500,"operation_timeout_ms":1250,"credential_expires_at_ms":1798761600000,"max_projection_frames":100,"attempt_tokens":500,"attempt_cost_units":0,"input_classification":"internal","provider_region":"fixture","provider_retention":false,"provider_training_use":false,"retention_contract_file":"retention.json","metadata_retention_file":"metadata.json","clock_contract_file":"clock.json","data_policy_file":"data.json","available_until":"2027-01-01T00:00:00.000Z","delete_by":"2027-01-02T00:00:00.000Z","extension_ceiling_at":"2027-01-02T00:00:00.000Z","metadata_delete_by":"2027-01-03T00:00:00.000Z"}
  )
}

///|
test "Native Model HTTP policy requires bounded transport and explicit evidence locators" {
  let wire = model_http_configuration_fixture_policy()
  let limits : @environment.Limits = {
    max_bytes: 8192,
    max_nodes: 128,
    max_depth: 8,
    max_members: 64,
  }
  let selected = native_model_http_run_policy_selection(
    @utf8.encode(wire),
    limits,
  ).unwrap()
  assert_true(
    selected.transport.authority is ConfiguredCa("/etc/ssl/fixture.pem", 500),
  )
  assert_eq(selected.transport.operation_timeout_ms, 1250)
  assert_eq(selected.transport.credential_expires_at, 1798761600000L)
  assert_eq(
    selected.transport.observation.classification,
    @environment.Internal,
  )
  assert_eq(selected.transport.attempt_tokens, 500L)
  assert_eq(selected.retention, "retention.json")
  assert_eq(selected.data, "data.json")
  assert_true(selected.output_policy is None)
  let old_transport = "\"ca_path\":\"/etc/ssl/fixture.pem\",\"connect_timeout_ms\":500,"
  let system_transport = "\"tls_authority\":\"system_ca\","
  let system_wire = wire.replace(old=old_transport, new=system_transport)
  let system = native_model_http_run_policy_selection(
    @utf8.encode(system_wire),
    limits,
  ).unwrap()
  assert_true(system.transport.authority is SystemCa)
  assert_eq(system.transport.operation_timeout_ms, 1250)
  for
    invalid in [
      wire.replace(old=old_transport, new=""),
      wire.replace(old=old_transport, new=system_transport + old_transport),
      wire.replace(
        old=old_transport,
        new=system_transport + "\"ca_path\":null,",
      ),
      wire.replace(
        old=old_transport,
        new=system_transport + "\"connect_timeout_ms\":1,",
      ),
      system_wire.replace(old="\"system_ca\"", new="\"default\""),
      system_wire.replace(
        old="\"operation_timeout_ms\":1250",
        new="\"operation_timeout_ms\":0",
      ),
    ] {
    assert_true(
      native_model_http_run_policy_selection(@utf8.encode(invalid), limits)
      is None,
    )
  }
  let cid = "sha256:" + "a".repeat(64)
  let declared = "{\"upstream_model_outputs\":{\"version\":\"actql-local-model-output-policy/0.1\",\"inputs\":[{\"classification\":\"internal\",\"input_index\":0,\"producer_stage\":1,\"producer_step\":2,\"producer_task_cid\":\"" +
    cid +
    "\",\"producer_binding_cid\":\"" +
    cid +
    "\",\"producer_profile_cid\":\"" +
    cid +
    "\",\"producer_schema_cid\":\"" +
    cid +
    "\",\"receiving_binding_cid\":\"" +
    cid +
    "\"}],\"receiving_task_cid\":\"" +
    cid +
    "\",\"receiving_profile_cid\":\"" +
    cid +
    "\"},"
  fn parse_output_use(value : String) -> NativeModelOutputDeclaration? {
    let parsed = native_model_http_run_policy_selection(
      @utf8.encode(wire.replace(old="{", new=value)),
      limits,
    )
    parsed
    .bind(value => value.output_policy)
    .bind(cursor => read_native_model_output_policy(cursor, 1))
    .bind(policy => policy.declarations.get(0))
  }
  let dependency = parse_output_use(declared).unwrap()
  assert_eq((dependency.input, dependency.stage, dependency.step), (0, 1, 2))
  assert_eq(dependency.classification, @environment.Internal)
  assert_eq(dependency.receiving_binding, cid)
  for
    changed in [
      declared.replace(old=cid, new="sha256:" + "A".repeat(64)),
      declared.replace(old="\"internal\"", new="\"unknown\""),
      declared.replace(old="\"input_index\":0", new="\"input_index\":-1"),
      declared.replace(
        old="\"input_index\":0",
        new="\"input_index\":0,\"extra\":true",
      ),
    ] {
    assert_true(parse_output_use(changed) is None)
  }
  for
    (old, new) in [
      ("\"/etc/ssl/fixture.pem\"", "\"relative.pem\""),
      ("\"operation_timeout_ms\":1250", "\"operation_timeout_ms\":499"),
      ("\"attempt_tokens\":500", "\"attempt_tokens\":0"),
      ("\"internal\"", "\"unknown\""),
      ("\"clock_contract_file\":\"clock.json\",", ""),
      ("\"data_policy_file\"", "\"unexpected_file\""),
    ] {
    assert_true(
      native_model_http_run_policy_selection(
        @utf8.encode(wire.replace(old~, new~)),
        limits,
      )
      is None,
    )
  }
}

///|
test "Model configuration selection requires the original transport authority of its host" {
  let (path, _, _) = product_staging_test_roots(
    name="model-system-ca-selection",
  )
  let source = open_private_host_test_root(path~)
  defer source.close().unwrap()
  let configured_wire = model_http_configuration_fixture_policy()
  let system_wire = configured_wire.replace(
    old="\"ca_path\":\"/etc/ssl/fixture.pem\",\"connect_timeout_ms\":500,",
    new="\"tls_authority\":\"system_ca\",",
  )
  let credential_locator =
    #|{"version":"actql-config/0.1","native":{"preparation_credential":{"credential_file":"model.key","provider_file":"provider.json"}}}
  let files = [
    ("configuration.json", "{}"),
    ("revision.json", "{}"),
    ("profile.json", "{}"),
    ("provider.json", "{}"),
    ("retention.json", "{}"),
    ("metadata.json", "{}"),
    ("clock.json", "{}"),
    ("data.json", "{}"),
    ("credential.json", credential_locator),
    ("configured.json", configured_wire),
    ("system.json", system_wire),
  ]
  for (name, wire) in files {
    local_adoption_write(source, name, @utf8.encode(wire)).unwrap() |> ignore
  }
  fn select(policy : String, system_ca_only : Bool) {
    select_native_local_configuration(
      source,
      "account.json",
      files.map(file => file.0),
      None,
      epoch_test_crypto(),
      model_configurations=Some([
        {
          provider_id: "models/http",
          files: PortableModelFiles({
            setting: "credential.json",
            installation_revision: "revision.json",
            configuration_contract: "configuration.json",
            response_profile: "profile.json",
          }),
          execution: None,
          policy: Some(policy),
          limits: @host.client_local_model_task_limits().bodies,
          system_ca_only,
        },
      ]),
      construction=Some(_ => true),
    )
  }
  assert_true(
    select("system.json", false) is Err(Journal(UnsupportedPreparation)),
  )
  assert_true(
    select("configured.json", true) is Err(Journal(UnsupportedPreparation)),
  )
  for
    (name, wire, supported) in [
      ("configured.json", configured_wire, false),
      ("system.json", system_wire, true),
    ] {
    let original = select(name, supported).unwrap()
    original.check_source(source).unwrap()
    let policy = original.files
      .iter()
      .find_first(file => file.name == name)
      .unwrap()
    assert_eq(policy.body, @utf8.encode(wire))
    assert_eq(
      policy.content_cid,
      local_adoption_digest(epoch_test_crypto(), @utf8.encode(wire)).unwrap(),
    )
  }
  assert_true(source.inspect_directory("state").unwrap() is None)
  assert_true(source.inspect_generation("model.key").unwrap() is None)
}

///|
test "Native Model HTTP execution bundle quote covers the original wires" {
  let wire =
    #|{"contract_cid":"original-cid","contract":"{\"c\":1}","prompt":"{\"p\":\"日本語\"}","retry_policy":"{\"r\":[]}","backoff":"{\"b\":[]}"}
  let bytes = @utf8.encode(wire)
  let limits : @environment.Limits = {
    max_bytes: bytes.length(),
    max_nodes: 32,
    max_depth: 8,
    max_members: 16,
  }
  let original = (
    "original-cid", "{\"c\":1}", "{\"p\":\"日本語\"}", "{\"r\":[]}", "{\"b\":[]}",
  )
  assert_eq(
    @model.read_portable_model_http_execution_wires(bytes, limits),
    Some(original),
  )
  let documents = [original.1, original.2, original.3, original.4]
  let (retained, working) = native_model_http_execution_construction(
    documents,
    bytes.length(),
    limits,
  ).unwrap()
  assert_true(working.owned_wire_bytes >= bytes.length().to_int64())
  assert_eq(retained.owned_wire_bytes, 0L)
  assert_true(
    @execution.preparation_representation_cost(working).unwrap() >
    @execution.preparation_representation_cost(retained).unwrap(),
  )
}
