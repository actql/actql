///|
extern "js" fn mock_effect_fixture_value() -> MockEffectValue = "() => ({})"

///|
extern "js" fn mock_effect_fixture_facts(
  prepared : MockEffectValue,
  compilation : MockEffectValue,
  allowed : MockEffectValue,
  definition : MockEffectValue,
  identity : MockEffectValue,
) -> MockEffectValue = "(prepared, compilation, allowed, definition, identity) => ({prepared, compilation, allowed, definition, identity})"

///|
extern "js" fn mock_effect_fixture_observation(
  read : (MockEffectValue) -> MockEffectValue,
) -> MockEffectValue = "limits => ({limits, statusFor(){}, closeFor(){}})"

///|
extern "js" fn mock_effect_fixture_error_code(
  error : MockEffectValue,
) -> String = "error => error.code"

///|
test "Mock file resources reuse the exact Run token and provider limits until retirement" {
  let owner = mock_effect_run_owner()
  let prepared = mock_effect_fixture_value()
  let compilation = mock_effect_fixture_value()
  let allowed = mock_effect_fixture_value()
  let definition = mock_effect_fixture_value()
  let identity = mock_effect_fixture_value()
  let limits = mock_effect_fixture_value()
  let received : Ref[MockEffectValue] = Ref(mock_effect_undefined())
  let calls = []
  let binding = (given_prepared, given_allowed, given_definition) => {
    if !physical_equal(given_prepared, prepared) {
      panic()
    }
    if !physical_equal(given_allowed, allowed) {
      panic()
    }
    if !physical_equal(given_definition, definition) {
      panic()
    }
    calls.push("bind")
    mock_effect_fixture_value()
  }
  let current = () => calls.push("project")
  let publication = () => calls.push("publication")
  let facts = mock_effect_fixture_facts(
    prepared, compilation, allowed, definition, identity,
  )
  owner.retain_if_installed(facts, current, publication, binding)
  assert_eq(calls.length(), 0)
  owner.install_observation(
    mock_effect_fixture_observation(token => {
      calls.push("limits")
      received.val = token
      limits
    }),
  )
  owner.retain_if_installed(facts, current, publication, binding)
  assert_eq(calls, ["project", "bind", "limits", "project", "publication"])
  let token = owner.bind_run(facts, current, publication, (_, _, _) => panic())
  assert_true(physical_equal(token, received.val))
  assert_true(physical_equal(owner.limits(token, current, publication), limits))
  let unrelated = mock_effect_fixture_facts(
    prepared,
    compilation,
    allowed,
    mock_effect_fixture_value(),
    identity,
  )
  let rejected = mock_effect_attempt(
    () => {
      owner.bind_run(unrelated, current, publication, (_, _, _) => panic())
      |> ignore
    },
    () => Ok(()),
    cause => Err(cause),
  )
  guard rejected is Err(cause) else {
    fail("accepted another effect definition")
  }
  assert_eq(
    mock_effect_fixture_error_code(cause),
    "ForeignInstalledMockEffectRun",
  )
  owner.retire()
  let retired = mock_effect_attempt(
    () => owner.require_current(token, current, publication),
    () => Ok(()),
    cause => Err(cause),
  )
  guard retired is Err(cause) else { fail("accepted a retired token") }
  assert_eq(
    mock_effect_fixture_error_code(cause),
    "ForeignInstalledMockEffectRun",
  )
}
