///|
pub(all) enum NativeClientModelHttpIssue {
  ForeignOriginal
  Original(NativeLocalAdoptionIssue)
  Library(NativeLocalModelHttpIssue)
  Execution(@host.ClientInferPlanGraphIssue)
  Dependencies(@environment.ModelDependencyIssue)
  RegisteredModelUnsupported
  RegisteredTaskOutputLimit
  ExecutionNotSelected
  SavedSelectorUnavailable
  Egress(@host.ClientInferEgressIssue)
  Dispatch(@model.ModelExecutionIssue)
  RawPolicy(@host.ClientModelRawCaptureIssue)
  Raw(@model.ModelRawCaptureSaveIssue)
  RawStore(NativeClientModelRawIssue)
  Http(@http.NativeHttpIssue)
}

///|
fn native_model_egress_refusal(
  issue : @host.ClientInferEgressIssue,
) -> @connector.ModelInputEgressRefusal? {
  match issue {
    UnknownClassification => Some(UnknownDataClassification)
    ClassificationDenied | RegionDenied | RetentionDenied | TrainingDenied =>
      Some(DataPolicyDenied)
    ForeignOwner
    | MissingObservation
    | ChangedObservation
    | InputPolicyUnavailable => None
  }
}

///|
fn native_model_egress_refusal_code(
  refusal : @connector.ModelInputEgressRefusal,
) -> String {
  match refusal {
    UnknownDataClassification => "ACTQL_E_EGRESS_PROVENANCE_UNKNOWN"
    DataPolicyDenied => "ACTQL_E_EGRESS_POLICY_DENIED"
  }
}

///|
/// A refusal is final only while preparing the original submission.
pub fn NativeClientModelHttpIssue::preparation_refusal_problem(
  self : Self,
) -> (String, String)? {
  // The selected Task's explicit limit is independent of Source visibility.
  // Keep this proof on the submitted intent even without a Check observation.
  if self is RegisteredTaskOutputLimit {
    return Some((@host.client_authored_query_input_problem, "invalid_input"))
  }
  let code = match self {
    ExecutionNotSelected => Some("ClientProgramUnsupported")
    RawPolicy(ForeignPolicy) => Some("ACTQL_E_DISPATCH_PREPARATION_UNAVAILABLE")
    RegisteredModelUnsupported =>
      Some("InstalledModelStructuredModelUnsupported")
    _ => self.egress_refusal_code()
  }
  code.map(value => (value, @host.client_submit_problem_classification(value)))
}

///|
pub fn NativeClientModelHttpIssue::egress_refusal_code(self : Self) -> String? {
  match self {
    Egress(issue) =>
      native_model_egress_refusal(issue).map(native_model_egress_refusal_code)
    _ => None
  }
}

///|
// One Client and one consumed Entry. The Native command uses its existing
// outer loop to pump the socket on the Read which owns the Library. Core
// callbacks only register custody, observe the result or request local stop.
struct NativeClientModelHttpCall {
  capture : NativeLocalJournalCapture
  request : @model.ModelRequest
  prepared : @model.PreparedModelHttpChatRequest
  raw_registration : @host.ClientModelRawCaptureRegistration
  scratch : NativeModelReadScratch
  endpoint : String
  post_headers : @http.ProjectedJsonPostHeaders
  credential : @filesystem.PrivateFileProjection
  expires_at : Int64
  wire : Bytes
  mut original : @model.ModelPhysicalCall?
  mut next_in_runtime : NativeClientModelHttpCall?
  mut client : @http.Client?
  mut client_create_failure : @http.NativeHttpClientCreateFailure?
  mut cancelled : Bool
  mut started : Bool
  mut start_refusal : NativeClientModelHttpIssue?
  mut advancing : Bool
  mut stop_scope_pending : Bool
  transfer_sizes : FixedArray[Int64]
  mut response : @http.NativeHttpResponse?
  mut raw : @model.ModelRawCaptureSave?
  mut raw_store : NativeClientModelRawCapture?
  mut outcome : @model.ModelPhysicalCallPoll?
}

///|
priv enum NativeModelHttpCredential {
  ProjectedCredential(@filesystem.PrivateFileProjection)
  RestoreCredential(NativeModelHttpConfiguration, Int32)
}

///|
struct NativeModelHttpInstallation {
  capture : NativeLocalJournalCapture
  runtime : NativeLocalPackagedRuntime
  execution : @environment.ModelExecutionContract
  implementation : @model.ModelProvider
  binding : @publication.RunEvidenceValue
  provider : @model.AdmittedStructuredModelProvider
  response : @environment.ModelResponseProfile
  profile : @environment.ModelResponseProfileInstallation
  post_headers : @http.ProjectedJsonPostHeaders?
  mut credential : NativeModelHttpCredential?
  run_policy : NativeModelHttpRunPolicy
  cooperative : NativeModelCooperativeTransport?
}

///|
/// Locators for the nonsecret originals in the already adopted settings.
/// The credential remains the original private file chosen by the setting.
pub(all) struct NativeModelHttpConfigurationFiles {
  setting : String
  installation_revision : String
  configuration_contract : String
  response_profile : String
}

///|
struct NativeModelHttpExecution {
  configuration : NativeModelHttpConfiguration
  occurrence : @host.ClientInferOccurrence
  contract : @environment.ModelExecutionContract
  dependencies : @environment.SingleAttemptModelDependencies
}

///|
/// The exact Common contract to use for this occurrence's Request Graph.
pub fn NativeModelHttpExecution::execution_contract(
  self : Self,
) -> @environment.ModelExecutionContract {
  self.contract
}

///|
/// Borrow the Provider binding of the same adopted configuration. A resumed
/// claim can compare it before choosing whether any transport is needed.
fn NativeModelHttpExecution::resume_provider_original(
  self : Self,
  capture : NativeLocalJournalCapture,
  graph : @host.ClientInferPlanGraph,
) -> Result[@publication.RunEvidenceValue, NativeClientModelHttpIssue] {
  guard physical_equal(self.configuration.capture, capture) &&
    physical_equal(self.occurrence, graph.occurrence) &&
    physical_equal(
      self.contract,
      @host.client_infer_plan_graph_execution_contract(graph),
    ) else {
    return Err(ForeignOriginal)
  }
  capture
  .with_current_adoption_material_in_original_read((host, _, _) => {
    guard physical_equal(host.session.settings, self.configuration.settings) else {
      return Err(CustodyLost)
    }
    Ok(
      @host.client_model_provider_defaults_binding(self.configuration.defaults),
    )
  })
  .map_err(issue => Original(issue))
}

///|
// Checked configuration DATA borrowed by Task normalization and installation.
// It retains the one existing adoption and the exact canonical Provider.
struct NativeModelHttpConfiguration {
  capture : NativeLocalJournalCapture
  settings : NativeLocalConfigurationSelection
  setting : NativeLocalSelectedFile
  provider_file : NativeLocalSelectedFile
  selected : NativeLocalPreparationInstallationSelection
  defaults : @host.ClientModelProviderDefaults
  provider_wire : String
  route : @model.ResolvedStructuredModel
  response : @environment.ModelResponseProfile
  execution_file : String?
  policy_file : String?
}

///|
/// The same configured defaults used by the later physical admission.
pub fn NativeModelHttpConfiguration::provider_defaults(
  self : Self,
) -> @host.ClientModelProviderDefaults {
  self.defaults
}

///|
/// Return the Task identity from the admitted Response Profile.
pub fn NativeModelHttpConfiguration::task_cid(self : Self) -> String {
  @environment.model_response_profile_task_cid(self.response)
}

///|
/// The Project declares a provider kind. The admitted installation owns the
/// mode and the credential reference used by that provider.
pub fn NativeModelHttpConfiguration::matches_project_provider(
  self : Self,
  kind : String,
) -> Bool {
  native_model_http_provider_matches(self.route.api_mode, kind)
}

