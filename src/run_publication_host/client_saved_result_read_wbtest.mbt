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

///|
async test "lost Result START reply never resumes delivery after original readback" {
  let target : ClientJournalPhysicalKey = {
    namespace_name: @publication.PUBLICATION_STORE_DELIVERY_HEAD_NAMESPACE,
    key: "original head",
  }
  let plan : ClientJournalPhysicalWritePlan = {
    guards: [],
    mutations: [{ target, expected_revision: None, body: b"streaming", }],
    exact_replacement: None,
  }
  let successor : ClientJournalPhysicalRow = {
    key: target.key,
    revision: 0L,
    body: b"streaming",
  }
  let readbacks : Array[(FixedArray[ClientJournalPhysicalRow?], Bool)] = [
    ([Some(successor)], true),
    ([None], true),
    ([Some({ ..successor, body: b"foreign", })], true),
    ([Some(successor)], false),
  ]
  for (rows, available) in readbacks {
    let observations = Ref(0)
    let journal : ClientSavedResultJournal[String, Unit, String, String] = {
      read_original: _ => abort("cannot reopen an original START"),
      compare_exchange: (_, _) => abort("no second START write"),
      read_attempt: (owner, observed, compare) => {
        observations.val += 1
        assert_eq(owner, "original write owner")
        assert_true(
          observed is ObserveSavedResultWrite(Some("original mark"), mutations) &&
          physical_equal(mutations, plan.mutations),
        )
        if available {
          Ok(
            compare({ original: SavedResultWriteOriginal(rows), stamp: None, }),
          )
        } else {
          Err(SavedResultAccessDenied)
        }
      },
    }
    let outcome = confirm_saved_result_write(
      journal,
      SavedResultStartWrite,
      "original attempt",
      Some("original mark"),
      plan,
      OutcomeUnknown(Some("original write owner"), Some("lost START reply")),
    )
    assert_true(
      outcome
      is Err(
        {
          issue: SavedResultCommitUnknown(
            SavedResultStartWrite,
            "original attempt",
            Some("lost START reply"),
          ),
          attempt,
          retry_terminal: false,
        },
      ) &&
      attempt == (if available { None } else { Some("original write owner") }),
    )
    assert_eq(observations.val, 1)
  }
}

///|
async test "exact terminal readback confirms the original lost COMMIT without another write" {
  let target : ClientJournalPhysicalKey = {
    namespace_name: @publication.PUBLICATION_STORE_DELIVERY_HEAD_NAMESPACE,
    key: "original head",
  }
  let receipt : ClientJournalPhysicalKey = {
    namespace_name: @publication.PUBLICATION_STORE_CONTRACT_NAMESPACE,
    key: "original receipt",
  }
  let record : ClientJournalPhysicalKey = {
    namespace_name: @publication.PUBLICATION_STORE_CONTRACT_NAMESPACE,
    key: "original terminal",
  }
  let plan : ClientJournalPhysicalWritePlan = {
    guards: [
      {
        namespace_name: target.namespace_name,
        row: { key: target.key, revision: 0L, body: b"streaming", },
      },
    ],
    mutations: [
      { target: receipt, expected_revision: None, body: b"receipt", },
      { target: record, expected_revision: None, body: b"terminal", },
      { target, expected_revision: Some(0L), body: b"terminal", },
    ],
    exact_replacement: None,
  }
  let writes = Ref(0)
  let observations = Ref(0)
  let journal : ClientSavedResultJournal[Unit, Unit, String, String] = {
    read_original: _ => abort("terminal recovery cannot open another read"),
    compare_exchange: (original, _) => {
      assert_true(physical_equal(original, plan))
      writes.val += 1
      OutcomeUnknown(Some("original write owner"), Some("lost terminal reply"))
    },
    read_attempt: (owner, _, compare) => {
      assert_eq(owner, "original write owner")
      observations.val += 1
      Ok(
        compare({
          original: SavedResultWriteOriginal([
            Some({ key: receipt.key, revision: 0L, body: b"receipt", }),
            Some({ key: record.key, revision: 0L, body: b"terminal", }),
            Some({ key: target.key, revision: 1L, body: b"terminal", }),
          ]),
          stamp: None,
        }),
      )
    },
  }
  let (pending, write) = bind_saved_result_terminal_write(
    journal,
    "original attempt",
    (),
    None,
    plan,
  )
  assert_true(write() is Ok(RecoveredDeliveryCommit))
  assert_false(pending())
  assert_true(write() is Ok(RecoveredDeliveryCommit))
  assert_eq((writes.val, observations.val), (1, 1))
}

///|
#derive(Eq)
priv enum SharedTerminalReplyFixture {
  TerminalCommitted
  TerminalRefused
  TerminalUnknown
  TerminalInterrupted
}

///|
priv suberror SharedTerminalPortInterrupted

