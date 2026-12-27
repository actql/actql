///|
#external
pub type InstalledRegisteredSdkOptionsData

///|
extern "js" fn InstalledRegisteredSdkOptionsData::check(
  self : Self,
  validate : (
    Double,
    Double,
    Double,
    Double,
    Bool,
    Double,
    Int64,
    Int64,
    Int64,
    Int64,
    Int32,
    Int32,
    Int32,
    Int32,
  ) -> String,
) -> String =
  #| ({generation, budget, transportTimeouts: timeout}, validate) => {
  #|   const {temperature, topP, maxOutputTokens, seed} = generation;
  #|   const {maxRows, maxCalls, maxTokens, maxCostUnits, maxDurationMs} = budget;
  #|   return validate(temperature, topP, maxOutputTokens, seed ?? 0, seed !== undefined,
  #|     maxRows, maxCalls, maxTokens, maxCostUnits, maxDurationMs,
  #|     timeout?.connectMs ?? 0, timeout?.headersMs ?? 0, timeout?.bodyMs ?? 0, timeout?.callMs ?? 0);
  #| }

///|
#export_name("clientValidateInstalledRegisteredSdkOptions")
pub fn client_validate_installed_registered_sdk_options(
  options : InstalledRegisteredSdkOptionsData,
) -> String {
  options.check((
    temperature,
    top_p,
    max_output_tokens,
    seed,
    has_seed,
    rows,
    calls,
    tokens,
    cost_units,
    duration_ms,
    connect,
    headers,
    body,
    call,
  ) => {
    match
      @installed_host.validate_registered_sdk_configuration(
        {
          temperature,
          top_p,
          max_output_tokens,
          seed: if has_seed {
            Some(seed)
          } else {
            None
          },
        },
        { rows, calls, tokens, cost_units, duration_ms, },
        (connect, headers, body, call),
      ) {
      Ok(_) => ""
      Err(InvalidConfiguration) => "invalid_configuration"
      Err(MissingCallTimeout) => "missing_call_timeout"
      Err(TimeoutBudgetExceeded) => "timeout_budget_exceeded"
    }
  })
}

///|
#external
pub type InstalledRegisteredSdkGenerationData

///|
extern "js" fn InstalledRegisteredSdkGenerationData::project(
  self : Self,
  project : (String, Double, Double, Double, Double, Bool, Double) -> @installed_host.RegisteredSdkGenerationOverride,
) -> @installed_host.RegisteredSdkGenerationOverride =
  #| ({selector, temperature, topP, maxOutputTokens, seed, taskMaxOutputTokens}, project) =>
  #|   project(selector, temperature, topP, maxOutputTokens, seed ?? 0, seed !== undefined, taskMaxOutputTokens)

///|
#export_name("clientValidateInstalledRegisteredSdkGeneration")
pub fn client_validate_installed_registered_sdk_generation(
  count : Int32,
  max_tokens : Int64,
  read : (Int32) -> InstalledRegisteredSdkGenerationData,
) -> Bool {
  @installed_host.validate_registered_sdk_generation_overrides(
    count,
    max_tokens,
    index => {
      read(index).project((
        selector,
        temperature,
        top_p,
        max_output_tokens,
        seed,
        has_seed,
        ceiling,
      ) => {
        selector,
        generation: {
          temperature,
          top_p,
          max_output_tokens,
          seed: if has_seed {
            Some(seed)
          } else {
            None
          },
        },
        task_max_output_tokens: ceiling,
      })
    },
  )
}