///|
fn native_model_http_provider_matches(api_mode : String, kind : String) -> Bool {
  @model.portable_model_http_mode(api_mode)
  .map(mode => mode.route().project_provider_kind == kind)
  .unwrap_or(false)
}

///|
/// Check the declared Task against this same installation's route and profile.
pub fn NativeModelHttpConfiguration::matches_project_task(
  self : Self,
  task : @environment.NormalizedPublicModelTask,
) -> Bool {
  @environment.normalized_public_model_task_matches_response_profile(
    task,
    self.response,
    self.route.selector,
  )
}

///|
fn NativeLocalJournalCapture::require_model_http_runtime_in_original_read(
  self : NativeLocalJournalCapture,
  runtime : NativeLocalPackagedRuntime,
  transport~ : Bool = true,
) -> Result[Unit, NativeClientModelHttpIssue] {
  if self.check_original_read_lifetime() is Err(issue) {
    return Err(Original(issue))
  }
  guard self.original_resources is Some(original) &&
    runtime.original_resources is Some(pair) &&
    physical_equal(pair, original.pair) &&
    runtime.original_read is Some((host, read)) &&
    physical_equal(host, original.host) &&
    physical_equal(read, original.read) &&
    runtime.ready &&
    !runtime.closed else {
    return Err(ForeignOriginal)
  }
  if transport && runtime.command_model_http_member is None {
    return Err(Library(Unavailable))
  }
  Ok(())
}

///|
fn NativeLocalJournalCapture::require_loaded_model_http_in_original_read(
  self : NativeLocalJournalCapture,
  runtime : NativeLocalPackagedRuntime,
) -> Result[NativeLocalLoadedModelHttp, NativeClientModelHttpIssue] {
  self
  .require_model_http_runtime_in_original_read(runtime)
  .bind(_ => {
    guard runtime.model_http_load is Some(Ok(loaded)) && !loaded.stopping else {
      return Err(ForeignOriginal)
    }
    Ok(loaded)
  })
}

