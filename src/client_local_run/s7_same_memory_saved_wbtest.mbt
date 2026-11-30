///|
priv struct S7MemoryPublicationKeys {
  index : String
  manifest : String
  receipt : String
  binding : String
  definition : String
  schema : String
  generation : String
}

///|
fn s7_memory_point(
  memory : @memory_test.MemoryJournal,
  table : String,
  key : String,
) -> Result[@host.ClientJournalPhysicalRow?, String] {
  @memory_test.read_memory_submission_point(
    memory,
    ReadKey({ namespace_name: table, key, }),
  )
}

///|
fn s7_memory_insert(
  memory : @memory_test.MemoryJournal,
  table : String,
  key : String,
  body : Bytes,
) -> Unit raise {
  let port = @memory_test.funded_memory_port()
  assert_eq(
    (port.insert)(memory, { namespace_name: table, key, }, body).unwrap(),
    0L,
  )
}

///|
fn s7_memory_inspect_run(
  row : @host.ClientJournalPhysicalRow,
) -> Result[@host.ClientRunJournalInspection, String] {
  @host.decode_client_run_journal_row_with_observation_originals(row.body)
  .map(decoded => {
    let value = decoded.0
    let inspected : @host.ClientRunJournalInspection = {
      request: value.request,
      definition: value.definition,
      checkpoint: None,
      cancellation_head: value.cancellation_head,
      task_materials_cid: value.task_materials_cid,
    }
    inspected
  })
  .map_err(_ => "invalid original memory Run")
}

///|
fn s7_memory_stage_run(
  memory : @memory_test.MemoryJournal,
  reference : @host.ClientSubmissionReferenceRecord,
  intent : @host.ClientSubmittedIntent,
  plan : LocalRunPlan,
  local_policy_original? : @host.ClientLocalRunPolicyOriginal? = None,
) -> Unit raise {
  let port = @memory_test.funded_memory_port()
  assert_true(
    @memory_test.memory_step_disposition(memory, port, BeginImmediate)
    is TransactionAcknowledged,
  )
  let read = (table, key) => s7_memory_point(memory, table, key)
  let request_id = @host.client_submission_reference_record_request_id(
    reference,
  )
  let preparing = read("client_submitted_intents", request_id).unwrap().unwrap()
  assert_eq(preparing.revision, 0L)
  assert_eq(
    @host.client_request_input_cid(plan.request),
    @host.client_submitted_intent_cid(intent),
  )
  let run_observation_originals = local_policy_original.map(_ => {
    @host.capture_client_run_observation_originals(
      plan.compiled,
      plan.definition,
    ).unwrap()
  })
  let (key, body, issued_revision, issued) = match
    @host.prepare_client_run_journal_append(
      plan.request,
      plan.definition,
      1024,
      (table, cursor) => {
        @memory_test.read_memory_submission_point(
          memory,
          ReadAfter({ namespace_name: table, key: cursor, }),
        )
      },
      read,
      s7_memory_inspect_run,
      () => Ok(()),
      "memory Run custody",
      local_policy_original~,
      run_observation_originals~,
    ) {
    Ok(Append(append)) => @host.client_run_journal_append_rows(append)
    _ => fail("Common did not select the first original memory Run append")
  }
  assert_eq(key, @host.client_request_scope_cid(plan.request))
  assert_eq(
    (port.compare_exchange)(
      memory,
      { namespace_name: "client_run_custody", key: "issued", },
      issued_revision,
      issued,
    ).unwrap(),
    1L,
  )
  s7_memory_insert(memory, "client_runs", key, body)
  let ready = @host.client_submitted_intent_journal_row_body(
    @host.client_submission_reference_record_wire(reference),
    intent,
    run_admission=Some((plan.request, local_run_definition_cid(plan), 0L)),
    run_state_observation=Some((0L, None)),
  ).unwrap()
  assert_eq(
    (port.compare_exchange)(
      memory,
      { namespace_name: "client_submitted_intents", key: request_id, },
      preparing.revision,
      ready,
    ).unwrap(),
    1L,
  )
  let (locator, bytes) = @host.client_saved_run_reference_locator(
    reference,
    plan.request,
    plan.definition,
  ).unwrap()
  s7_memory_insert(memory, "client_run_reference_index", locator, bytes)
  assert_true(
    @memory_test.memory_step_disposition(memory, port, Commit)
    is TransactionAcknowledged,
  )
}

