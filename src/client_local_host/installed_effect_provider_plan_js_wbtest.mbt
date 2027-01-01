///|
test "static Effect Explanation borrows the original provider Query without starting it" {
  let request = Ref(None)
  let original = effect_operation_source_plan_fixture(
    prepare_original=Some((text, environment) => {
      try {
        let (parent, child, _, input) = registration_parent_fixture(
          text~,
          environment=Some(environment),
          effect_limits=Some(
            @publication_host.client_standard_effect_computation_limits(),
          ),
        )
        finish_effect_program_check_preparation(child) |> ignore
        let prepared = compile_effect_program_check_preparation(
          child,
          EffectProgram(Unsubmitted),
        )
        assert_true(
          physical_equal(
            continue_request_effect_preparation(parent, input).unwrap(),
            prepared,
          ),
        )
        request.val = Some((parent, input))
        prepared
      } catch {
        issue => abort(@debug.to_string(issue))
      }
    }),
  )
  let (parent, input) = request.val.unwrap()
  let source = prepare_installed_effect_row_source_input(
    original.declarations[0],
    NoRowCapacity,
  ).unwrap()
  let selections = Ref(0)
  let wire = request_prepared_static_view(
    parent,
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
        protocols: Some(
          (
            original_row_query_contract_fixture, original_row_evidence_contract_fixture,
          ),
        ),
        contracts: request_program_module_contracts(),
        pure: (_, _, _, _) => panic(),
        model: _ => None,
        effect: (prepared, direct) => {
          selections.val += 1
          guard physical_equal(prepared, original.prepared) &&
            @publication_host.client_direct_acquisition_binding_at(direct, 0)
            is Some(@publication_host.CaptureTask(0)) else {
            return Err(ForeignOriginal)
          }
          Ok(([source], [0L]))
        },
      }),
    },
  )
  let wire = match wire {
    Ok(value) => value
    Err(issue) => fail(@debug.to_string(issue))
  }
  assert_eq(selections.val, 1)
  assert_true(wire.contains("\"acquisition_method\":\"query\""), msg=wire)
  assert_true(
    wire.contains("\"not_delegated_reason\":\"implementation_unavailable\""),
    msg=wire,
  )
  assert_true(wire.contains("\"provider_io\":0"), msg=wire)
  assert_true(parent.phase == EffectCompiled)
  assert_true(parent.effect_plan is None && parent.submitted_intent is None)
  abort_request_preparation_after_cleanup(parent).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}

///|
test "base Source handoff retains the same Plan acquisition and checked input selection" {
  let plan = effect_operation_source_plan_fixture()
  let direct = plan.direct_occurrences.unwrap()
  assert_eq(
    @publication_host.client_direct_acquisition_occurrence_at(direct, 0),
    Some((0, 0, 0)),
  )
  assert_eq(
    @publication_host.client_direct_acquisition_binding_at(direct, 0),
    Some(CaptureTask(0)),
  )
  let subject = @publication_host.client_direct_acquisition_occurrence_subject(
    direct, 0,
  ).unwrap()
  let (_, requirement, _, _) = prepared_installed_effect_managed_source(plan, 0).unwrap()
  assert_eq(
    @planning.selected_source_evidence_facts(subject.source).unwrap().source_ref,
    @planning.query_requirement_source(requirement).0,
  )
  let (input, initial, _, parent) = effect_parent_test_preparation(
    plan,
    prepared_installed_effect_managed_requirements(plan),
  )
  let owner = begin_preparation_owned_installed_effect_managed_run(
    initial,
    input,
    parent,
    plan.prepared,
    plan.request,
    plan,
  ).unwrap()
  let (read, requirement, acquisition, capacity) = begin_installed_effect_managed_source_read(
    owner,
    plan.declarations[0],
    0,
  ).unwrap()
  assert_true(physical_equal(capacity, plan.captures[0]))
  assert_true(capacity.provider is None)
  assert_true(
    capacity.acquisition is Some(original) &&
    physical_equal(original, acquisition),
  )
  assert_true(
    read.requirement is Some(original) && physical_equal(original, requirement),
  )
  let identity = @planning.query_requirement_source(requirement)
  let selected = installed_http_source_read_selection(
    OriginalQueryRead(read, requirement, acquisition, capacity),
    identity.0,
    "fixture-invocation",
  )
  assert_eq(selected.source_identity(), Some(identity))
  let sequence = @planning.query_material_owner(
    @planning.query_requirement_material(requirement),
  )
  let generated = @query.query_generated_sequence(sequence)
  guard selected.leading_row_filter() is Some(filter) &&
    @execution.generated_sequence_step_at(generated, 0)
    is Some(@lower.RowStep(kernel)) &&
    @lower.kernel_body(kernel) is @lower.Filter(expression) &&
    physical_equal(filter.expression, expression) else {
    fail("expected the original leading Filter expression")
  }
  let mismatched = installed_http_source_read_selection(
    SourceOccurrenceMismatch,
    identity.0,
    "fixture-invocation",
  )
  assert_true(mismatched.leading_row_filter() is None)
  assert_true(mismatched.source_identity() is None)
  assert_true(
    begin_installed_effect_managed_source_read(owner, plan.declarations[0], 0)
    is Err(AlreadyBound),
  )
  retire_installed_source_read(read).unwrap()
  retire_installed_managed_run(owner).unwrap()
}

