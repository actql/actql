///|
#external
pub type InstalledLocalCheckRequest

///|
extern "js" fn installed_check_field(
  value : InstalledLocalCheckRequest,
  key : String,
) -> InstalledLocalCheckRequest = " (value, key) => value == null ? undefined : Object.getOwnPropertyDescriptor(value, key)?.value"

///|
extern "js" fn installed_check_text(
  value : InstalledLocalCheckRequest,
) -> String? = "value => typeof value === 'string' ? value : undefined"

///|
extern "js" fn installed_static_number(
  value : InstalledLocalCheckRequest,
) -> Double = "value => typeof value === 'number' ? value : NaN"

///|
extern "js" fn installed_check_document(
  value : InstalledLocalCheckRequest,
) -> String? = "value => value == null ? undefined : JSON.stringify(value)"

///|
priv struct InstalledLocalCheckInput {
  document : String
  format : @frontend.Format
  scope : String
  declarations : String?
  parameters : String?
}

///|
priv struct InstalledLocalStaticRead {
  limits : (Int32, Int32, Int32)
  explanation : Bool
}

///|
priv struct InstalledLocalCheckWork {
  connection : @host.ClientLocalConnectionLease?
  file : @installed_host.NativeLocalFileRun
  scope : @installed_arena.InstalledLocalRequestScope[InstalledLocalCheckInput]
  mut parent : @client.ClientRequestPreparation[InstalledLocalCheckInput]?
  mut effect_plan_input : @resources.PreparationBodyBorrow[
    @host.PreparedClientEffectComputation,
  ]?
  mut program_plan_input : @resources.PreparationBodyBorrow[
    @host.PreparedClientProgram,
  ]?
  mut entered : Bool
}

///|
fn InstalledLocalRuntime::return_static_check(
  self : Self,
  check : InstalledLocalCheckWork,
) -> Result[Unit, String] {
  check.close().map(_ => self.static_check = None)
}

///|
fn installed_local_check_input(
  request : InstalledLocalCheckRequest,
  planning~ : Bool = false,
) -> InstalledLocalCheckInput? {
  let scope = if planning {
    "bound_input"
  } else {
    guard installed_check_text(installed_check_field(request, "scope"))
      is Some("bound_input" | "template_only" as scope) else {
      return None
    }
    scope
  }
  let parameters = installed_check_document(
    installed_check_field(request, "parameters"),
  )
  guard scope != "template_only" || parameters is None else { return None }
  let input = installed_check_field(request, "input")
  match installed_check_text(installed_check_field(request, "kind")) {
    Some("program") =>
      installed_check_document(input).map(document => {
        document,
        format: @frontend.Json,
        scope,
        declarations: None,
        parameters,
      })
    Some("aql") if planning =>
      installed_local_static_text_input(input, scope, parameters)
    Some("text") if !planning =>
      installed_local_static_text_input(input, scope, parameters)
    _ => None
  }
}

///|
fn installed_local_static_text_input(
  input : InstalledLocalCheckRequest,
  scope : String,
  parameters : String?,
) -> InstalledLocalCheckInput? {
  guard installed_check_text(installed_check_field(input, "text"))
    is Some(document) &&
    installed_check_text(installed_check_field(input, "format")) is Some(format) &&
    @frontend.select_format(format)
    is Ok(@frontend.Sql | @frontend.Text as format) else {
    return None
  }
  Some({
    document,
    format,
    scope,
    declarations: installed_check_document(
      installed_check_field(input, "parameterDeclarations"),
    ),
    parameters,
  })
}

///|
fn InstalledLocalCheckWork::close(self : Self) -> Result[Unit, String] {
  if self.parent is Some(parent) {
    if !self.entered {
      guard self.scope.enter() is Ok(_) else {
        return Err("ClientDispatchCleanupPending")
      }
      self.entered = true
    }
    if self.effect_plan_input is Some(input) {
      guard @resources.return_preparation_body_borrow(input) is Ok(_) else {
        return Err("ClientDispatchCleanupPending")
      }
      self.effect_plan_input = None
    }
    if self.program_plan_input is Some(input) {
      guard @resources.return_preparation_body_borrow(input) is Ok(_) else {
        return Err("ClientDispatchCleanupPending")
      }
      self.program_plan_input = None
    }
    guard @client.retire_backed_request_preparation_payload(parent) is Ok(_) else {
      return Err("ClientDispatchCleanupPending")
    }
    self.parent = None
  }
  if self.entered {
    guard self.scope.leave() is Ok(_) else {
      return Err("ClientDispatchCleanupPending")
    }
    self.entered = false
  }
  self.scope
  .close()
  .map_err(_ => "ClientDispatchCleanupPending")
  .bind(_ => {
    self.file.retire_declarations()
    Ok(())
  })
}

