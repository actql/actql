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
    pending: () => calls.val < 2,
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

  for consumer in ["completion", "failure", "close"] {
    let writes = Ref(0)
    let attempts = Ref(0)
    let journal : ClientSavedResultJournal[Unit, Unit, String, String] = {
      read_original: _ => abort("Terminal recovery cannot open a Result read"),
      compare_exchange: (_, _) => {
        writes.val += 1
        OutcomeUnknown(Some("original attempt"), Some("lost terminal reply"))
      },
      read_attempt: (attempt, _, confirm) => {
        assert_eq(attempt, "original attempt")
        attempts.val += 1
        if attempts.val == 1 {
          Err(SavedResultStorageFailure("Read could not return"))
        } else {
          Ok(
            confirm({ original: SavedResultWriteOriginal([None]), stamp: None, }),
          )
        }
      },
    }
    let plan : ClientJournalPhysicalWritePlan = {
      guards: [],
      mutations: [
        {
          target: { namespace_name: "delivery", key: "attempt", },
          expected_revision: Some(0L),
          body: b"failed",
        },
      ],
      exact_replacement: None,
    }
    let (pending, write) = bind_saved_result_terminal_write(
      journal,
      "attempt",
      (),
      None,
      plan,
    )
    let cleanup : ClientSavedResultTerminalCleanup[Unit, String] = {
      retry: () => write().map(_ => ()),
      pending,
    }
    guard cleanup.retry_write()
      is Err(
        SavedResultCommitUnknown(
          SavedResultTerminalWrite,
          "attempt",
          Some("lost terminal reply"),
        ) as unknown,
      ) else {
      fail("The initial terminal Write must remain uncertain")
    }
    assert_true(pending())
    match consumer {
      "completion" => {
        let retained : ClientSavedResultTerminalCleanup[
          SavedResultCompletion,
          String,
        ] = {
          retry: () => {
            write().map(_ => {
              abort("The changed terminal cannot confirm completion")
            })
          },
          pending,
        }
        assert_true(
          finish_client_saved_result_read(
            Err(SavedResultCompletionUnrecorded(unknown, None, retained)),
          )
          is Err(
            SavedResultCommitUnknown(
              SavedResultTerminalWrite,
              "attempt",
              Some("lost terminal reply"),
            ),
          ),
        )
      }
      "failure" => {
        let failed = Err(
          SavedResultFailureUnrecorded(primary, unknown, Some(cleanup)),
        )
        assert_true(
          finish_client_saved_result_read(failed)
          is Err(
            SavedResultFailureUnrecorded(
              SavedResultSinkWriteFailure("original sink failure"),
              SavedResultCommitUnknown(
                SavedResultTerminalWrite,
                "attempt",
                Some("lost terminal reply"),
              ),
              None,
            ),
          ),
        )
      }
      _ => assert_true(cleanup.release())
    }
    assert_false(pending())
    assert_true(cleanup.release())
    assert_eq((writes.val, attempts.val), (1, 2))
  }
}
