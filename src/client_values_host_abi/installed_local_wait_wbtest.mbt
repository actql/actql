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
  // An ordinary status poll releases the record even without another failure.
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
test "a returned Model approval failure is visible only for its original claim" {
  let reference : InstalledLocalRunRef = {
    namespace_id: "workspace",
    scope: "scope",
    definition_cid: "run",
  }
  let failure : InstalledLocalReturnedRunFailure = {
    reference,
    revision: 9L,
    expires_ms: 2000L,
    issue: Submission(PublicationUnavailable),
  }
  let resuming =
    #|{"version":"actql-run-state/0.1","run_id":"original-run","status":"resuming","revision":3,"updated_at":"2026-10-16T00:00:00.000Z","result_available":false,"result_availability":{},"control":{"cancellation_requested":false,"physical_stop":"unknown","revision":9},"next_action":{"kind":"none"}}
  let observe = state => {
    observe_returned_run_failure(
      state,
      reference,
      installed_run_observation_limits,
      1000L,
      [failure],
    )
  }
  assert_true(observe(Ok(resuming)) is Err(Submission(PublicationUnavailable)))
  let cancelled = resuming.replace_all(
    old="\"cancellation_requested\":false",
    new="\"cancellation_requested\":true",
  )
  assert_true(observe(Ok(cancelled)) is Ok(_))
  let reconciled = resuming.replace_all(
    old="resuming",
    new="needs_reconciliation",
  )
  assert_true(observe(Ok(reconciled)) is Ok(_))
  assert_true(
    observe(Err(Adoption(Journal(AuthorizationDenied))))
    is Err(Adoption(Journal(AuthorizationDenied))),
  )
}
