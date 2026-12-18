///|
#external
pub type InstalledRegisteredSdkAttempt

///|
#external
priv type InstalledRegisteredSdkObservation

///|
pub type InstalledRegisteredSdkPrepare = (
  String,
  String,
  String,
  @model.AdmittedStructuredModelProvider,
  (String, String, String, String, String, String, String),
  (String, Double, Double, Int64, Int64?),
  @environment.ModelResponseProfileLimits,
) -> InstalledRegisteredSdkAttempt?

///|
pub struct InstalledRegisteredSdk {
  provider_original : (String) -> String?
  prepare : InstalledRegisteredSdkPrepare
}

///|
#export_name("clientInstalledLocalRegisteredSdkSelected")
pub fn client_installed_local_registered_sdk_selected(
  selection : InstalledLocalOptionsSelection,
) -> Bool {
  selection.registered_sdk
}

///|
#export_name("clientInstallLocalRegisteredSdk")
pub fn client_install_local_registered_sdk(
  owner : InstalledLocalRuntime,
  provider_original : (String) -> String?,
  prepare : InstalledRegisteredSdkPrepare,
) -> Bool {
  guard owner.requires_registered_sdk &&
    owner.journal is Some(_) &&
    owner.registered_sdk is None &&
    owner.submission is None else {
    return false
  }
  owner.registered_sdk = Some({ provider_original, prepare, })
  true
}

///|
#export_name("clientInstalledLocalRegisteredSdkRouteMatches")
pub fn client_installed_local_registered_sdk_route_matches(
  admitted : @model.AdmittedStructuredModelProvider,
  selector : String,
  model_id : String,
  api_mode : String,
  endpoint : String,
) -> Bool {
  @model.admitted_structured_model_route_matches(admitted, {
    selector,
    model_id,
    adapter_kind: "ai-sdk",
    api_mode,
    endpoint,
  })
}

///|
extern "js" fn InstalledRegisteredSdkAttempt::poll(self : Self) -> Int32 =
  #| port => {
  #|   const item = port.poll();
  #|   if (item.kind === 'pending') return 0;
  #|   return item.kind === 'prepared' ? item.bytes : -1;
  #| }

///|
extern "js" fn InstalledRegisteredSdkAttempt::invoke(
  self : Self,
  ca : Bytes,
  connect_ms : Int32,
  headers_ms : Int32,
  body_ms : Int32,
  call_ms : Int32,
  authorize : () -> Bool,
) -> @js_async.Promise[InstalledRegisteredSdkObservation] =
  #| (port, ca, connectMs, headersMs, bodyMs, callMs, authorize) =>
  #|   port.invoke(ca, {connectMs, headersMs, bodyMs, callMs}, authorize)

///|
extern "js" fn InstalledRegisteredSdkObservation::entered(self : Self) -> Bool = "value => value.entered === true"

///|
extern "js" fn InstalledRegisteredSdkObservation::status(self : Self) -> Int32 = "value => value.raw === undefined ? 0 : value.raw.status"

///|
extern "js" fn InstalledRegisteredSdkObservation::body(self : Self) -> Bytes = "value => value.raw.body"

///|
extern "js" fn InstalledRegisteredSdkObservation::headers(
  self : Self,
) -> FixedArray[String] = "value => value.raw.headers.flatMap(([name, field]) => [name, field])"

///|
extern "js" fn InstalledRegisteredSdkObservation::complete(self : Self) -> Bool = "value => value.raw?.transportComplete === true"

///|
extern "js" fn InstalledRegisteredSdkObservation::stop(
  self : Self,
) -> (() -> Bool)? = "value => value.stopPending"

///|
extern "js" fn InstalledRegisteredSdkAttempt::confirm_saved(
  self : Self,
  receipt : @model.ModelSavedRawReceipt,
  bytes : Bytes,
) -> @js_async.Promise[Unit] = "(port, receipt, bytes) => port.confirmSaved(receipt, bytes)"

///|
extern "js" fn InstalledRegisteredSdkAttempt::read_decoded(
  self : Self,
  receipt : @model.ModelSavedRawReceipt,
  bytes : Bytes,
) -> @model.ModelSavedSdkReport? =
  #| (port, receipt, bytes) => {
  #|   const report = port.readDecoded(receipt, bytes);
  #|   if (report === undefined) return undefined;
  #|   return {_0: report.text, _1: report.finish, _2: report.inputTokens,
  #|     _3: report.outputTokens, _4: report.model, _5: report.requestId,
  #|     _6: report.finishReason, _7: report.complete, _8: report.metadataName,
  #|     _9: report.metadataValue};
  #| }

