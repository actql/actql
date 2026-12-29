///|
test "Host HTTP response classification uses the complete success range" {
  assert_false(@client_sdk.host_http_response_succeeded(199))
  assert_true(@client_sdk.host_http_response_succeeded(200))
  assert_true(@client_sdk.host_http_response_succeeded(299))
  assert_false(@client_sdk.host_http_response_succeeded(300))
}

///|
test "Host HTTP failure preserves only bounded codes and exact read refusals" {
  assert_true(
    @client_sdk.classify_host_http_failure(
      "read",
      403,
      Some("ResultAccessDenied"),
    )
    is OwnedReadRefusal("ResultAccessDenied"),
  )
  assert_true(
    @client_sdk.classify_host_http_failure(
      "read",
      403,
      Some("ClientAuthenticationDenied"),
    )
    is OwnedReadRefusal("ClientAuthenticationDenied"),
  )
  assert_true(
    @client_sdk.classify_host_http_failure(
      "attach",
      403,
      Some("ResultAccessDenied"),
    )
    is Refused("ResultAccessDenied"),
  )
  assert_true(
    @client_sdk.classify_host_http_failure("read", 503, Some("Other_A9"))
    is Refused("Other_A9"),
  )
  let denied = Some("ClientConnectionDenied")
  assert_true(
    @client_sdk.classify_host_http_failure("read", 403, denied)
    is ReadAttemptRefusal("ClientConnectionDenied"),
  )
  for (route, status) in [("read", 503), ("attach", 403)] {
    assert_true(
      @client_sdk.classify_host_http_failure(route, status, denied)
      is Refused("ClientConnectionDenied"),
    )
  }
  assert_true(
    @client_sdk.classify_host_http_failure("read", 403, None)
    is Refused("HostHTTP403"),
  )
  assert_true(
    @client_sdk.classify_host_http_failure("read", 403, Some("OtherDenied"))
    is Refused("OtherDenied"),
  )
  for code in ["", "_Invalid", "A\n", "Aé", "A".repeat(81)] {
    assert_true(
      @client_sdk.classify_host_http_failure("read", 503, Some(code))
      is Refused("HostHTTP503"),
    )
  }
  let maximum = "A".repeat(80)
  assert_true(
    match @client_sdk.classify_host_http_failure("read", 503, Some(maximum)) {
      Refused(code) => code == maximum
      _ => false
    },
  )
}

///|
test "a run start denial belongs only to the refused HTTPS invocation" {
  for operation in ["submit-intent", "submit-named-intent"] {
    assert_true(
      @client_sdk.classify_host_http_failure(
        operation,
        403,
        Some("ClientRunStartDenied"),
      )
      is Refused("ClientRunStartDenied"),
    )
    for
      (status, code) in [
        (503, "ClientRunStartDenied"),
        (403, "ClientConnectionDenied"),
      ] {
      assert_true(
        @client_sdk.classify_host_http_failure(operation, status, Some(code))
        is SubmissionUnknown(_),
      )
    }
  }
}

///|
test "Host HTTP failure keeps the original outcome of each submission unknown" {
  for operation in ["submit-intent", "submit-named-intent", "restart-intent"] {
    assert_true(@client_sdk.host_operation_is_submission(operation))
    assert_true(
      @client_sdk.classify_host_http_failure(
        operation,
        409,
        Some("HostRefused"),
      )
      is SubmissionUnknown("HostRefused"),
    )
  }
  assert_false(@client_sdk.host_operation_is_submission("lookup-submission"))
}
