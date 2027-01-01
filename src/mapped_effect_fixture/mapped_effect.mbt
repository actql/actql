///|
pub fn environment(
  document : String,
  prefix : String,
  mapping : String,
  graph~ : Bool = false,
) -> (
  String,
  @program_check.CheckEnvironment,
  @publication_host.ClientEffectComputationLimits,
) {
  let graph_capacity = if graph {
    "\"max_graph_construction_edges\":1000,\"max_graph_construction_input_rows\":1000,\"max_graph_construction_nodes\":1000,"
  } else {
    ""
  }
  let suffix = "\"host_policy_profile\":{\"capacity\":{\"max_aggregate_array_items\":1000,\"max_artifact_bytes\":1000,\"max_artifact_rows\":1000,\"max_effect_items\":1000," +
    graph_capacity +
    "\"max_graph_input_edges\":1000,\"max_graph_input_nodes\":1000,\"max_graph_output_rows\":1000,\"max_graph_paths\":1000,\"max_infer_items\":1000,\"max_model_input_tokens_per_item\":1000,\"max_model_request_bytes_per_item\":1000,\"max_model_total_duration_ms\":1000,\"max_nested_value_bytes\":1000,\"max_nested_value_depth\":1000,\"max_relation_output_rows\":1000,\"max_temporal_matches_per_key\":1000,\"max_temporal_output_rows\":1000,\"version\":\"actql-capacity-host-policy/0.1\"}},\"mapping_contracts\":[" +
    mapping +
    "],\"model_task_contracts\":[],\"schema_snapshots\":[],\"source_views\":[],\"version\":\"actql-check-environment/0.1\"}"
  let environment_cid = fixture_cid(prefix + suffix)
  let bundle = @environment.read(
    @utf8.encode(
      prefix + "\"evidence_bundle_cid\":\"" + environment_cid + "\"," + suffix,
    ),
    environment_cid,
    { max_bytes: 20000, max_nodes: 2000, max_depth: 100, max_members: 100, },
  ).unwrap()
  let environment = @program_check.checking_environment(
    bundle,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
    graph~,
  )
  let input : @syntax.Limits = {
    source: { max_input_bytes: 10000, max_nodes: 1000, max_depth: 100, },
    tree: {
      max_nodes: 1000,
      max_depth: 100,
      max_string_bytes: 10000,
      max_total_string_bytes: 10000,
    },
    max_stages: 2,
  }
  let limits : @publication_host.ClientEffectComputationLimits = {
    program: {
      checking: {
        input,
        compilation: {
          work: 10000000,
          artifacts: { bytes: 10000000, nodes: 1000000, depth: 100, },
          structure: {
            stages: 2,
            steps: 10,
            results: 10,
            parameters: 1,
            bindings: 100,
            slots: 1000,
            references: 1000,
            requirements: 1000,
            tokens: 10000,
          },
          traversal: {
            nodes: 100000,
            depth: 100,
            text_bytes: 10000000,
            string_bytes: 100000,
            name_bytes: 1000000,
            pointer_units: 1000000,
            comparison_pairs: 1000000,
          },
          values: { nodes: 1000000, depth: 100, text_bytes: 100000, },
          policy: { bytes: 10000, nodes: 1000000, depth: 100, },
          patterns: { bytes: 1000000, nodes: 1000000, depth: 100, },
        },
      },
      lowering: {
        max_nodes: 100,
        max_references: 100,
        max_work: 100000,
        max_identifier_bytes: 10000,
      },
      max_parameters: 10,
      max_parameter_name_bytes: 1000,
      max_tasks: 2,
      max_graph_work: 10000,
      values_max_rows: None,
    },
    max_members: 2,
    max_header_work: 100,
    mapping: {
      max_bytes: 20000,
      max_nodes: 2000,
      max_depth: 100,
      max_members: 100,
    },
    max_mapping_work: 1000,
    effects: {
      max_members: 2,
      max_work: 1000,
      max_admission_nodes: 100,
      max_admission_depth: 10,
      max_admission_text_bytes: 1000,
    },
  }
  (document, environment, limits)
}

///|
// Existing Compiler/admission/Values runtime only. The allow evidence uses
// explicit fixture Host metadata, not production authorization or a new Owner.
pub fn compile_allowed(
  prepared : @publication_host.PreparedClientEffectComputation,
) -> (
  @publication_host.ClientEffectAllowedRun,
  @publication.PublicationContract,
  @publication.RunEvidenceValue,
) {
  let manifests = @publication_host.admit_client_compilation_manifests(
    @environment.compiler_grammar_manifest_wire(),
    @environment.compiler_barrier_contract_manifest_wire(),
    100000,
    10000,
    100,
  ).unwrap()
  let compiled = @publication_host.issue_prepared_client_effect_compilation(
    prepared,
    manifests,
    @publication_host.client_standard_values_sequence_limits(),
    1000,
    10000,
    1000000,
    100000,
    100,
    source_free_policy=None,
  ).unwrap()
  let allowed = @publication_host.issue_client_effect_allowed_run(
    compiled,
    fixture_cid("captured-subject-fixture-execution-context"),
    fixture_cid("captured-subject-fixture-host-policy"),
    "2027-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = @publication_host.issue_client_effect_run_definition(
    allowed, "scope", "local-effect-export", "2026-09-25T00:00:00.000Z", "2027-01-01T00:00:00.000Z",
  ).unwrap()
  (
    allowed,
    definition,
    @publication_host.client_effect_compilation_template(compiled),
  )
}

