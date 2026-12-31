///|
fn local_effect_first_compilation(
  preparation : @local_host.NativeClientSubmittedPreparation,
  scope : String,
  configuration_cid : String,
  namespace_id : String,
  request_id : String,
  now : String,
  until : String,
  infers~ : Array[@run_host.ClientInferPlanGraph] = [],
  models~ : Array[@local_host.NativeLocalEffectModelInput] = [],
  request~ : @run_host.ClientRequestIdentity? = None,
  source_inputs~ : Array[@local_host.LocalProjectMockEffectSourceInput] = [],
  writers~ : @local_host.NativeLocalEffectWriters = NoEffectWriters,
  values~ : @local_values.ClientLocalValuesInstallationData? = None,
) -> @local_host.NativeLocalEffectCompilation raise ClientStop {
  local_effect_compilation_result(
    @local_host.compile_native_local_effect(
      preparation,
      scope,
      configuration_cid,
      namespace_id,
      request_id,
      now,
      until,
      request~,
      infers~,
      models~,
      source_inputs~,
      writers~,
      values~,
      before_body=(_, _, _, _) => true,
    ),
  )
}

///|
// Prepare the exact Effect input used by the captured Start fixture.
fn prepare_effect_fixture_submission(
  intent : @run_host.ClientSubmittedIntent,
  environment : @checked.CheckEnvironment,
) -> @local_host.NativeClientSubmittedPreparation raise ClientStop {
  native_timing_begin(2)
  defer native_timing_end(2)
  let catalog = @checked.prepare_source_catalog(environment, {
    max_work: @run_host.client_standard_program_preparation_limits().checking.compilation.work,
    max_bytes: 65536,
    max_nodes: 8192,
    max_depth: 64,
  }) catch {
    _ => stop("LocalSourceCatalogNotAdmitted")
  }
  let context = @frontend.bind_query_context(
    [],
    @checked.checking_environment_cid(environment),
    source_catalog=Some(@checked.source_catalog_contracts(catalog)),
    model_tasks=@checked.checking_environment_model_tasks(environment),
  ).unwrap_or_else(() => stop("InvalidLocalQueryContext"))
  match
    @local_host.prepare_native_client_submitted_program(
      intent,
      environment,
      Some(context),
      [],
      @run_host.client_standard_effect_computation_limits(),
    ) {
    Ok(value) => value
    Err(issue) => local_stop_submitted_preparation(issue)
  }
}

///|
// Explicitly authored Program/installation copied from the retained submission
// fixture. These Native definitions are compiler evidence until executed.
let local_effect_prefix_fixture_document : String =
  #|{"id":"native-effect","results":{"published":{"from":{"result":"out","stage":"source"}}},"stages":[{"effects":{"save":{"create":{"from":{"result":"out"},"mapping":"mapping:crm.account.v1","target":"connector://crm/account"}}},"id":"source","inputs":{},"results":{"out":{"fields":["value"],"from":"selected"}},"steps":[{"as":"selected","values":{"rows":[{"value":"e\u0301\r\n"}],"schema":{"value":{"nullable":false,"type":"string"}}}}]}],"version":"actql/0.1"}

