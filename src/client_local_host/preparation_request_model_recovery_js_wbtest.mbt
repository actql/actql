///|
// Actual checked Effect/nominal Request/Definition. Resource admission is the
// existing explicit ordinary Node fixture, not an installed Host or IO grant.
fn model_recovery_effect_originals(
  run_id~ : String = "capture-recovery",
) -> (
  @publication_host.PreparedClientEffectComputation,
  @publication_host.ClientRequestIdentity,
  @publication.PublicationContract,
) {
  let (prepared, request, _) = effect_operation_plan_inputs()
  let compiled = @publication_host.issue_prepared_client_effect_compilation(
    prepared,
    request_program_module_manifests(),
    @publication_host.client_standard_values_sequence_limits(),
    1000,
    10000,
    1000000,
    100000,
    100,
    source_free_policy=None,
  ).unwrap()
  let allowed = @publication_host.issue_client_effect_allowed_run(
    compiled,
    "sha256:" + "c".repeat(64),
    "sha256:" + "d".repeat(64),
    "2027-01-01T00:00:00.000Z",
  ).unwrap()
  let definition = @publication_host.issue_client_effect_run_definition(
    allowed, "scope", run_id, "2026-10-25T00:00:00.000Z", "2027-01-01T00:00:00.000Z",
  ).unwrap()
  (prepared, request, definition)
}

///|
test "cold authoring uses the same recovery Request capacity original and retirement" {
  let f = request_serialized_model_fixture(serialized=false)
  let input = [189]
  let current = Ref(true)
  let owner = begin_request_preparation(
    request_parent_fixture(input, current=() => current.val),
    input,
    client_local_resource_policy(),
  ).unwrap()
  let _ = reserve_request_model_recovery_materials(
    TaskMaterial,
    owner,
    input,
    f.request,
    f.definition,
    1,
    _ => "{}",
    1,
  ).unwrap()
  let capacity = owner.capacity
  let before = @resources.ledger_usage(owner.ledger)
  let compiler = @publication_host.client_standard_effect_computation_limits().program
  let original = prepare_request_model_recovery_authoring_context(
    owner,
    input,
    f.request,
    f.definition,
    f.prepared,
    f.compiled,
    compiler,
  )
  assert_true(owner.phase == ModelRecovery)
  assert_true(physical_equal(owner.capacity, capacity))
  assert_true(owner.program_capacity is None && owner.compiled_program is None)
  assert_true(
    physical_equal(
      original,
      prepare_request_model_recovery_authoring_context(
        owner,
        input,
        f.request,
        f.definition,
        f.prepared,
        f.compiled,
        compiler,
      ),
    ),
  )
  let evidence = @publication_host.prepared_client_authoring_context_evidence(
    f.prepared,
    original,
    1000000,
    100000,
    64,
  ).unwrap()
  assert_true(
    @publication.run_evidence_value_json(evidence).contains(
      "\"annotations\":[]",
    ),
  )
  assert_true(
    (Ok(
      prepare_request_model_recovery_authoring_context(
        owner,
        [189],
        f.request,
        f.definition,
        f.prepared,
        f.compiled,
        compiler,
      ),
    ) catch {
      issue => Err(issue)
    })
    is Err(Preparation(ForeignOriginal)),
  )
  let after = @resources.ledger_usage(owner.ledger)
  assert_true(after.reserved_retention_bytes > before.reserved_retention_bytes)
  assert_eq(after.live_reservations, before.live_reservations)
  current.val = false
  assert_true(
    (Ok(
      prepare_request_model_recovery_authoring_context(
        owner,
        input,
        f.request,
        f.definition,
        f.prepared,
        f.compiled,
        compiler,
      ),
    ) catch {
      issue => Err(issue)
    })
    is Err(Preparation(Capacity(_))),
  )
  current.val = true
  abort_request_preparation_after_cleanup(owner).unwrap()
  assert_true(owner.program_authoring is None)
  assert_eq(@resources.ledger_usage(owner.ledger).live_reservations, 0)
  assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
  abort_request_preparation_after_cleanup(f.parent).unwrap()
}

///|
test "saved Model constructors share original restoration reservation without a new compiler or Run" {
  let (_, request, definition) = model_recovery_effect_originals()
  let input = [181]
  let owner = begin_request_preparation(
    request_parent_fixture(input),
    input,
    client_local_resource_policy(),
  ).unwrap()
  let original = owner.capacity
  let before = @resources.ledger_usage(owner.ledger)
  let calls = Ref(0)
  let observed = Ref(true)
  for bodies in [["{\"saved\":true}"], ["{}", "{}", "{}"], ["{}", "{}", "{}"]] {
    let previous = @resources.ledger_usage(owner.ledger)
    let _ = reserve_request_model_recovery_materials(
      TaskMaterial,
      owner,
      input,
      request,
      definition,
      bodies.length(),
      index => {
        observed.val = observed.val && owner.phase == Selecting
        observed.val = observed.val &&
          reserve_request_model_recovery_materials(
            TaskMaterial,
            owner,
            input,
            request,
            definition,
            0,
            _ => "",
            0,
          )
          is Err(ForeignOriginal)
        calls.val += 1
        bodies[index]
      },
      bodies.length(),
    ).unwrap()
    let after = @resources.ledger_usage(owner.ledger)
    assert_true(
      after.reserved_retention_bytes > previous.reserved_retention_bytes,
    )
    assert_true(
      after.reserved_execution_bytes >= previous.reserved_execution_bytes,
    )
    assert_eq(after.live_reservations, before.live_reservations)
    assert_eq(after.attempts, before.attempts)
    assert_eq(after.transferred_bytes, before.transferred_bytes)
    assert_true(physical_equal(owner.capacity, original))
    assert_true(
      owner.program_capacity is None && owner.compiled_program is None,
    )
    assert_true(
      owner.program_compilation is None && owner.program_check is None,
    )
    assert_true(owner.phase == ModelRecovery)
  }
  assert_eq(calls.val, 7)
  assert_true(observed.val)
  abort_request_preparation_after_cleanup(owner).unwrap()
  assert_eq(@resources.ledger_usage(owner.ledger).live_reservations, 0)
  assert_true(owner.phase == Closed)
}

