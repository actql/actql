///|
// Exercise the retained Content prefix using the same Request constructor.
fn[I] prepare_test_model_serialization_prefix(
  owner : ClientRequestPreparation[I],
  input : I,
  request : @publication_host.ClientRequestIdentity,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  execution : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
  workspace : @execution.ExecutionCapacity?,
  query_time : @publication_host.ClientQueryTimePreparation?,
) -> Result[
  ClientInstalledManagedSerializationPreparation,
  ClientInstalledManagedRunIssue,
] {
  let graph = match owner.program_domain_compilation_inputs {
    Some(RequestModelCompilation(_, _, _, graph)) => graph
    _ => return Err(ForeignOriginal)
  }
  prepare_request_serialization_plan_owned(
    owner,
    input,
    request,
    compiled,
    definition,
    execution,
    measurement,
    workspace,
    Some(graph),
    query_time,
    None,
  )
}

///|
// The real Effect compiler/borrower precedes Model Graph construction. No
// Graph, Model Plan or Scope is constructed to manufacture these inputs.
fn request_effect_model_graph_inputs(
  current~ : () -> Bool = () => true,
) -> (
  ClientRequestPreparation[Array[Int32]],
  Array[Int32],
  @publication_host.PreparedClientEffectComputation,
  @resources.PreparationBodyBorrow[
    @publication_host.PreparedClientEffectComputation,
  ],
  @publication_host.ClientInferOccurrence,
  @environment.ModelExecutionContract,
) raise {
  let (environment, document) = effect_model_plan_source()
  let initial = @resources.add_ledger_limits(
    client_local_preparation_initial_limits(client_local_resource_policy()).unwrap(),
    effect_model_plan_limits,
  ).unwrap()
  let (parent, child, _, input) = registration_parent_fixture(
    current~,
    text=document,
    environment=Some(environment),
    effect_limits=Some(
      @publication_host.client_standard_effect_computation_limits(),
    ),
    initial_limits=Some(initial),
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
  let holder = borrow_request_effect_plan_input(parent, input).unwrap()
  let occurrence = @publication_host.prepared_client_effect_infer_occurrence(
    prepared,
  ).unwrap()
  let wire =
    #|{"backoff_contract_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","default_publication":"outcomes","max_attempts_per_slot":2,"max_total_attempts":4,"max_total_cost_units":0,"max_total_duration_ms":1000,"max_total_token_reservation":128,"max_total_wire_bytes":2048,"media_input_contracts":{},"model_task_contract_cid":"sha256:cfb4c49389dd5ecbcd97d4b60276549dcf6fd2ce62584707b5c661d94dce4560","retry_classification_contract_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","self_cid":"sha256:564c77f8cde8da49fda0b61b072ddce8ee598116eada536c71d27457f1b478da","version":"actql-model-execution-contract/0.1"}
  let execution = @publication_host.read_client_infer_occurrence_model_execution(
    occurrence,
    @utf8.encode(wire),
    "sha256:564c77f8cde8da49fda0b61b072ddce8ee598116eada536c71d27457f1b478da",
    { max_bytes: 10000, max_nodes: 1000, max_depth: 30, max_members: 1000, },
    100000,
  ).unwrap()
  (parent, input, prepared, holder, occurrence, execution)
}

///|
test "Effect Model Graph grows its same Request before measuring and issuing the original component" {
  let (parent, input, prepared, holder, occurrence, execution) = request_effect_model_graph_inputs()
  let capacity = parent.effect_capacity.unwrap()
  let ledger = parent.ledger
  let before = @resources.preparation_capacity_working_extents(capacity, input).unwrap()
  let graph = prepare_request_model_graph(
    parent,
    input,
    occurrence,
    execution,
    request_program_module_contracts(),
    manifests=request_program_module_manifests(),
    compilation_limits=@publication_host.client_standard_pure_compilation_limits(),
  )
  let after = @resources.preparation_capacity_working_extents(capacity, input).unwrap()
  assert_true(after.0 > before.0 && after.1 > before.1)
  assert_true(physical_equal(parent.effect_capacity.unwrap(), capacity))
  assert_true(physical_equal(parent.ledger, ledger))
  assert_true(physical_equal(parent.compiled_effect.unwrap(), prepared))
  assert_true(
    parent.compiled_program is None && parent.program_capacity is None,
  )
  assert_true(parent.phase == EffectPlanReserved)
  assert_true(
    @publication_host.client_infer_occurrence_matches_plan(occurrence, graph),
  )
  assert_true(
    parent.program_domain_compilation_inputs
    is Some(RequestModelGraph(_, _, _, original)) &&
    physical_equal(original, graph),
  )
  assert_false(@resources.return_preparation_body_borrow(holder).unwrap())
  abort_request_preparation_after_cleanup(parent).unwrap()
  assert_eq(@resources.ledger_usage(ledger).held_bytes, 0L)
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
}

///|
test "Effect Model Graph refuses current loss before each constructor and retains the same failed child" {
  for denied in [1, 2] {
    let armed = Ref(false)
    let calls = Ref(0)
    let (parent, input, _, holder, occurrence, execution) = request_effect_model_graph_inputs(current=() => {
        if !armed.val {
          return true
        }
        calls.val += 1
        calls.val != denied
      },
    )
    let capacity = parent.effect_capacity.unwrap()
    armed.val = true
    assert_true(
      (Ok(
        prepare_request_model_graph(
          parent,
          input,
          occurrence,
          execution,
          request_program_module_contracts(),
          manifests=request_program_module_manifests(),
          compilation_limits=@publication_host.client_standard_pure_compilation_limits(),
        ),
      ) catch {
        issue => Err(issue)
      })
      is Err(Preparation(Capacity(_))),
    )
    assert_true(parent.phase == EffectBodyFailed)
    assert_true(physical_equal(parent.effect_capacity.unwrap(), capacity))
    assert_true(parent.program_domain_quote is Some(_))
    if denied == 1 {
      assert_true(parent.program_domain_compilation_inputs is None)
    } else {
      assert_true(
        parent.program_domain_compilation_inputs
        is Some(RequestModelGraphConstruction(_, _, _, _)),
      )
    }
    armed.val = false
    assert_false(@resources.return_preparation_body_borrow(holder).unwrap())
    abort_request_preparation_after_cleanup(parent).unwrap()
    assert_true(parent.program_domain_compilation_inputs is None)
    assert_eq(@resources.ledger_usage(parent.ledger).held_bytes, 0L)
  }
}

///|
test "Effect Model Graph refuses another original occurrence without debiting its Request" {
  let (parent, input, _, holder, _, _) = request_effect_model_graph_inputs()
  let (foreign, _, _, foreign_holder, occurrence, execution) = request_effect_model_graph_inputs()
  let before = request_preparation_accounting(parent)
  assert_true(
    (Ok(
      prepare_request_model_graph(
        parent,
        input,
        occurrence,
        execution,
        request_program_module_contracts(),
        manifests=request_program_module_manifests(),
        compilation_limits=@publication_host.client_standard_pure_compilation_limits(),
      ),
    ) catch {
      issue => Err(issue)
    })
    is Err(Preparation(ForeignOriginal)),
  )
  assert_eq(request_preparation_accounting(parent), before)
  assert_true(parent.program_domain_compilation_inputs is None)
  assert_false(@resources.return_preparation_body_borrow(holder).unwrap())
  abort_request_preparation_after_cleanup(parent).unwrap()
  assert_false(
    @resources.return_preparation_body_borrow(foreign_holder).unwrap(),
  )
  abort_request_preparation_after_cleanup(foreign).unwrap()
}

///|
test "Effect Model Graph transfers its same component to Scope and clears only the adopted Request alias" {
  let (parent, input, prepared, holder, occurrence, execution) = request_effect_model_graph_inputs()
  let graph = prepare_request_model_graph(
    parent,
    input,
    occurrence,
    execution,
    request_program_module_contracts(),
    manifests=request_program_module_manifests(),
    compilation_limits=@publication_host.client_standard_pure_compilation_limits(),
  )
  let compilation = @publication_host.issue_prepared_client_effect_compilation(
    prepared,
    request_program_module_manifests(),
    @publication_host.client_standard_values_sequence_limits(),
    1000,
    10000,
    1000000,
    100000,
    100,
    infer=Some(graph),
    source_free_policy=None,
  ).unwrap()
  let allowed = @publication_host.issue_client_effect_allowed_run(
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2027-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = @publication_host.issue_client_effect_run_definition(
    allowed, "Model-plan", "same-original", "2026-10-26T00:00:00.000Z", "2027-01-01T00:00:00.000Z",
  ).unwrap()
  let compiled = @publication_host.client_effect_allowed_infer_run_with_policy_body(
    allowed,
    Some(
      "sha256:470e10d347bfe887c4a91d9f616b01b3e1aba211a2fd2ba20ebf63d136543563",
    ),
    Some(
      "{\"classification\":\"unknown\",\"source_data_policy_cids\":[],\"source_response_policy_cids\":[],\"unknown_provenance\":true,\"version\":\"actql-effective-data-policy/0.1\"}",
    ),
    10000,
    1000,
    20,
  ).unwrap()
  let model = prepare_installed_effect_model_demand(
    prepared, compiled, compilation, definition, occurrence, graph, effect_model_plan_limits,
    500L, 700L, 20, 20, 20,
  ).unwrap()
  let request = @publication_host.prepare_client_effect_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "effect-graph-original",
    "sha256:" + "b".repeat(64),
  ).unwrap()
  let plan = effect_model_plan_fixture(
    prepared,
    request,
    request_program_module_contracts(),
    model,
    Ref(0),
  )
  let scope = prepare_request_effect_model_read_scope(parent, input, plan).unwrap()
  assert_true(
    parent.program_domain_compilation_inputs
    is Some(RequestModelGraph(_, _, _, original)) &&
    physical_equal(original, graph),
  )
  complete_request_effect_preparation(parent, input, plan).unwrap()
  @resources.return_preparation_body_borrow(holder).unwrap() |> ignore
  let run = begin_request_effect_model_managed_run(parent, request, scope).unwrap()
  assert_true(parent.program_domain_compilation_inputs is None)
  assert_true(parent.program_domain_quote is None)
  assert_true(physical_equal(plan.model.unwrap().graph, graph))
  assert_true(
    @publication_host.finish_client_model_read_scope(
      scope, compiled, definition, graph, true,
    ).unwrap(),
  )
  retire_installed_managed_run(run).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
  assert_eq(@resources.ledger_usage(parent.ledger).held_bytes, 0L)
}

///|
// Reuse the existing independent execution-contract vector, without issuing
// a Graph before the Request's new construction reservation.
fn request_model_graph_inputs(
  prepared : @publication_host.PreparedClientProgram,
  selected~ : @publication_host.ClientInferOccurrence? = None,
) -> (
  @publication_host.ClientInferOccurrence,
  @environment.ModelExecutionContract,
) {
  let occurrence = match selected {
    Some(original) => original
    None =>
      @publication_host.prepared_client_composed_infer_occurrence(prepared).unwrap()
  }
  let execution_wire =
    #|{"backoff_contract_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","default_publication":"outcomes","max_attempts_per_slot":2,"max_total_attempts":4,"max_total_cost_units":0,"max_total_duration_ms":1000,"max_total_token_reservation":128,"max_total_wire_bytes":2048,"media_input_contracts":{},"model_task_contract_cid":"sha256:cfb4c49389dd5ecbcd97d4b60276549dcf6fd2ce62584707b5c661d94dce4560","retry_classification_contract_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","self_cid":"sha256:564c77f8cde8da49fda0b61b072ddce8ee598116eada536c71d27457f1b478da","version":"actql-model-execution-contract/0.1"}
  let execution = @publication_host.read_client_infer_occurrence_model_execution(
    occurrence,
    @utf8.encode(execution_wire),
    "sha256:564c77f8cde8da49fda0b61b072ddce8ee598116eada536c71d27457f1b478da",
    { max_bytes: 10000, max_nodes: 1000, max_depth: 30, max_members: 1000, },
    100000,
  ).unwrap()
  (occurrence, execution)
}

///|
test "Model Graph keeps the same Request capacity and original through sourcefree or two-capture compilation" {
  for captured in [false, true] {
    let (parent, input, prepared) = request_model_input_fixture(captured~)
    let holder = borrow_request_model_plan_input(parent, input).unwrap()
    let (occurrence, execution) = request_model_graph_inputs(prepared)
    let contracts = request_program_module_contracts()
    let manifests = request_program_module_manifests()
    let limits = @publication_host.client_standard_pure_compilation_limits()
    let capacity = parent.program_capacity.unwrap()
    let before = @resources.preparation_capacity_working_extents(
      capacity, input,
    ).unwrap()
    let graph = prepare_request_model_graph(
      parent,
      input,
      occurrence,
      execution,
      contracts,
      manifests~,
      compilation_limits=limits,
    )
    assert_true(
      @publication_host.client_infer_occurrence_matches_plan(occurrence, graph),
    )
    let after = @resources.preparation_capacity_working_extents(capacity, input).unwrap()
    assert_true(after.0 > before.0 && after.1 > before.1)
    assert_true(
      parent.program_domain_compilation_inputs
      is Some(RequestModelGraph(_, _, _, original)) &&
      physical_equal(original, graph),
    )
    assert_true(
      (Ok(
        prepare_request_model_graph(
          parent,
          input,
          occurrence,
          execution,
          contracts,
          manifests~,
          compilation_limits=limits,
        ),
      ) catch {
        issue => Err(issue)
      })
      is Err(Preparation(ForeignOriginal)),
    )
    assert_eq(
      @resources.preparation_capacity_working_extents(capacity, input).unwrap(),
      after,
    )
    let compilation = prepare_request_model_compilation(
      parent,
      input,
      graph,
      contracts,
      manifests~,
      compilation_limits=limits,
      model_content_policy_wire=None,
    )
    let components = @publication_host.client_task_compilation_infers(
      compilation,
    )
    assert_eq(components.length(), 1)
    assert_true(physical_equal(components[0], graph))
    assert_true(physical_equal(parent.program_capacity.unwrap(), capacity))
    assert_false(@resources.return_preparation_body_borrow(holder).unwrap())
    abort_request_preparation_after_cleanup(parent).unwrap()
    assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
  }
}

///|
test "Model Graph original-current refusal leaves no component and retains same Request cleanup" {
  let armed = Ref(false)
  let calls = Ref(0)
  let (parent, input, prepared) = request_model_input_fixture(current=() => {
    if armed.val {
      calls.val += 1
      false
    } else {
      true
    }
  })
  let holder = borrow_request_model_plan_input(parent, input).unwrap()
  let (occurrence, execution) = request_model_graph_inputs(prepared)
  let contracts = request_program_module_contracts()
  let before = request_preparation_accounting(parent)
  armed.val = true
  assert_true(
    (Ok(
      prepare_request_model_graph(
        parent,
        input,
        occurrence,
        execution,
        contracts,
        manifests=request_program_module_manifests(),
        compilation_limits=@publication_host.client_standard_pure_compilation_limits(),
      ),
    ) catch {
      issue => Err(issue)
    })
    is Err(Preparation(Capacity(_))),
  )
  armed.val = false
  assert_true(
    calls.val > 0 &&
    parent.phase == ProgramBodyFailed &&
    parent.program_domain_compilation_inputs is None &&
    parent.program_compilation is None,
  )
  assert_eq(request_preparation_accounting(parent), before)
  assert_false(@resources.return_preparation_body_borrow(holder).unwrap())
  abort_request_preparation_after_cleanup(parent).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}

///|
test "Model Graph retains its already backed original preparation through refused issuer reservation on the same Request" {
  let armed = Ref(false)
  let selected : Ref[ClientRequestPreparation[Array[Int32]]?] = Ref(None)
  let (parent, input, prepared) = request_model_input_fixture(current=() => {
    if armed.val &&
      selected.val is Some(owner) &&
      owner.program_domain_compilation_inputs
      is Some(RequestModelGraphConstruction(_, _, _, _)) {
      false
    } else {
      true
    }
  })
  selected.val = Some(parent)
  let holder = borrow_request_model_plan_input(parent, input).unwrap()
  let (occurrence, execution) = request_model_graph_inputs(prepared)
  let before = @resources.preparation_capacity_working_extents(
    parent.program_capacity.unwrap(),
    input,
  ).unwrap()
  armed.val = true
  assert_true(
    (Ok(
      prepare_request_model_graph(
        parent,
        input,
        occurrence,
        execution,
        request_program_module_contracts(),
        manifests=request_program_module_manifests(),
        compilation_limits=@publication_host.client_standard_pure_compilation_limits(),
      ),
    ) catch {
      issue => Err(issue)
    })
    is Err(Preparation(Capacity(_))),
  )
  armed.val = false
  assert_true(
    parent.phase == ProgramBodyFailed &&
    parent.program_domain_compilation_inputs
    is Some(RequestModelGraphConstruction(_, _, _, _)) &&
    parent.program_compilation is None,
  )
  let after = @resources.preparation_capacity_working_extents(
    parent.program_capacity.unwrap(),
    input,
  ).unwrap()
  assert_true(after.0 > before.0 && after.1 > before.1)
  assert_false(@resources.return_preparation_body_borrow(holder).unwrap())
  abort_request_preparation_after_cleanup(parent).unwrap()
  assert_true(parent.program_domain_compilation_inputs is None)
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}

///|
test "same Request retains Content component before the original serialized Model Graph constructor" {
  let (parent, input, prepared) = request_model_input_fixture(
    with_serialization=true,
  )
  let holder = borrow_request_model_plan_input(parent, input).unwrap()
  let contracts = request_program_module_contracts()
  let manifests = request_program_module_manifests()
  let compilation_limits = @publication_host.client_standard_pure_compilation_limits()
  let capacity = parent.program_capacity.unwrap()
  let component = prepare_request_serialization_graph(
    parent,
    input,
    0,
    2,
    request_graph_policy_cid,
    request_graph_policy_wire,
    1,
    128,
    false,
    contracts,
    manifests~,
    compilation_limits~,
  )
  assert_true(parent.phase == ModelPlanReserved)
  let (occurrence, execution) = request_model_graph_inputs(prepared)
  let before = @resources.preparation_capacity_working_extents(capacity, input).unwrap()
  let graph = prepare_request_model_graph(
    parent,
    input,
    occurrence,
    execution,
    contracts,
    manifests~,
    compilation_limits~,
    serialization=Some(component),
  )
  let after = @resources.preparation_capacity_working_extents(capacity, input).unwrap()
  assert_true(after.0 > before.0 && after.1 > before.1)
  assert_true(physical_equal(graph.serialization.unwrap(), component))
  assert_true(
    parent.program_domain_compilation_inputs
    is Some(RequestModelGraph(_, _, _, original)) &&
    physical_equal(original, graph),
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
  assert_true(
    physical_equal(
      @publication_host.client_task_compilation_infers(compilation)[0],
      graph,
    ),
  )
  assert_true(
    physical_equal(
      @publication_host.client_task_compilation_serialization(compilation).unwrap(),
      component,
    ),
  )
  assert_false(@resources.return_preparation_body_borrow(holder).unwrap())
  abort_request_preparation_after_cleanup(parent).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}

///|
test "same Request serialized Model Graph current refusal retains its original Content construction for abort" {
  let armed = Ref(false)
  let selected : Ref[ClientRequestPreparation[Array[Int32]]?] = Ref(None)
  let (parent, input, prepared) = request_model_input_fixture(
    with_serialization=true,
    current=() => {
      !armed.val ||
      !(selected.val is Some(owner) &&
      owner.program_domain_compilation_inputs
      is Some(RequestModelGraphConstruction(_, _, _, _)))
    },
  )
  selected.val = Some(parent)
  let holder = borrow_request_model_plan_input(parent, input).unwrap()
  let contracts = request_program_module_contracts()
  let manifests = request_program_module_manifests()
  let compilation_limits = @publication_host.client_standard_pure_compilation_limits()
  let component = prepare_request_serialization_graph(
    parent,
    input,
    0,
    2,
    request_graph_policy_cid,
    request_graph_policy_wire,
    1,
    128,
    false,
    contracts,
    manifests~,
    compilation_limits~,
  )
  let (occurrence, execution) = request_model_graph_inputs(prepared)
  armed.val = true
  assert_true(
    (Ok(
      prepare_request_model_graph(
        parent,
        input,
        occurrence,
        execution,
        contracts,
        manifests~,
        compilation_limits~,
        serialization=Some(component),
      ),
    ) catch {
      issue => Err(issue)
    })
    is Err(Preparation(Capacity(_))),
  )
  armed.val = false
  assert_true(
    parent.phase == ProgramBodyFailed &&
    parent.program_domain_compilation_inputs
    is Some(RequestModelGraphConstruction(_, _, _, _)),
  )
  assert_false(@resources.return_preparation_body_borrow(holder).unwrap())
  abort_request_preparation_after_cleanup(parent).unwrap()
  assert_true(parent.program_domain_compilation_inputs is None)
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}

///|
// Real Request/Graph/compiler/Scope/prefix owners. Resource admission and the
// module factory remain explicit component ports, not a physical Model call.
priv struct RequestSerializedModelFixture {
  parent : ClientRequestPreparation[Array[Int32]]
  input : Array[Int32]
  prepared : @publication_host.PreparedClientProgram
  holder : @resources.PreparationBodyBorrow[
    @publication_host.PreparedClientProgram,
  ]
  contracts : ClientInstalledSequenceContracts
  occurrence : @publication_host.ClientInferOccurrence
  graph : @publication_host.ClientInferPlanGraph
  compilation : @publication_host.ClientTaskCompilation
  compiled : @publication_host.ClientCompiledRun
  definition : @publication.PublicationContract
  request : @publication_host.ClientRequestIdentity
  declaration : @row_source_host.RowDeclaration?
}

///|
fn request_serialized_model_fixture(
  current~ : () -> Bool = () => true,
  single_capture~ : Bool = false,
  two_captures~ : Bool = false,
  serialized~ : Bool = true,
  nonterminal~ : Bool = false,
  authored~ : String? = None,
  source_declaration~ : @row_source_host.RowDeclaration? = None,
  model_content_policy_wire~ : String? = None,
) -> RequestSerializedModelFixture raise {
  let declaration = if single_capture || two_captures {
    Some(
      match source_declaration {
        Some(original) => original
        None => request_model_module_declaration()
      },
    )
  } else {
    None
  }
  let (parent, input, prepared) = request_model_input_fixture(
    with_serialization=serialized,
    authored~,
    captured=two_captures,
    single_capture~,
    nonterminal~,
    current~,
    declaration~,
  )
  let holder = borrow_request_model_plan_input(parent, input).unwrap()
  @resources.configure_quantities(parent.ledger, {
    tokens: 128L,
    cost_units: 0L,
    duration_ms: 1000L,
  }).unwrap()
  let contracts = request_program_module_contracts()
  let manifests = request_program_module_manifests()
  let compilation_limits = @publication_host.client_standard_pure_compilation_limits()
  let component = if !serialized {
    None
  } else {
    guard @publication_host.prepared_client_serialization_occurrences(prepared)
      is [(task, step)] else {
      fail("one checked serialization in the Model fixture")
    }
    Some(
      if single_capture {
        prepare_request_acquired_serialization_graph(
          parent,
          input,
          task,
          step,
          1,
          128,
          false,
          contracts,
          manifests~,
          compilation_limits~,
        )
      } else {
        prepare_request_serialization_graph(
          parent,
          input,
          task,
          step,
          request_graph_policy_cid,
          request_graph_policy_wire,
          1,
          128,
          false,
          contracts,
          manifests~,
          compilation_limits~,
        )
      },
    )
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
    serialization=component,
  )
  let compilation = prepare_request_model_compilation(
    parent,
    input,
    graph,
    contracts,
    manifests~,
    compilation_limits~,
    model_content_policy_wire~,
  )
  let compiled = @publication_host.issue_client_task_compiled_run(
    prepared,
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2027-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = @publication_host.issue_client_compiled_run_definition(
    compiled, "serialized-model", "same-original", "2026-10-31T00:00:00.000Z", "2027-01-01T00:00:00.000Z",
  ).unwrap()
  let request = @publication_host.prepare_source_free_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "serialized-model",
  ).unwrap()
  {
    parent,
    input,
    prepared,
    holder,
    contracts,
    occurrence,
    graph,
    compilation,
    compiled,
    definition,
    request,
    declaration,
  }
}

///|
let request_model_terminal_content_document =
  #|{"version":"actql/0.1","id":"request-model-terminal-content","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false},"text":{"type":"string","nullable":true}},"rows":[{"id":1,"text":"hello"}]},"as":"seed"},{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"classified"},{"serialize":{"format":"jsonl","fields":["outcome"],"name":"one.jsonl","preserve_order":true,"bounds":{"max_rows":1,"max_bytes":512}},"as":"attachment"}],"results":{"answer":{"from":"attachment","fields":["name","content","media_type","size_bytes","row_count"]}}}],"results":{"answer":{"from":{"stage":"main","result":"answer"}}}}

///|
test "source-free Model and terminal Content admit the same Request and reject missing custody" {
  let ports : ClientTerminalModelContentPorts = {
    physical: {
      cancel: () => true,
      stopped: () => true,
      cleanup: () => Ok(true),
    },
    retain: (_, _) => abort("unexpected Content start in preparation"),
  }
  for terminal_content in [None, Some(ports)] {
    let f = request_serialized_model_fixture(
      serialized=false,
      authored=Some(request_model_terminal_content_document),
      model_content_policy_wire=Some(request_graph_policy_wire),
    )
    assert_true(terminal_model_content_component(f.compilation) is Some(_))
    let original = @publication_host.client_compiled_run_terminal_model_content(
      f.compiled,
    )
    assert_true(
      measure_recovered_model_layout(f.prepared, [f.graph], original) is Some(_),
    )
    let prepared = Ok(
      prepare_request_model_source_free_module(
        f.parent,
        f.input,
        f.request,
        f.compiled,
        f.definition,
        f.compilation,
        f.contracts,
        true,
        0,
        _ => [],
        terminal_content~,
        components_factory=model_input_fixture_component,
      ),
    ) catch {
      issue => Err(issue)
    }
    match (terminal_content, prepared) {
      (None, Err(Preparation(ForeignOriginal) as refused)) => {
        assert_eq(refused.model_module_preparation_refusal(), None)
        assert_true(f.parent.program_source_free is None)
      }
      (Some(_), Ok(selected)) => {
        assert_true(
          f.parent.program_source_free is Some(owner) &&
          physical_equal(owner, selected),
        )
        assert_true(selected.model_local_requirements(f.prepared) is Some(_))
      }
      (_, Err(_)) => fail("unexpected Content module refusal")
      _ => fail("terminal Content accepted without custody")
    }
    assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
    abort_request_preparation_after_cleanup(f.parent).unwrap()
    assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)
  }
  let unsupported : ClientRequestProgramPlanIssue = Installed(Unsupported)
  assert_eq(
    unsupported.model_module_preparation_refusal(),
    Some(("ClientProgramUnsupported", "implementation_limit")),
  )
  for
    pending in (
      [
        Installed(CleanupPending),
        Installed(InsufficientCapacity),
        Preparation(Policy),
        Preparation(Capacity(Resource(ExecutionLimit))),
      ] : Array[ClientRequestProgramPlanIssue]) {
    assert_eq(pending.model_module_preparation_refusal(), None)
  }
}

///|
test "one acquired serialized Model retains its original Query module and prefix before same Request Scope" {
  let f = request_serialized_model_fixture(single_capture=true)
  let (content_task, content_step) = @publication_host.client_infer_input_content_coordinates(
    f.occurrence,
  ).unwrap()
  let checked = @publication_host.prepared_client_graph(f.prepared)
  assert_eq(
    @strategy.graph_stage_operation_task(checked, 1, content_step),
    Some(content_task),
  )
  assert_true(content_task != 1)
  assert_eq(
    (content_task, content_step),
    (f.graph.serialization.unwrap().task, f.graph.serialization.unwrap().step),
  )
  assert_eq(
    @publication_host.prepared_client_captured_prefix_count(f.prepared),
    1,
  )
  assert_eq(
    @strategy.graph_captured_prefix(
      @publication_host.prepared_client_graph(f.prepared),
    ),
    1,
  )
  let (_, execution, measurement) = client_local_execution_limits(max_rows=1)
  let prefix = prepare_test_model_serialization_prefix(
    f.parent,
    f.input,
    f.request,
    f.compiled,
    f.definition,
    execution,
    measurement,
    None,
    None,
  ).unwrap()
  let calls = Ref(0)
  let original = prepare_request_model_capture_module(
    f.parent,
    f.input,
    f.request,
    f.compiled,
    f.definition,
    f.compilation,
    model_module_fixture_sources(
      f.parent,
      f.input,
      f.contracts,
      [f.declaration.unwrap()],
      original_row_query_contract_fixture,
      original_row_evidence_contract_fixture,
      None,
      None,
      [],
    ),
    [4096L],
    [2048L],
    f.contracts,
    true,
    0,
    _ => {
      calls.val += 1
      []
    },
    components_factory=model_input_fixture_component,
  )
  assert_eq(calls.val, 1)
  assert_eq(original.captures.length(), 1)
  let capture = original.captures[0]
  let acquisition = capture.acquisition.unwrap()
  assert_true(
    physical_equal(
      capture.requirement,
      @row_source_host.row_acquisition_requirement(acquisition),
    ),
  )
  assert_true(
    @publication_host.client_query_requirement_matches_program(
      f.prepared,
      0,
      0,
      capture.requirement,
    ),
  )
  let plan = prepare_installed_mock_model_capture_plan_binding(
    original,
    f.compiled,
    f.definition,
    f.occurrence,
    f.graph,
    effect_model_plan_limits,
    500L,
    700L,
    20,
    20,
    20,
    content_prefix=Some(prefix),
  ).unwrap()
  let scope = prepare_request_model_read_scope(f.parent, f.input, plan).unwrap()
  complete_request_model_preparation(f.parent, f.input, plan).unwrap()
  assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
  let run = begin_request_model_managed_run(f.parent, f.request, scope).unwrap()
  assert_true(
    run.captured_preparation is Some(same) && physical_equal(same, original),
  )
  assert_true(
    @publication_host.finish_client_model_read_scope(
      scope,
      f.compiled,
      f.definition,
      f.graph,
      true,
    ).unwrap(),
  )
  assert_true(
    cleanup_installed_managed_serialization_prefix(run, prefix).unwrap(),
  )
  retire_installed_managed_run(run).unwrap()
  assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)
}

///|
test "a supplied Values stage keeps its original Model and terminal Content through Request adoption" {
  let document =
    #|{"version":"actql/0.1","id":"values-two-stage-model-result","stages":[{"id":"seed","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false},"text":{"type":"string","nullable":false},"original":{"type":"string","nullable":false}},"rows":[{"id":"original-text","text":"first","original":"first"}]},"as":"values"}],"results":{"rows":{"from":"values","fields":["id","text","original"]}}},{"id":"main","inputs":{"seed":{"result":{"stage":"seed","result":"rows"}}},"steps":[{"from":"seed","filter":"original = text","as":"input"},{"assert_rows":{"unique_by":["id"]},"as":"unique"},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"inferred"},{"serialize":{"format":"jsonl","fields":["outcome"],"name":"one.jsonl","preserve_order":true,"bounds":{"max_rows":1,"max_bytes":512}},"as":"attachment"}],"results":{"answer":{"from":"attachment","fields":["name","content","media_type","size_bytes","row_count"]}}}],"results":{"answer":{"from":{"stage":"main","result":"answer"}}}}
  let f = request_serialized_model_fixture(
    serialized=false,
    authored=Some(document),
    model_content_policy_wire=Some(request_graph_policy_wire),
  )
  let (slot, original, _) = @publication_host.client_compiled_run_terminal_model_content(
    f.compiled,
  ).unwrap()
  assert_eq(slot, 0)
  assert_true(physical_equal(original, f.graph))
  let checked = @publication_host.prepared_client_graph(f.prepared)
  let task = @strategy.graph_stage_operation_task(checked, 1, 2).unwrap()
  assert_eq(
    @publication_host.client_infer_occurrence_coordinates(f.occurrence),
    (task, 1, 2),
  )
  assert_true(
    @strategy.graph_task_interval(checked, task).unwrap().execution is ModelTask,
  )
  let ports : ClientTerminalModelContentPorts = {
    physical: {
      cancel: () => true,
      stopped: () => true,
      cleanup: () => Ok(true),
    },
    retain: (_, _) => abort("unexpected Content start in preparation"),
  }
  let selected = prepare_request_model_source_free_module(
    f.parent,
    f.input,
    f.request,
    f.compiled,
    f.definition,
    f.compilation,
    f.contracts,
    true,
    0,
    _ => [],
    terminal_content=Some(ports),
    components_factory=model_input_fixture_component,
  )
  assert_true(selected.model_local_requirements(f.prepared) is Some(_))
  assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
  abort_request_preparation_after_cleanup(f.parent).unwrap()
  assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)
}

///|
test "a later Join retains its original Values and selected Model through Request adoption" {
  assert_join_selected_model_input(false)
}

///|
test "a selected Model reads its original nonadjacent input zero" {
  assert_join_selected_model_input(true)
}

///|
test "a checked serializer keeps its nonadjacent input zero" {
  let (environment, _) = effect_model_plan_source()
  let authored =
    #|{"version":"actql/0.1","id":"original-nonadjacent-serializer","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false},"text":{"type":"string","nullable":false}},"rows":[{"id":1,"text":"original"}]},"as":"seed"},{"from":"seed","select":["id"],"as":"projected"},{"from":"seed","serialize":{"format":"jsonl","fields":["text"],"name":"one.jsonl","preserve_order":true,"bounds":{"max_rows":1,"max_bytes":128}},"as":"attachment"}],"results":{"rows":{"from":"projected","fields":["id"]},"content":{"from":"attachment","fields":["name","content","media_type","size_bytes","row_count"]}}}],"results":{"rows":{"from":{"stage":"main","result":"rows"}},"content":{"from":{"stage":"main","result":"content"}}}}
  let prepared = @publication_host.prepare_effect_free_client_program(
    authored,
    Json,
    environment,
    None,
    @publication_host.client_standard_program_preparation_limits(),
  ).unwrap()
  let (task, step) = @publication_host.prepared_client_serialization_occurrences(
      prepared,
    )[0]
  assert_eq(step, 2)
  let barrier = @publication_host.prepare_client_serialization(
    prepared,
    task,
    step,
    max_work=10000,
  ).unwrap()
  assert_true(
    @pipeline.serialization_order_input(@lower.serialization_order(barrier))
    is @pipeline.Step(0),
  )
  let contracts = request_program_module_contracts()
  let prefix = prepare_client_serialization_prefix(
    prepared,
    task,
    step,
    contracts,
    contracts.original.values_body,
    contracts.original.fragment_body,
    contracts.original.ordered_body,
  ).unwrap()
  assert_eq(@execution.generated_sequence_step_count(prefix), 1)
  assert_eq(@execution.generated_sequence_step_index_at(prefix, 0), Some(0))
}

