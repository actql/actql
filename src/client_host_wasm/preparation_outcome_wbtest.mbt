///|
// Actual parser/preparation and retained typed outcome with explicit buffer
// stop ports. The W0 originals also use the funded memory Journal and
// production lookup serializer. The epoch and transactions are test fixtures.
test "prepared typed refusal remains the same original instead of negative count inference" {
  let root = @resources.create_ledger({
    planning_work: 1000000,
    attempts: 32,
    holdings: 32,
    transfer_bytes: 33554432L,
    retained_bytes: 33554432L,
    execution_bytes: 33554432L,
  }).unwrap()
  let capacity = @resources.reserve_shared_capacity(root, 16777216L).unwrap()
  let pool = @buffers.open_pool_on_ledger(root, 2097152L, 8, 1048576).unwrap()
  assert_eq(
    install_buffer_instance(
      5181L,
      root,
      capacity,
      None,
      pool,
      8,
      prepare_product_sequence_contracts().unwrap(),
    ),
    0,
  )
  let value = selected(5181L).unwrap()
  let originals = @host.client_local_product_bootstrap_originals(
    "/typed-preparation-fixture", "2026-10-20T00:00:00.000Z",
  ).unwrap()
  let environment = @host.admit_client_check_environment(
    originals.environment,
    environment_body_cid(originals.environment),
    { text_time: false, veca: false, },
    { rela: true, sga: false, tea: false, calendar: false, text_rank: false, },
  ).unwrap()
  let environment_bytes = @utf8.encode(originals.environment)
  let environment_slot = @buffers.reserve_output_buffer(
    pool,
    environment_bytes.length(),
    0L,
    () => true,
  ).unwrap()
  @buffers.supply_buffer_output(pool, environment_slot, environment_bytes).unwrap()
  let environment_borrow = @buffers.borrow_buffer(pool, environment_slot, () => {
    true
  }).unwrap()
  value.environments[1] = {
    borrow: environment_borrow,
    environment,
    wire: originals.environment,
    context: @preparation.bind_local_input_context(
      environment,
      [],
      "typed-original",
    ).unwrap(),
    publication: None,
  }
  for
    (sql, format, code, classification) in [
      ("SELECT (", "sql", "ClientProgramInvalidInput", "invalid_input"),
      (
        "SELECT STRING_AGG('one', '|') AS labels", "sql", "ClientProgramAggregateOrderRequired",
        "invalid_input",
      ),
      (
        "WITH r AS (SELECT 1 AS k, 2 AS v UNION ALL SELECT 2, 3) SELECT ARRAY_AGG(v ORDER BY k) AS items FROM r",
        "sql", "ClientProgramOrderUnresolved", "operation_failed",
      ),
      (
        "WITH r AS (SELECT 1 AS id, 10 AS v UNION ALL SELECT 2, 20 UNION ALL SELECT 3, 20) SELECT ARRAY_AGG(v) AS vals FROM r",
        "aql-text", "ClientProgramAggregateOrderRequired", "invalid_input",
      ),
      (
        "WITH r AS (SELECT 1 AS id, 10 AS v UNION ALL SELECT 2, 20 UNION ALL SELECT 3, 20) SELECT ARRAY_AGG(v ORDER BY id) AS vals FROM r",
        "aql-text", "ClientProgramOrderUnresolved", "operation_failed",
      ),
    ] {
    let wire = Json::object({
      "input": Json::object({
        "format": Json::string(format),
        "text": Json::string(sql),
      }),
      "kind": Json::string("aql"),
      "parameters": Json::null(),
    }).stringify()
    let memory_original = if format == "aql-text" {
      Some(s7_memory_lookup_original(wire))
    } else {
      None
    }
    let bytes = @utf8.encode(wire)
    let slot = @buffers.reserve_output_buffer(pool, bytes.length(), 0L, () => {
      true
    }).unwrap()
    @buffers.supply_buffer_output(pool, slot, bytes).unwrap()
    let borrow = @buffers.borrow_buffer(pool, slot, () => true).unwrap()
    let original : StoredPreparation = {
      borrow,
      slot,
      environment: 1,
      kind: 3,
      restoration: None,
      submitted: None,
      started: false,
      outcome: None,
      source: None,
      source_issue: None,
      project_request: None,
    }
    value.preparations[2] = original
    assert_eq(prepared_outcome(5181L, 2), 0)
    assert_eq(prepare_program(5181L, 2), 0)
    assert_eq(prepared_outcome(5181L, 2), 2)
    if classification == "invalid_input" {
      assert_true(
        original.outcome is Some(Err(@preparation.Frontend(QuerySyntax(_)))),
      )
    }
    assert_eq(
      preparation_failure_problem(original),
      Some((code, classification)),
    )
    if memory_original is Some(memory_original) {
      s7_memory_lookup_finish(
        memory_original,
        preparation_failure_problem(original).unwrap(),
      )
    }
    assert_eq(prepared_results(5181L, 2), -22)
    assert_true(
      value.preparations.get(2) is Some(actual) &&
      physical_equal(actual, original),
    )
    assert_eq(close_preparation(5181L, 2), 0)
    @buffers.close_buffer(pool, slot).unwrap()
  }
  let foreign = prepared_outcome(5181L, 3)
  let environment_closed = close_environment(5181L, 1)
  @buffers.close_buffer(pool, environment_slot).unwrap()
  @buffers.close_pool(pool).unwrap()
  @resources.close_shared_capacity(capacity).unwrap()
  instance.val = None
  assert_eq(foreign, -2)
  assert_eq(environment_closed, 0)
}

