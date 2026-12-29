///|
// Prepare either the initial request or an authenticated retained request.
// The existing Owners still admit the input, Program, Account and physical
// execution independently. A retained input never selects a new Submission.
priv struct LocalCommandBusinessPreparation {
  original : LocalCommandPreparationOriginal
  host : @local_host.NativeLocalHostConnection
  capture : @local_host.NativeLocalJournalCapture
  configuration : LocalCommandConfiguration
  run_installation : LocalRunInstallation
  configuration_name : String
  configuration_body : Bytes
  environment_name : String
  environment_body : Bytes
  environment : @checked.CheckEnvironment
  principal : String
  connection : String
  scope : String
  intent : @run_host.ClientSubmittedIntent
  preparation : @local_host.NativeClientSubmittedPreparation
  profile : @local_host.NativeLocalSubmissionProfile?
  requirements : @local_values.ClientLocalRequirements?
  input_refusal : @local_values.ClientLocalInitialRequirementsRefusal?
  model_compilation : Result[
    LocalCommandModelCompilation?,
    (@local_host.NativeClientModelHttpIssue, String),
  ]
  normalization : @run_host.ClientLocalNormalization?
  authoring : @run_host.ClientAuthoringContextPreparation?
  file_source : @local_host.NativeLocalDeclaredFileSources?
  site : @local_host.NativeLocalSiteInventory?
  resident_source : @local_host.NativeLocalResidentSourceSettingsOriginal?
  model_source : @local_host.NativeLocalModelSource?
  installed_contracts : @local_values.ClientInstalledSequenceContracts
  assets : @run_host.ClientLocalProductAssets
  submission : LocalRunSubmission?
}