///|
fn assert_join_selected_model_input(nonadjacent : Bool) -> Unit raise {
  let original =
    #|{"version":"actql/0.1","id":"f20-14-i-m1-w0","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false},"text":{"type":"string","nullable":false}},"rows":[{"id":"one","text":"first"}]},"as":"seed"},{"values":{"schema":{"id":{"type":"string","nullable":false},"label":{"type":"string","nullable":false}},"rows":[{"id":"one","label":"matched"}]},"as":"labels"},{"from":"seed","assert_rows":{"unique_by":["id"]},"as":"keyed"},{"from":"keyed","infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"inferred"},{"from":"inferred","join":{"with":"labels","kind":"inner","cardinality":"one_to_one","on":[{"left":"id","right":"id"}],"select":{"outcome":"left.outcome","label":"right.label"}},"as":"joined"},{"from":"joined","select":["outcome","label"],"as":"projected"}],"results":{"answer":{"from":"projected","fields":["outcome","label"]}}}],"results":{"answer":{"from":{"stage":"main","result":"answer"}}}}
  let document = if nonadjacent {
    original
    .replace(
      old="\"stages\":[",
      new=(
        #|"stages":[{"id":"earlier","inputs":{},"steps":[{"values":{"schema":{"prior":{"type":"number","nullable":false}},"rows":[{"prior":1}]},"as":"prior"}],"results":{"prior":{"from":"prior","fields":["prior"]}}},
      ),
    )
    .replace(
      old="\"results\":{\"answer\":{\"from\":{\"stage\":\"main\"",
      new=(
        #|"results":{"earlier":{"from":{"stage":"earlier","result":"prior"}},"answer":{"from":{"stage":"main"
      ),
    )
    .replace(
      old="{\"from\":\"keyed\",\"infer\"",
      new="{\"from\":\"labels\",\"select\":[\"id\",\"label\"],\"as\":\"projected_labels\"},{\"from\":\"keyed\",\"infer\"",
    )
    .replace(old="\"with\":\"labels\"", new="\"with\":\"projected_labels\"")
  } else {
    original
  }
  let f = request_serialized_model_fixture(
    serialized=false,
    authored=Some(document),
  )
  let model_step = if nonadjacent { 4 } else { 3 }
  let stage = if nonadjacent { 1 } else { 0 }
  let model_task = model_step + stage
  assert_eq(
    @publication_host.client_infer_occurrence_coordinates(f.occurrence),
    (model_task, stage, model_step),
  )
  let checked = @publication_host.prepared_client_graph(f.prepared)
  let producers = []
  for index in 0..<@strategy.graph_data_count(checked) {
    let edge = @strategy.graph_data_at(checked, index).unwrap()
    if @strategy.data_edge_consumer(edge) == model_task + 1 {
      producers.push(@strategy.data_edge_producer(edge))
    }
  }
  assert_eq(producers, [model_task, if nonadjacent { 4 } else { 1 }])
  let selected = prepare_request_model_source_free_module(
    f.parent,
    f.input,
    f.request,
    f.compiled,
    f.definition,
    f.compilation,
    f.contracts,
    true,
    0,
    _ => [],
    terminal_content=None,
    components_factory=model_input_fixture_component,
  )
  assert_true(selected.model_local_requirements(f.prepared) is Some(_))
  let (sequence, _) = select_installed_model_component(
    selected.sequences[model_task],
    f.occurrence,
  ).unwrap()
  let model_owner = @execution.generated_sequence_owner(sequence)
  // Export the real completed Assert, under the same owner and step that
  // backed the Model checkpoint. The selected Model may not rerun this prefix.
  let (producer_task, producer_step) = @publication_host.client_infer_relation_producer(
    f.occurrence,
  ).unwrap()
  assert_eq(producer_step, 2)
  assert_eq(producer_task, producer_step + stage)
  let (execution, measurement, mapping) = original_composed_keyed_test_limits()
  let run_producer = (task, inputs) => {
    let sequences = prepare_client_local_sequences_owned(
      Pure(f.prepared),
      f.contracts,
      f.contracts.original.values_body,
      f.contracts.original.fragment_body,
      f.contracts.original.ordered_body,
      selected_task=Some(task),
      complete_input_rows=None,
    ).unwrap()
    let sequence = sequences[0]
    let provider = @local.local_bounded_relation_provider(
      execution, measurement, sequence,
    ).unwrap()
    let child = @local.start_managed_provider_with_inputs_and_execution(
      provider,
      sequence,
      inputs,
      execution.rows.max_rows,
      measurement.max_bytes,
      execution,
    ).unwrap()
    let mut completed = None
    for _ in 0..<100 {
      match @local.advance_managed_provider(child, 100).unwrap() {
        @local.Complete(output, ..) => {
          completed = Some(output)
          break
        }
        @local.Continue(..) | @local.Settling(_, ..) => ()
        _ => fail("the original producer did not settle")
      }
    }
    (child, completed.unwrap())
  }
  let (seed, seed_output) = run_producer(stage, [])
  let input = @execution.bind_completed_operation_input(
    model_owner, producer_step, 0, model_owner, seed_output,
  ).unwrap()
  let read = @execution.prepare_producer_read(
    model_owner,
    input,
    execution.rows.operation_entries,
    measurement.max_bytes,
  ).unwrap()
  let (assertion, completed) = run_producer(producer_task, [
    @local.managed_provider_relation_input(read),
  ])
  let retained = export_client_infer_retained_input(completed, "original-input").unwrap()
  let restore = (candidate, saved_binding, available) => {
    start_client_restored_composed_infer_input(
      f.occurrence,
      candidate,
      retained.binding,
      saved_binding,
      retained.descriptor_wire,
      retained.rows,
      available,
      execution,
      mapping,
    )
  }
  assert_true(
    restore(sequence, "other-input", () => true)
    is Err(RetainedInput(BindingMismatch)),
  )
  assert_true(
    restore(sequence, retained.binding, () => false)
    is Err(RetainedInput(CustodyUnavailable)),
  )
  assert_true(
    restore(
      @execution.select_generated_sequence_step(sequence, 1).unwrap(),
      retained.binding,
      () => true,
    )
    is Err(UnsupportedProgram),
  )
  let restored = restore(sequence, retained.binding, () => true).unwrap()
  let mut mapped = None
  for _ in 0..<100 {
    match advance_client_infer_input(restored, 100).unwrap() {
      Complete(rows, ..) => {
        mapped = Some(rows)
        break
      }
      Continue(..) => ()
      _ => fail("the original Model input did not reach mapping")
    }
  }
  let rows = mapped.unwrap()
  assert_eq(@execution.prepared_infer_rows_count(rows), 1)
  assert_true(
    @execution.prepared_infer_rows_value(rows, 0, 0).unwrap().value
    is @admitted.Text("first"),
  )
  assert_true(client_infer_completion_preparation(restored, rows) is Some(_))
  assert_true(cleanup_client_infer_input(restored).unwrap())
  assert_true(@local.cleanup_managed_provider(assertion).unwrap())
  assert_true(@local.cleanup_managed_provider(seed).unwrap())
  assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
  abort_request_preparation_after_cleanup(f.parent).unwrap()
  assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)
}

///|
test "acquired Model and terminal Content adopt the same Request and configured module" {
  let document =
    #|{"version":"actql/0.1","id":"request-model-terminal-content","stages":[{"id":"main","inputs":{"rows":{"connector":"crm/main","resource":"r"}},"steps":[{"from":"rows","assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"literal":"fixture"}}},"as":"classified"},{"serialize":{"format":"jsonl","fields":["id","outcome"],"order_by":[{"id":"asc"}],"name":"model.jsonl","bounds":{"max_rows":2,"max_bytes":128}},"as":"file"}],"results":{"file":{"from":"file","fields":["name","content","media_type","size_bytes","row_count"]}}}],"results":{"file":{"from":{"stage":"main","result":"file"}}}}
  let f = request_serialized_model_fixture(
    single_capture=true,
    serialized=false,
    authored=Some(document),
  )
  assert_eq(
    @publication_host.prepared_client_captured_prefix_count(f.prepared),
    1,
  )
  assert_true(f.graph.serialization is None)
  assert_true(physical_equal(f.compilation.infers[0], f.graph))
  let content = f.compilation.serialization.unwrap()
  assert_true(physical_equal(content.input, f.graph.output))
  let profile = client_terminal_serialization_workspace_limits(
    content,
    input_rows=content.max_rows,
  ).unwrap()
  let demand = client_serialization_output_start(content, profile, false).unwrap()
  assert_eq(demand.limits.export_limits.max_rows, 2)
  assert_eq(demand.limits.generation_bytes, 128)
  assert_eq(@publication_host.client_compiled_run_result_names(f.compiled), [
    "file",
  ])
  assert_true(
    @publication_host.client_compiled_run_has_original_definition(
      f.compiled,
      f.definition,
    ),
  )
  let (_, sources, has_query) = reserve_request_model_file_source_inputs(
    f.parent,
    f.input,
    f.request,
    requirement_for=(_, _) => Some(CompleteInput),
  )
  guard !has_query && sources is [@sourceviews.WholeInputRoute(original)] else {
    fail("expected the original Whole input route")
  }
  let source = prepare_installed_whole_source_capacity(
    f.prepared,
    original,
    f.declaration.unwrap(),
    f.contracts,
    installed_row_input_policy(4, 4096, 1000, 20, 4),
    None,
    input_only=true,
  ).unwrap()
  let retained_content = Ref(0)
  let physical : ClientLocalContentPhysicalPort = {
    cancel: () => true,
    stopped: () => true,
    cleanup: () => Ok(true),
  }
  let prepare = terminal_content => {
    Ok(
      prepare_request_model_capture_module(
        f.parent,
        f.input,
        f.request,
        f.compiled,
        f.definition,
        f.compilation,
        { queries: [], whole: [source], },
        [4096L],
        [2048L],
        f.contracts,
        true,
        0,
        _ => [],
        terminal_content~,
        components_factory=model_input_fixture_component,
      ),
    ) catch {
      issue => Err(issue)
    }
  }
  assert_true(prepare(None) is Err(Preparation(ForeignOriginal)))
  let original = prepare(
    Some({
      physical,
      retain: (_, _) => {
        retained_content.val += 1
        true
      },
    }),
  )
  let original = match original {
    Ok(value) => value
    Err(Preparation(ForeignOriginal)) => fail("foreign Request before capture")
    Err(Preparation(Capacity(_))) => fail("Request reservation refused")
    Err(Preparation(_)) => fail("other Request preparation refusal")
    Err(Installed(InsufficientCapacity)) =>
      fail("Content demand exceeds the supported profile")
    Err(Installed(Unsupported)) => fail("Content provider is unavailable")
    Err(Installed(ForeignOriginal)) => fail("foreign original in capture")
    Err(_) => fail("other Model capture refusal")
  }
  assert_true(
    original.compilation is Some(@publication_host.Tasks(selected)) &&
    physical_equal(selected, f.compilation) &&
    original.configuration is Some(_),
  )
  let plan = prepare_request_model_capture_plan(
    f.parent,
    f.input,
    original,
    f.request,
    f.compiled,
    f.definition,
    f.occurrence,
    f.graph,
    effect_model_plan_limits,
    500L,
    700L,
    20,
    20,
    20,
  ).unwrap()
  assert_true(plan.content_prefix is None)
  let scope = prepare_request_model_read_scope(f.parent, f.input, plan).unwrap()
  complete_request_model_preparation(f.parent, f.input, plan).unwrap()
  assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
  let run = begin_request_model_managed_run(f.parent, f.request, scope).unwrap()
  assert_eq(retained_content.val, 0)
  assert_true(
    @publication_host.finish_client_model_read_scope(
      scope,
      f.compiled,
      f.definition,
      f.graph,
      true,
    ).unwrap(),
  )
  retire_installed_managed_run(run).unwrap()
  let usage = @resources.ledger_usage(f.parent.ledger)
  assert_eq(usage.held_bytes, 0L)
  assert_eq(usage.live_reservations, 0)
}

///|
test "single generic acquired Model binds original Request module and Scope without a Node layout" {
  let f = request_serialized_model_fixture(
    single_capture=true,
    serialized=false,
  )
  let provider = @execution.execution_capacity(7L, 9L).unwrap()
  let original = prepare_request_model_capture_module(
    f.parent,
    f.input,
    f.request,
    f.compiled,
    f.definition,
    f.compilation,
    model_module_fixture_sources(
      f.parent,
      f.input,
      f.contracts,
      [f.declaration.unwrap()],
      original_row_query_contract_fixture,
      original_row_evidence_contract_fixture,
      Some([Some(provider)]),
      None,
      [],
    ),
    [4096L],
    [2048L],
    f.contracts,
    true,
    0,
    _ => [],
    components_factory=model_input_fixture_component,
  )
  let before = @resources.ledger_usage(f.parent.ledger)
  assert_true(
    prepare_request_model_capture_plan(
      f.parent,
      f.input.copy(),
      original,
      f.request,
      f.compiled,
      f.definition,
      f.occurrence,
      f.graph,
      effect_model_plan_limits,
      500L,
      700L,
      20,
      20,
      20,
    )
    is Err(ForeignOriginal),
  )
  assert_eq(@resources.ledger_usage(f.parent.ledger), before)
  let plan = prepare_request_model_capture_plan(
    f.parent,
    f.input,
    original,
    f.request,
    f.compiled,
    f.definition,
    f.occurrence,
    f.graph,
    effect_model_plan_limits,
    500L,
    700L,
    20,
    20,
    20,
  ).unwrap()
  assert_true(plan.content_prefix is None)
  let scope = prepare_request_model_read_scope(f.parent, f.input, plan).unwrap()
  complete_request_model_preparation(f.parent, f.input, plan).unwrap()
  assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
  let run = begin_request_model_managed_run(f.parent, f.request, scope).unwrap()
  assert_true(
    run.captured_preparation is Some(same) && physical_equal(same, original),
  )
  assert_true(
    @publication_host.finish_client_model_read_scope(
      scope,
      f.compiled,
      f.definition,
      f.graph,
      true,
    ).unwrap(),
  )
  retire_installed_managed_run(run).unwrap()
  assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)
}

///|
test "single native Model retains original Request Query capacity without a Row declaration" {
  let f = request_serialized_model_fixture(
    single_capture=true,
    serialized=false,
  )
  let loader = publication_test_loader(publication_test_url())
  let source_ref = f.declaration.unwrap().views[0].source_ref
  let capacity = f.parent.program_capacity.unwrap()
  let before = @resources.preparation_capacity_working_extents(
    capacity,
    f.input,
  ).unwrap()
  let original = prepare_request_model_capture_module(
    f.parent,
    f.input,
    f.request,
    f.compiled,
    f.definition,
    f.compilation,
    model_module_fixture_sources(
      f.parent,
      f.input,
      f.contracts,
      [],
      capture_parent_contract(loader, "actql-query-acquisition.json"),
      capture_parent_contract(loader, "actql-query-process-evidence.json"),
      None,
      Some(
        registered_query_source_fixture(
          source_ref,
          capture_parent_contract(loader, "actql-query-acquisition.json"),
          capture_parent_contract(loader, "actql-query-process-evidence.json"),
        ),
      ),
      [],
    ),
    [4096L],
    [2048L],
    f.contracts,
    true,
    0,
    _ => [],
    components_factory=model_input_fixture_component,
  )
  let after = @resources.preparation_capacity_working_extents(capacity, f.input).unwrap()
  let legacy = request_model_material_body_bytes(2, index => {
    capture_parent_contract(
      loader,
      if index == 0 {
        "actql-query-acquisition.json"
      } else {
        "actql-query-process-evidence.json"
      },
    )
  }).unwrap()
  // These actual protocols contain long schema Strings. Preserve the old
  // live Request debit, without adding a hypothetical node per wire byte.
  assert_true(after.0 > before.0 && after.1 > before.1)
  assert_true(after.0 - before.0 < legacy)
  assert_true(after.1 - before.1 < legacy)
  let query_peak = request_local_query_construction_bytes().unwrap()
  // Finished Query writers and native protocol parse frames are absent from
  // the returned module. The original Query/documents and earlier debit live.
  assert_true(after.0 - before.0 < query_peak)
  assert_true(after.1 - before.1 < query_peak)
  assert_eq(original.captures.length(), 1)
  let capture = original.captures[0]
  assert_false(capture.original_input)
  assert_true(capture.acquisition is None && capture.provider is None)
  assert_eq(
    @planning.query_requirement_source(capture.requirement).0,
    source_ref,
  )
  let plan = prepare_request_model_capture_plan(
    f.parent,
    f.input,
    original,
    f.request,
    f.compiled,
    f.definition,
    f.occurrence,
    f.graph,
    effect_model_plan_limits,
    500L,
    700L,
    20,
    20,
    20,
  ).unwrap()
  let scope = prepare_request_model_read_scope(f.parent, f.input, plan).unwrap()
  complete_request_model_preparation(f.parent, f.input, plan).unwrap()
  assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
  let run = begin_request_model_managed_run(f.parent, f.request, scope).unwrap()
  let (requirement, same_capture) = installed_managed_pending_catalog_query(
    run,
    f.prepared,
    f.request,
    0,
  ).unwrap()
  assert_true(physical_equal(capture, same_capture))
  assert_true(physical_equal(capture.requirement, requirement))
  assert_true(
    @publication_host.finish_client_model_read_scope(
      scope,
      f.compiled,
      f.definition,
      f.graph,
      true,
    ).unwrap(),
  )
  retire_installed_managed_run(run).unwrap()
  assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)
}

///|
// Actual accounted RowRun/capture on the SAME Request Model Scope. The
// installation/profile/Resource and transport verifier remain explicit test
// ports; these tests issue no normal Account grant, Model send or physical IO.
priv struct RequestAcquiredModelCaptureFixture {
  original : RequestSerializedModelFixture
  prefix : ClientInstalledManagedSerializationPreparation
  module_plan : ClientInstalledManagedCapturePlan
  scope : @publication_host.ClientModelReadScope
  run : ClientInstalledManagedRun
  read : ClientInstalledSourceRead
  _source : @row_source_host.RowRun
  capture : @row_source_host.RowSourceCapture
  verify_hook : Ref[(() -> Unit)?]
}

///|
fn request_acquired_model_capture_fixture(
  current~ : () -> Bool = () => true,
  provider~ : @execution.ExecutionCapacity? = None,
  provider_stopped~ : () -> Bool = () => true,
) -> RequestAcquiredModelCaptureFixture raise {
  let f = request_serialized_model_fixture(single_capture=true, current~)
  let (_, execution, measurement) = client_local_execution_limits(max_rows=1)
  let prefix = prepare_test_model_serialization_prefix(
    f.parent,
    f.input,
    f.request,
    f.compiled,
    f.definition,
    execution,
    measurement,
    None,
    None,
  ).unwrap()
  let module_plan = prepare_request_model_capture_module(
    f.parent,
    f.input,
    f.request,
    f.compiled,
    f.definition,
    f.compilation,
    model_module_fixture_sources(
      f.parent,
      f.input,
      f.contracts,
      [f.declaration.unwrap()],
      original_row_query_contract_fixture,
      original_row_evidence_contract_fixture,
      provider.map(value => [Some(value)]),
      None,
      [],
    ),
    [4096L],
    [2048L],
    f.contracts,
    true,
    0,
    _ => [],
    components_factory=model_input_fixture_component,
  )
  let plan = prepare_installed_mock_model_capture_plan_binding(
    module_plan,
    f.compiled,
    f.definition,
    f.occurrence,
    f.graph,
    effect_model_plan_limits,
    500L,
    700L,
    20,
    20,
    20,
    content_prefix=Some(prefix),
  ).unwrap()
  let scope = prepare_request_model_read_scope(f.parent, f.input, plan).unwrap()
  complete_request_model_preparation(f.parent, f.input, plan).unwrap()
  assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
  let run = begin_request_model_managed_run(f.parent, f.request, scope).unwrap()
  let verify_hook : Ref[(() -> Unit)?] = Ref(None)
  let selected = begin_installed_original_source_read(
    run,
    f.prepared,
    f.request,
    f.declaration.unwrap(),
    0,
  ).unwrap()
  guard selected is OriginalQueryRead(read, requirement, acquisition, capacity) else {
    fail("selected original Model Query read")
  }
  assert_true(physical_equal(requirement, module_plan.captures[0].requirement))
  let ledger = prepare_installed_managed_run_ledger(
    run,
    f.prepared,
    f.request,
    [capacity],
    [4096L],
    [2048L],
    f.contracts,
    module_plan.values_body,
    module_plan.fragment_body,
    module_plan.ordered_body,
  ).unwrap()
  assert_true(physical_equal(ledger, f.parent.ledger))
  let verify = _ => {
    if verify_hook.val is Some(hook) {
      hook()
    }
    true
  }
  let nonce = "same-request-acquired-model"
  let started = if provider is Some(_) {
    start_installed_original_source_rows(
      selected, ledger, nonce, verify, 4096L, 2048L,
    )
  } else {
    start_component_query_rows(read, acquisition, nonce, verify, 4096L, 2048L)
  }
  let source = match started {
    Ok(value) => value
    Err(Acquisition(@row_source_host.Physical(issue))) =>
      fail("same Request managed Source physical: " + @debug.to_string(issue))
    Err(Resource(issue)) =>
      fail("same Request managed Source Resource: " + @debug.to_string(issue))
    Err(_) => fail("same Request managed Source non-physical refusal")
  }
  @row_source_host.begin_row_run(source, 128, 1, 1).unwrap()
  if provider is Some(_) {
    let responses = @row_source_host.borrow_row_run_responses(
      source, acquisition,
    ).unwrap()
    @row_source_host.bind_row_run_response_borrow_cleanup(
      responses, provider_stopped,
    ).unwrap()
  }
  assert_eq(
    @row_source_host.accept_row_run_page(
      source,
      @utf8.encode("[{\"id\":1,\"amount\":7}]"),
    ).unwrap(),
    1,
  )
  @row_source_host.finish_row_run(source).unwrap()
  @row_source_host.begin_row_capture(source).unwrap()
  let mut complete = false
  for _ in 0..<10000 {
    if @row_source_host.advance_row_capture(source, 7).unwrap().0 {
      complete = true
      break
    }
  }
  assert_true(complete)
  let capture = @row_source_host.capture_row_run(source).unwrap()
  let quantities = @resources.quantity_usage(f.parent.ledger)
  assert_eq(quantities.consumed.tokens, 0L)
  assert_eq(quantities.consumed.cost_units, 0L)
  assert_eq(quantities.consumed.duration_ms, 0L)
  assert_eq(quantities.reserved.tokens, 0L)
  assert_eq(quantities.uncertain.tokens, 0L)
  {
    original: f,
    prefix,
    module_plan,
    scope,
    run,
    read,
    _source: source,
    capture,
    verify_hook,
  }
}

///|
fn request_acquired_model_capture_close(
  f : RequestAcquiredModelCaptureFixture,
) -> Unit raise {
  f.verify_hook.val = None
  assert_true(
    cleanup_installed_managed_serialization_prefix(f.run, f.prefix).unwrap(),
  )
  retire_installed_source_read(f.read).unwrap()
  let original = f.original
  assert_true(
    @publication_host.finish_client_model_read_scope(
      f.scope,
      original.compiled,
      original.definition,
      original.graph,
      true,
    ).unwrap(),
  )
  retire_installed_managed_run(f.run).unwrap()
  assert_eq(
    @resources.ledger_usage(original.parent.ledger).live_reservations,
    0,
  )
}

///|
test "same Request acquired Model prefix binds the retained original Query and keeps Source until child cleanup" {
  let f = request_acquired_model_capture_fixture()
  let original = f.original
  let ledger = original.parent.ledger
  let before = @resources.ledger_usage(ledger)
  // Empty-input entry cannot consume an acquired prefix or reserve its slot.
  assert_true(
    start_installed_managed_serialization_prefix(
      f.run,
      original.prepared,
      f.prefix,
    )
    is Err(ForeignOriginal),
  )
  assert_true(f.run.serialization_prefix is None)
  let prefix = start_installed_managed_acquired_serialization_prefix(
    f.run,
    original.prepared,
    f.prefix,
    f.capture,
  ).unwrap()
  assert_true(physical_equal(prefix.ledger, ledger))
  assert_true(
    f.run.serialization_prefix is Some(same) && physical_equal(same, prefix),
  )
  assert_true(
    f.run.captured_preparation is Some(same) &&
    physical_equal(same, f.module_plan),
  )
  let mut output : @execution.CompletedOutput? = None
  for _ in 0..<1000 {
    match advance_client_serialization_prefix(prefix, 1).unwrap() {
      @local.Complete(value, ..) => {
        output = Some(value)
        break
      }
      @local.Continue(..) | @local.Waiting(..) | @local.Settling(_, ..) => ()
      _ =>
        fail("same Request original acquired prefix failed before completion")
    }
  }
  assert_eq(@execution.completed_row_count(output.unwrap()), 1)
  assert_eq(
    @execution.completed_output_row_wire(output.unwrap(), 0, 10000, 1000, 100).unwrap(),
    "{\"amount\":7,\"id\":1,\"text\":\"hello\"}",
  )
  assert_eq(
    @resources.ledger_usage(ledger).transferred_bytes,
    before.transferred_bytes,
  )
  assert_eq(@resources.ledger_usage(ledger).holdings, before.holdings)
  assert_true(
    cleanup_installed_managed_serialization_prefix(f.run, f.prefix).unwrap(),
  )
  assert_eq(
    @query.captured_source_row_count(
      @row_source_host.row_capture_source(f.capture).unwrap(),
    ),
    Some(1),
  )
  request_acquired_model_capture_close(f)
}

///|
test "same Request acquired Model prefix refuses foreign live capture before reserving its original child" {
  let f = request_acquired_model_capture_fixture()
  let foreign = request_acquired_model_capture_fixture()
  let before = @resources.ledger_usage(f.original.parent.ledger)
  assert_true(
    start_installed_managed_acquired_serialization_prefix(
      f.run,
      f.original.prepared,
      f.prefix,
      foreign.capture,
    )
    is Err(ForeignOriginal),
  )
  assert_true(f.run.serialization_prefix is None)
  assert_eq(@resources.ledger_usage(f.original.parent.ledger), before)
  request_acquired_model_capture_close(foreign)
  request_acquired_model_capture_close(f)
}

///|
test "same Request acquired Model prefix retains its reserved child through input current refusal" {
  let current = Ref(true)
  let f = request_acquired_model_capture_fixture(current=() => current.val)
  let observed = Ref(false)
  let callback_facts = Ref(true)
  f.verify_hook.val = Some(() => {
    if f.run.serialization_prefix is Some(prefix) {
      observed.val = true
      callback_facts.val = callback_facts.val &&
        prefix.child is None &&
        cleanup_installed_managed_serialization_prefix(f.run, f.prefix)
        is Ok(false)
      current.val = false
    }
  })
  assert_true(
    start_installed_managed_acquired_serialization_prefix(
      f.run,
      f.original.prepared,
      f.prefix,
      f.capture,
    )
    is Err(_),
  )
  assert_true(observed.val)
  assert_true(callback_facts.val)
  assert_true(
    f.run.serialization_prefix is Some(prefix) &&
    prefix.child is None &&
    prefix.child_cleaned,
  )
  current.val = true
  request_acquired_model_capture_close(f)
}

///|
test "serialized Model adopts the same Request Content prefix and retains both original cleanup duties" {
  let f = request_serialized_model_fixture()
  let (_, execution, measurement) = client_local_execution_limits(max_rows=1)
  let calls = Ref(0)
  // The actual module cannot allocate providers before its prefix constructor.
  assert_true(
    (Ok(
      prepare_request_model_source_free_module(
        f.parent,
        f.input,
        f.request,
        f.compiled,
        f.definition,
        f.compilation,
        f.contracts,
        true,
        0,
        _ => {
          calls.val += 1
          []
        },
        terminal_content=None,
        components_factory=model_input_fixture_component,
      ),
    ) catch {
      issue => Err(issue)
    })
    is Err(Preparation(ForeignOriginal)),
  )
  assert_eq(calls.val, 0)
  let prefix = prepare_test_model_serialization_prefix(
    f.parent,
    f.input,
    f.request,
    f.compiled,
    f.definition,
    execution,
    measurement,
    None,
    None,
  ).unwrap()
  let selected_module = prepare_request_model_source_free_module(
    f.parent,
    f.input,
    f.request,
    f.compiled,
    f.definition,
    f.compilation,
    f.contracts,
    true,
    0,
    _ => {
      calls.val += 1
      []
    },
    terminal_content=None,
    components_factory=model_input_fixture_component,
  )
  assert_eq(calls.val, 1)
  // An old module-only Plan cannot discard the still-live Content component.
  assert_true(
    prepare_installed_mock_model_source_free_plan(
      selected_module,
      f.request,
      f.compiled,
      f.definition,
      f.occurrence,
      f.graph,
      effect_model_plan_limits,
      500L,
      700L,
      20,
      20,
      20,
    )
    is Err(ForeignOriginal),
  )
  let plan = prepare_request_model_source_free_plan(
    f.parent,
    f.input,
    selected_module,
    f.request,
    f.compiled,
    f.definition,
    f.occurrence,
    f.graph,
    effect_model_plan_limits,
    500L,
    700L,
    20,
    20,
    20,
  ).unwrap()
  let scope = prepare_request_model_read_scope(f.parent, f.input, plan).unwrap()
  complete_request_model_preparation(f.parent, f.input, plan).unwrap()
  let run = begin_request_model_managed_run(f.parent, f.request, scope).unwrap()
  assert_true(f.parent.program_content is NoContent)
  assert_true(
    run.content is SerializationContent(original) &&
    physical_equal(original, prefix),
  )
  let quantities_before_prefix = @resources.quantity_usage(f.parent.ledger)
  let child = match
    start_installed_managed_serialization_prefix(run, f.prepared, prefix) {
    Ok(child) => child
    Err(Resource(issue)) =>
      fail("original prefix Resource: " + @debug.to_string(issue))
    Err(SerializationPrefix(Physical(issue))) =>
      fail("original prefix physical: " + @debug.to_string(issue))
    Err(SerializationPrefix(Provider(_))) =>
      fail("original prefix provider constructor")
    Err(SerializationPrefix(_)) => fail("original prefix selected child")
    Err(ForeignOriginal) => fail("original prefix tuple")
    _ => fail("original prefix lifetime")
  }
  assert_true(physical_equal(child.ledger, f.parent.ledger))
  assert_eq(
    @resources.quantity_usage(f.parent.ledger),
    quantities_before_prefix,
  )
  assert_true(retire_installed_managed_run(run) is Err(CleanupPending))
  let mut output = None
  for _ in 0..<1000 {
    match advance_client_serialization_prefix(child, 1).unwrap() {
      @local.Complete(value, ..) => {
        output = Some(value)
        break
      }
      @local.Continue(..) | @local.Waiting(..) | @local.Settling(_, ..) => ()
      _ => fail("original serialized Model prefix")
    }
  }
  let output = output.unwrap()
  assert_eq(@execution.completed_row_count(output), 1)
  assert_eq(
    @execution.completed_output_row_wire(output, 0, 10000, 1000, 100).unwrap(),
    "{\"id\":1,\"text\":\"hello\"}",
  )
  assert_true(
    cleanup_installed_managed_serialization_prefix(run, prefix).unwrap(),
  )
  assert_eq(
    @resources.quantity_usage(f.parent.ledger),
    quantities_before_prefix,
  )
  // Prefix ACK does not release the Model Scope or the Request borrower.
  assert_true(retire_installed_managed_run(run) is Err(CleanupPending))
  assert_true(
    @publication_host.finish_client_model_read_scope(
      scope,
      f.compiled,
      f.definition,
      f.graph,
      true,
    ).unwrap(),
  )
  // Earlier retirement may already have returned its own durable holders.
  // The original return reports whether THIS last borrower completed cleanup;
  // either result consumes the same token and cannot be replayed.
  @resources.return_preparation_body_borrow(f.holder).unwrap() |> ignore
  retire_installed_managed_run(run).unwrap()
  assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)
  assert_true(
    start_installed_managed_serialization_prefix(run, f.prepared, prefix)
    is Err(ForeignOriginal),
  )
}

///|
test "serialized Model prefix refusal retains original compiler and Request cleanup before any module" {
  let armed = Ref(false)
  let f = request_serialized_model_fixture(current=() => !armed.val)
  let (_, execution, measurement) = client_local_execution_limits(max_rows=1)
  armed.val = true
  assert_true(
    prepare_test_model_serialization_prefix(
      f.parent,
      f.input,
      f.request,
      f.compiled,
      f.definition,
      execution,
      measurement,
      None,
      None,
    )
    is Err(Preparation(_)),
  )
  assert_true(f.parent.program_content is NoContent)
  assert_true(f.parent.program_source_free is None)
  assert_true(
    f.parent.program_compilation is Some(@publication_host.Tasks(original)) &&
    physical_equal(original, f.compilation),
  )
  assert_true(f.parent.program_domain_quote is Some(_))
  armed.val = false
  assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
  abort_request_preparation_after_cleanup(f.parent).unwrap()
  assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)
}

///|
fn request_node_model_layout_profile() -> @environment.ModelResponseProfile {
  // Fixed, independently sealed vector already owned by the response-profile
  // reader tests. Its 4096/2048 declarations are SUPPORT bounds, not a normal
  // Node layout policy. No expected value is generated by the supplier.
  let wire =
    #|{"adapter":{"build_artifact_cid":"sha256:12b1a34ce23743c38303cc50fb4eb040689c50f37c1a594b1382d754a4c578a2","builder_id":"fixture/http-builder","builder_revision":"1","codec_id":"fixture/chat-one","codec_revision":"1","port_abi":"model-physical-port/1","sdk":null},"completion":{"basis":"generation_finish","endpoint_envelope":true,"output_contract":true,"transport_eof":true,"validator_artifact_cid":"sha256:9dde7d7e6c108739d709824371c425f8d26afd8451d470d7477ef2ac8ecffacd","validator_id":"fixture/chat-envelope","validator_revision":"1"},"controls":{"cache":false,"fallback":false,"hedging":false,"media_fetch":false,"model_requests":1,"redirect":false,"repair":false,"retry":false,"sdk_telemetry":false,"tools":false,"workflow_restore":false},"limits":{"active_slots":4,"adapter_holding_bytes":4096,"adapter_workspace_bytes":2048,"chunk_bytes":512,"chunks":16,"header_bytes":256,"metadata_bytes":128,"metadata_depth":4,"metadata_nodes":16,"parse_depth":16,"parse_nodes":256,"parse_work":8192,"request_bytes":1024,"response_bytes":2048,"unsettled_slots":4},"observations":["provider_request_id","provider_reported_model_id","finish_reason","input_tokens","output_tokens","provider_metadata"],"operation":{"endpoint":"https://fixture.invalid/v1/chat/completions","method":"POST","streaming":false},"probability":null,"self_cid":"sha256:e5d56780055a27fdfc4c522d9afb38403887afeae671fb93c4ebee8a872f7d86","task":{"contract_cid":"sha256:cfb4c49389dd5ecbcd97d4b60276549dcf6fd2ce62584707b5c661d94dce4560","input_schema_cid":"sha256:57887e29c270383ae1e005ba3476a81c8b0012a8b566db860c75abba9c786dd7","kind":"structured_generate","output_schema_cid":"sha256:d67003c78c0eb8b7ab0499bbed57bc8d5895c43ed0b3ce27755b656a65fd49f3"},"version":"actql-model-response-profile/0.1"}
  @environment.read_model_response_profile(
    @utf8.encode(wire),
    "sha256:e5d56780055a27fdfc4c522d9afb38403887afeae671fb93c4ebee8a872f7d86",
    { max_bytes: 10000, max_nodes: 1000, max_depth: 30, max_members: 1000, },
    100000,
  ).unwrap()
}

///|
fn request_node_model_layout_installation() -> @environment.ModelResponseProfileInstallation {
  {
    builder_id: "fixture/http-builder",
    builder_revision: "1",
    codec_id: "fixture/chat-one",
    codec_revision: "1",
    build_artifact_cid: "sha256:12b1a34ce23743c38303cc50fb4eb040689c50f37c1a594b1382d754a4c578a2",
    sdk: None,
    endpoint: "https://fixture.invalid/v1/chat/completions",
    http_method: "POST",
    streaming: false,
    validator_id: "fixture/chat-envelope",
    validator_revision: "1",
    validator_artifact_cid: "sha256:9dde7d7e6c108739d709824371c425f8d26afd8451d470d7477ef2ac8ecffacd",
    completion_basis: "generation_finish",
  }
}

///|
fn request_node_model_layout_declaration(
  plan : @publication_host.ClientInferPlanGraph,
) -> @publication_host.ClientNodeModelPreparationLayout {
  // Synthetic positive envelopes exercise ownership predicates only. No byte
  // coefficient, installed runtime, physical proof or public grant is adopted.
  {
    response_profile: request_node_model_layout_profile(),
    runtime_artifact_cid: "sha256:" + "d".repeat(64),
    layout_artifact_cid: "sha256:" + "e".repeat(64),
    program_definition_cid: @publication_host.prepared_client_identity(
      plan.owner,
    ).program_definition_cid,
    parameter_values_cid: @publication_host.prepared_client_identity(plan.owner).parameter_values_cid,
    barrier_cid: plan.barrier_cid,
    prepared_rows: 2L,
    retained_bytes: 7000L,
    execution_bytes: 3000L,
  }
}

///|
fn request_node_model_plan_inputs() -> (
  RequestSerializedModelFixture,
  ClientInstalledManagedSourceFreePreparation,
  ClientInstalledManagedSerializationPreparation,
) raise {
  let f = request_serialized_model_fixture()
  let (_, execution, measurement) = client_local_execution_limits(max_rows=1)
  let prefix = prepare_test_model_serialization_prefix(
    f.parent,
    f.input,
    f.request,
    f.compiled,
    f.definition,
    execution,
    measurement,
    None,
    None,
  ).unwrap()
  let selected_module = prepare_request_model_source_free_module(
    f.parent,
    f.input,
    f.request,
    f.compiled,
    f.definition,
    f.compilation,
    f.contracts,
    true,
    0,
    _ => [],
    terminal_content=None,
    components_factory=model_input_fixture_component,
  )
  (f, selected_module, prefix)
}

