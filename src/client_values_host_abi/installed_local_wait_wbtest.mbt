///|
test "a current Run observation waits for the original Model return from any connection" {
  let reference : InstalledLocalRunRef = {
    namespace_id: "workspace",
    scope: "scope",
    definition_cid: "run",
  }
  let returned : InstalledModelAnswerReturn = { reference, unconfirmed: false, }
  let terminal =
    #|{"version":"actql-run-state/0.1","run_id":"original-run","status":"succeeded","revision":7,"updated_at":"2026-10-16T00:00:00.000Z","result_available":false,"result_availability":{},"next_action":{"kind":"none"}}
  let limits : @publication.CommittedPublicationLimits = {
    wire_bytes: 65536,
    nodes: 1024,
    depth: 16,
  }
  let original = Ref(Some(returned))
  let mut observed = 0
  let observe = (state, selected) => {
    installed_local_wait_after_model_return(state, selected, Some(6L), limits, selected => {
      observed += 1
      original.val.filter(returned => returned.matches(selected))
    })
  }
  assert_true(observe(Ok(terminal), reference) is Ok(None))
  assert_true(
    observe(Ok(terminal), { ..reference, definition_cid: "other", })
    is Ok(Some(_)),
  )
  assert_true(
    observe(Ok(terminal), { ..reference, scope: "other-scope", }) is Ok(Some(_)),
  )
  assert_true(
    observe(Ok(terminal), { ..reference, namespace_id: "other-workspace", })
    is Ok(Some(_)),
  )
  returned.unconfirmed = true
  assert_true(
    observe(Ok(terminal), reference)
    is Err(Adoption(OriginalResourceScopePending)),
  )
  let before = observed
  assert_true(
    observe(Err(Adoption(Journal(AuthorizationDenied))), reference)
    is Err(Adoption(Journal(AuthorizationDenied))),
  )
  assert_eq(observed, before)
  original.val = None
  assert_true(observe(Ok(terminal), reference) is Ok(Some(_)))
}

///|
test "an approved Effect configuration refusal keeps its closed cause off the wire" {
  let original : Error = @installed_host.NativeLocalDirectFileEffectIssue::Execution(
    Driver(Configuration(ComputeUnsupported)),
  )
  let issue : @installed_host.NativeLocalStatusWatchIssue[
    InstalledLocalRuntimeIssue,
  ] = Callback(
    Submission(installed_local_file_effect_issue(original, None, None)),
  )
  assert_eq(installed_local_wait_issue(issue), "RunStateObservationUnavailable")
  assert_eq(
    installed_local_wait_diagnostic_reason(issue),
    "EffectHostDriver:Configuration:ComputeUnsupported",
  )
}

///|
async test "status and wait retain one answer until the original Read actually contends" {
  let authorization : InstalledStatusAuthorization[Int32] = { loan: None, }
  let acquired = Ref(0)
  let released : Array[Int32] = []
  let observed : Array[Int32] = []
  let withdrawn = Ref(false)
  let contended = Ref(false)
  let acquire : async () -> Result[Int32, InstalledLocalRuntimeIssue] noraise = () => {
    acquired.val += 1
    Ok(acquired.val)
  }
  let read : async (Int32) -> Result[
    String,
    (String, InstalledLocalRuntimeIssue),
  ] = loan => {
    observed.push(loan)
    if contended.val {
      Err(
        installed_local_status_store_issue(
          StatusObservationFailure(StatusAdoption(OriginalReadContended)),
        ),
      )
    } else if withdrawn.val {
      Err(("watch", Adoption(Journal(AuthorizationDenied))))
    } else {
      Ok("same Run and revision")
    }
  }
  let release = loan => {
    released.push(loan)
    true
  }
  for _ in 0..<3 {
    assert_true(authorization.observe(acquire, read, release) is Ok(_))
  }
  assert_eq(acquired.val, 1)
  assert_eq(observed, [1, 1, 1])
  assert_true(released.is_empty())
  contended.val = true
  assert_true(
    authorization.observe(acquire, read, release)
    is Err(("store_observation", Adoption(OriginalReadContended))),
  )
  assert_eq(released, [1])
  contended.val = false
  assert_true(authorization.observe(acquire, read, release) is Ok(_))
  assert_eq(acquired.val, 2)
  withdrawn.val = true
  assert_true(
    authorization.observe(acquire, read, release)
    is Err(("watch", Adoption(Journal(AuthorizationDenied)))),
  )
  assert_eq(observed, [1, 1, 1, 1, 2, 2])
  assert_eq(acquired.val, 2)
  assert_true(authorization.release(release))
  assert_eq(released, [1, 2])

  withdrawn.val = false
  contended.val = true
  assert_true(
    authorization.observe(acquire, read, _ => false)
    is Err(
      (
        "store_observation",
        OperationAndReturnFailed(
          Adoption(OriginalReadContended),
          Adoption(OriginalResourceScopePending),
        ),
      ),
    ),
  )
  assert_eq(acquired.val, 3)
}

