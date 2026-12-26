///|
test "complete accounting DATA snapshot preserves declared order and exact Int64 values" {
  let ledger = create_ledger({
    planning_work: 31,
    attempts: 32,
    holdings: 33,
    transfer_bytes: 9007199254740993L,
    retained_bytes: 35L,
    execution_bytes: 36L,
  }).unwrap()
  // Independent observation DATA vector, not a valid report, lifecycle
  // transition or a claim that these counters came from physical work.
  ledger.usage = {
    planning_work: 41,
    attempts: 42,
    reserved_attempts: 43,
    holdings: 44,
    live_reservations: 45,
    live_delegations: 46,
    transferred_bytes: 9007199254740995L,
    uncertain_transfer_bytes: 48L,
    reserved_transfer_bytes: 49L,
    held_bytes: 50L,
    reserved_retention_bytes: 51L,
    reserved_execution_bytes: 52L,
    peak_retention_bytes: 9223372036854775807L,
  }
  let original = ledger_usage(ledger)
  let first = ledger_limits_usage_values(ledger)
  assert_eq(first, [
    31L, 32L, 33L, 9007199254740993L, 35L, 36L, 41L, 42L, 43L, 44L, 45L, 46L, 9007199254740995L,
    48L, 49L, 50L, 51L, 52L, 9223372036854775807L,
  ])
  first[3] = 0L
  first[18] = 0L
  let next = ledger_limits_usage_values(ledger)
  assert_eq(next[3], 9007199254740993L)
  assert_eq(next[18], 9223372036854775807L)
  assert_eq(ledger_usage(ledger), original)
  let attributes = (
    #|{"actql.resource.scope":"managed-run-ledger"
    #|"actql.resource.limit.planning_work":"31"
    #|"actql.resource.limit.attempts":"32"
    #|"actql.resource.limit.holdings":"33"
    #|"actql.resource.limit.transfer_bytes":"9007199254740993"
    #|"actql.resource.limit.retained_bytes":"35"
    #|"actql.resource.limit.execution_bytes":"36"
    #|"actql.resource.usage.planning":"41"
    #|"actql.resource.usage.attempts":"42"
    #|"actql.resource.usage.reserved_attempts":"43"
    #|"actql.resource.usage.holdings":"44"
    #|"actql.resource.usage.live_reservations":"45"
    #|"actql.resource.usage.live_delegations":"46"
    #|"actql.resource.usage.transferred":"9007199254740995"
    #|"actql.resource.usage.uncertain":"48"
    #|"actql.resource.usage.reserved_transfer":"49"
    #|"actql.resource.usage.held_bytes":"50"
    #|"actql.resource.usage.reserved_retention":"51"
    #|"actql.resource.usage.reserved_execution":"52"
    #|"actql.resource.usage.peak_retention":"9223372036854775807"}
  ).replace_all(old="\n", new=",")
  let limits = ledger_limits(ledger)
  assert_eq(
    ledger_resource_observation_json(limits, original),
    Some(attributes),
  )
  assert_eq(ledger_usage(ledger), original)
  ledger.usage = { ..original, reserved_attempts: -1, }
  assert_eq(
    ledger_resource_observation_json(limits, ledger_usage(ledger)),
    None,
  )
  assert_eq(
    ledger_resource_observation_json(limits, original),
    Some(attributes),
  )
}
