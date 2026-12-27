///|
test "approved Model return matches the answer connection and original Run" {
  let registry = @host.ClientLocalConnectionOwner::new()
  guard registry.connect() is Some(answer) && registry.connect() is Some(other) else {
    fail("fixture connections unavailable")
  }
  let reference : InstalledLocalRunRef = {
    namespace_id: "workspace",
    scope: "scope",
    definition_cid: "run",
  }
  let local_return : InstalledModelAnswerReturn = {
    owner: LocalAnswerWait(answer),
    reference,
    unconfirmed: false,
  }
  assert_true(local_return.matches(LocalAnswerWait(answer), reference))
  assert_false(local_return.matches(LocalAnswerWait(other), reference))
  assert_false(
    local_return.matches(LocalAnswerWait(answer), {
      ..reference,
      scope: "other",
    }),
  )
  assert_false(
    local_return.matches(LocalAnswerWait(answer), {
      ..reference,
      definition_cid: "other",
    }),
  )
  let https : InstalledModelAnswerReturn = {
    owner: HttpsAnswerWait("reviewer", "realization"),
    reference,
    unconfirmed: true,
  }
  assert_true(
    https.matches(HttpsAnswerWait("reviewer", "realization"), reference),
  )
  assert_false(
    https.matches(HttpsAnswerWait("other", "realization"), reference),
  )
  assert_false(https.matches(HttpsAnswerWait("reviewer", "other"), reference))
  assert_false(https.matches(LocalAnswerWait(answer), reference))
}
