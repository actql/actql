// Actual Native acquisition/capture/Compute boundaries; publication transport is separate.

///|
let resident_compute_query_contract : String =
  #|{"version":"actql-query-acquisition-contract/0.1","scope":"exclusive_finite_relation_scan_filter_select","dependencies":{"canonical_value_contract":{"path":"spec/contracts/actql-protocol-schemas.json","pointer":"/schemas/canonical_value_contract","cid":"sha256:0d5ed4927156362554b6ac4fe442158f28063afad953c27755c0f5b5e4c3c7c1"},"consumer_capacity":{"path":"spec/contracts/actql-consumer-capacity.json","pointer":"","cid":"sha256:7d59718b965451d8a19ccf7095b92777ba0cdd8c3bb71f437ab387801fe7271f"}},"schemas":{"requirement":{"type":"object","additionalProperties":false,"required":["version","owner","source_ref","source_contract_cid","input_contract_cid","output_contract_cid","request","parameter_values_cid","filter","select","source_validation","source_order_cid","logical_guards"],"properties":{"version":{"const":"actql-query-acquisition/0.1"},"owner":{"type":"object","additionalProperties":false,"required":["program_source_cid","stage","input"],"properties":{"program_source_cid":{"type":"string","pattern":"^sha256:[0-9a-f]{64}$"},"stage":{"type":"string","minLength":1},"input":{"type":"string","minLength":1},"run_definition_cid":{"type":"string","pattern":"^sha256:[0-9a-f]{64}$"}}},"source_ref":{"type":"string","minLength":1},"source_contract_cid":{"type":"string","pattern":"^sha256:[0-9a-f]{64}$"},"input_contract_cid":{"type":"string","pattern":"^sha256:[0-9a-f]{64}$"},"output_contract_cid":{"type":"string","pattern":"^sha256:[0-9a-f]{64}$"},"request":{"type":"object"},"parameter_values_cid":{"type":"string","pattern":"^sha256:[0-9a-f]{64}$"},"filter":{"type":"object","additionalProperties":false,"required":["occurrence","expression_cid"],"properties":{"occurrence":{"type":"string","pattern":"^/steps/(0|[1-9][0-9]*)/(filter|select)$"},"expression_cid":{"type":"string","pattern":"^sha256:[0-9a-f]{64}$"}}},"select":{"type":"object","additionalProperties":false,"required":["occurrence","fields"],"properties":{"occurrence":{"type":"string","pattern":"^/steps/(0|[1-9][0-9]*)/(filter|select)$"},"fields":{"type":"array","minItems":1,"items":{"type":"object","additionalProperties":false,"required":["input","output"],"properties":{"input":{"type":"string","minLength":1},"output":{"type":"string","minLength":1}}}}}},"source_validation":{"type":"object","additionalProperties":false,"required":["scope","fields"],"properties":{"scope":{"const":"selected_scan"},"fields":{"type":"array","items":{"type":"string","minLength":1},"uniqueItems":true}}},"source_order_cid":{"anyOf":[{"type":"string","pattern":"^sha256:[0-9a-f]{64}$"},{"type":"null"}]},"logical_guards":{"type":"object","additionalProperties":false,"required":["max_rows","max_value_bytes"],"properties":{"max_rows":{"type":"integer","minimum":0,"maximum":9007199254740991},"max_value_bytes":{"type":"integer","minimum":0,"maximum":9007199254740991}}}},"$schema":"https://json-schema.org/draft/2020-12/schema"},"completed_observation":{"type":"object","additionalProperties":false,"required":["version","requirement_cid","owner","source_ref","source_contract_cid","parameter_values_cid","resolved_request_cid","snapshot","actual_access","coverage","output","retention"],"properties":{"version":{"const":"actql-query-observation/0.1"},"requirement_cid":{"type":"string","pattern":"^sha256:[0-9a-f]{64}$"},"owner":{"type":"object","additionalProperties":false,"required":["program_source_cid","stage","input"],"properties":{"program_source_cid":{"type":"string","pattern":"^sha256:[0-9a-f]{64}$"},"stage":{"type":"string","minLength":1},"input":{"type":"string","minLength":1},"run_definition_cid":{"type":"string","pattern":"^sha256:[0-9a-f]{64}$"}}},"source_ref":{"type":"string","minLength":1},"source_contract_cid":{"type":"string","pattern":"^sha256:[0-9a-f]{64}$"},"parameter_values_cid":{"type":"string","pattern":"^sha256:[0-9a-f]{64}$"},"resolved_request_cid":{"type":"string","pattern":"^sha256:[0-9a-f]{64}$"},"snapshot":{"anyOf":[{"type":"object","additionalProperties":false,"required":["contract_cid","token_cid"],"properties":{"contract_cid":{"type":"string","pattern":"^sha256:[0-9a-f]{64}$"},"token_cid":{"type":"string","pattern":"^sha256:[0-9a-f]{64}$"}}},{"type":"null"}]},"actual_access":{"type":"object","additionalProperties":false,"required":["scope_cid","provider_scope_cid","received_rows","received_fields","received_bytes"],"properties":{"scope_cid":{"type":"string","pattern":"^sha256:[0-9a-f]{64}$"},"provider_scope_cid":{"anyOf":[{"type":"string","pattern":"^sha256:[0-9a-f]{64}$"},{"type":"null"}]},"received_rows":{"type":"integer","minimum":0,"maximum":9007199254740991},"received_fields":{"type":"array","items":{"type":"string","minLength":1},"uniqueItems":true},"received_bytes":{"type":"integer","minimum":0,"maximum":9007199254740991}}},"coverage":{"type":"object","additionalProperties":false,"required":["scope_cid","complete","source_validation_evidence_cid","filter_evidence_cid","select_evidence_cid"],"properties":{"scope_cid":{"type":"string","pattern":"^sha256:[0-9a-f]{64}$"},"complete":{"const":true},"source_validation_evidence_cid":{"type":"string","pattern":"^sha256:[0-9a-f]{64}$"},"filter_evidence_cid":{"type":"string","pattern":"^sha256:[0-9a-f]{64}$"},"select_evidence_cid":{"type":"string","pattern":"^sha256:[0-9a-f]{64}$"}}},"output":{"type":"object","additionalProperties":false,"required":["contract_cid","rows_cid","row_count"],"properties":{"contract_cid":{"type":"string","pattern":"^sha256:[0-9a-f]{64}$"},"rows_cid":{"type":"string","pattern":"^sha256:[0-9a-f]{64}$"},"row_count":{"type":"integer","minimum":0,"maximum":9007199254740991}}},"retention":{"const":"process"}},"$schema":"https://json-schema.org/draft/2020-12/schema"}},"semantics":{"owner":"program_source_cid_is_authority_bearing_program_definition_cid_not_program_semantics_or_source_text_hash","query_time_owner":"declared_query_time_dependency_requires_original_admitted_run_definition_cid_in_requirement_and_completed_observation_owner_with_same_nominal_context_and_saved_run_no_resample_no_grant","derivation":"checked_exclusive_scan_filter_select_without_backend_cost_or_placement","capture":"completed_select_output_before_any_consumer","identity":"sha256_of_canonical_json_utf8_entire_body_no_self_cid","request_values":"bound_wire_values_no_reinterpretation_of_business_param_or_literal","parameter_identity":"existing_typed_parameter_values_projection_of_used_request_and_query_names","source_validation":"admit_all_received_rows_and_fields_before_any_local_filter_or_projection","demand":"existing_checked_expression_demand_without_eager_undemanded_evaluation","native":"verify_exact_checked_operation_and_admit_returned_rows_without_requiring_unreceived_rows","logical_guards":"max_rows_on_capture_output_max_value_bytes_on_admitted_records_and_demanded_roots","physical_budget":"actual_received_bytes_rows_and_retention_independent_of_logical_output","failure":"atomic_no_success_capture_or_consumer_on_failure_or_cancellation","evidence":"verify_actual_execution_evidence_not_candidate_coverage_proposals_or_self_cid_only","snapshot":"source_specific_no_universal_snapshot_token_or_isolation_requirement","retention":"same_process_immutable_completed_observation_not_durable_run_or_recovery","invocation":"existing_invocation_rules_retain_actual_observation_identity_not_result_identity_only"}}