///|
test "provider Source reader borrows only its same original planned Ledger and capture" {
  let provider = @execution.execution_capacity(1111L, 2222L).unwrap()
  let plan = effect_operation_source_plan_fixture(provider=Some(provider))
  let (input, initial, _, capacity) = effect_parent_test_preparation(
    plan,
    prepared_installed_effect_managed_requirements(plan),
  )
  let owner = begin_preparation_owned_installed_effect_managed_run(
    initial,
    input,
    capacity,
    plan.prepared,
    plan.request,
    plan,
  ).unwrap()
  let (declaration, requirement, acquisition, capacity) = prepared_installed_effect_managed_source(
    plan, 0,
  ).unwrap()
  let read = begin_installed_managed_run_source_read(owner, 0).unwrap()
  attach_installed_source_read_acquisition(
    read, declaration, requirement, acquisition, 0, 0,
  ).unwrap()
  let ledger = prepare_installed_effect_managed_run_ledger(
    owner,
    plan.prepared,
    plan.request,
    [capacity],
    plan.transport_bytes,
    plan.transport_execution_bytes,
    plan.installed_contracts,
    plan.values_body,
    plan.fragment_body,
    plan.ordered_body,
  ).unwrap()
  assert_true(
    physical_equal(ledger, require_installed_managed_run(owner).unwrap()),
  )
  let copied = installed_provider_row_capture_capacity(
    acquisition,
    Some(provider),
  ).unwrap()
  assert_false(physical_equal(copied, capacity))
  assert_true(
    prepare_installed_effect_managed_run_ledger(
      owner,
      plan.prepared,
      plan.request,
      [copied],
      plan.transport_bytes,
      plan.transport_execution_bytes,
      plan.installed_contracts,
      plan.values_body,
      plan.fragment_body,
      plan.ordered_body,
    )
    is Err(ForeignOriginal),
  )
  assert_eq(@resources.ledger_usage(ledger).attempts, 0)
  retire_installed_source_read(read).unwrap()
  retire_installed_managed_run(owner).unwrap()
  assert_eq(@resources.ledger_usage(ledger).reserved_retention_bytes, 0L)
}

///|
test "provider Source reader refuses a one-byte-short reservation before any physical Start" {
  let provider = @execution.execution_capacity(1111L, 2222L).unwrap()
  let plan = effect_operation_source_plan_fixture(provider=Some(provider))
  for retention in [true, false] {
    let (input, initial, ledger, capacity) = effect_parent_test_preparation(
      plan,
      prepared_installed_effect_managed_requirements(plan),
    )
    let owner = begin_preparation_owned_installed_effect_managed_run(
      initial,
      input,
      capacity,
      plan.prepared,
      plan.request,
      plan,
    ).unwrap()
    let (read, _, acquisition, selected) = begin_installed_effect_managed_source_read(
      owner,
      plan.declarations[0],
      0,
    ).unwrap()
    assert_true(physical_equal(selected, plan.captures[0]))
    // The original acquisition owns its base reader. Its selected provider
    // adds the independently authored1111R/2222E before constructing a RowRun.
    let retained = @row_source_host.row_acquisition_retained_capacity(
        acquisition,
      ) +
      1111L
    let executing = @row_source_host.row_acquisition_execution_capacity(
        acquisition,
      ) +
      2222L
    let limits = @resources.ledger_limits(ledger)
    let usage = @resources.ledger_usage(ledger)
    let blocker = @resources.reserve_capacity(
      ledger,
      if retention {
        limits.retained_bytes -
        usage.held_bytes -
        usage.reserved_retention_bytes -
        retained +
        1L
      } else {
        0L
      },
      if retention {
        0L
      } else {
        limits.execution_bytes - usage.reserved_execution_bytes - executing + 1L
      },
    ).unwrap()
    let before = @resources.ledger_usage(ledger)
    let starts = Ref(0)
    let result = start_installed_source_read_provider_rows(
      read,
      acquisition,
      Some(provider),
      "provider-source-one-short",
      _ => {
        starts.val += 1
        true
      },
      plan.transport_bytes[0],
      0L,
    )
    if retention {
      assert_true(result is Err(Acquisition(Physical(RetentionLimit))))
    } else {
      assert_true(result is Err(Acquisition(Physical(ExecutionLimit))))
    }
    assert_eq(starts.val, 0)
    assert_true(read.run is None)
    assert_eq(@resources.ledger_usage(ledger), before)
    retire_installed_source_read(read).unwrap()
    assert_true(retire_installed_managed_run(owner) is Err(CleanupPending))
    @resources.settle_capacity(ledger, blocker).unwrap()
    retire_installed_managed_run(owner).unwrap()
    assert_eq(@resources.ledger_usage(ledger).attempts, usage.attempts)
    assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  }
}

