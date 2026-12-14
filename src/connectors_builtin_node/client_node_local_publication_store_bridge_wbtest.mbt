///|
test "combined publication accepts Transfer holdings alongside Content and private evidence" {
  assert_true(client_node_admits_physical_holding_namespace("remote-transfer"))
  assert_true(client_node_admits_physical_holding_namespace("content"))
  assert_true(
    client_node_admits_physical_holding_namespace("publication-private"),
  )
  assert_false(client_node_admits_physical_holding_namespace("effect-capture"))
  assert_false(client_node_admits_physical_holding_namespace("effect-source"))
  assert_false(
    client_node_admits_physical_holding_namespace("local-continuation-private"),
  )
}
