///|
// Source-level original reservation controls. No IO/Native/Host close is
// inferred from this completed-constructor accounting transition.
test "completed Native intake retains actual same output and spends no new grant" {
  let input = [1]
  let parent = begin_request_preparation(
    request_parent_fixture(input),
    input,
    client_local_resource_policy(),
  ).unwrap()
  let intent = @publication_host.prepare_client_submitted_intent(
    "{\"kind\":\"aql\",\"input\":{\"format\":\"sql\",\"text\":\"SELECT 1\"},\"parameters\":null}",
    8192, 128, 16,
  ).unwrap()
  reserve_request_native_intake_wire(parent, input, 65536).unwrap()
  let capacity = parent.capacity
  let before = @resources.ledger_usage(parent.ledger)
  assert_true(
    retain_request_submitted_intent(parent, input, intent) is Err(WrongPhase),
  )
  assert_true(
    finish_request_native_intake_wire(parent, [1], intent)
    is Err(ForeignOriginal),
  )
  assert_eq(@resources.ledger_usage(parent.ledger), before)
  finish_request_native_intake_wire(parent, input, intent).unwrap()
  let after = @resources.ledger_usage(parent.ledger)
  assert_true(after.reserved_retention_bytes < before.reserved_retention_bytes)
  assert_true(after.reserved_execution_bytes < before.reserved_execution_bytes)
  assert_eq(after.live_reservations, before.live_reservations)
  assert_eq(after.attempts, before.attempts)
  assert_true(physical_equal(parent.capacity, capacity))
  assert_true(physical_equal(parent.submitted_intent.unwrap(), intent))
  assert_true(
    reserve_request_native_intake_wire(parent, input, 131072) is Err(WrongPhase),
  )
  assert_true(
    finish_request_native_intake_wire(parent, input, intent) is Err(WrongPhase),
  )
  retain_request_submitted_intent(parent, input, intent).unwrap()
  abort_request_preparation_after_cleanup(parent).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}

