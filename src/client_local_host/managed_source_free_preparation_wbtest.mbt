///|
test "managed source-free preparation retains the quoted original sequences and scalar limits" {
  let prepared = source_free_tasks_original_union()
  let assets = @publication_host.client_local_product_assets()
  let installed = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let original = prepare_installed_managed_source_free_with_contracts(
    prepared,
    installed,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
    retained_output=true,
    provider_factory=_ => [],
  ).unwrap()
  let quoted = installed_effect_requirements(original.limits)
  let legacy = installed_managed_run_requirements(
    prepared,
    [],
    "{}",
    "{}",
    [],
    [],
    installed,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  for index in 0..<4 {
    assert_eq(quoted[index], legacy[index])
  }
  let configuration = original.configuration.unwrap()
  let mut required_retained = 0L
  let mut required_execution = 0L
  let graph = @publication_host.prepared_client_graph(prepared)
  let task_count = @strategy.graph_task_count(graph)
  assert_true(task_count > 1)
  assert_true(physical_equal(configuration.graph, graph))
  for task in 0..<task_count {
    let actual = @local_driver.local_dispatch_preparation_managed_task_capacity(
      configuration.dispatch,
      task,
    ).unwrap()
    required_retained += actual.retained_bytes
    required_execution += actual.execution_bytes
  }
  assert_eq(quoted[4], required_retained)
  assert_eq(quoted[5], required_execution)
  assert_eq(quoted[1], task_count.to_int64())
  quoted[0] = 0L
  assert_eq(installed_effect_requirements(original.limits), [
    legacy[0],
    legacy[1],
    legacy[2],
    legacy[3],
    required_retained,
    required_execution,
  ])
  assert_true(
    installed_source_free_preparation_matches(
      original,
      Pure(prepared),
      installed,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
    ),
  )
  let retained = original.sequences
  ignore(installed_effect_requirements(original.limits))
  assert_true(physical_equal(original.sequences, retained))
  assert_eq(retained.length(), task_count)
  for task, sequence in retained {
    assert_true(
      physical_equal(
        @execution.generated_sequence_owner(sequence),
        @strategy.graph_task_owner(graph, task).unwrap(),
      ),
    )
  }
}

///|
test "managed source-free preparation executes the same generated originals on one diagnostic Ledger" {
  let prepared = source_free_tasks_original_union()
  let assets = @publication_host.client_local_product_assets()
  let installed = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let original = prepare_installed_managed_source_free_with_contracts(
    prepared,
    installed,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
    retained_output=true,
    provider_factory=_ => [],
  ).unwrap()
  // Explicit unaccounted test storage only, not an operational Resource
  // admission. The production entry still requires its original admission.
  let ledger = @resources.create_ledger(original.limits).unwrap()
  let setup = open_checked_local_host(
    prepared,
    None,
    installed,
    assets.values,
    1L,
    0L,
    0L,
    0L,
    fragment_body=Some(assets.fragment),
    ordered_body=assets.ordered,
    retained_output=true,
    acquisition_ledger=Some(ledger),
    source_free_preparation=Some(original),
  ).unwrap()
  assert_eq(@resources.ledger_usage(ledger).attempts, 0)
  let execution = match
    execute_source_free_local_tasks_guarded(setup, 64, 100000, () => true) {
    Ok(value) => value
    Err(failure) => {
      retry_local_values_execution_failure_cleanup(failure) |> ignore
      fail("retained original UNION execution failed")
    }
  }
  assert_eq(execution.rows().unwrap(), ["{\"n\":1}", "{\"n\":2}"])
  let graph = @publication_host.prepared_client_graph(prepared)
  assert_eq(
    @resources.ledger_usage(ledger).attempts,
    @strategy.graph_task_count(graph),
  )
  assert_true(execution.close())
  let usage = @resources.ledger_usage(ledger)
  assert_eq(usage.held_bytes, 0L)
  assert_eq(usage.reserved_retention_bytes, 0L)
  assert_eq(usage.reserved_execution_bytes, 0L)
}

///|
test "managed source-free preparation refuses a foreign owner or changed contract original" {
  let prepared = source_free_tasks_original_union()
  let assets = @publication_host.client_local_product_assets()
  let installed = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let original = prepare_installed_managed_source_free_with_contracts(
    prepared,
    installed,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
    retained_output=true,
    provider_factory=_ => [],
  ).unwrap()
  let foreign = source_free_tasks_original_union()
  assert_false(
    installed_source_free_preparation_matches(
      original,
      Pure(foreign),
      installed,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
    ),
  )
  let independent = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  assert_false(
    installed_source_free_preparation_matches(
      original,
      Pure(prepared),
      independent,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
    ),
  )
  for
    (values, fragment, ordered) in [
      ("{}", Some(assets.fragment), assets.ordered),
      (assets.values, None, assets.ordered),
      (assets.values, Some(assets.fragment), Some("{}")),
    ] {
    assert_false(
      installed_source_free_preparation_matches(
        original,
        Pure(prepared),
        installed,
        values,
        fragment,
        ordered,
      ),
    )
  }
  assert_true(
    prepare_installed_sequence_contracts(
      "{}",
      assets.values,
      Some(assets.fragment),
      assets.ordered,
    )
    is Err(Unsupported),
  )
  // Use the independently authored Source Environment's declared identity;
  // do not retarget the historical helpers or their original failed vectors.
  guard @json.parse(source_query_original_environment) is Object(fields) &&
    fields.get("evidence_bundle_cid") is Some(String(cid)) else {
    fail("original Source Environment evidence")
  }
  let environment = @publication_host.admit_client_check_environment(
    source_query_original_environment,
    cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let source = @publication_host.prepare_effect_free_client_program(
    source_query_original_document,
    Json,
    environment,
    None,
    @publication_host.client_standard_program_preparation_limits(),
  ).unwrap()
  assert_true(
    prepare_installed_managed_source_free_with_contracts(
      source,
      installed,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
      retained_output=true,
      provider_factory=_ => [],
    )
    is Err(Unsupported),
  )
}
