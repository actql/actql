///|
// Authoring inputs shared with the runtime package, not journal/provenance evidence.
let consumer_context_document : String =
  #|{"version":"actql/0.1","id":"normalization-source","stages":[{"id":"source","inputs":{"table":{"connector":"crm/main","resource":"r","view":"v"}},"steps":[{"filter":{"gte":[{"field":"id"},{"literal":0}]}},{"select":[{"value":"id"}],"as":"selected"}],"results":{"out":{"from":"selected","fields":["value"]}}},{"id":"apply","inputs":{"input":{"result":{"stage":"source","result":"out"}}},"steps":[{"select":["value"],"as":"selected"}],"results":{"out":{"from":"selected","fields":["value"]}},"effects":{"save":{"create":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"out"}}}}}],"results":{"published":{"from":{"stage":"apply","result":"out"}}}}

///|
let consumer_context_environment : String =
  #|{"command_contracts":[],"connector_capabilities":[{"capability_contract_cids":["sha256:47112468a7a5ff4ab42cc78e92dc667230a320ba3d9961bca3f738ae9f50c6f3"],"read_mode":"snapshot","source_contract_cid":"sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3","source_ref":"connector://crm/main/r#v","source_view_contract_cid":"sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3"},{"capability_contract_cids":["sha256:47112468a7a5ff4ab42cc78e92dc667230a320ba3d9961bca3f738ae9f50c6f3"],"read_mode":"snapshot","source_contract_cid":"sha256:3e9acc1b4279fc56faba3fd1fd060d15305bb0c2f3e4e1bd2de827e4991e6246","source_ref":"connector://crm/right/r#v","source_view_contract_cid":"sha256:3e9acc1b4279fc56faba3fd1fd060d15305bb0c2f3e4e1bd2de827e4991e6246"}],"connector_catalogs":[{"catalog_cid":"sha256:b256d9e2361b791cc2df19e1f87f9d53feb0616c539f07dd62e8bc566259e162","commands":[],"connector_id":"crm/right","connector_version":"fixture","contracts":[{"body":{"additional_properties":false,"fields":{"amount":{"nullable":true,"type":"number"},"id":{"nullable":false,"type":"number"}},"nullable":false,"type":"object"},"cid":"sha256:2fe8005dbfa26b68a2e50a3fc86a54b14f4d845275acfd3770b09ba7d4316bc4","id":"fixture-1","kind":"carrier_schema","schema":"actql.contract/0.1","version":"fixture"},{"body":{"classification":"unknown","source_ref":"connector://crm/right/r#v","version":"actql-source-data-policy/0.1"},"cid":"sha256:605efefa0cce486485b8d8bc350cfe7a7d84de4741496b8466503038714da786","id":"fixture-right-data-policy","kind":"data_policy","schema":"actql.contract/0.1","version":"fixture"},{"body":{},"cid":"sha256:804b56a824b1f2249b87fefa25e45e7e327d3aaf519b264df52bc6296d86c905","id":"fixture-3","kind":"carrier_facts","schema":"actql.contract/0.1","version":"fixture"},{"body":{},"cid":"sha256:b1632a74e9ccd886ba08fb5082e7e053fe9cc1b141e8a48da7fec928a2e9fc24","id":"fixture-4","kind":"pushdown","schema":"actql.contract/0.1","version":"fixture"},{"body":{"additional_properties":false,"fields":{},"nullable":false,"type":"object"},"cid":"sha256:bcb09919b8eef2947328d975739353f2717a7781b6ae42617da071a54930aa74","id":"fixture-0","kind":"request_schema","schema":"actql.contract/0.1","version":"fixture"}],"schema":"actql.connector_catalog/0.1","source_views":[{"acquisition":{"authority":"read_metadata","default_mode":"snapshot","kind":"scan","modes":[{"bounded":true,"mode":"snapshot"}],"request_schema":{"cid":"sha256:bcb09919b8eef2947328d975739353f2717a7781b6ae42617da071a54930aa74","id":"fixture-0","version":"fixture"}},"connector_id":"crm/right","connector_version":"fixture","contract_cid":"sha256:3e9acc1b4279fc56faba3fd1fd060d15305bb0c2f3e4e1bd2de827e4991e6246","output":{"carrier":"relation","data_policy":{"cid":"sha256:605efefa0cce486485b8d8bc350cfe7a7d84de4741496b8466503038714da786","id":"fixture-right-data-policy","version":"fixture"},"facts":{"cid":"sha256:804b56a824b1f2249b87fefa25e45e7e327d3aaf519b264df52bc6296d86c905","id":"fixture-3","version":"fixture"},"schema":{"cid":"sha256:2fe8005dbfa26b68a2e50a3fc86a54b14f4d845275acfd3770b09ba7d4316bc4","id":"fixture-1","version":"fixture"}},"pushdown":{"contract":{"cid":"sha256:b1632a74e9ccd886ba08fb5082e7e053fe9cc1b141e8a48da7fec928a2e9fc24","id":"fixture-4","version":"fixture"},"operations":[]},"request_processing":{"mutates_business_state":false},"resource_kind":"record","schema":"actql.source_view/0.1","view_id":"v","view_version":"fixture"}]},{"catalog_cid":"sha256:71498e8a82b1fe64683daf4a0b2e9fa9e4cc8a5e02ab801e42520fb27460ea4a","commands":[],"connector_id":"crm/main","connector_version":"fixture","contracts":[{"body":{"additional_properties":false,"fields":{"amount":{"nullable":true,"type":"number"},"id":{"nullable":false,"type":"number"}},"nullable":false,"type":"object"},"cid":"sha256:2fe8005dbfa26b68a2e50a3fc86a54b14f4d845275acfd3770b09ba7d4316bc4","id":"fixture-1","kind":"carrier_schema","schema":"actql.contract/0.1","version":"fixture"},{"body":{},"cid":"sha256:804b56a824b1f2249b87fefa25e45e7e327d3aaf519b264df52bc6296d86c905","id":"fixture-3","kind":"carrier_facts","schema":"actql.contract/0.1","version":"fixture"},{"body":{},"cid":"sha256:b1632a74e9ccd886ba08fb5082e7e053fe9cc1b141e8a48da7fec928a2e9fc24","id":"fixture-4","kind":"pushdown","schema":"actql.contract/0.1","version":"fixture"},{"body":{"additional_properties":false,"fields":{},"nullable":false,"type":"object"},"cid":"sha256:bcb09919b8eef2947328d975739353f2717a7781b6ae42617da071a54930aa74","id":"fixture-0","kind":"request_schema","schema":"actql.contract/0.1","version":"fixture"},{"body":{"classification":"unknown","source_ref":"connector://crm/main/r#v","version":"actql-source-data-policy/0.1"},"cid":"sha256:e29dbae5d01c451177772ccd55550b9ec4be9b47eb12e56afffea74cfdd879bf","id":"fixture-2","kind":"data_policy","schema":"actql.contract/0.1","version":"fixture"}],"schema":"actql.connector_catalog/0.1","source_views":[{"acquisition":{"authority":"read_metadata","default_mode":"snapshot","kind":"scan","modes":[{"bounded":true,"mode":"snapshot"}],"request_schema":{"cid":"sha256:bcb09919b8eef2947328d975739353f2717a7781b6ae42617da071a54930aa74","id":"fixture-0","version":"fixture"}},"connector_id":"crm/main","connector_version":"fixture","contract_cid":"sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3","output":{"carrier":"relation","data_policy":{"cid":"sha256:e29dbae5d01c451177772ccd55550b9ec4be9b47eb12e56afffea74cfdd879bf","id":"fixture-2","version":"fixture"},"facts":{"cid":"sha256:804b56a824b1f2249b87fefa25e45e7e327d3aaf519b264df52bc6296d86c905","id":"fixture-3","version":"fixture"},"schema":{"cid":"sha256:2fe8005dbfa26b68a2e50a3fc86a54b14f4d845275acfd3770b09ba7d4316bc4","id":"fixture-1","version":"fixture"}},"pushdown":{"contract":{"cid":"sha256:b1632a74e9ccd886ba08fb5082e7e053fe9cc1b141e8a48da7fec928a2e9fc24","id":"fixture-4","version":"fixture"},"operations":[]},"request_processing":{"mutates_business_state":false},"resource_kind":"record","schema":"actql.source_view/0.1","view_id":"v","view_version":"fixture"}]},{"catalog_cid":"sha256:9faf09f5a3177d36dc7c9fab868f6fe4437e4597dd12bcdc051166ec2e6ad8fd","commands":[],"connector_id":"crm","connector_version":"fixture","contracts":[],"schema":"actql.connector_catalog/0.1","source_views":[]}],"connector_manifest":{"connectors":[{"connector":"crm/main","connector_id":"crm/main","connector_version":"fixture"},{"connector":"crm/right","connector_id":"crm/right","connector_version":"fixture"},{"connector":"crm","connector_id":"crm","connector_version":"fixture"}],"version":"actql-connectors/0.1"},"contract_registry":[{"body":{"classification":"unknown","source_ref":"connector://crm/right/r#v","version":"actql-source-data-policy/0.1"},"cid":"sha256:605efefa0cce486485b8d8bc350cfe7a7d84de4741496b8466503038714da786","id":"fixture-right-data-policy","kind":"data_policy","schema":"actql.contract/0.1","version":"fixture"},{"body":{},"cid":"sha256:804b56a824b1f2249b87fefa25e45e7e327d3aaf519b264df52bc6296d86c905","id":"fixture-3","kind":"carrier_facts","schema":"actql.contract/0.1","version":"fixture"},{"body":{},"cid":"sha256:b1632a74e9ccd886ba08fb5082e7e053fe9cc1b141e8a48da7fec928a2e9fc24","id":"fixture-4","kind":"pushdown","schema":"actql.contract/0.1","version":"fixture"},{"body":{"additional_properties":false,"fields":{},"nullable":false,"type":"object"},"cid":"sha256:bcb09919b8eef2947328d975739353f2717a7781b6ae42617da071a54930aa74","id":"fixture-0","kind":"request_schema","schema":"actql.contract/0.1","version":"fixture"},{"body":{"additional_properties":false,"fields":{"amount":{"nullable":true,"type":"number"},"id":{"nullable":false,"type":"number"}},"nullable":false,"type":"object"},"cid":"sha256:2fe8005dbfa26b68a2e50a3fc86a54b14f4d845275acfd3770b09ba7d4316bc4","id":"fixture-1","kind":"carrier_schema","schema":"actql.contract/0.1","version":"fixture"},{"body":{"classification":"unknown","source_ref":"connector://crm/main/r#v","version":"actql-source-data-policy/0.1"},"cid":"sha256:e29dbae5d01c451177772ccd55550b9ec4be9b47eb12e56afffea74cfdd879bf","id":"fixture-2","kind":"data_policy","schema":"actql.contract/0.1","version":"fixture"}],"evidence_bundle_cid":"sha256:1217d8beb5008e7f6ff144033d8747d78fc327c16553c48db9b3d7b047b64108","host_policy_profile":{"capacity":{"max_aggregate_array_items":1000,"max_artifact_bytes":1000,"max_artifact_rows":1000,"max_effect_items":1000,"max_graph_input_edges":1000,"max_graph_input_nodes":1000,"max_graph_output_rows":1000,"max_graph_paths":1000,"max_infer_items":1000,"max_model_input_tokens_per_item":1000,"max_model_request_bytes_per_item":1000,"max_model_total_duration_ms":1000,"max_nested_value_bytes":1000,"max_nested_value_depth":1000,"max_relation_output_rows":1000,"max_temporal_matches_per_key":1000,"max_temporal_output_rows":1000,"version":"actql-capacity-host-policy/0.1"}},"mapping_contracts":[{"connector_manifest_cid":"sha256:b1b75d3b468de053f98c678ec9eedfb2f1fe7b6fcb76562b0f392121378ec7c1","conversions":[],"mapping_contract_cid":"sha256:0a8c805c4328453da81700fb8e9e62b39492e4dea0207289fd216cb48a648816","mapping_ref":"mapping:crm.account.v1","permission_rules":[{"effect_kind":"create","permissions":["scope:create"],"selector_class":"none","write_fields":["Name"]}],"primary_identity":"Id","required_fields":[],"required_permissions":[],"resource_identity_cid":"sha256:bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","row_mapping":{"Name":{"field":"value","null_behavior":"reject"}},"schema":"actql.mapping_contract/0.1","target_ref":"connector://crm/account","target_schema":{"additional_properties":false,"fields":{"Id":{"nullable":false,"type":"string"},"Name":{"nullable":true,"type":"number"}},"nullable":false,"type":"object"},"target_schema_identity":"sha256:1208f407bf69f466944f865797ce7407361d822605d1fbbb502177af4b63958f","version":"salesforce-v1","writable_fields":["Name"]}],"model_task_contracts":[],"schema_snapshots":[{"carrier_schema_contract_cid":"sha256:2fe8005dbfa26b68a2e50a3fc86a54b14f4d845275acfd3770b09ba7d4316bc4","data_classification":"unknown","output_carrier":"relation","read_mode":"snapshot","source_contract_cid":"sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3","source_data_policy_cid":"sha256:e29dbae5d01c451177772ccd55550b9ec4be9b47eb12e56afffea74cfdd879bf","source_ref":"connector://crm/main/r#v","source_view_contract_cid":"sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3"},{"carrier_schema_contract_cid":"sha256:2fe8005dbfa26b68a2e50a3fc86a54b14f4d845275acfd3770b09ba7d4316bc4","data_classification":"unknown","output_carrier":"relation","read_mode":"snapshot","source_contract_cid":"sha256:3e9acc1b4279fc56faba3fd1fd060d15305bb0c2f3e4e1bd2de827e4991e6246","source_data_policy_cid":"sha256:605efefa0cce486485b8d8bc350cfe7a7d84de4741496b8466503038714da786","source_ref":"connector://crm/right/r#v","source_view_contract_cid":"sha256:3e9acc1b4279fc56faba3fd1fd060d15305bb0c2f3e4e1bd2de827e4991e6246"}],"source_views":[{"acquisition":{"authority":"read_metadata","default_mode":"snapshot","kind":"scan","modes":[{"bounded":true,"mode":"snapshot"}],"request_schema":{"cid":"sha256:bcb09919b8eef2947328d975739353f2717a7781b6ae42617da071a54930aa74","id":"fixture-0","version":"fixture"}},"connector_id":"crm/right","connector_version":"fixture","contract_cid":"sha256:3e9acc1b4279fc56faba3fd1fd060d15305bb0c2f3e4e1bd2de827e4991e6246","output":{"carrier":"relation","data_policy":{"cid":"sha256:605efefa0cce486485b8d8bc350cfe7a7d84de4741496b8466503038714da786","id":"fixture-right-data-policy","version":"fixture"},"facts":{"cid":"sha256:804b56a824b1f2249b87fefa25e45e7e327d3aaf519b264df52bc6296d86c905","id":"fixture-3","version":"fixture"},"schema":{"cid":"sha256:2fe8005dbfa26b68a2e50a3fc86a54b14f4d845275acfd3770b09ba7d4316bc4","id":"fixture-1","version":"fixture"}},"pushdown":{"contract":{"cid":"sha256:b1632a74e9ccd886ba08fb5082e7e053fe9cc1b141e8a48da7fec928a2e9fc24","id":"fixture-4","version":"fixture"},"operations":[]},"request_processing":{"mutates_business_state":false},"resource_kind":"record","schema":"actql.source_view/0.1","view_id":"v","view_version":"fixture"},{"acquisition":{"authority":"read_metadata","default_mode":"snapshot","kind":"scan","modes":[{"bounded":true,"mode":"snapshot"}],"request_schema":{"cid":"sha256:bcb09919b8eef2947328d975739353f2717a7781b6ae42617da071a54930aa74","id":"fixture-0","version":"fixture"}},"connector_id":"crm/main","connector_version":"fixture","contract_cid":"sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3","output":{"carrier":"relation","data_policy":{"cid":"sha256:e29dbae5d01c451177772ccd55550b9ec4be9b47eb12e56afffea74cfdd879bf","id":"fixture-2","version":"fixture"},"facts":{"cid":"sha256:804b56a824b1f2249b87fefa25e45e7e327d3aaf519b264df52bc6296d86c905","id":"fixture-3","version":"fixture"},"schema":{"cid":"sha256:2fe8005dbfa26b68a2e50a3fc86a54b14f4d845275acfd3770b09ba7d4316bc4","id":"fixture-1","version":"fixture"}},"pushdown":{"contract":{"cid":"sha256:b1632a74e9ccd886ba08fb5082e7e053fe9cc1b141e8a48da7fec928a2e9fc24","id":"fixture-4","version":"fixture"},"operations":[]},"request_processing":{"mutates_business_state":false},"resource_kind":"record","schema":"actql.source_view/0.1","view_id":"v","view_version":"fixture"}],"version":"actql-check-environment/0.1"}