///|
let local_effect_prefix_fixture_environment_wire : String =
  #|{"command_contracts":[],"connector_capabilities":[],"connector_catalogs":[{"catalog_cid":"sha256:9faf09f5a3177d36dc7c9fab868f6fe4437e4597dd12bcdc051166ec2e6ad8fd","commands":[],"connector_id":"crm","connector_version":"fixture","contracts":[],"schema":"actql.connector_catalog/0.1","source_views":[]}],"connector_manifest":{"connectors":[{"connector":"crm","connector_id":"crm","connector_version":"fixture"}],"version":"actql-connectors/0.1"},"contract_registry":[],"evidence_bundle_cid":"sha256:e6433204cceaa8b4fc712f099bb6da00dd1b280990f8064978c42a686f602f0e","host_policy_profile":{"capacity":{"max_aggregate_array_items":1000,"max_artifact_bytes":1000,"max_artifact_rows":1000,"max_effect_items":1000,"max_graph_input_edges":1000,"max_graph_input_nodes":1000,"max_graph_output_rows":1000,"max_graph_paths":1000,"max_infer_items":1000,"max_model_input_tokens_per_item":1000,"max_model_request_bytes_per_item":1000,"max_model_total_duration_ms":1000,"max_nested_value_bytes":1000,"max_nested_value_depth":1000,"max_relation_output_rows":1000,"max_temporal_matches_per_key":1000,"max_temporal_output_rows":1000,"version":"actql-capacity-host-policy/0.1"}},"mapping_contracts":[{"connector_manifest_cid":"sha256:b1b75d3b468de053f98c678ec9eedfb2f1fe7b6fcb76562b0f392121378ec7c1","conversions":[],"mapping_contract_cid":"sha256:fb9ba256deb659155010fa77843ee9ea9324b57d77aaf59942eddf64a0559c3f","mapping_ref":"mapping:crm.account.v1","permission_rules":[{"effect_kind":"create","permissions":["scope:create"],"selector_class":"none","write_fields":["Name"]}],"primary_identity":"Id","required_fields":[],"required_permissions":[],"resource_identity_cid":"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","row_mapping":{"Name":{"field":"value","null_behavior":"reject"}},"schema":"actql.mapping_contract/0.1","target_ref":"connector://crm/account","target_schema":{"additional_properties":false,"fields":{"Id":{"nullable":false,"type":"string"},"Name":{"nullable":true,"type":"string"}},"nullable":false,"type":"object"},"target_schema_identity":"sha256:bb7f22131b239944c4d7f01ddc3eaf675c34e38ca195527a90c6863668150e66","version":"salesforce-v1","writable_fields":["Name"]}],"model_task_contracts":[],"schema_snapshots":[],"source_views":[],"version":"actql-check-environment/0.1"}