///|
test "Request Node Model Plan retains actual layout extent before Scope read and shared prefix retirement" {
  let (f, selected_module, prefix) = request_node_model_plan_inputs()
  let layout = request_node_model_layout_declaration(f.graph)
  let installation = request_node_model_layout_installation()
  let plan = prepare_request_node_model_plan_fixture(
    f.parent,
    f.input,
    TestNodeSourceFreeModule(selected_module),
    f.request,
    f.compiled,
    f.definition,
    f.occurrence,
    f.graph,
    effect_model_plan_limits,
    Some(layout),
    installation,
    layout.runtime_artifact_cid,
    layout.layout_artifact_cid,
    None,
    20,
    20,
    20,
  ).unwrap()
  let scope = prepare_request_model_read_scope(f.parent, f.input, plan).unwrap()
  complete_request_model_preparation(f.parent, f.input, plan).unwrap()
  let run = begin_request_model_managed_run(f.parent, f.request, scope).unwrap()
  request_node_model_complete_prefix(run, f, prefix)
  let before = @resources.ledger_usage(f.parent.ledger)
  let read = @publication_host.prepare_client_node_model_read_layout(
    scope,
    f.compiled,
    f.definition,
    f.graph,
    Some(layout),
    installation,
    layout.runtime_artifact_cid,
    layout.layout_artifact_cid,
    None,
  ).unwrap()
  let after = @resources.ledger_usage(f.parent.ledger)
  assert_eq(
    after.reserved_retention_bytes - before.reserved_retention_bytes,
    7000L,
  )
  assert_eq(
    after.reserved_execution_bytes - before.reserved_execution_bytes,
    3000L,
  )
  let consumer = @publication_host.claim_client_node_model_preparation_layout(
    read,
    f.compiled,
    f.definition,
    f.graph,
    Some(layout),
    installation,
    layout.runtime_artifact_cid,
    layout.layout_artifact_cid,
    None,
  ).unwrap()
  @publication_host.enter_client_model_read_consumer(
    consumer,
    f.compiled,
    f.definition,
    f.graph,
    7000L,
    3000L,
  ).unwrap()
  assert_true(physical_equal(run.ledger.unwrap(), f.parent.ledger))
  assert_true(retire_installed_managed_run(run) is Err(CleanupPending))
  @publication_host.stop_client_model_read(read).unwrap()
  @publication_host.settle_client_model_read(read, true).unwrap()
  assert_true(
    cleanup_installed_managed_serialization_prefix(run, prefix).unwrap(),
  )
  assert_true(
    @publication_host.finish_client_model_read_scope(
      scope,
      f.compiled,
      f.definition,
      f.graph,
      true,
    ).unwrap(),
  )
  @resources.return_preparation_body_borrow(f.holder).unwrap() |> ignore
  retire_installed_managed_run(run).unwrap()
  assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)
}

///|
test "Request Node Model Plan keeps original layout refusal before Scope and leaves same parent cleanup" {
  let (f, selected_module, _) = request_node_model_plan_inputs()
  let layout = request_node_model_layout_declaration(f.graph)
  let installation = request_node_model_layout_installation()
  let before = @resources.ledger_usage(f.parent.ledger)
  assert_true(
    prepare_request_node_model_plan_fixture(
      f.parent,
      f.input,
      TestNodeSourceFreeModule(selected_module),
      f.request,
      f.compiled,
      f.definition,
      f.occurrence,
      f.graph,
      effect_model_plan_limits,
      Some({ ..layout, parameter_values_cid: "sha256:" + "f".repeat(64), }),
      installation,
      layout.runtime_artifact_cid,
      layout.layout_artifact_cid,
      None,
      20,
      20,
      20,
    )
    is Err(ModelLayout(@publication_host.PreparationMismatch)),
  )
  assert_true(f.parent.program_model is None)
  assert_eq(@resources.ledger_usage(f.parent.ledger), before)
  @resources.return_preparation_body_borrow(f.holder).unwrap() |> ignore
  abort_request_preparation_after_cleanup(f.parent).unwrap()
  assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)
}

///|
fn request_node_model_complete_prefix(
  run : ClientInstalledManagedRun,
  f : RequestSerializedModelFixture,
  prefix : ClientInstalledManagedSerializationPreparation,
) -> Unit raise {
  let child = start_installed_managed_serialization_prefix(
    run,
    f.prepared,
    prefix,
  ).unwrap()
  let mut complete = false
  for _ in 0..<1000 {
    match advance_client_serialization_prefix(child, 1).unwrap() {
      @local.Complete(output, ..) => {
        assert_eq(@execution.completed_row_count(output), 1)
        complete = true
        break
      }
      @local.Continue(..) | @local.Waiting(..) | @local.Settling(_, ..) => ()
      _ => fail("same original Request Model prefix")
    }
  }
  assert_true(complete)
}

///|
test "Request Node Model read issued before prefix cannot refresh or claim the changed original Ledger" {
  let (f, selected_module, prefix) = request_node_model_plan_inputs()
  let layout = request_node_model_layout_declaration(f.graph)
  let installation = request_node_model_layout_installation()
  let plan = prepare_request_node_model_plan_fixture(
    f.parent,
    f.input,
    TestNodeSourceFreeModule(selected_module),
    f.request,
    f.compiled,
    f.definition,
    f.occurrence,
    f.graph,
    effect_model_plan_limits,
    Some(layout),
    installation,
    layout.runtime_artifact_cid,
    layout.layout_artifact_cid,
    None,
    20,
    20,
    20,
  ).unwrap()
  let scope = prepare_request_model_read_scope(f.parent, f.input, plan).unwrap()
  complete_request_model_preparation(f.parent, f.input, plan).unwrap()
  let run = begin_request_model_managed_run(f.parent, f.request, scope).unwrap()
  let early_read = @publication_host.prepare_client_node_model_read_layout(
    scope,
    f.compiled,
    f.definition,
    f.graph,
    Some(layout),
    installation,
    layout.runtime_artifact_cid,
    layout.layout_artifact_cid,
    None,
  ).unwrap()
  request_node_model_complete_prefix(run, f, prefix)
  assert_true(
    @publication_host.claim_client_node_model_preparation_layout(
      early_read,
      f.compiled,
      f.definition,
      f.graph,
      Some(layout),
      installation,
      layout.runtime_artifact_cid,
      layout.layout_artifact_cid,
      None,
    )
    is Err(Read(Resource(@resources.ChangedOriginalState))),
  )
  // Retire this failed original; never issue a replacement read in its Scope.
  @publication_host.stop_client_model_read(early_read).unwrap()
  @publication_host.settle_client_model_read(early_read, true).unwrap()
  assert_true(
    cleanup_installed_managed_serialization_prefix(run, prefix).unwrap(),
  )
  assert_true(
    @publication_host.finish_client_model_read_scope(
      scope,
      f.compiled,
      f.definition,
      f.graph,
      true,
    ).unwrap(),
  )
  @resources.return_preparation_body_borrow(f.holder).unwrap() |> ignore
  retire_installed_managed_run(run).unwrap()
  assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)
}

///|
test "Request acquired Node Model binds original provider and physical Plan on the same parent before Scope" {
  let f = request_serialized_model_fixture(single_capture=true)
  let (_, execution, measurement) = client_local_execution_limits(max_rows=1)
  let prefix = prepare_test_model_serialization_prefix(
    f.parent,
    f.input,
    f.request,
    f.compiled,
    f.definition,
    execution,
    measurement,
    None,
    None,
  ).unwrap()
  let provider = @execution.execution_capacity(7L, 9L).unwrap()
  let calls = Ref(0)
  // A missing original provider cannot enter any Query/module constructor.
  assert_true(
    (Ok(
      prepare_request_model_capture_module(
        f.parent,
        f.input,
        f.request,
        f.compiled,
        f.definition,
        f.compilation,
        model_module_fixture_sources(
          f.parent,
          f.input,
          f.contracts,
          [f.declaration.unwrap()],
          original_row_query_contract_fixture,
          original_row_evidence_contract_fixture,
          Some([None]),
          None,
          [],
        ),
        [4096L],
        [2048L],
        f.contracts,
        true,
        0,
        _ => {
          calls.val += 1
          []
        },
        components_factory=model_input_fixture_component,
      ),
    ) catch {
      issue => Err(issue)
    })
    is Err(Installed(Unsupported)),
  )
  assert_eq(calls.val, 0)
  assert_true(f.parent.program_captured is None)
  let original = prepare_request_model_capture_module(
    f.parent,
    f.input,
    f.request,
    f.compiled,
    f.definition,
    f.compilation,
    model_module_fixture_sources(
      f.parent,
      f.input,
      f.contracts,
      [f.declaration.unwrap()],
      original_row_query_contract_fixture,
      original_row_evidence_contract_fixture,
      Some([Some(provider)]),
      None,
      [],
    ),
    [4096L],
    [2048L],
    f.contracts,
    true,
    0,
    _ => {
      calls.val += 1
      []
    },
    components_factory=model_input_fixture_component,
  )
  assert_eq(calls.val, 1)
  let capture = original.captures[0]
  assert_true(
    installed_provider_row_capture_capacity_matches(
      capture,
      capture.acquisition.unwrap(),
      provider,
    ),
  )
  let layout = request_node_model_layout_declaration(f.graph)
  let installation = request_node_model_layout_installation()
  assert_true(
    prepare_request_node_model_plan_fixture(
      f.parent,
      f.input,
      TestNodeCapturedModule(original),
      f.request,
      f.compiled,
      f.definition,
      f.occurrence,
      f.graph,
      effect_model_plan_limits,
      Some({ ..layout, parameter_values_cid: "sha256:" + "f".repeat(64), }),
      installation,
      layout.runtime_artifact_cid,
      layout.layout_artifact_cid,
      None,
      20,
      20,
      20,
    )
    is Err(ModelLayout(@publication_host.PreparationMismatch)),
  )
  let plan = prepare_request_node_model_plan_fixture(
    f.parent,
    f.input,
    TestNodeCapturedModule(original),
    f.request,
    f.compiled,
    f.definition,
    f.occurrence,
    f.graph,
    effect_model_plan_limits,
    Some(layout),
    installation,
    layout.runtime_artifact_cid,
    layout.layout_artifact_cid,
    None,
    20,
    20,
    20,
  ).unwrap()
  assert_true(plan.content_prefix is Some(same) && physical_equal(same, prefix))
  let scope = prepare_request_model_read_scope(f.parent, f.input, plan).unwrap()
  complete_request_model_preparation(f.parent, f.input, plan).unwrap()
  assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
  let run = begin_request_model_managed_run(f.parent, f.request, scope).unwrap()
  assert_eq(
    installed_managed_source_input_kind(run, f.prepared, f.request).unwrap(),
    "query",
  )
  assert_true(
    @publication_host.finish_client_model_read_scope(
      scope,
      f.compiled,
      f.definition,
      f.graph,
      true,
    ).unwrap(),
  )
  assert_true(
    cleanup_installed_managed_serialization_prefix(run, prefix).unwrap(),
  )
  retire_installed_managed_run(run).unwrap()
  assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)
}

///|
fn model_input_fixture_accepts(
  original : @execution.GeneratedSequence,
  candidate : @execution.GeneratedSequence,
) -> Bool {
  guard @execution.generated_sequence_step_at(original, 0)
    is Some(@lower.InferBoundary(step)) else {
    return false
  }
  physical_equal(
    @execution.generated_sequence_owner(original),
    @execution.generated_sequence_owner(candidate),
  ) &&
  @execution.generated_sequence_step_count(original) == 1 &&
  @execution.generated_sequence_step_count(candidate) == 1 &&
  @execution.generated_sequence_step_index_at(candidate, 0) == Some(step) &&
  @execution.generated_sequence_step_at(candidate, 0)
  is Some(@lower.InferBoundary(actual)) &&
  actual == step
}

///|
fn model_input_fixture_component(
  _index : Int32,
  capacity : @execution.ExecutionCapacity,
  prefix : @execution.GeneratedSequence,
  _suffix : @execution.GeneratedSequence?,
) -> @local.ManagedProvider {
  @local.managed_provider_with_inputs(
    candidate => model_input_fixture_accepts(prefix, candidate),
    _ => Some(capacity),
    (_, _, _, _, _) => Err(@connector.ComputeUnsupported),
  )
}

///|
fn record_model_input_fixture(
  views : Ref[(@execution.GeneratedSequence, @execution.GeneratedSequence?)?],
) -> InstalledModelComponentFactory {
  (index, capacity, prefix, suffix) => {
    guard index == 0 && views.val is None else {
      abort("expected one construction of the first Model component")
    }
    views.val = Some((prefix, suffix))
    model_input_fixture_component(index, capacity, prefix, suffix)
  }
}

///|
// Real checked one-Source occurrence, compiler, provider capacity and shared
// Scope. Resource admission/physical transport are explicit component ports;
// no normal Account, Model send, Store operation or ACK is issued here.
fn request_plain_captured_model_case(
  authored~ : String? = None,
  consume_input~ : Bool = false,
) -> Unit raise {
  let f = request_serialized_model_fixture(
    single_capture=true,
    serialized=false,
    authored~,
  )
  assert_true(f.graph.serialization is None)
  assert_true(
    @publication_host.client_task_compilation_serialization(f.compilation)
    is None,
  )
  let before = @resources.preparation_capacity_working_extents(
    f.parent.program_capacity.unwrap(),
    f.input,
  ).unwrap()
  let provider = @execution.execution_capacity(7L, 9L).unwrap()
  let views = Ref(None)
  let original = prepare_request_model_capture_module(
    f.parent,
    f.input,
    f.request,
    f.compiled,
    f.definition,
    f.compilation,
    model_module_fixture_sources(
      f.parent,
      f.input,
      f.contracts,
      [f.declaration.unwrap()],
      original_row_query_contract_fixture,
      original_row_evidence_contract_fixture,
      Some([Some(provider)]),
      None,
      [],
    ),
    [4096L],
    [2048L],
    f.contracts,
    true,
    0,
    _ => [],
    components_factory=record_model_input_fixture(views),
  )
  let after = @resources.preparation_capacity_working_extents(
    f.parent.program_capacity.unwrap(),
    f.input,
  ).unwrap()
  assert_true(after.0 > before.0 && after.1 > before.1)
  assert_true(
    installed_provider_row_capture_capacity_matches(
      original.captures[0],
      original.captures[0].acquisition.unwrap(),
      provider,
    ),
  )
  let layout = request_node_model_layout_declaration(f.graph)
  let plan = prepare_request_node_model_plan_fixture(
    f.parent,
    f.input,
    TestNodeCapturedModule(original),
    f.request,
    f.compiled,
    f.definition,
    f.occurrence,
    f.graph,
    effect_model_plan_limits,
    Some(layout),
    request_node_model_layout_installation(),
    layout.runtime_artifact_cid,
    layout.layout_artifact_cid,
    None,
    20,
    20,
    20,
  ).unwrap()
  assert_true(plan.content_prefix is None)
  let scope = prepare_request_model_read_scope(f.parent, f.input, plan).unwrap()
  complete_request_model_preparation(f.parent, f.input, plan).unwrap()
  assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
  let run = begin_request_model_managed_run(f.parent, f.request, scope).unwrap()
  let selected = begin_installed_original_source_read(
    run,
    f.prepared,
    f.request,
    f.declaration.unwrap(),
    0,
  ).unwrap()
  guard selected is OriginalQueryRead(read, requirement, acquisition, capacity) else {
    fail("selected original Model Query read")
  }
  assert_true(
    physical_equal(acquisition, original.captures[0].acquisition.unwrap()),
  )
  assert_true(physical_equal(requirement, original.captures[0].requirement))
  assert_true(
    prepare_installed_managed_run_ledger(
      run,
      f.prepared,
      f.request,
      [{ ..capacity, }],
      [4096L],
      [2048L],
      f.contracts,
      f.contracts.original.values_body,
      f.contracts.original.fragment_body,
      f.contracts.original.ordered_body,
    )
    is Err(ForeignOriginal),
  )
  let ledger = prepare_installed_managed_run_ledger(
    run,
    f.prepared,
    f.request,
    [capacity],
    [4096L],
    [2048L],
    f.contracts,
    f.contracts.original.values_body,
    f.contracts.original.fragment_body,
    f.contracts.original.ordered_body,
  ).unwrap()
  assert_true(physical_equal(ledger, f.parent.ledger))
  if consume_input {
    let source = start_installed_original_source_rows(
      selected,
      ledger,
      "same-unit-model-input",
      _ => true,
      4096L,
      2048L,
    ).unwrap()
    @row_source_host.begin_row_run(source, 128, 1, 1).unwrap()
    let responses = borrow_installed_original_source_rows(selected, source).unwrap()
    // The fixture provides a synchronous page without an outstanding
    // physical reader. Exercise the production reader's return contract.
    @row_source_host.bind_row_run_response_borrow_cleanup(responses, () => true).unwrap()
    assert_eq(
      @row_source_host.accept_row_run_page(
        source,
        @utf8.encode("[{\"id\":1,\"amount\":7}]"),
      ).unwrap(),
      1,
    )
    @row_source_host.finish_row_run(source).unwrap()
    @row_source_host.begin_row_capture(source).unwrap()
    let mut captured = false
    for _ in 0..<10000 {
      if @row_source_host.advance_row_capture(source, 7).unwrap().0 {
        captured = true
        break
      }
    }
    assert_true(captured)
    let capture = @row_source_host.capture_row_run(source).unwrap()
    let original_source = @row_source_host.row_capture_source(capture).unwrap()
    let prefix = views.val.unwrap().0
    let (setup, dag, _) = open_installed_managed_capture_host(
      run,
      f.prepared,
      f.request,
      [original_source],
    )
    let (model_task, unit, model_step) = @publication_host.client_infer_occurrence_coordinates(
      f.occurrence,
    )
    let first = @strategy.graph_captured_prefix(original.graph)
    assert_eq((unit, model_step), (0, 4))
    let operand = @publication_host.client_infer_occurrence_operand_slot(
      f.occurrence,
    ).unwrap()
    let incoming = original.graph
      .data_iter()
      .filter(edge => {
        @strategy.data_edge_consumer(edge) == model_task &&
        @strategy.data_edge_input(edge) == operand
      })
      .collect()
    guard incoming is [edge] &&
      @strategy.data_edge_input_origin(edge) ==
      @execution.OperationOperand(model_step, 0) &&
      @graph.graph_data_producer_target_matches(original.graph, edge) else {
      fail("the checked Model operand must receive its original Compute output")
    }
    let producer = @strategy.data_edge_producer(edge)
    assert_true(first <= producer && producer < model_task)
    let current = () => {
      installed_captured_local_tasks_current(
        run,
        original,
        f.prepared,
        f.request,
        dag,
        [capture],
      )
    }
    assert_true(current())
    let work = prepare_local_tasks_guarded(
      setup,
      16,
      100000,
      current,
      finish_local_values_execution,
      first~,
      captured_source=Some(original),
      prepare_source_receipt=(_, _) => Ok(None),
    ).unwrap()
    // The checked Model Task owns the next boundary after this prefix.
    let slots = @strategy.host_task_steps(first, model_task)
    for turn = NextTask {
      match work.drive_until_wait(slots, 7, turn, _ => (), _ => ()) {
        Ok(AwaitAuthorization(plan)) => {
          assert_true(plan.prepare_authorized() is Ok(_))
          assert_true(plan.await_inputs is None)
          continue StartAfterInputs(plan)
        }
        Ok(AwaitSchedule(index, task)) => continue ComputeTask(index, task)
        Ok(AfterTaskCommit(task)) =>
          if task == producer {
            break
          } else {
            continue NextTask
          }
        _ => fail("original middle Compute must commit before Model")
      }
    }
    assert_eq(@strategy.next_captured_task(dag), Some(model_task))
    let predecessor = @strategy.captured_task_input(
      dag,
      model_task,
      10000,
      10000,
      input_index=operand,
      borrow_managed=work.borrow_original_predecessors(dag),
    ).unwrap()
    let (_, execution, measurement) = client_local_execution_limits(max_rows=1)
    let mapping : @execution.InferPreparationLimits = {
      max_items: 1,
      max_work: 100000,
      max_frames: 100,
      max_workspace_slots: 10000,
      values: { max_nodes: 10000, max_depth: 100, max_text_bytes: 10000, },
      logical: {
        max_input_rows: 1L,
        max_value_bytes: 10000L,
        max_live_value_bytes: 100000L,
        max_work: 100000L,
      },
    }
    let before = @resources.ledger_usage(ledger)
    assert_true(
      start_client_composed_infer_input(
        f.occurrence,
        prefix,
        [],
        execution,
        measurement,
        mapping,
      )
      is Err(UnsupportedProgram),
    )
    let child = start_client_composed_infer_input(
      f.occurrence,
      prefix,
      [@local.managed_provider_relation_input(predecessor)],
      execution,
      measurement,
      mapping,
    ).unwrap()
    assert_true(
      physical_equal(
        client_infer_completed_input(child).unwrap(),
        @execution.producer_read_original_output(predecessor).unwrap(),
      ),
    )
    assert_eq(@resources.ledger_usage(ledger), before)
    let mut mapped = None
    for _ in 0..<10000 {
      match advance_client_infer_input(child, 1).unwrap() {
        Continue(..) => ()
        Complete(rows, ..) => {
          mapped = Some(rows)
          break
        }
        _ =>
          abort(
            "the retained capture must reach Model rows without scan replay",
          )
      }
    }
    let rows = mapped.unwrap()
    assert_eq(@execution.prepared_infer_rows_count(rows), 1)
    assert_true(
      @execution.prepared_infer_rows_value(rows, 0, 0).unwrap().value
      is @admitted.Text("hello"),
    )
    assert_eq(@resources.ledger_usage(ledger), before)
    assert_true(cleanup_client_infer_input(child).unwrap())
    assert_true(@query.captured_source_statistics(original_source) is Some(_))
    let receipt = csv_model_query_receipt(
      f, dag, acquisition, capture, original_source, requirement,
    )
    let sources = csv_model_query_sources(f, receipt)
    assert_true(
      @publication_host.client_infer_composed_sources_matches(
        sources,
        f.occurrence,
      ),
    )
    assert_true(close_retained_effect_task_scope(work))
    @row_source_host.close_accounted_row_run(source).unwrap()
    assert_false(
      @publication_host.client_infer_composed_sources_matches(
        sources,
        f.occurrence,
      ),
    )
    assert_false(@execution.producer_read_available(predecessor))
  }
  retire_installed_source_read(read).unwrap()
  assert_true(
    @publication_host.finish_client_model_read_scope(
      scope,
      f.compiled,
      f.definition,
      f.graph,
      true,
    ).unwrap(),
  )
  retire_installed_managed_run(run).unwrap()
  assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)
}

///|
test "plain acquired Model constructs its original Graph module and Source reader on one Request without Content" {
  request_plain_captured_model_case()
}

///|
test "same Unit captured Model reads the committed predecessor without replaying Source" {
  let document =
    #|{"version":"actql/0.1","id":"same-unit-captured-model","stages":[{"id":"main","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"steps":[{"filter":"id >= 0"},{"select":["id","amount"],"as":"selected"},{"derive":{"text":{"literal":"hello"}}},{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"classified"}],"results":{"rows":{"from":"classified","fields":["id","outcome","value"]}}}],"results":{"rows":{"from":{"stage":"main","result":"rows"}}}}
  request_plain_captured_model_case(authored=Some(document), consume_input=true)
}

///|
fn csv_model_query_document() -> String {
  let csv =
    #|{"csv":{"connector":"csv-fixture","resource":"records","view":"records"}}
  let query =
    #|{"from":"csv","filter":"id <> 'skip'"},{"select":["id"],"as":"kept"}
  let infer =
    #|{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"id"}}},"as":"classified"}
  let serialized =
    #|{"serialize":{"format":"jsonl","fields":["id","outcome"],"name":"kept.jsonl","preserve_order":true,"bounds":{"max_rows":1,"max_bytes":512}},"as":"attachment"}
  let results =
    #|{"rows":{"from":"attachment","fields":["name","content","media_type","size_bytes","row_count"]}}
  let source =
    $|{"id":"source","inputs":\{csv},"steps":[\{query}],"results":{"selected":{"from":"kept","fields":["id"]}}}
  let main =
    $|{"id":"main","inputs":{"kept":{"result":{"stage":"source","result":"selected"}}},"from":"kept","steps":[\{infer},\{serialized}],"results":\{results}}
  (
    $|{"version":"actql/0.1","id":"csv-query-model","stages":[\{source},\{main}],"results":{"rows":{"from":{"stage":"main","result":"rows"}}}}
  )
}

///|
fn capture_model_csv_query(
  selected : ClientInstalledOriginalSourceRead,
  declaration : @row_source_host.RowDeclaration,
  table : @row_source_host.LocalCsvTable,
  ledger : @resources.Ledger,
  bytes : Bytes,
  quote : @row_source_host.LocalCsvPageTransport,
) -> (
  @row_source_host.RowRun,
  @row_source_host.RowSourceCapture,
  @query.CapturedInputSource,
) raise {
  let transfer = bytes.length().to_int64()
  let run = match
    start_installed_original_source_rows(
      selected,
      ledger,
      "original-csv-model",
      _ => true,
      transfer,
      quote.execution_bytes,
    ) {
    Ok(run) => run
    Err(Acquisition(Physical(InvalidLimits))) =>
      fail("installed CSV Read rejected its provider capacity")
    Err(Acquisition(Physical(TransferLimit))) =>
      fail("installed CSV Read exhausted its transfer capacity")
    Err(Acquisition(Physical(ExecutionLimit))) =>
      fail("installed CSV Read exhausted its execution capacity")
    Err(Acquisition(Physical(RetentionLimit))) =>
      fail("installed CSV Read exhausted its retention capacity")
    Err(ForeignOriginal) => fail("installed CSV Read rejected its owner")
    Err(_) => fail("installed CSV Read did not start")
  }
  @row_source_host.begin_row_run(run, 4096, 16, 16).unwrap()
  let borrow = borrow_installed_original_source_rows(selected, run).unwrap()
  let returned = Ref(false)
  @row_source_host.bind_row_run_response_borrow_cleanup(borrow, () => {
    returned.val
  }).unwrap()
  let receiver = @row_source_host.prepare_local_csv_whole_response(
    borrow, declaration, table, quote, 4096,
  ).unwrap()
  let response = @row_source_host.new_file_row_response(borrow, bytes.length())
  @row_source_host.begin_file_row_response(response).unwrap()
  let charge = @row_source_host.accept_file_row_response(response, bytes).unwrap()
  assert_eq(
    @row_source_host.admit_charged_local_csv_rows(receiver, charge, bytes).unwrap(),
    2,
  )
  let (capture, _, _, _, _) = retire_query_file_capture(
    run, borrow, ledger, returned,
  )
  let source = @row_source_host.row_capture_source(capture).unwrap()
  assert_eq(@query.captured_source_row_count(source), Some(1))
  (run, capture, source)
}

///|
let csv_model_query_interval : (String, String) = (
  "2026-11-12T00:00:00.000Z",
  "2026-11-12T00:00:02.000Z",
)

///|
fn csv_model_query_receipt(
  f : RequestSerializedModelFixture,
  run : @strategy.CapturedDAG,
  acquisition : @row_source_host.RowAcquisition,
  capture : @row_source_host.RowSourceCapture,
  source : @query.CapturedInputSource,
  requirement : @planning.QueryRequirement,
) -> @publication_host.ClientInferSourceReceipt {
  let wire : @execution.RowWireLimits = {
    max_columns: 4,
    max_order_work: 10000,
    max_bytes: 16384,
    max_nodes: 1000,
    max_depth: 16,
  }
  let identity = @query.identify_captured_source_relation(
    source,
    1,
    { max_nodes: 1000, max_text_bytes: 8192, max_depth: 16, max_work: 10000, },
    wire,
    wire,
    { max_fields: 4, max_bytes: 4096, max_nodes: 1000, max_depth: 16, },
    16384,
  ).unwrap()
  let logical = @publication_host.issue_captured_source_input_logical(
    @strategy.captured_dag_graph(run),
    source,
    identity,
    requirement,
  ).unwrap()
  let facts = @planning.query_requirement_source_evidence_facts(requirement).unwrap()
  let data_policy = @planning.query_source_evidence_fact_values(facts)[3]
  let authority = @publication_host.client_request_authority_scope_cid(
    f.request,
  )
  let evidence = @row_source_host.issue_row_source_evidence(
    acquisition, capture, identity, logical, authority, data_policy, csv_model_query_interval.1,
  ).unwrap()
  { source, identity, original: @publication_host.Query(requirement), logical, evidence, }
}

///|
fn csv_model_query_sources(
  f : RequestSerializedModelFixture,
  receipt : @publication_host.ClientInferSourceReceipt,
) -> @publication_host.ClientInferComposedSources {
  @publication_host.admit_client_infer_source_receipts(
    f.occurrence,
    { 0: receipt },
    @publication_host.client_request_authority_scope_cid(f.request),
    csv_model_query_interval.0,
    csv_model_query_interval.1,
  ).unwrap()
}

///|
fn csv_model_query_predecessor(
  f : RequestSerializedModelFixture,
  run : @strategy.CapturedDAG,
  pins : @strategy.CapturedCompletedUnitResults,
  handoff : @strategy.CapturedCompletedUnitResultHandoff,
  scope : @publication_host.ClientModelReadScope,
  receipt : @publication_host.ClientInferSourceReceipt,
  receiving : @graph.CheckedOperandResultImport,
) -> @publication_host.ClientWholeUnitResultInput {
  let (port, _) = @strategy.captured_completed_unit_result_export_original(
    handoff, pins, 0,
  ).unwrap()
  guard physical_equal(port, receiving.port) else {
    abort("the CSV Result export did not match its checked receiving edge")
  }
  let (_, read) = @strategy.retain_captured_completed_unit_result_input(
    handoff,
    receiving.edge_index,
    128,
    65536,
  ).unwrap()
  let invocation = @publication_host.prepare_client_whole_local_unit_invocation(
    scope,
    f.definition,
    f.request,
    run,
    pins,
    Some(({ 0: receipt }, csv_model_query_interval)),
    0,
    65536,
    8192,
    64,
    _ => true,
    (_, _) => true,
    imports=[],
  ).unwrap()
  let retention = @publication.seal_publication_contract(
    "result_retention_policy",
    (
      #|{"version":"actql-result-retention-policy/0.1","retention_contract_cid":"sha256:8888888888888888888888888888888888888888888888888888888888888888","effective_data_policy_cid":"sha256:7777777777777777777777777777777777777777777777777777777777777777","available_until":"2099-01-01T00:00:00.000Z","delete_by":"2099-01-02T00:00:00.000Z","extension_ceiling_at":"2099-01-03T00:00:00.000Z","metadata_retention_policy_cid":"sha256:9999999999999999999999999999999999999999999999999999999999999999","metadata_delete_by":"2099-01-04T00:00:00.000Z","clock_contract_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"}
    ),
    65536,
    8192,
    64,
  ).unwrap()
  let unit = @publication_host.prepare_client_whole_local_unit_publication(
    invocation,
    retention,
    65536,
    8192,
    64,
    _ => true,
    (_, _) => true,
  ).unwrap()
  let artifact = @publication_host.issue_client_whole_local_result_artifact(
    unit,
    0,
    handoff,
    100000,
    65536,
    8192,
    64,
    () => true,
    (_, _) => true,
  ).unwrap()
  let manifest = @publication_host.issue_client_whole_local_result_manifest(
    unit,
    [artifact],
    65536,
    8192,
    64,
    _ => true,
    _ => true,
  ).unwrap()
  @publication_host.prepare_client_whole_unit_result_input(
    receiving.receiver.consumer,
    receiving.ordinal,
    artifact,
    manifest,
    read,
  ).unwrap()
}

///|
fn settle_csv_model_serialization(
  fixture : RequestSerializedModelFixture,
  run : @strategy.CapturedDAG,
  original_model : @infer_host.OutputUse,
  content : ClientLocalContentStep,
  limits : ClientSerializationWorkspaceLimits,
  store : @vertical_store.Store,
  store_authority : String,
) -> (
  @publication_host.ClientSerializationGeneration,
  @vertical_store.CapturedContentCustody,
  String,
) raise {
  let (input, receipt, encoder) = client_local_content_generation_input(content).unwrap()
  let backing = client_local_content_generated_backing(content).unwrap()
  let evidence = @infer_host.bind_original_model_serialization_input(
    original_model,
    fixture.compiled,
    fixture.definition,
    fixture.graph,
    input,
    receipt,
    run,
    limits.contract_bytes,
    limits.contract_nodes,
    limits.contract_depth,
  ).unwrap()
  let reference_limits : @admitted.ReferenceLimits = {
    max_bytes: limits.reference_bytes,
    max_nodes: limits.reference_nodes,
    max_depth: limits.reference_depth,
    max_text_units: limits.reference_bytes,
  }
  let authority = @publication_host.client_request_authority_scope_cid(
    fixture.request,
  )
  let policy = @publication_host.client_compiled_run_serialization_policy_body(
    fixture.compiled,
  ).unwrap()
  let candidate = @publication.prepare_generated_content_reference(
    encoder,
    {
      content_store_id: "original-memory-fixture",
      content_store_cid: store_authority,
      workspace_scope_cid: authority,
      storage_scope: "workspace",
      retention_class: "fixture",
      expires_at: None,
      availability_evidence_cid: "sha256:" + "3".repeat(64),
      effective_data_policy_cid: @publication.captured_effect_dependency_body_cid(
        policy,
      ),
      data_classification: "unknown",
      issuer_contract_cid: "sha256:" + "5".repeat(64),
      capture_authority_cid: authority,
    },
    reference_limits,
  ).unwrap()
  let (wire, written) = backing
    .with_generated_bytes(candidate, (bytes, len) => {
      (@utf8.decode_lossy(bytes[:len]), len)
    })
    .unwrap()
  assert_eq(wire, "{\"id\":\"keep\",\"outcome\":\"ok\"}\n")
  let counter = client_local_content_byte_completion(content).unwrap()
  assert_eq((counter.row_count, counter.size_bytes), (1, written))
  let custody = store
    .prepare_generated_content_custody(
      candidate,
      "sha256:" + @sha.hex(@utf8.encode(authority + "/kept.jsonl")),
    )
    .unwrap()
  custody.persist_generated_backing(backing).unwrap()
  custody.confirm(8).unwrap()
  let current = () => custody.matches_generated_confirmed(candidate)
  let issuer = @admitted.bind_reference_issuer(
    (_, wire) => {
      current() &&
      wire == @publication.generated_content_reference_wire(candidate)
    },
    _ => current(),
  )
  let reference = @publication.issue_generated_content_reference(
    candidate, issuer, reference_limits,
  ).unwrap()
  let generation = complete_client_local_content_step(
    content,
    fixture.compiled,
    fixture.definition,
    evidence,
    candidate,
    reference,
    current,
    limits.export_limits.values,
    256,
  ).unwrap()
  (
    generation,
    custody,
    @publication.generated_content_reference_wire(candidate),
  )
}

