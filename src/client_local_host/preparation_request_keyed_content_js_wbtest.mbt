///|
// Actual checked Request, acquired Graph, Query/acquisition, prefix/provider and
// Content compiler/adoption. Resource and installation are explicit fixtures;
// no Account/Source IO/Store/ordinary Host acceptance follows from this case.
struct RequestKeyedConstructorFixture {
  parent : ClientRequestPreparation[Array[Int32]]
  input : Array[Int32]
  prepared : @publication_host.PreparedClientProgram
  original : (
    SplitKeyedContentLimitsFixture,
    String,
    @checked.CheckEnvironment,
    @row_source_host.RowDeclaration,
  )
  holder : @resources.PreparationBodyBorrow[
    @publication_host.PreparedClientProgram,
  ]
  keyed : @publication_host.ClientKeyedAcquisition
  request : @publication_host.ClientRequestIdentity
  contracts : ClientInstalledSequenceContracts
  manifests : @publication_host.ClientCompilationManifests
  compilation_limits : @publication_host.ClientPureCompilationLimits
  graph : @publication_host.ClientSerializationPlanGraph
  execution : @execution.SequenceExecutionLimits
  measurement : @execution.FixedInputGuardMeasureLimits
}

///|
fn request_keyed_constructor_fixture(
  current~ : () -> Bool = () => true,
) -> RequestKeyedConstructorFixture raise {
  let (parent, input, prepared, original) = request_content_compile_fixture(
    current~,
  )
  let holder = borrow_request_content_plan_input(parent, input).unwrap()
  let contracts = prepare_installed_sequence_contracts(
    source_query_original_registry,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let keyed = @publication_host.select_client_single_keyed_acquisition(prepared)
    .unwrap()
    .unwrap()
  let (task, step) = @publication_host.prepared_client_serialization_occurrences(
      prepared,
    )[0]
  let manifests = request_program_module_manifests()
  let compilation_limits = @publication_host.client_standard_pure_compilation_limits()
  let graph = prepare_request_acquired_serialization_graph(
    parent,
    input,
    task,
    step,
    3,
    4096,
    true,
    contracts,
    manifests~,
    compilation_limits~,
  )
  let request = @publication_host.prepare_source_free_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "request-keyed-constructor",
  ).unwrap()
  let (_, execution, measurement) = client_local_execution_limits(max_rows=3)
  {
    parent,
    input,
    prepared,
    original,
    holder,
    keyed,
    request,
    contracts,
    manifests,
    compilation_limits,
    graph,
    execution,
    measurement,
  }
}

///|
fn request_keyed_constructor(
  fixture : RequestKeyedConstructorFixture,
  protocol~ : String = original_row_query_contract_fixture,
  installed_captured_references~ : Bool = false,
) -> ClientInstalledManagedKeyedPreparation raise ClientRequestProgramPlanIssue {
  prepare_request_keyed_content_plan(
    fixture.parent,
    fixture.input,
    fixture.request,
    fixture.keyed,
    fixture.original.3,
    fixture.original.3,
    original_keyed_child_limits(),
    protocol,
    original_row_evidence_contract_fixture,
    [8192L, 8192L],
    [4096L, 4096L],
    4096,
    1000000,
    fixture.contracts,
    fixture.graph.task,
    fixture.graph.step,
    fixture.execution,
    fixture.measurement,
    None,
    installed_captured_references~,
  )
}