///|
test "Store status distinguishes unavailability and keeps a pending Commit out of the Read wait" {
  assert_true(
    installed_local_status_store_issue(StatusOriginalUnavailable)
    is ("store_original_unavailable", SavedState(Unavailable)),
  )
  assert_true(
    installed_local_status_store_issue(StatusForeignOriginal)
    is ("store_foreign_original", SavedState(Unavailable)),
  )
  assert_true(
    installed_local_status_store_issue(
      StatusJournalFailure(StatusAdoption(OriginalReadContended)),
    )
    is ("store_journal_failure", SavedState(Unavailable)),
  )
  assert_true(
    installed_local_status_store_issue(
      StatusCommitUnknown(Some(StatusAdoption(OriginalReadContended))),
    )
    is ("store_commit_unknown", SavedState(Unavailable)),
  )
  assert_true(
    installed_local_status_store_issue(StatusAccessDenied)
    is ("watch", Adoption(Journal(AuthorizationDenied))),
  )
}

///|
test "return failure preserves the original refusal and never publishes success" {
  let denied : InstalledLocalRuntimeIssue = Adoption(
    Journal(AuthorizationDenied),
  )
  let returned = installed_read_return_result(false)
  assert_true(
    installed_operation_with_return(Ok("loaded"), returned)
    is Err(Adoption(OriginalResourceScopePending)),
  )
  let failed : Result[String, InstalledLocalRuntimeIssue] = installed_operation_with_return(
    Err(denied),
    returned,
  )
  guard failed
    is Err(
      OperationAndReturnFailed(
        Adoption(Journal(AuthorizationDenied)),
        Adoption(OriginalResourceScopePending),
      ) as both,
    ) else {
    fail("expected the refused observation with its separate return failure")
  }
  assert_eq(installed_run_status_public_issue(both).0, "ClientConnectionDenied")
  let watch_issue : @installed_host.NativeLocalStatusWatchIssue[
    InstalledLocalRuntimeIssue,
  ] = Callback(both)
  assert_eq(installed_local_wait_issue(watch_issue), "RunStateAccessDenied")
  assert_eq(
    installed_local_wait_diagnostic_reason(watch_issue),
    "adoption:return_failed:original_read_pending",
  )
  assert_eq(installed_local_wait_issue(Interrupted), "WaitAborted")
  assert_eq(
    installed_local_wait_diagnostic_reason(
      Interrupted,
      return_issue=Adoption(OriginalResourceScopePending),
    ),
    "interrupted:return_failed:original_read_pending",
  )
}

///|
test "an unknown Model submission needs its own returned cancellation" {
  let model = installed_local_model_ownership()
  model.acknowledged_capacity_failure = true
  let unknown = Err(
    InstalledLocalRuntimeIssue::Submission(
      ModelWork(Model(Model(UnknownCalls))),
    ),
  )
  model.retain_cancelled_model_admission(Err(PublicationUnavailable))
  assert_true(model.submitted_returned_reply is None)
  assert_true(
    model.reply_after_return(unknown, None)
    is Err(Submission(ModelWork(Model(Model(UnknownCalls))))),
  )
  model.retain_cancelled_model_admission(Ok("original admission"))
  assert_true(
    model.reply_after_return(unknown, None)
    is Err(Submission(ModelWork(Model(Model(UnknownCalls))))),
  )
  assert_true(
    model.reply_after_return(Err(Submission(PublicationUnavailable)), None)
    is Ok("original admission"),
  )
  model.submitted_returned_reply = Some(Err(PublicationUnavailable))
  assert_true(
    model.reply_after_return(Err(Submission(InvalidInput)), None)
    is Err(Submission(PublicationUnavailable)),
  )
}

