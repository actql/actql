///|
extern "js" fn original_source_response_fixture() -> JsInstalledSourceResponse = "() => Object.freeze({})"

///|
extern "js" fn source_response_is_absent(
  response : JsInstalledSourceResponse,
) -> Bool = "(response) => response === undefined"

///|
test "installed source retains the original refused response until cleanup" {
  for managed in [false, true] {
    let responses = client_installed_source_responses_new(managed)
    let first = original_source_response_fixture()
    let refused = original_source_response_fixture()
    assert_true(
      source_response_is_absent(
        client_installed_source_responses_last(responses),
      ),
    )
    assert_true(client_installed_source_responses_retain(responses, first, 1))
    assert_true(
      physical_equal(client_installed_source_responses_last(responses), first),
    )
    assert_false(
      client_installed_source_responses_retain(responses, refused, 1),
    )
    assert_true(
      physical_equal(client_installed_source_responses_last(responses), refused),
    )
    match responses.managed_originals {
      Some(originals) => {
        assert_true(managed)
        assert_eq(originals.length(), 2)
        assert_true(physical_equal(originals[0], first))
      }
      None => assert_false(managed)
    }
    client_installed_source_responses_clear(responses)
    assert_true(
      source_response_is_absent(
        client_installed_source_responses_last(responses),
      ),
    )
  }
}
