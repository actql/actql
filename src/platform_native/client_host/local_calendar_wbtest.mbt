///|
test "Calendar bounds come from the adopted Host and preserve a zero transition limit" {
  let host = b"{\"version\":\"actql-host/0.1\",\"calendar\":{\"max_bytes\":1000,\"max_nodes\":100,\"max_depth\":8,\"max_zones\":1,\"max_transitions\":0,\"max_selection_work\":10000}}"
  let policy = native_local_calendar_policy(host, (_, _) => true).unwrap()
  assert_eq(policy.table.max_bytes, 1000)
  assert_eq(policy.table.max_transitions, 0)
  assert_eq(policy.max_selection_work, 10000)
  assert_true(
    native_local_calendar_policy(host, (_, _) => false)
    is Err(ConfigurationLimit),
  )
  assert_true(
    native_local_calendar_policy(b"{\"version\":\"actql-host/0.1\"}", (_, _) => {
      true
    })
    is Err(InvalidInput),
  )
}
