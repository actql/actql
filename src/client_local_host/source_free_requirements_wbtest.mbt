///|
fn source_free_requirements_prepared(
  sql~ : String? = None,
) -> @publication_host.PreparedClientProgram raise {
  let assets = @publication_host.client_local_product_assets()
  guard @json.parse(assets.environment) is Object(fields) &&
    fields.get("evidence_bundle_cid") is Some(String(cid)) else {
    fail("packaged Environment evidence missing")
  }
  let environment = @publication_host.admit_client_check_environment(
    assets.environment,
    cid,
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  if sql is Some(text) {
    let context = @frontend.bind_query_context([], cid).unwrap()
    let original = @frontend.lower(text, @frontend.Sql, Some(context)).unwrap()
    return @publication_host.prepare_parsed_effect_free_client_program(
      original.program.unwrap(),
      environment,
      None,
      @publication_host.client_standard_program_preparation_limits(),
    ).unwrap()
  }
  @publication_host.prepare_effect_free_client_program(
    "{\"version\":\"actql/0.1\",\"id\":\"source-free-requirements\",\"stages\":[{\"id\":\"source\",\"inputs\":{},\"steps\":[{\"values\":{\"schema\":{\"id\":{\"type\":\"number\",\"nullable\":false}},\"rows\":[{\"id\":1},{\"id\":2}]},\"as\":\"selected\"}],\"results\":{\"rows\":{\"from\":\"selected\",\"fields\":[\"id\"]}}}],\"results\":{\"answer\":{\"from\":{\"stage\":\"source\",\"result\":\"rows\"}}}}",
    Json,
    environment,
    None,
    @publication_host.client_standard_program_preparation_limits(),
  ).unwrap()
}

///|
test "source-free preparation refuses two competing retained originals" {
  let prepared = source_free_requirements_prepared()
  let assets = @publication_host.client_local_product_assets()
  let asset_contracts = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let requirements = prepare_source_free_local_requirements(
    prepared,
    asset_contracts,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let preparation = prepare_installed_managed_source_free_with_contracts(
    prepared,
    asset_contracts,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
    retained_output=true,
    provider_factory=_ => [],
  ).unwrap()
  let ledger = @resources.create_ledger(requirements.maximum_limits()).unwrap()
  assert_true(
    open_checked_local_host(
      prepared,
      None,
      asset_contracts,
      assets.values,
      1L,
      0L,
      0L,
      0L,
      fragment_body=Some(assets.fragment),
      ordered_body=assets.ordered,
      retained_output=true,
      acquisition_ledger=Some(ledger),
      requirements=Some(requirements),
      source_free_preparation=Some(preparation),
    )
    is None,
  )
  let usage = @resources.ledger_usage(ledger)
  assert_eq(usage.attempts, 0)
  assert_eq(usage.held_bytes, 0L)
  assert_eq(usage.reserved_retention_bytes, 0L)
  assert_eq(usage.reserved_execution_bytes, 0L)
}

///|
// Real checked Program and Local provider, with a nominal Resource Ledger.
// This is not Native physical backing, Account or durable Run admission.
test "source-free requirements keep maximum allowances separate and execute the same prepared rows" {
  let prepared = source_free_requirements_prepared()
  let assets = @publication_host.client_local_product_assets()
  let asset_contracts = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let quote = prepare_source_free_local_requirements(
    prepared,
    asset_contracts,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let maximum = quote.maximum_limits()
  assert_eq(maximum.retained_bytes, 200000000L)
  assert_eq(maximum.execution_bytes, 536870912L)
  let required = quote.simultaneous_limits().unwrap()
  assert_true(required.retained_bytes > 0L)
  assert_true(required.retained_bytes < maximum.retained_bytes)
  assert_true(required.execution_bytes > required.retained_bytes)
  assert_true(required.execution_bytes < maximum.execution_bytes)
  assert_eq(required.attempts, maximum.attempts)
  assert_eq(required.holdings, maximum.holdings)
  assert_eq(required.transfer_bytes, maximum.transfer_bytes)
  let ledger = @resources.create_ledger(required).unwrap()
  let setup = open_source_free_local_retained_host_on_ledger(
    prepared,
    ledger,
    asset_contracts,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
    requirements=Some(quote),
  ).unwrap()
  let execution = match
    execute_source_free_local_tasks_guarded(setup, 64, 100000, () => true) {
    Ok(value) => value
    Err(original) => {
      retry_local_values_execution_failure_cleanup(original) |> ignore
      fail("quoted original Local execution refused")
    }
  }
  assert_eq(execution.rows().unwrap(), ["{\"id\":1}", "{\"id\":2}"])
  assert_true(execution.close())
  assert_eq(@resources.ledger_usage(ledger).reserved_execution_bytes, 0L)
}

///|
test "source-free requirements cannot select a different preparation or installed input" {
  let prepared = source_free_requirements_prepared()
  let assets = @publication_host.client_local_product_assets()
  let asset_contracts = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let quote = prepare_source_free_local_requirements(
    prepared,
    asset_contracts,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let foreign = source_free_requirements_prepared()
  assert_true(
    quote.matches(
      prepared,
      asset_contracts,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
    ),
  )
  assert_false(
    quote.matches(
      foreign,
      asset_contracts,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
    ),
  )
  let ledger = @resources.create_ledger(quote.maximum_limits()).unwrap()
  assert_true(
    open_source_free_local_retained_host_on_ledger(
      foreign,
      ledger,
      asset_contracts,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
      requirements=Some(quote),
    )
    is None,
  )
  assert_true(
    open_source_free_local_retained_host_on_ledger(
      prepared,
      ledger,
      asset_contracts,
      "{}",
      Some(assets.fragment),
      assets.ordered,
      requirements=Some(quote),
    )
    is None,
  )
  assert_eq(@resources.ledger_usage(ledger).attempts, 0)
  assert_eq(@resources.ledger_usage(ledger).reserved_execution_bytes, 0L)
}

///|
test "original multi-task UNION preserves its finite facility with prepared requirements" {
  let prepared = source_free_tasks_original_union()
  let graph = @publication_host.prepared_client_graph(prepared)
  let task_count = @strategy.graph_task_count(graph)
  assert_true(task_count > 1)
  let assets = @publication_host.client_local_product_assets()
  let asset_contracts = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let quote = prepare_source_free_local_requirements(
    prepared,
    asset_contracts,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let required = quote.simultaneous_limits().unwrap()
  let maximum = quote.maximum_limits()
  // A conservative upper bound is not a new supported-Program restriction.
  // Above the old facility, keep its existing actual allocation/OOM behavior.
  let selected = if required.retained_bytes <= maximum.retained_bytes &&
    required.execution_bytes <= maximum.execution_bytes {
    required
  } else {
    maximum
  }
  let ledger = @resources.create_ledger(selected).unwrap()
  let setup = open_source_free_local_retained_host_on_ledger(
    prepared,
    ledger,
    asset_contracts,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
    requirements=Some(quote),
  ).unwrap()
  let execution = match
    execute_source_free_local_tasks_guarded(setup, 64, 100000, () => true) {
    Ok(value) => value
    Err(original) => {
      retry_local_values_execution_failure_cleanup(original) |> ignore
      fail("original multi-task execution refused its simultaneous reservation")
    }
  }
  assert_eq(execution.rows().unwrap(), ["{\"n\":1}", "{\"n\":2}"])
  assert_eq(@resources.ledger_usage(ledger).attempts, task_count)
  assert_true(execution.close())
  assert_eq(@resources.ledger_usage(ledger).reserved_execution_bytes, 0L)
}

///|
// Exercise the public lowering's multi-step task, rather than a Values-only
// Program. Its installed Relation provider retains child scratch as well as
// the outer sequence, before any Resource reservation or physical start.
test "source-free SQL chain quotes its installed provider and rejects one byte short" {
  let prepared = source_free_requirements_prepared(sql=Some("SELECT 1 AS x"))
  let assets = @publication_host.client_local_product_assets()
  let asset_contracts = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let quote = prepare_source_free_local_requirements(
    prepared,
    asset_contracts,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let required = quote.simultaneous_limits().unwrap()
  let ledger = @resources.create_ledger(required).unwrap()
  let setup = open_source_free_local_retained_host_on_ledger(
    prepared,
    ledger,
    asset_contracts,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
    requirements=Some(quote),
  ).unwrap()
  let run = @host_driver.dispatch_driver_run(
    @builtin.configured_host_driver(setup),
  )
  let installed = @builtin.configured_local_module(
    @builtin.configured_host_modules(setup),
  ).unwrap()
  let available : Array[@local_driver.LocalManagedAvailableOutput[Int32]] = []
  let dispatch = @local_driver.prepare_local_managed_dispatch_with_outputs(
      installed,
      available,
      @strategy.captured_next_managed_obligations(run, 100000).unwrap(),
      0L,
    )
    .unwrap()
    .unwrap()
  let (_, startup) = @local_driver.local_managed_dispatch_site_capacity(
    dispatch,
  ).unwrap()
  assert_true(startup > 0L && startup <= required.execution_bytes)
  let execution = match
    execute_source_free_local_tasks_guarded(setup, 64, 100000, () => true) {
    Ok(value) => value
    Err(original) => {
      retry_local_values_execution_failure_cleanup(original) |> ignore
      fail("quoted SQL task refused its installed provider")
    }
  }
  assert_eq(execution.rows().unwrap(), ["{\"x\":1}"])
  assert_true(execution.close())
  assert_eq(@resources.ledger_usage(ledger).reserved_execution_bytes, 0L)
  let short = @resources.create_ledger({
    ..required,
    // The whole-Run quote is a conservative sufficient bound, not a minimum.
    // Refuse one byte below the SAME selected task's actual startup quote.
    execution_bytes: startup - 1L,
  }).unwrap()
  let short_setup = open_source_free_local_retained_host_on_ledger(
    prepared,
    short,
    asset_contracts,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
    requirements=Some(quote),
  ).unwrap()
  let failure = match
    execute_source_free_local_tasks_guarded(short_setup, 64, 100000, () => true) {
    Err(original) => original
    Ok(unexpected) => {
      unexpected.close() |> ignore
      fail("one-byte-short original task unexpectedly started")
    }
  }
  assert_true(
    local_values_execution_failure_issue(failure)
    is Driver(
      @local_driver.Execution(@strategy.Physical(@resources.ExecutionLimit)),
    ),
  )
  assert_true(retry_local_values_execution_failure_cleanup(failure))
  assert_eq(@resources.ledger_usage(short).attempts, 0)
  assert_eq(@resources.ledger_usage(short).reserved_execution_bytes, 0L)
}

///|
test "Wasm publication retains its phase guards and the exact original checked row plan" {
  let prepared = source_free_requirements_prepared()
  let assets = @publication_host.client_local_product_assets()
  let contracts = prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let original = prepare_source_free_local_requirements(
    prepared,
    contracts,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let projection = original.wasm_publication_limits(prepared).unwrap()
  // Independent two-row, one Number field named id: the conservative scalar
  // wire is 30 + 2 * (3 + 6 * 2 + 29); the canonical schema is 41 bytes.
  assert_eq(projection.max_rows, 2)
  assert_eq(projection.max_result_fields, 1)
  assert_eq(projection.max_result_mapping_work, 3)
  assert_eq(projection.max_result_order_work, 2)
  assert_eq(projection.max_result_workspace_entries, 100)
  assert_eq(projection.payload_wire.max_bytes, 118)
  assert_eq(projection.logical_wire.max_bytes, 118)
  assert_eq(projection.schema.max_bytes, 41)
  // These are independent Wasm formatter guards, not Node's profile or the
  // evaluator's value-node demand and not a new resource grant.
  assert_eq(projection.values.max_nodes, 10000)
  assert_eq(projection.values.max_text_bytes, 65536)
  assert_eq(projection.values.max_work, 100000)
  assert_eq(projection.payload_wire.max_nodes, 100000)
  assert_true(
    original.wasm_publication_limits(source_free_requirements_prepared())
    is None,
  )
}
