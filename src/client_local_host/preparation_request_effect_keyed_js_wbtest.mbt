///|
// Actual Request check/compiler and declared-file Source profile. There is no
// Model node/provider or physical Source execution in this component fixture.
fn request_source_keyed_graph_fixture(
  generic? : Bool = false,
  listing? : Bool = false,
) -> (
  ClientRequestPreparation[Array[Int]],
  Array[Int],
  @publication_host.PreparedClientEffectComputation,
  @publication_host.ClientKeyedAcquisition,
  ClientInstalledSequenceContracts,
  @row_source_host.RowDeclaration,
) raise {
  let (unbound, wire) = original_keyed_declaration_environment(
    relation_versions=!listing,
    listing_maximum=if listing { 101L } else { 3L },
    listing_bytes=if listing { 65536L } else { 32768L },
  )
  let physical = @row_source_host.generate_row_declaration(
    "source-keyed-physical",
    "fixture",
    "fixture/0.1",
    [
      {
        resource: "records",
        resource_kind: "file",
        fields: ["id", "name", "version", "mime", "text"].map(name => @row_source_host.RowField::{
          name,
          value_type: "string",
          nullable: false,
        }),
      },
    ],
    {
      max_bytes: 65536,
      max_nodes: 4096,
      max_depth: 32,
      max_views: 1,
      max_fields: 10,
    },
  ).unwrap()
  let content = unbound.views.filter(view => view.resource == "contents")[0]
  let native_declaration = @row_source_host.bind_declared_file_read_profile(
    unbound,
    content.source_ref,
    physical,
    "records",
    {
      identity: "id",
      name: "name",
      version: "version",
      media_type: "mime",
      content_utf8: "text",
      path: None,
      items_path: ["items"],
      key_path: ["id"],
    },
  ).unwrap()
  let declaration = if generic { unbound } else { native_declaration }
  guard @json.parse(wire) is Object(fields) &&
    fields["host_policy_profile"] is Object(policy) else {
    fail("original keyed Source policy")
  }
  let (environment, _) = effect_model_plan_source(
    declaration=Some(declaration),
    lookup_policy=Some(policy["lookup_execution"]),
  )
  let document =
    #|{"version":"actql/0.1","id":"source-effect-request","stages":[{"id":"read","inputs":{"contents":{"connector":"content-fixture","resource":"contents"},"files":{"connector":"content-fixture","resource":"files"}},"steps":[{"from":"files","filter":"name IS NOT NULL","as":"matched"},{"from":"matched","select":["name","resource","version"],"as":"left"},{"from":"left","join":{"with":"contents","kind":"inner","on":[{"left":"resource","right":"resource"},{"left":"version","right":"version"}],"select":{"name":"left.name","content":"right.content"}},"as":"joined"},{"derive":{"id":{"literal":1}},"as":"selected"}],"results":{"rows":{"from":"selected","fields":["id"]}},"effects":{"save":{"update":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"rows"},"id":"id","set":{"Name":{"field":"id"}}}}}}],"results":{"rows":{"from":{"stage":"read","result":"rows"}}}}
  let document = if listing {
    let original =
      #|"resource":"files"}
    let selected =
      #|"resource":"files","request":{"paths":null,"glob":null}}
    document.replace(old=original, new=selected)
  } else {
    document
  }
  let (parent, child, _, input) = registration_parent_fixture(
    text=document,
    environment=Some(environment),
    effect_limits=Some(
      @publication_host.client_standard_effect_computation_limits(),
    ),
  )
  finish_effect_program_check_preparation(child).unwrap() |> ignore
  let prepared = compile_effect_program_check_preparation(child).unwrap()
  assert_true(
    physical_equal(
      continue_request_effect_preparation(parent, input).unwrap(),
      prepared,
    ),
  )
  assert_true(
    @publication_host.prepared_client_effect_infer_occurrences(prepared)
    is Some([]),
  )
  let borrowed = borrow_request_effect_plan_input(parent, input).unwrap()
  @resources.return_preparation_body_borrow(borrowed).unwrap() |> ignore
  let contracts = prepare_installed_sequence_contracts(
    source_query_original_registry,
    source_query_original_values,
    Some(source_query_original_fragment),
    None,
  ).unwrap()
  let keyed = @publication_host.select_client_effect_single_keyed_acquisition(
      prepared,
    )
    .unwrap()
    .unwrap()
  (parent, input, prepared, keyed, contracts, declaration)
}

///|
test "Source-only Effect Request retains its actual measured keyed graph without a Model" {
  let (parent, input, prepared, keyed, contracts, declaration) = request_source_keyed_graph_fixture()
  let before = @resources.preparation_capacity_working_extents(
    parent.effect_capacity.unwrap(),
    input,
  ).unwrap()
  let graph = prepare_request_effect_keyed_plan(
    parent,
    input,
    keyed,
    contracts,
    [declaration],
  ).unwrap()
  assert_true(
    @publication_host.client_effect_keyed_plan_graph_matches(
      graph, prepared, keyed,
    ),
  )
  assert_true(parent.phase == EffectPlanReserved)
  guard parent.program_domain_compilation_inputs
    is Some(RequestEffectKeyedGraph(p, k, c, g)) else {
    fail("same Request must retain the actual issued graph")
  }
  assert_true(
    physical_equal(p, prepared) &&
    physical_equal(k, keyed) &&
    physical_equal(c, contracts) &&
    physical_equal(g, graph),
  )
  let after = @resources.preparation_capacity_working_extents(
    parent.effect_capacity.unwrap(),
    input,
  ).unwrap()
  assert_true(after.0 > before.0 && after.1 > before.1)
  assert_true(
    prepare_request_effect_keyed_plan(parent, input, keyed, contracts, [
      declaration,
    ])
    is Err(_),
  )
  abort_request_preparation_after_cleanup(parent).unwrap() |> ignore
}