///|
test "saved Model body returns only decoder workspace on its original Request" {
  let (_, request, definition) = model_recovery_effect_originals()
  let input = [181]
  let material = "{\"saved\":true}"
  let policy = "{}"
  let wires = [
    material,
    policy,
    @publication.publication_contract_json(definition),
  ]
  let quote = measure_model_recovery_capacity(
    TaskMaterial,
    wires.length(),
    index => wires[index],
    4,
    _ => Ok(()),
    (),
  ).unwrap()
  let retained = @execution.execution_capacity_retained_bytes(quote)
  let execution = @execution.execution_capacity_execution_bytes(quote)
  for reject in [false, true] {
    let owner = begin_request_preparation(
      request_parent_fixture(input),
      input,
      client_local_resource_policy(),
    ).unwrap()
    let capacity = owner.capacity
    let initial = @resources.ledger_usage(owner.ledger)
    let during = Ref(initial)
    let discarded = Ref(false)
    let result : Result[Int32, ClientRequestPreparationIssue] = restore_client_model_recovery_original_bodies(
      TaskMaterial,
      owner,
      input,
      request,
      definition,
      material,
      policy,
      () => {
        during.val = @resources.ledger_usage(owner.ledger)
        // The earlier receipt and the new checked output coexist on the same
        // reservation. The returned parser workspace cannot replace either.
        reserve_request_model_recovery_construction(
          owner,
          input,
          request,
          definition,
          () => @execution.execution_capacity(64L, 64L),
        ).unwrap()
        if reject {
          Err(Policy)
        } else {
          Ok(7)
        }
      },
      _ => discarded.val = true,
      issue => issue,
    )
    assert_false(discarded.val)
    assert_eq(
      during.val.reserved_retention_bytes,
      initial.reserved_retention_bytes + retained,
    )
    assert_eq(
      during.val.reserved_execution_bytes,
      Int64::max(
        initial.reserved_execution_bytes,
        initial.reserved_retention_bytes + execution,
      ),
    )
    let after = @resources.ledger_usage(owner.ledger)
    let retained = initial.reserved_retention_bytes + retained + 64L
    assert_eq(after.reserved_retention_bytes, retained)
    assert_eq(
      after.reserved_execution_bytes,
      if reject {
        Int64::max(
          initial.reserved_execution_bytes,
          initial.reserved_retention_bytes + execution,
        )
      } else {
        Int64::max(initial.reserved_execution_bytes, retained)
      },
    )
    assert_true(if reject { result is Err(Policy) } else { result is Ok(7) })
    assert_eq(after.live_reservations, initial.live_reservations)
    assert_eq(after.attempts, initial.attempts)
    assert_true(physical_equal(owner.capacity, capacity))
    assert_true(owner.phase == ModelRecovery)
    abort_request_preparation_after_cleanup(owner).unwrap()
    assert_eq(@resources.ledger_usage(owner.ledger).live_reservations, 0)
  }
}

///|
test "saved Model reservation rejects foreign pair and current refusal before reading another material" {
  let (_, request, definition) = model_recovery_effect_originals()
  let (_, foreign, foreign_definition) = model_recovery_effect_originals()
  let input = [182]
  let current = Ref(true)
  let owner = begin_request_preparation(
    request_parent_fixture(input, current=() => current.val),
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
    _ => "{}",
    1,
  ).unwrap()
  let retained = @resources.ledger_usage(owner.ledger)
  let calls = Ref(0)
  for
    (selected_input, selected_request, selected_definition) in [
      ([182], request, definition),
      (input, foreign, definition),
      (input, request, foreign_definition),
    ] {
    assert_true(
      reserve_request_model_recovery_materials(
        TaskMaterial,
        owner,
        selected_input,
        selected_request,
        selected_definition,
        1,
        _ => {
          calls.val += 1
          "{}"
        },
        1,
      )
      is Err(ForeignOriginal),
    )
    assert_eq(@resources.ledger_usage(owner.ledger), retained)
  }
  current.val = false
  assert_true(
    reserve_request_model_recovery_materials(
      TaskMaterial,
      owner,
      input,
      request,
      definition,
      1,
      _ => {
        calls.val += 1
        "{}"
      },
      1,
    )
    is Err(Capacity(_)),
  )
  assert_eq(calls.val, 0)
  current.val = true
  abort_request_preparation_after_cleanup(owner).unwrap()
  assert_eq(@resources.ledger_usage(owner.ledger).live_reservations, 0)
}

///|
test "saved Model growth failure keeps original capacity and physical cleanup pending" {
  let (_, request, definition) = model_recovery_effect_originals()
  let input = [183]
  let pending = Ref(false)
  let owner = begin_request_preparation(
    request_parent_fixture(input, pending=() => pending.val),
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
    _ => "{}",
    1,
  ).unwrap()
  let previous = @resources.ledger_usage(owner.ledger)
  assert_true(
    reserve_request_model_recovery_materials(
      TaskMaterial,
      owner,
      input,
      request,
      definition,
      1,
      _ => "[" + "0,".repeat(350000) + "0]",
      1,
    )
    is Err(Capacity(_)),
  )
  assert_eq(@resources.ledger_usage(owner.ledger), previous)
  pending.val = true
  assert_true(abort_request_preparation_after_cleanup(owner) is Err(_))
  assert_true(owner.phase == Retiring && owner.input is None)
  pending.val = false
  // A later empty callback cannot fabricate the original stop ACK.
  assert_true(abort_request_preparation_after_cleanup(owner) is Err(Initial(_)))
  assert_eq(@resources.ledger_usage(owner.ledger).live_reservations, 0)
}

