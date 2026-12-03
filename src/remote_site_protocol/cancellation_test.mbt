///|
test "unseen cancellation is durable before admission and cannot start" {
  let request = coordinator_request("cancel-unseen", 91)
  let owner = journal()
  let admission = @remote_site_protocol.prepare_dispatch_cancellation(
    owner, request,
  ).unwrap()
  let body = @remote_site_protocol.dispatch_admission_durable_json(admission).unwrap()
  assert_true(
    @remote_site_protocol.commit_dispatch_acceptance(admission, false)
    is Err(DurabilityUnconfirmed),
  )
  let (_, record) = @remote_site_protocol.commit_dispatch_acceptance(
    admission, true,
  ).unwrap()
  assert_eq(@remote_site_protocol.dispatch_record_state_codes(record)[0], 5)
  assert_eq(@remote_site_protocol.dispatch_record_state_codes(record)[2], 2)
  assert_false(@remote_site_protocol.remote_runtime_record_startable(record))
  assert_eq(
    @remote_site_protocol.dispatch_record_durable_json(record).unwrap(),
    body,
  )
  let restored = @remote_site_protocol.restore_durable_dispatch_record(
    journal(),
    @remote_site_protocol.admit_durable_dispatch_record(@utf8.encode(body)).unwrap(),
  ).unwrap()
  assert_eq(@remote_site_protocol.dispatch_record_state_codes(restored)[0], 5)
  assert_eq(@remote_site_protocol.dispatch_record_state_codes(restored)[2], 2)
  let (_, resent) = @remote_site_protocol.commit_dispatch_acceptance(
    @remote_site_protocol.prepare_dispatch_acceptance(owner, request).unwrap(),
    true,
  ).unwrap()
  assert_eq(@remote_site_protocol.dispatch_record_state_codes(resent)[0], 5)
  assert_eq(
    @remote_site_protocol.dispatch_record_revision(resent),
    @remote_site_protocol.dispatch_record_revision(record),
  )
}

///|
test "cancellation admission preserves an existing dispatch owner" {
  let request = coordinator_request("cancel-existing", 92)
  let owner = journal()
  let (_, record) = @remote_site_protocol.commit_dispatch_acceptance(
    @remote_site_protocol.prepare_dispatch_acceptance(owner, request).unwrap(),
    true,
  ).unwrap()
  let (_, same) = @remote_site_protocol.commit_dispatch_acceptance(
    @remote_site_protocol.prepare_dispatch_cancellation(owner, request).unwrap(),
    true,
  ).unwrap()
  assert_eq(
    @remote_site_protocol.dispatch_record_state_codes(same)[0],
    @remote_site_protocol.dispatch_record_state_codes(record)[0],
  )
  assert_eq(@remote_site_protocol.dispatch_record_state_codes(same)[2], 0)
  assert_eq(
    @remote_site_protocol.dispatch_record_revision(same),
    @remote_site_protocol.dispatch_record_revision(record),
  )
}

///|
test "cancel wire binds the original request and carries no start materials" {
  let original = coordinator_request("cancel-wire", 93)
  let body = @remote_site_protocol.remote_poll_cancel_json(original).unwrap()
  let admitted = @remote_site_protocol.admit_remote_poll_cancel_json(body).unwrap()
  let operation = @remote_site_protocol.admit_remote_poll_operation_json(body).unwrap()
  assert_true(@remote_site_protocol.remote_poll_operation_is_cancel(operation))
  assert_false(@remote_site_protocol.remote_poll_operation_is_query(operation))
  assert_false(
    @remote_site_protocol.remote_poll_operation_is_release(operation),
  )
  assert_eq(
    @remote_site_protocol.dispatch_request_identity(
      @remote_site_protocol.remote_poll_operation_request(operation),
    ),
    @remote_site_protocol.dispatch_request_identity(original),
  )
  assert_eq(
    @remote_site_protocol.dispatch_request_identity(admitted),
    @remote_site_protocol.dispatch_request_identity(original),
  )
  assert_true(
    @remote_site_protocol.admit_remote_poll_dispatch_json(body)
    is Err(InvalidDispatch),
  )
  assert_true(
    @remote_site_protocol.admit_remote_poll_cancel_json(
      @remote_site_protocol.remote_poll_query_json(original).unwrap(),
    )
    is Err(InvalidDispatch),
  )
  assert_true(
    @remote_site_protocol.admit_remote_poll_cancel_json(
      body.replace(old="site-a", new="site-b"),
    )
    is Err(InvalidDispatch),
  )
  assert_true(
    @remote_site_protocol.admit_remote_poll_cancel_json(
      body.replace(old="coordinator-a", new="coordinator-b"),
    )
    is Err(InvalidDispatch),
  )
}

///|
test "Coordinator admits durable unseen cancellation and replay without execution" {
  let request = coordinator_request("cancel-observation", 94)
  let (_, site_record) = @remote_site_protocol.commit_dispatch_acceptance(
    @remote_site_protocol.prepare_dispatch_cancellation(journal(), request).unwrap(),
    true,
  ).unwrap()
  let (_, coordinator) = @remote_site_protocol.commit_coordinator_dispatch_intent(
    @remote_site_protocol.prepare_coordinator_dispatch_intent(
      @remote_site_protocol.create_coordinator_dispatch_journal("coordinator-a").unwrap(),
      request,
    ).unwrap(),
    true,
  ).unwrap()
  @remote_site_protocol.commit_coordinator_dispatch_transition(
    @remote_site_protocol.prepare_coordinator_outcome_unknown(coordinator).unwrap(),
    true,
  ).unwrap()
  let status = @remote_site_protocol.remote_dispatch_status_json(
    site_record,
    None,
    None,
    None,
  ).unwrap()
  let response = @remote_site_protocol.admit_remote_dispatch_response_json(
    status,
    request,
    StatusReply,
  ).unwrap()
  let transition = @remote_site_protocol.prepare_coordinator_response_observation(
    coordinator, response,
  ).unwrap()
  @remote_site_protocol.commit_coordinator_dispatch_transition(transition, true).unwrap()
  let observation = @remote_site_protocol.coordinator_execution_observation(
    coordinator, "coordinator-a", "sha256:0000000000000000000000000000000000000000000000000000000000000000",
    "task-a",
  ).unwrap()
  assert_eq(observation.execution, Some(ExecutionCancelled))
  assert_true(observation.execution_terminal)
  assert_true(observation.cleanup_complete)
  let replay = @remote_site_protocol.prepare_coordinator_response_observation(
    coordinator, response,
  ).unwrap()
  assert_true(
    @remote_site_protocol.coordinator_dispatch_transition_is_replay(replay),
  )
  let revision = @remote_site_protocol.coordinator_dispatch_record_revision(
    coordinator,
  )
  @remote_site_protocol.commit_coordinator_dispatch_transition(replay, true).unwrap()
  assert_eq(
    @remote_site_protocol.coordinator_dispatch_record_revision(coordinator),
    revision,
  )
}