///|
pub fn execute(
  prepared : @publication_host.PreparedClientEffectComputation,
) -> (
  @strategy.CapturedEffectRunDAG,
  @strategy.CapturedEffectInputs,
  @client_local_host.LocalValuesExecution,
) raise {
  let (allowed, definition, _) = compile_allowed(prepared)
  let bound = @publication_host.bind_client_effect_compiled_run(
    prepared, allowed, definition,
  ).unwrap()
  let registry = registered_installed_sequence_contracts()
  let values = @identity.stringify_value(
    registered_values(),
    100000,
    10000,
    100,
  )
  let fragment = Some(
    @identity.stringify_value(registered_fragment(), 100000, 10000, 100),
  )
  let capacity = @client_local_host.client_effect_local_ledger_limits(
    prepared,
    registry,
    values,
    fragment,
    None,
  ).unwrap()
  let captured = @publication_host.open_prepared_source_free_client_effect_run(
    bound, capacity,
  ).unwrap()
  let configured = @client_local_host.configure_source_free_effect_local_retained_host(
    bound,
    captured,
    registry,
    values,
    fragment,
    None,
  ).unwrap()
  let execution = @client_local_host.open_retained_effect_local_tasks_guarded(
      configured,
      captured,
      64,
      1000,
      () => true,
      receive_input=(_, _, _, _) => Err(@client_local_host.UnsupportedGraph),
    )
    .bind(@client_local_host.drive_local_task_execution_scope)
    .unwrap()
  let inputs = @strategy.pin_captured_effect_sources(captured, 2).unwrap()
  (captured, inputs, execution)
}

///|
pub fn open_export(
  captured : @strategy.CapturedEffectRunDAG,
  inputs : @strategy.CapturedEffectInputs,
  execution : @client_local_host.LocalValuesExecution,
  max_batch_bytes~ : Int32? = None,
) -> (
  @client_local_host.LocalValuesEffectResultExport,
  @strategy.CapturedEffectLocalResultExport,
  @execution.CompletedOutputExport,
) raise {
  let (rows, limits) = export_limits()
  let limits = match max_batch_bytes {
    None => limits
    Some(max_batch_bytes) => { ..limits, max_batch_bytes, }
  }
  let index = result_index(inputs, "out")
  let export_owner = execution
    .prepare_effect_result_export(
      captured, inputs, index, rows, 100, 10000, limits,
    )
    .unwrap()
  let exported = export_owner.captured_export().unwrap()
  let preparation = @strategy.captured_effect_local_result_export_preparation(
    exported,
  )
  while !@execution.advance_completed_result_relation_export(preparation, 64).unwrap().0 {
    ()
  }
  let stream = @execution.finish_completed_result_relation_export_preparation(
    preparation,
  ).unwrap()
  (export_owner, exported, stream)
}

///|
pub fn export_limits() -> (
  @execution.RetainedRowDecodeLimits,
  @publication_host.PublicationOutputExportLimits,
) {
  let wire = row_wire_limits()
  (
    { max_bytes: 10000, max_nodes: 1000, max_depth: 20, max_text_bytes: 10000, },
    {
      max_result_fields: 10,
      max_result_mapping_work: 100,
      max_result_order_work: 1000,
      max_result_workspace_entries: 20,
      max_rows: 10,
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
    },
  )
}

///|
// Select the independent authored name through the original local inventory,
// rather than assuming an Effect/member/public Result array position.
pub fn result_index(
  inputs : @strategy.CapturedEffectInputs,
  name : String,
) -> Int32 raise {
  for index in 0..<@strategy.captured_effect_local_result_count(inputs) {
    let result = @strategy.captured_effect_local_result_at(inputs, index).unwrap()
    let occurrence = @strategy.captured_any_result_borrow_occurrence(
      @strategy.captured_effect_local_result_borrow(result),
    )
    if @execution.managed_result_occurrence_name(occurrence) == name {
      return index
    }
  }
  fail("missing original local Result")
}

///|
pub fn close(
  captured : @strategy.CapturedEffectRunDAG,
  inputs : @strategy.CapturedEffectInputs,
  execution : @client_local_host.LocalValuesExecution,
) -> Unit raise {
  @strategy.release_captured_effect_inputs(inputs) |> ignore
  assert_true(execution.close())
  let usage = @resources.ledger_usage(
    @strategy.captured_dag_ledger(@strategy.captured_effect_run_dag(captured)),
  )
  assert_eq(usage.held_bytes, 0L)
  assert_eq(usage.reserved_retention_bytes, 0L)
  assert_eq(usage.reserved_execution_bytes, 0L)
}

///|
fn fixture_cid(value : String) -> String {
  "sha256:" + @sha.hex(@utf8.encode(value))
}

///|
pub fn row_wire_limits() -> @execution.RowWireLimits {
  {
    max_columns: 100,
    max_order_work: 10000,
    max_bytes: 100000,
    max_nodes: 10000,
    max_depth: 100,
  }
}