///|
extern "js" fn InstalledRegisteredSdkAttempt::cancel(self : Self) -> Unit = "port => port.cancel()"

///|
extern "js" fn InstalledRegisteredSdkAttempt::cleanup(self : Self) -> Bool = "port => port.cleanup()"

///|
fn InstalledRegisteredSdk::bind_model_port(
  self : Self,
  selected : InstalledRegisteredSdkSelection,
  profile : @environment.ModelResponseProfile,
) -> @installed_host.NativeRegisteredSdkPort {
  let limits = @environment.model_response_profile_limits(profile)
  (admitted, request, projection) => {
    guard @environment.model_task_generation_config(request.task)
      is Some(generation) else {
      return Err(@model.InvalidProvider)
    }
    let policy = (
      @environment.model_task_model_selector(request.task),
      generation.temperature,
      generation.top_p,
      generation.max_output_tokens,
      generation.seed_requested,
    )
    guard (self.prepare)(
        selected.provider,
        selected.route.selector,
        selected.credential,
        admitted,
        projection,
        policy,
        limits,
      )
      is Some(attempt) else {
      return Err(@model.InvalidProvider)
    }
    Ok({
      advance: () => {
        let bytes = attempt.poll()
        if bytes < 0 {
          return Err(@model.InvalidProvider)
        }
        if bytes == 0 {
          return Ok(None)
        }
        Ok(
          Some({
            wire_bytes: bytes.to_int64(),
            invoke: async fn(use_cid, timeouts, ca, authorize) noraise {
              installed_registered_sdk_observation(
                attempt,
                use_cid,
                timeouts,
                selected.timeouts,
                ca,
                authorize,
              )
            },
            cancel: () => attempt.cancel(),
            confirm_saved: async fn(receipt, body) noraise {
              attempt.confirm_saved(receipt, body).wait() catch {
                _ => ()
              }
            },
            read_decoded: (_, receipt, body) => {
              attempt.read_decoded(receipt, body)
            },
          }),
        )
      },
      cleanup: () => attempt.cleanup(),
    })
  }
}

///|
async fn installed_registered_sdk_observation(
  attempt : InstalledRegisteredSdkAttempt,
  use_cid : String,
  policy : @installed_host.NativeModelCooperativeHttpPolicy,
  configured : (Int32, Int32, Int32, Int32),
  ca : Bytes,
  authorize : () -> Bool,
) -> @installed_host.NativeModelCooperativeHttpObservation noraise {
  let mut authorized = false
  let (connect, headers, body, call) = configured
  let call = Int32::min(call, policy.operation_timeout_ms)
  let observed = attempt
    .invoke(
      ca,
      Int32::min(connect, policy.connect_timeout_ms),
      Int32::min(headers, call),
      Int32::min(body, call),
      call,
      () => {
        let allowed = authorize()
        if allowed {
          authorized = true
        }
        allowed
      },
    )
    .wait() catch {
      _ =>
        return {
          entered: authorized,
          receipt: None,
          transport_eof: false,
          stop_pending: Some(() => attempt.cleanup()),
        }
    }
  let status = observed.status()
  let receipt = if status == 0 {
    None
  } else {
    let headers = observed.headers()
    Some(@connector_io.Receipt::{
      use_cid,
      response: {
        accepted: @connector_io.http_status_succeeded(status),
        status,
        headers: Array::makei(headers.length() / 2, index => {
          (headers[2 * index], headers[2 * index + 1])
        }),
        body: observed.body(),
      },
    })
  }
  let stop_pending : (async () -> Bool noraise)? = observed
    .stop()
    .map(stop => () => stop())
  {
    entered: observed.entered(),
    receipt,
    transport_eof: observed.complete(),
    stop_pending,
  }
}

///|
/// Checked Project selection joined to the installed Node package ORIGINALS.
/// This owns no provider permission, delivery, or mutable executor.
pub struct InstalledRegisteredSdkSelection {
  provider : String
  credential : String
  route : @model.ResolvedStructuredModel
  binding : @publication.RunEvidenceValue
  configuration : String
  task : @environment.NormalizedPublicModelTask
  sdk : @environment.ModelResponseProfileSDK
  build_artifact : String
  timeouts : (Int32, Int32, Int32, Int32)
}