///|
let resident_compute_query_evidence_contract : String =
  #|{"version":"actql-query-process-evidence-contract/0.1","dependencies":{"query_acquisition":{"path":"spec/contracts/actql-query-acquisition.json","pointer":"","cid":"sha256:6eadfe22a64f7ef2f6bf0e761584796c20cce9f6821f6c405dfd8174d4e5567b"}},"schemas":{"record":{"$schema":"https://json-schema.org/draft/2020-12/schema","type":"object","additionalProperties":false,"required":["version","issuer","attempt","requirement_cid","role","snapshot","scan_scope_cid","actual_access","output"],"properties":{"version":{"const":"actql-query-process-evidence/0.1"},"issuer":{"type":"string","minLength":1},"attempt":{"type":"string","minLength":1},"requirement_cid":{"type":"string","pattern":"^sha256:[0-9a-f]{64}$"},"role":{"enum":["source_validation","filter","select"]},"snapshot":{"anyOf":[{"type":"object","additionalProperties":false,"required":["contract_cid","token_cid"],"properties":{"contract_cid":{"type":"string","pattern":"^sha256:[0-9a-f]{64}$"},"token_cid":{"type":"string","pattern":"^sha256:[0-9a-f]{64}$"}}},{"type":"null"}]},"scan_scope_cid":{"type":"string","pattern":"^sha256:[0-9a-f]{64}$"},"actual_access":{"type":"object","additionalProperties":false,"required":["scope_cid","provider_scope_cid","received_rows","received_fields","received_bytes"],"properties":{"scope_cid":{"type":"string","pattern":"^sha256:[0-9a-f]{64}$"},"provider_scope_cid":{"anyOf":[{"type":"string","pattern":"^sha256:[0-9a-f]{64}$"},{"type":"null"}]},"received_rows":{"type":"integer","minimum":0,"maximum":9007199254740991},"received_fields":{"type":"array","items":{"type":"string","minLength":1},"uniqueItems":true},"received_bytes":{"type":"integer","minimum":0,"maximum":9007199254740991}}},"output":{"type":"object","additionalProperties":false,"required":["contract_cid","rows_cid","row_count"],"properties":{"contract_cid":{"type":"string","pattern":"^sha256:[0-9a-f]{64}$"},"rows_cid":{"type":"string","pattern":"^sha256:[0-9a-f]{64}$"},"row_count":{"type":"integer","minimum":0,"maximum":9007199254740991}}}}}},"semantics":{"preimage":"entire_record_canonical_json_utf8_sha256_no_self_cid","authority":"authorized_host_private_issuer_and_live_opaque_success_handle_not_wire_or_cid_alone","issuance":"after_received_rows_validation_verified_filter_select_limits_and_immutable_output_retention","attempt":"host_allocated_unique_within_unique_process_issuer_never_reused_or_caller_selected","binding":"exact_requirement_attempt_snapshot_scan_scope_actual_access_and_retained_output_for_all_three_roles","native":"authorized_source_execution_matches_checked_query_and_admits_all_received_rows_and_fields","source_order":"null_only_in_this_profile_relative_order_is_not_total_order_evidence","lifetime":"same_process_no_deserialization_rehydration_or_durable_capture","host_adapter":"host_authorized_execution_with_owned_consistent_read_view_and_received_value_admission_not_driver_location_or_sql_success","read_view":"private_task_session_transaction_binding_not_snapshot_token_no_cross_attempt_or_read_view_substitution","access_accounting":"engine_internal_scan_host_row_receipt_and_retention_are_distinct_auxiliary_row_receipts_are_not_hidden_or_double_counted","receipt_scope":"one_logical_received_sequence_for_broad_or_native_execution","scan_failure":"invalid_received_values_fail_even_if_a_later_local_operation_discards_them_unreceived_values_are_not_validated"}}

///|
let resident_compute_document : String =
  #|{"id":"source-compute","results":{"answer":{"from":{"result":"r","stage":"compute"}}},"stages":[{"id":"acquire","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"results":{"r":{"fields":["id"],"from":"captured"}},"steps":[{"as":"filtered","filter":"id > 0"},{"as":"captured","select":["id"]}]},{"id":"compute","inputs":{"x":{"result":{"result":"r","stage":"acquire"}}},"results":{"r":{"fields":["id"],"from":"out"}},"steps":[{"filter":"id > 2"},{"as":"out","select":["id"]}]}],"version":"actql/0.1"}

///|
fn resident_compute_prerequisites() -> (String, String)? {
  let library = @env.get_env_var("ACTQL_TEST_DUCKDB_LIBRARY")
  let root = @env.get_env_var("ACTQL_TEST_NATIVE_RETAINED_TASK_ROOT")
  match (library, root) {
    (Some(library), Some(root)) if library != "" && root != "" =>
      Some((library, root))
    _ => {
      if @env.get_env_var("ACTQL_REQUIRE_NATIVE_DUCKDB_TESTS") == Some("1") {
        abort(
          "resident Source Compute requires Native DuckDB and owned scratch",
        )
      }
      None
    }
  }
}

