///|
fn native_mock_effect_captured_rows(
  result : @local_host.NativeLocalEffectUnitResult,
) -> Json raise {
  let capture = result._retained_dependency.unwrap()
  let relation = @run_host.client_effect_dependency_capture_body_at(capture, 0).unwrap()
  let (bytes, nodes, depth) = @publication.captured_effect_dependency_body_wire_usage(
    relation,
  ).unwrap()
  let rows = @run_host.client_effect_dependency_capture_relation_rows(
    capture,
    result.artifact.unwrap(),
    bytes,
    nodes,
    depth,
  ).unwrap()
  let values = []
  for index in 0..<@canonical.array_count(rows) {
    let row = @canonical.array_at(rows, index).unwrap()
    values.push(
      @json.parse(@canonical.stringify_value(row, bytes, nodes, depth)),
    )
  }
  Json::array(values)
}

///|
fn local_project_effect_inputs(
  prepared : @run_host.PreparedClientEffectComputation,
  project : LocalProjectMockDeclarations,
  contracts : @local_values.ClientInstalledSequenceContracts,
) -> @local_host.NativeRegisteredEffectInputs raise ClientStop {
  let selection = @local_host.select_native_local_registered_effect_inputs(
    prepared,
  ).unwrap_or_else(() => stop("LocalOriginalSourceUnavailable"))
  let acquisitions = match selection {
    NoAcquisitions(inputs) => return inputs
    Acquisitions(acquisitions) => acquisitions
  }
  let protocols = match
    (
      @env.get_env_var("ACTQL_TEST_NATIVE_QUERY_CONTRACT"),
      @env.get_env_var("ACTQL_TEST_NATIVE_EVIDENCE_CONTRACT"),
    ) {
    (Some(query), Some(evidence)) => Some((query, evidence))
    _ => None
  }
  let readers = @local_host.NativeLocalFileRun::new().request_source_readers(
    None,
    None,
    declarations=project.active_source_declarations(),
  )
  acquisitions
  .bind_readers(readers, protocols, contracts)
  .unwrap_or_else(() => stop("LocalOriginalSourceUnavailable"))
}

///|
fn native_mock_effect_managed_plan(
  first : @local_host.NativeLocalEffectCompilation,
  inputs : @local_host.NativeRegisteredEffectInputs,
  mock : LocalProjectMockDeclarations,
  contracts : @local_values.ClientInstalledSequenceContracts,
  provider : @local_compute.ManagedProvider,
  record_bytes : Int32,
  capture_recipes~ : Array[Array[@execution.ExecutionCapacity]] = [],
) -> @local_values.ClientInstalledEffectManagedPlan raise ClientStop {
  guard first._retained_models.length() == 1 else {
    stop("LocalOriginalEffectPlanUnavailable")
  }
  let limits = first._retained_models[0]._retained_limits
  let model = match first.prepare_file_model_demand() {
    Ok(demand) => demand
    Err(PublicationCapacity) =>
      stop("LocalOriginalModelPublicationCapacityUnavailable")
    Err(ExecutionCapacity) => stop("LocalOriginalEffectCapacityUnavailable")
    Err(Managed) => stop("LocalOriginalEffectPlanUnavailable")
  }
  native_mock_effect_source_plan(
    first,
    inputs,
    mock,
    contracts,
    limits.identity.wire,
    record_bytes,
    capture_recipes,
    model=Some(model),
    provider_factory=_ => [provider],
  )
}

///|
fn native_mock_effect_source_plan(
  first : @local_host.NativeLocalEffectCompilation,
  inputs : @local_host.NativeRegisteredEffectInputs,
  mock : LocalProjectMockDeclarations,
  contracts : @local_values.ClientInstalledSequenceContracts,
  wire : @execution.RowWireLimits,
  record_bytes : Int32,
  capture_recipes : Array[Array[@execution.ExecutionCapacity]],
  values~ : LocalValuesInstallation? = None,
  model~ : @local_values.ClientInstalledEffectModelDemand? = None,
  report~ : (@local_values.ClientInstalledManagedRunIssue) -> Unit = _ => (),
  provider_factory~ : (@execution.ExecutionCapacity) -> Array[
    @local_compute.ManagedProvider,
  ],
) -> @local_values.ClientInstalledEffectManagedPlan raise ClientStop {
  guard mock.write_installations is Some(installations) else {
    stop("LocalOriginalEffectImplementationUnavailable")
  }
  first.prepare_file_plan(
    inputs,
    installations,
    contracts,
    wire,
    record_bytes,
    capture_recipes,
    values~,
    model~,
    provider_factory~,
  ) catch {
    TargetUnavailable => stop("LocalOriginalEffectImplementationUnavailable")
    CapacityUnavailable | ModelDemand(ExecutionCapacity) =>
      stop("LocalOriginalEffectCapacityUnavailable")
    ModelDemand(PublicationCapacity) =>
      stop("LocalOriginalModelPublicationCapacityUnavailable")
    ModelUnavailable | ModelDemand(Managed) =>
      stop("LocalOriginalEffectPlanUnavailable")
    HttpSourceUnavailable => stop("LocalOriginalModelHttpEffectUnavailable")
    Managed(issue) => {
      report(issue)
      stop("LocalOriginalEffectPlanUnavailable")
    }
  }
}

///|
// Actual retained Native Request facility. The producer token is component
// DATA; no Account, Journal, Runtime/Host authority or durable Run is supplied.
priv struct NativeMockReadmeRequestFacility {
  arena : @initial_arena.InstalledArenaHost
  domain : @initial_arena.InstalledArenaDomain
  physical : @initial_arena.InstalledArenaRetainedExecution
  parent : @local_values.ClientRequestPreparation[Array[Int32]]
  input : Array[Int32]
  mut run : @local_values.ClientInstalledManagedRun?
}

///|
fn native_mock_readme_request_facility() -> NativeMockReadmeRequestFacility raise {
  let input = [1]
  // Use the existing ordinary initial Request policy without lowering its
  // checked demand or raising a logical cap to make this Program pass.
  let policy = @local_values.client_local_preparation_initial_limits(
    @local_values.client_local_resource_policy(),
  ).unwrap()
  let payload = policy.retained_bytes + policy.execution_bytes
  let domain_bytes = local_command_domain_bytes(payload).unwrap()
  let bytes = domain_bytes * 2L
  let arena = @initial_arena.prepare_installed_arena_host(
    "0123456789012345678901234567890123456789",
    Bytes::make(32, 17),
    1L,
    bytes,
    {
      // The parent must supply the actual SAME child declarations. The old
      // generic 100000/100GB fixture was smaller than ordinary graph_work
      // and its declared transfer quota, before any Program was inspected.
      planning_work: policy.planning_work * 2,
      attempts: policy.attempts * 2,
      holdings: policy.holdings * 2,
      transfer_bytes: policy.transfer_bytes * 2L,
      retained_bytes: 0L,
      execution_bytes: bytes,
    },
    65536L,
  ).unwrap()
  arena.acquire().unwrap()
  let backing = arena.borrow_backing().unwrap()
  arena.enter_backing_borrow_scope(backing).unwrap()
  let domain = match
    arena.prepare_domain_in_process(backing, domain_bytes, policy).unwrap() {
    @initial_arena.PreparedDomain(value) => value
    @initial_arena.PendingDomain(_, issue) =>
      fail("README Request domain pending: " + @debug.to_string(issue))
  }
  arena.transfer_domain(domain).unwrap()
  arena.leave_backing_borrow_scope(backing).unwrap()
  arena.return_backing_borrow(backing).unwrap()
  arena.prepare_domain_read(domain).unwrap()
  let (physical, initial) = match
    arena
    .prepare_domain_retained_request_execution(domain, input, {
      bootstrap_retained: 1048576L,
      bootstrap_execution: 1048576L,
    })
    .unwrap() {
    @initial_arena.ReadyRequestExecution(physical, initial) =>
      (physical, initial)
    @initial_arena.PendingRequestExecution(_, _) =>
      fail("README initial Request pending")
  }
  // Match the ordinary command: the Request control precedes payload entry
  // and remains in its original outer lifetime through physical retirement.
  let parent = @local_values.begin_backed_request_preparation(
    initial,
    input,
    @local_values.client_local_resource_policy(),
  ).unwrap()
  { arena, domain, physical, parent, input, run: None, }
}

///|
fn native_mock_readme_local_issue(
  issue : @checked.LocalConstructionFailure,
) -> String {
  match issue {
    Units(UnclosedSourceExecution(stage, input)) =>
      "Units.UnclosedSourceExecution(" +
      stage.to_string() +
      "," +
      input.to_string() +
      ")"
    Units(UnclosedPublicationPolicy(stage, input)) =>
      "Units.UnclosedPublicationPolicy(" +
      stage.to_string() +
      "," +
      input.to_string() +
      ")"
    Units(_) => "Units"
    Template(_, cause) => {
      let label = match cause {
        BudgetExceeded => "BudgetExceeded"
        Capacity(_) => "Capacity"
        Semantics(_) => "Semantics"
        Definition(_) => "Definition"
        Orders(_, _) => "Orders"
        Profiles(_, _) => "Profiles"
        Values(_, _, _) => "Values"
        Pipeline(_, _) => "Pipeline"
        Context(_, _) => "Context"
        Publication(_, _) => "Publication"
        Contracts(_) => "Contracts"
        ConsumerDeclaration(_, _) => "ConsumerDeclaration"
      }
      "Template." + label
    }
    InvalidLimits => "InvalidLimits"
    Program(_) => "Program"
    CapacityInputs(_) => "CapacityInputs"
    Environment(_) => "Environment"
    Source(Requests(Requests(Facts(cause)))) =>
      "Source.Requests.Requests.Facts(" + @debug.to_string(cause.kind) + ")"
    Source(Requests(Requests(Join(stage, cause)))) =>
      "Source.Requests.Requests.Join(" +
      stage.to_string() +
      "," +
      @debug.to_string(cause.kind) +
      ")"
    Source(Requests(Requests(Stage(stage, cause)))) => {
      let label = match cause {
        InvalidLimits => "InvalidLimits"
        ForeignRequests => "ForeignRequests"
        WorkLimit => "WorkLimit"
        PartialCorrelation(_) => "PartialCorrelation"
        MissingKeyedConsumer(_) => "MissingKeyedConsumer"
        InvalidKeyedConsumer(_, _) => "InvalidKeyedConsumer"
        Mode(_, _) => "Mode"
        Request(_, _) => "Request"
        Binding(_, _) => "Binding"
      }
      "Source.Requests.Requests.Stage(" + stage.to_string() + "," + label + ")"
    }
    Source(Requests(Rows(Stage(stage, cause)))) =>
      "Source.Requests.Rows.Stage(" +
      stage.to_string() +
      "," +
      @debug.to_string(cause) +
      ")"
    Source(Requests(Capacity(Stage(stage, cause)))) =>
      "Source.Requests.Capacity.Stage(" +
      stage.to_string() +
      "," +
      @debug.to_string(cause) +
      ")"
    Source(Requests(cause)) => {
      let label = match cause {
        InvalidLimits => "InvalidLimits"
        BudgetExceeded => "BudgetExceeded"
        Declarations(_) => "Declarations"
        Slots(_) => "Slots"
        Requests(_) => "Requests"
        Rows(_) => "Rows"
        Policy(_) => "Policy"
        Capacity(_) => "Capacity"
        Producers(_) => "Producers"
      }
      "Source.Requests." + label
    }
    Source(cause) => {
      let label = match cause {
        DeclarationWorkLimit => "DeclarationWorkLimit"
        CapacityMetadataBudget => "CapacityMetadataBudget"
        UnsupportedBindings(_) => "UnsupportedBindings"
        UnsupportedEffects(_) => "UnsupportedEffects"
        Requests(_) => "Requests"
        RequestForm(_) => "RequestForm"
        Checks(_) => "Checks"
        Identity(_) => "Identity"
        Declarations(_) => "Declarations"
        Registration(_) => "Registration"
        SourceView(_) => "SourceView"
      }
      "Source." + label
    }
    Closure(_) => "Closure"
  }
}

///|
fn native_mock_readme_phase_issue(
  issue : @local_values.ClientRequestPreparationIssue,
) -> String {
  match issue {
    ProgramCheck(EffectInput(Computation(cause))) =>
      "ProgramCheck.EffectInput.Computation." +
      native_mock_readme_local_issue(cause)
    ProgramCheck(EffectInput(cause)) => {
      let label = match cause {
        InvalidLimits => "InvalidLimits"
        InvalidProgram(_) => "InvalidProgram"
        Headers(_) => "Headers"
        MissingEffects => "MissingEffects"
        Computation(_) => "Computation"
        Phase(_) => "Phase"
      }
      "ProgramCheck.EffectInput." + label
    }
    ProgramCheck(EffectCompilation(Graph(cause))) =>
      "ProgramCheck.EffectCompilation.Graph(" + @debug.to_string(cause) + ")"
    ProgramCheck(EffectCompilation(cause)) => {
      let label = match cause {
        Syntax(_) => "Syntax"
        Candidate(_) => "Candidate"
        RequestValuePolicies(_) => "RequestValuePolicies"
        RequestValuePolicyConstruction => "RequestValuePolicyConstruction"
        ReadOnlyEffect => "ReadOnlyEffect"
        Mapping(_) => "Mapping"
        Static(_) => "Static"
        Stage(_) => "Stage"
        Graph(_) => "Graph"
        TargetSelection(_) => "TargetSelection"
      }
      "ProgramCheck.EffectCompilation." + label
    }
    ProgramCheck(cause) => {
      let label = match cause {
        Capacity(_) => "Capacity"
        Check(_) => "Check"
        Catalog(_) => "Catalog"
        SourceRegistration(_) => "SourceRegistration"
        TopologyEntry(_) => "TopologyEntry"
        Prelude(_) => "Prelude"
        Compilation(_) => "Compilation"
        EffectInput(_) => "EffectInput"
        EffectCompilation(_) => "EffectCompilation"
        SourceInput(_) => "SourceInput"
        Work(_) => "Work"
        ChangedInputs => "ChangedInputs"
        WrongPhase => "WrongPhase"
        Overflow => "Overflow"
        RequestPolicySubjects(_) => "RequestPolicySubjects"
      }
      "ProgramCheck." + label
    }
    other => command_preparation_cleanup_cause(CommandRequestPreparation(other))
  }
}

///|
// Closed authored-source diagnosis only. Keep original typed rejection apart
// from a physical construction refusal or missing implementation branch.
fn native_mock_readme_request_issue(
  issue : @local_host.NativeClientSubmittedPreparationIssue,
) -> String {
  match issue {
    RequestPreparation(cause) =>
      "RequestPreparation(" + native_mock_readme_phase_issue(cause) + ")"
    Request(Preparation(cause)) =>
      "Request.Preparation(" + native_mock_readme_phase_issue(cause) + ")"
    StructuralRefusal(_) => "Request.StructuralRefusal"
    Request(CheckOutcome(@checked.Rejected(diagnostic))) => {
      let category = @debug.to_string(@checked.diagnostic_category(diagnostic))
      let cause = match @checked.diagnostic_cause(diagnostic) {
        Program(_) => "Program"
        CapacityInputs(_) => "CapacityInputs"
        Environment(_) => "Environment"
        Source(_) => "Source"
        Closure(_) => "Closure"
        Units(_) => "Units"
        Template(_, _) => "Template"
        InvalidLimits => "InvalidLimits"
      }
      "Request.CheckOutcome.Rejected(" + category + "," + cause + ")"
    }
    Request(CheckOutcome(_)) => "Request.CheckOutcome"
    Request(QuerySyntax(_)) => "Request.QuerySyntax"
    Request(QueryLowering(_)) => "Request.QueryLowering"
    Request(QueryWithParameterLimit(_)) => "Request.QueryWithParameterLimit"
    Request(Publication(_)) => "Request.Publication"
    InvalidSubmittedInput => "InvalidSubmittedInput"
    SubmittedInputLimit => "SubmittedInputLimit"
    Declarations(_) => "Declarations"
    Preparation(_) => "Preparation"
    ReadOnlyEffect => "ReadOnlyEffect"
    RequestBranchUnavailable => "RequestBranchUnavailable"
    RequestNormalization(_) => "RequestNormalization"
    RequestAuthoring(_) => "RequestAuthoring"
  }
}

///|
fn native_mock_readme_static_explain(
  facility : NativeMockReadmeRequestFacility,
  environment : @checked.CheckEnvironment,
  publication : @source_publication.PreparedPublishedQueryEnvironment,
  document : String,
  original : LocalProjectMockDeclarations,
) -> String? raise {
  @local_values.reserve_request_snapshot(
    facility.parent,
    facility.input,
    document.length().to_int64() + 32L,
    document.length().to_int64() + 32L,
  ).unwrap()
  let checked = Ok(
    @local_values.prepare_request_native_document_check(
      facility.parent,
      facility.input,
      document,
      @frontend.Text,
      None,
      None,
      environment,
      publication,
      static_check=false,
    ),
  ) catch {
    issue => Err(issue)
  }
  match checked {
    Err(issue) =>
      return Some(native_mock_readme_request_issue(@local_host.Request(issue)))
    Ok(_) => ()
  }
  let kind = @local_values.finish_request_checked_computation(
    facility.parent,
    facility.input,
    environment,
    publication,
  ) catch {
    issue =>
      return Some(
        "static compilation: " +
        native_mock_readme_request_issue(@local_host.Request(issue)),
      )
  }
  assert_true(kind == @local_values.Effect)
  let body = @local_host.borrow_native_client_request_plan_input(
    facility.parent,
    facility.input,
  ).unwrap()
  guard body is @local_host.Effect(borrow) &&
    @initial_resources.preparation_body_borrow_value(borrow) is Some(prepared) else {
    fail("static explanation original Effect borrow")
  }
  let assets = @run_host.client_local_product_assets()
  let contracts = @local_values.prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let occurrences = @run_host.prepared_client_effect_infer_occurrences(prepared).unwrap()
  assert_eq(occurrences.length(), 1)
  guard original.prepare_request_models(
      facility.parent,
      facility.input,
      prepared,
      environment,
      contracts,
    )
    is Ok(models) else {
    fail("expected the original Model plan")
  }
  let result = @local_values.request_prepared_static_view(
    facility.parent,
    facility.input,
    native_request_manifests,
    StaticPlan(InspectUnavailable),
    {
      limits: (65536, 8192, 64),
      max_work: 10000,
      model_content_policy_wire: Some(assets.result_policy),
      infers: models.map(value => value.graph),
      debug_entry_installed: false,
      sources: StaticSourcesUnavailable,
    },
  )
  @local_host.return_native_client_submitted_request_body(body).unwrap()
  |> ignore
  match result {
    Err(issue) => return Some("static projection: " + @debug.to_string(issue))
    Ok(view) => {
      assert_true(view.contains("actql-effectful-static-plan-view/0.1"))
      assert_true(view.contains("\"provider_io\":0"))
      assert_true(view.contains("\"state\":\"unknown\""))
      return None
    }
  }
}