///|
struct EffectConsumerContextFixture {
  journal : @journal.Journal
  path : String
  sqlite : @sqlite.Library
  site : @site.ExecutionSite
  admission : ResidentRunAdmission
  limits : @host.ClientEffectComputationLimits
  producer : @remote.DispatchRequest
  consumer : @remote.DispatchRequest
  wire : String
  changed : String
  without_request : String
}

///|
fn effect_consumer_context_fixture(
  name : String,
) -> EffectConsumerContextFixture {
  let base = effect_source_dispatch_fixture()
  let environment = @host.admit_client_check_environment(
    consumer_context_environment,
    "sha256:1217d8beb5008e7f6ff144033d8747d78fc327c16553c48db9b3d7b047b64108",
    base.admission.expressions,
    base.admission.operations,
  ).unwrap()
  let prepared = @host.prepare_client_effect_computation(
    Unsubmitted,
    consumer_context_document,
    Json,
    environment,
    None,
    [],
    base.limits,
  ).unwrap()
  let normalization = @host.issue_prepared_client_effect_normalization(prepared).unwrap()
  let compilation = @host.issue_prepared_client_effect_compilation(
    prepared,
    base.admission.manifests,
    base.admission.limits.sequence,
    1000,
    1000,
    1000000,
    100000,
    100,
    normalization=Some(normalization),
    source_free_policy=None,
  ).unwrap()
  let allowed = @host.issue_client_effect_allowed_run(
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2026-10-10T00:00:00.000Z",
  ).unwrap()
  let definition = @host.issue_client_effect_run_definition(
    allowed, "resident-effect", name, "2026-10-09T00:00:00.000Z", "2026-10-10T00:00:00.000Z",
  ).unwrap()
  let caller = @host.prepare_client_effect_request_identity(
    prepared,
    base.delegation.coordinator_authority,
    "original-caller",
    @host.source_free_caller_input_intent_cid(),
  ).unwrap()
  let second = @host.prepare_client_effect_request_identity(
    prepared,
    base.delegation.coordinator_authority,
    "another-caller",
    @host.source_free_caller_input_intent_cid(),
  ).unwrap()
  let producer = @host.prepare_client_effect_source_dispatch(
    allowed,
    definition,
    caller,
    1,
    "original-producer",
    {
      site_key: base.delegation.site_key,
      site_generation: 1,
      runtime_bundle_cid: base.delegation.runtime_bundle_cid,
      connector_registration: "local",
      connector_revision: "local/1",
      strategy_revision: "strategy/1",
      obligations_cid: "sha256:" + "2".repeat(64),
      budget_cid: base.delegation.budget_cids[0],
      evidence_issuer_capability_cid: base.delegation.evidence_issuer_capability_cid,
      grant_cid: base.delegation.grant_cid,
    },
  ).unwrap()
  let wire = @host.issue_prepared_client_effect_run_materials(
    allowed,
    definition,
    request=Some(caller),
    normalization=Some(normalization),
    before_body=(_, _, _, _) => true,
  ).unwrap()
  let changed = @host.issue_prepared_client_effect_run_materials(
    allowed,
    definition,
    request=Some(second),
    normalization=Some(normalization),
    before_body=(_, _, _, _) => true,
  ).unwrap()
  let without_request = @host.issue_prepared_client_effect_run_materials(
    allowed,
    definition,
    normalization=Some(normalization),
    before_body=(_, _, _, _) => true,
  ).unwrap()
  let binding = @host.prepare_client_effect_source_input_binding(
    compilation,
    request=Some(caller),
  ).unwrap()
  let original = @host.admit_client_effect_run_materials(
    wire,
    @publication.publication_contract_identity(definition),
    base.admission.expressions,
    base.admission.operations,
    base.admission.manifests,
    @host.explicit_client_effect_material_limits(base.admission.limits),
    base.limits,
    expected_request=Some(caller),
    graph=false,
    before_typed_environment=None,
    before_compilation=None,
  ).unwrap()
  let consumer_fragment = @host.client_task_fragment_node_id(
    @host.issue_client_effect_task_fragment(original, 1).unwrap(),
  )
  let consumer = @remote.prepare_dispatch_request(
    base.delegation.coordinator_authority,
    @publication.publication_contract_identity(definition),
    consumer_fragment,
    1,
    "original-consumer",
    base.delegation.site_key,
    1,
    base.delegation.runtime_bundle_cid,
    "local",
    "local/1",
    "strategy/1",
    "sha256:" + "e".repeat(64),
    "sha256:" + "2".repeat(64),
    base.delegation.budget_cids[0],
    base.delegation.evidence_issuer_capability_cid,
    base.delegation.grant_cid,
  ).unwrap()
  let (sqlite_path, parent, _) = cleanup_storage_configuration(name).unwrap()
  let sqlite = @sqlite.load_library(sqlite_path).unwrap()
  let path = parent + "/" + name + ".sqlite3"
  let site = @site.create_site(
    base.delegation.site_key,
    1,
    base.delegation.runtime_bundle_cid,
    4,
    4,
    1048576L,
    1048576L,
  ).unwrap()
  let journal = @journal.open_journal(
    sqlite,
    path,
    1048576L,
    @remote.create_site_dispatch_journal(site, "actql-remote-site/0.1").unwrap(),
  ).unwrap()
  journal
  .retain_dispatch_envelope(
    producer,
    @remote.remote_poll_dispatch_materials_json(producer, binding, wire).unwrap(),
  )
  .unwrap()
  {
    journal,
    path,
    sqlite,
    site,
    admission: base.admission,
    limits: base.limits,
    producer,
    consumer,
    wire,
    changed,
    without_request,
  }
}