///|
fn s7_drive_memory_publication(
  memory : @memory_test.MemoryJournal,
  original_request : @publication.PublicationContract,
  original_attempt : @publication.PublicationContract,
  index : @publication.PublicationContract,
  keys : S7MemoryPublicationKeys,
  write : () -> Unit raise,
  observe : () -> (
    @publication.PublicationContract,
    @publication.PublicationContract,
    S7MemoryPublicationKeys,
  )? raise,
  lose_ack : Bool,
) -> S7MemoryPublicationKeys raise {
  let original = @publication.project_publication_request_context(
    original_request,
  ).unwrap()
  let target = original.publication_target_cid
  let fact_names : Array[String] = []
  let counts_before = @memory_test.memory_write_counts(memory)
  let current = Ref(true)
  let mut observed = 0
  let mut attempts = 0
  let mut physical_commits = 0
  let denied = (issue : @publication.PublicationPublisherIssue) => {
    @debug.to_string(issue)
  }
  let drive_request = () => {
    @publication.drive_publication_publisher_request(
      original_request,
      target,
      () => current.val,
      fact => {
        fact_names.push(fact.stage)
        fact.namespace_id == original.namespace_id &&
        fact.authority_scope_cid == original.authority_scope_cid &&
        fact.run_definition_cid == original.run_definition_cid &&
        fact.publication_request_cid == original.publication_request_cid &&
        fact.public_index_entry_cid ==
        (if fact.stage == "request" { None } else { Some(keys.index) })
      },
      denied,
      () => {
        observed = observed + 1
        Ok(observe()) catch {
          error => Err(error.to_string())
        }
      },
      () => {
        attempts = attempts + 1
        Ok(original_attempt)
      },
      (publisher, attempt) => {
        publisher.drive_commit(
          original_request,
          attempt,
          target,
          index,
          denied,
          () => {
            physical_commits = physical_commits + 1
            try {
              write()
              if lose_ack {
                @publication.Unknown("original memory COMMIT response lost")
              } else {
                @publication.Committed(keys)
              }
            } catch {
              error => @publication.Refused(error.to_string())
            }
          },
          () => {
            Err("only definite index conflict permits immediate observation")
          },
        )
      },
    )
  }
  let first = drive_request()
  assert_eq(fact_names, ["request", "commit"])
  assert_eq((observed, attempts, physical_commits), (1, 1, 1))
  let after_commit = @memory_test.memory_write_counts(memory)
  assert_eq(after_commit.0, counts_before.0 + 1)
  if !lose_ack {
    return first.unwrap()
  }
  assert_true(first is Err("original memory COMMIT response lost"))
  let recovered = drive_request().unwrap()
  assert_eq(fact_names, ["request", "commit", "request", "return_committed"])
  assert_eq(recovered.index, keys.index)
  assert_eq(recovered.receipt, keys.receipt)
  assert_eq((observed, attempts, physical_commits), (2, 1, 1))
  assert_eq(@memory_test.memory_write_counts(memory), after_commit)
  current.val = false
  assert_true(drive_request() is Err("NotCurrent"))
  assert_eq(fact_names, ["request", "commit", "request", "return_committed"])
  assert_eq((observed, attempts, physical_commits), (2, 1, 1))
  assert_eq(@memory_test.memory_write_counts(memory), after_commit)
  recovered
}

