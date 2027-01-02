///|
// Same-stage acquisition/serialization/Infer topology as the installed mixed
// caller. The independent existing text-task and Source declaration vectors
// isolate constructor ownership from paid Model IO and Content media decoding.
// Resource admission remains the existing explicit component fixture.
test "same-stage acquired serialized Model preserves original capture module inputs" {
  let declaration = request_model_module_declaration()
  let (environment, _) = effect_model_plan_source(declaration=Some(declaration))
  let document =
    #|{"version":"actql/0.1","id":"same-stage-acquired-serialized-model","stages":[{"id":"main","inputs":{"remote":{"connector":"model/source-fixture","resource":"r","view":"records"}},"steps":[{"from":"remote","filter":"id >= 0","as":"scan"},{"select":["id"],"as":"captured"},{"assert_rows":{"unique_by":["id"]},"as":"unique_input"},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"literal":"sample"}}},"as":"inferred"},{"serialize":{"format":"jsonl","fields":["id"],"name":"out.jsonl","order_by":[{"id":"asc"}],"bounds":{"max_rows":1,"max_bytes":128}},"as":"attachment"}],"results":{"answer":{"from":"attachment","fields":["name","content","media_type","size_bytes","row_count"]}}}],"results":{"answer":{"from":{"stage":"main","result":"answer"}}}}
  let ordinary = client_local_preparation_initial_limits(
    client_local_resource_policy(),
  ).unwrap()
  let domain = {
    ..effect_model_plan_limits,
    retained_bytes: ordinary.retained_bytes,
    execution_bytes: ordinary.execution_bytes,
  }
  let (parent, child, _, input) = registration_parent_fixture(
    text=document,
    environment=Some(environment),
    initial_limits=Some(@resources.add_ledger_limits(ordinary, domain).unwrap()),
  )
  let outcome = finish_program_check_preparation(child)
  let semantic = match outcome {
    @checked.Checked(_) => "checked"
    @checked.NeedsInputs(_) => "needs-inputs"
    @checked.Rejected(diagnostic) => {
      let category = @debug.to_string(@checked.diagnostic_category(diagnostic))
      let cause = match @checked.diagnostic_cause(diagnostic) {
        @checked.Units(@checked.UnsupportedStaticPath(_)) =>
          "Units.UnsupportedStaticPath"
        @checked.Units(@checked.UnclosedSourceExecution(_, _)) =>
          "Units.UnclosedSourceExecution"
        @checked.Units(@checked.UnclosedPublicationPolicy(_, _)) =>
          "Units.UnclosedPublicationPolicy"
        @checked.Units(_) => "Units"
        @checked.Closure(_) => "Closure"
        @checked.Source(@checked.Requests(reason)) => {
          let branch = match reason {
            @context.InvalidLimits => "InvalidLimits"
            @context.BudgetExceeded => "BudgetExceeded"
            @context.Declarations(_) => "Declarations"
            @context.Slots(_) => "Slots"
            @context.Requests(_) => "Requests"
            @context.Rows(_) => "Rows"
            @context.Policy(_) => "Policy"
            @context.Capacity(_) => "Capacity"
            @context.Producers(_) => "Producers"
          }
          "Source.Requests/" + branch
        }
        @checked.Source(@checked.Registration(_)) => "Source.Registration"
        @checked.Source(@checked.Declarations(_)) => "Source.Declarations"
        @checked.Source(@checked.Checks(_)) => "Source.Checks"
        @checked.Source(@checked.SourceView(@context.InvalidLimits)) =>
          "Source.SourceView.InvalidLimits"
        @checked.Source(
          @checked.SourceView(
            @context.SourceViewContextIssue::Program(
              @context.SourceViewProgramIssue::Program(
                @stage_results.LocalProgramIssue::Pipeline(stage, issue),
              ),
            ),
          ),
        ) =>
          "Source.SourceView.Program.Pipeline/" +
          stage.to_string() +
          "/" +
          @debug.to_string(issue.kind)
        @checked.Source(
          @checked.SourceView(@context.SourceViewContextIssue::Program(reason)),
        ) => {
          let branch = match reason {
            @context.SourceViewProgramIssue::InvalidLimits => "InvalidLimits"
            @context.SourceViewProgramIssue::Unavailable => "Unavailable"
            @context.SourceViewProgramIssue::ForeignEnvironment =>
              "ForeignEnvironment"
            @context.SourceViewProgramIssue::ForeignCalendarEnvironment =>
              "ForeignCalendarEnvironment"
            @context.SourceViewProgramIssue::CalendarSelection(_) =>
              "CalendarSelection"
            @context.SourceViewProgramIssue::MissingCalendarArtifact(_) =>
              "MissingCalendarArtifact"
            @context.SourceViewProgramIssue::MissingCalendarSelection(_, _) =>
              "MissingCalendarSelection"
            @context.SourceViewProgramIssue::ForeignSource => "ForeignSource"
            @context.SourceViewProgramIssue::ForeignPartition(_) =>
              "ForeignPartition"
            @context.SourceViewProgramIssue::BudgetExceeded => "BudgetExceeded"
            @context.SourceViewProgramIssue::Registration(_, issue) =>
              "Registration/" + @debug.to_string(issue)
            @context.SourceViewProgramIssue::Program(issue) =>
              match issue {
                @stage_results.LocalProgramIssue::InvalidLimits =>
                  "Program.InvalidLimits"
                @stage_results.LocalProgramIssue::CheckOnlyPrefix =>
                  "Program.CheckOnlyPrefix"
                @stage_results.LocalProgramIssue::BudgetExceeded =>
                  "Program.BudgetExceeded"
                @stage_results.LocalProgramIssue::ForeignEnvironmentSource =>
                  "Program.ForeignEnvironmentSource"
                @stage_results.LocalProgramIssue::ForeignModelEnvironment =>
                  "Program.ForeignModelEnvironment"
                @stage_results.LocalProgramIssue::SourceViewStageCount =>
                  "Program.SourceViewStageCount"
                @stage_results.LocalProgramIssue::MissingSourceViewRegistrations(
                  _,
                ) => "Program.MissingSourceViewRegistrations"
                @stage_results.LocalProgramIssue::InvalidSourceViewRegistration(
                  _,
                  _,
                ) => "Program.InvalidSourceViewRegistration"
                @stage_results.LocalProgramIssue::UnsupportedReceipt(_, _) =>
                  "Program.UnsupportedReceipt"
                @stage_results.LocalProgramIssue::LocalInput(_, _) =>
                  "Program.LocalInput"
                @stage_results.LocalProgramIssue::Import(_, _) =>
                  "Program.Import"
                @stage_results.LocalProgramIssue::Pipeline(_, reason) =>
                  "Program.Pipeline/" + @debug.to_string(reason.kind)
                @stage_results.LocalProgramIssue::Collection(_, _) =>
                  "Program.Collection"
                @stage_results.LocalProgramIssue::Results(_, _) =>
                  "Program.Results"
                @stage_results.LocalProgramIssue::Order(_, _) => "Program.Order"
                @stage_results.LocalProgramIssue::Ports(_, _) => "Program.Ports"
                @stage_results.LocalProgramIssue::TableInputs(_, _) =>
                  "Program.TableInputs"
                @stage_results.LocalProgramIssue::Wiring(_) => "Program.Wiring"
              }
          }
          "Source.SourceView.Program/" + branch
        }
        @checked.Source(@checked.SourceView(@context.Binding(_))) =>
          "Source.SourceView.Binding"
        @checked.Source(@checked.SourceView(@context.Context(_))) =>
          "Source.SourceView.Context"
        @checked.Source(@checked.RequestForm(reason)) =>
          "Source.RequestForm/" + @debug.to_string(reason)
        @checked.Source(@checked.Identity(_)) => "Source.Identity"
        @checked.Source(@checked.UnsupportedBindings(_)) =>
          "Source.UnsupportedBindings"
        @checked.Source(@checked.UnsupportedEffects(_)) =>
          "Source.UnsupportedEffects"
        @checked.Source(@checked.DeclarationWorkLimit) =>
          "Source.DeclarationWorkLimit"
        @checked.Source(@checked.CapacityMetadataBudget) =>
          "Source.CapacityMetadataBudget"
        @checked.Environment(_) => "Environment"
        @checked.Program(_) => "Program"
        @checked.CapacityInputs(_) => "CapacityInputs"
        @checked.Template(_, _) => "Template"
        @checked.InvalidLimits => "InvalidLimits"
      }
      category + "/" + cause
    }
  }
  let prepared = match
    (Ok(
      compile_program_check_preparation(
        child,
        @publication_host.client_standard_program_preparation_limits(),
      ),
    ) catch {
      issue => Err(issue)
    }) {
    Ok(value) => value
    Err(WrongPhase) =>
      fail("same-stage checked fixture: WrongPhase/" + semantic)
    Err(Compilation(_)) =>
      fail("same-stage checked fixture: Compilation/" + semantic)
    Err(_) =>
      fail("same-stage checked fixture: other typed refusal/" + semantic)
  }
  assert_true(
    physical_equal(
      continue_request_program_preparation(parent, input).unwrap(),
      prepared,
    ),
  )
  let holder = borrow_request_model_plan_input(parent, input).unwrap()
  let contracts = request_program_module_contracts()
  let manifests = request_program_module_manifests()
  let compilation_limits = @publication_host.client_standard_pure_compilation_limits()
  guard @publication_host.prepared_client_serialization_occurrences(prepared)
    is [(content_task, content_step)] else {
    fail("the original acquired Program must own one Content occurrence")
  }
  let (occurrence, execution) = request_model_graph_inputs(prepared)
  let graph = prepare_request_model_graph(
    parent,
    input,
    occurrence,
    execution,
    contracts,
    manifests~,
    compilation_limits~,
  )
  let compilation = prepare_request_model_compilation(
    parent,
    input,
    graph,
    contracts,
    manifests~,
    compilation_limits~,
    model_content_policy_wire=None,
  )
  let compiled = @publication_host.issue_client_task_compiled_run(
    prepared,
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2027-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = @publication_host.issue_client_compiled_run_definition(
    compiled, "same-stage-model", "same-original", "2026-10-31T00:00:00.000Z", "2027-01-01T00:00:00.000Z",
  ).unwrap()
  let request = @publication_host.prepare_source_free_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "same-stage-model",
  ).unwrap()
  // The live capture module borrows the Content component from its compiler.
  // Opening a stand-alone prefix would try to run the checked Source twice.
  assert_true(
    @publication_host.client_compiled_run_serialization(compiled)
    is Some(original) &&
    physical_equal(original.owner, prepared) &&
    (original.task, original.step) == (content_task, content_step),
  )
  assert_true(
    @publication_host.check_client_compiled_run_definition(compiled, definition)
    is Ok(_),
  )
  let provider = @execution.execution_capacity(7L, 9L).unwrap()
  let dag = @publication_host.prepared_client_graph(prepared)
  let tasks = @strategy.graph_task_count(dag)
  let captures = @strategy.graph_captured_prefix(dag)
  assert_eq(captures, 1)
  assert_true(parent.phase == ModelPlanReserved)
  let containers = request_model_module_container_bytes(
    tasks,
    captures,
    0,
    suffix_steps=0L,
  )
  let calls = Ref(0)
  let ports : ClientTerminalModelContentPorts = {
    physical: {
      cancel: () => abort("Content cannot cancel during preparation"),
      stopped: () => abort("Content cannot stop during preparation"),
      cleanup: () => abort("Content cannot clean up during preparation"),
    },
    retain: (_, _) => abort("Content cannot publish during preparation"),
  }
  let result = Ok(
    prepare_request_model_capture_module(
      parent,
      input,
      request,
      compiled,
      definition,
      compilation,
      model_module_fixture_sources(
        parent,
        input,
        contracts,
        [declaration],
        original_row_query_contract_fixture,
        original_row_evidence_contract_fixture,
        Some([Some(provider)]),
        None,
        [],
      ),
      [4096L],
      [2048L],
      contracts,
      true,
      0,
      _ => {
        calls.val += 1
        []
      },
      components_factory=model_input_fixture_component,
      terminal_content=Some(ports),
    ),
  ) catch {
    issue => Err(issue)
  }
  let stopped_before_construction = parent.phase == ModelPlanReserved &&
    parent.program_captured is None &&
    calls.val == 0
  // Return this exact held input and settle its parent even when the real
  // constructor refuses. Debug renders the typed issue in this own fixture;
  // no JS enum/Option layout or old ordinary state is inspected.
  assert_false(@resources.return_preparation_body_borrow(holder).unwrap())
  abort_request_preparation_after_cleanup(parent).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
  match result {
    Err(Preparation(ForeignOriginal)) =>
      fail("same-stage capture module: Preparation.ForeignOriginal")
    Err(Installed(Unsupported)) => {
      assert_true(stopped_before_construction && containers is None)
      fail(
        "same-stage capture module: container refusal before the original factory",
      )
    }
    Err(ModelSource(_)) =>
      fail("same-stage capture module: ModelSource typed refusal")
    Err(CapacityExceeded(_)) =>
      fail("same-stage capture module: CapacityExceeded")
    Err(_) => fail("same-stage capture module: other typed refusal")
    Ok(original) => {
      assert_true(containers is Some(bytes) && bytes > 0L)
      assert_eq(calls.val, 1)
      assert_true(
        physical_equal(original.prepared, prepared) &&
        physical_equal(original.captures[0].provider.unwrap().1, provider),
      )
    }
  }
}