///|
fn resident_compute_prepared(
  document~ : String = resident_compute_document,
) -> @host.PreparedClientProgram {
  let environment = @host.admit_client_check_environment(
    resident_effect_source_environment,
    resident_effect_source_bundle_cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  @host.prepare_effect_free_client_program(
    document,
    Json,
    environment,
    None,
    @host.client_standard_program_preparation_limits(),
  ).unwrap()
}

///|
fn resident_compute_configuration(
  library : @duckdb.Library,
  path : String,
  import_rows~ : Int32 = 10,
) -> @resident.ResidentSourceComputeConfiguration {
  let values : @execution.ValueLimits = {
    max_nodes: 10000,
    max_text_bytes: 10000,
    max_depth: 100,
    max_work: 100000,
  }
  let query_receive = @resident.ResidentQueryReceiveLimits::from_source(
    100,
    { max_rows: 100, max_cells: 1000, max_nodes: 1000, max_text_bytes: 10000, },
    {
      max_bytes: 100000,
      max_nodes: 10000,
      max_rows: 100,
      max_text_bytes: 100000,
    },
    values,
  )
  {
    source: {
      source_ref: "connector://crm/main/r#v",
      source_contract_cid: "sha256:ffa240d28d8b7253cd0f9750544576ab92aac05eee6ee95626210b41978e5eb3",
      physical: @resident.native_resident_source_physical(library),
      retained_output_root: None,
      database_path: path,
      memory_bytes: 134217728L,
      database_schema: "main",
      table: "records",
      query_contract_body: resident_compute_query_contract,
      evidence_contract_body: resident_compute_query_evidence_contract,
      fragment_contract_body: resident_effect_source_fragment,
      ledger: {
        planning_work: 10000,
        attempts: 10,
        holdings: 10,
        transfer_bytes: 1000000L,
        retained_bytes: 1073741824L,
        execution_bytes: 1073741824L,
      },
    },
    query_receive,
    installed_contracts: resident_compute_installed_contracts(),
    values_body: resident_effect_source_values,
    dispatch: {
      input_entries: 100,
      input_name_bytes: 10000,
      candidate_work: 100,
      join_validation: { max_rows: 100, max_work: 1000, max_entries: 1000, },
      capacity: {
        contract_cid: "sha256:7d59718b965451d8a19ccf7095b92777ba0cdd8c3bb71f437ab387801fe7271f",
        max_rows: 100,
        max_value_bytes: 10000,
        common_fragment: None,
      },
      local_execution: {
        rows: {
          max_rows: 100,
          metadata_entries: 10000,
          retained_entries: 10000,
          operation_entries: 10000,
          input_values: values,
          output_values: values,
        },
        max_work: 100000,
        max_frames: 100,
      },
      guards: {
        max_work: 10000,
        max_bytes: 10000,
        max_nodes: 10000,
        max_depth: 100,
      },
      native_query: {
        max_entries: 100,
        max_sql_bytes: 10000,
        expressions: {
          max_nodes: 1000,
          max_work: 10000,
          max_depth: 100,
          max_literal_nodes: 1000,
          max_literal_text_bytes: 10000,
        },
      },
      native: {
        values: {
          max_work: 1000,
          max_bytes: 10000,
          max_nodes: 1000,
          max_depth: 20,
        },
        demand: {
          max_work: 1000,
          max_bytes: 10000,
          max_nodes: 1000,
          max_depth: 20,
        },
        physical: query_receive.physical,
        retention: query_receive.retention,
        metadata_work: 1000,
        completion_entries: 100,
        completion_name_bytes: 1000,
      },
      transport: query_receive.transport,
    },
    estimates: [
      {
        local_rates: [
          {
            work_slots: [0, 1, 2, 3, 4],
            fixed_ms: Some(1000L),
            per_row_ms: Some(0L),
            per_wire_byte_ms: Some(0L),
            per_pair_ms: Some(0L),
          },
        ],
        native_rates: [
          {
            work_slots: [0, 1, 2, 3, 4, 5, 6, 7],
            fixed_ms: Some(10L),
            per_row_ms: Some(0L),
            per_wire_byte_ms: Some(0L),
            per_pair_ms: Some(0L),
          },
        ],
        // The chosen envelope includes the engine and bounded decoding scratch.
        native_capacity: {
          transfer_bytes: 100000L,
          retained_bytes: 4000000L,
          execution_bytes: 268435456L,
        },
        output_rows_per_mille: Some(1000),
      },
    ],
    search: {
      max_offers: 6,
      max_strategies: 8,
      max_work: 10000,
      max_revisions: 4,
    },
    imports: {
      max_rows: import_rows,
      max_cells: 40,
      max_parameters: 8,
      max_sql_bytes: 10000,
      max_batch_rows: 2,
    },
    transfer_bytes: 100000L,
    execution_bytes: 134217728L,
    retained: None,
  }
}

///|
fn resident_query_source(
  configuration : @resident.ResidentSourceComputeConfiguration,
) -> @resident.ResidentQuerySource {
  { configuration: configuration.source, receive: configuration.query_receive, }
}

///|
fn resident_compute_database(
  library : @duckdb.Library,
  path : String,
  records~ : String = "(3, NULL), (1, 11), (2, 22)",
) -> Unit raise {
  let database = library
    .open_database(@duckdb.restricted_open_limits(134217728L), path~)
    .unwrap()
  for
    sql in [
      "CREATE TABLE records(id DOUBLE, amount DOUBLE)",
      "INSERT INTO records VALUES " + records,
    ] {
    let query = database.stream_query(sql, 1, 1L, 1, 256).unwrap()
    while query.next().unwrap() is Some(_) {

    }
    assert_true(query.close())
  }
  database.close()
}

///|
fn resident_compute_limits() -> @host.PublicationOutputExportLimits {
  let wire : @execution.RowWireLimits = {
    max_columns: 10,
    max_order_work: 100,
    max_bytes: 10000,
    max_nodes: 1000,
    max_depth: 20,
  }
  {
    max_result_fields: 10,
    max_result_mapping_work: 100,
    max_result_order_work: 100,
    max_result_workspace_entries: 100,
    max_rows: 100,
    values: {
      max_nodes: 1000,
      max_text_bytes: 10000,
      max_depth: 20,
      max_work: 10000,
    },
    payload_wire: wire,
    logical_wire: wire,
    schema: {
      max_fields: 10,
      max_bytes: 10000,
      max_nodes: 1000,
      max_depth: 20,
    },
    max_batch_bytes: 64,
  }
}

///|
fn resident_compute_reclaim(
  root : @filesystem.Root,
  name : String,
) -> Unit raise {
  let generation = root.inspect_generation(name).unwrap().unwrap()
  root.reclaim_generation(name, generation).unwrap()
  root.sync_directory().unwrap()
  assert_eq(root.inspect_generation(name).unwrap(), None)
}

///|
test "resident captured Source reaches its exact second Compute and Named Result once" {
  guard resident_compute_prerequisites() is Some((library_path, root_path)) else {
    return
  }
  let library = @duckdb.load_library(library_path).unwrap()
  let name = "source-compute-" + @env.now().to_string() + ".duckdb"
  let path = root_path + "/" + name
  let root = @filesystem.open_root(root_path).unwrap()
  resident_compute_database(library, path)
  let prepared = resident_compute_prepared()
  assert_eq(
    @strategy.graph_task_count(@host.prepared_client_graph(prepared)),
    2,
  )
  // The original prepared graph still exposes the remote held-input gap.
  assert_true(
    @host.prepare_client_task_input_binding(prepared, 1) is Err(UnsupportedTask),
  )
  let owner = resident_compute_open(
    prepared,
    resident_compute_configuration(library, path),
    name,
  )
  assert_true(owner.usage().held_bytes > 0L)
  assert_true(owner.usage().reserved_execution_bytes >= 134217728L)
  assert_true(owner.execute_task(0) is Err(Unavailable))
  // Remove only this fixture's physical pathname after capture. The consumer
  // must use the captured producer, not reopen the configured Source file.
  resident_compute_reclaim(root, name)
  let completion = resident_compute_execute(owner)
  assert_eq(completion.task, 1)
  assert_eq(owner.usage().attempts, 2)
  assert_true(owner.execute_task(1) is Err(Unavailable))
  let output = owner.prepare_result_export(resident_compute_limits()).unwrap()
  let body = StringBuilder()
  while output.next().unwrap() is Some(chunk) {
    body.write_string(chunk)
  }
  body.write_string(output.finish().unwrap())
  assert_eq(body.to_string(), "[{\"id\":3}]")
  assert_eq(output.result_fields().unwrap(), ["id"])
  assert_eq(output.row_count().unwrap(), 1)
  // Canonical schema maps sort keys; the declared numeric field is non-null.
  assert_eq(
    output.result_schema_wire().unwrap(),
    "{\"id\":{\"nullable\":false,\"type\":\"number\"}}",
  )
  output.cancel()
  assert_true(owner.close())
  assert_true(owner.close())
  assert_eq(owner.usage().held_bytes, 0L)
  assert_eq(owner.usage().reserved_execution_bytes, 0L)
  assert_eq(owner.usage().attempts, 2)
}

///|
test "resident executes two proper multi-operation Result intervals with Local fallback" {
  guard resident_compute_prerequisites() is Some((library_path, root_path)) else {
    return
  }
  let document =
    #|{"id":"resident-result-intervals","version":"actql/0.1","stages":[
    #|{"id":"acquire","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"steps":[{"filter":"id > 0"},{"select":["id"],"as":"captured"}],"results":{"r":{"from":"captured","fields":["id"]}}},
    #|{"id":"compute","inputs":{"x":{"result":{"stage":"acquire","result":"r"}}},"steps":[{"filter":"id > 1"},{"select":["id"],"as":"middle"},{"filter":"id < 3"},{"select":["id"],"as":"final"}],"results":{"middle":{"from":"middle","fields":["id"]},"final":{"from":"final","fields":["id"]}}}
    #|],"results":{"a_middle":{"from":{"stage":"compute","result":"middle"}},"b_final":{"from":{"stage":"compute","result":"final"}}}}
  let prepared = resident_compute_prepared(document~)
  let graph = @host.prepared_client_graph(prepared)
  assert_eq(@strategy.graph_task_count(graph), 3)
  for (task, start, end) in [(1, 0, 2), (2, 2, 4)] {
    let interval = @strategy.graph_task_interval(graph, task).unwrap()
    assert_eq((interval.unit, interval.first, interval.end), (1, start, end))
    let origin = @strategy.graph_task_input_origin_at(graph, task, 0)
    assert_eq(origin, Some(@execution.OperationOperand(start, 0)))
  }
  let library = @duckdb.load_library(library_path).unwrap()
  let name = "source-result-intervals-" + @env.now().to_string() + ".duckdb"
  let path = root_path + "/" + name
  let root = @filesystem.open_root(root_path).unwrap()
  resident_compute_database(library, path)
  let configuration = resident_compute_configuration(library, path)
  let configuration = {
    ..configuration,
    search: { ..configuration.search, max_offers: 4, max_revisions: 2, },
  }
  let owner = resident_compute_open(prepared, configuration, name)
  assert_eq(owner.usage().attempts, 1)
  resident_compute_reclaim(root, name)
  for task in 1..<3 {
    let completion = resident_compute_execute(owner, task~)
    assert_eq(completion.task, task)
    assert_true(
      completion.usage is Some({ measurement_scope: ProviderWork, .. }),
    )
  }
  for
    (result, expected) in [(0, "[{\"id\":2},{\"id\":3}]"), (1, "[{\"id\":2}]")] {
    let output = owner
      .prepare_result_export(resident_compute_limits(), result~)
      .unwrap()
    let body = StringBuilder()
    while output.next().unwrap() is Some(chunk) {
      body.write_string(chunk)
    }
    body.write_string(output.finish().unwrap())
    assert_eq(body.to_string(), expected)
    output.cancel()
  }
  assert_eq(owner.usage().attempts, 3)
  assert_true(owner.close())
  assert_eq(owner.usage().held_bytes, 0L)
  assert_eq(owner.usage().reserved_execution_bytes, 0L)
}

///|
let resident_source_join_document : String =
  #|{"version":"actql/0.1","id":"resident-source-occurrences","results":{"answer":{"from":{"stage":"join_sources","result":"rows"}},"before_join":{"from":{"stage":"left","result":"rows"}}},"stages":[{"id":"left","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"results":{"rows":{"fields":["id"],"from":"captured"}},"steps":[{"filter":"id > 0","as":"filtered"},{"select":["id"],"as":"captured"}]},{"id":"right","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"results":{"rows":{"fields":["id"],"from":"captured"}},"steps":[{"filter":"id > 1","as":"filtered"},{"select":["id"],"as":"captured"}]},{"id":"join_sources","inputs":{"left_rows":{"result":{"stage":"left","result":"rows"}},"right_rows":{"result":{"stage":"right","result":"rows"}}},"results":{"rows":{"fields":["id"],"from":"ordered"}},"steps":[{"from":"left_rows","join":{"kind":"inner","max_output_rows":10,"on":[{"left":"id","right":"id"}],"select":{"id":"left.id"},"with":"right_rows"}},{"as":"ordered","sort":[{"id":"asc"}]}]}]}

///|
test "resident joins two checked captures of one installed Source" {
  guard resident_compute_prerequisites() is Some((library_path, root_path)) else {
    return
  }
  let library = @duckdb.load_library(library_path).unwrap()
  let name = "source-occurrences-" + @env.now().to_string() + ".duckdb"
  let path = root_path + "/" + name
  let root = @filesystem.open_root(root_path).unwrap()
  resident_compute_database(library, path)
  let prepared = resident_compute_prepared(
    document=resident_source_join_document,
  )
  let graph = @host.prepared_client_graph(prepared)
  assert_eq(@strategy.graph_captured_prefix(graph), 2)
  let configuration = resident_compute_configuration(library, path)
  let foreign_limits = {
    ..configuration.source,
    ledger: { ..configuration.source.ledger, attempts: 1, },
  }
  assert_true(
    @resident.prepare_resident_source_inputs(prepared, configuration, [
      foreign_limits,
    ])
    is Err(Source(ForeignInput)),
  )
  let source = configuration.source
  let selected = @resident.prepare_resident_source_occurrences(
    prepared,
    [source],
    value => (value.source_ref, value.source_contract_cid),
    value => value.fragment_contract_body,
    configuration.installed_contracts,
    configuration.values_body,
    AdoptedRows(configuration.query_receive.max_rows),
  ).unwrap()
  let quotes = selected.map(input => {
    let requirement = input.2
    let setup = @duckdb_host.prepare_client_duckdb_acquisition(
      requirement,
      source.database_schema,
      source.table,
      source.query_contract_body,
      source.evidence_contract_body,
      receive=configuration.query_receive,
    ).unwrap()
    (requirement, @duckdb_host.configured_native_capacity(setup).unwrap())
  })
  let request = @host.prepare_source_free_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    name,
  ).unwrap()
  let plan = @local.prepare_installed_managed_capture_plan(
    prepared,
    request,
    quotes.map(quote => {
      let (requirement, capacity) = quote
      @local.installed_pending_query_capture_capacity(
        requirement,
        capacity.retained_bytes,
        capacity.execution_bytes,
      ).unwrap()
    }),
    [0L, 0L],
    [source.memory_bytes, source.memory_bytes],
    configuration.installed_contracts,
    configuration.values_body,
    Some(source.fragment_contract_body),
    None,
    retained_output=false,
    provider_factory=_ => [],
  ).unwrap()
  assert_true(
    @resident.prepare_resident_source_inputs(
      prepared,
      configuration,
      [foreign_limits],
      plan~,
    )
    is Err(Capacity(AttemptLimit)),
  )
  let retained_bytes = quotes.map(quote => quote.1.retained_bytes)
  let left_bytes = retained_bytes[0]
  let right_bytes = retained_bytes[1]
  assert_true(left_bytes > 0L && right_bytes > 0L)
  let retention_limits = {
    ..source,
    ledger: {
      ..source.ledger,
      retained_bytes: Int64::max(left_bytes, right_bytes),
    },
  }
  assert_true(
    @resident.prepare_resident_source_inputs(
      prepared,
      configuration,
      [retention_limits],
      plan~,
    )
    is Err(Capacity(RetentionLimit)),
  )
  let inputs = @resident.prepare_resident_source_inputs(
    prepared,
    configuration,
    [configuration.source],
  ).unwrap()
  let denied_at = Ref(0)
  let (denied, pending) = @resident.open_resident_source_compute(
    prepared,
    configuration,
    name + "-denied",
    inputs~,
    authorize_source=_ => {
      denied_at.val += 1
      denied_at.val == 1
    },
  ).unwrap_err()
  assert_true(denied is ObservationUnrecorded(AcquisitionEntered))
  assert_eq(denied_at.val, 2)
  assert_true(
    @output.retry_native_remote_standard_input_failure_cleanup(pending),
  )
  assert_true(
    @output.retry_native_remote_standard_input_failure_cleanup(pending),
  )
  let entries = []
  let owner = resident_compute_open(prepared, configuration, name, inputs~, authorize_source=source => {
    entries.push(source)
    true
  })
  assert_eq(entries, [
    configuration.source.source_ref,
    configuration.source.source_ref,
  ])
  assert_eq(owner.usage().attempts, 2)
  let authority = "sha256:" + "a".repeat(64)
  let at = "2026-10-05T00:00:01.000Z"
  let limits = resident_compute_limits()
  let first = owner
    .source_publication_observation(authority, at, limits, task=0)
    .unwrap()
  let second = owner
    .source_publication_observation(authority, at, limits, task=1)
    .unwrap()
  let first = @resident.resident_source_publication_observation_values(first)
  let second = @resident.resident_source_publication_observation_values(second)
  assert_eq(first.2, second.2)
  assert_not_eq(
    @publication.run_evidence_value_identity(first.1),
    @publication.run_evidence_value_identity(second.1),
  )
  assert_true(
    owner.source_publication_observation(authority, at, limits)
    is Err(Unavailable),
  )
  assert_true(
    owner.source_publication_observation(authority, at, limits, task=2)
    is Err(Unavailable),
  )
  resident_compute_reclaim(root, name)
  for task in 2..<@strategy.graph_task_count(graph) {
    assert_eq(resident_compute_execute(owner, task~).task, task)
  }
  let output = owner.prepare_result_export(resident_compute_limits()).unwrap()
  let body = StringBuilder()
  while output.next().unwrap() is Some(chunk) {
    body.write_string(chunk)
  }
  body.write_string(output.finish().unwrap())
  assert_eq(body.to_string(), "[{\"id\":2},{\"id\":3}]")
  output.cancel()
  let earlier = owner
    .prepare_result_export(resident_compute_limits(), result=1)
    .unwrap()
  let earlier_body = StringBuilder()
  while earlier.next().unwrap() is Some(chunk) {
    earlier_body.write_string(chunk)
  }
  earlier_body.write_string(earlier.finish().unwrap())
  assert_eq(earlier_body.to_string(), "[{\"id\":1},{\"id\":2},{\"id\":3}]")
  earlier.cancel()
  let (_, compiled, definition, _) = retained_compute_run(prepared)
  let authority = retained_compute_cid("a")
  let began = "2026-10-10T00:00:01.000Z"
  let ended = "2026-10-10T00:00:02.000Z"
  let limits = resident_compute_limits()
  let small_result = { ..limits, schema: { ..limits.schema, max_bytes: 1, }, }
  assert_true(owner.prepare_result_export(small_result) is Err(_))
  let originals = owner
    .source_publication_observations(authority, ended, small_result)
    .unwrap()
  assert_eq(originals.length(), 2)
  let retained_source_metadata = owner
    .retain_source_publication_metadata(originals, 1000000, 100000)
    .unwrap()
  let issue = selected => {
    @resident.issue_resident_source_publication_invocation(
      compiled,
      definition,
      selected,
      authority,
      began,
      ended,
      1000000,
      100000,
      100,
      retained_source_metadata~,
    )
  }
  let admitted = match issue(originals) {
    Ok(value) => value
    Err(reason) =>
      fail("checked Source publication: " + @debug.to_string(reason))
  }
  assert_eq(admitted.0.length(), 2)
  assert_eq(admitted.1.length(), 2)
  assert_true(admitted.1[0] != admitted.1[1])
  assert_true(
    issue([originals[1], originals[0]])
    is Err(@publication.RunEvidenceReferenceMismatch("source_task")),
  )
  assert_true(issue([originals[0]]) is Err(_))
  assert_eq(entries.length(), 2)
  // Two Source acquisitions and the one resident DuckDB task.
  assert_eq(owner.usage().attempts, 3)
  assert_true(owner.close())
  assert_eq(owner.usage().held_bytes, 0L)
  assert_eq(owner.usage().reserved_execution_bytes, 0L)
}

