///|
test "acknowledged checkpoint replies survive an original Work refusal" {
  let calls : Array[String] = []
  let mut handed_off = false
  let result = run_checkpoint_answer_batch(
    ["approved first", "duplicate", "approved last"],
    item => {
      if handed_off {
        return Err(Adoption(OriginalResourceScopePending))
      }
      calls.push("returned " + item)
      if item == "duplicate" {
        Ok(("original duplicate wire", None))
      } else {
        Ok((item + " wire", Some(item + " Run")))
      }
    },
    targets => {
      handed_off = true
      calls.push("entered " + targets.join(", "))
      Err(Adoption(CustodyLost))
    },
  )
  assert_true(
    result is Ok(replies) &&
    replies ==
    ["approved first wire", "original duplicate wire", "approved last wire"],
  )
  assert_eq(calls, [
    "returned approved first", "returned duplicate", "returned approved last", "entered approved first Run, approved last Run",
  ])
}

///|
async test "acknowledged Model targets enter in order after the prior Work returns" {
  let events : Array[String] = []
  let held : Ref[String?] = Ref(None)
  let started = start_acknowledged_checkpoint_targets(
      ["first", "second", "third", "fourth"],
      target => {
        guard held.val is None else {
          return Err(Adoption(OriginalResourceScopePending))
        }
        events.push("handoff " + target)
        held.val = Some(target)
        Ok(Some(target))
      },
      target => {
        guard held.val == Some(target) else { return false }
        events.push("drive " + target)
        if target == "third" {
          return false
        }
        held.val = None
        events.push("return " + target)
        true
      },
    )
    .unwrap()
    .unwrap()
  assert_eq(events.get(0), Some("handoff first"))
  started.wait()
  assert_eq(events, [
    "handoff first", "drive first", "return first", "handoff second", "drive second",
    "return second", "handoff third", "drive third",
  ])
  assert_eq(held.val, Some("third"))
}

///|
test "the installed resolution response preserves the original ordered replies" {
  let replies = [
    @host.client_checkpoint_resolution_decision_wire(
      "first",
      "committed",
      @checkpoint.Approved,
      "resolution",
    ),
    @host.client_checkpoint_resolution_refusal_wire(
      "second", "invalid", "CheckpointNotFound",
    ),
    @host.client_checkpoint_resolution_decision_wire(
      "third",
      "duplicate",
      @checkpoint.Rejected,
      "previous-resolution",
    ),
  ]
  let wire = installed_checkpoint_resolution_batch_wire(replies)
  assert_eq(@json.parse(wire), {
    "results": [
      {
        "checkpointCid": "first",
        "status": "committed",
        "decision": "approved",
        "resolutionCid": "resolution",
      },
      {
        "checkpointCid": "second",
        "status": "invalid",
        "reason": "CheckpointNotFound",
      },
      {
        "checkpointCid": "third",
        "status": "duplicate",
        "decision": "rejected",
        "resolutionCid": "previous-resolution",
      },
    ],
  })
}

///|
test "an unreturned checkpoint answer cannot enter original Work" {
  let mut entered = 0
  let result = run_checkpoint_answer_batch(
    [()],
    _ => {
      Err(
        installed_checkpoint_answer_failure(
          Adoption(OriginalResourceScopePending),
          true,
        ),
      )
    },
    fn(_ : Array[Unit]) {
      entered += 1
      Ok(())
    },
  )
  guard result is Err(issue) else { fail("the answer loan did not return") }
  assert_true(
    issue is CheckpointAnswerUnconfirmed(Adoption(OriginalResourceScopePending)),
  )
  assert_eq(
    installed_checkpoint_resolution_failure_code(issue),
    "ClientTransportUnknown",
  )
  assert_eq(entered, 0)
}