///|
// All new Request/body aliases leave this frame before its issuer closes the
// physical payload. Metadata belongs to its separately retained original Read.
async fn native_mock_readme_request_payload(
  facility : NativeMockReadmeRequestFacility,
  environment : @checked.CheckEnvironment,
  publication : @source_publication.PreparedPublishedQueryEnvironment,
  document : String,
  original : LocalProjectMockDeclarations,
  effect_compilation : Bool,
  effect_source_inputs : Bool,
  content_join : Bool,
  check_policy~ : Bool = false,
  effect_result_source~ : Bool = false,
  effect_recipe~ : Bool = false,
  effect_material_restore~ : Bool = false,
  static_explain~ : Bool = false,
) -> String? {
  facility.arena.enter_domain_retained_execution(facility.physical).unwrap()
  if static_explain {
    let issue = native_mock_readme_static_explain(
      facility, environment, publication, document, original,
    )
    ignore(
      @local_values.abort_request_preparation_after_cleanup(facility.parent),
    )
    facility.arena
    .leave_domain_retained_execution(facility.physical)
    .native_content_join_stage("leave same original Native Request frame")
    return issue
  }
  let wire : Json = {
    "kind": "aql",
    "input": { "text": Json::string(document), "format": "aql-text" },
    "parameters": null,
  }
  let wire = @local_host.local_project_mock_relation_wire(wire).unwrap()
  let intent = @run_host.prepare_client_submitted_intent(wire, 65536, 8192, 64).unwrap()
  let verified = Ref(0)
  let declined = Ref(0)
  let result = @local_host.prepare_native_client_submitted_request_input(
    facility.parent,
    facility.input,
    intent,
    environment,
    publication,
    verify_request_value_policy=if check_policy {
      Some(subject => {
        // This is the original Host callback, before the first compilation or
        // body borrow. Failed phase observation cannot construct a new body.
        assert_true(
          @local_values.borrow_request_effect_plan_input(
            facility.parent,
            facility.input,
          )
          is Err(_),
        ) catch {
          _ => return None
        }
        verified.val += 1
        assert_true(
          original.verify_static_request_policy(
            explain_fixture_environment(),
            subject,
          )
          is None,
        ) catch {
          _ => return None
        }
        let copied = @json.parse(subject) catch { _ => return None }
        if copied is Object(fields) &&
          fields.get("request") is Some(Object(values)) &&
          fields.get("origins") is Some(Object(origins)) &&
          values.contains("paths") {
          values["paths"] = Json::array([Json::string("private-selector")])
          assert_true(
            original.verify_static_request_policy(
              environment,
              @local_host.local_project_mock_relation_wire(copied).unwrap(),
            )
            is None,
          ) catch {
            _ => return None
          }
          values["paths"] = Json::null()
          origins["paths"] = (
            { "origin": "supplied", "parameter": "selector" } : Json)
          assert_true(
            original.verify_static_request_policy(
              environment,
              @local_host.local_project_mock_relation_wire(copied).unwrap(),
            )
            is None,
          ) catch {
            _ => return None
          }
        }
        let policy = original.verify_static_request_policy(environment, subject)
        if policy is None {
          declined.val += 1
        }
        policy
      })
    } else {
      None
    },
  )
  let issue = match result {
    Err(issue) => Some(native_mock_readme_request_issue(issue))
    Ok((preparation, borrow)) => {
      assert_eq(
        @local_host.native_client_submitted_preparation_intent_cid(preparation),
        @run_host.client_submitted_intent_cid(intent),
      )
      let mut body_returned = false
      let branch = match
        @local_host.native_client_submitted_preparation(preparation) {
        EffectComputation(prepared) => {
          let candidate = @run_host.prepared_client_effect_computation_candidate(
            prepared,
          )
          let headers = @checked.effect_program_static_headers(candidate)
          assert_eq(@syntax.effect_header_count(headers), 1)
          assert_eq(
            @syntax.effect_header_kind(
              @syntax.effect_header_at(headers, 0).unwrap(),
            ),
            "update",
          )
          if effect_compilation {
            let assets = @run_host.client_local_product_assets()
            let contracts = @local_values.prepare_installed_sequence_contracts(
              assets.registry,
              assets.values,
              Some(assets.fragment),
              assets.ordered,
            ).unwrap()
            try {
              let models = match
                original.prepare_request_models(
                  facility.parent,
                  facility.input,
                  prepared,
                  environment,
                  contracts,
                ) {
                Ok(value) => value
                Err(issue) => stop(issue)
              }
              let infers = models.map(value => value.graph)
              if infers.length() != 1 {
                stop("LocalOriginalModelGraphCount")
              }
              if check_policy {
                assert_true(verified.val > 0)
                let graph = infers[0]
                let execution = @run_host.client_infer_plan_graph_execution_contract(
                  graph,
                )
                let region = @compiler_environment.model_task_region_at(
                  @compiler_environment.model_execution_task(execution),
                  0,
                ).unwrap()
                match
                  @run_host.admit_client_infer_occurrence_egress(
                    graph.occurrence,
                    execution,
                    () => {
                      Some({
                        classification: @compiler_environment.Public,
                        region,
                        provider_retention: false,
                        training_use: false,
                      })
                    },
                  ) {
                  Ok(_) => ()
                  Err(issue) =>
                    fail(
                      "original README egress: " +
                      @debug.to_string(issue) +
                      "; subjects=" +
                      verified.val.to_string() +
                      "; declined=" +
                      declined.val.to_string(),
                    )
                }
                assert_true(
                  @run_host.admit_client_infer_occurrence_egress(
                    graph.occurrence,
                    execution,
                    () => {
                      Some({
                        classification: @compiler_environment.Unknown,
                        region,
                        provider_retention: false,
                        training_use: false,
                      })
                    },
                  )
                  is Err(@run_host.UnknownClassification),
                )
              }
              let submitted_input_cid = @run_host.client_submitted_intent_cid(
                intent,
              )
              assert_true(
                @local_host.native_client_submitted_preparation_lowered_effect_query(
                  preparation,
                ),
              )
              let request = local_effect_request_identity(
                preparation,
                "sha256:" + "a".repeat(64),
                "original-readme-request",
                submitted_input_cid=Some(submitted_input_cid),
              )
              assert_eq(
                @run_host.client_request_input_cid(request),
                @run_host.source_free_caller_input_intent_cid(),
              )
              try {
                ignore(
                  local_effect_request_identity(
                    preparation,
                    "sha256:" + "a".repeat(64),
                    "original-readme-request",
                    submitted_input_cid=Some("sha256:" + "b".repeat(64)),
                  ),
                )
                fail("a foreign authored Submission cannot select this Request")
              } catch {
                ClientStop(message) =>
                  assert_eq(message, "LocalEffectRequestIdentityUnavailable")
                other => raise other
              }
              let selected_inputs = if effect_source_inputs {
                Some(local_project_effect_inputs(prepared, original, contracts))
              } else {
                None
              }
              let source_inputs = selected_inputs
                .map(inputs => inputs.files())
                .unwrap_or([])
              if effect_source_inputs {
                if source_inputs.length() != 2 {
                  stop("LocalOriginalSourceInputCount")
                }
                if !physical_equal(
                    source_inputs[0]._retained_source,
                    original.sources[0],
                  ) ||
                  !physical_equal(
                    source_inputs[1]._retained_source,
                    original.sources[1],
                  ) ||
                  !(source_inputs[0]._retained_reader is Rows(_)) ||
                  !(source_inputs[1]._retained_reader is Files(_, _)) ||
                  source_inputs[0]._retained_coordinates ==
                  source_inputs[1]._retained_coordinates {
                  stop("LocalOriginalSourceInputsChanged")
                }
              }
              let compiled = local_effect_first_compilation(
                preparation,
                "sha256:" + "a".repeat(64),
                "sha256:" + "b".repeat(64),
                "local-test",
                "original-readme-request",
                "2026-10-10T00:00:00.000Z",
                "2099-01-01T00:00:00.000Z",
                infers~,
                models~,
                request=Some(request),
                source_inputs~,
              )
              if !physical_equal(
                  @run_host.client_effect_compilation_owner(
                    compiled.allowed.compilation,
                  ),
                  prepared,
                ) {
                stop("LocalOriginalEffectCompilationChanged")
              }
              // The first compiler retains the exact early provider/bounds
              // selection. Later execution must not reselect either object.
              assert_true(physical_equal(compiled._retained_models, models))
              assert_true(
                compiled.model_compiled is Some(model_run) &&
                @run_host.check_client_compiled_run_definition(
                  model_run,
                  compiled.definition,
                )
                is Ok(_),
              )
              let saved_policies = if check_policy {
                Some(computation => {
                  @local_host.verify_saved_effect_request_value_policies(
                    computation,
                    @run_host.client_standard_program_preparation_limits().checking.compilation,
                    inventory => {
                      guard @execution.preparation_representation_cost(
                          inventory,
                        )
                        is Some(bytes) &&
                        bytes >= 0L else {
                        return Err(@run_host.RequestValuePolicyConstruction)
                      }
                      Ok(())
                    },
                    subject => {
                      original.verify_restored_static_request_policy(subject)
                    },
                  )
                })
              } else {
                None
              }
              if effect_material_restore {
                let wire = @run_host.client_effect_issued_normalization_materials_wire(
                  compiled.issued.unwrap(),
                )
                let read_with_policies = (candidate : String, reverify : Bool) => {
                  @run_host.admit_client_effect_run_materials(
                    candidate,
                    @publication.publication_contract_identity(
                      compiled.definition,
                    ),
                    { text_time: false, veca: false, },
                    {
                      rela: true,
                      sga: false,
                      tea: false,
                      calendar: false,
                      text_rank: false,
                    },
                    native_request_manifests,
                    {
                      preparation: @run_host.client_standard_program_preparation_limits(),
                      sequence: Explicit(
                        @run_host.client_standard_values_sequence_limits(),
                      ),
                      max_sequence_steps: 1000,
                      max_sequence_work: 1000,
                      max_evidence_bytes: 65536,
                      max_evidence_nodes: 8192,
                      max_evidence_depth: 64,
                    },
                    @run_host.client_standard_effect_computation_limits(),
                    expected_request=Some(compiled.request),
                    request_value_policies=if reverify {
                      saved_policies
                    } else {
                      None
                    },
                    graph=false,
                    before_typed_environment=None,
                    before_compilation=None,
                  )
                }
                if check_policy {
                  assert_true(
                    read_with_policies(wire, false)
                    is Err(Normalization(UnverifiedOriginalMaterials)),
                  )
                }
                let read = (candidate : String) => {
                  read_with_policies(candidate, true)
                }
                let restored = match read(wire) {
                  Ok(value) => value
                  Err(Normalization(UnverifiedOriginalMaterials)) =>
                    fail("Original saved keyed Template did not restore")
                  Err(_) => fail("Original saved keyed materials refused")
                }
                assert_eq(
                  @publication.run_evidence_value_json(
                    @run_host.client_effect_compilation_template(
                      restored.compilation,
                    ),
                  ),
                  @publication.run_evidence_value_json(
                    @run_host.client_effect_compilation_template(
                      compiled.allowed.compilation,
                    ),
                  ),
                )
                assert_true(
                  @run_host.restore_client_effect_run_normalization(restored)
                  is Ok(_),
                )
                guard @json.parse(wire) is Object(fields) &&
                  fields["infer_native_read_profile_json"] is String(profile) else {
                  fail("Original selected native read profile was not retained")
                }
                let malformed = fields.copy()
                malformed["infer_native_read_profile_json"] = Json::number(1)
                assert_true(
                  read(
                    @local_host.local_project_mock_relation_wire(
                      Json::object(malformed),
                    ).unwrap(),
                  )
                  is Err(Input(MaterialsMalformed)),
                )
                let foreign = fields.copy()
                guard @json.parse(profile) is Object(profile_fields) else {
                  fail("Original Native read profile shape")
                }
                profile_fields.remove("transport_cid")
                profile_fields["source_view_contract_cid"] = Json::string(
                  "sha256:" + "0".repeat(64),
                )
                let changed = @publication.seal_publication_contract(
                  "native_file_content_read",
                  @local_host.local_project_mock_relation_wire(
                    Json::object(profile_fields),
                  ).unwrap(),
                  65536,
                  8192,
                  64,
                ).unwrap()
                foreign["infer_native_read_profile_json"] = Json::string(
                  @publication.publication_contract_json(changed),
                )
                assert_true(
                  read(
                    @local_host.local_project_mock_relation_wire(
                      Json::object(foreign),
                    ).unwrap(),
                  )
                  is Err(Input(MaterialsEvidence("infer_execution_contract"))),
                )
                let missing = fields.copy()
                missing.remove("infer_native_read_profile_json")
                assert_true(
                  read(
                    @local_host.local_project_mock_relation_wire(
                      Json::object(missing),
                    ).unwrap(),
                  )
                  is Err(Normalization(UnverifiedOriginalMaterials)),
                )
                assert_eq(
                  @publication.publication_contract_identity(
                    @run_host.client_effect_compilation_compiled_plan(
                      restored.compilation,
                    ),
                  ),
                  @publication.publication_contract_identity(
                    @run_host.client_effect_compilation_compiled_plan(
                      compiled.allowed.compilation,
                    ),
                  ),
                )
                // This isolated restored preparation has no Run borrowers.
                // Cut its existing custody back-references before the same
                // physical Request close checks that all aliases have left.
                @run_host.clear_prepared_client_effect_custody_after_cleanup(
                  restored.prepared,
                )
              }
              let selected = models[0]
              if effect_recipe {
                native_mock_readme_effect_recipe(
                  prepared,
                  original,
                  selected._retained_limits.identity.wire,
                )
              }
              if effect_result_source {
                // The exact original README, original typed Effect compiler
                // and checked Run supply both inventories. No fake Result,
                // Model completion or successful physical execution is issued.
                let bound = @run_host.bind_client_effect_compiled_run(
                  prepared,
                  compiled.allowed,
                  compiled.definition,
                ).unwrap()
                let checked = @run_host.prepared_client_effect_run_graph(bound)
                let graph = @strategy.checked_effect_run_graph(checked)
                let result_task = @strategy.graph_result_task(graph, 0).unwrap()
                let result_root = @strategy.graph_result_occurrence(graph, 0).unwrap()
                assert_true(
                  @strategy.graph_task_output_ports(graph, result_task)
                  .unwrap()
                  .iter()
                  .any(port => {
                    port is TaskNamedOutput(result) &&
                    @execution.managed_result_occurrence_same(
                      result, result_root,
                    )
                  }),
                )

                let members = graph.effect_members()
                assert_eq(members.length(), 1)
                guard members[0] is { header, input: ResultPort(source), } else {
                  fail("missing original Effect Result port")
                }
                let effect_task = @strategy.checked_effect_source_task(source)
                let effect_result = @strategy.checked_effect_source_occurrence(
                  source,
                )
                assert_eq(
                  @syntax.effect_header_source_result(header),
                  Some(@execution.managed_result_occurrence_name(effect_result)),
                )
                assert_true(
                  @strategy.graph_task_output_ports(graph, effect_task)
                  .unwrap()
                  .iter()
                  .any(port => {
                    port is TaskNamedOutput(result) &&
                    @execution.managed_result_occurrence_same(
                      result, effect_result,
                    )
                  }),
                )
                assert_true(effect_task != result_task)

                // The Lookup left input is a checked Task output. Its boundary
                // and the receiving operand survive physical repartitioning.
                let model = @run_host.prepared_client_effect_infer_occurrence(
                  prepared,
                ).unwrap()
                let keyed = @run_host.select_client_effect_model_keyed_acquisition(
                    prepared, model,
                  )
                  .unwrap()
                  .unwrap()
                let binding = @run_host.client_keyed_acquisition_binding(keyed)
                let step = @sourceviews.keyed_join_step(binding.join)
                let target = @sourceviews.keyed_join_left(binding.join)
                let lookup = @strategy.graph_stage_operation_task(
                  graph,
                  binding.stage,
                  step,
                ).unwrap()
                let left = @strategy.graph_stage_target_task(
                  graph,
                  binding.stage,
                  target,
                ).unwrap()
                let task_operations = Array::makei(
                  @strategy.graph_task_count(graph),
                  task => {
                    let interval = @strategy.graph_task_interval(graph, task).unwrap()
                    let owner = @strategy.graph_task_owner(graph, task).unwrap()
                    let prepared = @test_lower.bound_preparation(owner)
                    Array::makei(interval.end - interval.first, index => {
                      @test_lower.operation(
                        @test_lower.node_at(prepared, interval.first + index).unwrap(),
                      )
                    })
                  },
                )
                println(
                  "Native README checked Result/Effect/Lookup-left/Lookup Tasks " +
                  @debug.to_string((result_task, effect_task, left, lookup)) +
                  ", operations by Task " +
                  @debug.to_string(task_operations),
                )
                assert_true(left != lookup)
                assert_true(
                  graph
                  .data_iter()
                  .any(edge => {
                    @strategy.data_edge_producer(edge) == left &&
                    @strategy.data_edge_consumer(edge) == lookup &&
                    @strategy.data_edge_target(edge) == target &&
                    @strategy.data_edge_operation_input(edge) == Some((step, 0))
                  }),
                )
              }
              assert_true(physical_equal(selected.graph, infers[0]))
              guard selected.provider is MockModel(profile, provider) else {
                fail("expected the original Mock provider")
              }
              assert_true(
                physical_equal(profile, original.model_profile.unwrap()),
              )
              assert_true(
                physical_equal(
                  provider,
                  @model.original_model_mock_provider(
                    original.models[0].installation.unwrap(),
                  ).unwrap(),
                ),
              )
              assert_true(selected._retained_limits.model.max_items > 0)
              assert_true(selected._retained_limits.model.ledger.attempts > 0)
              if effect_source_inputs &&
                !physical_equal(compiled._retained_sources, source_inputs) {
                stop("LocalOriginalSourceInputsChanged")
              }
              if content_join {
                guard selected_inputs is Some(inputs) else {
                  fail(
                    "expected the Content Plan to borrow the compiled Source selection",
                  )
                }
                @local_host.return_native_client_submitted_request_body(borrow).unwrap()
                |> ignore
                body_returned = true
                native_mock_readme_content_join(
                  facility,
                  original,
                  prepared,
                  compiled,
                  inputs,
                  contracts,
                  infers[0],
                )
              }
              None
            } catch {
              ClientStop(message) => Some(message)
              error => raise error
            }
          } else {
            None
          }
        }
        _ => Some("original README did not retain Effect computation")
      }
      if !body_returned {
        @local_host.return_native_client_submitted_request_body(borrow).unwrap()
        |> ignore
      }
      branch
    }
  }
  // Match the real command's first logical cleanup: it intentionally remains
  // pending until the SAME Native initializer reports physical retirement.
  // The actual close below still refuses live reservations or aliases.
  if facility.run is None {
    ignore(
      @local_values.abort_request_preparation_after_cleanup(facility.parent),
    )
  }
  facility.arena
  .leave_domain_retained_execution(facility.physical)
  .native_content_join_stage("leave same original Native Request frame")
  issue
}

///|
async fn native_mock_readme_request_in_metadata_read(
  metadata : @initial_arena.InstalledArenaHost,
  read : @initial_arena.InstalledArenaOriginalRead,
  facility : NativeMockReadmeRequestFacility,
  effect_compilation~ : Bool = false,
  effect_source_inputs~ : Bool = false,
  content_join~ : Bool = false,
  static_policy~ : Bool = false,
  authored_predicate~ : Bool = false,
  effect_result_source~ : Bool = false,
  effect_recipe~ : Bool = false,
  effect_material_restore~ : Bool = false,
  static_explain~ : Bool = false,
  static_lookup_metadata~ : Bool = true,
) -> String? {
  let original = native_project_mock_model_fixture(
    if content_join {
      "deal-review"
    } else {
      "deal-review-missing"
    },
  )
  original.prepare_source_declarations().unwrap()
  // Publication needs the same listing reader in both cases. Removing it
  // hides the alias before the compiler can check the lookup policy.
  bind_native_mock_readme_listing(original)
  assert_true(original.file_lookup_policy() is Some(_))
  // Exact metadata-only ports of the existing installation projection. This
  // does not qualify Runtime/Account observations or authorize any operation.
  original.write_installations = Some(
    local_project_mock_write_installations(
      original.sources[0],
      "sha256:" + "d".repeat(64),
      "sha256:" + "8".repeat(64),
    ).unwrap(),
  )
  original
  .prepare_models(
    @run_host.client_local_model_task_limits(),
    local_project_mock_answer_limits(),
    local_utc_now,
  )
  .unwrap()
  let base = explain_fixture_environment()
  let source_environment = if static_lookup_metadata {
    original.prepare_source_environment(base).unwrap()
  } else {
    @local_host.native_local_file_check_environment(
      base,
      original.sources,
      None,
    ).unwrap()
  }
  let environment = original
    .prepare_model_environment(source_environment)
    .unwrap()
  if static_explain {
    let checked = @compiler_environment.check_lookup_execution(
      @checked.checking_environment_wire(environment),
      { max_work: 1000000, max_bytes: 1000000, },
    ).unwrap()
    assert_eq(
      @compiler_environment.lookup_execution_policy(checked) is Some(_),
      static_lookup_metadata,
    )
  }
  let (publication, _) = original
    .prepare_source_publication(environment)
    .unwrap()
  let document = local_project_required_declaration(
    original._retained_project,
    Some("deal-review.aql"),
  ).unwrap()
  let document = if authored_predicate {
    let changed = document.replace(
      old="|> ASSERT UNIQUE BY (id)",
      new="WHERE TRUE\n|> ASSERT UNIQUE BY (id)",
    )
    assert_true(changed != document)
    changed
  } else {
    document
  }
  // The earlier cases intentionally omit payload data. The distinct joined
  // component selects the exact existing template with its fresh data file.
  metadata.leave_domain_original_read(read).unwrap()
  let issue = native_mock_readme_request_payload(
    facility,
    environment,
    publication,
    document,
    original,
    effect_compilation,
    effect_source_inputs,
    content_join,
    check_policy=static_policy,
    effect_result_source~,
    effect_recipe~,
    effect_material_restore~,
    static_explain~,
  )
  facility.arena
  .close_domain_retained_execution(facility.physical)
  .native_content_join_stage("close same original Native Request frame")
  match facility.run {
    Some(run) => {
      @local_values.retire_installed_managed_run(run).native_content_join_stage(
        "same Run retirement after actual Native frame close",
      )
      facility.run = None
    }
    None =>
      @local_values.abort_request_preparation_after_cleanup(facility.parent).unwrap()
  }
  facility.arena
  .close_domain_after_owner_ack(facility.domain)
  .native_content_join_stage("close same original Native Request domain")
  facility.arena
  .try_close()
  .native_content_join_stage("close same original Native Request host")
  metadata.enter_domain_original_read(read).unwrap()
  original.retire_originals().unwrap() |> ignore
  issue
}

///|
async test "Native README original Request verifies static policies before its first Model compilation" {
  native_project_mock_model_backed_read(
    false,
    readme_request=true,
    effect_compilation=true,
    effect_source_inputs=true,
    static_policy=true,
  )
}

///|
async test "Native README Effect result source is distinct from its retained Model root" {
  native_project_mock_model_backed_read(
    false,
    readme_request=true,
    effect_compilation=true,
    effect_source_inputs=true,
    static_policy=true,
    effect_result_source=true,
  )
}

///|
async test "Native README original Request allows an authored TRUE predicate for Model egress" {
  native_project_mock_model_backed_read(
    false,
    readme_request=true,
    effect_compilation=true,
    effect_source_inputs=true,
    static_policy=true,
    authored_predicate=true,
  )
}

///|
async test "Native original whole README checks through the same retained Request and returns its original Effect body" {
  native_project_mock_model_backed_read(false, readme_request=true)
}