///|
priv struct S7MemoryLookupOriginal {
  memory : @memory_test.MemoryJournal
  intent : @host.ClientSubmittedIntent
  reference : @host.ClientSubmissionReferenceRecord
  key : @host.ClientJournalPhysicalKey
}

///|
fn s7_lookup_snapshot(
  memory : @memory_test.MemoryJournal,
  reference : @host.ClientSubmissionReferenceRecord,
) -> @host.ClientSavedSubmissionSnapshot? {
  @host.read_client_saved_submission(
    reference,
    (namespace_name, key) => {
      @memory_test.read_memory_submission_point(
        memory,
        ReadKey({ namespace_name, key, }),
      )
    },
    _ => Err("refused submission reached a Run read"),
    "unavailable original submission",
  ).unwrap()
}

///|
fn s7_memory_lookup_original(wire : String) -> S7MemoryLookupOriginal raise {
  let reference = @host.decode_client_submitted_journal_row(
      @utf8.encode(targeted_submission_ready),
    ).unwrap().reference
  let intent = @host.prepare_client_submitted_intent(wire, 65536, 8192, 64).unwrap()
  let identity = @host.client_submitted_intent_cid(intent)
  let memory = @memory_test.new_memory_submission_journal()
  let port = @memory_test.funded_memory_port()
  assert_true(
    @memory_test.memory_step_disposition(memory, port, BeginDeferred)
    is TransactionAcknowledged,
  )
  let missing = s7_lookup_snapshot(memory, reference)
  assert_true(missing is None)
  let response = submission_lookup_wire(missing, expected=Some(intent)).unwrap()
  let object = local_check_test_object(@utf8.decode(response))
  assert_eq(required_text(object, "kind"), Some("missing"))
  assert_eq(required_text(object, "observation"), Some("missing"))
  assert_eq(required_text(object, "expectedIntentCid"), Some(identity))
  assert_true(@decode.lookup(object, "intentCid") is None)
  assert_true(
    @memory_test.memory_step_disposition(memory, port, Commit)
    is TransactionAcknowledged,
  )
  assert_eq(@memory_test.memory_write_counts(memory), (0, 0))
  assert_true(
    @memory_test.memory_step_disposition(memory, port, BeginImmediate)
    is TransactionAcknowledged,
  )
  let key = @memory_test.memory_stage_preparing(
    memory, reference, intent, 1500.0,
  )
  assert_true(
    @memory_test.memory_step_disposition(memory, port, Commit)
    is TransactionAcknowledged,
  )
  { memory, intent, reference, key, }
}