///|
test "provider Source handoff attaches the same original planned read once before a caller can substitute it" {
  let provider = @execution.execution_capacity(1111L, 2222L).unwrap()
  let plan = effect_operation_source_plan_fixture(provider=Some(provider))
  let (input, initial, _, capacity) = effect_parent_test_preparation(
    plan,
    prepared_installed_effect_managed_requirements(plan),
  )
  let owner = begin_preparation_owned_installed_effect_managed_run(
    initial,
    input,
    capacity,
    plan.prepared,
    plan.request,
    plan,
  ).unwrap()
  let foreign = effect_operation_source_plan_fixture(provider=Some(provider))
  let (stage, input, task) = installed_effect_managed_source_occurrence(
    owner,
    plan.prepared,
    plan.request,
    0,
  ).unwrap()
  assert_true(
    begin_installed_effect_original_source_read(
      owner,
      plan.prepared,
      plan.request,
      foreign.declarations[0],
      0,
      (stage, input, task),
    )
    is Err(ForeignOriginal),
  )
  assert_true(
    begin_installed_effect_original_source_read(
      owner,
      plan.prepared,
      plan.request,
      plan.declarations[0],
      0,
      (stage, input, task + 1),
    )
    is Ok(SourceOccurrenceMismatch),
  )
  assert_true(owner.reads[0] is None)
  guard begin_installed_effect_original_source_read(
      owner,
      plan.prepared,
      plan.request,
      plan.declarations[0],
      0,
      (stage, input, task),
    )
    is Ok(OriginalQueryRead(read, requirement, acquisition, capacity)) else {
    fail("expected the original Effect Source Query read")
  }
  assert_true(physical_equal(read, owner.reads[0].unwrap()))
  assert_true(
    read.requirement is Some(original) && physical_equal(original, requirement),
  )
  assert_true(
    read.acquisition is Some(original) && physical_equal(original, acquisition),
  )
  assert_true(physical_equal(capacity, plan.captures[0]))
  assert_true(
    begin_installed_effect_managed_source_read(owner, plan.declarations[0], 0)
    is Err(AlreadyBound),
  )
  assert_true(
    physical_equal(
      prepare_installed_effect_managed_run_ledger(
        owner,
        plan.prepared,
        plan.request,
        [capacity],
        plan.transport_bytes,
        plan.transport_execution_bytes,
        plan.installed_contracts,
        plan.values_body,
        plan.fragment_body,
        plan.ordered_body,
      ).unwrap(),
      require_installed_managed_run(owner).unwrap(),
    ),
  )
  retire_installed_source_read(read).unwrap()
  retire_installed_managed_run(owner).unwrap()
  assert_true(
    begin_installed_effect_managed_source_read(owner, plan.declarations[0], 0)
    is Err(Unsupported),
  )
}

///|
fn effect_native_source_plan_fixture(
  base : ClientInstalledEffectManagedPlan,
  inputs~ : Array[ClientInstalledEffectSourceInput]? = None,
) -> Result[ClientInstalledEffectManagedPlan, ClientInstalledManagedRunIssue] {
  let loader = publication_test_loader(publication_test_url())
  let native = prepare_installed_effect_registered_query_source_input(
    registered_query_source_fixture(
      @planning.query_requirement_source(base.captures[0].requirement).0,
      capture_parent_contract(loader, "actql-query-acquisition.json"),
      capture_parent_contract(loader, "actql-query-process-evidence.json"),
    ),
  ).unwrap()
  prepare_installed_effect_managed_source_plan(
    base.prepared,
    base.request,
    inputs.unwrap_or([native]),
    original_row_query_contract_fixture,
    original_row_evidence_contract_fixture,
    base.transport_bytes,
    base.transport_execution_bytes,
    base.installed_contracts,
    base.values_body,
    base.fragment_body,
    base.ordered_body,
    base.operations,
    provider_factory=_ => [],
  )
}

///|
test "Managed row Effect Query requires the original acquisition and evidence contracts" {
  let base = effect_operation_source_plan_fixture()
  let declaration = base.declarations[0]
  let requirement = base.captures[0].requirement
  assert_true(
    @row_source_host.prepare_row_acquisition(
      declaration,
      requirement,
      "",
      "",
      read_limits=None,
    )
    is Err(InvalidContracts),
  )
  let input = prepare_installed_effect_row_source_input(
    declaration,
    NoRowCapacity,
  ).unwrap()
  let prepare = (query, evidence) => {
    prepare_installed_effect_managed_source_plan(
      base.prepared,
      base.request,
      [input],
      query,
      evidence,
      base.transport_bytes,
      base.transport_execution_bytes,
      base.installed_contracts,
      base.values_body,
      base.fragment_body,
      base.ordered_body,
      base.operations,
      provider_factory=_ => [],
    )
  }
  assert_true(prepare("", "") is Err(Unsupported))
  let plan = prepare(
    original_row_query_contract_fixture, original_row_evidence_contract_fixture,
  ).unwrap()
  let (source, _, acquisition, _) = prepared_installed_effect_managed_source(
    plan, 0,
  ).unwrap()
  assert_true(physical_equal(source, declaration))
  assert_true(physical_equal(acquisition, plan.acquisitions[0]))
  assert_true(plan.whole_sources[0] is None)
}