///|
fn s7_memory_publish(
  memory : @memory_test.MemoryJournal,
  original : S7PublicationObservation,
  fields : Array[String],
  lose_ack : Bool,
) -> S7MemoryPublicationKeys raise {
  let current = original.account
  let plan = original.preflight.intent.plan
  let result = local_result_publication_contracts(original.result)
  let snapshot = @publication.admit_captured_result_snapshot(
    result[0],
    result[1],
    original.body,
    fields,
    65536,
    4096,
    64,
  ).unwrap()
  let (capture, receipt) = start_local_run_capture(
    original.manifest,
    original.normalization,
    [snapshot],
    current,
    1048576,
    100000,
    64,
    1000000,
  ).unwrap()
  assert_eq(
    @publication.publication_contract_identity(receipt),
    @publication.publication_contract_identity(original.receipt),
  )
  let mut done = false
  for _ in 0..<10000 {
    if capture.advance(16).unwrap().0 {
      done = true
      break
    }
  }
  assert_true(done)
  let captured = capture.finish().unwrap()
  let bytes = @utf8.encode(original.body)
  let generation = "sha256:" + "2".repeat(64)
  let binding = @publication.issue_durable_result_binding_from_snapshot(
    snapshot,
    plan.definition,
    original.preflight.invocation.invocation,
    result[3],
    original.result.retention,
    "sha256:" + "1".repeat(64),
    original.schema,
    generation,
    "sha256:" + "4".repeat(64),
    bytes.length(),
    @sha.hex(bytes),
    1048576,
    100000,
    64,
  ).unwrap()
  let (index, validation) = prepare_local_preflight_commit_candidate(
    original.preflight,
    original.manifest,
    original.normalization,
    receipt,
    captured,
    [binding],
    "2026-10-13T00:00:03.000Z",
    current,
    {
      max_results: 16,
      max_wire_bytes: 1048576,
      max_nodes: 100000,
      max_depth: 64,
    },
    1000000,
  ).unwrap()
  done = false
  for _ in 0..<10000 {
    if validation.advance(16).unwrap().0 {
      done = true
      break
    }
  }
  assert_true(done)
  let view = validation.finish_view().unwrap()
  let selected = @publication.project_committed_result_read(
    index,
    local_run_manifest_contract(original.manifest),
    original.name,
    [binding],
  ).unwrap()
  let keys : S7MemoryPublicationKeys = {
    index: @publication.publication_contract_identity(index),
    manifest: @publication.publication_contract_identity(
      local_run_manifest_contract(original.manifest),
    ),
    receipt: @publication.publication_contract_identity(receipt),
    binding: selected.durable_result_binding_cid,
    definition: selected.result_definition_cid,
    schema: selected.result_schema_cid,
    generation: selected.material_generation_cid,
  }
  let write = () => {
    let port = @memory_test.funded_memory_port()
    assert_true(
      @memory_test.memory_step_disposition(memory, port, BeginImmediate)
      is TransactionAcknowledged,
    )
    for ordinal in 0..<validation.view_count(view).unwrap() {
      let contract = validation.view_contract(view, ordinal).unwrap()
      let cid = @publication.publication_contract_identity(contract)
      s7_memory_insert(
        memory,
        "publication_contract",
        cid,
        @utf8.encode(@publication.publication_contract_json(contract)),
      )
    }
    s7_memory_insert(
      memory,
      "public_index",
      @publication.publication_index_storage_key(index, 65536, 8192, 64).unwrap(),
      @utf8.encode(keys.index),
    )
    s7_memory_insert(
      memory,
      "result_schema",
      selected.result_schema_cid,
      @utf8.encode(original.schema),
    )
    s7_memory_insert(
      memory,
      "result_payload",
      selected.material_generation_cid,
      bytes,
    )
    assert_true(
      @memory_test.memory_step_disposition(memory, port, Commit)
      is TransactionAcknowledged,
    )
  }
  let (request, attempt) = local_publication_preflight_contracts(
    original.preflight,
  )
  let request_cid = @publication.publication_contract_identity(request)
  let attempt_cid = @publication.publication_contract_identity(attempt)
  let observe = () => {
    let port = @memory_test.funded_memory_port()
    assert_true(
      @memory_test.memory_step_disposition(memory, port, BeginDeferred)
      is TransactionAcknowledged,
    )
    let result = if s7_memory_point(memory, "publication_contract", keys.index).unwrap()
      is None {
      None
    } else {
      for ordinal in 0..<validation.view_count(view).unwrap() {
        let contract = validation.view_contract(view, ordinal).unwrap()
        let cid = @publication.publication_contract_identity(contract)
        let stored = s7_memory_point(memory, "publication_contract", cid)
          .unwrap()
          .unwrap()
        assert_eq(stored.revision, 0L)
        assert_eq(
          stored.body,
          @utf8.encode(@publication.publication_contract_json(contract)),
        )
      }
      let stored_request = s7_memory_contract(
        memory, "publication_request", request_cid,
      )
      let stored_attempt = s7_memory_contract(
        memory, "publication_attempt", attempt_cid,
      )
      let stored_index = s7_memory_contract(
        memory,
        "public_index_entry",
        keys.index,
      )
      validation
      .begin_observed_commit(view, stored_request, stored_attempt, stored_index)
      .unwrap()
      let mut observed = false
      for _ in 0..<10000 {
        if validation.advance_observed_commit(view, 16).unwrap().0 {
          observed = true
          break
        }
      }
      assert_true(observed)
      let confirmed = validation.finish_observed_commit(view).unwrap()
      let payload = s7_memory_point(memory, "result_payload", keys.generation)
        .unwrap()
        .unwrap()
      let schema = s7_memory_point(memory, "result_schema", keys.schema)
        .unwrap()
        .unwrap()
      assert_eq(payload.body, bytes)
      assert_eq(schema.body, @utf8.encode(original.schema))
      validation.release_observed_commit(view).unwrap()
      Some((stored_attempt, confirmed, keys))
    }
    assert_true(
      @memory_test.memory_step_disposition(memory, port, Commit)
      is TransactionAcknowledged,
    )
    result
  }
  let returned = s7_drive_memory_publication(
    memory, request, attempt, index, keys, write, observe, lose_ack,
  )
  validation.release_view(view).unwrap()
  returned
}

