///|
fn runtime_result_contracts() -> ClientInstalledSequenceContracts {
  let assets = @publication_host.client_local_product_assets()
  prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
}

///|
test "runtime requirements Result retains checked originals and Option compatibility" {
  let assets = @publication_host.client_local_product_assets()
  let prepared = source_free_requirements_prepared()
  let contracts = runtime_result_contracts()
  let result = prepare_source_free_runtime_requirements_result(
    prepared,
    contracts,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  assert_true(physical_equal(result.prepared, prepared))
  assert_true(physical_equal(result.registry, contracts))
  assert_true(
    result.matches(
      prepared,
      contracts,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
    ),
  )
  assert_eq(result.maximum_limits().attempts, 1)
  assert_true(result.simultaneous_limits() is None)
  let legacy = prepare_source_free_runtime_requirements(
    prepared,
    contracts,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  assert_true(
    legacy.matches(
      prepared,
      contracts,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
    ),
  )
  assert_eq(legacy.maximum_limits(), result.maximum_limits())
}

///|
test "runtime requirements Result preserves the original sequence selection refusal" {
  let assets = @publication_host.client_local_product_assets()
  let prepared = source_free_requirements_prepared()
  let contracts = runtime_result_contracts()
  // An equal-looking replacement body is not the original installed binding.
  let changed_values = assets.values + " "
  assert_true(
    prepare_source_free_runtime_requirements_result(
      prepared,
      contracts,
      changed_values,
      Some(assets.fragment),
      assets.ordered,
    )
    is Err(SequencePreparation(Unsupported)),
  )
  assert_true(
    prepare_source_free_runtime_requirements(
      prepared,
      contracts,
      changed_values,
      Some(assets.fragment),
      assets.ordered,
    )
    is None,
  )
}

///|
test "legacy simultaneous demand stays distinct from runtime Result selection" {
  let assets = @publication_host.client_local_product_assets()
  let prepared = source_free_requirements_prepared()
  let contracts = runtime_result_contracts()
  let legacy = prepare_source_free_local_requirements(
    prepared,
    contracts,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  assert_true(legacy.simultaneous_limits() is Some(_))
  assert_true(
    legacy.matches(
      prepared,
      contracts,
      assets.values,
      Some(assets.fragment),
      assets.ordered,
    ),
  )
}

///|
test "runtime requirements accept the per-operation node quote for an equal join over 10000 rows" {
  let keys = Array::makei(100, index => "{\"key\":\{index % 10}}").join(",")
  let numbers = Array::makei(100, index => "{\"sequence\":\{index}}").join(",")
  let field = "{\"type\":\"number\",\"nullable\":false}"
  let extra_fields = Array::makei(8, index => "\"other\{index}\":\{field}").join(
    ",",
  )
  let extra_values = Array::makei(8, index => "\"other\{index}\":0").join(",")
  let dimension = Array::makei(10, index => {
    "{\"lookup\":\{index},\"stamp\":100,\{extra_values}}"
  }).join(",")
  let document =
    $|{"version":"actql/0.1","id":"equal-join-requirements","stages":[{"id":"main","inputs":{},"steps":[
    $|{"as":"keys","values":{"schema":{"key":\{field}},"rows":[\{keys}]}},
    $|{"as":"numbers","values":{"schema":{"sequence":\{field}},"rows":[\{numbers}]}},
    $|{"as":"expanded","from":"keys","cross_join":{"with":"numbers","select":{"key":"left.key","sequence":"right.sequence"}}},
    $|{"as":"dimension","values":{"schema":{"lookup":\{field},"stamp":\{field},\{extra_fields}},"rows":[\{dimension}]}},
    $|{"as":"matched","from":"expanded","join":{"kind":"inner","with":"dimension","on":[{"left":"key","right":"lookup"}],"select":{"key":"left.key","sequence":"left.sequence"}}}],
    $|"results":{"rows":{"from":"matched","fields":["key","sequence"]}}}],
    $|"results":{"answer":{"from":{"stage":"main","result":"rows"}}}}
  let prepared = runtime_requirements_union_prepared(source_json=Some(document))
  let assets = @publication_host.client_local_product_assets()
  let requirements = prepare_source_free_runtime_requirements_result(
    prepared,
    runtime_result_contracts(),
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let scalar = requirements.capacity_plan.scalar_demand.unwrap()
  let observed = requirements.capacity_plan.value_node_demand.unwrap()
  println(
    "scalar \{scalar.value_nodes}, per-operation \{observed.nodes}, rows \{scalar.rows}",
  )
  assert_true(observed.nodes < scalar.value_nodes)
  // The checked shape remains available to the planner, but the owned
  // runtime accounts for actual values instead of enforcing the shape quote.
  assert_true(requirements.capacity_plan.values.max_nodes > observed.nodes)
  assert_eq(requirements.maximum_limits().retained_bytes, 536870912L)
}