///|
test "keyed serialization bounds only the selected Source and row-preserving suffix" {
  let fixture = request_keyed_constructor_fixture()
  let foreign = request_keyed_constructor_fixture()
  let selected = request_keyed_constructor(
    fixture,
    installed_captured_references=true,
  )
  let direct = selected.direct.acquisition.unwrap()
  let limits = client_terminal_serialization_workspace_limits(
    fixture.graph,
    input_rows=fixture.graph.max_rows,
  ).unwrap()
  let quoted = installed_managed_keyed_content_output_demand(selected).unwrap()
  let conservative = client_serialization_workspace_capacity(limits).unwrap()
  assert_true(
    @execution.execution_capacity_execution_bytes(quoted.capacity) <
    @execution.execution_capacity_execution_bytes(conservative),
  )
  assert_eq(quoted.limits.generation_bytes, fixture.graph.max_bytes)
  assert_eq(
    quoted.limits.export_limits.payload_wire.max_bytes,
    limits.export_limits.payload_wire.max_bytes,
  )
  assert_eq(quoted.result_limits.unwrap().max_rows, 1)
  let admitted = client_local_preparation_initial_limits(
    client_local_resource_policy(),
  ).unwrap()
  assert_true(installed_effect_limits_fit(selected.limits, admitted))
  assert_true(
    client_keyed_serialization_output_demand(
      fixture.graph,
      foreign.keyed,
      selected.direct,
      limits,
      @publication_host.client_captured_content_reference_node_limit(),
    )
    is None,
  )
  let rows = @row_source_host.row_acquisition_max_rows(direct)
  assert_true(rows > 0)
  assert_eq(
    @publication_host.client_keyed_serialization_row_bounds(
      fixture.graph,
      fixture.keyed,
      rows,
      10000,
    ),
    Some((rows, Int32::min(fixture.graph.max_rows, rows))),
  )
  assert_eq(
    @publication_host.client_keyed_serialization_row_bounds(
      fixture.graph,
      fixture.keyed,
      0,
      10000,
    ),
    Some((0, 0)),
  )
  assert_eq(
    @publication_host.client_keyed_serialization_row_bounds(
      fixture.graph,
      foreign.keyed,
      rows,
      10000,
    ),
    None,
  )
  assert_eq(
    @publication_host.client_keyed_serialization_row_bounds(
      fixture.graph,
      fixture.keyed,
      rows,
      1,
    ),
    None,
  )
  for original in [fixture, foreign] {
    assert_false(
      @resources.return_preparation_body_borrow(original.holder).unwrap(),
    )
    abort_request_preparation_after_cleanup(original.parent).unwrap()
    assert_eq(
      @resources.ledger_usage(original.parent.ledger).live_reservations,
      0,
    )
  }
}