///|
test "installed Source retains the same funded Intent and reply controls after Local and HTTPS intake" {
  let source : Json = {
    "version": "actql/0.1",
    "id": "packed-read",
    "stages": [
      {
        "id": "acquire",
        "inputs": {
          "remote": { "connector": "crm-main", "resource": "Test_Record__c" },
        },
        "steps": [
          { "filter": "Name <> 'record-2'", "as": "filtered" },
          { "select": ["Id", "Name", "External_Key__c"], "as": "captured" },
        ],
        "results": {
          "r": {
            "from": "captured",
            "fields": ["Id", "Name", "External_Key__c"],
          },
        },
      },
      {
        "id": "compute",
        "inputs": { "x": { "result": { "stage": "acquire", "result": "r" } } },
        "steps": [{ "select": ["External_Key__c", "Name"], "as": "out" }],
        "results": {
          "r": { "from": "out", "fields": ["External_Key__c", "Name"] },
        },
      },
    ],
    "results": { "records": { "from": { "stage": "compute", "result": "r" } } },
  }
  let text = Json::string(source.stringify())
  let intent_json : Json = {
    "kind": "aql",
    "input": { "format": "json", "text": text },
    "parameters": Json::null(),
  }
  let intent = @publication_host.prepare_client_submitted_intent(
    intent_json.stringify(),
    8192,
    128,
    16,
  ).unwrap()
  let scope = "sha256:" + "1".repeat(64)
  let envelope : Json = {
    "kind": "aql",
    "input": { "format": "json", "text": text },
    "parameters": Json::null(),
    "connection": {
      "mode": "local",
      "owner": "local",
      "durability": "durable",
      "consentRefs": [],
      "runners": [],
    },
    "submissionRef": {
      "epoch": {
        "version": "actql-submission-epoch/0.1",
        "authorityScopeCid": Json::string(scope),
        "epochNonce": Json::string("2".repeat(64)),
        "notBefore": Json::number(1798449830583.0),
        "expiresAt": Json::number(1798449890583.0),
        "authenticator": Json::string("3".repeat(64)),
      },
      "nonce": "packed-read-1",
    },
    "attemptRef": {
      "operation": "submit",
      "attemptId": "00000000-0000-0000-0000-000000000000",
    },
    "intentCid": Json::string(
      @publication_host.client_submitted_intent_cid(intent),
    ),
  }
  let wire = envelope.stringify()
  let prepare = (http, retained_limit) => {
    let input = [1]
    let policy = client_local_resource_policy()
    let ceiling = client_local_preparation_initial_limits(policy).unwrap()
    let initial_limits = match retained_limit {
      None => ceiling
      Some(retained_bytes) => { ..ceiling, retained_bytes, }
    }
    let parent = begin_request_preparation(
      request_parent_fixture(input, initial_limits=Some(initial_limits)),
      input,
      policy,
    ).unwrap()
    if http {
      reserve_request_http_input(parent, input, wire.length(), 2, 64, 65536).unwrap()
      prepare_request_http_json(parent, input, wire).unwrap()
    }
    match reserve_request_installed_submission_intake(parent, input, wire) {
      Ok(_) => ()
      Err(issue) => fail(@debug.to_string(issue))
    }
    (parent, input)
  }
  let (local_parent, local_input) = prepare(false, None)
  let (https, https_input) = prepare(true, None)
  let original = @resources.ledger_usage(https.ledger)
  let before = @resources.ledger_usage(local_parent.ledger)
  assert_true(
    original.reserved_retention_bytes > before.reserved_retention_bytes,
  )
  assert_true(
    original.reserved_execution_bytes > before.reserved_execution_bytes,
  )
  // The installed Source's connection, submission epoch, attempt and
  // Intent digest have 562 counted units and 20 values in the reply projection.
  let controls = (562L, 20L)
  assert_eq(wire.length(), 1465)
  finish_request_native_intake_wire(
    local_parent,
    local_input,
    intent,
    control_geometry=controls,
  ).unwrap()
  let work = @resources.begin_preparation_phase_work64(
    https.capacity,
    https_input,
    @resources.OwnDataScan,
    1L,
  ).unwrap()
  assert_true(
    finish_request_native_intake_wire(
      https,
      https_input,
      intent,
      control_geometry=controls,
      http_body_returned=true,
    )
    is Err(Capacity(WorkActive)),
  )
  assert_true(https.http_input is Some(_))
  assert_eq(@resources.ledger_usage(https.ledger), original)
  @resources.finish_preparation_phase_work64(work).unwrap() |> ignore
  finish_request_native_intake_wire(
    https,
    https_input,
    intent,
    control_geometry=controls,
    http_body_returned=true,
  ).unwrap()
  let local_held = @resources.ledger_usage(local_parent.ledger)
  let https_held = @resources.ledger_usage(https.ledger)
  assert_true(
    local_held.reserved_retention_bytes > before.reserved_retention_bytes,
  )
  assert_true(
    local_held.reserved_execution_bytes < before.reserved_execution_bytes,
  )
  assert_eq(local_held.live_reservations, before.live_reservations)
  assert_eq(local_held.attempts, before.attempts)
  assert_eq(
    https_held.reserved_retention_bytes,
    local_held.reserved_retention_bytes,
  )
  assert_eq(
    https_held.reserved_execution_bytes,
    local_held.reserved_execution_bytes,
  )
  assert_eq(https_held.live_reservations, original.live_reservations)
  assert_true(https.http_input is None)
  assert_true(physical_equal(https.submitted_intent.unwrap(), intent))
  let (short, short_input) = prepare(
    false,
    Some(local_held.reserved_retention_bytes - 1L),
  )
  let short_before = @resources.ledger_usage(short.ledger)
  assert_true(
    finish_request_native_intake_wire(
      short,
      short_input,
      intent,
      control_geometry=controls,
    )
    is Err(Capacity(Resource(RetentionLimit))),
  )
  assert_eq(@resources.ledger_usage(short.ledger), short_before)
  assert_true(physical_equal(short.submitted_intent.unwrap(), intent))
  let (exact, exact_input) = prepare(
    false,
    Some(local_held.reserved_retention_bytes),
  )
  finish_request_native_intake_wire(
    exact,
    exact_input,
    intent,
    control_geometry=controls,
  ).unwrap()
  assert_eq(@resources.ledger_usage(exact.ledger), local_held)
  abort_request_preparation_after_cleanup(local_parent).unwrap()
  abort_request_preparation_after_cleanup(https).unwrap()
  abort_request_preparation_after_cleanup(short).unwrap()
  abort_request_preparation_after_cleanup(exact).unwrap()
  assert_eq(@resources.ledger_usage(local_parent.ledger).live_reservations, 0)
  assert_eq(@resources.ledger_usage(https.ledger).live_reservations, 0)
  assert_eq(@resources.ledger_usage(short.ledger).live_reservations, 0)
  assert_eq(@resources.ledger_usage(exact.ledger).live_reservations, 0)
}

