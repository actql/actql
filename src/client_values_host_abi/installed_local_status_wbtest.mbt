///|
test "only confirmed Model completion reselects status under the original authorization" {
  let mut reads = 0
  let read = () => {
    reads += 1
    Ok(6)
  }
  let first : Result[Int32, String] = Ok(5)
  assert_eq(status_after_model_completion(first, Ok(false), read), first)
  for issue in ["commit unknown", "cleanup pending", "access denied"] {
    assert_eq(
      status_after_model_completion(first, Err(issue), read),
      Err(issue),
    )
  }
  assert_eq(reads, 0)
  assert_eq(status_after_model_completion(first, Ok(true), read), Ok(6))
  assert_eq(reads, 1)
  assert_eq(
    status_after_model_completion(first, Ok(true), () => {
      reads += 1
      Err("revoked")
    }),
    Err("revoked"),
  )
  assert_eq(reads, 2)
}

///|
test "published status waits for a sibling Model answer in the same authority scope" {
  let run : InstalledLocalRunRef = {
    namespace_id: "workspace",
    scope: "scope",
    definition_cid: "a",
  }
  let sibling = { ..run, definition_cid: "b", }
  let answer : InstalledModelAnswerReturn = {
    reference: sibling,
    unconfirmed: false,
  }
  assert_true(answer.owns_sibling_read(Some(sibling), run))
  assert_false(answer.owns_sibling_read(Some(sibling), sibling))
  assert_false(answer.owns_sibling_read(Some(run), run))
  assert_false(answer.owns_sibling_read(None, run))
  assert_false(
    answer.owns_sibling_read(Some(sibling), { ..run, scope: "other", }),
  )
  assert_false(
    answer.owns_sibling_read(Some(sibling), { ..run, namespace_id: "other", }),
  )
  answer.unconfirmed = true
  assert_false(answer.owns_sibling_read(Some(sibling), run))
}

///|
test "status parks only for the matching Model answer's pending Read return" {
  let run : InstalledLocalRunRef = {
    namespace_id: "workspace",
    scope: "scope",
    definition_cid: "original",
  }
  let answer : InstalledModelAnswerReturn = {
    reference: run,
    unconfirmed: false,
  }
  let pending = InstalledLocalRuntimeIssue::Adoption(
    OriginalResourceScopePending,
  )
  assert_true(answer.defers_status_read(run, pending))
  assert_false(
    answer.defers_status_read({ ..run, definition_cid: "other", }, pending),
  )
  assert_false(
    answer.defers_status_read(run, Adoption(Journal(AuthorizationDenied))),
  )
  assert_false(answer.defers_status_read(run, Adoption(CustodyLost)))
  answer.unconfirmed = true
  assert_false(answer.defers_status_read(run, pending))
}
