///|
test "Host estimate constructor copies mutable input inventories" {
  let policy = @json.parse(
    (
      #|{"policy":"estimatedLatency","candidates":{"nativeQuery":{"inputConditions":{"requirementCid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","source":{"database":"db","schema":"main","table":"records","sourceRef":"source"}},"unit":"milliseconds","basis":"test","estimates":[{"workSlots":[0,1],"milliseconds":12}],"quantities":{"transferBytes":137,"retainedBytes":null,"moneyUnits":null}}}}
    ),
  )
  let estimate = check_installed_duckdb_planning(policy).unwrap().native.unwrap().estimate
  guard policy is Object(fields) else { fail("policy data") }
  fields["candidates"] = Json::empty_object()
  assert_eq(estimate.estimates[0].work_slots, [0, 1])
  assert_eq(estimate.estimates[0].milliseconds, Some(12L))
  assert_eq(estimate.quantities.transfer_bytes, Some(137L))
}

///|
test "selection diagnostics snapshot estimates independently of later mutations" {
  let estimate : ClientDuckDBAcquisitionEstimate = {
    estimates: [{ work_slots: [0, 1], milliseconds: Some(12L), }],
    quantities: {
      transfer_bytes: Some(137L),
      retained_bytes: None,
      money_units: None,
    },
  }
  let snapshot = client_duckdb_estimate_json(estimate)
  let before = snapshot.stringify()
  estimate.estimates[0].work_slots[0] = 8
  estimate.estimates.push({ work_slots: [2], milliseconds: Some(99L), })
  assert_eq(snapshot.stringify(), before)
  assert_true(client_duckdb_estimate_json(estimate).stringify() != before)
}
