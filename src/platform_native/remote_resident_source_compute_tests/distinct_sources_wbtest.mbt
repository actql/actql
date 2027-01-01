///|
// The pinned two-Source Catalog used by the common checked-graph fixture.
let distinct_resident_source_environment : String =
  #|{"command_contracts":[],"connector_capabilities":[{"capability_contract_cids":["sha256:47112468a7a5ff4ab42cc78e92dc667230a320ba3d9961bca3f738ae9f50c6f3"],"read_mode":"snapshot","source_contract_cid":"sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3","source_ref":"connector://crm/main/r#v","source_view_contract_cid":"sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3"},{"capability_contract_cids":["sha256:47112468a7a5ff4ab42cc78e92dc667230a320ba3d9961bca3f738ae9f50c6f3"],"read_mode":"snapshot","source_contract_cid":"sha256:3e9acc1b4279fc56faba3fd1fd060d15305bb0c2f3e4e1bd2de827e4991e6246","source_ref":"connector://crm/right/r#v","source_view_contract_cid":"sha256:3e9acc1b4279fc56faba3fd1fd060d15305bb0c2f3e4e1bd2de827e4991e6246"}],"connector_catalogs":[{"catalog_cid":"sha256:b256d9e2361b791cc2df19e1f87f9d53feb0616c539f07dd62e8bc566259e162","commands":[],"connector_id":"crm/right","connector_version":"fixture","contracts":[{"body":{"additional_properties":false,"fields":{"amount":{"nullable":true,"type":"number"},"id":{"nullable":false,"type":"number"}},"nullable":false,"type":"object"},"cid":"sha256:2fe8005dbfa26b68a2e50a3fc86a54b14f4d845275acfd3770b09ba7d4316bc4","id":"fixture-1","kind":"carrier_schema","schema":"actql.contract/0.1","version":"fixture"},{"body":{"classification":"unknown","source_ref":"connector://crm/right/r#v","version":"actql-source-data-policy/0.1"},"cid":"sha256:605efefa0cce486485b8d8bc350cfe7a7d84de4741496b8466503038714da786","id":"fixture-right-data-policy","kind":"data_policy","schema":"actql.contract/0.1","version":"fixture"},{"body":{},"cid":"sha256:804b56a824b1f2249b87fefa25e45e7e327d3aaf519b264df52bc6296d86c905","id":"fixture-3","kind":"carrier_facts","schema":"actql.contract/0.1","version":"fixture"},{"body":{},"cid":"sha256:b1632a74e9ccd886ba08fb5082e7e053fe9cc1b141e8a48da7fec928a2e9fc24","id":"fixture-4","kind":"pushdown","schema":"actql.contract/0.1","version":"fixture"},{"body":{"additional_properties":false,"fields":{},"nullable":false,"type":"object"},"cid":"sha256:bcb09919b8eef2947328d975739353f2717a7781b6ae42617da071a54930aa74","id":"fixture-0","kind":"request_schema","schema":"actql.contract/0.1","version":"fixture"}],"schema":"actql.connector_catalog/0.1","source_views":[{"acquisition":{"authority":"read_metadata","default_mode":"snapshot","kind":"scan","modes":[{"bounded":true,"mode":"snapshot"}],"request_schema":{"cid":"sha256:bcb09919b8eef2947328d975739353f2717a7781b6ae42617da071a54930aa74","id":"fixture-0","version":"fixture"}},"connector_id":"crm/right","connector_version":"fixture","contract_cid":"sha256:3e9acc1b4279fc56faba3fd1fd060d15305bb0c2f3e4e1bd2de827e4991e6246","output":{"carrier":"relation","data_policy":{"cid":"sha256:605efefa0cce486485b8d8bc350cfe7a7d84de4741496b8466503038714da786","id":"fixture-right-data-policy","version":"fixture"},"facts":{"cid":"sha256:804b56a824b1f2249b87fefa25e45e7e327d3aaf519b264df52bc6296d86c905","id":"fixture-3","version":"fixture"},"schema":{"cid":"sha256:2fe8005dbfa26b68a2e50a3fc86a54b14f4d845275acfd3770b09ba7d4316bc4","id":"fixture-1","version":"fixture"}},"pushdown":{"contract":{"cid":"sha256:b1632a74e9ccd886ba08fb5082e7e053fe9cc1b141e8a48da7fec928a2e9fc24","id":"fixture-4","version":"fixture"},"operations":[]},"request_processing":{"mutates_business_state":false},"resource_kind":"record","schema":"actql.source_view/0.1","view_id":"v","view_version":"fixture"}]},{"catalog_cid":"sha256:71498e8a82b1fe64683daf4a0b2e9fa9e4cc8a5e02ab801e42520fb27460ea4a","commands":[],"connector_id":"crm/main","connector_version":"fixture","contracts":[{"body":{"additional_properties":false,"fields":{"amount":{"nullable":true,"type":"number"},"id":{"nullable":false,"type":"number"}},"nullable":false,"type":"object"},"cid":"sha256:2fe8005dbfa26b68a2e50a3fc86a54b14f4d845275acfd3770b09ba7d4316bc4","id":"fixture-1","kind":"carrier_schema","schema":"actql.contract/0.1","version":"fixture"},{"body":{},"cid":"sha256:804b56a824b1f2249b87fefa25e45e7e327d3aaf519b264df52bc6296d86c905","id":"fixture-3","kind":"carrier_facts","schema":"actql.contract/0.1","version":"fixture"},{"body":{},"cid":"sha256:b1632a74e9ccd886ba08fb5082e7e053fe9cc1b141e8a48da7fec928a2e9fc24","id":"fixture-4","kind":"pushdown","schema":"actql.contract/0.1","version":"fixture"},{"body":{"additional_properties":false,"fields":{},"nullable":false,"type":"object"},"cid":"sha256:bcb09919b8eef2947328d975739353f2717a7781b6ae42617da071a54930aa74","id":"fixture-0","kind":"request_schema","schema":"actql.contract/0.1","version":"fixture"},{"body":{"classification":"unknown","source_ref":"connector://crm/main/r#v","version":"actql-source-data-policy/0.1"},"cid":"sha256:e29dbae5d01c451177772ccd55550b9ec4be9b47eb12e56afffea74cfdd879bf","id":"fixture-2","kind":"data_policy","schema":"actql.contract/0.1","version":"fixture"}],"schema":"actql.connector_catalog/0.1","source_views":[{"acquisition":{"authority":"read_metadata","default_mode":"snapshot","kind":"scan","modes":[{"bounded":true,"mode":"snapshot"}],"request_schema":{"cid":"sha256:bcb09919b8eef2947328d975739353f2717a7781b6ae42617da071a54930aa74","id":"fixture-0","version":"fixture"}},"connector_id":"crm/main","connector_version":"fixture","contract_cid":"sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3","output":{"carrier":"relation","data_policy":{"cid":"sha256:e29dbae5d01c451177772ccd55550b9ec4be9b47eb12e56afffea74cfdd879bf","id":"fixture-2","version":"fixture"},"facts":{"cid":"sha256:804b56a824b1f2249b87fefa25e45e7e327d3aaf519b264df52bc6296d86c905","id":"fixture-3","version":"fixture"},"schema":{"cid":"sha256:2fe8005dbfa26b68a2e50a3fc86a54b14f4d845275acfd3770b09ba7d4316bc4","id":"fixture-1","version":"fixture"}},"pushdown":{"contract":{"cid":"sha256:b1632a74e9ccd886ba08fb5082e7e053fe9cc1b141e8a48da7fec928a2e9fc24","id":"fixture-4","version":"fixture"},"operations":[]},"request_processing":{"mutates_business_state":false},"resource_kind":"record","schema":"actql.source_view/0.1","view_id":"v","view_version":"fixture"}]}],"contract_registry":[{"body":{"classification":"unknown","source_ref":"connector://crm/right/r#v","version":"actql-source-data-policy/0.1"},"cid":"sha256:605efefa0cce486485b8d8bc350cfe7a7d84de4741496b8466503038714da786","id":"fixture-right-data-policy","kind":"data_policy","schema":"actql.contract/0.1","version":"fixture"},{"body":{},"cid":"sha256:804b56a824b1f2249b87fefa25e45e7e327d3aaf519b264df52bc6296d86c905","id":"fixture-3","kind":"carrier_facts","schema":"actql.contract/0.1","version":"fixture"},{"body":{},"cid":"sha256:b1632a74e9ccd886ba08fb5082e7e053fe9cc1b141e8a48da7fec928a2e9fc24","id":"fixture-4","kind":"pushdown","schema":"actql.contract/0.1","version":"fixture"},{"body":{"additional_properties":false,"fields":{},"nullable":false,"type":"object"},"cid":"sha256:bcb09919b8eef2947328d975739353f2717a7781b6ae42617da071a54930aa74","id":"fixture-0","kind":"request_schema","schema":"actql.contract/0.1","version":"fixture"},{"body":{"additional_properties":false,"fields":{"amount":{"nullable":true,"type":"number"},"id":{"nullable":false,"type":"number"}},"nullable":false,"type":"object"},"cid":"sha256:2fe8005dbfa26b68a2e50a3fc86a54b14f4d845275acfd3770b09ba7d4316bc4","id":"fixture-1","kind":"carrier_schema","schema":"actql.contract/0.1","version":"fixture"},{"body":{"classification":"unknown","source_ref":"connector://crm/main/r#v","version":"actql-source-data-policy/0.1"},"cid":"sha256:e29dbae5d01c451177772ccd55550b9ec4be9b47eb12e56afffea74cfdd879bf","id":"fixture-2","kind":"data_policy","schema":"actql.contract/0.1","version":"fixture"}],"evidence_bundle_cid":"sha256:90a9f9927c31010aa8438cfd925adf75998b40a744710a66ec0fb3c73ea3cfea","host_policy_profile":{"capacity":{"max_aggregate_array_items":1000,"max_artifact_bytes":1000,"max_artifact_rows":1000,"max_effect_items":1000,"max_graph_input_edges":1000,"max_graph_input_nodes":1000,"max_graph_output_rows":1000,"max_graph_paths":1000,"max_infer_items":1000,"max_model_input_tokens_per_item":1000,"max_model_request_bytes_per_item":1000,"max_model_total_duration_ms":1000,"max_nested_value_bytes":1000,"max_nested_value_depth":1000,"max_relation_output_rows":1000,"max_temporal_matches_per_key":1000,"max_temporal_output_rows":1000,"version":"actql-capacity-host-policy/0.1"},"text_time_evaluation":{"max_input_codepoints":4096,"max_input_utf8_bytes":16384,"max_output_bytes":1048576,"max_pattern_bytes":4096,"max_replacements":4096,"version":"actql-text-time-host-policy/0.1"}},"mapping_contracts":[],"model_task_contracts":[],"schema_snapshots":[{"carrier_schema_contract_cid":"sha256:2fe8005dbfa26b68a2e50a3fc86a54b14f4d845275acfd3770b09ba7d4316bc4","data_classification":"unknown","output_carrier":"relation","read_mode":"snapshot","source_contract_cid":"sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3","source_data_policy_cid":"sha256:e29dbae5d01c451177772ccd55550b9ec4be9b47eb12e56afffea74cfdd879bf","source_ref":"connector://crm/main/r#v","source_view_contract_cid":"sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3"},{"carrier_schema_contract_cid":"sha256:2fe8005dbfa26b68a2e50a3fc86a54b14f4d845275acfd3770b09ba7d4316bc4","data_classification":"unknown","output_carrier":"relation","read_mode":"snapshot","source_contract_cid":"sha256:3e9acc1b4279fc56faba3fd1fd060d15305bb0c2f3e4e1bd2de827e4991e6246","source_data_policy_cid":"sha256:605efefa0cce486485b8d8bc350cfe7a7d84de4741496b8466503038714da786","source_ref":"connector://crm/right/r#v","source_view_contract_cid":"sha256:3e9acc1b4279fc56faba3fd1fd060d15305bb0c2f3e4e1bd2de827e4991e6246"}],"source_views":[{"acquisition":{"authority":"read_metadata","default_mode":"snapshot","kind":"scan","modes":[{"bounded":true,"mode":"snapshot"}],"request_schema":{"cid":"sha256:bcb09919b8eef2947328d975739353f2717a7781b6ae42617da071a54930aa74","id":"fixture-0","version":"fixture"}},"connector_id":"crm/right","connector_version":"fixture","contract_cid":"sha256:3e9acc1b4279fc56faba3fd1fd060d15305bb0c2f3e4e1bd2de827e4991e6246","output":{"carrier":"relation","data_policy":{"cid":"sha256:605efefa0cce486485b8d8bc350cfe7a7d84de4741496b8466503038714da786","id":"fixture-right-data-policy","version":"fixture"},"facts":{"cid":"sha256:804b56a824b1f2249b87fefa25e45e7e327d3aaf519b264df52bc6296d86c905","id":"fixture-3","version":"fixture"},"schema":{"cid":"sha256:2fe8005dbfa26b68a2e50a3fc86a54b14f4d845275acfd3770b09ba7d4316bc4","id":"fixture-1","version":"fixture"}},"pushdown":{"contract":{"cid":"sha256:b1632a74e9ccd886ba08fb5082e7e053fe9cc1b141e8a48da7fec928a2e9fc24","id":"fixture-4","version":"fixture"},"operations":[]},"request_processing":{"mutates_business_state":false},"resource_kind":"record","schema":"actql.source_view/0.1","view_id":"v","view_version":"fixture"},{"acquisition":{"authority":"read_metadata","default_mode":"snapshot","kind":"scan","modes":[{"bounded":true,"mode":"snapshot"}],"request_schema":{"cid":"sha256:bcb09919b8eef2947328d975739353f2717a7781b6ae42617da071a54930aa74","id":"fixture-0","version":"fixture"}},"connector_id":"crm/main","connector_version":"fixture","contract_cid":"sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3","output":{"carrier":"relation","data_policy":{"cid":"sha256:e29dbae5d01c451177772ccd55550b9ec4be9b47eb12e56afffea74cfdd879bf","id":"fixture-2","version":"fixture"},"facts":{"cid":"sha256:804b56a824b1f2249b87fefa25e45e7e327d3aaf519b264df52bc6296d86c905","id":"fixture-3","version":"fixture"},"schema":{"cid":"sha256:2fe8005dbfa26b68a2e50a3fc86a54b14f4d845275acfd3770b09ba7d4316bc4","id":"fixture-1","version":"fixture"}},"pushdown":{"contract":{"cid":"sha256:b1632a74e9ccd886ba08fb5082e7e053fe9cc1b141e8a48da7fec928a2e9fc24","id":"fixture-4","version":"fixture"},"operations":[]},"request_processing":{"mutates_business_state":false},"resource_kind":"record","schema":"actql.source_view/0.1","view_id":"v","view_version":"fixture"}],"version":"actql-check-environment/0.1"}

