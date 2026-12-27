///|
#external
pub type InstalledRegisteredSdkOptionsData

///|
extern "js" fn InstalledRegisteredSdkOptionsData::check(
  self : Self,
  validate : (
    String,
    String,
    Double,
    Bool,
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
  #| ({providerId, dataHandlingContractWire, maxSecretBytes, generation, budget, transportTimeouts: timeout}, validate) => {
  #|   const {temperature, topP, maxOutputTokens, seed} = generation;
  #|   const {maxRows, maxCalls, maxTokens, maxCostUnits, maxDurationMs} = budget;
  #|   return validate(providerId, dataHandlingContractWire, maxSecretBytes ?? 0, maxSecretBytes != null,
  #|     temperature, topP, maxOutputTokens, seed ?? 0, seed !== undefined,
  #|     maxRows, maxCalls, maxTokens, maxCostUnits, maxDurationMs,
  #|     timeout?.connectMs ?? 0, timeout?.headersMs ?? 0, timeout?.bodyMs ?? 0, timeout?.callMs ?? 0);
  #| }

///|
#export_name("clientValidateInstalledRegisteredSdkOptions")
pub fn client_validate_installed_registered_sdk_options(
  options : InstalledRegisteredSdkOptionsData,
  accept_secret_limit : (Int32) -> Unit,
) -> String {
  options.check((
    provider,
    contract_wire,
    requested,
    supplied,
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
    guard @installed_host.registered_sdk_secret_limit(
        provider,
        contract_wire,
        if supplied {
          Some(requested)
        } else {
          None
        },
      )
      is Some(limit) else {
      return "invalid_configuration"
    }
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
      Ok(_) => {
        accept_secret_limit(limit)
        ""
      }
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

///|
#external
pub type InstalledRegisteredSdkRouteData

///|
#external
priv type RegisteredSdkOptionScalar

///|
extern "js" fn RegisteredSdkOptionScalar::project(
  self : Self,
  flag : (Bool) -> @installed_host.RegisteredSdkOptionValue,
  number : (Double) -> @installed_host.RegisteredSdkOptionValue,
  text : (String) -> @installed_host.RegisteredSdkOptionValue,
  unsupported : @installed_host.RegisteredSdkOptionValue,
) -> @installed_host.RegisteredSdkOptionValue =
  #| (value, flag, number, text, unsupported) => {
  #|   switch (typeof value) {
  #|     case "boolean": return flag(value);
  #|     case "number": return number(value);
  #|     case "string": return text(value);
  #|     default: return unsupported;
  #|   }
  #| }

///|
fn RegisteredSdkOptionScalar::value(
  self : Self,
) -> @installed_host.RegisteredSdkOptionValue {
  self.project(b => Flag(b), n => Number(n), s => Text(s), Unsupported)
}

///|
extern "js" fn InstalledRegisteredSdkRouteData::check(
  self : Self,
  validate : (String, String, String, String, String, Int32, (Int32) -> String) -> String,
) -> String =
  #| ({sdkProvider, modelId, apiMode, endpoint, namespace, count, key}, validate) =>
  #|   validate(sdkProvider, modelId, apiMode, endpoint, namespace, count, key)

///|
extern "js" fn InstalledRegisteredSdkRouteData::option(
  self : Self,
  index : Int32,
  capture : (
    RegisteredSdkOptionScalar,
    Double,
    (Int32) -> RegisteredSdkOptionScalar,
  ) -> @installed_host.RegisteredSdkOption,
) -> @installed_host.RegisteredSdkOption =
  #| (data, index, capture) => {
  #|   const {value, allowed} = data.option(index);
  #|   return capture(value, allowed.length, i => allowed[i]);
  #| }

///|
extern "js" fn InstalledRegisteredSdkRouteData::binding(
  self : Self,
  capture : (String, String, String, String, String) -> @installed_host.RegisteredSdkRouteBinding?,
  absent : @installed_host.RegisteredSdkRouteBinding?,
) -> @installed_host.RegisteredSdkRouteBinding? =
  #| (data, capture, absent) => {
  #|   const pair = data.binding();
  #|   return pair === undefined ? absent : capture(pair.source.reference, pair.source.header,
  #|     pair.declared.reference, pair.declared.header, pair.declared.endpoint);
  #| }

///|
#export_name("clientValidateInstalledRegisteredSdkRoute")
pub fn client_validate_installed_registered_sdk_route(
  data : InstalledRegisteredSdkRouteData,
) -> String {
  data.check((provider, model, mode, endpoint, option_namespace, count, key) => {
    match
      @installed_host.validate_registered_sdk_route(
        provider,
        model,
        mode,
        endpoint,
        option_namespace,
        count,
        key,
        i => {
          data.option(i, (value, count, allowed) => {
            value: value.value(),
            count,
            allowed: j => allowed(j).value(),
          })
        },
        () => {
          data.binding(
            (a, b, c, d, e) => {
              Some({
                reference: a,
                header: b,
                declared_reference: c,
                declared_header: d,
                declared_endpoint: e,
              })
            },
            None,
          )
        },
      ) {
      Ok(_) => ""
      Err(InvalidRoute) => "InvalidInstalledModelSdkInstallation"
      Err(UnsupportedOption) => "UnsupportedInstalledModelSdkOption"
      Err(CredentialMismatch) => "RegisteredSdkCredentialMismatch"
    }
  })
}

///|
#export_name("clientValidateInstalledRegisteredSdkBatch")
pub fn client_validate_installed_registered_sdk_batch(
  count : Int32,
  read : (Int32) -> String,
) -> Bool {
  @installed_host.validate_registered_sdk_provider_batch(count, read)
}