///|
fn LocalCommandPreparationOriginal::prepare_business_submission(
  self : LocalCommandPreparationOriginal,
  host : @local_host.NativeLocalHostConnection,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  runtime : LocalPackagedRuntime,
  input_root : String,
  operation : String,
  child : @argparse.Matches,
  original_input~ : (LocalRunSubmission, @run_host.ClientSubmittedIntent)? = None,
  resumed_input~ : @local_host.NativeClientSubmittedIntentRecord? = None,
  target_read~ : @local_host.NativeLocalTargetReadPreparation? = None,
) -> LocalCommandBusinessPreparation raise ClientStop {
  native_timing_begin(30)
  defer native_timing_end(30)
  guard self.journal is Some(journal) &&
    physical_equal(journal, capture) &&
    self.runtime is Some(physical) &&
    physical_equal(physical, runtime.physical) &&
    self.journal_read_open &&
    !self.closing &&
    !self.closed &&
    self.primary is None else {
    stop("LocalBusinessOriginalUnavailable")
  }
  guard capture.original_host() is Some(captured_host) &&
    physical_equal(captured_host, host) else {
    stop("LocalBusinessOriginalUnavailable")
  }
  if resumed_input is Some(_) {
    guard original_input is None &&
      (operation == "approve" || operation == "reconcile") else {
      stop("LocalBusinessOriginalReferenceRequired")
    }
  } else if operation != "aql" && operation != "sql" && operation != "start" {
    stop("LocalBusinessProgramUnavailable")
  }
  // The explicit path supplies its already read original reference and input
  // snapshot. Admitted Runs are observed before reaching this constructor;
  // a still-preparing intent supplies its original input to first completion.
  if optional(child, "submission-ref-file") is Some(_) ||
    optional(child, "operation-attempt-id") is Some(_) {
    guard original_input is Some((submission, _)) &&
      !submission.fresh &&
      optional(child, "operation-attempt-id") == Some(submission.attempt) &&
      local_submission_nonce_matches(
        submission.reference,
        optional(child, "request-id"),
      ) else {
      stop("LocalBusinessOriginalReferenceRequired")
    }
  } else if original_input is Some(_) {
    stop("LocalBusinessOriginalReferenceRequired")
  }
  // A retained original cannot be downgraded into this Native profile. Refuse
  // before configuration binding, input construction or the first compiler.
  let retained_intent = match resumed_input {
    Some(original) => Some(@local_host.native_client_submitted_intent(original))
    None => original_input.map(value => value.1)
  }
  if retained_intent is Some(intent) &&
    @run_host.client_submitted_intent_execution_profile(intent) == Debug {
    self.retain_primary(CommandApplication("LocalExecutionProfileUnsupported"))
    stop("LocalExecutionProfileUnsupported")
  }
  let configuration_name = configuration.configuration_name
  let configuration_body = configuration.configuration_body
  let settings = configuration.settings
  let environment_name = configuration.environment_name
  let environment_body = configuration.environment_body
  let account = local_host_result(capture.configuration_in_original_read())
  if account.account_id() != settings.account_id {
    stop("LocalConfigurationChanged")
  }
  let scope = local_host_result(
    capture.authority_scope_cid_in_original_read(
      settings.principal,
      settings.connection,
    ),
  )
  let run_file = settings.run_file.unwrap_or_else(() => {
    stop("LocalRunInstallationRequired")
  })
  if configuration.adopted_sdk() is None {
    local_host_result(
      capture.bind_packaged_runtime_in_original_read(
        runtime.physical,
        settings.principal,
        settings.connection,
        environment_name,
        run_file,
        "runtime.json",
        admitted_environment=configuration.environment,
      ),
    )
  }
  // Select the actual Runtime/Host originals before publishing Project write
  // targets to the SAME Request. Static catalogue strings cannot supply them.
  self.bind_project_mock_runtime(runtime.physical, capture, settings.principal)
  self.prepare_declared_file_sources(configuration, capture)
  // An approval admits no fresh Program. Only a selected continuation
  // may restore its Environment from the reopened original Read.
  let environment = if resumed_input is Some(_) &&
    configuration.environment is None {
    local_resume_environment(capture, configuration)
  } else {
    local_command_project_environment(
      configuration.checked_environment(),
      Some(capture),
      settings,
    )
  }
  let http_context = if configuration.sources.https_site() is Some(_) {
    local_host_result(
      capture.adopted_operator_https_source_in_original_read(
        configuration.sources,
        settings.principal,
        environment,
      ),
    )
  } else {
    None
  }
  // Select each Effect publication once, then compare its static Site and
  // Catalog against every selected Source before constructing physical ports.
  let registered = match target_read {
    Some(original) =>
      local_host_result(
        capture.registered_effect_check_in_original_read(
          environment,
          local_host_result(original.effect_preparation_visibility()),
          source_runtime=Some(runtime.physical),
        ),
      )
    None =>
      local_command_registered_effect_check(
        Some(capture),
        settings,
        environment,
        preparing=configuration.adopted_sdk().map(value => value.policy),
        runtime=Some(runtime.physical),
      )
  }
  let http_ports = match http_context {
    Some(context) => {
      let originals = local_host_result(
        capture.prepare_shared_http_sources_in_original_read(
          context,
          Checked(registered),
          checked_runtime=configuration.adopted_sdk() is None &&
            configuration.environment is Some(original) &&
            physical_equal(
              @checked.checking_environment_wire(original),
              @checked.checking_environment_wire(context.environment),
            ),
        ),
      )
      local_host_result(
        self.prepare_http_source_ports(capture, runtime.physical, originals),
      )
    }
    None => None
  }
  // The Project publication owns its exact Check Environment. As in the
  // adopted SDK, admit the registered declarations before preparing that
  // publication, so the Request borrows the same owner for both inputs.
  let (environment, project) = self.project_directory_context(
    capture,
    registered.environment,
    settings.principal,
    scope,
    eligible=configuration.sources.allows_project_directory(),
  )
  let project_file = project.map(value => (environment, value.0, value.1))
  let authored_http = local_host_result(
    capture.prepare_project_http_sources_in_original_read(
      environment,
      settings.principal,
    ),
  )
  let (environment, http_ports) = match authored_http {
    Some(original) => {
      self.file.retain_project_source_selection(original)
      let ports = local_host_result(
        self.prepare_http_source_ports(
          capture,
          runtime.physical,
          original.originals,
        ),
      )
      (
        original.check.environment,
        @local_host.join_native_local_site_sources(ports, http_ports),
      )
    }
    None => (environment, http_ports)
  }
  let source_publication = match (authored_http, http_context) {
    (Some(original), _) =>
      Some(
        @local_host.native_local_request_source_publication(
          environment,
          self.file.declared_sources(),
          installed=Some(configuration.sources),
          journal=Some(capture),
          registered=Some((registered, runtime.physical)),
          project=(
            original.check.environment,
            original.check.prepared,
            original.check.publication,
          ),
          project_file~,
        ).unwrap_or_else(() => stop("LocalBusinessProgramUnavailable")).0,
      )
    (None, Some(context)) if http_ports is Some(_) =>
      Some(
        @local_host.native_local_request_source_publication(
          environment,
          self.file.declared_sources(),
          installed=context.source,
          journal=Some(capture),
          registered=Some((registered, runtime.physical)),
        ).unwrap_or_else(() => stop("LocalBusinessProgramUnavailable")).0,
      )
    _ if project_file is Some(_) =>
      match
        self.file.merge_adopted_project_file_check(
          capture,
          environment,
          settings.principal,
          None,
          project_file,
        ) {
        Ok(value) => value.map(publication => publication.1)
        Err(issue) => local_command_file_preparation_failure(self, issue)
      }
    _ => None
  }
  let source_selection = Some(configuration.sources)
  let run_installation = configuration.run_installation(
    run_file,
    local_host_result(capture.selected_configuration_in_original_read(run_file)),
  )
  let producer : LocalCommandBusinessInput = {
    root: input_root,
    operation,
    arguments: child,
    retained_intent,
  }
  command_preparation_result(
    self.prepare_business_request_capacity(
      capture,
      producer,
      installation=Some(run_installation),
      saved_computation=resumed_input is Some(_),
    ),
    stage=Some("business-request-capacity"),
  )
  self.begin_business_request(capture)
  let intent = self.with_business_request(capture, () => {
    self.construct_business_intent()
  })
  let (preparation, normalization, authoring) = self.prepare_business_request(
    capture,
    intent,
    environment,
    configuration.sources,
    source_publication,
    run_installation.source_free.bind(values => values.values_max_rows),
  )
  if target_read is Some(original) {
    local_host_result(original.confirm_effect_preparation(preparation))
  }
  if settings.model_http_installations is Some(_) &&
    self.project is Some(project) &&
    project.selects_operator_file_effect("run") {
    guard @local_host.native_client_submitted_preparation(preparation)
      is EffectComputation(effect) &&
      @run_host.prepared_client_effect_infer_count(effect) is Some(count) &&
      count > 0 else {
      stop("LocalOriginalModelHttpEffectUnavailable")
    }
  }
  let submitted = @local_host.native_client_submitted_preparation(preparation)
  let model_compilation = match (settings.model_http_installations, submitted) {
    (Some(installation), Computation(prepared)) if self
      .model_registrations(installation[:])
      .select(@local_values.Pure)
      is OperatorRoute =>
      self.prepare_model_compilation(capture, prepared, installation, runtime)
    _ => Ok(None)
  }
  let (inputs, input_refusal) = match (model_compilation, submitted) {
    (Err(_), _) => (None, None)
    (Ok(model), Computation(prepared)) => {
      guard normalization is Some(_) else {
        stop("LocalOriginalNormalizationNotInstalled")
      }
      guard authoring is Some(_) else {
        stop("LocalAuthoringEvidenceUnavailable")
      }
      let supplied = self.business
        .bind(business => {
          business.selected_profile.map(profile => profile.limits)
        })
        .unwrap_or_else(() => stop("LocalBusinessOriginalUnavailable"))
      let declarations = self.business_file_declarations()
      if model is Some(original) && !physical_equal(original.program, prepared) {
        stop("LocalBusinessOriginalUnavailable")
      }
      let (selected, refusal) = self.with_business_request(capture, () => {
        match
          capture.select_original_submission_inputs(
            prepared,
            source_selection,
            declarations,
            normalization,
            runtime.installed_contracts,
            runtime.assets,
            supplied,
            model_installed=model is Some(_),
            use_supplied_runtime_budget=true,
            source_free_max_work=run_installation.source_free.bind(values => {
              values.max_work
            }),
            site=http_ports,
            project=self.file,
          ) {
          Ok(value) => (Some(value), None)
          Err(ModelSourceUnavailable) =>
            stop("LocalModelHttpSourcePlanUnavailable")
          Err(ModelUnavailable | ValuesProfile) =>
            stop("LocalValuesExecutionProfileNotSupported")
          Err(SourceUnavailable) => stop("LocalBusinessProgramUnavailable")
          Err(Unavailable) =>
            command_preparation_result(
              Err(CommandBusinessCapacity),
              stage=Some("business-program"),
            )
          Err(Capacity(issue)) =>
            match issue.initial_input_refusal() {
              Some(refusal) if resumed_input is None => (None, Some(refusal))
              _ => local_stop_runtime_requirements(issue)
            }
        }
      })
      if selected is Some(Values(requirements)) {
        command_preparation_result(
          self.require_business_program(
            prepared,
            runtime.installed_contracts,
            runtime.assets,
            requirements,
          ),
          stage=Some("business-program"),
        )
        |> ignore
      }
      (selected, refusal)
    }
    (_, EffectComputation(_)) => (None, None)
  }
  let (requirements, file_source, resident_source) = match inputs {
    Some(Values(requirements)) => (Some(requirements), None, None)
    Some(Sources(_, Some(source))) => (None, None, Some(source))
    Some(Sources(_, None)) => (None, self.business_file_declarations(), None)
    Some(Model(Some(source))) => (None, source.declarations, source.resident)
    _ => (None, None, None)
  }
  let selection : LocalCommandBusinessPreparation = {
    original: self,
    host,
    capture,
    configuration,
    run_installation,
    configuration_name,
    configuration_body,
    environment_name,
    environment_body,
    environment,
    principal: settings.principal,
    connection: settings.connection,
    scope,
    intent,
    preparation,
    profile: inputs.map(value => value.profile()),
    requirements,
    input_refusal,
    model_compilation,
    normalization,
    authoring,
    file_source,
    site: if inputs is Some(Sources(_, None)) ||
      submitted is EffectComputation(_) {
      http_ports
    } else {
      None
    },
    resident_source,
    model_source: if inputs is Some(Model(source)) {
      source
    } else {
      None
    },
    installed_contracts: runtime.installed_contracts,
    assets: runtime.assets,
    submission: original_input.map(value => value.0),
  }
  if !selection.current(host, settings, environment) {
    stop("LocalSubmissionAuthorizationDenied")
  }
  if inputs is Some(Sources(_, None)) && file_source is Some(_) {
    match capture.require_file_site_placement_in_original_read() {
      Ok(_) => ()
      Err(GatewayUnavailable) => {
        command_preparation_diagnostic.val = FileSitePlacementUnavailable
        stop("LocalFileSitePlacementUnavailable")
      }
      Err(Original(issue)) => stop(local_host_issue(issue))
    }
  }
  guard self.business is Some(business) &&
    business.operation is Some(original_operation) else {
    stop("LocalBusinessOriginalUnavailable")
  }
  // The receiver was retained in outer control before Read entry. Only this
  // exact admitted Runtime/Program/current selection may activate its route.
  if inputs is Some(_) {
    command_preparation_result(
      original_operation
      .activate()
      .map_err(issue => CommandStoreOperation(issue)),
      stage=Some("business-activation"),
    )
  }
  selection
}