///|
fn bind_csv_model_fixture_dispatch(
  fixture : RequestSerializedModelFixture,
  model : @infer_host.Execution,
  account : @authorization.AdmittedAccountConfiguration,
  at : String,
  entered : Ref[Int32],
) -> Unit raise {
  let prepared = @infer_host.prepared_call_set(model).unwrap()
  let count = @model.prepared_model_call_count(prepared).unwrap()
  assert_eq(count, 1)
  let artifact = @model.prepared_model_input_artifact(prepared).unwrap()
  let observation = @infer_host.call_scope(model).unwrap()
  let provider = @publication_host.issue_client_model_provider_binding(
    "models/fixture", "{}", "{}", "{}",
  ).unwrap()
  let (revision, contract, configuration) = @publication.model_provider_binding_configuration_cids(
    provider,
  ).unwrap()
  let (task, _, _) = @publication_host.client_infer_occurrence_coordinates(
    fixture.occurrence,
  )
  let model_task = @environment.model_execution_task(
    @publication_host.client_infer_plan_graph_execution_contract(fixture.graph),
  )
  let boundary : @publication.ModelInvocationBoundary = {
    unit_id: @publication_host.client_infer_call_scope_unit_id(observation).unwrap(),
    task_index: task.to_int64(),
    strategy_revision: 0L,
    inference_barrier_cid: @publication_host.client_infer_plan_graph_barrier_cid(
      fixture.graph,
    ),
    account_id: account.account_id(),
    configuration_cid: account.configuration_cid(),
    entry_id: "model-policy",
    principal: "fixture-principal",
    connection: @environment.model_task_connector(model_task),
    resource: @environment.model_task_identity(model_task).2,
    context_cid: @publication.run_publication_execution_context(
      @publication_host.client_compiled_run_admission(fixture.compiled),
    ),
    installation_revision_cid: revision,
    configuration_contract_cid: contract,
    provider_configuration_cid: configuration,
  }
  let strings = (fields : Array[(String, String)]) => {
    fields.map(pair => (pair.0, Json::string(pair.1)))
  }
  let authority = Json::object(
    Map::from_array(
      strings([
        ("account_id", boundary.account_id),
        ("configuration_cid", boundary.configuration_cid),
        ("entry_id", boundary.entry_id),
        ("principal", boundary.principal),
        ("connection", boundary.connection),
        ("resource", boundary.resource),
        ("operation", "infer"),
        ("boundary", "activation"),
        ("context_cid", boundary.context_cid),
      ]),
    ),
  )
  let fields = strings([
    ("version", "actql-model-invocation-scope/0.1"),
    (
      "run_definition_cid",
      @publication.publication_contract_identity(fixture.definition),
    ),
    ("inference_barrier_cid", boundary.inference_barrier_cid),
    ("input_artifact_cid", @publication.run_evidence_value_identity(artifact)),
    ("provider_binding_cid", @publication.run_evidence_value_identity(provider)),
  ])
  fields.push(("task_index", Json::number(boundary.task_index.to_double())))
  fields.push(("strategy_revision", Json::number(0)))
  fields.push(
    (
      "model_call_slot_cids",
      Json::array(
        Array::makei(count, i => {
          Json::string(
            @publication.run_evidence_value_identity(
              @model.prepared_model_call_at(prepared, i).unwrap(),
            ),
          )
        }),
      ),
    ),
  )
  fields.push(("authorization_context", authority))
  let scope = @publication.seal_run_evidence_value(
    "model_invocation_scope",
    Json::object(Map::from_array(fields)).stringify(),
    16384,
    1024,
    20,
  ).unwrap()
  let bound = @infer_host.bind_model_scope(
    model, prepared, scope, provider, boundary,
  ).unwrap()
  let dispatch = @publication_host.issue_client_infer_dispatch_admission(
    fixture.compiled,
    fixture.definition,
    account,
    boundary.principal,
    at,
    model_scope=Some(bound),
    observe_clock=() => at,
    observe_current=() => Ok((account, at)),
  ).unwrap()
  @infer_host.bind_model_dispatch(model, prepared, dispatch, entry => {
    // The fixture owns this synchronous acknowledgement port. It does not
    // stand in for retained Store bytes or a recoverable Entry.
    guard entered.val == 0 &&
      @model.acknowledge_model_call_entry(entry, prepared) is Some(_) else {
      return false
    }
    entered.val += 1
    true
  }).unwrap()
}

///|
extern "js" fn csv_model_test_directory() -> String =
  #| () => {
  #|   const fs = process.getBuiltinModule('node:fs');
  #|   const path = process.getBuiltinModule('node:path');
  #|   const os = process.getBuiltinModule('node:os');
  #|   const directory = fs.mkdtempSync(path.join(os.tmpdir(), 'actql-csv-model-'));
  #|   process.once('exit', () => fs.rmSync(directory, { recursive: true }));
  #|   return directory;
  #| }

///|
priv struct CsvModelTestStore {
  publisher : @vertical_store.Store
  database : @vertical_sqlite.Database
  operation : @vertical_sqlite.NativeStoreOperationOriginal
  journal_write : Ref[Bool]
  installation : @publication_host.ClientLocalJournalInstallationOriginal
  root_identity : (UInt64, UInt64)
  account : @authorization.AdmittedAccountConfiguration
}

///|
async fn[T] with_csv_model_test_store(
  path : String,
  authority : String,
  create : Bool,
  use_store : async (CsvModelTestStore) -> T,
) -> T {
  let primitives = @vertical_node.node_local_filesystem()
  let root = @vertical_fs.open_root_in_current_read_context_with_custody(
    path,
    256,
    private_root=true,
    primitives~,
  ).unwrap()
  defer root.close().unwrap()
  let account_wire =
    #|{"version":"actql-execution-account-config/0.1","account_id":"infer-fixture","entries":[{"entry_id":"model-policy","outcome":"allow","principal":{"any_of":["fixture-principal"]},"connection":{"any_of":["models/fixture"]},"resource":{"all":true},"operation":{"any_of":["infer"]},"exclusions":[]}]}
  let account = @authorization.admit_account_configuration_json(account_wire).unwrap()
  let account_bytes = @utf8.encode(account_wire)
  let state_name = @publication_host.client_local_journal_state_directory()
  let filename = @publication_host.client_local_journal_database_filename()
  if create {
    root.create_directory(state_name).unwrap() |> ignore
    root.create_directory("results").unwrap() |> ignore
    let account_file = root
      .create_writer("account-stage", account_bytes.length().to_int64())
      .unwrap()
    account_file.append(account_bytes).unwrap()
    account_file.seal("account.json").unwrap() |> ignore
  }
  let account_file = root.inspect_generation("account.json").unwrap().unwrap()
  let results = root.inspect_directory("results").unwrap().unwrap()
  let state = root.open_child(state_name).unwrap()
  defer state.close().unwrap()
  if create {
    state.create_writer("journal-stage", 0L).unwrap().seal(filename).unwrap()
    |> ignore
  }
  let state_ownership = state.private_ownership().unwrap()
  let root_ownership = root.private_ownership().unwrap()
  let root_identity = (root_ownership.device, root_ownership.inode)
  let installation = @publication_host.prepare_client_local_journal_installation(
    account,
    account_bytes,
    b"{\"files\":[],\"managed_root\":null,\"version\":\"actql-native-local-configuration-selection/0.1\"}",
    {
      nonce: @sha.hex(@utf8.encode(path)),
      parent: root_identity,
      root: (state_ownership.device, state_ownership.inode),
      source_root: root_identity,
      source_file: "account.json",
      source_path: path + "/account.json",
      source_generation: (
        account_file.device,
        account_file.inode,
        account_file.size,
      ),
      state_name,
    },
  ).unwrap()
  let journal = state.inspect_generation(filename).unwrap().unwrap()
  let database = @vertical_journal.open_host_journal(
    path + "/" + state_name + "/" + filename,
    create,
    65536L,
  ).unwrap()
  defer database.close_checked().unwrap()
  if create {
    database.begin_immediate().unwrap()
    database.initialize_local_journal_catalog().unwrap()
    database.commit().unwrap()
  }
  let pending = Ref(false)
  let operation = database
    .managed_store_operation({
      route: tag => {
        match tag {
          0 | 4 if !pending.val => pending.val = true
          3 if pending.val => pending.val = false
          -1 => ()
          _ => return -1
        }
        0
      },
      read_current: () => pending.val,
      pending: () => pending.val,
      cleanup_only: () => false,
      prepare_publication: (_, _, _, _) => 0,
      prepare_delivery: _ => 0,
      prepare_workspace: (_, _, _, _) => 0,
    })
    .unwrap()
  defer database.return_pinned_store_operation(operation).unwrap()
  let store = @vertical_store.open_original_local_store_with_custody(
    CombinedJournal(
      (
        database,
        state,
        { device: journal.device, inode: journal.inode, },
        @publication_host.ClientPublicationClockConfirmation::new(),
      ),
    ),
    Some(operation),
    path + "/results",
    authority,
    65536L,
    16L,
    65536L,
    existing=true,
    root_ownership=Some(results),
    root_primitives=primitives,
  ).unwrap()
  let result = use_store({
    publisher: store,
    database,
    operation,
    journal_write: Ref(false),
    installation,
    root_identity,
    account,
  })
  assert_true(store.close().unwrap())
  result
}

///|
fn publish_csv_model_result(
  fixture : RequestSerializedModelFixture,
  owner : ClientInstalledManagedRun,
  run : @strategy.CapturedDAG,
  execution : LocalValuesExecution,
  storage : CsvModelTestStore,
  observation : @publication.RunEvidenceValue,
  invocation : @publication.PublicationContract,
  source_evidence : Array[@publication.RunEvidenceValue],
  model_evidence : Array[@publication.RunEvidenceValue],
  generations : Array[@publication.BoundContentGeneration],
  at : String,
) -> @vertical_publication.NativeRunPublicationResult raise {
  let definition = fixture.definition
  let run_cid = @publication.publication_contract_identity(definition)
  let authority_scope = @publication_host.client_request_authority_scope_cid(
    fixture.request,
  )
  let generation = generations[0]
  let (authority, _) = @publication.bound_content_generation_location(
    generation,
  ).unwrap()
  let input = @publication.bound_content_generation_input_relation_cid(
    generation,
  ).unwrap()
  let policy = @publication_host.client_compiled_run_serialization_policy_body(
    fixture.compiled,
  ).unwrap()
  let policy_cid = @publication.captured_effect_dependency_body_cid(policy)
  let namespace_id = @publication.publication_contract_run_definition_scope(
    definition,
  ).unwrap()
  let original_store = storage.publisher
    .select_committed_publication_store(
      storage.installation,
      storage.root_identity,
      namespace_id,
    )
    .unwrap()
  let intent : @vertical_publication.NativeRunPublicationIntent = {
    namespace_id,
    authority_scope_cid: authority_scope,
    publication_policy_cid: policy_cid,
    publication_target_cid: authority,
    requested_at: at,
  }
  let service = @vertical_publication.install_native_run_publication_service(
    storage.publisher,
    @vertical_publication.install_native_run_publication_authority(authorization => {
      authorization.namespace_id == intent.namespace_id &&
      authorization.authority_scope_cid == authority_scope &&
      authorization.run_definition_cid == run_cid
    }),
    65536,
    4096,
    32,
    client_request=Some(fixture.request),
    store_current=Some(() => {
      if storage.journal_write.val {
        storage.publisher.journal_publication_current(storage.database)
      } else {
        storage.publisher.retained_data_current()
      }
    }),
    commit_guard=work => {
      let database = storage.database
      let store_issue = issue => {
        @vertical_publication.NativeRunPublicationIssue::Store(
          @vertical_store.Database(issue),
        )
      }
      database
      .enter_store_operation(Some(storage.operation))
      .map_err(store_issue)
      .bind(rows => {
        defer storage.operation.leave_store().unwrap()
        database
        .begin_immediate()
        .map_err(store_issue)
        .bind(_ => {
          storage.journal_write.val = true
          defer {
            storage.journal_write.val = false
          }

          let access = @vertical_publication.native_run_publication_journal_commit_access(
            storage.publisher,
            rows,
            request => {
              @publication_host.bind_client_committed_run_write_context(
                original_store,
                fixture.request,
                definition,
                request_graph_policy_wire,
                Some(
                  @publication_host.client_local_publication_store_binding(
                    original_store,
                  ),
                ),
                request,
                { wire_bytes: 65536, nodes: 4096, depth: 32, },
              ).map_err(_ => @vertical_publication.AccessDenied)
            },
          )
          match work(access) {
            Ok(result) =>
              database.commit().map_err(store_issue).map(_ => result)
            Err(issue) => {
              database.rollback().unwrap()
              Err(issue)
            }
          }
        })
      })
    },
  ).unwrap()
  let published = reserve_program_publication(
    owner,
    fixture.prepared,
    sealed_replay=service.uses_sealed_result_replay(),
  ).unwrap()
  let wire : @execution.RowWireLimits = {
    max_columns: 10,
    max_order_work: 10000,
    max_bytes: 16384,
    max_nodes: 1000,
    max_depth: 32,
  }
  let exported = execution
    .prepare_result_export(
      0,
      {
        max_bytes: 16384,
        max_nodes: 1000,
        max_depth: 32,
        max_text_bytes: 16384,
      },
      256,
      256,
      {
        max_result_fields: 10,
        max_result_mapping_work: 10000,
        max_result_order_work: 10000,
        max_result_workspace_entries: 1024,
        max_rows: 1,
        values: {
          max_nodes: 1000,
          max_text_bytes: 16384,
          max_depth: 32,
          max_work: 10000,
        },
        payload_wire: wire,
        logical_wire: wire,
        schema: {
          max_fields: 10,
          max_bytes: 16384,
          max_nodes: 1000,
          max_depth: 32,
        },
        max_batch_bytes: 16384,
      },
      publication=Some(published),
      borrow_original=true,
    )
    .unwrap()
  defer exported.close()
  let original_normalization = @publication_host.issue_prepared_client_local_normalization(
    fixture.prepared,
  ).unwrap()
  let normalization_journal = @publication_host.prepared_client_local_normalization_evidence(
    fixture.prepared,
    original_normalization,
  ).unwrap()
  let authoring = @publication_host.issue_prepared_client_authoring_context(
    fixture.prepared,
    65536,
    4096,
    32,
  ).unwrap()
  let retention = @publication.issue_initial_result_retention(
    "sha256:" + "8".repeat(64),
    policy_cid,
    "2026-12-15T00:00:00.000Z",
    "2026-12-16T00:00:00.000Z",
    "2026-12-17T00:00:00.000Z",
    "sha256:" + "9".repeat(64),
    "2026-12-18T00:00:00.000Z",
    "sha256:" + "a".repeat(64),
    65536,
    4096,
    32,
  ).unwrap()
  let preparation = @vertical_publication.prepare_exported_effect_free_run_publication_native(
    service,
    run,
    {
      admission: @publication_host.client_compiled_run_admission(
        fixture.compiled,
      ),
      run_definition: definition,
      invocation,
      observation,
      normalization_journal,
      binding_names: [],
      binding_digests: [],
      source_evidence,
      model_evidence,
      barrier_attempt_receipt_cids: [],
      source_advances: [],
      authoring,
    },
    [exported.output_export()],
    [
      {
        retention,
        computation_contract_cid: @publication.publication_contract_identity(
          @publication_host.client_compiled_run_plan(fixture.compiled),
        ),
        input_relation_cids: [input],
        scope_cid: run_cid,
        effective_data_policy_cid: policy_cid,
        store_authority_cid: authority,
        material_generation_cid: "sha256:" +
        @sha.hex(@utf8.encode(run_cid + "/rows")),
        max_payload_bytes: 16384L,
      },
    ],
    intent,
    {
      attempt_id: "csv-model-publication",
      fence_cid: "sha256:" + @sha.hex(@utf8.encode(run_cid + "/publication")),
      external_idempotency_key: None,
      started_at: at,
      committed_at: at,
    },
    publication=Some(published),
    content=generations,
  ).unwrap()
  let result = preparation.commit().unwrap()
  assert_true(result.committed)
  result
}

///|
async test "CSV Query lends its exact Result to Model and terminal Content" {
  let path = csv_model_test_directory()
  let store_authority = "sha256:" + @sha.hex(@utf8.encode(path))
  let source_starts = Ref(0)
  let calls = Ref(0)
  let (request, definition, public_index, reference) = with_csv_model_test_store(
    path,
    store_authority,
    true,
    store => {
      run_csv_model_publication(store, store_authority, source_starts, calls)
    },
  )
  let scope = @publication_host.client_request_authority_scope_cid(request)
  let run = @publication.publication_contract_identity(definition)
  let namespace_id = @publication.publication_contract_run_definition_scope(
    definition,
  ).unwrap()
  with_csv_model_test_store(path, store_authority, false, storage => {
    let store = storage.publisher
    let result = store
      .with_publication_read(read => {
        read.resolve_committed_result(
          namespace_id, scope, run, "rows", 65536, 4096, 32,
        )
      })
      .unwrap()
      .unwrap()
    assert_eq(
      @publication.publication_contract_identity(result.public_index_entry),
      public_index,
    )
    assert_eq(result.read.row_count, 1L)
    let seal = store
      .inspect_payload(result.read.material_generation_cid)
      .unwrap()
    let reader = store
      .open_payload_reader(
        result.read.material_generation_cid,
        expected_seal=seal,
      )
      .unwrap()
    let payload = StringBuilder()
    for _ in 0..<32 {
      let piece = reader.next(4096).unwrap()
      payload.write_string(@utf8.decode(piece.bytes))
      if piece.eof {
        break
      }
    }
    reader.finish().unwrap()
    reader.close().unwrap()
    guard @json.parse(payload.to_string()) is Array([Object(row)]) else {
      fail("the saved original Result is not one Content row")
    }
    assert_eq(row["name"], Json::string("kept.jsonl"))
    assert_eq(row["media_type"], Json::string("application/x-ndjson"))
    assert_eq(row["row_count"], Json::number(1))
    assert_eq(row["size_bytes"], Json::number(29))
    assert_eq(row["content"], @json.parse(reference))
  })
  assert_eq((source_starts.val, calls.val), (1, 1))
}

