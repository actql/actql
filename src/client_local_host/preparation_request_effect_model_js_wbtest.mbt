///|
// Actual JSON/Parameters/check/compiler/Model Plan and ordinary Node admission.
// Provider and Scope byte frames are explicit logical component ports, not a
// complete physical Model/Host recipe, permission or normal runtime acceptance.
fn expected_request_model_scope_controls(
  reservations : Int32,
  holdings : Int32,
  delegations : Int32,
) -> Int64 {
  // Same independently counted eight-role ordinary census before Model growth.
  let initial = @resources.preparation_inventory_initial_control_slots(8, 0, 0).unwrap()
  let selected = @resources.preparation_inventory_initial_control_slots(
    Int32::max(8, reservations),
    holdings,
    delegations,
  ).unwrap()
  // Independent field inventory: Model origin has six borrowed references;
  // Scope has four references and four partition/lifecycle words. Its later
  // read record adds one reference/two words, and Resource's resident claim
  // group slot adds one reference. Neither copies Program/Graph/CID backing.
  // The selected Model allowance Some adds one H/R/W; Resource owns its
  // census-slot shape and supplies only that slot delta.
  @execution.preparation_representation_cost({
    record_headers: 3L + selected.0 - initial.0,
    reference_slots: 13L + selected.1 - initial.1,
    scalar_words: 7L + selected.2 - initial.2,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }).unwrap()
}