///|
fn s7_memory_contract(
  memory : @memory_test.MemoryJournal,
  name : String,
  cid : String,
) -> @publication.PublicationContract raise {
  let row = s7_memory_point(memory, "publication_contract", cid)
    .unwrap()
    .unwrap()
  assert_eq(row.revision, 0L)
  let contract = @publication.admit_publication_contract(
    name,
    @utf8.decode(row.body),
    65536,
    8192,
    64,
  ).unwrap()
  assert_eq(@publication.publication_contract_identity(contract), cid)
  contract
}

///|
fn s7_original_submission_wire(source_text : String) -> String {
  Json::object({
    "input": Json::object({
      "format": Json::string("aql-text"),
      "text": Json::string(source_text),
    }),
    "kind": Json::string("aql"),
    "parameters": Json::null(),
  }).stringify()
}

///|
fn s7_submission_original(
  input_wire : String,
  authority? : String = "sha256:" + "b".repeat(64),
) -> (@host.ClientSubmittedIntent, @host.ClientSubmissionReferenceRecord) {
  let intent = @host.prepare_client_submitted_intent(
    input_wire, 65536, 8192, 64,
  ).unwrap()
  let token = @host.admit_client_submission_epoch_token(
    "{\"authenticator\":\"" +
    "c".repeat(64) +
    "\",\"authorityScopeCid\":\"" +
    authority +
    "\",\"epochNonce\":\"" +
    "b".repeat(64) +
    "\",\"expiresAt\":2000,\"notBefore\":1000,\"version\":\"actql-submission-epoch/0.1\"}",
  ).unwrap()
  let reference = @host.prepare_client_submission_reference_record(
    token, "original-submit",
  ).unwrap()
  (intent, reference)
}

///|
fn s7_prepare_submitted_input(
  input_wire : String,
  environment : @checked.CheckEnvironment,
  values_max_rows : Int?,
  connection? : String = "python.local",
) -> Result[@input.LocalSubmittedPreparation, @input.LocalPreparationIssue] {
  @input.prepare_local_submitted_input(
    input_wire,
    environment,
    Some(@input.bind_local_input_context(environment, [], connection).unwrap()),
    { ..@host.client_standard_program_preparation_limits(), values_max_rows, },
  )
}

///|
fn prepare_s7_memory_submission(
  source_text : String,
  values_max_rows : Int?,
  connection? : String = "python.local",
  authority? : String = "sha256:" + "b".repeat(64),
) -> (
  @memory_test.MemoryJournal,
  @host.ClientSubmittedIntent,
  @host.ClientSubmissionReferenceRecord,
  @input.LocalSubmittedPreparation,
) raise {
  let input_wire = s7_original_submission_wire(source_text)
  let (intent, reference) = s7_submission_original(input_wire, authority~)
  let memory = @memory_test.new_memory_submission_journal()
  let port = @memory_test.funded_memory_port()
  assert_true(
    @memory_test.memory_step_disposition(memory, port, BeginImmediate)
    is TransactionAcknowledged,
  )
  let _ = @memory_test.memory_stage_preparing(memory, reference, intent, 1500.0)
  s7_memory_insert(memory, "client_run_custody", "issued", b"0")
  assert_true(
    @memory_test.memory_step_disposition(memory, port, Commit)
    is TransactionAcknowledged,
  )
  let environment = ordinary_product_test_environment(
    s7_local_memory_environment, true,
  )
  let submitted = s7_prepare_submitted_input(
    input_wire,
    environment,
    values_max_rows,
    connection~,
  ).unwrap()
  assert_eq(
    @host.client_submitted_intent_cid(
      @input.local_submitted_preparation_intent(submitted),
    ),
    @host.client_submitted_intent_cid(intent),
  )
  (memory, intent, reference, submitted)
}