///|
test "only a fresh Host Sign denial identifies the signing operation" {
  let denied = installed_saved_effect_answer_issue(
    SavedEffectAnswerSigning(SavedResolutionAccount(HostSignDenied)),
  )
  assert_eq(
    installed_checkpoint_signing_failure_code(denied),
    "CheckpointHostSignDenied",
  )
  let reviewer = installed_saved_effect_answer_issue(
    SavedEffectAnswerSigning(
      SavedResolutionReviewer(ReviewerJournal(AuthorizationDenied)),
    ),
  )
  assert_eq(
    installed_checkpoint_signing_failure_code(reviewer),
    "ExecutionAuthorizationDenied",
  )
  let unavailable = installed_saved_effect_answer_issue(
    SavedEffectAnswerSigning(SavedResolutionAccount(SigningUnavailable)),
  )
  assert_eq(
    installed_checkpoint_signing_failure_code(unavailable),
    "CheckpointSignerUnavailable",
  )
  for issue in [denied, reviewer, unavailable] {
    let uncertain = installed_checkpoint_answer_failure(issue, true)
    assert_eq(
      installed_checkpoint_resolution_failure_code(uncertain),
      "ClientTransportUnknown",
    )
    assert_eq(
      installed_checkpoint_signing_failure_code(uncertain),
      "CheckpointSignerUnavailable",
    )
  }
}

///|
test "a definite refusal before the first answer keeps its failure class" {
  let mut entered = 0
  let result = run_checkpoint_answer_batch(
    [()],
    _ => Err(installed_checkpoint_answer_failure(Adoption(CustodyLost), false)),
    fn(_ : Array[Unit]) {
      entered += 1
      Ok(())
    },
  )
  guard result is Err(issue) else { fail("no answer was admitted") }
  assert_true(issue is Adoption(CustodyLost))
  assert_eq(
    installed_checkpoint_resolution_failure_code(issue),
    "ClientHostFailure",
  )
  assert_eq(entered, 0)
}

///|
test "the changed Local Account returns a definite refusal before entering checkpoint Work" {
  let mut entered = 0
  let answer = (item : String) => {
    if item == "approved original" {
      Ok(("original acknowledgement", Some("original Run")))
    } else {
      Err(Adoption(AccountChangedInPlace))
    }
  }
  let enter_work = fn(_ : Array[String]) {
    entered += 1
    Ok(())
  }
  assert_eq(
    run_checkpoint_answer_batch(["changed Account"], answer, enter_work).map_err(
      installed_checkpoint_resolution_failure_code,
    ),
    Err("CheckpointAnswerDenied"),
  )
  assert_eq(
    run_checkpoint_answer_batch(
      ["approved original", "changed Account"],
      answer,
      enter_work,
    ).map_err(installed_checkpoint_resolution_failure_code),
    Err("ClientTransportUnknown"),
  )
  assert_eq(entered, 0)
}

///|
test "a later unreturned answer preserves an earlier decision for signed replay" {
  let mut saved = false
  let mut writes = 0
  let mut transfers = 0
  let answer = item => {
    if item == "later" {
      return Err(Adoption(OriginalResourceScopePending))
    }
    if saved {
      return Ok(("duplicate original decision wire", Some("original Run")))
    }
    saved = true
    writes += 1
    Ok(("committed original decision wire", Some("original Run")))
  }
  let failure = run_checkpoint_answer_batch(["first", "later"], answer, _ => {
    transfers += 1
    Ok(())
  })
  assert_true(
    failure
    is Err(CheckpointAnswerUnconfirmed(Adoption(OriginalResourceScopePending))),
  )
  assert_true(saved)
  assert_eq(writes, 1)
  assert_eq(transfers, 0)
  let received : Array[String] = []
  let repeated = run_checkpoint_answer_batch(["first"], answer, targets => {
    received.append(targets)
    Ok(())
  })
  assert_true(
    repeated is Ok(replies) && replies == ["duplicate original decision wire"],
  )
  assert_eq(writes, 1)
  assert_eq(received, ["original Run"])
}