///|
fn request_effect_model_plan_fixture(
  current~ : () -> Bool = () => true,
  model_initial~ : Bool = true,
  configure_quantities~ : Bool = true,
  catalog_registry_count~ : Int32 = 0,
  selected_planning_work~ : Int32? = None,
) -> (
  ClientRequestPreparation[Array[Int32]],
  Array[Int32],
  ClientInstalledEffectManagedPlan,
  @publication_host.ClientRequestIdentity,
  @resources.PreparationBodyBorrow[
    @publication_host.PreparedClientEffectComputation,
  ],
) raise {
  let (environment, document) = effect_model_plan_source(
    catalog_registry_count~,
  )
  let ordinary = client_local_preparation_initial_limits(
    client_local_resource_policy(),
  ).unwrap()
  // Compose the same selected profile before input, using the existing fold.
  // This explicit component entrance is not C's full physical first recipe.
  let initial_limits = if model_initial {
    @resources.add_ledger_limits(ordinary, effect_model_plan_limits).unwrap()
  } else {
    ordinary
  }
  // Only explicit component callers select another finite test policy, before
  // the original Ledger exists. Ordinary and registration129 defaults stay.
  let initial_limits = match selected_planning_work {
    None => initial_limits
    Some(work) => { ..initial_limits, planning_work: work, }
  }
  let (parent, child, _, input) = registration_parent_fixture(
    current~,
    text=document,
    environment=Some(environment),
    effect_limits=Some(
      @publication_host.client_standard_effect_computation_limits(),
    ),
    initial_limits=Some(initial_limits),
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
  let capacity = parent.effect_capacity.unwrap()
  // Real original preparation-input work precedes Run binding. It must stay
  // consumed across configuration, Model Scope, adoption and final retirement.
  let operation = @resources.begin_preparation_io(capacity, input, 2L).unwrap()
  @resources.charge_preparation_io(operation, 1L).unwrap()
  @resources.finish_preparation_io_after_cleanup(operation).unwrap()
  if configure_quantities {
    @resources.configure_quantities(parent.ledger, {
      tokens: 128L,
      cost_units: 0L,
      duration_ms: 1000L,
    }).unwrap()
  }
  let construction = borrow_request_effect_plan_input(parent, input).unwrap()
  let (_, request, contracts, model) = effect_model_plan_for_prepared(prepared)
  let calls = Ref(0)
  let plan = effect_model_plan_fixture(
    prepared, request, contracts, model, calls,
  )
  assert_eq(calls.val, 1)
  // Runtime children reserve their own bodies on this SAME Ledger later.
  // They cannot prepay the Scope/census constructor or provide spare credit.
  (parent, input, plan, request, construction)
}

///|
test "Effect Scope funds its new origin and original census before binding without reserving runtime Plan twice" {
  let (parent, input, plan, request, construction) = request_effect_model_plan_fixture()
  let selected = plan.model.unwrap()
  let capacity = parent.effect_capacity.unwrap()
  let before = @resources.preparation_capacity_working_extents(capacity, input).unwrap()
  let increment = expected_request_model_scope_controls(
    selected.max_reservations,
    selected.max_holdings,
    selected.max_delegations,
  )
  let scope = prepare_request_effect_model_read_scope(parent, input, plan).unwrap()
  assert_eq(
    @resources.preparation_capacity_working_extents(capacity, input),
    Ok((before.0 + increment, before.1 + increment)),
  )
  complete_request_effect_preparation(parent, input, plan).unwrap()
  @resources.return_preparation_body_borrow(construction).unwrap() |> ignore
  let run = begin_request_effect_model_managed_run(parent, request, scope).unwrap()
  assert_true(
    @publication_host.finish_client_model_read_scope(
      scope,
      selected.compiled,
      selected.definition,
      selected.graph,
      true,
    ).unwrap(),
  )
  retire_installed_managed_run(run).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}

///|
test "Effect Scope one-short growth retains one absolute quote and original Plan until retry or abort" {
  for retention in [true, false] {
    let (parent, input, plan, request, construction) = request_effect_model_plan_fixture()
    let selected = plan.model.unwrap()
    let capacity = parent.effect_capacity.unwrap()
    let before = @resources.preparation_capacity_working_extents(
      capacity, input,
    ).unwrap()
    let increment = expected_request_model_scope_controls(
      selected.max_reservations,
      selected.max_holdings,
      selected.max_delegations,
    )
    let limits = @resources.ledger_limits(parent.ledger)
    let block = @resources.reserve_capacity(
      parent.ledger,
      if retention {
        limits.retained_bytes - before.0 - increment + 1L
      } else {
        0L
      },
      if retention {
        0L
      } else {
        limits.execution_bytes - before.1 - increment + 1L
      },
    ).unwrap()
    assert_true(
      prepare_request_effect_model_read_scope(parent, input, plan)
      is Err(Preparation(Resource(_))),
    )
    let quote = parent.program_domain_quote
    assert_eq(quote, Some((before.0 + increment, before.1 + increment)))
    assert_true(parent.phase == EffectModelScopeQuoted)
    assert_true(
      parent.effect_plan is Some(original) && physical_equal(original, plan),
    )
    assert_eq(
      @resources.preparation_capacity_working_extents(capacity, input),
      Ok(before),
    )
    assert_true(
      complete_request_effect_preparation(parent, input, plan)
      is Err(WrongPhase),
    )
    let copied = { ..plan, rows: plan.rows, }
    assert_true(
      prepare_request_effect_model_read_scope(parent, input, copied)
      is Err(ForeignOriginal),
    )
    assert_true(
      prepare_request_effect_model_read_scope(parent, input, plan)
      is Err(Preparation(Resource(_))),
    )
    assert_eq(parent.program_domain_quote, quote)
    @resources.settle_capacity(parent.ledger, block).unwrap()
    let scope = prepare_request_effect_model_read_scope(parent, input, plan).unwrap()
    assert_true(parent.program_domain_quote is None)
    assert_eq(
      @resources.preparation_capacity_working_extents(capacity, input),
      Ok((before.0 + increment, before.1 + increment)),
    )
    complete_request_effect_preparation(parent, input, plan).unwrap()
    @resources.return_preparation_body_borrow(construction).unwrap() |> ignore
    let run = begin_request_effect_model_managed_run(parent, request, scope).unwrap()
    assert_true(
      @publication_host.finish_client_model_read_scope(
        scope,
        selected.compiled,
        selected.definition,
        selected.graph,
        true,
      ).unwrap(),
    )
    retire_installed_managed_run(run).unwrap()
    assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
  }
  let (parent, input, plan, _, construction) = request_effect_model_plan_fixture()
  let capacity = parent.effect_capacity.unwrap()
  let before = @resources.preparation_capacity_working_extents(capacity, input).unwrap()
  let limits = @resources.ledger_limits(parent.ledger)
  let block = @resources.reserve_capacity(
    parent.ledger,
    limits.retained_bytes - before.0,
    0L,
  ).unwrap()
  assert_true(
    prepare_request_effect_model_read_scope(parent, input, plan)
    is Err(Preparation(Resource(_))),
  )
  @resources.settle_capacity(parent.ledger, block).unwrap()
  @resources.return_preparation_body_borrow(construction).unwrap() |> ignore
  abort_request_preparation_after_cleanup(parent).unwrap()
  assert_true(parent.program_domain_quote is None && parent.effect_plan is None)
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}

///|
test "ordinary initial Model keeps actual work history and refuses exhausted work before allocation" {
  let (parent, input, plan, request, construction) = request_effect_model_plan_fixture(
    model_initial=false,
  )
  let ledger = parent.ledger
  let limits = @resources.ledger_limits(ledger)
  assert_false(installed_effect_limits_fit(plan.limits, limits))
  @resources.charge_planning(ledger, 1).unwrap()
  let before = @resources.ledger_usage(parent.ledger)
  let scope = prepare_request_effect_model_read_scope(parent, input, plan).unwrap()
  assert_eq(@resources.ledger_usage(ledger).planning_work, before.planning_work)
  assert_eq(@resources.ledger_usage(ledger).attempts, before.attempts)
  assert_eq(
    @resources.ledger_usage(ledger).transferred_bytes,
    before.transferred_bytes,
  )
  complete_request_effect_preparation(parent, input, plan).unwrap()
  @resources.return_preparation_body_borrow(construction).unwrap() |> ignore
  let owner = begin_request_effect_model_managed_run(parent, request, scope).unwrap()
  assert_true(
    physical_equal(require_installed_managed_run(owner).unwrap(), ledger),
  )
  assert_eq(@resources.ledger_limits(ledger), limits)
  @resources.charge_planning(
    ledger,
    limits.planning_work - before.planning_work,
  ).unwrap()
  let exhausted = @resources.ledger_usage(ledger)
  assert_true(@resources.charge_planning(ledger, 1) is Err(PlanningLimit))
  assert_eq(@resources.ledger_usage(ledger), exhausted)
  let selected = plan.model.unwrap()
  assert_true(
    @publication_host.finish_client_model_read_scope(
      scope,
      selected.compiled,
      selected.definition,
      selected.graph,
      true,
    ).unwrap(),
  )
  retire_installed_managed_run(owner).unwrap()
  assert_eq(@resources.ledger_usage(ledger).planning_work, limits.planning_work)
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
}

///|
test "same Request Effect Model retains original Scope Plan input history and both cleanup owners" {
  let currents = Ref(0)
  let (parent, input, plan, request, construction) = request_effect_model_plan_fixture(current=() => {
      currents.val += 1
      true
    },
  )
  let selected = plan.model.unwrap()
  let ledger = parent.ledger
  let capacity = parent.effect_capacity.unwrap()
  let identity = @resources.preparation_capacity_inventory_original(
    capacity, input,
  ).unwrap()
  let extents = @resources.preparation_capacity_working_extents(capacity, input).unwrap()
  let before = @resources.ledger_usage(ledger)
  let calls = currents.val
  let scope = prepare_request_effect_model_read_scope(parent, input, plan).unwrap()
  assert_eq(currents.val, calls + 1)
  let increment = expected_request_model_scope_controls(
    selected.max_reservations,
    selected.max_holdings,
    selected.max_delegations,
  )
  let after_scope = @resources.ledger_usage(ledger)
  assert_eq(
    after_scope.reserved_retention_bytes,
    before.reserved_retention_bytes + increment,
  )
  assert_eq(
    after_scope.reserved_execution_bytes,
    before.reserved_execution_bytes + increment,
  )
  assert_eq(after_scope.planning_work, before.planning_work)
  assert_eq(after_scope.attempts, before.attempts)
  assert_eq(after_scope.live_reservations, before.live_reservations)
  assert_eq(
    @resources.preparation_capacity_working_extents(capacity, input),
    Ok((extents.0 + increment, extents.1 + increment)),
  )
  assert_true(
    @publication_host.client_model_read_scope_original_inventory(
      scope, ledger, identity,
    ),
  )
  assert_true(
    prepare_request_effect_model_read_scope(parent, input, plan)
    is Err(ForeignOriginal),
  )
  complete_request_effect_preparation(parent, input, plan).unwrap()
  @resources.return_preparation_body_borrow(construction).unwrap() |> ignore
  let held = borrow_request_effect_preparation(parent).unwrap()
  let calls = currents.val
  assert_true(
    begin_request_effect_managed_run(parent, request) is Err(Unsupported),
  )
  assert_eq(currents.val, calls)
  let run = begin_request_effect_model_managed_run(parent, request, scope).unwrap()
  assert_eq(currents.val, calls + 1)
  assert_true(physical_equal(run.ledger.unwrap(), ledger))
  assert_true(
    run.preparation is Some(PlannedEffectManaged(_, original)) &&
    physical_equal(original, plan),
  )
  assert_true(parent.phase == Selected && parent.effect_plan is None)
  assert_true(
    preparation_initial_input(parent.initial, input)
    is Err(@resources.AlreadyConsumed),
  )
  let read = @publication_host.prepare_client_model_read(scope, 7L, 5L).unwrap()
  assert_true(
    physical_equal(
      @publication_host.handoff_client_model_read(
        read,
        selected.compiled,
        selected.definition,
        selected.graph,
      ).unwrap(),
      ledger,
    ),
  )
  assert_true(retire_installed_managed_run(run) is Err(CleanupPending))
  @publication_host.settle_client_model_read(read, true).unwrap()
  assert_false(
    @publication_host.finish_client_model_read_inventory(
      read,
      selected.compiled,
      selected.definition,
      selected.graph,
      false,
    ).unwrap(),
  )
  assert_true(retire_installed_managed_run(run) is Err(CleanupPending))
  assert_true(
    @publication_host.finish_client_model_read_inventory(
      read,
      selected.compiled,
      selected.definition,
      selected.graph,
      true,
    ).unwrap(),
  )
  assert_true(retire_installed_managed_run(run) is Err(CleanupPending))
  assert_true(@resources.ledger_usage(ledger).live_reservations > 0)
  assert_true(
    @resources.preparation_body_borrow_value(held) is Some(original) &&
    physical_equal(original, plan),
  )
  @resources.return_preparation_body_borrow(held).unwrap() |> ignore
  retire_installed_managed_run(run).unwrap()
  assert_true(run.ledger is None)
  let after = @resources.ledger_usage(ledger)
  assert_eq(after.live_reservations, 0)
  assert_eq(after.reserved_retention_bytes, 0L)
  assert_eq(after.reserved_execution_bytes, 0L)
  assert_eq(after.attempts, before.attempts)
  assert_eq(after.transferred_bytes, before.transferred_bytes)
  assert_eq(after.planning_work, before.planning_work)
  assert_true(after.attempts >= 1 && after.transferred_bytes >= 1L)
  assert_eq(@resources.quantity_usage(ledger).consumed.tokens, 0L)
}

///|
test "same Request Model Scope refuses a replacement Plan equal Request and foreign live census" {
  let (parent, input, plan, request, construction) = request_effect_model_plan_fixture()
  let selected = plan.model.unwrap()
  let scope = prepare_request_effect_model_read_scope(parent, input, plan).unwrap()
  let replacement = effect_model_plan_fixture(
    plan.prepared,
    request,
    plan.installed_contracts,
    selected,
    Ref(0),
  )
  let before = @resources.ledger_usage(parent.ledger)
  assert_true(
    complete_request_effect_preparation(parent, input, replacement)
    is Err(ForeignOriginal),
  )
  assert_eq(@resources.ledger_usage(parent.ledger), before)
  assert_true(
    parent.effect_plan is Some(original) && physical_equal(original, plan),
  )
  complete_request_effect_preparation(parent, input, plan).unwrap()
  @resources.return_preparation_body_borrow(construction).unwrap() |> ignore
  let foreign_input = [1]
  let foreign_ledger = @resources.create_ledger(selected.limits).unwrap()
  let foreign : @resources.PreparationCapacity[Array[Int32], Unit] = @resources.reserve_preparation_capacity_inventory(
    foreign_ledger,
    foreign_input,
    3L,
    2L,
    max_borrowers=2,
  ).unwrap()
  let foreign_identity = @resources.preparation_capacity_inventory_original(
    foreign, foreign_input,
  ).unwrap()
  let foreign_scope = @publication_host.bind_client_model_read_scope(
    selected.compiled,
    selected.definition,
    selected.graph,
    foreign_ledger,
    foreign_identity,
  ).unwrap()
  assert_true(
    @publication_host.client_model_read_scope_live(
      foreign_scope,
      selected.compiled,
      selected.definition,
      selected.graph,
    ),
  )
  assert_true(
    begin_request_effect_model_managed_run(parent, request, foreign_scope)
    is Err(ForeignOriginal),
  )
  let equal_request = @publication_host.prepare_client_effect_request_identity(
    plan.prepared,
    "sha256:" + "a".repeat(64),
    "model-effect-plan",
    "sha256:" + "b".repeat(64),
  ).unwrap()
  assert_true(
    begin_request_effect_model_managed_run(parent, equal_request, scope)
    is Err(ForeignOriginal),
  )
  assert_eq(@resources.ledger_usage(parent.ledger), before)
  assert_true(parent.phase == EffectBodyReady)
  @publication_host.finish_client_model_read_scope(
    foreign_scope,
    selected.compiled,
    selected.definition,
    selected.graph,
    true,
  ).unwrap()
  |> ignore
  @resources.abort_preparation_capacity_after_cleanup(foreign, foreign_input).unwrap()
  |> ignore
  @publication_host.finish_client_model_read_scope(
    scope,
    selected.compiled,
    selected.definition,
    selected.graph,
    true,
  ).unwrap()
  |> ignore
  abort_request_preparation_after_cleanup(parent).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}

///|
test "Model Scope closing inside original adoption current leaves the same Request cleanup owner" {
  let armed = Ref(false)
  let acknowledged = Ref(false)
  let original : Ref[
    (@publication_host.ClientModelReadScope, ClientInstalledEffectModelDemand)?,
  ] = Ref(None)
  let (parent, input, plan, request, construction) = request_effect_model_plan_fixture(current=() => {
      if armed.val {
        armed.val = false
        let (scope, selected) = original.val.unwrap()
        acknowledged.val = @publication_host.finish_client_model_read_scope(
          scope,
          selected.compiled,
          selected.definition,
          selected.graph,
          true,
        ).unwrap()
      }
      true
    },
  )
  let scope = prepare_request_effect_model_read_scope(parent, input, plan).unwrap()
  original.val = Some((scope, plan.model.unwrap()))
  complete_request_effect_preparation(parent, input, plan).unwrap()
  @resources.return_preparation_body_borrow(construction).unwrap() |> ignore
  let before = @resources.ledger_usage(parent.ledger)
  armed.val = true
  assert_true(
    begin_request_effect_model_managed_run(parent, request, scope)
    is Err(
      Resource(
        @resources.ImportedChildLedgerIssue::Resource(
          @resources.ClosedReservation,
        ),
      ),
    ),
  )
  assert_true(acknowledged.val)
  assert_true(parent.phase == EffectBodyReady && parent.input is Some(_))
  assert_true(preparation_initial_input(parent.initial, input) is Ok(_))
  assert_eq(@resources.ledger_usage(parent.ledger), before)
  abort_request_preparation_after_cleanup(parent).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}

///|
test "Effect Model configures selected quantities on its original preparation before read binding without resetting input work" {
  let declarations : Array[@resources.QuantityAmounts] = [
    { tokens: 33L, cost_units: 0L, duration_ms: 500L, },
    { tokens: 1000L, cost_units: 1000L, duration_ms: 2000L, },
  ]
  for installed in declarations {
    let (parent, input, plan, request, construction) = request_effect_model_plan_fixture(
      configure_quantities=false,
    )
    let selected = plan.model.unwrap()
    let before = @resources.ledger_usage(parent.ledger)
    assert_true(@resources.quantity_configuration_matches(parent.ledger, None))
    let scope = prepare_request_effect_model_read_scope(
      parent,
      input,
      plan,
      quantity_limits=Some(installed),
    ).unwrap()
    assert_true(
      @resources.quantity_configuration_matches(
        parent.ledger,
        Some({
          tokens: Int64::min(installed.tokens, 128L),
          cost_units: 0L,
          duration_ms: Int64::min(installed.duration_ms, 1000L),
        }),
      ),
    )
    assert_eq(@resources.ledger_usage(parent.ledger).attempts, before.attempts)
    assert_eq(
      @resources.ledger_usage(parent.ledger).transferred_bytes,
      before.transferred_bytes,
    )
    assert_true(before.attempts > 0 && before.transferred_bytes > 0L)
    @resources.return_preparation_body_borrow(construction).unwrap() |> ignore
    let run = complete_and_adopt_request_effect_run(
      parent,
      input,
      plan,
      request,
      [scope],
    ).unwrap()
    assert_true(
      @publication_host.finish_client_model_read_scope(
        scope,
        selected.compiled,
        selected.definition,
        selected.graph,
        true,
      ).unwrap(),
    )
    retire_installed_managed_run(run).unwrap()
    assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
    assert_eq(@resources.ledger_usage(parent.ledger).attempts, before.attempts)
  }
}

///|
test "plural Effect Scopes bind and adopt complete order on the same finite Request with input history" {
  let (environment, document) = effect_model_plan_source(plural=true)
  let (parent, child, _, input) = registration_parent_fixture(
    text=document,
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
  continue_request_effect_preparation(parent, input).unwrap() |> ignore
  let operation = @resources.begin_preparation_io(
    parent.effect_capacity.unwrap(),
    input,
    2L,
  ).unwrap()
  @resources.charge_preparation_io(operation, 1L).unwrap()
  @resources.finish_preparation_io_after_cleanup(operation).unwrap()
  let construction = borrow_request_effect_plan_input(parent, input).unwrap()
  let (request, contracts, model, _) = effect_models_plan_for_prepared(prepared)
  let plan = effect_model_plan_fixture(
    prepared,
    request,
    contracts,
    model,
    Ref(0),
    stage_index=3,
  )
  let before = @resources.ledger_usage(parent.ledger)
  assert_true(
    prepare_request_effect_model_read_scope(parent, input, plan)
    is Err(ForeignOriginal),
  )
  let scopes = prepare_request_effect_models_read_scopes(
    parent,
    input,
    plan,
    quantity_limits=Some({ tokens: 128L, cost_units: 0L, duration_ms: 1000L, }),
  ).unwrap()
  assert_eq(scopes.length(), 2)
  assert_true(
    @resources.quantity_configuration_matches(
      parent.ledger,
      Some({ tokens: 128L, cost_units: 0L, duration_ms: 1000L, }),
    ),
  )
  assert_eq(@resources.ledger_usage(parent.ledger).attempts, before.attempts)
  assert_eq(
    @resources.ledger_usage(parent.ledger).transferred_bytes,
    before.transferred_bytes,
  )
  complete_request_effect_preparation(parent, input, plan).unwrap()
  @resources.return_preparation_body_borrow(construction).unwrap() |> ignore
  for invalid in [[scopes[0]], [scopes[0], scopes[0]], [scopes[1], scopes[0]]] {
    assert_true(
      begin_request_effect_model_managed_run(
        parent,
        request,
        invalid[0],
        scopes=Some(invalid),
      )
      is Err(ForeignOriginal),
    )
  }
  let run = begin_request_effect_model_managed_run(
    parent,
    request,
    scopes[0],
    scopes=Some(scopes),
  ).unwrap()
  let graphs = model.components.unwrap().map(original => original.graph)
  let first = @publication_host.prepare_client_model_read(scopes[0], 500L, 700L).unwrap()
  @publication_host.settle_client_model_read(first, true).unwrap()
  let second = @publication_host.prepare_client_model_read(
    scopes[1],
    500L,
    700L,
  ).unwrap()
  assert_true(retire_installed_managed_run(run) is Err(CleanupPending))
  assert_false(
    @publication_host.finish_client_model_read_scope(
      scopes[0],
      model.compiled,
      model.definition,
      graphs[0],
      true,
    ).unwrap(),
  )
  let pending_usage = @resources.ledger_usage(parent.ledger)
  assert_true(
    @publication_host.settle_client_model_read_checked(
      second,
      model.compiled,
      model.definition,
      graphs[1],
      false,
    )
    is Err(@publication_host.Resource(@resources.CleanupPending)),
  )
  for original in scopes {
    assert_true(
      @publication_host.prepare_client_model_read(original, 500L, 700L)
      is Err(@publication_host.Resource(@resources.SpentClaim)),
    )
  }
  assert_true(
    @publication_host.settle_client_model_read_checked(
      second,
      model.compiled,
      model.definition,
      graphs[0],
      true,
    )
    is Err(@publication_host.ForeignRun),
  )
  assert_eq(@resources.ledger_usage(parent.ledger), pending_usage)
  @publication_host.settle_client_model_read_checked(
    second,
    model.compiled,
    model.definition,
    graphs[1],
    true,
  ).unwrap()
  assert_true(
    @publication_host.finish_client_model_read_scope(
      scopes[1],
      model.compiled,
      model.definition,
      graphs[1],
      true,
    ).unwrap(),
  )
  retire_installed_managed_run(run).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
  assert_eq(@resources.ledger_usage(parent.ledger).attempts, before.attempts)
  assert_eq(
    @resources.ledger_usage(parent.ledger).transferred_bytes,
    before.transferred_bytes,
  )
}

///|
test "computed Effect Unit uses the original definition before publication starts" {
  let (environment, base_document) = effect_model_plan_source(plural=true)
  let authored = @json.parse(base_document)
  guard authored is Object(program) &&
    program["stages"] is Array(stages) &&
    program["results"] is Object(results) &&
    stages.get(3) is Some(Object(effect)) &&
    effect["id"] == Json::string("combine") else {
    fail("Expected the original plural Model Effect Program")
  }
  let public_seed =
    #|{"id":"public_seed","inputs":{"rows":{"result":{"stage":"input","result":"rows"}}},"steps":[{"from":"rows","select":["id","text"],"as":"selected"}],"results":{"note":{"from":"selected","fields":["id","text"]}}}
  stages.insert(3, @json.parse(public_seed))
  results["note"] = @json.parse(
    (
      #|{"from":{"stage":"public_seed","result":"note"}}
    ),
  )
  let document = authored.stringify()
  let (parent, input, prepared) = original_keyed_effect_request_parent(
    document, environment,
  )
  let operation = @resources.begin_preparation_io(
    parent.effect_capacity.unwrap(),
    input,
    2L,
  ).unwrap()
  @resources.charge_preparation_io(operation, 1L).unwrap()
  @resources.finish_preparation_io_after_cleanup(operation).unwrap()
  let preparation = borrow_request_effect_plan_input(parent, input).unwrap()
  let (request, contracts, model, components) = effect_models_plan_for_prepared(
    prepared,
  )
  let extent = prepare_installed_effect_operation_extent(
    "operation",
    @execution.execution_capacity(3L, 5L).unwrap(),
    7L,
    true,
  ).unwrap()
  let operation = prepare_installed_effect_operation_demand(
    prepared,
    4,
    "save",
    [extent],
    [extent],
  ).unwrap()
  let plan = prepare_installed_effect_managed_source_plan(
    prepared,
    request,
    [],
    "",
    "",
    [],
    [],
    contracts,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
    [operation],
    model=Some(model),
    provider_factory=capacity => {
      [
        @local.managed_provider_with_inputs(
          sequence => {
            components
            .iter()
            .any(component => {
              @publication_host.client_infer_boundary_sequence_matches(
                component._occurrence,
                sequence,
              )
            })
          },
          _ => Some(capacity),
          (_, _, _, _, _) => Err(@connector.ComputeUnsupported),
        ),
      ]
    },
  ).unwrap()
  let scopes = prepare_request_effect_models_read_scopes(
    parent,
    input,
    plan,
    quantity_limits=Some({ tokens: 128L, cost_units: 0L, duration_ms: 1000L, }),
  ).unwrap()
  complete_request_effect_preparation(parent, input, plan).unwrap()
  @resources.return_preparation_body_borrow(preparation).unwrap() |> ignore
  let run = begin_request_effect_model_managed_run(
    parent,
    request,
    scopes[0],
    scopes=Some(scopes),
  ).unwrap()
  let allowed = @publication_host.issue_client_effect_allowed_run(
    model._compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    @publication.run_definition_lifetime(model.definition).unwrap().1,
  ).unwrap()
  let bound = @publication_host.bind_client_effect_compiled_run(
    prepared,
    allowed,
    model.definition,
  ).unwrap()
  let (host, captured, _) = open_installed_effect_managed_host(run, bound, [])
    .unwrap()
    .unwrap()
  let tasks = open_retained_effect_local_tasks_guarded(
    host,
    captured,
    64,
    10000,
    () => true,
    receive_input=(_, _, _, _) => Err(UnsupportedGraph),
  ).unwrap()
  let dag = @strategy.captured_effect_run_dag(captured)
  let slots = @strategy.host_task_steps(tasks.first, tasks.count)
  let (model_task, _, _) = @publication_host.client_infer_occurrence_coordinates(
    model._occurrence,
  )
  assert_true(
    advance_original_keyed_fixture(tasks, slots, NextTask, model_task)
    is AwaitAuthorization(_),
  )
  let selected = @strategy.checked_captured_effect_result_units(
    captured, 65536, 64,
  ).unwrap()
  let pins = @strategy.pin_captured_completed_unit_results(dag, 0, 2, 65536).unwrap()
  let inputs = borrow_installed_effect_model_unit_results(
    run, plan, request, captured, 0, pins, selected,
  ).unwrap()
  let result = @strategy.captured_effect_local_unit_result_at(inputs, 0).unwrap()
  let producer = @strategy.captured_effect_local_result_task(result)
  let read = tasks.committed_effect_result_read(captured, producer).unwrap()
  let managed = read
    .prepare_effect_model_result_export(run, plan, request, captured, inputs, 0)
    .unwrap()
  let exported = managed.captured_export().unwrap()
  let limits = installed_effect_unit_publication_limits(run, plan, request).unwrap()
  let (_, receipt) = finish_installed_effect_model_unit_result_export(
    run,
    plan,
    request,
    inputs,
    exported,
    64,
    limits.payload_wire,
    10000,
  ).unwrap()
  let results = [(exported, receipt)]
  let retention = original_composed_keyed_metadata_retention()
  let other_definition = @publication_host.issue_client_effect_run_definition(
    allowed,
    "plural-effect",
    "different-run",
    "2026-11-05T00:00:00.000Z",
    @publication.run_definition_lifetime(model.definition).unwrap().1,
  ).unwrap()
  let publish = definition => {
    prepare_installed_effect_computed_unit_artifacts(
      run,
      plan,
      request,
      model.compiled,
      definition,
      PublishedResult(selected),
      inputs,
      results,
      retention,
      100000,
      10000,
      64,
      imported=None,
    )
  }
  let feed = definition => {
    prepare_installed_effect_computed_unit_artifacts(
      run,
      plan,
      request,
      model.compiled,
      definition,
      ModelInput(model.graph),
      inputs,
      results,
      retention,
      100000,
      10000,
      64,
      imported=None,
    )
  }
  let before = @resources.ledger_usage(parent.ledger)
  assert_true(run.publication_definition is None)
  assert_true(selected.requires_public_result_evidence(0))
  assert_true(publish(other_definition) is Err(Artifact(ForeignRun)))
  assert_true(feed(other_definition) is Err(Run(ForeignOriginal)))
  assert_eq(@resources.ledger_usage(parent.ledger), before)
  let (_, published, _) = publish(model.definition).unwrap()
  let (_, input_artifacts, _) = feed(model.definition).unwrap()
  assert_eq(published.length(), 1)
  assert_eq(input_artifacts.length(), 1)
  assert_false(@strategy.captured_task_completed(dag, model_task))
  assert_true(run.publication_definition is None)
  @execution.cancel_completed_relation_export_receipt(receipt)
  managed.close()
  assert_true(@strategy.release_captured_effect_local_unit_inputs(inputs))
  assert_true(@strategy.release_captured_completed_unit_results(pins))
  assert_true(close_retained_effect_task_scope(tasks))
  assert_true(retire_installed_managed_run(run) is Err(CleanupPending))
  for index, scope in scopes {
    let returned = @publication_host.finish_client_model_read_scope(
      scope,
      model.compiled,
      model.definition,
      components[index].graph,
      true,
    ).unwrap()
    assert_eq(returned, index == scopes.length() - 1)
  }
  retire_installed_managed_run(run).unwrap()
  let usage = @resources.ledger_usage(parent.ledger)
  assert_eq(usage.live_reservations, 0)
  assert_eq(usage.held_bytes, 0L)
  assert_eq(usage.reserved_retention_bytes, 0L)
  assert_eq(usage.reserved_execution_bytes, 0L)
}

///|
// Actual original preparation/adoption/Resource current and retirement. The
// finite byte pair is an explicit constructor component port, not a row-body
// recipe, whole ordinary backing claim, provider or publication permission.
test "upstream Unit publication grows the same adopted Plan once and preserves consumed work through retirement" {
  let currents = Ref(0)
  let (parent, input, plan, request, construction) = request_effect_model_plan_fixture(current=() => {
      currents.val += 1
      true
    },
  )
  let scope = prepare_request_effect_model_read_scope(parent, input, plan).unwrap()
  complete_request_effect_preparation(parent, input, plan).unwrap()
  @resources.return_preparation_body_borrow(construction).unwrap() |> ignore
  let run = begin_request_effect_model_managed_run(parent, request, scope).unwrap()
  let body = effect_unit_publication_body(run, plan, request).unwrap()
  let before = @resources.preparation_body_borrow_reserved_extents(body).unwrap()
  let used = @resources.ledger_usage(parent.ledger)
  let capacity = @execution.execution_capacity_inventory(
    [{ unit: QuotedBytes, count: 37L, copies: 1, }],
    [{ unit: QuotedBytes, count: 91L, copies: 1, }],
    @execution.RetainedAlongsideExecution,
  ).unwrap()
  let calls = currents.val
  reserve_effect_unit_publication_capacity(run, plan, request, capacity).unwrap()
  assert_eq(currents.val, calls + 1)
  assert_eq(
    @resources.preparation_body_borrow_reserved_extents(body),
    Ok((before.0 + 37L, Int64::max(before.1, before.0 + 128L))),
  )
  assert_eq(
    @resources.ledger_usage(parent.ledger).planning_work,
    used.planning_work,
  )
  assert_eq(@resources.ledger_usage(parent.ledger).attempts, used.attempts)
  assert_eq(
    @resources.ledger_usage(parent.ledger).live_reservations,
    used.live_reservations,
  )
  let funding = effect_model_dependency_funding(run, plan, request).unwrap()
  let current = @resources.preparation_body_borrow_reserved_extents(body).unwrap()
  funding.reserve(9L, 42L).unwrap()
  funding.reserve(0L, 14L).unwrap()
  assert_eq(
    @resources.preparation_body_borrow_reserved_extents(body),
    Ok((current.0 + 9L, Int64::max(current.1, current.0 + 42L))),
  )
  let calls = currents.val
  let (foreign_parent, _, foreign_plan, foreign_request, foreign_construction) = request_effect_model_plan_fixture()
  assert_true(
    reserve_effect_unit_publication_capacity(
      run, foreign_plan, foreign_request, capacity,
    )
    is Err(ForeignOriginal),
  )
  assert_eq(currents.val, calls)
  @resources.return_preparation_body_borrow(foreign_construction).unwrap()
  |> ignore
  abort_request_preparation_after_cleanup(foreign_parent).unwrap()
  let selected = plan.model.unwrap()
  assert_true(
    @publication_host.finish_client_model_read_scope(
      scope,
      selected.compiled,
      selected.definition,
      selected.graph,
      true,
    ).unwrap(),
  )
  retire_installed_managed_run(run).unwrap()
  let calls = currents.val
  assert_true(
    reserve_effect_unit_publication_capacity(run, plan, request, capacity)
    is Err(ForeignOriginal),
  )
  assert_eq(currents.val, calls)
  assert_eq(
    @resources.ledger_usage(parent.ledger).planning_work,
    used.planning_work,
  )
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}