///|
fn s7_memory_cold_reopen(
  memory : @memory_test.MemoryJournal,
) -> @memory_test.MemoryJournal raise {
  let counts = @memory_test.memory_write_counts(memory)
  let retained = @memory_test.close_memory_journal(memory).unwrap()
  let port = @memory_test.funded_memory_port()
  assert_true(
    (port.transaction_step)(memory, BeginDeferred).result
    is Err({ reply: StepNotIssued, .. }),
  )
  let reopened = @memory_test.reopen_memory_journal(retained).unwrap()
  assert_eq(@memory_test.memory_write_counts(reopened), counts)
  reopened
}

///|
fn exercise_original_s7_memory_saved(
  source_text : String,
  expected_rows : Array[String],
  expected_storage : String,
  expected_fields : Array[String],
  expected_schema : String,
  unordered? : Bool = false,
  lose_publication_ack? : Bool = false,
  lose_delivery_ack? : Bool = false,
) -> String raise {
  let (memory, intent, reference, submitted) = prepare_s7_memory_submission(
    source_text,
    None,
  )
  let port = @memory_test.funded_memory_port()
  let mut plan_cid = None
  let mut keys = None
  exercise_source_free_named_publication(
    source_text,
    expected_rows,
    expected_storage,
    expected_fields,
    (name, _, schema) => {
      assert_eq(name, "answer")
      assert_eq(schema, expected_schema)
    },
    unordered~,
    original=Some((submitted, reference)),
    before_compute=Some(plan => {
      assert_true(plan_cid is None)
      s7_memory_stage_run(memory, reference, intent, plan)
      plan_cid = Some(local_run_definition_cid(plan))
    }),
    on_publication=Some(original => {
      assert_true(keys is None)
      keys = Some(
        s7_memory_publish(
          memory, original, expected_fields, lose_publication_ack,
        ),
      )
    }),
  )
  let keys = keys.unwrap()
  assert_eq(@memory_test.memory_write_counts(memory).0, 3)
  let (memory, initial_receipt, initial_bytes) = s7_memory_verify_delivery(
    memory,
    keys,
    "initial-result",
    expected_rows,
    expected_fields,
    unordered,
    lose_terminal_ack=lose_delivery_ack,
  )
  let before = @memory_test.memory_write_counts(memory)
  // The fixture has returned the Compute holds. Saved gets a new connection to
  // the same retained store, with no transaction or observed header carried over.
  let memory = s7_memory_cold_reopen(memory)
  let read = (table, key) => s7_memory_point(memory, table, key)
  assert_true(
    @memory_test.memory_step_disposition(memory, port, BeginDeferred)
    is TransactionAcknowledged,
  )
  let saved = @host.read_client_saved_submission(
      reference, read, s7_memory_inspect_run, "unavailable memory original",
    )
    .unwrap()
    .unwrap()
  assert_true(
    @host.confirm_client_saved_submission_locator(
      saved, read, "unavailable memory locator",
    )
    is Ok(_),
  )
  let run = @host.client_saved_submission_record(saved).run_admission.unwrap()
  assert_eq(run.1, plan_cid.unwrap())
  let index = s7_memory_contract(memory, "public_index_entry", keys.index)
  let manifest = s7_memory_contract(memory, "result_manifest", keys.manifest)
  let receipt = s7_memory_contract(memory, "run_receipt", keys.receipt)
  let run_definition = s7_memory_contract(memory, "run_definition", run.1)
  @publication.check_original_stored_run_receipt_references(
    index, run_definition, manifest, receipt,
  ).unwrap()
  let binding = s7_memory_contract(
    memory,
    "durable_result_binding",
    keys.binding,
  )
  let definition = s7_memory_contract(
    memory,
    "result_definition",
    keys.definition,
  )
  let schema = @utf8.decode(
    read("result_schema", keys.schema).unwrap().unwrap().body,
  )
  let description = @publication.describe_committed_result(
    index,
    manifest,
    "answer",
    [binding],
    definition,
    schema,
    "jsonl",
    65536,
    8192,
    64,
  ).unwrap()
  guard @json.parse(description) is Object(value) else {
    fail("Saved Result description is missing")
  }
  guard @json.parse(expected_schema) is Object(expected_contracts) else {
    fail("The independent Result schema must name its column contracts")
  }
  let expected_columns = expected_fields.map(field => {
    Json::object({
      "name": Json::string(field),
      "contract": expected_contracts.get(field).unwrap(),
    })
  })
  assert_eq(value.get("columns"), Some(Json::array(expected_columns)))
  let selected = @publication.project_committed_result_read(
    index,
    manifest,
    "answer",
    [binding],
  ).unwrap()
  assert_eq(selected.material_generation_cid, keys.generation)
  let payload = read("result_payload", selected.material_generation_cid)
    .unwrap()
    .unwrap().body
  assert_eq(@sha.hex(payload), selected.physical_sha256)
  assert_eq(payload.length().to_int64(), selected.byte_count)
  assert_eq(selected.row_count, expected_rows.length().to_int64())
  let (output, delivered) = s7_memory_serialize_payload(
    schema, selected, payload,
  )
  let expected = expected_rows.map(row => @json.parse(row))
  assert_packaged_memory_rows(delivered, expected, unordered)
  assert_true(
    @memory_test.memory_step_disposition(memory, port, Commit)
    is TransactionAcknowledged,
  )
  assert_eq(@memory_test.memory_write_counts(memory), before)
  let (memory, saved_receipt, saved_bytes) = s7_memory_verify_delivery(
    memory, keys, "saved-result", expected_rows, expected_fields, unordered,
  )
  assert_true(saved_receipt != initial_receipt)
  assert_eq(initial_bytes, saved_bytes)
  assert_eq(saved_bytes, @utf8.encode(output))
  let after_saved = @memory_test.memory_write_counts(memory)
  assert_eq(after_saved.0, before.0 + 2)
  assert_eq(
    s7_memory_lookup_delivery_receipt(memory, keys, "initial-result"),
    initial_receipt,
  )
  assert_eq(@memory_test.memory_write_counts(memory), after_saved)
  @memory_test.close_memory_journal(memory).unwrap() |> ignore
  output
}