///|
test "Source-only Effect Request rejects a separately prepared keyed original before graph construction" {
  let (parent, input, _, _, contracts, declaration) = request_source_keyed_graph_fixture()
  let (other, _, _, keyed, _, _) = request_source_keyed_graph_fixture()
  let before = @resources.preparation_capacity_working_extents(
    parent.effect_capacity.unwrap(),
    input,
  ).unwrap()
  assert_true(
    prepare_request_effect_keyed_plan(parent, input, keyed, contracts, [
      declaration,
    ])
    is Err(Preparation(ForeignOriginal)),
  )
  assert_eq(
    @resources.preparation_capacity_working_extents(
      parent.effect_capacity.unwrap(),
      input,
    ),
    Ok(before),
  )
  assert_true(parent.program_domain_compilation_inputs is None)
  abort_request_preparation_after_cleanup(parent).unwrap() |> ignore
  abort_request_preparation_after_cleanup(other).unwrap() |> ignore
}

///|
test "generic Source-only Effect Request uses actual content_ref facts without a Native profile" {
  let (parent, input, prepared, keyed, contracts, _) = request_source_keyed_graph_fixture(
    generic=true,
  )
  let before = @resources.preparation_capacity_working_extents(
    parent.effect_capacity.unwrap(),
    input,
  ).unwrap()
  let graph = prepare_request_effect_keyed_plan(
    parent,
    input,
    keyed,
    contracts,
    [],
  ).unwrap()
  assert_true(
    @publication_host.client_effect_keyed_plan_graph_is_generic(graph),
  )
  assert_true(
    @publication_host.client_effect_keyed_plan_graph_matches(
      graph, prepared, keyed,
    ),
  )
  guard parent.program_domain_compilation_inputs
    is Some(RequestEffectKeyedGraph(p, k, c, g)) else {
    fail("same Request retains actual generic construction")
  }
  assert_true(
    physical_equal(p, prepared) &&
    physical_equal(k, keyed) &&
    physical_equal(c, contracts) &&
    physical_equal(g, graph),
  )
  let after = @resources.preparation_capacity_working_extents(
    parent.effect_capacity.unwrap(),
    input,
  ).unwrap()
  assert_true(after.0 > before.0 && after.1 > before.1)
  assert_true(
    prepare_request_effect_keyed_plan(parent, input, keyed, contracts, [])
    is Err(_),
  )
  abort_request_preparation_after_cleanup(parent).unwrap() |> ignore
}

///|
test "generic Source-only Effect Request refuses a foreign acquisition before construction" {
  let (parent, input, _, _, contracts, _) = request_source_keyed_graph_fixture(
    generic=true,
  )
  let (other, _, _, foreign, _, _) = request_source_keyed_graph_fixture(
    generic=true,
  )
  let before = @resources.preparation_capacity_working_extents(
    parent.effect_capacity.unwrap(),
    input,
  ).unwrap()
  assert_true(
    prepare_request_effect_keyed_plan(parent, input, foreign, contracts, [])
    is Err(Preparation(ForeignOriginal)),
  )
  assert_eq(
    @resources.preparation_capacity_working_extents(
      parent.effect_capacity.unwrap(),
      input,
    ),
    Ok(before),
  )
  assert_true(parent.program_domain_compilation_inputs is None)
  abort_request_preparation_after_cleanup(parent).unwrap() |> ignore
  abort_request_preparation_after_cleanup(other).unwrap() |> ignore
}

///|
fn request_keyed_compiler_fixture_manifests() -> @publication_host.ClientCompilationManifests {
  @publication_host.admit_client_compilation_manifests(
    @environment.compiler_grammar_manifest_wire(),
    @environment.compiler_barrier_contract_manifest_wire(),
    100000,
    10000,
    100,
  ).unwrap()
}

