///|
fn native_keyed_plan_test_parent(
  wire : String,
  environment : @checked.CheckEnvironment,
  current : () -> Bool,
) -> (
  ClientRequestPreparation[Array[Int32]],
  Array[Int32],
  @publication_host.PreparedClientEffectComputation,
) raise {
  let (parent, child, _, input) = registration_parent_fixture(
    text=wire,
    environment=Some(environment),
    current~,
    effect_limits=Some(
      @publication_host.client_standard_effect_computation_limits(),
    ),
  )
  finish_effect_program_check_preparation(child) |> ignore
  let original = compile_effect_program_check_preparation(
    child,
    EffectProgram(Unsubmitted),
  )
  assert_true(
    physical_equal(
      continue_request_effect_preparation(parent, input).unwrap(),
      original,
    ),
  )
  (parent, input, original)
}

///|
async test "same Request funds actual keyed first Plan and first Effect compiler consumes its original component" {
  original_composed_keyed_consumer(
    native_transport=true,
    prepare_parent=Some((wire, environment) => {
      native_keyed_plan_test_parent(wire, environment, () => true)
    }),
    first_plan=Some((parent, input, prepared, profile) => {
      let borrow = borrow_request_effect_plan_input(parent, input).unwrap()
      let capacity = parent.effect_capacity.unwrap()
      let ledger = parent.ledger
      let before = @resources.preparation_capacity_working_extents(
        capacity, input,
      ).unwrap()
      let occurrence = @publication_host.prepared_client_effect_infer_occurrence(
        prepared,
      ).unwrap()
      let graph = prepare_request_model_graph(
        parent,
        input,
        occurrence,
        effect_model_plan_execution(occurrence),
        request_program_module_contracts(),
        manifests=request_program_module_manifests(),
        compilation_limits=@publication_host.client_standard_pure_compilation_limits(),
        keyed_native_profile=Some(profile),
      )
      let after = @resources.preparation_capacity_working_extents(
        capacity, input,
      ).unwrap()
      assert_true(after.0 > before.0 && after.1 > before.1)
      assert_true(physical_equal(parent.effect_capacity.unwrap(), capacity))
      assert_true(physical_equal(parent.ledger, ledger))
      assert_true(
        physical_equal(
          @publication_host.client_infer_plan_native_keyed_read_profile(graph).unwrap(),
          profile,
        ),
      )
      let keyed = @publication_host.select_client_effect_composed_model_keyed_acquisition(
          prepared, graph,
        )
        .unwrap()
        .unwrap()
      let same = @publication_host.select_client_effect_composed_model_keyed_acquisition(
          prepared, graph,
        )
        .unwrap()
        .unwrap()
      assert_true(physical_equal(keyed, same))
      let compilation = @publication_host.issue_prepared_client_effect_compilation(
        prepared,
        request_program_module_manifests(),
        @publication_host.client_standard_values_sequence_limits(),
        1000,
        10000,
        100000,
        10000,
        100,
        infer=Some(graph),
        source_free_policy=None,
      ).unwrap()
      assert_true(
        physical_equal(
          @publication_host.client_effect_compilation_owner(compilation),
          prepared,
        ),
      )
      let (retained, retained_occurrence) = @publication_host.client_effect_compilation_infer_original(
        compilation,
      ).unwrap()
      assert_true(physical_equal(retained, graph))
      assert_true(
        @publication_host.client_infer_occurrence_matches_plan(
          retained_occurrence, graph,
        ),
      )
      let (stage, lookup_task, step) = @publication_host.client_keyed_acquisition_coordinates(
        keyed,
      ).unwrap()
      let effect_graph = @strategy.checked_effect_computation_graph(
        @publication_host.prepared_client_effect_computation_graph(prepared),
      )
      let port = @graph.graph_checked_source_lookup_port(
        effect_graph,
        @publication_host.client_keyed_acquisition_check(keyed),
      ).unwrap()
      assert_eq(port.consumer, lookup_task)
      assert_eq(
        @strategy.graph_stage_operation_task(effect_graph, stage, step),
        Some(lookup_task),
      )
      assert_eq(
        @publication_host.client_infer_plan_lookup_task(retained),
        Some(lookup_task),
      )
      assert_true(
        physical_equal(
          @publication_host.client_infer_plan_native_keyed_acquisition(retained).unwrap(),
          keyed,
        ),
      )
      let plan = @publication_host.client_effect_compilation_plan(compilation)
      guard @json.parse(
          @publication_host.client_task_executable_plan_wire(plan),
        )
        is Object(body) &&
        body["required_profiles"] is Array(profiles) else {
        fail("the issued Effect Plan must retain its required profiles")
      }
      assert_true(
        profiles.any(profile => {
          profile is Object(fields) &&
          fields.get("profile_id") is Some(String("actql-lookup/0.1")) &&
          fields.get("contract_cid") is Some(String(cid)) &&
          cid == @environment.compiler_lookup_barrier_contract_cid()
        }),
      )
      assert_false(@resources.return_preparation_body_borrow(borrow).unwrap())
      abort_request_preparation_after_cleanup(parent).unwrap()
      assert_eq(@resources.ledger_usage(ledger).held_bytes, 0L)
      assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
    }),
  )
}