///|
fn InstalledLocalRuntime::check_observation(
  self : Self,
  input : InstalledLocalCheckInput,
  scope : String,
  environment : @checked.CheckEnvironment,
  publication_wire : String,
  namespace_evidence~ : @installed_host.NativeLocalCheckNamespaceEvidence? = None,
  registered_mappings~ : @local.RegisteredEffectCheckMappings = @local.RegisteredEffectCheckMappings::empty(),
) -> @client.LocalBoundCheckObservation? {
  if self.check_context_key is None {
    self.check_context_key = self.crypto.random_bytes(32).to_option()
  }
  guard self.check_context_key is Some(key) else { return None }
  @installed_host.native_local_check_observation(
    self.crypto,
    key,
    scope,
    input.scope,
    environment,
    {
      document: input.document,
      format: input.format,
      declarations: input.declarations,
      parameters: input.parameters,
    },
    publication_wire,
    namespace_evidence~,
    registered_mappings~,
  )
}

///|
fn InstalledLocalRuntime::authored_submit_refusal_report(
  self : Self,
  submission : InstalledLocalSubmission,
  input : InstalledLocalSubmissionInput,
  scope : String,
  environment : @checked.CheckEnvironment,
  publication_wire : String,
  issue : @client.ClientRequestTerminalIssue,
  code : String,
  for_reply~ : Bool = false,
) -> Json? {
  // JSON and YAML source text has a structured checker report. The SDK can
  // bind structured locations only to a submitted Program value. Keep the
  // saved refusal, without an observation it cannot bind to the source text.
  guard submission.parent is Some(owner) &&
    @client.original_failed_query_documents(owner, input, publication_wire)
    is Some({ document, format, declarations, parameters, }) &&
    (!for_reply || format == @frontend.Text || format == @frontend.Sql) &&
    self.check_observation(
      { document, format, scope: "bound_input", declarations, parameters, },
      scope,
      environment,
      publication_wire,
    )
    is Some(observation) &&
    @client.project_local_bound_check(
      owner,
      input,
      Err(issue),
      document,
      format,
      parameters,
      declarations,
      observation,
    )
    is Ok(wire) else {
    return None
  }
  @client.authored_query_refusal_report(wire, code)
}

///|
fn InstalledLocalRuntime::structural_submit_refusal_report(
  self : Self,
  submission : InstalledLocalSubmission,
  input : InstalledLocalSubmissionInput,
  scope : String,
  environment : @checked.CheckEnvironment,
  publication_wire : String,
  refusal : @client.ClientRequestStructuralRefusal,
) -> Json? {
  let { issue, document, parameters, } = refusal
  let parameter_bytes = parameters.map(body => body.length()).unwrap_or(0)
  guard submission.parent is Some(owner) &&
    @client.reserve_request_native_static_observation(
      owner,
      input,
      publication_wire,
      document.length().to_int64() + parameter_bytes.to_int64(),
    )
    is Ok(_) else {
    return None
  }
  let documents = (
    @utf8.decode(document),
    parameters.map(body => @utf8.decode(body)),
  ) catch {
    _ => return None
  }
  guard self.check_observation(
      {
        document: documents.0,
        format: @frontend.Json,
        scope: "bound_input",
        declarations: None,
        parameters: documents.1,
      },
      scope,
      environment,
      publication_wire,
    )
    is Some(observation) &&
    @client.project_request_check_outcome(
      owner,
      input,
      issue,
      publication_wire,
      observation.reference,
      "program",
      observation.revision,
      document.length(),
      None,
      0,
      observation.parameters_revision,
      parameter_bytes,
      observation.correlation,
      None,
    )
    is Ok(Some(wire)) else {
    return None
  }
  @client.authored_query_refusal_report(
    wire, @host.client_authored_program_structure_problem,
  )
}

///|
fn installed_plan_refusal(
  issue : @client.ClientRequestTerminalIssue,
  fallback : String,
) -> String {
  let diagnostic = match issue {
    @client.CheckOutcome(@checked.Rejected(diagnostic)) => diagnostic
    @client.Preparation(ProgramJson(Syntax(issue))) =>
      @checked.program_input_diagnostic(issue)
    _ => return fallback
  }
  if @checked.diagnostic_category(diagnostic) is InvalidInput {
    "ClientProgramInvalidInput"
  } else {
    fallback
  }
}