///|
// Actual Request, generic Graph, selected Plan and original compiled binding.
// Empty physical ports are explicit; this is not File/STORE IO acceptance.
fn request_generic_keyed_bound_plan_fixture(
  measured? : Bool = false,
  listing? : Bool = false,
) -> (
  ClientRequestPreparation[Array[Int]],
  Array[Int],
  ClientInstalledEffectManagedPlan,
  ClientRequestEffectKeyedRun?,
  @publication_host.ClientEffectKeyedPlanGraph,
  @publication_host.ClientKeyedAcquisition,
) raise {
  let (parent, input, prepared, keyed, contracts, declaration) = request_source_keyed_graph_fixture(
    generic=!listing,
    listing~,
  )
  let graph = prepare_request_effect_keyed_plan(
    parent,
    input,
    keyed,
    contracts,
    if listing {
      [declaration]
    } else {
      []
    },
  ).unwrap()
  let request = @publication_host.prepare_client_original_effect_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "keyed-parent-counter",
  ).unwrap()
  let extent = prepare_installed_effect_operation_extent(
    "operation",
    @execution.execution_capacity(3L, 5L).unwrap(),
    7L,
    true,
  ).unwrap()
  let demand = prepare_installed_effect_operation_demand(
    prepared,
    0,
    "save",
    [extent],
    [extent],
  ).unwrap()
  let plan = if listing {
    let extent = @row_source_host.row_listing_canonical_report_capacity(101).unwrap()
    let source = prepare_installed_effect_row_source_input(
      declaration,
      Some(extent),
    ).unwrap()
    prepare_installed_effect_managed_source_plan(
      prepared,
      request,
      [source],
      original_row_query_contract_fixture,
      original_row_evidence_contract_fixture,
      [65536L],
      [65536L],
      contracts,
      source_query_original_values,
      Some(source_query_original_fragment),
      None,
      [demand],
      provider_factory=_ => [],
    ).unwrap()
  } else {
    prepare_installed_effect_managed_plan(
      prepared,
      request,
      [declaration],
      original_row_query_contract_fixture,
      original_row_evidence_contract_fixture,
      [65536L],
      [65536L],
      contracts,
      source_query_original_values,
      Some(source_query_original_fragment),
      None,
      [demand],
      provider_factory=_ => [],
    ).unwrap()
  }
  let manifests = request_keyed_compiler_fixture_manifests()
  let compilation = if measured {
    let limits = @publication_host.client_standard_pure_compilation_limits()
    let result = prepare_request_effect_keyed_compilation(
      parent, input, graph, manifests, limits,
    ).unwrap()
    guard parent.program_domain_compilation_inputs
      is Some(RequestEffectKeyedCompilation(k, c, g, original)) else {
      fail("the same Request must retain its emitted Effect compilation")
    }
    assert_true(
      physical_equal(k, keyed) &&
      physical_equal(c, contracts) &&
      physical_equal(g, graph) &&
      physical_equal(original, result),
    )
    assert_true(parent.program_artifact_work_spent > 0L)
    assert_true(
      prepare_request_effect_keyed_compilation(
        parent, input, graph, manifests, limits,
      )
      is Err(Preparation(ForeignOriginal)),
    )
    result
  } else {
    @publication_host.issue_prepared_client_effect_compilation(
      prepared,
      manifests,
      @publication_host.client_standard_values_sequence_limits(),
      1000,
      10000,
      1000000,
      100000,
      100,
    ).unwrap()
  }
  let scope_id = "keyed-counter-é"
  let created_at = "2026-11-15T00:00:00.000Z"
  let until = "2027-01-01T00:00:00.000Z"
  let (definition, compiled, selected_run) = if measured {
    assert_true(
      complete_request_effect_preparation(parent, input, plan)
      is Err(WrongPhase),
    )
    assert_true(parent.effect_plan is None && plan.keyed_original is None)
    let configuration = "sha256:" + "d".repeat(64)
    let run = prepare_request_effect_keyed_run(
      parent, input, request, configuration, scope_id, created_at, until,
    ).unwrap()
    let foreign = @publication_host.issue_client_effect_run_definition(
      run.allowed,
      scope_id,
      @publication_host.client_request_caller_id(request),
      created_at,
      until,
    ).unwrap()
    assert_eq(
      @publication.publication_contract_json(run.definition),
      @publication.publication_contract_json(foreign),
    )
    assert_true(
      prepare_request_effect_keyed_original(
        parent,
        input,
        plan,
        compilation,
        run.compiled,
        foreign,
        graph,
        keyed,
      )
      is Err(ForeignOriginal),
    )
    assert_true(
      prepare_request_effect_keyed_run(
        parent, input, request, configuration, scope_id, created_at, until,
      )
      is Err(Preparation(ForeignOriginal)),
    )
    assert_true(
      complete_request_effect_preparation(parent, input, plan)
      is Err(ForeignOriginal),
    )
    assert_true(parent.effect_plan is None && plan.keyed_original is None)
    (run.definition, run.compiled, Some(run))
  } else {
    let allowed = @publication_host.issue_client_effect_allowed_run(
      compilation,
      "sha256:" + "c".repeat(64),
      "sha256:" + "d".repeat(64),
      until,
    ).unwrap()
    let definition = @publication_host.issue_client_effect_run_definition(
      allowed, scope_id, "keyed-counter-original", created_at, until,
    ).unwrap()
    let compiled = @publication_host.client_effect_allowed_keyed_run(
      allowed, graph, definition,
    ).unwrap()
    (definition, compiled, None)
  }
  let before = @resources.preparation_capacity_working_extents(
    parent.effect_capacity.unwrap(),
    input,
  ).unwrap()
  let limit = @resources.ledger_limits(parent.ledger)
  println(
    "keyed-binder-original-working-retention=" +
    before.0.to_string() +
    ",execution=" +
    before.1.to_string() +
    ",limit=" +
    limit.retained_bytes.to_string(),
  )
  let bound = prepare_request_effect_keyed_original(
    parent, input, plan, compilation, compiled, definition, graph, keyed,
  )
  match bound {
    Err(Preparation(@resources.Resource(issue))) =>
      fail("actual binder Resource " + @debug.to_string(issue))
    Err(_) => fail("actual binder original refused")
    Ok(_) => ()
  }
  if selected_run is Some(run) {
    let (rslots, hslots) = installed_effect_keyed_base_inventory(plan).unwrap()
    let bytes = installed_effect_keyed_binding_bytes(rslots, hslots).unwrap()
    let after = @resources.preparation_capacity_working_extents(
      parent.effect_capacity.unwrap(),
      input,
    ).unwrap()
    assert_eq(after, (before.0 + bytes, before.1 + bytes))
    let binding = plan.keyed_original.unwrap()
    assert_true(
      complete_request_effect_preparation(parent, input, plan)
      is Err(ForeignOriginal),
    )
    assert_true(physical_equal(plan.keyed_original.unwrap(), binding))
    let intent_cid = @publication_host.client_request_input_cid(request)
    let submission_reference = "original-submission"
    match
      prepare_request_effect_keyed_materials(
        parent,
        input,
        run,
        intent_cid~,
        submission_reference~,
      ) {
      Ok(_) => ()
      Err(EffectMaterials(Request(IdentityMismatch))) =>
        fail("keyed material Ref does not identify the original caller input")
      Err(EffectMaterials(Binding(_))) =>
        fail("keyed material compiled Run binding failed")
      Err(EffectMaterials(RunMismatch)) =>
        fail("keyed material lost its original keyed Run")
      Err(EffectMaterials(Input(MaterialsConstructionRefused(purpose)))) =>
        fail("keyed material construction refused for " + purpose)
      Err(Preparation(Capacity(Resource(issue)))) =>
        fail("keyed material capacity: " + @debug.to_string(issue))
      Err(_) => fail("original keyed material refused")
    }
    let (bound_run, issued) = plan.keyed_inventory.unwrap().issued_run.unwrap()
    assert_true(physical_equal(bound_run, run))
    assert_true(
      @publication_host.client_effect_issued_keyed_materials_match(
        issued,
        run.allowed,
        definition,
        request,
        intent_cid~,
        submission_reference~,
      ),
    )
    assert_false(
      @publication_host.client_effect_issued_keyed_materials_journal_wire(
        issued,
      ).is_empty(),
    )
    assert_true(
      prepare_request_effect_keyed_materials(
        parent,
        input,
        run,
        intent_cid~,
        submission_reference~,
      )
      is Err(Preparation(ForeignOriginal)),
    )
  }
  (parent, input, plan, selected_run, graph, keyed)
}

