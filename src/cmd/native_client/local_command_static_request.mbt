///|
fn native_static_explanation_value(
  report : Result[String, @local_values.ClientRequestStaticContextIssue],
) -> String raise ClientStop {
  match report {
    Err(@local_values.Preparation(issue)) =>
      local_stop_submitted_preparation(@local_host.RequestPreparation(issue))
    Err(
      @local_values.Encoding(_)
      | @local_values.Presentation(ExplanationPresentationLimit),
    ) => stop("LocalStaticExplanationLimit")
    Err(_) => stop("LocalStaticExplanationUnavailable")
    Ok(value) => value
  }
}

///|
priv enum LocalExplainDisclosure {
  PlainPlan
  StructuredExplanation(() -> Bool)
}

///|
priv struct LocalAdoptedExplanation {
  context : LocalCheckContext
  capture : @local_host.NativeLocalJournalCapture
  configuration : LocalCommandConfiguration
  publication : @source_publication.PreparedPublishedQueryEnvironment
  contracts : @local_values.ClientInstalledSequenceContracts?
  disclosure : LocalExplainDisclosure
  sources : @local_values.ClientStaticSourcePlanning
}

///|
priv enum LocalExplanationRead {
  ExplanationEnvironment(@local_filesystem.Root, @checked.CheckEnvironment)
  ExplanationInstallation(LocalAdoptedExplanation)
}

///|
priv enum LocalCheckProjection {
  CheckReport
  ExplainReport(
    @local_values.ClientInstalledSequenceContracts?,
    LocalExplainDisclosure,
  )
}

///|
fn LocalExplainDisclosure::require_current(
  self : Self,
) -> Unit raise ClientStop {
  if self is StructuredExplanation(current) && !current() {
    stop("LocalRunStateReadAuthorizationDenied")
  }
}

///|
fn LocalExplanationRead::require_current(
  self : Self,
  disclosure : LocalExplainDisclosure,
) -> Unit raise ClientStop {
  if self is ExplanationInstallation(original) && !original.context.current() {
    stop("LocalCheckContextUnavailable")
  }
  disclosure.require_current()
}

///|
fn[T] local_stop_static_source_plan_refusal() -> T raise ClientStop {
  let issue = @local_host.NativeClientSubmittedPreparationIssue::RequestPreparation(
    CheckedSourcePlanUnsupported,
  )
  guard issue.checked_plan_refusal() is Some((code, classification)) else {
    local_stop_submitted_preparation(issue)
  }
  local_stop_recorded_preparation_refusal(code, classification)
}

///|
fn LocalCommandPreparationOriginal::check_original_request(
  self : Self,
  host : @local_host.NativeLocalHostConnection,
  capture : @local_host.NativeLocalJournalCapture,
  crypto : @local_crypto.Library,
  configuration : LocalCommandConfiguration,
  root : String,
  child : @argparse.Matches,
) -> String raise ClientStop {
  // Bind the installed metadata before checking. Provider payloads still
  // belong to the execution path.
  let runtime = self.runtime.unwrap_or_else(() => {
    stop("LocalBusinessOriginalUnavailable")
  })
  self.bind_project_mock_runtime(
    runtime,
    capture,
    configuration.settings.principal,
  )
  let context = local_check_context(
    host,
    crypto,
    configuration.configuration_name,
    capture=Some(capture),
    configuration=Some(configuration),
    runtime=Some(runtime),
  )
  let input = self.prepare_static_request(capture, root, child, configuration)
  let wire = context.project_request(
    self,
    capture,
    input,
    CheckReport,
    configuration,
  )
  command_check_invalid_exit.val = local_check_invalid_exit(wire)
  local_check_reply(
    wire,
    child.flags.get("json").unwrap_or(false),
    input.document,
  )
}