///|
/// Read the adopted nonsecret Provider originals before Task normalization.
/// The existing Read funds these Common readers and the retained selection.
pub fn NativeLocalJournalCapture::read_model_http_configuration_in_original_read(
  self : NativeLocalJournalCapture,
  files : NativeModelHttpConfigurationFiles,
  provider_id : String,
  response_profile_cid : String,
  limits : @environment.ModelTaskLimits,
  execution_file~ : String? = None,
  policy_file~ : String? = None,
) -> Result[NativeModelHttpConfiguration, NativeClientModelHttpIssue] {
  self
  .with_current_adoption_material_in_original_read((host, _, operations) => {
    let adopted = host.session.settings
    let settings = adopted.files
    guard settings.iter().find_first(file => file.name == files.setting)
      is Some(file) else {
      return Err(CustodyLost)
    }
    guard @model.portable_model_http_configuration_construction_extent(
        file.body.length(),
        8192,
        16,
        4,
      )
      is Some(setting_working) else {
      return Err(ConfigurationLimit)
    }
    // The decoder returns the two names and the selected record. Its indexed
    // tree, source, key maps and closed-object checks stay in this peak.
    if fund_native_model_http_configuration(
        operations,
        {
          record_headers: 3L,
          reference_slots: 2L,
          scalar_words: 0L,
          owned_utf16_units: Int32::min(256, file.body.length()).to_int64(),
          owned_wire_bytes: 0L,
        },
        setting_working,
      )
      is Err(issue) {
      return Err(issue)
    }
    guard local_preparation_installation_selection(file.body) is Ok(selected) &&
      settings.iter().find_first(file => file.name == selected.provider_file)
      is Some(provider_file) &&
      settings
      .iter()
      .find_first(file => file.name == files.installation_revision)
      is Some(revision_file) &&
      settings
      .iter()
      .find_first(file => file.name == files.configuration_contract)
      is Some(contract_file) &&
      settings.iter().find_first(file => file.name == files.response_profile)
      is Some(response_file) &&
      !settings.any(candidate => candidate.name == selected.credential_file) &&
      selected.credential_file != host.session.source_name else {
      return Err(CustodyLost)
    }
    for selection in [execution_file, policy_file] {
      if selection is Some(name) &&
        (
          name == file.name ||
          name == provider_file.name ||
          name == revision_file.name ||
          name == contract_file.name ||
          name == response_file.name ||
          !settings.any(candidate => candidate.name == name)
        ) {
        return Err(CustodyLost)
      }
    }
    if policy_file is Some(_) && policy_file == execution_file {
      return Err(CustodyLost)
    }
    let bodies = limits.bodies
    let p = provider_file.body.length()
    let r = revision_file.body.length()
    let c = contract_file.body.length()
    if p > 65536 || r == 0 || r > 65536 || c == 0 || c > 65536 {
      return Err(ConfigurationLimit)
    }
    guard @model.portable_model_http_configuration_construction_extent(
        provider_file.body.length(),
        bodies.max_bytes,
        bodies.max_nodes,
        bodies.max_depth,
      )
      is Some(provider_working) else {
      return Err(ConfigurationLimit)
    }
    // The route holder and its parser strings survive while the same body is
    // read as canonical wire for the Common binding and selected defaults.
    let route_bound : @execution.PreparationRepresentationUnits = {
      record_headers: 5L,
      reference_slots: 6L,
      scalar_words: 0L,
      owned_utf16_units: p.to_int64(),
      owned_wire_bytes: 0L,
    }
    guard @execution.compose_preparation_representation([
        provider_working, route_bound,
      ])
      is Some(route_working) else {
      return Err(ConfigurationLimit)
    }
    if fund_native_model_http_configuration(
        operations,
        {
          ..route_bound,
          record_headers: 0L,
          reference_slots: 0L,
          owned_utf16_units: 0L,
        },
        route_working,
      )
      is Err(issue) {
      return Err(issue)
    }
    guard @model.read_portable_model_http_chat_file_route(
        provider_file.body,
        provider_id,
        revision_file.content_cid,
        contract_file.content_cid,
        response_profile_cid,
        selected.credential_file,
        bodies,
      )
      is Some(route) else {
      return Err(CustodyLost)
    }
    let route_retained = {
      ..route_bound,
      owned_utf16_units: route.selector.length().to_int64() +
      route.model_id.length().to_int64() +
      route.api_mode.length().to_int64() +
      route.endpoint.length().to_int64(),
    }
    let wire_retained : @execution.PreparationRepresentationUnits = {
      ..route_retained,
      record_headers: route_retained.record_headers + 1L,
      owned_utf16_units: route_retained.owned_utf16_units + p.to_int64(),
    }
    // The selected route stays live alongside the Provider wire and the peer
    // UTF8 strings. Only the route and the Provider wire escape this phase.
    guard @execution.compose_preparation_representation([
        route_retained,
        native_model_http_utf8_configuration_working(
          provider_file.body,
          revision_file.body,
          contract_file.body,
        ),
      ])
      is Some(wire_working) else {
      return Err(ConfigurationLimit)
    }
    if fund_native_model_http_configuration(
        operations, wire_retained, wire_working,
      )
      is Err(issue) {
      return Err(issue)
    }
    let (wire, revision, contract) = (
      @utf8.decode(provider_file.body),
      @utf8.decode(revision_file.body),
      @utf8.decode(contract_file.body),
    ) catch {
      _ => return Err(Encoding)
    }
    guard @host.client_model_provider_defaults_construction_extent(
        provider_id, revision, contract, wire, bodies,
      )
      is Some(defaults_working) &&
      @host.client_model_provider_defaults_retained_bound(
        p,
        Int32::min(p, bodies.max_nodes),
        16384,
      )
      is Some(defaults_retained) else {
      return Err(ConfigurationLimit)
    }
    let defaults_phase = native_model_http_metadata_units(defaults_working)
    if fund_native_model_http_configuration(
        operations,
        native_model_http_metadata_units(defaults_retained),
        {
          ..defaults_phase,
          record_headers: defaults_phase.record_headers + 2L,
          owned_utf16_units: defaults_phase.owned_utf16_units +
          revision.length().to_int64() +
          contract.length().to_int64(),
        },
      )
      is Err(issue) {
      return Err(issue)
    }
    guard @host.read_client_model_provider_defaults(
        provider_id,
        revision,
        contract,
        wire,
        bodies,
        limits.max_work,
      )
      is Ok(defaults) else {
      return Err(CustodyLost)
    }
    let response = match
      read_original_model_response_profile(
        response_file, response_profile_cid, limits, operations,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    Ok({
      capture: self,
      settings: adopted,
      setting: file,
      provider_file,
      selected,
      defaults,
      provider_wire: wire,
      route,
      response,
      execution_file,
      policy_file,
    })
  })
  .map_err(issue => NativeClientModelHttpIssue::Original(issue))
}

///|
fn read_original_model_response_profile(
  file : NativeLocalSelectedFile,
  cid : String,
  limits : @environment.ModelTaskLimits,
  operations : NativeClientJournalOperationAccess,
) -> Result[@environment.ModelResponseProfile, NativeLocalAdoptionIssue] {
  let bodies = limits.bodies
  guard native_model_http_profile_construction(file.body, bodies)
    is Some((retained, working)) else {
    return Err(ConfigurationLimit)
  }
  fund_native_model_http_configuration(operations, retained, working).bind(_ => {
    @environment.read_model_response_profile(
      file.body,
      cid,
      bodies,
      limits.max_work,
    ).map_err(_ => CustodyLost)
  })
}

///|
/// Persist the selected file projections in one explicit adoption transaction.
/// Model preparation restores each projection through its read-only entry.
pub fn NativeLocalJournalCapture::adopt_model_http_configurations_in_original_read(
  self : NativeLocalJournalCapture,
  configurations : Array[NativeModelHttpConfiguration],
) -> Result[Unit, NativeLocalAdoptionIssue] {
  if configurations.is_empty() || self.session.existing_only {
    return Err(CustodyLost)
  }
  let written = Ref(false)
  self.with_current_adoption_material_in_original_read(
    (host, _, operations) => {
      let settings = host.session.settings
      if configurations.length() > settings.files.length() {
        return Err(InvalidInput)
      }
      for index, configuration in configurations {
        if !physical_equal(configuration.capture, self) ||
          !physical_equal(settings, configuration.settings) {
          return Err(CustodyLost)
        }
        for prior in 0..<index {
          if configurations[prior].setting.name == configuration.setting.name {
            return Err(InvalidInput)
          }
        }
      }
      host.journal
      .transaction_with_reads(
        () => {
          for configuration in configurations {
            match
              host.installation_original_locked(
                configuration.setting,
                configuration.provider_file,
                configuration.selected,
                true,
                () => {
                  self.check_original_read_lifetime().map_err(_ => CustodyLost)
                },
                capture=Some(self),
                operations~,
              ) {
              Ok(_) => ()
              Err(issue) => return Err(issue)
            }
          }
          Ok(())
        },
        reads=Some(operations.reads),
      )
      .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
    },
    installation_written=Some(written),
  )
}

///|
fn[A] NativeLocalJournalCapture::with_original_model_http_task(
  self : Self,
  configuration : NativeModelHttpConfiguration,
  task : @environment.ModelTaskContract,
  read : (NativeLocalSelectedFile, NativeClientJournalOperationAccess) -> Result[
    Result[A, NativeClientModelHttpIssue],
    NativeLocalAdoptionIssue,
  ],
) -> Result[A, NativeClientModelHttpIssue] {
  guard physical_equal(configuration.capture, self) &&
    @environment.model_task_identity(task).2 == configuration.task_cid() else {
    return Err(ForeignOriginal)
  }
  self
  .with_current_adoption_material_in_original_read((host, _, operations) => {
    guard physical_equal(host.session.settings, configuration.settings) else {
      return Err(CustodyLost)
    }
    // Only an omitted selection on this adopted Task proves unavailability.
    // A missing selected file or failure to return the Read is not a refusal.
    guard configuration.execution_file is Some(name) else {
      return Ok(Err(NativeClientModelHttpIssue::ExecutionNotSelected))
    }
    guard configuration.settings.files
      .iter()
      .find_first(file => file.name == name)
      is Some(materials) else {
      return Err(CustodyLost)
    }
    read(materials, operations)
  })
  .map_err(issue => NativeClientModelHttpIssue::Original(issue))
  .bind(value => value)
}

///|
/// Check the selected Task's adopted execution and dependencies before any
/// transport or credential is opened.
pub fn NativeLocalJournalCapture::check_original_model_http_task_in_original_read(
  self : Self,
  task : @environment.ModelTaskContract,
  configurations : Array[NativeModelHttpConfiguration],
  limits : @environment.ModelTaskLimits,
) -> Bool {
  guard select_native_model_http_task_configuration(task, configurations)
    is Some(index) else {
    return false
  }
  self.with_original_model_http_task(configurations[index], task, (
    materials,
    operations,
  ) => {
    read_original_model_execution_materials(
      materials,
      task,
      limits,
      operations,
      None,
    ).map(result => result.map(_ => ()))
  })
  is Ok(_)
}

///|
/// Bind nonsecret material from this same adoption to the checked occurrence.
/// The existing Common readers own Task identity and dependency verification.
pub fn NativeLocalJournalCapture::prepare_model_http_execution_in_original_read(
  self : NativeLocalJournalCapture,
  configuration : NativeModelHttpConfiguration,
  occurrence : @host.ClientInferOccurrence,
  limits : @environment.ModelTaskLimits,
  original~ : NativeModelHttpExecution? = None,
  saved~ : @environment.ModelExecutionContract? = None,
) -> Result[NativeModelHttpExecution, NativeClientModelHttpIssue] {
  guard @host.client_infer_occurrence_original_task(occurrence) is Some(task) else {
    return Err(ForeignOriginal)
  }
  self.with_original_model_http_task(configuration, task, (
    materials,
    operations,
  ) => {
    if original is Some(original) {
      if !physical_equal(original.configuration, configuration) {
        return Ok(Err(NativeClientModelHttpIssue::ForeignOriginal))
      }
      let contract = saved.unwrap_or(original.contract)
      let needs_binding = !physical_equal(contract, original.contract)
      // Share the parsed dependency bodies and fund the occurrence wrapper
      // plus the dependency binding when the checked contract was reopened.
      let binding : @execution.PreparationRepresentationUnits = {
        record_headers: if needs_binding {
          2L
        } else {
          1L
        },
        reference_slots: if needs_binding {
          10L
        } else {
          4L
        },
        scalar_words: 0L,
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      }
      let working = {
        ..binding,
        record_headers: 32L,
        reference_slots: 44L,
        scalar_words: 24L,
      }
      if fund_native_model_http_configuration(operations, binding, working)
        is Err(issue) {
        return Err(issue)
      }
      guard @host.client_infer_occurrences_share_model_execution(
        original.occurrence,
        occurrence,
        original.contract,
      ) else {
        return Ok(Err(NativeClientModelHttpIssue::ForeignOriginal))
      }
      if self.check_original_read_lifetime() is Err(issue) {
        return Err(issue)
      }
      guard @environment.single_attempt_model_dependencies_for_execution(
          original.dependencies,
          contract,
        )
        is Some(dependencies) else {
        return Ok(
          Err(NativeClientModelHttpIssue::Execution(@host.ForeignExecution)),
        )
      }
      return Ok(Ok({ ..original, occurrence, contract, dependencies, }))
    }
    read_original_model_execution_materials(
      materials, task, limits, operations, saved,
    ).map(result => {
      result.map(pair => {
        let (contract, dependencies) = pair
        { configuration, occurrence, contract, dependencies, }
      })
    })
  })
}

///|
fn read_original_model_execution_materials(
  materials : NativeLocalSelectedFile,
  task : @environment.ModelTaskContract,
  limits : @environment.ModelTaskLimits,
  operations : NativeClientJournalOperationAccess,
  saved : @environment.ModelExecutionContract?,
) -> Result[
  Result[
    (
      @environment.ModelExecutionContract,
      @environment.SingleAttemptModelDependencies,
    ),
    NativeClientModelHttpIssue,
  ],
  NativeLocalAdoptionIssue,
] {
  let bodies = limits.bodies
  guard @model.portable_model_http_configuration_construction_extent(
      materials.body.length(),
      bodies.max_bytes,
      bodies.max_nodes,
      bodies.max_depth,
    )
    is Some(bundle_peak) else {
    return Err(ConfigurationLimit)
  }
  if fund_native_model_http_configuration(
      operations,
      {
        record_headers: 0L,
        reference_slots: 0L,
        scalar_words: 0L,
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      },
      bundle_peak,
    )
    is Err(issue) {
    return Err(issue)
  }
  guard @model.read_portable_model_http_execution_wires(materials.body, bodies)
    is Some((cid, execution, prompt, retry, backoff)) else {
    return Err(CustodyLost)
  }
  guard native_model_http_execution_construction(
      [execution, prompt, retry, backoff],
      materials.body.length(),
      bodies,
    )
    is Some((retained, working)) else {
    return Err(ConfigurationLimit)
  }
  if fund_native_model_http_configuration(operations, retained, working)
    is Err(issue) {
    return Err(issue)
  }
  Ok(
    @environment.read_model_execution_contract(
      task,
      @utf8.encode(execution),
      cid,
      bodies,
      limits.max_work,
    )
    .map_err(issue => @host.ClientInferPlanGraphIssue::Execution(issue))
    .map_err(issue => NativeClientModelHttpIssue::Execution(issue))
    .bind(contract => {
      @host.client_model_recovery_execution_contract(contract, saved).map_err(issue => {
        NativeClientModelHttpIssue::Execution(issue)
      })
    })
    .bind(contract => {
      @environment.read_single_attempt_model_dependencies(
        contract,
        Some(@utf8.encode(prompt)),
        Some(@utf8.encode(retry)),
        Some(@utf8.encode(backoff)),
        bodies,
        limits.max_work,
      )
      .map_err(issue => NativeClientModelHttpIssue::Dependencies(issue))
      .map(dependencies => (contract, dependencies))
    }),
  )
}

///|
/// Select exactly one adopted configuration for the original occurrence.
pub fn select_native_model_http_configuration(
  occurrence : @host.ClientInferOccurrence,
  configurations : Array[NativeModelHttpConfiguration],
) -> Int32? {
  @host.client_infer_occurrence_original_task(occurrence).bind(task => {
    select_native_model_http_task_configuration(task, configurations)
  })
}

///|
/// Select the installed configuration for the same checked Task before any
/// execution or transport admission.
fn select_native_model_http_task_configuration(
  task : @environment.ModelTaskContract,
  configurations : Array[NativeModelHttpConfiguration],
) -> Int32? {
  let task_cid = @environment.model_task_identity(task).2
  let mut selected = None
  for index, candidate in configurations {
    if candidate.task_cid() == task_cid {
      guard selected is None else { return None }
      selected = Some(index)
    }
  }
  selected
}

///|
// The Native runtime manifest identifies the compiled Common source and the
// exact packaged HTTP component together. Both portable codec stages are in
// that same installed build. The adopted Provider supplies the endpoint.
fn native_model_http_installation_profile(
  manifest_sha256 : String,
  endpoint : String,
  mode : @model.PortableModelHttp,
) -> @environment.ModelResponseProfileInstallation {
  let artifact = "sha256:" + manifest_sha256
  let codec_id = mode.route().codec_id
  {
    builder_id: mode.route().builder_id,
    builder_revision: "1",
    codec_id,
    codec_revision: "1",
    build_artifact_cid: artifact,
    sdk: None,
    endpoint,
    http_method: "POST",
    streaming: false,
    validator_id: codec_id,
    validator_revision: "1",
    validator_artifact_cid: artifact,
    completion_basis: mode.completion_basis(),
  }
}

///|
fn NativeLocalHostConnection::check_saved_model_installation_original_locked(
  self : Self,
  capture : NativeLocalJournalCapture,
  configuration : NativeLocalSelectedFile,
  operations : NativeClientJournalOperationAccess,
) -> Result[Unit, NativeClientRunJournalIssue] {
  guard capture.opening is JournalAcquired(host) &&
    physical_equal(host, self) &&
    physical_equal(operations.reads.database, self.database) else {
    return Err(CustodyLost)
  }
  // The custody inventory authenticates the selected settings rows under
  // this same transaction. A replay needs its original record, not a new
  // private file projection or any operation on that file.
  self
  .installation_custody(capture=Some(capture), operations~)
  .map_err(_ => NativeClientRunJournalIssue::CustodyLost)
  .bind(_ => {
    guard read_client_journal_value(
        self.database,
        "client_local_installation_originals",
        configuration.name,
        Some(operations.reads),
      )
      is Ok(row) &&
      row.revision == 0L else {
      return Err(CustodyLost)
    }
    Ok(())
  })
}

///|
/// Join the exact admitted configuration and checked execution to the
/// command's Runtime. Load the selected library only after successful Model
/// admission and restore its original private file projection without opening
/// a Client or reading credential bytes.
pub fn NativeLocalJournalCapture::admit_model_http_installation_in_original_read(
  self : NativeLocalJournalCapture,
  runtime : NativeLocalPackagedRuntime,
  prepared : NativeModelHttpExecution,
  occurrence : @host.ClientInferOccurrence,
  limits : @environment.Limits,
  diagnostic_ceiling : Int32,
) -> Result[NativeModelHttpInstallation, NativeClientModelHttpIssue] {
  guard diagnostic_ceiling > 0 else { return Err(ForeignOriginal) }
  self.admit_model_http_original_in_original_read(
    runtime,
    prepared,
    occurrence,
    limits,
    Some(diagnostic_ceiling),
    None,
    None,
  )
}

///|
pub fn NativeLocalPackagedRuntime::install_model_http_transport(
  self : Self,
  transport : NativeModelCooperativeHttp,
) -> Bool {
  guard self.ready && self.model_http_transport is None else { return false }
  self.model_http_transport = Some(transport)
  true
}

///|
pub fn NativeLocalPackagedRuntime::has_model_http_transport(
  self : Self,
) -> Bool {
  match self.model_transport {
    NativeCommandModelTransport(_) => self.command_model_http_member is Some(_)
    RuntimeWithoutNativeModelTransport => self.model_http_transport is Some(_)
  }
}

///|
/// Admit the same Provider and codec to read retained Model evidence. A
/// selected Native resume may borrow its transport when preparing a new Entry.
pub fn NativeLocalJournalCapture::admit_saved_model_http_installation_in_original_read(
  self : Self,
  runtime : NativeLocalPackagedRuntime,
  prepared : NativeModelHttpExecution,
  occurrence : @host.ClientInferOccurrence,
  limits : @environment.Limits,
  native_resume~ : Int32? = None,
) -> Result[NativeModelHttpInstallation, NativeClientModelHttpIssue] {
  let cooperative = runtime.model_http_transport
  if native_resume is Some(ceiling) && (ceiling <= 0 || cooperative is Some(_)) {
    return Err(ForeignOriginal)
  }
  self.admit_model_http_original_in_original_read(
    runtime,
    prepared,
    occurrence,
    limits,
    None,
    cooperative,
    native_resume,
  )
}

///|
fn NativeLocalJournalCapture::admit_model_http_original_in_original_read(
  self : Self,
  runtime : NativeLocalPackagedRuntime,
  prepared : NativeModelHttpExecution,
  occurrence : @host.ClientInferOccurrence,
  limits : @environment.Limits,
  diagnostic_ceiling : Int32?,
  cooperative : NativeModelCooperativeHttp?,
  native_resume : Int32?,
) -> Result[NativeModelHttpInstallation, NativeClientModelHttpIssue] {
  let configuration = prepared.configuration
  let execution = prepared.contract
  if !physical_equal(configuration.capture, self) ||
    !physical_equal(prepared.occurrence, occurrence) {
    return Err(ForeignOriginal)
  }
  if self.require_model_http_runtime_in_original_read(
      runtime,
      transport=diagnostic_ceiling is Some(_),
    )
    is Err(issue) {
    return Err(issue)
  }
  let manifest = match runtime.selection {
    Some((_, _, _, digest)) => Some(digest)
    None => runtime.linked_manifest.map(linked => linked.1)
  }
  guard manifest is Some(manifest_sha256) else { return Err(ForeignOriginal) }
  self
  .with_current_adoption_material_in_original_read((host, _, operations) => {
    if !physical_equal(host.session.settings, configuration.settings) {
      return Err(CustodyLost)
    }
    let task = @environment.model_execution_task(execution)
    let connection = @environment.model_task_connector(task)
    let binding = @host.client_model_provider_defaults_binding(
      configuration.defaults,
    )
    let wire = configuration.provider_wire
    let response = configuration.response
    let resolved = configuration.route
    let selected = configuration.selected
    guard @model.portable_model_http_mode(resolved.api_mode) is Some(mode) else {
      return Err(CustodyLost)
    }
    let profile_layout : @execution.PreparationRepresentationUnits = {
      record_headers: 2L,
      reference_slots: 12L,
      scalar_words: 1L,
      owned_utf16_units: 71L,
      owned_wire_bytes: 0L,
    }
    guard native_model_http_capability_construction(binding, wire)
      is Some(capability_peak) &&
      @execution.compose_preparation_representation([
        capability_peak, profile_layout,
      ])
      is Some(capability_working) else {
      return Err(ConfigurationLimit)
    }
    // Installed physical Provider, capability, admitted provider and private
    // projection holders coexist with the installed profile and its digest.
    let credential_holder = if diagnostic_ceiling is Some(_) ||
      native_resume is Some(_) {
      1L
    } else {
      0L
    }
    let resume_ceiling = if native_resume is Some(_) { 1L } else { 0L }
    if fund_native_model_http_configuration(
        operations,
        {
          ..profile_layout,
          record_headers: profile_layout.record_headers +
          12L +
          credential_holder,
          reference_slots: profile_layout.reference_slots +
          46L +
          credential_holder,
          scalar_words: profile_layout.scalar_words + 10L + resume_ceiling,
        },
        capability_working,
      )
      is Err(issue) {
      return Err(issue)
    }
    let profile = native_model_http_installation_profile(
      manifest_sha256,
      resolved.endpoint,
      mode,
    )
    guard @model.install_async_model_provider(connection) is Ok(implementation) &&
      @model.admit_original_model_http_provider(
        implementation,
        binding,
        wire,
        resolved,
        response,
        execution,
        prepared.dependencies,
        profile,
      )
      is Some(provider) &&
      @model.model_http_original_credential_reference(provider, wire)
      is Some(reference) &&
      reference == "file:" + selected.credential_file else {
      return Err(CustodyLost)
    }
    let run_policy = match
      read_native_model_http_run_policy(
        configuration.settings,
        configuration.policy_file,
        Some(configuration.selected.credential_file),
        response,
        occurrence,
        execution,
        binding,
        limits,
        operations,
      ) {
      Ok(value) => value
      Err(PolicyOriginal(issue)) => return Err(issue)
      // Return the original typed refusal only if the surrounding Read also
      // succeeds. Adoption and resource fences remain authoritative.
      Err(PolicyEgress(issue)) => return Ok(Err(issue))
    }
    host.journal
    .transaction_with_reads(
      () => {
        let current = () => {
          self
          .check_original_read_lifetime()
          .map_err(_ => NativeClientRunJournalIssue::CustodyLost)
        }
        if diagnostic_ceiling is Some(_) {
          host
          .installation_original_locked(
            configuration.setting,
            configuration.provider_file,
            selected,
            false,
            current,
            capture=Some(self),
            operations~,
          )
          .map(credential => Some(credential))
        } else {
          current()
          .bind(_ => {
            host.check_saved_model_installation_original_locked(
              self,
              configuration.setting,
              operations,
            )
          })
          .bind(_ => current())
          .map(_ => None)
        }
      },
      reads=Some(operations.reads),
    )
    .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
    .map(credential => {
      Ok({
        capture: self,
        runtime,
        execution,
        implementation,
        binding,
        provider,
        response,
        profile,
        post_headers: native_model_http_post_headers_by_mode.get(
          mode.route().api_mode,
        ),
        credential: match credential {
          Some(value) => Some(ProjectedCredential(value))
          None =>
            native_resume.map(ceiling => {
              RestoreCredential(configuration, ceiling)
            })
        },
        run_policy,
        cooperative: cooperative.map(port => {
          PortableCooperative(port, configuration)
        }),
      })
    })
  })
  .map_err(issue => NativeClientModelHttpIssue::Original(issue))
  .bind(result => {
    result.map_err(issue => NativeClientModelHttpIssue::Egress(issue))
  })
  .bind(installation => {
    guard diagnostic_ceiling is Some(diagnostic_ceiling) else {
      return Ok(installation)
    }
    // The journal's same Read is still entered. The Runtime borrows this
    // frame, owns the first load result and keeps partial loads for close.
    runtime
    .borrow_model_http_library(diagnostic_ceiling)
    .map_err(issue => Library(issue))
    .bind(_ => {
      self
      .require_loaded_model_http_in_original_read(runtime)
      .map(_ => installation)
    })
  })
}

///|
fn NativeLocalJournalCapture::restore_original_model_http_credential(
  self : Self,
  configuration : NativeModelHttpConfiguration,
) -> Result[@filesystem.PrivateFileProjection, NativeClientModelHttpIssue] {
  guard physical_equal(configuration.capture, self) else {
    return Err(ForeignOriginal)
  }
  self
  .with_current_adoption_material_in_original_read((host, _, operations) => {
    host.journal
    .transaction_with_reads(
      () => {
        host.installation_original_locked(
          configuration.setting,
          configuration.provider_file,
          configuration.selected,
          false,
          () => {
            self
            .check_original_read_lifetime()
            .map_err(_ => NativeClientRunJournalIssue::CustodyLost)
          },
          capture=Some(self),
          operations~,
        )
      },
      reads=Some(operations.reads),
    )
    .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
  })
  .map_err(issue => Original(issue))
}

///|
/// Borrow the installed provider and binding only for their original checked
/// execution contract. The caller may use these at its Graph and Model Scope.
pub fn NativeModelHttpInstallation::originals_for(
  self : Self,
  execution : @environment.ModelExecutionContract,
) -> (
  @model.ModelProvider,
  @publication.RunEvidenceValue,
  @environment.ModelResponseProfile,
)? {
  if physical_equal(self.execution, execution) {
    Some((self.implementation, self.binding, self.response))
  } else {
    None
  }
}

///|
priv enum NativeClientModelHttpPlanOriginal {
  PortableRequest(@model.PreparedModelHttpChatRequest)
  RegisteredRequest(NativeRegisteredSdkPrepared)
}

///|
// One already funded preflight's handoff for the original request. The
// retained callback relinquishes this alias when Core adopts the Call; the
// Runtime separately owns cleanup for every actual physical constructor.
struct NativeClientModelHttpPlan {
  request : @model.ModelRequest
  original : NativeClientModelHttpPlanOriginal
  installation : NativeModelHttpInstallation
  mut attempted : Bool
  mut start : ((@model.ModelCallEntry) -> @model.ModelPhysicalCall?)?
}

///|
/// Supply the exact preflight body to the Core Plan. The original execution
/// funds the plan and this fixed handoff control before issuing either.
/// Preparation creates no physical Client and reads no credential bytes.
fn prepare_native_model_http_plan(
  request : @model.ModelRequest,
  prepared : @model.PreparedModelHttpChatRequest,
  installation : NativeModelHttpInstallation,
  quantities : @resources.QuantityAmounts,
) -> Result[
  (@model.ModelPhysicalRequestPlan, NativeClientModelHttpPlan),
  @model.ModelExecutionIssue,
] {
  guard @model.prepared_model_http_chat_material(
      prepared,
      request,
      installation.provider,
    )
    is Some(_) else {
    return Err(@model.RequestIdentity)
  }
  let handoff : NativeClientModelHttpPlan = {
    request,
    original: PortableRequest(prepared),
    installation,
    attempted: false,
    start: None,
  }
  @model.prepared_model_http_chat_plan(
    prepared,
    installation.profile,
    quantities,
    entry => handoff.take_start(entry),
    measured_transfer=true,
  ).map(plan => (plan, handoff))
}

///|
fn NativeClientModelHttpPlan::take_start(
  self : Self,
  entry : @model.ModelCallEntry,
) -> @model.ModelPhysicalCall? {
  guard self.start is Some(start) else { return None }
  let started = start(entry)
  if started is Some(_) {
    self.start = None
  }
  started
}

///|
/// Install this exact portable projection as the Core's bounded preflight.
/// The caller reserves the original Read's codec, handoff and Plan overlap
/// before starting it. Only the selected installation drafts a request.
pub fn NativeModelHttpInstallation::start_model_http_preflight(
  self : NativeModelHttpInstallation,
  request : @model.ModelRequest,
  quantities : @resources.QuantityAmounts,
  max_frames : Int32,
  retain : (NativeClientModelHttpPlan) -> Unit,
  full_evaluation~ : Bool = false,
) -> Result[@model.ModelRequestPreflight, @model.ModelExecutionIssue] {
  if self.cooperative is Some(RegisteredCooperative(port)) {
    return self.start_registered_model_preflight(
      port, request, quantities, max_frames, retain, full_evaluation,
    )
  }
  let projection = match
    @model.start_model_http_chat_request_projection(
      self.provider,
      request,
      self.profile,
      max_frames,
    ) {
    Ok(value) => value
    Err(issue) => return Err(native_model_http_projection_issue(issue))
  }
  Ok({
    advance: () => {
      match
        @model.advance_model_http_chat_request_projection(
          projection,
          full_evaluation~,
        ) {
        Ok(None) => Ok(@model.PreflightContinue)
        Ok(Some(original)) =>
          prepare_native_model_http_plan(request, original, self, quantities).map(pair => {
              retain(pair.1)
              @model.PreflightPrepared(pair.0)
            },
          )
        Err(issue) => Err(native_model_http_projection_issue(issue))
      }
    },
    cleanup: () => {
      @model.retire_model_http_chat_request_projection(projection)
      true
    },
  })
}

///|
fn native_model_http_projection_issue(
  issue : @model.ChatProjectionIssue,
) -> @model.ModelExecutionIssue {
  match issue {
    @model.ForeignRequest => @model.RequestIdentity
    @model.Unsupported => @model.InvalidProvider
    @model.Limit => @model.RequestLimit
  }
}

///|
/// Prepare a dedicated Client on the original Runtime before any Entry.
/// The installed caller supplies the server trust path and the retained
/// codec output. Link the Call before acquiring the physical Client so a
/// partial constructor stays with the same Runtime's cleanup.
pub fn NativeLocalJournalCapture::prepare_model_http_call_in_original_read(
  self : NativeLocalJournalCapture,
  ca_path : String,
  connect_timeout_ms : Int32,
  operation_timeout_ms : Int32,
  handoff : NativeClientModelHttpPlan,
  raw_registration : @host.ClientModelRawCaptureRegistration,
  expires_at : Int64,
) -> Result[NativeClientModelHttpCall, NativeClientModelHttpIssue] {
  let installation = handoff.installation
  guard physical_equal(installation.capture, self) && !handoff.attempted else {
    return Err(ForeignOriginal)
  }
  guard installation.post_headers is Some(post_headers) else {
    return Err(Library(Unavailable))
  }
  guard handoff.original is PortableRequest(original) &&
    @model.prepared_model_http_chat_material(
      original,
      handoff.request,
      installation.provider,
    )
    is Some((endpoint, profile, wire)) else {
    return Err(ForeignOriginal)
  }
  if expires_at < 1L ||
    ca_path.is_empty() ||
    ca_path.length() > 4096 ||
    ca_path.contains("\u{0}") ||
    connect_timeout_ms <= 0 ||
    operation_timeout_ms < connect_timeout_ms {
    return Err(ForeignOriginal)
  }
  let credential = match installation.credential {
    Some(ProjectedCredential(credential)) => credential
    Some(RestoreCredential(configuration, ceiling)) => {
      let credential = match
        self.restore_original_model_http_credential(configuration) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      if installation.runtime.borrow_model_http_library(ceiling) is Err(issue) {
        return Err(Library(issue))
      }
      installation.credential = Some(ProjectedCredential(credential))
      credential
    }
    None => return Err(Library(Unavailable))
  }
  let loaded = match
    self.require_loaded_model_http_in_original_read(installation.runtime) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  loaded.retire_settled_calls()
  let maximum_body = @environment.model_response_profile_limits(profile).response_bytes.to_int64()
  // The server trust path can be live both as temporary UTF-8 and as the
  // Client's native copy. The later managed body can overlap the native
  // response until the Client closes. Charge these on the same Read.
  let ca_bytes = 3L * ca_path.length().to_int64() + 1L
  guard self.original_resources is Some(resources) else {
    return Err(Original(OriginalResourceScopePending))
  }
  guard resources.read.physical_copy_buffer_extent(
      Int64::max(Int64::max(maximum_body + 1L, ca_bytes), 16L) - 1L,
    )
    is Some(block) &&
    @execution.preparation_representation_cost({
      record_headers: 14L,
      reference_slots: 37L,
      scalar_words: 15L,
      owned_utf16_units: 0L,
      owned_wire_bytes: maximum_body + 1L + 2L * ca_bytes,
    })
    is Some(copy) else {
    return Err(Original(ConfigurationLimit))
  }
  self
  .fund_model_read_scratch(copy, 0L, block)
  .bind(scratch => {
    let call : NativeClientModelHttpCall = {
      capture: self,
      request: handoff.request,
      prepared: original,
      raw_registration,
      scratch,
      endpoint,
      post_headers,
      credential,
      expires_at,
      wire,
      original: None,
      next_in_runtime: loaded.calls,
      client: None,
      client_create_failure: None,
      cancelled: false,
      started: false,
      start_refusal: None,
      advancing: false,
      stop_scope_pending: false,
      transfer_sizes: FixedArray::make(2, -1L),
      response: None,
      raw: None,
      raw_store: None,
      outcome: None,
    }
    loaded.calls = Some(call)
    handoff.attempted = true
    match
      loaded.library.create_projected_bearer_client_with_custody(
        ca_path, maximum_body, connect_timeout_ms, operation_timeout_ms,
      ) {
      Ok(client) => {
        call.client = Some(client)
        handoff.start = Some(entry => call.start_for_entry(entry))
        Ok(call)
      }
      Err(@http.RefusedBeforeAcquisition(issue)) => Err(Http(issue))
      Err(@http.CleanupRequired(failure)) => {
        call.client_create_failure = Some(failure)
        Err(Http(failure.issue()))
      }
    }
  })
}

///|
fn NativeLocalJournalCapture::fund_model_http_material_in_original_read(
  self : NativeLocalJournalCapture,
  retained : Int64,
  contiguous : Int64,
) -> Result[Unit, NativeClientModelHttpIssue] {
  guard self.original_resources is Some(original) else {
    return Err(Original(OriginalResourceScopePending))
  }
  self
  .check_original_read_lifetime()
  .map_err(issue => NativeClientModelHttpIssue::Original(issue))
  .bind(_ => {
    original.host
    .prepare_domain_original_read_retained_construction(
      original.read,
      retained,
      retained,
      contiguous,
    )
    .map_err(issue => Original(OriginalResources(@arena.Read(issue))))
  })
}

///|
/// Use as the fixed transport start of this request's original physical Plan.
/// The Core gate has consumed the Entry before this binding can succeed.
fn NativeClientModelHttpCall::start_for_entry(
  self : NativeClientModelHttpCall,
  entry : @model.ModelCallEntry,
) -> @model.ModelPhysicalCall? {
  guard self.original is None && self.client is Some(_) && !self.cancelled else {
    return None
  }
  let original = @model.register_model_physical_call_for_request(
    entry,
    self.request,
    () => {
      let result = if self.cancelled && !self.started {
        // Local stop of the original unsent Call, after the outer driver
        // retained its typed refusal. No provider result was observed.
        @model.PhysicalRejected(@model.Cancelled, {
          input_tokens: None,
          output_tokens: None,
        })
      } else {
        self.outcome.unwrap_or(@model.PhysicalPending)
      }
      guard self.original is Some(call) else { return result }
      if self.client is None && !self.stop_scope_pending {
        @model.PhysicalIoQuiescent(call, result)
      } else {
        @model.PhysicalIoPending(call, result)
      }
    },
    () => self.cancelled = true,
    _ => self.client is None && !self.stop_scope_pending,
  )
  self.original = original
  self.scratch.call = original
  original
}

///|
let native_model_http_post_headers_by_mode : Map[
  String,
  @http.ProjectedJsonPostHeaders,
] = {
  let result = Map([])
  for mode in @model.portable_model_http_providers() {
    let headers = mode.route().headers
    if @http.projected_json_post_headers(
        headers.credential_name(),
        headers.credential_prefix(),
        headers.provider_header(),
      )
      is Some(validated) {
      result[mode.route().api_mode] = validated
    }
  }
  result
}

///|
fn NativeClientModelHttpCall::start_in_original_read(
  self : NativeClientModelHttpCall,
  call : @model.ModelPhysicalCall,
  client : @http.Client,
) -> Result[Unit, NativeClientModelHttpIssue] {
  @model.begin_prepared_model_http_chat_dispatch(
    call,
    self.prepared,
    self.raw_registration,
  )
  .map_err(issue => {
    match issue {
      @model.Dispatch(issue) => NativeClientModelHttpIssue::Dispatch(issue)
      @model.Raw(issue) => RawPolicy(issue)
    }
  })
  .bind(_ => {
    self.capture
    .check_original_read_lifetime()
    .map_err(issue => NativeClientModelHttpIssue::Original(issue))
  })
  .bind(_ => {
    if self.cancelled {
      return Err(ForeignOriginal)
    }
    client
    .start_projected_json_post(
      self.endpoint,
      self.post_headers,
      self.wire,
      self.credential,
      self.expires_at,
    )
    .map_err(issue => Http(issue))
  })
}

///|
fn NativeClientModelHttpCall::observe_unknown(
  self : NativeClientModelHttpCall,
) -> Unit {
  self.outcome = Some(
    @model.PhysicalUnknown({ input_tokens: None, output_tokens: None, }),
  )
}

///|
/// The existing outer Native loop calls once per readiness step, outside the
/// Core poll. A failed physical close retains the same Client for its next
/// cleanup step. A missing response can never schedule a replacement send.
fn NativeClientModelHttpCall::drive_in_original_read(
  self : NativeClientModelHttpCall,
) -> Result[Unit, NativeClientModelHttpIssue] {
  guard self.original is Some(call) && !self.advancing else {
    return Err(ForeignOriginal)
  }
  if !self.cancelled && self.start_refusal is Some(original) {
    return Err(original)
  }
  guard self.client is Some(client) else { return Ok(()) }
  match self.capture.check_original_read_lifetime() {
    Ok(_) => ()
    Err(issue) => {
      let failure = NativeClientModelHttpIssue::Original(issue)
      if !self.started && !self.cancelled {
        self.start_refusal = Some(failure)
      }
      return Err(failure)
    }
  }
  self.advancing = true
  defer {
    self.advancing = false
  }
  if self.cancelled {
    return Err(ForeignOriginal)
  }
  if self.response is None && self.outcome is None {
    if !self.started {
      if self.start_in_original_read(call, client) is Err(issue) {
        // The managed preflight and the C setup return errors before multi
        // performs I/O. Cleanup can still be pending (for example, a failed
        // credential descriptor close). Keep the original cause and Client.
        self.start_refusal = Some(issue)
        return Err(issue)
      }
      self.started = true
    }
    match
      client.poll_measured_bearer_post(
        self.transfer_sizes,
        wait_milliseconds=50,
      ) {
      Ok(None) => return Ok(())
      Ok(Some(response)) => self.response = Some(response)
      Err(issue) => {
        self.observe_unknown()
        // Yield terminal loss only after the original Client closes. If that
        // close fails, keep its custody and return the first transport cause.
        match issue {
          @http.CapacityExceeded
          | @http.Cancelled
          | @http.DeadlineExpired
          | @http.Transport(_) =>
            return self
              .close_client_in_original_read(client)
              .map_err(_ => Http(issue))
          _ => return Err(Http(issue))
        }
      }
    }
  }
  self.close_client_in_original_read(client)
}

///|
/// The outer command retires physical children before the original Core
/// cleanup poll. This uses the same captured Read in cleanup mode, independent
/// of whether the Journal still authorizes dispatch, observation or disclosure.
pub fn NativeClientModelHttpCall::close_in_original_cleanup(
  self : NativeClientModelHttpCall,
) -> Result[Unit, NativeClientModelHttpIssue] {
  guard !self.advancing && self.capture.original_resources is Some(original) else {
    return Err(Original(OriginalResourceScopePending))
  }
  self.cancelled = true
  if self.started && self.outcome is None {
    self.observe_unknown()
  }
  // A completed Client has no claim on another child's pending Read leave.
  // Still finish the failed scope return from our own stop before ACK.
  if self.client is None &&
    self.client_create_failure is None &&
    !self.stop_scope_pending {
    return Ok(())
  }
  self.advancing = true
  defer {
    self.advancing = false
  }
  if original.interrupted {
    match original.finish_pending_leave() {
      Ok(_) => self.stop_scope_pending = false
      Err(issue) => return Err(Original(issue))
    }
  }
  if self.client is None && self.client_create_failure is None {
    return Ok(())
  }
  let stopped = original.stage(
    @arena.HostRead,
    () => Ok(self.retire_client_in_original_cleanup_read()),
    cleanup=true,
  )
  self.stop_scope_pending = original.interrupted
  stopped
  .map_err(issue => NativeClientModelHttpIssue::Original(issue))
  .bind(result => result)
}

///|
fn NativeClientModelHttpCall::retire_client_in_original_cleanup_read(
  self : NativeClientModelHttpCall,
) -> Result[Unit, NativeClientModelHttpIssue] {
  if self.client_create_failure is Some(failure) {
    return failure
      .retry_cleanup()
      .map(_ => self.client_create_failure = None)
      .map_err(issue => Http(issue))
  }
  guard self.client is Some(client) else { return Ok(()) }
  client
  .close_bearer_post_in_original_scope()
  .map(_ => self.client = None)
  .map_err(issue => Http(issue))
}

///|
// Called in the original HostRead before the next Call is prepared. Core's
// settlement and retirement are separate facts and both must be present.
// The retired call returns its scratch for reuse inside the original Read.
fn NativeLocalLoadedModelHttp::retire_settled_calls(
  self : NativeLocalLoadedModelHttp,
) -> Unit {
  let mut previous : NativeClientModelHttpCall? = None
  let mut pending = self.calls
  while pending is Some(call) {
    let next = call.next_in_runtime
    if call.original is Some(original) &&
      call.client is None &&
      call.client_create_failure is None &&
      call.raw_store is None &&
      !call.stop_scope_pending &&
      !(call.outcome is Some(@model.PhysicalUnknown(_))) &&
      call.scratch.return_settled(call.capture, original) {
      match previous {
        Some(older) => older.next_in_runtime = next
        None => self.calls = next
      }
      call.next_in_runtime = None
      call.response = None
      call.raw = None
      call.outcome = None
      call.original = None
    } else {
      previous = pending
    }
    pending = next
  }
}

///|
/// Retire physical HTTP clients before the business execution's Core cleanup.
/// A failed Raw Store child stays linked until its separate Store has closed.
pub fn NativeLocalPackagedRuntime::close_model_http_calls(
  self : NativeLocalPackagedRuntime,
) -> Result[Unit, NativeClientModelHttpIssue] {
  guard self.model_http_load is Some(Ok(loaded)) else { return Ok(()) }
  loaded.stopping = true
  let mut previous : NativeClientModelHttpCall? = None
  let mut pending = loaded.calls
  while pending is Some(call) {
    let next = call.next_in_runtime
    if call.raw_store is Some(raw) {
      guard raw.child is Some(child) else { return Err(ForeignOriginal) }
      match child.reconcile_original_store_return() {
        Ok(true) => call.raw_store = None
        Ok(false) => ()
        Err(issue) => return Err(RawStore(Store(issue)))
      }
    }
    match call.close_in_original_cleanup() {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
    // A failed Store child has its own transaction and return obligations.
    // The original command closes that Store after physical and Core cleanup.
    if call.raw_store is Some(_) {
      previous = pending
    } else {
      match previous {
        Some(older) => older.next_in_runtime = next
        None => loaded.calls = next
      }
      call.next_in_runtime = None
    }
    pending = next
  }
  Ok(())
}

///|
fn NativeClientModelHttpCall::close_client_in_original_read(
  self : NativeClientModelHttpCall,
  client : @http.Client,
) -> Result[Unit, NativeClientModelHttpIssue] {
  client
  .close_checked()
  .map(_ => self.client = None)
  .map_err(issue => Http(issue))
}

///|
/// A discarded preflight may close its dedicated Client before an Entry
/// exists. Once registered, cleanup instead follows the same physical call.
pub fn NativeClientModelHttpCall::close_unentered_in_original_read(
  self : NativeClientModelHttpCall,
) -> Result[Unit, NativeClientModelHttpIssue] {
  if self.original is Some(_) || self.started || self.advancing {
    return Err(ForeignOriginal)
  }
  guard self.client is Some(client) else { return Ok(()) }
  match self.capture.check_original_read_lifetime() {
    Ok(_) => self.close_client_in_original_read(client)
    Err(issue) => Err(Original(issue))
  }
}

///|
/// Prepare the Store child from the exact completed HTTP response. The command
/// retains the returned child before persistence, including when Store or
/// Read return fails. A failed save cannot acquire another HTTP attempt.
fn NativeClientModelHttpCall::prepare_raw_save_in_original_read(
  self : NativeClientModelHttpCall,
  request : @host.ClientRequestIdentity,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  namespace_id : String,
  store : @publication_store.Store,
  observed_at : String,
) -> Result[NativeClientModelRawCapture, NativeClientModelHttpIssue] {
  match self.capture.check_original_read_lifetime() {
    Ok(_) => ()
    Err(issue) => return Err(Original(issue))
  }
  guard !self.cancelled &&
    !self.advancing &&
    self.client is None &&
    self.raw is None &&
    self.raw_store is None &&
    self.original is Some(call) &&
    self.response is Some(response) &&
    self.outcome is None else {
    return Err(ForeignOriginal)
  }
  self.advancing = true
  defer {
    self.advancing = false
  }
  let raw = match
    @model.observe_model_raw_capture_body(
      call,
      self.raw_registration,
      response.body,
      response.status,
      true,
      observed_at,
      @sha.digest,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Raw(issue))
  }
  self.raw = Some(raw)
  self.capture
  .prepare_model_raw_capture_in_original_read(
    request,
    compiled,
    definition,
    namespace_id,
    store,
    raw,
    response.body,
    call,
    self.scratch,
    child => self.raw_store = Some(child),
  )
  .map_err(issue => RawStore(issue))
}

///|
/// Borrow the confirmed receipt on the original Read. The decoded text stays
/// on that Read until the same original Model observes the settled Call.
fn NativeClientModelHttpCall::adopt_saved_chat(
  self : NativeClientModelHttpCall,
  saved : NativeClientModelRawCapture,
) -> Result[Unit, NativeClientModelHttpIssue] {
  guard !self.cancelled &&
    !self.advancing &&
    self.client is None &&
    self.original is Some(_) &&
    self.raw is Some(raw) &&
    self.response is Some(_) &&
    self.outcome is None &&
    saved.phase is ReceiptReady &&
    physical_equal(saved.capture, self.capture) &&
    physical_equal(saved.view, raw) else {
    return Err(ForeignOriginal)
  }
  self.advancing = true
  defer {
    self.advancing = false
  }
  match
    saved.decode_saved_chat(self.transfer_sizes[0], self.transfer_sizes[1], () => {
      !self.cancelled
    }) {
    Ok(outcome) => self.outcome = Some(outcome)
    Err(issue) => return Err(issue)
  }
  // The Store owns the confirmed bytes. The classified response uses the
  // same receipt, including when its bytes could not be decoded.
  self.response = None
  self.raw = None
  Ok(())
}

///|
/// Reuse the selected Operator descriptors for the physical adoption capture.
pub fn LocalHostSettings::selected_model_configurations(
  self : Self,
  limits : @environment.Limits,
  system_ca_only~ : Bool = false,
) -> Array[NativeLocalModelConfigurationSelection]? {
  let portable = self.model_http_installations
  let registered = self.model_registered_sdk_installations
  let count = self.selected_model_installation_count()
  if count == 0 {
    return None
  }
  let selections : Array[NativeLocalModelConfigurationSelection] = Array(
    capacity=count,
  )
  if portable is Some(models) {
    for selected in models {
      selections.push({
        provider_id: selected.provider_id,
        files: PortableModelFiles(selected.files),
        execution: selected.execution_file,
        policy: selected.policy_file,
        limits,
        system_ca_only,
      })
    }
  }
  if registered is Some(models) {
    for selected in models {
      selections.push({
        provider_id: selected.provider_id,
        files: RegisteredModelFiles(selected.response_profile, selected.task_id),
        execution: Some(selected.execution_file),
        policy: Some(selected.policy_file),
        limits,
        system_ca_only: false,
      })
    }
  }
  Some(selections)
}