///|
test "resident shares one checked capture across two receiving ports" {
  guard resident_compute_prerequisites() is Some((library_path, root_path)) else {
    return
  }
  let library = @duckdb.load_library(library_path).unwrap()
  let name = "source-self-join-" + @env.now().to_string() + ".duckdb"
  let path = root_path + "/" + name
  let root = @filesystem.open_root(root_path).unwrap()
  resident_compute_database(library, path)
  let document =
    #|{"version":"actql/0.1","id":"resident-source-self-join","results":{"answer":{"from":{"stage":"joined","result":"rows"}}},"stages":[{"id":"acquire","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"results":{"rows":{"fields":["id"],"from":"captured"}},"steps":[{"filter":"id > 0","as":"filtered"},{"select":["id"],"as":"captured"}]},{"id":"joined","inputs":{"left_rows":{"result":{"stage":"acquire","result":"rows"}},"right_rows":{"result":{"stage":"acquire","result":"rows"}}},"results":{"rows":{"fields":["id"],"from":"ordered"}},"steps":[{"from":"left_rows","join":{"kind":"inner","max_output_rows":10,"on":[{"left":"id","right":"id"}],"select":{"id":"left.id"},"with":"right_rows"}},{"as":"ordered","sort":[{"id":"asc"}]}]}]}
  let prepared = resident_compute_prepared(document~)
  let graph = @host.prepared_client_graph(prepared)
  assert_eq(@strategy.graph_captured_prefix(graph), 1)
  let owner = resident_compute_open(
    prepared,
    resident_compute_configuration(library, path),
    name,
  )
  assert_eq(owner.usage().attempts, 1)
  resident_compute_reclaim(root, name)
  for task in 1..<@strategy.graph_task_count(graph) {
    assert_eq(owner.execute_task(task).unwrap().task, task)
  }
  let output = owner.prepare_result_export(resident_compute_limits()).unwrap()
  let body = StringBuilder()
  while output.next().unwrap() is Some(chunk) {
    body.write_string(chunk)
  }
  body.write_string(output.finish().unwrap())
  assert_eq(body.to_string(), "[{\"id\":1},{\"id\":2},{\"id\":3}]")
  output.cancel()
  assert_true(owner.close())
  assert_eq(owner.usage().held_bytes, 0L)
  assert_eq(owner.usage().reserved_execution_bytes, 0L)
}