///|
test "a returned Effect refusal matches the authorized poll by original Run revision and deadline" {
  let reference : InstalledLocalRunRef = {
    namespace_id: "workspace",
    scope: "scope",
    definition_cid: "run",
  }
  let limits : @publication.CommittedPublicationLimits = {
    wire_bytes: 65536,
    nodes: 1024,
    depth: 16,
  }
  let resuming =
    #|{"version":"actql-run-state/0.1","run_id":"original-run","status":"resuming","revision":9,"updated_at":"2026-10-16T00:00:00.000Z","result_available":false,"result_availability":{},"next_action":{"kind":"none"}}
  let original : @installed_host.NativeLocalSavedEffectAnswerIssue = SavedEffectAnswerResume(
    HostAttestationOriginal(
      OriginalResources(Read(Read(Resource(ExecutionLimit)))),
    ),
  )
  let issue = installed_saved_effect_answer_issue(original)
  let failure : InstalledLocalReturnedRunFailure = {
    reference,
    revision: 9L,
    expires_ms: 2000L,
    issue,
  }
  let failures = []
  let observe = (state, selected, now) => {
    observe_returned_run_failure(state, selected, limits, now, failures)
  }
  // The same poll works when the Work returns before or after waiting starts.
  assert_true(observe(Ok(resuming), reference, 1000L) is Ok(_))
  failures.push(failure)
  assert_true(
    observe(Ok(resuming), reference, 1000L)
    is Err(
      EffectCheckpointAnswer(
        SavedEffectAnswerResume(
          HostAttestationOriginal(
            OriginalResources(Read(Read(Resource(ExecutionLimit)))),
          ),
        ),
      ),
    ),
  )
  assert_true(observe(Ok(resuming), reference, 1999L) is Err(_))
  assert_true(observe(Ok(resuming), reference, 2000L) is Ok(_))
  assert_true(
    physical_equal(live_returned_run_failures(failures, 1999L), failures),
  )
  // A wait poll releases the record even without another failure.
  let other : InstalledLocalReturnedRunFailure = {
    ..failure,
    reference: { ..reference, definition_cid: "other", },
    expires_ms: 2500L,
  }
  let active = live_returned_run_failures([failure, other], 2000L)
  assert_eq(active.length(), 1)
  assert_eq(active[0].expires_ms, other.expires_ms)
  assert_true(live_returned_run_failures(active, 2500L).is_empty())
  assert_true(observe(Ok(resuming), reference, -1L) is Ok(_))
  assert_eq(
    installed_local_wait_issue(Callback(issue)),
    "EffectApplicationReadExecutionLimit",
  )
  let (reconcile_code, _) = installed_reconcile_public_issue(issue)
  assert_eq(reconcile_code, "EffectApplicationReadExecutionLimit")
  let denied = installed_saved_effect_answer_issue(
    SavedEffectAnswerResume(HostAttestationJournal(AuthorizationDenied)),
  )
  assert_eq(
    installed_local_wait_issue(Callback(denied)),
    "RunStateObservationUnavailable",
  )
  let unavailable = installed_saved_effect_answer_issue(
    SavedEffectAnswerResume(HostAttestationUnavailable),
  )
  assert_eq(
    installed_local_wait_issue(Callback(unavailable)),
    "RunStateObservationUnavailable",
  )
  for
    foreign in [
      { ..reference, namespace_id: "foreign-workspace", },
      { ..reference, scope: "foreign-scope", },
      { ..reference, definition_cid: "foreign-run", },
    ] {
    assert_true(observe(Ok(resuming), foreign, 1000L) is Ok(_))
  }
  let newer = resuming.replace_all(old=":9,", new=":10,")
  assert_true(observe(Ok(newer), reference, 1000L) is Ok(_))
  for status in ["succeeded", "needs_reconciliation"] {
    let state = resuming.replace_all(old="resuming", new=status)
    assert_true(observe(Ok(state), reference, 1000L) is Ok(_))
  }
  assert_true(
    observe(Err(Adoption(Journal(AuthorizationDenied))), reference, 1000L)
    is Err(Adoption(Journal(AuthorizationDenied))),
  )
}

