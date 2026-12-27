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