///|
fn installed_static_read_request_issue(explanation : Bool) -> String {
  if explanation {
    "InvalidClientStaticExplanationRequest"
  } else {
    "InvalidClientPlanRequest"
  }
}

///|
// Use the original project's Model metadata and checked input on the
// same Request. Only the graph is used by the static compiler.
fn InstalledLocalCheckWork::prepare_static_model_graphs(
  self : Self,
  owner : InstalledLocalRuntime,
  journal : @installed_host.NativeLocalJournalCapture,
  runtime : @installed_host.NativeLocalPackagedRuntime,
  parent : @client.ClientRequestPreparation[InstalledLocalCheckInput],
  input : InstalledLocalCheckInput,
  kind : @client.ClientRequestComputationKind,
) -> Result[Array[@host.ClientInferPlanGraph], String] {
  let refused = "InvalidClientHostPlanView"
  let occurrences = match kind {
    Effect => {
      guard @client.borrow_request_effect_plan_input(
          parent,
          input,
          static_models=true,
        )
        is Ok(borrow) else {
        return Err(refused)
      }
      self.effect_plan_input = Some(borrow)
      guard @resources.preparation_body_borrow_value(borrow) is Some(prepared) &&
        @host.prepared_client_effect_infer_occurrences(prepared)
        is Some(occurrences) else {
        return Err(refused)
      }
      occurrences
    }
    Pure => {
      guard @client.borrow_request_program_plan_input(parent, input)
        is Ok(borrow) else {
        return Err(refused)
      }
      self.program_plan_input = Some(borrow)
      guard @resources.preparation_body_borrow_value(borrow) is Some(prepared) &&
        @host.prepared_client_composed_infer_occurrences(prepared)
        is Some(occurrences) else {
        return Err(refused)
      }
      if !occurrences.is_empty() {
        // Select the existing Model Plan loan on the same Request as CLI.
        guard @resources.return_preparation_body_borrow(borrow) is Ok(_) else {
          return Err("ClientDispatchCleanupPending")
        }
        self.program_plan_input = None
        guard @client.borrow_request_model_plan_input(parent, input)
          is Ok(model) else {
          return Err(refused)
        }
        self.program_plan_input = Some(model)
        guard @resources.preparation_body_borrow_value(model) is Some(selected) &&
          physical_equal(prepared, selected) else {
          return Err(refused)
        }
      }
      occurrences
    }
  }
  let graphs = []
  if occurrences.is_empty() {
    return Ok(graphs)
  }
  guard runtime.installed_assets() is Ok((_, contracts)) else {
    return Err(refused)
  }
  let listings = self.file.declared_sources().bind(files => files.listings)
  let limits = @host.client_local_model_task_limits()
  let mock = journal.sdk_mock_project_selected()
  let mut configurations = None
  for index, occurrence in occurrences {
    guard @host.client_infer_occurrence_original_task(occurrence) is Some(task) else {
      return Err(refused)
    }
    // Read the installed Model contract with the same Journal before
    // re-entering the Request to construct its original graph.
    guard self.scope.leave() is Ok(_) else {
      return Err("ClientDispatchCleanupPending")
    }
    self.entered = false
    guard journal.resume_original_read_after_preparation() is Ok(_) else {
      return Err("ClientDispatchCleanupPending")
    }
    let selected = if mock {
      journal
      .prepare_sdk_mock_model_occurrence(occurrence, limits)
      .map(pair => pair.0)
      .map_err(_ => refused)
    } else {
      let registered = if kind == @client.Pure {
        journal
        .select_registered_model_execution_in_original_read(
          task,
          limits,
          owner.registered_sdk.map(sdk => sdk.provider_original),
        )
        .map_err(_ => refused)
      } else {
        // The installed file Effect entrance selects the original HTTP route.
        Ok(None)
      }
      registered.bind(execution => {
        if execution is Some(contract) {
          return Ok(contract)
        }
        guard runtime.has_model_http_transport() else { return Err(refused) }
        let installed = match configurations {
          Some(configurations) => configurations
          None => {
            guard owner.retained.bind(adopted => {
                adopted.operator_model_http_installations()
              })
              is Some(described) &&
              journal.read_original_model_http_configurations(
                described[:],
                limits,
              )
              is Ok(read) else {
              return Err(refused)
            }
            configurations = Some(read)
            read
          }
        }
        journal
        .select_original_model_http_execution(occurrence, installed, limits)
        .map(execution => execution.execution_contract())
        .map_err(_ => refused)
      })
    }
    guard journal.suspend_original_read_for_preparation() is Ok(_) &&
      self.scope.enter() is Ok(_) else {
      return Err("ClientDispatchCleanupPending")
    }
    self.entered = true
    guard selected is Ok(execution) else { return Err(refused) }
    let keyed_native_profile = if kind == @client.Effect && mock {
      match
        @installed_host.native_local_effect_keyed_model_profile(
          occurrence, listings,
        ) {
        Ok(profile) => profile
        Err(_) => return Err(refused)
      }
    } else {
      None
    }
    guard @installed_host.native_local_effect_model_selection_storage(
        if index == 0 {
          occurrences.length()
        } else {
          0
        },
        mock_work=mock,
      )
      is Some(caller_material) else {
      return Err(refused)
    }
    let graph = @client.prepare_request_model_graph(
      parent,
      input,
      occurrence,
      execution,
      contracts,
      manifests=@installed_host.native_local_request_compilation_manifests(),
      compilation_limits=@host.client_standard_pure_compilation_limits(),
      caller_material=Some(caller_material),
      keyed_native_profile~,
    ) catch {
      _ => return Err(refused)
    }
    guard @infer.prepared_composed_bounds(occurrence, graph) is Ok(_) else {
      return Err(refused)
    }
    graphs.push(graph)
  }
  Ok(graphs)
}

