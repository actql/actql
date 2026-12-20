///|
fn coordinator_with_output_dispatch(
  output : @remote_site_protocol.RemotePollOutput,
) -> @remote_site_protocol.CoordinatorDispatchJournal {
  let request = @remote_site_protocol.remote_poll_output_request(output)
  let journal = @remote_site_protocol.create_coordinator_dispatch_journal(
    @remote_site_protocol.dispatch_request_journal_key(request)[0],
  ).unwrap()
  ignore(
    @remote_site_protocol.commit_coordinator_dispatch_intent(
      @remote_site_protocol.prepare_coordinator_dispatch_intent(
        journal, request,
      ).unwrap(),
      true,
    ).unwrap(),
  )
  journal
}

///|
test "Coordinator output success follows durable intent and unknown state" {
  let (output, payload_request, transfer_request, transfer_record) = output_result_fixture()
  let journal = coordinator_with_output_dispatch(output)
  let admission = @remote_site_protocol.prepare_coordinator_output_intent(
    journal, output, payload_request, transfer_request,
  ).unwrap()
  assert_eq(
    @remote_site_protocol.coordinator_output_intent_kind(admission),
    NewDispatch,
  )
  assert_true(
    @remote_site_protocol.commit_coordinator_output_intent(admission, false)
    is Err(DurabilityUnconfirmed),
  )
  let record = @remote_site_protocol.commit_coordinator_output_intent(
      @remote_site_protocol.prepare_coordinator_output_intent(
        journal, output, payload_request, transfer_request,
      ).unwrap(),
      true,
    ).unwrap().1
  assert_eq(@remote_site_protocol.coordinator_output_record_status(record), [
    "0", "0", "",
  ])
  assert_eq(
    @remote_site_protocol.coordinator_output_initial_poll_json(record),
    @remote_site_protocol.remote_poll_output_plan_json(
      @remote_site_protocol.remote_poll_output_request(output),
      @remote_site_protocol.remote_poll_output_intent(output),
    ),
  )
  ignore(
    @remote_site_protocol.commit_coordinator_output_transition(
      @remote_site_protocol.prepare_coordinator_output_unknown(record).unwrap(),
      true,
    ).unwrap(),
  )
  assert_eq(@remote_site_protocol.coordinator_output_record_status(record), [
    "1", "1", "",
  ])
  assert_true(
    @remote_site_protocol.coordinator_output_initial_poll_json(record)
    is Err(InvalidTransition),
  )
  let result = @remote_site_protocol.prepare_remote_output_result(
    output,
    payload_request,
    cid("eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee"),
    transfer_record,
  ).unwrap()
  ignore(
    @remote_site_protocol.commit_coordinator_output_transition(
      @remote_site_protocol.prepare_coordinator_output_success(record, result).unwrap(),
      true,
    ).unwrap(),
  )
  assert_eq(@remote_site_protocol.coordinator_output_record_status(record), [
    "2",
    "2",
    @remote_site_protocol.remote_output_result_identity(result),
  ])
  assert_true(
    @remote_site_protocol.prepare_coordinator_output_unknown(record)
    is Err(InvalidTransition),
  )
  assert_eq(
    @remote_site_protocol.coordinator_output_record_result_json(record),
    @remote_site_protocol.remote_output_result_json(result),
  )
}

///|
test "Coordinator restores an exact successful output without new execution" {
  let (output, payload_request, transfer_request, transfer_record) = output_result_fixture()
  let result = @remote_site_protocol.prepare_remote_output_result(
    output,
    payload_request,
    cid("eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee"),
    transfer_record,
  ).unwrap()
  let journal = coordinator_with_output_dispatch(output)
  let record = @remote_site_protocol.commit_coordinator_output_intent(
      @remote_site_protocol.prepare_coordinator_output_intent(
        journal, output, payload_request, transfer_request,
      ).unwrap(),
      true,
    ).unwrap().1
  ignore(
    @remote_site_protocol.restore_coordinator_output_record(
      record,
      4,
      2,
      @remote_site_protocol.remote_output_result_json(result).unwrap(),
    ).unwrap(),
  )
  assert_eq(@remote_site_protocol.coordinator_output_record_status(record), [
    "4",
    "2",
    @remote_site_protocol.remote_output_result_identity(result),
  ])
  let retry = @remote_site_protocol.prepare_coordinator_output_intent(
    journal, output, payload_request, transfer_request,
  ).unwrap()
  assert_eq(
    @remote_site_protocol.coordinator_output_intent_kind(retry),
    ExistingDispatch,
  )
  let same = @remote_site_protocol.commit_coordinator_output_intent(retry, true).unwrap().1
  assert_eq(
    @remote_site_protocol.coordinator_output_record_result_projection(same).unwrap()[0],
    @remote_site_protocol.remote_output_result_identity(result),
  )
}

