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
  let id = client_saved_run_id_locator_point(
    client_request_authority_scope_cid(request),
    "original-infer-first-run",
  )
  let (locator, _) = client_saved_run_reference_locator(
    reference, request, definition,
  ).unwrap()
  let retention = issue_client_local_run_retention_policy(
    installed.profile,
    started,
  ).unwrap()
  let binding = select_client_local_node_values_publication_binding(
    definition,
    "local-results",
    "sha256:" + "d".repeat(64),
    7UL,
    9UL,
  ).unwrap()
  let quotes : Array[(Int64, Int64)] = []
  let header_keys : Array[(String, String)] = []
  fn select(
    materials : ClientLocalNodeInferFirstWriteMaterials?,
    orphan : Bool,
  ) {
    prepare_client_local_node_values_first_write(
      admitted,
      installed,
      retention,
      binding,
      1024,
      (namespace_name, row_key, bound) => {
        if namespace_name == CLIENT_REQUEST_CANCELLATION_NAMESPACE &&
          row_key == key {
          return Ok(None)
        }
        if namespace_name == id.key.namespace_name && row_key == id.key.key {
          return Ok(None)
        }
        if namespace_name == CLIENT_LOCAL_RUN_REFERENCE_INDEX_NAMESPACE &&
          row_key == locator &&
          bound == CLIENT_SUBMISSION_REFERENCE_RECORD_BYTES.to_int64() {
          return Ok(None)
        }
        if namespace_name == "client_run_custody" && row_key == "issued" {
          return Ok(Some(inventory_row("issued", b"0")))
        }
        Err("unexpected point")
      },
      (namespace_name, row_key) => {
        header_keys.push((namespace_name, row_key))
        if orphan &&
          namespace_name == "client_task_run_materials" &&
          row_key == chunk_keys[3] {
          return Ok(Some({ key: row_key, revision: 0L, body_bytes: 1L, }))
        }
        Ok(None)
      },
      (_, _, _) => Ok(()),
      "custody lost",
      infer_materials=materials,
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
  assert_eq(header_keys.length(), 0)
  let paid = construct(false, material).unwrap()
  let other = construct(false, { ..material, request: equivalent, }).unwrap()
  let paid_quotes = quotes.length()
  assert_true(select(Some(other), false) is Err(InvalidOriginal))
  let foreign_request = prepare_source_free_client_request_identity(
    prepared,
    "sha256:" + "b".repeat(64),
    "other-model-submit",
  ).unwrap()
  let foreign_key = client_task_material_read_keys(
      client_request_scope_cid(foreign_request),
    )[0]
  assert_not_eq(foreign_key, chunk_keys[0])
  let foreign_material = { ..paid, rows: [(foreign_key, paid.rows[0].1)], }
  assert_true(select(Some(foreign_material), false) is Err(ForeignRun))
  assert_true(select(Some(paid), true) is Err(Observation("custody lost")))
  assert_eq(quotes.length(), paid_quotes)
  header_keys.clear()
  let staged = select(Some(paid), false).unwrap()
  assert_eq(
    header_keys,
    [
      ("client_runs", key),
      ..chunk_keys.map(chunk => ("client_task_run_materials", chunk)),
    ],
  )
  let mutations : Array[(String, String, Int64?, Bytes)] = []
  assert_true(
    visit_client_local_node_values_first_writes(staged, (
      ns,
      row_key,
      revision,
      body,
    ) => {
      mutations.push((ns, row_key, revision, body))
      true
    }),
  )
  assert_eq(mutations[0].0, "client_run_custody")
  assert_eq(mutations[1].0, "client_runs")
  assert_eq(mutations[2].0, "client_run_reference_index")
  assert_eq(mutations[3].0, id.key.namespace_name)
  assert_eq(mutations[4].0, "client_task_run_materials")
  assert_eq(mutations.length(), 5)
  let (stored, policy, observation) = decode_client_run_journal_row_with_retained_identity(
    mutations[1].3,
    request,
    definition,
    require_retained_identity=true,
  ).unwrap()
  assert_eq(
    stored.task_materials_cid,
    Some(client_task_material_original_cid(material.wire).unwrap()),
  )
  assert_eq(
    stored.publication_policy_originals,
    Some(source_free_policy_originals_wire),
  )
  assert_eq(mutations[4].3, @utf8.encode(material.wire))
  let rows = mutations.map(mutation => {
    (
      mutation.0,
      inventory_row(
        mutation.1,
        mutation.3,
        revision=mutation.2.map(rev => rev + 1L).unwrap_or(0L),
      ),
    )
  })
  rows.push(("client_submitted_intents", preparing))
  fn confirm() {
    confirm_client_local_node_values_first_write(
      staged,
      reference,
      (ns, row_key, _) => inventory_read(rows, ns, row_key),
      "custody lost",
    )
  }
  assert_true(confirm() is Ok(_))
  // A valid alternate packet cannot acknowledge this submission's
  // original Model Write, even when the Run identity and revision still match.
  let foreign_policy =
    #|{"classification":"unknown","source_data_policy_cids":[],"source_response_policy_cids":[],"unknown_provenance":false,"version":"actql-effective-data-policy/0.1"}
  let foreign_policy_cid = "sha256:c85fc550a861f767d757f1a578443e4ca62ffbcce149f8803f0fedd5da64d6bc"
  let foreign_packet = encode_client_run_policy_originals([
    ("data_policy", foreign_policy_cid, foreign_policy),
  ]).unwrap()
  let foreign_bodies = read_client_run_policy_originals(foreign_packet).unwrap()
  assert_eq(
    @publication.captured_effect_dependency_body_cid(foreign_bodies[0]),
    foreign_policy_cid,
  )
  let original_run = rows[1]
  fn encode_run(record : ClientRunJournalEncoding) {
    client_run_journal_row_body(
      record,
      local_run_policy_originals=policy,
      run_observation_originals=observation,
    ).unwrap()
  }
  assert_eq(encode_run(stored), original_run.1.body)
  let replacement = encode_run({
    ..stored,
    publication_policy_originals: Some(foreign_packet),
  })
  rows[1] = (original_run.0, { ..original_run.1, body: replacement, })
  assert_true(confirm() is Err("custody lost"))
  rows[1] = original_run
  assert_true(confirm() is Ok(_))
  assert_eq(quotes.length(), paid_quotes)
  let saved = rows[4]
  rows[4] = (saved.0, { ..saved.1, revision: 1L, })
  assert_true(confirm() is Err("custody lost"))
  rows[4] = saved
  rows.push(
    ("client_task_run_materials", inventory_row(chunk_keys[3], b"foreign")),
  )
  assert_true(confirm() is Err("custody lost"))
}
