///|
test "terminal Result retry requires the original streaming head and absent terminal contracts" {
  let namespace_name = @publication.PUBLICATION_STORE_DELIVERY_HEAD_NAMESPACE
  let head : ClientJournalPhysicalRow = {
    key: "attempt",
    revision: 0L,
    body: b"streaming",
  }
  let receipt : ClientJournalPhysicalRow = {
    key: "receipt",
    revision: 0L,
    body: b"receipt bytes",
  }
  let record : ClientJournalPhysicalRow = {
    key: "record",
    revision: 0L,
    body: b"terminal record",
  }
  let plan : ClientJournalPhysicalWritePlan = {
    guards: [{ namespace_name, row: head, }],
    mutations: [
      {
        target: {
          namespace_name: @publication.PUBLICATION_STORE_CONTRACT_NAMESPACE,
          key: receipt.key,
        },
        expected_revision: None,
        body: receipt.body,
      },
      {
        target: {
          namespace_name: @publication.PUBLICATION_STORE_CONTRACT_NAMESPACE,
          key: record.key,
        },
        expected_revision: None,
        body: record.body,
      },
      {
        target: { namespace_name, key: head.key, },
        expected_revision: Some(head.revision),
        body: b"succeeded",
      },
    ],
    exact_replacement: None,
  }
  assert_true(
    matches_saved_result_terminal_predecessor(plan, [None, None, Some(head)]),
  )
  assert_false(
    matches_saved_result_terminal_predecessor(plan, [
      Some(receipt),
      None,
      Some(head),
    ]),
  )
  assert_false(
    matches_saved_result_terminal_predecessor(plan, [
      None,
      Some(record),
      Some(head),
    ]),
  )
  assert_false(
    matches_saved_result_terminal_predecessor(plan, [None, None, None]),
  )
  assert_false(
    matches_saved_result_terminal_predecessor(plan, [
      None,
      None,
      Some({ ..head, key: "other attempt", }),
    ]),
  )
  assert_false(
    matches_saved_result_terminal_predecessor(plan, [
      None,
      None,
      Some({ ..head, body: b"substituted", }),
    ]),
  )
  assert_false(
    matches_saved_result_terminal_predecessor(plan, [
      None,
      None,
      Some({ ..head, revision: 1L, }),
    ]),
  )
}