///|
async fn verify_shared_terminal_write(
  reply : SharedTerminalReplyFixture,
) -> Unit {
  let namespace_name = @publication.PUBLICATION_STORE_DELIVERY_HEAD_NAMESPACE
  let target : ClientJournalPhysicalKey = { namespace_name, key: "attempt", }
  let plan : ClientJournalPhysicalWritePlan = {
    guards: [],
    mutations: [
      { target, expected_revision: Some(0L), body: b"original terminal", },
    ],
    exact_replacement: None,
  }
  let other = {
    ..plan,
    mutations: [
      {
        target: { namespace_name, key: "another attempt", },
        expected_revision: Some(0L),
        body: b"another terminal",
      },
    ],
  }
  let entered = @async.Semaphore::Semaphore(1, initial_value=0)
  let allow_reply = @async.Semaphore::Semaphore(1, initial_value=0)
  let writes = Ref(0)
  let observations = Ref(0)
  let other_writes = Ref(0)
  let journal : ClientSavedResultJournal[Unit, String, String, String] = {
    read_original: _ => abort("Terminal recovery must retain its original Read"),
    compare_exchange: (original, owner) => {
      assert_eq(owner, "original owner")
      if physical_equal(original, other) {
        other_writes.val += 1
        return Committed(Some(()))
      }
      assert_true(physical_equal(original, plan))
      writes.val += 1
      if writes.val == 1 {
        return DefinitelyNotCommitted(
          SavedResultStorageFailure("initial terminal refusal"),
        )
      }
      if writes.val > 2 {
        return Committed(Some(()))
      }
      if reply == TerminalUnknown {
        return OutcomeUnknown(
          Some("original write owner"),
          Some("lost terminal reply"),
        )
      }
      entered.release()
      allow_reply.acquire()
      match reply {
        TerminalCommitted => Committed(Some(()))
        TerminalRefused =>
          DefinitelyNotCommitted(SavedResultStorageFailure("terminal refused"))
        TerminalInterrupted => raise SharedTerminalPortInterrupted
        TerminalUnknown =>
          abort("The unknown result is observed by read_attempt")
      }
    },
    read_attempt: (owner, read, compare) => {
      assert_true(reply == TerminalUnknown)
      assert_eq(owner, "original write owner")
      guard read is ObserveSavedResultWrite(_, mutations) else {
        abort("Expected the original terminal observation")
      }
      assert_true(physical_equal(mutations, plan.mutations))
      observations.val += 1
      if observations.val == 1 {
        entered.release()
        allow_reply.acquire()
        return Err(
          SavedResultStorageFailure("terminal observation unavailable"),
        )
      }
      Ok(
        compare({
          original: SavedResultWriteOriginal([
            Some({ key: target.key, revision: 1L, body: b"original terminal", }),
          ]),
          stamp: None,
        }),
      )
    },
  }
  let (pending, write) = bind_saved_result_terminal_write(
    journal,
    "attempt",
    "original owner",
    None,
    plan,
  )
  let (_, write_other) = bind_saved_result_terminal_write(
    journal,
    "another attempt",
    "original owner",
    None,
    other,
  )
  assert_true(
    write() is Err(SavedResultStorageFailure("initial terminal refusal")),
  )
  async fn request() {
    write() catch {
      cause => Err(SavedResultExecutionFailure(cause))
    }
  }
  @async.with_task_group(group => {
    let first = group.spawn(request)
    entered.acquire()
    let second = group.spawn(request)
    @async.pause()
    assert_true(pending())
    assert_true(write_other() is Ok(FirstDelivery))
    allow_reply.release()
    for result in [first.wait(), second.wait()] {
      match reply {
        TerminalCommitted => assert_true(result is Ok(FirstDelivery))
        TerminalRefused =>
          assert_true(
            result is Err(SavedResultStorageFailure("terminal refused")),
          )
        TerminalUnknown =>
          assert_true(
            result
            is Err(
              SavedResultCommitUnknown(
                SavedResultTerminalWrite,
                "attempt",
                Some("lost terminal reply"),
              ),
            ),
          )
        TerminalInterrupted =>
          assert_true(
            result
            is Err(SavedResultExecutionFailure(SharedTerminalPortInterrupted)),
          )
      }
    }
  })
  assert_eq((writes.val, other_writes.val), (2, 1))
  assert_eq(pending(), reply != TerminalCommitted)
  let next = write()
  assert_false(pending())
  match reply {
    TerminalCommitted => {
      assert_true(next is Ok(FirstDelivery))
      assert_true(write() is Ok(FirstDelivery))
      assert_eq((writes.val, observations.val), (2, 0))
    }
    TerminalUnknown => {
      assert_true(next is Ok(RecoveredDeliveryCommit))
      assert_true(write() is Ok(RecoveredDeliveryCommit))
      assert_eq((writes.val, observations.val), (2, 2))
    }
    TerminalRefused | TerminalInterrupted => {
      assert_true(next is Ok(FirstDelivery))
      assert_true(write() is Ok(FirstDelivery))
      assert_eq((writes.val, observations.val), (3, 0))
    }
  }
}

///|
async test "concurrent terminal requests share the original confirmed retry" {
  verify_shared_terminal_write(TerminalCommitted)
}

///|
async test "concurrent terminal requests share refusal until a new request retries the original plan" {
  verify_shared_terminal_write(TerminalRefused)
}

///|
async test "concurrent terminal requests share the unknown reply and only the next request observes it" {
  verify_shared_terminal_write(TerminalUnknown)
}

///|
async test "an interrupted terminal retry releases waiters and leaves the original plan pending" {
  verify_shared_terminal_write(TerminalInterrupted)
}