///|
fn InstalledLocalCheckWork::check_static_model_tasks(
  self : Self,
  owner : InstalledLocalRuntime,
  journal : @installed_host.NativeLocalJournalCapture,
  runtime : @installed_host.NativeLocalPackagedRuntime,
  parent : @client.ClientRequestPreparation[InstalledLocalCheckInput],
  input : InstalledLocalCheckInput,
) -> Result[Bool, String] {
  if @client.request_checked_model_tasks_available(parent, input, (_, _) => {
      false
    }) {
    return Ok(true)
  }
  guard self.scope.leave() is Ok(_) else {
    return Err("ClientDispatchCleanupPending")
  }
  self.entered = false
  guard journal.resume_original_read_after_preparation() is Ok(_) else {
    return Err("ClientDispatchCleanupPending")
  }
  let limits = @host.client_local_model_task_limits()
  let mock = journal.sdk_mock_project_selected()
  let mut configurations = None
  let installed = @client.request_checked_model_tasks_available(parent, input, (
    task,
    effect,
  ) => {
    if mock {
      return journal.select_sdk_mock_model_task_in_original_read(task, limits)
        is Ok(_)
    }
    if !effect {
      match
        journal.select_registered_model_execution_in_original_read(
          task,
          limits,
          owner.registered_sdk.map(sdk => sdk.provider_original),
        ) {
        Ok(Some(_)) => return true
        Err(_) => return false
        Ok(None) => ()
      }
    }
    guard runtime.has_model_http_transport() else { return false }
    let selected = match configurations {
      Some(configurations) => configurations
      None => {
        guard owner.retained.bind(adopted => {
            adopted.operator_model_http_installations()
          })
          is Some(described) &&
          journal.read_original_model_http_configurations(described[:], limits)
          is Ok(read) else {
          return false
        }
        configurations = Some(read)
        read
      }
    }
    journal.check_original_model_http_task_in_original_read(
      task, selected, limits,
    )
  })
  guard journal.suspend_original_read_for_preparation() is Ok(_) &&
    self.scope.enter() is Ok(_) else {
    return Err("ClientDispatchCleanupPending")
  }
  self.entered = true
  Ok(installed)
}

///|
fn InstalledLocalRuntime::has_selected_pure_model(
  self : Self,
  journal : @installed_host.NativeLocalJournalCapture,
) -> Bool {
  if journal.sdk_mock_project_selected() {
    return true
  }
  // The Operator opening holds the settings selected for this original Read.
  // A physical HTTP port can also be installed on an Operator with no Model.
  guard self.retained is Some(adopted) else { return false }
  let http_installed = adopted.operator_model_http_installations() is Some(_) &&
    self.runtime is Some(runtime) &&
    runtime.has_model_http_transport()
  let registered_installed = adopted.operator_registered_model_installations()
    is Some(_) &&
    self.registered_sdk is Some(_)
  http_installed || registered_installed
}

