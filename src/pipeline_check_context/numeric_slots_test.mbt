///|
test "numeric slots retain exact demand and add contracts only to owning stages" {
  let profiles = resolution_profiles(
    operation_order_fixture(
      "[{\"derive\":{\"x\":\"concat($p, to_string($n))\"}},{\"group\":{\"by\":[\"id\"],\"aggregates\":{\"a\":{\"fn\":\"sum\",\"field\":\"id\",\"filter\":\"FALSE\"},\"b\":{\"fn\":\"avg\",\"field\":\"id\",\"distinct\":true}}}}]",
    ),
  )
  let index = @pipeline_check_context.index_program_operation_resolutions(
    profiles, 10000000, 100,
  ).unwrap()
  let requirements = @pipeline_check_context.operation_resolution_requirements(
    index,
  )
  let profile = numeric_profile_fixture()
  let slots = @pipeline_check_context.prepare_program_numeric_slots(
    requirements, profile, 10000000, 100,
  ).unwrap()
  assert_eq(@pipeline_check_context.numeric_slot_count(slots), 6)
  assert_true(
    physical_equal(
      @pipeline_check_context.numeric_slots_requirements(slots),
      requirements,
    ),
  )
  for i in 0..<@pipeline_check_context.numeric_slot_count(slots) {
    let slot = @pipeline_check_context.numeric_slot_at(slots, i).unwrap()
    assert_true(physical_equal(slot.profile, profile))
    assert_true(
      physical_equal(
        slot.call,
        @relation.aggregate_for_validation(slot.group, slot.site.index).unwrap(),
      ),
    )
    assert_eq(slot.step.input, Some(slot.input))
  }
  assert_true(
    @pipeline_check_context.close_program_operations(index, 10000000, 100)
    is Err(IncompleteResolution(_)),
  )
  let work = @pipeline_check_context.numeric_slots_work(slots)
  assert_true(
    @pipeline_check_context.prepare_program_numeric_slots(
      requirements, profile, work, 6,
    )
    is Ok(_),
  )
  assert_true(
    @pipeline_check_context.prepare_program_numeric_slots(
      requirements,
      profile,
      work - 1,
      6,
    )
    is Err(BudgetExceeded),
  )
  assert_true(
    @pipeline_check_context.prepare_program_numeric_slots(
      requirements, profile, work, 5,
    )
    is Err(BudgetExceeded),
  )
  assert_true(@pipeline_check_context.numeric_slot_at(slots, -1) is None)
  let linked = @pipeline_check_context.link_program_numeric_slots(
    index, slots, 10000000, 6,
  ).unwrap()
  assert_eq(
    @pipeline_check_context.operation_resolution_unresolved_count(linked),
    @pipeline_check_context.operation_resolution_unresolved_count(index) - 6,
  )
  for i in 0..<@pipeline_check_context.numeric_slot_count(slots) {
    let slot = @pipeline_check_context.numeric_slot_at(slots, i).unwrap()
    assert_true(
      @pipeline_check_context.operation_resolution_at(
        index,
        slot.requirement_index,
      )
      is Some(Unresolved),
    )
    guard @pipeline_check_context.operation_resolution_at(
        linked,
        slot.requirement_index,
      )
      is Some(Execution(GroupExecution(check))) &&
      check.rule is CaptureNumericObservation(retained) else {
      fail("missing numeric capture obligation")
    }
    assert_true(physical_equal(retained, slot))
    assert_true(physical_equal(check.site, slot.site))
    assert_eq(check.input, slot.input)
    assert_eq(
      @pipeline_check_context.operation_execution_phase(GroupExecution(check)),
      BeforeOperationOutput,
    )
    assert_eq(
      @pipeline_check_context.operation_execution_failure(GroupExecution(check)),
      RejectOperationOutput,
    )
  }
  let linked_work = @pipeline_check_context.operation_resolution_work(linked)
  assert_true(
    @pipeline_check_context.link_program_numeric_slots(
      index, slots, linked_work, 6,
    )
    is Ok(_),
  )
  assert_true(
    @pipeline_check_context.link_program_numeric_slots(
      index,
      slots,
      linked_work - 1,
      6,
    )
    is Err(BudgetExceeded),
  )
  assert_true(
    @pipeline_check_context.link_program_numeric_slots(
      index, slots, linked_work, 5,
    )
    is Err(BudgetExceeded),
  )
  assert_true(
    @pipeline_check_context.link_program_numeric_slots(
      linked, slots, 10000000, 6,
    )
    is Err(ForeignOccurrence(_)),
  )
  let other_profiles = resolution_profiles(
    operation_order_fixture(
      "[{\"derive\":{\"x\":\"concat($p, to_string($n))\"}}]",
    ),
  )
  let other_index = @pipeline_check_context.index_program_operation_resolutions(
    other_profiles, 10000000, 100,
  ).unwrap()
  let foreign_slots = @pipeline_check_context.prepare_program_numeric_slots(
    @pipeline_check_context.operation_resolution_requirements(other_index),
    profile,
    10000000,
    100,
  ).unwrap()
  // Even an empty foreign inventory cannot discharge this owner's obligations.
  assert_true(
    @pipeline_check_context.link_program_numeric_slots(
      index, foreign_slots, 10000000, 6,
    )
    is Err(ForeignOccurrence(_)),
  )
  let identity = @pipeline_check_context.expression_closure_identity(
    @pipeline_check_context.operation_requirements_expressions(requirements),
  )
  let limits : @pipeline_check_context.CoreContractLimits = {
    max_work: 10000000,
    max_roots: 1000,
    max_bodies: 100,
    max_edges: 1000,
  }
  let base = @pipeline_check_context.collect_core_contracts(identity, limits).unwrap()
  let contracts = @pipeline_check_context.collect_core_contracts(
    identity,
    limits,
    numeric_slots=Some(slots),
  ).unwrap()
  assert_true(
    physical_equal(
      @pipeline_check_context.core_contract_numeric_slots(contracts).unwrap(),
      slots,
    ),
  )
  assert_eq(
    @pipeline_check_context.core_contract_body_count(contracts),
    @pipeline_check_context.core_contract_body_count(base) + 6,
  )
  let mut roots = 0
  for i in 0..<@pipeline_check_context.core_contract_root_count(contracts) {
    let root = @pipeline_check_context.core_contract_root_at(contracts, i).unwrap()
    if root.site is NumericAggregateProfile(stage, visit, _, _) {
      roots += 1
      assert_eq(
        @pipeline_check_context.program_identity_producer_is_local(
          identity, stage, visit,
        ),
        Some(true),
      )
      assert_eq(
        @pipeline_check_context.core_contract_cid(root.body),
        @numeric.cid(profile),
      )
    }
  }
  // Two local visits own two calls each; the imported visit adds no local root.
  assert_eq(roots, 4)
  let (total_work, _) = @pipeline_check_context.core_contract_usage(contracts)
  assert_true(
    @pipeline_check_context.collect_core_contracts(
      identity,
      { ..limits, max_work: total_work, },
      numeric_slots=Some(slots),
    )
    is Ok(_),
  )
  assert_true(
    @pipeline_check_context.collect_core_contracts(
      identity,
      { ..limits, max_work: total_work - 1, },
      numeric_slots=Some(slots),
    )
    is Err(BudgetExceeded),
  )
  let (other, _, _) = prepared_identity_fixture()
  assert_true(
    @pipeline_check_context.collect_core_contracts(
      other,
      limits,
      numeric_slots=Some(slots),
    )
    is Err(ForeignNumericSlots),
  )
}