///|
test "Effect native capture retains same Plan requirement capacity and Ledger without a Row read" {
  let base = effect_operation_source_plan_fixture()
  let plan = effect_native_source_plan_fixture(base).unwrap()
  assert_eq(plan.captures.length(), 1)
  assert_eq(plan.declarations.length(), 0)
  assert_eq(plan.acquisitions.length(), 0)
  assert_true(
    prepared_installed_effect_managed_source(plan, 0) is Err(Unsupported),
  )
  let mut currents = 0
  let (input, initial, _, parent) = effect_parent_test_preparation(
    plan,
    prepared_installed_effect_managed_requirements(plan),
    current=() => currents += 1,
  )
  let owner = begin_preparation_owned_installed_effect_managed_run(
    initial,
    input,
    parent,
    plan.prepared,
    plan.request,
    plan,
  ).unwrap()
  let before = currents
  let (requirement, capacity) = installed_effect_managed_registered_query_capture(
    owner,
    plan.prepared,
    plan.request,
    0,
  ).unwrap()
  assert_eq(currents - before, 1)
  assert_true(physical_equal(capacity, plan.captures[0]))
  assert_true(physical_equal(requirement, capacity.requirement))
  assert_true(
    @publication_host.client_query_requirement_matches_effect_program(
      plan.prepared,
      0,
      0,
      requirement,
    ),
  )
  assert_true(owner.reads[0] is None)
  let ledger = prepare_installed_effect_managed_run_ledger(
    owner,
    plan.prepared,
    plan.request,
    [capacity],
    plan.transport_bytes,
    plan.transport_execution_bytes,
    plan.installed_contracts,
    plan.values_body,
    plan.fragment_body,
    plan.ordered_body,
  ).unwrap()
  assert_true(
    physical_equal(ledger, require_installed_managed_run(owner).unwrap()),
  )
  let copied = { ..capacity, }
  assert_false(physical_equal(copied, capacity))
  assert_true(
    prepare_installed_effect_managed_run_ledger(
      owner,
      plan.prepared,
      plan.request,
      [copied],
      plan.transport_bytes,
      plan.transport_execution_bytes,
      plan.installed_contracts,
      plan.values_body,
      plan.fragment_body,
      plan.ordered_body,
    )
    is Err(ForeignOriginal),
  )
  let foreign = effect_operation_source_plan_fixture()
  assert_true(
    installed_effect_managed_registered_query_capture(
      owner,
      foreign.prepared,
      plan.request,
      0,
    )
    is Err(ForeignOriginal),
  )
  assert_true(
    installed_effect_managed_registered_query_capture(
      owner,
      plan.prepared,
      plan.request,
      1,
    )
    is Err(ForeignOriginal),
  )
  assert_eq(@resources.ledger_usage(ledger).attempts, 0)
  retire_installed_managed_run(owner).unwrap()
  assert_true(
    installed_effect_managed_registered_query_capture(
      owner,
      plan.prepared,
      plan.request,
      0,
    )
    is Err(_),
  )
}

///|
test "Effect plan retains the registered physical Query selection" {
  let base = effect_operation_source_plan_fixture()
  let foreign = effect_native_source_plan_fixture(base).unwrap().captures[0]
  let source_ref = @planning.query_requirement_source(foreign.requirement).0
  let rows = { source_ref, max_rows: capture_parent_receive_limits().max_rows, }
  let mut issued = None
  let exact = prepare_installed_effect_registered_query_source_input({
    rows,
    capture: requirement => {
      let capacity = installed_selected_query_capture_capacity(
        requirement,
        foreign.retained_bytes,
        foreign.execution_bytes,
        SelectedQueryWithoutPlacement,
      )
      issued = capacity
      capacity
    },
  }).unwrap()
  let plan = effect_native_source_plan_fixture(base, inputs=Some([exact])).unwrap()
  assert_true(
    issued is Some(original) && physical_equal(original, plan.captures[0]),
  )
  assert_true(
    installed_selected_query_matches(
      plan.captures[0],
      plan.captures[0].requirement,
    ),
  )
  let another_requirement = prepare_installed_effect_registered_query_source_input({
      rows,
      capture: _ => Some(foreign),
    },
  ).unwrap()
  assert_true(
    effect_native_source_plan_fixture(base, inputs=Some([another_requirement]))
    is Err(Unsupported),
  )
}

///|
test "Effect Source alternatives preserve original Row slot and reject absent or foreign native inputs" {
  let base = effect_operation_source_plan_fixture()
  let row = prepare_installed_effect_row_source_input(
    base.declarations[0],
    NoRowCapacity,
  ).unwrap()
  let plan = effect_native_source_plan_fixture(base, inputs=Some([row])).unwrap()
  let (declaration, requirement, acquisition, capacity) = prepared_installed_effect_managed_source(
    plan, 0,
  ).unwrap()
  assert_true(physical_equal(declaration, base.declarations[0]))
  assert_true(physical_equal(requirement, capacity.requirement))
  assert_true(physical_equal(acquisition, plan.acquisitions[0]))
  assert_true(capacity.original_input)
  assert_true(
    effect_native_source_plan_fixture(base, inputs=Some([]))
    is Err(ForeignOriginal),
  )
  let foreign = prepare_installed_effect_registered_query_source_input(
    registered_query_source_fixture("connector://foreign/records", "{}", "{}"),
  ).unwrap()
  assert_true(
    effect_native_source_plan_fixture(base, inputs=Some([foreign]))
    is Err(ForeignOriginal),
  )
  let (input, initial, _, parent) = effect_parent_test_preparation(
    plan,
    prepared_installed_effect_managed_requirements(plan),
  )
  let owner = begin_preparation_owned_installed_effect_managed_run(
    initial,
    input,
    parent,
    plan.prepared,
    plan.request,
    plan,
  ).unwrap()
  assert_true(
    installed_effect_managed_registered_query_capture(
      owner,
      plan.prepared,
      plan.request,
      0,
    )
    is Err(ForeignOriginal),
  )
  let (read, _, original, selected) = begin_installed_effect_managed_source_read(
    owner, declaration, 0,
  ).unwrap()
  assert_true(physical_equal(original, acquisition))
  assert_true(physical_equal(selected, capacity))
  retire_installed_source_read(read).unwrap()
  retire_installed_managed_run(owner).unwrap()
}

