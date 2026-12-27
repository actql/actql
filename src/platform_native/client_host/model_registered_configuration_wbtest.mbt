///|
test "registered SDK configuration preserves finite defaults and the original amount and duration limits" {
  let generation : RegisteredSdkGenerationOptions = {
    temperature: -1.0,
    top_p: 1.0,
    max_output_tokens: 2147483647.0,
    seed: Some(-9007199254740991.0),
  }
  let budget : RegisteredSdkBudgetOptions = {
    rows: 65.0,
    calls: 9007199254740991L,
    tokens: 9007199254740991L,
    cost_units: 9007199254740991L,
    duration_ms: 400L,
  }
  assert_true(
    validate_registered_sdk_configuration(
      generation,
      budget,
      (100, 200, 300, 400),
    )
    is Ok(_),
  )
  assert_true(
    validate_registered_sdk_configuration(
      generation,
      { ..budget, rows: 9007199254740991.0, },
      (100, 200, 300, 400),
    )
    is Ok(_),
  )
  for rows in [0.0, -1.0, 64.5, 9007199254740992.0] {
    assert_true(
      validate_registered_sdk_configuration(
        generation,
        { ..budget, rows, },
        (100, 200, 300, 400),
      )
      is Err(InvalidConfiguration),
    )
  }
  assert_true(
    validate_registered_sdk_configuration(
      generation,
      budget,
      (100, 200, 300, 401),
    )
    is Err(TimeoutBudgetExceeded),
  )
  assert_true(
    validate_registered_sdk_configuration(
      generation,
      budget,
      (100, 200, 300, 0),
    )
    is Err(MissingCallTimeout),
  )
  assert_true(
    validate_registered_sdk_configuration(
      generation,
      { ..budget, tokens: 9007199254740992L, },
      (100, 200, 300, 0),
    )
    is Err(InvalidConfiguration),
  )
  assert_true(
    validate_registered_sdk_configuration(
      { ..generation, seed: Some(0.5), },
      budget,
      (100, 200, 300, 400),
    )
    is Err(InvalidConfiguration),
  )
}

///|
test "registered SDK generation overrides bind distinct selectors under the same UTF-8 and token limits" {
  let entry : RegisteredSdkGenerationOverride = {
    selector: "model",
    generation: {
      temperature: 2.0,
      top_p: 1.0,
      max_output_tokens: 6.0,
      seed: Some(-9007199254740991.0),
    },
    task_max_output_tokens: 8.0,
  }
  assert_true(validate_registered_sdk_generation_overrides(1, 8L, _ => entry))
  assert_false(validate_registered_sdk_generation_overrides(1, 7L, _ => entry))
  assert_false(validate_registered_sdk_generation_overrides(2, 8L, _ => entry))
  assert_false(
    validate_registered_sdk_generation_overrides(1, 8L, _ => {
      ..entry,
      generation: { ..entry.generation, temperature: 0.0 / -1.0, },
    }),
  )
  let read = index => {
    ..entry,
    selector: "x".repeat(254) + (index + 10).to_string(),
  }
  assert_true(validate_registered_sdk_generation_overrides(32, 8L, read))
  assert_false(validate_registered_sdk_generation_overrides(33, 8L, read))
  assert_false(
    validate_registered_sdk_generation_overrides(32, 8L, index => {
      if index == 0 {
        { ..entry, selector: "界" + "x".repeat(253) + "10", }
      } else {
        read(index)
      }
    }),
  )
}

///|
test "registered SDK default and route generation respect the exact token budget" {
  let generation : RegisteredSdkGenerationOptions = {
    temperature: 0.0,
    top_p: 1.0,
    max_output_tokens: 8.0,
    seed: None,
  }
  let budget : RegisteredSdkBudgetOptions = {
    calls: 1L,
    rows: 1.0,
    tokens: 8L,
    cost_units: 1L,
    duration_ms: 400L,
  }
  let timeouts = (100, 200, 300, 400)
  assert_true(
    validate_registered_sdk_configuration(generation, budget, timeouts) is Ok(_),
  )
  let over = { ..generation, max_output_tokens: 9.0, }
  assert_true(
    validate_registered_sdk_configuration(over, budget, timeouts)
    is Err(InvalidConfiguration),
  )
  let route : RegisteredSdkGenerationOverride = {
    selector: "budgeted",
    generation,
    task_max_output_tokens: 8.0,
  }
  assert_true(
    validate_registered_sdk_generation_overrides(1, budget.tokens, _ => route),
  )
  assert_false(
    validate_registered_sdk_generation_overrides(1, budget.tokens, _ => {
      ..route,
      generation: over,
      task_max_output_tokens: 9.0,
    }),
  )
}

///|
test "registered route checks the adapter option before the original binding" {
  let binding : RegisteredSdkRouteBinding = {
    reference: "primary",
    header: "field",
    declared_reference: "primary",
    declared_header: "field",
    declared_endpoint: "endpoint",
  }
  let option : RegisteredSdkOption = {
    value: Flag(true),
    count: 2.0,
    allowed: i => if i == 0 { Text("true") } else { Flag(true) },
  }
  let check = (count, key, entry, credential) => {
    validate_registered_sdk_route(
      "adapter",
      "model",
      "mode",
      "endpoint",
      "adapter-1",
      count,
      _ => key,
      _ => entry,
      () => Some(credential),
    )
  }
  assert_true(check(1, "mode_1", option, binding) is Ok(_))
  assert_true(check(33, "mode", option, binding) is Err(InvalidRoute))
  assert_true(check(1, "mode-1", option, binding) is Err(InvalidRoute))
  let other = { ..binding, declared_header: "other", }
  assert_true(
    check(1, "mode", { ..option, count: 1.0, }, other) is Err(UnsupportedOption),
  )
  assert_true(
    check(1, "mode", { ..option, count: 33.0, }, binding)
    is Err(UnsupportedOption),
  )
  assert_true(check(1, "mode", option, other) is Err(CredentialMismatch))
  assert_true(
    check(1, "mode", option, { ..binding, reference: "other", })
    is Err(CredentialMismatch),
  )
  assert_true(
    check(1, "mode", option, { ..binding, declared_endpoint: "other", })
    is Err(CredentialMismatch),
  )
}