///|
async fn run_csv_model_publication(
  storage : CsvModelTestStore,
  store_authority : String,
  source_starts : Ref[Int32],
  calls : Ref[Int32],
) -> (
  @publication_host.ClientRequestIdentity,
  @publication.PublicationContract,
  String,
  String,
) {
  let view = @row_source_host.project_local_csv_relation_view(
    "records",
    ["id"],
    [false],
    [],
  ).unwrap()
  let table : @row_source_host.LocalCsvTable = {
    path: "records.csv",
    column_names: ["id"],
    integer_columns: [false],
    keys: [],
    view,
  }
  let declaration = @row_source_host.generate_relation_row_declaration(
    "csv-fixture",
    "fixture",
    "fixture/0.1",
    [view],
    {
      max_bytes: 100000,
      max_nodes: 10000,
      max_depth: 32,
      max_views: 1,
      max_fields: 1,
    },
  ).unwrap()
  let bytes = b"id\nkeep\nskip\n"
  let transfer = bytes.length().to_int64()
  let quote = table.page_transport(transfer, 4096L, 16L).unwrap()
  let provider_capacity = @execution.execution_capacity(0L, 0L)
  let f = request_serialized_model_fixture(
    single_capture=true,
    serialized=false,
    authored=Some(csv_model_query_document()),
    source_declaration=Some(declaration),
    model_content_policy_wire=Some(request_graph_policy_wire),
  )
  let ledger = f.parent.ledger
  let standard = @infer_host.prepared_composed_bounds(f.occurrence, f.graph).unwrap()
  let contract = @publication_host.client_infer_plan_graph_execution_contract(
    f.graph,
  )
  // The synchronous transport fixture must fit the same admitted Model
  // contract. Standard request and reply maxima describe a larger fixture.
  let total = @environment.model_execution_ceiling(
    contract,
    @environment.TotalWireBytes,
  )
  let limits = {
    ..standard,
    model: {
      ..standard.model,
      max_request_bytes: total / 2L,
      max_response_bytes: total - total / 2L,
    },
  }
  let sources : Ref[@publication_host.ClientInferComposedSources?] = Ref(None)
  let receipt : Ref[@publication_host.ClientInferSourceReceipt?] = Ref(None)
  let imports : Ref[@publication_host.ClientWholeUnitResultInput?] = Ref(None)
  let account = storage.account
  let observed_at = "2026-11-12T00:00:03.000Z"
  let entered = Ref(0)
  let settlements = Ref(0)
  // One prepared slot may reserve the selected fixture's full quantities.
  let quantities : @resources.QuantityAmounts = {
    tokens: @environment.model_execution_ceiling(
      contract,
      @environment.TotalTokenReservation,
    ),
    cost_units: @environment.model_execution_ceiling(
      contract,
      @environment.TotalCostUnits,
    ),
    duration_ms: @environment.model_execution_ceiling(
      contract,
      @environment.TotalDurationMs,
    ),
  }
  let model_capacity : @model.ModelQuantityCapacity = {
    limits: quantities,
    per_attempt: quantities,
  }
  let read_retention = limits.mapping.logical.max_live_value_bytes
  let read_execution = limits.identity.wire.max_bytes.to_int64()
  let original_scope = Ref(None)
  let original_read = Ref(None)
  let original_model = Ref(None)
  let input_values = []
  let response = @model.install_model_provider("models/fixture", request => {
    calls.val += 1
    input_values.push(request.inputs)

    Ok({
      value: @admitted.object_value([
        ("reason", @admitted.null_value()),
        ("risk", @admitted.text_value("low", 100).unwrap()),
      ]).unwrap(),
      provider_model: "fixture-risk-model",
      provider_request_id: "csv-model-1",
      input_tokens: 1L,
      output_tokens: 2L,
      observed_at: "2026-11-12T00:00:03.000Z",
    })
  }).unwrap()
  let captured_calls = Ref(None)
  let model_issue = Ref(None)
  let model_output = Ref(None)
  let content_step = Ref(None)
  let content_generation = Ref(None)
  let content_ports : ClientTerminalModelContentPorts = {
    physical: {
      cancel: () => true,
      stopped: () => true,
      cleanup: () => Ok(true),
    },
    retain: (step, demand) => {
      guard content_step.val is None else { return false }
      content_step.val = Some((step, demand.limits))
      true
    },
  }
  let terminal_task = @publication_host.client_task_compilation_terminal_model_content(
      f.compilation,
    ).unwrap().task
  let original = prepare_request_model_capture_module(
    f.parent,
    f.input,
    f.request,
    f.compiled,
    f.definition,
    f.compilation,
    model_module_fixture_sources(
      f.parent,
      f.input,
      f.contracts,
      [declaration],
      original_row_query_contract_fixture,
      original_row_evidence_contract_fixture,
      Some([provider_capacity]),
      None,
      [],
    ),
    [transfer],
    [quote.execution_bytes],
    f.contracts,
    true,
    0,
    _ => [],
    terminal_content=Some(content_ports),
    components_factory=(index, _, prefix, _) => {
      guard index == 0 else { abort("expected the original Model component") }
      @infer_host.composed_local_provider(
        f.occurrence,
        limits,
        (task_sequence, inputs) => {
          guard original_scope.val is Some(scope) &&
            @execution.borrow_generated_component_workspace(
              task_sequence, prefix,
            )
            is Some(input_prefix) &&
            @publication_host.prepare_claimed_client_model_read(
              scope,
              f.compiled,
              f.definition,
              f.graph,
              read_retention,
              read_execution,
              read => original_read.val = Some(read),
            )
            is Ok((read, consumer)) else {
            return Err(@infer_host.InvalidAdvance)
          }
          @infer_host.start_original_composed(
            f.occurrence,
            f.graph,
            input_prefix,
            inputs,
            response,
            limits,
            f.compiled,
            f.definition,
            consumer,
            read_retention,
            read_execution,
            read_retention,
            read_execution,
            sources=sources.val,
            input_body_read=Some(read),
          ).bind(execution => {
            guard @infer_host.require_model_call_entry(execution) is Ok(_) &&
              @infer_host.bind_quantity_capacity(execution, model_capacity)
              is Ok(_) else {
              return Err(@infer_host.InvalidAdvance)
            }
            original_model.val = Some(execution)
            guard imports.val is Some(imported) &&
              @publication_host.retain_client_infer_whole_result_reader(
                f.occurrence,
                imported,
              )
              is Some(reader) &&
              @infer_host.bind_whole_result_artifact_input(
                execution,
                imported.index,
                imported.artifact,
                imported.manifest,
                reader,
              )
              is Ok(_) else {
              return Err(@infer_host.InvalidAdvance)
            }
            Ok(execution)
          })
        },
        issue => {
          model_issue.val = Some(issue)
          @connector.ComputeUnsupported
        },
        OriginalRunModel(_ => Ok(()), (_, _) => Ok(())),
        retain_completed=execution => {
          captured_calls.val = @infer_host.capture(execution)
          model_output.val = @infer_host.acquire_output(execution)
          captured_calls.val is Some(_) && model_output.val is Some(_)
        },
        input_prefix=Some(prefix),
      )
    },
  )
  let plan = prepare_installed_mock_model_capture_plan_binding(
    original,
    f.compiled,
    f.definition,
    f.occurrence,
    f.graph,
    limits.model.ledger,
    read_retention,
    read_execution,
    20,
    20,
    20,
  ).unwrap()
  let scope = prepare_request_model_read_scope(f.parent, f.input, plan).unwrap()
  original_scope.val = Some(scope)
  complete_request_model_preparation(f.parent, f.input, plan).unwrap()
  assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
  let owner = begin_request_model_managed_run(f.parent, f.request, scope).unwrap()
  let (setup, run, _) = open_installed_managed_pending_capture_host(
    owner,
    f.prepared,
    f.request,
    keyed=None,
  )
  let read_child = Ref(None)
  let source_receipts = Ref(0)
  let (model_task, _, model_step) = @publication_host.client_infer_occurrence_coordinates(
    f.occurrence,
  )
  let provenance = @graph.checked_operand_provenance(
    @strategy.captured_dag_graph(run),
    model_task,
    model_step,
    0,
  ).unwrap()
  guard provenance.result_imports() is [receiving] else {
    fail("expected the checked CSV Result receiving edge")
  }
  let exported = Ref(None)
  let pins = Ref(None)
  let funding = @resources.reserve_capacity(ledger, 0L, 0L).unwrap()
  let funded = Ref((0L, 0L))
  let execution = prepare_installed_pending_source_scope(
    owner,
    f.prepared,
    f.request,
    setup,
    16,
    100000,
    () => true,
    fn(slot, original, requested_ledger) {
      guard physical_equal(original, owner) &&
        physical_equal(requested_ledger, ledger) &&
        slot.occurrence == 0 &&
        read_child.val is None else {
        return Err(MissingOutput)
      }
      guard begin_installed_original_source_read(
          original,
          f.prepared,
          f.request,
          declaration,
          slot.occurrence,
        )
        is Ok(read) &&
        read is OriginalQueryRead(read_owner, requirement, acquisition, _) else {
        return Err(MissingOutput)
      }
      source_starts.val += 1
      let (rows, capture, captured) = try! capture_model_csv_query(
        read, declaration, table, ledger, bytes, quote,
      )
      read_child.val = Some((read_owner, rows, capture))
      let original = csv_model_query_receipt(
        f, run, acquisition, capture, captured, requirement,
      )
      receipt.val = Some(original)
      sources.val = Some(csv_model_query_sources(f, original))
      Ok((OriginalRows(capture), ()))
    },
    _ => MissingOutput,
    capture_received=(_, _) => {
      source_receipts.val += 1
      Ok(())
    },
    keyed=None,
    scheduled_model=Some((task, operations) => {
      guard task == terminal_task || task == model_task else { return None }
      Some(quantum => {
        (operations.advance)(quantum)
        .map_err(issue => Driver(issue))
        .bind(progress => {
          if progress.complete {
            return Ok(ModelComplete)
          }
          if task == model_task {
            if progress.waiting {
              return Ok(
                ModelAwaitPhysical(() => {
                  guard original_model.val is Some(active) && entered.val == 0 else {
                    return Err(MissingOutput)
                  }
                  try! bind_csv_model_fixture_dispatch(
                    f, active, account, observed_at, entered,
                  )
                  Ok(())
                }),
              )
            }
            if progress.settlement is Some(_) {
              return Ok(
                ModelAwaitPhysical(() => {
                  guard original_model.val is Some(active) &&
                    @infer_host.call_settlement(active) is Some(settlement) &&
                    settlements.val == 0 &&
                    @model.acknowledge_model_call_settlement(settlement) else {
                    return Err(MissingOutput)
                  }
                  settlements.val += 1
                  Ok(())
                }),
              )
            }
          }
          if progress.settlement is Some(1) {
            return Ok(
              ModelAwaitPhysical(() => {
                guard model_output.val is Some(original_model) &&
                  content_step.val is Some((content, limits)) &&
                  content_generation.val is None else {
                  return Err(MissingOutput)
                }
                content_generation.val = Some(
                  try! settle_csv_model_serialization(
                    f,
                    run,
                    original_model,
                    content,
                    limits,
                    storage.publisher,
                    store_authority,
                  ),
                )
                Ok(())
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
      })
    }),
    prepare_source_predecessors=None,
    prepare_task=Some((task, selected) => {
      if task != receiving.receiver.consumer {
        return Ok(())
      }
      guard @strategy.pin_captured_completed_unit_results(run, 0, 1, 1000)
        is Ok(original_pins) else {
        return Err(MissingOutput)
      }
      pins.val = Some(original_pins)
      let original_export = prepare_local_unit_result_export(
        selected,
        owner,
        f.request,
        0,
        original_pins,
        0,
        16,
        100000,
        demand => {
          grow_unit_export_fixture_capacity(ledger, funding, funded, demand)
          is Ok(_)
        },
      )
      guard original_export is Ok(value) &&
        value.handoff() is Some(handoff) &&
        receipt.val is Some(original) else {
        return Err(MissingOutput)
      }
      exported.val = Some(value)
      imports.val = Some(
        csv_model_query_predecessor(
          f, run, original_pins, handoff, scope, original, receiving,
        ),
      )
      Ok(())
    }),
  ).unwrap()
  let completed = match
    drive_scheduled_local_tasks(
      execution,
      fn(_) -> Result[Unit, Unit] { Ok(()) },
      () => 0.0,
      () => true,
    ) {
    Ok((output, _)) => output
    Err((failure, _)) => {
      assert_false(local_values_execution_failure_cleanup_pending(failure))
      match model_issue.val {
        Some(Model(@model.Ledger(@resources.TransferLimit))) =>
          fail("Model exceeded the original contract transfer allowance")
        Some(InvalidAdvance) => fail("Model rejected the original Run or input")
        _ => fail("The original CSV or Model task failed")
      }
    }
  }
  assert_eq(source_starts.val, 1)
  assert_eq(source_receipts.val, 1)
  assert_eq((entered.val, calls.val, settlements.val), (1, 1, 1))
  assert_eq(captured_calls.val.unwrap().captures.length(), 1)
  guard input_values is [[("text", argument)]] &&
    argument.value is @admitted.Text("keep") else {
    fail("Model did not receive the original retained WHERE result")
  }
  let (generated, content_custody, reference) = content_generation.val.unwrap()
  let active = original_model.val.unwrap()
  let (source_started, source_completed) = csv_model_query_interval
  let completed_sources = [
    @publication_host.admit_client_run_source_receipt_observation(
      receipt.val.unwrap(),
      @publication_host.client_request_authority_scope_cid(f.request),
      source_started,
      source_completed,
    ).unwrap(),
  ]
  let (issuance_limits, bytes) = @infer_host.original_model_observation_requirements(
    [active],
    [f.graph],
    generations=[generated],
    completed_sources~,
  ).unwrap()
  let publication_capacity = @infer_host.reserve_original_infer_publication_capacity(
    active, bytes, bytes,
  ).unwrap()
  let funded_observation = @resources.ledger_usage(ledger)
  assert_true(
    @infer_host.start_complete_original_observation_issuance(
      [active],
      publication_capacity,
      issuance_limits,
      generations=[generated],
      completed_sources=[],
    )
    is Err(Model(@model.OutputIdentity)),
  )
  assert_eq(@resources.ledger_usage(ledger), funded_observation)
  let issuance = @infer_host.start_complete_original_observation_issuance(
    [active],
    publication_capacity,
    issuance_limits,
    generations=[generated],
    completed_sources~,
  ).unwrap()
  for _ in 0..<issuance_limits.max_work {
    if @infer_host.advance_observation_issuance(issuance, 1).unwrap().0 {
      break
    }
  }
  let (observation, invocation, generations) = @infer_host.observation_issuance_value_with_content(
    issuance,
  ).unwrap()
  let (inputs, model_evidence) = @infer_host.original_model_publication_inputs(
    issuance,
    f.compiled,
    f.definition,
  ).unwrap()
  let policy = @publication_host.client_compiled_run_infer_observation_policy(
    f.compiled,
  ).unwrap()
  let captured_sources = @infer_host.observation_issuance_source_originals(
    issuance,
  ).unwrap()
  let (read_owner, rows, capture) = read_child.val.unwrap()
  bind_program_model_publication_invocation(
    owner,
    f.prepared,
    f.compiled,
    f.definition,
    run,
    observation,
    invocation,
    inputs,
    policy,
    source_inputs=Some({
      captures: [@row_source_host.row_capture_source(capture).unwrap()],
      evidence: captured_sources,
      lookup: None,
      started_at: "2026-11-12T00:00:00.000Z",
      completed_at: "2026-11-12T00:00:02.000Z",
    }),
    terminal_content=Some(generated),
  ).unwrap()
  let public = publish_csv_model_result(
    f, owner, run, completed, storage, observation, invocation, captured_sources,
    model_evidence, generations, observed_at,
  )
  assert_true(content_custody.finish_published_generated().unwrap())
  assert_true(content_custody.retry_cleanup().unwrap())
  assert_true(retire_program_model_publication_invocation(owner, invocation))
  assert_true(@infer_host.cleanup_observation_issuance(issuance).unwrap())
  assert_true(
    @infer_host.release_original_infer_publication_capacity(
      publication_capacity,
    ).unwrap(),
  )
  assert_true(
    @publication_host.client_serialization_generation_capture_for(
      generated,
      f.compiled,
      f.definition,
    )
    is Some(_),
  )
  assert_true(@infer_host.release_output(model_output.val.unwrap()))
  assert_true(completed.close())
  assert_true(@infer_host.cleanup(original_model.val.unwrap()).unwrap())
  @publication_host.settle_client_model_read(original_read.val.unwrap(), true).unwrap()
  if exported.val is Some(value) {
    value.close()
  }
  if pins.val is Some(original_pins) {
    assert_true(
      @strategy.release_captured_completed_unit_results(original_pins),
    )
  }
  @resources.settle_capacity(ledger, funding).unwrap() |> ignore
  @row_source_host.close_accounted_row_run(rows).unwrap()
  retire_installed_source_read(read_owner).unwrap()
  quiesce_installed_managed_run(owner).unwrap()
  read_child.val = None
  sources.val = None
  receipt.val = None
  imports.val = None
  assert_true(
    @publication_host.finish_client_model_read_scope(
      scope,
      f.compiled,
      f.definition,
      f.graph,
      true,
    ).unwrap(),
  )
  retire_installed_managed_run(owner).unwrap()
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  (f.request, f.definition, public.public_index_entry_cid, reference)
}

///|
fn whole_model_filter_document() -> String {
  (
    #|{"version":"actql/0.1","id":"whole-model-filter","stages":[{"id":"main","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"steps":[{"filter":"id = 1"},{"select":["id","amount"],"as":"selected"},{"derive":{"text":{"literal":"hello"}}},{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"classified"}],"results":{"rows":{"from":"classified","fields":["id","outcome","value"]}}}],"results":{"rows":{"from":{"stage":"main","result":"rows"}}}}
  )
}

///|
fn request_model_filter_step_fixture(
  sequence : @execution.GeneratedSequence,
) -> Int32 raise {
  let mut found = None
  for position in 0..<@execution.generated_sequence_step_count(sequence) {
    if @execution.generated_sequence_step_at(sequence, position)
      is Some(@lower.RowStep(kernel)) &&
      @lower.kernel_body(kernel) is @lower.Filter(_) {
      assert_eq(found, None)
      found = @execution.generated_sequence_step_index_at(sequence, position)
    }
  }
  guard found is Some(step) else { fail("one Filter in its checked Task") }
  step
}

///|
fn request_whole_model_receiving_port_fixture(
  plan : ClientInstalledManagedCapturePlan,
  source : ClientInstalledWholeSourceCapacity,
  occurrence : @publication_host.ClientInferOccurrence,
  model : @execution.GeneratedSequence,
) -> (@strategy.LocalInputSlot, Int32) raise {
  let graph = plan.graph
  guard graph.direct_source_decision(0) is Ok(decision) &&
    decision.whole_read_ports(source.original) is Some([port]) else {
    fail("one checked receiving port for the original Whole Source")
  }
  let (task, _, step) = @publication_host.client_infer_occurrence_coordinates(
    occurrence,
  )
  assert_true(
    @publication_host.client_infer_boundary_sequence_matches(occurrence, model),
  )
  let operand = @publication_host.client_infer_occurrence_operand_slot(
    occurrence,
  ).unwrap()
  let mut consumer = task
  while consumer != port.consumer {
    let edges = graph
      .data_iter()
      .filter(edge => @strategy.data_edge_consumer(edge) == consumer)
      .collect()
    guard edges is [edge] &&
      @graph.graph_data_producer_target_matches(graph, edge) else {
      fail(
        "the original Whole Source must reach the Model on its checked edges",
      )
    }
    if consumer == task {
      assert_eq(@strategy.data_edge_input(edge), operand)
      assert_eq(
        @strategy.data_edge_input_origin(edge),
        @execution.OperationOperand(step, 0),
      )
    }
    consumer = @strategy.data_edge_producer(edge)
  }
  assert_true(task != port.consumer)
  (port, request_model_filter_step_fixture(plan.sequences[port.consumer]))
}

///|
test "initial Whole Model prefix keeps its original Source input row limit before filtering" {
  let f = request_serialized_model_fixture(
    single_capture=true,
    serialized=false,
    authored=Some(whole_model_filter_document()),
  )
  let (_, selected, has_query) = reserve_request_model_file_source_inputs(
    f.parent,
    f.input,
    f.request,
    requirement_for=(_, _) => Some(CompleteInput),
  )
  guard !has_query && selected is [@sourceviews.WholeInputRoute(original)] else {
    fail("expected the selected original input")
  }
  let source = prepare_installed_whole_source_capacity(
    f.prepared,
    original,
    f.declaration.unwrap(),
    f.contracts,
    installed_row_input_policy(256, 4096, 1000, 20, 256),
    None,
    input_only=true,
  ).unwrap()
  let views = Ref(None)
  let plan = prepare_request_model_capture_module(
    f.parent,
    f.input,
    f.request,
    f.compiled,
    f.definition,
    f.compilation,
    { queries: [], whole: [source], },
    [4096L],
    [2048L],
    f.contracts,
    true,
    0,
    _ => [],
    components_factory=record_model_input_fixture(views),
  )
  let (port, step) = request_whole_model_receiving_port_fixture(
    plan,
    source,
    f.occurrence,
    views.val.unwrap().0,
  )
  let sequence = plan.sequences[port.consumer]
  let requirements = @execution.generated_sequence_requirements(sequence, 100).unwrap()
  let filter = @lower.sequence_requirements_fragment_for_step(
    requirements, step,
  ).unwrap()
  assert_eq(filter.logical.max_input_rows, 256L)
  assert_eq(
    @row_source_host.row_input_acquisition_max_rows(source.acquisition),
    256,
  )
  check_whole_model_filter_rows(sequence, port, step, 256, [256])
  let facts = @planning.source_acquisition_evidence_facts(original).unwrap()
  let narrowed_task = prepare_client_local_sequences_owned(
      Pure(f.prepared),
      f.contracts,
      f.contracts.original.values_body,
      f.contracts.original.fragment_body,
      f.contracts.original.ordered_body,
      selected_task=Some(port.consumer),
      registered_rows=Some({ source_ref: facts.source_ref, max_rows: 32, }),
      complete_input_rows=Some((task, registered_rows) => {
        installed_whole_input_rows_for_task(
          @publication_host.prepared_client_graph(f.prepared),
          task,
          [source],
          registered_rows,
        )
      }),
    ).unwrap()[0]
  let funded_task = @execution.bind_generated_workspace_growth(
    narrowed_task,
    plan.capacity_plan.execution,
    536870912L,
    _ => Ok(()),
  ).unwrap()
  let requirements = @execution.generated_sequence_requirements(
    funded_task, 100,
  ).unwrap()
  let filter = @lower.sequence_requirements_fragment_for_step(
    requirements, step,
  ).unwrap()
  assert_eq(filter.logical.max_input_rows, 32L)
  check_whole_model_filter_rows(funded_task, port, step, 32, [32, 33])
  assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
  abort_request_preparation_after_cleanup(f.parent).unwrap()
  assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)
}

///|
fn check_whole_model_filter_rows(
  sequence : @execution.GeneratedSequence,
  port : @strategy.LocalInputSlot,
  step : Int32,
  bound : Int32,
  counts : Array[Int32],
) -> Unit raise {
  let owner = @execution.generated_sequence_owner(sequence)
  let (values, _, _) = client_local_execution_limits(max_rows=256)
  for count in counts {
    let rows = @execution.capture_input(
      owner,
      port.source_input,
      Array::makei(count, row => {
        funded_value_cursor(
          "{\"id\":" + (row + 1).to_string() + ",\"amount\":7}",
        )
      }),
      max_rows=256,
      values,
    ).unwrap()
    let read = @execution.prepare_supplied_relation_read(
      owner,
      port.source_input,
      rows,
      () => true,
    ).unwrap()
    check_whole_model_filter_read(sequence, step, read, bound)
  }
}

///|
fn check_whole_model_filter_read(
  sequence : @execution.GeneratedSequence,
  step : Int32,
  read : @execution.SuppliedRelationRead,
  bound : Int32,
) -> Unit raise {
  let filter = @execution.select_generated_sequence_step(sequence, step).unwrap()
  let (values, execution, _) = client_local_execution_limits(max_rows=256)
  let filter_run = @execution.start_bounded_binding_rows(
    @bounded.control(),
    filter,
    @execution.trusted_output_supplied_relation_input(read),
    execution.rows.max_rows,
    values,
    values,
    execution.max_work,
    execution.max_frames,
    execution.rows.operation_entries,
    10000,
  )
  if @execution.supplied_relation_read_row_count(read) > bound {
    assert_true(filter_run is Err(Rows(LogicalRows(InputRowLimit))))
    return
  }
  let active = filter_run.unwrap()
  let mut completed = false
  for _ in 0..<1000 {
    match @execution.advance_bounded_binding_rows(active, 64).unwrap() {
      BoundedBindingRowsContinue(..) => ()
      BoundedBindingRowsComplete(output, ..) => {
        assert_eq(@execution.completed_row_count(output), 1)
        completed = true
        break
      }
      _ => fail("the input at the registered Compute row limit must complete")
    }
  }
  assert_true(completed)
  @execution.cleanup_bounded_binding_rows(active).unwrap() |> ignore
  assert_false(@execution.bounded_binding_rows_cleanup_pending(active))
}

///|
test "recovered Whole Model prefixes use the original 256-row and 32-row admission" {
  for bound in [256, 32] {
    let f = request_serialized_model_fixture(
      single_capture=true,
      serialized=false,
      authored=Some(whole_model_filter_document()),
    )
    let (_, selected, has_query) = reserve_request_model_file_source_inputs(
      f.parent,
      f.input,
      f.request,
      requirement_for=(_, _) => Some(CompleteInput),
    )
    guard !has_query && selected is [@sourceviews.WholeInputRoute(original)] else {
      fail("expected the original checked Whole input")
    }
    let declaration = f.declaration.unwrap()
    let policy = installed_row_input_policy(bound, 4096, 1000, 20, bound)
    let source = prepare_installed_whole_source_capacity(
      f.prepared,
      original,
      declaration,
      f.contracts,
      policy,
      None,
      input_only=true,
    ).unwrap()
    let captured_plan = prepare_request_model_capture_module(
      f.parent,
      f.input,
      f.request,
      f.compiled,
      f.definition,
      f.compilation,
      { queries: [], whole: [source], },
      [4096L],
      [4096L],
      f.contracts,
      true,
      0,
      _ => [],
      components_factory=model_input_fixture_component,
    )
    guard captured_plan.graph.direct_source_decision(0) is Ok(decision) &&
      decision.whole_read_ports(source.original) is Some([initial_port]) else {
      fail("initial Whole Source must have its checked receiving port")
    }
    let layout = request_node_model_layout_declaration(f.graph)
    let plan = prepare_request_node_model_plan_fixture(
      f.parent,
      f.input,
      TestNodeCapturedModule(captured_plan),
      f.request,
      f.compiled,
      f.definition,
      f.occurrence,
      f.graph,
      effect_model_plan_limits,
      Some(layout),
      request_node_model_layout_installation(),
      layout.runtime_artifact_cid,
      layout.layout_artifact_cid,
      None,
      20,
      20,
      20,
    ).unwrap()
    let scope = prepare_request_model_read_scope(f.parent, f.input, plan).unwrap()
    complete_request_model_preparation(f.parent, f.input, plan).unwrap()
    assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
    let initial = begin_request_model_managed_run(f.parent, f.request, scope).unwrap()
    let (read, _, acquisition, _) = begin_installed_managed_whole_source_read(
      initial,
      f.prepared,
      f.request,
      declaration,
    ).unwrap()
    let physical = start_installed_whole_source_read_rows(
      read,
      acquisition,
      "whole-filter-recovery",
      _ => true,
      4096L,
      4096L,
    ).unwrap()
    @row_source_host.begin_row_run_with_page_limits(
      physical,
      @row_source_host.row_input_acquisition_limits(acquisition).page,
      1,
    ).unwrap()
    let body = @utf8.encode("[{\"id\":1,\"amount\":7}]")
    @row_source_host.accept_row_run_page(physical, body).unwrap() |> ignore
    @row_source_host.finish_row_run(physical).unwrap()
    @row_source_host.begin_row_capture(physical).unwrap()
    for _ in 0..<1000 {
      if @row_source_host.advance_row_capture(physical, 64).unwrap().0 {
        break
      }
    }
    let row = @row_source_host.capture_row_run(physical).unwrap()
    let captured = @row_source_host.row_capture_source(row).unwrap()
    let limits = original_keyed_content_workspace().export_limits
    let identity = @query.identify_captured_source_relation(
      captured,
      1,
      limits.values,
      limits.payload_wire,
      limits.logical_wire,
      limits.schema,
      limits.max_batch_bytes,
    ).unwrap()
    let logical = @publication_host.issue_captured_whole_source_input_logical(
      captured_plan.graph,
      captured,
      identity,
      original,
      task=initial_port.consumer,
    ).unwrap()
    let started = "2026-11-04T00:00:00.000Z"
    let completed = "2026-11-04T00:00:01.000Z"
    let evidence = @row_source_host.issue_row_input_source_evidence(
      acquisition,
      row,
      identity,
      logical,
      @publication_host.client_request_authority_scope_cid(f.request),
      @row_source_host.row_input_acquisition_facts(acquisition).source_data_policy_cid,
      completed,
    ).unwrap()
    let binding = "source/whole-filter-recovery"
    let snapshot_wire = capture_client_whole_source_snapshot(
      captured,
      source,
      binding,
      evidence,
      logical,
      started,
      completed,
      _ => true,
    ).unwrap()
    retire_installed_source_read(read).unwrap()
    @publication_host.finish_client_model_read_scope(
      scope,
      f.compiled,
      f.definition,
      f.graph,
      true,
    ).unwrap()
    |> ignore
    retire_installed_managed_run(initial).unwrap()
    assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)

    @publication_host.issue_prepared_client_local_normalization(f.prepared).unwrap()
    |> ignore
    let original_material = @publication_host.issue_original_client_captured_infer_run_materials(
      f.request,
      f.compiled,
      f.definition,
      None,
      (_, _, _, _) => true,
    ).unwrap()
    let wire = @publication_host.client_captured_infer_run_materials_wire(
      original_material,
    )
    let input = [193]
    let owner = begin_request_preparation(
      request_parent_fixture(input),
      input,
      client_local_resource_policy(),
    ).unwrap()
    reserve_request_model_recovery_materials(
      TaskMaterial,
      owner,
      input,
      f.request,
      f.definition,
      1,
      _ => wire,
      4,
    ).unwrap()
    |> ignore
    let (materials, _) = admit_request_model_recovery_materials(
      owner,
      input,
      f.request,
      f.definition,
      wire,
      { text_time: false, veca: false, },
      { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
      request_program_module_manifests(),
      client_installed_model_recovery_materials_limits(),
      graph=false,
    )
    let compiled = @publication_host.client_task_run_materials_compiled_original(
      materials,
    ).unwrap()
    let graph_set = materials.compilation.infers
    let scopes = prepare_request_model_recovery_read_scopes(
      owner,
      input,
      f.request,
      f.definition,
      materials.prepared,
      compiled,
      graph_set,
      effect_model_plan_limits,
      [7L],
      [5L],
      40,
      40,
      40,
    ).unwrap()
    let occurrences = request_model_recovery_direct_occurrences(
      owner,
      input,
      f.request,
      f.definition,
      materials.prepared,
    ).unwrap()
    guard (Ok(
        request_model_recovery_source_routes(
          owner,
          input,
          f.request,
          f.definition,
          materials.prepared,
          occurrences,
          slot => if slot == 0 { Some(snapshot_wire) } else { None },
          requirement_for=(_, _) => Some(CompleteInput),
        ),
      ) catch {
        issue => Err(issue)
      })
      is Ok(([@sourceviews.WholeInputRoute(restored_original)], false)) else {
      fail("recovery changed the original input route")
    }
    let restored_capacity = prepare_installed_whole_source_capacity(
      materials.prepared,
      restored_original,
      declaration,
      f.contracts,
      policy,
      None,
      input_only=true,
    ).unwrap()
    let snapshot = read_client_whole_source_snapshot(
      snapshot_wire,
      restored_capacity,
      binding,
      (_, _, _) => Ok(()),
    ).unwrap()
    let recovered_prefix : Ref[(Int32, @execution.GeneratedSequence)?] = Ref(
      None,
    )
    let recovered = prepare_request_recovered_file_model_managed_run(
      owner,
      input,
      f.request,
      f.definition,
      materials,
      compiled,
      f.contracts,
      scopes,
      0,
      _ => [],
      (index, extent, prefix, _) => {
        recovered_prefix.val = Some((index, prefix))
        model_input_fixture_component(index, extent, prefix, None)
      },
      { occurrences, sources: [Whole(restored_capacity, snapshot)], },
    )
    let (selected_component, prefix) = recovered_prefix.val.unwrap()
    assert_eq(selected_component, 0)
    let saved_plan = recovered.captured_preparation.unwrap()
    let (port, step) = request_whole_model_receiving_port_fixture(
      saved_plan,
      restored_capacity,
      graph_set[0].occurrence,
      prefix,
    )
    let sequence = saved_plan.sequences[port.consumer]
    let requirements = @execution.generated_sequence_requirements(sequence, 100).unwrap()
    let filter = @lower.sequence_requirements_fragment_for_step(
      requirements, step,
    ).unwrap()
    assert_eq(filter.logical.max_input_rows, bound.to_int64())
    let ledger = recovered.ledger.unwrap()
    let restored = snapshot
      .restore(restored_capacity, binding, ledger, () => true)
      .unwrap()
    let (_, pending, _) = open_installed_managed_pending_capture_host(
      recovered,
      materials.prepared,
      f.request,
      keyed=None,
    )
    let decisions = @strategy.captured_dag_graph(pending)
      .bound_source_decisions()
      .unwrap()
    let (acquisition, _) = decisions.direct_entry(0).unwrap()
    install_restored_pending_source_capture(
      recovered, pending, 0, acquisition, restored,
    ).unwrap()
    let receipt = installed_pending_source_receipt_original(recovered, 0).unwrap()
    complete_installed_pending_source_capture(
      recovered,
      pending,
      port.consumer,
      acquisition,
      receipt,
    ).unwrap()
    let original_read = accounted_client_source_original_read(restored).unwrap()
    let supplied = @strategy.captured_supplied_task_input(
      pending,
      port.consumer,
      input_index=port.input,
    ).unwrap()
    assert_true(
      @execution.supplied_relation_read_same_binding(supplied, original_read),
    )
    check_whole_model_filter_read(sequence, step, supplied, bound)
    if bound == 256 {
      let baseline = prepare_client_local_sequences(
          materials.prepared,
          f.contracts,
          f.contracts.original.values_body,
          f.contracts.original.fragment_body,
          f.contracts.original.ordered_body,
        ).unwrap()[port.consumer]
      let previous = @execution.generated_sequence_requirements(baseline, 100).unwrap()
      let filter = @lower.sequence_requirements_fragment_for_step(
        previous, step,
      ).unwrap()
      assert_eq(filter.logical.max_input_rows, 100L)
      check_whole_model_filter_rows(baseline, port, step, 100, [256])
      check_whole_model_filter_rows(sequence, port, step, 256, [256])
    } else {
      check_whole_model_filter_rows(sequence, port, step, 32, [32, 33])
    }
    assert_true(
      retire_installed_whole_source_ports(
        recovered,
        materials.prepared,
        f.request,
      ),
    )
    assert_true(close_accounted_client_source_capture(restored, quantum=4096))
    assert_false(@execution.supplied_relation_read_available(original_read))
    @publication_host.finish_client_model_read_scope(
      scopes[0],
      compiled,
      f.definition,
      graph_set[0],
      true,
    ).unwrap()
    |> ignore
    retire_installed_managed_run(recovered).unwrap()
    assert_eq(@resources.ledger_usage(owner.ledger).live_reservations, 0)
  }
}

///|
test "plain acquired Model original occurrence gate does not widen ordinary purpose or accept another Prepared" {
  let declaration = request_model_module_declaration()
  let (parent, input, prepared) = request_model_input_fixture(
    single_capture=true,
    declaration=Some(declaration),
  )
  let holder = borrow_request_model_plan_input(parent, input).unwrap()
  let (foreign, foreign_input, foreign_prepared) = request_model_input_fixture()
  let foreign_holder = borrow_request_model_plan_input(foreign, foreign_input).unwrap()
  let (occurrence, execution) = request_model_graph_inputs(prepared)
  let (other, _) = request_model_graph_inputs(foreign_prepared)
  assert_false(installed_managed_run_purpose_supported(prepared))
  assert_true(
    installed_managed_owner_shape_supported(
      Pure(prepared),
      CheckedModels([occurrence]),
      NoEffectContent,
    ),
  )
  assert_false(
    installed_managed_owner_shape_supported(
      Pure(prepared),
      CheckedModels([other]),
      NoEffectContent,
    ),
  )
  let before = request_preparation_accounting(parent)
  assert_true(
    (Ok(
      prepare_request_model_graph(
        parent,
        input,
        other,
        execution,
        request_program_module_contracts(),
        manifests=request_program_module_manifests(),
        compilation_limits=@publication_host.client_standard_pure_compilation_limits(),
      ),
    ) catch {
      issue => Err(issue)
    })
    is Err(Preparation(ForeignOriginal)),
  )
  assert_eq(request_preparation_accounting(parent), before)
  assert_true(parent.program_domain_compilation_inputs is None)
  assert_false(@resources.return_preparation_body_borrow(holder).unwrap())
  assert_false(
    @resources.return_preparation_body_borrow(foreign_holder).unwrap(),
  )
  abort_request_preparation_after_cleanup(parent).unwrap()
  abort_request_preparation_after_cleanup(foreign).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
  assert_eq(@resources.ledger_usage(foreign.ledger).live_reservations, 0)
}

///|
test "plain Node Model input lowering is backed on the same Request before module provider factory" {
  let f = request_serialized_model_fixture(
    single_capture=true,
    serialized=false,
  )
  let before = @resources.preparation_capacity_working_extents(
    f.parent.program_capacity.unwrap(),
    f.input,
  ).unwrap()
  let provider = @execution.execution_capacity(7L, 9L).unwrap()
  let containers = request_model_module_container_bytes(
    @strategy.graph_task_count(
      @publication_host.prepared_client_graph(f.prepared),
    ),
    1,
    1,
    input_segments=1,
    suffix_steps=0L,
    model_components=1,
  ).unwrap()
  let required = containers
  let observed = Ref(false)
  prepare_request_model_capture_module(
    f.parent,
    f.input,
    f.request,
    f.compiled,
    f.definition,
    f.compilation,
    model_module_fixture_sources(
      f.parent,
      f.input,
      f.contracts,
      [f.declaration.unwrap()],
      original_row_query_contract_fixture,
      original_row_evidence_contract_fixture,
      Some([Some(provider)]),
      None,
      [],
    ),
    [4096L],
    [2048L],
    f.contracts,
    true,
    0,
    _ => {
      let current = @resources.preparation_capacity_working_extents(
        f.parent.program_capacity.unwrap(),
        f.input,
      ).unwrap()
      observed.val = current.0 >= before.0 + required &&
        current.1 >= before.1 + required
      []
    },
    components_factory=model_input_fixture_component,
  )
  |> ignore
  assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
  abort_request_preparation_after_cleanup(f.parent).unwrap()
  assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)
  assert_true(observed.val)
}

///|
fn check_request_model_task_views(
  original : ClientInstalledManagedCapturePlan,
  occurrence : @publication_host.ClientInferOccurrence,
  prefix : @execution.GeneratedSequence,
  suffix : @execution.GeneratedSequence?,
  nonterminal : Bool,
) -> Unit raise {
  let graph = original.graph
  let (task, _, step) = @publication_host.client_infer_occurrence_coordinates(
    occurrence,
  )
  let owner = @strategy.graph_task_owner(graph, task).unwrap()
  assert_true(
    physical_equal(@execution.generated_sequence_owner(prefix), owner),
  )
  assert_true(
    @publication_host.client_infer_boundary_sequence_matches(
      occurrence,
      prefix,
    ),
  )
  assert_true(suffix is None)
  let result_task = @strategy.graph_result_task(graph, 0).unwrap()
  if nonterminal {
    assert_true(result_task != task)
    let edges = graph
      .data_iter()
      .filter(edge => {
        @strategy.data_edge_producer(edge) == task &&
        @strategy.data_edge_consumer(edge) == result_task
      })
      .collect()
    guard edges is [edge] &&
      @strategy.data_edge_target(edge) == @pipeline.Step(step) &&
      @graph.graph_data_producer_target_matches(graph, edge) else {
      fail("the checked Result Filter must receive the original Model output")
    }
    let sequence = original.sequences[result_task]
    assert_true(
      physical_equal(
        @execution.generated_sequence_owner(sequence),
        @strategy.graph_task_owner(graph, result_task).unwrap(),
      ),
    )
    assert_eq(request_model_filter_step_fixture(sequence), step + 1)
  } else {
    assert_eq(result_task, task)
  }
}

///|
test "plain Model factory receives input views of its actual checked Task" {
  for nonterminal in [false, true] {
    let ticks = Ref(0)
    let f = request_serialized_model_fixture(
      single_capture=true,
      serialized=false,
      nonterminal~,
      current=() => {
        ticks.val += 1
        true
      },
    )
    let provider = @execution.execution_capacity(7L, 9L).unwrap()
    let views = Ref(None)
    let original = prepare_request_model_capture_module(
      f.parent,
      f.input,
      f.request,
      f.compiled,
      f.definition,
      f.compilation,
      model_module_fixture_sources(
        f.parent,
        f.input,
        f.contracts,
        [f.declaration.unwrap()],
        original_row_query_contract_fixture,
        original_row_evidence_contract_fixture,
        Some([Some(provider)]),
        None,
        [],
      ),
      [4096L],
      [2048L],
      f.contracts,
      true,
      0,
      _ => [],
      components_factory=record_model_input_fixture(views),
    )
    let before = @resources.preparation_capacity_working_extents(
      f.parent.program_capacity.unwrap(),
      f.input,
    ).unwrap()
    let calls = ticks.val
    let (prefix, suffix) = views.val.unwrap()
    check_request_model_task_views(
      original, f.occurrence, prefix, suffix, nonterminal,
    )
    assert_eq(ticks.val, calls)
    assert_eq(
      @resources.preparation_capacity_working_extents(
        f.parent.program_capacity.unwrap(),
        f.input,
      ).unwrap(),
      before,
    )
    assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
    abort_request_preparation_after_cleanup(f.parent).unwrap()
    assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)
  }
}

///|
test "plain Model refused input construction keeps the same parent and enters no provider factory" {
  let armed = Ref(false)
  let selected : Ref[ClientRequestPreparation[Array[Int32]]?] = Ref(None)
  let threshold = Ref(0L)
  let observed = Ref(false)
  let f = request_serialized_model_fixture(
    single_capture=true,
    serialized=false,
    current=() => {
      if armed.val &&
        selected.val is Some(owner) &&
        owner.program_domain_quote is Some((r, _)) &&
        r >= threshold.val {
        observed.val = true
        false
      } else {
        true
      }
    },
  )
  selected.val = Some(f.parent)
  let before = @resources.preparation_capacity_working_extents(
    f.parent.program_capacity.unwrap(),
    f.input,
  ).unwrap()
  let controls = request_model_module_container_bytes(
    @strategy.graph_task_count(
      @publication_host.prepared_client_graph(f.prepared),
    ),
    1,
    1,
    input_segments=1,
    suffix_steps=0L,
    model_components=1,
  ).unwrap()
  threshold.val = before.0 + controls
  let factories = Ref(0)
  armed.val = true
  assert_true(
    (Ok(
      prepare_request_model_capture_module(
        f.parent,
        f.input,
        f.request,
        f.compiled,
        f.definition,
        f.compilation,
        model_module_fixture_sources(
          f.parent,
          f.input,
          f.contracts,
          [f.declaration.unwrap()],
          original_row_query_contract_fixture,
          original_row_evidence_contract_fixture,
          Some([Some(@execution.execution_capacity(7L, 9L).unwrap())]),
          None,
          [],
        ),
        [4096L],
        [2048L],
        f.contracts,
        true,
        0,
        _ => {
          factories.val += 1
          []
        },
        components_factory=model_input_fixture_component,
      ),
    ) catch {
      issue => Err(issue)
    })
    is Err(Preparation(Capacity(_))),
  )
  armed.val = false
  assert_true(observed.val)
  assert_eq(factories.val, 0)
  assert_true(f.parent.program_captured is None)
  assert_true(f.parent.phase == ProgramBodyFailed)
  assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
  abort_request_preparation_after_cleanup(f.parent).unwrap()
  assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)
}

///|
// The component is an explicit pure constructor port, not a physical Model
// supplier or egress grant. The actual parent debit and prefix are native.
test "plain Model component factory receives the already backed original input before module configuration" {
  let f = request_serialized_model_fixture(
    single_capture=true,
    serialized=false,
  )
  let calls = Ref(0)
  let captured : Ref[@execution.GeneratedSequence?] = Ref(None)
  let original = prepare_request_model_capture_module(
    f.parent,
    f.input,
    f.request,
    f.compiled,
    f.definition,
    f.compilation,
    model_module_fixture_sources(
      f.parent,
      f.input,
      f.contracts,
      [f.declaration.unwrap()],
      original_row_query_contract_fixture,
      original_row_evidence_contract_fixture,
      Some([Some(@execution.execution_capacity(7L, 9L).unwrap())]),
      None,
      [],
    ),
    [4096L],
    [2048L],
    f.contracts,
    true,
    0,
    _ => [],
    components_factory=(index, capacity, prefix, suffix) => {
      guard index == 0 else {
        abort("expected the first checked Model component")
      }
      calls.val += 1
      captured.val = Some(prefix)
      // No physical execution can be started by this fixture component.
      if suffix is Some(_) {
        abort("expected an isolated Model Task")
      }
      model_input_fixture_component(index, capacity, prefix, suffix)
    },
  )
  assert_eq(calls.val, 1)
  let (task, _, _) = @publication_host.client_infer_occurrence_coordinates(
    f.occurrence,
  )
  assert_true(
    captured.val is Some(prefix) &&
    physical_equal(
      @execution.generated_sequence_owner(prefix),
      @strategy.graph_task_owner(original.graph, task).unwrap(),
    ),
  )
  assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
  abort_request_preparation_after_cleanup(f.parent).unwrap()
  assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)
}

///|
test "two Source singleton Model component keeps its backed original prefix and suffix before configuration" {
  for nonterminal in [false, true] {
    let f = request_serialized_model_fixture(
      two_captures=true,
      serialized=false,
      nonterminal~,
    )
    let before = @resources.preparation_capacity_working_extents(
      f.parent.program_capacity.unwrap(),
      f.input,
    ).unwrap()
    // The checked Model Task has one input view. Any post-Model Filter is
    // owned and funded as its own task in the module's task count.
    assert_true(
      @publication_host.client_infer_occurrence_terminal(f.occurrence),
    )
    let containers = request_model_module_container_bytes(
      @strategy.graph_task_count(
        @publication_host.prepared_client_graph(f.prepared),
      ),
      2,
      1,
      input_segments=1,
      suffix_steps=0L,
      model_components=1,
    ).unwrap()
    let required = containers
    let calls = Ref(0)
    let backed = Ref(false)
    let prefix : Ref[@execution.GeneratedSequence?] = Ref(None)
    let suffix : Ref[@execution.GeneratedSequence?] = Ref(None)
    let original = prepare_request_model_capture_module(
      f.parent,
      f.input,
      f.request,
      f.compiled,
      f.definition,
      f.compilation,
      model_module_fixture_sources(
        f.parent,
        f.input,
        f.contracts,
        [f.declaration.unwrap(), f.declaration.unwrap()],
        original_row_query_contract_fixture,
        original_row_evidence_contract_fixture,
        None,
        None,
        [],
      ),
      [4096L, 4096L],
      [2048L, 2048L],
      f.contracts,
      true,
      0,
      _ => [],
      components_factory=(index, capacity, original_prefix, original_suffix) => {
        guard index == 0 else {
          abort("expected the first checked Model component")
        }
        let current = @resources.preparation_capacity_working_extents(
          f.parent.program_capacity.unwrap(),
          f.input,
        ).unwrap()
        backed.val = current.0 >= before.0 + required &&
          current.1 >= before.1 + required
        calls.val += 1
        prefix.val = Some(original_prefix)
        suffix.val = original_suffix
        model_input_fixture_component(
          index, capacity, original_prefix, original_suffix,
        )
      },
    )
    assert_eq(calls.val, 1)
    assert_true(backed.val)
    assert_eq(original.captures.length(), 2)
    assert_true(physical_equal(f.parent.program_captured.unwrap(), original))
    check_request_model_task_views(
      original, f.occurrence, prefix.val.unwrap(), suffix.val, nonterminal,
    )
    assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
    abort_request_preparation_after_cleanup(f.parent).unwrap()
    assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)
    assert_eq(@resources.ledger_usage(f.parent.ledger).held_bytes, 0L)
  }
}

///|
test "two Source singleton Model component refuses original current loss before its constructor" {
  let current = Ref(true)
  let f = request_serialized_model_fixture(
    two_captures=true,
    serialized=false,
    current=() => current.val,
  )
  let calls = Ref(0)
  current.val = false
  assert_true(
    (Ok(
      prepare_request_model_capture_module(
        f.parent,
        f.input,
        f.request,
        f.compiled,
        f.definition,
        f.compilation,
        model_module_fixture_sources(
          f.parent,
          f.input,
          f.contracts,
          [f.declaration.unwrap(), f.declaration.unwrap()],
          original_row_query_contract_fixture,
          original_row_evidence_contract_fixture,
          None,
          None,
          [],
        ),
        [4096L, 4096L],
        [2048L, 2048L],
        f.contracts,
        true,
        0,
        _ => [],
        components_factory=(index, capacity, _, _) => {
          guard index == 0 else {
            abort("expected the first checked Model component")
          }
          calls.val += 1
          @local.managed_provider_with_inputs(_ => false, _ => Some(capacity), (
            _,
            _,
            _,
            _,
            _,
          ) => Err(@connector.ComputeUnsupported))
        },
      ),
    ) catch {
      issue => Err(issue)
    })
    is Err(Preparation(Capacity(_))),
  )
  assert_eq(calls.val, 0)
  assert_true(f.parent.program_captured is None)
  current.val = true
  assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
  abort_request_preparation_after_cleanup(f.parent).unwrap()
  assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)
  assert_eq(@resources.ledger_usage(f.parent.ledger).held_bytes, 0L)
}

///|
test "same Request acquired Model prefix keeps live provider backing until original Source cleanup" {
  let stopped = Ref(false)
  let f = request_acquired_model_capture_fixture(
    provider=Some(@execution.execution_capacity(7L, 9L).unwrap()),
    provider_stopped=() => stopped.val,
  )
  let original = f.original
  let ledger = original.parent.ledger
  let before = @resources.ledger_usage(ledger)
  // The captured provider still owns its original scratch/cleanup allowance.
  // Prefix borrowing is neither physical retirement nor a released byte grant.
  assert_true(before.reserved_execution_bytes > 0L)
  let prefix = start_installed_managed_acquired_serialization_prefix(
    f.run,
    original.prepared,
    f.prefix,
    f.capture,
  ).unwrap()
  assert_true(physical_equal(prefix.ledger, ledger))
  assert_true(
    @resources.ledger_usage(ledger).reserved_execution_bytes >=
    before.reserved_execution_bytes,
  )
  let mut complete = false
  for _ in 0..<1000 {
    match advance_client_serialization_prefix(prefix, 1).unwrap() {
      @local.Complete(value, ..) => {
        assert_eq(@execution.completed_row_count(value), 1)
        complete = true
        break
      }
      @local.Continue(..) | @local.Waiting(..) | @local.Settling(_, ..) => ()
      _ => fail("retained provider prefix did not complete")
    }
  }
  assert_true(complete)
  assert_true(
    cleanup_installed_managed_serialization_prefix(f.run, f.prefix).unwrap(),
  )
  assert_true(@row_source_host.row_capture_source(f.capture) is Ok(_))
  assert_true(retire_installed_source_read(f.read) is Err(_))
  assert_true(@resources.ledger_usage(ledger).live_reservations > 0)
  assert_false(stopped.val)
  stopped.val = true
  request_acquired_model_capture_close(f)
}

///|
// Actual checked Program, native graph constructors and one Request compiler.
// Synthetic component initial allowances are not an installed Host/provider
// recipe or normal runtime/physical qualification.

///|
fn request_two_model_document() -> String {
  (
    #|{"version":"actql/0.1","id":"request-two-models","stages":[{"id":"input","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false},"text":{"type":"string","nullable":true}},"rows":[{"id":"a","text":"hello"}]},"as":"items"}],"results":{"rows":{"from":"items","fields":["id","text"]}}},{"id":"first","inputs":{"rows":{"result":{"stage":"input","result":"rows"}}},"steps":[{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"assessment"}],"results":{"rows":{"from":"assessment","fields":["id","outcome","value"]}}},{"id":"second","inputs":{"rows":{"result":{"stage":"input","result":"rows"}}},"steps":[{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"assessment"}],"results":{"rows":{"from":"assessment","fields":["id","outcome","value"]}}}],"results":{"first":{"from":{"stage":"first","result":"rows"}},"second":{"from":{"stage":"second","result":"rows"}}}}
  )
}

///|
test "multiple Model graphs retain complete original order on one Request compiler" {
  let document = request_two_model_document()
  let (parent, input, prepared) = request_model_input_fixture(
    authored=Some(document),
  )
  let holder = borrow_request_model_plan_input(parent, input).unwrap()
  let occurrences = @publication_host.prepared_client_composed_infer_occurrences(
    prepared,
  ).unwrap()
  assert_eq(occurrences.length(), 2)
  let contracts = request_program_module_contracts()
  let manifests = request_program_module_manifests()
  let limits = @publication_host.client_standard_pure_compilation_limits()
  let graphs : Array[@publication_host.ClientInferPlanGraph] = []
  for occurrence in occurrences {
    let (_, execution) = request_model_graph_inputs(
      prepared,
      selected=Some(occurrence),
    )
    graphs.push(
      prepare_request_model_graph(
        parent,
        input,
        occurrence,
        execution,
        contracts,
        manifests~,
        compilation_limits=limits,
      ),
    )
  }
  guard parent.program_domain_compilation_inputs
    is Some(RequestModelGraphs(_, _, _, originals)) else {
    fail("complete Request-owned graph vector")
  }
  assert_eq(originals.length(), 2)
  assert_true(physical_equal(originals[0], graphs[0]))
  assert_true(physical_equal(originals[1], graphs[1]))
  let capacity = parent.program_capacity.unwrap()
  let before = @resources.preparation_capacity_working_extents(capacity, input).unwrap()
  assert_true(
    (Ok(
      prepare_request_models_compilation(
        parent,
        input,
        [graphs[1], graphs[0]],
        contracts,
        manifests~,
        compilation_limits=limits,
        model_content_policy_wire=None,
      ),
    ) catch {
      issue => Err(issue)
    })
    is Err(Preparation(ForeignOriginal)),
  )
  assert_eq(
    @resources.preparation_capacity_working_extents(capacity, input).unwrap(),
    before,
  )
  let compiled = prepare_request_models_compilation(
    parent,
    input,
    graphs,
    contracts,
    manifests~,
    compilation_limits=limits,
    model_content_policy_wire=None,
  )
  assert_eq(compiled.infers.length(), 2)
  assert_true(physical_equal(compiled.infers[0], graphs[0]))
  assert_true(physical_equal(compiled.infers[1], graphs[1]))
  assert_true(physical_equal(parent.program_capacity.unwrap(), capacity))
  let compiled_run = @publication_host.issue_client_task_compiled_run(
    prepared,
    compiled,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2027-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = @publication_host.issue_client_compiled_run_definition(
    compiled_run, "two-model-original-module", "same-original", "2026-10-31T00:00:00.000Z",
    "2027-01-01T00:00:00.000Z",
  ).unwrap()
  let request = @publication_host.prepare_source_free_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "two-model-original-module",
  ).unwrap()
  let entries : Array[Int32] = []
  let backed = Ref(true)
  let before_module = @resources.preparation_capacity_working_extents(
    capacity, input,
  ).unwrap()
  let original_module_value = prepare_request_model_source_free_module(
    parent,
    input,
    request,
    compiled_run,
    definition,
    compiled,
    contracts,
    true,
    0,
    _ => [],
    components_factory=(index, extent, prefix, suffix) => {
      let during = @resources.preparation_capacity_working_extents(
        capacity, input,
      ).unwrap()
      backed.val = backed.val &&
        during.0 > before_module.0 &&
        during.1 > before_module.1
      entries.push(index)
      model_input_fixture_component(index, extent, prefix, suffix)
    },
    terminal_content=None,
  )
  assert_eq(entries, [0, 1])
  assert_true(backed.val)
  assert_true(
    parent.program_source_free is Some(original_module) &&
    physical_equal(original_module, original_module_value),
  )
  assert_false(@resources.return_preparation_body_borrow(holder).unwrap())
  abort_request_preparation_after_cleanup(parent).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}