///|
let distinct_resident_source_program : String =
  #|{"id":"fixture.two-independent-duckdb-join","results":{"joined":{"from":{"result":"rows","stage":"join_sources"}},"left":{"from":{"result":"rows","stage":"left_branch"}}},"stages":[{"id":"acquire_left","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"results":{"rows":{"fields":["id","amount"],"from":"captured"}},"steps":[{"as":"filtered","filter":"id >= 0"},{"as":"captured","select":["id","amount"]}]},{"id":"acquire_right","inputs":{"remote":{"connector":"crm/right","resource":"r"}},"results":{"rows":{"fields":["id","amount"],"from":"captured"}},"steps":[{"as":"filtered","filter":"id >= 0"},{"as":"captured","select":["id","amount"]}]},{"id":"join_sources","inputs":{"left_rows":{"result":{"result":"rows","stage":"acquire_left"}},"right_rows":{"result":{"result":"rows","stage":"acquire_right"}}},"results":{"rows":{"fields":["id","left_amount","right_amount"],"from":"ordered"}},"steps":[{"from":"left_rows","join":{"kind":"inner","max_output_rows":100,"on":[{"left":"id","right":"id"}],"select":{"id":"left.id","left_amount":"left.amount","right_amount":"right.amount"},"with":"right_rows"}},{"as":"ordered","sort":[{"id":"desc"},{"left_amount":"asc"},{"right_amount":"asc"}]}]},{"id":"left_branch","inputs":{"records":{"result":{"result":"rows","stage":"acquire_left"}}},"results":{"rows":{"fields":["id","amount"],"from":"selected"}},"steps":[{"as":"filtered","filter":"id >= 1","from":"records"},{"as":"selected","select":["id","amount"]}]}],"version":"actql/0.1"}