///|
fn native_mock_lookup_policy_in_original_read() -> Unit raise {
  let original = native_project_mock_model_fixture("deal-review-missing")
  defer original.retire()
  original.prepare_source_declarations().unwrap()
  assert_true(original.file_lookup_policy() is None)
  original.file_sources = Some([
    @local_host.local_project_mock_file_source(
      original.sources[1],
      "sha256:" + "8".repeat(64),
    ).unwrap(),
  ])
  let selected = original.file_lookup_policy().unwrap()
  guard selected is Object(fields) else {
    fail("selected Native lookup policy")
  }
  let limits = @local_values.client_local_preparation_initial_limits(
    @local_values.client_local_resource_policy(),
  ).unwrap()
  assert_eq(
    fields.get("max_total_decoded_response_bytes"),
    Some(
      Json::number(
        Int64::min(limits.retained_bytes, limits.execution_bytes).to_double(),
      ),
    ),
  )
  assert_eq(
    fields.get("max_request_bytes_per_attempt"),
    Some(
      Json::number(
        @local_host.local_project_mock_file_limits().page.max_bytes.to_double(),
      ),
    ),
  )
  assert_eq(
    fields.get("max_total_duration_ms"),
    Some(
      Json::number(
        @local_host.local_project_mock_file_duration_ms().to_double(),
      ),
    ),
  )
  // An already selected Host policy remains exact, even if tighter. The
  // Source does not replace it with its implementation's default envelope.
  fields["max_total_duration_ms"] = Json::number(100)
  let base = explain_fixture_environment()
  let writer = @encode.writer(4000000, 400000, 64)
  @compiler_environment.emit(@checked.checking_environment_wire(base), writer)
  guard local_project_mock_json(@encode.finish(writer)) is Object(body) &&
    body.get("host_policy_profile") is Some(Object(policy)) else {
    fail("original Host policy")
  }
  policy["lookup_execution"] = selected
  ignore(body.remove("evidence_bundle_cid"))
  let preimage = @local_host.local_project_mock_relation_wire(
    Json::object(body),
  ).unwrap()
  let cid = "sha256:" + @sha.hex(@utf8.encode(preimage))
  body["evidence_bundle_cid"] = Json::string(cid)
  let supplied = local_admitted_check_environment(
    @local_host.local_project_mock_relation_wire(Json::object(body)).unwrap(),
    cid,
  ).unwrap()
  let prepared = original.prepare_source_environment(supplied).unwrap()
  let out = @encode.writer(4000000, 400000, 64)
  @compiler_environment.emit(@checked.checking_environment_wire(prepared), out)
  guard local_project_mock_json(@encode.finish(out)) is Object(merged) &&
    merged.get("host_policy_profile") is Some(Object(actual)) else {
    fail("prepared Host policy")
  }
  assert_eq(actual.get("lookup_execution"), Some(selected))
  original.retire_originals().unwrap() |> ignore
  assert_true(original.file_lookup_policy() is None)
}

///|
async test "Native Mock lookup policy requires selected file originals and preserves explicit Host bounds" {
  native_project_mock_model_backed_read(false, lookup_policy=true)
}

///|
async test "Native original whole README compiles its first Effect Task with the same funded Request Model Graph" {
  native_project_mock_model_backed_read(
    false,
    readme_request=true,
    effect_compilation=true,
  )
}

///|
async test "Native original whole README retains its two distinct checked Source readers before first Effect Task" {
  native_project_mock_model_backed_read(
    false,
    readme_request=true,
    effect_compilation=true,
    effect_source_inputs=true,
  )
}

///|
async test "Native README first compiler retains the same prepared Model provider profile and bounds" {
  native_project_mock_model_backed_read(
    false,
    readme_request=true,
    effect_compilation=true,
    effect_source_inputs=true,
  )
}

///|
test "Native Model selection backs all three simultaneous original vectors" {
  let mock = @local_host.native_local_effect_model_selection_storage(0).unwrap()
  let http = @local_host.native_local_effect_model_selection_storage(
    0,
    mock_work=false,
  ).unwrap()
  // Mock holds its own invocation Work. HTTP reserves its Work under the
  // original Store Read, after acceptance.
  assert_true(mock.record_headers > http.record_headers)
  assert_true(mock.reference_slots > http.reference_slots)
  assert_true(mock.scalar_words > http.scalar_words)
  for (base, mock_work) in [(mock, true), (http, false)] {
    for count in [1, 2] {
      let first = @local_host.native_local_effect_model_selection_storage(
        count,
        mock_work~,
      ).unwrap()
      // One compiled view and three growing original vectors coexist.
      let vector = @execution.preparation_array_representation(
        1L,
        count.to_int64(),
        true,
      ).unwrap()
      assert_eq(
        first.record_headers - base.record_headers,
        4L + 3L * vector.record_headers,
      )
      assert_eq(
        first.reference_slots - base.reference_slots,
        12L + 3L * vector.reference_slots,
      )
      assert_eq(
        first.scalar_words - base.scalar_words,
        3L + 3L * vector.scalar_words,
      )
      assert_eq(first.owned_utf16_units, 0L)
      assert_eq(first.owned_wire_bytes, 0L)
    }
  }
}

///|
// Bounded authored-source diagnosis after the actual Native caller refused.
// Read only immutable original identities, not application values or state.
// Return through its existing ClientStop catch so normal physical cleanup runs.
fn native_model_graph_test_cause(
  original : LocalProjectMockDeclarations,
  prepared : @run_host.PreparedClientEffectComputation,
  issue : @local_values.ClientRequestProgramPlanIssue,
) -> String {
  let fallback = command_preparation_cleanup_cause(
    CommandBusinessModelGraph(issue),
  )
  guard issue is @local_values.ModelGraph(@run_host.ForeignExecution) &&
    @run_host.prepared_client_effect_infer_occurrence(prepared)
    is Some(occurrence) &&
    original.models.length() == 1 &&
    original.models[0].execution is Some(execution) &&
    @test_lower.node_at(
      @test_lower.bound_preparation(occurrence.preparation),
      occurrence.step,
    )
    is Some(node) &&
    @test_lower.payload(node) is @test_lower.Infer(infer) else {
    return fallback
  }
  if !physical_equal(
      @test_infer.model_task(infer),
      @compiler_environment.model_execution_task(execution),
    ) {
    return "NativeModelGraphOriginalTaskMismatch"
  }
  guard @run_host.select_client_effect_model_keyed_acquisition(
      prepared, occurrence,
    )
    is Ok(Some(keyed)) &&
    @run_host.client_keyed_acquisition_source_evidence_facts(keyed)
    is Some(facts) &&
    original.file_sources is Some(files) else {
    return "NativeModelGraphOriginalKeyedMissing"
  }
  let binding = @run_host.client_keyed_acquisition_binding(keyed)
  if @compiler_environment.lookup_execution_policy(
      @sourceviews.lookup_bounds_policy(binding.bounds),
    )
    is None {
    return "NativeModelGraphOriginalLookupPolicyMissing"
  }
  let selected = @sourceviews.keyed_request_input(
    @sourceviews.parameterized_keyed_request(
      @sourceviews.keyed_join_request(binding.join),
    ),
  )
  let request = @compiler_environment.contract_identity(
      @compiler_environment.reference_contract(
        @compiler_environment.source_request_reference(
          @sourceviews.selected_contract(selected),
        ),
      ),
    ).2
  for file in files {
    for pair in file._retained_listings {
      let reader = pair.1
      if reader.content.source_ref == facts.source_ref &&
        reader.content.view_cid == facts.source_view_contract_cid {
        guard @publication.native_file_read_profile_contract_bindings(
            reader._retained_read_profile.contract(),
          )
          is Some((source, request_schema, response)) else {
          return "NativeModelGraphProfileKind"
        }
        if source != facts.source_view_contract_cid {
          return "NativeModelGraphProfileSource"
        }
        if request_schema != request {
          return "NativeModelGraphProfileRequestSchema"
        }
        if response != facts.carrier_schema_contract_cid {
          return "NativeModelGraphProfileResponseSchema"
        }
        guard @planning.keyed_source_evidence_members(
            @run_host.client_keyed_acquisition_facts(keyed),
          )
          is Ok(members) &&
          @compiler_environment.connector_source_evidence_supports(members, [
            @publication.publication_contract_identity(
              reader._retained_read_profile.contract(),
            ),
          ]) else {
          return "NativeModelGraphProfileUndeclared"
        }
        return "NativeModelGraphOriginalProfileMatched"
      }
    }
  }
  "NativeModelGraphOriginalProfileMissing"
}

///|
// Actual checked README selection and original file provider, with the finite
// Product's existing 1MiB private-record setting. These are constructor DATA,
// not a completed input inventory or authority to execute a physical row.
fn native_mock_readme_effect_recipe(
  prepared : @run_host.PreparedClientEffectComputation,
  original : LocalProjectMockDeclarations,
  wire : @execution.RowWireLimits,
) -> Unit raise {
  let installation = original.write_installations.unwrap()[0]
  let binding = installation._retained_source._retained_rows
    .iter()
    .find_first(value => {
      value.view.resource == installation.write.mapping.resource
    })
    .unwrap()
  let physical = @row_file.native_relation_file_target_io_capacity(
    binding.provider,
    installation.write.mapping.write_fields.length(),
  ).unwrap()
  let request = @local_host.native_file_effect_request_bytes(
    wire,
    binding.limits.page.max_bytes,
    installation.binding,
    installation.write.mapping.mapping_cid,
  ).unwrap()
  assert_true(request > 2 * wire.max_bytes + binding.limits.page.max_bytes)
  let codec = @local_host.native_client_effect_storage_limits()
  assert_eq(codec.ledger.max_wire_bytes, 65536)
  assert_eq(codec.ledger.max_nodes, 128)
  assert_eq(codec.ledger.max_depth, 16)
  assert_eq(codec.receipt.max_wire_bytes, 65536)
  assert_eq(codec.receipt.max_nodes, 4096)
  assert_eq(codec.receipt.max_depth, 64)
  assert_eq(codec.response_bytes, 1048576)
  let quantities = @local_host.native_file_effect_recipe_capacities(
    wire, 1048576, request, physical,
  ).unwrap()
  assert_eq(quantities.length(), 6)
  assert_true(physical_equal(quantities[3], physical))
  let control_r = @execution.execution_capacity_retained_bytes(quantities[4])
  let control_e = @execution.execution_capacity_execution_bytes(quantities[4])
  // Frozen d414's pre-inventory Ledger observation, before any member record:
  // held=60922084, reserved R=223729857/E=303631383. This regression checks
  // ONLY the two-row control growth that failed there; the unchanged 512MiB
  // facility and later capture/physical lifetimes still require runtime proof.
  assert_true(60922084L + 223729857L + 13936L + 2L * control_r < 536870912L)
  assert_true(60922084L + 303631383L + 33936L + 2L * control_e < 536870912L)
  // Raw response Bytes remain two simultaneous full original buffers.
  assert_true(control_r >= 2L * codec.response_bytes.to_int64())
  assert_true(control_e >= control_r)
  let target_controls = @local_host.native_file_effect_target_control_capacity(
    quantities[4],
  ).unwrap()
  // Only the target's input reference persists for each row on this
  // control. One row can still use the entire old construction envelope.
  assert_eq(@execution.execution_capacity_retained_bytes(target_controls), 8L)
  assert_eq(
    @execution.execution_capacity_execution_bytes(target_controls),
    control_e + 8L,
  )
  if @env.get_env_var("ACTQL_TEST_NATIVE_IMPORT_QUOTE") == Some("1") {
    let (imports, maximum) = @local_host.native_local_effect_import_construction(
      prepared,
      wire,
      @strategy.checked_effect_result_units(
        @run_host.prepared_client_effect_computation_graph(prepared),
        65536,
        64,
      ).unwrap(),
    )
    assert_true(
      @execution.execution_capacity_retained_bytes(maximum) >
      @execution.execution_capacity_retained_bytes(imports),
    )
    assert_true(
      @execution.execution_capacity_execution_bytes(maximum) > 536870912L,
    )
    let initial_recipe = quantities.copy()
    initial_recipe[0] = imports
    initial_recipe[1] = @execution.execution_capacity(0L, 0L).unwrap()
    let maximum_recipe = quantities.copy()
    maximum_recipe[0] = @execution.add_execution_capacity(
      quantities[0],
      maximum,
    ).unwrap()
    assert_true(
      @local_values.prepare_installed_effect_staged_extent(
        @local_values.prepare_installed_effect_capture_recipe_extent(
          "native.mock.file.capture", initial_recipe,
        ).unwrap(),
        @local_values.prepare_installed_effect_capture_recipe_extent(
          "native.mock.file.capture", maximum_recipe,
        ).unwrap(),
      )
      is Ok(_),
    )
    println(
      "Initial imports R=" +
      @execution.execution_capacity_retained_bytes(imports).to_string() +
      ",E=" +
      @execution.execution_capacity_execution_bytes(imports).to_string(),
    )
    println(
      "Base fixed E=" +
      @execution.execution_capacity_execution_bytes(quantities[0]).to_string() +
      ",per-row E=" +
      @execution.execution_capacity_execution_bytes(quantities[1]).to_string(),
    )
    let capture_r = @execution.execution_capacity_retained_bytes(
        initial_recipe[0],
      ) +
      2L * @execution.execution_capacity_retained_bytes(initial_recipe[1])
    let capture_e = @execution.execution_capacity_execution_bytes(
        initial_recipe[0],
      ) +
      2L * @execution.execution_capacity_execution_bytes(initial_recipe[1])
    println(
      "Original import/capture quote R=" +
      capture_r.to_string() +
      ",E=" +
      capture_e.to_string(),
    )
    if 60922084L + 223729857L + 13936L + 2L * control_r + capture_r >=
      536870912L ||
      60922084L + 303631383L + 33936L + 2L * control_e + capture_e >= 536870912L {
      fail(
        "Actual Native import/capture constructor does not fit beside the original frozen pre-capture Ledger",
      )
    }
  }
}

///|
async test "Native README Effect recipe uses its selected row and original storage codecs" {
  native_project_mock_model_backed_read(
    false,
    readme_request=true,
    effect_compilation=true,
    effect_source_inputs=true,
    static_policy=true,
    effect_recipe=true,
  )
}

///|
async test "Native original two-row staged import construction fits its unchanged facility" {
  assert_eq(@env.get_env_var("ACTQL_TEST_NATIVE_IMPORT_QUOTE"), Some("1"))
  native_project_mock_model_backed_read(
    false,
    readme_request=true,
    effect_compilation=true,
    effect_source_inputs=true,
    static_policy=true,
    effect_recipe=true,
  )
}

///|
async test "Native README saved keyed Model Effect restores the exact original first Template" {
  native_project_mock_model_backed_read(
    false,
    readme_request=true,
    effect_compilation=true,
    effect_source_inputs=true,
    static_policy=true,
    effect_material_restore=true,
  )
}

///|
// Exact authored numeric caller, on the existing Request and original Mock
// declaration. This diagnoses route/graph selection only: no Source payload,
// Journal, Account, Run admission or physical Start is supplied here.
fn[T, E] Result::native_file_route_value(
  self : Result[T, E],
  stage : String,
) -> T raise {
  match self {
    Ok(value) => value
    Err(_) => fail("Native File Source diagnostic: " + stage)
  }
}