///|
// Actual shared Request/check/compiler/module/Plan/Scope/adoption/retirement.
// The two physical providers remain explicit ports, not ordinary Model IO.

///|
priv struct RequestTwoModelPlanFixture {
  parent : ClientRequestPreparation[Array[Int32]]
  input : Array[Int32]
  prepared : @publication_host.PreparedClientProgram
  holder : @resources.PreparationBodyBorrow[
    @publication_host.PreparedClientProgram,
  ]
  occurrences : Array[@publication_host.ClientInferOccurrence]
  graphs : Array[@publication_host.ClientInferPlanGraph]
  compiled : @publication_host.ClientCompiledRun
  definition : @publication.PublicationContract
  request : @publication_host.ClientRequestIdentity
  selected_module : ClientInstalledManagedSourceFreePreparation
  module_entries : Array[Int32]
}

///|
fn request_two_model_plan_fixture(
  document : String,
  terminal_content : ClientTerminalModelContentPorts?,
  current~ : () -> Bool = () => true,
) -> RequestTwoModelPlanFixture raise {
  let (parent, input, prepared) = request_model_input_fixture(
    authored=Some(document),
    model_copies=2,
    current~,
  )
  let holder = borrow_request_model_plan_input(parent, input).unwrap()
  let occurrences = @publication_host.prepared_client_composed_infer_occurrences(
    prepared,
  ).unwrap()
  let contracts = request_program_module_contracts()
  let manifests = request_program_module_manifests()
  let limits = @publication_host.client_standard_pure_compilation_limits()
  let graphs : Array[@publication_host.ClientInferPlanGraph] = []
  for occurrence in occurrences {
    let (_, execution) = request_model_graph_inputs(
      prepared,
      selected=Some(occurrence),
    )
    graphs.push(
      prepare_request_model_graph(
        parent,
        input,
        occurrence,
        execution,
        contracts,
        manifests~,
        compilation_limits=limits,
      ),
    )
  }
  let compilation = prepare_request_models_compilation(
    parent,
    input,
    graphs,
    contracts,
    manifests~,
    compilation_limits=limits,
    model_content_policy_wire=terminal_content.map(_ =>
      request_graph_policy_wire),
  )
  let compiled = @publication_host.issue_client_task_compiled_run(
    prepared,
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    "2027-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = @publication_host.issue_client_compiled_run_definition(
    compiled, "two-model-aggregate", "original", "2026-11-04T00:00:00.000Z", "2027-01-01T00:00:00.000Z",
  ).unwrap()
  let request = @publication_host.prepare_source_free_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "two-model-aggregate",
  ).unwrap()
  let module_entries : Array[Int32] = []
  let selected_module = prepare_request_model_source_free_module(
    parent,
    input,
    request,
    compiled,
    definition,
    compilation,
    contracts,
    true,
    0,
    _ => [],
    components_factory=(index, extent, prefix, suffix) => {
      module_entries.push(index)
      model_input_fixture_component(index, extent, prefix, suffix)
    },
    terminal_content~,
  )
  {
    parent,
    input,
    prepared,
    holder,
    occurrences,
    graphs,
    compiled,
    definition,
    request,
    selected_module,
    module_entries,
  }
}

///|
test "checked Pure and Effect Model shape uses the original order and the final Content port" {
  let (environment, _) = effect_model_plan_source()
  let head =
    #|{"version":"actql/0.1","id":"installed-model-content-shape","stages":[{"id":"main","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false},"text":{"type":"string","nullable":false}},"rows":[{"id":1,"text":"sample"}]},"as":"items"}
  let effect =
    #|,"effects":{"save":{"update":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"rows"},"id":"row_count","set":{"Name":{"field":"row_count"}}}}}
  let ordinary_effect =
    #|,"effects":{"save":{"update":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"rows"},"id":"id","set":{"Name":{"field":"id"}}}}}
  let end =
    #|}],"results":{"rows":{"from":{"stage":"main","result":"rows"}}}}
  for count in 0..<=3 {
    let model_start =
      #|,{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"literal":"sample"}}},"as":"model
    let mut author = head
    for index in 0..<count {
      author = author + model_start + index.to_string() + "\"}"
    }
    let result_from = if count == 0 {
      "items"
    } else {
      "model" + (count - 1).to_string()
    }
    for content in [false, true] {
      let publication = if content {
        author +
        (
          #|,{"serialize":{"format":"jsonl","fields":["id"],"name":"one.jsonl","preserve_order":true,"bounds":{"max_rows":1,"max_bytes":512}},"as":"attachment"}],"results":{"rows":{"from":"attachment","fields":["name","content","media_type","size_bytes","row_count"]}}
        )
      } else {
        author +
        "],\"results\":{\"rows\":{\"from\":\"" +
        result_from +
        "\",\"fields\":[\"id\"]}}"
      }
      let pure = @publication_host.prepare_effect_free_client_program(
        publication + end,
        Json,
        environment,
        None,
        @publication_host.client_standard_program_preparation_limits(),
      ).unwrap()
      let effect_owner = @publication_host.prepare_client_effect_computation(
        Unsubmitted,
        publication + (if content { effect } else { ordinary_effect }) + end,
        Json,
        environment,
        None,
        [],
        @publication_host.client_standard_effect_computation_limits(),
      ).unwrap()
      for
        owner in (
          [Pure(pure), Effect(effect_owner)] : Array[ClientLocalSequenceOwner]) {
        let occurrences = installed_owner_model_occurrences(owner).unwrap()
        assert_eq(occurrences.length(), count)
        assert_eq(
          installed_managed_owner_shape_supported(
            owner,
            CheckedModels(occurrences),
            NoEffectContent,
          ),
          !content || count > 0,
        )
        let limits = @publication_host.client_standard_pure_compilation_limits()
        let graphs = occurrences.map(occurrence => {
          let (_, execution) = request_model_graph_inputs(
            occurrence.owner,
            selected=Some(occurrence),
          )
          @publication_host.issue_installed_client_composed_infer_plan_graph(
            occurrence,
            execution,
            @publication_host.prepared_client_values_sequence_limits(
              occurrence.owner,
            ),
            limits.max_wire_bytes,
            limits.max_nodes,
            limits.max_depth,
          ).unwrap()
        })
        assert_eq(
          installed_managed_owner_shape_supported(
            owner,
            BuiltModels(graphs),
            NoEffectContent,
          ),
          !content || (count > 0 && owner is Pure(_)),
        )
        if count > 1 {
          let reversed = occurrences.copy()
          reversed.swap(0, count - 1)
          assert_false(
            installed_managed_owner_shape_supported(
              owner,
              CheckedModels(reversed),
              NoEffectContent,
            ),
          )
        }
      }
    }
  }
}

///|
test "Pure and Effect Content borrow the same checked Model relation port" {
  let (environment, _) = effect_model_plan_source()
  let contracts = request_program_module_contracts()
  let (values, fragment, ordered) = installed_sequence_bodies(contracts)
  let prefix =
    #|{"version":"actql/0.1","id":"model-relation-content","stages":[{"id":"seed","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false}},"rows":[{"id":"original"}]},"as":"input"}],"results":{"rows":{"from":"input","fields":["id"]}}},{"id":"main","inputs":{"previous":{"result":{"stage":"seed","result":"rows"}}},"steps":[{"from":"previous","assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"literal":"sample"}}},"as":"inferred"},{"serialize":{"format":"jsonl","fields":["id"],"name":"one.jsonl","bounds":{"max_rows":1,"max_bytes":512},
  let result =
    #|},"as":"attachment"}],"results":{"file":{"from":"attachment","fields":["name","content","media_type","size_bytes","row_count"]}}
  let effect =
    #|,"effects":{"save":{"update":{"target":"connector://crm/account","mapping":"mapping:crm.account.v1","from":{"result":"file"},"id":"row_count","set":{"Name":{"field":"row_count"}}}}}
  let end =
    #|}],"results":{"answer":{"from":{"stage":"main","result":"file"}}}}
  for ordering in ["\"preserve_order\":true", "\"order_by\":[{\"id\":\"asc\"}]"] {
    let body = prefix + ordering + result
    let pure = @publication_host.prepare_effect_free_client_program(
      body + end,
      Json,
      environment,
      None,
      @publication_host.client_standard_program_preparation_limits(),
    ).unwrap()
    let effect = @publication_host.prepare_client_effect_computation(
      Unsubmitted,
      body + effect + end,
      Json,
      environment,
      None,
      [],
      @publication_host.client_standard_effect_computation_limits(),
    ).unwrap()
    let owners : Array[(ClientLocalSequenceOwner, Array[(Int32, Int32)])] = [
      (
        Pure(pure),
        @publication_host.prepared_client_serialization_occurrences(pure),
      ),
      (
        Effect(effect),
        @publication_host.prepared_client_effect_serialization_occurrences(
          effect,
        ),
      ),
    ]
    let mut seen = None
    for (owner, occurrences) in owners {
      assert_eq(occurrences.length(), 1)
      let (task, step) = occurrences[0]
      let graph = installed_managed_owner_graph(owner)
      let barrier = match owner {
        Pure(original) =>
          @publication_host.prepare_client_serialization(
            original,
            task,
            step,
            max_work=10000,
          ).unwrap()
        Effect(original) =>
          @publication_host.prepare_client_effect_serialization(
            original,
            task,
            step,
            max_work=10000,
          ).unwrap()
      }
      assert_eq(step, 2)
      if seen is Some(foreign) {
        assert_true(
          prepare_managed_client_serialization_prefix(
            owner, task, foreign, contracts, values, fragment, ordered,
          )
          is None,
        )
      }
      seen = Some(barrier)
      let (producer_task, producer_step) = @publication_host.client_serialization_relation_producer(
        graph, task, barrier,
      ).unwrap()
      assert_eq(
        Some(producer_task),
        @strategy.graph_stage_operation_task(graph, 1, producer_step),
      )
      assert_eq(producer_step, 1)
      let prefix = match owner {
        Pure(_) =>
          prepare_managed_client_serialization_prefix(
            owner, task, barrier, contracts, values, fragment, ordered,
          )
        Effect(original) =>
          prepare_client_effect_serialization_prefix(
            original, task, step, contracts, values, fragment, ordered,
          )
      }
      let generated = prefix.unwrap()
      assert_true(
        @execution.select_generated_sequence_step(generated, step) is Some(_),
      )
      assert_true(
        @execution.generated_sequence_step_at(generated, 1)
        is Some(@lower.CompletedProducerBoundary(1)),
      )
    }
  }
}

///|
test "first Content operation borrows the checked Result without a Compute prefix" {
  let (environment, _) = effect_model_plan_source()
  let contracts = request_program_module_contracts()
  let (values, fragment, ordered) = installed_sequence_bodies(contracts)
  let preceding =
    #|{"version":"actql/0.1","id":"first-content-operand","stages":[{"id":"seed","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"number","nullable":false},"secret":{"type":"string","nullable":false}},"rows":
  let receiving =
    #|},"as":"input"}],"results":{"rows":{"from":"input","fields":["id"]}}},{"id":"main","inputs":{"previous":{"result":{"stage":"seed","result":"rows"}}},"steps":[{"from":"previous","serialize":{"format":"jsonl","fields":["id"],"name":"one.jsonl","bounds":{"max_rows":1,"max_bytes":512},
  let output =
    #|},"as":"attachment"}],"results":{"file":{"from":"attachment","fields":["name","content","media_type","size_bytes","row_count"]}}}],"results":{"answer":{"from":{"stage":"main","result":"file"}}}}
  for rows in ["[]", "[{\"id\":1,\"secret\":\"outside the Result\"}]"] {
    for
      ordering in [
        "\"preserve_order\":true", "\"order_by\":[{\"field\":\"id\",\"dir\":\"asc\",\"nulls\":\"last\"}]",
      ] {
      let prepared = @publication_host.prepare_effect_free_client_program(
        preceding + rows + receiving + ordering + output,
        Json,
        environment,
        None,
        @publication_host.client_standard_program_preparation_limits(),
      ).unwrap()
      let occurrences = @publication_host.prepared_client_serialization_occurrences(
        prepared,
      )
      assert_eq(occurrences.length(), 1)
      let (task, step) = occurrences[0]
      assert_eq(step, 0)
      let barrier = @publication_host.prepare_client_serialization(
        prepared,
        task,
        step,
        max_work=10000,
      ).unwrap()
      let prefix = prepare_managed_client_serialization_prefix(
        Pure(prepared),
        task,
        barrier,
        contracts,
        values,
        fragment,
        ordered,
      ).unwrap()
      assert_eq(@execution.generated_sequence_step_count(prefix), 1)
      let first = @execution.generated_sequence_step_at(prefix, 0)
      if ordering == "\"preserve_order\":true" {
        assert_true(first is Some(@lower.SerializationBoundary(0)))
        let graph = @publication_host.prepared_client_graph(prepared)
        let edge = @strategy.graph_data_at(graph, 0).unwrap()
        assert_eq(@strategy.data_edge_consumer(edge), task)
        assert_eq(@strategy.data_edge_input(edge), 0)
        let producer = @strategy.data_edge_producer(edge)
        let owner = @strategy.graph_task_owner(graph, producer).unwrap()
        let target = @strategy.data_edge_target(edge)
        let step_id = match target {
          @pipeline.Step(index) =>
            @lower.node_id(
              @lower.node_at(@lower.bound_preparation(owner), index).unwrap(),
            )
          _ => fail("expected the original VALUES producer")
        }
        let limits = @publication_host.prepared_client_values_task_sequence_limits(
          prepared, producer,
        ).unwrap()
        let sequence = @publication_host.prepare_prepared_client_full_sequence(
          prepared, producer, limits,
        ).unwrap()
        let generated = @execution.prepare_generated_sequence(
          contracts.original.value.contracts,
          sequence,
          [],
          [step_id],
          10000,
          10000,
        ).unwrap()
        let (_, execution, _) = client_local_execution_limits(max_rows=1)
        let completed = @execution.execute_generated_sequence(
          generated,
          [],
          execution,
        ).unwrap()
        let original = @execution.completed_output(completed, target).unwrap()
        let live = Ref(true)
        let retire_during_observation = Ref(false)
        let original_view = @execution.restrict_completed_output(original, () => {
          if retire_during_observation.val {
            live.val = false
          }
          live.val
        })
        let receiver = @lower.serialization_owner(barrier)
        let bound = @execution.bind_completed_input(
          receiver, 0, owner, original_view,
        ).unwrap()
        let read = @execution.prepare_producer_read(receiver, bound, 128, 512).unwrap()
        assert_eq(@execution.completed_column_count(original), 2)
        let borrowed = @execution.borrow_serialization_input_read(
          barrier, read, prefix,
        ).unwrap()
        assert_true(physical_equal(borrowed.output(), original_view))
        assert_true(
          @execution.borrow_serialization_input_read(barrier, read, generated)
          is None,
        )
        let encoder = @publication_host.start_client_serialization_encoder(
          barrier,
          max_rows=1,
          max_bytes=512,
          max_value_nodes=128,
          max_value_depth=10,
          max_frames=64,
        ).unwrap()
        let input = @publication_host.bind_client_serialization_input_read(
          barrier,
          borrowed,
          encoder,
          Some(read),
        ).unwrap()
        let count = if rows == "[]" { 0 } else { 1 }
        assert_eq(
          @publication_host.client_serialization_input_rows(input),
          count,
        )
        let measurement = borrowed.measure(execution.rows.input_values).unwrap()
        let mut geometry = None
        for _ in 0..<100 {
          let (result, _) = @execution.advance_completed_serialization_measure(
            measurement, 16,
          )
          if result.unwrap() is Some(value) {
            geometry = Some(value)
            break
          }
        }
        let geometry = geometry.unwrap()
        let (usage, _) = borrowed.geometry_usage(geometry).unwrap()
        assert_eq(usage.text_bytes, count * 2)
        let another_read = @execution.borrow_serialization_input_read(
          barrier, read, prefix,
        ).unwrap()
        assert_true(another_read.geometry_usage(geometry) is None)

        let output = StringBuilder()
        for phase in 0..<=count {
          if phase > 0 {
            @publication_host.start_client_serialization_input_row(
              input,
              phase - 1,
            ).unwrap()
          }
          for _ in 0..<100 {
            match @publication.advance_content_bytes(encoder, 16) {
              ContentBytesContinue(piece, ..) => output.write_string(piece)
              ContentBytesReady(piece, ..) => {
                output.write_string(piece)
                break
              }
              ContentBytesFailed(_, ..) =>
                fail("the original Result could not be encoded")
            }
          }
        }
        assert_eq(
          output.to_string(),
          if count == 0 {
            ""
          } else {
            "{\"id\":1}\n"
          },
        )
        assert_eq(
          @publication.finish_content_bytes(encoder).unwrap().row_count,
          count,
        )
        assert_true(borrowed.completion() is Some(_))
        assert_true(borrowed.available())
        retire_during_observation.val = true
        if count > 0 {
          assert_false(borrowed.available())
        }
        assert_true(borrowed.completion() is None)
        assert_false(borrowed.available())
        assert_true(borrowed.cell(0, 0) is Err(Unavailable))
        assert_true(borrowed.geometry_usage(geometry) is None)
        assert_true(@execution.completed_output_available(original))
        assert_true(
          @execution.borrow_serialization_input_read(barrier, read, prefix)
          is None,
        )
      } else {
        assert_true(first is Some(@lower.RowStep(_)))
      }
    }
  }
}

///|
test "terminal Content follows the original Model selected from the complete Request" {
  let document =
    #|{"version":"actql/0.1","id":"terminal-dependent-model-content","stages":[{"id":"seed","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false}},"rows":[{"id":"a"}]},"as":"items"}],"results":{"rows":{"from":"items","fields":["id"]}}},{"id":"main","inputs":{"items":{"result":{"stage":"seed","result":"rows"}}},"steps":[{"from":"items","assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"literal":"original"}}},"as":"first"},{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"outcome"}}},"as":"second"},{"select":["outcome","value"],"as":"projected"},{"serialize":{"format":"jsonl","fields":["outcome","value"],"name":"one.jsonl","preserve_order":true,"bounds":{"max_rows":1,"max_bytes":512}},"as":"attachment"}],"results":{"answer":{"from":"attachment","fields":["name","content","media_type","size_bytes","row_count"]}}}],"results":{"answer":{"from":{"stage":"main","result":"answer"}}}}
  let ports : ClientTerminalModelContentPorts = {
    physical: {
      cancel: () => true,
      stopped: () => true,
      cleanup: () => Ok(true),
    },
    retain: (_, _) => abort("unexpected Content start in preparation"),
  }
  let f = request_two_model_plan_fixture(document, Some(ports))
  let (index, original, _) = @publication_host.client_compiled_run_terminal_model_content(
    f.compiled,
  ).unwrap()
  assert_eq(index, 1)
  assert_true(physical_equal(original, f.graphs[index]))
  assert_eq(f.module_entries, [0, 1])
  assert_false(
    installed_managed_owner_shape_supported(
      Pure(f.prepared),
      BuiltModels([f.graphs[1], f.graphs[0]]),
      NoEffectContent,
    ),
  )
  assert_true(f.selected_module.model_local_requirements(f.prepared) is Some(_))
  assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
  abort_request_preparation_after_cleanup(f.parent).unwrap()
  assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)
}

///|
test "two Model Request adopts one module and all original scopes with one aggregate demand and child first retirement" {
  let f = request_two_model_plan_fixture(request_two_model_document(), None)
  let {
    parent,
    input,
    prepared,
    holder,
    occurrences,
    graphs,
    compiled,
    definition,
    request,
    selected_module,
    module_entries,
  } = f
  let projected = selected_module.model_local_requirements(prepared).unwrap()
  assert_true(physical_equal(projected.sequences, selected_module.sequences))
  assert_true(
    physical_equal(
      projected.capacity_plan.graph.unwrap(),
      @publication_host.prepared_client_graph(prepared),
    ),
  )
  assert_eq(
    projected.maximum_limits().retained_bytes,
    selected_module.limits.retained_bytes,
  )
  assert_true(projected.finalization_round_limit(prepared) is Some(_))
  let ledger = parent.ledger
  // Use distinct original limits while preserving the previous aggregate.
  let first_limits = { ..effect_model_plan_limits, retained_bytes: 1100L, }
  let second_limits = { ..effect_model_plan_limits, retained_bytes: 900L, }
  let before_plan = @resources.preparation_capacity_working_extents(
    parent.program_capacity.unwrap(),
    input,
  ).unwrap()
  let plan = prepare_request_models_source_free_plan(
    parent,
    input,
    selected_module,
    request,
    compiled,
    definition,
    occurrences,
    graphs,
    [first_limits, second_limits],
    [7L, 9L],
    [5L, 6L],
    40,
    40,
    40,
    bootstrap=Some((31L, 37L)),
    node_quantities=Some([
      { tokens: 64L, cost_units: 20L, duration_ms: 1500L, },
      { tokens: 200L, cost_units: 30L, duration_ms: 250L, },
    ]),
  ).unwrap()
  assert_eq(module_entries, [0, 1])
  // The configured graph keeps the actual predecessor and Model tasks. The
  // reservation covers each task's history for the whole Run.
  let configured = selected_module.configuration.unwrap()
  let graph = configured.graph
  let tasks = @strategy.graph_task_count(graph)
  let edges = @strategy.graph_data_count(graph)
  let history = @strategy.captured_task_completion_history_count(graph)
  assert_eq(history, tasks)
  let drive = local_tasks_drive_capacity(graph, host_drive=true).unwrap()
  let control = local_tasks_control_capacity(graph).unwrap()
  let history_bytes = history.to_int64() * (5L * 16L + 7L * 8L + 4L * 8L)
  assert_eq(
    @execution.execution_capacity_retained_bytes(control),
    @execution.execution_capacity_retained_bytes(drive) + history_bytes,
  )
  assert_eq(
    @execution.execution_capacity_execution_bytes(control),
    @execution.execution_capacity_execution_bytes(drive) + history_bytes,
  )
  assert_eq(configured.capacity_plan.graph_offset, 0)
  assert_true(configured.retained_output)
  assert_eq(@local_driver.local_dispatch_work_slots(), 5)
  // Each checked predecessor has its own ready-input scan. Charge its actual
  // work, the retained offer for every task, and the whole checked edge search.
  let mut scan = 0
  for task in 0..<tasks {
    let visits = @local_driver.local_dispatch_preparation_input_scan_work(
      configured.dispatch,
      task,
    ).unwrap()
    scan = Int32::max(scan, visits)
  }
  assert_true(scan > 0)
  let local_work = 2 * (scan + tasks * 17 + 4 * tasks + tasks * tasks * edges + 2)
  assert_true(selected_module.limits.planning_work >= local_work)
  // One configured module demand, two Model demands, total read partitions,
  // and the independent same-parent bootstrap exactly once.
  let compute = installed_mock_models_compute_limits(
    configured,
    selected_module.limits,
    2L,
  ).unwrap()
  let demand = checked_model_plan_demand(
    compute,
    plan.model_limits,
    plan.models.unwrap().length(),
    plan.content_prefix,
  ).unwrap()
  assert_eq(demand.planning_work, local_work + 34)
  assert_eq(demand.attempts, selected_module.limits.attempts + 8)
  // The exact two-Model selection array/records also coexist with the module
  // and child read partitions. Its constructor is not paid by bootstrap.
  assert_eq(plan.models.unwrap().length(), 2)
  let (selection_retained, selection_execution) = installed_model_selection_layout(
    2,
  ).unwrap()
  assert_eq(
    demand.retained_bytes,
    selected_module.limits.retained_bytes +
    2000L +
    16L +
    31L +
    selection_retained,
  )
  assert_eq(
    demand.execution_bytes,
    selected_module.limits.execution_bytes +
    4000L +
    11L +
    37L +
    selection_execution,
  )
  let after_plan = @resources.preparation_capacity_working_extents(
    parent.program_capacity.unwrap(),
    input,
  ).unwrap()
  assert_true(after_plan.0 > before_plan.0 && after_plan.1 > before_plan.1)
  assert_true(physical_equal(parent.ledger, ledger))
  assert_true(
    prepare_request_model_read_scope(parent, input, plan)
    is Err(ForeignOriginal),
  )
  assert_true(
    prepare_request_models_read_scopes(
      parent,
      input,
      plan,
      quantity_limits=Some({
        tokens: 900L,
        cost_units: 900L,
        duration_ms: 900L,
      }),
    )
    is Err(ForeignOriginal),
  )
  assert_true(@resources.quantity_configuration_matches(ledger, None))
  let scopes = prepare_request_models_read_scopes(
    parent,
    input,
    plan,
    require_planned_quantities=true,
  ).unwrap()
  // The authored contract clips each Provider to 128 tokens, zero cost and
  // 1000 ms before summation. Clipping after summation would give other caps.
  assert_true(
    @resources.quantity_configuration_matches(
      ledger,
      Some({ tokens: 192L, cost_units: 0L, duration_ms: 1250L, }),
    ),
  )
  assert_eq(scopes.length(), 2)
  complete_request_model_preparation(parent, input, plan).unwrap()
  assert_false(@resources.return_preparation_body_borrow(holder).unwrap())
  // Another group order cannot adopt the first Scope as a proxy for all.
  assert_true(
    begin_request_model_managed_run(
      parent,
      request,
      scopes[0],
      scopes=Some([scopes[1], scopes[0]]),
    )
    is Err(ForeignOriginal),
  )
  let run = begin_request_model_managed_run(
    parent,
    request,
    scopes[0],
    scopes=Some(scopes),
  ).unwrap()
  assert_true(physical_equal(run.ledger.unwrap(), ledger))
  let second = @publication_host.prepare_client_model_read(scopes[1], 9L, 6L).unwrap()
  let first = @publication_host.prepare_client_model_read(scopes[0], 7L, 5L).unwrap()
  let first_consumer = @publication_host.claim_client_model_read_preparation(
    first,
    compiled,
    definition,
    graphs[0],
    7L,
    5L,
  ).unwrap()
  let second_consumer = @publication_host.claim_client_model_read_preparation(
    second,
    compiled,
    definition,
    graphs[1],
    9L,
    6L,
  ).unwrap()
  assert_true(
    @publication_host.client_model_read_consumer_model_limits(
      first_consumer,
      compiled,
      definition,
      graphs[0],
    )
    is Ok(Some(limits)) &&
    physical_equal(limits, first_limits),
  )
  assert_true(
    @publication_host.client_model_read_consumer_model_limits(
      second_consumer,
      compiled,
      definition,
      graphs[1],
    )
    is Ok(Some(limits)) &&
    physical_equal(limits, second_limits),
  )
  assert_true(
    @publication_host.client_model_read_consumer_model_limits(
      first_consumer,
      compiled,
      definition,
      graphs[1],
    )
    is Err(@publication_host.ForeignRun),
  )
  @publication_host.settle_client_model_read(first, true).unwrap()
  assert_false(
    @publication_host.finish_client_model_read_scope(
      scopes[0],
      compiled,
      definition,
      graphs[0],
      true,
    ).unwrap(),
  )
  assert_true(
    @publication_host.settle_client_model_read(second, false)
    is Err(@publication_host.Resource(@resources.CleanupPending)),
  )
  @publication_host.settle_client_model_read(second, true).unwrap()
  assert_true(
    @publication_host.finish_client_model_read_scope(
      scopes[1],
      compiled,
      definition,
      graphs[1],
      true,
    ).unwrap(),
  )
  retire_installed_managed_run(run).unwrap()
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  assert_eq(@resources.ledger_usage(ledger).held_bytes, 0L)
}

///|
test "two Model Plan current mutation refuses changed original read partition and preserves its failed construction for abort" {
  let armed = Ref(false)
  let retained = [7L, 9L]
  let f = request_two_model_plan_fixture(request_two_model_document(), None, current=() => {
    if armed.val {
      retained[0] = -1L
    }
    true
  })
  let capacity = f.parent.program_capacity.unwrap()
  let ledger = f.parent.ledger
  armed.val = true
  assert_true(
    prepare_request_models_source_free_plan(
      f.parent,
      f.input,
      f.selected_module,
      f.request,
      f.compiled,
      f.definition,
      f.occurrences,
      f.graphs,
      [effect_model_plan_limits, effect_model_plan_limits],
      retained,
      [5L, 6L],
      40,
      40,
      40,
    )
    is Err(ForeignOriginal),
  )
  assert_true(
    f.parent.phase == ProgramBodyFailed && f.parent.program_model is None,
  )
  assert_true(physical_equal(f.parent.program_capacity.unwrap(), capacity))
  assert_true(@resources.ledger_usage(ledger).live_reservations > 0)
  armed.val = false
  assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
  abort_request_preparation_after_cleanup(f.parent).unwrap()
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
}

///|
fn checked_model_source_facts(
  route : @sourceviews.SourceAcquisitionRoute,
) -> @planning.QuerySourceEvidenceFacts raise {
  let facts = match route {
    @sourceviews.QueryRoute(query) =>
      @planning.query_acquisition_source_evidence_facts(query)
    @sourceviews.WholeInputRoute(input) =>
      @planning.source_acquisition_evidence_facts(input)
  }
  guard facts is Some(value) else {
    fail("expected the checked Source evidence")
  }
  value
}

///|
fn test_model_source_plan_reads(
  prepared : @publication_host.PreparedClientProgram,
  direct : @publication_host.ClientDirectAcquisitionOccurrences,
  routes : Array[@sourceviews.SourceAcquisitionRoute],
) -> Array[@graph.PlannedSourceRead] {
  let graph = @publication_host.prepared_client_graph(prepared)
  let reads = []
  for slot, route in routes {
    let (_, _, task) = @publication_host.client_direct_acquisition_occurrence_at(
      direct, slot,
    ).unwrap()
    let owner = @strategy.graph_task_owner(graph, task).unwrap()
    let limits = client_local_owner_sequence_limits(Pure(prepared))
    let assessment = @planning.assess_checked_source_pushdown(
      route,
      owner,
      None,
      {
        work: installed_local_query_material_limits().max_work,
        bindings: limits.max_bindings,
        name_bytes: limits.max_name_bytes,
        expression: limits.expressions,
      },
    ).unwrap()
    reads.push(
      match route {
        @sourceviews.QueryRoute(original) =>
          @graph.QueryRead(original, assessment, UnspecifiedQueryPlacement)
        @sourceviews.WholeInputRoute(original) =>
          @graph.OriginalRead(original, assessment)
      },
    )
  }
  reads
}

