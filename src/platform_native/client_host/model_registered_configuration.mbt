///|
/// Authored registration DATA. The selected Task's generation and execution
/// policy still come from the adopted configuration and original Run.
pub(all) struct RegisteredSdkGenerationOptions {
  temperature : Double
  top_p : Double
  max_output_tokens : Double
  seed : Double?
}

///|
pub(all) struct RegisteredSdkBudgetOptions {
  rows : Double
  calls : Int64
  tokens : Int64
  cost_units : Int64
  duration_ms : Int64
}

///|
pub(all) enum RegisteredSdkConfigurationIssue {
  InvalidConfiguration
  MissingCallTimeout
  TimeoutBudgetExceeded
}

///|
fn registered_sdk_positive_i32(value : Double) -> Bool {
  value >= 1.0 && value <= 2147483647.0 && value.trunc() == value
}

///|
fn registered_sdk_generation_options_valid(
  generation : RegisteredSdkGenerationOptions,
) -> Bool {
  !generation.temperature.is_nan() &&
  !generation.temperature.is_inf() &&
  !generation.top_p.is_nan() &&
  !generation.top_p.is_inf() &&
  registered_sdk_positive_i32(generation.max_output_tokens) &&
  (match generation.seed {
    None => true
    Some(seed) =>
      seed >= -9007199254740991.0 &&
      seed <= 9007199254740991.0 &&
      seed.trunc() == seed
  })
}

///|
fn registered_sdk_budget_amount(amount : Int64) -> Bool {
  amount >= 1L && amount <= 9007199254740991L
}

///|
pub fn validate_registered_sdk_configuration(
  generation : RegisteredSdkGenerationOptions,
  budget : RegisteredSdkBudgetOptions,
  timeouts : (Int32, Int32, Int32, Int32),
) -> Result[Unit, RegisteredSdkConfigurationIssue] {
  guard registered_sdk_generation_options_valid(generation) &&
    budget.rows >= 1.0 &&
    budget.rows <= 9007199254740991.0 &&
    budget.rows.trunc() == budget.rows &&
    registered_sdk_budget_amount(budget.calls) &&
    registered_sdk_budget_amount(budget.tokens) &&
    generation.max_output_tokens.to_int64() <= budget.tokens &&
    registered_sdk_budget_amount(budget.cost_units) &&
    registered_sdk_budget_amount(budget.duration_ms) else {
    return Err(InvalidConfiguration)
  }
  let (connect, headers, body, call) = timeouts
  guard call > 0 else { return Err(MissingCallTimeout) }
  guard connect.to_int64() <= budget.duration_ms &&
    headers.to_int64() <= budget.duration_ms &&
    body.to_int64() <= budget.duration_ms &&
    call.to_int64() <= budget.duration_ms else {
    return Err(TimeoutBudgetExceeded)
  }
  Ok(())
}

///|
pub(all) struct RegisteredSdkGenerationOverride {
  selector : String
  generation : RegisteredSdkGenerationOptions
  task_max_output_tokens : Double
}

///|
pub fn validate_registered_sdk_generation_overrides(
  count : Int32,
  max_tokens : Int64,
  read : (Int32) -> RegisteredSdkGenerationOverride,
) -> Bool {
  guard count >= 1 && count <= 64 else { return false }
  let selectors : Map[String, Bool] = Map([])
  let mut remaining = 8192
  for index in 0..<count {
    let entry = read(index)
    let generation = entry.generation
    guard @startup.insert_registered_sdk_name(selectors, entry.selector) &&
      registered_sdk_generation_options_valid(generation) &&
      generation.temperature >= 0.0 &&
      generation.temperature <= 2.0 &&
      !(generation.temperature == 0.0 && 1.0 / generation.temperature < 0.0) &&
      generation.top_p > 0.0 &&
      generation.top_p <= 1.0 &&
      registered_sdk_positive_i32(entry.task_max_output_tokens) &&
      entry.task_max_output_tokens >= generation.max_output_tokens &&
      entry.task_max_output_tokens.to_int64() <= max_tokens else {
      return false
    }
    remaining -= @utf8.encode(entry.selector).length()
    guard remaining >= 0 else { return false }
  }
  true
}

///|
pub fn validate_registered_sdk_provider_batch(
  count : Int32,
  provider : (Int32) -> String,
) -> Bool {
  guard @startup.startup_registered_sdk_route_budget(count, 0) > 0 else {
    return false
  }
  let names : Map[String, Bool] = Map([])
  for index in 0..<count {
    guard @startup.insert_registered_sdk_name(names, provider(index)) else {
      return false
    }
  }
  true
}

///|
pub fn registered_sdk_secret_limit(
  provider : String,
  contract_wire : String,
  requested : Double?,
) -> Int32? {
  guard @startup.registered_sdk_name_valid(provider) &&
    contract_wire.length() > 0 &&
    contract_wire.length() <= 4096 else {
    return None
  }
  let limit = requested.unwrap_or(4096.0)
  guard registered_sdk_positive_i32(limit) && limit <= 4096.0 else {
    return None
  }
  Some(limit.to_int())
}