///|
// Original checked compiler/Graph from the existing fixture, then a distinct
// physical-process Request parent. No compiler is entered by recovery here.
test "cold Model Scope binds the original recovery Request census and ledger without a replacement Run" {
  let f = request_serialized_model_fixture(serialized=false)
  let input = [188]
  let owner = begin_request_preparation(
    request_parent_fixture(input),
    input,
    client_local_resource_policy(),
  ).unwrap()
  let _ = reserve_request_model_recovery_materials(
    TaskMaterial,
    owner,
    input,
    f.request,
    f.definition,
    1,
    _ => "{}",
    1,
  ).unwrap()
  let original = owner.capacity
  let ledger = request_model_recovery_ledger(
    owner,
    input,
    f.request,
    f.definition,
  ).unwrap()
  assert_true(physical_equal(ledger, owner.ledger))
  let before = @resources.ledger_usage(ledger)
  let scopes = prepare_request_model_recovery_read_scopes(
    owner,
    input,
    f.request,
    f.definition,
    f.prepared,
    f.compiled,
    [f.graph],
    effect_model_plan_limits,
    [7L],
    [5L],
    20,
    20,
    20,
  ).unwrap()
  assert_eq(scopes.length(), 1)
  assert_true(physical_equal(owner.capacity, original))
  assert_true(owner.program_capacity is None && owner.compiled_program is None)
  assert_true(owner.program_compilation is None && owner.program_model is None)
  assert_true(owner.phase == ModelRecovery)
  let scope = scopes[0]
  let identity = @resources.preparation_capacity_inventory_original(
    original, input,
  ).unwrap()
  assert_true(
    @publication_host.client_model_read_scope_original_inventory(
      scope, ledger, identity,
    ),
  )
  let after = @resources.ledger_usage(ledger)
  assert_eq(after.attempts, before.attempts)
  assert_eq(after.transferred_bytes, before.transferred_bytes)
  assert_eq(after.live_reservations, before.live_reservations)
  assert_true(after.reserved_retention_bytes > before.reserved_retention_bytes)
  assert_false(
    @publication_host.client_compiled_run_infer_originals_match(f.compiled, []),
  )
  assert_false(
    @publication_host.client_compiled_run_infer_originals_match(f.compiled, [
      f.graph,
      f.graph,
    ]),
  )
  let read = @publication_host.prepare_client_model_read(scope, 7L, 5L).unwrap()
  let consumer = @publication_host.claim_client_model_read_preparation(
    read,
    f.compiled,
    f.definition,
    f.graph,
    7L,
    5L,
  ).unwrap()
  @publication_host.enter_client_model_read_consumer(
    consumer,
    f.compiled,
    f.definition,
    f.graph,
    7L,
    5L,
  ).unwrap()
  assert_true(
    @publication_host.client_model_read_consumer_model_limits(
      consumer,
      f.compiled,
      f.definition,
      f.graph,
    ).unwrap()
    is Some(limits) &&
    physical_equal(limits, effect_model_plan_limits),
  )
  @publication_host.stop_client_model_read_consumer(consumer).unwrap()
  @publication_host.settle_client_model_read_consumer(consumer, true).unwrap()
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
    @resources.preparation_capacity_working_usage_isolated(
      owner.capacity,
      input,
      ledger,
    ),
  )
  assert_false(
    @resources.preparation_capacity_working_usage_isolated(
      owner.capacity,
      [188],
      ledger,
    ),
  )
  assert_false(
    @resources.preparation_capacity_working_usage_isolated(
      owner.capacity,
      input,
      f.parent.ledger,
    ),
  )
  abort_request_preparation_after_cleanup(owner).unwrap()
  assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
  assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
  abort_request_preparation_after_cleanup(f.parent).unwrap()
}

///|
test "saved material geometry keeps long text distinct from original Value slots" {
  let observe = (text : String) => {
    let cursor = @decode.admit_raw_json(
      @json.parse(text),
      {
        start_byte: 0,
        end_byte: text.length(),
        start_line: 1,
        start_column: 1,
        end_line: 1,
        end_column: text.length() + 1,
        source_path: "<original-material>",
      },
      {
        max_nodes: 20,
        max_depth: 4,
        max_string_bytes: 20000,
        max_total_string_bytes: 20000,
      },
    ).unwrap()
    cursor
  }
  let short = "{\"program\":\"x\"}"
  let long = "{\"program\":\"" + "x".repeat(10000) + "\"}"
  let short_cursor = observe(short)
  let long_cursor = observe(long)
  let a = @decode.observe_subtree_construction_geometry(short_cursor)
  let b = @decode.observe_subtree_construction_geometry(long_cursor)
  assert_eq(a.nodes, 2)
  assert_eq(b.nodes, 2)
  assert_eq(b.total_utf16 - a.total_utf16, 9999L)
  let new_a = request_model_recovery_material_capacity(
    short,
    a,
    @decode.admission_usage(short_cursor).depth,
    1,
  ).unwrap()
  let new_b = request_model_recovery_material_capacity(
    long,
    b,
    @decode.admission_usage(long_cursor).depth,
    1,
  ).unwrap()
  // Six original decoded-text roles and four canonical-wire roles grow;
  // neither Value-slot nor cursor-depth quantity changes with Text length.
  assert_eq(
    @execution.execution_capacity_retained_bytes(new_b) -
    @execution.execution_capacity_retained_bytes(new_a),
    9999L * (3L * 6L * 8L + 3L * 4L * 8L),
  )
  assert_true(
    request_model_recovery_material_capacity(
      long,
      b,
      @decode.admission_usage(long_cursor).depth,
      -1,
    )
    is None,
  )
}

///|
test "saved recovery counts escaped UTF-8 text independently of structure" {
  let unit = "é\\\"[{}]"
  let body = (scale : Int32) => {
    let payload = 4096 * scale - @utf8.encode("{\"text\":\"\"}").length()
    let unit_bytes = @utf8.encode(unit).length()
    "{\"text\":\"" +
    unit.repeat(payload / unit_bytes) +
    "x".repeat(payload % unit_bytes) +
    "\"}"
  }
  let first = body(1)
  let (bytes, nodes, depth) = request_model_material_source_geometry(first).unwrap()
  let baseline = measure_model_recovery_capacity(
    TaskMaterial,
    1,
    _ => first,
    1,
    _ => Ok(()),
    (),
  ).unwrap()
  let decoded = @execution.execution_capacity_inventory_add(
    0L,
    DecodedTextBytes,
    1L,
    6,
  ).unwrap()
  let byte_retention = @execution.execution_capacity_inventory_add(
    decoded,
    CanonicalWireBytes,
    1L,
    4,
  ).unwrap()
  let byte_workspace = @execution.execution_capacity_inventory_add(
    0L,
    CanonicalWireBytes,
    1L,
    4,
  ).unwrap()
  for scale in [1, 2, 4] {
    let text = body(scale)
    let original_bytes = @utf8.encode(text).length()
    assert_eq(original_bytes, 4096 * scale)
    let delta = (original_bytes - bytes).to_int64()
    assert_eq(
      request_model_material_source_geometry(text),
      Some((original_bytes, nodes, depth)),
    )
    let measured = measure_model_recovery_capacity(
      TaskMaterial,
      1,
      _ => text,
      1,
      _ => Ok(()),
      (),
    ).unwrap()
    assert_eq(
      @execution.execution_capacity_retained_bytes(measured),
      @execution.execution_capacity_retained_bytes(baseline) +
      delta * byte_retention,
    )
    assert_eq(
      @execution.execution_capacity_execution_bytes(measured),
      @execution.execution_capacity_execution_bytes(baseline) +
      delta * (byte_retention + byte_workspace),
    )
  }
}