///|
test "Effect mixed native and Row captures preserve checked occurrence order and original read slots" {
  let base = effect_operation_source_plan_fixture(additional_source=true)
  let loader = publication_test_loader(publication_test_url())
  let native = prepare_installed_effect_registered_query_source_input(
    registered_query_source_fixture(
      @planning.query_requirement_source(base.captures[0].requirement).0,
      capture_parent_contract(loader, "actql-query-acquisition.json"),
      capture_parent_contract(loader, "actql-query-process-evidence.json"),
    ),
  ).unwrap()
  let row = prepare_installed_effect_row_source_input(
    base.declarations[0],
    NoRowCapacity,
  ).unwrap()
  for native_first in [true, false] {
    let inputs = if native_first { [native, row] } else { [row, native] }
    let plan = effect_native_source_plan_fixture(base, inputs=Some(inputs)).unwrap()
    assert_eq(plan.captures.length(), 2)
    assert_eq(plan.declarations.length(), 1)
    let native_index = if native_first { 0 } else { 1 }
    let row_index = 1 - native_index
    let (declaration, requirement, acquisition, capacity) = prepared_installed_effect_managed_source(
      plan, row_index,
    ).unwrap()
    assert_true(physical_equal(declaration, base.declarations[0]))
    assert_true(physical_equal(acquisition, plan.acquisitions[0]))
    assert_true(physical_equal(requirement, capacity.requirement))
    assert_true(
      prepared_installed_effect_managed_source(plan, native_index)
      is Err(Unsupported),
    )
    let (input, initial, _, parent) = effect_parent_test_preparation(
      plan,
      prepared_installed_effect_managed_requirements(plan),
    )
    let owner = begin_preparation_owned_installed_effect_managed_run(
      initial,
      input,
      parent,
      plan.prepared,
      plan.request,
      plan,
    ).unwrap()
    let (read, _, original, selected) = begin_installed_effect_managed_source_read(
      owner, declaration, row_index,
    ).unwrap()
    assert_true(physical_equal(original, acquisition))
    assert_true(physical_equal(selected, capacity))
    let (_, native_capacity) = installed_effect_managed_registered_query_capture(
      owner,
      plan.prepared,
      plan.request,
      native_index,
    ).unwrap()
    assert_true(physical_equal(native_capacity, plan.captures[native_index]))
    assert_true(owner.reads[native_index] is None)
    let ledger = prepare_installed_effect_managed_run_ledger(
      owner,
      plan.prepared,
      plan.request,
      plan.captures,
      plan.transport_bytes,
      plan.transport_execution_bytes,
      plan.installed_contracts,
      plan.values_body,
      plan.fragment_body,
      plan.ordered_body,
    ).unwrap()
    assert_true(
      physical_equal(ledger, require_installed_managed_run(owner).unwrap()),
    )
    retire_installed_source_read(read).unwrap()
    retire_installed_managed_run(owner).unwrap()
  }
}

///|
test "Effect native original capture reservation refuses exhaustion and current retirement without physical work" {
  let base = effect_operation_source_plan_fixture()
  let plan = effect_native_source_plan_fixture(base).unwrap()
  let (input, initial, ledger, parent) = effect_parent_test_preparation(
    plan,
    prepared_installed_effect_managed_requirements(plan),
  )
  let owner = begin_preparation_owned_installed_effect_managed_run(
    initial,
    input,
    parent,
    plan.prepared,
    plan.request,
    plan,
  ).unwrap()
  let (_, capacity) = installed_effect_managed_registered_query_capture(
    owner,
    plan.prepared,
    plan.request,
    0,
  ).unwrap()
  let limits = @resources.ledger_limits(ledger)
  let usage = @resources.ledger_usage(ledger)
  let blocker = @resources.reserve_capacity(
    ledger,
    limits.retained_bytes - usage.held_bytes - usage.reserved_retention_bytes,
    0L,
  ).unwrap()
  let blocked = @resources.ledger_usage(ledger)
  assert_true(
    @resources.reserve_capacity(
      ledger,
      capacity.retained_bytes,
      capacity.execution_bytes,
    )
    is Err(RetentionLimit),
  )
  assert_eq(@resources.ledger_usage(ledger), blocked)
  assert_eq(blocked.attempts, 0)
  assert_true(owner.reads[0] is None)
  @resources.settle_capacity(ledger, blocker).unwrap()
  retire_installed_managed_run(owner).unwrap()
  let selected : Ref[ClientInstalledManagedRun?] = { val: None, }
  let (input, initial, _, parent) = effect_parent_test_preparation(
    plan,
    prepared_installed_effect_managed_requirements(plan),
    current=() => {
      if selected.val is Some(original) {
        selected.val = None
        // Synchronous external current reentry may revoke the Run payload.
        original.preparation = None
      }
    },
  )
  let owner = begin_preparation_owned_installed_effect_managed_run(
    initial,
    input,
    parent,
    plan.prepared,
    plan.request,
    plan,
  ).unwrap()
  let original_preparation = owner.preparation
  selected.val = Some(owner)
  assert_true(
    installed_effect_managed_registered_query_capture(
      owner,
      plan.prepared,
      plan.request,
      0,
    )
    is Err(_),
  )
  assert_true(owner.reads[0] is None)
  // Restore only the explicit whitebox payload to retire the original parent;
  // the failed getter did not publish or recreate any capture or read.
  owner.preparation = original_preparation
  retire_installed_managed_run(owner).unwrap()
}

