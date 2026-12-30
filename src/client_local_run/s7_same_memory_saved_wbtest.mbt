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
  plan : TaskFixture,
  local_policy_original~ : @host.ClientLocalRunPolicyOriginal? = None,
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
    )
    .unwrap()
    .wire()
    .unwrap()
  })
  let policy_wire = match local_policy_original {
    None => None
    Some(policy) => {
      let body = @host.client_local_run_policy_original_body(policy)
      @host.validate_client_local_run_policy_original_run(
        body,
        plan.request,
        plan.definition,
      ).unwrap()
      Some(@utf8.decode(body))
    }
  }
  let issued = read("client_run_custody", "issued").unwrap().unwrap()
  let count = @host.client_journal_issuance_count(issued.body, 1024).unwrap()
  let append = @host.prepare_client_run_journal_initial_append(
    plan.request,
    plan.definition,
    (count, issued.revision),
    local_run_policy_originals=policy_wire,
    run_observation_originals~,
  ).unwrap()
  let (issued, run) = append.admission_writes()
  let issued = issued.physical()
  let run = run.physical()
  assert_eq(run.target.key, @host.client_request_scope_cid(plan.request))
  assert_eq(
    (port.compare_exchange)(
      memory,
      issued.target,
      issued.expected_revision.unwrap(),
      issued.body,
    ).unwrap(),
    1L,
  )
  s7_memory_insert(memory, run.target.namespace_name, run.target.key, run.body)
  let ready = @host.prepare_client_first_run_ready_mutation(
    reference,
    intent,
    (
      plan.request,
      @publication.publication_contract_identity(plan.definition),
      0L,
    ),
    preparing.revision,
    InitializeSavedObservation,
  ).unwrap()
  assert_eq(
    (port.compare_exchange)(
      memory,
      ready.target,
      ready.expected_revision.unwrap(),
      ready.body,
    ).unwrap(),
    ready.successor_revision(),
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
  authority~ : String = "sha256:" + "b".repeat(64),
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
  values_max_rows : Int32?,
  connection~ : String = "python.local",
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
  values_max_rows : Int32?,
  connection~ : String = "python.local",
  authority~ : String = "sha256:" + "b".repeat(64),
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