///|
fn saved_model_geometry_material(program : String) -> String {
  "{\"check_environment\":\"{}\",\"check_environment_cid\":\"fixture\"," +
  "\"created_at\":\"fixture\",\"parameters\":null,\"prepared_invocation\":\"{}\"," +
  "\"program\":\"" +
  program +
  "\",\"program_format\":\"json\"," +
  "\"run_authorization\":\"{}\",\"run_id\":\"fixture\",\"scope_id\":\"fixture\"," +
  "\"valid_until\":\"fixture\",\"version\":\"actql-remote-run-materials/0.1\"}"
}

///|
test "equal saved material envelopes account for different embedded node counts before restoration" {
  let short_program = "[0" + " ".repeat(1024) + "]"
  let wide_program = "[0" + ",0".repeat(512) + "]"
  let short = saved_model_geometry_material(short_program)
  let wide = saved_model_geometry_material(wide_program)
  assert_eq(
    request_model_material_source_geometry(short),
    request_model_material_source_geometry(wide),
  )
  let a = measure_model_recovery_capacity(
    TaskMaterial,
    1,
    _ => short,
    1,
    _ => Ok(()),
    (),
  ).unwrap()
  let b = measure_model_recovery_capacity(
    TaskMaterial,
    1,
    _ => wide,
    1,
    _ => Ok(()),
    (),
  ).unwrap()
  assert_eq(
    @execution.execution_capacity_retained_bytes(b) -
    @execution.execution_capacity_retained_bytes(a),
    @execution.execution_capacity_inventory_add(0L, ValueNodeSlots, 512L, 6).unwrap(),
  )
  let little = saved_model_geometry_material("\\\"[{}]\\\"")
  let long = saved_model_geometry_material(
    "\\\"[{}]" + "x".repeat(4096) + "\\\"",
  )
  let a = measure_model_recovery_capacity(
    TaskMaterial,
    1,
    _ => little,
    1,
    _ => Ok(()),
    (),
  ).unwrap()
  let b = measure_model_recovery_capacity(
    TaskMaterial,
    1,
    _ => long,
    1,
    _ => Ok(()),
    (),
  ).unwrap()
  let added_text = @execution.execution_capacity_inventory_add(
    0L,
    DecodedTextBytes,
    8192L,
    6,
  ).unwrap()
  assert_eq(
    @execution.execution_capacity_retained_bytes(b) -
    @execution.execution_capacity_retained_bytes(a),
    @execution.execution_capacity_inventory_add(
      added_text,
      CanonicalWireBytes,
      8192L,
      4,
    ).unwrap(),
  )
  let (_, request, definition) = model_recovery_effect_originals()
  let wires = [wide, "{}", @publication.publication_contract_json(definition)]
  let quote = measure_model_recovery_capacity(
    TaskMaterial,
    wires.length(),
    index => wires[index],
    4,
    _ => Ok(()),
    (),
  ).unwrap()
  for shortfall in [0L, 1L] {
    let input = [194]
    let owner = begin_request_preparation(
      request_parent_fixture(input),
      input,
      client_local_resource_policy(),
    ).unwrap()
    let initial = @resources.ledger_usage(owner.ledger)
    let peak = Int64::max(
      initial.reserved_execution_bytes,
      initial.reserved_retention_bytes +
      @execution.execution_capacity_execution_bytes(quote),
    )
    let available = @resources.ledger_limits(owner.ledger).execution_bytes
    let occupancy = @resources.reserve_capacity(
      owner.ledger,
      0L,
      available - peak + shortfall,
    ).unwrap()
    let original = @resources.ledger_usage(owner.ledger)
    let restores = Ref(0)
    let result = restore_client_model_recovery_original_bodies(
      TaskMaterial,
      owner,
      input,
      request,
      definition,
      wide,
      "{}",
      () => {
        restores.val += 1
        Ok(())
      },
      _ => (),
      issue => issue,
    )
    if shortfall == 0L {
      assert_true(result is Ok(_))
      assert_eq(restores.val, 1)
    } else {
      assert_true(result is Err(Capacity(Resource(ExecutionLimit))))
      assert_eq(restores.val, 0)
      assert_eq(@resources.ledger_usage(owner.ledger), original)
    }
    @resources.settle_capacity(owner.ledger, occupancy).unwrap()
    abort_request_preparation_after_cleanup(owner).unwrap()
    assert_eq(@resources.ledger_usage(owner.ledger).live_reservations, 0)
  }
}

///|
test "saved recovery measures embedded structure up to the same journal material limit" {
  let cap = @remote_site.REMOTE_RUN_MATERIALS_MAX_BYTES
  let floor = saved_model_geometry_material("[0,0]").length()
  let wire = (extra : Int32) => {
    saved_model_geometry_material(
      "[0,0" + " ".repeat(cap - floor + extra) + "]",
    )
  }
  let measured = (extra : Int32) => {
    measure_model_recovery_capacity(
      TaskMaterial,
      1,
      _ => wire(extra),
      1,
      _ => Ok(()),
      (),
    )
  }
  assert_true(measured(0) is Ok(_))
  assert_true(measured(1) is Err(_))
}

///|
test "saved recovery preflight leaves incomplete syntax to the original decoder" {
  let (_, request, definition) = model_recovery_effect_originals()
  let input = [193]
  let owner = begin_request_preparation(
    request_parent_fixture(input),
    input,
    client_local_resource_policy(),
  ).unwrap()
  let before = @resources.ledger_usage(owner.ledger)
  let wire = "{"
  let result = restore_client_model_recovery_original_bodies(
    TaskMaterial,
    owner,
    input,
    request,
    definition,
    wire,
    "{}",
    () => {
      @publication_host.admit_client_effect_run_materials(
        wire,
        @publication.publication_contract_identity(definition),
        { text_time: false, veca: false, },
        {
          rela: true,
          sga: false,
          tea: false,
          calendar: false,
          text_rank: false,
        },
        request_program_module_manifests(),
        @publication_host.explicit_client_effect_material_limits(
          client_installed_model_recovery_materials_limits(),
        ),
        @publication_host.client_standard_effect_computation_limits(),
        graph=false,
        before_typed_environment=None,
        before_compilation=None,
      ).map_err(issue => Some(issue))
    },
    _ => (),
    _ => None,
  )
  assert_true(result is Err(Some(Input(MaterialsMalformed))))
  let after = @resources.ledger_usage(owner.ledger)
  assert_eq(after.live_reservations, before.live_reservations)
  assert_eq(after.attempts, before.attempts)
  abort_request_preparation_after_cleanup(owner).unwrap()
  assert_eq(@resources.ledger_usage(owner.ledger).live_reservations, 0)
}