///|
test "resident executes successive joins over three checked Source captures" {
  guard resident_compute_prerequisites() is Some((library_path, root_path)) else {
    return
  }
  let library = @duckdb.load_library(library_path).unwrap()
  let name = "three-source-joins-" + @env.now().to_string() + ".duckdb"
  let path = root_path + "/" + name
  let root = @filesystem.open_root(root_path).unwrap()
  resident_compute_database(library, path)
  let document =
    #|{"version":"actql/0.1","id":"resident-three-source-joins",
    #|"results":{"answer":{"from":{"stage":"final_join","result":"rows"}}},
    #|"stages":[
    #|{"id":"first","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"results":{"rows":{"fields":["id"],"from":"captured"}},"steps":[{"filter":"id > 0","as":"filtered"},{"select":["id"],"as":"captured"}]},
    #|{"id":"second","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"results":{"rows":{"fields":["id"],"from":"captured"}},"steps":[{"filter":"id > 1","as":"filtered"},{"select":["id"],"as":"captured"}]},
    #|{"id":"third","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"results":{"rows":{"fields":["id"],"from":"captured"}},"steps":[{"filter":"id > 2","as":"filtered"},{"select":["id"],"as":"captured"}]},
    #|{"id":"first_join","inputs":{"left_rows":{"result":{"stage":"first","result":"rows"}},"right_rows":{"result":{"stage":"second","result":"rows"}}},"results":{"rows":{"fields":["id"],"from":"joined"}},"steps":[{"as":"joined","from":"left_rows","join":{"kind":"inner","max_output_rows":10,"on":[{"left":"id","right":"id"}],"select":{"id":"left.id"},"with":"right_rows"}}]},
    #|{"id":"final_join","inputs":{"left_rows":{"result":{"stage":"first_join","result":"rows"}},"right_rows":{"result":{"stage":"third","result":"rows"}}},"results":{"rows":{"fields":["id"],"from":"ordered"}},"steps":[{"from":"left_rows","join":{"kind":"inner","max_output_rows":10,"on":[{"left":"id","right":"id"}],"select":{"id":"left.id"},"with":"right_rows"}},{"as":"ordered","sort":[{"id":"asc"}]}]}]}
  let prepared = resident_compute_prepared(document~)
  let graph = @host.prepared_client_graph(prepared)
  let acquired = @strategy.graph_captured_prefix(graph)
  assert_eq(acquired, 3)
  let tasks = @strategy.graph_task_count(graph)
  let configuration = resident_compute_configuration(library, path)
  // One Local and one DuckDB offer for each checked Compute task.
  let configuration = {
    ..configuration,
    search: { ..configuration.search, max_offers: 2 * (tasks - acquired), },
  }
  let authorized = []
  let owner = resident_compute_open(prepared, configuration, name, authorize_source=source => {
    authorized.push(source)
    source == configuration.source.source_ref
  })
  assert_eq(authorized.length(), 3)
  assert_eq(owner.usage().attempts, 3)
  resident_compute_reclaim(root, name)
  for task in acquired..<tasks {
    assert_eq(owner.execute_task(task).unwrap().task, task)
  }
  let output = owner.prepare_result_export(resident_compute_limits()).unwrap()
  let body = StringBuilder()
  while output.next().unwrap() is Some(chunk) {
    body.write_string(chunk)
  }
  body.write_string(output.finish().unwrap())
  assert_eq(body.to_string(), "[{\"id\":3}]")
  output.cancel()
  assert_true(owner.close())
  assert_eq(owner.usage().held_bytes, 0L)
  assert_eq(owner.usage().reserved_execution_bytes, 0L)
}

