///|
let environment_wire : String =
  #|{"command_contracts":[],"connector_capabilities":[],"connector_catalogs":[],"contract_registry":[],"evidence_bundle_cid":"sha256:aa727ea3fb169143aa8b774d7ee16679166cdae133c990a128921eaad0c3d904","host_policy_profile":{"capacity":{"max_aggregate_array_items":1000,"max_artifact_bytes":1000,"max_artifact_rows":1000,"max_effect_items":1000,"max_graph_input_edges":1000,"max_graph_input_nodes":1000,"max_graph_output_rows":1000,"max_graph_paths":1000,"max_infer_items":1000,"max_model_input_tokens_per_item":1000,"max_model_request_bytes_per_item":1000,"max_model_total_duration_ms":1000,"max_nested_value_bytes":1000,"max_nested_value_depth":1000,"max_relation_output_rows":1000,"max_temporal_matches_per_key":1000,"max_temporal_output_rows":1000,"version":"actql-capacity-host-policy/0.1"}},"mapping_contracts":[],"model_task_contracts":[],"schema_snapshots":[],"source_views":[],"version":"actql-check-environment/0.1"}

///|
fn environment() -> @checked.CheckEnvironment {
  @host.admit_client_check_environment(
    environment_wire,
    "sha256:aa727ea3fb169143aa8b774d7ee16679166cdae133c990a128921eaad0c3d904",
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
}

///|
fn context_cid() -> String {
  "sha256:" + "a".repeat(64)
}

///|
fn tuple() -> @authorization.AccessTuple {
  {
    principal: "local-user",
    connection: "python.local",
    resource: "runs",
    operation: "submit",
  }
}

///|
fn account(
  outcome : @authorization.ConfiguredOutcome,
) -> @authorization.AdmittedAccountConfiguration {
  @authorization.admit_account_configuration({
    account_id: "local-account",
    entries: [
      {
        entry_id: "local-submission",
        outcome,
        scope: {
          principal: All,
          connection: AnyOf(["python.local"]),
          resource: AnyOf(["runs"]),
          operation: AnyOf(["submit"]),
        },
        exclusions: [],
      },
    ],
    bootstrap: None,
  }).unwrap()
}

///|
fn prepared(input : @input.LocalInput) -> @input.LocalPreparedInput {
  let environment = environment()
  @input.prepare_local_input_material(
    input,
    environment,
    None,
    Some(
      @input.bind_local_input_context(environment, [], "python.local").unwrap(),
    ),
    @host.client_standard_program_preparation_limits(),
  ).unwrap()
}

///|
fn permit(
  input : @input.LocalPreparedInput,
  current : @authorization.AdmittedAccountConfiguration,
) -> @authorization.DispatchAuthorization {
  @authorization.bind_dispatch_authorization(
    current,
    tuple(),
    Activation,
    @host.prepared_client_identity(@input.local_prepared_program(input)).program_definition_cid,
    context_cid(),
  ).unwrap()
}

///|
// Independent normative policy preimage: no contributing Source and unknown
// provenance. The CID is fixed from the contract, never from product output.
let source_free_original_policy : String =
  #|{"classification":"unknown","source_data_policy_cids":[],"source_response_policy_cids":[],"unknown_provenance":true,"version":"actql-effective-data-policy/0.1"}

///|
let source_free_original_policy_cid : String = "sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563"

///|
priv struct TaskFixture {
  input : @input.LocalPreparedInput
  prepared : @host.PreparedClientProgram
  compilation : @host.ClientTaskCompilation
  compiled : @host.ClientCompiledRun
  request : @host.ClientRequestIdentity
  definition : @publication.PublicationContract
}

///|
fn plan(
  input : @input.LocalPreparedInput,
  id : String,
  created~ : String = "2026-10-12T00:00:00.000Z",
  expiry~ : String = "2099-01-01T00:00:00.000Z",
  original~ : (
    @input.LocalSubmittedPreparation,
    @host.ClientSubmissionReferenceRecord,
  )? = None,
) -> TaskFixture {
  let prepared = @input.local_prepared_program(input)
  let request = match original {
    None =>
      @host.prepare_source_free_client_request_identity(
        prepared,
        "sha256:" + "b".repeat(64),
        @host.client_submission_reference_record_request_id(
          @host.admit_client_submission_reference_record(
            submitted_rows_reference_wire,
          ).unwrap(),
        ),
      ).unwrap()
    Some((submitted, reference)) =>
      @input.local_submitted_preparation_request(
        submitted,
        @host.client_submission_epoch_token_authority_scope_cid(
          @host.client_submission_reference_record_epoch(reference),
        ),
        @host.client_submission_reference_record_request_id(reference),
      ).unwrap()
  }
  let manifests = @host.admit_client_compilation_manifests(
    @environment.compiler_grammar_manifest_wire(),
    @environment.compiler_barrier_contract_manifest_wire(),
    10000,
    1000,
    20,
  ).unwrap()
  let compilation = @host.issue_prepared_client_task_compilation(
    prepared,
    manifests,
    @host.prepared_client_values_sequence_limits(prepared),
    32,
    64,
    1000000,
    100000,
    64,
  ).unwrap()
  let base = @host.issue_client_task_compiled_run(
    prepared,
    compilation,
    context_cid(),
    "sha256:" + "c".repeat(64),
    expiry,
  ).unwrap()
  let compiled = @host.with_client_source_free_result_policy(
    base, source_free_original_policy_cid, source_free_original_policy, 1000000,
    100000, 64,
  ).unwrap()
  let definition = @host.issue_client_compiled_run_definition(
    compiled, "local", id, created, expiry,
  ).unwrap()
  { input, prepared, compilation, compiled, request, definition, }
}

///|
priv struct PackagedFixture {
  plan : TaskFixture
  setup : @builtin.ConfiguredComputeHost[@strategy.RunIssue]
}

///|
priv enum FixtureStartIssue {
  UnsupportedCapability
  Configuration
  Dispatch(@builtin.ConfiguredDispatchIssue[@strategy.RunIssue])
  Managed(@managed.LocalDispatchIssue)
}

///|
fn fixture_dag(host : PackagedFixture) -> @strategy.CapturedDAG {
  @driver.dispatch_driver_run(@builtin.configured_host_driver(host.setup))
}

///|
fn open_packaged_fixture(
  plan : TaskFixture,
  root : @resources.Ledger,
  contracts : @local.ClientInstalledSequenceContracts,
  values : String,
  fragment : String?,
  ordered : String?,
) -> Result[PackagedFixture, FixtureStartIssue] {
  let requirements = @local.prepare_source_free_runtime_requirements_result(
    plan.prepared,
    contracts,
    values,
    fragment,
    ordered,
  ).unwrap()
  guard @local.open_source_free_local_retained_host_on_ledger(
      plan.prepared,
      root,
      contracts,
      values,
      fragment,
      ordered,
      requirements=Some(requirements),
    )
    is Some(setup) else {
    return Err(Configuration)
  }
  let host = { plan, setup, }
  @strategy.require_captured_task_activation(fixture_dag(host))
  Ok(host)
}

///|
fn source_free_root() -> @resources.Ledger {
  @resources.create_ledger({
    planning_work: 1000,
    attempts: 10,
    holdings: 10,
    transfer_bytes: 10000000L,
    retained_bytes: 536870912L,
    execution_bytes: 536870912L,
  }).unwrap()
}

///|
fn source_free_shared_host(
  plan : TaskFixture,
  root : @resources.Ledger,
) -> Result[PackagedFixture, FixtureStartIssue] raise {
  open_packaged_fixture(
    plan,
    root,
    registered_installed_contracts(),
    @identity.stringify_value(registered_values(), 100000, 10000, 100),
    Some(@identity.stringify_value(registered_fragment(), 100000, 10000, 100)),
    Some(@identity.stringify_value(registered_ordered(), 100000, 10000, 100)),
  )
}

///|
// The installed estimator snapshots one output fraction per physical task and
// one closed Local registration. This is actual setup planning, not a future
// offer, task attempt or physical reservation. Every other Ledger dimension
// must remain identical to the caller's original held budget.
fn source_free_setup_usage(
  root : @resources.Ledger,
  run : @strategy.CapturedDAG,
  before : @resources.LedgerUsage,
) -> @resources.LedgerUsage raise {
  let configured = @resources.ledger_usage(root)
  let fractions = @strategy.graph_task_count(@strategy.captured_dag_graph(run)) -
    @strategy.captured_compute_first_task(run)
  assert_eq(configured.planning_work, before.planning_work + fractions + 1)
  assert_eq({ ..configured, planning_work: before.planning_work, }, before)
  configured
}

///|
fn compute_host(plan : TaskFixture) -> PackagedFixture raise {
  source_free_shared_host(plan, source_free_root()).unwrap()
}

///|
fn boundary_hooks(
  host : PackagedFixture,
) -> Result[
  @strategy.CapturedTaskBoundaryHooks,
  @strategy.CapturedTaskBoundaryIssue,
] {
  let run = fixture_dag(host)
  @strategy.prepare_captured_task_boundary_hooks(
    run,
    @host.prepared_client_graph(host.plan.prepared),
    @strategy.captured_dag_strategy_revision(run),
  )
}

///|
fn boundary_projection(
  host : PackagedFixture,
  facts : @host.ClientStructuralExplanationOriginal,
  phase : @strategy.CapturedTaskBoundaryPhase,
  bound : Int32,
) -> Result[
  @host.ClientLogicalTaskBoundaryProjection,
  @host.ClientLogicalTaskBoundaryIssue,
] {
  @host.read_client_logical_task_boundary(
    facts,
    host.plan.compiled,
    host.plan.prepared,
    fixture_dag(host),
    phase,
    bound,
  )
}