///|
test "consumer original request survives a Native journal close and reopen" {
  let f = effect_consumer_context_fixture("consumer-context-reopen")
  let attempt = @remote.dispatch_request_attempt_identity(f.producer).unwrap()
  let before = f.journal.dispatch_envelope(attempt).unwrap()
  let restored = retained_effect_consumer_materials(
    f.journal,
    f.producer,
    f.consumer,
    f.wire,
    f.admission,
    f.limits,
  ).unwrap()
  assert_true(@host.restore_client_effect_run_normalization(restored) is Ok(_))
  assert_true(f.journal.close())
  let reopened = @journal.open_journal(
    f.sqlite,
    f.path,
    1048576L,
    @remote.create_site_dispatch_journal(f.site, "actql-remote-site/0.1").unwrap(),
  ).unwrap()
  let again = retained_effect_consumer_materials(
    reopened,
    f.producer,
    f.consumer,
    f.wire,
    f.admission,
    f.limits,
  ).unwrap()
  assert_eq(again.request, restored.request)
  assert_eq(reopened.dispatch_envelope(attempt).unwrap(), before)
  assert_true(reopened.close())
}

///|
test "candidate consumer materials cannot replace the original journal request" {
  let f = effect_consumer_context_fixture("consumer-context-substitution")
  let attempt = @remote.dispatch_request_attempt_identity(f.producer).unwrap()
  let before = f.journal.dispatch_envelope(attempt).unwrap()
  assert_true(
    retained_effect_consumer_materials(
      f.journal,
      f.producer,
      f.consumer,
      f.changed,
      f.admission,
      f.limits,
    )
    is Err(EffectMaterials(Request(IdentityMismatch))),
  )
  // A consumer identity without an original producer envelope cannot become
  // its own source of expected request custody.
  assert_true(
    retained_effect_consumer_materials(
      f.journal,
      f.consumer,
      f.consumer,
      f.wire,
      f.admission,
      f.limits,
    )
    is Err(Host(EnvelopeMissing)),
  )
  assert_eq(f.journal.dispatch_envelope(attempt).unwrap(), before)
  assert_true(f.journal.close())
}