///|
fn request_generic_keyed_bound_parent_fixture(
  measured? : Bool = false,
) -> (
  ClientRequestPreparation[Array[Int]],
  ClientInstalledManagedRun,
  ClientInstalledEffectManagedPlan,
) raise {
  let (parent, input, plan, selected_run, _, _) = request_generic_keyed_bound_plan_fixture(
    measured~,
  )
  let request = plan.request
  let prepared = plan.prepared
  complete_request_effect_preparation(parent, input, plan).unwrap() |> ignore
  let owner = begin_request_effect_managed_run(parent, request).unwrap()
  if selected_run is Some(run) {
    let (adopted_run, packet) = installed_effect_keyed_run_materials(
      owner, prepared, request,
    ).unwrap()
    assert_true(physical_equal(adopted_run, run))
    assert_true(
      physical_equal(
        packet,
        plan.keyed_inventory.unwrap().issued_run.unwrap().1,
      ),
    )
    let equal_request = @publication_host.prepare_client_original_effect_request_identity(
      prepared,
      "sha256:" + "a".repeat(64),
      "keyed-parent-counter",
    ).unwrap()
    assert_eq(equal_request, request)
    assert_true(
      installed_effect_keyed_run_materials(owner, prepared, equal_request)
      is Err(ForeignOriginal),
    )
  }
  (parent, owner, plan)
}

///|
#cfg(target="js")
test "generic keyed Request binder keeps its original capacity through Plan adoption" {
  let (parent, owner, plan) = request_generic_keyed_bound_parent_fixture(
    measured=true,
  )
  let inventory = plan.keyed_inventory.unwrap()
  assert_eq(inventory.operation_children, 0)
  assert_true(inventory.holdings < plan.held_children)
  retire_installed_managed_run(owner).unwrap() |> ignore
  assert_eq(@resources.ledger_usage(parent.ledger).reserved_retention_bytes, 0L)
  assert_eq(@resources.ledger_usage(parent.ledger).reserved_execution_bytes, 0L)
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}

