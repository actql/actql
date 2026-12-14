///|
priv suberror EffectExecutionTestIssue {
  ReceiptReturnFailed
}

///|
fn execution_test_completion(
  calls : Array[String],
  terminal : String?,
) -> ClientEffectExecutionCompletion[String, String] {
  {
    read_receipts: () => {
      calls.push("read receipts")
      "original response"
    },
    settle_unpublished: Some(receipts => {
      assert_eq(receipts, "original response")
      calls.push("settle unpublished")
      terminal
    }),
    publish: receipts => {
      assert_eq(receipts, "original response")
      calls.push("publish")
      "succeeded"
    },
  }
}

///|
fn execution_test_interruption(
  calls : Array[String],
  stale : Bool,
  denied : Bool,
  unsent : Bool,
) -> ClientEffectLiveInterruption[String, String] {
  {
    stale_claim: _ => stale,
    denied_evidence: _ => denied,
    observe_failure: cause => {
      assert_eq(cause, "original dispatch failure")
      calls.push("observe failure")
    },
    pre_send_refusal: _ => unsent,
    refuse_unsent: () => {
      calls.push("refuse proven unsent")
      Some("failed")
    },
  }
}

///|
test "approved Effect publishes only after dispatch and checked receipts" {
  let calls = []
  let outcome : ClientEffectExecutionOutcome[String, String] = client_run_approved_effect(
    next => {
      calls.push("dispatch")
      next(ExecutionAdvanced)
    },
    execution_test_completion(calls, None),
    None,
    outcome => outcome,
  )
  assert_true(outcome is Completed("succeeded"))
  assert_eq(calls, [
    "dispatch", "read receipts", "settle unpublished", "publish",
  ])

  calls.clear()
  let deferred : ClientEffectExecutionOutcome[String, String] = client_run_approved_effect(
    next => next(ExecutionDeferred),
    execution_test_completion(calls, None),
    None,
    outcome => outcome,
  )
  assert_true(deferred is RepeatDeferral)
  assert_true(calls.is_empty())
}

///|
test "interrupted Effect settlement never publishes or sends again" {
  let calls = []
  for
    (stale, denied, unsent, terminal) in [
      (true, false, true, None),
      (false, true, true, None),
      (false, false, false, None),
      (false, false, true, Some("needs_reconciliation")),
      (false, false, true, None),
    ] {
    calls.clear()
    let outcome = client_run_approved_effect(
      next => {
        calls.push("dispatch")
        next(ExecutionInterrupted("original dispatch failure"))
      },
      execution_test_completion(calls, terminal),
      Some(execution_test_interruption(calls, stale, denied, unsent)),
      outcome => outcome,
    )
    if stale || denied {
      assert_true(outcome is DispatchFailed("original dispatch failure"))
      assert_eq(calls, ["dispatch"])
    } else {
      let expected = [
        "dispatch", "observe failure", "read receipts", "settle unpublished",
      ]
      if terminal is Some(_) {
        assert_true(outcome is Completed("needs_reconciliation"))
      } else if unsent {
        expected.push("refuse proven unsent")
        assert_true(outcome is Completed("failed"))
      } else {
        assert_true(outcome is DispatchFailed("original dispatch failure"))
      }
      assert_eq(calls, expected)
    }
  }

  calls.clear()
  let lost = client_run_approved_effect(
    next => next(ExecutionInterrupted("original dispatch failure")),
    {
      ..execution_test_completion(calls, None),
      read_receipts: () => raise ReceiptReturnFailed,
    },
    Some(execution_test_interruption(calls, false, false, true)),
    outcome => outcome,
  )
  assert_true(
    lost is CompletionFailed("original dispatch failure", ReceiptReturnFailed),
  )
  assert_eq(calls, ["observe failure"])
}

///|
test "reconciliation has no dispatch and leaves an unresolved receipt held" {
  let calls = []
  let run = (terminal, publishable) => {
    client_reconcile_recorded_effect(
      next => {
        calls.push("recover original response")
        next("same receipts")
      },
      MayRemainUnpublished(
        receipts => {
          assert_eq(receipts, "same receipts")
          calls.push("settle unpublished")
          terminal
        },
        _ => {
          calls.push("can publish")
          publishable
        },
      ),
      receipts => {
        assert_eq(receipts, "same receipts")
        calls.push("publish")
        "succeeded"
      },
      result => result,
    )
  }
  assert_eq(run(Some("failed"), true), Some("failed"))
  assert_eq(calls, ["recover original response", "settle unpublished"])
  calls.clear()
  assert_eq(run(None, false), None)
  assert_eq(calls, [
    "recover original response", "settle unpublished", "can publish",
  ])
  calls.clear()
  assert_eq(run(None, true), Some("succeeded"))
  assert_eq(calls, [
    "recover original response", "settle unpublished", "can publish", "publish",
  ])
}
