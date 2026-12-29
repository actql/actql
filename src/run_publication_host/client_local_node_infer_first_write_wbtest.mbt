///|
fn verify_node_infer_first_write(
  installed : ClientLocalNodeValuesInstalledPolicy,
  started : String,
) -> Unit raise {
  let (prepared, fixture, _, _) = infer_run_materials_fixture()
  guard fixture.compilation is Tasks(original) else { fail("Model fixture") }
  let until = @values.epoch_milliseconds_timestamp(
    @values.timestamp_epoch_milliseconds(started).unwrap() + 86400000L,
  ).unwrap()
  let compiled = issue_client_task_compiled_run(
    prepared,
    original,
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    until,
  ).unwrap()
  let compiled = with_client_infer_result_policy(
    compiled,
    @publication.captured_effect_dependency_body_cid(installed.result_policy),
    @publication.captured_effect_dependency_body_json(installed.result_policy),
    65536,
    8192,
    64,
  ).unwrap()
  let definition = issue_client_compiled_run_definition(
    compiled, "local-model", "original-infer-first-run", started, until,
  ).unwrap()
  let reference = prepare_client_submission_reference_record(
    admit_client_submission_epoch_token(original_submission_token).unwrap(),
    "original-model-submit",
  ).unwrap()
  let submission_key = client_submission_reference_record_request_id(reference)
  let request = prepare_source_free_client_request_identity(
    prepared,
    "sha256:" + "b".repeat(64),
    submission_key,
  ).unwrap()
  let material = issue_original_client_captured_infer_run_materials(
    request,
    compiled,
    definition,
    None,
    (_, _, _, _) => true,
  ).unwrap()
  let writer = @encode.writer(65536, 8192, 64)
  @syntax.emit_program_source(prepared.source, writer)
  let intent = prepare_client_submitted_intent(
    "{\"kind\":\"aql\",\"input\":{\"format\":\"json\",\"text\":" +
    Json::string(@encode.finish(writer)).stringify() +
    "},\"parameters\":null}",
    65536,
    8192,
    64,
  ).unwrap()
  let preparing : ClientJournalPhysicalRow = {
    key: submission_key,
    revision: 0L,
    body: client_submitted_intent_journal_row_body(
      client_submission_reference_record_wire(reference),
      intent,
    ).unwrap(),
  }
  fn admit(original_material : ClientCapturedInferRunMaterials?) {
    prepare_client_local_node_values_admission(
      prepared,
      compiled,
      Some(Tasks(original)),
      definition,
      request,
      reference,
      intent,
      preparing,
      started,
      1500.0,
      _ => Ok(()),
      infer_materials=original_material,
    )
  }
  assert_true(admit(None) is Err(ForeignValues))
  let equivalent = prepare_source_free_client_request_identity(
    prepared,
    "sha256:" + "b".repeat(64),
    submission_key,
  ).unwrap()
  assert_true(
    admit(Some({ ..material, request: equivalent, })) is Err(ForeignValues),
  )
  let admitted = admit(Some(material)).unwrap()
  let key = client_request_scope_cid(request)
  let chunk_keys = client_task_material_read_keys(key)
  let quotes : Array[(Int64, Int64)] = []
  let points : Array[(String, String)] = []
  fn check(rows : ArrayView[(String, Bytes)], orphan : Bool) {
    points.clear()
    check_client_first_task_material_slots(
      key,
      rows,
      (namespace_name, row_key) => {
        points.push((namespace_name, row_key))
        Ok(!orphan || row_key != chunk_keys[3])
      },
      "custody lost",
    )
  }
  fn construct(refuse : Bool, original : ClientCapturedInferRunMaterials) {
    prepare_client_local_node_infer_first_write_materials(
      original,
      (held, scratch) => {
        quotes.push((held, scratch))
        !refuse
      },
      () => true,
    )
  }
  assert_true(construct(true, material) is Err(CapacityExceeded))
  assert_eq(quotes.length(), 1)
  assert_eq(points.length(), 0)
  let paid = construct(false, material).unwrap()
  let other = construct(false, { ..material, request: equivalent, }).unwrap()
  let paid_quotes = quotes.length()
  assert_true(other.journal_inputs(request, compiled, definition) is None)
  assert_true(paid.journal_inputs(equivalent, compiled, definition) is None)
  let (publication_policy, materials_cid, rows) = paid
    .journal_inputs(request, compiled, definition)
    .unwrap()
  assert_eq(
    materials_cid,
    client_task_material_original_cid(material.wire).unwrap(),
  )
  assert_eq(publication_policy, source_free_policy_originals_wire)
  assert_eq(rows.length(), 1)
  assert_eq(rows[0], (chunk_keys[0], @utf8.encode(material.wire)))
  let foreign_request = prepare_source_free_client_request_identity(
    prepared,
    "sha256:" + "b".repeat(64),
    "other-model-submit",
  ).unwrap()
  let foreign_key = client_task_material_read_keys(
      client_request_scope_cid(foreign_request),
    )[0]
  assert_not_eq(foreign_key, chunk_keys[0])
  let foreign = [(foreign_key, rows[0].1)]
  assert_true(check(foreign[:], false) is Err(ForeignRun))
  assert_true(points.is_empty())
  assert_true(check(rows, true) is Err(Observation("custody lost")))
  assert_eq(
    points[points.length() - 1],
    ("client_task_run_materials", chunk_keys[3]),
  )
  assert_true(check(rows, false) is Ok(_))
  assert_eq(
    points,
    chunk_keys.map(chunk => ("client_task_run_materials", chunk)),
  )
  let staged = prepare_client_run_journal_initial_append(
    request,
    definition,
    (0, 0L),
    run_observation_originals=Some(admitted.observation.wire().unwrap()),
    task_materials_cid=Some(materials_cid),
    publication_policy_originals=Some(publication_policy),
  ).unwrap()
  let (_, run) = staged.admission_writes()
  let run = run.physical()
  let (stored, policy, observation) = decode_client_run_journal_row_with_retained_identity(
    run.body,
    request,
    definition,
    require_retained_identity=true,
  ).unwrap()
  assert_eq(stored.task_materials_cid, Some(materials_cid))
  assert_eq(stored.publication_policy_originals, Some(publication_policy))
  assert_eq(
    client_run_journal_row_body(
      stored,
      local_run_policy_originals=policy,
      run_observation_originals=observation,
    ).unwrap(),
    run.body,
  )
  assert_eq(quotes.length(), paid_quotes)
}