///|
test "saved structured Program quote uses original constructor inventory not literal text length" {
  let limits = @publication_host.client_standard_program_preparation_limits().checking.input
  let prefix = "{\"version\":\"actql/0.1\",\"id\":\"recovery-original\",\"stages\":[{\"id\":\"main\",\"inputs\":{},\"steps\":[{\"values\":{\"schema\":{\"text\":{\"type\":\"string\",\"nullable\":false}},\"rows\":[{\"text\":\""
  let suffix = "\"}]},\"as\":\"seed\"}],\"results\":{\"rows\":{\"from\":\"seed\",\"fields\":[\"text\"]}}}],\"results\":{\"rows\":{\"from\":{\"stage\":\"main\",\"result\":\"rows\"}}}}"
  let observe = (literal : String) => {
    let input = @syntax.parse_program_input(prefix + literal + suffix, limits).unwrap()
    let cursor = @syntax.program_input_cursor(input)
    let (inventory, spent) = @syntax.observe_program_constructor_inventory(
      cursor,
      @syntax.program_constructor_inspection_work_bound(input),
    )
    (inventory.unwrap(), @decode.admission_usage(cursor).depth, spent)
  }
  let (short, depth, short_work) = observe("x")
  let (long, long_depth, long_work) = observe("x".repeat(10000))
  assert_eq(short.retained, long.retained)
  assert_eq(depth, long_depth)
  assert_eq(short_work, long_work)
  let a = request_model_recovery_program_capacity(short, depth).unwrap()
  let b = request_model_recovery_program_capacity(long, long_depth).unwrap()
  assert_eq(
    @execution.execution_capacity_retained_bytes(a),
    @execution.execution_capacity_retained_bytes(b),
  )
  assert_eq(
    @execution.execution_capacity_execution_bytes(a),
    @execution.execution_capacity_execution_bytes(b),
  )
  // These borrowed original literals remain backed by the Source index;
  // the Program decoder allocates no additional Value forest for their text.
  assert_true(@execution.execution_capacity_retained_bytes(a) > 0L)
  assert_true(request_model_recovery_program_capacity(short, -1) is None)
}

///|
test "cold normalization admits only its saved original on the same recovery Request" {
  let f = request_serialized_model_fixture(serialized=false)
  let input = [190]
  let current = Ref(true)
  let owner = begin_request_preparation(
    request_parent_fixture(input, current=() => current.val),
    input,
    client_local_resource_policy(),
  ).unwrap()
  let _ = reserve_request_model_recovery_materials(
    TaskMaterial,
    owner,
    input,
    f.request,
    f.definition,
    1,
    _ => "{}",
    1,
  ).unwrap()
  let capacity = owner.capacity
  let before = @resources.ledger_usage(owner.ledger)
  let compiler = @publication_host.client_standard_effect_computation_limits().program
  let wire =
    #|{"entries":[],"journal_cid":"sha256:e245b445e5014e5764dab4bf1b9ddc3b3abdf821ddf75950f9bee9df29007164","rule_catalog_cid":"sha256:f93d91b468d850cbc63a8c8350578af8431a2256eb2b1ef3f60586fdc640561d","version":"actql-normalization-journal/0.1"}
  let original = prepare_request_model_recovery_normalization(
    owner,
    input,
    f.request,
    f.definition,
    f.prepared,
    wire,
    compiler,
  )
  assert_eq(
    @publication.run_evidence_value_json(
      @publication_host.prepared_client_local_normalization_evidence(
        f.prepared,
        original,
      ).unwrap(),
    ),
    wire,
  )
  assert_true(physical_equal(owner.capacity, capacity))
  assert_true(owner.program_capacity is None && owner.compiled_program is None)
  assert_true(owner.phase == ModelRecovery)
  assert_true(
    physical_equal(
      original,
      prepare_request_model_recovery_normalization(
        owner,
        input,
        f.request,
        f.definition,
        f.prepared,
        wire,
        compiler,
      ),
    ),
  )
  assert_true(
    (Ok(
      prepare_request_model_recovery_normalization(
        owner,
        input,
        f.request,
        f.definition,
        f.prepared,
        wire + " ",
        compiler,
      ),
    ) catch {
      issue => Err(issue)
    })
    is Err(Normalization(SubstitutedJournal)),
  )
  let after = @resources.ledger_usage(owner.ledger)
  assert_true(after.reserved_retention_bytes > before.reserved_retention_bytes)
  assert_eq(after.live_reservations, before.live_reservations)
  current.val = false
  assert_true(
    (Ok(
      prepare_request_model_recovery_normalization(
        owner,
        input,
        f.request,
        f.definition,
        f.prepared,
        wire,
        compiler,
      ),
    ) catch {
      issue => Err(issue)
    })
    is Err(Preparation(Capacity(_))),
  )
  current.val = true
  abort_request_preparation_after_cleanup(owner).unwrap()
  assert_true(owner.program_normalization is None)
  assert_eq(@resources.ledger_usage(owner.ledger).live_reservations, 0)
  assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
  abort_request_preparation_after_cleanup(f.parent).unwrap()
}

///|
test "cold normalization refuses current before constructing an audit or saved evidence" {
  let f = request_serialized_model_fixture(serialized=false)
  let input = [191]
  let current = Ref(true)
  let owner = begin_request_preparation(
    request_parent_fixture(input, current=() => current.val),
    input,
    client_local_resource_policy(),
  ).unwrap()
  let _ = reserve_request_model_recovery_materials(
    TaskMaterial,
    owner,
    input,
    f.request,
    f.definition,
    1,
    _ => "{}",
    1,
  ).unwrap()
  current.val = false
  assert_true(
    (Ok(
      prepare_request_model_recovery_normalization(
        owner,
        input,
        f.request,
        f.definition,
        f.prepared,
        "not evidence",
        @publication_host.client_standard_effect_computation_limits().program,
      ),
    ) catch {
      issue => Err(issue)
    })
    is Err(Preparation(Capacity(_))),
  )
  assert_true(owner.program_normalization.unwrap().audit is None)
  assert_true(
    @publication_host.prepared_client_local_normalization_original(f.prepared)
    is None,
  )
  current.val = true
  abort_request_preparation_after_cleanup(owner).unwrap()
  assert_eq(@resources.ledger_usage(owner.ledger).live_reservations, 0)
  assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
  abort_request_preparation_after_cleanup(f.parent).unwrap()
}

