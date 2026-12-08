///|
test "Node first Values admission retains the original Preparing and clock" {
  let started = "2026-10-12T00:00:00.000Z"
  verify_node_values_original_finite_policy(started, scope => {
    verify_node_values_admission(scope, started)
  })
}

///|
fn verify_node_values_admission(
  scope : String,
  started : String,
) -> ClientLocalNodeValuesAdmission raise {
  let (prepared, fixture, _) = local_values_invocation_fixture(false)
  guard fixture.compilation is Values(compilation) else {
    fail("Values fixture")
  }
  let valid_until = "2026-10-13T00:00:00.000Z"
  let compiled = issue_client_values_compiled_run(
    prepared,
    compilation,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    valid_until,
  ).unwrap()
  let definition = issue_client_compiled_run_definition(
    compiled, "local-values", "original-run", started, valid_until,
  ).unwrap()
  let reference = prepare_client_submission_reference_record(
    admit_client_submission_epoch_token(
      original_submission_token.replace(
        old="sha256:" + "b".repeat(64),
        new=scope,
      ),
    ).unwrap(),
    "original-submit",
  ).unwrap()
  let key = client_submission_reference_record_request_id(reference)
  let request = prepare_source_free_client_request_identity(
    prepared, scope, key,
  ).unwrap()
  let intent = prepare_client_submitted_intent(
    "{\"kind\":\"aql\",\"input\":{\"format\":\"json\",\"text\":" +
    Json::string(run_materials_document).stringify() +
    "},\"parameters\":null}",
    65536,
    8192,
    64,
  ).unwrap()
  let body = client_submitted_intent_journal_row_body(
    client_submission_reference_record_wire(reference),
    intent,
  ).unwrap()
  let original_wire = @utf8.decode(body)
  let fields = original_wire.unsafe_substring(
    start=1,
    end=original_wire.length(),
  )
  let changed_shape = @utf8.encode("{\"accepted_at\":1200," + fields)
  assert_true(
    decode_client_submitted_journal_row(changed_shape) is Err(CustodyLost),
  )
  let preparing : ClientJournalPhysicalRow = { key, revision: 3L, body, }
  let bounds = []
  fn fund(stage) {
    bounds.push(stage)
    Ok(())
  }
  fn admit(row, source, observed_at) {
    prepare_client_local_node_values_admission(
      prepared,
      compiled,
      Some(fixture.compilation),
      definition,
      request,
      reference,
      intent,
      row,
      source,
      observed_at,
      fund,
    )
  }
  let first = admit(preparing, started, 1500.0).unwrap()
  let (
    held,
    ref_original,
    request_original,
    definition_original,
    intent_original,
    observation,
  ) = client_local_node_values_admission_originals(first)
  assert_true(physical_equal(held.body, body))
  assert_eq(held.revision, 3L)
  assert_true(physical_equal(ref_original, reference))
  assert_true(physical_equal(request_original, request))
  assert_true(physical_equal(definition_original, definition))
  assert_true(physical_equal(intent_original, intent))
  assert_true(physical_equal(observation.prepared(), compiled.prepared))
  assert_submitted_decode_handoffs(bounds, 1)
  assert_true(
    admit(preparing, "2026-10-12T00:00:00.001Z", 1500.0) is Err(InvalidRunClock),
  )
  let expired = admit(preparing, started, 2000.0).unwrap()
  let (expired_row, _, _, expired_definition, _, _) = client_local_node_values_admission_originals(
    expired,
  )
  assert_true(physical_equal(expired_row.body, body))
  assert_true(physical_equal(expired_definition, definition))
  assert_true(admit(preparing, started, 999.0) is Err(InactiveSubmission))
  assert_true(admit(preparing, started, -1.0) is Err(InactiveSubmission))
  let admitted = client_submitted_intent_journal_row_body(
    client_submission_reference_record_wire(reference),
    intent,
    run_admission=Some(
      (request, @publication.publication_contract_identity(definition), 0L),
    ),
  ).unwrap()
  assert_true(
    admit({ ..preparing, body: admitted, }, started, 1500.0)
    is Err(ForeignPreparation),
  )
  let different_intent = prepare_client_submitted_intent(
    "{\"kind\":\"aql\",\"input\":{\"format\":\"sql\",\"text\":\"SELECT 2 AS n\"},\"parameters\":null}",
    65536, 8192, 64,
  ).unwrap()
  let changed = client_submitted_intent_journal_row_body(
    client_submission_reference_record_wire(reference),
    different_intent,
  ).unwrap()
  assert_true(
    admit({ ..preparing, body: changed, }, started, 1500.0)
    is Err(ForeignPreparation),
  )
  assert_true(
    admit({ ..preparing, body: changed, }, started, 2000.0)
    is Err(ForeignPreparation),
  )
  let (_, other_compiler, _) = local_values_invocation_fixture(false)
  assert_true(
    prepare_client_local_node_values_admission(
      prepared,
      compiled,
      Some(other_compiler.compilation),
      definition,
      request,
      reference,
      intent,
      preparing,
      started,
      1500.0,
      fund,
    )
    is Err(ForeignValues),
  )
  let foreign = @publication.admit_publication_contract(
    "run_definition",
    @publication.publication_contract_json(definition),
    65536,
    8192,
    64,
  )
  guard foreign is Ok(copied) else { fail("admit equal wire copy") }
  assert_true(
    prepare_client_local_node_values_admission(
      prepared,
      compiled,
      Some(fixture.compilation),
      copied,
      request,
      reference,
      intent,
      preparing,
      started,
      1500.0,
      fund,
    )
    is Err(ForeignValues),
  )
  first
}