///|
fn LocalCommandBusinessPreparation::bind_original_publisher(
  self : LocalCommandBusinessPreparation,
  operation : @local_host.NativeLocalStoreOperation,
  settings : LocalHostSettings,
  request : @run_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  store : @local_store.Store,
) -> Result[
  @local_host.NativeLocalPublisherBinding,
  @local_host.NativeLocalPublisherBindingIssue,
] raise ClientStop {
  let installation = settings.run_file.unwrap_or_else(() => {
    stop("LocalRunInstallationRequired")
  })
  self.host.bind_original_run_publisher(
    operation,
    settings.principal,
    settings.connection,
    request,
    definition,
    installation,
    store,
    sdk_policy=self.configuration.adopted_sdk().map(value => value.policy),
  )
}

///|
// Called only while the same captured original Read is entered. A successful
// comparison is neither a new resource issue nor an authorization cache.
fn LocalCommandBusinessPreparation::current(
  self : LocalCommandBusinessPreparation,
  host : @local_host.NativeLocalHostConnection,
  settings : LocalHostSettings,
  environment : @checked.CheckEnvironment,
) -> Bool {
  self.selection_current(host, settings, environment) &&
  self.capture.local_submission_current_in_original_read(
    self.principal,
    self.connection,
    self.scope,
  )
}

