///|
// Actual Request parent, JSON/Program and Parameter Source on one capacity.
// Borrowed input/callback backing is explicit component setup, not an ordinary
// Host first-entry supplier or a successful checked Program/Plan claim.
fn registration_parent_fixture(
  current~ : () -> Bool = () => true,
  text~ : String = request_check_wire,
  environment~ : @checked.CheckEnvironment? = None,
  effect_limits~ : @publication_host.ClientEffectComputationLimits? = None,
  supplied~ : @decode.Cursor? = None,
  source_catalog~ : @checked.PreparedSourceCatalog? = None,
  computation_limits~ : (
    @publication_host.ClientProgramPreparationLimits,
    @publication_host.ClientEffectComputationLimits,
  )? = None,
  initial_limits~ : @resources.LedgerLimits? = None,
  intent_wire~ : String? = None,
  original_parent~ : (ClientRequestPreparation[Array[Int32]], Array[Int32])? = None,
  captured_document~ : Bool = false,
) -> (
  ClientRequestPreparation[Array[Int32]],
  ClientProgramCheckPreparation[Array[Int32], Unit],
  @stages.Source,
  Array[Int32],
) raise {
  let (parent, input) = match original_parent {
    Some(original) => original
    None => {
      let input = [1]
      let parent = begin_request_preparation(
        request_parent_fixture(input, current~, initial_limits~),
        input,
        client_local_resource_policy(),
      ).unwrap()
      (parent, input)
    }
  }
  if intent_wire is Some(original) {
    reserve_request_snapshot(
      parent,
      input,
      original.length().to_int64(),
      original.length().to_int64(),
    ).unwrap()
    prepare_request_submitted_intent(
      parent,
      input,
      request_native_test_value(original),
      native_json_reader,
    ).unwrap()
    |> ignore
    finish_request_submitted_intent(parent, input).unwrap()
  }
  let limits = if captured_document {
    reserve_request_snapshot(parent, input, text.length().to_int64(), 1L).unwrap()
    request_default_program_preparation_limits(parent, input)
  } else {
    @publication_host.client_standard_program_preparation_limits()
  }
  request_check_source(parent, input, text~, limits~) |> ignore
  let limits = limits.checking
  let selected_environment = match environment {
    Some(original) => original
    None => catalog_domain_environment()
  }
  let owner = match computation_limits {
    Some((program_limits, selected_effect_limits)) =>
      prepare_request_computation_check_preparation(
        parent,
        input,
        selected_environment,
        supplied,
        [],
        program_limits,
        selected_effect_limits,
        source_catalog~,
      ).unwrap()
    None =>
      match effect_limits {
        None =>
          prepare_request_program_check_preparation(
            parent,
            input,
            selected_environment,
            supplied,
            [],
            limits,
          ).unwrap()
        Some(selected) =>
          prepare_request_effect_check_preparation(
            parent,
            input,
            selected_environment,
            supplied,
            [],
            selected,
          ).unwrap()
      }
  }
  let source = owner.arguments.unwrap().source_preparation.unwrap()
  prepare_program_check_input(owner)
  prepare_program_check_prelude(owner) |> ignore
  prepare_program_check_registry(owner) |> ignore
  prepare_program_check_contents(owner).0.unwrap() |> ignore
  prepare_program_check_references(owner) |> ignore
  prepare_program_check_policies(owner) |> ignore
  prepare_program_check_values(owner) |> ignore
  prepare_program_check_views(owner) |> ignore
  prepare_program_check_carriers(owner) |> ignore
  prepare_program_check_requests(owner) |> ignore
  reconcile_program_check_requests(owner)
  (parent, owner, source, input)
}