///|
fn local_effect_prefix_fixture_environment() -> @checked.CheckEnvironment {
  @run_host.admit_client_check_environment(
    local_effect_prefix_fixture_environment_wire,
    "sha256:e6433204cceaa8b4fc712f099bb6da00dd1b280990f8064978c42a686f602f0e",
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
}

///|
fn local_effect_prefix_fixture_preparation() -> @local_host.NativeClientSubmittedPreparation {
  let environment = local_effect_prefix_fixture_environment()
  let intent = @run_host.prepare_client_submitted_intent(
    "{\"kind\":\"program\",\"input\":" +
    local_effect_prefix_fixture_document +
    ",\"parameters\":null}",
    65536,
    8192,
    64,
  ).unwrap()
  @local_host.prepare_native_client_submitted_program(
    intent,
    environment,
    None,
    [],
    @run_host.client_standard_effect_computation_limits(),
  ).unwrap()
}

///|
fn local_effect_prefix_fixture_original(
  preparation : @local_host.NativeClientSubmittedPreparation,
  request_id~ : String = "original-request",
) -> @local_host.NativeLocalEffectCompilation raise ClientStop {
  local_effect_first_compilation(
    preparation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "local-test",
    request_id,
    "2026-10-10T00:00:00.000Z",
    "2099-01-01T00:00:00.000Z",
  )
}

///|
fn native_shared_file_effect_environment(
  project : LocalProjectMockDeclarations,
) -> @checked.CheckEnvironment {
  project
  .prepare_models(
    @run_host.client_local_model_task_limits(),
    local_project_mock_answer_limits(),
    local_utc_now,
  )
  .unwrap()
  let source = project
    .prepare_source_environment(explain_fixture_environment())
    .unwrap()
  project.prepare_model_environment(source).unwrap()
}

///|
fn native_shared_file_effect_input(
  project : LocalProjectMockDeclarations,
  program_file~ : String = "multiple-targets.program.json",
) -> (@checked.CheckEnvironment, @run_host.ClientSubmittedIntent) raise {
  let environment = native_shared_file_effect_environment(project)
  let document = local_input_text_file(
    project._retained_project.directory,
    program_file,
    65536L,
  )
  let input : Json = {
    "kind": "aql",
    "input": { "format": "aql-json", "text": Json::string(document) },
    "parameters": null,
    "stopBefore": "commit",
  }
  let intent = @run_host.prepare_client_submitted_intent(
    @local_host.local_project_mock_relation_wire(input).unwrap(),
    65536,
    8192,
    64,
  ).unwrap()
  (environment, intent)
}

///|
test "Native Mock CREATE issues original evidence from its installed Result policy" {
  let project = native_project_mock_model_fixture(
    "source-free-create",
    operation="run",
  )
  defer project.retire()
  project.prepare_source_declarations().unwrap()
  let (environment, intent) = native_shared_file_effect_input(
    project,
    program_file="file-create.program.json",
  )
  let first = local_effect_prefix_fixture_original(
    prepare_effect_fixture_submission(intent, environment),
  )
  let compilation = first.allowed.compilation
  let prepared = @run_host.client_effect_compilation_owner(compilation)
  assert_true(@local_host.native_effect_uses_host_result_policy(prepared))
  let limits = @local_host.local_project_mock_file_limits()
  let wire : @execution.RowWireLimits = {
    max_columns: 100,
    max_order_work: limits.max_work,
    max_bytes: limits.page.max_bytes,
    max_nodes: limits.page.max_nodes,
    max_depth: limits.page.max_depth,
  }
  let (initial, maximum) = @local_host.native_local_effect_import_construction(
    prepared, wire,
  )
  assert_eq(@execution.execution_capacity_retained_bytes(initial), 0L)
  // One Invocation uses 393216 bytes. The exported Result's five protocol
  // bodies use 1441792 more while the Invocation is still held.
  let required = 1835008L
  assert_true(@execution.execution_capacity_retained_bytes(maximum) >= required)
  assert_true(
    @execution.execution_capacity_execution_bytes(maximum) >= required,
  )
  let invocation = @local_host.native_local_effect_invocation_metadata_capacity().unwrap()
  let artifact = @local_host.native_local_effect_artifact_metadata_capacity().unwrap()
  let together = @execution.add_execution_capacity(invocation, artifact).unwrap()
  assert_eq(@execution.execution_capacity_retained_bytes(together), required)
  let extent = capacity => {
    @local_values.prepare_installed_effect_operation_extent(
      "native.mock.file.capture", capacity, 0L, false,
    ).unwrap()
  }
  assert_true(
    @local_values.prepare_installed_effect_staged_extent(
      extent(together),
      extent(maximum),
    )
    is Ok(_),
  )
  assert_true(
    @local_values.prepare_installed_effect_staged_extent(
      extent(together),
      extent(@execution.execution_capacity(required - 1L, required).unwrap()),
    )
    is Err(Unsupported),
  )
  assert_true(
    @run_host.prepared_client_effect_publication_data_policy_cid(prepared)
    is None,
  )
  let originals = @run_host.client_local_product_finite_originals(
    "/operator/native-create-policy",
    "/product/sqlite.dylib",
    "/product/crypto.dylib",
    "2026-10-10T00:00:00.000Z",
    @run_host.client_local_product_assets(),
  ).unwrap()
  let installation = local_run_installation(
    @utf8.decode(
      originals.iter().find_first(pair => pair.0 == "run.json").unwrap().1,
    ),
  )
  let policy = installation.source_free.unwrap()
  let original = @run_host.issue_client_effect_source_free_invocation_original(
    compilation,
    policy.result_policy_cid,
    16384,
    1024,
    20,
  ).unwrap()
  let admission = @run_host.client_effect_allowed_run_admission(first.allowed)
  let evidence = @publication.resolve_run_local_result_evidence_refs(
    admission,
    first.definition,
    @run_host.client_effect_invocation_original_invocation(original),
    @run_host.client_effect_invocation_original_observation(original),
    installation.retention,
  ).unwrap()
  assert_eq(evidence.1, policy.result_policy_cid)
  let foreign = @run_host.issue_client_effect_source_free_invocation_original(
    compilation,
    "sha256:" + "f".repeat(64),
    16384,
    1024,
    20,
  ).unwrap()
  assert_true(
    @publication.resolve_run_local_result_evidence_refs(
      admission,
      first.definition,
      @run_host.client_effect_invocation_original_invocation(foreign),
      @run_host.client_effect_invocation_original_observation(foreign),
      installation.retention,
    )
    is Err(ForeignRetention),
  )
}

///|
test "Native shared-file UPDATE retains both Source completions through original compilation" {
  let project = native_project_mock_model_fixture(
    "shared-file-empty-models",
    operation="run",
  )
  defer project.retire()
  project.prepare_source_declarations().unwrap()
  let (environment, intent) = native_shared_file_effect_input(project)
  let preparation = prepare_effect_fixture_submission(intent, environment)
  guard @local_host.native_client_submitted_preparation(preparation)
    is EffectComputation(prepared) else {
    fail("expected the original Effect preparation")
  }
  let candidate = @run_host.prepared_client_effect_computation_candidate(
    prepared,
  )
  let headers = @checked.effect_program_static_headers(candidate)
  assert_eq(@syntax.effect_header_count(headers), 3)
  assert_true(
    @checked.effect_program_local_update_completion_free_inventory(candidate)
    is Err(CompletionObserved),
  )
  assert_true(
    @checked.effect_program_common_update_completion_free_inventory(candidate)
    is Err(CompletionObserved),
  )
  let original = local_effect_prefix_fixture_original(preparation)
  let materials = @run_host.bind_prepared_client_effect_original_materials(
    original.allowed,
    original.definition,
    original.issued.unwrap(),
    request=Some(original.request),
  ).unwrap()
  let journal = @publication.run_evidence_value_json(
    @run_host.restore_client_effect_run_normalization(materials).unwrap(),
  )
  let body = @json.parse(journal)
  guard body is Object(fields) && fields.get("entries") is Some(Array(entries)) else {
    fail("missing the original Source entries")
  }
  assert_eq(entries.length(), 2)
  for index, name in ["accounts", "contacts"] {
    guard entries[index] is Object(entry) else { fail("missing Source entry") }
    assert_eq(
      entry.get("path"),
      Some(Json::string("$.stages[0].inputs[\"" + name + "\"].view")),
    )
    assert_eq(entry.get("authored"), Some(Json::string("null")))
    assert_eq(entry.get("canonical"), Some(Json::string("records")))
    assert_eq(
      entry.get("rule"),
      Some(Json::string("actql.source.sole-view-completion")),
    )
  }
}

///|
test "CLI first Effect compilation retains original create profile and exact normalization journal" {
  let preparation = local_effect_prefix_fixture_preparation()
  let original = local_effect_prefix_fixture_original(preparation)
  let materials = @run_host.bind_prepared_client_effect_original_materials(
    original.allowed,
    original.definition,
    original.issued.unwrap(),
    request=Some(original.request),
  ).unwrap()
  let bound = @run_host.bind_client_effect_compiled_run(
    @run_host.client_effect_compilation_owner(original.allowed.compilation),
    original.allowed,
    original.definition,
  ).unwrap()
  guard @local_host.native_client_submitted_preparation(preparation)
    is EffectComputation(prepared) else {
    fail("missing original preparation")
  }
  assert_true(
    physical_equal(
      prepared,
      @run_host.client_effect_compilation_owner(original.allowed.compilation),
    ),
  )
  assert_eq(materials.request, Some(original.request))
  assert_true(
    physical_equal(
      @run_host.prepared_client_effect_run_computation(bound),
      prepared,
    ),
  )
  assert_eq(
    @publication.run_evidence_value_json(
      @run_host.restore_client_effect_run_normalization(materials).unwrap(),
    ),
    "{\"entries\":[],\"journal_cid\":\"sha256:849788c9eede8ad674223eb06775c2dba2cf0ed1d02ceb0a5de6ccfeec2cb087\",\"rule_catalog_cid\":\"sha256:ea21a2a2ab522cbf960c5e97120648e351db7c127768101502210ed7d8fcfb38\",\"version\":\"actql-normalization-journal/0.1\"}",
  )
}

///|
// This executes the CLI's first compiled Run with the existing Core fixture
// Ledger. It does not install normal funding, accept a journal Run or authorize
// an Effect. Public contract originals come from the bundled asset admission.
fn with_local_effect_prefix_result(
  check : (
    @strategy.CapturedEffectRunDAG,
    @strategy.CapturedEffectInputs,
    @local_values.LocalValuesExecution,
  ) -> Unit raise,
) -> Unit raise {
  let original = local_effect_prefix_fixture_original(
    local_effect_prefix_fixture_preparation(),
  )
  let materials = @run_host.bind_prepared_client_effect_original_materials(
    original.allowed,
    original.definition,
    original.issued.unwrap(),
    request=Some(original.request),
  ).unwrap()
  let bound = @run_host.bind_client_effect_compiled_run(
    @run_host.client_effect_compilation_owner(original.allowed.compilation),
    original.allowed,
    original.definition,
  ).unwrap()
  let assets = @run_host.client_local_product_assets()
  let values = assets.values
  let fragment = Some(assets.fragment)
  let registry = @local_values.prepare_installed_sequence_contracts(
    assets.registry,
    values,
    fragment,
    None,
  ).unwrap()
  let capacity = @local_values.client_effect_local_ledger_limits(
    materials.prepared,
    registry,
    values,
    fragment,
    None,
  ).unwrap()
  let captured = @run_host.open_prepared_source_free_client_effect_run(
    bound, capacity,
  ).unwrap()
  let dag = @strategy.captured_effect_run_dag(captured)
  defer {
    @strategy.stop_captured_dag(dag)
    @strategy.close_captured_task_output(dag, 0)
    @strategy.refresh_captured_retention(dag)
  }
  // Equal canonical inputs cannot replace this nominal first binding.
  let replacement = @run_host.bind_client_effect_compiled_run(
    materials.prepared,
    original.allowed,
    original.definition,
  ).unwrap()
  assert_true(
    @local_values.configure_source_free_effect_local_retained_host(
      replacement,
      captured,
      registry,
      values,
      fragment,
      None,
    )
    is None,
  )
  assert_false(@strategy.captured_task_completed(dag, 0))
  let setup = @local_values.configure_source_free_effect_local_retained_host(
    bound,
    captured,
    registry,
    values,
    fragment,
    None,
  ).unwrap()
  let execution = @local_values.execute_retained_effect_local_tasks_guarded(
    setup,
    captured,
    64,
    1000,
    () => true,
  ).unwrap()
  defer execution.close() |> ignore
  assert_eq(execution.rows().unwrap(), ["{\"value\":\"é\\r\\n\"}"])
  assert_true(@strategy.captured_task_completed(dag, 0))
  let inputs = @strategy.pin_captured_effect_sources(captured, 1).unwrap()
  defer @strategy.release_captured_effect_inputs(inputs) |> ignore
  assert_eq(@strategy.captured_effect_inputs_count(inputs), 1)
  let input = @strategy.captured_effect_input_at(inputs, 0).unwrap()
  assert_true(
    @strategy.captured_any_result_borrow_matches_managed(
      @strategy.captured_effect_input_borrow(input),
      execution.completed_output().unwrap(),
    ),
  )
  assert_eq(materials.request, Some(original.request))
  check(captured, inputs, execution)
}

///|
test "CLI first Effect binding remains the nominal owner through Local Values Compute and capture" {
  with_local_effect_prefix_result((_, _, _) => ())
}

///|
test "CLI first Effect materials reject replacement physical compilation with identical input" {
  let original = local_effect_prefix_fixture_original(
    local_effect_prefix_fixture_preparation(),
  )
  let materials = @run_host.bind_prepared_client_effect_original_materials(
    original.allowed,
    original.definition,
    original.issued.unwrap(),
    request=Some(original.request),
  ).unwrap()
  let replacement = local_effect_prefix_fixture_original(
    local_effect_prefix_fixture_preparation(),
  )
  assert_true(
    @run_host.bind_prepared_client_effect_original_materials(
      replacement.allowed,
      replacement.definition,
      original.issued.unwrap(),
      request=Some(replacement.request),
    )
    is Err(_),
  )
  let same = @run_host.bind_prepared_client_effect_original_materials(
    original.allowed,
    original.definition,
    original.issued.unwrap(),
    request=Some(original.request),
  ).unwrap()
  assert_true(physical_equal(same.compilation, materials.compilation))
  assert_eq(
    @run_host.client_effect_normalization_materials_cid(same),
    @run_host.client_effect_normalization_materials_cid(materials),
  )
}

///|
test "CLI first Effect materials reject another original request without changing custody" {
  let preparation = local_effect_prefix_fixture_preparation()
  let original = local_effect_prefix_fixture_original(preparation)
  let materials = @run_host.bind_prepared_client_effect_original_materials(
    original.allowed,
    original.definition,
    original.issued.unwrap(),
    request=Some(original.request),
  ).unwrap()
  guard @local_host.native_client_submitted_preparation(preparation)
    is EffectComputation(prepared) else {
    fail("missing original preparation")
  }
  let foreign = @run_host.prepare_client_effect_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "other-request",
    @run_host.source_free_caller_input_intent_cid(),
  ).unwrap()
  assert_true(
    @run_host.bind_prepared_client_effect_original_materials(
      original.allowed,
      original.definition,
      original.issued.unwrap(),
      request=Some(foreign),
    )
    is Err(_),
  )
  assert_eq(materials.request, Some(original.request))
}