///|
// Same Request and actual two Source/Model compiler graph. Providers below
// are explicit pure component ports; no physical read or normal ABI is claimed.
fn request_captured_models_original_case(
  native : Bool,
  whole~ : Bool = false,
  swapped~ : Bool = false,
  duplicate~ : Bool = false,
  recovered~ : Bool = false,
  read_headroom~ : (Bool, Int64)? = None,
  whole_position~ : Int32? = None,
  residual_position~ : Int32? = None,
) -> Unit raise {
  let base_row_document =
    #|{"version":"actql/0.1","id":"request-two-captured-models","stages":[{"id":"left","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"steps":[{"filter":"id >= 0"},{"select":["id","amount"],"as":"selected"}],"results":{"rows":{"from":"selected","fields":["id","amount"]}}},{"id":"right","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"steps":[{"filter":"id >= 0"},{"select":["id","amount"],"as":"selected"}],"results":{"rows":{"from":"selected","fields":["id","amount"]}}},{"id":"classify","inputs":{"left":{"result":{"stage":"left","result":"rows"}},"right":{"result":{"stage":"right","result":"rows"}}},"steps":[{"from":"left","join":{"with":"right","kind":"inner","on":[{"left":"id","right":"id"}],"select":{"id":"left.id"}}},{"derive":{"text":{"literal":"hello"}}},{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"classified"}],"results":{"rows":{"from":"classified","fields":["id","outcome","value"]}}},{"id":"classify-second","inputs":{"left":{"result":{"stage":"left","result":"rows"}},"right":{"result":{"stage":"right","result":"rows"}}},"steps":[{"from":"left","join":{"with":"right","kind":"inner","on":[{"left":"id","right":"id"}],"select":{"id":"left.id"}}},{"derive":{"text":{"literal":"hello"}}},{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"classified"}],"results":{"rows":{"from":"classified","fields":["id","outcome","value"]}}}],"results":{"first":{"from":{"stage":"classify","result":"rows"}},"second":{"from":{"stage":"classify-second","result":"rows"}}}}
  let row_document = if residual_position is Some(position) {
    let prefix =
      #|{"select":["id","amount"],"as":"selected"}],"results":{"rows":{"from":"selected","fields":["id","amount"]}}}
    let residual =
      #|{"select":["id","amount"],"as":"selected"},{"from":"selected","derive":{"extra":{"literal":1}},"as":"derived"}],"results":{"rows":{"from":"derived","fields":["id","amount"]}}}
    let parts = base_row_document.split(prefix).to_array()
    assert_eq(parts.length(), 3)
    parts[0].to_owned() +
    (if position == 0 { residual } else { prefix }) +
    parts[1].to_owned() +
    (if position == 1 { residual } else { prefix }) +
    parts[2].to_owned()
  } else {
    base_row_document
  }
  let native_document =
    #|{"version":"actql/0.1","id":"request-native-source-two-models","stages":[{"id":"input","inputs":{"remote":{"connector":"crm/main","resource":"r"}},"steps":[{"filter":"id >= 0"},{"select":["id","amount"],"as":"selected"}],"results":{"rows":{"from":"selected","fields":["id","amount"]}}},{"id":"first","inputs":{"rows":{"result":{"stage":"input","result":"rows"}}},"steps":[{"from":"rows","derive":{"text":{"literal":"hello"}}},{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"classified"}],"results":{"rows":{"from":"classified","fields":["id","outcome","value"]}}},{"id":"second","inputs":{"rows":{"result":{"stage":"input","result":"rows"}}},"steps":[{"from":"rows","derive":{"text":{"literal":"hello"}}},{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"classified"}],"results":{"rows":{"from":"classified","fields":["id","outcome","value"]}}}],"results":{"first":{"from":{"stage":"first","result":"rows"}},"second":{"from":{"stage":"second","result":"rows"}}}}
  let whole_document =
    #|{"version":"actql/0.1","id":"request-native-whole-joined-models","stages":[{"id":"input","inputs":{"left":{"connector":"crm/main","resource":"r"},"right":{"connector":"crm/main","resource":"r"}},"steps":[{"from":"left","join":{"with":"right","kind":"inner","on":[{"left":"id","right":"id"}],"select":{"id":"left.id"}},"as":"joined"}],"results":{"rows":{"from":"joined","fields":["id"]}}},{"id":"first","inputs":{"rows":{"result":{"stage":"input","result":"rows"}}},"steps":[{"from":"rows","derive":{"text":{"literal":"hello"}}},{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"classified"}],"results":{"rows":{"from":"classified","fields":["id","outcome","value"]}}},{"id":"second","inputs":{"rows":{"result":{"stage":"input","result":"rows"}}},"steps":[{"from":"rows","derive":{"text":{"literal":"hello"}}},{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"field":"text"}}},"as":"classified"}],"results":{"rows":{"from":"classified","fields":["id","outcome","value"]}}}],"results":{"first":{"from":{"stage":"first","result":"rows"}},"second":{"from":{"stage":"second","result":"rows"}}}}
  let document = if whole {
    whole_document
  } else if native {
    native_document
  } else {
    row_document
  }
  let declaration = request_model_module_declaration()
  let (parent, input, prepared) = request_model_input_fixture(
    authored=Some(document),
    declaration=Some(declaration),
    model_copies=2,
  )
  let holder = borrow_request_model_plan_input(parent, input).unwrap()
  let occurrences = @publication_host.prepared_client_composed_infer_occurrences(
    prepared,
  ).unwrap()
  let contracts = request_program_module_contracts()
  let manifests = request_program_module_manifests()
  let limits = @publication_host.client_standard_pure_compilation_limits()
  let graphs : Array[@publication_host.ClientInferPlanGraph] = []
  for occurrence in occurrences {
    let (_, execution) = request_model_graph_inputs(
      prepared,
      selected=Some(occurrence),
    )
    graphs.push(
      prepare_request_model_graph(
        parent,
        input,
        occurrence,
        execution,
        contracts,
        manifests~,
        compilation_limits=limits,
      ),
    )
  }
  let compilation = prepare_request_models_compilation(
    parent,
    input,
    graphs,
    contracts,
    manifests~,
    compilation_limits=limits,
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
    compiled, "two-model-captured", "original", "2026-11-04T00:00:00.000Z", "2027-01-01T00:00:00.000Z",
  ).unwrap()
  let request = @publication_host.prepare_source_free_client_request_identity(
    prepared,
    "sha256:" + "a".repeat(64),
    "two-model-captured",
  ).unwrap()
  let selected_positions = Ref(0)
  let requirement_for = (subject : @checked.SourceExecutionSubject, _) => {
    selected_positions.val += 1
    Some(
      if whole_position == Some(subject.stage) {
        ModelSourceRequirement::CompleteInput
      } else {
        CheckedRoute
      },
    )
  }
  let (direct, sources, has_query) = if native {
    (request_model_direct_occurrences(parent, input).unwrap(), [], false)
  } else {
    assert_true(
      (Ok(
        reserve_request_model_file_source_inputs(
          parent,
          input.copy(),
          request,
          requirement_for~,
        ),
      ) catch {
        issue => Err(issue)
      })
      is Err(Preparation(ForeignOriginal)),
    )
    reserve_request_model_file_source_inputs(
      parent,
      input,
      request,
      requirement_for~,
    )
  }
  assert_true(
    physical_equal(
      request_model_direct_occurrences(parent, input).unwrap(),
      direct,
    ),
  )
  assert_eq(
    @publication_host.client_direct_acquisition_occurrence_count(direct),
    if native {
      1
    } else {
      2
    },
  )
  for
    position in [
      -1,
      @publication_host.client_direct_acquisition_occurrence_count(direct),
    ] {
    assert_true(
      (Ok(
        select_request_source_input_at(
          prepared,
          direct,
          position,
          CheckedRoute,
          None,
          _ => (),
        ),
      ) catch {
        issue => Err(issue)
      })
      is Err(Preparation(ForeignOriginal)),
    )
  }
  assert_eq(has_query, !native && !whole)
  if !native {
    assert_eq(selected_positions.val, 2)
  }
  if residual_position is Some(position) {
    assert_eq(sources.length(), 2)
    let reads = test_model_source_plan_reads(prepared, direct, sources)
    let physical = @publication_host.plan_client_source_decisions(
        direct,
        reads[:],
        1000000,
      )
      .unwrap()
      .bind()
      .unwrap()
    for index in 0..<2 {
      let (stage, _, task) = @publication_host.client_direct_acquisition_occurrence_at(
        direct, index,
      ).unwrap()
      assert_eq(
        @strategy.graph_stage_target_task(physical, stage, @pipeline.Step(1)),
        Some(task),
      )
      if index == position {
        assert_true(sources[index] is @sourceviews.QueryRoute(_))
        assert_true(physical.is_capture_task(task))
        let residual = @strategy.graph_stage_target_task(
          physical, stage, @pipeline.Step(2),
        ).unwrap()
        assert_true(residual != task)
        assert_false(physical.is_capture_task(residual))
        assert_true(
          physical.data_iter().any(edge => {
            @strategy.data_edge_producer(edge) == task &&
            @strategy.data_edge_consumer(edge) == residual &&
            @graph.graph_data_producer_target_matches(physical, edge)
          }),
        )
      } else {
        assert_true(sources[index] is @sourceviews.WholeInputRoute(_))
        assert_false(physical.is_capture_task(task))
      }
      assert_eq(
        @strategy.graph_stage_target_task(physical, stage, @pipeline.Step(0)),
        None,
      )
    }
    assert_true(
      @publication_host.plan_client_source_decisions(
        direct,
        [reads[1], reads[0]][:],
        1000000,
      ).bind(plan => plan.bind())
      is Err(ForeignSourcePort(_)),
    )
    assert_false(@resources.return_preparation_body_borrow(holder).unwrap())
    abort_request_preparation_after_cleanup(parent).unwrap()
    assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
    return
  }
  if whole_position is Some(position) {
    assert_eq(sources.length(), 2)
    let query_occurrence = 1 - position
    let authored_graph = @publication_host.prepared_client_graph(prepared)
    let authored = @publication_host.select_client_direct_acquisition_occurrences(
      prepared, 1000000,
    ).unwrap()
    let saved_input = [191]
    let saved = begin_request_preparation(
      request_parent_fixture(saved_input),
      saved_input,
      client_local_resource_policy(),
    ).unwrap()
    let _ = reserve_request_model_recovery_materials(
      TaskMaterial,
      saved,
      saved_input,
      request,
      definition,
      1,
      _ => "{}",
      1,
    ).unwrap()
    let original = request_model_recovery_direct_occurrences(
      saved, saved_input, request, definition, prepared,
    ).unwrap()
    let saved_bodies = sources.map(route => {
      @utf8.encode(
        "{\"binding\":\"original\"" +
        @utf8.decode_lossy(
          match route {
            @sourceviews.WholeInputRoute(_) => stored_whole_source_suffix
            @sourceviews.QueryRoute(_) => stored_query_source_suffix
          },
        ),
      )
    })
    assert_true(
      (Ok(
        request_model_recovery_source_routes(
          saved,
          saved_input.copy(),
          request,
          definition,
          prepared,
          original,
          slot => saved_bodies.get(slot),
          requirement_for~,
        ),
      ) catch {
        issue => Err(issue)
      })
      is Err(Preparation(ForeignOriginal)),
    )
    let before = @resources.ledger_usage(saved.ledger)
    let corrupt = saved_bodies.copy()
    corrupt[position] = @utf8.encode("{}")
    assert_true(
      (Ok(
        request_model_recovery_source_routes(
          saved,
          saved_input,
          request,
          definition,
          prepared,
          original,
          slot => corrupt.get(slot),
          requirement_for~,
        ),
      ) catch {
        issue => Err(issue)
      })
      is Err(Preparation(ForeignOriginal)),
    )
    assert_eq(@resources.ledger_usage(saved.ledger), before)
    guard (Ok(
        request_model_recovery_source_routes(
          saved,
          saved_input,
          request,
          definition,
          prepared,
          original,
          slot => saved_bodies.get(slot),
          requirement_for~,
        ),
      ) catch {
        issue => Err(issue)
      })
      is Ok((restored_routes, true)) else {
      fail("expected the original saved kinds in both receiving positions")
    }
    let without_later_body = request_model_recovery_source_routes(
        saved,
        saved_input,
        request,
        definition,
        prepared,
        original,
        slot => if slot == 1 { None } else { saved_bodies.get(slot) },
        requirement_for~,
      ).0
    let foreign = saved_bodies.copy()
    foreign[position] = saved_bodies[query_occurrence]
    let crossed_route : Result[_, ClientRequestProgramPlanIssue] = Ok(
      request_model_recovery_source_routes(
        saved,
        saved_input,
        request,
        definition,
        prepared,
        original,
        slot => foreign.get(slot),
        requirement_for~,
      ),
    ) catch {
      issue => Err(issue)
    }
    assert_true(crossed_route is Err(Preparation(ForeignOriginal)))
    assert_eq(restored_routes.length(), sources.length())
    for index, route in restored_routes {
      assert_eq(route is @sourceviews.WholeInputRoute(_), index == position)
      let restored_facts = checked_model_source_facts(route)
      let original_facts = checked_model_source_facts(sources[index])
      assert_eq(restored_facts.source_ref, original_facts.source_ref)
      assert_eq(
        restored_facts.source_view_contract_cid,
        original_facts.source_view_contract_cid,
      )
      assert_eq(
        restored_facts.source_data_policy_cid,
        original_facts.source_data_policy_cid,
      )
      let pending_facts = checked_model_source_facts(without_later_body[index])
      assert_eq(
        without_later_body[index] is @sourceviews.WholeInputRoute(_),
        index == position,
      )
      assert_eq(
        pending_facts.source_view_contract_cid,
        original_facts.source_view_contract_cid,
      )
      assert_eq(
        @publication_host.client_direct_acquisition_binding_at(original, index),
        @publication_host.client_direct_acquisition_binding_at(direct, index),
      )
      assert_eq(
        @publication_host.client_direct_acquisition_occurrence_at(
          original, index,
        ),
        @publication_host.client_direct_acquisition_occurrence_at(direct, index),
      )
    }
    guard restored_routes[query_occurrence]
      is @sourceviews.QueryRoute(saved_query) else {
      fail("the saved Query keeps its original occurrence")
    }
    let saved_reads = test_model_source_plan_reads(
      prepared, original, restored_routes,
    )
    let saved_physical = @publication_host.plan_client_source_decisions(
        original,
        saved_reads[:],
        1000000,
      )
      .unwrap()
      .bind()
      .unwrap()
    abort_request_preparation_after_cleanup(saved).unwrap()
    assert_eq(@resources.ledger_usage(saved.ledger).live_reservations, 0)
    for index, route in sources {
      assert_eq(route is @sourceviews.WholeInputRoute(_), index == position)
      guard @publication_host.client_direct_acquisition_occurrence_subject(
          direct, index,
        )
        is Some(subject) &&
        @planning.selected_source_evidence_facts(subject.source) is Some(facts) else {
        fail("the retained route must still address the checked occurrence")
      }
      let selected = checked_model_source_facts(route)
      assert_eq(selected.source_ref, facts.source_ref)
      assert_eq(
        selected.source_view_contract_cid,
        facts.source_view_contract_cid,
      )
      guard @publication_host.client_direct_acquisition_occurrence_at(
          direct, index,
        )
        is Some((_, _, task)) else {
        fail("the selected route must retain its original task")
      }
      assert_eq(
        @publication_host.client_direct_acquisition_occurrence_at(
          authored, index,
        ),
        @publication_host.client_direct_acquisition_occurrence_at(direct, index),
      )
      assert_true(authored_graph.is_capture_task(task))
      assert_eq(
        @publication_host.client_direct_acquisition_binding_at(direct, index),
        Some(@publication_host.CaptureTask(task)),
      )
    }
    let reads = test_model_source_plan_reads(prepared, direct, sources)
    let physical = @publication_host.plan_client_source_decisions(
        direct,
        reads[:],
        1000000,
      )
      .unwrap()
      .bind()
      .unwrap()
    for index in 0..<2 {
      guard @publication_host.client_direct_acquisition_occurrence_at(
          direct, index,
        )
        is Some((_, _, task)) else {
        fail("missing original task")
      }
      assert_eq(physical.is_capture_task(task), index != position)
    }
    assert_true(
      @publication_host.plan_client_source_decisions(
        authored,
        [reads[1], reads[0]][:],
        1000000,
      ).bind(plan => plan.bind())
      is Err(ForeignSourcePort(_)),
    )
    assert_true(
      @publication_host.plan_client_source_decisions(direct, reads[:], 0).bind(plan => {
        plan.bind()
      })
      is Err(SourceDecisionWorkLimit),
    )
    let (values, fragment, ordered) = installed_sequence_bodies(contracts)
    guard sources[query_occurrence] is @sourceviews.QueryRoute(query) &&
      sources[position] is @sourceviews.WholeInputRoute(whole) else {
      fail("expected both original read kinds")
    }
    let requirement = prepare_selected_local_query_occurrence_requirement(
      prepared,
      direct,
      query_occurrence,
      query,
      contracts,
      values,
      fragment,
      ordered,
      None,
    ).unwrap()
    let (_, _, query_task) = @publication_host.client_direct_acquisition_occurrence_at(
      direct, query_occurrence,
    ).unwrap()
    let sequence = @planning.query_material_owner(
      @planning.query_requirement_material(requirement),
    )
    assert_true(
      physical_equal(@query.query_sequence_requirement(sequence), query),
    )
    assert_true(
      physical_equal(
        @query.query_sequence_owner(sequence),
        @strategy.graph_task_owner(physical, query_task).unwrap(),
      ),
    )
    assert_true(
      physical_equal(
        installed_bound_task_query(physical, query_task).unwrap(),
        query,
      ),
    )
    assert_true(
      physical_equal(
        installed_bound_task_query(saved_physical, query_task).unwrap(),
        saved_query,
      ),
    )
    assert_eq(physical.capture_count(), 1)
    assert_eq(saved_physical.capture_count(), 1)
    if position == 0 {
      // The only packed Query is at position zero. Task zero consumes Whole.
      assert_eq(query_task, 1)
      assert_eq(@strategy.graph_captured_prefix(physical), 0)
      assert_true(installed_bound_task_query(physical, 0) is None)
      assert_true(installed_bound_task_query(saved_physical, 0) is None)
    }
    let query_capacity = installed_selected_query_capture_capacity(
      requirement,
      1024L,
      2048L,
      QueryAtSource,
    ).unwrap()
    let whole_capacity = prepare_installed_whole_source_capacity(
      prepared,
      whole,
      declaration,
      contracts,
      installed_row_input_policy(4, 4096, 1000, 20, 4),
      None,
      input_only=true,
    ).unwrap()
    let whole_extent = (
      @execution.execution_capacity_retained_bytes(whole_capacity.complete),
      @execution.execution_capacity_execution_bytes(whole_capacity.complete),
    )
    let query_extent = (1024L, 2048L)
    assert_eq(
      installed_source_plan_capacities(
        [query_capacity],
        [whole_capacity],
        Some(direct),
      ).unwrap(),
      if position == 0 {
        [whole_extent, query_extent]
      } else {
        [query_extent, whole_extent]
      },
    )
    let reads = sources[:]
    assert_true(
      request_query_acquisition_constructor_capacity(
        prepared, direct, reads, original_row_query_contract_fixture, original_row_evidence_contract_fixture,
      )
      is Some(_),
    )
    assert_true(
      request_query_finished_capture_capacity(prepared, direct, reads, [
        query_capacity,
      ])
      is Some(_),
    )
    let reversed = [sources[1], sources[0]]
    assert_true(
      request_query_finished_capture_capacity(prepared, direct, reversed[:], [
        query_capacity,
      ])
      is None,
    )
    assert_false(@resources.return_preparation_body_borrow(holder).unwrap())
    abort_request_preparation_after_cleanup(parent).unwrap()
    assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
    return
  }
  let whole_sources = []
  if whole {
    assert_eq(sources.length(), 2)
    assert_eq(
      @strategy.graph_captured_prefix(
        @publication_host.prepared_client_graph(prepared),
      ),
      1,
    )
    for index in 0..<2 {
      guard @publication_host.client_direct_acquisition_occurrence_at(
          direct, index,
        )
        is Some((0, source_index, task)) &&
        task == 0 else {
        fail(
          "each authored source must select a distinct input of the same JOIN task",
        )
      }
      guard select_request_source_input_at(
          prepared,
          direct,
          index,
          CheckedRoute,
          None,
          _ => (),
        )
        is @sourceviews.WholeInputRoute(original) else {
        fail("recovery must select Whole for the original occurrence")
      }
      assert_true(
        @publication_host.client_source_acquisition_matches_program(
          prepared, 0, source_index, original,
        ),
      )
      guard sources[index] is @sourceviews.WholeInputRoute(source) else {
        fail("the Plan must retain the Whole route in its original position")
      }
      assert_true(
        @publication_host.client_source_acquisition_matches_program(
          prepared, 0, source_index, source,
        ),
      )
      whole_sources.push(
        prepare_installed_whole_source_capacity(
          prepared,
          source,
          declaration,
          contracts,
          installed_row_input_policy(4, 4096, 1000, 20, 4),
          None,
        ).unwrap(),
      )
    }
  } else if !native {
    assert_eq(sources.length(), 2)
    for index, route in sources {
      guard route is @sourceviews.QueryRoute(query) &&
        @planning.query_acquisition_source_evidence_facts(query) is Some(actual) &&
        @publication_host.client_direct_acquisition_occurrence_subject(
          direct, index,
        )
        is Some(subject) &&
        @planning.selected_source_evidence_facts(subject.source)
        is Some(expected) else {
        fail("the Plan must retain the Query route in its original position")
      }
      assert_eq(actual.source_ref, expected.source_ref)
      assert_eq(actual.source_contract_cid, expected.source_contract_cid)
    }
  }
  if swapped {
    whole_sources.swap(0, 1)
  }
  if duplicate {
    whole_sources[1] = whole_sources[0]
  }
  let loader = publication_test_loader(publication_test_url())
  let entries : Array[Int32] = []
  let declared_provider = if !native && !whole {
    Some(
      installed_json_source_reader_capacity(source_reader_test_limits(), 1, 3).unwrap(),
    )
  } else {
    None
  }
  let transport = if native {
    [4096L]
  } else if whole {
    [4096L, 4160L]
  } else {
    [4096L, 4096L]
  }
  let transport_execution = if recovered {
    [4096L, 4096L]
  } else if native {
    [2048L]
  } else if whole {
    [2048L, 2112L]
  } else {
    [2048L, 2048L]
  }
  let selected = Ok(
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
        if native || whole {
          []
        } else {
          [declaration, declaration]
        },
        if native {
          capture_parent_contract(loader, "actql-query-acquisition.json")
        } else {
          original_row_query_contract_fixture
        },
        if native {
          capture_parent_contract(loader, "actql-query-process-evidence.json")
        } else {
          original_row_evidence_contract_fixture
        },
        declared_provider.map(provider => [Some(provider), Some(provider)]),
        if native {
          Some(
            registered_query_source_fixture(
              declaration.views[0].source_ref,
              capture_parent_contract(loader, "actql-query-acquisition.json"),
              capture_parent_contract(
                loader, "actql-query-process-evidence.json",
              ),
            ),
          )
        } else {
          None
        },
        whole_sources,
      ),
      transport,
      transport_execution,
      contracts,
      true,
      0,
      _ => [],
      components_factory=(index, extent, prefix, suffix) => {
        entries.push(index)
        model_input_fixture_component(index, extent, prefix, suffix)
      },
    ),
  ) catch {
    issue => Err(issue)
  }
  if swapped || duplicate {
    assert_true(selected is Err(Installed(ForeignOriginal)))
    assert_true(entries.is_empty())
    assert_false(@resources.return_preparation_body_borrow(holder).unwrap())
    abort_request_preparation_after_cleanup(parent).unwrap()
    assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
    return
  }
  let selected = match selected {
    Ok(value) => value
    Err(Installed(ForeignOriginal)) =>
      fail("captured Model module rejected its original Source")
    Err(Installed(Unsupported)) =>
      fail("captured Model module rejected the supported shape")
    Err(Installed(InsufficientCapacity)) =>
      fail("captured Model module could not fund the original shape")
    Err(Installed(MetadataCapacityUnavailable)) =>
      fail("captured Model module could not fund metadata")
    Err(Preparation(issue)) => fail(@debug.to_string(issue))
    Err(_) => fail("captured Model module refused at another boundary")
  }
  if whole {
    assert_eq(@strategy.graph_captured_prefix(selected.graph), 0)
    assert_eq(selected.transport_bytes, transport)
    assert_eq(selected.transport_execution_bytes, transport_execution)
    assert_true(@publication_host.prepared_client_has_checked_sources(prepared))
    let policy = @publication_host.prepared_client_publication_data_policy_cid(
      prepared,
    )
    assert_true(
      policy is Some(_),
      msg="the two checked Sources must contribute the original Result policy",
    )
    assert_eq(
      @publication_host.client_compiled_run_infer_observation_policy(compiled),
      policy,
    )
    let originals = @publication_host.client_compiled_run_publication_policy_bodies(
      compiled, 65536, 8192, 64,
    ).unwrap()
    assert_eq(Some(originals[0].1), policy)
    assert_true(
      @publication_host.with_client_source_free_result_policy(
        compiled,
        "sha256:" + "0".repeat(64),
        "{}",
        4096,
        128,
        16,
      )
      is Err(ForeignOwner),
    )
    for index, original in whole_sources {
      assert_true(physical_equal(selected.whole_sources[index], original))
    }
  }
  if declared_provider is Some(provider) {
    for index in 0..<2 {
      let acquisition = prepared_installed_managed_capture_acquisition(
        selected, index,
      ).unwrap()
      assert_true(
        installed_provider_row_capture_capacity_matches(
          selected.captures[index],
          acquisition,
          provider,
        ),
      )
    }
  }
  assert_eq(entries, [0, 1])
  assert_true(
    selected.direct_occurrences is Some(original) &&
    physical_equal(original, direct),
  )
  assert_true(
    physical_equal(
      request_model_direct_occurrences(parent, input).unwrap(),
      direct,
    ),
  )
  let prior_work = @resources.ledger_usage(parent.ledger).planning_work
  if native {
    @resources.charge_planning(parent.ledger, 7).unwrap()
  }
  let plan = prepare_request_models_capture_plan(
    parent,
    input,
    selected,
    request,
    compiled,
    definition,
    occurrences,
    graphs,
    [effect_model_plan_limits, effect_model_plan_limits],
    [7L, 9L],
    [5L, 6L],
    40,
    40,
    40,
  ).unwrap()
  assert_true(
    plan.captured is Some(original) && physical_equal(original, selected),
  )
  assert_true(plan.source_free is None)
  let compute = installed_mock_models_compute_limits(
    selected.configuration.unwrap(),
    selected.limits,
    2L,
  ).unwrap()
  let demand = checked_model_plan_demand(
    compute,
    plan.model_limits,
    plan.models.unwrap().length(),
    plan.content_prefix,
  ).unwrap()
  assert_eq(demand.attempts, selected.limits.attempts + 8)
  if native {
    let initial = client_local_preparation_initial_limits(
      client_local_resource_policy(),
    ).unwrap()
    // The same finite Local charge path must serve a complete Model group;
    // its whole-Run policy ceiling is not a per-binding work requirement.
    assert_true(demand.planning_work <= initial.planning_work)
  }
  let scopes = prepare_request_models_read_scopes(parent, input, plan).unwrap()
  let capacity = parent.program_capacity.unwrap()
  let (retained, execution) = @resources.preparation_capacity_working_extents(
    capacity, input,
  ).unwrap()
  if read_headroom is Some((retention_axis, bytes)) {
    let usage = @resources.ledger_usage(parent.ledger)
    let limits = @resources.ledger_limits(parent.ledger)
    let blocker = @resources.reserve_capacity(
      parent.ledger,
      if retention_axis {
        limits.retained_bytes -
        usage.held_bytes -
        usage.reserved_retention_bytes -
        bytes
      } else {
        0L
      },
      if retention_axis {
        0L
      } else {
        limits.execution_bytes - usage.reserved_execution_bytes - bytes
      },
    ).unwrap()
    let completed = complete_request_model_preparation(parent, input, plan)
    @resources.settle_capacity(parent.ledger, blocker).unwrap()
    if bytes == 7L {
      if retention_axis {
        assert_true(completed is Err(Capacity(Resource(RetentionLimit))))
      } else {
        assert_true(completed is Err(Capacity(Resource(ExecutionLimit))))
      }
      assert_true(parent.phase == ProgramBodyFailed)
      assert_eq(
        @resources.preparation_capacity_working_extents(capacity, input).unwrap(),
        (retained, execution),
      )
      assert_false(@resources.return_preparation_body_borrow(holder).unwrap())
      for index, scope in scopes {
        @publication_host.finish_client_model_read_scope(
          scope,
          compiled,
          definition,
          graphs[index],
          true,
        ).unwrap()
        |> ignore
      }
      abort_request_preparation_after_cleanup(parent).unwrap()
      assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
      return
    }
    completed.unwrap()
  } else {
    complete_request_model_preparation(parent, input, plan).unwrap()
  }
  let extra = if whole { 8L } else { 0L }
  assert_eq(
    @resources.preparation_capacity_reserved_extents(capacity, input).unwrap(),
    (retained + extra, execution + extra),
  )
  assert_false(@resources.return_preparation_body_borrow(holder).unwrap())
  let run = begin_request_model_managed_run(
    parent,
    request,
    scopes[0],
    scopes=Some(scopes),
  ).unwrap()
  assert_true(physical_equal(run.ledger.unwrap(), parent.ledger))
  let snapshots : Array[ClientWholeSourceSnapshot] = []
  if whole {
    let first_slot = installed_model_source_slot(run, request, prepared, 0).unwrap()
    let second_slot = installed_model_source_slot(run, request, prepared, 1).unwrap()
    assert_eq(first_slot.task, second_slot.task)
    assert_true(first_slot.subject.input != second_slot.subject.input)
    let coordinates = (slot : ClientInstalledPendingSourceSlot) => {
      (slot.subject.stage, slot.subject.input, slot.task)
    }
    assert_true(
      begin_installed_original_source_read(
        run,
        prepared,
        request,
        declaration,
        first_slot.occurrence,
        coordinates=Some(coordinates(second_slot)),
      )
      is Ok(SourceOccurrenceMismatch),
    )
    guard begin_installed_original_source_read(
        run,
        prepared,
        request,
        declaration,
        first_slot.occurrence,
        coordinates=Some(coordinates(first_slot)),
      )
      is Ok(OriginalWholeRead(first, _, _, first_capacity)) else {
      fail("The saved Whole slot must lend its exact original Source Read")
    }
    let (second, _, _, second_capacity) = match
      begin_installed_managed_whole_source_read_at(
        run, prepared, request, declaration, 1,
      ) {
      Ok(value) => value
      Err(Unsupported) =>
        fail("the second checked Whole Source lacks an original Read slot")
      Err(_) =>
        fail("the second checked Whole Source refused at another boundary")
    }
    assert_true(physical_equal(first_capacity, whole_sources[0]))
    assert_true(physical_equal(second_capacity, whole_sources[1]))
    let foreign = @publication_host.prepare_source_free_client_request_identity(
      prepared,
      "sha256:" + "a".repeat(64),
      "two-model-captured",
    ).unwrap()
    assert_true(
      begin_installed_managed_whole_source_read_at(
        run, prepared, foreign, declaration, 1,
      )
      is Err(ForeignOriginal),
    )
    assert_true(
      begin_installed_managed_whole_source_read_at(
        run, prepared, request, declaration, 2,
      )
      is Err(ForeignOriginal),
    )
    assert_true(
      begin_installed_managed_whole_source_read_at(
        run, prepared, request, declaration, 1,
      )
      is Err(AlreadyBound),
    )
    if recovered {
      for index, read in [first, second] {
        let selected = whole_sources[index]
        let acquisition = selected.acquisition
        let physical = match
          start_installed_whole_source_read_rows(
            read,
            acquisition,
            "file-recovery-" + index.to_string(),
            _ => true,
            transport[index],
            transport_execution[index],
          ) {
          Ok(value) => value
          Err(Acquisition(Physical(issue))) => fail(@debug.to_string(issue))
          Err(_) => fail("could not acquire the original Whole Read")
        }
        @row_source_host.begin_row_run_with_page_limits(
          physical,
          @row_source_host.row_input_acquisition_limits(acquisition).page,
          1,
        ).unwrap()
        let body = @utf8.encode("[{\"id\":1,\"amount\":3}]")
        @row_source_host.accept_row_run_page(physical, body).unwrap() |> ignore
        @row_source_host.finish_row_run(physical).unwrap()
        @row_source_host.begin_row_capture(physical).unwrap()
        for _ in 0..<10000 {
          if @row_source_host.advance_row_capture(physical, 32).unwrap().0 {
            break
          }
        }
        let row = @row_source_host.capture_row_run(physical).unwrap()
        let source = @row_source_host.row_capture_source(row).unwrap()
        let limits = original_keyed_content_workspace().export_limits
        let identity = @query.identify_captured_source_relation(
          source,
          4,
          limits.values,
          limits.payload_wire,
          limits.logical_wire,
          limits.schema,
          limits.max_batch_bytes,
        ).unwrap()
        let logical = @publication_host.issue_captured_whole_source_input_logical(
          plan.captured.unwrap().graph,
          source,
          identity,
          selected.original,
          task=0,
        ).unwrap()
        let started = "2026-11-04T00:00:00.000Z"
        let completed = "2026-11-04T00:00:01.000Z"
        let evidence = @row_source_host.issue_row_input_source_evidence(
          acquisition,
          row,
          identity,
          logical,
          @publication_host.client_request_authority_scope_cid(request),
          @row_source_host.row_input_acquisition_facts(acquisition).source_data_policy_cid,
          completed,
        ).unwrap()
        let binding = "whole-file/" + index.to_string()
        let bytes = capture_client_whole_source_snapshot(
          source,
          selected,
          binding,
          evidence,
          logical,
          started,
          completed,
          _ => true,
        ).unwrap()
        snapshots.push(
          read_client_whole_source_snapshot(bytes, selected, binding, (_, _, _) => {
            Ok(())
          }).unwrap(),
        )
      }
    }
    retire_installed_source_read(second).unwrap()
    retire_installed_source_read(first).unwrap()
  }
  for index, scope in scopes {
    @publication_host.finish_client_model_read_scope(
      scope,
      compiled,
      definition,
      graphs[index],
      true,
    ).unwrap()
    |> ignore
  }
  for index, scope in scopes {
    assert_true(
      @publication_host.finish_client_model_read_scope(
        scope,
        compiled,
        definition,
        graphs[index],
        true,
      ).unwrap(),
    )
  }
  retire_installed_managed_run(run).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
  if recovered {
    @publication_host.issue_prepared_client_local_normalization(prepared).unwrap()
    |> ignore
    let codec = client_installed_model_recovery_materials_limits()
    let material = @publication_host.issue_original_client_captured_infer_run_materials(
      request,
      compiled,
      definition,
      None,
      (_, _, _, _) => true,
    ).unwrap()
    let wire = @publication_host.client_captured_infer_run_materials_wire(
      material,
    )
    let input = [193]
    let owner = begin_request_preparation(
      request_parent_fixture(input),
      input,
      client_local_resource_policy(),
    ).unwrap()
    let _ = reserve_request_model_recovery_materials(
      TaskMaterial,
      owner,
      input,
      request,
      definition,
      1,
      _ => wire,
      4,
    ).unwrap()
    let (materials, _) = admit_request_model_recovery_materials(
      owner,
      input,
      request,
      definition,
      wire,
      { text_time: false, veca: false, },
      { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
      manifests,
      codec,
      graph=false,
    )
    let compiled = @publication_host.client_task_run_materials_compiled_original(
      materials,
    ).unwrap()
    let graph_set = materials.compilation.infers
    let scopes = prepare_request_model_recovery_read_scopes(
      owner,
      input,
      request,
      definition,
      materials.prepared,
      compiled,
      graph_set,
      effect_model_plan_limits,
      [7L, 9L],
      [5L, 6L],
      40,
      40,
      40,
    ).unwrap()
    let occurrences = request_model_recovery_direct_occurrences(
      owner,
      input,
      request,
      definition,
      materials.prepared,
    ).unwrap()
    let sources = []
    for index in 0..<snapshots.length() {
      let (stage, source, _) = @publication_host.client_direct_acquisition_occurrence_at(
        occurrences, index,
      ).unwrap()
      guard test_select_installed_source_input(
          materials.prepared,
          request,
          stage,
          source,
        )
        is @sourceviews.WholeInputRoute(original) else {
        fail("saved Source must keep the original Whole input route")
      }
      sources.push(
        prepare_installed_whole_source_capacity(
          materials.prepared,
          original,
          declaration,
          contracts,
          installed_row_input_policy(4, 4096, 1000, 20, 4),
          None,
        ).unwrap(),
      )
    }
    let adopted = prepare_request_recovered_file_model_managed_run(
      owner,
      input,
      request,
      definition,
      materials,
      compiled,
      contracts,
      scopes,
      0,
      _ => [],
      model_input_fixture_component,
      {
        occurrences,
        sources: snapshots.mapi((index, snapshot) => {
          Whole(sources[index], snapshot)
        }),
      },
    ) catch {
      Preparation(issue) => fail("saved File plan: " + @debug.to_string(issue))
      Installed(ForeignOriginal) =>
        fail("saved File module returned ForeignOriginal")
      Installed(InsufficientCapacity) =>
        fail("saved File module returned InsufficientCapacity")
      Installed(_) => fail("saved File module refused the original inputs")
      _ => fail("saved File plan refused in another phase")
    }
    let ledger = adopted.ledger.unwrap()
    assert_true(physical_equal(owner.ledger, ledger))
    let restored = Array::makei(snapshots.length(), index => {
      snapshots[index]
      .restore(sources[index], "whole-file/" + index.to_string(), ledger, () => {
        true
      })
      .unwrap()
    })
    let (_, captured, _) = open_installed_managed_pending_capture_host(
      adopted, materials.prepared, request, keyed=None,
    )
    assert_eq(@strategy.next_captured_task(captured), Some(0))
    let decisions = @strategy.captured_dag_graph(captured).bound_source_decisions().unwrap()
    let (first, _) = decisions.direct_entry(0).unwrap()
    let (second, _) = decisions.direct_entry(1).unwrap()
    assert_true(
      install_restored_pending_source_capture(adopted, captured, 0, second, restored[0])
      is Err(PendingCaptureRead),
    )
    install_restored_pending_source_capture(adopted, captured, 0, first, restored[0]).unwrap()
    assert_true(installed_pending_source_receipt_original(adopted, 1) is None)
    install_restored_pending_source_capture(adopted, captured, 1, second, restored[1]).unwrap()
    for slot, value in restored {
      let receipt = installed_pending_source_receipt_original(adopted, slot).unwrap()
      assert_true(receipt is RestoredInput(selected) && physical_equal(selected, value))
      let (ordinal, _) = decisions.direct_entry(slot).unwrap()
      complete_installed_pending_source_capture(adopted, captured, 0, ordinal, receipt).unwrap()
      assert_true(accounted_client_source_capture_input(value) is Some(_))
    }
    assert_true(
      retire_installed_whole_source_ports(adopted, materials.prepared, request),
    )
    for value in restored {
      assert_true(close_accounted_client_source_capture(value, quantum=4096))
    }
    for index, scope in scopes {
      let returned = @publication_host.finish_client_model_read_scope(
        scope,
        compiled,
        definition,
        graph_set[index],
        true,
      ).unwrap()
      if index == scopes.length() - 1 {
        assert_true(returned)
      }
    }
    retire_installed_managed_run(adopted).unwrap()
    assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  }
  if native {
    assert_eq(
      @resources.ledger_usage(parent.ledger).planning_work,
      prior_work + 7,
    )
  }
}

///|
test "Model Request retains Query and Whole routes at both original positions" {
  for index in 0..<2 {
    request_captured_models_original_case(false, whole_position=Some(index))
  }
}

///|
test "Model Request executes the checked residual output before lending either original position" {
  for position in 0..<2 {
    request_captured_models_original_case(
      false,
      whole_position=Some(1 - position),
      residual_position=Some(position),
    )
  }
}

///|
test "two captured Model Request keeps original Direct inventory and all scopes on its one aggregate Plan" {
  request_captured_models_original_case(false)
}

///|
test "native captured Model Request keeps one original Query and both ordered scopes on its aggregate Plan" {
  request_captured_models_original_case(true)
}

///|
test "native joined Whole inputs bind the two Model scopes on the same Request" {
  request_captured_models_original_case(false, whole=true)
}

///|
test "saved Whole Model inputs reopen on the original File task plan and return their ledger" {
  request_captured_models_original_case(false, whole=true, recovered=true)
}

///|
test "native joined Whole Read slots obey original preparation headroom" {
  // One existing array grows by one reference. The tariff is 8 logical bytes.
  for retention_axis in [true, false] {
    for bytes in [8L, 7L] {
      request_captured_models_original_case(
        false,
        whole=true,
        read_headroom=Some((retention_axis, bytes)),
      )
    }
  }
}

///|
test "native joined Whole inputs refuse swapped original ports before Model factory selection" {
  request_captured_models_original_case(false, whole=true, swapped=true)
}

///|
test "native joined Whole inputs refuse a duplicate original port before Model factory selection" {
  request_captured_models_original_case(false, whole=true, duplicate=true)
}