///|
fn registered_sdk_timeout(fields : Map[String, Json], name : String) -> Int32? {
  guard fields.get(name) is Some(Number(value, ..)) &&
    value >= 1.0 &&
    value <= 2147483647.0 &&
    value == value.to_int().to_double() else {
    return None
  }
  Some(value.to_int())
}

///|
fn registered_sdk_timeouts(value : Json) -> (Int32, Int32, Int32, Int32)? {
  guard value is Object(fields) &&
    registered_sdk_timeout(fields, "connectMs") is Some(connect) &&
    registered_sdk_timeout(fields, "headersMs") is Some(headers) &&
    registered_sdk_timeout(fields, "bodyMs") is Some(body) &&
    registered_sdk_timeout(fields, "callMs") is Some(call) else {
    return None
  }
  Some((connect, headers, body, call))
}

///|
fn registered_sdk_generation(value : Json) -> Json? {
  guard value is Object(fields) &&
    fields.get("temperature") is Some(temperature) &&
    fields.get("topP") is Some(top_p) &&
    fields.get("maxOutputTokens") is Some(maximum) else {
    return None
  }
  let authored : Map[String, Json] = {
    "temperature": temperature,
    "top_p": top_p,
    "max_output_tokens": maximum,
  }
  if fields.get("seed") is Some(seed) {
    authored["seed_requested"] = seed
  }
  Some(Json::object(authored))
}

///|
fn registered_sdk_model_defaults(
  default_alias : String,
  routes : Array[Json],
  registry : Map[String, Json],
) -> Json? {
  guard registry.get("dataHandlingContractWire") is Some(String(data_wire)) &&
    registry.get("generation") is Some(generation) &&
    registered_sdk_generation(generation) is Some(default_generation) else {
    return None
  }
  let data = @json.parse(data_wire) catch { _ => return None }
  let overrides : Map[String, (Json, Json)] = Map([])
  if registry.get("modelGeneration") is Some(Array(authored)) {
    for item in authored {
      guard item is Object(fields) &&
        fields.get("selector") is Some(String(candidate_selector)) &&
        fields.get("taskMaxOutputTokens") is Some(ceiling) &&
        registered_sdk_generation(item) is Some(generation) &&
        !overrides.contains(candidate_selector) else {
        return None
      }
      overrides[candidate_selector] = (generation, ceiling)
    }
  }
  let models : Array[Json] = Array(capacity=routes.length())
  for route in routes {
    guard route is Object(fields) &&
      fields.get("selector") is Some(String(candidate_selector)) else {
      return None
    }
    let model : Map[String, Json] = {
      "model": Json::string(candidate_selector),
      "data_handling": data,
      "generation_config": default_generation,
    }
    if overrides.get(candidate_selector) is Some((generation, ceiling)) {
      overrides.remove(candidate_selector)
      model["generation_config"] = generation
      model["max_task_output_tokens"] = ceiling
    }
    models.push(Json::object(model))
  }
  guard overrides.is_empty() else { return None }
  Some({ "default_model": default_alias, "models": Json::array(models) })
}

///|
fn registered_sdk_bound_configuration(
  provider : String,
  default_alias : String,
  routes : Array[Json],
  registry : Map[String, Json],
) -> Json? {
  guard registered_sdk_model_defaults(default_alias, routes, registry)
    is Some(defaults) &&
    registry.get("transportTimeouts") is Some(timeouts) else {
    return None
  }
  let structured : Map[String, Json] = Map([])
  for route in routes {
    guard route is Object(fields) &&
      fields.get("selector") is Some(String(candidate_selector)) &&
      fields.get("modelId") is Some(model) &&
      fields.get("apiMode") is Some(mode) &&
      fields.get("endpoint") is Some(endpoint) &&
      fields.get("providerOptions") is Some(options) &&
      fields.get("structuredCapability") is Some(capability) &&
      !structured.contains(candidate_selector) else {
      return None
    }
    let bound : Map[String, Json] = {
      "model_id": model,
      "api_mode": mode,
      "endpoint": endpoint,
      "provider_options": options,
      "structured_capability": capability,
    }
    if fields.get("credential") is Some(credential) {
      bound["registered_credential"] = credential
    }
    structured[candidate_selector] = Json::object(bound)
  }
  Some({
    "provider_id": provider,
    "adapter_kind": "ai-sdk",
    "transport_timeouts": timeouts,
    "model_defaults": defaults,
    "structured_routes": Json::object(structured),
  })
}

