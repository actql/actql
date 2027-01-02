///|
// Existing source-free terminal Serialization purpose, authored independently
// of its compiler output. This fixture opens no provider, Store or public Run.
let request_serialization_document : String =
  #|{"version":"actql/0.1","id":"request-content-compilation","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false}},"rows":[{"id":2},{"id":1}]},"as":"seed"},{"serialize":{"format":"jsonl","fields":["id"],"name":"out.jsonl","preserve_order":true,"bounds":{"max_rows":2,"max_bytes":128}},"as":"attachment"}],"results":{"file":{"from":"attachment","fields":["name","content"]}}}],"results":{"file":{"from":{"stage":"main","result":"file"}}}}

///|
// Real checker/compiler and Local prefix, with an explicit original Resource
// admission. This is not a standard Host, Store or public Content fixture.
// Private component fixture, never a Host ABI or a physical admission.
struct RequestSerializationPlanFixture {
  parent : ClientRequestPreparation[Array[Int32]]
  input : Array[Int32]
  prepared : @publication_host.PreparedClientProgram
  holder : @resources.PreparationBodyBorrow[
    @publication_host.PreparedClientProgram,
  ]
  request : @publication_host.ClientRequestIdentity
  compiled : @publication_host.ClientCompiledRun
  definition : @publication.PublicationContract
  execution : @execution.SequenceExecutionLimits
  measurement : @execution.FixedInputGuardMeasureLimits
}