///|
test "funded material inverse retains normalization and authoring on its one original restored preparation" {
  let f = request_serialized_model_fixture(serialized=false)
  // This component's existing warm compiler fixture supplies the actual issued
  // journal. The new inverse below owns its separate physical Request/Resource.
  @publication_host.issue_prepared_client_local_normalization(f.prepared).unwrap()
  |> ignore
  let limits : @publication_host.ClientValuesRunMaterialsLimits = {
    preparation: @publication_host.client_standard_program_preparation_limits(),
    sequence: @publication_host.client_standard_values_sequence_limits(),
    max_sequence_steps: 1000,
    max_sequence_work: 10000,
    max_evidence_bytes: 1000000,
    max_evidence_nodes: 100000,
    max_evidence_depth: 100,
  }
  let material = @publication_host.issue_original_client_captured_infer_run_materials(
    f.request,
    f.compiled,
    f.definition,
    None,
    (_, _, _, _) => true,
  ).unwrap()
  let wire = @publication_host.client_captured_infer_run_materials_wire(
    material,
  )
  for valid in [true, false] {
    let input = [192]
    let owner = begin_request_preparation(
      request_parent_fixture(input),
      input,
      client_local_resource_policy(),
    ).unwrap()
    let selected = if valid {
      wire
    } else {
      wire.replace(old="serialized-model", new="changed-saved-run")
    }
    assert_true(valid || selected != wire)
    let _ = reserve_request_model_recovery_materials(
      TaskMaterial,
      owner,
      input,
      f.request,
      f.definition,
      1,
      _ => selected,
      4,
    ).unwrap()
    let capacity = owner.capacity
    let result = Ok(
      admit_request_model_recovery_materials(
        owner,
        input,
        f.request,
        f.definition,
        selected,
        { text_time: false, veca: false, },
        {
          rela: true,
          sga: false,
          tea: false,
          calendar: false,
          text_rank: false,
        },
        request_program_module_manifests(),
        limits,
        graph=false,
      ),
    ) catch {
      issue => Err(issue)
    }
    if valid {
      let (material, authoring) = result.unwrap()
      assert_false(physical_equal(material.prepared, f.prepared))
      assert_true(physical_equal(owner.capacity, capacity))
      let normalized = @publication_host.prepared_client_local_normalization_original(
        material.prepared,
      ).unwrap()
      assert_true(
        @publication_host.prepared_client_local_normalization_evidence(
          material.prepared,
          normalized,
        )
        is Ok(_),
      )
      assert_true(
        @publication_host.prepared_client_authoring_context_evidence(
          material.prepared,
          authoring,
          1000000,
          100000,
          100,
        )
        is Ok(_),
      )
      assert_true(
        @publication_host.prepared_client_authoring_context_evidence(
          f.prepared,
          authoring,
          1000000,
          100000,
          100,
        )
        is Err(ForeignOriginal),
      )
      assert_eq(
        @publication.publication_contract_identity(material.run_definition),
        @publication.publication_contract_identity(f.definition),
      )
    } else {
      // The existing inverse tries historical then composed graph profiles.
      // If neither full Run matches, it preserves the original first admission
      // refusal rather than replacing it with the last candidate's mismatch.
      assert_true(
        result
        is Err(Materials(Admission(@publication.RunAdmissionPreparedMismatch))),
      )
      assert_true(owner.program_normalization is Some(_))
      assert_true(owner.program_authoring is None)
    }
    assert_true(owner.phase == ModelRecovery)
    abort_request_preparation_after_cleanup(owner).unwrap()
    assert_true(
      owner.program_normalization is None && owner.program_authoring is None,
    )
    assert_eq(@resources.ledger_usage(owner.ledger).live_reservations, 0)
  }
  assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
  abort_request_preparation_after_cleanup(f.parent).unwrap()
}

///|
test "warm INFER material serializer uses its original Request capacity and retains the same journal" {
  let f = request_serialized_model_fixture(serialized=false)
  let original = @publication_host.issue_prepared_client_local_normalization(
    f.prepared,
  ).unwrap()
  let capacity = f.parent.program_capacity.unwrap()
  let compilation = f.parent.program_compilation.unwrap()
  assert_true(
    physical_equal(
      request_program_compilation_original(f.parent, f.input).unwrap(),
      compilation,
    ),
  )
  assert_true(request_program_compilation_original(f.parent, []) is None)
  let before = @resources.preparation_capacity_working_extents(
    capacity,
    f.input,
  ).unwrap()
  let material = issue_request_model_run_materials(
    f.parent,
    f.input,
    f.request,
    f.compiled,
    f.definition,
  )
  let wire = @publication_host.client_captured_infer_run_materials_wire(
    material,
  )
  assert_true(wire.contains("normalization_journal_json"))
  assert_true(f.parent.phase == ModelPlanReserved)
  assert_true(physical_equal(capacity, f.parent.program_capacity.unwrap()))
  assert_true(
    physical_equal(
      original,
      @publication_host.prepared_client_local_normalization_original(f.prepared).unwrap(),
    ),
  )
  let after = @resources.preparation_capacity_working_extents(capacity, f.input).unwrap()
  assert_true(
    physical_equal(
      request_program_compilation_original(f.parent, f.input).unwrap(),
      compilation,
    ),
  )
  assert_true(after.0 > before.0)
  assert_true(after.1 >= before.1)
  let unchanged = request_preparation_accounting(f.parent)
  assert_true(
    (Ok(
      issue_request_model_run_materials(
        f.parent,
        [],
        f.request,
        f.compiled,
        f.definition,
      ),
    ) catch {
      issue => Err(issue)
    })
    is Err(Preparation(ForeignOriginal)),
  )
  assert_eq(request_preparation_accounting(f.parent), unchanged)
  assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
  abort_request_preparation_after_cleanup(f.parent).unwrap()
  assert_true(request_program_compilation_original(f.parent, f.input) is None)
  assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)
}

///|
test "warm INFER material refusal preserves its original Request before codec entry" {
  let f = request_serialized_model_fixture(serialized=false)
  let capacity = f.parent.program_capacity.unwrap()
  let before = @resources.preparation_capacity_working_extents(
    capacity,
    f.input,
  ).unwrap()
  let limits = @resources.ledger_limits(f.parent.ledger)
  let usage = @resources.ledger_usage(f.parent.ledger)
  let blocker = @resources.reserve_capacity(
    f.parent.ledger,
    limits.retained_bytes -
    usage.reserved_retention_bytes -
    (request_effect_material_control_bytes + 8L) +
    1L,
    0L,
  ).unwrap()
  assert_true(
    (Ok(
      issue_request_model_run_materials(
        f.parent,
        f.input,
        f.request,
        f.compiled,
        f.definition,
      ),
    ) catch {
      issue => Err(issue)
    })
    is Err(Preparation(Capacity(Resource(RetentionLimit)))),
  )
  assert_eq(
    @resources.preparation_capacity_working_extents(capacity, f.input).unwrap(),
    before,
  )
  assert_true(f.parent.phase == ModelPlanReserved)
  assert_true(
    @publication_host.prepared_client_local_normalization_original(f.prepared)
    is None,
  )
  @resources.settle_capacity(f.parent.ledger, blocker).unwrap()
  assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
  abort_request_preparation_after_cleanup(f.parent).unwrap()
  assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)
}

