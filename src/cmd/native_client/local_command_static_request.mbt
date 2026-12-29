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
  let wire = context.project_request(self, capture, input, false, configuration)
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
  let explanation_current = if native_static_explanation_selected(child) {
    let scope = local_host_result(
      capture.authority_scope_cid_in_original_read(
        settings.principal,
        settings.connection,
      ),
    )
    let current = () => {
      local_captured_run_operation_allowed(capture, settings, scope, "read")
    }
    if !current() {
      stop("LocalRunStateReadAuthorizationDenied")
    }
    Some(current)
  } else {
    None
  }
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
    true,
    configuration,
    installed_contracts~,
    explanation_current~,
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
  let producer : LocalCommandBusinessInput = {
    root,
    operation: "check",
    arguments: child,
    retained_intent: None,
  }
  command_preparation_result(
    self.prepare_business_request_capacity(
      capture,
      producer,
      installation=configuration.run_original.map(original => {
        match original {
          OperatorRun(run) => run.installation
          SdkRun(_, _, installation, _) => installation
        }
      }),
    ),
  )
  self.begin_business_request(capture)
  self.with_business_request(capture, () => {
    let format = @frontend.select_format(required(child, "format")).unwrap_or_else(() => {
        stop("UnsupportedLocalSourceFormat")
      },
    )
    // Raw malformed Parameters and Programs belong to the checker report.
    // The Reader observes each generation before its original construction;
    // there is no JSON precheck, whole-intent capture or fixed64KiB support gate.
    let parameters = optional(child, "parameters-file").map(name => {
      self.business_input_text(producer, name, false)
    })
    let declarations = optional(child, "parameter-declarations-file").map(name => {
      self.business_input_text(producer, name, false)
    })
    if declarations is Some(_) && format != Sql && format != Text {
      stop("external declarations require aql-text or sql")
    }
    {
      document: self.business_input_text(
        producer,
        required(child, "program-file"),
        false,
      ),
      format,
      declarations,
      parameters,
    }
  })
}