///|
test "resident Source projection requires the original acquisition predecessor" {
  let environment = @host.admit_client_check_environment(
    distinct_resident_source_environment,
    "sha256:90a9f9927c31010aa8438cfd925adf75998b40a744710a66ec0fb3c73ea3cfea",
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let prepared = @host.prepare_effect_free_client_program(
    distinct_resident_source_program,
    Json,
    environment,
    None,
    @host.client_standard_program_preparation_limits(),
  ).unwrap()
  let graph = @host.prepared_client_graph(prepared)
  assert_eq(@host.prepared_client_captured_prefix_count(prepared), 2)
  let first = @host.prepare_client_acquisition_task_input(prepared, 0).unwrap()
  let second = @host.prepare_client_acquisition_task_input(prepared, 1).unwrap()
  assert_eq(first.source_ref, "connector://crm/main/r#v")
  assert_eq(second.source_ref, "connector://crm/right/r#v")
  assert_eq(second.stage, 1)
  assert_eq(
    @remote.remote_input_binding_cid(second.binding),
    @remote.remote_input_binding_cid(
      @host.prepare_client_task_input_binding(prepared, 1).unwrap(),
    ),
  )
  let projected = @strategy.prepare_source_acquisition_task_projection(graph, 0).unwrap()
  assert_eq(@strategy.graph_task_count(projected), 1)
  assert_eq(@strategy.graph_task_original_index(projected, 0), Some(0))
  assert_eq(@strategy.graph_task_unit_index(projected, 0), Some(first.stage))
  assert_true(
    physical_equal(
      @strategy.graph_task_owner(projected, 0).unwrap(),
      @strategy.graph_task_owner(graph, 0).unwrap(),
    ),
  )
  assert_true(
    @strategy.prepare_source_acquisition_task_projection(graph, 1)
    is Err(UnsupportedIncoming(1)),
  )
  assert_true(
    @strategy.prepare_source_acquisition_task_projection(graph, 2) is Err(_),
  )
}

///|
async fn check_resident_distinct_sources(
  use_broad : Bool,
  pending~ : Bool = false,
) -> Unit {
  guard resident_compute_prerequisites() is Some((library_path, root_path)) else {
    abort("This Source acceptance requires an actual DuckDB fixture")
  }
  let environment = @host.admit_client_check_environment(
    distinct_resident_source_environment,
    "sha256:90a9f9927c31010aa8438cfd925adf75998b40a744710a66ec0fb3c73ea3cfea",
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let prepared = @host.prepare_effect_free_client_program(
    if use_broad {
      distinct_resident_source_program.replace(old="id >= 0", new="id + 1 >= 1")
    } else {
      distinct_resident_source_program
    },
    Json,
    environment,
    None,
    @host.client_standard_program_preparation_limits(),
  ).unwrap()
  let library = @duckdb.load_library(library_path).unwrap()
  let root = @filesystem.open_root(root_path).unwrap()
  let nonce = "distinct-resident-sources-" + @env.now().to_string()
  let left_name = nonce + "-left.duckdb"
  let right_name = nonce + "-right.duckdb"
  let left_path = root_path + "/" + left_name
  let right_path = root_path + "/" + right_name
  let configuration = resident_compute_configuration(library, left_path)
  let left = configuration.source
  let right : @resident.ResidentSourceConfiguration = {
    ..left,
    source_ref: "connector://crm/right/r#v",
    source_contract_cid: "sha256:3e9acc1b4279fc56faba3fd1fd060d15305bb0c2f3e4e1bd2de827e4991e6246",
    database_path: right_path,
  }
  assert_true(
    @resident.prepare_resident_source_inputs(prepared, configuration, [left])
    is Err(Source(ForeignInput)),
  )
  assert_true(
    @resident.prepare_resident_source_inputs(prepared, configuration, [
      left, right, right,
    ])
    is Err(Source(ForeignInput)),
  )
  let selected = @resident.prepare_resident_source_occurrences(
    prepared,
    [right, left],
    source => (source.source_ref, source.source_contract_cid),
    source => source.fragment_contract_body,
    configuration.installed_contracts,
    configuration.values_body,
    AdoptedRows(configuration.query_receive.max_rows),
  ).unwrap()
  let request = @host.prepare_source_free_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    nonce,
  ).unwrap()
  let make_plan = (captures, scratch) => {
    @local.prepare_installed_managed_capture_plan(
      prepared,
      request,
      captures,
      [0L, 0L],
      scratch,
      configuration.installed_contracts,
      configuration.values_body,
      Some(left.fragment_contract_body),
      None,
      retained_output=false,
      provider_factory=_ => [],
    )
  }
  let bound = selected.map(input => {
    let (task, source, requirement) = input
    let profile : @duckdb_host.ClientInstalledDuckDBProfile = {
      database_schema: source.database_schema,
      table: source.table,
      query_contract_body: source.query_contract_body,
      evidence_contract_body: source.evidence_contract_body,
    }
    let choice = @duckdb_host.prepare_client_resident_duckdb_acquisition(
      requirement,
      profile,
      receive=configuration.query_receive,
    ).unwrap()
    assert_eq(
      @duckdb_host.configured_capture_owner(choice) is @duckdb_host.Broad(_),
      use_broad && source.source_ref == left.source_ref,
    )
    let quote = @duckdb_host.configured_capture_capacity(choice).unwrap()
    let capacity = @local.installed_selected_query_capture_capacity(
      requirement,
      quote.retained_bytes,
      quote.execution_bytes,
      choice.query_placement().unwrap(),
    ).unwrap()
    let physical = @resident.prepare_resident_catalog_query(
      task, source, requirement, capacity, choice,
    ).unwrap()
    (capacity, physical)
  })
  let capacities = bound.map(item => item.0)
  let catalog_sources = bound.map(item => item.1)
  let short = make_plan(capacities, [left.memory_bytes, right.memory_bytes - 1L]).unwrap()
  assert_true(
    @resident.prepare_resident_source_inputs(
      prepared,
      configuration,
      [right, left],
      plan=short,
      catalog_sources~,
    )
    is Err(Capacity(ExecutionLimit)),
  )
  assert_true(
    make_plan([capacities[0], capacities[0]], [
      left.memory_bytes,
      right.memory_bytes,
    ])
    is Err(ForeignOriginal),
  )
  let plan = make_plan(capacities, [left.memory_bytes, right.memory_bytes]).unwrap()
  let single_capture = (source : @resident.ResidentSourceConfiguration) => {
    ..source,
    ledger: { ..source.ledger, attempts: 1, holdings: 1, },
  }
  let inputs = @resident.prepare_resident_source_inputs(
    prepared,
    configuration,
    [single_capture(right), single_capture(left)],
    plan~,
    catalog_sources~,
  ).unwrap()
  resident_compute_database(
    library,
    left_path,
    records="(-1, 999), (1, 11), (2, 22)",
  )
  resident_compute_database(
    library,
    right_path,
    records="(1, 111), (2, 222), (3, 333)",
  )
  let checked_sources = []
  let mut compute_started = false
  let (denied, denied_cleanup) = @resident.open_resident_source_compute(
    prepared,
    configuration,
    nonce + "-denied",
    observe=event => {
      if event is ConsumerEntered(_) {
        compute_started = true
      }
      true
    },
    inputs~,
    authorize_source=source => {
      checked_sources.push(source)
      source == left.source_ref
    },
  ).unwrap_err()
  assert_true(denied is ObservationUnrecorded(AcquisitionEntered))
  check_resident_distinct_authorization(
    checked_sources,
    left.source_ref,
    right.source_ref,
    use_broad,
  )
  assert_false(compute_started)
  assert_true(
    @output.retry_native_remote_standard_input_failure_cleanup(denied_cleanup),
  )
  let authorization_checks = []
  let authorize = source => {
    authorization_checks.push(source)
    true
  }
  let owner = if pending {
    @resident.open_resident_source_compute(
      prepared,
      configuration,
      nonce,
      inputs~,
      authorize_source=authorize,
      pending_acquisitions=true,
    ).unwrap()
  } else {
    resident_compute_open(
      prepared,
      configuration,
      nonce,
      inputs~,
      authorize_source=authorize,
    )
  }
  let graph = @host.prepared_client_graph(prepared)
  let tasks = []
  let duckdb_tasks = []
  let record = (completed : @duckdb_native.NativeStandardStrategyTaskCompletion) => {
    if completed.usage is Some(usage) {
      duckdb_tasks.push(
        (completed.task, usage.measurement_scope, usage.measurement_bytes),
      )
    }
    tasks.push(completed.task)
  }
  if pending {
    let (later, _, _) = selected[1]
    let wrong = owner.prepare_acquisition(later)
    assert_true(wrong is Err(Unavailable))
    assert_eq(authorization_checks, [])
    assert_eq(owner.usage().attempts, 0)
  } else {
    assert_eq(owner.usage().attempts, 2)
  }
  let run = owner.execution_graph()
  let waits : Array[(Int32, Int32?, Int32)] = []
  let resumes : Array[(Int32, Int32?, Int32)] = []
  let receipts : Array[
    (@resources.LedgerUsage, @resources.LedgerUsage, @resources.LedgerUsage),
  ] = []
  let scope = @local.open_local_cooperative_task_scope(
    run,
    () => true,
    index => {
      if index < @strategy.captured_compute_first_task(run) {
        let task = match owner.prepare_acquisition(index) {
          Ok(value) => value
          Err(_) => return Err(Fenced)
        }
        let before = owner.usage()
        let acquired = task.acquire_cooperative()
        let captured = owner.usage()
        waits.push(
          (index, @strategy.next_captured_task(run), owner.usage().attempts),
        )
        @async.pause()
        receipts.push((before, captured, owner.usage()))
        resumes.push(
          (index, @strategy.next_captured_task(run), owner.usage().attempts),
        )
        owner.complete_acquisition(index, acquired).map_err(_ => @local.Fenced)
      } else {
        guard @strategy.graph_task_original_index(
            @strategy.captured_dag_graph(run),
            index,
          )
          is Some(task) else {
          return Err(@local.UnsupportedGraph)
        }
        owner.execute_task(task).map(record).map_err(_ => @local.Fenced)
      }
    },
    () => (),
    () => owner.close(),
  )
  let authorize_task : async (Int32) -> Result[Unit, Unit] noraise = _ => Ok(())
  @local.drive_scheduled_local_task_execution(
    scope,
    1024,
    authorize_task,
    () => 0.0,
    () => true,
  ).unwrap()
  |> ignore
  if pending {
    assert_eq(waits, [(0, Some(0), 1), (1, Some(1), 2)])
    assert_eq(resumes, waits)
    assert_eq(receipts.length(), 2)
    for (before, captured, resumed) in receipts {
      assert_eq(
        captured.reserved_execution_bytes - before.reserved_execution_bytes,
        0L,
      )
      assert_eq(captured.live_reservations, before.live_reservations)
      assert_true(captured.held_bytes > before.held_bytes)
      assert_eq(captured.attempts, before.attempts + 1)
      assert_eq(resumed, captured)
    }
  } else {
    assert_eq(waits, [])
    assert_eq(resumes, [])
  }
  if pending {
    // The cooperative receipt reader rechecks current authority at each
    // physical boundary. A resumed slot keeps the same Source throughout.
    let first_right = authorization_checks.search(right.source_ref).unwrap()
    assert_true(first_right > 0)
    assert_true(
      authorization_checks[:first_right]
      .iter()
      .all(source => source == left.source_ref),
    )
    assert_true(
      authorization_checks[first_right:]
      .iter()
      .all(source => source == right.source_ref),
    )
  } else {
    check_resident_distinct_authorization(
      authorization_checks,
      left.source_ref,
      right.source_ref,
      use_broad,
    )
  }
  assert_eq(tasks, [2, 3])
  // Both branches use the registered compute engine. Keep the filtered
  // branch's exact measurement alongside the fixed JOIN with stable SORT.
  assert_true(
    duckdb_tasks is [(2, InputOutputValues, bytes), (3, InputOutputValues, 12)] &&
    bytes > 0,
  )
  assert_eq(@strategy.graph_result_count(graph), 2)
  let outputs = []
  for index = 1; index >= 0; index = index - 1 {
    let name = @strategy.graph_result_name(graph, index).unwrap()
    let result = owner
      .prepare_result_export(resident_compute_limits(), result=index)
      .unwrap()
    let body = StringBuilder()
    while result.next().unwrap() is Some(chunk) {
      body.write_string(chunk)
    }
    body.write_string(result.finish().unwrap())
    outputs.push(
      (
        name,
        body.to_string(),
        result.logical_relation_cid().unwrap(),
        result.result_schema_cid().unwrap(),
      ),
    )
    result.cancel()
  }
  assert_eq(outputs, [
    (
      "left", "[{\"amount\":11,\"id\":1},{\"amount\":22,\"id\":2}]", "sha256:e9144ba1f954a0fdd13cea638c1ee1de194a7676ea77e2352cda65710e6ab15a",
      "sha256:bfa97ad45a64359561649b04e9e23326736ce2c4eefa22d6ac95dc112984093c",
    ),
    (
      "joined", "[{\"id\":2,\"left_amount\":22,\"right_amount\":222},{\"id\":1,\"left_amount\":11,\"right_amount\":111}]",
      "sha256:1f3d4880bad407b9d2a11bb0308b6a2be4a72b4ad3336aff141e0d586007d994",
      "sha256:4623c0ceeee80fad272af37f10064cd4d8203a7961c42ab357ee2d547574bf3c",
    ),
  ])
  let parent_control = Ref(None)
  assert_true(
    owner.install_execution_recorder(run => {
      let ledger = @strategy.captured_dag_ledger(run)
      parent_control.val = Some(
        (ledger, @resources.reserve_capacity(ledger, 0L, 32L).unwrap()),
      )
      true
    }),
  )
  let (ledger, parent) = parent_control.val.unwrap()
  let reader = owner.prepare_result_export(resident_compute_limits()).unwrap()
  let attempts = owner.usage().attempts
  assert_false(owner.close())
  assert_true(@resources.capacity_reservation_open(parent))
  let pending_usage = owner.usage()
  assert_false(owner.close())
  assert_eq(owner.usage(), pending_usage)
  assert_eq(pending_usage.attempts, attempts)
  reader.cancel()
  assert_true(owner.close())
  assert_eq(owner.usage().held_bytes, 0L)
  assert_eq(owner.usage().live_reservations, 1)
  assert_eq(owner.usage().reserved_execution_bytes, 32L)
  assert_true(@resources.capacity_reservation_open(parent))
  @resources.settle_capacity(ledger, parent).unwrap()
  assert_true(!@resources.ledger_usage_has_pending_resources(owner.usage()))
  resident_compute_reclaim(root, left_name)
  resident_compute_reclaim(root, right_name)
}

///|
fn check_resident_distinct_authorization(
  checks : Array[String],
  left : String,
  right : String,
  broad : Bool,
) -> Unit raise {
  if broad {
    assert_true(checks.length() > 2)
    assert_true(
      checks[:checks.length() - 1].iter().all(source => source == left),
    )
    assert_eq(checks.last(), Some(right))
  } else {
    assert_eq(checks, [left, right])
  }
}

///|
async test "resident joins distinct DuckDB Sources and exports both Named Results in reverse order" {
  check_resident_distinct_sources(false)
}

///|
async test "resident releases a Broad residual after reading the same Named Results" {
  check_resident_distinct_sources(true)
}

///|
async test "resident acquires and resumes the selected original DuckDB slots" {
  check_resident_distinct_sources(false, pending=true)
  check_resident_distinct_sources(true, pending=true)
}