///|
pub fn InstalledRegisteredSdk::select_model_in_original_read(
  self : Self,
  journal : @installed_host.NativeLocalJournalCapture,
  checked : @environment.ModelTaskContract,
  limits : @environment.ModelTaskLimits,
) -> Result[
  InstalledRegisteredSdkSelection,
  @installed_host.NativeLocalAdoptionIssue,
] {
  let (name, _, task_cid) = @environment.model_task_identity(checked)
  let task = journal
    .read_registered_model_project_in_original_read()
    .bind(project => project.select_task_in_original_read(journal, name, limits))
  task.bind(task => {
    guard task.route() is Some((provider, explicit_model)) &&
      provider == @environment.model_task_connector(checked) else {
      return Err(CustodyLost)
    }
    guard (self.provider_original)(provider) is Some(wire) else {
      return Err(CustodyLost)
    }
    // The already captured package recipe stays borrowed. Charge the existing
    // bounded parser and writer on the original Host Read before opening it.
    let bodies = limits.bodies
    if wire.length() > bodies.max_bytes {
      return Err(ConfigurationLimit)
    }
    let parse = @host.client_project_model_environment_read_inventory(wire).bind(
      @execution.preparation_representation_cost,
    )
    guard parse is Some(bytes) &&
      journal.fund_saved_result_read_metadata(bytes, bytes) else {
      return Err(ConfigurationLimit)
    }
    let descriptor = @json.parse(wire) catch { _ => return Err(Encoding) }
    guard descriptor is Object(registry) &&
      registry.get("providerId") == Some(Json::string(provider)) &&
      registry.get("routes") is Some(Array(routes)) &&
      registry.get("transportTimeouts").bind(registered_sdk_timeouts)
      is Some(timeouts) &&
      registry.get("defaultSelector") is Some(String(default_alias)) else {
      return Err(CustodyLost)
    }
    let selector = @environment.model_task_model_selector(checked)
    guard (explicit_model is None || explicit_model == Some(selector)) &&
      routes
      .iter()
      .find_first(route => {
        route is Object(fields) &&
        fields.get("selector") == Some(Json::string(selector))
      })
      is Some(Object(chosen)) &&
      chosen.get("modelId") is Some(String(model_id)) &&
      chosen.get("apiMode") is Some(String(api_mode)) &&
      chosen.get("endpoint") is Some(String(endpoint)) &&
      chosen.get("credential") is Some(Object(credential)) &&
      credential.get("reference") is Some(String(reference)) &&
      task.credential(provider, selector, reference)
      is Some((_, current_credential)) &&
      chosen.get("sdkPackage") is Some(String(package_name)) &&
      chosen.get("sdkVersion") is Some(String(version)) &&
      chosen.get("sdkArtifactCid") is Some(String(sdk_artifact)) &&
      chosen.get("adapterArtifactCid") is Some(String(build_artifact)) &&
      chosen.get("lockArtifactCid") is Some(String(lock_artifact_cid)) &&
      registered_sdk_bound_configuration(
        provider, default_alias, routes, registry,
      )
      is Some(config) else {
      return Err(CustodyLost)
    }
    let installation : Json = {
      "provider_id": provider,
      "implementation": "@actql/provider-ai-sdk",
      "builder_artifact_cid": build_artifact,
      "lock_artifact_cid": lock_artifact_cid,
      "sdk_entry_artifact_cid": sdk_artifact,
    }
    let contract : Json = {
      "provider_id": provider,
      "required": ["model_defaults", "adapter_kind", "structured_routes"],
      "transport": "undici-serial-sdk",
    }
    guard @host.prepare_client_model_provider_originals(
        installation.stringify(),
        contract.stringify(),
        config.stringify(),
        bodies.max_bytes,
        bodies.max_nodes,
        bodies.max_depth,
        limits.max_work,
      )
      is Ok((revision, _, contract, _, configuration, _)) &&
      @host.read_client_model_provider_defaults(
        provider,
        revision,
        contract,
        configuration,
        bodies,
        limits.max_work,
      )
      is Ok(defaults) &&
      task.normalize(defaults, limits) is Ok(normalized) &&
      @environment.normalized_public_model_task_materials(normalized).1 ==
      task_cid else {
      return Err(CustodyLost)
    }
    Ok({
      provider,
      credential: current_credential,
      route: { selector, model_id, adapter_kind: "ai-sdk", api_mode, endpoint, },
      binding: @host.client_model_provider_defaults_binding(defaults),
      configuration,
      task: normalized,
      sdk: { package_name, version, interface: "v4", lock_artifact_cid, },
      build_artifact,
      timeouts,
    })
  })
}