///|
test "direct consumer refuses a finite-profile candidate with an absent request" {
  let f = effect_consumer_context_fixture("consumer-context-absent-request")
  let attempt = @remote.dispatch_request_attempt_identity(f.producer).unwrap()
  let before = f.journal.dispatch_envelope(attempt).unwrap()
  // The shared Owner permits an independently selected absent identity. The
  // direct executor has no such context and must not borrow that trust boundary.
  let absent = @host.admit_client_effect_run_materials(
    f.without_request,
    @remote.dispatch_request_task_scope(f.consumer).0,
    f.admission.expressions,
    f.admission.operations,
    f.admission.manifests,
    @host.explicit_client_effect_material_limits(f.admission.limits),
    f.limits,
    graph=false,
    before_typed_environment=None,
    before_compilation=None,
  ).unwrap()
  assert_eq(absent.request, None)
  assert_true(absent.normalization is Some(_))
  assert_true(
    retained_effect_direct_materials(
      f.without_request,
      f.consumer,
      f.admission,
      f.limits,
    )
    is Err(EffectMaterials(Normalization(UnverifiedOriginalMaterials))),
  )
  assert_true(
    retained_effect_consumer_materials(
      f.journal,
      f.producer,
      f.consumer,
      f.without_request,
      f.admission,
      f.limits,
    )
    is Err(EffectMaterials(Request(IdentityMismatch))),
  )
  assert_eq(f.journal.dispatch_envelope(attempt).unwrap(), before)
  assert_true(f.journal.close())
}