///|
fn LocalCheckContext::prepare_static_model_graphs(
  self : Self,
  original : LocalCommandPreparationOriginal,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  kind : @local_values.ClientRequestComputationKind,
  installed_contracts : @local_values.ClientInstalledSequenceContracts?,
) -> Array[@run_host.ClientInferPlanGraph] raise ClientStop {
  guard original.business is Some(business) &&
    business.request_input is Some(input) &&
    business.request_parent is Some(parent) &&
    business.request_body is None else {
    stop("LocalBusinessOriginalUnavailable")
  }
  let (occurrences, has_source) = original.with_business_request(capture, () => {
    let body = match
      @local_host.borrow_native_client_request_plan_input(parent, input) {
      Err(issue) => local_stop_submitted_preparation(issue)
      Ok(value) => value
    }
    business.request_body = Some(body)
    match body {
      Effect(borrow) if kind == @local_values.Effect => {
        guard @initial_resources.preparation_body_borrow_value(borrow)
          is Some(prepared) &&
          @run_host.prepared_client_effect_infer_occurrences(prepared)
          is Some(occurrences) else {
          stop("LocalOriginalModelUnavailable")
        }
        (occurrences, false)
      }
      Program(borrow) if kind == @local_values.Pure => {
        guard @initial_resources.preparation_body_borrow_value(borrow)
          is Some(prepared) &&
          @run_host.prepared_client_composed_infer_count(prepared)
          is Some(count) else {
          stop("LocalBusinessOriginalUnavailable")
        }
        if count == 0 {
          return ([], false)
        }
        let occurrences = match
          @local_host.borrow_original_local_model_plan(
            parent,
            input,
            body,
            prepared,
            selected => business.request_body = selected,
          ) {
          Ok(value) => value
          Err(ModelPlanBodyReturn(_)) => stop("LocalRequestBodyReturnPending")
          Err(ModelPlanRequest(issue)) =>
            local_stop_submitted_preparation(
              @local_host.RequestPreparation(issue),
            )
          Err(ModelPlanUnavailable) => stop("LocalOriginalModelUnavailable")
        }
        (occurrences, @run_host.prepared_client_has_checked_sources(prepared))
      }
      _ => stop("LocalBusinessOriginalUnavailable")
    }
  })
  if occurrences.is_empty() {
    return []
  }
  guard installed_contracts is Some(contracts) else {
    stop("LocalOriginalModelUnavailable")
  }
  let mock = original.project.bind(project => project.mock_declarations)
  guard configuration.settings.model_http_installations is Some(described) else {
    guard mock is Some(mock) else { stop("LocalOriginalModelUnavailable") }
    return original.with_business_request(capture, () => {
      match
        mock.prepare_request_models(
          parent,
          input,
          kind~,
          occurrences,
          self.environment,
          contracts,
        ) {
        ModelsPrepared(value) => value.map(model => model.graph)
        ModelPlanDeclined(issue) => {
          original.retain_primary(CommandBusinessModelGraph(issue))
          stop("LocalOriginalModelGraphUnavailable")
        }
      }
    })
  }
  if kind == @local_values.Effect &&
    mock.map(value => !value.models.is_empty()) == Some(true) {
    stop("LocalOriginalModelHttpEffectUnavailable")
  }
  let limits = @run_host.client_local_model_task_limits()
  let configurations = match
    original.project.bind(project => project.portable_model) {
    Some(project) if kind == @local_values.Pure =>
      project.configurations.unwrap_or_else(() => {
        stop("LocalProjectBindingsUnavailable")
      })
    _ => original.read_model_http_configurations(capture, described, limits)
  }
  let mut graphs = None
  for index, occurrence in occurrences {
    let selected = match
      capture.select_original_model_http_execution(
        occurrence, configurations, limits,
      ) {
      Ok(value) => value
      Err(issue) =>
        stop(original.model_occurrence_issue(issue, show_egress=false))
    }
    original.with_business_request(capture, () => {
      let count = if index == 0 { occurrences.length() } else { 0 }
      let contract = selected.execution_contract()
      let graph = match kind {
        Pure =>
          match
            @local_host.prepare_native_model_request_graph(
              parent, input, occurrence, contract, contracts, count, has_source,
            ) {
            Ok((graph, _)) => graph
            Err(_) => stop("LocalOriginalModelGraphUnavailable")
          }
        Effect => {
          guard @local_host.native_local_effect_model_selection_storage(count)
            is Some(caller_material) else {
            stop("LocalOriginalModelBoundsUnavailable")
          }
          let graph = @local_values.prepare_request_model_graph(
            parent,
            input,
            occurrence,
            contract,
            contracts,
            manifests=native_request_manifests,
            compilation_limits=@run_host.client_standard_pure_compilation_limits(),
            caller_material=Some(caller_material),
          ) catch {
            issue => {
              original.retain_primary(CommandBusinessModelGraph(issue))
              stop("LocalOriginalModelGraphUnavailable")
            }
          }
          guard @infer.prepared_composed_bounds(occurrence, graph) is Ok(_) else {
            stop("LocalOriginalModelBoundsUnavailable")
          }
          graph
        }
      }
      if graphs is None {
        graphs = Some(Array(capacity=occurrences.length()))
      }
      graphs.unwrap().push(graph)
    })
  }
  graphs.unwrap()
}

///|
fn LocalCheckContext::check_static_model_tasks(
  self : Self,
  original : LocalCommandPreparationOriginal,
  capture : @local_host.NativeLocalJournalCapture,
  configuration : LocalCommandConfiguration,
  parent : @local_values.ClientRequestPreparation[LocalCommandBusinessInput],
  input : LocalCommandBusinessInput,
) -> Bool {
  let mock = original.project.bind(project => project.mock_declarations)
  let limits = @run_host.client_local_model_task_limits()
  let mut configurations = None
  @local_values.request_checked_model_tasks_available(parent, input, (
    task,
    effect,
  ) => {
    guard configuration.settings.model_http_installations is Some(described) else {
      return mock is Some(declared) &&
        declared.select_request_mock_model_task(task, self.environment) is Ok(_)
    }
    if effect && mock.map(declared => !declared.models.is_empty()) == Some(true) {
      return false
    }
    let selected = match configurations {
      Some(configurations) => configurations
      None => {
        let models = match
          original.project.bind(project => project.portable_model) {
          Some(project) if !effect => project.configurations
          _ =>
            capture
            .read_original_model_http_configurations(described[:], limits)
            .to_option()
        }
        guard models is Some(models) else { return false }
        configurations = Some(models)
        models
      }
    }
    capture.check_original_model_http_task_in_original_read(
      task, selected, limits,
    )
  })
}