///|
fn assert_terminal_lookup_file_capture_plan(whole : Bool) -> Unit raise {
  let fixture = request_keyed_constructor_fixture()
  let {
    parent,
    input,
    prepared,
    holder,
    request,
    contracts,
    graph,
    manifests,
    compilation_limits,
    ..
  } = fixture
  assert_true(
    @publication_host.client_serialization_plan_direct_occurrences(
      graph, prepared,
    )
    is None,
  )
  let compilation = prepare_request_serialization_compilation(
    parent,
    input,
    graph,
    contracts,
    manifests~,
    compilation_limits~,
  )
  let compiled = @publication_host.issue_client_task_compiled_run(
    prepared,
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = @publication_host.issue_client_compiled_run_definition(
    compiled, "request-keyed-constructor", "same-original", "2026-10-31T00:00:00.000Z",
    "2099-01-01T00:00:00.000Z",
  ).unwrap()
  let terminal = prepare_request_terminal_content_provider(
    parent,
    input,
    prepared,
    (request, compiled, definition),
    contracts,
    {
      physical: {
        cancel: () => false,
        stopped: () => false,
        cleanup: () => abort("the original selection cannot open a provider"),
      },
      retain: (_, _) => abort("the original selection cannot publish Content"),
    },
  )
  assert_true(
    reserve_request_file_source_inputs(parent, [77], request)
    is Err(NativeFileSourceSelection(Preparation(WrongPhase))),
  )
  guard reserve_request_file_source_inputs(parent, input, request).unwrap()
    is (selection, [@sourceviews.QueryRoute(query)]) else {
    fail("the original Lookup must retain its checked listing route")
  }
  let direct = selection.direct
  assert_eq(
    @publication_host.client_direct_acquisition_occurrence_at(direct, 0),
    @publication_host.client_keyed_direct_acquisition_coordinates(fixture.keyed),
  )
  assert_true(
    @publication_host.client_task_compilation_serialization(compilation)
    is Some(original) &&
    physical_equal(original, graph),
  )
  assert_true(selection.serialization is None)
  let (values, fragment, ordered) = installed_sequence_bodies(contracts)
  let sources = if whole {
    guard select_request_source_input_at(
        prepared,
        direct,
        0,
        CompleteInput,
        None,
        _ => (),
      )
      is @sourceviews.WholeInputRoute(source) else {
      fail("the checked Lookup left must admit its original complete input")
    }
    let capacity = prepare_installed_whole_source_capacity(
      prepared,
      source,
      fixture.original.3,
      contracts,
      installed_row_input_policy(3, 8192, 8192, 16, 3),
      None,
      selection=Some(selection),
      input_only=true,
    ).unwrap()
    assert_true(capacity.serialization is None)
    { queries: [], whole: [capacity], }
  } else {
    let requirement = prepare_selected_local_query_occurrence_requirement(
      prepared,
      direct,
      0,
      query,
      contracts,
      values,
      fragment,
      ordered,
      None,
    ).unwrap()
    let acquisition = @row_source_host.prepare_row_acquisition(
      fixture.original.3,
      requirement,
      original_row_query_contract_fixture,
      original_row_evidence_contract_fixture,
      read_limits=None,
    ).unwrap()
    let capacity = installed_row_capture_capacity(acquisition).unwrap()
    { queries: [capacity], whole: [], }
  }
  prepare_request_installed_capture_inventory(
    parent,
    input,
    prepared,
    request,
    contracts,
    values,
    fragment,
    ordered,
    selection,
    () => Ok((sources, [8192L], [8192L])),
    manifests~,
    retained_output=false,
    provider_factory=_ => [],
    original_run=Some((request, compiled, definition)),
    terminal_content=Some(terminal),
  )
  let plan = parent.program_captured.unwrap()
  assert_true(physical_equal(plan.direct_occurrences.unwrap(), direct))
  assert_true(physical_equal(plan.serialization.unwrap(), graph))
  assert_false(@resources.return_preparation_body_borrow(holder).unwrap())
  let managed = begin_request_capture_managed_run(parent, request).unwrap()
  retire_installed_managed_run(managed).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}

///|
test "a terminal Lookup serializer retains its original Query acquisition through capture planning" {
  assert_terminal_lookup_file_capture_plan(false)
}

///|
test "a terminal Lookup serializer retains its original Whole acquisition through capture planning" {
  assert_terminal_lookup_file_capture_plan(true)
}

///|
test "a terminal Lookup serializer refuses another Program before selecting its capture inventory" {
  let fixture = request_keyed_constructor_fixture()
  let foreign = request_keyed_constructor_fixture()
  assert_true(
    select_installed_capture_sources(fixture.prepared, Some(foreign.graph), () => {
      abort("foreign Content cannot select Sources")
    })
    is Err(ForeignOriginal),
  )
  for selected in [fixture, foreign] {
    assert_false(
      @resources.return_preparation_body_borrow(selected.holder).unwrap(),
    )
    abort_request_preparation_after_cleanup(selected.parent).unwrap()
    assert_eq(
      @resources.ledger_usage(selected.parent.ledger).live_reservations,
      0,
    )
  }
}

///|
test "keyed Content constructs one Query and retains its actual prefix on the same Request before compiler and adoption" {
  let calls = Ref(0)
  let fixture = request_keyed_constructor_fixture(current=() => {
    calls.val += 1
    true
  })
  let parent = fixture.parent
  let capacity = parent.program_capacity.unwrap()
  let before = @resources.preparation_capacity_working_extents(
    capacity,
    fixture.input,
  ).unwrap()
  let selected = request_keyed_constructor(fixture)
  let after = @resources.preparation_capacity_working_extents(
    capacity,
    fixture.input,
  ).unwrap()
  assert_true(after.0 > before.0 && after.1 > before.1)
  assert_true(
    parent.program_content is KeyedContent(original, None) &&
    physical_equal(original, selected),
  )
  assert_true(
    parent.program_content_request is Some(original) &&
    physical_equal(original, fixture.request),
  )
  let prefix = selected.prefix.unwrap()
  assert_true(@execution.generated_sequence_step_count(prefix.sequence) > 0)
  let selected_capacity = @local.managed_provider_capacity(
    prefix.provider,
    prefix.sequence,
  ).unwrap()
  assert_eq(
    @execution.execution_capacity_retained_bytes(selected_capacity),
    @execution.execution_capacity_retained_bytes(prefix.capacity),
  )
  assert_eq(
    @execution.execution_capacity_execution_bytes(selected_capacity),
    @execution.execution_capacity_execution_bytes(prefix.capacity),
  )
  assert_true(
    (Ok(request_keyed_constructor(fixture)) catch { issue => Err(issue) })
    is Err(Preparation(ForeignOriginal)),
  )
  let compilation = prepare_request_serialization_compilation(
    parent,
    fixture.input,
    fixture.graph,
    selected.installed_contracts,
    manifests=fixture.manifests,
    compilation_limits=fixture.compilation_limits,
  )
  assert_true(
    @publication_host.client_task_compilation_serialization(compilation)
    is Some(original) &&
    physical_equal(original, fixture.graph),
  )
  assert_true(
    parent.program_content is KeyedContent(original, None) &&
    physical_equal(original, selected),
  )
  complete_request_content_preparation(
    parent,
    fixture.input,
    fixture.request,
    selected,
  ).unwrap()
  let run = begin_request_content_managed_run(parent, fixture.request).unwrap()
  assert_true(
    run.content is KeyedContent(original, _) &&
    physical_equal(original, selected),
  )
  assert_true(physical_equal(selected.prefix.unwrap(), prefix))
  // The installed reader with its originalReader asks this exact closed
  // variant getter before the original acquisition handoff below. It is DATA,
  // not another current callback, query, grant or capacity constructor.
  let before_kind = calls.val
  assert_eq(
    installed_managed_source_input_kind(run, fixture.prepared, fixture.request).unwrap(),
    "query",
  )
  assert_eq(calls.val, before_kind)
  let foreign_request = @publication_host.prepare_source_free_client_request_identity(
    fixture.prepared,
    "sha256:" + "a".repeat(64),
    "foreign-reader-request",
  ).unwrap()
  assert_true(
    installed_managed_source_input_kind(run, fixture.prepared, foreign_request)
    is Err(ForeignOriginal),
  )
  // The already-existing managed Source getter returns these exact selected
  // originals. No new getter, query/capacity reconstruction or grant is needed.
  let (read, requirement, acquisition, direct) = begin_installed_managed_capture_source_read(
    run,
    fixture.prepared,
    fixture.request,
    fixture.original.3,
    selected.direct_stage,
  ).unwrap()
  assert_true(physical_equal(direct, selected.direct))
  assert_true(physical_equal(requirement, selected.direct.requirement))
  assert_true(
    selected.direct.acquisition is Some(original) &&
    physical_equal(original, acquisition),
  )
  let ledger = prepare_installed_managed_run_ledger(
    run,
    fixture.prepared,
    fixture.request,
    [direct],
    [8192L],
    [4096L],
    fixture.contracts,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  assert_true(physical_equal(ledger, parent.ledger))
  retire_installed_source_read(read).unwrap()
  assert_false(
    @resources.return_preparation_body_borrow(fixture.holder).unwrap(),
  )
  retire_installed_managed_run(run).unwrap()
  assert_true(
    installed_managed_source_input_kind(run, fixture.prepared, fixture.request)
    is Err(ForeignOriginal),
  )
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}

///|
test "keyed Content current refusal precedes original Query and prefix construction and preserves the same abort owner" {
  let armed = Ref(false)
  let calls = Ref(0)
  let fixture = request_keyed_constructor_fixture(current=() => {
    if armed.val {
      calls.val += 1
      false
    } else {
      true
    }
  })
  let before = request_preparation_accounting(fixture.parent)
  armed.val = true
  assert_true(
    (Ok(request_keyed_constructor(fixture)) catch { issue => Err(issue) })
    is Err(Preparation(Capacity(_))),
  )
  armed.val = false
  assert_true(calls.val > 0)
  assert_eq(request_preparation_accounting(fixture.parent), before)
  assert_true(
    fixture.parent.phase == ProgramBodyFailed &&
    fixture.parent.program_content is NoContent &&
    fixture.parent.program_compilation is None,
  )
  assert_false(
    @resources.return_preparation_body_borrow(fixture.holder).unwrap(),
  )
  abort_request_preparation_after_cleanup(fixture.parent).unwrap()
  assert_eq(@resources.ledger_usage(fixture.parent.ledger).live_reservations, 0)
}

///|
test "keyed Content protocol failure keeps its grown constructor debit and never selects a replacement prefix" {
  let fixture = request_keyed_constructor_fixture()
  let before = request_preparation_accounting(fixture.parent)
  assert_true(
    (Ok(request_keyed_constructor(fixture, protocol="{}")) catch {
      issue => Err(issue)
    })
    is Err(ContentSource(_)),
  )
  let after = request_preparation_accounting(fixture.parent)
  assert_true(after.4 > before.4 && after.5 > before.5)
  assert_true(
    fixture.parent.phase == ProgramBodyFailed &&
    fixture.parent.program_content is NoContent,
  )
  assert_true(
    (Ok(request_keyed_constructor(fixture)) catch { issue => Err(issue) })
    is Err(Preparation(ForeignOriginal)),
  )
  assert_false(
    @resources.return_preparation_body_borrow(fixture.holder).unwrap(),
  )
  abort_request_preparation_after_cleanup(fixture.parent).unwrap()
  assert_eq(@resources.ledger_usage(fixture.parent.ledger).live_reservations, 0)
}