///|
fn native_pure_file_request_payload(
  facility : NativeMockReadmeRequestFacility,
  original : LocalProjectMockDeclarations,
  environment : @checked.CheckEnvironment,
  publication : @source_publication.PreparedPublishedQueryEnvironment,
  prepare_plan~ : Bool,
  prepared_control~ : Bool,
  boundary~ : Bool = false,
  budget_refusal~ : Bool = false,
  query~ : String? = None,
) -> String? raise {
  facility.arena
  .enter_domain_retained_execution(facility.physical)
  .native_file_route_value("enter original Request")
  let document = if boundary {
    let document = @files.read_bounded_text_file(
      @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT").unwrap(),
      "native-file-task-boundary.json",
      65536L,
      trim_newline=false,
    ).unwrap()
    assert_eq(
      @sha.hex(@utf8.encode(document)),
      "b51302160d745487db7a27ba8d17eb6a0e46eb70562838caaff13da583bdaa9b",
    )
    document
  } else {
    query.unwrap_or(
      "SELECT SUM(CASE WHEN trend = 'down' THEN 4 ELSE 12 END) AS total, AVG(CASE WHEN trend = 'down' THEN 4 ELSE 12 END) AS average FROM snowflake.usage_30d",
    )
  }
  let intent = @run_host.prepare_client_submitted_intent(
    @local_host.local_project_mock_relation_wire({
      "kind": "aql",
      "input": {
        "text": Json::string(document),
        "format": if boundary {
          "json"
        } else {
          "sql"
        },
      },
      "parameters": null,
    }).unwrap(),
    65536,
    8192,
    64,
  ).native_file_route_value("authored intent")
  let issue = match
    @local_host.prepare_native_client_submitted_request_input(
      facility.parent,
      facility.input,
      intent,
      environment,
      publication,
      verify_request_value_policy=Some(subject => {
        original.verify_static_request_policy(environment, subject)
      }),
    ) {
    Err(issue) => Some(native_mock_readme_request_issue(issue))
    Ok((preparation, borrow)) => {
      let mut whole : (
        @run_host.PreparedClientProgram,
        @run_host.ClientRequestIdentity,
        @local_values.ClientInstalledWholeSourceCapacity,
        @row_host.RowDeclaration,
        Int64,
        @run_host.ClientRunCompilation,
      )? = None
      let issue = match
        @local_host.native_client_submitted_preparation(preparation) {
        Computation(prepared) => {
          assert_eq(
            @run_host.prepared_client_captured_prefix_count(prepared),
            1,
          )
          assert_true(
            @run_host.prepared_client_composed_infer_occurrences(prepared)
            .unwrap()
            .is_empty(),
          )
          let request = @run_host.prepare_source_free_client_request_identity(
            prepared,
            "sha256:" + "8".repeat(64),
            "native-numeric-file-component",
          ).native_file_route_value("original Request identity")
          let direct = @run_host.select_client_direct_acquisition_occurrences(
            prepared, 1000000,
          ).native_file_route_value("original acquisition inventory")
          assert_eq(
            @run_host.client_direct_acquisition_occurrence_at(direct, 0),
            Some((0, 0, 0)),
          )
          let graph = @run_host.prepared_client_graph(prepared)
          if boundary {
            // The authored chain has one whole Task for each Unit. The
            // intermediate aliases in main stay inside its single interval.
            guard @json.parse(document) is Object(program) &&
              program.get("stages") is Some(Array(stages)) &&
              stages.last() is Some(Object(terminal)) &&
              terminal.get("id") == Some(Json::string("compute27")) else {
              fail("the authored File chain must end at compute27")
            }
            assert_eq(@strategy.graph_task_count(graph), stages.length())
            assert_eq(@strategy.graph_captured_prefix(graph), 1)
            let tasks_by_unit : Map[Int32, Int32] = Map([])
            for task in 0..<@strategy.graph_task_count(graph) {
              assert_true(@strategy.graph_task_covers_unit(graph, task))
              let unit = @strategy.graph_task_unit_index(graph, task).unwrap()
              assert_true(unit >= 0 && unit < stages.length())
              assert_false(tasks_by_unit.contains(unit))
              tasks_by_unit[unit] = task
            }
            assert_eq(@strategy.graph_data_count(graph), stages.length() - 1)
            let imports : Map[Int32, Int32] = Map([])
            for index in 0..<@strategy.graph_data_count(graph) {
              let edge = @strategy.graph_data_at(graph, index).unwrap()
              let consumer = @strategy.data_edge_consumer(edge)
              assert_false(imports.contains(consumer))
              imports[consumer] = @strategy.data_edge_producer(edge)
            }
            for unit in 1..<stages.length() {
              assert_eq(
                imports.get(tasks_by_unit[unit]),
                Some(tasks_by_unit[unit - 1]),
              )
            }
            assert_eq(@strategy.graph_result_count(graph), 1)
            assert_eq(@strategy.graph_result_name(graph, 0), Some("answer"))
            assert_eq(
              @strategy.graph_result_task(graph, 0),
              tasks_by_unit.get(stages.length() - 1),
            )
          }
          let route = match
            @run_host.client_direct_acquisition_binding_at(direct, 0) {
            Some(CaptureTask(_)) => "query"
            Some(SupplyPort(_, _)) => "whole-input"
            None =>
              fail("the checked File input must retain its receiving port")
          }
          let mut plan_issue = None
          if prepare_plan {
            let outcome = Ok(
              native_pure_file_capture_plan(
                facility, original, prepared, request,
              ),
            ) catch {
              ClientStop(message) => Err(message)
              error => raise error
            }
            match outcome {
              Ok((capacity, declaration, page_bytes, artifact)) =>
                whole = Some(
                  (
                    prepared, request, capacity, declaration, page_bytes, artifact,
                  ),
                )
              Err(message) => plan_issue = Some(message)
            }
          }
          println(
            "Native numeric Source: tasks=" +
            @strategy.graph_task_count(graph).to_string() +
            ",captured=" +
            @strategy.graph_captured_prefix(graph).to_string() +
            ",route=" +
            route,
          )
          plan_issue
        }
        EffectComputation(_) => Some("numeric File Source must remain Pure")
      }
      @local_host.return_native_client_submitted_request_body(borrow).native_file_route_value(
        "return original body",
      )
      |> ignore
      if whole
        is Some(
          (prepared, request, capacity, declaration, page_bytes, artifact),
        ) {
        let owner = @local_values.begin_request_capture_managed_run(
          facility.parent,
          request,
        ).native_file_route_value("adopt SAME Whole Plan")
        facility.run = Some(owner)
        assert_true(
          physical_equal(
            @local_values.installed_managed_run_compilation_original(
              owner, prepared,
            ).unwrap(),
            artifact,
          ),
        )
        let physical = facility.arena
          .borrow_domain_retained_execution_ledger(facility.physical)
          .native_file_route_value("observe original physical Ledger")
        let usage = @initial_resources.ledger_usage(physical)
        if budget_refusal {
          let admission = @local_values.installed_managed_preparation_admission_original(
            owner, prepared, request,
          ).unwrap()
          let original_extent = @initial_resources.prepared_run_native_capacity(
            admission, prepared, physical,
          ).unwrap()
          let limit = @initial_resources.ledger_limits(physical)
          // Request one byte beyond THIS original finite allowance. Refusal
          // cannot change its debit, identity, work history or cleanup duties.
          assert_true(
            @initial_resources.reserve_prepared_run_native_work_capacity(
              admission,
              prepared,
              physical,
              limit.retained_bytes + 1L,
              original_extent.1,
            )
            is Err(
              @initial_resources.Resource(@initial_resources.RetentionLimit),
            ),
          )
          assert_eq(@initial_resources.ledger_usage(physical), usage)
          assert_eq(
            @initial_resources.prepared_run_native_capacity(
              admission, prepared, physical,
            ).unwrap(),
            original_extent,
          )
        }
        println(
          "Native Whole Plan physical Ledger before Source: reservations=\{usage.live_reservations},R=\{usage.reserved_retention_bytes},E=\{usage.reserved_execution_bytes}",
        )
        if prepared_control {
          let before_quote = @initial_resources.ledger_usage(physical)
          let (physical_graph, _, _, _) = @local_values.installed_managed_capture_publication_geometry_original(
            owner, prepared, request,
          ).unwrap()
          let selected = original.sources
            .iter()
            .find_first(source => {
              physical_equal(source._retained_declaration, declaration)
            })
            .unwrap()
          let resource = @row_host.row_input_acquisition_target_resource(
            @local_values.installed_whole_source_acquisition(capacity),
          )
          let row = selected._retained_rows
            .iter()
            .find_first(row => row.view.resource == resource)
            .unwrap()
          assert_eq(row._retained_selection.items_path.length(), 3)
          assert_eq(row._retained_selection.key_path.unwrap().length(), 3)
          assert_eq(row.limits.page.max_bytes, 1048576)
          let quoted = @local_host.native_relation_whole_file_entry_read_capacity(
            row._retained_selection,
            row.limits,
            row.provider,
            physical_graph,
          ).unwrap()
          let tasks = @strategy.graph_task_count(physical_graph).to_int64()
          let ports = @strategy.graph_data_count(physical_graph).to_int64()
          // The task scope includes the retained Result lookup reference.
          // Each TaskLifetime also owns a reference slot for committed Result
          // input bindings, initialized to None even without Result inputs.
          let result_input_binding_refs = tasks
          let task_loop = (16L + 12L * tasks + 2L * ports) * 16L +
            (32L + 16L * tasks + 4L * ports + result_input_binding_refs) * 8L +
            (8L + 4L * tasks + ports) * 8L
          // Each active drive holds the fence Ref, entry callback, guarded
          // execute/advance callbacks and operations copy together (5H/30R/3W).
          let host_drive = 5L * 16L + 30L * 8L + 3L * 8L
          // Independent 3+3-path vector: entry30146 + Work48234 + clock4274
          // + prepared-provider119696 + fixed Whole wrappers704 + diagnostic96
          // + original preback Read296 (8 headers, 11 references, 10 words)
          // + task loop and active Host drive.
          // The same Work now stores Single(source): one variant header,
          // one borrowed capture reference and one tag word, not a new Source.
          let single_source_tag = 16L + 8L + 8L
          // One caller publication-refusal closure also borrows this SAME
          // Work. Its logical reference debit is not a physical span grant.
          let publication_failure_borrow = 8L
          let export_vectors = 6L * 16L + 32L * 8L + 4L * 8L
          // Staged completion (H1/R1/W1) and the Work's Whole evidence slot (R1).
          let staged_work = 16L + 2L * 8L + 8L
          // The same Work retains one optional slot for completed Model Content
          // and one for the selected Keyed plan in its managed Source, even
          // when this Whole case has no Keyed plan. No payload is copied.
          let retained_work_slots = 2L * 8L
          // The authored File feeds one compute Unit through one Result.
          // Both Tasks retain their committed completion. The consumer also
          // owns one Result Reader for that edge until the control retires.
          assert_eq(tasks, 2L)
          assert_eq(ports, 1L)
          let edge = @strategy.graph_data_at(physical_graph, 0).unwrap()
          assert_true(
            @strategy.graph_task_unit_index(
              physical_graph,
              @strategy.data_edge_producer(edge),
            ) !=
            @strategy.graph_task_unit_index(
              physical_graph,
              @strategy.data_edge_consumer(edge),
            ),
          )
          let completion_history = tasks * (5L * 16L + 7L * 8L + 4L * 8L)
          let result_read_history = 4L * 16L + 11L * 8L + 2L * 8L
          // The File Work's Source record now holds three references where
          // the previous variant held one: the count, capture and close ports.
          let source_work_overlap = (3L - 1L) * 8L
          let expected_quote = 203150L +
            single_source_tag +
            publication_failure_borrow +
            export_vectors +
            staged_work +
            retained_work_slots +
            (8L * 16L + 11L * 8L + 10L * 8L) +
            task_loop +
            host_drive +
            completion_history +
            result_read_history +
            source_work_overlap
          assert_eq(
            @execution.execution_capacity_retained_bytes(quoted),
            expected_quote,
          )
          assert_eq(
            @execution.execution_capacity_execution_bytes(quoted),
            expected_quote,
          )
          assert_eq(@initial_resources.ledger_usage(physical), before_quote)
          let admission = @local_values.installed_managed_preparation_admission_original(
            owner, prepared, request,
          ).unwrap()
          // Finite component constructor DATA, not a normal Native Work quote
          // or physical entry grant. Grow the SAME body, never a second token.
          let (r, e) = @initial_resources.prepared_run_native_capacity(
            admission, prepared, physical,
          ).native_file_route_value("observe original Native body extent")
          let before = @initial_resources.ledger_usage(physical)
          assert_eq(r, before.reserved_retention_bytes)
          assert_eq(e, before.reserved_execution_bytes)
          assert_eq(@initial_resources.ledger_usage(physical), before)
          let (work_r, work_e) = if query is Some(_) {
            let actual = @local_host.native_relation_whole_file_work_control_capacity(
              row._retained_selection,
              row.limits,
              row.provider,
              physical_graph,
            ).unwrap()
            (
              @execution.execution_capacity_retained_bytes(actual),
              @execution.execution_capacity_execution_bytes(actual),
            )
          } else {
            (2048L, 2048L)
          }
          // The issue diagnostic selects the actual production Whole Work
          // quote on this exact prepared body. Other fixture controls retain
          // their independently selected finite 2048-byte component demand.
          let grown = @initial_resources.reserve_prepared_run_native_work_capacity(
            admission,
            prepared,
            physical,
            r + work_r,
            e + work_e,
          )
          if query is Some(_) {
            match grown {
              Ok(_) =>
                println(
                  "Native File prepared reserve: actual original Whole quote accepted",
                )
              Err(original) =>
                raise NativeFilePreparedReserveDiagnostic(original)
            }
          } else {
            grown.native_file_route_value(
              "back component constructor on SAME original body",
            )
          }
          assert_true(
            @initial_resources.prepared_run_usage_isolated(admission, physical),
          )
          let after = @initial_resources.ledger_usage(physical)
          assert_eq(after.live_reservations, usage.live_reservations)
          assert_eq(after.reserved_retention_bytes, r + work_r)
          assert_eq(after.reserved_execution_bytes, e + work_e)
          assert_eq(after.attempts, usage.attempts)
          assert_eq(after.planning_work, usage.planning_work)
          assert_true(after.peak_retention_bytes >= usage.peak_retention_bytes)
        }
        let (read, source, acquisition, actual) = @local_values.begin_installed_managed_whole_source_read(
          owner, prepared, request, declaration,
        ).native_file_route_value("retain SAME Whole read without starting it")
        assert_true(physical_equal(actual, capacity))
        assert_true(
          @row_host.row_input_acquisition_matches_source(acquisition, source),
        )
        let before_lookup = @initial_resources.ledger_usage(physical)
        assert_true(
          @local_values.installed_managed_whole_source_ledger(
            owner, prepared, request, capacity, page_bytes, page_bytes,
          )
          is Err(@local_values.ForeignOriginal),
        )
        // This local projected File funds actual reads and parsed storage
        // on the original Ledger. Its page limit is not a prepaid charge.
        let admitted = @local_values.installed_managed_whole_source_ledger(
          owner, prepared, request, capacity, 0L, 0L,
        ).native_file_route_value("observe SAME admitted Whole Ledger")
        assert_true(physical_equal(admitted, physical))
        assert_eq(@initial_resources.ledger_usage(physical), before_lookup)
        @local_values.retire_installed_source_read(read).native_file_route_value(
          "retire unstarted original Whole read",
        )
        match @local_values.retire_installed_managed_run(owner) {
          Err(@local_values.Resource(@initial_resources.Unavailable)) => ()
          Err(_) => fail("unexpected original Whole Run retirement refusal")
          Ok(_) => fail("Core cannot ACK a still-entered Native Request frame")
        }
      }
      issue
    }
  }
  if facility.run is None {
    ignore(
      @local_values.abort_request_preparation_after_cleanup(facility.parent),
    )
  }
  facility.arena
  .leave_domain_retained_execution(facility.physical)
  .native_file_route_value("leave original Request")
  issue
}

///|
fn native_pure_file_request_in_metadata_read(
  metadata : @initial_arena.InstalledArenaHost,
  read : @initial_arena.InstalledArenaOriginalRead,
  facility : NativeMockReadmeRequestFacility,
  prepare_plan~ : Bool = false,
  prepared_control~ : Bool = false,
  boundary~ : Bool = false,
  budget_refusal~ : Bool = false,
  query~ : String? = None,
) -> String? raise {
  let original = native_project_mock_model_fixture("churn-risk")
  original
  .prepare_source_declarations()
  .native_file_route_value("prepare original declarations")
  // The ordinary Project publishes the same combined Source/Model environment
  // even for a Pure non-INFER query. Preserve that existing metadata path.
  original
  .prepare_models(
    @run_host.client_local_model_task_limits(),
    local_project_mock_answer_limits(),
    local_utc_now,
  )
  .native_file_route_value("prepare original Model metadata")
  let source_environment = original
    .prepare_source_environment(explain_fixture_environment())
    .native_file_route_value("prepare original Environment")
  let environment = original
    .prepare_model_environment(source_environment)
    .native_file_route_value("prepare original combined Environment")
  let (publication, _) = original
    .prepare_source_publication(environment)
    .native_file_route_value("prepare original publication")
  metadata
  .leave_domain_original_read(read)
  .native_file_route_value("leave metadata Read")
  let issue = native_pure_file_request_payload(
    facility,
    original,
    environment,
    publication,
    prepare_plan~,
    prepared_control~,
    boundary~,
    budget_refusal~,
    query~,
  )
  facility.arena
  .close_domain_retained_execution(facility.physical)
  .native_file_route_value("close original Request execution")
  match facility.run {
    Some(owner) => {
      @local_values.retire_installed_managed_run(owner).native_file_route_value(
        "retire SAME Whole Run after actual frame close",
      )
      facility.run = None
    }
    None =>
      @local_values.abort_request_preparation_after_cleanup(facility.parent).native_file_route_value(
        "retire original Request payload",
      )
  }
  facility.arena
  .close_domain_after_owner_ack(facility.domain)
  .native_file_route_value("close original Request domain")
  facility.arena
  .try_close()
  .native_file_route_value("close original Request arena")
  metadata
  .enter_domain_original_read(read)
  .native_file_route_value("reenter metadata Read")
  original
  .retire_originals()
  .native_file_route_value("retire original declarations")
  |> ignore
  issue
}

///|
async test "Native numeric File Source keeps its actual Pure Request and acquisition route" {
  native_project_mock_model_backed_read(false, pure_file_source=true)
}

///|
fn native_pure_file_capture_plan(
  facility : NativeMockReadmeRequestFacility,
  original : LocalProjectMockDeclarations,
  prepared : @run_host.PreparedClientProgram,
  request : @run_host.ClientRequestIdentity,
) -> (
  @local_values.ClientInstalledWholeSourceCapacity,
  @row_host.RowDeclaration,
  Int64,
  @run_host.ClientRunCompilation,
) raise {
  // Native intake already returned this SAME reserved Plan-input borrower.
  // A second reserve is WrongPhase; do not duplicate the original phase.
  let assets = @run_host.client_local_product_assets()
  let contracts = @local_values.prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).native_file_route_value("retain original installed contracts")
  let selected_limits = Ok(
    @local_values.request_program_compilation_limits(
      facility.parent,
      facility.input,
    ),
  ) catch {
    issue => Err(issue)
  }
  let limits = selected_limits.native_file_route_value(
    "retain original compiler limits",
  )
  let compiled = Ok(
    @local_values.prepare_request_program_compilation(
      facility.parent,
      facility.input,
      contracts,
      manifests=native_request_manifests,
      compilation_limits=limits,
      retained_output=false,
      provider_factory=@local_host.native_local_request_provider_factory(),
    ),
  ) catch {
    issue => Err(issue)
  }
  let artifact = compiled.native_file_route_value(
    "compile original Source Program once",
  )
  guard @local_values.reserve_request_file_source_inputs(
      facility.parent,
      facility.input,
      request,
    ).native_file_route_value("select actual acquisition route")
    is (selection, [@sourceviews.WholeInputRoute(source)]) else {
    fail("the installed aggregate must retain its original Whole input")
  }
  let subject = @sourceviews.declaration(
    @sourceviews.mode_input(@sourceviews.source_acquisition_mode(source)),
  )
  let selected = original.sources
    .iter()
    .find_first(value => {
      value._retained_connection == subject.connector &&
      value._retained_declaration.views.any(view => {
        view.resource == subject.resource
      })
    })
    .unwrap()
  let row = selected._retained_rows
    .iter()
    .find_first(row => row.view.resource == subject.resource)
    .unwrap()
  assert_false(row.provider.has_ordered_key())
  let page_bytes = row.limits.page.max_bytes.to_int64()
  let prepared_module = @local_host.prepare_native_local_whole_files_request_module(
    facility.parent,
    facility.input,
    prepared,
    request,
    @local_host.NativeLocalFileRun::new().request_source_readers(
      None,
      None,
      declarations=Some(
        @local_host.native_local_project_file_sources(original.sources, None),
      ),
    ),
    contracts,
    selection,
    [@sourceviews.WholeInputRoute(source)],
    terminal_content=None,
  ).native_file_route_value("prepare the original Whole plan")
  guard prepared_module is WholeSet([binding], None) else {
    fail("the installed Whole plan must retain the selected File Source")
  }
  (binding.capacity, selected._retained_declaration, page_bytes, artifact)
}

///|
async test "Native File Source adopts its actual Whole Plan on the same backed Request" {
  native_project_mock_model_backed_read(false, pure_file_plan=true)
}

///|
async test "Native Whole Plan retains constructor capacity on its SAME preparation reservation" {
  native_project_mock_model_backed_read(false, pure_file_control=true)
}

///|
async test "Native chained File Plan keeps its same finite Request and physical Ledger" {
  native_project_mock_model_backed_read(false, pure_file_boundary=true)
}

///|
async test "Native chained File Plan refuses unfunded growth without changing its original cleanup" {
  native_project_mock_model_backed_read(
    false,
    pure_file_boundary=true,
    pure_file_budget_refusal=true,
  )
}

///|
// Keep the original read-only terminal on its actual Native Request. Only the
// closed diagnostic tag escapes the payload frame, as in the command caller.
fn command_request_query_diagnostic_fixture(
  facility : NativeMockReadmeRequestFacility,
  environment : @checked.CheckEnvironment,
  publication : @source_publication.PreparedPublishedQueryEnvironment,
  text : String,
) -> Unit raise {
  let wire : Json = {
    "kind": "aql",
    "input": { "text": Json::string(text), "format": "sql" },
    "parameters": null,
  }
  let wire = @local_host.local_project_mock_relation_wire(wire).unwrap()
  let intent = @run_host.prepare_client_submitted_intent(wire, 65536, 8192, 64).unwrap()
  guard @local_host.prepare_native_client_submitted_request_input(
      facility.parent,
      facility.input,
      intent,
      environment,
      publication,
    )
    is Err(issue) else {
    fail("the original Request must refuse this authored Query")
  }
  assert_true(
    issue
    is Request(
      QuerySyntax(Frontend(QuerySyntax({ issue: Syntax(_) | Lexical(_), .. }))),
    ),
  )
  local_stop_submitted_preparation(issue) catch {
    ClientStop(_) => ()
  }
}

///|
test "Native original Request parser failure retains invalid input after payload cleanup" {
  let environment = explain_fixture_environment()
  let publication = @source_publication.prepare_published_query_environment(
    environment,
    "{\"environmentCid\":\"" +
    @checked.checking_environment_cid(environment) +
    "\",\"aliases\":[]}",
  ).unwrap()
  for text in ["SELECT )", "/* SYNTHETIC_UNTERMINATED_QUERY"] {
    local_command_diagnostic_reset()
    let facility = native_mock_readme_request_facility()
    facility.arena.enter_domain_retained_execution(facility.physical).unwrap()
    command_request_query_diagnostic_fixture(
      facility, environment, publication, text,
    )
    assert_eq(
      @local_values.request_preparation_work_calls(facility.parent),
      (1L, 0L, 0L, 0L),
    )
    assert_true(
      @local_values.abort_request_preparation_after_cleanup(facility.parent)
      is Err(Initial(@initial_resources.Unavailable)),
    )
    assert_true(
      facility.arena.close_domain_retained_execution(facility.physical)
      is Err(Domain(Bootstrap(ReadersPending))),
    )
    assert_true(command_preparation_diagnostic.val is QuerySyntaxInvalid)
    assert_true(
      facility.arena.require_domain_retained_execution_current(
        facility.physical,
      )
      is Err(Domain(Bootstrap(Closing))),
    )
    facility.arena.leave_domain_retained_execution(facility.physical).unwrap()
    facility.arena.close_domain_retained_execution(facility.physical).unwrap()
    @local_values.abort_request_preparation_after_cleanup(facility.parent).unwrap()
    assert_eq(
      @local_values.request_preparation_work_calls(facility.parent),
      (1L, 0L, 0L, 0L),
    )
    assert_true(facility.run is None)
    let (retained, execution, held, _, request_retained, request_execution) = @local_values.request_preparation_accounting(
      facility.parent,
    )
    assert_eq(
      (retained, execution, held, request_retained, request_execution),
      (0L, 0L, 0L, 0L, 0L),
    )
    facility.arena.close_domain_after_owner_ack(facility.domain).unwrap()
    facility.arena.try_close().unwrap()
    let (code, _) = local_command_primary_diagnostic("ignored")
    assert_true(command_preparation_diagnostic.val is QuerySyntaxInvalid)
    assert_eq(code, "ACTQL_E_PROGRAM_INVALID")
    for json in [false, true] {
      let rendered = local_command_failure_text(text, json)
      assert_true(rendered.contains(code))
      assert_false(rendered.contains(text))
    }
  }
  local_command_diagnostic_reset()
}

///|
// Actual Native backing/Read/Request component. This selects the same admitted
// template Source and the original issue query; it does not issue a Journal
// submission, begin Source I/O, or establish ordinary installed acceptance.
#derive(Debug)
suberror NativeFilePreparedReserveDiagnostic {
  NativeFilePreparedReserveDiagnostic(
    @initial_resources.ImportedChildLedgerIssue,
  )
}

///|
async test "Native issue3609 projection keeps its SAME prepared body and finite Work growth" {
  native_project_mock_model_backed_read(
    false,
    pure_file_control=true,
    pure_file_query=Some("SELECT trend FROM snowflake.usage_30d"),
  )
}

///|
async test "Native shared-file Effect joins and binds both original Source observations without a Model" {
  native_shared_file_effect_observes_and_previews(false) catch {
    ClientStop(reason) => fail(reason)
    issue => raise issue
  }
}