///|
test "resident keeps the full shared Source when one branch takes one row" {
  guard resident_compute_prerequisites() is Some((library_path, root_path)) else {
    return
  }
  let library = @duckdb.load_library(library_path).unwrap()
  let name = "source-branch-take-" + @env.now().to_string() + ".duckdb"
  let path = root_path + "/" + name
  let root = @filesystem.open_root(root_path).unwrap()
  resident_compute_database(library, path)
  let document =
    #|{"version":"actql/0.1","id":"resident-source-branch-take",
    #|"results":{"answer":{"from":{"stage":"branches","result":"rows"}}},
    #|"stages":[
    #|{"id":"capture","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"results":{"rows":{"fields":["id"],"from":"captured"}},"steps":[{"filter":"id > 0","as":"filtered"},{"select":["id"],"as":"captured"}]},
    #|{"id":"branches","inputs":{"original":{"result":{"stage":"capture","result":"rows"}}},"results":{"rows":{"fields":["id","branch"],"from":"ordered"}},"steps":[
    #|{"from":"original","sort":[{"id":"desc"}],"as":"descending"},
    #|{"from":"descending","take":1,"as":"taken"},
    #|{"from":"original","derive":{"branch":{"literal":"full"}},"as":"full"},
    #|{"from":"taken","derive":{"branch":{"literal":"limited"}},"as":"limited"},
    #|{"from":"full","append":{"with":"limited"},"as":"joined"},
    #|{"from":"joined","sort":[{"branch":"asc"},{"id":"asc"}],"as":"ordered"}]}]}
  let prepared = resident_compute_prepared(document~)
  let graph = @host.prepared_client_graph(prepared)
  let acquired = @strategy.graph_captured_prefix(graph)
  assert_eq(acquired, 1)
  let tasks = @strategy.graph_task_count(graph)
  let configuration = resident_compute_configuration(library, path)
  let configuration = {
    ..configuration,
    search: {
      ..configuration.search,
      max_offers: 2 * (tasks - acquired),
      max_revisions: tasks - acquired,
    },
  }
  let owner = resident_compute_open(prepared, configuration, name)
  assert_eq(owner.usage().attempts, 1)
  resident_compute_reclaim(root, name)
  for task in acquired..<tasks {
    assert_eq(resident_compute_execute(owner, task~).task, task)
  }
  let output = owner.prepare_result_export(resident_compute_limits()).unwrap()
  let body = StringBuilder()
  while output.next().unwrap() is Some(chunk) {
    body.write_string(chunk)
  }
  body.write_string(output.finish().unwrap())
  assert_eq(
    body.to_string(),
    (
      #|[{"branch":"full","id":1},{"branch":"full","id":2},{"branch":"full","id":3},{"branch":"limited","id":3}]
    ),
  )
  output.cancel()
  assert_true(owner.close())
  assert_eq(owner.usage().held_bytes, 0L)
  assert_eq(owner.usage().reserved_execution_bytes, 0L)
}

