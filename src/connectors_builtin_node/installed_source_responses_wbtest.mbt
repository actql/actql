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

///|
test "installed source releases settled list originals while preserving earlier borrows and the request count" {
  let responses = client_installed_source_responses_new(true)
  let borrowed = original_source_response_fixture()
  let acknowledged_retry = original_source_response_fixture()
  let delivered = original_source_response_fixture()
  let refused = original_source_response_fixture()
  assert_true(client_installed_source_responses_retain(responses, borrowed, 3))
  assert_true(
    client_installed_source_responses_retain(responses, acknowledged_retry, 3),
  )
  client_installed_source_responses_release(responses)
  client_installed_source_responses_release(responses)
  assert_true(client_installed_source_responses_retain(responses, delivered, 3))
  client_installed_source_responses_release(responses)
  assert_false(client_installed_source_responses_retain(responses, refused, 3))
  assert_true(
    physical_equal(client_installed_source_responses_last(responses), refused),
  )
  guard responses.managed_originals is Some(originals) else {
    fail("managed reader must own its outstanding originals")
  }
  assert_eq(originals.length(), 2)
  assert_true(physical_equal(originals[0], borrowed))
  assert_true(physical_equal(originals[1], refused))
}

///|
extern "js" fn installed_settlement_fixture_count(
  count : Double,
) -> JsInstalledSourceSettlementValue =
  #|count => count

///|
extern "js" fn refuse_installed_settlement_fixture(
  cause : JsSourcePageOutcome,
) -> @js_async.Promise[Unit] =
  #|cause => Promise.reject(cause)

///|
async test "managed retry releases the original only after settlement and its final current check" {
  let responses = client_installed_source_responses_new(true)
  let first = original_source_response_fixture()
  let retry = original_source_response_fixture()
  let interrupted = original_source_response_fixture()
  let charge = installed_settlement_fixture_count(7.0)
  let cause = failed_source_page("current changed")
  let owner = client_installed_source_response_settlement_new(responses, "read")
  let events : Array[String] = []
  let verify = () => @js_async.Promise::from_async(() => events.push("current"))
  let consume = original => {
    @js_async.Promise::from_async(() => {
      assert_true(physical_equal(original, charge))
      events.push("settled")
      installed_settlement_fixture_count(0.0)
    })
  }
  let inspect = () => installed_settlement_fixture_count(0.0)
  assert_true(client_installed_source_responses_retain(responses, first, 3))
  assert_true(client_installed_source_responses_retain(responses, retry, 3))
  client_installed_source_response_settlement_record(owner, charge)
  let acknowledged = settle_installed_source_response(
    owner,
    Retry,
    inspect,
    verify,
    consume,
  )
  assert_true(acknowledged is Ok(_))
  assert_eq(events, ["current", "settled", "current"])
  assert_true(
    source_response_is_absent(client_installed_source_responses_last(responses)),
  )
  assert_true(
    client_installed_source_responses_retain(responses, interrupted, 3),
  )
  client_installed_source_response_settlement_record(owner, charge)
  let refused = settle_installed_source_response(
    owner,
    Retry,
    inspect,
    () => {
      if events.length() == 3 {
        verify()
      } else {
        refuse_installed_settlement_fixture(cause)
      }
    },
    consume,
  )
  guard refused is Err(actual) else {
    fail("the failed final current check must refuse")
  }
  assert_true(physical_equal(actual, cause))
  assert_eq(events, ["current", "settled", "current", "current", "settled"])
  assert_true(owner.charge is None)
  assert_true(
    physical_equal(
      client_installed_source_responses_last(responses),
      interrupted,
    ),
  )
  guard responses.managed_originals is Some(originals) else {
    fail("the reader must retain outstanding responses")
  }
  assert_eq(originals.length(), 2)
  assert_true(physical_equal(originals[0], first))
  assert_true(physical_equal(originals[1], interrupted))
}