///|
test "installed Query keeps both original 71-field schemas under their separate field bounds" {
  // A real Account declaration has71 fields. Its physical capture keeps that
  // full schema while its selected business Result projects only id.
  let plan = effect_operation_source_plan_fixture(source_width=71)
  let (_, requirement, _, _) = prepared_installed_effect_managed_source(plan, 0).unwrap()
  let query = @query.query_sequence_requirement(
    @planning.query_material_owner(
      @planning.query_requirement_material(requirement),
    ),
  )
  let pipeline = @sourceviews.query_acquisition_pipeline(query)
  assert_eq(
    @schema.field_count(
      @pipeline.schema_at(pipeline, @sourceviews.query_acquisition_input(query)).unwrap(),
    ),
    71,
  )
  assert_eq(
    @schema.field_count(
      @pipeline.schema_at(
        pipeline,
        @sourceviews.query_acquisition_capture(query),
      ).unwrap(),
    ),
    71,
  )
}

///|
test "installed Query aggregate traversal does not relax an explicit issuer field bound" {
  let plan = effect_operation_source_plan_fixture(source_width=71)
  let (_, requirement, _, _) = prepared_installed_effect_managed_source(plan, 0).unwrap()
  assert_true(
    @planning.prepare_query_requirement(
      @planning.query_requirement_material(requirement),
      @planning.query_requirement_program(requirement),
      @planning.query_requirement_guards(requirement),
      installed_local_query_material_limits(),
    )
    is Err(FieldLimit),
  )
}

///|
test "installed Query backs two full individually bounded schema inventories" {
  let plan = effect_operation_source_plan_fixture(source_width=100)
  let (_, requirement, _, _) = prepared_installed_effect_managed_source(plan, 0).unwrap()
  let query = @query.query_sequence_requirement(
    @planning.query_material_owner(
      @planning.query_requirement_material(requirement),
    ),
  )
  let limits = installed_local_query_requirement_limits(query).unwrap()
  assert_eq(limits.max_fields, 200)
  let original = installed_local_query_material_limits()
  assert_eq(limits.max_work, original.max_work)
  assert_eq(limits.max_parameters, original.max_parameters)
  assert_eq(limits.max_bytes, original.max_bytes)
  assert_eq(limits.max_nodes, original.max_nodes)
  assert_eq(limits.max_depth, original.max_depth)
}

///|
test "installed Query uses the same admitted 246-field Source schemas beyond the private default" {
  let plan = effect_operation_source_plan_fixture(source_width=246)
  let (_, requirement, _, _) = prepared_installed_effect_managed_source(plan, 0).unwrap()
  let query = @query.query_sequence_requirement(
    @planning.query_material_owner(
      @planning.query_requirement_material(requirement),
    ),
  )
  let pipeline = @sourceviews.query_acquisition_pipeline(query)
  assert_eq(
    @schema.field_count(
      @pipeline.schema_at(pipeline, @sourceviews.query_acquisition_input(query)).unwrap(),
    ),
    246,
  )
  let limits = installed_local_query_requirement_limits(query).unwrap()
  assert_eq(limits.max_fields, 492)
  let original = installed_local_query_material_limits()
  assert_eq(limits.max_work, original.max_work)
  assert_eq(limits.max_parameters, original.max_parameters)
  assert_eq(limits.max_bytes, original.max_bytes)
  assert_eq(limits.max_nodes, original.max_nodes)
  assert_eq(limits.max_depth, original.max_depth)
}

///|
test "installed Query shape quote follows its same original schemas and keeps explicit lower policy refusal" {
  let plan = effect_operation_source_plan_fixture(source_width=246)
  let (_, requirement, _, _) = prepared_installed_effect_managed_source(plan, 0).unwrap()
  let query = @query.query_sequence_requirement(
    @planning.query_material_owner(
      @planning.query_requirement_material(requirement),
    ),
  )
  let limits = installed_local_query_requirement_limits(query).unwrap()
  let actual = request_local_query_construction_bytes(
    max_fields=limits.max_fields,
  ).unwrap()
  let baseline = request_local_query_construction_bytes().unwrap()
  assert_true(actual > baseline)
  assert_true(
    @planning.prepare_query_requirement(
      @planning.query_requirement_material(requirement),
      @planning.query_requirement_program(requirement),
      @planning.query_requirement_guards(requirement),
      installed_local_query_material_limits(),
    )
    is Err(FieldLimit),
  )
}