///|
fn LocalCheckContext::project_request(
  self : LocalCheckContext,
  original : LocalCommandPreparationOriginal,
  capture : @local_host.NativeLocalJournalCapture,
  input : LocalCheckInput,
  explain : Bool,
  configuration : LocalCommandConfiguration,
  installed_contracts~ : @local_values.ClientInstalledSequenceContracts? = None,
  explanation_current~ : (() -> Bool)? = None,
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
  if explanation_current is Some(current) && (!explain || !current()) {
    stop("LocalRunStateReadAuthorizationDenied")
  }
  let scope = local_host_result(
    capture.authority_scope_cid_in_original_read(self.audience, self.connection),
  )
  let selected_sources = local_host_result(
    capture.project_source_selection_in_original_read(),
  )
  let project_directory = configuration.sources.allows_project_directory()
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
  // Start with the registered Environment from local_check_context, then
  // admit the selected File Catalog before extending it with the REST Views.
  let (environment, project) = if project_directory &&
    selected_sources is Some(selection) {
    let connections = selection.connections
    for index in 0..<connections.count() {
      if connections.at(index) is Some((_, "local", _)) {
        bind_project_runtime()
        break
      }
    }
    match
      original.file.prepare_adopted_project_file_check(
        capture,
        selection,
        self.environment,
        self.audience,
      ) {
      Ok(Some((environment, publication, wire))) =>
        (environment, Some((publication, wire)))
      Ok(None) => (self.environment, None)
      Err(issue) => local_command_file_preparation_failure(original, issue)
    }
  } else {
    if project_directory &&
      configuration.settings.installation_files.contains("actql.config.json") {
      bind_project_runtime()
    }
    original.project_directory_context(
      capture,
      self.environment,
      self.audience,
      scope,
      eligible=project_directory,
    )
  }
  let project_file = if original.file.declared_sources() is None {
    project.map(value => (environment, value.0, value.1))
  } else {
    None
  }
  let http = local_host_result(
    capture.adopted_operator_https_source_in_original_read(
      configuration.sources,
      self.audience,
      environment,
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
  let authored_http = match selected_sources {
    Some(selection) =>
      local_host_result(
        capture.prepare_selected_project_http_sources_in_original_read(
          selection,
          environment,
          self.audience,
        ),
      )
    None => None
  }
  let mut namespace_site : ((String) -> @local_host.NativeLocalSiteProfile?)? = None
  let (environment, publication, publication_wire) = match
    (authored_http, project, http, original.runtime) {
    (Some(authored), _, context, _) => {
      let installed = context
        .map(context => {
          local_host_result(
            capture.prepare_shared_http_sources_in_original_read(
              context,
              Checked(self.registered_effect),
            ),
          )
        })
        .unwrap_or([])
      let describe = reference => {
        installed
        .iter()
        .filter_map(source => source.describe_source(reference))
        .next()
      }
      let pair = @local_host.native_local_request_source_publication(
        authored.check.environment,
        original.file.declared_sources(),
        installed=Some(configuration.sources),
        journal=Some(capture),
        checking=if explain {
          None
        } else {
          Some((capture, self.audience, self.connection))
        },
        describe_site=Some(describe),
        project=(
          authored.check.environment,
          authored.check.prepared,
          authored.check.publication,
        ),
        project_file~,
        registered=original.runtime.map(runtime => {
          (self.registered_effect, runtime)
        }),
      ).unwrap_or_else(() => stop("LocalCheckContextUnavailable"))
      (authored.check.environment, pair.0, pair.1)
    }
    (None, Some((publication, wire)), _, _) => (environment, publication, wire)
    (None, None, Some(context), Some(runtime)) if context.source.bind(source => {
        source.https_site()
      })
      is Some(_) => {
      let originals = local_host_result(
        capture.prepare_shared_http_sources_in_original_read(
          context,
          Checked(self.registered_effect),
        ),
      )
      let describe = reference => {
        for source in originals {
          if source.describe_source(reference) is Some(profile) {
            return Some(profile)
          }
        }
        None
      }
      namespace_site = Some(describe)
      match
        original.file.prepare_request_source_context(
          capture,
          runtime,
          context.source,
          self.audience,
          self.connection,
          context.environment,
          checking=!explain,
          describe_site=Some(describe),
          registered_effect=Some(self.registered_effect),
        ) {
        Ok(value) => value
        Err(_) => stop("LocalCheckContextUnavailable")
      }
    }
    _ => {
      let (publication, wire) = local_command_project_publication(
        environment,
        checking=if explain {
          None
        } else {
          Some((capture, self.audience, self.connection))
        },
        installed=Some(configuration.sources),
      )
      (environment, publication, wire)
    }
  }
  let self = { ..self, environment, }
  let namespace_evidence = if explain ||
    authored_http is Some(_) ||
    project is Some(_) {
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
  let observation = if explain {
    None
  } else {
    Some(self.observation(input, publication_wire, namespace_evidence~))
  }
  let checked = original.with_business_request(capture, () => {
    Ok(
      @local_values.prepare_request_native_document_check(
        parent,
        producer,
        input.document,
        input.format,
        input.parameters,
        input.declarations,
        self.environment,
        publication,
        static_check=!explain,
      ),
    ) catch {
      issue => Err(issue)
    }
  })
  let static_plan = if explain {
    match checked {
      Err(issue) => local_stop_submitted_preparation(@local_host.Request(issue))
      Ok(_) => ()
    }
    let kind = original.with_business_request(capture, () => {
      @local_values.finish_request_checked_computation(
        parent,
        producer,
        self.environment,
        publication,
      ) catch {
        issue => local_stop_submitted_preparation(@local_host.Request(issue))
      }
    })
    let infers = if kind == @local_values.Effect ||
      explanation_current is Some(_) {
      self.prepare_static_model_graphs(
        original, capture, configuration, kind, installed_contracts,
      )
    } else {
      []
    }
    Some((kind, infers))
  } else {
    None
  }
  let model_installed = !explain &&
    checked is Ok(_) &&
    self.check_static_model_tasks(
      original, capture, configuration, parent, producer,
    )
  let report = original.with_business_request(capture, () => {
    if static_plan is Some((kind, infers)) {
      let view = if explanation_current is Some(_) {
        // The original Journal Read stays suspended during compiler work.
        let policy = @local_values.client_local_preparation_initial_limits(
          @local_values.client_local_resource_policy(),
        ).unwrap_or_else(() => stop("LocalStaticExplanationUnavailable"))
        let language = native_static_explanation_language(producer.arguments)
        let result = match (kind, language) {
          (Effect, None) =>
            @local_values.request_prepared_static_effect_explanation_wire(
              parent,
              producer,
              native_request_manifests,
              65536,
              8192,
              64,
              policy.planning_work,
              infers~,
            )
          (Effect, Some(language)) =>
            @local_values.request_prepared_static_effect_explanation_narrative(
              parent,
              producer,
              native_request_manifests,
              65536,
              8192,
              64,
              policy.planning_work,
              language,
              infers~,
            )
          (Pure, _) =>
            @local_values.request_prepared_static_pure_explanation_output(
              parent,
              producer,
              native_request_manifests,
              65536,
              8192,
              64,
              policy.planning_work,
              language,
              infers~,
            )
        }
        native_static_explanation_value(result)
      } else {
        @local_values.request_prepared_static_plan_view(
          parent,
          producer,
          native_request_manifests,
          65536,
          8192,
          64,
          infers~,
        ) catch {
          issue => local_stop_submitted_preparation(@local_host.Request(issue))
        }
      }
      if business.request_body is Some(body) {
        @local_host.return_native_client_submitted_request_body(body).unwrap_or_else(() => {
            stop("LocalRequestBodyReturnPending")
          },
        )
        |> ignore
        business.request_body = None
      }
      if explanation_current is Some(_) {
        return view
      }
      return local_explain_reply(
        view,
        producer.arguments.flags.get("json").unwrap_or(false),
        verbose=producer.arguments.flags.get("verbose").unwrap_or(false),
      )
    }
    match
      @local_values.project_local_bound_check(
        parent,
        producer,
        checked,
        input.document,
        input.format,
        input.parameters,
        input.declarations,
        observation.unwrap(),
        model_installed~,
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
  if explanation_current is Some(current) && !current() {
    stop("LocalRunStateReadAuthorizationDenied")
  }
  report
}
