///|
priv struct SavedValuesJournalTestOriginal {
  preparing : ClientJournalPhysicalRow
  reference : ClientSubmissionReferenceRecord
  request : ClientRequestIdentity
  definition : @publication.PublicationContract
  intent : ClientSubmittedIntent
  observation : ClientRunObservationOriginals
}

///|
fn saved_values_journal_test_original(
  scope : String,
  started : String,
) -> SavedValuesJournalTestOriginal raise {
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
  assert_true(
    validate_client_run_binding(request, prepared, compiled, definition)
    is Ok(_),
  )
  let (_, foreign, _) = local_values_invocation_fixture(false)
  assert_true(
    validate_client_run_binding(request, prepared, foreign, definition)
    is Err(ChangedIntent),
  )
  assert_true(
    client_compiled_run_matches_pure_compilation(
      compiled,
      prepared,
      fixture.compilation,
    ),
  )
  assert_false(
    client_compiled_run_matches_pure_compilation(
      compiled,
      prepared,
      foreign.compilation,
    ),
  )
  let bounds = []
  let saved = read_client_saved_submission(
      reference,
      (table, key) => {
        inventory_read([("client_submitted_intents", preparing)], table, key)
      },
      _ => abort("Preparing cannot disclose a Run"),
      "foreign original",
      before_construction=Some(stage => {
        bounds.push(stage)
        Ok(())
      }),
    )
    .unwrap()
    .unwrap()
  let row = client_saved_submission_row(saved)
  assert_eq((row.key, row.revision, row.body), (key, 3L, body))
  let record = client_saved_submission_record(saved)
  assert_eq(
    client_submission_reference_record_wire(record.reference),
    reference.wire,
  )
  assert_eq(
    client_submitted_intent_wire(record.intent),
    client_submitted_intent_wire(intent),
  )
  assert_true(record.run_admission is None)
  assert_submitted_decode_handoffs(bounds, 1)
  let observation = capture_client_run_observation_originals(
    compiled, definition,
  ).unwrap()
  assert_true(physical_equal(observation.prepared(), compiled.prepared))
  { preparing, reference, request, definition, intent, observation, }
}

///|
fn verify_original_values_journal_rows(
  first : SavedValuesJournalTestOriginal,
  installed : ClientLocalNodeValuesInstalledPolicy,
  policy : ClientLocalRunPolicyOriginal,
) -> Unit raise {
  let { preparing, reference, request, definition, observation, .. } = first
  let publication_namespace = "local-results"
  let store_authority = "sha256:" + "d".repeat(64)
  let binding = select_client_local_node_values_publication_binding(
    definition, publication_namespace, store_authority, 9007199254740993UL, 18446744073709551615UL,
  ).unwrap()
  assert_true(
    @publication.run_definition_namespace(definition) !=
    Some(publication_namespace),
  )
  assert_eq(
    binding.body,
    "[\"local-results\",\"" +
    store_authority +
    "\",\"9007199254740993\",\"18446744073709551615\"]",
  )
  assert_true(
    select_client_local_node_values_publication_binding(
      definition, "", store_authority, 7UL, 9UL,
    )
    is None,
  )
  assert_true(
    select_client_local_node_values_publication_binding(
      definition,
      publication_namespace,
      "sha256:" + "D".repeat(64),
      7UL,
      9UL,
    )
    is None,
  )
  let publication_policy = encode_client_source_free_policy_originals(
    installed.result_policy,
  ).unwrap()
  let append = prepare_client_run_journal_initial_append(
    request,
    definition,
    (0, 2L),
    local_run_policy_originals=Some(
      @utf8.decode(client_local_run_policy_original_body(policy)),
    ),
    run_observation_originals=Some(observation.wire().unwrap()),
    publication_policy_originals=Some(publication_policy),
    publication_binding=Some(binding.body),
  ).unwrap()
  let (issued, run) = append.admission_writes()
  let issued = issued.physical()
  let run = run.physical()
  assert_eq(
    (
      issued.target.namespace_name,
      issued.target.key,
      issued.expected_revision,
      issued.body,
    ),
    ("client_run_custody", "issued", Some(2L), b"1"),
  )
  assert_eq(
    (run.target.namespace_name, run.target.key, run.expected_revision),
    ("client_runs", client_request_scope_cid(request), None),
  )
  let run_row = inventory_row(run.target.key, run.body)
  let (stored, _, _) = decode_client_run_journal_row_with_retained_identity(
    run_row.body,
    request,
    definition,
    require_retained_identity=true,
  ).unwrap()
  assert_eq(
    stored.publication_policy_originals,
    Some(source_free_policy_originals_wire),
  )
  verify_node_values_committed_context(
    first,
    run_row,
    installed,
    publication_namespace,
    store_authority,
    binding.body,
  )
  let locators = prepare_client_saved_run_locators(
    reference,
    request,
    definition,
    _ => Ok(None),
    _ => Err("unexpected existing locator"),
  ).unwrap()
  let (_, by_id, by_definition) = locators.first_insertions().unwrap()
  let (_, locator_body) = client_saved_run_reference_locator(
    reference, request, definition,
  ).unwrap()
  assert_eq(by_id.body, locator_body)
  assert_eq(by_definition.body, locator_body)
  verify_local_saved_run_original(first, installed, [
    (
      issued.target.namespace_name,
      inventory_row(issued.target.key, issued.body, revision=3L),
    ),
    (run.target.namespace_name, run_row),
    (
      by_definition.target.namespace_name,
      inventory_row(by_definition.target.key, by_definition.body),
    ),
    ("client_submitted_intents", preparing),
    (by_id.target.namespace_name, inventory_row(by_id.target.key, by_id.body)),
  ])
}
