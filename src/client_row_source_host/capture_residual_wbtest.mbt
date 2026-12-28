///|
test "measured query key workspace follows the original rows and key width" {
  assert_eq(row_query_key_workspace_entries(101, 1, 10000), Some(10000))
  assert_eq(row_query_key_workspace_entries(10000, 1, 10000), Some(20001))
  assert_eq(row_query_key_workspace_entries(10001, 2, 10000), Some(30005))
  assert_eq(row_query_key_workspace_entries(10001, 0, 10000), Some(10000))
  assert_true(row_query_key_workspace_entries(2147483647, 2, 10000) is None)
}