///|
fn LocalCommandBusinessPreparation::selection_current(
  self : LocalCommandBusinessPreparation,
  host : @local_host.NativeLocalHostConnection,
  settings : LocalHostSettings,
  environment : @checked.CheckEnvironment,
) -> Bool {
  if !physical_equal(self.host, host) ||
    !physical_equal(self.environment, environment) ||
    self.original.closing ||
    self.original.closed ||
    self.original.primary is Some(_) ||
    settings.principal != self.principal ||
    settings.connection != self.connection {
    return false
  }
  guard self.original.host is Some(physical) &&
    self.original.pair is Some(pair) &&
    self.original.read is Some(read) &&
    physical.observe_local_host_consuming_read_scope(pair, read)
    is Ok(@initial_arena.ReadEntered) &&
    self.original.business is Some(business) &&
    business.execution is Some(execution) &&
    physical.require_domain_retained_execution_current(execution) is Ok(_) else {
    return false
  }
  self.capture.check_current_in_original_read() is Ok(_) &&
  self.capture.selected_configuration_in_original_read(self.configuration_name)
  is Ok(configuration) &&
  configuration == self.configuration_body &&
  self.capture.selected_configuration_in_original_read(self.environment_name)
  is Ok(original_environment) &&
  original_environment == self.environment_body &&
  self.configuration.declared_file_source_current(self.capture) &&
  (match self.resident_source {
    Some(original) =>
      self.configuration.resident_source_current(self.capture, original)
    None => true
  })
}