///|
test "CLI first Effect compilation refuses invalid lifetime before journal accept or Source open" {
  let refused = try {
    local_effect_first_compilation(
      local_effect_prefix_fixture_preparation(),
      "sha256:" + "a".repeat(64),
      "sha256:" + "b".repeat(64),
      "local-test",
      "original-request",
      "not-a-time",
      "2099-01-01T00:00:00.000Z",
    )
    |> ignore
    None
  } catch {
    ClientStop(reason) => Some(reason)
  }
  assert_eq(refused, Some("LocalEffectRunDefinitionNotReady"))
}

///|
test "Native Host Source Work retains its actual typed authorization refusal" {
  // Compile the actual Host open method, not a future uninstalled CLI adapter.
  // No Host, physical Source or Provider is opened by this definition.
  let caller = fn(
    host : @local_host.NativeLocalHostConnection,
    crypto : @local_crypto.Library,
    principal : String,
    connection : String,
    request : @run_host.ClientRequestIdentity,
    allowed : @run_host.ClientEffectAllowedRun,
    definition : @publication.PublicationContract,
    materials : @run_host.ClientEffectRunMaterials,
    configuration : @source_owner.ResidentSourceComputeConfiguration,
    occurrence : String,
    current_time : () -> String,
  ) {
    host.open_effect_source_work(
      crypto, principal, connection, request, allowed, definition, materials, configuration,
      occurrence, current_time,
    )
  }
  caller |> ignore
  let issue = @local_host.NativeClientSourceWorkIssue::AuthorizationDenied
  assert_true(issue is @local_host.AuthorizationDenied)
}