///|
test "Node admission accepts the same source-free terminal Content original" {
  let prepared = serialization_preparation_test_program()
  let compiled = serialization_generation_test_run(prepared, 2, 128)
  let foreign = serialization_generation_test_run(prepared, 2, 128)
  let start = "2026-10-12T00:00:00.000Z"
  let definition = issue_client_compiled_run_definition(
    compiled, "local", "terminal-content", start, "2026-10-13T00:00:00.000Z",
  ).unwrap()
  let reference = prepare_client_submission_reference_record(
    admit_client_submission_epoch_token(original_submission_token).unwrap(),
    "content-submit",
  ).unwrap()
  let key = client_submission_reference_record_request_id(reference)
  let request = prepare_source_free_client_request_identity(
    prepared,
    "sha256:" + "b".repeat(64),
    key,
  ).unwrap()
  let intent_wire =
    #|{"kind":"aql","input":{"format":"aql","text":"SELECT 1 AS id |> SERIALIZE FORMAT JSONL PRESERVE ORDER OPTIONS (name = 'out.jsonl', max_rows = 2, max_bytes = 128) |> RESULT file;"},"parameters":null}
  let intent = prepare_client_submitted_intent(intent_wire, 65536, 8192, 64).unwrap()
  let preparing : ClientJournalPhysicalRow = {
    key,
    revision: 0L,
    body: client_submitted_intent_journal_row_body(
      client_submission_reference_record_wire(reference),
      intent,
    ).unwrap(),
  }
  fn admit(
    content : ClientSerializationPlanGraph?,
    compilation : ClientRunCompilation?,
  ) {
    prepare_client_local_node_values_admission(
      prepared,
      compiled,
      compilation,
      definition,
      request,
      reference,
      intent,
      preparing,
      start,
      1500.0,
      _ => Ok(()),
      terminal_content=content,
    )
  }
  let content = client_compiled_run_serialization(compiled)
  assert_true(content is Some(_))
  let admission = admit(content, None).unwrap()
  assert_true(physical_equal(admission.definition, definition))
  assert_true(physical_equal(admission.preparing.body, preparing.body))
  assert_true(admit(None, None) is Err(ForeignValues))
  assert_true(admit(None, Some(compiled.compilation)) is Err(ForeignValues))
  assert_true(
    admit(client_compiled_run_serialization(foreign), None)
    is Err(ForeignValues),
  )
}