///|
#cfg(target="js")
test "generic keyed actual census growth refuses low capacity without constructing an operation" {
  let (parent, owner, plan) = request_generic_keyed_bound_parent_fixture()
  let inventory = plan.keyed_inventory.unwrap()
  let counts = (inventory.reservations, inventory.holdings)
  let usage = @resources.ledger_usage(parent.ledger)
  let limits = @resources.ledger_limits(parent.ledger)
  // A real coheld pure reservation exhausts unchanged available retention.
  // No Host count, business row, permission or physical stop is supplied.
  let other = @resources.reserve_capacity(
    parent.ledger,
    limits.retained_bytes - usage.reserved_retention_bytes - usage.held_bytes,
    0L,
  ).unwrap()
  assert_true(
    grow_installed_effect_keyed_operation_inventory(owner, plan)
    is Err(Preparation(@resources.Resource(@resources.RetentionLimit))),
  )
  assert_eq(inventory.operation_children, 0)
  assert_eq((inventory.reservations, inventory.holdings), counts)
  assert_eq(owner.effect_operations.length(), 0)
  @resources.settle_capacity(parent.ledger, other).unwrap() |> ignore
  // The actual independent reservation has now returned: same inventory,
  // no new Root, replenished work or fabricated allocation acknowledgement.
  grow_installed_effect_keyed_operation_inventory(owner, plan).unwrap()
  |> ignore
  assert_eq(inventory.operation_children, 1)
  assert_eq(
    (inventory.reservations, inventory.holdings),
    (counts.0 + 1, counts.1 + 1),
  )
  assert_eq(owner.effect_operations.length(), 0)
  let retained = @resources.ledger_usage(parent.ledger).reserved_retention_bytes
  grow_installed_effect_keyed_operation_inventory(owner, plan).unwrap()
  |> ignore
  assert_eq(
    @resources.ledger_usage(parent.ledger).reserved_retention_bytes,
    retained,
  )
  retire_installed_managed_run(owner).unwrap() |> ignore
  assert_eq(@resources.ledger_usage(parent.ledger).reserved_retention_bytes, 0L)
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}

///|
#cfg(target="js")
test "keyed Request with refused completion retires the original unadopted census" {
  for pending in [false, true] {
    let (parent, input, plan, _, _, _) = request_generic_keyed_bound_plan_fixture()
    assert_true(
      complete_request_effect_preparation(parent, input.copy(), plan)
      is Err(ForeignOriginal),
    )
    let ledger = parent.ledger
    let binding = plan.keyed_original.unwrap()
    assert_eq(@resources.ledger_usage(ledger).live_reservations, 1)
    if pending {
      let child = @resources.reserve_capacity(ledger, 1L, 1L).unwrap()
      assert_true(
        abort_request_preparation_after_cleanup(parent) is Err(WrongPhase),
      )
      assert_true(
        parent.effect_plan is Some(original) && physical_equal(original, plan),
      )
      assert_eq(@resources.ledger_usage(ledger).live_reservations, 2)
      @resources.settle_capacity(ledger, child).unwrap() |> ignore
    }
    abort_request_preparation_after_cleanup(parent).unwrap()
    assert_true(parent.effect_plan is None && plan.keyed_inventory is None)
    assert_false(
      @publication_host.client_effect_keyed_original_current(binding),
    )
    let settled = @resources.ledger_usage(ledger)
    assert_eq(settled.live_reservations, 0)
    assert_eq(settled.reserved_retention_bytes, 0L)
    assert_eq(settled.reserved_execution_bytes, 0L)
    assert_eq(settled.attempts, 0)
  }
}

///|
#cfg(target="js")
test "initial keyed Effect metadata requires its quoted execution headroom before issuance" {
  let scope_id = "keyed-extent-é"
  let created_at = "2026-11-15T00:00:00.000Z"
  let until = "2027-01-01T00:00:00.000Z"
  let run_id = "keyed-extent"
  let (held, peak) = keyed_effect_run_metadata_extent(
    scope_id, run_id, created_at, until,
  ).unwrap()
  for short in [0L, 1L] {
    let (parent, input, prepared, keyed, contracts, _) = request_source_keyed_graph_fixture(
      generic=true,
    )
    let graph = prepare_request_effect_keyed_plan(
      parent,
      input,
      keyed,
      contracts,
      [],
    ).unwrap()
    let compilation = prepare_request_effect_keyed_compilation(
      parent,
      input,
      graph,
      request_keyed_compiler_fixture_manifests(),
      @publication_host.client_standard_pure_compilation_limits(),
    ).unwrap()
    let request = @publication_host.prepare_client_original_effect_request_identity(
      prepared,
      "sha256:" + "a".repeat(64),
      run_id,
    ).unwrap()
    let capacity = parent.effect_capacity.unwrap()
    let before = @resources.preparation_capacity_working_extents(
      capacity, input,
    ).unwrap()
    let usage = @resources.ledger_usage(parent.ledger)
    let other = @resources.reserve_capacity(
      parent.ledger,
      0L,
      @resources.ledger_limits(parent.ledger).execution_bytes -
      usage.reserved_execution_bytes -
      peak +
      short,
    ).unwrap()
    let result = prepare_request_effect_keyed_run(
      parent,
      input,
      request,
      "sha256:" + "c".repeat(64),
      scope_id,
      created_at,
      until,
    )
    let after = @resources.preparation_capacity_working_extents(capacity, input).unwrap()
    if short == 0L {
      let run = result.unwrap()
      assert_true(physical_equal(run.allowed.compilation, compilation))
      assert_eq(
        @publication.run_definition_run_id(run.definition).unwrap(),
        run_id,
      )
      assert_eq(after, (before.0 + held, before.1 + held))
    } else {
      assert_true(
        result is Err(Preparation(Capacity(Resource(ExecutionLimit)))),
      )
      assert_eq(after, before)
      assert_true(
        parent.phase == EffectBodyFailed && parent.effect_plan is None,
      )
      assert_true(
        parent.program_domain_compilation_inputs
        is Some(RequestEffectKeyedCompilation(_, _, _, original)) &&
        physical_equal(original, compilation),
      )
    }
    @resources.settle_capacity(parent.ledger, other).unwrap() |> ignore
    abort_request_preparation_after_cleanup(parent).unwrap() |> ignore
    assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
  }
}

