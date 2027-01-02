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
  input_refusal : (String, String)?
  model_compilation : Result[
    LocalCommandModelCompilation?,
    @local_host.NativeLocalPureModelPreparationIssue[
      LocalCommandModelPreparationIssue,
    ],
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
) -> Result[
  LocalCommandBusinessPreparation,
  @local_host.NativeClientSubmittedIntentRecord,
] raise ClientStop {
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
  } else if operation != "run" && !local_quick_query_operation(operation) {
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
  let computation = match (resumed_input, original_input) {
    (Some(original), _) =>
      SavedComputation(@local_host.native_client_submitted_intent(original))
    (None, Some((_, intent))) => PreparedRequest(intent)
    (None, None) => UnpreparedRequest
  }
  match computation {
    PreparedRequest(intent) | SavedComputation(intent) if @run_host.client_submitted_intent_execution_profile(
        intent,
      ) ==
      Debug => {
      self.retain_primary(
        CommandApplication("LocalExecutionProfileUnsupported"),
      )
      stop("LocalExecutionProfileUnsupported")
    }
    _ => ()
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
    local_command_project_source_environment(
      local_resume_base_environment(capture, configuration),
      Some(capture),
      settings,
    )
  } else {
    local_command_project_source_environment(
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
          runtime.physical,
          environment,
          local_host_result(original.effect_preparation_visibility()),
        ),
      )
    None =>
      local_command_registered_effect_check(
        capture,
        runtime.physical,
        settings,
        environment,
        preparing=configuration.adopted_sdk().map(value => value.policy),
      )
  }
  let http_ports = match http_context {
    Some(context) => {
      let originals = local_host_result(
        capture.prepare_shared_http_sources_in_original_read(
          context,
          Checked(registered),
        ),
      )
      local_host_result(
        self.prepare_http_source_ports(capture, runtime.physical, originals),
      )
    }
    None => None
  }
  let selected = local_host_result(
    capture.project_source_selection_in_original_read(),
  )
  let ((environment, publication, publication_wire), _, authored) = self.command_source_context(
    capture, configuration, registered, scope, selected,
  )
  let http_ports = if authored is Some(original) {
    let ports = local_host_result(
      self.prepare_http_source_ports(
        capture,
        runtime.physical,
        original.originals,
      ),
    )
    @local_host.join_native_local_site_sources(ports, http_ports)
  } else {
    http_ports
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
    computation,
  }
  command_preparation_result(
    self.prepare_business_request_capacity(
      capture,
      producer,
      installation=Some(run_installation),
    ),
    stage=Some("business-request-capacity"),
  )
  self.begin_business_request(capture)
  let intent = self.with_business_request(capture, () => {
    self.construct_business_intent()
  })
  let (preparation, normalization, authoring) = match
    self.prepare_business_request(
      capture,
      intent,
      environment,
      publication,
      run_installation.source_free.bind(values => values.values_max_rows),
      original_input is Some(_),
    ) {
    Ok(prepared) => prepared
    Err(issue) => {
      guard capture.local_submission_current_in_original_read(
        settings.principal,
        settings.connection,
        scope,
      ) else {
        stop("LocalSubmissionAuthorizationDenied")
      }
      if original_input is Some((selected, _)) {
        let policy = local_run_policy_binding(self, capture, configuration)
        guard self.business is Some(business) &&
          business.request_parent is Some(owner) &&
          business.request_input is Some(input) &&
          self.inner_library is Some(crypto) else {
          stop("LocalBusinessOriginalUnavailable")
        }
        let projection = self.with_business_request(capture, () => {
          let key = Ref(None)
          issue.confirmed_problem(
            owner,
            input,
            capture,
            policy,
            self.file,
            {
              source: Some(configuration.sources),
              environment,
              publication,
              publication_wire,
              site: http_ports,
              scope,
            },
            () => {
              if key.val is None {
                key.val = crypto.random_bytes(32).to_option()
              }
              key.val
            },
          )
        })
        guard projection is Some(project) else {
          local_stop_submitted_preparation(issue)
        }
        self.return_refused_business_preparation(capture)
        guard project() is Some((problem, _)) else {
          local_stop_submitted_preparation(issue)
        }
        let record = match
          capture.record_rejected_local_submission_in_original_read(
            policy,
            scope,
            selected.reference,
            intent,
            selected.attempt,
            problem,
            @env.now().to_double(),
            name=optional(child, "request-name"),
          ) {
          Ok((original, _)) => original
          Err(issue) => {
            local_report_submission_failure(issue)
            stop(local_named_submission_issue(issue))
          }
        }
        match @local_host.native_local_submission_record_phase(record) {
          PreparationRefused =>
            local_stop_saved_preparation_refusal(
              capture, settings, scope, record,
            )
          HeldPreparation | AlreadyAdmitted(_) => return Err(record)
          AwaitingAdmission => stop("LocalSubmissionAcceptanceUnknown")
        }
      }
      if issue is RequestPreparation(CheckedSourcePlanUnsupported) {
        let policy = local_run_policy_binding(self, capture, configuration)
        guard policy.site_diagnostic_visibility_current(capture, scope) else {
          local_stop_submitted_preparation(issue)
        }
      }
      guard issue.checked_plan_refusal() is Some(problem) else {
        local_stop_submitted_preparation(issue)
      }
      let ClientStop(message) as refusal = local_preparation_problem_stop(
        problem.0,
        problem.1,
        describe_plain=true,
      )
      self.retain_primary(CommandApplication(message))
      raise refusal
    }
  }
  if target_read is Some(original) {
    local_host_result(original.confirm_effect_preparation(preparation))
  }
  let submitted = @local_host.native_client_submitted_preparation(preparation)
  let model_registrations = self.model_registrations(
    settings.model_http_installations
    .map(installation => installation[:])
    .unwrap_or([][:]),
  )
  let model_route = model_registrations.pure_route(
    http_available=runtime.physical.has_model_http_transport(),
    registered_available=false,
  )
  let (inputs, input_refusal, model_compilation) = match submitted {
    Computation(prepared) => {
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
      let inputs = self.with_business_request(capture, () => {
        capture.select_original_submission_inputs(
          prepared,
          source_selection,
          declarations,
          normalization,
          runtime.installed_contracts,
          runtime.assets,
          supplied,
          model_route~,
          use_supplied_runtime_budget=true,
          source_free_max_work=run_installation.source_free.bind(values => {
            values.max_work
          }),
          site=http_ports,
          project=self.file,
        )
      })
      let (selected, refusal, model) = match
        @local_host.prepare_native_local_pure_submission(
          inputs,
          (route, _) => {
            self.prepare_model_compilation(
              capture,
              prepared,
              settings.model_http_installations.unwrap_or([]),
              runtime,
              route,
              environment,
            ) catch {
              ClientStop(message) => Err(ModelPreparationStop(message))
            }
          },
          failure => failure.confirmed_problem(),
          approved=resumed_input is Some(_),
        ) {
        Ok((selected, model)) => (Some(selected), None, Ok(model))
        Err(InputsRefused(InitialRefusal(_, refusal))) if resumed_input is None =>
          (None, Some(refusal.problem()), Ok(None))
        Err(ConfirmedInputRefusal(problem)) => (None, Some(problem), Ok(None))
        Err(InputsRefused(issue)) => self.stop_original_pure_inputs(issue)
        Err(ModelPreparation(issue)) => (None, None, Err(issue))
      }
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
      (selected, refusal, model)
    }
    EffectComputation(_) => (None, None, Ok(None))
  }
  let (requirements, file_source, resident_source) = match inputs {
    Some(Values(requirements)) => (Some(requirements), None, None)
    Some(Sources(_, Some(source))) => (None, None, Some(source))
    Some(Sources(_, None)) => (None, self.business_file_declarations(), None)
    Some(Model(_, Some(source))) => (None, source.declarations, source.resident)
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
    model_source: if inputs is Some(Model(_, source)) {
      source
    } else {
      None
    },
    installed_contracts: runtime.installed_contracts,
    assets: runtime.assets,
    submission: original_input.map(value => value.0),
  }
  if model_compilation is Err(BeforeAdmission(_)) {
    return Ok(selection)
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
  Ok(selection)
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
  self.original.primary is None &&
  self.original_selection_current(host, settings, environment)
}