///|
fn LocalCommandPreparationOriginal::explain_original_request(
  self : Self,
  host : @local_host.NativeLocalHostConnection,
  capture : @local_host.NativeLocalJournalCapture,
  crypto : @local_crypto.Library,
  configuration : LocalCommandConfiguration,
  root : String,
  child : @argparse.Matches,
  installed_contracts : @local_values.ClientInstalledSequenceContracts?,
) -> String raise ClientStop {
  let settings = configuration.settings
  let disclosure : LocalExplainDisclosure = if native_static_explanation_selected(
      child,
    ) {
    let scope = local_host_result(
      capture.authority_scope_cid_in_original_read(
        settings.principal,
        settings.connection,
      ),
    )
    let current = () => {
      local_captured_run_operation_allowed(capture, settings, scope, "read")
    }
    StructuredExplanation(current)
  } else {
    PlainPlan
  }
  disclosure.require_current()
  let runtime = self.runtime.unwrap_or_else(() => {
    stop("LocalBusinessOriginalUnavailable")
  })
  self.bind_project_mock_runtime(runtime, capture, settings.principal)
  let context = local_check_context(
    host,
    crypto,
    configuration.configuration_name,
    capture=Some(capture),
    configuration=Some(configuration),
    runtime=Some(runtime),
  )
  let input = self.prepare_static_request(capture, root, child, configuration)
  context.project_request(
    self,
    capture,
    input,
    ExplainReport(installed_contracts, disclosure),
    configuration,
  )
}

///|
// A static command uses the SAME existing Request facility as its compiler,
// without admitting an intent/Run or constructing a module/provider/Engine.
fn LocalCommandPreparationOriginal::prepare_static_request(
  self : LocalCommandPreparationOriginal,
  capture : @local_host.NativeLocalJournalCapture,
  root : String,
  child : @argparse.Matches,
  configuration : LocalCommandConfiguration,
) -> LocalCheckInput raise ClientStop {
  self.prepare_static_request_read(
    CommandJournalRead(capture),
    root,
    child,
    configuration.run_original.map(original => {
      match original {
        OperatorRun(run) => run.installation
        SdkRun(_, _, installation, _) => installation
      }
    }),
  )
}

///|
fn LocalCommandPreparationOriginal::prepare_static_request_read(
  self : LocalCommandPreparationOriginal,
  boundary : LocalCommandRequestRead,
  root : String,
  child : @argparse.Matches,
  installation : LocalRunInstallation?,
) -> LocalCheckInput raise ClientStop {
  let producer : LocalCommandBusinessInput = {
    root,
    operation: "check",
    arguments: child,
    computation: UnpreparedRequest,
  }
  command_preparation_result(
    self.prepare_business_request_capacity_read(
      boundary,
      producer,
      installation~,
    ),
  )
  self.begin_business_request_read(boundary)
  self.with_business_request_read(boundary, () => {
    let maximum = match boundary {
      CommandConfigurationRead(_) =>
        @run_host.client_standard_program_preparation_limits().checking.input.source.max_input_bytes.to_int64()
      CommandJournalRead(_) => native_owned_program_maximum
    }
    let source = native_program_source("check", child)
    let format = @frontend.select_format(source.format).unwrap_or_else(() => {
      stop("UnsupportedLocalSourceFormat")
    })
    // Raw malformed Parameters and Programs belong to the checker report.
    // The original Reader observes bytes before construction. The installed
    // owner lends its Request capacity; configuration alone lends only the
    // standard checker input ceiling.
    let read_input = fn(name : String) raise ClientStop {
      self.business_input_text_with_limit(producer, name, false, maximum)
    }
    let parameters = optional(child, "parameters-file").map(name => {
      read_input(name)
    })
    let declarations = native_program_parameter_declarations_file(child, format).map(name => {
        read_input(name)
      },
    )
    source.reserve_inline_intake(units => self.reserve_business_intake(units))
    {
      document: source.read(maximum, read_input),
      format,
      declarations,
      parameters,
    }
  })
}

///|
fn LocalCommandPreparationOriginal::explain_from_configuration(
  self : LocalCommandPreparationOriginal,
  selected_root : @local_filesystem.Root,
  root : String,
  child : @argparse.Matches,
  environment : @checked.CheckEnvironment,
) -> String raise ClientStop {
  let boundary = CommandConfigurationRead(selected_root)
  let input = self.prepare_static_request_read(boundary, root, child, None)
  self.explain_static_request(
    ExplanationEnvironment(selected_root, environment),
    input,
  )
}