///|
fn InstalledLocalCheckWork::run(
  self : Self,
  original : InstalledLocalRuntime,
  journal : @installed_host.NativeLocalJournalCapture,
  runtime : @installed_host.NativeLocalPackagedRuntime,
  input : InstalledLocalCheckInput,
  scope : String,
  environment : @checked.CheckEnvironment,
  publication : @source_publication.PreparedPublishedQueryEnvironment,
  publication_wire : String,
  namespace_evidence~ : @installed_host.NativeLocalCheckNamespaceEvidence? = None,
  debug_entry_installed~ : Bool = false,
  static_read~ : InstalledLocalStaticRead? = None,
  registered_mappings~ : @local.RegisteredEffectCheckMappings = @local.RegisteredEffectCheckMappings::empty(),
) -> Result[String, String] {
  let policy = @client.client_local_resource_policy()
  let limits = original.request_limits
  guard @client.client_local_request_window(limits)
    is Some((initial_bytes, grow_window)) else {
    return Err("ClientHostFailure")
  }
  guard self.scope.acquire(
      initial_bytes,
      limits,
      { bootstrap_retained: 1048576L, bootstrap_execution: 1048576L, },
      grow_in_process_window=grow_window,
    )
    is Ok((_, initial)) &&
    @client.begin_backed_request_preparation(
      initial,
      input,
      policy,
      memory=Some((limits.retained_bytes, limits.execution_bytes)),
    )
    is Ok(parent) else {
    return Err("ClientHostFailure")
  }
  self.parent = Some(parent)
  guard self.scope.enter() is Ok(_) else {
    return Err("ClientDispatchCleanupPending")
  }
  self.entered = true
  // The SDK captured these immutable strings before entering the Host. Bind
  // their actual wire footprint to this Request before parsing or checking.
  let wire_bytes = @utf8.encode(input.document).length().to_int64() +
    input.declarations
    .map(body => @utf8.encode(body).length().to_int64())
    .unwrap_or(0L) +
    input.parameters
    .map(body => @utf8.encode(body).length().to_int64())
    .unwrap_or(0L)
  guard wire_bytes < 2147483519L &&
    @client.reserve_request_native_intake_wire(
      parent,
      input,
      Int64::max(1L, wire_bytes).to_int(),
    )
    is Ok(_) else {
    return Err("ClientHostFailure")
  }
  let check_document = () => {
    Ok(
      @client.prepare_request_native_document_check(
        parent,
        input,
        input.document,
        input.format,
        input.parameters,
        input.declarations,
        environment,
        publication,
        static_check=static_read is None,
      ),
    ) catch {
      issue => Err(issue)
    }
  }
  if static_read is Some(read) {
    match check_document() {
      Ok(_) => ()
      Err(issue) =>
        return Err(
          installed_plan_refusal(
            issue,
            installed_static_read_request_issue(read.explanation),
          ),
        )
    }
    let (bytes, nodes, depth) = read.limits
    let manifests = @installed_host.native_local_request_compilation_manifests()
    let kind = @client.finish_request_checked_computation(
      parent, input, environment, publication,
    ) catch {
      issue =>
        return Err(installed_plan_refusal(issue, "InvalidClientHostPlanView"))
    }
    let infers = if read.explanation ||
      (kind == @client.Effect && journal.sdk_mock_project_selected()) {
      match
        self.prepare_static_model_graphs(
          original, journal, runtime, parent, input, kind,
        ) {
        Ok(graphs) => graphs
        Err("InvalidClientHostPlanView") if read.explanation =>
          return Err("InvalidClientHostStaticExplanationView")
        Err(issue) => return Err(issue)
      }
    } else {
      []
    }
    if read.explanation {
      guard @client.client_local_preparation_initial_limits(policy)
        is Some(work) else {
        return Err("StaticExplanationReadLimit")
      }
      let explanation = match kind {
        Pure =>
          @client.request_prepared_static_pure_explanation_output(
            parent,
            input,
            manifests,
            bytes,
            nodes,
            depth,
            work.planning_work,
            None,
            debug_entry_installed~,
            infers~,
          )
        Effect =>
          @client.request_prepared_static_effect_explanation_wire(
            parent,
            input,
            manifests,
            bytes,
            nodes,
            depth,
            work.planning_work,
            infers~,
          )
      }
      return explanation.map_err(issue => {
        match issue {
          Encoding(_) | Presentation(ExplanationPresentationLimit) =>
            "StaticExplanationReadLimit"
          _ => "InvalidClientHostStaticExplanationView"
        }
      })
    }
    try {
      return Ok(
        @client.request_prepared_static_plan_view(
          parent,
          input,
          manifests,
          bytes,
          nodes,
          depth,
          infers~,
          inspect_installed=true,
          debug_entry_installed~,
        ),
      )
    } catch {
      issue =>
        return Err(installed_plan_refusal(issue, "InvalidClientHostPlanView"))
    }
  }
  guard original.check_observation(
      input,
      scope,
      environment,
      publication_wire,
      namespace_evidence~,
      registered_mappings~,
    )
    is Some(observation) else {
    return Err("ClientHostFailure")
  }
  if input.scope == "template_only" {
    // The existing template checker retains conditions on missing inputs.
    // Those conditions cannot be inferred from a bound diagnostic.
    return @client.project_local_template_check(
      parent,
      input,
      input.document,
      input.format,
      input.declarations,
      environment,
      observation,
    ).map_err(_ => "ClientHostFailure")
  }
  let checked = check_document()
  let model_installed = if checked is Ok(_) {
    match
      self.check_static_model_tasks(original, journal, runtime, parent, input) {
      Ok(available) => available
      Err(issue) => return Err(issue)
    }
  } else {
    false
  }
  @client.project_local_bound_check(
    parent,
    input,
    checked,
    input.document,
    input.format,
    input.parameters,
    input.declarations,
    observation,
    model_installed~,
  ).map_err(_ => "ClientHostFailure")
}