///|
async fn native_shared_file_effect_observes_and_previews(
  deleting : Bool,
  deny_second_member~ : Bool = false,
) -> Unit {
  let fixture = if deny_second_member {
    "second-target-decision"
  } else if deleting {
    "shared-file-mixed-delete-update"
  } else {
    "shared-file-empty-models"
  }
  let selectors = if deleting || deny_second_member {
    ["a1", "c1"]
  } else {
    ["a1", "c1", "a2"]
  }
  let project = native_project_mock_model_fixture(fixture, operation="run")
  defer project.retire()
  project.prepare_source_declarations().unwrap()
  // The component projects the authored writes using fixed installation
  // observations. No Account, Journal start, approval or write is issued.
  let installations = []
  for source in project.sources {
    for
      installation in local_project_mock_write_installations(
        source,
        "sha256:" + "d".repeat(64),
        "sha256:" + "a".repeat(64),
      ).unwrap() {
      installations.push(installation)
    }
  }
  project.write_installations = Some(installations)
  let (environment, intent) = native_shared_file_effect_input(project)
  let (publication, _) = project
    .prepare_source_publication(environment)
    .unwrap()
  let facility = native_mock_readme_request_facility()
  facility.arena.enter_domain_retained_execution(facility.physical).unwrap()
  let (preparation, borrow) = @local_host.prepare_native_client_submitted_request_input(
    facility.parent,
    facility.input,
    intent,
    environment,
    publication,
    verify_request_value_policy=Some(subject => {
      project.verify_static_request_policy(environment, subject)
    }),
  ).native_file_route_value("prepare original Effect Request")
  guard @local_host.native_client_submitted_preparation(preparation)
    is EffectComputation(prepared) else {
    fail("expected the original Effect preparation")
  }
  let submitted_input_cid = @run_host.client_submitted_intent_cid(intent)
  assert_false(
    @local_host.native_client_submitted_preparation_lowered_effect_query(
      preparation,
    ),
  )
  let request = local_effect_request_identity(
    preparation,
    "sha256:" + "a".repeat(64),
    "original-request",
    submitted_input_cid=Some(submitted_input_cid),
  )
  assert_eq(@run_host.client_request_input_cid(request), submitted_input_cid)
  let assets = @run_host.client_local_product_assets()
  let contracts = @local_values.prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let inputs = local_project_effect_inputs(prepared, project, contracts)
  let original = local_effect_first_compilation(
    preparation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "local-test",
    "original-request",
    "2026-10-10T00:00:00.000Z",
    "2099-01-01T00:00:00.000Z",
    request=Some(request),
    source_inputs=inputs.files(),
    writers=@local_host.select_native_local_effect_writers(
      preparation,
      ProjectEffectWriters(project.write_installations.unwrap()),
    ),
  )
  assert_true(original.model_compiled is None)
  let file_limits = @local_host.local_project_mock_file_limits()
  let wire : @execution.RowWireLimits = {
    max_columns: 100,
    max_order_work: file_limits.max_work,
    max_bytes: file_limits.page.max_bytes,
    max_nodes: file_limits.page.max_nodes,
    max_depth: file_limits.page.max_depth,
  }
  // The same checked Views rebound to freshly quoted providers cannot replace
  // the File selection already retained by the Effect compiler.
  let rebound = local_project_effect_inputs(prepared, project, contracts)
  let refused_rebinding = try {
    original.prepare_file_plan(
      rebound,
      installations,
      contracts,
      wire,
      file_limits.page.max_bytes,
      [],
      values=None,
      provider_factory=@local_host.native_local_request_provider_factory(),
    )
    |> ignore
    false
  } catch {
    HttpSourceUnavailable => true
    issue => raise issue
  }
  assert_true(refused_rebinding)
  let capture_recipes = []
  let plan = native_mock_effect_source_plan(
    original,
    inputs,
    project,
    contracts,
    wire,
    file_limits.page.max_bytes,
    capture_recipes,
    provider_factory=@local_host.native_local_request_provider_factory(),
  )
  let (_, members, _) = @local_values.prepared_installed_effect_managed_shape(
    plan,
  )
  assert_eq(members, selectors.length())
  for index, name in ["Account", "Contact"] {
    let (_, original_source, _) = @local_values.prepared_installed_effect_managed_whole_source(
      plan, index,
    ).unwrap()
    assert_eq(
      @row_host.row_input_acquisition_target_resource(original_source),
      name,
    )
  }
  for index in 0..<members {
    assert_true(
      @local_values.prepared_installed_effect_managed_operation(
        plan, index, true, 1, "native.mock.file.write",
      )
      is Ok(_),
    )
  }
  let state = @local_host.NativeLocalFileEffectWork::new(
    original,
    prepared,
    plan,
    capture_recipes,
    @local_host.NativeLocalFileRun::new().model_listing_origins(None),
  )
  guard borrow is @local_host.Effect(body) else {
    fail("expected the retained Effect body")
  }
  let mut returned = false
  let run = original
    .adopt_file_plan(
      facility.parent,
      facility.input,
      body,
      plan,
      () => returned = true,
      scopes => state.scopes = Some(scopes),
    )
    .native_file_route_value("adopt same Model-free Plan")
  assert_true(returned)
  assert_true(state.scopes is None)
  let source_started_at = "2026-10-10T00:00:01.000Z"
  let source_rows = if deny_second_member {
    [3, 3]
  } else if deleting {
    [2, 2]
  } else {
    [3, 2]
  }
  let authorized = []
  let opened = []
  let observe_open = () => opened.push(authorized.last().unwrap())
  let mut progress = 0
  try {
    capture_original_mock_effect_fixture(
      state,
      run,
      authorize=_ => {
        raise @local_host.NativeLocalDirectFileEffectIssue::Authority(
          AuthorizationDenied,
        )
      },
      progress=() => fail("Refused Source reached physical work"),
      observe_open~,
    )
    fail("Expected Source authorization to refuse")
  } catch {
    @local_host.NativeLocalDirectFileEffectIssue::Authority(AuthorizationDenied) =>
      ()
    issue => raise issue
  }
  assert_eq(opened.length(), 0)
  capture_original_mock_effect_fixture(
    state,
    run,
    authorize=resource => authorized.push(resource),
    progress=() => progress += 1,
    observe_open~,
  )
  assert_eq(authorized, ["Account", "Account", "Contact", "Contact"])
  assert_eq(opened, ["Account", "Contact"])
  assert_true(progress >= source_rows.length())
  for index, rows in source_rows {
    let source = @row_host.row_captured_input_source(
      state.acquisition.direct_receipts[index].row_input().unwrap(),
    ).unwrap()
    assert_eq(@query.captured_source_row_count(source), Some(rows))
  }
  let source_completed_at = "2026-10-10T00:00:02.000Z"
  let bound = @run_host.bind_client_effect_compiled_run(
    prepared,
    original.allowed,
    original.definition,
  ).unwrap()
  state
  .open_mock_effect_source_host(run, bound)
  .native_file_route_value("bind both original captures to the same Host")
  match
    state.issue_direct_file_source_evidence(
      run,
      bound,
      state.effect_capture.unwrap(),
      source_started_at,
      source_completed_at,
    ) {
    Ok(_) => ()
    Err(Coverage) => fail("incomplete original Source coverage or extent")
    Err(Content(_)) =>
      fail("unexpected Content generation in direct Source evidence")
    Err(Ledger(_)) => fail("original Source evidence reservation refused")
    Err(Installed(_)) => fail("original Source evidence Plan unavailable")
    Err(Capture(_)) => fail("original Source identity scan refused")
    Err(Logical(_)) => fail("original Source logical binding refused")
    Err(Observation(_)) => fail("original Source observation refused")
    Err(CatalogObservation(_)) =>
      fail("unexpected Catalog observation in File evidence")
    Err(Invocation(PublicationInvocation(RunEvidenceReferenceMismatch(field)))) =>
      fail("original Source invocation reference mismatch: " + field)
    Err(Invocation(_)) => fail("original Source invocation refused")
    Err(Read(_)) => fail("unexpected Model Read in direct Source evidence")
  }
  {
    let held = state.direct_sources.unwrap()
    let publication = held._retained_publication.unwrap()
    let observed = @run_host.client_effect_direct_sources_publication_observation(
      publication,
    )
    let expected = held.observations.map(evidence => {
      Json::string(@publication.run_evidence_value_identity(evidence))
    })
    assert_eq(expected.length(), 2)
    assert_true(expected[0] != expected[1])
    guard @json.parse(@publication.run_evidence_value_json(observed))
      is Object(body) else {
      fail("missing original Source observation")
    }
    assert_eq(body.get("source_evidence_cids"), Some(Json::array(expected)))
    assert_true(
      state.issue_direct_file_source_evidence(
        run,
        bound,
        state.effect_capture.unwrap(),
        source_started_at,
        source_completed_at,
      )
      is Err(Coverage),
    )
  }
  let direct = state.direct_sources.unwrap()
  let current = () => {
    facility.arena.observe_domain_retained_execution_scope(facility.physical)
    is Ok(@initial_resources.RetainedReadEntered) &&
    direct.captures.all(@query.captured_source_available) &&
    @local_values.check_installed_effect_managed_run(
      run,
      prepared,
      original.request,
    )
    is Ok(_) &&
    @run_host.client_effect_run_start_current(
      original.allowed,
      original.definition,
      local_utc_now(),
    )
  }
  let tasks = @local_values.open_retained_effect_local_tasks_guarded(
    state.effect_host.unwrap(),
    state.effect_capture.unwrap(),
    256,
    100000,
    current,
    receive_input=(_, _, _, _) => Err(@local_values.UnsupportedGraph),
  ).native_file_route_value("open the original file Effect task scope")
  let outcome : Result[
    (@local_values.LocalValuesExecution, Array[(Int32, Double)]),
    (@local_values.LocalValuesExecutionFailure, Unit?),
  ] = @local_values.drive_scheduled_local_tasks(
    tasks,
    _ => if current() { Ok(()) } else { Err(()) },
    () => 0.0,
    () => current(),
  )
  let executed = outcome
    .map(value => value.0)
    .map_err(issue => issue.0)
    .native_file_route_value("compute original file Effect Result")
  fn close_run() -> Unit raise {
    assert_true(executed.close())
    state.read_lifetime.stop()
    assert_true(
      state
      .close_request(
        Some(run),
        [],
        arena=facility.arena,
        execution=facility.physical,
      )
      .native_file_route_value(
        "return original Effect sources through Request cleanup",
      ),
    )
    assert_true(state.acquisition.sources.is_empty())
    assert_true(state.acquisition.site_returns.is_empty())
    assert_true(state.acquisition.direct_receipts.is_empty())
    // Release the logical holder in the original frame first. Its final ACK
    // becomes available only after the same native execution closes.
    match @local_values.retire_installed_managed_run(run) {
      Err(@local_values.Resource(@initial_resources.Unavailable)) => ()
      _ => fail("unexpected Model-free retirement before native frame exit")
    }
    facility.arena
    .leave_domain_retained_execution(facility.physical)
    .native_file_route_value("leave original Effect execution")
    facility.arena
    .close_domain_retained_execution(facility.physical)
    .native_file_route_value("close original native Effect execution")
    @local_values.retire_installed_managed_run(run).native_file_route_value(
      "retire original Effect Run after physical ACK",
    )
    facility.arena
    .close_domain_after_owner_ack(facility.domain)
    .native_file_route_value("close original Effect domain")
    facility.arena
    .try_close()
    .native_file_route_value("close original Effect host")
  }
  let rows = executed.rows().unwrap()
  assert_eq(rows.length(), if deny_second_member { 2 } else { 1 })
  let expected_row : Json = {
    "account_id": "a1",
    "contact_id": "c1",
    "account_before": "A-old",
    "contact_before": "C-old",
    "account_next": "A-new",
    "contact_next": "C-new",
  }
  if !deleting && !deny_second_member && expected_row is Object(fields) {
    fields["second_account_id"] = Json::string("a2")
    fields["second_account_next"] = Json::string("A2-new")
  }
  if !deny_second_member {
    assert_eq(@json.parse(rows[0]), expected_row)
  }
  {
    let original_policy = @run_host.client_local_product_bootstrap_originals(
      "/fixture/mock-original", "2026-10-10T00:00:00.000Z",
    ).unwrap()
    let profile = @run_host.client_local_run_policy_profile(
      original_policy.common,
    ).unwrap()
    let retained = @run_host.issue_client_local_run_retention_policy(
      profile, "2026-10-10T00:00:00.000Z",
    ).unwrap()
    let retention_dependencies = @run_host.client_local_run_policy_retention_bodies(
      profile,
      original_policy.common.retention_dependencies,
    ).unwrap()
    let primary : Ref[LocalNativeMockEffectProposalIssue?] = Ref(None)
    state.suffix = Some(executed)
    state.prepare_direct_mock_effect_proposals(
      run,
      retained,
      file_limits.page.max_bytes,
      issue => if primary.val is None { primary.val = Some(issue) },
    ) catch {
      _ =>
        fail(
          "direct native Effect proposals: " +
          primary.val
          .map(issue => {
            command_preparation_cleanup_cause(
              CommandBusinessEffectProposals(issue),
            )
          })
          .unwrap_or("no typed cause"),
        )
    }
    let proposals = state.proposals.unwrap()
    assert_eq(proposals.members.length(), selectors.length())
    @local_values.yield_installed_effect_operation_construction_workspace(
      proposals.members[0].capture_operation.unwrap(),
    ).native_file_route_value(
      "yield proposal workspace before original target reads",
    )
    let root = @env.get_env_var("ACTQL_TEST_NATIVE_PROJECT_CONFIGURATION_ROOT").unwrap() +
      "/" +
      fixture +
      "/mock"
    let read_file = fn() raise {
      @files.read_bounded_text_file(
        root,
        "data.json",
        file_limits.page.max_bytes.to_int64(),
      ).native_file_route_value("read independent target file")
    }
    let before = read_file()
    let selected_reads : Array[String] = []
    let mut target_access_checks = 0
    let mut target_progress_checks = 0
    let target_issue : Ref[LocalCommandPreparationIssue?] = Ref(None)
    // The CLI restores the captured Read between Request phases. Checking
    // the live Result borrow for a target must reenter that same Request.
    facility.arena.leave_domain_retained_execution(facility.physical).unwrap()
    assert_true(@strategy.captured_effect_input_at(proposals.inputs, 0) is None)
    let mut in_request = false
    let with_target_request = (task : () -> Unit raise ClientStop) => {
      if in_request {
        stop("fixture entered the same Request twice")
      }
      facility.arena.enter_domain_retained_execution(facility.physical).unwrap()
      in_request = true
      defer {
        in_request = false
        facility.arena
        .leave_domain_retained_execution(facility.physical)
        .unwrap()
      }
      @local_values.check_installed_effect_managed_run(
        run,
        prepared,
        original.request,
      ).unwrap()
      task()
    }
    if deny_second_member {
      assert_eq(proposals.members.map(entry => entry.rows.length()), [2, 2])
      // Give the target-read port one Contact proposal from the exact checked
      // original. The separate Source and retained Request remain unchanged.
      assert_true(proposals.members[1].rows.pop() is Some(_))
      assert_eq(proposals.members.map(entry => entry.rows.length()), [2, 1])
      let events : Array[String] = []
      let mut completed_a = 0
      let mut b_allowed = true
      let refused = Ok(
        state.observe_mock_effect_targets_in_original_request(
          run,
          proposals,
          installations,
          (_, resource) => {
            if in_request {
              stop("fixture Account or progress ran inside the Request")
            }
            if resource == "Account" {
              events.push("decide A")
            } else {
              if resource != "Contact" {
                stop("fixture selected a foreign target")
              }
              events.push("decide B")
              if !b_allowed {
                stop("fixture B denied")
              }
            }
          },
          () => {
            if in_request {
              stop("fixture Account or progress ran inside the Request")
            }
            if state.targets.get(completed_a) is Some(target) &&
              target.observed() is Some(_) {
              completed_a += 1
              events.push("read A " + completed_a.to_string())
              if completed_a == 2 {
                b_allowed = false
                events.push("revoke B")
              }
            }
          },
          with_target_request,
          issue => target_issue.val = Some(issue),
        ),
      ) catch {
        ClientStop(message) => Err(message)
      }
      assert_eq(refused, Err("fixture B denied"))
      assert_eq(events, [
        "decide A", "read A 1", "read A 2", "revoke B", "decide B",
      ])
      assert_true(target_issue.val is None)
      assert_eq(state.targets.length(), 2)
      assert_true(state.preview is None)
      assert_eq(read_file(), before)
      facility.arena.enter_domain_retained_execution(facility.physical).unwrap()
      for target in state.targets {
        assert_true(target.physical_read_retired() && target.observed() is None)
        assert_true(target.prepared_request() is Some(_))
        assert_true(target.close())
      }
      state.targets.clear()
      assert_true(proposals.close())
      state.proposals = None
      state.suffix = None
      close_run()
      return
    }
    assert_eq(proposals.unit_results.length(), 1)
    let unit = proposals.unit_results[0]
    let artifact = unit.artifact.unwrap()
    let receipt = unit.receipt.unwrap()
    assert_true(
      @run_host.client_effect_local_result_artifact_matches_public_result(
        prepared,
        proposals.inputs,
        artifact,
        0,
      ),
    )
    assert_true(
      physical_equal(
        @run_host.client_effect_local_relation_export_receipt(artifact),
        receipt,
      ),
    )
    let snapshot = native_mock_effect_captured_rows(unit)
    assert_eq(snapshot, Json::array([expected_row]))
    for index, selector in selectors {
      let proposal = proposals.members[index]
      assert_true(
        physical_equal(proposal._retained_artifact.unwrap(), artifact),
      )
      assert_true(
        @run_host.client_effect_dependency_capture_matches_artifact(
          proposal._retained_dependency.unwrap(),
          artifact,
        ),
      )
      assert_eq(proposal.rows.length(), 1)
      assert_eq(@json.parse(proposal.rows[0].0), Json::string(selector))
      let expected_changes : Json = if deleting && index == 0 {
        { "state": "not_applicable" }
      } else {
        {
          "state": "present",
          "value": {
            "value": Json::string(["A-new", "C-new", "A2-new"][index]),
          },
        }
      }
      assert_eq(@json.parse(proposal.rows[0].1), expected_changes)
    }
    assert_true(
      @run_host.client_effect_local_manifest_matches(
        proposals._retained_local_manifest.unwrap(),
        prepared,
        proposals.invocation.unwrap(),
        [artifact],
      ),
    )
    let mut refused_checks = 0
    let refused = Ok(
      state.observe_mock_effect_targets_in_original_request(
        run,
        proposals,
        installations,
        (_, _) => {
          refused_checks += 1
          stop("fixture target read denied")
        },
        () => stop("progress after a denied read"),
        with_target_request,
        issue => target_issue.val = Some(issue),
      ),
    ) catch {
      ClientStop(message) => Err(message)
    }
    assert_eq(refused, Err("fixture target read denied"))
    assert_eq(refused_checks, 1)
    assert_true(target_issue.val is None)
    assert_true(state.targets.is_empty())
    assert_eq(read_file(), before)
    state.observe_mock_effect_targets_in_original_request(
      run,
      proposals,
      installations,
      (connection, resource) => {
        guard !in_request &&
          connection == "salesforce" &&
          (resource == "Account" || resource == "Contact") else {
          stop("fixture target read escaped the original Request")
        }
        target_access_checks += 1
        selected_reads.push(resource)
      },
      () => {
        if in_request {
          stop("fixture progress ran inside the physical Request")
        }
        target_progress_checks += 1
      },
      with_target_request,
      issue => if target_issue.val is None { target_issue.val = Some(issue) },
    ) catch {
      ClientStop(message) =>
        fail(
          "direct native targets: " +
          message +
          " / " +
          target_issue.val
          .map(command_preparation_cleanup_cause)
          .unwrap_or("no typed cause"),
        )
    }
    println(
      "NATIVE_TARGET_AUTH rows=\{selectors.length()} account=\{target_access_checks} progress=\{target_progress_checks}",
    )
    assert_eq(target_access_checks, selectors.length())
    assert_true(target_progress_checks >= selectors.length())
    assert_false(in_request)
    facility.arena.enter_domain_retained_execution(facility.physical).unwrap()
    assert_eq(
      selected_reads,
      if deleting {
        ["Account", "Contact"]
      } else {
        ["Account", "Contact", "Account"]
      },
    )
    assert_eq(state.targets.length(), selectors.length())
    if deleting {
      let (wire, _) = state.targets[0].prepared_request().unwrap()
      guard @json.parse(wire) is Object(request) else {
        fail("expected original DELETE request")
      }
      assert_eq(request.length(), 5)
      assert_true(request.get("value") is None)
    }
    assert_eq(read_file(), before)
    let same_sources = state.direct_sources.unwrap()
    let (observation, invocation, _) = proposals.publication_context.unwrap()
    let _ = state.build_mock_effect_preview(
      installations,
      "sha256:" + "a".repeat(64),
      file_limits.page.max_bytes,
      100,
      () => (observation, invocation, [], same_sources.observations, None),
      issue => if primary.val is None { primary.val = Some(issue) },
    ) catch {
      ClientStop(message) =>
        fail(
          "direct native Preview: " +
          message +
          " / " +
          primary.val
          .map(issue => {
            command_preparation_cleanup_cause(
              CommandBusinessEffectProposals(issue),
            )
          })
          .unwrap_or("no typed cause"),
        )
    }
    let preview = state.preview.unwrap()
    assert_true(physical_equal(preview._retained_observation, observation))
    assert_true(physical_equal(preview._retained_invocation, invocation))
    assert_eq(preview.proofs.length(), selectors.length())
    let identity = @strategy.captured_effect_preview_ledger_identity(
      preview.inputs,
    )
    let limits = @run_host.client_standard_effect_computation_limits().effects
    let stage = @strategy.captured_effect_input_stage(
      @strategy.captured_effect_input_at(proposals.inputs, 0).unwrap(),
    )
    let bind_original = authoring_cid => {
      @run_host.bind_admitted_captured_client_effect_preview(
        proposals.materials.unwrap(),
        state.effect_capture.unwrap(),
        proposals.inputs,
        invocation,
        stage,
        identity,
        authoring_cid,
        preview._retained_identities,
        limits.max_work,
        {
          max_work: limits.max_work,
          max_fields: 100,
          max_bytes: file_limits.page.max_bytes,
          max_nodes: limits.max_admission_nodes,
          max_depth: limits.max_admission_depth,
        },
      )
    }
    let authoring_cid = @publication.run_evidence_value_identity(
      preview._retained_authoring,
    )
    assert_true(
      bind_original(authoring_cid + "x") is Err(Identity(ForeignPreview)),
    )
    let rebound = bind_original(authoring_cid).native_file_route_value(
      "bind the admitted original Preview",
    )
    assert_true(
      physical_equal(
        @strategy.captured_effect_preview_ledger_identity(rebound),
        identity,
      ),
    )
    guard @json.parse(preview._retained_wire) is Object(fields) &&
      fields.get("model_derived") == Some(Json::boolean(false)) &&
      fields.get("effects") is Some(Array(effects)) else {
      fail("expected original model-free Effect Preview")
    }
    assert_eq(effects.length(), selectors.length())
    for index, selector in selectors {
      guard effects[index] is Object(effect_body) &&
        effect_body.get("executed") == Some(Json::boolean(false)) &&
        effect_body.get("changes") is Some(Array(changes)) &&
        changes.length() == 1 &&
        changes[0] is Object(change) &&
        change.get("before") is Some(Object(old)) &&
        old.get("value") is Some(Object(old_row)) else {
        fail("expected a before/after pair from the original target")
      }
      assert_eq(change.get("target_row_identity"), Some(Json::string(selector)))
      assert_eq(old_row.get("id"), Some(Json::string(selector)))
      assert_eq(
        old_row.get("value"),
        Some(Json::string(["A-old", "C-old", "A2-old"][index])),
      )
      if deleting && index == 0 {
        assert_eq(effect_body.get("effect_kind"), Some(Json::string("delete")))
        assert_eq(change.get("after"), Some(({ "state": "absent" } : Json)))
        assert_eq(
          change.get("intended_changes"),
          Some(({ "state": "not_applicable" } : Json)),
        )
      } else {
        assert_eq(effect_body.get("effect_kind"), Some(Json::string("update")))
        guard change.get("after") is Some(Object(new)) &&
          new.get("value") is Some(Object(new_row)) else {
          fail("expected original UPDATE after image")
        }
        assert_eq(
          new_row.get("value"),
          Some(Json::string(["A-new", "C-new", "A2-new"][index])),
        )
      }
    }
    state.prepare_direct_mock_effect_dependencies(
      run,
      retention_dependencies,
      "sha256:" + "a".repeat(64),
      file_limits.page.max_bytes,
      issue => if primary.val is None { primary.val = Some(issue) },
    ) catch {
      ClientStop(message) =>
        fail(
          "direct native dependencies: " +
          message +
          " / " +
          primary.val
          .map(issue => {
            match issue {
              Managed(ForeignOriginal) => "foreign original"
              Managed(Unsupported) => "unsupported"
              Managed(AlreadyBound) => "already bound"
              Managed(Retired) => "retired"
              Managed(InsufficientCapacity) => "insufficient capacity"
              Managed(Resource(resource)) => @debug.to_string(resource)
              Managed(Ledger(ledger)) => @debug.to_string(ledger)
              Managed(Preparation(preparation)) => @debug.to_string(preparation)
              _ =>
                command_preparation_cleanup_cause(
                  CommandBusinessEffectProposals(issue),
                )
            }
          })
          .unwrap_or("no typed cause"),
        )
    }
    let inventory = preview._retained_dependency_inventory.unwrap()
    assert_true(
      @publication.captured_effect_dependency_sources_match(
        preview._retained_local_sources,
        inventory,
        file_limits.page.max_bytes,
        file_limits.page.max_nodes,
        file_limits.page.max_depth,
      ),
    )
    assert_eq(preview._retained_local_sources.length(), selectors.length())
    let publication_limits = @local_values.installed_effect_managed_publication_limits(
      run,
      prepared,
      original.request,
      plan,
      file_limits.page.max_bytes,
    ).unwrap()
    let dag = @strategy.captured_effect_run_dag(state.effect_capture.unwrap())
    let graph = @strategy.captured_dag_graph(dag)
    let task = @strategy.graph_result_task(graph, 0).unwrap()
    let occurrence = @strategy.graph_result_occurrence(graph, 0).unwrap()
    // A separate publication pin under the ordinary admission cannot coexist
    // with these three original member pins. The public view borrows theirs.
    match
      @strategy.borrow_captured_any_result_output(
        dag,
        task,
        occurrence,
        @strategy.graph_result_count(graph) + 1,
      ) {
      Err(Physical(@initial_resources.HoldingLimit)) => ()
      Err(_) => fail("expected the ordinary Result pin allowance to refuse")
      Ok(extra) => {
        @strategy.release_captured_any_result_borrow(extra) |> ignore
        fail("unexpected separate Result pin")
      }
    }
    state.build_mock_effect_computation(
      publication_limits,
      file_limits.page.max_bytes,
      issue => if primary.val is None { primary.val = Some(issue) },
      managed_run=Some(run),
    ) catch {
      ClientStop(message) => {
        let output = state.computation.bind(held => held.outputs.get(0))
        let exported = output
          .map(value => value.row_count() is Ok(_))
          .unwrap_or(false)
        let issued = output
          .map(value => value.derivation() is Ok(_))
          .unwrap_or(false)
        fail(
          "direct native captured Run: " +
          message +
          " / rows exported: " +
          exported.to_string() +
          " / Result evidence issued: " +
          issued.to_string() +
          " / cause: " +
          primary.val
          .map(issue => {
            match issue {
              CapturedSource(cause) => @debug.to_string(cause)
              PublicExport(Evidence(cause)) => @debug.to_string(cause)
              PublicExport(Artifact(cause)) => @debug.to_string(cause)
              PublicExport(Capture(cause)) => @debug.to_string(cause)
              PublicExport(Output(Unavailable)) => "export producer unavailable"
              PublicExport(Output(NotCellRepresentation)) =>
                "export representation unavailable"
              PublicExport(Output(InvalidTarget)) => "export target refused"
              PublicExport(Output(ForeignMaterial)) => "export foreign material"
              PublicExport(Output(Schema(_))) => "export schema refused"
              PublicExport(Output(ResultView(_))) =>
                "export Result view refused"
              PublicExport(Output(CanonicalRow)) => "canonical export row"
              PublicExport(Output(NotFinished)) => "export rows incomplete"
              PublicExport(Output(Closed)) => "export closed"
              PublicExport(Output(Wire(_))) => "export row wire"
              PublicExport(Output(Admission(_))) => "export row admission"
              _ =>
                command_preparation_cleanup_cause(
                  CommandBusinessEffectProposals(issue),
                )
            }
          })
          .unwrap_or("no typed cause"),
        )
      }
    }
    let computation = state.computation.unwrap()
    assert_true(computation._retained_prepared_capture is Some(_))
    assert_eq(computation.snapshots.length(), 1)
    assert_true(
      physical_equal(
        @publication.captured_result_snapshot_artifact(computation.snapshots[0]),
        computation.artifacts[0],
      ),
    )
    let payload = @publication.start_captured_result_snapshot_payload(
      computation.snapshots[0],
      4096,
    ).unwrap()
    let published = StringBuilder()
    while payload.next().unwrap() is Some(chunk) {
      published.write_string(chunk)
    }
    assert_eq(@json.parse(published.to_string()), Json::array([expected_row]))
    assert_eq(read_file(), before)
    // The installed run owns the direct issuer through consumer retirement.
    for output in computation.outputs {
      output.cancel()
    }
    assert_true(@execution.completed_relation_export_receipt_live(receipt))
    for output in computation.managed_outputs {
      output.close()
    }
    state.computation = None
    for verifier in preview.verifiers {
      @strategy.cancel_captured_effect_plan_verifier(verifier)
    }
    state.preview = None
    for target in state.targets {
      assert_true(target.close())
    }
    state.targets.clear()
    assert_eq(read_file(), before)
    assert_true(proposals.close())
    state.proposals = None
    state.suffix = None
  }
  close_run()
}