///|
test "a structured unresolved order discloses only the original visible Source" {
  let declaration = pure_provider_declaration()
  let environment = pure_provider_environment(declaration)
  let view = declaration.views[0]
  let text =
    #|{"version":"actql/0.1","id":"keyless_order","stages":[{"id":"scan","inputs":{"remote":{"connector":"pure-provider","resource":"records"}},"steps":[{"sort":[{"field":"id","dir":"asc","nulls":"last"}],"as":"ordered"},{"take":{"count":1,"offset":0},"as":"picked"}],"results":{"rows":{"from":"picked","fields":["id"]}}}],"results":{"answer":{"from":{"stage":"scan","result":"rows"}}}}
  let (parent, child, _, _) = registration_parent_fixture(
    text~,
    environment=Some(environment),
  )
  guard finish_program_check_preparation(child) is @checked.Rejected(diagnostic) else {
    fail("expected a rejected order")
  }
  guard @checked.diagnostic_cause(diagnostic) is Source(issue) else {
    fail("expected the original Source diagnostic")
  }
  assert_true(@checked.source_diagnostic_is_unresolved_order(issue))
  let visible = (connector, resource, name, cid) => {
    "connector://\{connector}/\{resource}#\{name}" == view.source_ref &&
    cid == view.view_cid
  }
  assert_true(
    original_checked_input_visible(parent, Some(visible), structured_order=true),
  )
  assert_false(original_checked_input_visible(parent, Some(visible)))
  assert_false(
    original_checked_input_visible(parent, None, structured_order=true),
  )
  assert_false(
    original_checked_input_visible(
      parent,
      Some((_, _, _, cid) => cid != view.view_cid),
      structured_order=true,
    ),
  )
  clear_program_check_preparation(child)
  abort_request_preparation_after_cleanup(parent).unwrap()
}

///|
test "original Request parent funds Source entry across both one-byte-short boundaries and preserves transferred custody" {
  assert_eq(program_check_source_entry_bytes, 2208L)
  assert_eq(program_check_source_retained_bytes, 1200L)
  for retention in [true, false] {
    let (parent, owner, source, input) = registration_parent_fixture()
    assert_true(physical_equal(owner.capacity, parent.capacity))
    let original = owner.check_registry.unwrap()
    let before = @resources.preparation_capacity_working_extents(
      parent.capacity,
      input,
    ).unwrap()
    let limits = @resources.ledger_limits(parent.ledger)
    let blocker = @resources.reserve_capacity(
      parent.ledger,
      if retention {
        limits.retained_bytes - before.0 - 2208L + 1L
      } else {
        0L
      },
      if retention {
        0L
      } else {
        limits.execution_bytes - before.1 - 2208L + 1L
      },
    ).unwrap()
    let result = Ok(prepare_program_check_source_registration(owner, source)) catch {
      issue => Err(issue)
    }
    assert_true(
      if retention {
        result is Err(Capacity(Resource(RetentionLimit)))
      } else {
        result is Err(Capacity(Resource(ExecutionLimit)))
      },
    )
    assert_true(owner.phase == SourceRegistrationQuoted)
    assert_true(owner.source_registration is None)
    assert_true(physical_equal(owner.registration_source.unwrap(), source))
    assert_true(
      @checked.parsed_check_registry_remaining_work(original) is Ok(_),
    )
    assert_eq(
      @resources.preparation_capacity_working_extents(parent.capacity, input),
      Ok(before),
    )
    @resources.settle_capacity(parent.ledger, blocker).unwrap()
    prepare_program_check_source_registration(owner, source)
    assert_eq(
      @resources.preparation_capacity_working_extents(parent.capacity, input),
      Ok((before.0 + 2208L, before.1 + 2208L)),
    )
    assert_true(
      @checked.parsed_check_registry_remaining_work(original)
      is Err(AlreadyConsumed),
    )
    let prepared = owner.source_registration.unwrap()
    let read = @checked.parsed_source_registration_read(prepared)
    assert_eq(@context.source_registration_phase(read), RegistrationCollect)
    assert_eq(@context.source_registration_collection_work(read), 0)
    assert_true(
      (Ok(prepare_program_check_source_registration(owner, source)) catch {
        issue => Err(issue)
      })
      is Err(WrongPhase),
    )
    assert_true(
      (Ok(take_program_check_registry(owner)) catch { issue => Err(issue) })
      is Err(WrongPhase),
    )
    reconcile_program_check_source_registration(owner)
    let held = @resources.preparation_capacity_working_extents(
      parent.capacity,
      input,
    ).unwrap()
    assert_eq(held, (before.0 + 1200L, before.1 + 1200L))
    assert_true(
      physical_equal(take_program_check_source_registration(owner), prepared),
    )
    clear_program_check_preparation(owner)
    assert_eq(@context.source_registration_phase(read), RegistrationCollect)
    assert_true(
      abort_request_preparation_after_cleanup(parent) is Err(WrongPhase),
    )
    assert_true(
      (Ok(take_program_check_source_registration(owner)) catch {
        issue => Err(issue)
      })
      is Err(WrongPhase),
    )
    assert_eq(
      @resources.preparation_capacity_working_extents(parent.capacity, input),
      Ok(held),
    )
    assert_true(
      @resources.begin_preparation_phase_work64(
        parent.capacity,
        input,
        @resources.ParameterSourceConstruction,
        0L,
      )
      is Err(AlreadyClaimed),
    )
    @context.clear_source_registration(read)
    assert_true(
      @resources.abort_preparation_capacity_after_cleanup(
        parent.capacity,
        input,
      ).unwrap(),
    )
    preparation_initial_cleanup(parent.initial).unwrap()
  }
}