///|
test "missing and malformed Model answers retain their own results in the batch" {
  let calls : Array[String] = []
  let mut writes = 0
  let mut starts = 0
  let result = run_checkpoint_answer_batch(
    ["missing", "malformed", "later"],
    cid => {
      calls.push(cid)
      if cid == "later" {
        return Ok(("later acknowledged wire", None))
      }
      let selection = if cid == "missing" {
        Ok(None)
      } else {
        Err(@installed_host.NativeLocalAdoptionIssue::InvalidInput)
      }
      select_installed_model_answer(cid, selection, answer => answer, _ => {
        writes += 1
        Err(Adoption(CustodyLost))
      }).map(reply => (reply.wire, reply.target))
    },
    _ => {
      starts += 1
      Ok(())
    },
  )
  guard result is Ok(replies) else { fail("batch unexpectedly failed") }
  assert_eq(replies, [
    @host.client_checkpoint_resolution_refusal_wire(
      "missing", "invalid", "CheckpointNotFound",
    ),
    @host.client_checkpoint_resolution_refusal_wire(
      "malformed", "invalid", "InvalidResolution",
    ),
    "later acknowledged wire",
  ])
  assert_eq(calls, ["missing", "malformed", "later"])
  assert_eq(writes, 0)
  assert_eq(starts, 0)
}

///|
test "Model answer selection preserves original custody failures" {
  let mut writes = 0
  let result = select_installed_model_answer(
    "original",
    Err(CustodyLost),
    answer => answer,
    _ => {
      writes += 1
      Err(Adoption(InvalidInput))
    },
  )
  assert_true(result is Err(Adoption(CustodyLost)))
  assert_eq(writes, 0)
}

///|
test "missing and cancelled Model targets have no unconfirmed answer acknowledgement" {
  let acknowledged = Ref(false)
  assert_true(
    installed_model_checkpoint_answer_read_reply(
      Err(@installed_host.RegisteredModelAnswerInvalidBinding),
      acknowledged,
    )
    is Err(
      CheckpointAnswer(@installed_host.RegisteredModelAnswerInvalidBinding),
    ),
  )
  assert_false(acknowledged.val)
  assert_true(
    installed_model_checkpoint_answer_read_reply(
      Err(@installed_host.RegisteredModelAnswerInvalidProof),
      acknowledged,
    )
    is Err(CheckpointAnswer(@installed_host.RegisteredModelAnswerInvalidProof)),
  )
  assert_false(acknowledged.val)
  assert_true(
    installed_model_checkpoint_answer_read_reply(
      Err(@installed_host.RegisteredModelAnswerNotFound),
      acknowledged,
    )
    is Err(CheckpointAnswer(@installed_host.RegisteredModelAnswerNotFound)),
  )
  assert_false(acknowledged.val)
  assert_true(
    installed_model_checkpoint_answer_read_reply(
      Err(@installed_host.RegisteredModelAnswerCancelled),
      acknowledged,
    )
    is Err(CheckpointAnswer(@installed_host.RegisteredModelAnswerCancelled)),
  )
  assert_false(acknowledged.val)
  assert_true(
    installed_model_checkpoint_answer_read_reply(
      Err(@installed_host.RegisteredModelAnswerOriginal(CustodyLost)),
      acknowledged,
    )
    is Err(
      CheckpointAnswer(
        @installed_host.RegisteredModelAnswerOriginal(CustodyLost),
      ),
    ),
  )
  assert_false(acknowledged.val)
  assert_true(
    installed_model_checkpoint_answer_read_reply(
      Err(@installed_host.RegisteredModelAnswerCommitUnconfirmed(CustodyLost)),
      acknowledged,
    )
    is Err(
      CheckpointAnswer(
        @installed_host.RegisteredModelAnswerCommitUnconfirmed(CustodyLost),
      ),
    ),
  )
  assert_true(acknowledged.val)
}