///|
async test "Native original README static explain retains its same Request compiler without execution" {
  native_project_mock_model_backed_read(false, static_explain=true)
}

///|
async test "Native original README static explain refuses an Environment without original lookup metadata" {
  native_project_mock_model_backed_read(
    false,
    static_explain=true,
    static_lookup_metadata=false,
  )
}

///|
test "Native Source-only mapped UPDATE retains its parameterized Query capture and evidence" {
  let project = native_project_mock_model_fixture(
    "nullable-mock",
    operation="run",
  )
  defer project.retire()
  let directory = project._retained_project.directory
  let original_bytes = local_input_text_file(
    directory + "/mock",
    "data.json",
    65536L,
  )
  project.prepare_source_declarations().unwrap()
  let installations = []
  for source in project.sources {
    for
      installation in local_project_mock_write_installations(
        source,
        "sha256:" + "d".repeat(64),
        "sha256:" + "a".repeat(64),
      ).unwrap() {
      installations.push(installation)
    }
  }
  project.write_installations = Some(installations)
  let environment = native_shared_file_effect_environment(project)
  let (publication, _) = project
    .prepare_source_publication(environment)
    .unwrap()
  let input : Json = {
    "kind": "aql",
    "input": {
      "format": "aql",
      "text": local_input_text_file(directory, "nullable-update.aql", 65536L),
      "parameterDeclarations": { "target": { "type": "string" } },
    },
    "parameters": { "target": "a1" },
    "stopBefore": "commit",
  }
  let intent = @run_host.prepare_client_submitted_intent(
    @local_host.local_project_mock_relation_wire(input).unwrap(),
    65536,
    8192,
    64,
  ).unwrap()
  let facility = native_mock_readme_request_facility()
  facility.arena.enter_domain_retained_execution(facility.physical).unwrap()
  let (preparation, borrow) = @local_host.prepare_native_client_submitted_request_input(
    facility.parent,
    facility.input,
    intent,
    environment,
    publication,
    verify_request_value_policy=Some(subject => {
      project.verify_static_request_policy(environment, subject)
    }),
  ).native_file_route_value("prepare mapped AQL with its original parameters")
  guard @local_host.native_client_submitted_preparation(preparation)
    is EffectComputation(prepared) else {
    fail("expected mapped UPDATE")
  }
  let direct = @run_host.select_client_effect_direct_acquisition_occurrences(
    prepared, 1000000,
  ).unwrap()
  assert_eq(@run_host.client_direct_acquisition_occurrence_count(direct), 1)
  let assets = @run_host.client_local_product_assets()
  let contracts = @local_values.prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let inputs = local_project_effect_inputs(prepared, project, contracts)
  let original = local_effect_first_compilation(
    preparation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "local-test",
    "parameterized-query-request",
    "2026-10-10T00:00:00.000Z",
    "2099-01-01T00:00:00.000Z",
    source_inputs=inputs.files(),
    writers=@local_host.select_native_local_effect_writers(
      preparation,
      ProjectEffectWriters(project.write_installations.unwrap()),
    ),
  )
  let limits = @local_host.local_project_mock_file_limits()
  let capture_recipes = []
  let plan = native_mock_effect_source_plan(
    original,
    inputs,
    project,
    contracts,
    {
      max_columns: 100,
      max_order_work: limits.max_work,
      max_bytes: limits.page.max_bytes,
      max_nodes: limits.page.max_nodes,
      max_depth: limits.page.max_depth,
    },
    limits.page.max_bytes,
    capture_recipes,
    provider_factory=@local_host.native_local_request_provider_factory(),
  )
  assert_true(
    @local_values.prepared_installed_effect_managed_whole_source(plan, 0)
    is Err(_),
  )
  let requirement = @local_values.prepared_installed_effect_managed_query_requirement(
    plan, 0,
  ).unwrap()
  let state = @local_host.NativeLocalFileEffectWork::new(
    original,
    prepared,
    plan,
    capture_recipes,
    @local_host.NativeLocalFileRun::new().model_listing_origins(None),
  )
  @local_host.return_native_client_submitted_request_body(borrow).unwrap()
  |> ignore
  @local_values.complete_request_effect_preparation(
    facility.parent,
    facility.input,
    plan,
  ).unwrap()
  let run = @local_values.begin_request_effect_managed_run(
    facility.parent,
    original.request,
  ).unwrap()
  capture_original_mock_effect_fixture(state, run)
  guard state.acquisition.direct_receipts[0]
    is LiveEffectSource(_, QueryEffectInput(acquisition, _), _) else {
    fail("expected the admitted Query acquisition")
  }
  assert_true(
    physical_equal(
      @row_host.row_acquisition_requirement(acquisition),
      requirement,
    ),
  )
  let source = @row_host.row_captured_input_source(
    state.acquisition.direct_receipts[0].row_input().unwrap(),
  ).unwrap()
  assert_eq(@query.captured_source_row_count(source), Some(1))
  let source_started_at = "2026-10-10T00:00:01.000Z"
  let source_completed_at = "2026-10-10T00:00:02.000Z"
  let bound = @run_host.bind_client_effect_compiled_run(
    prepared,
    original.allowed,
    original.definition,
  ).unwrap()
  state
  .open_mock_effect_source_host(run, bound)
  .native_file_route_value("attach original Query to Effect Host")
  state
  .issue_direct_file_source_evidence(
    run,
    bound,
    state.effect_capture.unwrap(),
    source_started_at,
    source_completed_at,
  )
  .native_file_route_value("issue original Query Source evidence")
  |> ignore
  {
    let held = state.direct_sources.unwrap()
    let observed = @run_host.client_effect_direct_sources_publication_observation(
      held._retained_publication.unwrap(),
    )
    assert_eq(held.observations.length(), 1)
    assert_true(
      @publication.run_evidence_value_json(observed).contains(
        @publication.run_evidence_value_identity(held.observations[0]),
      ),
    )
  }
  let direct = state.direct_sources.unwrap()
  let source_live = () => direct.captures.all(@query.captured_source_available)
  let outcome = match
    @local_values.open_retained_effect_local_tasks_guarded(
      state.effect_host.unwrap(),
      state.effect_capture.unwrap(),
      256,
      100000,
      () => {
        source_live() &&
        @local_values.check_installed_effect_managed_run(
          run,
          prepared,
          original.request,
        )
        is Ok(_) &&
        @run_host.client_effect_run_start_current(
          original.allowed,
          original.definition,
          local_utc_now(),
        )
      },
      receive_input=(_, _, _, _) => Err(@local_values.UnsupportedGraph),
    ).bind(@local_values.drive_local_task_execution_scope) {
    Err(failure) => {
      let issue = @local_values.local_values_execution_failure_issue(failure)
      let label = command_preparation_cleanup_cause(
        CommandBusinessEffectProposals(HostExecution(issue)),
      )
      assert_true(
        @local_values.retry_local_values_execution_failure_cleanup(failure),
      )
      Err(label)
    }
    Ok(executed) => {
      let policy = @run_host.client_local_product_bootstrap_originals(
        "/fixture/mock-original", "2026-10-10T00:00:00.000Z",
      ).unwrap()
      let profile = @run_host.client_local_run_policy_profile(policy.common).unwrap()
      let retention = @run_host.issue_client_local_run_retention_policy(
        profile, "2026-10-10T00:00:00.000Z",
      ).unwrap()
      let primary : Ref[LocalNativeMockEffectProposalIssue?] = Ref(None)
      state.suffix = Some(executed)
      let proposed = try {
        state.prepare_direct_mock_effect_proposals(
          run,
          retention,
          limits.page.max_bytes,
          issue => if primary.val is None { primary.val = Some(issue) },
        )
        Ok(())
      } catch {
        ClientStop(message) =>
          Err(
            primary.val
            .map(issue => {
              match issue {
                Proposal(cause) => @debug.to_string(cause)
                UnitPublication(Evidence(cause)) => {
                  let detail = if cause is Invocation(MissingUnit) &&
                    state.proposals is Some(held) &&
                    @strategy.captured_effect_input_at(held.inputs, 0)
                    is Some(input) {
                    let stage = @strategy.captured_effect_input_stage(input)
                    let occurrences = @local_values.prepared_installed_effect_source_occurrences(
                        plan,
                        prepared,
                        original.request,
                      )
                      .unwrap()
                      .unwrap()
                    let program = @checked.effect_program_static_checked_computation(
                      @run_host.prepared_client_effect_computation_candidate(
                        prepared,
                      ),
                    )
                    let model = @checked.unit_pipeline(program, stage).map(pipeline => {
                      for index in 0..<@pipeline.step_count(pipeline) {
                        if @pipeline.step_at(pipeline, index) is Some(step) &&
                          step.operation is @pipeline.Infer(_) {
                          return true
                        }
                      }
                      false
                    })
                    " source=" +
                    @debug.to_string(
                      @run_host.client_direct_acquisition_occurrence_at(
                        occurrences, 0,
                      ),
                    ) +
                    " effect_stage=" +
                    stage.to_string() +
                    " effect_task=" +
                    @strategy.captured_effect_input_task(input).to_string() +
                    " occurrence_owner=" +
                    @debug.to_string(
                      @run_host.client_direct_acquisition_occurrences_match_effect_program(
                        occurrences, prepared,
                      ),
                    ) +
                    " definition=" +
                    @debug.to_string(
                      @checked.unit_definition_cid(program, stage) is Some(_),
                    ) +
                    " used_values=" +
                    @debug.to_string(
                      @checked.unit_used_values_cid(program, stage) is Some(_),
                    ) +
                    " contracts=" +
                    @debug.to_string(
                      @checked.unit_contracts_cid(program, stage) is Some(_),
                    ) +
                    " model=" +
                    @debug.to_string(model) +
                    " result_imports=" +
                    @debug.to_string(
                      @checked.unit_result_import_count(program, stage),
                    ) +
                    " import_cids=" +
                    @debug.to_string(
                      @checked.unit_import_cid_count(program, stage),
                    )
                  } else {
                    ""
                  }
                  "combined Source evidence " + @debug.to_string(cause) + detail
                }
                _ =>
                  command_preparation_cleanup_cause(
                    CommandBusinessEffectProposals(issue),
                  )
              }
            })
            .unwrap_or(message),
          )
      }
      let outcome = if proposed is Ok(_) {
        try {
          let proposals = state.proposals.unwrap()
          assert_eq(proposals.members.length(), 1)
          assert_eq(proposals.members[0].rows.length(), 1)
          let effect_input = @strategy.captured_effect_input_at(
            proposals.inputs,
            0,
          ).unwrap()
          let unit = @strategy.captured_effect_input_stage(effect_input)
          assert_eq(unit, 1)
          let edge = @strategy.capture_effect_result_import(
            proposals.inputs,
            unit,
            0,
            100000,
          ).unwrap()
          let producer = @strategy.captured_effect_result_import_producer(edge)
          let source_stage = @strategy.captured_effect_local_result_stage(
            producer,
          )
          assert_eq(source_stage, 0)
          guard proposals.import_observations is [observation] &&
            proposals.imports is Some(imported) &&
            @json.parse(
              @run_host.client_effect_result_import_observation_json(
                observation,
              ),
            )
            is Object(import_body) &&
            import_body.get("result_artifact_cid") is Some(String(producer_cid)) else {
            fail("expected one retained import of the original Source")
          }
          let invocation = proposals.invocation.unwrap()
          assert_true(
            physical_equal(
              @run_host.client_effect_imported_invocation(imported),
              invocation,
            ),
          )
          assert_true(
            @run_host.issue_client_effect_imported_evidence(
              prepared,
              proposals.inputs,
              unit,
              [],
              16384,
              1024,
              20,
            )
            is Err(Invocation(IncompleteResultImports)),
          )
          let public_results = proposals.unit_results.filter(entry => {
            entry.artifact
            .map(artifact => {
              @run_host.client_effect_local_result_artifact_matches_public_result(
                prepared,
                proposals.inputs,
                artifact,
                0,
              )
            })
            .unwrap_or(false)
          })
          assert_eq(public_results.length(), 1)
          let final_result = public_results[0]
          let actual_artifact = final_result.artifact.unwrap()
          // Compare both complete Manifests against the checked captured
          // Results grouped by their original owner, including private ports.
          let source_artifacts = []
          let effect_artifacts = []
          for entry in proposals.unit_results {
            let result = @strategy.captured_effect_local_result_at(
              proposals.inputs,
              entry.index,
            ).unwrap()
            let artifact = entry.artifact.unwrap()
            match @strategy.captured_effect_local_result_stage(result) {
              stage if stage == source_stage => source_artifacts.push(artifact)
              stage if stage == unit => effect_artifacts.push(artifact)
              _ => fail("Unexpected Result unit in the parameterized Query")
            }
          }
          assert_eq(proposals._retained_direct_source_manifests.length(), 1)
          let source_manifest = proposals._retained_direct_source_manifests[0]
          guard source_artifacts.filter(artifact => {
              @run_host.client_effect_local_result_artifact_cid(artifact) ==
              producer_cid
            })
            is [source_artifact] else {
            fail("expected the unique Source artifact named by the import")
          }
          let source_invocation = @run_host.client_effect_local_artifact_invocation(
            source_artifact,
          )
          assert_true(
            @run_host.client_effect_local_invocation_matches(
              source_invocation, prepared, source_stage,
            ),
          )
          guard direct.observations is [source_observation] &&
            @json.parse(
              @run_host.client_effect_local_invocation_json(source_invocation),
            )
            is Object(source_invocation_body) else {
            fail("expected the original single Source observation")
          }
          assert_eq(
            source_invocation_body.get("observation_cids"),
            Some(
              Json::array([
                Json::string(
                  @publication.run_evidence_value_identity(source_observation),
                ),
              ]),
            ),
          )
          let facts = @planning.query_requirement_source_evidence_facts(
            requirement,
          ).unwrap()
          let (request_cid, _, _) = @planning.query_material_cids(
            @planning.query_requirement_material(requirement),
          )
          let expected_scope = @publication.issue_single_source_acquisition_scope(
            facts.source_contract_cid,
            request_cid,
            16384,
            1024,
            20,
          ).unwrap()
          assert_eq(
            @run_host.client_effect_imported_scope_json(imported),
            @publication.publication_contract_json(expected_scope),
          )
          assert_true(
            @run_host.client_effect_local_manifest_matches(
              source_manifest, prepared, source_invocation, source_artifacts,
            ),
          )
          assert_true(
            @run_host.client_effect_local_manifest_matches(
              proposals._retained_local_manifest.unwrap(),
              prepared,
              invocation,
              effect_artifacts,
            ),
          )
          let checked_import = @run_host.issue_client_effect_result_import_observation(
            prepared,
            proposals.inputs,
            edge,
            source_manifest,
            source_artifact,
            16384,
            1024,
            20,
          ).unwrap()
          assert_eq(
            @run_host.client_effect_result_import_observation_cid(
              checked_import,
            ),
            @run_host.client_effect_result_import_observation_cid(observation),
          )
          assert_true(
            @run_host.issue_client_effect_result_import_observation(
              prepared,
              proposals.inputs,
              edge,
              source_manifest,
              actual_artifact,
              16384,
              1024,
              20,
            )
            is Err(ForeignArtifact),
          )
          let expected_row : Json = {
            "id": "a1",
            "omitted_value": "retain eligible value",
            "null_input": Json::null(),
            "empty_input": "",
          }
          assert_eq(
            native_mock_effect_captured_rows(final_result),
            Json::array([expected_row]),
          )
          Ok(())
        } catch {
          error => Err(error.to_string())
        }
      } else {
        proposed
      }
      if state.proposals is Some(proposals) {
        assert_true(proposals.close())
        state.proposals = None
      }
      assert_true(executed.close())
      state.suffix = None
      outcome
    }
  }
  assert_true(
    @local_values.retire_installed_effect_captured_consumers(run).unwrap(),
  )
  state.effect_host = None
  state.effect_capture = None
  assert_true(state.acquisition.close_captures().unwrap())
  assert_true(state.acquisition.site_returns.is_empty())
  state.acquisition.release_capture_aliases()
  @local_values.quiesce_installed_managed_run(run).unwrap()
  state
  .retire_direct_source_evidence()
  .native_file_route_value("settle original Query evidence")
  assert_true(
    @local_values.retire_installed_managed_run(run)
    is Err(Resource(Unavailable)),
  )
  facility.arena.leave_domain_retained_execution(facility.physical).unwrap()
  facility.arena.close_domain_retained_execution(facility.physical).unwrap()
  @local_values.retire_installed_managed_run(run).unwrap()
  facility.arena.close_domain_after_owner_ack(facility.domain).unwrap()
  facility.arena.try_close().unwrap()
  assert_eq(
    local_input_text_file(directory + "/mock", "data.json", 65536L),
    original_bytes,
  )
  if outcome is Err(issue) {
    fail("Native nullable UPDATE proposal: " + issue)
  }
}

