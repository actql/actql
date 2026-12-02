///|
test "Node Saved returns the charged submitted parser scratch to its original funder" {
  let stages = []
  let fund : ClientNodeJournalDecodeFunding = (
    stage,
    bytes,
    low,
    high,
    nodes,
    depth,
  ) => {
    stages.push((stage, bytes, low, high, nodes, depth))
    true
  }
  let retained = @publication_host.SubmittedJournalRetained(
    1500000, 1310000L, 8, 3,
  )
  client_fund_node_submitted_journal_decode(retained, fund).unwrap()
  assert_eq(stages, [("retained", 1500000, 1310000.0, 0.0, 8, 3)])
  assert_true(
    client_fund_node_submitted_journal_decode(
      retained,
      fund,
      current=Some(() => false),
    )
    is Err(@publication_host.CustodyLost),
  )
  assert_eq(stages.length(), 1)
}