///|
test "direct consumer preserves the legacy absent-journal material path" {
  let f = effect_source_dispatch_fixture()
  let materials = retained_effect_direct_materials(
    f.wire,
    f.request,
    f.admission,
    f.limits,
  ).unwrap()
  assert_true(materials.normalization is None)
  assert_eq(materials.request, None)
  assert_eq(
    @publication.publication_contract_identity(materials.run_definition),
    @remote.dispatch_request_task_scope(f.request).0,
  )
}

///|
test "resident retained input cannot use the unrelated Source with an equal row schema" {
  let base = resident_source_dispatch_fixture().0
  let environment = @host.admit_client_check_environment(
    consumer_context_environment,
    "sha256:1217d8beb5008e7f6ff144033d8747d78fc327c16553c48db9b3d7b047b64108",
    base.expressions,
    base.operations,
  ).unwrap()
  let document = retained_two_sources_chain_document.replace(
    old=(
      #|"id":"unrelated","inputs":{"remote":{"connector":"crm/main"
    ),
    new=(
      #|"id":"unrelated","inputs":{"remote":{"connector":"crm/right"
    ),
  )
  let prepared = @host.prepare_effect_free_client_program(
    document,
    Json,
    environment,
    None,
    base.limits.preparation,
  ).unwrap()
  let unrelated = @host.prepare_client_acquisition_task_input(prepared, 0).unwrap()
  let source = @host.prepare_client_acquisition_task_input(prepared, 1).unwrap()
  let selection = resident_retained_task_selection(prepared, 3).unwrap()
  assert_eq(unrelated.source_ref, "connector://crm/right/r#v")
  assert_eq(source.source_ref, "connector://crm/main/r#v")
  assert_true(
    resident_retained_source_matches(
      selection,
      (source.source_ref, source.source_contract_cid),
    ),
  )
  assert_false(
    resident_retained_source_matches(
      selection,
      (unrelated.source_ref, unrelated.source_contract_cid),
    ),
  )
}