///|
async test "Native shared-file DELETE and UPDATE Preview own their original guarded targets" {
  native_shared_file_effect_observes_and_previews(true)
}

///|
test "Native Values CREATE captures its Result dependencies and prepares its original Preview" {
  let project = native_project_mock_model_fixture(
    "source-free-create",
    operation="run",
  )
  defer project.retire()
  project.prepare_source_declarations().unwrap()
  let installations = []
  for source in project.sources {
    for
      installation in local_project_mock_write_installations(
        source,
        "sha256:" + "d".repeat(64),
        "sha256:" + "a".repeat(64),
      ).unwrap() {
      installations.push(installation)
    }
  }
  project.write_installations = Some(installations)
  let (environment, intent) = native_shared_file_effect_input(
    project,
    program_file="file-create.program.json",
  )
  let (publication, _) = project
    .prepare_source_publication(environment)
    .unwrap()
  let facility = native_mock_readme_request_facility()
  facility.arena.enter_domain_retained_execution(facility.physical).unwrap()
  let (preparation, borrow) = @local_host.prepare_native_client_submitted_request_input(
    facility.parent,
    facility.input,
    intent,
    environment,
    publication,
    verify_request_value_policy=Some(subject => {
      project.verify_static_request_policy(environment, subject)
    }),
  ).native_file_route_value("prepare original Values Request")
  let first = local_effect_prefix_fixture_original(preparation)
  let compilation = first.allowed.compilation
  let prepared = @run_host.client_effect_compilation_owner(compilation)
  assert_true(@local_host.native_effect_uses_host_result_policy(prepared))
  let assets = @run_host.client_local_product_assets()
  let contracts = @local_values.prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let originals = @run_host.client_local_product_finite_originals(
    "/operator/native-create-proposals", "/product/sqlite.dylib", "/product/crypto.dylib",
    "2026-10-10T00:00:00.000Z", assets,
  ).unwrap()
  let installation = local_run_installation(
    @utf8.decode(
      originals.iter().find_first(pair => pair.0 == "run.json").unwrap().1,
    ),
  )
  let file_limits = @local_host.local_project_mock_file_limits()
  let wire : @execution.RowWireLimits = {
    max_columns: 100,
    max_order_work: file_limits.max_work,
    max_bytes: file_limits.page.max_bytes,
    max_nodes: file_limits.page.max_nodes,
    max_depth: file_limits.page.max_depth,
  }
  let recipes = []
  let inputs = local_project_effect_inputs(
    first.materials.prepared,
    project,
    contracts,
  )
  let missing = try {
    first.prepare_file_plan(
      inputs,
      installations,
      contracts,
      wire,
      file_limits.page.max_bytes,
      recipes,
      values=None,
      provider_factory=@local_host.native_local_request_provider_factory(),
    )
    |> ignore
    false
  } catch {
    Managed(Unsupported) => true
    _ => false
  }
  assert_true(missing)
  assert_true(recipes.is_empty())
  let plan = native_mock_effect_source_plan(
    first,
    inputs,
    project,
    contracts,
    wire,
    file_limits.page.max_bytes,
    recipes,
    values=installation.source_free,
    provider_factory=@local_host.native_local_request_provider_factory(),
  )
  let state = @local_host.NativeLocalFileEffectWork::new(
    first,
    prepared,
    plan,
    recipes,
    @local_host.NativeLocalFileRun::new().model_listing_origins(None),
  )
  @local_host.return_native_client_submitted_request_body(borrow).unwrap()
  |> ignore
  @local_values.complete_request_effect_preparation(
    facility.parent,
    facility.input,
    plan,
  ).unwrap()
  let run = @local_values.begin_request_effect_managed_run(
    facility.parent,
    first.request,
  ).unwrap()
  let bound = @run_host.bind_client_effect_compiled_run(
    prepared,
    first.allowed,
    first.definition,
  ).unwrap()
  state.open_mock_effect_source_host(run, bound).unwrap()
  let captured = state.effect_capture.unwrap()
  // The actual component uses the same original Result policy and nominal
  // Request/Plan. Its observation is computed locally; it issues no Journal
  // start token, Checkpoint, approval or physical write.
  first
  .issue_file_effect_values_evidence(
    run,
    plan,
    bound,
    captured,
    installation.source_free.unwrap().result_policy_cid,
    evidence => state.direct_sources = Some(evidence),
  )
  .unwrap()
  |> ignore
  let executed = @local_values.open_retained_effect_local_tasks_guarded(
      state.effect_host.unwrap(),
      captured,
      256,
      100000,
      () => true,
      receive_input=(_, _, _, _) => Err(@local_values.UnsupportedGraph),
    )
    .bind(@local_values.drive_local_task_execution_scope)
    .unwrap()
  state.suffix = Some(executed)
  let primary : Ref[LocalNativeMockEffectProposalIssue?] = Ref(None)
  state.prepare_direct_mock_effect_proposals(
    run,
    installation.retention,
    native_mock_effect_record_bytes(installation),
    issue => if primary.val is None { primary.val = Some(issue) },
  ) catch {
    ClientStop(message) =>
      fail(
        message +
        " / " +
        primary.val
        .map(issue => {
          command_preparation_cleanup_cause(
            CommandBusinessEffectProposals(issue),
          )
        })
        .unwrap_or("no typed cause"),
      )
  }
  let proposals = state.proposals.unwrap()
  assert_eq(proposals.members.length(), 1)
  let result = proposals.unit_results[0]
  assert_eq(native_mock_effect_captured_rows(result), [
    { "group": "inserted", "value": null },
  ])
  let manifest = proposals._retained_local_manifest.unwrap()
  let artifact = result.artifact.unwrap()
  assert_true(
    @run_host.client_effect_local_manifest_matches(
      manifest,
      prepared,
      proposals.invocation.unwrap(),
      [artifact],
    ),
  )
  let receipt = result.receipt.unwrap()
  let (_, schema_nodes, _) = @execution.relation_schema_usage(
    @execution.completed_relation_export_schema_identity(receipt),
  )
  let limit = @local_values.installed_effect_managed_publication_limits(
    run,
    prepared,
    first.request,
    plan,
    native_mock_effect_record_bytes(installation),
  ).unwrap()
  assert_true(schema_nodes > limit.payload_wire.max_nodes)
  assert_true(
    @run_host.client_effect_dependency_capture_matches_artifact(
      result._retained_dependency.unwrap(),
      artifact,
    ),
  )
  @local_values.yield_installed_effect_operation_construction_workspace(
    proposals.members[0].capture_operation.unwrap(),
  ).native_file_route_value("yield CREATE proposal workspace")
  let target_issue : Ref[LocalCommandPreparationIssue?] = Ref(None)
  state.observe_mock_effect_targets_in_original_request(
    run,
    proposals,
    installations,
    (_, _) => stop("CREATE must not request a preapproval target read"),
    () => stop("CREATE must not perform preapproval target work"),
    task => task(),
    issue => if target_issue.val is None { target_issue.val = Some(issue) },
  ) catch {
    ClientStop(message) =>
      fail(
        target_issue.val
        .map(command_preparation_cleanup_cause)
        .unwrap_or(message),
      )
  }
  assert_true(state.targets.is_empty())
  let (observation, preview_invocation, _) = proposals.publication_context.unwrap()
  let _ = state.build_mock_effect_preview(
    installations,
    installation.store_authority_cid,
    native_mock_effect_record_bytes(installation),
    limit.max_result_fields,
    () => (observation, preview_invocation, [], [], None),
    issue => if primary.val is None { primary.val = Some(issue) },
  ) catch {
    ClientStop(message) =>
      fail(
        message +
        " / " +
        primary.val
        .map(issue => {
          command_preparation_cleanup_cause(
            CommandBusinessEffectProposals(issue),
          )
        })
        .unwrap_or("no typed cause"),
      )
  }
  let preview = state.preview.unwrap()
  let identity = @strategy.captured_effect_preview_ledger_identity(
    preview.inputs,
  )
  assert_eq(
    @publication.effect_preview_member_kind(identity, 0),
    Some("create"),
  )
  assert_eq(@publication.effect_preview_row_count(identity, 0), Some(1))
  assert_eq(
    @publication.effect_preview_row_guard_version_cid(identity, 0, 0),
    None,
  )
  assert_eq(
    @publication.effect_preview_row_intended_value_wire(identity, 0, 0),
    Some("{\"group\":\"inserted\",\"value\":null}"),
  )
  let dispatch_key = preview._retained_keys[0][0]
  assert_eq(
    @effect.effect_dispatch_key_correlation_wire(dispatch_key),
    (
      #|{"content_cid":"sha256:b4be31ec2536048c8e50bc1e32a84ec7c891a944e6c18c4253b166abd6eb000b","occurrence":0}
    ),
  )
  assert_eq(
    @publication.effect_preview_row_key(identity, 0, 0),
    Some(@effect.effect_dispatch_key_cid(dispatch_key)),
  )
  // Production continues with the already selected retention originals and
  // only then borrows this exact completed export for the public Result.
  let original_policy = @run_host.client_local_product_bootstrap_originals(
    "/operator/native-create-proposals", "2026-10-10T00:00:00.000Z",
  ).unwrap()
  let profile = @run_host.client_local_run_policy_profile(
    original_policy.common,
  ).unwrap()
  let retention_dependencies = @run_host.client_local_run_policy_retention_bodies(
    profile,
    original_policy.common.retention_dependencies,
  ).unwrap()
  let max_bytes = native_mock_effect_record_bytes(installation)
  let report = issue => if primary.val is None { primary.val = Some(issue) }
  let diagnose = (stage : String, message : String) => {
    let reason = primary.val
      .map(issue => {
        match issue {
          CapturedSource(cause) => @debug.to_string(cause)
          PublicExport(Evidence(cause)) => @debug.to_string(cause)
          PublicExport(Artifact(cause)) => @debug.to_string(cause)
          PublicExport(Capture(cause)) => @debug.to_string(cause)
          Managed(InsufficientCapacity) => "insufficient capacity"
          Managed(Ledger(cause)) => @debug.to_string(cause)
          Managed(Preparation(cause)) => @debug.to_string(cause)
          _ =>
            command_preparation_cleanup_cause(
              CommandBusinessEffectProposals(issue),
            )
        }
      })
      .unwrap_or("no typed cause")
    fail(stage + " / " + message + " / " + reason)
  }
  state.prepare_direct_mock_effect_dependencies(
    run,
    retention_dependencies,
    installation.store_authority_cid,
    max_bytes,
    report,
    values_installation=installation.source_free,
  ) catch {
    ClientStop(message) => diagnose("CREATE dependency inventory", message)
  }
  let inventory = preview._retained_dependency_inventory.unwrap()
  let policy = @run_host.client_standard_effect_computation_limits().effects
  assert_true(
    @publication.captured_effect_dependency_sources_match(
      preview._retained_local_sources,
      inventory,
      max_bytes,
      policy.max_admission_nodes,
      policy.max_admission_depth,
    ),
  )
  assert_false(
    @publication.captured_effect_dependency_sources_match(
      [],
      inventory,
      max_bytes,
      policy.max_admission_nodes,
      policy.max_admission_depth,
    ),
  )
  let original_wire = @publication.captured_effect_dependency_inventory_json(
    inventory,
  )
  let admit = (wire : String) => {
    @publication.admit_captured_effect_source_dependencies(
      preview._retained_local_sources,
      wire,
      max_bytes,
      policy.max_admission_nodes,
      policy.max_admission_depth,
    )
  }
  let from_wire = admit(original_wire).unwrap()
  guard @json.parse(original_wire) is Array(entries) else {
    fail("missing CREATE dependency entries")
  }
  let field = (entry : Json, name : String) => {
    match entry {
      Object(fields) => fields.get(name)
      _ => None
    }
  }
  let roots = entries.filter(entry => {
    field(entry, "kind") == Some("result_artifact")
  })
  assert_eq(roots.length(), 1)
  let render = (entries : Array[Json]) => {
    let value = @canonical.from_json(
      Json::array(entries),
      policy.max_admission_nodes,
      policy.max_admission_depth,
      max_bytes,
      data_keys=true,
    )
    let (wire, _, _, _) = @canonical.stringify_value_with_usage(
      value,
      max_bytes,
      policy.max_admission_nodes,
      policy.max_admission_depth,
    )
    wire
  }
  let without_root = entries.filter(entry => {
    field(entry, "kind") != Some("result_artifact")
  })
  assert_false(without_root.is_empty())
  assert_true(admit(render(without_root)) is Err(UnusedDependency))
  // Keep the selected root's kind/CID and substitute a different actual body.
  let foreign_body = field(without_root[0], "body").unwrap()
  let foreign = entries.map(fn(entry) -> Json {
    if field(entry, "kind") == Some("result_artifact") {
      {
        "kind": "result_artifact",
        "cid": field(entry, "cid").unwrap(),
        "body": foreign_body,
      }
    } else {
      entry
    }
  })
  assert_true(admit(render(foreign)) is Err(InvalidBody))
  // Independently valid hashed policy with no edge from the captured Result.
  let unrelated : Json = {
    "kind": "lookup_execution_policy",
    "cid": "sha256:7c8eee13821a6938f64d0ad03c95a034a138bf5b52b49271bbdca6232aa3df04",
    "body": { "version": "actql-lookup-execution-policy/0.1" },
  }
  let excess = entries.copy()
  excess.push(unrelated)
  excess.sort_by((left, right) => {
    match (field(left, "cid"), field(right, "cid")) {
      (Some(String(left_cid)), Some(String(right_cid))) =>
        left_cid.compare(right_cid)
      _ => abort("missing CREATE dependency identity")
    }
  })
  assert_true(admit(render(excess)) is Err(UnusedDependency))
  let rootless = admit("[]").unwrap()
  state.build_mock_effect_computation(
    limit,
    max_bytes,
    report,
    managed_run=Some(run),
  ) catch {
    ClientStop(message) =>
      diagnose("CREATE public Result construction", message)
  }
  {
    let computation = state.computation.unwrap()
    let captured = @publication.prepared_captured_effect_run_contract(
      computation._retained_prepared_capture.unwrap(),
    )
    assert_true(
      @publication.bind_prepared_captured_effect_run(captured, from_wire)
      is Ok(_),
    )
    assert_true(
      @publication.bind_prepared_captured_effect_run(captured, rootless)
      is Err(InvalidBody),
    )
    let recovered = @publication.prepare_saved_captured_effect_run(
      captured,
      max_bytes,
      policy.max_admission_nodes,
      policy.max_admission_depth,
    ).unwrap()
    assert_eq(
      @publication.captured_effect_dependency_inventory_json(
        @publication.prepared_captured_effect_run_inventory(recovered),
      ),
      original_wire,
    )
    assert_eq(computation.snapshots.length(), 1)
    let payload = @publication.start_captured_result_snapshot_payload(
      computation.snapshots[0],
      4096,
    ).unwrap()
    let published = StringBuilder()
    while payload.next().unwrap() is Some(chunk) {
      published.write_string(chunk)
    }
    assert_eq(@json.parse(published.to_string()), [
      { "group": "inserted", "value": null },
    ])
    for output in computation.outputs {
      output.cancel()
    }
    for output in computation.managed_outputs {
      output.close()
    }
    assert_true(@execution.completed_relation_export_receipt_live(receipt))
  }
  state.computation = None
  state.preview = None
  assert_true(proposals.close())
  state.proposals = None
  state.suffix = None
  assert_true(executed.close())
  assert_true(
    @local_values.retire_installed_effect_captured_consumers(run).unwrap(),
  )
  state.effect_host = None
  state.effect_capture = None
  @local_values.quiesce_installed_managed_run(run).unwrap()
  state.retire_direct_source_evidence().unwrap()
  assert_true(
    @local_values.retire_installed_managed_run(run)
    is Err(@local_values.Resource(@initial_resources.Unavailable)),
  )
  facility.arena.leave_domain_retained_execution(facility.physical).unwrap()
  facility.arena.close_domain_retained_execution(facility.physical).unwrap()
  @local_values.retire_installed_managed_run(run).unwrap()
  facility.arena.close_domain_after_owner_ack(facility.domain).unwrap()
  facility.arena.try_close().unwrap()
}

