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

///|
async test "a lost terminal failure reply keeps the primary failure through recovery and close" {
  let calls = Ref(0)
  let original : ClientSavedResultTerminalCleanup[Unit, String] = {
    retry: () => {
      calls.val += 1
      if calls.val == 1 {
        Err(SavedResultStorageFailure("terminal observation pending"))
      } else {
        Ok(())
      }
    },
  }
  let primary : ClientSavedResultReadIssue[String] = SavedResultSinkWriteFailure(
    "original sink failure",
  )
  let initial = Err(
    SavedResultFailureUnrecorded(
      primary,
      SavedResultCommitUnknown(
        SavedResultTerminalWrite,
        "attempt",
        Some("lost reply"),
      ),
      Some(original),
    ),
  )
  guard finish_client_saved_result_read(initial)
    is Err(
      SavedResultFailureUnrecorded(
        SavedResultSinkWriteFailure("original sink failure"),
        SavedResultStorageFailure("terminal observation pending"),
        Some(pending),
      ),
    ) &&
    physical_equal(original, pending) else {
    fail("The original sink failure and terminal cleanup must stay together")
  }
  assert_eq(calls.val, 1)
  assert_true(pending.release())
  assert_eq(calls.val, 2)
}
