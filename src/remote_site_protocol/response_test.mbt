///|
test "remote dispatch response admits exact state and request binding" {
  let request = coordinator_request("dispatch-response", 21)
  let body = "{\"version\":\"actql-remote-dispatch-response/0.1\",\"dispatch_request_cid\":\"" +
    @remote_site_protocol.dispatch_request_identity(request) +
    "\",\"revision\":2,\"state\":[3,2,0,1,0]}"
  let response = @remote_site_protocol.admit_remote_dispatch_response_json(
    body,
    request,
    DispatchReply,
  ).unwrap()
  assert_eq(
    @remote_site_protocol.remote_dispatch_response_kind(response),
    DispatchReply,
  )
  assert_eq(
    @remote_site_protocol.remote_dispatch_response_revision(response),
    2,
  )
  assert_false(
    @remote_site_protocol.remote_dispatch_response_is_acceptance(response),
  )
  let journal = @remote_site_protocol.create_coordinator_dispatch_journal(
    "coordinator-a",
  ).unwrap()
  let (_, record) = @remote_site_protocol.commit_coordinator_dispatch_intent(
    @remote_site_protocol.prepare_coordinator_dispatch_intent(journal, request).unwrap(),
    true,
  ).unwrap()
  let transition = @remote_site_protocol.prepare_coordinator_response_observation(
    record, response,
  ).unwrap()
  @remote_site_protocol.commit_coordinator_dispatch_transition(transition, true).unwrap()
  assert_true(
    !@remote_site_protocol.coordinator_completion_evidence_available(record),
  )
}

///|
test "remote dispatch status encoder round trips an evidence-free record" {
  let request = coordinator_request("dispatch-status-encoder", 25)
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
  let accepted = @remote_site_protocol.admit_remote_dispatch_response_json(
    @remote_site_protocol.remote_dispatch_reply_json(record).unwrap(),
    request,
    DispatchReply,
  ).unwrap()
  assert_true(
    @remote_site_protocol.remote_dispatch_response_is_acceptance(accepted),
  )
  let body = @remote_site_protocol.remote_dispatch_status_json(
    record,
    None,
    None,
    None,
  ).unwrap()
  let response = @remote_site_protocol.admit_remote_dispatch_response_json(
    body,
    request,
    StatusReply,
  ).unwrap()
  assert_eq(
    @remote_site_protocol.remote_dispatch_response_revision(response),
    0,
  )
  assert_false(
    @remote_site_protocol.remote_dispatch_response_is_acceptance(response),
  )
  let candidates : Array[
    (
      Int32,
      @remote_site_protocol.GatewayOperation,
      @remote_site_protocol.DispatchRequest,
    ),
  ] = [
    (0, SendDispatch(true), request),
    (1, ReleaseDispatch, request),
    (2, QueryDispatch, request),
  ]
  assert_true(
    @remote_site_protocol.correlate_gateway_reply(body, candidates)
    is Observe(1, ReleaseDispatch, _),
  )
  assert_true(
    @remote_site_protocol.correlate_gateway_reply(
      @remote_site_protocol.remote_dispatch_reply_json(record).unwrap(),
      candidates,
    )
    is Observe(0, SendDispatch(true), _),
  )
  assert_true(
    @remote_site_protocol.correlate_gateway_reply(
      @remote_site_protocol.remote_poll_not_seen_json(request).unwrap(),
      candidates,
    )
    is NotSeen(2),
  )
  assert_true(
    @remote_site_protocol.gateway_delivery(SendDispatch(false), accepted, None)
    is AwaitExecution,
  )
  assert_true(
    @remote_site_protocol.gateway_delivery(SendDispatch(true), response, None)
    is CompleteDelivery,
  )
  assert_true(
    @remote_site_protocol.gateway_delivery(
      ReleaseDispatch,
      response,
      Some(_ => false),
    )
    is RetainDelivery,
  )
  assert_true(
    @remote_site_protocol.gateway_delivery(
      CancelDispatch,
      response,
      Some(op => op is CancelDispatch),
    )
    is CompleteDelivery,
  )
}