///|
// The update installation preimages were independently hashed with Python
// hashlib. Neither journal expectation is derived from the tested compiler.
let local_effect_prefix_update_environment : String =
  #|{"command_contracts":[],"connector_capabilities":[],"connector_catalogs":[{"catalog_cid":"sha256:9faf09f5a3177d36dc7c9fab868f6fe4437e4597dd12bcdc051166ec2e6ad8fd","commands":[],"connector_id":"crm","connector_version":"fixture","contracts":[],"schema":"actql.connector_catalog/0.1","source_views":[]}],"connector_manifest":{"connectors":[{"connector":"crm","connector_id":"crm","connector_version":"fixture"}],"version":"actql-connectors/0.1"},"contract_registry":[],"evidence_bundle_cid":"sha256:191e14115906f552e03f4307ca8c79939cf4d82f43a2154c08d5d7d462f54f45","host_policy_profile":{"capacity":{"max_aggregate_array_items":1000,"max_artifact_bytes":1000,"max_artifact_rows":1000,"max_effect_items":1000,"max_graph_input_edges":1000,"max_graph_input_nodes":1000,"max_graph_output_rows":1000,"max_graph_paths":1000,"max_infer_items":1000,"max_model_input_tokens_per_item":1000,"max_model_request_bytes_per_item":1000,"max_model_total_duration_ms":1000,"max_nested_value_bytes":1000,"max_nested_value_depth":1000,"max_relation_output_rows":1000,"max_temporal_matches_per_key":1000,"max_temporal_output_rows":1000,"version":"actql-capacity-host-policy/0.1"}},"mapping_contracts":[{"connector_manifest_cid":"sha256:b1b75d3b468de053f98c678ec9eedfb2f1fe7b6fcb76562b0f392121378ec7c1","conversions":[],"mapping_contract_cid":"sha256:8c1c3c78280b6872d218eac9dc46d8feb08d9617e8ac19b73370f2194399beb1","mapping_ref":"mapping:crm.account.v1","permission_rules":[{"effect_kind":"update","permissions":["scope:update"],"selector_class":"id","write_fields":["Name"]},{"effect_kind":"update","permissions":["scope:update"],"selector_class":"ids","write_fields":["Name"]}],"primary_identity":"Id","required_fields":[],"required_permissions":[],"resource_identity_cid":"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","row_mapping":{"Name":{"field":"value","null_behavior":"reject"}},"schema":"actql.mapping_contract/0.1","target_ref":"connector://crm/account","target_schema":{"additional_properties":false,"fields":{"Id":{"nullable":false,"type":"string"},"Name":{"nullable":true,"type":"number"}},"nullable":false,"type":"object"},"target_schema_identity":"sha256:1208f407bf69f466944f865797ce7407361d822605d1fbbb502177af4b63958f","version":"salesforce-v1","writable_fields":["Name"]}],"model_task_contracts":[],"schema_snapshots":[],"source_views":[],"version":"actql-check-environment/0.1"}

