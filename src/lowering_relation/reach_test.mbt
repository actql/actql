///|
test "Reach lowering retains original operation and selector port" {
  let owner = graph_current_owner(
    "[{\"from\":\"g\",\"reach\":{\"start\":{\"from\":\"selected\",\"id\":\"key\"},\"direction\":\"both\",\"max_depth\":3}}]",
    true,
  )
  let node = @lowering_relation.node_at(
    @lowering_relation.bound_preparation(owner),
    0,
  ).unwrap()
  assert_eq(@lowering_relation.operation(node), "SGA.reachable")
  assert_eq(
    @lowering_relation.node_input_target(node, 0),
    Some(@pipeline.Input(0)),
  )
  assert_eq(
    @lowering_relation.node_input_target(node, 1),
    Some(@pipeline.Input(1)),
  )
  assert_true(@lowering_relation.node_supports_selected_managed_execution(node))
  let sequence = @lowering_relation.prepare_sequence(owner, sequence_limits()).unwrap()
  let writer = @encode.writer(20000, 2000, 100)
  @lowering_relation.emit_sequence_steps(sequence, writer)
  assert_eq(
    @encode.finish(writer),
    "[{\"id\":\"reach_0\",\"in\":[\"input_0\",\"input_1\"],\"op\":\"SGA.reachable\",\"params\":{\"start\":{\"input_port\":1,\"id\":\"key\"},\"direction\":\"both\",\"max_depth\":3}}]",
  )
}

///|
test "Reach identity selector lowers without an invented Relation input" {
  let identity = graph_match_identity(2)
  let owner = graph_current_owner(
    "[{\"from\":\"g\",\"reach\":{\"start\":{\"ids\":[" +
    identity +
    "]},\"direction\":\"out\",\"max_depth\":1}}]",
    false,
  )
  let node = @lowering_relation.node_at(
    @lowering_relation.bound_preparation(owner),
    0,
  ).unwrap()
  assert_eq(@lowering_relation.operation(node), "SGA.reachable")
  assert_eq(@lowering_relation.node_input_count(node), 1)
  assert_eq(
    @lowering_relation.node_input_target(node, 0),
    Some(@pipeline.Input(0)),
  )
  assert_true(@lowering_relation.node_supports_selected_managed_execution(node))
  let sequence = @lowering_relation.prepare_sequence(owner, sequence_limits()).unwrap()
  let writer = @encode.writer(20000, 2000, 100)
  @lowering_relation.emit_sequence_steps(sequence, writer)
  assert_eq(
    @encode.finish(writer),
    "[{\"id\":\"reach_0\",\"in\":[\"input_0\"],\"op\":\"SGA.reachable\",\"params\":{\"start\":{\"ids\":[{\"$json\":" +
    identity +
    "}]},\"direction\":\"out\",\"max_depth\":1}}]",
  )
}