///|
test "remote status response admits the complete managed evidence tuple" {
  let request = coordinator_request("dispatch-status", 22)
  let (evidence, subject, measurement) = managed_output_for_coordinator(request)
  let evidence_wire = @remote_site_protocol.remote_execution_evidence_json(
    evidence,
  ).unwrap()
  let subject_wire = @remote_site_protocol.remote_managed_output_subject_json(
    subject,
  ).unwrap()
  let measurement_wire = @remote_site_protocol.remote_managed_output_measurement_json(
    measurement,
  ).unwrap()
  let writer = @encode.writer(524288, 64, 3)
  @encode.begin_object(writer)
  @encode.key(writer, "version")
  @encode.string_value(writer, "actql-remote-dispatch-status/0.1")
  @encode.key(writer, "dispatch_request_cid")
  @encode.string_value(
    writer,
    @remote_site_protocol.dispatch_request_identity(request),
  )
  @encode.key(writer, "revision")
  @encode.number_value(writer, 5.0)
  @encode.key(writer, "state")
  @encode.begin_array(writer)
  for value in [3, 2, 0, 1, 0] {
    @encode.number_value(writer, value.to_double())
  }
  @encode.end_array(writer)
  @encode.key(writer, "evidence")
  @encode.begin_object(writer)
  @encode.key(writer, "cid")
  @encode.string_value(
    writer,
    @remote_site_protocol.remote_execution_evidence_cid(evidence),
  )
  @encode.key(writer, "wire")
  @encode.string_value(writer, evidence_wire)
  @encode.end_object(writer)
  @encode.key(writer, "subject")
  @encode.begin_object(writer)
  @encode.key(writer, "cid")
  @encode.string_value(
    writer,
    @remote_site_protocol.remote_managed_output_subject_cid(subject),
  )
  @encode.key(writer, "wire")
  @encode.string_value(writer, subject_wire)
  @encode.end_object(writer)
  @encode.key(writer, "measurement")
  @encode.begin_object(writer)
  @encode.key(writer, "cid")
  @encode.string_value(
    writer,
    @remote_site_protocol.remote_managed_output_measurement_cid(measurement),
  )
  @encode.key(writer, "wire")
  @encode.string_value(writer, measurement_wire)
  @encode.end_object(writer)
  @encode.end_object(writer)
  let response = @remote_site_protocol.admit_remote_dispatch_response_json(
    @encode.finish(writer),
    request,
    StatusReply,
  ).unwrap()
  let journal = @remote_site_protocol.create_coordinator_dispatch_journal(
    "coordinator-a",
  ).unwrap()
  let (_, record) = @remote_site_protocol.commit_coordinator_dispatch_intent(
    @remote_site_protocol.prepare_coordinator_dispatch_intent(journal, request).unwrap(),
    true,
  ).unwrap()
  let transition = @remote_site_protocol.prepare_coordinator_response_observation(
    record, response,
  ).unwrap()
  @remote_site_protocol.commit_coordinator_dispatch_transition(transition, true).unwrap()
  assert_true(
    @remote_site_protocol.coordinator_completion_evidence_available(record),
  )
  let released = @remote_site_protocol.admit_remote_dispatch_response_json(
    "{\"version\":\"actql-remote-dispatch-status/0.1\",\"dispatch_request_cid\":\"" +
    @remote_site_protocol.dispatch_request_identity(request) +
    "\",\"revision\":6,\"state\":[3,2,2,0,0],\"evidence\":null,\"subject\":null,\"measurement\":null}",
    request,
    StatusReply,
  ).unwrap()
  let (_, never_observed) = @remote_site_protocol.commit_coordinator_dispatch_intent(
    @remote_site_protocol.prepare_coordinator_dispatch_intent(
      @remote_site_protocol.create_coordinator_dispatch_journal("coordinator-a").unwrap(),
      request,
    ).unwrap(),
    true,
  ).unwrap()
  assert_true(
    @remote_site_protocol.prepare_coordinator_output_release_observation(
      never_observed, response,
    )
    is Err(InvalidTransition),
  )
  assert_true(
    @remote_site_protocol.prepare_coordinator_output_release_observation(
      never_observed, released,
    )
    is Err(InvalidTransition),
  )
  let cancel_status = @remote_site_protocol.remote_dispatch_cancellation_cleanup_status(
    response,
  ).unwrap()
  @remote_site_protocol.commit_coordinator_dispatch_transition(
    @remote_site_protocol.prepare_coordinator_response_observation(
      never_observed, cancel_status,
    ).unwrap(),
    true,
  ).unwrap()
  assert_false(
    @remote_site_protocol.coordinator_completion_evidence_available(
      never_observed,
    ),
  )
  assert_false(
    @remote_site_protocol.coordinator_can_retire_cancellation_delivery(
      never_observed,
    ),
  )
  @remote_site_protocol.commit_coordinator_dispatch_transition(
    @remote_site_protocol.prepare_coordinator_response_observation(
      never_observed, released,
    ).unwrap(),
    true,
  ).unwrap()
  assert_true(
    @remote_site_protocol.coordinator_can_retire_cancellation_delivery(
      never_observed,
    ),
  )
  let transition = @remote_site_protocol.prepare_coordinator_output_release_observation(
    record, released,
  ).unwrap()
  assert_false(
    @remote_site_protocol.coordinator_can_retire_release_delivery(record),
  )
  @remote_site_protocol.commit_coordinator_dispatch_transition(transition, true).unwrap()
  assert_true(
    @remote_site_protocol.coordinator_can_retire_release_delivery(record),
  )
  assert_false(
    @remote_site_protocol.coordinator_completion_evidence_available(record),
  )
}

///|
test "remote response rejects foreign identity and partial evidence" {
  let request = coordinator_request("dispatch-invalid-response", 23)
  let foreign = coordinator_request("dispatch-foreign-response", 24)
  let response = "{\"version\":\"actql-remote-dispatch-response/0.1\",\"dispatch_request_cid\":\"" +
    @remote_site_protocol.dispatch_request_identity(foreign) +
    "\",\"revision\":0,\"state\":[0,0,0,0,0]}"
  assert_true(
    @remote_site_protocol.admit_remote_dispatch_response_json(
      response,
      request,
      DispatchReply,
    )
    is Err(InvalidDispatch),
  )
  let partial = "{\"version\":\"actql-remote-dispatch-status/0.1\",\"dispatch_request_cid\":\"" +
    @remote_site_protocol.dispatch_request_identity(request) +
    "\",\"revision\":0,\"state\":[0,0,0,0,0],\"evidence\":null,\"subject\":null}"
  assert_true(
    @remote_site_protocol.admit_remote_dispatch_response_json(
      partial,
      request,
      StatusReply,
    )
    is Err(InvalidDispatch),
  )
}

///|
test "gateway replay only acknowledges an output with its report ACK" {
  let output = "actql-remote-output-result/0.1"
  assert_true(
    @remote_site_protocol.gateway_replay_ack(output, false) is MissingOutputAck,
  )
  assert_true(
    @remote_site_protocol.gateway_replay_ack(output, true) is SendOutputAck,
  )
  assert_true(
    @remote_site_protocol.gateway_replay_ack(
      "actql-remote-dispatch-response/0.1", false,
    )
    is ConfirmObservation,
  )
}