///|
fn installed_static_plan_limits(
  request : InstalledLocalCheckRequest,
) -> (Int32, Int32, Int32)? {
  let bytes = installed_static_number(
    installed_check_field(request, "maxWireBytes"),
  )
  let nodes = installed_static_number(
    installed_check_field(request, "maxNodes"),
  )
  let depth = installed_static_number(
    installed_check_field(request, "maxDepth"),
  )
  guard @host.client_static_plan_limits_valid(bytes, nodes, depth) else {
    return None
  }
  Some((bytes.to_int(), nodes.to_int(), depth.to_int()))
}

///|
#export_name("clientInstalledLocalStaticPlan")
pub fn client_installed_local_static_plan(
  lease : InstalledLocalSdkLease,
  request : InstalledLocalCheckRequest,
  explanation : Bool,
) -> Result[String, String] {
  guard lease.connection.is_open() else { return Err("ClientConnectionDenied") }
  guard installed_static_plan_limits(request) is Some(limits) else {
    return Err(installed_static_read_request_issue(explanation))
  }
  lease.original.check_installed_request(
    request,
    connection=Some(lease.connection),
    static_read=Some({ limits, explanation, }),
  )
}

///|
#export_name("clientInstalledConfiguredHttpsStaticPlan")
pub fn client_installed_configured_https_static_plan(
  original : InstalledLocalRuntime,
  principal : String,
  account : () -> Bytes?,
  request : InstalledLocalCheckRequest,
  explanation : Bool,
) -> Result[String, String] {
  guard original.configured_https_scope is Some(_) else {
    return Err("ClientConnectionDenied")
  }
  guard installed_static_plan_limits(request) is Some(limits) else {
    return Err(installed_static_read_request_issue(explanation))
  }
  original.check_installed_request(
    request,
    https=Some((principal, account)),
    static_read=Some({ limits, explanation, }),
  )
}

///|
#external
pub type InstalledLocalCheckReply

///|
extern "js" fn installed_check_reply(wire : String) -> InstalledLocalCheckReply = "wire => JSON.parse(wire)"

///|
extern "js" fn InstalledLocalCheckReply::outcome(self : Self) -> String = "reply => reply.outcome"

///|
extern "js" fn InstalledLocalCheckReply::verdict(self : Self) -> String? = "reply => reply.report?.verdict"

///|
extern "js" fn installed_check_monotonic_time() -> Double = "() => performance.now()"

///|
fn InstalledLocalRuntime::observe_installed_check(
  self : Self,
  request : InstalledLocalCheckRequest,
  connection~ : @host.ClientLocalConnectionLease? = None,
  https~ : (String, () -> Bytes?)? = None,
  traceparent~ : String? = None,
) -> Result[InstalledLocalCheckReply, String] {
  let observe = self.run_observer.bind(observer => observer.observe_check())
  let started = observe.map(_ => installed_check_monotonic_time())
  self
  .check_installed_request(request, connection~, https~)
  .map(wire => {
    // Decode the same reply the transport returns, after the original Read
    // and checker scope have both returned.
    let reply = installed_check_reply(wire)
    if (observe, started) is (Some(emit), Some(started_at)) &&
      reply.outcome() == "completed" &&
      reply.verdict() is Some(verdict) {
      let outcome = match verdict {
        "invalid" => Some("failed")
        "verified" => Some("succeeded")
        "undetermined" => Some("unknown")
        _ => None
      }
      if outcome is Some(outcome) {
        emit(
          verdict,
          outcome,
          installed_check_monotonic_time() - started_at,
          traceparent,
        )
      }
    }
    reply
  })
}