///|
test "installed Query shape geometry refuses negative and overflowing totals without changing unrelated bounds" {
  assert_eq(installed_local_query_field_bound(246, 3, 0), Some(249))
  assert_eq(installed_local_query_field_bound(1, 1, 300), Some(300))
  assert_eq(installed_local_query_field_bound(1, 1, 0), Some(100))
  assert_eq(installed_local_query_field_bound(-1, 1, 0), None)
  assert_eq(installed_local_query_field_bound(1, -1, 0), None)
  assert_eq(installed_local_query_field_bound(1, 1, -1), None)
  assert_eq(installed_local_query_field_bound(2147483647, 1, 0), None)
  assert_eq(
    installed_local_query_field_bound(2147483646, 1, 0),
    Some(2147483647),
  )
  assert_eq(request_local_query_construction_bytes(max_fields=-1), None)
}

///|
fn registered_query_source_fixture(
  source_ref : String,
  query : String,
  evidence : String,
) -> ClientRegisteredQuerySource {
  {
    rows: { source_ref, max_rows: capture_parent_receive_limits().max_rows, },
    capture: requirement => {
      @duckdb_host.prepare_client_duckdb_capture_capacity(
        requirement,
        "main",
        "records",
        query,
        evidence,
        receive=capture_parent_receive_limits(),
      )
      .to_option()
      .map(installed_pending_query_fixture)
    },
  }
}

///|
fn installed_pending_query_fixture(
  pending : @duckdb_host.ClientDuckDBCaptureCapacity,
) -> ClientInstalledCaptureCapacity {
  let (requirement, retained, execution) = @duckdb_host.client_duckdb_capture_capacity_parts(
    pending,
  )
  installed_pending_query_capture_capacity(requirement, retained, execution).unwrap()
}

///|
test "Effect Plan keeps the registered Query and its downstream Model on one Request" {
  let (environment, _) = effect_model_plan_source()
  let document =
    #|{"version":"actql/0.1","id":"catalog-model-effect","stages":[
    #|{"id":"acquire","inputs":{"records":{"connector":"crm/main","resource":"r","view":"v"}},"steps":[{"filter":"id > 0"},{"select":["id"],"as":"selected"}],"results":{"rows":{"from":"selected","fields":["id"]}}},
    #|{"id":"classify","inputs":{"records":{"result":{"stage":"acquire","result":"rows"}}},"steps":[{"assert_rows":{"unique_by":["id"]},"as":"items"},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"literal":"assess"}}},"as":"assessment"},{"join":{"with":"items","kind":"inner","cardinality":"one_to_one","on":[{"left":"id","right":"id"}],"select":{"id":"right.id"}},"as":"selected"}],"results":{"rows":{"from":"selected","fields":["id"]}},"effects":{"save":{"update":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"rows"},"id":"id","set":{"Name":{"field":"id"}}}}}}],"results":{"rows":{"from":{"stage":"classify","result":"rows"}}}}
  let checked = @publication_host.prepare_client_effect_computation(
    Unsubmitted,
    document,
    Json,
    environment,
    None,
    [],
    @publication_host.client_standard_effect_computation_limits(),
  ).unwrap()
  let (prepared, request, contracts, model) = effect_model_plan_for_prepared(
    checked,
    acquired=true,
  )
  let direct = installed_direct_occurrences_owned(Effect(prepared)).unwrap()
  guard @publication_host.client_direct_acquisition_binding_at(direct, 0)
    is Some(CaptureTask(0)) &&
    @publication_host.client_direct_acquisition_occurrence_subject(direct, 0)
    is Some(subject) &&
    @planning.selected_source_evidence_facts(subject.source) is Some(facts) else {
    fail("the filtered acquisition must retain its checked Query route")
  }
  let extent = prepare_installed_effect_operation_extent(
    "operation",
    @execution.execution_capacity(3L, 5L).unwrap(),
    7L,
    true,
  ).unwrap()
  let operation = prepare_installed_effect_operation_demand(
    prepared,
    1,
    "save",
    [extent],
    [extent],
  ).unwrap()
  let loader = publication_test_loader(publication_test_url())
  let native = prepare_installed_effect_registered_query_source_input(
    registered_query_source_fixture(
      facts.source_ref,
      capture_parent_contract(loader, "actql-query-acquisition.json"),
      capture_parent_contract(loader, "actql-query-process-evidence.json"),
    ),
  ).unwrap()
  let plan = prepare_installed_effect_managed_source_plan(
    prepared,
    request,
    [native],
    original_row_query_contract_fixture,
    original_row_evidence_contract_fixture,
    [0L],
    [0L],
    contracts,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
    [operation],
    model=Some(model),
    provider_factory=capacity => {
      [
        @local.managed_provider_with_inputs(_ => true, _ => Some(capacity), (
          _,
          _,
          _,
          _,
          _,
        ) => Err(@connector.ComputeUnsupported)),
      ]
    },
  ).unwrap()
  assert_true(plan.model is Some(original) && physical_equal(original, model))
  assert_true(physical_equal(plan.request, request))
  assert_true(physical_equal(plan.prepared, checked))
  assert_eq(plan.declarations.length(), 0)
  assert_eq(plan.captures.length(), 1)
  let requirement = prepared_installed_effect_managed_query_requirement(plan, 0).unwrap()
  assert_true(physical_equal(requirement, plan.captures[0].requirement))
  assert_true(
    @publication_host.client_query_requirement_matches_effect_program(
      prepared, 0, 0, requirement,
    ),
  )
}

