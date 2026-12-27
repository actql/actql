///|
test "outbound poll preserves the exact canonical dispatch request" {
  let request = coordinator_request("dispatch-poll", 31)
  let binding = @remote_site_protocol.prepare_remote_input_binding("{}", 16).unwrap()
  let body = @remote_site_protocol.remote_poll_dispatch_json(request, binding).unwrap()
  let admitted = @remote_site_protocol.admit_remote_poll_dispatch_json(body).unwrap()
  assert_eq(
    @remote_site_protocol.dispatch_request_identity(
      @remote_site_protocol.remote_poll_dispatch_request(admitted),
    ),
    @remote_site_protocol.dispatch_request_identity(request),
  )
  assert_eq(
    @remote_site_protocol.remote_input_binding_body(
      @remote_site_protocol.remote_poll_dispatch_input_binding(admitted),
    ),
    "{}",
  )
  assert_true(
    @remote_site_protocol.admit_remote_poll_dispatch_json(
      body.replace(old="site-a", new="site-b"),
    )
    is Err(InvalidDispatch),
  )
  assert_true(
    @remote_site_protocol.admit_remote_poll_dispatch_json(
      body.replace(old="{}", new="{\"changed\":true}"),
    )
    is Err(InvalidDispatch),
  )
}

///|
test "outbound query is distinct and not-seen binds the exact request" {
  let request = coordinator_request("dispatch-query", 33)
  let query = @remote_site_protocol.remote_poll_query_json(request).unwrap()
  let admitted = @remote_site_protocol.admit_remote_poll_operation_json(query).unwrap()
  assert_true(@remote_site_protocol.remote_poll_operation_is_query(admitted))
  assert_eq(
    @remote_site_protocol.dispatch_request_identity(
      @remote_site_protocol.remote_poll_operation_request(admitted),
    ),
    @remote_site_protocol.dispatch_request_identity(request),
  )
  assert_true(
    @remote_site_protocol.admit_remote_poll_dispatch_json(query)
    is Err(InvalidDispatch),
  )
  let not_seen = @remote_site_protocol.remote_poll_not_seen_json(request).unwrap()
  assert_eq(
    @remote_site_protocol.admit_remote_poll_not_seen_json(not_seen, request),
    Ok(()),
  )
  assert_true(
    @remote_site_protocol.admit_remote_poll_not_seen_json(
      not_seen,
      coordinator_request("dispatch-other", 34),
    )
    is Err(InvalidDispatch),
  )
}

///|
test "outbound release is distinct from dispatch and query" {
  let request = coordinator_request("dispatch-release", 35)
  let body = @remote_site_protocol.remote_poll_release_json(request).unwrap()
  let admitted = @remote_site_protocol.admit_remote_poll_operation_json(body).unwrap()
  assert_true(@remote_site_protocol.remote_poll_operation_is_release(admitted))
  assert_false(@remote_site_protocol.remote_poll_operation_is_query(admitted))
  assert_eq(
    @remote_site_protocol.dispatch_request_identity(
      @remote_site_protocol.remote_poll_operation_request(admitted),
    ),
    @remote_site_protocol.dispatch_request_identity(request),
  )
  assert_true(
    @remote_site_protocol.admit_remote_poll_dispatch_json(body)
    is Err(InvalidDispatch),
  )
  assert_true(
    @remote_site_protocol.admit_remote_poll_operation_json(
      body.replace(
        old="actql-remote-poll-release/0.1",
        new="actql-remote-poll-query/0.1",
      ),
    )
    is Ok(Query(_)),
  )
}