///|
test "original material Plan view admits its one reference before the same callback" {
  for retention in [true, false] {
    let f = request_serialized_model_fixture(serialized=false)
    let capacity = f.parent.program_capacity.unwrap()
    let before = @resources.preparation_capacity_working_extents(
      capacity,
      f.input,
    ).unwrap()
    let limits = @resources.ledger_limits(f.parent.ledger)
    let usage = @resources.ledger_usage(f.parent.ledger)
    // Independent existing logical tariff: one reference, no extra object,
    // is8bytes. The original fixed codec census is unchanged for Effects.
    let added = request_effect_material_control_bytes + 8L
    let available = if retention {
      limits.retained_bytes - usage.held_bytes - usage.reserved_retention_bytes
    } else {
      limits.execution_bytes - usage.reserved_execution_bytes
    }
    let entered = Ref(0)
    let run = fn() -> Result[Unit, ClientRequestProgramPlanIssue] {
      construct_request_original_materials_owned(
        f.parent,
        f.input,
        capacity,
        () => {
          f.parent.phase == Selecting &&
          f.parent.input is Some(original) &&
          physical_equal(original, f.input)
        },
        retained_aliases=1L,
        _ => {
          entered.val += 1
          Ok(())
        },
      ) catch {
        issue => return Err(issue)
      }
      Ok(())
    }
    let blocked = @resources.reserve_capacity(
      f.parent.ledger,
      if retention {
        available - added + 1L
      } else {
        0L
      },
      if retention {
        0L
      } else {
        available - added + 1L
      },
    ).unwrap()
    let refusal = run()
    assert_true(
      if retention {
        refusal is Err(Preparation(Capacity(Resource(RetentionLimit))))
      } else {
        refusal is Err(Preparation(Capacity(Resource(ExecutionLimit))))
      },
    )
    assert_eq(entered.val, 0)
    assert_eq(
      @resources.preparation_capacity_working_extents(capacity, f.input).unwrap(),
      before,
    )
    @resources.settle_capacity(f.parent.ledger, blocked).unwrap()
    let exact = @resources.reserve_capacity(
      f.parent.ledger,
      if retention {
        available - added
      } else {
        0L
      },
      if retention {
        0L
      } else {
        available - added
      },
    ).unwrap()
    run().unwrap()
    assert_eq(entered.val, 1)
    assert_true(f.parent.phase == ModelPlanReserved)
    let after = @resources.preparation_capacity_working_extents(
      capacity,
      f.input,
    ).unwrap()
    assert_eq(after.0, before.0 + added)
    assert_eq(after.1, before.1 + added)
    @resources.settle_capacity(f.parent.ledger, exact).unwrap()
    assert_false(@resources.return_preparation_body_borrow(f.holder).unwrap())
    abort_request_preparation_after_cleanup(f.parent).unwrap()
    assert_eq(@resources.ledger_usage(f.parent.ledger).live_reservations, 0)
  }
}

///|
test "recovered Query returns protocol and document surplus before one input snapshot" {
  check_recovered_query_before_snapshot(1)
}

///|
test "recovered Query returns protocol and document surplus before two input snapshots" {
  check_recovered_query_before_snapshot(2)
}

///|
test "recovered Query preserves the preceding working peak" {
  check_recovered_query_before_snapshot(1, prior_peak=true)
}

///|
test "registered Query recovery funds the same checked request with a pending receiver" {
  check_recovered_query_before_snapshot(2, saved_registered=true)
}