///|
fn LocalCommandPreparationOriginal::business_file_declarations(
  self : LocalCommandPreparationOriginal,
) -> @local_host.NativeLocalDeclaredFileSources? {
  if self.file.declared_sources() is Some(sources) {
    return Some(sources)
  }
  guard self.project is Some(project) &&
    project.mock_declarations is Some(original) &&
    !original.closing &&
    !original.retired else {
    return None
  }
  Some(
    @local_host.native_local_project_file_sources(
      original.sources,
      original.file_sources,
    ),
  )
}

///|
fn LocalCommandPreparationOriginal::project_directory_context(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  environment : @checked.CheckEnvironment,
  principal : String,
  scope : String,
  eligible~ : Bool,
) -> (
  @checked.CheckEnvironment,
  (@source_publication.PreparedPublishedQueryEnvironment, String)?,
) raise ClientStop {
  if !eligible ||
    self.project.bind(project => project.mock_declarations) is Some(_) {
    return (environment, None)
  }
  match
    self.file.prepare_project_directory(
      capture,
      environment,
      principal,
      scope,
      open_native_project_directory,
      physical_workspace=native_project_directory_workspace(),
    ) {
    Ok(Some((environment, publication, wire))) =>
      (environment, Some((publication, wire)))
    Ok(None) => (environment, None)
    Err(issue) => local_command_file_preparation_failure(self, issue)
  }
}