///|
fn LocalCommandPreparationOriginal::explain_static_request(
  self : LocalCommandPreparationOriginal,
  read : LocalExplanationRead,
  input : LocalCheckInput,
) -> String raise ClientStop {
  guard self.business is Some(business) &&
    business.request_input is Some(producer) &&
    business.request_parent is Some(parent) &&
    business.request_body is None else {
    stop("LocalRequestPreparationUnavailable")
  }
  let (boundary, disclosure) = match read {
    ExplanationEnvironment(root, _) =>
      (CommandConfigurationRead(root), PlainPlan)
    ExplanationInstallation(original) =>
      (CommandJournalRead(original.capture), original.disclosure)
  }
  let borrowed = self.with_business_request_read(boundary, () => {
    let (environment, publication) = match read {
      ExplanationEnvironment(_, environment) => {
        let (publication, _) = @local_host.native_local_request_source_publication(
          environment,
          None,
        ).unwrap_or_else(() => stop("LocalStaticExplanationUnavailable"))
        (environment, publication)
      }
      ExplanationInstallation(original) =>
        (original.context.environment, original.publication)
    }
    let kind = @local_values.prepare_request_static_document(
      parent,
      producer,
      input.document,
      input.format,
      input.parameters,
      input.declarations,
      environment,
      publication,
    ) catch {
      StaticDocumentCheck(issue) | StaticDocumentCompilation(issue) =>
        local_stop_submitted_preparation(@local_host.Request(issue))
    }
    match
      @local_host.borrow_static_model_occurrences(parent, producer, kind, body => {
        business.request_body = body
      }) {
      Ok(value) => Some((kind, value))
      Err(StaticRequest(RequestPreparation(CheckedSourcePlanUnsupported))) =>
        None
      Err(issue) => stop(self.static_model_failure(issue))
    }
  })
  guard borrowed is Some((kind, selected)) else {
    read.require_current(disclosure)
    local_stop_static_source_plan_refusal()
  }
  let infers = if selected.0.is_empty() {
    []
  } else {
    guard read is ExplanationInstallation(original) else {
      stop("LocalOriginalModelUnavailable")
    }
    original.prepare_model_graphs(self, kind, selected)
  }
  let model_content_policy_wire = match read {
    ExplanationEnvironment(_, _) => None
    ExplanationInstallation(_) =>
      self.runtime.bind(runtime => {
        match runtime.installed_assets() {
          Ok((assets, _)) => Some(assets.result_policy)
          Err(_) => None
        }
      })
  }
  let presentation : @local_values.ClientRequestStaticPresentation = match
    disclosure {
    PlainPlan => StaticPlan(InspectUnavailable)
    StructuredExplanation(_) =>
      StaticExplanation(
        InspectUnavailable,
        native_static_explanation_language(producer.arguments),
      )
  }
  let report = self.with_business_request_read(boundary, () => {
    let policy = @local_values.client_local_preparation_initial_limits(
      @local_values.client_local_resource_policy(),
    ).unwrap_or_else(() => stop("LocalStaticExplanationUnavailable"))
    let result = @local_values.request_prepared_static_view(
      parent,
      producer,
      native_request_manifests,
      presentation,
      {
        limits: (65536, 8192, 64),
        max_work: policy.planning_work,
        model_content_policy_wire,
        infers,
        debug_entry_installed: false,
        sources: match read {
          ExplanationEnvironment(_, _) => StaticSourcesUnavailable
          ExplanationInstallation(original) => original.sources
        },
      },
    )
    let view = match (presentation, result) {
      (_, Err(Preparation(CheckedSourcePlanUnsupported))) => None
      (StaticExplanation(_, _), result) =>
        Some(native_static_explanation_value(result))
      (StaticPlan(_), Ok(value)) => Some(value)
      (StaticPlan(_), Err(issue)) =>
        local_stop_submitted_preparation(
          @local_host.Request(issue.plan_terminal_issue()),
        )
    }
    if business.request_body is Some(body) {
      @local_host.return_native_client_submitted_request_body(body).unwrap_or_else(() => {
          stop("LocalRequestBodyReturnPending")
        },
      )
      |> ignore
      business.request_body = None
    }
    view.map(view => {
      match disclosure {
        PlainPlan =>
          local_explain_reply(
            view,
            producer.arguments.flags.get("json").unwrap_or(false),
            verbose=producer.arguments.flags.get("verbose").unwrap_or(false),
          )
        StructuredExplanation(_) => view
      }
    })
  })
  read.require_current(disclosure)
  guard report is Some(report) else { local_stop_static_source_plan_refusal() }
  report
}

///|
fn LocalCommandPreparationOriginal::model_registrations(
  self : Self,
  http : ArrayView[LocalModelHttpInstallationSettings],
) -> @local_host.NativeLocalModelRegistrations {
  @local_host.native_local_model_registrations(
    self.project
    .bind(project => project.mock_declarations)
    .map(project => (project.model_profile, project.models)),
    http,
  )
}