///|
#cfg(target="js")
test "declared File101 binds one settled Query and keeps its pages before Content dispatch" {
  let generic = check_declared_file101_lookup_inventory(false)
  let native = check_declared_file101_lookup_inventory(true)
  assert_eq(native - generic, 101)
}

///|
#cfg(target="js")
fn check_declared_file101_lookup_inventory(
  retain_native_file_metadata : Bool,
) -> Int raise {
  let (parent, input, plan, issued, graph, keyed) = request_generic_keyed_bound_plan_fixture(
    measured=true,
    listing=true,
  )
  let initial = issued.unwrap()
  complete_request_effect_preparation(parent, input, plan).unwrap()
  let request = plan.request
  let owner = begin_request_effect_managed_run(parent, request).unwrap()
  let ledger = parent.ledger
  let (read, _, acquisition, _) = begin_installed_effect_managed_source_read(
    owner,
    plan.declarations[0],
    0,
  ).unwrap()
  let provider = installed_source_read_provider_original(read, acquisition).unwrap()
  let (resources, body) = listing_report_fixture_body(101)
  let run = start_installed_source_read_listing_rows(
    read,
    acquisition,
    Some(provider),
    "original-declared-file101",
    _ => true,
    65536L,
    65536L,
    response_capacity=true,
  ).unwrap()
  @row_source_host.begin_row_run(
    run,
    65536,
    101,
    101,
    reference_issuer=Some(
      @admitted.bind_reference_issuer((_, wire) => resources.contains(wire), wire => {
        resources.contains(wire)
      }),
    ),
  ).unwrap()
  let borrow = @row_source_host.borrow_row_run_responses(run, acquisition).unwrap()
  let stopped = Ref(false)
  let observations = Ref(0)
  @row_source_host.bind_row_run_response_borrow_cleanup(borrow, () => {
    observations.val += 1
    stopped.val
  }).unwrap()
  let capture = finish_listing_report_fixture(run, body, 101)
  let response_work = @row_source_host.row_capture_response_work(capture).unwrap()
  assert_true(response_work > 0)
  let work = installed_effect_keyed_input_work_limit(
    owner,
    plan.prepared,
    request,
  ).unwrap()
  let inventory = plan.keyed_inventory.unwrap()
  let base_reservations = inventory.reservations
  let base_holdings = inventory.holdings
  let lookup = start_installed_effect_keyed_capture_input(
    owner,
    plan.prepared,
    request,
    initial.compiled,
    initial.definition,
    graph,
    keyed,
    [capture],
    10000,
    10000,
    1000000,
    work,
    retain_native_file_metadata~,
  ).unwrap()
  let per_row = if retain_native_file_metadata { 2 } else { 1 }
  assert_eq(inventory.reservations, base_reservations + per_row * 101)
  assert_eq(inventory.holdings, base_holdings + 101)
  let available = check_declared_file101_live_reservation_slots(
    ledger,
    inventory.reservations,
  )
  let retention = @publication_host.prepare_client_keyed_declared_file_retention(
    lookup,
    request,
    "sha256:" + "d".repeat(64),
    "2026-12-01T00:00:00.000Z",
    "2026-12-02T00:00:00.000Z",
    "2026-12-02T12:00:00.000Z",
    "2026-12-03T00:00:00.000Z",
    "sha256:" + "e".repeat(64),
    "sha256:" + "f".repeat(64),
    1000000,
  ).unwrap()
  let wire : @execution.RowWireLimits = {
    max_columns: 20,
    max_order_work: 100000,
    max_bytes: 200000,
    max_nodes: 30000,
    max_depth: 20,
  }
  let bounds : @row_source_host.RowInputLimits = {
    ..installed_row_input_policy(101, 65536, 30000, 20, 101),
    wire,
  }
  let work = Int::min(work, bounds.retention.max_work)
  let export_limits : @publication_host.PublicationOutputExportLimits = {
    max_result_fields: wire.max_columns,
    max_result_mapping_work: work,
    max_result_order_work: wire.max_order_work,
    max_result_workspace_entries: work,
    max_rows: bounds.max_rows,
    values: bounds.retention,
    payload_wire: wire,
    logical_wire: wire,
    schema: {
      max_fields: wire.max_columns,
      max_bytes: wire.max_bytes,
      max_nodes: wire.max_nodes,
      max_depth: wire.max_depth,
    },
    max_batch_bytes: 65536,
  }
  match
    @publication_host.prepare_client_keyed_captured_left_identity(
      lookup, export_limits, work,
    ) {
    Ok(_) => ()
    Err(Assembly(reason)) => fail("original left: " + reason)
    Err(_) => fail("original left identity refused")
  }
  let bind = (selected, original, requested) => {
    @publication_host.prepare_client_keyed_query_source_capture(
      lookup, 0, selected, original, bounds, work, requested, retention, "2026-11-15T00:00:01.000Z",
      1000000, 100000, 100,
    )
  }
  let alternate = listing_report_selection_fixture(true, false)
  defer @row_source_host.close_accounted_row_run(alternate.run).unwrap()
  let before = @resources.ledger_usage(ledger)
  let foreign_request = @publication_host.prepare_client_original_effect_request_identity(
    plan.prepared,
    @publication_host.client_request_authority_scope_cid(request),
    "foreign-file101-request",
  ).unwrap()
  assert_true(
    bind(acquisition, capture, foreign_request)
    is Err(Assembly("foreign_captured_source_metadata")),
  )
  assert_true(
    bind(alternate.acquisition, alternate.capture, request)
    is Err(Assembly("foreign_captured_source_metadata")),
  )
  assert_eq(@resources.ledger_usage(ledger), before)
  let original = match bind(acquisition, capture, request) {
    Ok(value) => value
    Err(Assembly(reason)) => fail("settled listing: " + reason)
    Err(SourceObservation(_)) => fail("settled listing Row observation refused")
    Err(_) => fail("settled listing evidence refused")
  }
  assert_eq(@query.captured_source_relation_row_count(original.identity), 101)
  assert_true(
    @publication.source_evidence_file_listing_page_count(original.observation)
    is Some(count) &&
    count >= 1,
  )
  assert_eq(
    @row_source_host.row_capture_response_work(capture),
    Some(response_work),
  )
  let after = @resources.ledger_usage(ledger)
  assert_eq(after.attempts, before.attempts)
  assert_eq(after.transferred_bytes, before.transferred_bytes)
  assert_true(after.reserved_retention_bytes > before.reserved_retention_bytes)
  assert_true(bind(acquisition, capture, request) is Err(Assembly(_)))
  assert_eq(@resources.ledger_usage(ledger), after)
  let issuer = "original-native-file101"
  let request_scope = @publication_host.client_request_authority_scope_cid(
    request,
  )
  assert_false(issuer == request_scope)
  let prepare = (selected, recorded_at, issuer) => {
    @publication_host.prepare_client_keyed_declared_file_capture_plan(
      lookup,
      selected,
      retention,
      plan.declarations,
      recorded_at,
      0L,
      1000000,
      100000,
      100,
      issuer~,
    )
  }
  let planned_at = "2026-11-15T00:00:02.000Z"
  assert_true(prepare(foreign_request, planned_at, issuer) is Err(Assembly(_)))
  assert_true(prepare(request, "invalid", issuer) is Err(InvalidObservation))
  assert_true(prepare(request, planned_at, "") is Err(InvalidObservation))
  assert_eq(@resources.ledger_usage(ledger), after)
  assert_true(
    @publication_host.client_keyed_lookup_next_planned_row(lookup) is None,
  )
  match prepare(request, planned_at, issuer) {
    Ok(_) => ()
    Err(Assembly(reason)) => fail("declared File Content plan: " + reason)
    Err(LookupLimit(reason)) =>
      fail("declared File Content plan limit: " + reason)
    Err(Physical(issue)) =>
      fail("declared File Content plan: " + @debug.to_string(issue))
    Err(InvalidObservation) =>
      fail("declared File Content plan: invalid observation")
    Err(Wire(issue)) =>
      fail("declared File Content plan: " + @debug.to_string(issue))
    Err(_) => fail("declared File Content plan refused")
  }
  let identity = @publication_host.client_keyed_lookup_planned_request_identity(
    lookup,
  ).unwrap()
  assert_true(
    @publication_host.client_keyed_lookup_request_identity_matches(
      identity, lookup,
    ),
  )
  let (keys, _, _, _) = @publication_host.client_keyed_lookup_request_identity_parts(
    identity,
  )
  assert_eq(@publication.lookup_request_key_set_tuple_count(keys), Some(101))
  assert_true(
    @publication_host.client_keyed_lookup_next_planned_row(lookup) is Some(_),
  )
  let planned = @resources.ledger_usage(ledger)
  assert_eq(planned.attempts, after.attempts)
  assert_eq(planned.transferred_bytes, after.transferred_bytes)
  assert_true(prepare(request, planned_at, issuer) is Err(Assembly(_)))
  assert_eq(@resources.ledger_usage(ledger), planned)
  let occurrence = @publication_host.client_keyed_lookup_next_planned_row(
    lookup,
  ).unwrap()
  let content = @publication_host.client_keyed_lookup_planned_request(
    lookup, occurrence,
  ).unwrap()
  assert_eq(
    @publication_host.find_client_keyed_lookup_response(lookup, content).unwrap(),
    -1,
  )
  let parent_original = installed_effect_keyed_original(
    owner,
    plan.prepared,
    request,
  ).unwrap()
  let before_activation = @resources.ledger_usage(ledger)
  assert_true(
    @publication_host.prepare_client_keyed_native_activation(
      lookup, content, request, request_scope, planned_at, 0L, 1000000, 100000, 100,
    )
    is Err(Assembly("foreign_native_activation_issuer")),
  )
  assert_eq(@resources.ledger_usage(ledger), before_activation)
  let activation = @publication_host.prepare_client_keyed_native_activation(
    lookup, content, request, issuer, planned_at, 0L, 1000000, 100000, 100,
  ).unwrap()
  assert_eq(activation.issuer_id, issuer)
  assert_eq(activation.batch_count, 101)
  assert_eq(activation.batch_index, 0)
  assert_true(
    @publication_host.client_effect_keyed_native_activation_matches_file_declaration(
      activation,
      request,
      parent_original,
      plan.declarations[0],
    ),
  )
  let page_bytes = activation.reserved_wire_bytes.to_int()
  let content_read = match
    begin_installed_managed_effect_keyed_source_read(
      owner,
      keyed,
      content,
      plan.declarations[0],
      installed_keyed_row_limits(page_bytes, page_bytes, work),
    ) {
    Ok(read) => read
    Err(ForeignOriginal) =>
      fail("declared File101 managed Content original refused")
    Err(Acquisition(Source(KeyedLimit(reason)))) =>
      fail("declared File101 Content limit: " + reason)
    Err(_) => fail("declared File101 managed Content preparation refused")
  }
  let content_acquisition = installed_keyed_source_read_acquisition(
    content_read,
  ).unwrap()
  let before_content_match = @resources.ledger_usage(ledger)
  let content_matches = (candidate, compiled, definition) => {
    installed_keyed_source_read_request_matches(
      content_read, content_acquisition, candidate, content, compiled, definition,
    )
  }
  assert_true(content_matches(keyed, initial.compiled, initial.definition))
  let other_keyed = @publication_host.select_client_effect_single_keyed_acquisition(
      plan.prepared,
    )
    .unwrap()
    .unwrap()
  assert_false(physical_equal(keyed, other_keyed))
  assert_false(
    content_matches(other_keyed, initial.compiled, initial.definition),
  )
  let other_compiled = @publication_host.client_effect_allowed_keyed_run(
    initial.allowed,
    graph,
    initial.definition,
  ).unwrap()
  assert_false(physical_equal(other_compiled, initial.compiled))
  assert_false(content_matches(keyed, other_compiled, initial.definition))
  let same_wire = @publication.admit_publication_contract(
    "run_definition",
    @publication.publication_contract_json(initial.definition),
    10000,
    1000,
    64,
  ).unwrap()
  assert_false(content_matches(keyed, initial.compiled, same_wire))
  assert_eq(@resources.ledger_usage(ledger), before_content_match)
  retire_installed_keyed_source_read(content_read).unwrap()
  assert_false(content_matches(keyed, initial.compiled, initial.definition))
  let (unbound, _) = original_keyed_declaration_environment(
    relation_versions=false,
    listing_maximum=101L,
    listing_bytes=65536L,
  )
  assert_false(
    @publication_host.client_effect_keyed_native_activation_matches_file_declaration(
      activation, request, parent_original, unbound,
    ),
  )
  assert_false(
    @publication_host.client_effect_keyed_native_activation_matches_file_declaration(
      activation,
      foreign_request,
      parent_original,
      plan.declarations[0],
    ),
  )
  let activated = @resources.ledger_usage(ledger)
  assert_eq(activated.attempts, planned.attempts)
  assert_eq(activated.transferred_bytes, planned.transferred_bytes)
  @publication_host.stop_client_keyed_lookup_input(lookup)
  let mut finished = false
  for _ in 0..<10000 {
    if @publication_host.cleanup_client_keyed_lookup_input(lookup, 64).unwrap() {
      finished = true
      break
    }
  }
  assert_true(finished)
  let before_close = @resources.ledger_usage(ledger)
  assert_true(
    retire_installed_source_read(read)
    is Err(Acquisition(Evidence(UnverifiedTransport))),
  )
  assert_eq(observations.val, 1)
  assert_true(physical_equal(read.run.unwrap(), run))
  assert_eq(@resources.ledger_usage(ledger), before_close)
  stopped.val = true
  retire_installed_source_read(read).unwrap()
  retire_installed_source_read(read).unwrap()
  assert_eq(observations.val, 2)
  retire_installed_managed_run(owner).unwrap()
  let closed = @resources.ledger_usage(ledger)
  assert_eq(closed.reserved_retention_bytes, 0L)
  assert_eq(closed.reserved_execution_bytes, 0L)
  assert_eq(closed.live_reservations, 0)
  available
}