///|
fn s7_memory_lookup_finish(
  original : S7MemoryLookupOriginal,
  problem : (String, String),
) -> Unit raise {
  let { memory, intent, reference, key, } = original
  let port = @memory_test.funded_memory_port()
  let identity = @host.client_submitted_intent_cid(intent)
  assert_eq(@memory_test.memory_write_counts(memory), (1, 3))
  assert_true(
    @memory_test.memory_step_disposition(memory, port, BeginImmediate)
    is TransactionAcknowledged,
  )
  let before = s7_lookup_snapshot(memory, reference).unwrap()
  let row = @host.client_saved_submission_row(before)
  assert_eq(row.revision, 0L)
  let pending = submission_lookup_wire(Some(before), expected=Some(intent)).unwrap()
  let object = local_check_test_object(@utf8.decode(pending))
  assert_eq(required_text(object, "kind"), Some("preparing"))
  assert_eq(required_text(object, "observation"), Some("recorded"))
  assert_eq(required_text(object, "intentCid"), Some(identity))
  assert_true(@decode.lookup(object, "admission") is None)
  let failure = @host.client_saved_submission_preparation_failure_body(
    before, intent, problem,
  ).unwrap()
  assert_eq((port.compare_exchange)(memory, key, row.revision, failure), Ok(1L))
  assert_true(
    @memory_test.memory_step_disposition(memory, port, Commit)
    is TransactionAcknowledged,
  )
  let foreign = @host.prepare_client_submitted_intent(
    "{\"kind\":\"aql\",\"input\":{\"format\":\"aql-text\",\"text\":\"SELECT 2 AS n\"},\"parameters\":null}",
    65536, 8192, 64,
  ).unwrap()
  let mut first_response = None
  for _ in 0..<2 {
    assert_true(
      @memory_test.memory_step_disposition(memory, port, BeginDeferred)
      is TransactionAcknowledged,
    )
    let retained = s7_lookup_snapshot(memory, reference).unwrap()
    let row = @host.client_saved_submission_row(retained)
    assert_eq(row.revision, 1L)
    assert_eq(row.body, failure)
    assert_true(@host.client_saved_submission_run_row(retained) is None)
    let response = submission_lookup_wire(Some(retained), expected=Some(intent)).unwrap()
    if first_response is Some(first) {
      assert_eq(response, first)
    } else {
      first_response = Some(response)
    }
    let object = local_check_test_object(@utf8.decode(response))
    assert_eq(required_text(object, "kind"), Some("preparation_failed"))
    assert_eq(required_text(object, "observation"), Some("already_satisfied"))
    assert_eq(required_text(object, "expectedIntentCid"), Some(identity))
    assert_eq(required_text(object, "intentCid"), Some(identity))
    assert_eq(required_text(object, "problemCode"), Some(problem.0))
    assert_eq(required_text(object, "problemClassification"), Some(problem.1))
    assert_true(@decode.lookup(object, "admission") is None)
    let rejected = submission_lookup_wire(
      Some(retained),
      expected=Some(foreign),
    ).unwrap()
    let object = local_check_test_object(@utf8.decode(rejected))
    assert_eq(required_text(object, "observation"), Some("conflict"))
    assert_true(@decode.lookup(object, "admission") is None)
    assert_eq(
      @host.client_saved_submission_preparation_failure_body(
        retained, intent, problem,
      ),
      Err(CustodyLost),
    )
    for
      namespace_name in [
        "client_runs", "client_run_reference_index", "publication_contract", "result_payload",
      ] {
      assert_true(
        @memory_test.read_memory_submission_point(
          memory,
          ReadAfter({ namespace_name, key: "", }),
        ).unwrap()
        is None,
      )
    }
    assert_true(
      @memory_test.memory_step_disposition(memory, port, Commit)
      is TransactionAcknowledged,
    )
  }
  assert_eq(@memory_test.memory_write_counts(memory), (2, 4))
}