///|
test "a checkpoint denial cannot override an earlier or unconfirmed answer" {
  let later : InstalledLocalRuntimeIssue = CheckpointAnswer(
    @installed_host.RegisteredModelAnswerOriginal(Journal(AuthorizationDenied)),
  )
  for
    issue in [
      Adoption(AccountChangedInPlace),
      Adoption(Journal(AuthorizationDenied)),
      later,
    ] {
    assert_eq(
      installed_checkpoint_resolution_failure_code(
        installed_checkpoint_answer_failure(issue, false),
      ),
      "CheckpointAnswerDenied",
    )
    assert_eq(
      installed_checkpoint_resolution_failure_code(
        installed_checkpoint_answer_failure(issue, true),
      ),
      "ClientTransportUnknown",
    )
  }
  let acknowledged = Ref(false)
  guard installed_model_checkpoint_answer_read_reply(
      Err(
        @installed_host.RegisteredModelAnswerCommitUnconfirmed(
          Journal(AuthorizationDenied),
        ),
      ),
      acknowledged,
    )
    is Err(issue) else {
    fail("expected an unconfirmed answer")
  }
  assert_true(acknowledged.val)
  assert_eq(
    installed_checkpoint_resolution_failure_code(
      installed_checkpoint_answer_failure(issue, acknowledged.val),
    ),
    "ClientTransportUnknown",
  )
  assert_eq(
    installed_checkpoint_resolution_failure_code(
      CheckpointAnswer(
        @installed_host.RegisteredModelAnswerOriginal(CustodyLost),
      ),
    ),
    "ClientHostFailure",
  )
}

///|
test "Model Effect submission keeps the typed cause and the failed recording" {
  let issue = @installed_host.NativeLocalFileEffectModelIssue::Step(
    "LocalOriginalModelExecutionUnavailable",
    NotOpened,
  )
  assert_true(
    installed_local_file_effect_issue(issue, None, None) is ModelWork(NotOpened),
  )
  assert_true(
    installed_local_file_effect_issue(
      @installed_host.NativeLocalFileEffectModelIssue::Store(
        StoreOperationUnavailable,
      ),
      None,
      None,
    )
    is StoreOperation(StoreOperationUnavailable),
  )
  let failed = @installed_host.NativeLocalFileEffectUnrecordedFailure(
    issue,
    Journal(TransactionUnknown),
  )
  assert_true(
    installed_local_file_effect_issue(failed, None, None)
    is EffectFailureUnrecorded(
      @installed_host.NativeLocalFileEffectUnrecordedFailure(
        _,
        Journal(TransactionUnknown),
      ),
    ),
  )
}

///|
test "Effect submission retains the original typed Preview refusal" {
  let original = @installed_host.NativeLocalEffectPreviewIssue::Stage(
    Growth,
    Some(Managed(Ledger(RetentionLimit))),
  )
  assert_true(
    installed_local_file_effect_issue(original, None, None)
    is EffectProposal(
      Preview(Stage(Growth, Some(Managed(Ledger(RetentionLimit))))),
    ),
  )
  assert_true(
    installed_local_file_effect_issue(
      @installed_host.NativeLocalEffectPreviewIssue::EncodingUnavailable,
      None,
      None,
    )
    is EffectProposal(Preview(EncodingUnavailable)),
  )
}

///|
test "Effect submission preserves retention and result causes before falling back to proposal evidence" {
  assert_true(
    installed_local_file_effect_issue(
      @installed_host.NativeLocalFileEffectModelIssue::Retention(CustodyLost),
      None,
      None,
    )
    is Journal(CustodyLost),
  )
  assert_true(
    installed_local_file_effect_issue(
      @installed_host.NativeLocalFileEffectModelIssue::Retention(
        TransactionUnknown,
      ),
      None,
      None,
    )
    is Journal(TransactionUnknown),
  )
  assert_true(
    installed_local_file_effect_issue(
      @installed_host.NativeLocalEffectComputationIssue::ResultUnavailable,
      None,
      None,
    )
    is EffectComputationFailure(
      @installed_host.NativeLocalEffectComputationIssue::ResultUnavailable,
    ),
  )
  assert_true(
    installed_local_file_effect_issue(
      @installed_host.NativeLocalEffectComputationIssue::ProposalUnavailable,
      Some(Managed(InsufficientCapacity)),
      None,
    )
    is EffectProposal(Managed(InsufficientCapacity)),
  )
}
