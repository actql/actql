///|
/// Test-only preparation of the existing unselected constructor/Graph consumer
/// provider. Public Program planning can split these into selected tasks; that
/// route must not stand in for this provider's stored-input entrypoint.
struct SubgraphCancelFixture {
  execution : @local_connector.ManagedProviderExecution
  input : @execution.ProducerRead
}

///|
#export_name("subgraphCancelCreate")
pub fn subgraph_cancel_create(
  source : String,
  steps : String,
  registry_json : String,
  values_json : String,
  fragment_json : String,
) -> SubgraphCancelFixture raise {
  let checked = @pipeline.check(cursor(source), [], None, None, {
    max_steps: 10,
    max_work: 100000,
    max_text_bytes: 100000,
    max_nodes: 10000,
    max_tokens: 10000,
    max_depth: 100,
  }).unwrap()
  let owner = @lower.bind_parameters(
    @lower.prepare(checked, {
      max_nodes: 1000,
      max_references: 1000,
      max_work: 100000,
      max_identifier_bytes: 10000,
    }).unwrap(),
    None,
    max_parameters=0,
    max_name_bytes=0,
  ).unwrap()
  let completed = @execution.execute_generated_sequence(
    fixture_generated(owner, registry_json, values_json, fragment_json, false),
    [],
    issued_execution_limits(100),
  ).unwrap()
  let output = @execution.completed_output(completed, Step(0)).unwrap()
  let consumer = issued_fixture_consumer(owner, steps~, target=Step(0))
  let generated = fixture_generated(
    consumer, registry_json, values_json, fragment_json, false,
  )
  assert_eq(
    @execution.completion_preparation_selected_step(
      @execution.generated_completion_preparation(generated),
    ),
    None,
  )
  assert_eq(@execution.generated_sequence_step_count(generated), 2)
  let generated = if @lower.sequence_step(
      @execution.generated_prepared_sequence(generated),
      1,
    )
    is Some(@lower.GraphTraverseStep(_)) {
    // This conformance fixture declares eight isolated nodes and no edges.
    // Search and output are separate occurrence-bound ceilings: at most
    // eight-by-eight start/target pairs and eight zero-hop output rows.
    // Do not bypass the production Shortest search-envelope requirement.
    assert_eq(@execution.completed_row_count(output), 8)
    @execution.constrain_generated_traversal(generated, 1, 8L * 8L, 8L).unwrap()
  } else {
    generated
  }
  let bound = @execution.bind_completed_input(consumer, 0, owner, output).unwrap()
  let input = @execution.prepare_producer_read(consumer, bound, 100, 10000).unwrap()
  let provider = @local_sga_provider.provider(
    {
      max_input_rows: 100,
      max_nodes: 100,
      max_edges: 100,
      max_value_bytes: 1000,
      max_total_value_bytes: 10000,
      max_retained_value_bytes: 10000,
      max_value_nodes: 100,
      max_value_depth: 10,
      max_contract_work: 10000,
      max_work: 100000,
      max_workspace_slots: 10000,
    },
    1000000L,
    @execution.generated_sequence_capacity(
      generated,
      issued_execution_limits(100),
      { max_work: 100000, max_bytes: 100000, max_nodes: 10000, max_depth: 100, },
    ).unwrap(),
  )
  assert_true(@local_connector.managed_provider_accepts(provider, generated))
  let execution = @local_connector.start_managed_provider_with_execution(
    provider,
    generated,
    [input],
    100,
    1000,
    issued_execution_limits(100),
  ).unwrap()
  { execution, input, }
}

///|
pub fn subgraph_cancel_advance(f : SubgraphCancelFixture) -> Array[Int64] {
  match @local_connector.advance_managed_provider(f.execution, 1).unwrap() {
    @local_connector.Continue(progress~, work~) => [0L, progress, work]
    @local_connector.Stopped(progress~, work~) => [1L, progress, work]
    @local_connector.Failed(_, progress~, work~) => [2L, progress, work]
    _ => abort("unexpected fused Graph consumer completion")
  }
}

///|
#export_name("subgraphCancelRequest")
pub fn subgraph_cancel_request(f : SubgraphCancelFixture) -> Bool {
  @local_connector.cancel_managed_provider(f.execution)
}

///|
#export_name("subgraphCancelStopped")
pub fn subgraph_cancel_stopped(f : SubgraphCancelFixture) -> Bool {
  @local_connector.managed_provider_stopped(f.execution)
}

///|
#export_name("subgraphCancelCleanup")
pub fn subgraph_cancel_cleanup(f : SubgraphCancelFixture) -> Bool {
  @local_connector.cleanup_managed_provider(f.execution).unwrap()
}

///|
#export_name("subgraphCancelInputAvailable")
pub fn subgraph_cancel_input_available(f : SubgraphCancelFixture) -> Bool {
  @execution.producer_read_available(f.input)
}

///|
#export_name("subgraphCancelAdvance")
pub fn subgraph_cancel_advance__js(
  js_arg_0 : SubgraphCancelFixture,
) -> FixedArray[Int64] {
  let js_boundary_export_result = subgraph_cancel_advance(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}