///|
#export_name("clientInstalledLocalCheck")
pub fn client_installed_local_check(
  lease : InstalledLocalSdkLease,
  request : InstalledLocalCheckRequest,
) -> Result[InstalledLocalCheckReply, String] {
  guard lease.connection.is_open() else { return Err("ClientConnectionDenied") }
  lease.original.observe_installed_check(
    request,
    connection=Some(lease.connection),
  )
}

///|
#export_name("clientInstalledConfiguredHttpsCheck")
pub fn client_installed_configured_https_check(
  original : InstalledLocalRuntime,
  principal : String,
  account : () -> Bytes?,
  request : InstalledLocalCheckRequest,
  traceparent : String,
) -> Result[InstalledLocalCheckReply, String] {
  guard original.configured_https_scope is Some(_) else {
    return Err("ClientConnectionDenied")
  }
  original.observe_installed_check(
    request,
    https=Some((principal, account)),
    traceparent=Some(traceparent),
  )
}

///|
fn installed_check_unavailable(
  original : InstalledLocalRuntime,
) -> Result[String, String] {
  original.crypto
  .random_bytes(16)
  .map(correlation => {
    @local.client_program_check_unavailable(
      "corr:" + @sha.hex_bytes(correlation),
    )
  })
  .map_err(_ => "ClientHostFailure")
}