///|
async test "keyed first Plan current loss refuses before constructors and keeps original failed Request cleanup" {
  for denied in [1, 2, 3] {
    let armed = Ref(false)
    let calls = Ref(0)
    let current = () => {
      if !armed.val {
        return true
      }
      calls.val += 1
      calls.val != denied
    }
    original_composed_keyed_consumer(
      native_transport=true,
      prepare_parent=Some((wire, environment) => {
        native_keyed_plan_test_parent(wire, environment, current)
      }),
      first_plan=Some((parent, input, prepared, profile) => {
        let borrow = borrow_request_effect_plan_input(parent, input).unwrap()
        let ledger = parent.ledger
        let occurrence = @publication_host.prepared_client_effect_infer_occurrence(
          prepared,
        ).unwrap()
        armed.val = true
        let refused = try {
          let _ = prepare_request_model_graph(
            parent,
            input,
            occurrence,
            effect_model_plan_execution(occurrence),
            request_program_module_contracts(),
            manifests=request_program_module_manifests(),
            compilation_limits=@publication_host.client_standard_pure_compilation_limits(),
            keyed_native_profile=Some(profile),
          )
          false
        } catch {
          _ => true
        }
        assert_true(refused)
        assert_true(parent.phase == EffectBodyFailed)
        assert_true(physical_equal(parent.compiled_effect.unwrap(), prepared))
        armed.val = false
        assert_false(@resources.return_preparation_body_borrow(borrow).unwrap())
        abort_request_preparation_after_cleanup(parent).unwrap()
        assert_eq(@resources.ledger_usage(ledger).held_bytes, 0L)
        assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
      }),
    )
  }
}

///|
async test "keyed original construction survives post-measurement current refusal until the same Request abort" {
  let armed = Ref(false)
  let selected : Ref[ClientRequestPreparation[Array[Int32]]?] = Ref(None)
  let current = () => {
    match selected.val {
      Some(parent) if armed.val =>
        !(parent.program_domain_compilation_inputs
        is Some(RequestModelGraphConstruction(_, _, _, _)))
      _ => true
    }
  }
  original_composed_keyed_consumer(
    native_transport=true,
    prepare_parent=Some((wire, environment) => {
      native_keyed_plan_test_parent(wire, environment, current)
    }),
    first_plan=Some((parent, input, prepared, profile) => {
      selected.val = Some(parent)
      let borrow = borrow_request_effect_plan_input(parent, input).unwrap()
      let ledger = parent.ledger
      let occurrence = @publication_host.prepared_client_effect_infer_occurrence(
        prepared,
      ).unwrap()
      armed.val = true
      let refused = try {
        let _ = prepare_request_model_graph(
          parent,
          input,
          occurrence,
          effect_model_plan_execution(occurrence),
          request_program_module_contracts(),
          manifests=request_program_module_manifests(),
          compilation_limits=@publication_host.client_standard_pure_compilation_limits(),
          keyed_native_profile=Some(profile),
        )
        false
      } catch {
        Preparation(Capacity(_)) => true
        _ => false
      }
      assert_true(refused)
      assert_true(parent.phase == EffectBodyFailed)
      assert_true(
        parent.program_domain_compilation_inputs
        is Some(RequestModelGraphConstruction(_, _, _, _)),
      )
      assert_true(physical_equal(parent.compiled_effect.unwrap(), prepared))
      armed.val = false
      assert_false(@resources.return_preparation_body_borrow(borrow).unwrap())
      abort_request_preparation_after_cleanup(parent).unwrap()
      assert_true(parent.program_domain_compilation_inputs is None)
      assert_eq(@resources.ledger_usage(ledger).held_bytes, 0L)
      assert_eq(@resources.ledger_usage(ledger).live_reservations, 0)
    }),
  )
}
