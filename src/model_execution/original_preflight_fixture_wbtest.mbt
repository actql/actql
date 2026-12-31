///|
priv struct OriginalPreflightFixture {
  prefix : @local.ManagedProviderExecution
  rows : @relation.PreparedInferRows
  limits : ModelExecutionLimits
  compiled : @publication_host.ClientCompiledRun
  definition : @publication.PublicationContract
  plan : @publication_host.ClientInferPlanGraph
  scope : @publication_host.ClientModelReadScope
  consumer : @publication_host.ClientModelReadConsumer
  call_scope : @publication_host.ClientInferCallScope
  ledger : @resources.Ledger
  grant : OriginalModelStartup
}

///|
fn original_preflight_fixture(
  eligible : Int32,
  quantity : ModelQuantityCapacity,
  attempts~ : Int32 = 2,
) -> OriginalPreflightFixture raise {
  let environment = @publication_host.admit_client_check_environment(
    @original_inputs.infer_fixture_environment,
    @original_inputs.infer_fixture_environment_cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let program = @original_inputs.infer_fixture_program.replace(
    old="{\"id\":\"a\",\"text\":\"hello\"}",
    new="{\"id\":\"b\",\"text\":null},{\"id\":\"a\",\"text\":\"urgent\"}",
  )
  let prepared = @publication_host.prepare_effect_free_client_program(
    program,
    Json,
    environment,
    None,
    @publication_host.client_standard_program_preparation_limits(),
  ).unwrap()
  let occurrence = @publication_host.prepared_client_composed_infer_occurrence(
    prepared,
  ).unwrap()
  let (_, _, infer_step) = @publication_host.client_infer_occurrence_coordinates(
    occurrence,
  )
  let owner = @publication_host.client_infer_occurrence_preparation(occurrence)
  let node = @lower.node_at(@lower.bound_preparation(owner), infer_step).unwrap()
  guard @lower.payload(node) is @lower.Infer(infer) &&
    @lower.node_input_target(node, 0) is Some(target) else {
    abort("Expected the fixture's checked INFER and original input")
  }
  let task = @infer.model_task(infer)
  let task_cid = @environment.model_task_identity(task).2
  let unsigned =
    #|{"backoff_contract_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","default_publication":"outcomes","max_attempts_per_slot":2,"max_total_attempts":4,"max_total_cost_units":0,"max_total_duration_ms":1000,"max_total_token_reservation":128,"max_total_wire_bytes":4000,"media_input_contracts":{},"model_task_contract_cid":"TASK","retry_classification_contract_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","version":"actql-model-execution-contract/0.1"}
  let unsigned = unsigned.replace(old="TASK", new=task_cid)
  let identity = "sha256:" + @sha.hex(@utf8.encode(unsigned))
  let execution = @publication_host.read_client_infer_occurrence_model_execution(
    @publication_host.prepared_client_composed_infer_occurrence(prepared).unwrap(),
    @utf8.encode(
      unsigned.replace(
        old="\"version\":",
        new="\"self_cid\":\"" + identity + "\",\"version\":",
      ),
    ),
    identity,
    { max_bytes: 10000, max_nodes: 1000, max_depth: 30, max_members: 1000, },
    100000,
  ).unwrap()
  let sequence_limits = @publication_host.client_standard_values_sequence_limits()
  let plan = @publication_host.issue_prepared_client_composed_infer_plan_graph(
    @publication_host.prepared_client_composed_infer_occurrence(prepared).unwrap(),
    execution,
    "sha256:" + "b".repeat(64),
    "sha256:" + "c".repeat(64),
    sequence_limits,
    100000,
    10000,
    100,
  ).unwrap()
  let manifests = @publication_host.admit_client_compilation_manifests(
    @environment.compiler_grammar_manifest_wire(),
    @environment.compiler_barrier_contract_manifest_wire(),
    100000,
    10000,
    100,
  ).unwrap()
  let compilation = @publication_host.issue_prepared_client_multi_infer_compilation(
    prepared,
    [plan],
    manifests,
    @publication_host.client_standard_values_sequence_limits(),
    1000,
    10000,
    1000000,
    100000,
    100,
    source_free_policy=None,
  ).unwrap()
  let compiled = @publication_host.issue_client_task_compiled_run(
    prepared,
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = @publication_host.issue_client_compiled_run_definition(
    compiled, "original-preflight", "run", "2026-10-12T00:00:00.000Z", "2099-01-01T00:00:00.000Z",
  ).unwrap()
  // Preserve the old attempt and startup grants. Price the proof from the
  // actual task codec, with no writer workspace for an entirely masked input.
  let (base_proof, workspace) = model_attempt_proof_construction(
    task,
    BaseProof,
  ).unwrap()
  let proof = eligible.to_int64() * base_proof
  let proof_execution = if eligible == 0 { 0L } else { proof + workspace }
  let base = prepared_capacity_test_limits(100L)
  let attempt = durable_model_attempt_retained_bytes(
    task,
    base.max_request_bytes + base.max_response_bytes,
  ).unwrap()
  let budgets = eligible.to_int64()
  let limits = {
    ..base,
    ledger: {
      ..base.ledger,
      attempts,
      retained_bytes: 3L + 7L + 100L + budgets * attempt + proof,
      execution_bytes: 2L +
      5L +
      5L +
      budgets * physical_preflight_metadata_bytes +
      proof_execution,
    },
  }
  let ledger = @resources.create_ledger(limits.ledger).unwrap()
  @resources.configure_quantities(ledger, quantity.limits).unwrap()
  let bootstrap = @resources.reserve_capacity(ledger, 3L, 2L).unwrap()
  // Same live original Read, startup, attempt slots and single proof token.
  let reservations = 2 +
    Int32::min(eligible, attempts) +
    (if eligible > 0 { 1 } else { 0 })
  let scope = @publication_host.begin_client_model_read_scope(
    compiled, definition, plan, ledger, bootstrap, reservations, 2, 0,
  ).unwrap()
  let read = @publication_host.prepare_client_model_read(scope, 7L, 5L).unwrap()
  let consumer = @publication_host.claim_client_model_read_preparation(
    read, compiled, definition, plan, 7L, 5L,
  ).unwrap()
  let before_enter = @resources.ledger_usage(ledger)
  @publication_host.enter_client_model_read_consumer(
    consumer, compiled, definition, plan, 7L, 5L,
  ).unwrap()
  assert_eq(@resources.ledger_usage(ledger), before_enter)
  let contracts = @relation.admit_relation_registry(
    @canonical.from_json(
      @json.parse(@original_inputs.infer_fixture_registry),
      10000,
      100,
      100000,
    ),
    @canonical.from_json(
      @json.parse(@original_inputs.infer_fixture_values),
      10000,
      100,
      100000,
    ),
    { max_body_bytes: 100000, max_body_nodes: 10000, max_body_depth: 100, },
  ).unwrap()
  let prefix = @lower.prepare_sequence_prefix(
    owner,
    infer_step - 1,
    sequence_limits,
  ).unwrap()
  let generated = @relation.prepare_generated_sequence(
    contracts,
    prefix,
    [],
    [
      @lower.node_id(
        @lower.node_at(@lower.bound_preparation(owner), infer_step - 1).unwrap(),
      ),
    ],
    10000,
    1000,
  ).unwrap()
  let values : @relation.ValueLimits = {
    max_nodes: 100,
    max_text_bytes: 100,
    max_work: 10000,
    max_depth: 10,
  }
  let input_limits : @relation.SequenceExecutionLimits = {
    rows: {
      max_rows: 2,
      metadata_entries: 1000,
      retained_entries: 1000,
      operation_entries: 1000,
      input_values: values,
      output_values: values,
    },
    max_work: 10000,
    max_frames: 100,
  }
  let measurement : @relation.FixedInputGuardMeasureLimits = {
    max_work: 10000,
    max_bytes: 10000,
    max_nodes: 1000,
    max_depth: 20,
  }
  let provider = @local.local_bounded_relation_provider(
    input_limits, measurement, generated,
  ).unwrap()
  let prefix = @local.start_managed_provider_with_inputs_and_execution(
    provider,
    generated,
    [],
    input_limits.rows.max_rows,
    measurement.max_bytes,
    input_limits,
  ).unwrap()
  let mut completed = None
  for _ in 0..<input_limits.max_work {
    match @local.advance_managed_provider(prefix, 1).unwrap() {
      @local.Continue(..) => ()
      @local.Complete(output, ..) => {
        completed = Some(output)
        break
      }
      _ => abort("Expected the original Local prefix to complete")
    }
  }
  let input = completed.unwrap()
  let expressions = @lower.prepare_infer_inputs(
    infer,
    @lower.parameter_bindings(owner),
    sequence_limits.expressions,
  ).unwrap()
  let rows = prepared_capacity_finish_rows(
    @relation.bind_infer_completed_input(expressions, owner, target, input).unwrap(),
  )
  let wire : @relation.RowWireLimits = {
    max_columns: 10,
    max_order_work: 10000,
    max_bytes: 10000,
    max_nodes: 1000,
    max_depth: 20,
  }
  let scan = @relation.start_completed_relation_identity_scan(
    input,
    2,
    values,
    wire,
    wire,
    { max_fields: 10, max_bytes: 10000, max_nodes: 1000, max_depth: 20, },
    10000,
    10000,
  ).unwrap()
  while !@relation.advance_completed_relation_identity_scan(scan, 1).unwrap().0 {
    ()
  }
  let call_scope = @publication_host.issue_prepared_client_infer_call_scope(
    prepared,
    plan,
    infer_step,
    input,
    @relation.finish_completed_relation_identity_scan(scan).unwrap(),
    100000,
    10000,
    100,
  ).unwrap()
  let grant = prepare_original_model_consumer_startup(
    consumer, compiled, definition, plan, call_scope, rows, 100L, 5L,
  ).unwrap()
  {
    prefix,
    rows,
    limits,
    compiled,
    definition,
    plan,
    scope,
    consumer,
    call_scope,
    ledger,
    grant,
  }
}

///|
fn OriginalPreflightFixture::start(
  self : OriginalPreflightFixture,
  provider : ModelProvider,
  mask : Array[Bool],
  quantity : ModelQuantityCapacity,
  preflight : ModelPhysicalPreflight,
) -> ModelExecution {
  start_original_model_execution(
    self.grant,
    self.rows,
    provider,
    @publication_host.client_infer_plan_graph_request_cid(self.plan),
    self.limits,
    self.call_scope,
    durable_calls=true,
    send_mask=Some(mask),
    quantity_capacity=Some(quantity),
    physical_preflight=Some(preflight),
  ).unwrap()
}

///|
fn OriginalPreflightFixture::return_read(
  self : OriginalPreflightFixture,
) -> Unit raise {
  assert_true(@local.cleanup_managed_provider(self.prefix).unwrap())
  @publication_host.settle_client_model_read_consumer(self.consumer, true).unwrap()
  assert_true(
    @publication_host.finish_client_model_read_scope(
      self.scope,
      self.compiled,
      self.definition,
      self.plan,
      true,
    ).unwrap(),
  )
  let released = @resources.ledger_usage(self.ledger)
  assert_eq(released.live_reservations, 0)
  assert_eq(released.reserved_retention_bytes, 0L)
  assert_eq(released.reserved_execution_bytes, 0L)
}