///|
fn s7_memory_serialize_payload(
  schema : String,
  selected : @publication.CommittedResultRead,
  payload : Bytes,
) -> (String, Array[Json]) raise {
  let frames = @publication.prepare_durable_result_row_frames(
    payload.length(),
    selected.row_count.to_int(),
    65536,
    64,
    65536,
  ).unwrap()
  let rows = @publication.feed_durable_result_row_frames(frames, payload).unwrap()
  assert_eq(@publication.finish_durable_result_row_frames(frames).unwrap(), {
    bytes: payload.length(),
    rows: selected.row_count.to_int(),
  })
  let serializer = @publication.prepare_result_delivery_serializer(
    "jsonl",
    schema,
    selected.result_fields,
    65536,
    8192,
    64,
  ).unwrap()
  let output = StringBuilder()
  let delivered = []
  output.write_string(@publication.begin_result_delivery(serializer).unwrap())
  for row in rows {
    let encoded = @publication.next_result_delivery_row(serializer, row).unwrap()
    output.write_string(encoded)
    delivered.push(@json.parse(encoded))
  }
  output.write_string(@publication.finish_result_delivery(serializer).unwrap())
  (output.to_string(), delivered)
}

///|
fn check_s7_original_compat13_saved(
  lose_publication_ack? : Bool = false,
  lose_delivery_ack? : Bool = false,
) -> Unit raise {
  let text =
    #|SELECT n FROM UNNEST([1,2,2,3]) AS n EXCEPT DISTINCT SELECT n FROM UNNEST([2,4]) AS n ORDER BY n
  let output = exercise_original_s7_memory_saved(
    text,
    ["{\"n\":1}", "{\"n\":3}"],
    "[{\"n\":1},{\"n\":3}]",
    ["n"],
    "{\"n\":{\"nullable\":false,\"type\":\"number\"}}",
    lose_publication_ack~,
    lose_delivery_ack~,
  )
  assert_eq(output, "{\"n\":1}\n{\"n\":3}\n")
}

///|
test "S7 original compat-13 retains one Submission Run Receipt and Saved in the same memory store" {
  check_s7_original_compat13_saved(lose_publication_ack=true)
}

///|
test "S7 original compat-13 reconciles a lost Delivery COMMIT reply without replaying bytes" {
  check_s7_original_compat13_saved(lose_delivery_ack=true)
}
