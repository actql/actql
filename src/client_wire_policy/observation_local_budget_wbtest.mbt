///|
test "observation transport spends the selected record and byte budgets in admission order" {
  let profile = host_observation_profile([])
  let admitted = (profile.select)(
    Some({
      ..observation_test_input(),
      limits: Some([
        { name: "recordBytes", value: 400.0, },
        { name: "queueBytes", value: 800.0, },
        { name: "queueRecords", value: 2.0, },
        { name: "requestRecords", value: 3.0, },
        { name: "segmentRecords", value: 2.0, },
        { name: "activeSegments", value: 1.0, },
      ]),
    }),
  ).unwrap()
  let local_budget = (profile.localBudget)(admitted)
  let extent = (local_budget.recordExtent)(16.0)
  assert_eq(extent, 400.0)
  assert_true((local_budget.fitsRecord)(extent))
  assert_false((local_budget.fitsRecord)(extent + 1.0))
  assert_true((local_budget.canQueue)(1.0, 400.0, extent))
  assert_false((local_budget.canQueue)(2.0, 400.0, extent))
  assert_false((local_budget.canQueue)(1.0, 401.0, extent))
  assert_true((local_budget.canRecordInSegment)(1.0))
  assert_false((local_budget.canRecordInSegment)(2.0))
  assert_true((local_budget.canRetainOperation)(2.0))
  assert_false((local_budget.canRetainOperation)(3.0))
  assert_true((local_budget.canStartSegment)(0.0))
  assert_false((local_budget.canStartSegment)(1.0))
  assert_eq((local_budget.nextSequence)(), 0.0)
  assert_eq((local_budget.nextSequence)(), 1.0)
  assert_eq(((profile.localBudget)(admitted).nextSequence)(), 0.0)
}