///|
async test "returned Model and ReadAccess capacity refuse wait without consuming the cancellation revision" {
  let reference : InstalledLocalRunRef = {
    namespace_id: "workspace",
    scope: "scope",
    definition_cid: "run",
  }
  let resuming =
    #|{"version":"actql-run-state/0.1","run_id":"original-run","status":"resuming","revision":3,"updated_at":"2026-10-16T00:00:00.000Z","result_available":false,"result_availability":{},"control":{"cancellation_requested":false,"physical_stop":"unknown","revision":9},"next_action":{"kind":"none"}}
  let observe = (state, issue) => {
    let failure : InstalledLocalReturnedRunFailure = {
      reference,
      revision: 9L,
      expires_ms: 2000L,
      issue,
    }
    observe_returned_run_failure(
      state,
      reference,
      installed_run_observation_limits,
      1000L,
      [failure],
    )
  }
  let model = InstalledLocalRuntimeIssue::Submission(
    ModelWork(Original(OriginalResources(Read(Read(Resource(ExecutionLimit)))))),
  )
  for issue in [model, Submission(Journal(Journal(CapacityExceeded)))] {
    let mut pauses = 0
    let ports : @installed_host.NativeLocalStatusWatchPorts[
      InstalledLocalRuntimeIssue,
    ] = {
      read_original: () => observe(Ok(resuming), issue).map(_ => None),
      current: () => true,
      interrupted: () => None,
      progress: _ => Ok(true),
      pause_ms: _ => {
        pauses += 1
        Err(TimedOut)
      },
    }
    let result = @installed_host.watch_original_local_run_status(
      ports,
      @publication.Stable,
      limits=installed_run_observation_limits,
    )
    guard result is Err(reason) else {
      fail("expected the returned capacity refusal")
    }
    assert_eq(installed_local_wait_issue(reason), "ACTQL_E_EXECUTION_LIMIT")
    assert_eq(pauses, 0)
    let status = @publication.decode_run_wait_state(
      resuming,
      installed_run_observation_limits.wire_bytes,
      installed_run_observation_limits.nodes,
      installed_run_observation_limits.depth,
    ).unwrap()
    assert_true(status.status is @publication.Resuming)
    guard status.order().control
      is Some({ revision: @publication.ControlRevision(revision), .. }) else {
      fail("the saved control revision must be available")
    }
    let cancel = parse_installed_local_cancellation(
      (
        {
          "ref": {
            "namespaceId": reference.namespace_id,
            "authorityScopeCid": reference.scope,
            "runDefinitionCid": reference.definition_cid,
          },
          "cancelId": "cancel",
          "expectedRevision": Json::number(revision.to_double()),
          "attemptRef": { "operation": "cancel", "attemptId": "first" },
        } : Json).stringify(),
      true,
    ).unwrap()
    assert_eq(cancel.expected_revision, 9)
    assert_eq(cancel.definition_cid, reference.definition_cid)
  }
  let cancelled = resuming.replace_all(
    old="\"cancellation_requested\":false",
    new="\"cancellation_requested\":true",
  )
  assert_true(observe(Ok(cancelled), model) is Ok(_))
  let reconciled = resuming.replace_all(
    old="resuming",
    new="needs_reconciliation",
  )
  assert_true(observe(Ok(reconciled), model) is Ok(_))
  assert_true(
    observe(Err(Adoption(Journal(AuthorizationDenied))), model)
    is Err(Adoption(Journal(AuthorizationDenied))),
  )
}

///|
async test "an original Model answer stays pending until its physical transfer returns" {
  let bytes = 16777216L
  let arena = @installed_arena.prepare_installed_arena_host(
    "0123456789012345678901234567890123456789",
    Bytes::make(32, 17),
    1L,
    bytes,
    {
      planning_work: 20,
      attempts: 8,
      holdings: 4,
      transfer_bytes: 65536L,
      retained_bytes: 0L,
      execution_bytes: bytes,
    },
    65536L,
  ).unwrap()
  let connections = @host.ClientLocalConnectionOwner::new()
  let lease = connections.connect().unwrap()
  let scope = arena.prepare_local_request_scope({ admitted_intent: None, })
  let submission = new_installed_local_submission(lease, scope)
  let reference : InstalledLocalRunRef = {
    namespace_id: "workspace",
    scope: "scope",
    definition_cid: "run",
  }
  submission.model.answer_return = Some({ reference, unconfirmed: true, })
  let returned = Ref(false)
  let attempts = Ref(0)
  assert_true(
    submission.file.retain_placed_transfer_cleanup(async fn() noraise {
      attempts.val += 1
      @async.pause()
      returned.val
    }),
  )
  let terminal =
    #|{"version":"actql-run-state/0.1","run_id":"original-run","status":"succeeded","revision":7,"updated_at":"2026-10-16T00:00:00.000Z","result_available":false,"result_availability":{},"next_action":{"kind":"none"}}
  let limits : @publication.CommittedPublicationLimits = {
    wire_bytes: 65536,
    nodes: 1024,
    depth: 16,
  }
  let observe = state => {
    installed_local_wait_after_model_return(
      state,
      reference,
      Some(6L),
      limits,
      selected => {
        submission.model.answer_return.filter(answer => answer.matches(selected))
      },
    )
  }
  assert_true(
    submission.close_after_physical_children() is Err(PublicationUnavailable),
  )
  assert_eq(attempts.val, 1)
  assert_true(
    observe(Ok(terminal)) is Err(Adoption(OriginalResourceScopePending)),
  )
  assert_true(
    observe(Err(Adoption(Journal(AuthorizationDenied))))
    is Err(Adoption(Journal(AuthorizationDenied))),
  )
  assert_eq(attempts.val, 1)
  returned.val = true
  submission.close_after_physical_children().unwrap()
  assert_eq(attempts.val, 2)
  assert_true(submission.model.answer_return is None)
  assert_eq(observe(Ok(terminal)).unwrap(), Some(terminal))
  submission.close_after_physical_children().unwrap()
  assert_eq(attempts.val, 2)
  lease.seal()
  lease.release()
  arena.try_close().unwrap()
}