///|
test "outbound output carries exact intent without dispatch authority" {
  let request = coordinator_request("dispatch-output-poll", 36)
  let intent = @remote_site_protocol.prepare_remote_output_intent(
    request,
    output_intent_projection(),
  ).unwrap()
  let body = @remote_site_protocol.remote_poll_output_json(request, intent).unwrap()
  let admitted = @remote_site_protocol.admit_remote_poll_operation_json(body).unwrap()
  assert_true(@remote_site_protocol.remote_poll_operation_is_output(admitted))
  assert_false(@remote_site_protocol.remote_poll_operation_is_query(admitted))
  assert_false(@remote_site_protocol.remote_poll_operation_is_release(admitted))
  assert_eq(
    @remote_site_protocol.dispatch_request_identity(
      @remote_site_protocol.remote_poll_operation_request(admitted),
    ),
    @remote_site_protocol.dispatch_request_identity(request),
  )
  guard admitted is Output(output) else { fail("expected output operation") }
  let recovered_intent = @remote_site_protocol.remote_poll_output_intent(output)
  let projection = @remote_site_protocol.remote_output_intent_projection(
    recovered_intent,
  )
  let reconstructed = @remote_site_protocol.prepare_remote_output_intent(
    request, projection,
  ).unwrap()
  assert_eq(
    @remote_site_protocol.remote_output_intent_json(reconstructed),
    @remote_site_protocol.remote_output_intent_json(intent),
  )
  assert_eq(
    @remote_site_protocol.remote_output_intent_identity(
      @remote_site_protocol.remote_poll_output_intent(output),
    ),
    @remote_site_protocol.remote_output_intent_identity(intent),
  )
  assert_true(
    @remote_site_protocol.admit_remote_poll_dispatch_json(body)
    is Err(InvalidDispatch),
  )
  assert_true(
    @remote_site_protocol.admit_remote_poll_operation_json(
      body.replace(old="transfer-a", new="transfer-b"),
    )
    is Err(InvalidDispatch),
  )
}

///|
test "output planning is distinct from physical output execution" {
  let request = coordinator_request("dispatch-output-plan", 37)
  let intent = @remote_site_protocol.prepare_remote_output_intent(
    request,
    output_intent_projection(),
  ).unwrap()
  let body = @remote_site_protocol.remote_poll_output_plan_json(request, intent).unwrap()
  let admitted = @remote_site_protocol.admit_remote_poll_operation_json(body).unwrap()
  assert_true(
    @remote_site_protocol.remote_poll_operation_is_output_plan(admitted),
  )
  assert_false(@remote_site_protocol.remote_poll_operation_is_output(admitted))
  assert_false(@remote_site_protocol.remote_poll_operation_is_query(admitted))
  assert_false(@remote_site_protocol.remote_poll_operation_is_release(admitted))
  assert_eq(
    @remote_site_protocol.dispatch_request_identity(
      @remote_site_protocol.remote_poll_operation_request(admitted),
    ),
    @remote_site_protocol.dispatch_request_identity(request),
  )
  guard admitted is Plan(output) else { fail("expected output plan") }
  assert_eq(
    @remote_site_protocol.remote_output_intent_identity(
      @remote_site_protocol.remote_poll_output_intent(output),
    ),
    @remote_site_protocol.remote_output_intent_identity(intent),
  )
  assert_true(
    @remote_site_protocol.admit_remote_poll_output_json(body)
    is Err(InvalidDispatch),
  )
}

///|
test "Site reply is admitted as the same transport observation" {
  let request = coordinator_request("dispatch-reply", 32)
  let site = @site.create_site(
    "site-a",
    1,
    cid("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"),
    4,
    4,
    1048576L,
    1048576L,
  ).unwrap()
  let journal = @remote_site_protocol.create_site_dispatch_journal(
    site, "actql-remote-site/0.1",
  ).unwrap()
  let (_, record) = @remote_site_protocol.commit_dispatch_acceptance(
    @remote_site_protocol.prepare_dispatch_acceptance(journal, request).unwrap(),
    true,
  ).unwrap()
  let body = @remote_site_protocol.remote_dispatch_reply_json(record).unwrap()
  let response = @remote_site_protocol.admit_remote_dispatch_response_json(
    body,
    request,
    DispatchReply,
  ).unwrap()
  assert_eq(
    @remote_site_protocol.remote_dispatch_response_revision(response),
    0,
  )
}
