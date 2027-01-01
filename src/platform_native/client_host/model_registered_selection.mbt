///|
/// Checked Project selection joined to the installed Node package ORIGINALS.
/// This owns no provider permission, delivery, or mutable executor.
priv struct NativeRegisteredSdkSelection {
  provider : String
  route : @model.ResolvedStructuredModel
  binding : @publication.RunEvidenceValue
  configuration : String
  sdk : @environment.ModelResponseProfileSDK
  build_artifact : String
}

///|
fn registered_sdk_timeout(fields : Map[String, Json], name : String) -> Int32? {
  guard fields.get(name) is Some(Number(value, ..)) &&
    registered_sdk_positive_i32(value) else {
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
/// Only a valid current registration can prove that a saved selector left.
/// A missing original or an inconsistent project is still a custody failure.
fn registered_sdk_selected_route(
  routes : Array[Json],
  selector : String,
  default_alias : String,
  recovering : Bool,
) -> Result[Map[String, Json], NativeClientModelHttpIssue] {
  let mut default_present = false
  for route in routes {
    guard route is Object(fields) &&
      fields.get("selector") is Some(String(name)) else {
      return Err(Original(CustodyLost))
    }
    if name == selector {
      return Ok(fields)
    }
    if name == default_alias {
      default_present = true
    }
  }
  if recovering && default_present {
    Err(SavedSelectorUnavailable)
  } else {
    Err(Original(CustodyLost))
  }
}

///|
fn select_registered_sdk_model_in_original_read(
  journal : NativeLocalJournalCapture,
  checked : @environment.ModelTaskContract,
  limits : @environment.ModelTaskLimits,
  provider_original : (String) -> String?,
  saved : @environment.ModelExecutionContract?,
) -> Result[NativeRegisteredSdkSelection, NativeClientModelHttpIssue] {
  let (name, _, task_cid) = @environment.model_task_identity(checked)
  let task = journal
    .read_registered_model_project_in_original_read()
    .bind(project => project.select_task_in_original_read(journal, name, limits))
  task
  .map_err(issue => NativeClientModelHttpIssue::Original(issue))
  .bind(task => {
    guard task.route() is Some((provider, explicit_model)) &&
      provider == @environment.model_task_connector(checked) else {
      return Err(Original(CustodyLost))
    }
    guard provider_original(provider) is Some(wire) else {
      return Err(Original(CustodyLost))
    }
    // The already captured package recipe stays borrowed. Charge the existing
    // bounded parser and writer on the original Host Read before opening it.
    let bodies = limits.bodies
    if wire.length() > bodies.max_bytes {
      return Err(Original(ConfigurationLimit))
    }
    let parse = @host.client_project_model_environment_read_inventory(wire).bind(
      @execution.preparation_representation_cost,
    )
    guard parse is Some(bytes) &&
      journal.fund_saved_result_read_metadata(bytes, bytes) else {
      return Err(Original(ConfigurationLimit))
    }
    let descriptor = @json.parse(wire) catch {
      _ => return Err(Original(Encoding))
    }
    guard descriptor is Object(registry) &&
      registry.get("providerId") == Some(Json::string(provider)) &&
      registry.get("routes") is Some(Array(routes)) &&
      registry.get("transportTimeouts").bind(registered_sdk_timeouts) is Some(_) &&
      registry.get("defaultSelector") is Some(String(default_alias)) else {
      return Err(Original(CustodyLost))
    }
    let selector = @environment.model_task_model_selector(checked)
    guard (explicit_model is None || explicit_model == Some(selector)) &&
      registered_sdk_bound_configuration(
        provider, default_alias, routes, registry,
      )
      is Some(config) else {
      return Err(Original(CustodyLost))
    }
    let chosen = match
      registered_sdk_selected_route(
        routes,
        selector,
        default_alias,
        saved is Some(_),
      ) {
      Ok(fields) => fields
      Err(issue) => return Err(issue)
    }
    guard chosen.get("modelId") is Some(String(model_id)) &&
      chosen.get("apiMode") is Some(String(api_mode)) &&
      chosen.get("endpoint") is Some(String(endpoint)) &&
      chosen.get("credential") is Some(Object(credential)) &&
      credential.get("reference") is Some(String(reference)) &&
      task.credential(provider, selector, reference) is Some(_) &&
      chosen.get("sdkPackage") is Some(String(package_name)) &&
      chosen.get("sdkVersion") is Some(String(version)) &&
      chosen.get("sdkArtifactCid") is Some(String(sdk_artifact)) &&
      chosen.get("adapterArtifactCid") is Some(String(build_artifact)) &&
      chosen.get("lockArtifactCid") is Some(String(lock_artifact_cid)) else {
      return Err(Original(CustodyLost))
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
      is Ok(defaults) else {
      return Err(Original(CustodyLost))
    }
    match task.normalize(defaults, limits) {
      Ok(normalized) if @environment.normalized_public_model_task_materials(
          normalized,
        ).1 ==
        task_cid => ()
      Err({ kind: SelectedModelOutputLimit(cid), .. }) if saved is None &&
        cid == task_cid => return Err(RegisteredTaskOutputLimit)
      _ => return Err(Original(CustodyLost))
    }
    Ok({
      provider,
      route: { selector, model_id, adapter_kind: "ai-sdk", api_mode, endpoint, },
      binding: @host.client_model_provider_defaults_binding(defaults),
      configuration,
      sdk: { package_name, version, interface: "v4", lock_artifact_cid, },
      build_artifact,
    })
  })
}

///|
/// Borrow the already admitted Task profile and policy for both first execution
/// and cold resume. A self-consistent profile for a different installed SDK
/// cannot borrow this provider's physical operation.
fn native_registered_model_original(
  selected : NativeRegisteredSdkSelection,
  response : @environment.ModelResponseProfile,
  profile : @environment.ModelResponseProfileInstallation,
  policy_file : String,
) -> Result[NativeRegisteredSdkModelOriginal, NativeLocalAdoptionIssue] {
  guard profile.sdk == Some(selected.sdk) &&
    profile.build_artifact_cid == selected.build_artifact &&
    profile.validator_artifact_cid == selected.build_artifact else {
    return Err(CustodyLost)
  }
  Ok({
    binding: selected.binding,
    configuration_wire: selected.configuration,
    route: selected.route,
    response,
    profile,
    policy_file,
    credential_file: None,
  })
}

///|
fn NativeLocalJournalCapture::select_registered_model_execution_original(
  self : Self,
  task : @environment.ModelTaskContract,
  limits : @environment.ModelTaskLimits,
  provider_original : ((String) -> String?)?,
  saved : @environment.ModelExecutionContract?,
) -> Result[
  (
    NativeLocalRegisteredModelMaterials,
    NativeRegisteredSdkSelection,
    NativeRegisteredSdkModelOriginal,
  )?,
  NativeClientModelHttpIssue,
] {
  self
  .read_registered_model_task_materials_in_original_read(task, limits, saved)
  .bind(materials => {
    guard materials is Some(materials) else { return Ok(None) }
    guard provider_original is Some(provider) else {
      return Err(ForeignOriginal)
    }
    select_registered_sdk_model_in_original_read(
      self,
      materials.task,
      limits,
      provider,
      saved,
    ).bind(original => {
      let codec = @model.registered_sdk_response_codec_id(
        original.route.api_mode,
      )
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
      native_registered_model_original(
        original,
        materials.response,
        profile,
        materials.policy_file,
      )
      .map_err(issue => NativeClientModelHttpIssue::Original(issue))
      .map(registered => Some((materials, original, registered)))
    })
  })
}

///|
/// Check the same registered recipe, route, and response profile as admission.
/// The original Read lends metadata without opening the provider port.
pub fn NativeLocalJournalCapture::select_registered_model_execution_in_original_read(
  self : Self,
  task : @environment.ModelTaskContract,
  limits : @environment.ModelTaskLimits,
  provider_original : ((String) -> String?)?,
) -> Result[@environment.ModelExecutionContract?, NativeClientModelHttpIssue] {
  self
  .select_registered_model_execution_original(
    task,
    limits,
    provider_original,
    None,
  )
  .bind(selected => {
    guard selected is Some((materials, _, original)) else { return Ok(None) }
    let execution = materials.execution
    self
    .with_original_journal_queries((_, queries) => {
      prepare_registered_sdk_structured_model_capability(
        queries.operation_access(),
        task,
        original,
        {
          record_headers: 0L,
          reference_slots: 0L,
          scalar_words: 0L,
          owned_utf16_units: 0L,
          owned_wire_bytes: 0L,
        },
      ).map(prepared => {
        prepared.bind(pair => {
          @model.check_structured_model_selection(
            pair.1,
            original.route,
            execution,
            original.profile,
          )
          .map(_ => Some(execution))
          .map_err(registered_sdk_structured_model_issue)
        })
      })
    })
    .map_err(issue => NativeClientModelHttpIssue::Original(issue))
    .bind(result => result)
  })
}

///|
/// Install physical provider access into the same packaged Runtime once.
pub fn NativeLocalPackagedRuntime::install_registered_model_transport(
  self : Self,
  ports : NativeRegisteredSdkPorts,
) -> Bool {
  guard self.ready && !self.closed && self.registered_model_transport is None else {
    return false
  }
  self.registered_model_transport = Some(ports)
  true
}

///|
pub fn NativeLocalPackagedRuntime::registered_model_provider_original(
  self : Self,
) -> ((String) -> String?)? {
  self.registered_model_transport.map(ports => ports.provider_original)
}

///|
fn NativeLocalJournalCapture::registered_model_recovery_selector(
  self : Self,
  runtime : NativeLocalPackagedRuntime,
) -> (NativeLocalPackagedRuntime, NativeRegisteredModelRecoverySelector)? {
  guard runtime.registered_model_transport is Some(_) else { return None }
  Some(
    (
      runtime,
      (graph, limits, lend_transport) => {
        self
        .prepare_registered_model_materials_in_original_read(
          runtime,
          graph.occurrence,
          limits,
          lend_transport~,
          saved=Some(@host.client_infer_plan_graph_execution_contract(graph)),
        )
        .map(selected => selected.map(value => value.1))
      },
    ),
  )
}

///|
pub fn NativeLocalJournalCapture::prepare_registered_model_materials_in_original_read(
  self : Self,
  runtime : NativeLocalPackagedRuntime,
  occurrence : @host.ClientInferOccurrence,
  limits : @environment.ModelTaskLimits,
  lend_transport~ : Bool,
  saved~ : @environment.ModelExecutionContract? = None,
) -> Result[
  (@environment.ModelExecutionContract, NativeRegisteredSdkModelRecovery)?,
  NativeClientModelHttpIssue,
] {
  guard @host.client_infer_occurrence_original_task(occurrence) is Some(task) else {
    return Err(ForeignOriginal)
  }
  let physical = runtime.registered_model_transport
  self
  .select_registered_model_execution_original(
    task,
    limits,
    physical.map(sdk => sdk.provider_original),
    saved,
  )
  .bind(selected => {
    guard selected is Some((materials, selected, original)) else {
      return Ok(None)
    }
    guard physical is Some(sdk) else { return Err(ForeignOriginal) }
    let port = if lend_transport {
      Some(
        (sdk.model_port)(
          selected.provider,
          selected.route.selector,
          @environment.model_response_profile_limits(materials.response),
        ),
      )
    } else {
      None
    }
    Ok(
      Some(
        (
          materials.execution,
          { original, dependencies: materials.dependencies, port, },
        ),
      ),
    )
  })
}