///|
test "failed Native intake return retains same output and original debit before exact retry" {
  let input = [1]
  let parent = begin_request_preparation(
    request_parent_fixture(input),
    input,
    client_local_resource_policy(),
  ).unwrap()
  let intent = @publication_host.prepare_client_submitted_intent(
    "{\"kind\":\"aql\",\"input\":{\"format\":\"sql\",\"text\":\"SELECT 1\"},\"parameters\":null}",
    8192, 128, 16,
  ).unwrap()
  let other = @publication_host.prepare_client_submitted_intent(
    "{\"kind\":\"aql\",\"input\":{\"format\":\"sql\",\"text\":\"SELECT 2\"},\"parameters\":null}",
    8192, 128, 16,
  ).unwrap()
  reserve_request_native_intake_wire(parent, input, 65536).unwrap()
  let before = @resources.ledger_usage(parent.ledger)
  let work = @resources.begin_preparation_phase_work64(
    parent.capacity,
    input,
    @resources.HeaderInspection,
    1L,
  ).unwrap()
  assert_true(
    finish_request_native_intake_wire(parent, input, intent)
    is Err(Capacity(WorkActive)),
  )
  assert_true(physical_equal(parent.submitted_intent.unwrap(), intent))
  assert_true(parent.native_intake_base is Some(_))
  assert_eq(parent.native_intake_wire_bytes, 65536)
  assert_eq(@resources.ledger_usage(parent.ledger), before)
  assert_true(
    finish_request_native_intake_wire(parent, input, other)
    is Err(ForeignOriginal),
  )
  assert_true(
    reserve_request_native_intake_wire(parent, input, 131072) is Err(WrongPhase),
  )
  assert_true(
    retain_request_submitted_intent(parent, input, intent) is Err(WrongPhase),
  )
  @resources.finish_preparation_phase_work64(work).unwrap() |> ignore
  finish_request_native_intake_wire(parent, input, intent).unwrap()
  match retain_request_submitted_intent(parent, input, intent) {
    Ok(_) => ()
    Err(Work(issue)) => fail("retained input work: " + @debug.to_string(issue))
    Err(Capacity(issue)) =>
      fail("retained input capacity: " + @debug.to_string(issue))
    Err(WrongPhase) => fail("retained input wrong phase")
    Err(ForeignOriginal) => fail("retained input foreign original")
    Err(_) => fail("retained input other issue")
  }
  assert_true(physical_equal(parent.submitted_intent.unwrap(), intent))
  abort_request_preparation_after_cleanup(parent).unwrap()
  assert_eq(@resources.ledger_usage(parent.ledger).live_reservations, 0)
}