///|
fn request_serialization_plan_fixture(
  current~ : () -> Bool = () => true,
  text~ : String = request_serialization_document,
  max_bytes~ : Int32 = 128,
  max_rows~ : Int32 = 2,
  environment~ : @checked.CheckEnvironment? = None,
  captured_document~ : Bool = false,
) -> RequestSerializationPlanFixture raise {
  let (parent, child, _, input) = registration_parent_fixture(
    text~,
    current~,
    environment~,
    captured_document~,
  )
  guard finish_program_check_preparation(child) is @checked.Checked(_) else {
    fail("authored terminal Serialization check")
  }
  let prepared = compile_program_check_preparation(
    child,
    @publication_host.client_standard_program_preparation_limits(),
  )
  assert_true(
    physical_equal(
      continue_request_program_preparation(parent, input).unwrap(),
      prepared,
    ),
  )
  let holder = borrow_request_content_plan_input(parent, input).unwrap()
  let policy_cid = "sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563"
  let policy_wire = "{\"classification\":\"unknown\",\"source_data_policy_cids\":[],\"source_response_policy_cids\":[],\"unknown_provenance\":true,\"version\":\"actql-effective-data-policy/0.1\"}"
  let contracts = prepare_installed_sequence_contracts(
    source_query_original_registry,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  guard @publication_host.prepared_client_serialization_occurrences(prepared)
    is [(task, step)] else {
    fail("expected one checked Serialization occurrence")
  }
  let component = if captured_document {
    prepare_request_serialization_graph(
      parent,
      input,
      task,
      step,
      policy_cid,
      policy_wire,
      max_rows,
      max_bytes,
      true,
      contracts,
      manifests=request_program_module_manifests(),
      compilation_limits=@publication_host.client_standard_pure_compilation_limits(),
    )
  } else {
    let policy = @publication_host.admit_source_free_result_policy_body(
      policy_cid, policy_wire, 10000, 1000, 20,
    ).unwrap()
    @publication_host.issue_prepared_client_serialization_plan_graph(
      prepared,
      task,
      step,
      policy,
      max_rows,
      max_bytes,
      3,
      @publication_host.prepared_client_values_sequence_limits(prepared),
      100000,
      10000,
      100,
    ).unwrap()
  }
  let compilation = prepare_request_serialization_compilation(
    parent,
    input,
    component,
    contracts,
    manifests=request_program_module_manifests(),
    compilation_limits=@publication_host.client_standard_pure_compilation_limits(),
  )
  let compiled = @publication_host.issue_client_task_compiled_run(
    prepared,
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = @publication_host.issue_client_compiled_run_definition(
    compiled, "request-serialization", "same-original", "2026-10-31T00:00:00.000Z",
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let request = @publication_host.prepare_source_free_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "same-request-serialization",
  ).unwrap()
  let (_, execution, measurement) = client_local_execution_limits(max_rows=2)
  {
    parent,
    input,
    prepared,
    holder,
    request,
    compiled,
    definition,
    execution,
    measurement,
  }
}

///|
fn request_serialization_preparation_fixture(
  current~ : () -> Bool = () => true,
  before_plan~ : (ClientRequestPreparation[Array[Int32]], Array[Int32]) -> Unit = (
    _,
    _,
  ) => (),
  construct_plan~ : (
    () -> Result[
      ClientInstalledManagedSerializationPreparation,
      ClientInstalledManagedRunIssue,
    ],
  ) -> ClientInstalledManagedSerializationPreparation raise = construct => {
    construct().unwrap()
  },
) -> (
  ClientRequestPreparation[Array[Int32]],
  Array[Int32],
  @publication_host.PreparedClientProgram,
  ClientInstalledManagedSerializationPreparation,
  @publication_host.ClientRequestIdentity,
) raise {
  let fixture = request_serialization_plan_fixture(current~)
  let {
    parent,
    input,
    prepared,
    holder,
    request,
    compiled,
    definition,
    execution,
    measurement,
  } = fixture
  before_plan(parent, input)
  let selected = construct_plan(() => {
    prepare_request_serialization_plan(
      parent,
      input,
      request,
      compiled,
      definition,
      execution,
      measurement,
      None,
    )
  })
  assert_false(@resources.return_preparation_body_borrow(holder).unwrap())
  (parent, input, prepared, selected, request)
}

///|
test "Content Plan retains its own record and limits only after both same-parent byte bounds admit them" {
  // The selected record keeps ten original references and the terminal
  // demand slot, empty for this preparation. LedgerLimits keeps six scalar
  // words. Both records have one header; the domain links are already funded.
  let added = 2L * 16L + 11L * 8L + 6L * 8L
  for retention in [true, false] {
    let owner : Ref[ClientRequestPreparation[Array[Int32]]?] = Ref(None)
    let original_input : Ref[Array[Int32]?] = Ref(None)
    let blocker : Ref[@resources.CapacityReservation?] = Ref(None)
    let before : Ref[(Int64, Int64)] = Ref((0L, 0L))
    let spent = Ref(0L)
    let (parent, input, _, selected, _) = request_serialization_preparation_fixture(
      before_plan=(parent, input) => {
        owner.val = Some(parent)
        original_input.val = Some(input)
        let capacity = parent.program_capacity.unwrap()
        let extents = @resources.preparation_capacity_working_extents(
          capacity, input,
        ).unwrap()
        before.val = extents
        spent.val = parent.program_artifact_work_spent
        let limits = @resources.ledger_limits(parent.ledger)
        blocker.val = Some(
          @resources.reserve_capacity(
            parent.ledger,
            if retention {
              limits.retained_bytes - extents.0 - added + 1L
            } else {
              0L
            },
            if retention {
              0L
            } else {
              limits.execution_bytes - extents.1 - added + 1L
            },
          ).unwrap(),
        )
      },
      construct_plan=construct => {
        let parent = owner.val.unwrap()
        let input = original_input.val.unwrap()
        let result = construct()
        assert_true(
          if retention {
            result is Err(Preparation(Resource(RetentionLimit)))
          } else {
            result is Err(Preparation(Resource(ExecutionLimit)))
          },
        )
        assert_true(parent.program_content is NoContent)
        assert_true(parent.program_content_request is None)
        assert_true(parent.phase == ContentPlanReserved)
        assert_eq(parent.program_artifact_work_spent, spent.val)
        assert_eq(
          @resources.preparation_capacity_working_extents(
            parent.program_capacity.unwrap(),
            input,
          ),
          Ok(before.val),
        )
        @resources.settle_capacity(parent.ledger, blocker.val.unwrap()).unwrap()
        let selected = construct().unwrap()
        assert_eq(
          @resources.preparation_capacity_working_extents(
            parent.program_capacity.unwrap(),
            input,
          ),
          Ok((before.val.0 + added, before.val.1 + added)),
        )
        assert_eq(parent.program_artifact_work_spent, spent.val)
        selected
      },
    )
    assert_true(
      parent.program_content is SerializationContent(original) &&
      physical_equal(original, selected),
    )
    abort_request_preparation_after_cleanup(parent).unwrap()
    assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
    assert_true(physical_equal(original_input.val.unwrap(), input))
  }
}

///|
test "Content Plan growth fences original-current reentry and retains its failed original for cleanup" {
  let armed = Ref(false)
  let entered = Ref(false)
  let fenced = Ref(false)
  let owner : Ref[ClientRequestPreparation[Array[Int32]]?] = Ref(None)
  let reenter : Ref[
    (() -> Result[
      ClientInstalledManagedSerializationPreparation,
      ClientInstalledManagedRunIssue,
    ])?,
  ] = Ref(None)
  let fixture = request_serialization_plan_fixture(current=() => {
    if armed.val {
      if !entered.val {
        entered.val = true
        let parent = owner.val.unwrap()
        fenced.val = parent.phase == Selecting &&
          reenter.val.unwrap()() is Err(ForeignOriginal) &&
          abort_request_preparation_after_cleanup(parent) is Err(WrongPhase)
      }
      false
    } else {
      true
    }
  })
  let parent = fixture.parent
  owner.val = Some(parent)
  let construct = () => {
    prepare_request_serialization_plan(
      parent,
      fixture.input,
      fixture.request,
      fixture.compiled,
      fixture.definition,
      fixture.execution,
      fixture.measurement,
      None,
    )
  }
  let before = request_preparation_accounting(parent)
  reenter.val = Some(construct)
  armed.val = true
  assert_true(construct() is Err(Preparation(_)))
  armed.val = false
  assert_true(entered.val && fenced.val)
  assert_true(parent.phase == ContentPlanReserved)
  assert_true(parent.program_content is NoContent)
  let absolute = parent.program_domain_quote.unwrap()
  let plan_bytes = 2L * 16L + 11L * 8L + 6L * 8L
  assert_eq(absolute, (before.4 + plan_bytes, before.5 + plan_bytes))
  assert_eq(request_preparation_accounting(parent), before)
  // The original resource failure is sticky; a later true callback cannot
  // authorize construction or erase it. Retain the same quote for cleanup.
  assert_true(construct() is Err(Preparation(_)))
  assert_eq(parent.program_domain_quote, Some(absolute))
  assert_true(parent.program_content is NoContent)
  assert_eq(request_preparation_accounting(parent), before)
  reenter.val = None
  assert_false(
    @resources.return_preparation_body_borrow(fixture.holder).unwrap(),
  )
  abort_request_preparation_after_cleanup(parent).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}

///|
test "same Request source-free Content adopts one compiler and starts its retained prefix once with one current observation" {
  let calls = Ref(0)
  let during_start : Ref[ClientInstalledManagedRun?] = Ref(None)
  let reentry_fenced = Ref(false)
  let (parent, input, prepared, selected, request) = request_serialization_preparation_fixture(current=() => {
      calls.val += 1
      if during_start.val is Some(run) {
        reentry_fenced.val = retire_installed_managed_run(run)
          is Err(CleanupPending)
      }
      true
    },
  )
  let ledger = parent.ledger
  let spent = parent.program_artifact_work_spent
  assert_true(spent > 0L)
  guard parent.program_compilation is Some(@publication_host.Tasks(compilation)) else {
    fail("retained compiler original")
  }
  assert_true(
    @publication_host.client_compiled_run_matches_tasks(
      selected._observed_compiled,
      prepared,
      compilation,
    ),
  )
  let before = @resources.ledger_usage(ledger)
  complete_request_serialization_preparation(parent, input, selected).unwrap()
  let run = begin_request_content_managed_run(parent, request).unwrap()
  assert_true(run.ledger is Some(original) && physical_equal(original, ledger))
  assert_true(
    run.content is SerializationContent(original) &&
    physical_equal(original, selected),
  )
  assert_true(
    installed_managed_serialization_run_matches(
      run,
      request,
      prepared,
      selected._observed_compiled,
      selected._observed_definition,
    ),
  )
  assert_false(
    terminal_serialization_run_matches(
      run,
      request,
      prepared,
      selected._observed_compiled,
      selected._observed_definition,
    ),
  )
  assert_eq(parent.program_artifact_work_spent, spent)
  assert_eq(@resources.ledger_usage(ledger).attempts, before.attempts)
  let observed = calls.val
  during_start.val = Some(run)
  let prefix = start_installed_managed_serialization_prefix(
    run, prepared, selected,
  ).unwrap()
  during_start.val = None
  assert_eq(calls.val, observed + 1)
  assert_true(reentry_fenced.val)
  assert_true(physical_equal(prefix.ledger, ledger))
  assert_true(
    run.serialization_prefix is Some(original) &&
    physical_equal(original, prefix),
  )
  let after_start = @resources.ledger_usage(ledger)
  assert_true(
    start_installed_managed_serialization_prefix(run, prepared, selected)
    is Err(AlreadyBound),
  )
  assert_eq(calls.val, observed + 1)
  assert_eq(@resources.ledger_usage(ledger), after_start)
  assert_true(retire_installed_managed_run(run) is Err(CleanupPending))
  let mut output : @execution.CompletedOutput? = None
  let mut polls = 0
  while output is None && polls < 1000 {
    polls += 1
    match advance_client_serialization_prefix(prefix, 1).unwrap() {
      @local.Complete(value, ..) => output = Some(value)
      @local.Continue(..) | @local.Waiting(..) | @local.Settling(_, ..) => ()
      _ => fail("original source-free prefix did not complete")
    }
  }
  let output = output.unwrap()
  assert_eq(@execution.completed_row_count(output), 2)
  assert_eq(
    @execution.completed_output_row_wire(output, 0, 10000, 1000, 100).unwrap(),
    "{\"id\":2}",
  )
  assert_eq(
    @execution.completed_output_row_wire(output, 1, 10000, 1000, 100).unwrap(),
    "{\"id\":1}",
  )
  assert_true(client_serialization_prefix_work(prefix).unwrap() > 0L)
  assert_true(
    cleanup_installed_managed_serialization_prefix(run, selected).unwrap(),
  )
  retire_installed_managed_run(run).unwrap()
  let retired = @resources.ledger_usage(ledger)
  assert_eq(retired.live_reservations, 0)
  assert_eq(retired.reserved_retention_bytes, 0L)
  assert_eq(retired.reserved_execution_bytes, 0L)
  assert_eq(retired.attempts, after_start.attempts)
  assert_true(
    start_installed_managed_serialization_prefix(run, prepared, selected)
    is Err(ForeignOriginal),
  )
}

///|
test "source-free Content refuses changed originals and retains an unreturned or pending prefix until its actual ACK" {
  let (parent, input, prepared, selected, request) = request_serialization_preparation_fixture()
  let changed = {
    ..selected,
    request: @publication_host.prepare_source_free_client_request_identity(
      prepared,
      "sha256:" + "a".repeat(64),
      "other-request",
    ).unwrap(),
  }
  let before = request_preparation_accounting(parent)
  assert_true(
    complete_request_serialization_preparation(parent, input, changed)
    is Err(ForeignOriginal),
  )
  assert_eq(request_preparation_accounting(parent), before)
  complete_request_serialization_preparation(parent, input, selected).unwrap()
  let run = begin_request_content_managed_run(parent, request).unwrap()
  assert_true(
    start_installed_managed_serialization_prefix(run, prepared, changed)
    is Err(ForeignOriginal),
  )
  // An unreturned constructor has no physical stop proof. Keep its original
  // reservation and block Run retirement until the SAME child actually ACKs.
  let reservation = @resources.reserve_attempt(parent.ledger, 0L, 7L, 5L).unwrap()
  let prefix : ClientSerializationPrefix = {
    child: None,
    ledger: parent.ledger,
    reservation,
    final_work: None,
    cleanup_busy: false,
    child_cleaned: false,
    released: false,
    pending_start: false,
    workspace_failure: None,
  }
  run.serialization_prefix = Some(prefix)
  assert_false(
    cleanup_installed_managed_serialization_prefix(run, selected).unwrap(),
  )
  assert_true(retire_installed_managed_run(run) is Err(CleanupPending))
  assert_true(@resources.reservation_open(reservation))
  let closes = Ref(0)
  prefix.child = Some(
    @local.managed_provider_execution(
      _ => Ok(@local.managed_provider_continue(1L, 1L)),
      () => true,
      () => true,
      () => {
        closes.val += 1
        Ok(closes.val > 1)
      },
    ),
  )
  assert_false(
    cleanup_installed_managed_serialization_prefix(run, selected).unwrap(),
  )
  assert_true(retire_installed_managed_run(run) is Err(CleanupPending))
  assert_true(
    cleanup_installed_managed_serialization_prefix(run, selected).unwrap(),
  )
  assert_eq(closes.val, 2)
  retire_installed_managed_run(run).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}

///|
test "source-free Serialization compilation remains on original Request capacity and compiler output" {
  let (parent, child, _, input) = registration_parent_fixture(
    text=request_serialization_document,
  )
  guard finish_program_check_preparation(child) is @checked.Checked(_) else {
    fail("authored source-free Serialization check")
  }
  let prepared = compile_program_check_preparation(
    child,
    @publication_host.client_standard_program_preparation_limits(),
  )
  assert_true(
    physical_equal(
      continue_request_program_preparation(parent, input).unwrap(),
      prepared,
    ),
  )
  let holder = borrow_request_content_plan_input(parent, input).unwrap()
  let policy = @publication_host.admit_source_free_result_policy_body(
    "sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563", "{\"classification\":\"unknown\",\"source_data_policy_cids\":[],\"source_response_policy_cids\":[],\"unknown_provenance\":true,\"version\":\"actql-effective-data-policy/0.1\"}",
    10000, 1000, 20,
  ).unwrap()
  let component = @publication_host.issue_prepared_client_serialization_plan_graph(
    prepared,
    0,
    1,
    policy,
    2,
    128,
    3,
    @publication_host.client_standard_values_sequence_limits(),
    100000,
    10000,
    100,
  ).unwrap()
  let contracts = prepare_installed_sequence_contracts(
    source_query_original_registry,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let manifests = @publication_host.admit_client_compilation_manifests(
    @environment.compiler_grammar_manifest_wire(),
    @environment.compiler_barrier_contract_manifest_wire(),
    100000,
    10000,
    100,
  ).unwrap()
  let compilation_limits = @publication_host.client_standard_pure_compilation_limits()
  let ledger = parent.ledger
  let capacity = parent.program_capacity.unwrap()
  let compilation = prepare_request_serialization_compilation(
    parent,
    input,
    component,
    contracts,
    manifests~,
    compilation_limits~,
  )
  assert_true(physical_equal(parent.ledger, ledger))
  assert_true(physical_equal(parent.program_capacity.unwrap(), capacity))
  guard parent.program_compilation is Some(@publication_host.Tasks(original)) else {
    fail("same retained Serialization TaskCompilation")
  }
  assert_true(physical_equal(original, compilation))
  assert_true(
    physical_equal(
      @publication_host.client_task_compilation_serialization(compilation).unwrap(),
      component,
    ),
  )
  assert_true(parent.phase == ContentPlanReserved)
  assert_true(parent.program_artifact_work_spent > 0L)
  let spent = parent.program_artifact_work_spent
  assert_true(
    (Ok(
      prepare_request_serialization_compilation(
        parent,
        input,
        component,
        contracts,
        manifests~,
        compilation_limits~,
      ),
    ) catch {
      issue => Err(issue)
    })
    is Err(Preparation(ForeignOriginal)),
  )
  assert_eq(parent.program_artifact_work_spent, spent)
  assert_false(@resources.return_preparation_body_borrow(holder).unwrap())
  abort_request_preparation_after_cleanup(parent).unwrap()
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
}

///|
test "ordinary Serialization compilation requires the exact single Whole acquisition" {
  let document =
    #|{"version":"actql/0.1","id":"request-whole-content","stages":[{"id":"main","inputs":{"remote":{"connector":"pure-provider","resource":"records"}},"steps":[{"from":"remote","select":["id"],"as":"selected"},{"assert_rows":{"unique_by":["id"]}},{"serialize":{"format":"jsonl","fields":["id"],"name":"ids.jsonl","order_by":[{"id":"asc"}],"bounds":{"max_rows":10,"max_bytes":1024}},"as":"file"}],"results":{"file":{"from":"file","fields":["name","content"]}}}],"results":{"file":{"from":{"stage":"main","result":"file"}}}}
  let (parent, input, prepared, _) = request_whole_source_fixture(
    text=document,
    reserve_plan=false,
  )
  let holder = borrow_request_content_plan_input(parent, input).unwrap()
  guard @publication_host.prepared_client_serialization_occurrences(prepared)
    is [(task, step)] else {
    fail("original checked Whole Serialization")
  }
  let contracts = prepare_installed_sequence_contracts(
    source_query_original_registry,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let manifests = request_program_module_manifests()
  let compilation_limits = @publication_host.client_standard_pure_compilation_limits()
  assert_true(@publication_host.prepared_client_has_checked_sources(prepared))
  let component = prepare_request_acquired_serialization_graph(
    parent,
    input,
    task,
    step,
    10,
    1024,
    true,
    contracts,
    manifests~,
    compilation_limits~,
  )
  let source = @publication_host.client_serialization_plan_direct_occurrences(
    component, prepared,
  ).unwrap()
  assert_eq(
    @publication_host.client_direct_acquisition_occurrence_count(source),
    1,
  )
  let compilation = prepare_request_serialization_compilation(
    parent,
    input,
    component,
    contracts,
    manifests~,
    compilation_limits~,
  )
  assert_true(
    @publication_host.client_task_compilation_serialization(compilation)
    is Some(original) &&
    physical_equal(original, component),
  )
  assert_false(@resources.return_preparation_body_borrow(holder).unwrap())
  abort_request_preparation_after_cleanup(parent).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}

///|
fn request_keyed_serialization_component(
  prepared : @publication_host.PreparedClientProgram,
  selected : ClientInstalledManagedKeyedPreparation,
) -> @publication_host.ClientSerializationPlanGraph {
  @publication_host.issue_prepared_client_acquired_serialization_plan_graph(
    prepared,
    selected.serialization_task,
    selected.serialization_step,
    3,
    4096,
    1000000,
    @publication_host.client_standard_values_sequence_limits(),
    1000000,
    100000,
    100,
  ).unwrap()
}

///|
test "same Request keyed Serialization retains its one original compiler through Content adoption and retirement" {
  let (parent, input, prepared, selected, request, _) = request_content_fixture()
  let holder = borrow_request_content_plan_input(parent, input).unwrap()
  let component = request_keyed_serialization_component(prepared, selected)
  let manifests = request_program_module_manifests()
  let limits = @publication_host.client_standard_pure_compilation_limits()
  let before = @resources.ledger_usage(parent.ledger)
  let compilation = prepare_request_serialization_compilation(
    parent,
    input,
    component,
    selected.installed_contracts,
    manifests~,
    compilation_limits=limits,
  )
  let spent = parent.program_artifact_work_spent
  assert_true(spent > 0L)
  assert_eq(spent, parent.program_artifact_plan_encoding_nodes.val)
  assert_true(
    @publication_host.client_task_compilation_serialization(compilation)
    is Some(original) &&
    physical_equal(original, component),
  )
  let compiled = @publication_host.issue_client_task_compiled_run(
    prepared,
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = @publication_host.issue_client_compiled_run_definition(
    compiled, "request-keyed-content", "same-original", "2026-10-31T00:00:00.000Z",
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  @publication_host.validate_client_run_binding(
    request, prepared, compiled, definition,
  ).unwrap()
  let compiled_usage = @resources.ledger_usage(parent.ledger)
  assert_true(
    (Ok(
      prepare_request_serialization_compilation(
        parent,
        input,
        component,
        selected.installed_contracts,
        manifests~,
        compilation_limits=limits,
      ),
    ) catch {
      issue => Err(issue)
    })
    is Err(Preparation(ForeignOriginal)),
  )
  assert_eq(@resources.ledger_usage(parent.ledger), compiled_usage)
  assert_eq(parent.program_artifact_work_spent, spent)
  complete_request_content_preparation(parent, input, request, selected).unwrap()
  let held = borrow_request_program_preparation(parent).unwrap()
  assert_false(@resources.return_preparation_body_borrow(holder).unwrap())
  let run = begin_request_content_managed_run(parent, request).unwrap()
  assert_true(
    parent.program_compilation is None &&
    parent.program_domain_compilation_inputs is None,
  )
  assert_true(
    run.content
    is KeyedContent(original, Some(@publication_host.Tasks(artifact))) &&
    physical_equal(original, selected) &&
    physical_equal(artifact, compilation),
  )
  assert_true(
    run.ledger is Some(original) && physical_equal(original, parent.ledger),
  )
  assert_true(
    installed_managed_serialization_run_matches(
      run, request, prepared, compiled, definition,
    ),
  )
  let duplicate_definition = @publication_host.issue_client_compiled_run_definition(
    compiled, "request-keyed-content", "same-original", "2026-10-31T00:00:00.000Z",
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  assert_eq(
    @publication.publication_contract_identity(duplicate_definition),
    @publication.publication_contract_identity(definition),
  )
  assert_false(
    installed_managed_serialization_run_matches(
      run, request, prepared, compiled, duplicate_definition,
    ),
  )
  assert_true(
    installed_managed_serialization_run_matches(
      run, request, prepared, compiled, definition,
    ),
  )
  assert_eq(@resources.ledger_usage(parent.ledger).attempts, before.attempts)
  assert_eq(parent.program_artifact_work_spent, spent)
  assert_true(retire_installed_managed_run(run) is Err(CleanupPending))
  assert_true(run.content is NoContent)
  assert_false(
    installed_managed_serialization_run_matches(
      run, request, prepared, compiled, definition,
    ),
  )
  assert_true(
    @resources.preparation_body_borrow_value(held) is Some(original) &&
    physical_equal(original, prepared),
  )
  assert_true(@resources.return_preparation_body_borrow(held).unwrap())
  retire_installed_managed_run(run).unwrap()
  let retired = @resources.ledger_usage(parent.ledger)
  assert_eq(retired.live_reservations, 0)
  assert_eq(retired.reserved_retention_bytes, 0L)
  assert_eq(retired.reserved_execution_bytes, 0L)
  assert_eq(parent.program_artifact_work_spent, spent)
}

///|
test "keyed Request compiler refuses foreign input Plan coordinates and completion without changing its original artifact" {
  let (parent, input, prepared, selected, request, _) = request_content_fixture()
  let (foreign, _, other_prepared, other, _, _) = request_content_fixture()
  let component = request_keyed_serialization_component(prepared, selected)
  let other_component = request_keyed_serialization_component(
    other_prepared, other,
  )
  let manifests = request_program_module_manifests()
  let limits = @publication_host.client_standard_pure_compilation_limits()
  let before = request_preparation_accounting(parent)
  for (candidate_input, graph) in [([77], component), (input, other_component)] {
    assert_true(
      (Ok(
        prepare_request_serialization_compilation(
          parent,
          candidate_input,
          graph,
          selected.installed_contracts,
          manifests~,
          compilation_limits=limits,
        ),
      ) catch {
        issue => Err(issue)
      })
      is Err(Preparation(ForeignOriginal)),
    )
    assert_eq(request_preparation_accounting(parent), before)
  }
  let compilation = prepare_request_serialization_compilation(
    parent,
    input,
    component,
    selected.installed_contracts,
    manifests~,
    compilation_limits=limits,
  )
  let after = request_preparation_accounting(parent)
  let wrong_occurrence = {
    ..selected,
    serialization_step: selected.serialization_step + 1,
  }
  assert_true(
    complete_request_content_preparation(
      parent, input, request, wrong_occurrence,
    )
    is Err(ForeignOriginal),
  )
  assert_eq(request_preparation_accounting(parent), after)
  assert_true(
    parent.program_compilation is Some(@publication_host.Tasks(original)) &&
    physical_equal(original, compilation),
  )
  abort_request_preparation_after_cleanup(foreign).unwrap()
  abort_request_preparation_after_cleanup(parent).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}

///|
test "Content prefix constructor failure cannot select a replacement on the same Request" {
  let fixture = request_serialization_plan_fixture()
  let parent = fixture.parent
  let before = @resources.ledger_usage(parent.ledger)
  let work = parent.program_artifact_work_spent
  // A quote value, not an allocation or Resource admission. The real prefix
  // is prepared first; adding its positive retained extent to this valid
  // Int64 endpoint fails only at the original workspace-composition boundary.
  let overflow = @execution.execution_capacity_inventory(
    [{ unit: QuotedBytes, count: 9223372036854775807L, copies: 1, }],
    [],
    RetainedAlongsideExecution,
  ).unwrap()
  let first = prepare_request_serialization_plan(
    parent,
    fixture.input,
    fixture.request,
    fixture.compiled,
    fixture.definition,
    fixture.execution,
    fixture.measurement,
    Some(overflow),
  )
  let attempted_phase = parent.phase
  let replacement = prepare_request_serialization_plan(
    parent,
    fixture.input,
    fixture.request,
    fixture.compiled,
    fixture.definition,
    fixture.execution,
    fixture.measurement,
    None,
  )
  let after = @resources.ledger_usage(parent.ledger)
  assert_false(
    @resources.return_preparation_body_borrow(fixture.holder).unwrap(),
  )
  abort_request_preparation_after_cleanup(parent).unwrap()
  assert_true(first is Err(InsufficientCapacity))
  assert_true(replacement is Err(ForeignOriginal))
  assert_true(attempted_phase == ProgramBodyFailed)
  assert_eq(after.attempts, before.attempts)
  assert_eq(after.planning_work, before.planning_work)
  assert_eq(parent.program_artifact_work_spent, work)
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
  assert_eq(@resources.ledger_usage(parent.ledger).reserved_retention_bytes, 0L)
}

///|
test "foreign Content compiler tuple cannot consume the pending original prefix selection" {
  let fixture = request_serialization_plan_fixture()
  let foreign = request_serialization_plan_fixture()
  let parent = fixture.parent
  let first = prepare_request_serialization_plan(
    parent,
    fixture.input,
    fixture.request,
    foreign.compiled,
    foreign.definition,
    fixture.execution,
    fixture.measurement,
    None,
  )
  let refused_phase = parent.phase
  let after_foreign = request_preparation_accounting(parent)
  let selected = prepare_request_serialization_plan(
    parent,
    fixture.input,
    fixture.request,
    fixture.compiled,
    fixture.definition,
    fixture.execution,
    fixture.measurement,
    None,
  )
  let after_original = request_preparation_accounting(parent)
  assert_false(
    @resources.return_preparation_body_borrow(fixture.holder).unwrap(),
  )
  abort_request_preparation_after_cleanup(parent).unwrap()
  assert_false(
    @resources.return_preparation_body_borrow(foreign.holder).unwrap(),
  )
  abort_request_preparation_after_cleanup(foreign.parent).unwrap()
  assert_true(first is Err(ForeignOriginal))
  assert_true(refused_phase == ContentPlanReserved)
  assert_true(selected is Ok(_))
  assert_eq(after_original, after_foreign)
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
  assert_eq(@resources.ledger_usage(foreign.parent.ledger).live_reservations, 0)
}

///|
let mixed_file_serialization_document : String =
  #|{"version":"actql/0.1","id":"effect-import-values-and-file","stages":[{"id":"values_seed","inputs":{},"steps":[{"values":{"schema":{"name":{"type":"string","nullable":false},"text":{"type":"string","nullable":false}},"rows":[{"name":"first","text":"from-values"}]},"as":"seed"}],"results":{"rows":{"from":"seed","fields":["name","text"]}}},{"id":"capture","inputs":{"source_4":{"connector":"local","resource":"events","view":"records"}},"steps":[{"from":"source_4","filter":{"eq":[{"field":"id"},{"literal":1}]}},{"select":["id","name"],"as":"aql_capture_0"}],"results":{"source":{"from":"aql_capture_0","fields":["id","name"]}}},{"id":"main","inputs":{"left_rows":{"result":{"stage":"values_seed","result":"rows"}},"right_rows":{"result":{"stage":"capture","result":"source"}}},"steps":[{"from":"left_rows","join":{"with":"right_rows","kind":"inner","cardinality":"one_to_one","on":[{"left":"name","right":"name"}],"select":{"outcome":"left.text","source_name":"right.name"}},"as":"projected"},{"as":"attachment","serialize":{"format":"jsonl","fields":["outcome","source_name"],"name":"one.jsonl","bounds":{"max_rows":1,"max_bytes":512},"order_by":[{"field":"outcome","dir":"asc","nulls":"last"}]},"from":"projected"}],"results":{"answer":{"from":"attachment","fields":["name","content","media_type","size_bytes","row_count"]}}}],"results":{"answer":{"from":{"stage":"main","result":"answer"}}}}

///|
fn mixed_file_serialization_environment() -> @checked.CheckEnvironment {
  let connections = @publication_host.admit_client_project_connections(
    (
      #|{"version":"actql-connectors/0.1","connections":{"local":{"connector":"local","root":"../data","resourceClassifications":{"events":"internal"},"tables":{"events":{"format":"csv","path":"events.csv","key":["id"],"columns":{"id":"int64","name":"string"}}}}}}
    ),
  ).unwrap()
  let host : @row_source_host.LocalFileSourceDeclarationLimits = {
    max_files: 100,
    max_entries: 100,
    max_pages: 1,
    max_attempts: 1,
    max_listing_bytes: 1048576,
    max_duration_ms: 30000,
    max_path_bytes: 4096,
    max_page_bytes: 1048576,
  }
  let catalog = connections
    .funded_local_files(0, host.max_path_bytes, 32, _ => Ok(()), issue => issue)
    .unwrap()
    .prepare_catalog_specification("/project/data", host)
    .unwrap()
    .issue()
    .unwrap()
  let account = @authorization.admit_account_configuration_json(
    (
      #|{"version":"actql-execution-account-config/0.1","account_id":"local","entries":[{"entry_id":"read-local","outcome":"allow","principal":{"any_of":["operator"]},"connection":{"any_of":["local"]},"resource":{"any_of":["events"]},"operation":{"any_of":["read"]},"exclusions":[]}]}
    ),
  ).unwrap()
  @publication_host.prepare_funded_client_project_local_file_check(
    catalog_domain_environment(),
    [catalog],
    account,
    "operator",
    _ => Ok(()),
    issue => issue,
    store_targets=[],
  ).unwrap().environment
}

///|
async test "an intermediate checked File Result feeds terminal serialization on the ordinary graph route" {
  let text = mixed_file_serialization_document
    .replace(
      old="\"id\":\"main\"",
      new=(
        #| "id":"computed","inputs":{"input_rows":{"result":{"stage":"capture","result":"source"}}},"steps":[{"select":["id","name"],"as":"selected"}],"results":{"rows":{"from":"selected","fields":["id","name"]}}},{"id":"main"
      ),
    )
    .replace(
      old="\"right_rows\":{\"result\":{\"stage\":\"capture\",\"result\":\"source\"}}",
      new="\"right_rows\":{\"result\":{\"stage\":\"computed\",\"result\":\"rows\"}}",
    )
  let (parent, child, _, input) = registration_parent_fixture(
    text~,
    environment=Some(mixed_file_serialization_environment()),
  )
  guard finish_program_check_preparation(child) is @checked.Checked(_) else {
    fail("the declared CSV and intermediate Result must check")
  }
  let prepared = compile_program_check_preparation(
    child,
    @publication_host.client_standard_program_preparation_limits(),
  )
  continue_request_program_preparation(parent, input).unwrap() |> ignore
  let holder = borrow_request_content_plan_input(parent, input).unwrap()
  let contracts = prepare_installed_sequence_contracts(
    source_query_original_registry,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let manifests = request_program_module_manifests()
  let compilation_limits = @publication_host.client_standard_pure_compilation_limits()
  guard @publication_host.prepared_client_serialization_occurrences(prepared)
    is [(task, step)] else {
    fail("the checked Content occurrence")
  }
  let component = prepare_request_acquired_serialization_graph(
    parent,
    input,
    task,
    step,
    1,
    512,
    true,
    contracts,
    manifests~,
    compilation_limits~,
  )
  let direct = @publication_host.client_serialization_plan_direct_occurrences(
    component, prepared,
  ).unwrap()
  assert_eq(
    @publication_host.client_direct_acquisition_occurrence_count(direct),
    1,
  )
  let (_, _, acquired_task) = @publication_host.client_direct_acquisition_occurrence_at(
    direct, 0,
  ).unwrap()
  let graph = @publication_host.prepared_client_graph(prepared)
  let computed = @strategy.graph_stage_operation_task(graph, 2, 0).unwrap()
  assert_not_eq(acquired_task, computed)
  assert_true(
    graph
    .data_iter()
    .any(edge => edge.producer == acquired_task && edge.consumer == computed),
  )
  let provenance = @graph.checked_operand_provenance(graph, task, step, 0).unwrap()
  guard provenance.operand_edge(graph, task) is Some(index) &&
    @graph.graph_data_at(graph, index) is Some(receiver) &&
    receiver.target is @pipeline.Step(prefix_step) &&
    @graph.graph_task_unit_index(graph, task) is Some(unit) else {
    fail("the Content must consume its checked Unit prefix")
  }
  let prefix = receiver.producer
  assert_eq(@graph.graph_task_unit_index(graph, prefix), Some(unit))
  assert_eq(
    @graph.graph_stage_operation_task(graph, unit, prefix_step),
    Some(prefix),
  )
  assert_true(@graph.graph_result_input_port(graph, index) is Ok(None))
  assert_true(
    provenance
    .result_imports()
    .iter()
    .any(imported => {
      imported.receiver.producer == computed &&
      imported.receiver.consumer == prefix &&
      @graph.graph_result_input_port(graph, imported.edge_index)
      is Ok(Some(port)) &&
      physical_equal(port, imported.port)
    }),
  )
  assert_true(
    @publication_host.client_serialization_plan_upstream_inputs(
      component, prepared,
    )
    is None,
  )
  assert_true(
    installed_serialization_source_requirement(prepared, component, direct)
    is CheckedRoute,
  )
  let compilation = prepare_request_serialization_compilation(
    parent,
    input,
    component,
    contracts,
    manifests~,
    compilation_limits~,
  )
  assert_true(
    @publication_host.client_task_compilation_serialization(compilation)
    is Some(original) &&
    physical_equal(original, component),
  )
  let request = @publication_host.prepare_source_free_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "checked-file-serialization",
  ).unwrap()
  let (selected, routes) = reserve_request_file_source_inputs(
    parent, input, request,
  ).unwrap()
  assert_true(physical_equal(selected, direct))
  assert_eq(routes.length(), 1)
  assert_false(@resources.return_preparation_body_borrow(holder).unwrap())
  abort_request_preparation_after_cleanup(parent).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}

///|
async test "the original mixed VALUES and File Result retains both original inputs and writes all Content bytes" {
  let text = mixed_file_serialization_document
  let environment = mixed_file_serialization_environment()
  let (parent, child, _, input) = registration_parent_fixture(
    text~,
    environment=Some(environment),
  )
  guard finish_program_check_preparation(child) is @checked.Checked(_) else {
    fail("the original mixed VALUES and admitted File Program must check")
  }
  let prepared = compile_program_check_preparation(
    child,
    @publication_host.client_standard_program_preparation_limits(),
  )
  continue_request_program_preparation(parent, input).unwrap() |> ignore
  let holder = borrow_request_content_plan_input(parent, input).unwrap()
  assert_true(@publication_host.prepared_client_has_checked_sources(prepared))
  assert_eq(
    @publication_host.prepared_client_captured_prefix_count(prepared),
    0,
  )
  guard @publication_host.prepared_client_serialization_occurrences(prepared)
    is [(task, step)] else {
    fail("expected the original terminal serialization")
  }
  let contracts = prepare_installed_sequence_contracts(
    source_query_original_registry,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let manifests = request_program_module_manifests()
  let compilation_limits = @publication_host.client_standard_pure_compilation_limits()
  match
    @publication_host.measure_prepared_client_serialization_graph_construction(
      prepared,
      task,
      step,
      1,
      512,
      10000,
      @publication_host.prepared_client_values_sequence_limits(prepared),
      1000000,
      100000,
      100,
    ) {
    Ok(_) => ()
    Err(UnsupportedGraph) =>
      fail(
        "terminal Result graph measurement denied the original task and step",
      )
    Err(Preparation(_)) =>
      fail(
        "terminal Result graph measurement denied the original input preparation",
      )
    Err(Input(_)) =>
      fail("terminal Result graph measurement denied its prefix input")
    Err(_) => fail("terminal Result graph measurement denied another original")
  }
  let checked = @strategy.graph_program(
    @publication_host.prepared_client_graph(prepared),
  )
  let policy = @checked.prepare_serialization_output_source_policy(
    checked, 2, step, 10000, 1000000, 100000, 100,
  ).unwrap()
  assert_eq(@checked.publication_policy_source_count(policy), 1)
  assert_false(
    @checked.source_execution_subject(
      @checked.publication_policy_source_at(policy, 0).unwrap(),
    ).direct_policy.unwrap().unknown_provenance,
  )
  assert_false(@checked.publication_policy_has_unknown_values(policy))
  assert_eq(
    @checked.publication_policy_classification(policy),
    @environment.Unknown,
  )
  match
    @publication_host.issue_prepared_client_acquired_serialization_plan_component(
      prepared,
      task,
      step,
      1,
      512,
      10000,
      @publication_host.prepared_client_values_sequence_limits(prepared),
      1000000,
      100000,
      100,
    ) {
    Ok(component) =>
      assert_true(
        @publication_host.client_serialization_plan_direct_occurrences(
          component, prepared,
        )
        is Some(_),
      )
    Err(UnsupportedGraph) =>
      fail(
        "the same acquired intermediate component refuses the checked source ancestry",
      )
    Err(PolicyClosure(_)) =>
      fail(
        "the same acquired intermediate component refuses the original policy closure",
      )
    Err(_) =>
      fail("the same acquired intermediate component refuses another original")
  }
  let graph = prepare_request_acquired_serialization_graph(
    parent,
    input,
    task,
    step,
    1,
    512,
    true,
    contracts,
    manifests~,
    compilation_limits~,
  )
  let direct = @publication_host.client_serialization_plan_direct_occurrences(
    graph, prepared,
  ).unwrap()
  assert_eq(
    @publication_host.client_direct_acquisition_occurrence_count(direct),
    1,
  )
  let original = @publication_host.client_direct_acquisition_occurrence_at(
    direct, 0,
  ).unwrap()
  assert_eq(original.0, 1)
  assert_eq(
    @publication.captured_effect_dependency_body_cid(graph.policy),
    policy.cid,
  )
  let compilation = prepare_request_serialization_compilation(
    parent,
    input,
    graph,
    contracts,
    manifests~,
    compilation_limits~,
  )
  assert_true(
    @publication_host.client_task_compilation_serialization(compilation)
    is Some(original) &&
    physical_equal(original, graph),
  )
  let checked_graph = @publication_host.prepared_client_graph(prepared)
  assert_eq(
    @publication_host.client_serialization_plan_upstream_input(
      graph,
      prepared,
      original.2,
    ).map(binding => (binding.0, binding.2)),
    Some((1, Some(0))),
  )
  assert_eq(
    @publication_host.client_serialization_plan_upstream_input(
      graph, prepared, 0,
    ).map(binding => (binding.0, binding.2)),
    Some((0, None)),
  )
  for invalid_producer in [-1, task] {
    assert_true(
      @publication_host.client_serialization_plan_upstream_input(
        graph, prepared, invalid_producer,
      )
      is None,
    )
  }
  let authority = "sha256:" + "a".repeat(64)
  let compiled = @publication_host.issue_client_task_compiled_run(
    prepared,
    compilation,
    authority,
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = @publication_host.issue_client_compiled_run_definition(
    compiled, "mixed-terminal-content", "original", "2026-11-27T00:00:00.000Z", "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let request = @publication_host.prepare_source_free_client_request_identity(
    prepared, authority, "mixed-terminal-content",
  ).unwrap()
  let content : Ref[(ClientLocalContentStep, ClientSerializationOutputDemand)?] = Ref(
    None,
  )
  let returns = Ref(0)
  let terminal = prepare_request_terminal_content_provider(
    parent,
    input,
    prepared,
    (request, compiled, definition),
    contracts,
    {
      physical: {
        cancel: () => true,
        stopped: () => true,
        cleanup: () => {
          returns.val += 1
          Ok(true)
        },
      },
      retain: (step, demand) => {
        if content.val is Some(_) {
          return false
        }
        content.val = Some((step, demand))
        true
      },
    },
  )
  guard reserve_request_file_source_inputs(parent, input, request).unwrap()
    is (selected, [@sourceviews.WholeInputRoute(whole)]) else {
    fail("the terminal Result must borrow its File input on its original route")
  }
  assert_true(physical_equal(selected, direct))
  let source = prepare_installed_catalog_whole_source_capacity(
    prepared,
    whole,
    contracts,
    "local",
    installed_row_input_policy(1, 128, 256, 4, 1),
  ).unwrap()
  let (values, fragment, ordered) = installed_sequence_bodies(contracts)
  prepare_request_installed_capture_inventory(
    parent,
    input,
    prepared,
    request,
    contracts,
    values,
    fragment,
    ordered,
    () => Ok(({ queries: [], whole: [source], }, [4096L], [4096L])),
    manifests~,
    retained_output=false,
    provider_factory=_ => [],
    original_run=Some((request, compiled, definition)),
    terminal_content=Some(terminal),
  )
  assert_false(@resources.return_preparation_body_borrow(holder).unwrap())
  let run = begin_request_program_managed_run(parent, request).unwrap()
  let foreign_request = @publication_host.prepare_source_free_client_request_identity(
    prepared, authority, "foreign-mixed-terminal-content",
  ).unwrap()
  let before_foreign = @resources.ledger_usage(parent.ledger)
  assert_true(
    begin_installed_managed_catalog_whole_source_read(
      run, prepared, foreign_request, source,
    )
    is Err(ForeignOriginal),
  )
  try {
    open_installed_managed_capture_host(run, prepared, request, []) |> ignore
    fail("missing original File capture must refuse before opening Content")
  } catch {
    Managed(ForeignOriginal) => ()
    issue => raise issue
  }
  assert_true(content.val is None)
  assert_eq(@resources.ledger_usage(parent.ledger), before_foreign)
  let (read, authorized, acquisition, _) = begin_installed_managed_catalog_whole_source_read(
    run, prepared, request, source,
  ).unwrap()
  assert_true(physical_equal(authorized, whole))
  let rows = start_installed_whole_source_read_rows(
    read,
    acquisition,
    "mixed-serialization-file",
    _ => true,
    4096L,
    4096L,
  ).unwrap()
  let limits = @row_source_host.row_input_acquisition_limits(acquisition)
  match
    @row_source_host.begin_row_run_with_page_limits(
      rows,
      limits.page,
      limits.max_rows,
    ) {
    Ok(_) => ()
    Err(Physical(_)) => fail("the File mock page did not fit its retained read")
    Err(Source(_)) =>
      fail("the File mock page did not match its checked contract")
    Err(_) => fail("the File mock page could not open on its original read")
  }
  let bytes = @utf8.encode(
    (
      #|[{"id":"1","name":"first"}]
    ),
  )
  let charge = @row_source_host.charge_row_run_page(rows, bytes).unwrap()
  assert_eq(
    @row_source_host.accept_charged_row_run_page(rows, charge, bytes).unwrap(),
    1,
  )
  @row_source_host.finish_row_run(rows).unwrap()
  @row_source_host.begin_row_capture(rows).unwrap()
  let mut ready = false
  for _ in 0..<1000 {
    if @row_source_host.advance_row_capture(rows, 256).unwrap().0 {
      ready = true
      break
    }
  }
  assert_true(ready)
  let captured = capture_installed_whole_source_read(read).unwrap()
  let captured_source = @row_source_host.row_capture_source(captured).unwrap()
  let (setup, _, _) = open_installed_managed_capture_host(
    run,
    prepared,
    request,
    [captured_source],
  )
  let foreign_compiled = @publication_host.issue_client_task_compiled_run(
    prepared,
    compilation,
    "sha256:" + "c".repeat(64),
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let foreign_definition = @publication_host.issue_client_compiled_run_definition(
    foreign_compiled, "mixed-terminal-content", "original", "2026-11-27T00:00:00.000Z",
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let observed : Ref[Error?] = Ref(None)
  let settlements = Ref(0)
  let scope = prepare_retained_file_fixture_scope(
    run,
    prepared,
    request,
    setup,
    256,
    100000,
    () => true,
    scheduled_model=Some((selected, operations) => {
      if selected != task {
        return None
      }
      Some(quantum => {
        let progress = match (operations.advance)(quantum) {
          Ok(value) => value
          Err(issue) => return Err(Driver(issue))
        }
        if progress.complete {
          return Ok(ModelComplete)
        }
        if progress.settlement is Some(1) {
          return Ok(
            ModelAwaitPhysical(() => {
              settlements.val += 1
              try {
                let (step, demand) = content.val.unwrap()
                settle_terminal_content_for_test(
                  step, demand, compiled, definition, foreign_definition, authority,
                  "one.jsonl", 1, b"{\"outcome\":\"from-values\",\"source_name\":\"first\"}\n",
                )
                Ok(())
              } catch {
                issue => {
                  observed.val = Some(issue)
                  Err(Fenced)
                }
              }
            }),
          )
        }
        if progress.waiting ||
          progress.await_io ||
          progress.settlement is Some(_) {
          return Err(UnsupportedGraph)
        }
        Ok(ModelYield)
      })
    }),
  ).unwrap()
  let completed : Result[
    (LocalValuesExecution, Array[(Int32, Double)]),
    (LocalValuesExecutionFailure, Unit?),
  ] = drive_scheduled_local_tasks(scope, _ => Ok(()), () => 0.0, () => true)
  if observed.val is Some(issue) {
    raise issue
  }
  let (execution, _) = completed.unwrap()
  assert_eq(settlements.val, 1)
  assert_true(
    @strategy.source_inputs_dag_matches_original(
      @strategy.captured_dag_graph(execution.run),
      checked_graph,
    ),
  )
  assert_true(@strategy.captured_task_completed(execution.run, task))
  assert_true(execution.close())
  assert_eq(returns.val, 1)
  retire_installed_source_read(read).unwrap()
  retire_installed_managed_run(run).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}

///|
test "static Explain uses the checked Content component to select its original File input" {
  let (owner, _, _, input) = registration_parent_fixture(
    text=mixed_file_serialization_document,
    environment=Some(mixed_file_serialization_environment()),
    computation_limits=Some(
      (
        @publication_host.client_standard_program_preparation_limits(),
        @publication_host.client_standard_effect_computation_limits(),
      ),
    ),
  )
  finish_request_computation_preparation(owner, input)
  let original = owner.compiled_program.unwrap()
  let contracts = prepare_installed_sequence_contracts(
    source_query_original_registry,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let selected = Ref(0)
  let explained = request_prepared_static_view(
    owner,
    input,
    request_program_module_manifests(),
    StaticExplanation(InspectUnavailable, None),
    {
      limits: (65536, 8192, 64),
      max_work: 10000,
      model_content_policy_wire: None,
      infers: [],
      debug_entry_installed: false,
      sources: StaticInstalledSources({
        protocols: None,
        contracts,
        pure: (prepared, direct, routes, _) => {
          guard physical_equal(original, prepared) &&
            owner.program_compilation
            is Some(@publication_host.Tasks(compilation)) &&
            @publication_host.client_task_compilation_serialization(compilation)
            is Some(content) &&
            @publication_host.client_serialization_plan_direct_occurrences(
              content, original,
            )
            is Some(occurrences) &&
            physical_equal(occurrences, direct) &&
            routes is [@sourceviews.WholeInputRoute(source)] else {
            return Err(ForeignOriginal)
          }
          selected.val += 1
          prepare_installed_catalog_whole_source_capacity(
            prepared,
            source,
            contracts,
            "local",
            installed_row_input_policy(1, 128, 256, 4, 1),
          ).map(capacity => { queries: [], whole: [capacity], })
        },
        model: _ => None,
        effect: (_, _) => panic(),
      }),
    },
  )
  let wire = match explained {
    Ok(value) => value
    Err(issue) => fail(@debug.to_string(issue))
  }
  assert_eq(selected.val, 1)
  assert_true(wire.contains("\"acquisition_method\":\"whole\""), msg=wire)
  assert_false(wire.contains("\"run_ref\""))
  assert_true(owner.submitted_intent is None)
  assert_false(owner.program_body_attempted)
  abort_request_preparation_after_cleanup(owner).unwrap()
  assert_eq(@resources.ledger_usage(owner.ledger).live_reservations, 0)
}
