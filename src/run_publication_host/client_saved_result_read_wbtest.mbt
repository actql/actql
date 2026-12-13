///|
test "terminal Result retry requires its exact original streaming head and immutable rows" {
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
        target: { namespace_name, key: head.key, },
        expected_revision: Some(head.revision),
        body: b"succeeded",
      },
    ],
    exact_replacement: None,
  }
  assert_true(
    matches_saved_result_terminal_predecessor(plan, [None, Some(head)]),
  )
  assert_true(
    matches_saved_result_terminal_predecessor(plan, [Some(receipt), Some(head)]),
  )
  assert_false(matches_saved_result_terminal_predecessor(plan, [None, None]))
  assert_false(
    matches_saved_result_terminal_predecessor(plan, [
      None,
      Some({ ..head, body: b"substituted", }),
    ]),
  )
  assert_false(
    matches_saved_result_terminal_predecessor(plan, [
      None,
      Some({ ..head, revision: 1L, }),
    ]),
  )
  assert_false(
    matches_saved_result_terminal_predecessor(plan, [
      Some({ ..receipt, body: b"mismatched receipt", }),
      Some(head),
    ]),
  )
}