///|
test "resident captured Source cancellation closes input without starting Compute" {
  guard resident_compute_prerequisites() is Some((library_path, root_path)) else {
    return
  }
  let library = @duckdb.load_library(library_path).unwrap()
  let name = "source-cancel-" + @env.now().to_string() + ".duckdb"
  let path = root_path + "/" + name
  let root = @filesystem.open_root(root_path).unwrap()
  resident_compute_database(library, path)
  let owner = resident_compute_open(
    resident_compute_prepared(),
    resident_compute_configuration(library, path),
    name,
  )
  assert_true(owner.usage().held_bytes > 0L)
  assert_true(owner.close())
  assert_true(owner.execute_task(1) is Err(Unavailable))
  assert_true(owner.close())
  assert_eq(owner.usage().attempts, 1)
  assert_eq(owner.usage().held_bytes, 0L)
  resident_compute_reclaim(root, name)
}

///|
test "resident captured Source survives consumer failure until its existing cleanup owner closes" {
  guard resident_compute_prerequisites() is Some((library_path, root_path)) else {
    return
  }
  let library = @duckdb.load_library(library_path).unwrap()
  let name = "source-failure-" + @env.now().to_string() + ".duckdb"
  let path = root_path + "/" + name
  let root = @filesystem.open_root(root_path).unwrap()
  resident_compute_database(library, path)
  let owner = resident_compute_open(
    resident_compute_prepared(),
    resident_compute_configuration(library, path, import_rows=1),
    name,
  )
  // Import row bounds reject preparation before the task's physical-use port.
  assert_true(
    owner.execute_task(1) is Err(Compute(DuckDB(Start(Physical(ImportRows))))),
  )
  let failed = owner.usage()
  assert_eq(failed.attempts, 1)
  assert_true(failed.held_bytes > 0L)
  assert_true(owner.execute_task(1) is Err(Unavailable))
  assert_eq(owner.usage().attempts, failed.attempts)
  assert_true(owner.close())
  assert_true(owner.close())
  assert_eq(owner.usage().held_bytes, 0L)
  assert_eq(owner.usage().reserved_transfer_bytes, 0L)
  assert_eq(owner.usage().reserved_execution_bytes, 0L)
  resident_compute_reclaim(root, name)
}

///|
test "resident captured Source retains capacity while a publication reader pins its result" {
  guard resident_compute_prerequisites() is Some((library_path, root_path)) else {
    return
  }
  let library = @duckdb.load_library(library_path).unwrap()
  let name = "source-pinned-" + @env.now().to_string() + ".duckdb"
  let path = root_path + "/" + name
  let root = @filesystem.open_root(root_path).unwrap()
  resident_compute_database(library, path)
  let owner = resident_compute_open(
    resident_compute_prepared(),
    resident_compute_configuration(library, path),
    name,
  )
  resident_compute_execute(owner) |> ignore
  let output = owner.prepare_result_export(resident_compute_limits()).unwrap()
  assert_true(owner.usage().reserved_execution_bytes >= 134217728L)
  assert_false(owner.close())
  let pending = owner.usage()
  assert_true(pending.held_bytes > 0L)
  // Physical databases have stopped; the reader's retained allocation remains.
  assert_eq(pending.reserved_execution_bytes, 0L)
  assert_false(owner.close())
  assert_eq(owner.usage().held_bytes, pending.held_bytes)
  assert_eq(owner.usage().attempts, pending.attempts)
  output.cancel()
  assert_true(owner.close())
  assert_true(owner.close())
  assert_eq(owner.usage().held_bytes, 0L)
  resident_compute_reclaim(root, name)
}

///|
test "resident captured Source rejects trusted identity mismatch before acquisition IO" {
  guard resident_compute_prerequisites() is Some((library_path, root_path)) else {
    return
  }
  let library = @duckdb.load_library(library_path).unwrap()
  let name = "source-absent-" + @env.now().to_string() + ".duckdb"
  let root = @filesystem.open_root(root_path).unwrap()
  let configuration = resident_compute_configuration(
    library,
    root_path + "/" + name,
  )
  let foreign = {
    ..configuration,
    source: { ..configuration.source, source_ref: "connector://crm/other/r#v", },
  }
  let (issue, cleanup) = @resident.open_resident_source_compute(
    resident_compute_prepared(),
    foreign,
    name,
  ).unwrap_err()
  assert_true(issue is Source(ForeignInput))
  assert_true(
    @output.native_remote_standard_input_failure_cleanup_pending(cleanup),
  )
  assert_true(
    @output.retry_native_remote_standard_input_failure_cleanup(cleanup),
  )
  assert_eq(root.inspect_generation(name).unwrap(), None)
}

///|
test "resident captured Source reserves engine capacity before acquisition IO" {
  guard resident_compute_prerequisites() is Some((library_path, root_path)) else {
    return
  }
  let library = @duckdb.load_library(library_path).unwrap()
  let name = "source-capacity-" + @env.now().to_string() + ".duckdb"
  let root = @filesystem.open_root(root_path).unwrap()
  let configuration = resident_compute_configuration(
    library,
    root_path + "/" + name,
  )
  let bounded = {
    ..configuration,
    source: {
      ..configuration.source,
      ledger: { ..configuration.source.ledger, execution_bytes: 0L, },
    },
  }
  let (issue, cleanup) = @resident.open_resident_source_compute(
    resident_compute_prepared(),
    bounded,
    name,
  ).unwrap_err()
  assert_true(issue is Capacity(ExecutionLimit))
  assert_true(
    @output.retry_native_remote_standard_input_failure_cleanup(cleanup),
  )
  assert_true(
    @output.retry_native_remote_standard_input_failure_cleanup(cleanup),
  )
  assert_eq(root.inspect_generation(name).unwrap(), None)
}