///|
// Real Request/Model Scope, two accounted captures and original dispatch Plan.
// The provider is an explicit nonexecuting component; no permission or IO ACK.
test "captured reusable inputs retain one owner and fund only missing import copies" {
  let f = request_serialized_model_fixture(two_captures=true, serialized=false)
  let starts = Ref(0)
  let original = prepare_request_model_capture_module(
    f.parent,
    f.input,
    f.request,
    f.compiled,
    f.definition,
    f.compilation,
    model_module_fixture_sources(
      f.parent,
      f.input,
      f.contracts,
      [f.declaration.unwrap(), f.declaration.unwrap()],
      original_row_query_contract_fixture,
      original_row_evidence_contract_fixture,
      None,
      None,
      [],
    ),
    [4096L, 4096L],
    [2048L, 2048L],
    f.contracts,
    false,
    0,
    _ => [],
    components_factory=(index, capacity, prefix, _) => {
      guard index == 0 else {
        abort("expected the first checked Model component")
      }
      @local.managed_provider_with_inputs(
        candidate => model_input_fixture_accepts(prefix, candidate),
        _ => Some(capacity),
        (_, _, _, _, _) => {
          starts.val += 1
          Err(@connector.ComputeUnsupported)
        },
      )
    },
  )
  let plan = prepare_installed_mock_model_capture_plan_binding(
    original,
    f.compiled,
    f.definition,
    f.occurrence,
    f.graph,
    effect_model_plan_limits,
    500L,
    700L,
    20,
    20,
    20,
  ).unwrap()
  let scope = prepare_request_model_read_scope(f.parent, f.input, plan).unwrap()
  complete_request_model_preparation(f.parent, f.input, plan).unwrap()
  assert_true(@resources.preparation_body_borrow_value(f.holder) is Some(_))
  let run = begin_request_model_managed_run(f.parent, f.request, scope).unwrap()
  let reads = Array::makei(2, index => {
    begin_installed_managed_capture_read(run, index).unwrap()
  })
  let ledger = request_capture_ledger_fixture(run, original).unwrap()
  assert_true(physical_equal(ledger, f.parent.ledger))
  let sources = []
  for index in 0..<2 {
    let rows = start_component_query_rows(
      reads[index],
      original.captures[index].acquisition.unwrap(),
      "same-original-two-inputs",
      _ => true,
      4096L,
      2048L,
    ).unwrap()
    @row_source_host.begin_row_run(rows, 2048, 2, 2).unwrap()
    let wire = @utf8.encode("[{\"id\":3,\"amount\":7}]")
    let charged = @row_source_host.charge_row_run_page(rows, wire).unwrap()
    assert_eq(
      @row_source_host.accept_charged_row_run_page(rows, charged, wire).unwrap(),
      1,
    )
    @row_source_host.finish_row_run(rows).unwrap()
    @row_source_host.begin_row_capture(rows).unwrap()
    let mut completed = false
    for _ in 0..<10000 {
      if @row_source_host.advance_row_capture(rows, 256).unwrap().0 {
        completed = true
        break
      }
    }
    assert_true(completed)
    sources.push(
      @row_source_host.row_capture_source(
        @row_source_host.capture_row_run(rows).unwrap(),
      ).unwrap(),
    )
  }
  let task = @strategy.graph_captured_prefix(original.graph)
  let planned = @local_driver.local_dispatch_preparation_managed_task_capacity(
    original.configuration.unwrap().dispatch,
    task,
  ).unwrap()
  let usage = @resources.ledger_usage(ledger)
  let available = @resources.ledger_admission_limits(ledger).execution_bytes -
    usage.reserved_execution_bytes
  assert_true(available >= planned.execution_bytes)
  // Preserve the unchanged full Ledger. A real reservation leaves one byte
  // less than the future-input quote, while these original reads need no copy.
  let other = @resources.reserve_capacity(
    ledger,
    0L,
    available - planned.execution_bytes + 1L,
  ).unwrap()
  let (host, dag, _) = open_installed_managed_capture_host(
    run,
    f.prepared,
    f.request,
    sources,
  )
  assert_true(physical_equal(@strategy.captured_dag_ledger(dag), ledger))
  for index in 0..<2 {
    let read = @strategy.captured_task_input(
      dag,
      task,
      10000,
      10000,
      input_index=index,
    ).unwrap()
    assert_true(@execution.producer_read_has_cell_access(read))
    assert_true(
      physical_equal(
        read,
        @strategy.captured_task_input(
          dag,
          task,
          10000,
          10000,
          input_index=index,
        ).unwrap(),
      ),
    )
  }
  // Host binding preserves the original two-input candidate without running
  // the legacy future-materialization selector before an actual dispatch.
  assert_eq(@strategy.strategy_report_count(dag), 0)
  let installed = @builtin.configured_local_module(
    @builtin.configured_host_modules(host),
  ).unwrap()
  let setup : @local_driver.LocalManagedDispatchConfiguration[Int32] = @local_driver.prepare_local_managed_dispatch_with_outputs(
      installed,
      [
        @local_driver.local_managed_captured_relation_input(),
        @local_driver.local_managed_captured_relation_input(),
      ],
      @execution.process_managed_obligations(
        @strategy.graph_task_owner(original.graph, task).unwrap(),
      ),
      0L,
    )
    .unwrap()
    .unwrap()
  let (_, execution) = @local_driver.local_managed_dispatch_site_capacity(setup).unwrap()
  assert_true(execution < planned.execution_bytes)
  assert_eq(starts.val, 0)
  assert_eq(@resources.ledger_usage(ledger).attempts, usage.attempts)
  @resources.settle_capacity(ledger, other).unwrap()
  // Both actual borrowed bindings reduced startup; they do not exempt it
  // from the SAME Ledger. Leave its exact managed quote one byte short and
  // refuse before the injected provider or another physical attempt starts.
  let before_start = @resources.ledger_usage(ledger)
  let remaining = @resources.ledger_admission_limits(ledger).execution_bytes -
    before_start.reserved_execution_bytes
  assert_true(execution > 0L && execution <= remaining)
  let blocker = @resources.reserve_capacity(
    ledger,
    0L,
    remaining - execution + 1L,
  ).unwrap()
  @strategy.select_captured_managed_registration(
    dag,
    task,
    @local_driver.local_dispatch_registration(installed),
  ).unwrap()
  assert_true(
    @local_driver.start_local_managed_dispatch_node(setup)
    is Err(
      @local_driver.Execution(@strategy.Physical(@resources.ExecutionLimit)),
    ),
  )
  assert_eq(starts.val, 0)
  assert_eq(@resources.ledger_usage(ledger).attempts, before_start.attempts)
  @resources.settle_capacity(ledger, blocker).unwrap()
  assert_eq(@resources.ledger_usage(ledger), before_start)
  ignore(reject_client_local_run(dag))
  for read in reads {
    retire_installed_source_read(read).unwrap()
  }
  assert_true(retire_installed_managed_run(run) is Err(CleanupPending))
  assert_true(
    @publication_host.finish_client_model_read_scope(
      scope,
      f.compiled,
      f.definition,
      f.graph,
      true,
    ).unwrap(),
  )
  @resources.return_preparation_body_borrow(f.holder).unwrap() |> ignore
  retire_installed_managed_run(run).unwrap()
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
}

///|
test "captured unavailable originals receive no missing-copy credit or provider start" {
  let f = request_serialized_model_fixture(two_captures=true, serialized=false)
  let starts = Ref(0)
  let original = prepare_request_model_capture_module(
    f.parent,
    f.input,
    f.request,
    f.compiled,
    f.definition,
    f.compilation,
    model_module_fixture_sources(
      f.parent,
      f.input,
      f.contracts,
      [f.declaration.unwrap(), f.declaration.unwrap()],
      original_row_query_contract_fixture,
      original_row_evidence_contract_fixture,
      None,
      None,
      [],
    ),
    [4096L, 4096L],
    [2048L, 2048L],
    f.contracts,
    false,
    0,
    _ => [],
    components_factory=(index, capacity, prefix, _) => {
      guard index == 0 else {
        abort("expected the first checked Model component")
      }
      @local.managed_provider_with_inputs(
        candidate => model_input_fixture_accepts(prefix, candidate),
        _ => Some(capacity),
        (_, _, _, _, _) => {
          starts.val += 1
          Err(@connector.ComputeUnsupported)
        },
      )
    },
  )
  let plan = prepare_installed_mock_model_capture_plan_binding(
    original,
    f.compiled,
    f.definition,
    f.occurrence,
    f.graph,
    effect_model_plan_limits,
    500L,
    700L,
    20,
    20,
    20,
  ).unwrap()
  let scope = prepare_request_model_read_scope(f.parent, f.input, plan).unwrap()
  complete_request_model_preparation(f.parent, f.input, plan).unwrap()
  assert_true(@resources.preparation_body_borrow_value(f.holder) is Some(_))
  let run = begin_request_model_managed_run(f.parent, f.request, scope).unwrap()
  let reads = Array::makei(2, index => {
    begin_installed_managed_capture_read(run, index).unwrap()
  })
  let ledger = request_capture_ledger_fixture(run, original).unwrap()
  assert_true(physical_equal(ledger, f.parent.ledger))
  let sources = []
  for index in 0..<2 {
    let rows = start_component_query_rows(
      reads[index],
      original.captures[index].acquisition.unwrap(),
      "same-original-two-inputs",
      _ => true,
      4096L,
      2048L,
    ).unwrap()
    @row_source_host.begin_row_run(rows, 2048, 2, 2).unwrap()
    let wire = @utf8.encode("[{\"id\":3,\"amount\":7}]")
    let charged = @row_source_host.charge_row_run_page(rows, wire).unwrap()
    assert_eq(
      @row_source_host.accept_charged_row_run_page(rows, charged, wire).unwrap(),
      1,
    )
    @row_source_host.finish_row_run(rows).unwrap()
    @row_source_host.begin_row_capture(rows).unwrap()
    let mut completed = false
    for _ in 0..<10000 {
      if @row_source_host.advance_row_capture(rows, 256).unwrap().0 {
        completed = true
        break
      }
    }
    assert_true(completed)
    sources.push(
      @row_source_host.row_capture_source(
        @row_source_host.capture_row_run(rows).unwrap(),
      ).unwrap(),
    )
  }
  let task = @strategy.graph_captured_prefix(original.graph)
  let planned = @local_driver.local_dispatch_preparation_managed_task_capacity(
    original.configuration.unwrap().dispatch,
    task,
  ).unwrap()
  retire_installed_source_read(reads[0]).unwrap()
  assert_false(@query.captured_source_available(sources[0]))
  assert_true(
    (Ok(
      open_installed_managed_capture_host(run, f.prepared, f.request, sources),
    ) catch {
      issue => Err(issue)
    })
    is Err(_),
  )
  assert_true(run.source_free_captured is None)
  assert_eq(
    @local_driver.local_dispatch_preparation_managed_task_capacity(
      original.configuration.unwrap().dispatch,
      task,
    ),
    Some(planned),
  )
  assert_eq(starts.val, 0)
  retire_installed_source_read(reads[1]).unwrap()
  assert_true(retire_installed_managed_run(run) is Err(CleanupPending))
  assert_true(
    @publication_host.finish_client_model_read_scope(
      scope,
      f.compiled,
      f.definition,
      f.graph,
      true,
    ).unwrap(),
  )
  @resources.return_preparation_body_borrow(f.holder).unwrap() |> ignore
  retire_installed_managed_run(run).unwrap()
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
}

///|
test "native protocol preflight sizes a long String as one node and retains old refusal fallback" {
  let wire = "\"" + "x".repeat(12000) + "\""
  let geometry = request_model_material_source_geometry(wire).unwrap()
  assert_eq(geometry.0, 12002)
  assert_eq(geometry.1, 1)
  let actual = request_model_material_body_bytes(
    1,
    _ => wire,
    source_geometry=true,
  ).unwrap()
  let legacy = request_model_material_body_bytes(1, _ => wire).unwrap()
  assert_true(actual < legacy / 10L)
  let malformed = String::from_array([(0xd800).unsafe_to_char()])
  for refused in ["", malformed] {
    assert_true(request_model_material_source_geometry(refused) is None)
    assert_eq(
      request_model_material_body_bytes(1, _ => refused, source_geometry=true),
      request_model_material_body_bytes(1, _ => refused),
    )
  }
}

///|
// Assert the original factory input and actual Read on the adopted Request.
test "adopted captured Model keeps its original Read and factory input through retirement" {
  let ticks = Ref(0)
  let f = request_serialized_model_fixture(
    single_capture=true,
    serialized=false,
    current=() => {
      ticks.val += 1
      true
    },
  )
  let provider = @execution.execution_capacity(7L, 9L).unwrap()
  let views = Ref(None)
  let original = prepare_request_model_capture_module(
    f.parent,
    f.input,
    f.request,
    f.compiled,
    f.definition,
    f.compilation,
    model_module_fixture_sources(
      f.parent,
      f.input,
      f.contracts,
      [f.declaration.unwrap()],
      original_row_query_contract_fixture,
      original_row_evidence_contract_fixture,
      Some([Some(provider)]),
      None,
      [],
    ),
    [4096L],
    [2048L],
    f.contracts,
    true,
    0,
    _ => [],
    components_factory=record_model_input_fixture(views),
  )
  let (prefix, _) = views.val.unwrap()
  let (task, _, _) = @publication_host.client_infer_occurrence_coordinates(
    f.occurrence,
  )
  let plan = prepare_installed_mock_model_capture_plan_binding(
    original,
    f.compiled,
    f.definition,
    f.occurrence,
    f.graph,
    effect_model_plan_limits,
    500L,
    700L,
    20,
    20,
    20,
  ).unwrap()
  let scope = prepare_request_model_read_scope(f.parent, f.input, plan).unwrap()
  complete_request_model_preparation(f.parent, f.input, plan).unwrap()
  assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
  let run = begin_request_model_managed_run(f.parent, f.request, scope).unwrap()
  assert_true(physical_equal(run.captured_preparation.unwrap(), original))
  let work = @resources.ledger_usage(f.parent.ledger)
  let quantities = @resources.quantity_usage(f.parent.ledger)
  let calls = ticks.val
  for _ in 0..<2 {
    guard installed_managed_capture_publication_geometry_original(
        run,
        f.prepared,
        f.request,
      )
      is Some((graph, _, _, _)) else {
      fail("expected the same retained Model graph")
    }
    assert_true(
      physical_equal(
        @execution.generated_sequence_owner(prefix),
        @strategy.graph_task_owner(graph, task).unwrap(),
      ),
    )
  }
  assert_eq(ticks.val, calls)
  assert_eq(@resources.ledger_usage(f.parent.ledger), work)
  assert_eq(@resources.quantity_usage(f.parent.ledger), quantities)
  let other = request_serialized_model_fixture(
    single_capture=true,
    serialized=false,
  )
  assert_true(
    begin_installed_original_source_read(
      run,
      other.prepared,
      f.request,
      f.declaration.unwrap(),
      0,
    )
    is Err(ForeignOriginal),
  )
  // Equal-looking DATA cannot change this adopted Run's Request association.
  let copied_request = @publication_host.prepare_source_free_client_request_identity(
    f.prepared,
    "sha256:" + "a".repeat(64),
    "copied-model-prefix-request",
  ).unwrap()
  run.captured_preparation = Some({ ..original, request: copied_request, })
  assert_true(
    begin_installed_original_source_read(
      run,
      f.prepared,
      f.request,
      f.declaration.unwrap(),
      0,
    )
    is Err(ForeignOriginal),
  )
  run.captured_preparation = Some(original)
  let selected = begin_installed_original_source_read(
    run,
    f.prepared,
    f.request,
    f.declaration.unwrap(),
    0,
  ).unwrap()
  guard selected is OriginalQueryRead(read, requirement, _, _) else {
    fail("expected the original Query Read")
  }
  assert_true(physical_equal(requirement, original.captures[0].requirement))
  retire_installed_source_read(read).unwrap()
  assert_false(@resources.return_preparation_body_borrow(other.holder).unwrap())
  abort_request_preparation_after_cleanup(other.parent).unwrap()
  assert_true(
    @publication_host.finish_client_model_read_scope(
      scope,
      f.compiled,
      f.definition,
      f.graph,
      true,
    ).unwrap(),
  )
  retire_installed_managed_run(run).unwrap()
  assert_true(
    begin_installed_original_source_read(
      run,
      f.prepared,
      f.request,
      f.declaration.unwrap(),
      0,
    )
    is Err(ForeignOriginal),
  )
  assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)
}

///|
test "Request wide Query shape quote funds its same admitted Source before module construction" {
  let fields : Array[@row_source_host.RowField] = [
    { name: "id", value_type: "number", nullable: false, },
    { name: "amount", value_type: "number", nullable: false, },
  ]
  for index in 0..<244 {
    fields.push({
      name: "extra_" + index.to_string(),
      value_type: "number",
      nullable: false,
    })
  }
  let declaration = @row_source_host.generate_row_declaration(
    "model/source-fixture",
    "model_fixture",
    "model_fixture/0.1",
    [{ resource: "r", resource_kind: "record", fields, }],
    {
      max_bytes: 1000000,
      max_nodes: 100000,
      max_depth: 100,
      max_views: 1,
      max_fields: 246,
    },
  ).unwrap()
  let f = request_serialized_model_fixture(
    single_capture=true,
    serialized=false,
    source_declaration=Some(declaration),
  )
  let direct = request_model_direct_occurrences(f.parent, f.input).unwrap()
  let (stage, source, task) = @publication_host.client_direct_acquisition_occurrence_at(
    direct, 0,
  ).unwrap()
  assert_eq(task, 0)
  let query_bytes = request_local_original_query_construction_bytes(
    f.prepared,
    stage,
    source,
  ).unwrap()
  assert_true(query_bytes > request_local_query_construction_bytes().unwrap())
  assert_eq(
    request_local_original_query_construction_bytes(f.prepared, -1, source),
    None,
  )
  assert_eq(
    request_local_original_query_construction_bytes(f.prepared, stage, -1),
    None,
  )
  assert_eq(
    request_local_original_query_construction_bytes(f.prepared, 9999, source),
    None,
  )
  let (selected, reads, has_query) = reserve_request_model_file_source_inputs(
    f.parent,
    f.input,
    f.request,
    requirement_for=(_, _) => Some(CheckedRoute),
  )
  assert_true(has_query && physical_equal(direct, selected))
  guard reads is [@sourceviews.QueryRoute(route)] else {
    fail("the original wide Query must select its checked Read")
  }
  let capacity = f.parent.program_capacity.unwrap()
  let before = @resources.preparation_capacity_working_extents(
    capacity,
    f.input,
  ).unwrap()
  let funded = Ref((0L, 0L))
  let captures : Result[Array[ClientInstalledCaptureCapacity], String] = collect_request_native_query_capture_inputs(
    f.parent,
    f.input,
    f.prepared,
    direct,
    reads[:],
    original_row_query_contract_fixture,
    original_row_evidence_contract_fixture,
    protocols => {
      funded.val = @resources.preparation_capacity_working_extents(
        capacity,
        f.input,
      ).unwrap()
      let requirement = prepare_selected_local_query_occurrence_requirement(
        f.prepared,
        direct,
        0,
        route,
        f.contracts,
        f.contracts.original.values_body,
        f.contracts.original.fragment_body,
        f.contracts.original.ordered_body,
        None,
      ).unwrap()
      let source = @row_source_host.prepare_row_source(requirement, declaration).unwrap()
      let acquisition = @row_source_host.prepare_declared_row_acquisition_with_contracts(
        source,
        declaration.connector_registration,
        protocols,
        read_limits=None,
      ).unwrap()
      let captures = [
        installed_provider_row_capture_capacity(
          acquisition,
          Some(@execution.execution_capacity(7L, 9L).unwrap()),
        ).unwrap(),
      ]
      Ok((captures, captures))
    },
    _ => "original Query capture construction failed",
  )
  let captures = captures.unwrap()
  assert_true(funded.val.0 > before.0)
  assert_true(funded.val.1 >= before.1 + query_bytes)
  let (r, e) = request_query_finished_capture_capacity(
    f.prepared,
    direct,
    reads[:],
    captures,
  ).unwrap()
  let returned = @resources.preparation_capacity_working_extents(
    capacity,
    f.input,
  ).unwrap()
  assert_eq(returned, (funded.val.0 - r, funded.val.1 - e))
  let original = prepare_request_model_capture_module(
    f.parent,
    f.input,
    f.request,
    f.compiled,
    f.definition,
    f.compilation,
    { queries: captures, whole: [], },
    [4096L],
    [2048L],
    f.contracts,
    true,
    0,
    _ => [],
    components_factory=model_input_fixture_component,
  )
  assert_true(
    physical_equal(original.captures[0].requirement, captures[0].requirement),
  )
  let query = @query.query_sequence_requirement(
    @planning.query_material_owner(
      @planning.query_requirement_material(original.captures[0].requirement),
    ),
  )
  assert_eq(
    installed_local_query_requirement_limits(query).unwrap().max_fields,
    248,
  )
  assert_eq(
    query_bytes,
    request_local_query_construction_bytes(max_fields=248).unwrap(),
  )
  assert_true(
    physical_equal(
      direct,
      request_model_direct_occurrences(f.parent, f.input).unwrap(),
    ),
  )
  assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
  abort_request_preparation_after_cleanup(f.parent).unwrap()
  assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)
}

///|
test "Effect Graph admits the installed caller material on its same Request before construction" {
  let storage : @execution.PreparationRepresentationUnits = {
    record_headers: 3L,
    reference_slots: 7L,
    scalar_words: 11L,
    owned_utf16_units: 13L,
    owned_wire_bytes: 17L,
  }
  let mut unextended = (0L, 0L)
  for extended in [false, true] {
    let (parent, input, prepared, holder, occurrence, execution) = request_effect_model_graph_inputs()
    let capacity = parent.effect_capacity.unwrap()
    let before = @resources.preparation_capacity_working_extents(
      capacity, input,
    ).unwrap()
    let graph = prepare_request_model_graph(
      parent,
      input,
      occurrence,
      execution,
      request_program_module_contracts(),
      manifests=request_program_module_manifests(),
      compilation_limits=@publication_host.client_standard_pure_compilation_limits(),
      caller_material=if extended { Some(storage) } else { None },
    )
    let after = @resources.preparation_capacity_working_extents(capacity, input).unwrap()
    if extended {
      let bytes = @execution.preparation_representation_cost(storage).unwrap()
      assert_eq(after.0 - before.0, unextended.0 + bytes)
      assert_eq(after.1 - before.1, unextended.1 + bytes)
    } else {
      unextended = (after.0 - before.0, after.1 - before.1)
    }
    assert_true(physical_equal(parent.effect_capacity.unwrap(), capacity))
    assert_true(physical_equal(parent.compiled_effect.unwrap(), prepared))
    assert_true(
      parent.program_domain_compilation_inputs
      is Some(RequestModelGraph(_, _, _, selected)) &&
      physical_equal(selected, graph),
    )
    @resources.return_preparation_body_borrow(holder).unwrap() |> ignore
    abort_request_preparation_after_cleanup(parent).unwrap()
    assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
    assert_eq(@resources.ledger_usage(parent.ledger).held_bytes, 0L)
  }
}

///|
test "invalid caller material cannot construct an Effect Model Graph or replace its original cleanup" {
  let (parent, input, prepared, holder, occurrence, execution) = request_effect_model_graph_inputs()
  let capacity = parent.effect_capacity.unwrap()
  let before = @resources.preparation_capacity_working_extents(capacity, input).unwrap()
  assert_true(
    (Ok(
      prepare_request_model_graph(
        parent,
        input,
        occurrence,
        execution,
        request_program_module_contracts(),
        manifests=request_program_module_manifests(),
        compilation_limits=@publication_host.client_standard_pure_compilation_limits(),
        caller_material=Some({
          record_headers: -1L,
          reference_slots: 0L,
          scalar_words: 0L,
          owned_utf16_units: 0L,
          owned_wire_bytes: 0L,
        }),
      ),
    ) catch {
      issue => Err(issue)
    })
    is Err(Preparation(Policy)),
  )
  assert_true(parent.phase == EffectBodyFailed)
  assert_true(parent.program_domain_compilation_inputs is None)
  assert_true(physical_equal(parent.effect_capacity.unwrap(), capacity))
  assert_true(physical_equal(parent.compiled_effect.unwrap(), prepared))
  assert_eq(
    @resources.preparation_capacity_working_extents(capacity, input).unwrap(),
    before,
  )
  @resources.return_preparation_body_borrow(holder).unwrap() |> ignore
  abort_request_preparation_after_cleanup(parent).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
  assert_eq(@resources.ledger_usage(parent.ledger).held_bytes, 0L)
}

///|
test "static Model Plan consumes only the same original graph and retains its input through refusal" {
  let (parent, input, prepared, holder, occurrence, execution) = request_effect_model_graph_inputs()
  let (
    foreign,
    foreign_input,
    _,
    foreign_holder,
    foreign_occurrence,
    foreign_execution,
  ) = request_effect_model_graph_inputs()
  let graph = prepare_request_model_graph(
    parent,
    input,
    occurrence,
    execution,
    request_program_module_contracts(),
    manifests=request_program_module_manifests(),
    compilation_limits=@publication_host.client_standard_pure_compilation_limits(),
  )
  let foreign_graph = prepare_request_model_graph(
    foreign,
    foreign_input,
    foreign_occurrence,
    foreign_execution,
    request_program_module_contracts(),
    manifests=request_program_module_manifests(),
    compilation_limits=@publication_host.client_standard_pure_compilation_limits(),
  )
  let checks = parent._observed_semantic_check_calls
  let manifests = request_program_module_manifests()
  let options : ClientRequestStaticReadOptions = {
    limits: (65536, 8192, 64),
    max_work: 10000,
    model_content_policy_wire: None,
    infers: [graph],
    debug_entry_installed: false,
    sources: StaticSourcesUnavailable,
  }
  for graphs in [[], [foreign_graph]] {
    for
      presentation in [
        StaticPlan(InspectUnavailable),
        StaticExplanation(InspectUnavailable, None),
      ] {
      assert_true(
        request_prepared_static_view(parent, input, manifests, presentation, {
          ..options,
          infers: graphs,
        })
        is Err(Preparation(Policy)),
      )
      assert_true(parent.phase == EffectPlanReserved)
      assert_true(
        physical_equal(
          @resources.preparation_body_borrow_value(holder).unwrap(),
          prepared,
        ),
      )
    }
  }
  let wire = request_prepared_static_view(
    parent,
    input,
    manifests,
    StaticPlan(InspectUnavailable),
    options,
  ).unwrap()
  assert_true(wire.contains("actql-effectful-static-plan-view/0.1"))
  let explanation = request_prepared_static_view(
    parent,
    input,
    manifests,
    StaticExplanation(InspectUnavailable, None),
    options,
  ).unwrap()
  assert_eq(static_explanation_test_facets(explanation).plan, wire)
  assert_eq(parent._observed_semantic_check_calls, checks)
  assert_true(parent.effect_plan is None)
  assert_false(@resources.return_preparation_body_borrow(holder).unwrap())
  abort_request_preparation_after_cleanup(parent).unwrap()
  assert_false(
    @resources.return_preparation_body_borrow(foreign_holder).unwrap(),
  )
  abort_request_preparation_after_cleanup(foreign).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).held_bytes, 0L)
  assert_eq(@resources.ledger_usage(foreign.ledger).held_bytes, 0L)
}

///|
test "static Model inventory grows the same original Request before exposing Host controls" {
  let (parent, input, prepared, first, _, _) = request_effect_model_graph_inputs()
  let capacity = parent.effect_capacity.unwrap()
  let before = @resources.preparation_capacity_working_extents(capacity, input).unwrap()
  let bytes = request_effect_static_model_controls_bytes(prepared).unwrap()
  let holder = borrow_request_effect_plan_input(
    parent,
    input,
    static_models=true,
  ).unwrap()
  let after = @resources.preparation_capacity_working_extents(capacity, input).unwrap()
  assert_eq(after.0 - before.0, bytes)
  assert_eq(after.1 - before.1, bytes)
  assert_true(parent.phase == EffectPlanReserved)
  assert_true(
    physical_equal(
      @resources.preparation_body_borrow_value(holder).unwrap(),
      prepared,
    ),
  )
  assert_false(@resources.return_preparation_body_borrow(first).unwrap())
  assert_false(@resources.return_preparation_body_borrow(holder).unwrap())
  abort_request_preparation_after_cleanup(parent).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).held_bytes, 0L)
}

///|
test "static Model inventory refusal preserves current loss before Host construction" {
  let current = Ref(true)
  let (parent, input, _, first, _, _) = request_effect_model_graph_inputs(current=() => {
    current.val
  })
  let before = @resources.ledger_usage(parent.ledger)
  current.val = false
  assert_true(
    borrow_request_effect_plan_input(parent, input, static_models=true)
    is Err(Capacity(_)),
  )
  assert_eq(@resources.ledger_usage(parent.ledger), before)
  current.val = true
  assert_false(@resources.return_preparation_body_borrow(first).unwrap())
  abort_request_preparation_after_cleanup(parent).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}

///|
test "static Model inventory keeps the ordinary non-Model Effect path" {
  let (parent, input, prepared) = request_effect_compile_fixture()
  let holder = borrow_request_effect_plan_input(
    parent,
    input,
    static_models=true,
  ).unwrap()
  let wire = static_plan_test_wire(
    parent,
    input,
    request_program_module_manifests(),
    false,
    {
      limits: (65536, 8192, 64),
      max_work: 10000,
      model_content_policy_wire: None,
      infers: [],
      debug_entry_installed: false,
      sources: StaticSourcesUnavailable,
    },
  )
  assert_true(wire.contains("actql-effectful-static-plan-view/0.1"))
  assert_true(
    physical_equal(
      @resources.preparation_body_borrow_value(holder).unwrap(),
      prepared,
    ),
  )
  assert_true(parent.effect_plan is None)
  assert_false(@resources.return_preparation_body_borrow(holder).unwrap())
  abort_request_preparation_after_cleanup(parent).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}

///|
test "Request Model preparation uses the checked Content producer across declaration order" {
  let model = fn(name) {
    (
      #|{"id":"$model","inputs":{},"steps":[{"values":{"schema":{"id":{"type":"string","nullable":false}},"rows":[{"id":"a"}]},"as":"items"},{"assert_rows":{"unique_by":["id"]}},{"infer":{"contract":"model-task:risk-score.v1","key":"id","input":{"text":{"literal":"$model"}}},"as":"classified"}],"results":{"rows":{"from":"classified","fields":["outcome","value"]}}}
    ).replace_all(old="$model", new=name)
  }
  let download =
    #|{"id":"download","inputs":{"original":{"result":{"stage":"producer","result":"rows"}}},"steps":[{"from":"original","select":["outcome","value"],"as":"projected"},{"serialize":{"format":"jsonl","fields":["outcome","value"],"name":"one.jsonl","order_by":[{"field":"outcome","dir":"asc","nulls":"last"}],"bounds":{"max_rows":1,"max_bytes":512}},"as":"attachment"}],"results":{"answer":{"from":"attachment","fields":["name","content","media_type","size_bytes","row_count"]}}}
  for order in [["producer", "audit"], ["audit", "producer"]] {
    let stages = [model(order[0]), model(order[1]), download].join(",")
    let document = (
      #|{"version":"actql/0.1","id":"original-content-producer","stages":[$stages],"results":{"answer":{"from":{"stage":"download","result":"answer"}},"note":{"from":{"stage":"audit","result":"rows"}}}}
    ).replace(old="$stages", new=stages)
    let (parent, input, prepared) = request_model_input_fixture(
      authored=Some(document),
      model_copies=2,
    )
    let holder = borrow_request_model_plan_input(parent, input).unwrap()
    let models = @publication_host.prepared_client_composed_infer_occurrences(
      prepared,
    ).unwrap()
    let contracts = request_program_module_contracts()
    let manifests = request_program_module_manifests()
    let limits = @publication_host.client_standard_pure_compilation_limits()
    let graphs = []
    for model in models {
      let (_, execution) = request_model_graph_inputs(
        prepared,
        selected=Some(model),
      )
      graphs.push(
        prepare_request_model_graph(
          parent,
          input,
          model,
          execution,
          contracts,
          manifests~,
          compilation_limits=limits,
        ),
      )
    }
    let compilation = prepare_request_models_compilation(
      parent,
      input,
      graphs,
      contracts,
      manifests~,
      compilation_limits=limits,
      model_content_policy_wire=Some(request_graph_policy_wire),
    )
    let compiled = @publication_host.issue_client_task_compiled_run(
      prepared,
      compilation,
      "sha256:" + "a".repeat(64),
      "sha256:" + "b".repeat(64),
      "2027-01-01T00:00:00.000Z",
    ).unwrap()
    let content = @publication_host.client_compiled_run_terminal_model_content(
      compiled,
    )
    let (slot, original, serialization) = content.unwrap()
    let checked = @publication_host.prepared_client_graph(prepared)
    let serializer_task = @strategy.graph_task_interval(
      checked,
      serialization.task,
    ).unwrap()
    let model_task = @strategy.graph_task_interval(checked, original.task).unwrap()
    assert_true(serializer_task.execution is ContentTask)
    assert_true(model_task.execution is ModelTask)
    assert_true(serializer_task.unit != model_task.unit)
    assert_eq(serializer_task.first, serialization.step)
    assert_true(
      @publication_host.measure_prepared_client_task_pipeline_input(
        prepared,
        serialization.task,
        @publication_host.prepared_client_values_task_sequence_limits(
          prepared,
          serialization.task,
        ).unwrap(),
        100000,
        10000,
        100,
      )
      is Err(Encoding),
    )
    guard measure_recovered_model_layout(prepared, graphs, content)
      is Some(capacity) else {
      fail(
        "the original Model and standalone Content each need a recovery quote",
      )
    }
    assert_true(@execution.execution_capacity_retained_bytes(capacity) > 0L)
    assert_true(@execution.execution_capacity_execution_bytes(capacity) > 0L)
    assert_true(measure_recovered_model_layout(prepared, [], content) is None)
    assert_eq(slot, if order[0] == "producer" { 0 } else { 1 })
    assert_true(physical_equal(original, graphs[slot]))
    assert_false(
      installed_managed_owner_shape_supported(
        Pure(prepared),
        BuiltModels([graphs[1], graphs[0]]),
        NoEffectContent,
      ),
    )
    assert_false(
      installed_managed_owner_shape_supported(
        Pure(prepared),
        CheckedModels([models[slot]]),
        NoEffectContent,
      ),
    )
    @resources.return_preparation_body_borrow(holder).unwrap() |> ignore
    abort_request_preparation_after_cleanup(parent).unwrap()
    assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
  }
}

///|
// Build the same admitted Source capacities that the installed caller passes
// to Model module preparation. Model preparation no longer opens a Source.
fn[I] model_module_fixture_sources(
  owner : ClientRequestPreparation[I],
  input : I,
  contracts : ClientInstalledSequenceContracts,
  declarations : Array[@row_source_host.RowDeclaration],
  query_body : String,
  evidence_body : String,
  providers : Array[@execution.ExecutionCapacity?]?,
  registration : ClientRegisteredQuerySource?,
  whole : Array[ClientInstalledWholeSourceCapacity],
) -> ClientInstalledCapturePlanSources {
  if providers is Some(capacities) &&
    (
      capacities.length() != declarations.length() ||
      capacities.any(capacity => capacity is None)
    ) {
    return { queries: [], whole, }
  }
  let prepared = owner.compiled_program.unwrap()
  let direct = request_model_direct_occurrences_owned(owner, input).unwrap()
  let query_at = index => {
    let (stage, slot, _) = @publication_host.client_direct_acquisition_occurrence_at(
      direct, index,
    ).unwrap()
    prepare_local_query_requirement(
      prepared,
      stage,
      slot,
      contracts,
      contracts.original.values_body,
      contracts.original.fragment_body,
      contracts.original.ordered_body,
      registered_rows=registration.map(source => source.rows),
    ).unwrap()
  }
  if registration is Some(source) {
    let capture = installed_registered_query_capture_capacity(
      query_at(0),
      source,
    ).unwrap()
    return { queries: [capture], whole, }
  }
  if declarations.is_empty() {
    return { queries: [], whole, }
  }
  let protocols = @row_source_host.admit_row_acquisition_contracts(
    query_body, evidence_body,
  ).unwrap()
  let queries = declarations.mapi((index, declaration) => {
    let source = @row_source_host.prepare_row_source(
      query_at(index),
      declaration,
    ).unwrap()
    let acquisition = @row_source_host.prepare_declared_row_acquisition_with_contracts(
      source,
      declaration.connector_registration,
      protocols,
      read_limits=None,
    ).unwrap()
    match providers {
      Some(originals) =>
        installed_provider_row_capture_capacity(acquisition, originals[index]).unwrap()
      None => installed_row_capture_capacity(acquisition).unwrap()
    }
  })
  { queries, whole, }
}