///|
#cfg(target="js")
fn check_declared_file101_live_reservation_slots(
  ledger : @resources.Ledger,
  slots : Int,
) -> Int raise {
  let reservations = []
  let mut refused = false
  for _ in 0..<=slots {
    match @resources.reserve_capacity(ledger, 0L, 0L) {
      Ok(reservation) => reservations.push(reservation)
      Err(RetentionLimit) => {
        refused = true
        break
      }
      Err(issue) => fail(@debug.to_string(issue))
    }
  }
  assert_true(refused)
  let available = reservations.length()
  assert_true(available > 0 && available < slots)
  let full = @resources.ledger_usage(ledger)
  assert_true(
    full.reserved_retention_bytes + full.held_bytes <
    @resources.ledger_limits(ledger).retained_bytes,
  )
  assert_true(
    @resources.reserve_capacity(ledger, 1L, 1L) is Err(RetentionLimit),
  )
  assert_eq(@resources.ledger_usage(ledger), full)
  @resources.settle_capacity(ledger, reservations.pop().unwrap()).unwrap()
  let exact = @resources.reserve_capacity(ledger, 1L, 1L).unwrap()
  @resources.settle_capacity(ledger, exact).unwrap()
  for reservation in reservations {
    @resources.settle_capacity(ledger, reservation).unwrap()
  }
  available
}