///|
/// Both initial and restored Work borrow the same admitted Project Task and
/// physical SDK binding. This API performs no write or caller-side selection.
pub fn InstalledLocalRuntime::select_registered_model_in_original_read(
  self : Self,
  occurrence : @host.ClientInferOccurrence,
  limits : @environment.ModelTaskLimits,
) -> Result[
  (InstalledRegisteredSdk, InstalledRegisteredSdkSelection)?,
  @installed_host.NativeLocalAdoptionIssue,
] {
  guard self.journal is Some(journal) else { return Err(CustodyLost) }
  match self.registered_sdk {
    None if !self.requires_registered_sdk => Ok(None)
    None => Err(CustodyLost)
    Some(sdk) => {
      guard @host.client_infer_occurrence_original_task(occurrence)
        is Some(checked) else {
        return Err(CustodyLost)
      }
      sdk
      .select_model_in_original_read(journal, checked, limits)
      .map(selected => Some((sdk, selected)))
    }
  }
}

///|
/// Borrow the already admitted Task profile and policy for both first execution
/// and cold resume. A self-consistent profile for a different installed SDK
/// cannot borrow this provider's physical operation.
pub fn InstalledRegisteredSdk::bind_model_original(
  self : Self,
  selected : InstalledRegisteredSdkSelection,
  response : @environment.ModelResponseProfile,
  profile : @environment.ModelResponseProfileInstallation,
  policy_file : String,
  dependencies : @environment.SingleAttemptModelDependencies,
) -> Result[
  @installed_host.NativeRegisteredSdkModelRecovery,
  @installed_host.NativeLocalAdoptionIssue,
] {
  guard profile.sdk == Some(selected.sdk) &&
    profile.build_artifact_cid == selected.build_artifact &&
    profile.validator_artifact_cid == selected.build_artifact else {
    return Err(CustodyLost)
  }
  Ok({
    original: {
      binding: selected.binding,
      configuration_wire: selected.configuration,
      route: selected.route,
      response,
      profile,
      policy_file,
      credential_file: None,
    },
    dependencies,
    port: Some(self.bind_model_port(selected, response)),
  })
}

///|
fn InstalledLocalRuntime::prepare_registered_model_materials(
  self : Self,
  occurrence : @host.ClientInferOccurrence,
  limits : @environment.ModelTaskLimits,
  saved~ : @environment.ModelExecutionContract? = None,
) -> Result[
  (
    @environment.ModelExecutionContract,
    @installed_host.NativeRegisteredSdkModelRecovery,
  )?,
  InstalledLocalSubmissionIssue,
] {
  guard self.journal is Some(journal) else { return Err(Configuration) }
  self
  .select_registered_model_in_original_read(occurrence, limits)
  .map_err(issue => InstalledLocalSubmissionIssue::Journal(issue))
  .bind(selected => {
    guard selected is Some((sdk, original)) else { return Ok(None) }
    journal
    .read_registered_model_materials_in_original_read(
      occurrence,
      original.provider,
      limits,
      saved~,
    )
    .map_err(issue => ModelWork(Transport(issue)))
    .bind(materials => {
      let codec = if original.route.api_mode == "responses" {
        "actql/openai-responses-envelope"
      } else {
        "actql/registered-sdk-output"
      }
      let profile : @environment.ModelResponseProfileInstallation = {
        builder_id: "actql/registered-sdk",
        builder_revision: "1",
        codec_id: codec,
        codec_revision: "1",
        build_artifact_cid: original.build_artifact,
        sdk: Some(original.sdk),
        endpoint: original.route.endpoint,
        http_method: "POST",
        streaming: false,
        validator_id: codec,
        validator_revision: "1",
        validator_artifact_cid: original.build_artifact,
        completion_basis: "generation_finish",
      }
      sdk
      .bind_model_original(
        original,
        materials.response,
        profile,
        materials.policy_file,
        materials.dependencies,
      )
      .map_err(issue => InstalledLocalSubmissionIssue::Journal(issue))
      .map(registered => Some((materials.execution, registered)))
    })
  })
}
