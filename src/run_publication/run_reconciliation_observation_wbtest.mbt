///|
test "combined reconciliation only observes the action of the same retained Run generation" {
  let (definition, _, _, _, state_wire) = inspect_fixture()
  let running = decode_run_state_wire(@moonjson.parse(state_wire)).unwrap()
  assert_eq(
    select_run_reconciliation_observation(running, definition, 0L).unwrap(),
    NoReconciliationObservation,
  )
  let unknown = state_wire.replace(
    old="\"running\"",
    new="\"needs_reconciliation\"",
  )
  for
    (action, expected) in [
      (
        "\"kind\":\"reconcile_run\",\"reason\":\"execution_unknown\"",
        ObserveOriginalPhysicalStop,
      ),
      (
        "\"kind\":\"reconcile\",\"effects\":[\"original-effect\"]",
        ObserveRecordedEffectOutcome,
      ),
    ] {
    let wire = unknown.replace(old="\"kind\":\"none\"", new=action)
    let state = decode_run_state_wire(@moonjson.parse(wire)).unwrap()
    assert_eq(
      select_run_reconciliation_observation(state, definition, 0L).unwrap(),
      expected,
    )
    assert_true(
      select_run_reconciliation_observation(state, definition, 1L)
      is Err(RunStateContractMismatch),
    )
    let foreign = wire.replace(
      old="\"run_id\":\"original\"",
      new="\"run_id\":\"foreign\"",
    )
    let foreign_state = decode_run_state_wire(@moonjson.parse(foreign)).unwrap()
    assert_true(
      select_run_reconciliation_observation(foreign_state, definition, 0L)
      is Err(RunStateContractMismatch),
    )
  }
}