///|
fn LocalCheckContext::static_models(
  self : Self,
  original : LocalCommandPreparationOriginal,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
) -> @local_host.NativeStaticModelSettings {
  let mock = original.project.bind(project => project.mock_declarations)
  original
  .model_registrations(
    configuration.settings.model_http_installations.unwrap_or([])[:],
  )
  .static_settings(
    runtime=original.runtime,
    mock=task => {
      mock.bind(project => {
        project
        .select_request_mock_model_task(task, self.environment, () => {
          capture.configuration_in_original_read()
        })
        .to_option()
        .map(pair => pair.0)
      })
    },
    listings=original.file.model_listing_origins(
      mock.bind(project => project.file_sources),
    ),
    portable=original.project
      .bind(project => project.portable_model)
      .map(project => () => project.configurations),
  )
}

///|
fn LocalCommandPreparationOriginal::static_model_failure(
  self : Self,
  issue : @local_host.NativeStaticModelIssue,
) -> String raise ClientStop {
  match issue {
    StaticReturn => "LocalRequestBodyReturnPending"
    StaticConflict => @local_host.UNSUPPORTED_MODEL_PROFILE
    StaticScope(message) => message
    StaticKeyed => "LocalOriginalModelKeyedPlanUnavailable"
    StaticPortable => "LocalProjectBindingsUnavailable"
    StaticUnavailable => "LocalOriginalModelUnavailable"
    StaticRequest(issue) => local_stop_submitted_preparation(issue)
    StaticOccurrence(issue) =>
      self.model_occurrence_issue(issue, show_egress=false)
    StaticConfiguration(issue) => {
      self.retain_primary(CommandBusinessModelHttp(issue))
      match issue {
        Original(failure) => local_host_issue(failure)
        _ => local_model_http_installation_refusal("Configuration", issue)
      }
    }
    StaticGraph(issue) => {
      self.retain_primary(CommandBusinessModelGraph(issue))
      "LocalOriginalModelGraphUnavailable"
    }
    StaticBounds => "LocalOriginalModelBoundsUnavailable"
  }
}

///|
fn LocalAdoptedExplanation::prepare_model_graphs(
  self : Self,
  original : LocalCommandPreparationOriginal,
  kind : @local_values.ClientRequestComputationKind,
  selected : (Array[@run_host.ClientInferOccurrence], Bool),
) -> Array[@run_host.ClientInferPlanGraph] raise ClientStop {
  guard original.business is Some(business) &&
    business.request_input is Some(input) &&
    business.request_parent is Some(parent) &&
    business.request_body is Some(_) else {
    stop("LocalBusinessOriginalUnavailable")
  }
  guard self.contracts is Some(contracts) else {
    stop("LocalOriginalModelUnavailable")
  }
  let capture = self.capture
  match
    capture.static_model_graphs(
      parent,
      input,
      kind,
      selected,
      self.context.static_models(original, capture, self.configuration),
      contracts,
      step => {
        original.with_business_request(capture, () => step()) catch {
          ClientStop(message) => Err(@local_host.StaticScope(message))
        }
      },
    ) {
    Ok(graphs) => graphs
    Err(issue) => stop(original.static_model_failure(issue))
  }
}