///|
test "Coordinator output transitions issue exact durable bodies" {
  let (output, payload_request, transfer_request, transfer_record) = output_result_fixture()
  let subject = output_plan_subject(output, payload_request, transfer_request)
  let plan = @remote_site_protocol.prepare_remote_output_plan(
    output, subject, payload_request, transfer_request,
  ).unwrap()
  let journal = coordinator_with_output_dispatch(output)
  let record = @remote_site_protocol.commit_coordinator_output_intent(
      @remote_site_protocol.prepare_coordinator_output_intent(
        journal, output, payload_request, transfer_request,
      ).unwrap(),
      true,
    ).unwrap().1
  let (typed_poll, prepared_wire) = @remote_site_protocol.prepare_remote_output_plan_poll(
    @remote_site_protocol.remote_poll_output_request(output),
    @remote_site_protocol.remote_poll_output_intent(output),
  ).unwrap()
  let initial = @remote_site_protocol.prepare_durable_coordinator_output_record(
    typed_poll, plan,
  ).unwrap()
  assert_eq(
    @payload.publication_payload_request_identity(
      @remote_site_protocol.durable_coordinator_output_payload_request(initial),
    ),
    @payload.publication_payload_request_identity(payload_request),
  )
  let facts = @remote_site_protocol.durable_coordinator_output_publication_facts(
    initial,
  )
  assert_eq(
    facts.store_authority_cid,
    @payload.publication_payload_request_store_authority(payload_request),
  )
  assert_eq(
    facts.result_definition_cid,
    @payload.publication_payload_request_result_definition(payload_request),
  )
  assert_eq(
    facts.logical_relation_cid,
    @payload.publication_payload_request_logical_relation(payload_request),
  )
  assert_eq(
    facts.result_schema_cid,
    @payload.publication_payload_request_schema(payload_request),
  )
  assert_eq(
    facts.ordering_evidence_cid,
    @payload.publication_payload_request_ordering_evidence(payload_request),
  )
  assert_eq(
    facts.codec_contract_cid,
    @payload.publication_payload_request_codec(payload_request),
  )
  assert_eq(
    facts.row_count,
    @payload.publication_payload_request_row_count(payload_request),
  )
  assert_eq(
    facts.material_generation_cid,
    @payload.publication_payload_material_identity(payload_request),
  )
  let exact_poll = @remote_site_protocol.remote_poll_output_plan_json(
    @remote_site_protocol.remote_poll_output_request(output),
    @remote_site_protocol.remote_poll_output_intent(output),
  ).unwrap()
  assert_eq(prepared_wire, exact_poll)
  assert_eq(
    @remote_site_protocol.durable_coordinator_output_record_poll_json(initial),
    Ok(exact_poll),
  )
  // The Output request of the same retained plan: the same request and
  // intent under the Output version, admitted by an outbound Site as the
  // Output operation of that dispatch and not as a plan, and stable.
  let exact_output = @remote_site_protocol.remote_poll_output_json(
    @remote_site_protocol.remote_poll_output_request(output),
    @remote_site_protocol.remote_poll_output_intent(output),
  ).unwrap()
  assert_eq(
    @remote_site_protocol.durable_coordinator_output_request_json(initial),
    Ok(exact_output),
  )
  assert_eq(
    @remote_site_protocol.durable_coordinator_output_request_json(initial),
    Ok(exact_output),
  )
  assert_eq(
    exact_output.replace(
      old="\"version\":\"actql-remote-poll-output/0.1\"",
      new="\"version\":\"actql-remote-poll-output-plan/0.1\"",
    ),
    exact_poll,
  )
  let admitted = @remote_site_protocol.admit_remote_poll_output_json(
    exact_output,
  ).unwrap()
  assert_eq(
    @remote_site_protocol.dispatch_request_identity(
      @remote_site_protocol.remote_poll_output_request(admitted),
    ),
    @remote_site_protocol.dispatch_request_identity(
      @remote_site_protocol.remote_poll_output_request(output),
    ),
  )
  assert_eq(
    @remote_site_protocol.remote_output_intent_identity(
      @remote_site_protocol.remote_poll_output_intent(admitted),
    ),
    @remote_site_protocol.remote_output_intent_identity(
      @remote_site_protocol.remote_poll_output_intent(output),
    ),
  )
  assert_true(
    @remote_site_protocol.admit_remote_poll_output_plan_json(exact_output)
    is Err(_),
  )
  assert_true(
    @remote_site_protocol.admit_remote_poll_output_json(exact_poll) is Err(_),
  )
  // The issuer refuses an intent that names another dispatch; an admitted
  // Output record can never hold one, so the refusal sits in the issuer.
  assert_true(
    @remote_site_protocol.remote_poll_output_json(
      coordinator_request("dispatch-foreign", 2),
      @remote_site_protocol.remote_poll_output_intent(output),
    )
    is Err(DispatchIdentityMismatch),
  )
  let unknown = @remote_site_protocol.prepare_coordinator_output_unknown(record).unwrap()
  assert_eq(
    @remote_site_protocol.coordinator_output_transition_expected_revision(
      unknown,
    ),
    0,
  )
  let uncertain = @remote_site_protocol.advance_durable_coordinator_output_record(
    initial, unknown,
  ).unwrap()
  assert_eq(
    @remote_site_protocol.durable_coordinator_output_publication_facts(
      uncertain,
    ).store_authority_cid,
    facts.store_authority_cid,
  )
  let unknown_body = @remote_site_protocol.durable_coordinator_output_record_json(
    uncertain,
  )
  assert_eq(
    @remote_site_protocol.durable_coordinator_output_record_poll_json(uncertain),
    Ok(exact_poll),
  )
  assert_eq(
    @remote_site_protocol.coordinator_output_transition_durable_json(
      initial, unknown,
    ),
    Ok(unknown_body),
  )
  assert_true(unknown_body.contains("\"progress_state\":1"))
  ignore(
    @remote_site_protocol.commit_coordinator_output_transition(unknown, true).unwrap(),
  )
  let stale = @remote_site_protocol.prepare_coordinator_output_unknown(record).unwrap()
  assert_true(
    @remote_site_protocol.coordinator_output_transition_durable_json(
      initial, stale,
    )
    is Err(StateCollision),
  )
  let result = @remote_site_protocol.prepare_remote_output_result(
    output,
    payload_request,
    cid("eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee"),
    transfer_record,
  ).unwrap()
  let success = @remote_site_protocol.prepare_coordinator_output_success_json(
    record,
    @remote_site_protocol.remote_output_result_json(result).unwrap(),
  ).unwrap()
  assert_eq(
    @remote_site_protocol.coordinator_output_transition_expected_revision(
      success,
    ),
    1,
  )
  let success_body = @remote_site_protocol.coordinator_output_transition_durable_json(
    uncertain, success,
  ).unwrap()
  assert_true(success_body.contains("\"progress_state\":2"))
  assert_true(
    success_body.contains(
      @remote_site_protocol.remote_output_result_identity(result),
    ),
  )
  assert_true(
    @remote_site_protocol.prepare_coordinator_output_success_json(
      record,
      @remote_site_protocol.remote_output_result_json(result)
      .unwrap()
      .replace(
        old=@transfer.request_cid(transfer_request),
        new=cid(
          "ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff",
        ),
      ),
    )
    is Err(InvalidDispatch),
  )
  ignore(
    @remote_site_protocol.commit_coordinator_output_transition(success, true).unwrap(),
  )
  assert_eq(
    @remote_site_protocol.coordinator_output_record_result_json(record),
    @remote_site_protocol.remote_output_result_json(result),
  )
}