///|
fn InstalledLocalRuntime::check_installed_request(
  original : Self,
  request : InstalledLocalCheckRequest,
  connection~ : @host.ClientLocalConnectionLease? = None,
  https~ : (String, () -> Bytes?)? = None,
  static_read~ : InstalledLocalStaticRead? = None,
) -> Result[String, String] {
  guard original.journal is Some(journal) && original.runtime is Some(runtime) else {
    return Err("ClientConnectionDenied")
  }
  guard original.static_check is None &&
    original.foreground_submission() is None else {
    return Err("ClientDispatchCleanupPending")
  }
  let planning = static_read is Some(_)
  let explaining = static_read.map(read => read.explanation).unwrap_or(false)
  guard installed_local_check_input(request, planning~) is Some(input) else {
    return Err(
      if planning {
        installed_static_read_request_issue(explaining)
      } else {
        "InvalidCheckRequest"
      },
    )
  }
  let unavailable = () => {
    if planning {
      Err("ClientConnectionDenied")
    } else {
      installed_check_unavailable(original)
    }
  }
  let observe_https = () => https.map(pair => (pair.0, (pair.1)()))
  let result = journal.with_original_read(_ => {
    let subject = observe_https()
    let https_subject = if subject is Some((principal, account)) {
      guard journal.configured_https_check_subject_in_original_read(
          principal, account,
        )
        is Ok(selected) else {
        return unavailable()
      }
      Some(selected)
    } else {
      None
    }
    guard journal.bind_adopted_sdk_run_policy_in_original_read() is Ok(policy) &&
      journal.bind_adopted_sdk_runtime_in_original_read(
        runtime,
        policy,
        capacity_policy=original.capacity_policy,
      )
      is Ok(_) else {
      return Err("ClientConnectionDenied")
    }
    let (principal, subject_connection) = policy.subjects()
    let (scope, https_visibility) = match https_subject {
      Some(subject) => {
        guard subject.principal == principal &&
          subject.connection == subject_connection else {
          return unavailable()
        }
        (subject.scope, Some(subject.visible))
      }
      None => {
        guard journal.authority_scope_cid_in_original_read(
            principal, subject_connection,
          )
          is Ok(scope) else {
          return Err("ClientConnectionDenied")
        }
        (scope, None)
      }
    }
    let may_explain = fn(https_subject : (String, Bytes?)?) {
      let authority = match https_subject {
        Some((caller, Some(account))) =>
          journal.admit_configured_https_run_read_in_original_read(
            caller, account,
          )
        Some((_, None)) => return false
        None =>
          journal.admit_run_read_in_original_read(principal, subject_connection)
      }
      authority is Ok(read) && read.run_read_scope() == scope
    }
    if explaining && !may_explain(subject) {
      return Err("RunObservationAccessDenied")
    }
    guard journal.adopted_sdk_request_environment_in_original_read(policy)
      is Ok(context) else {
      return Err("ClientHostFailure")
    }
    guard original.read.prepare_local_request_scope(input) is Some(scope_owner) else {
      return Err("ClientHostFailure")
    }
    let check : InstalledLocalCheckWork = {
      connection,
      file: @installed_host.NativeLocalFileRun::new(),
      scope: scope_owner,
      parent: None,
      effect_plan_input: None,
      program_plan_input: None,
      entered: false,
    }
    original.static_check = Some(check)
    let registered_mappings = Ref(@local.RegisteredEffectCheckMappings::empty())
    let visible = https_visibility.unwrap_or(
      policy.source_diagnostic_visibility(journal),
    )
    let request_context = journal
      .registered_effect_request_environment_in_original_read(
        context,
        visible,
        observe_mappings=if static_read is None {
          Some(mappings => registered_mappings.val = mappings)
        } else {
          None
        },
      )
      .map_err(_ => None)
      .bind(context => {
        check.file
        .prepare_adopted_source_context(
          journal,
          runtime,
          context,
          policy,
          scope,
          original.project_files,
          checking=true,
          https_visibility~,
          describe_site=original
            .site_source_ports()
            .map(ports => ports.describe),
          project_http=original.project_http,
          https_subject~,
        )
        .map_err(issue => {
          match issue {
            LocalIcebergUnsupported(source) => Some(source)
            _ => None
          }
        })
      })
    if request_context is Err(Some(source)) {
      guard original.return_static_check(check) is Ok(_) else {
        return Err("ClientDispatchCleanupPending")
      }
      guard connection.map(lease => lease.is_open()).unwrap_or(true) else {
        return Err("ClientConnectionDenied")
      }
      let current_subject = observe_https()
      if explaining && !may_explain(current_subject) {
        return Err("RunObservationAccessDenied")
      }
      let visible = match current_subject {
        None => policy.source_diagnostic_visibility(journal)
        Some((caller, account)) => {
          guard journal.configured_https_check_subject_in_original_read(
              caller, account,
            )
            is Ok(current) &&
            current.scope == scope else {
            return unavailable()
          }
          current.visible
        }
      }
      if !visible(source, "files") {
        return unavailable()
      }
      return Err(
        @host.client_project_local_files_issue_code(
          @host.LocalIcebergUnsupported,
        ),
      )
    }
    let debug_entry_installed = planning &&
      policy.allows_initial_debug_control(journal, check_subject=https_subject)
    guard request_context is Ok((environment, publication, publication_wire)) else {
      return original
        .return_static_check(check)
        .bind(_ => Err("ClientHostFailure"))
    }
    let namespace_evidence = if static_read is None {
      check.file.check_namespace_evidence_in_original_read(
        journal,
        context,
        environment,
        publication,
        publication_wire,
        principal,
        scope,
        input.format,
        https_subject~,
        describe_site=original.site_source_ports().map(ports => ports.describe),
      )
    } else {
      None
    }
    guard journal.suspend_original_read_for_preparation() is Ok(_) else {
      return original
        .return_static_check(check)
        .bind(_ => Err("ClientHostFailure"))
    }
    let report = check.run(
      original,
      journal,
      runtime,
      input,
      scope,
      environment,
      publication,
      publication_wire,
      namespace_evidence~,
      static_read~,
      debug_entry_installed~,
      registered_mappings=registered_mappings.val,
    )
    let cleanup = original.return_static_check(check)
    let returned = journal.resume_original_read_after_preparation()
    guard cleanup is Ok(_) && returned is Ok(_) else {
      return Err("ClientDispatchCleanupPending")
    }
    guard connection.map(lease => lease.is_open()).unwrap_or(true) else {
      return Err("ClientConnectionDenied")
    }
    let current = if explaining ||
      debug_entry_installed ||
      namespace_evidence is Some(_) {
      observe_https()
    } else {
      None
    }
    if namespace_evidence is Some(evidence) {
      let current_subject = match current {
        None => None
        Some((caller, account)) =>
          match
            journal.configured_https_check_subject_in_original_read(
              caller, account,
            ) {
            Ok(value) if value.scope == scope => Some(value)
            _ => return installed_check_unavailable(original)
          }
      }
      if !evidence.current(journal, principal, https_subject=current_subject) {
        return installed_check_unavailable(original)
      }
    }
    if debug_entry_installed {
      let checked = match current {
        Some((caller, account)) =>
          match
            journal.configured_https_check_subject_in_original_read(
              caller, account,
            ) {
            Ok(value) => Some(value)
            Err(_) => return Err("ClientConnectionDenied")
          }
        None => None
      }
      guard policy.allows_initial_debug_control(journal, check_subject=checked) else {
        return Err("ClientConnectionDenied")
      }
    }
    if explaining {
      // Read the current Account after the compiler's scope has returned.
      if !may_explain(current) {
        return Err("RunObservationAccessDenied")
      }
    } else {
      guard journal.authority_scope_cid_in_original_read(
          principal, subject_connection,
        )
        is Ok(current) &&
        current == scope else {
        return Err("ClientConnectionDenied")
      }
    }
    report
  })
  result.map_err(_ => "ClientConnectionDenied").bind(value => value)
}
