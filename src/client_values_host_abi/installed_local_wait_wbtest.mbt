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
test "a live wait reports only its returned Effect refusal while the same Run is resuming" {
  let reference : InstalledLocalRunRef = {
    namespace_id: "workspace",
    scope: "scope",
    definition_cid: "run",
  }
  let observer : InstalledLocalEffectWait = { reference, failure: None, }
  let limits : @publication.CommittedPublicationLimits = {
    wire_bytes: 65536,
    nodes: 1024,
    depth: 16,
  }
  let resuming =
    #|{"version":"actql-run-state/0.1","run_id":"original-run","status":"resuming","revision":9,"updated_at":"2026-10-16T00:00:00.000Z","result_available":false,"result_availability":{},"next_action":{"kind":"none"}}
  let issue : InstalledLocalRuntimeIssue = EffectCheckpointAnswer(
    SavedEffectAnswerResume(HostAttestationUnavailable),
  )
  observer.observe_returned_failure(
    { ..reference, scope: "foreign", },
    9L,
    2000L,
    issue,
  )
  assert_true(observer.after_original_status(resuming, limits, 1000L) is Ok(_))
  observer.observe_returned_failure(reference, 9L, 2000L, issue)
  observer.observe_returned_failure(
    reference,
    9L,
    2000L,
    Adoption(OriginalResourceScopePending),
  )
  assert_true(
    observer.after_original_status(resuming, limits, 1000L)
    is Err(
      EffectCheckpointAnswer(
        SavedEffectAnswerResume(HostAttestationUnavailable),
      ),
    ),
  )
  assert_eq(
    installed_local_wait_issue(Callback(issue)),
    "RunStateObservationUnavailable",
  )
  let next_generation = resuming.replace_all(
    old="\"revision\":9",
    new="\"revision\":10",
  )
  assert_true(
    observer.after_original_status(next_generation, limits, 1000L) is Ok(_),
  )
  observer.observe_returned_failure(
    reference,
    10L,
    2000L,
    Adoption(OriginalResourceScopePending),
  )
  observer.observe_returned_failure(reference, 9L, 2000L, issue)
  assert_true(
    observer.after_original_status(next_generation, limits, 1000L)
    is Err(Adoption(OriginalResourceScopePending)),
  )
  assert_true(observer.after_original_status(resuming, limits, 1000L) is Ok(_))
  for status in ["succeeded", "needs_reconciliation"] {
    let state = next_generation.replace_all(old="resuming", new=status)
    assert_true(observer.after_original_status(state, limits, 1000L) is Ok(_))
  }
}

///|
test "a refusal returned before a wait is limited to its answering connection and original deadline" {
  let owner = @host.ClientLocalConnectionOwner::new()
  let connection = owner.connect().unwrap()
  let other = owner.connect().unwrap()
  let reference : InstalledLocalRunRef = {
    namespace_id: "workspace",
    scope: "scope",
    definition_cid: "run",
  }
  let failure : InstalledLocalReturnedEffectFailure = {
    connection,
    reference,
    revision: 9L,
    expires_ms: 2000L,
    issue: EffectCheckpointAnswer(
      SavedEffectAnswerResume(HostAttestationUnavailable),
    ),
  }
  let later : InstalledLocalEffectWait = { reference, failure: None, }
  failure.lend(later, other)
  assert_true(later.failure is None)
  failure.lend(later, connection)
  assert_true(later.failure is Some((9L, 2000L, _)))
  let resuming =
    #|{"version":"actql-run-state/0.1","run_id":"original-run","status":"resuming","revision":9,"updated_at":"2026-10-16T00:00:00.000Z","result_available":false,"result_availability":{},"next_action":{"kind":"none"}}
  let limits : @publication.CommittedPublicationLimits = {
    wire_bytes: 65536,
    nodes: 1024,
    depth: 16,
  }
  assert_true(later.after_original_status(resuming, limits, 1999L) is Err(_))
  assert_true(later.after_original_status(resuming, limits, 2000L) is Ok(_))
  connection.seal()
  let closed : InstalledLocalEffectWait = { reference, failure: None, }
  failure.lend(closed, connection)
  assert_true(closed.failure is None)
  connection.release()
  other.seal()
  other.release()
}