///|
fn check_recovered_query_before_snapshot(
  count : Int32,
  prior_peak~ : Bool = false,
  saved_registered~ : Bool = false,
) -> Unit raise {
  let query = original_row_query_contract_fixture
  let evidence = original_row_evidence_contract_fixture
  let f = request_serialized_model_fixture(
    single_capture=count == 1,
    two_captures=count == 2,
    serialized=count == 1,
  )
  let input = [189]
  let owner = begin_request_preparation(
    request_parent_fixture(input),
    input,
    client_local_resource_policy(),
  ).unwrap()
  let _ = reserve_request_model_recovery_materials(
    TaskMaterial,
    owner,
    input,
    f.request,
    f.definition,
    1,
    _ => "{}",
    1,
  ).unwrap()
  let direct = installed_direct_occurrences_owned(Pure(f.prepared)).unwrap()
  let reads = checked_query_reads_for_test(f.prepared, direct)
  let (quote, protocol) = request_query_acquisition_constructor_capacity(
    f.prepared,
    direct,
    reads[:],
    query,
    evidence,
  ).unwrap()
  let extent = () => {
    @resources.preparation_capacity_working_extents(owner.capacity, input).unwrap()
  }
  if prior_peak {
    reserve_request_model_recovery_construction(
      owner,
      input,
      f.request,
      f.definition,
      () => {
        @execution.execution_capacity(
          1L,
          @execution.execution_capacity_execution_bytes(quote) + 2L,
        )
      },
    ).unwrap()
  }
  let (base, peak) = extent()
  let collect = (protocols : @planning.QueryEvidenceContracts) => {
    let actual = @row_source_host.row_acquisition_contracts_retained_capacity(
      query.length(),
      evidence.length(),
      protocols,
    ).unwrap()
    let declaration = f.declaration.unwrap()
    let queries = Array::makei(count, index => {
      guard reads[index] is @sourceviews.QueryRoute(query) else {
        abort("original Query")
      }
      let requirement = prepare_selected_local_query_occurrence_requirement(
        f.prepared,
        direct,
        index,
        query,
        f.contracts,
        f.contracts.original.values_body,
        f.contracts.original.fragment_body,
        f.contracts.original.ordered_body,
        None,
      ).unwrap()
      let selected = @row_source_host.prepare_row_source(
        requirement, declaration,
      ).unwrap()
      let acquisition = @row_source_host.prepare_declared_row_acquisition_with_contracts(
        selected,
        declaration.connector_registration,
        protocols,
        read_limits=None,
      ).unwrap()
      installed_row_capture_capacity(acquisition).unwrap()
    })
    (actual, queries)
  }
  // Exercise both routes with the very same checked Program, occurrence
  // ordering, declarations and contracts. The parent already owns its peak.
  let initial_extent = () => {
    @resources.preparation_capacity_working_extents(
      f.parent.program_capacity.unwrap(),
      f.input,
    ).unwrap()
  }
  let (before_r, before_e) = initial_extent()
  let start : Result[(Int64, Array[String]), String] = collect_request_native_query_capture_inputs(
    f.parent,
    f.input,
    f.prepared,
    direct,
    reads[:],
    query,
    evidence,
    protocols => {
      let (actual, captures) = collect(protocols)
      let requirements = captures.map(capture => {
        @planning.query_requirement_cid(capture.requirement)
      })
      Ok(((actual, requirements), captures))
    },
    _ => "start",
  )
  let (initial_actual, initial_requirements) = start.unwrap()
  let (after_r, after_e) = initial_extent()
  let result : Result[(Int64, ClientInstalledCapturePlanSources), String] = collect_recovered_request_native_query_inputs(
    owner,
    input,
    f.request,
    f.definition,
    f.prepared,
    direct,
    reads[:],
    query,
    evidence,
    protocols => {
      let (actual, queries) = collect(protocols)
      let queries = if saved_registered {
        queries.map(original => {
          installed_pending_query_capture_capacity(original.requirement, 0L, 0L).unwrap()
        })
      } else {
        queries
      }
      Ok((actual, { queries, whole: [], }))
    },
    _ => "recovery",
  )
  let (actual, captures) = result.unwrap()
  let (r, e) = request_query_finished_capture_capacity(
    f.prepared,
    direct,
    reads[:],
    captures.queries,
  ).unwrap()
  assert_true(r > 0L && e > r)
  let retained = base +
    @execution.execution_capacity_retained_bytes(quote) -
    @execution.execution_capacity_retained_bytes(protocol) +
    actual -
    r
  let working = base +
    @execution.execution_capacity_execution_bytes(quote) -
    @execution.execution_capacity_execution_bytes(protocol) +
    actual -
    e
  assert_eq(initial_actual, actual)
  assert_eq(
    captures.queries.map(capture => {
      @planning.query_requirement_cid(capture.requirement)
    }),
    initial_requirements,
  )
  assert_eq(after_r - before_r, retained - base)
  assert_eq(after_e - before_e, working - base)
  assert_eq(extent(), (retained, Int64::max(peak, working)))
  if saved_registered {
    assert_true(
      captures.queries.all(capture => {
        !capture.query_selected() && capture.acquisition is None
      }),
    )
  }
  let snapshot = model_recovery_snapshot_capacity(1024, 128, 16).unwrap()
  reserve_request_model_recovery_snapshot(
    owner,
    input,
    f.request,
    f.definition,
    1024,
    128,
    16,
  ).unwrap()
  assert_eq(
    extent().0,
    retained + @execution.execution_capacity_retained_bytes(snapshot),
  )
  abort_request_preparation_after_cleanup(owner).unwrap()
  assert_eq(@resources.ledger_usage(owner.ledger).live_reservations, 0)
  @resources.return_preparation_body_borrow(f.holder).unwrap() |> ignore
  abort_request_preparation_after_cleanup(f.parent).unwrap()
}

///|
test "saved Query constructor checks both exact axes before admission without starting a reader" {
  let f = request_serialized_model_fixture(single_capture=true, serialized=true)
  let direct = installed_direct_occurrences_owned(Pure(f.prepared)).unwrap()
  // Exactly funded invalid protocols reach the same parser as initial admission.
  let reads = checked_query_reads_for_test(f.prepared, direct)
  let (quote, _) = request_query_acquisition_constructor_capacity(
    f.prepared,
    direct,
    reads[:],
    "{}",
    "{}",
  ).unwrap()
  for retention in [true, false] {
    for shortage in [0L, 1L] {
      let input = [190]
      let owner = begin_request_preparation(
        request_parent_fixture(input),
        input,
        client_local_resource_policy(),
      ).unwrap()
      let _ = reserve_request_model_recovery_materials(
        TaskMaterial,
        owner,
        input,
        f.request,
        f.definition,
        1,
        _ => "{}",
        1,
      ).unwrap()
      let ledger = owner.ledger
      let limits = @resources.ledger_limits(ledger)
      let usage = @resources.ledger_usage(ledger)
      let (base, peak) = @resources.preparation_capacity_working_extents(
        owner.capacity,
        input,
      ).unwrap()
      let r = @execution.execution_capacity_retained_bytes(quote)
      let e = base + @execution.execution_capacity_execution_bytes(quote) - peak
      assert_true(r > 0L && e > 0L)
      let block = @resources.reserve_capacity(
        ledger,
        if retention {
          limits.retained_bytes -
          usage.held_bytes -
          usage.reserved_retention_bytes -
          r +
          shortage
        } else {
          0L
        },
        if retention {
          0L
        } else {
          limits.execution_bytes - usage.reserved_execution_bytes - e + shortage
        },
      ).unwrap()
      let prior = @resources.ledger_usage(ledger)
      let entered = Ref(false)
      let result : Result[
        (Unit, ClientInstalledCapturePlanSources),
        ClientRequestProgramPlanIssue,
      ] = collect_recovered_request_native_query_inputs(
        owner,
        input,
        f.request,
        f.definition,
        f.prepared,
        direct,
        reads[:],
        "{}",
        "{}",
        _ => {
          entered.val = true
          Ok(((), { queries: [], whole: [], }))
        },
        issue => issue,
      )
      assert_false(entered.val)
      if shortage == 0L {
        assert_true(result is Err(ModelSource(InvalidContracts)))
      } else {
        if retention {
          assert_true(
            result is Err(Preparation(Capacity(Resource(RetentionLimit)))),
          )
        } else {
          assert_true(
            result is Err(Preparation(Capacity(Resource(ExecutionLimit)))),
          )
        }
        assert_eq(@resources.ledger_usage(ledger), prior)
      }
      @resources.settle_capacity(ledger, block).unwrap()
      abort_request_preparation_after_cleanup(owner).unwrap()
      let closed = @resources.ledger_usage(ledger)
      assert_eq(closed.held_bytes, 0L)
      assert_eq(closed.live_reservations, 0)
    }
  }
  @resources.return_preparation_body_borrow(f.holder).unwrap() |> ignore
  abort_request_preparation_after_cleanup(f.parent).unwrap()
}