///|
test "durable output binds Transfer reply before preparing Result" {
  let (output, payload_request, transfer_request, committed) = output_result_fixture()
  let subject = output_plan_subject(output, payload_request, transfer_request)
  let plan = @remote_site_protocol.prepare_remote_output_plan(
    output, subject, payload_request, transfer_request,
  ).unwrap()
  let durable = @remote_site_protocol.prepare_durable_coordinator_output_record(
    output, plan,
  ).unwrap()
  assert_eq(
    @remote_site_protocol.durable_coordinator_output_transfer_request_cid(
      durable,
    ),
    @transfer.request_cid(transfer_request),
  )
  let reply = @transfer.remote_transfer_reply_json(committed).unwrap()
  assert_eq(
    @remote_site_protocol.durable_coordinator_output_admit_transfer_reply_json(
      durable, reply,
    ),
    Ok(reply),
  )
  let digest = cid(
    "eeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeeee",
  )
  let expected = @remote_site_protocol.prepare_remote_output_result(
    output, payload_request, digest, committed,
  ).unwrap()
  assert_eq(
    @remote_site_protocol.durable_coordinator_output_prepare_result_json(
      durable, reply, digest,
    ),
    @remote_site_protocol.remote_output_result_json(expected),
  )
  let foreign = reply.replace(
    old=@transfer.request_cid(transfer_request),
    new=cid("ffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff"),
  )
  assert_true(
    @remote_site_protocol.durable_coordinator_output_admit_transfer_reply_json(
      durable, foreign,
    )
    is Err(InvalidDispatch),
  )
  let incomplete = @transfer.remote_transfer_reply_json(
    @transfer.open_record(transfer_request),
  ).unwrap()
  assert_true(
    @remote_site_protocol.durable_coordinator_output_admit_transfer_reply_json(
      durable, incomplete,
    )
    is Err(InvalidDispatch),
  )
  assert_true(
    @remote_site_protocol.durable_coordinator_output_admit_transfer_reply_json(
      durable, "",
    )
    is Err(InvalidDispatch),
  )
  assert_true(
    @remote_site_protocol.durable_coordinator_output_prepare_result_json(
      durable, reply, "missing",
    )
    is Err(InvalidDispatch),
  )
}