///|
fn LocalCommandBusinessPreparation::original_selection_current(
  self : LocalCommandBusinessPreparation,
  host : @local_host.NativeLocalHostConnection,
  settings : LocalHostSettings,
  environment : @checked.CheckEnvironment,
) -> Bool {
  if !physical_equal(self.host, host) ||
    !physical_equal(self.environment, environment) ||
    self.original.closing ||
    self.original.closed ||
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
  Some(original.borrowed_declarations())
}

///|
fn LocalCommandPreparationOriginal::command_source_context(
  self : Self,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  registered : @local_host.NativeLocalRegisteredEffectCheck,
  scope : String,
  selected : @local_host.NativeLocalProjectSourceSelection?,
  checking~ : Bool = false,
  static_request~ : Bool = false,
  describe_site~ : @local_host.NativeLocalSiteInventory? = None,
) -> (
  (
    @checked.CheckEnvironment,
    @source_publication.PreparedPublishedQueryEnvironment,
    String,
  ),
  Bool,
  @local_host.NativeLocalProjectHttpSources?,
) raise ClientStop {
  let settings = configuration.settings
  let environment = registered.environment
  let mock = self.project.bind(project => project.mock_declarations)
  let declarations = if mock is Some(original) {
    guard !self.closing &&
      !self.closed &&
      !original.closing &&
      !original.retired &&
      original.model_failure is None &&
      original.source_environment is Some((_, mock_sources)) &&
      @checked.checking_environment_matches_retained_base(
        mock_sources, environment,
      ) else {
      stop("InvalidProjectBindings")
    }
    Some(original.borrowed_declarations())
  } else {
    self.file.declared_sources()
  }
  let model_failure = Ref(None)
  let bind_mock = mock.map(original => {
    environment => {
      original
      .bind_checked_request_mock_environment(
        environment,
        capture,
        settings.principal,
      )
      .map_err(issue => {
        model_failure.val = Some(issue)
        @local_host.NativeLocalAdoptionIssue::CustodyLost
      })
    }
  })
  match
    self.file.prepare_adopted_source_context(
      capture,
      environment,
      Some(configuration.sources),
      settings.principal,
      settings.connection,
      scope,
      Some(open_native_project_directory),
      selected,
      local_host_result(
        capture.project_http_originals_in_original_read(
          selected,
          settings.principal,
        ),
      ),
      CurrentAccount,
      declarations,
      checking~,
      static_request~,
      describe_site~,
      registered=self.runtime.map(runtime => (registered, runtime)),
      admit_mock_environment=bind_mock,
      physical_workspace=native_project_directory_workspace(),
    ) {
    Ok(result) => result
    Err(_) if model_failure.val is Some(issue) => {
      self.retain_primary(CommandProjectMock(issue))
      stop("InvalidProjectBindings")
    }
    Err(issue) => local_command_file_preparation_failure(self, issue)
  }
}

///|
fn[T] LocalCommandPreparationOriginal::stop_original_pure_inputs(
  self : Self,
  issue : @local_host.NativeLocalInstalledPureInputsIssue,
) -> T raise ClientStop {
  self.retain_primary(CommandBusinessPureInputs(issue))
  match issue {
    ModelSourceUnavailable(_) | KeyedSourceNotInstalled =>
      stop("LocalModelHttpSourcePlanUnavailable")
    ModelUnavailable | ValuesProfile =>
      stop("LocalValuesExecutionProfileNotSupported")
    SourceUnavailable => stop("LocalBusinessProgramUnavailable")
    Unavailable =>
      command_preparation_result(
        Err(CommandBusinessCapacity),
        stage=Some("business-program"),
      )
    InitialRefusal(cause, _) | Capacity(cause) =>
      local_stop_runtime_requirements(cause)
  }
}