///|
test "SQL prefilter uses the checked Source and falls back when the request does not fit" {
  let schema =
    #|{"id":{"nullable":false,"type":"number"},"name":{"nullable":false,"type":"string"},"tag":{"nullable":true,"type":"string"}}
  let key = @row_source_host.relation_candidate_key_facts_wire(
    ["id"],
    128,
    16,
    8,
  ).unwrap()
  for
    (predicate, facts_wire, expected) in [
      ("name = 'a1'", None, Some("\"name\" = 'a1'")),
      ("tag = 'a1'", None, None),
      ("name = 'é'", None, None),
      ("name = 'a1' AND 1 / id > 0", None, None),
      ("name = 'a1'", Some(key), Some("\"name\" = 'a1'")),
    ] {
    let declaration = @row_source_host.generate_relation_row_declaration(
      "operation-source",
      "fixture",
      "fixture/0.1",
      [
        {
          resource: "r",
          resource_kind: "relation",
          schema_wire: schema,
          schema_cid: "sha256:" + @sha.hex(@utf8.encode(schema)),
          request_schema_wire: None,
          facts_wire,
          acquisition_wire: None,
        },
      ],
      {
        max_bytes: 10000,
        max_nodes: 1000,
        max_depth: 32,
        max_views: 1,
        max_fields: 3,
      },
      pushdown=Some([[Projection, Filter]]),
    ).unwrap()
    let plan = effect_operation_source_plan_fixture(
      source_declaration=Some(declaration),
      document_for=Some(document => {
        document.replace(old="id > 0", new=predicate)
      }),
    )
    let (input, initial, _, parent) = effect_parent_test_preparation(
      plan,
      prepared_installed_effect_managed_requirements(plan),
    )
    let owner = begin_preparation_owned_installed_effect_managed_run(
      initial,
      input,
      parent,
      plan.prepared,
      plan.request,
      plan,
    ).unwrap()
    let (read, requirement, acquisition, capacity) = begin_installed_effect_managed_source_read(
      owner,
      plan.declarations[0],
      0,
    ).unwrap()
    let selected = installed_http_source_read_selection(
      OriginalQueryRead(read, requirement, acquisition, capacity),
      @planning.query_requirement_source(requirement).0,
      "fixture-invocation",
    )
    let render = (original : String, expression : @lower.Expression) => {
      match
        @lower.render_source_sql_filter(
          expression,
          name => "\"" + name + "\"",
          128,
        ) {
        Some(filter) =>
          Ok((original + " WHERE " + filter, @environment.Prefilter))
        None => Err(@environment.SemanticMismatch)
      }
    }
    let original = "SELECT id, name, tag FROM rows"
    let expected_sql = expected.map_or(original, filter => {
      original + " WHERE " + filter
    })
    assert_eq(
      selected.prepare_with_leading_filter(original, render, value => {
        (Ok(value.length()) : Result[Int32, Unit])
      }),
      Ok((expected_sql, expected_sql.length())),
    )
    assert_eq(
      selected.prepare_with_leading_filter(original, render, value => {
        if value == original {
          Ok(1)
        } else {
          Err(())
        }
      }),
      Ok((original, 1)),
    )
    retire_installed_source_read(read).unwrap()
    retire_installed_managed_run(owner).unwrap()
  }
}

///|
test "Effect reader checks retain the planned Filter and complete inputs without substituting another owner" {
  let provider = @execution.execution_capacity(1111L, 2222L).unwrap()
  let other = @execution.execution_capacity(1111L, 2222L).unwrap()
  for whole in [false, true] {
    let make = fn() raise {
      effect_operation_source_plan_fixture(
        whole_inputs=whole,
        provider=Some(provider),
      )
    }
    let plan = make()
    let foreign = make()
    let direct = plan.direct_occurrences.unwrap()
    let count = @publication_host.client_direct_acquisition_occurrence_count(
      direct,
    )
    assert_eq(count, if whole { 2 } else { 1 })
    for slot in 0..<count {
      let position = @publication_host.client_direct_acquisition_occurrence_at(
        direct, slot,
      ).unwrap()
      let selected = (owner : ClientInstalledEffectManagedPlan) => {
        if whole {
          owner.whole_sources[slot].unwrap().0
        } else {
          owner.declarations[slot]
        }
      }
      let original = selected(plan)
      assert_true(plan.matches_row_reader(slot, position, original, provider))
      assert_false(
        plan.matches_row_reader(slot, position, selected(foreign), provider),
      )
      assert_false(plan.matches_row_reader(slot, position, original, other))
      assert_false(
        plan.matches_row_reader(
          slot,
          (position.0, position.1 + 1, position.2),
          original,
          provider,
        ),
      )
      assert_false(plan.matches_row_reader(count, position, original, provider))
    }
  }
}