///|
fn LocalCheckContext::project_request(
  self : LocalCheckContext,
  original : LocalCommandPreparationOriginal,
  capture : @local_host.NativeLocalJournalCapture,
  input : LocalCheckInput,
  projection : LocalCheckProjection,
  configuration : LocalCommandConfiguration,
) -> String raise ClientStop {
  guard original.business is Some(business) &&
    business.request_input is Some(producer) &&
    business.request_parent is Some(parent) else {
    stop("LocalRequestPreparationUnavailable")
  }
  // Trusted Host metadata stays bound to the original Read/current boundary.
  if !self.current() {
    stop("LocalCheckContextUnavailable")
  }
  if projection is ExplainReport(_, disclosure) {
    disclosure.require_current()
  }
  let scope = local_host_result(
    capture.authority_scope_cid_in_original_read(self.audience, self.connection),
  )
  let selected_sources = local_host_result(
    capture.project_source_selection_in_original_read(),
  )
  let project_directory = @local_host.native_project_needs_directory(
    selected_sources.map(s => s.connections),
  )
  // Both installed Project files and a later Source selection derive STORE
  // identities from the same admitted Runtime as Run, before building the catalog.
  fn bind_project_runtime() -> Unit raise ClientStop {
    if original.runtime is Some(runtime) &&
      configuration.run_original is Some(OperatorRun(run)) {
      local_host_result(
        capture.bind_packaged_runtime_in_original_read(
          runtime,
          self.audience,
          self.connection,
          self.environment_name,
          run.name,
          "runtime.json",
        ),
      )
    }
  }
  if project_directory &&
    (
      selected_sources is Some(_) ||
      configuration.settings.installation_files.contains("actql.config.json")
    ) {
    bind_project_runtime()
  }
  let http = local_host_result(
    capture.adopted_operator_https_source_in_original_read(
      configuration.sources,
      self.audience,
      self.environment,
    ),
  )
  if original.project.bind(project => project.source_observation)
    is Some(observed) &&
    local_project_source_change_notice(
      observed,
      selected_sources.map(selection => selection.connections.original_wire()),
    )
    is Some(notice) {
    let bytes = @utf8.encode(notice)
    report_failure_ffi(bytes, bytes.length())
  }
  let namespace_site = if http is Some(context) &&
    configuration.sources.https_site() is Some(_) {
    Some(
      @local_host.described_sites(
        local_host_result(
          capture.prepare_shared_http_sources_in_original_read(
            context,
            Checked(self.registered_effect),
          ),
        ),
      ),
    )
  } else {
    None
  }
  let ((environment, publication, publication_wire), project, authored_http) = original.command_source_context(
    capture,
    configuration,
    self.registered_effect,
    scope,
    selected_sources,
    checking=true,
    static_request=true,
    describe_site=namespace_site,
  )
  let self = { ..self, environment, }
  if projection is ExplainReport(contracts, disclosure) {
    let sources = match (disclosure, original.runtime) {
      (StructuredExplanation(_), Some(runtime)) => {
        let descriptions = @local_host.join_native_local_site_sources(
          authored_http.map(source => {
            @local_host.described_sites(source.originals)
          }),
          namespace_site,
        )
        original.file.static_source_planning(
          capture,
          runtime,
          Some(configuration.sources),
          descriptions,
        )
      }
      _ => @local_values.StaticSourcesUnavailable
    }
    return original.explain_static_request(
      ExplanationInstallation({
        context: self,
        capture,
        configuration,
        publication,
        contracts,
        disclosure,
        sources,
      }),
      input,
    )
  }
  let namespace_evidence = if authored_http is Some(_) || project {
    None
  } else {
    http.bind(context => {
      original.file.check_namespace_evidence_in_original_read(
        capture,
        context,
        environment,
        publication,
        publication_wire,
        self.audience,
        scope,
        input.format,
        describe_site=namespace_site,
      )
    })
  }
  let observation = self.observation(
    input,
    publication_wire,
    namespace_evidence~,
  )
  let checked = original.with_business_request(capture, () => {
    Ok(
      @local_values.prepare_request_native_document_check(
        parent,
        producer,
        input.document,
        input.format,
        input.parameters,
        input.declarations,
        environment,
        publication,
      ),
    ) catch {
      issue => Err(issue)
    }
  })
  let model_installed = checked is Ok(_) &&
    capture.checked_static_model_tasks(
      parent,
      producer,
      self.static_models(original, capture, configuration),
    )
  let report = original.with_business_request(capture, () => {
    match
      @local_values.project_local_bound_check(
        parent,
        producer,
        checked,
        input.document,
        input.format,
        input.parameters,
        input.declarations,
        observation,
        model_installed~,
        installed_keyed_sources=original.file.checked_keyed_source_availability(
          Some(configuration.sources),
          @local_host.join_native_local_site_sources(
            authored_http.map(source => {
              @local_host.described_sites(source.originals)
            }),
            namespace_site,
          ),
        ),
      ) {
      Ok(wire) => wire
      Err(Capacity(_)) => stop("LocalCheckReportCapacityUnavailable")
      Err(Observation(_) | Unavailable) => stop("LocalCheckReportUnavailable")
    }
  })
  if !self.current() ||
    namespace_evidence.map(evidence => evidence.current(capture, self.audience)) ==
    Some(false) {
    stop("LocalCheckContextUnavailable")
  }
  report
}