///|
let local_effect_prefix_update_document : String =
  #|{"id":"native-update","results":{"published":{"from":{"result":"out","stage":"source"}}},"stages":[{"effects":{"save":{"update":{"from":{"result":"out"},"id":"id","mapping":"mapping:crm.account.v1","set":{"Name":{"field":"value"}},"target":"connector://crm/account"}}},"id":"source","inputs":{},"results":{"out":{"fields":["id","value"],"from":"selected"}},"steps":[{"as":"selected","values":{"rows":[{"id":"original-id","value":1}],"schema":{"id":{"nullable":false,"type":"string"},"value":{"nullable":false,"type":"number"}}}}]}],"version":"actql/0.1"}

///|
test "CLI first update compilation uses the distinct audited profile without changing create identity" {
  let environment = @run_host.admit_client_check_environment(
    local_effect_prefix_update_environment,
    "sha256:191e14115906f552e03f4307ca8c79939cf4d82f43a2154c08d5d7d462f54f45",
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let intent = @run_host.prepare_client_submitted_intent(
    "{\"kind\":\"program\",\"input\":" +
    local_effect_prefix_update_document +
    ",\"parameters\":null}",
    65536,
    8192,
    64,
  ).unwrap()
  let preparation = @local_host.prepare_native_client_submitted_program(
    intent,
    environment,
    None,
    [],
    @run_host.client_standard_effect_computation_limits(),
  ).unwrap()
  let original = local_effect_prefix_fixture_original(preparation)
  let materials = @run_host.bind_prepared_client_effect_original_materials(
    original.allowed,
    original.definition,
    original.issued.unwrap(),
    request=Some(original.request),
  ).unwrap()
  assert_eq(
    @publication.run_evidence_value_json(
      @run_host.restore_client_effect_run_normalization(materials).unwrap(),
    ),
    "{\"entries\":[],\"journal_cid\":\"sha256:e9f69915b6368e0c8e1669b010e57e65f633bd5a8d589d3b3575c2b043f4b44d\",\"rule_catalog_cid\":\"sha256:9ba6d5dff43cd54b0d61d6923fd4cb3143e1a5e238bad20b297133393d783468\",\"version\":\"actql-normalization-journal/0.1\"}",
  )
}