///|
fn resident_compute_open(
  prepared : @host.PreparedClientProgram,
  config : @resident.ResidentSourceComputeConfiguration,
  occurrence : String,
  inputs? : @resident.ResidentPreparedSourceInputs,
  authorize_source? : (String) -> Bool,
) -> @resident.ResidentSourceCompute raise {
  match
    @resident.open_resident_source_compute(
      prepared,
      config,
      occurrence,
      inputs?,
      authorize_source?,
    ) {
    Ok(owner) => owner
    Err((issue, cleanup)) => {
      assert_true(
        @output.retry_native_remote_standard_input_failure_cleanup(cleanup),
      )
      let label = match issue {
        UnsupportedGraph => "unsupported graph"
        Unavailable => "unavailable"
        Source(Query(Sequences)) => "Source query sequence preparation"
        Source(Query(MissingStage)) => "Source query missing stage"
        Source(Query(Requirement(_))) => "Source query requirement"
        Source(Acquisition(_)) => "Source acquisition preparation"
        Source(Binding(_)) => "Source binding"
        Source(_) => "Source identity"
        Acquisition(_) => "physical acquisition open"
        Execution(_)
        | CooperativeAcquisition(_)
        | BroadResidualPreparation(_)
        | BroadResidualExecution(_)
        | BroadAcquisition(_) => "physical acquisition execution"
        Capture => "capture"
        RetainedInput(_) => "retained input"
        EffectRun(_) => "Effect Run binding"
        ForeignEffectMaterials => "foreign Effect review materials"
        EffectInput(_) => "Effect retained input"
        Run(_) => "captured Run"
        Dispatch(InvalidConfiguration) => "standard dispatch configuration"
        Dispatch(NoStrategy) => "standard dispatch has no admissible strategy"
        Dispatch(Run(Physical(_))) => "standard dispatch physical capacity"
        Dispatch(_) => "standard dispatch"
        Compute(_) => "Native compute open"
        Export(_) => "export"
        Capacity(RetentionLimit) => "Source retention limit"
        Capacity(ExecutionLimit) => "Source execution limit"
        ResidualCapacity(_) | Capacity(_) => "capacity"
        ObservationUnrecorded(_) => "observation"
      }
      fail("resident Source Compute preparation failed: " + label)
    }
  }
}

///|
fn resident_compute_execute(
  owner : @resident.ResidentSourceCompute,
  task~ : Int32 = 1,
) -> @duckdb_native.NativeStandardStrategyTaskCompletion raise {
  match owner.execute_task(task) {
    Ok(value) => value
    Err(issue) => {
      let label = match issue {
        Compute(Dispatch(Search(RevisionLimit))) => "dispatch revision limit"
        Compute(Dispatch(_)) => "dispatch"
        Compute(Local(_)) => "Local"
        Compute(DuckDB(Start(Physical(ImportRows)))) => "DuckDB import rows"
        Compute(DuckDB(Start(Strategy(Physical(ExecutionLimit))))) =>
          "DuckDB start execution capacity"
        Compute(DuckDB(Start(Strategy(Physical(RetentionLimit))))) =>
          "DuckDB start retention capacity"
        Compute(DuckDB(Start(Strategy(Physical(InvalidCharge))))) =>
          "DuckDB start invalid charge"
        Compute(DuckDB(Start(Strategy(ActivationNotAuthorized)))) =>
          "DuckDB start activation"
        Compute(DuckDB(Start(Strategy(ForeignCandidate)))) =>
          "DuckDB start candidate"
        Compute(DuckDB(Start(Strategy(Compute(_))))) =>
          "DuckDB start compute binding"
        Compute(DuckDB(Start(Strategy(_)))) => "DuckDB start strategy"
        Compute(DuckDB(Start(Physical(_)))) => "DuckDB start physical"
        Compute(DuckDB(Execution(failure))) =>
          match failure.primary {
            Strategy(_) => "DuckDB execution strategy"
            Physical(Compute(_)) => "DuckDB execution Compute"
            Physical(Runtime(_)) => "DuckDB execution runtime"
            Physical(ImportRows) => "DuckDB execution import rows"
            Physical(_) => "DuckDB execution physical"
            Settlement(_) => "DuckDB execution settlement"
            MissingOutput => "DuckDB missing output"
          }
        Compute(DuckDB(_)) => "DuckDB"
        Compute(Database(_)) => "database"
        Compute(DuckDBUnavailable) => "DuckDB unavailable"
        Compute(InvalidSelection) => "selection"
        Compute(Closed) => "closed"
        _ => "unavailable"
      }
      ignore(owner.close())
      fail("resident consumer \{task} failed: " + label)
    }
  }
}

///|
// Admit the original declared fixture bytes through the real sealed boundary.
// No unchecked registry string or fabricated installed capability is accepted.
fn resident_compute_installed_contracts() -> @local.ClientInstalledSequenceContracts {
  @local.prepare_installed_sequence_contracts(
    resident_effect_source_registry,
    resident_effect_source_values,
    Some(resident_effect_source_fragment),
    None,
  ).unwrap()
}

///|
test "resident Compute installed contracts reject malformed original registry" {
  assert_true(
    @local.prepare_installed_sequence_contracts(
      "{}",
      resident_effect_source_values,
      Some(resident_effect_source_fragment),
      None,
    )
    is Err(@local.Unsupported),
  )
}

///|
test "resident module preparation refuses missing estimates before Source IO" {
  guard resident_compute_prerequisites() is Some((library_path, root_path)) else {
    return
  }
  let library = @duckdb.load_library(library_path).unwrap()
  let name = "module-before-source-" + @env.now().to_string() + ".duckdb"
  let root = @filesystem.open_root(root_path).unwrap()
  let configuration = resident_compute_configuration(
    library,
    root_path + "/" + name,
  )
  let acquisitions = Ref(0)
  let (issue, cleanup) = @resident.open_resident_source_compute(
    resident_compute_prepared(),
    { ..configuration, estimates: [], },
    name,
    observe=event => {
      if event is @resident.AcquisitionEntered {
        acquisitions.val += 1
      }
      true
    },
  ).unwrap_err()
  assert_true(issue is UnsupportedGraph)
  assert_eq(acquisitions.val, 0)
  assert_true(
    @output.retry_native_remote_standard_input_failure_cleanup(cleanup),
  )
  assert_true(
    @output.retry_native_remote_standard_input_failure_cleanup(cleanup),
  )
  assert_eq(root.inspect_generation(name).unwrap(), None)
}