///|
test "Source entry observes original current once and blocks synchronous retirement or duplicate construction" {
  let calls = Ref(0)
  let flags = Ref(0)
  let action : Ref[(() -> Unit)?] = Ref(None)
  let (parent, owner, source, _) = registration_parent_fixture(current=() => {
    calls.val += 1
    if action.val is Some(run) {
      run()
    }
    true
  })
  action.val = Some(() => {
    if (Ok(clear_program_check_preparation(owner)) catch {
        issue => Err(issue)
      })
      is Err(WrongPhase) {
      flags.val += 1
    }
    if (Ok(prepare_program_check_source_registration(owner, source)) catch {
        issue => Err(issue)
      })
      is Err(WrongPhase) {
      flags.val += 2
    }
    if (Ok(take_program_check_source_registration(owner)) catch {
        issue => Err(issue)
      })
      is Err(WrongPhase) {
      flags.val += 4
    }
  })
  let before = calls.val
  prepare_program_check_source_registration(owner, source)
  action.val = None
  assert_eq(calls.val - before, 1)
  assert_eq(flags.val, 7)
  let read = @checked.parsed_source_registration_read(
    owner.source_registration.unwrap(),
  )
  clear_program_check_preparation(owner)
  assert_eq(@context.source_registration_phase(read), RegistrationRetired)
  abort_request_preparation_after_cleanup(parent).unwrap()
}

///|
test "stopping current refuses Source entry before registry consumption and does not refund prior work" {
  let stop = Ref(false)
  let calls = Ref(0)
  let (parent, owner, source, input) = registration_parent_fixture(current=() => {
    calls.val += 1
    !stop.val
  })
  let original = owner.check_registry.unwrap()
  let before = @resources.preparation_capacity_working_extents(
    parent.capacity,
    input,
  ).unwrap()
  let observed = calls.val
  stop.val = true
  assert_true(
    (Ok(prepare_program_check_source_registration(owner, source)) catch {
      issue => Err(issue)
    })
    is Err(Capacity(Resource(ClosedReservation))),
  )
  assert_eq(calls.val - observed, 1)
  assert_true(owner.source_registration is None)
  assert_true(@checked.parsed_check_registry_remaining_work(original) is Ok(_))
  assert_eq(
    @resources.preparation_capacity_working_extents(parent.capacity, input),
    Ok(before),
  )
  assert_true(
    @resources.begin_preparation_phase_work64(
      parent.capacity,
      input,
      @resources.ParameterSourceConstruction,
      0L,
    )
    is Err(AlreadyClaimed),
  )
  clear_program_check_preparation(owner)
  abort_request_preparation_after_cleanup(parent).unwrap()
}

///|
test "foreign Source cannot use funded entry as a fallback declaration reader" {
  let (parent, owner, _, _) = registration_parent_fixture()
  let foreign = @stages.prepare(catalog_current_program(), {
    max_parameters: 1,
    max_nodes: 1,
    max_depth: 1,
    max_text_bytes: 1,
  }).unwrap()
  assert_true(
    (Ok(prepare_program_check_source_registration(owner, foreign)) catch {
      issue => Err(issue)
    })
    is Err(SourceRegistration(SourceNotRetained)),
  )
  assert_true(owner.phase == Failed)
  assert_true(owner.source_registration is None)
  assert_true(
    @checked.parsed_check_registry_remaining_work(owner.check_registry.unwrap())
    is Err(AlreadyConsumed),
  )
  clear_program_check_preparation(owner)
  abort_request_preparation_after_cleanup(parent).unwrap()
}
