///|
// Pure checked Model/sequence DATA, without Request resource admission, Model
// IO or Account permission. The checked Relation predecessors discharge the
// binary obligations, and the Model receives the original completed edge.
test "bounded binary obligations stay on the original checked Model predecessors" {
  let (environment, _) = effect_model_plan_source()
  let context = @frontend.bind_query_context(
    [],
    @checked.checking_environment_cid(environment),
    model_tasks=@checked.checking_environment_model_tasks(environment),
  ).unwrap()
  let query = "FROM (SELECT 7 AS id, 0 AS position UNION ALL SELECT 8 AS id, 1 AS position) " +
    "|> ASSERT UNIQUE BY (id) |> WHERE position = 0 |> SELECT id " +
    "|> EXTEND 'urgent' AS text " +
    "|> INFER `model-task:risk-score.v1` INPUT (text = text) AS assessment"
  let lowered = @frontend.lower(query, @frontend.Text, Some(context)).unwrap()
  let prepare = fn() {
    @publication_host.prepare_parsed_effect_free_client_program(
      lowered.program.unwrap(),
      environment,
      None,
      @publication_host.client_standard_program_preparation_limits(),
    ).unwrap()
  }
  let prepared = prepare()
  let occurrence = @publication_host.prepared_client_composed_infer_occurrence(
    prepared,
  ).unwrap()
  let assets = @publication_host.client_local_product_assets()
  let contracts = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let sequences_for = fn(original) {
    prepare_client_local_sequences(
      original,
      contracts,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
    ).unwrap()
  }
  let sequences = sequences_for(prepared)
  let graph = @publication_host.prepared_client_graph(prepared)
  assert_eq(sequences.length(), @strategy.graph_task_count(graph))
  let (model_task, unit, infer_step) = @publication_host.client_infer_occurrence_coordinates(
    occurrence,
  )
  let (_, operand) = @publication_host.client_infer_occurrence_operand_edge(
    occurrence, graph,
  ).unwrap()
  assert_eq(operand.consumer, model_task)
  assert_eq(
    @strategy.graph_task_input_origin_at(graph, model_task, operand.input),
    Some(@execution.OperationOperand(infer_step, 0)),
  )
  assert_eq(
    @graph.graph_task_original_output_target(graph, operand.producer),
    Some(operand.target),
  )
  let values = []
  let append = []
  let assertions = []
  for task, sequence in sequences {
    for position in 0..<@execution.generated_sequence_step_count(sequence) {
      let step = @execution.generated_sequence_step_index_at(sequence, position).unwrap()
      assert_eq(
        @strategy.graph_stage_operation_task(graph, unit, step),
        Some(task),
      )
      match @execution.generated_sequence_step_at(sequence, position) {
        Some(@lower.ValuesStep(_)) => values.push((task, step))
        Some(@lower.AppendStep(_)) => append.push((task, step))
        Some(@lower.RowStep(kernel)) if @lower.kernel_unique_keys(kernel)
          is Some(_) => assertions.push((task, step))
        _ => ()
      }
    }
  }
  assert_eq(values.length(), 2)
  assert_eq(append.length(), 1)
  assert_eq(assertions.length(), 1)
  let (append_task, append_step) = append[0]
  let (assert_task, assert_step) = assertions[0]
  assert_true(append_task != model_task && assert_task != model_task)
  let model = sequences[model_task]
  let limits = @infer_host.standard_limits()
  let starts = Ref(0)
  let provider = @infer_host.composed_local_provider(
    occurrence,
    limits,
    (_, _) => {
      starts.val += 1
      Err(@infer_host.InvalidAdvance)
    },
    _ => @connector.ComputeUnsupported,
    PrepaidModel,
    boundary_only=true,
  )
  let bundle : @connector.CapabilityBundle[Unit, Unit, Unit] = {
    name: "local",
    acquisition: None,
    fixed_compute: Some((_, _) => ()),
    effect: None,
  }
  let bundles = @connector.install_bundles([bundle], 1, 100).unwrap()
  let registry = @connector.installed_bundle_registry(bundles)
  let registration = @connector.capability_registration_at(registry, 0).unwrap()
  let module_for = fn(selected) {
    @local.prepare_local_compute_module(
      registry,
      registration,
      sequences,
      limits.input,
      limits.measurement,
      1000,
      sequences.length(),
      managed_providers=[selected],
    ).unwrap()
  }
  assert_true(@local.managed_provider_accepts(provider, model))
  let original = module_for(provider)
  assert_false(
    @local.local_module_bounded_append_obligation(
      original, model_task, append_step,
    ),
  )
  for (task, step) in values {
    assert_true(
      @local.local_module_bounded_values_obligation(original, task, step),
    )
  }
  assert_true(
    @local.local_module_bounded_append_obligation(
      original, append_task, append_step,
    ),
  )
  assert_true(
    @local.local_module_bounded_relation_obligation(
      original,
      assert_task,
      assert_step,
      @local.Assertion,
    ),
  )
  assert_false(
    @local.local_module_bounded_set_obligation(
      original, append_task, append_step,
    ),
  )
  assert_false(
    @local.local_module_bounded_cross_join_obligation(
      original, append_task, append_step,
    ),
  )
  assert_false(
    @local.local_module_bounded_append_obligation(
      original, assert_task, assert_step,
    ),
  )
  let foreign_prepared = prepare()
  let foreign_occurrence = @publication_host.prepared_client_composed_infer_occurrence(
    foreign_prepared,
  ).unwrap()
  let (foreign_task, _, foreign_step) = @publication_host.client_infer_occurrence_coordinates(
    foreign_occurrence,
  )
  assert_eq(foreign_step, infer_step)
  let foreign_sequences = sequences_for(foreign_prepared)
  let foreign_model = foreign_sequences[foreign_task]
  assert_false(@local.managed_provider_accepts(provider, foreign_model))
  let prefix = sequences[append_task]
  assert_false(@local.managed_provider_accepts(provider, prefix))
  let foreign_graph = @publication_host.prepared_client_graph(foreign_prepared)
  let foreign_append = @strategy.graph_stage_operation_task(
    foreign_graph, unit, append_step,
  ).unwrap()
  let foreign_prefix = foreign_sequences[foreign_append]
  for
    (candidate, boundary, label) in [
      (prefix, infer_step, "separate predecessor"),
      (prefix, infer_step + 1, "different boundary"),
      (foreign_prefix, infer_step, "different preparation"),
      (
        @execution.select_generated_sequence_step(prefix, append_step).unwrap(),
        infer_step,
        "partial predecessor",
      ),
    ] {
    let misbound = @local.managed_provider_with_infer_relation_prefix(
      provider,
      candidate,
      boundary,
      limits.input,
      limits.measurement,
    )
    let installed = module_for(misbound)
    assert_false(
      @local.local_module_bounded_append_obligation(
        installed, model_task, append_step,
      ),
      msg=label,
    )
    assert_true(
      @local.local_module_bounded_append_obligation(
        installed, append_task, append_step,
      ),
    )
  }
  assert_eq(
    starts.val,
    0,
    msg="eligibility must never open or fabricate a Model execution",
  )
}