///|
test "Native leading DELETE compiles with the exact selected File and Model originals" {
  let project = native_project_mock_model_fixture(
    "model-leading-delete",
    operation="run",
  )
  defer project.retire()
  project.prepare_source_declarations().unwrap()
  project.write_installations = Some(
    local_project_mock_write_installations(
      project.sources[0],
      "sha256:" + "d".repeat(64),
      "sha256:" + "a".repeat(64),
    ).unwrap(),
  )
  let environment = native_shared_file_effect_environment(project)
  let input : Json = {
    "kind": "aql",
    "input": {
      "format": "aql-text",
      "text": Json::string(
        local_project_required_declaration(
          project._retained_project,
          Some("churn-risk.aql"),
        ).unwrap(),
      ),
    },
    "parameters": null,
    "stopBefore": "commit",
  }
  let intent = @run_host.prepare_client_submitted_intent(
    @local_host.local_project_mock_relation_wire(input).unwrap(),
    65536,
    8192,
    64,
  ).unwrap()
  let (publication, _) = project
    .prepare_source_publication(environment)
    .unwrap()
  let assets = @run_host.client_local_product_assets()
  let contracts = @local_values.prepare_installed_sequence_contracts(
    assets.registry,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
  ).unwrap()
  let compile = fn(
    preparation,
    models,
    graphs,
    sources,
    writers,
  ) raise ClientStop {
    local_effect_first_compilation(
      preparation,
      "sha256:" + "a".repeat(64),
      "sha256:" + "b".repeat(64),
      "local-test",
      "model-leading-delete",
      "2026-10-10T00:00:00.000Z",
      "2099-01-01T00:00:00.000Z",
      infers=graphs,
      models~,
      source_inputs=sources,
      writers~,
    )
  }
  let prepare = fn() raise {
    let facility = native_mock_readme_request_facility()
    facility.arena.enter_domain_retained_execution(facility.physical).unwrap()
    let (preparation, borrow) = @local_host.prepare_native_client_submitted_request_input(
      facility.parent,
      facility.input,
      intent,
      environment,
      publication,
      verify_request_value_policy=Some(subject => {
        project.verify_static_request_policy(environment, subject)
      }),
    ).native_file_route_value(
      "prepare leading DELETE on its original Effect Request",
    )
    guard @local_host.native_client_submitted_preparation(preparation)
      is EffectComputation(prepared) else {
      fail("expected the retained checked Effect")
    }
    guard project.prepare_request_models(
        facility.parent,
        facility.input,
        prepared,
        environment,
        contracts,
      )
      is Ok(models) else {
      fail("expected the original Model plan")
    }
    (facility, preparation, borrow, prepared, models)
  }
  let close = fn(facility : NativeMockReadmeRequestFacility, borrow) {
    @local_host.return_native_client_submitted_request_body(borrow).unwrap()
    |> ignore
    ignore(
      @local_values.abort_request_preparation_after_cleanup(facility.parent),
    )
    facility.arena.leave_domain_retained_execution(facility.physical).unwrap()
    facility.arena.close_domain_retained_execution(facility.physical).unwrap()
    @local_values.abort_request_preparation_after_cleanup(facility.parent).unwrap()
    facility.arena.close_domain_after_owner_ack(facility.domain).unwrap()
    facility.arena.try_close().unwrap()
  }
  let (facility, preparation, borrow, prepared, models) = prepare()
  let writers = @local_host.select_native_local_effect_writers(
    preparation,
    ProjectEffectWriters(project.write_installations.unwrap()),
  )

  let direct = @run_host.select_client_effect_direct_acquisition_occurrences(
    prepared, 1000000,
  ).unwrap()
  let sources = local_project_effect_inputs(prepared, project, contracts).files()
  assert_eq(models.length(), 1)
  assert_eq(sources.length(), 2)
  let selected : Array[(String, String)] = []
  for index, source in sources {
    let subject = @run_host.client_direct_acquisition_occurrence_subject(
      direct, index,
    ).unwrap()
    let declaration = @sourceviews.declaration(subject.source)
    assert_eq(
      source._retained_coordinates,
      @run_host.client_direct_acquisition_occurrence_at(direct, index).unwrap(),
    )
    assert_eq(
      source._retained_source._retained_connection,
      declaration.connector,
    )
    assert_true(
      project.sources.any(original => {
        physical_equal(original, source._retained_source) &&
        original._retained_declaration.views.any(view => {
          view.resource == declaration.resource
        })
      }),
    )
    selected.push((declaration.connector, declaration.resource))
  }
  assert_true(selected.contains(("salesforce", "Account")))
  assert_true(selected.contains(("snowflake", "usage_30d")))
  assert_true(
    sources[0]._retained_coordinates != sources[1]._retained_coordinates,
  )
  let graphs = models.map(model => model.graph)
  // A missing Model binding or writer must still refuse before execution.
  for
    (supplied_graphs, supplied_writers) in [
      ([], writers),
      (graphs, NoEffectWriters),
      (
        graphs,
        @local_host.select_native_local_effect_writers(
          preparation,
          ProjectEffectWriters([]),
        ),
      ),
    ] {
    try
      compile(preparation, models, supplied_graphs, sources, supplied_writers)
    catch {
      ClientStop(reason) => assert_eq(reason, "ClientProgramUnsupported")
    } noraise {
      _ => fail("missing target or Model must refuse before Effect compilation")
    }
  }
  let compiled = compile(preparation, models, graphs, sources, writers) catch {
    ClientStop(reason) => fail("Expected leading DELETE to compile: " + reason)
  }
  // Recompiling cannot replace the live custody even with the same checked
  // Program and writers. Reuse the material issued to the original compiler.
  try compile(preparation, models, graphs, [], writers) catch {
    ClientStop(reason) =>
      assert_eq(reason, "LocalEffectOriginalMaterialsUnavailable")
  } noraise {
    _ => fail("another compiler must not replace the original materials")
  }
  let issued = compiled.issued.unwrap()
  let rebound = @run_host.bind_prepared_client_effect_original_materials(
    compiled.allowed,
    compiled.definition,
    issued,
    request=Some(compiled.request),
  ).unwrap()
  assert_eq(
    @run_host.client_effect_issued_normalization_materials_wire(issued),
    compiled.materials_wire,
  )
  assert_true(
    physical_equal(
      @run_host.restore_client_effect_run_normalization(rebound).unwrap(),
      @run_host.restore_client_effect_run_normalization(compiled.materials).unwrap(),
    ),
  )
  assert_true(physical_equal(compiled._retained_models, models))
  assert_true(physical_equal(compiled._retained_sources, sources))
  assert_true(
    physical_equal(
      @run_host.client_effect_compilation_owner(compiled.allowed.compilation),
      prepared,
    ),
  )
  assert_true(
    compiled.model_compiled is Some(model) &&
    @run_host.check_client_compiled_run_definition(model, compiled.definition)
    is Ok(_),
  )
  let original_wire = compiled.materials_wire
  close(facility, borrow)
  // The reader does not contribute to the checked material wire. Compare
  // separate original preparations so neither can replace the other's custody.
  let (facility, preparation, borrow, _, models) = prepare()
  let graphs = models.map(model => model.graph)
  let without_reader = compile(preparation, models, graphs, [], writers) catch {
    ClientStop(reason) =>
      fail("Expected a fresh reader-free compilation: " + reason)
  }
  assert_eq(without_reader.materials_wire, original_wire)
  close(facility, borrow)
}

///|
async test "Native target reads finish both A rows before taking one decision to deny B" {
  native_shared_file_effect_observes_and_previews(
    false,
    deny_second_member=true,
  )
}

///|
fn[T] require_scoped_file_effect_preview(
  work : () -> T raise Error,
) -> T raise ClientStop {
  work() catch {
    ClientStop(message) => stop(message)
    issue =>
      if local_file_effect_failure(issue) is Some((code, _)) {
        stop(code)
      } else {
        stop("LocalOriginalEffectPreviewUnavailable")
      }
  }
}

///|
fn LocalNativeMockEffectPlan::prepare_direct_mock_effect_dependencies(
  state : Self,
  run : @local_values.ClientInstalledManagedRun,
  retention : Array[@publication.CapturedEffectDependencyBody],
  store_authority : String,
  max_bytes : Int32,
  report : (LocalNativeMockEffectProposalIssue) -> Unit,
  values_installation~ : LocalValuesInstallation? = None,
) -> Unit raise ClientStop {
  require_scoped_file_effect_preview(() => {
    state.bind_direct_dependencies(
      run,
      state.direct_sources.unwrap(),
      state.proposals.unwrap(),
      state.preview.unwrap(),
      retention,
      store_authority,
      max_bytes,
      report,
      values_installation~,
    )
  })
}

///|
fn LocalNativeMockEffectPlan::open_mock_effect_source_host(
  self : Self,
  run : @local_values.ClientInstalledManagedRun,
  bound : @run_host.PreparedClientEffectRun,
) -> Result[Unit, @local_values.ClientInstalledManagedRunIssue] {
  guard self.effect_host is None && self.effect_capture is None else {
    return Err(ForeignOriginal)
  }
  let inputs = []
  for slot in 0..<self.acquisition.direct_receipts.length() {
    guard self.acquisition.direct_receipts
      .get(slot)
      .bind(receipt => receipt.row_input())
      is Some(input) &&
      @row_host.row_captured_input_source(input) is Some(source) else {
      return Err(ForeignOriginal)
    }
    inputs.push(source)
  }
  @local_values.open_installed_effect_managed_host(run, bound, inputs).bind(opened => {
    guard opened is Some((host, capture, _)) else { return Err(Unsupported) }
    self.effect_host = Some(host)
    self.effect_capture = Some(capture)
    Ok(())
  })
}

///|
fn LocalNativeMockEffectPlan::prepare_direct_mock_effect_proposals(
  self : Self,
  run : @local_values.ClientInstalledManagedRun,
  retention : @publication.PublicationContract,
  max_bytes : Int32,
  report : (LocalNativeMockEffectProposalIssue) -> Unit,
) -> Unit raise ClientStop {
  guard self.proposals is None &&
    self.direct_sources is Some(direct) &&
    self.effect_capture is Some(captured) &&
    self.effect_host is Some(host) &&
    self.suffix is Some(execution) else {
    stop("LocalOriginalEffectProposalsUnavailable")
  }
  ignore(
    @local_host.prepare_native_local_direct_effect_proposals(
      run,
      {
        first: self.first,
        prepared: self._retained_prepared,
        plan: self._retained_plan,
        producer: FileRecipes(self._retained_import_recipes),
        direct,
        captured,
        host,
        execution,
        acquisition: self.acquisition,
      },
      retention,
      max_bytes,
      capture_bytes=max_bytes,
      held => self.proposals = Some(held),
      report,
    ),
  ) catch {
    Unavailable => stop("LocalOriginalEffectProposalsUnavailable")
    ResultUnavailable => stop("LocalOriginalEffectResultUnavailable")
    ImportsUnavailable => stop("LocalOriginalEffectImportsUnavailable")
    InvocationUnavailable => stop("LocalOriginalEffectInvocationUnavailable")
  }
}

///|
fn LocalNativeMockEffectPlan::observe_mock_effect_targets_in_original_request(
  state : Self,
  run : @local_values.ClientInstalledManagedRun,
  proposals : @local_host.NativeLocalEffectProposals,
  installations : Array[LocalProjectMockWriteInstallation],
  require_target_read : (String, String) -> Unit raise ClientStop,
  require_progress : () -> Unit raise ClientStop,
  in_request : (() -> Unit raise ClientStop) -> Unit raise ClientStop,
  report : (LocalCommandPreparationIssue) -> Unit,
) -> Unit raise ClientStop {
  guard state.proposals is Some(original) && physical_equal(original, proposals) else {
    stop("LocalOriginalEffectTargetsUnavailable")
  }
  with_local_effect_target(
    () => {
      @local_host.observe_native_local_file_effect_targets(
        run,
        state._retained_prepared,
        state.first.request,
        state._retained_plan,
        proposals.inputs,
        proposals.members.length(),
        index => proposals.members[index].rows,
        installations,
        state.targets,
        fn(connection, resource) raise Error {
          require_target_read(connection, resource)
        },
        fn() raise Error { require_progress() },
        task => in_request(() => with_local_effect_target(task, report)),
        issue => report(local_effect_target_cause(issue)),
      )
    },
    report,
  )
}

///|
fn LocalNativeMockEffectPlan::build_mock_effect_preview(
  state : Self,
  installations : Array[LocalProjectMockWriteInstallation],
  store_authority_cid : String,
  max_bytes : Int32,
  max_fields : Int32,
  observe : () -> (
    @publication.RunEvidenceValue,
    @publication.PublicationContract,
    Array[@publication.RunEvidenceValue],
    Array[@publication.RunEvidenceValue],
    String?,
  ) raise ClientStop,
  report : (LocalNativeMockEffectProposalIssue) -> Unit,
) -> (
  @local_host.NativeLocalEffectProposals,
  @run_host.ClientEffectRunMaterials,
  @local_host.NativeLocalEffectPreview,
) raise ClientStop {
  require_scoped_file_effect_preview(() => {
    guard state.effect_capture is Some(captured) &&
      state.proposals is Some(proposals) &&
      proposals.materials is Some(materials) &&
      state.preview is None else {
      raise @local_host.NativeLocalEffectPreviewIssue::Stage(CaptureTuple, None)
    }
    let preview = state.build_preview(
      captured,
      proposals,
      materials,
      installations,
      store_authority_cid,
      max_bytes,
      max_fields,
      () => observe(),
      report,
    )
    (proposals, materials, preview)
  })
}

///|
fn LocalNativeMockEffectPlan::build_mock_effect_computation(
  state : Self,
  limits : @run_host.PublicationOutputExportLimits,
  max_bytes : Int32,
  report : (LocalNativeMockEffectProposalIssue) -> Unit,
  managed_run~ : @local_values.ClientInstalledManagedRun? = None,
) -> Unit raise ClientStop {
  guard state.effect_capture is Some(captured) &&
    state.proposals is Some(proposals) &&
    state.preview is Some(preview) &&
    state.suffix is Some(execution) &&
    state.computation is None else {
    stop("LocalOriginalEffectComputationUnavailable")
  }
  state.build_computation(
    captured,
    proposals,
    preview,
    Some(execution),
    limits,
    max_bytes,
    report,
    managed_run~,
  ) catch {
    Unavailable => stop("LocalOriginalEffectComputationUnavailable")
    ResultUnavailable => stop("LocalOriginalEffectComputationResultUnavailable")
    ProposalUnavailable => stop("LocalOriginalEffectProposalsUnavailable")
  }
}

///|
/// Feed the existing scoped fixture's real file to the same admitted RowRun
/// and production document codec used by the installed File connector.
fn capture_original_mock_effect_fixture(
  state : @local_host.NativeLocalFileEffectWork,
  run : @local_values.ClientInstalledManagedRun,
  authorize~ : (String) -> Unit raise Error = _ => (),
  progress~ : () -> Unit raise Error = () => (),
  observe_open~ : () -> Unit = () => (),
) -> Unit raise Error {
  let first = state.first
  let holder = state.acquisition
  let prepared = first.materials.prepared
  let request = first.request
  let ledger = @local_values.installed_effect_source_acquisition_ledger(
    run, prepared, request,
  ).unwrap()
  for input in first._retained_sources {
    let resource = match input._retained_reader {
      @local_host.Rows(binding) => binding.view.resource
      @local_host.Files(file, listing) =>
        file._retained_listings
        .iter()
        .find_first(pair => physical_equal(pair.0, listing))
        .unwrap().1.listing.resource
    }
    authorize(resource)
    let selected = @local_values.begin_installed_effect_original_source_read(
      run,
      prepared,
      request,
      input._retained_source._retained_declaration,
      input._retained_slot,
      input._retained_coordinates,
    ).unwrap()
    let (capture, original, close) = capture_scoped_native_file_source(
      input,
      selected,
      ledger,
      progress~,
      observe_open~,
    )
    authorize(resource)
    holder.site_returns.push(() => close() is Ok(_))
    holder.direct_receipts[input._retained_slot] = @local_host.LiveEffectSource(
      @row_host.row_capture_input(capture).unwrap(),
      original,
      "2026-10-10T00:00:02.000Z",
    )
  }
}

///|
/// Provide the physical File fixture while exercising the installed RowRun,
/// common accounting and production JSON projection/Ref issuer.
fn capture_scoped_native_file_source(
  input : @local_host.LocalProjectMockEffectSourceInput,
  selected : @local_values.ClientInstalledOriginalSourceRead,
  ledger : @initial_resources.Ledger,
  progress~ : () -> Unit raise Error = () => (),
  observe_open~ : () -> Unit = () => (),
) -> (
  @row_host.RowSourceCapture,
  @local_host.NativeLocalFileEffectSourceOriginal,
  () -> Result[Unit, @local_values.ClientInstalledSourceReadIssue],
) raise Error {
  let profile = input._retained_profile
  let (locator, page, issuer) = match input._retained_reader {
    @local_host.Rows(row) =>
      (row._retained_selection, profile.input_limits.page, None)
    @local_host.Files(file, provider) => {
      let (_, binding) = file._retained_listings
        .iter()
        .find_first(pair => physical_equal(pair.0, provider))
        .unwrap()
      (
        binding._retained_selection,
        binding._retained_limits.page,
        Some(provider.reference_issuer()),
      )
    }
  }
  let listing = issuer is Some(_)
  let original : @local_host.NativeLocalFileEffectSourceOriginal = match
    selected {
    @local_values.OriginalWholeRead(_, source, acquisition, _) =>
      @local_host.WholeEffectInput(source, acquisition)
    @local_values.OriginalQueryRead(_, _, acquisition, _) =>
      @local_host.QueryEffectInput(acquisition, profile.input_limits)
    @local_values.SourceOccurrenceMismatch =>
      fail("Fixture retains the original occurrence")
  }
  let read = @local_values.installed_original_source_read(selected).unwrap()
  let returned = Ref(false)
  let nonce = "native-scoped-file-" + input._retained_slot.to_string()
  let transfer = if listing {
    profile.transfer_bytes
  } else {
    let (parent, name) = @local_host.native_local_input_file_location(
      locator.directory,
      locator.name,
    ).unwrap()
    let directory = @local_filesystem.open_root(parent).unwrap()
    defer directory.close().unwrap()
    directory.inspect_file_generation(name).unwrap().unwrap().size
  }
  let run = @local_values.start_installed_original_source_rows(
    selected,
    ledger,
    nonce,
    _ => returned.val,
    transfer,
    profile.execution_bytes,
    listing~,
    response_capacity=listing,
  ).unwrap()
  @row_host.begin_row_run_with_page_limits(
    run,
    page,
    if selected is @local_values.OriginalWholeRead(_) {
      profile.input_limits.max_rows
    } else {
      page.max_rows
    },
    reference_issuer=issuer,
  ).unwrap()
  let borrow = @local_values.borrow_installed_original_source_rows(
    selected, run,
  ).unwrap()
  @row_host.bind_row_run_response_borrow_cleanup(borrow, () => returned.val).unwrap()
  let listed = if listing {
    let rows = @row_file.borrow_native_file_listing_rows(borrow).unwrap()
    rows.begin_request().unwrap()
    Some(rows)
  } else {
    None
  }
  let provider = match input._retained_reader {
    @local_host.Rows(row) => {
      let (provider, limits) = row.provider
        .query_read(profile.input_limits.max_rows, max_bytes=page.max_bytes)
        .unwrap()
      assert_true(limits.page == page)
      provider.fund_original_file_rows(borrow, transfer.to_int()).unwrap()
      Some(provider)
    }
    _ => None
  }
  let response = @row_host.new_file_row_response(borrow, transfer.to_int())
  @row_host.begin_file_row_response(response).unwrap()
  progress()
  let body = @utf8.encode(
    local_input_text_file(
      locator.directory,
      locator.name,
      page.max_bytes.to_int64(),
    ),
  )
  if !listing {
    assert_eq(body.length().to_int64(), transfer)
  }
  returned.val = true
  observe_open()
  let charge = @row_host.accept_file_row_response(response, body).unwrap()
  let workspace : @local_values.ClientInstalledReceivedRowsWorkspace = match
    input._retained_reader {
    @local_host.Rows(_) => {
      provider.unwrap().accept_original_file_rows(borrow, charge, body).unwrap()
      @row_host.finish_row_run(run).unwrap()
      if selected is @local_values.OriginalWholeRead(_) {
        @row_host.retire_row_run_response_workspace(borrow).unwrap()
      }
      ReturnWorkspace(borrow)
    }
    @local_host.Files(_, provider) => {
      let rows = listed.unwrap()
      rows
      .begin_page(
        charge,
        provider.project_file_listing(borrow, body).unwrap(),
        0L,
      )
      .unwrap()
      while !rows.advance_page(31, 0L).unwrap() {
        progress()
      }
      RetainListing
    }
  }
  @row_host.begin_row_capture(run).unwrap()
  while !@row_host.advance_row_capture(run, 31).unwrap().0 {
    progress()
  }
  let captured = @local_values.capture_installed_original_source_rows(
    selected, run,
  ).unwrap()
  match workspace {
    ReturnWorkspace(borrow) =>
      @row_host.retire_row_run_response_workspace(borrow).unwrap()
    RetainListing => ()
  }
  (captured, original, () => @local_values.retire_installed_source_read(read))
}

///|
fn[I] LocalProjectMockDeclarations::prepare_request_models(
  self : Self,
  parent : @local_values.ClientRequestPreparation[I],
  input : I,
  prepared : @run_host.PreparedClientEffectComputation,
  environment : @checked.CheckEnvironment,
  contracts : @local_values.ClientInstalledSequenceContracts,
) -> Result[Array[@local_host.NativeLocalEffectModelInput], String] {
  @local_host.prepare_native_local_file_effect_mock_models(
    prepared,
    None,
    @local_host.NativeLocalFileRun::new().model_listing_origins(
      self.file_sources,
    ),
    parent,
    input,
    contracts,
    occurrence => {
      self.select_request_mock_model(occurrence, environment, () => {
        guard @run_host.client_infer_occurrence_original_task(occurrence)
          is Some(task) else {
          return Err(ForeignAccount)
        }
        let (_, _, resource) = @compiler_environment.model_task_identity(task)
        native_mock_selection_account(resource)
      })
    },
    step => step(),
    issue => {
      match issue {
        Graph(issue) => native_model_graph_test_cause(self, prepared, issue)
        _ => "LocalOriginalModelUnavailable"
      }
    },
  )
}

///|
// Select policy only from an actual retained Native file implementation. This
// is a logical envelope, not backing, spare extent, Account permission or ACK.
// The existing whole-Source/lookup owners must still admit every live child
// and enforce the SAME request/response/clock ceilings before access.
fn LocalProjectMockDeclarations::file_lookup_policy(self : Self) -> Json? {
  guard !self.closing &&
    !self.retired &&
    self.file_sources is Some(sources) &&
    !sources.is_empty() else {
    return None
  }
  @local_host.native_local_file_source_lookup_policy(sources)
}

///|
test "Unadopted static Source retains its Frontend refusal without disclosing its alias" {
  let environment = explain_fixture_environment()
  let (publication, _) = @local_host.native_local_request_source_publication(
    environment,
    None,
  ).unwrap()
  let document = "SELECT id FROM private_fixture.records"
  let facility = native_mock_readme_request_facility()
  facility.arena.enter_domain_retained_execution(facility.physical).unwrap()
  let bytes = document.length().to_int64() + 32L
  @local_values.reserve_request_snapshot(
    facility.parent,
    facility.input,
    bytes,
    bytes,
  ).unwrap()
  let checked = Ok(
    @local_values.prepare_request_static_document(
      facility.parent,
      facility.input,
      document,
      @frontend.Sql,
      None,
      None,
      environment,
      publication,
    ),
  ) catch {
    issue => Err(issue)
  }
  guard checked is Err(StaticDocumentCheck(issue)) &&
    issue is QueryLowering(Publication(Frontend(QueryLowering(_)))) else {
    fail("the original Source must remain unresolved in the Frontend")
  }
  assert_eq(
    @local_values.request_preparation_work_calls(facility.parent),
    (1L, 1L, 0L, 0L),
  )
  facility.arena.leave_domain_retained_execution(facility.physical).unwrap()
  facility.arena.close_domain_retained_execution(facility.physical).unwrap()
  @local_values.abort_request_preparation_after_cleanup(facility.parent).unwrap()
  facility.arena.close_domain_after_owner_ack(facility.domain).unwrap()
  facility.arena.try_close().unwrap()
  local_command_diagnostic_reset()
  defer local_command_diagnostic_reset()
  let failure = try {
    local_stop_submitted_preparation(Request(issue))
    "unexpected success"
  } catch {
    ClientStop(message) => message
  }
  assert_eq(
    local_command_primary_diagnostic(failure),
    (
      "ACTQL_E_PREPARATION_FAILED", "The original preparation could not be completed. [Frontend]",
    ),
  )
  assert_false(
    local_command_failure_text(failure, true).contains("private_fixture"),
  )
}
