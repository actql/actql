///|
fn shared_effect_response_fixture_wire(
  fields : Map[String, Json],
) -> String raise {
  @identity.stringify_value(
    @identity.from_json(Json::object(fields), 128, 8, 4096),
    4096,
    128,
    8,
  )
}

///|
fn shared_effect_response_fixture_approval(
  artifact : @checkpoint.SealedCheckpoint,
  definition_cid : String,
  run_id : String,
  authority : String,
  at : String,
  limits : @checkpoint.WireLimits,
) -> @checkpoint.VerifiedResolution raise {
  let reviewer = "fixture-reviewer"
  let key = "fixture-reviewer-key"
  // This fixture starts with an admitted claim; it does not test signatures.
  let signature = "A".repeat(86) + "=="
  let approval = @checkpoint.prepare_effect_approval_proof(
    artifact,
    shared_effect_response_fixture_wire({
      "version": Json::string("actql-approval-attestation/0.1"),
      "approved_at": Json::string(at),
      "approver": Json::string(reviewer),
      "authority_scope_cid": Json::string(authority),
      "claims": Json::array([Json::string("effect_scope_approved")]),
      "effect_preview_cid": Json::string(
        artifact.checkpoint.required_artifact_cid,
      ),
      "review_projection_cid": Json::string(
        artifact.checkpoint.review_projection_cid,
      ),
    }),
    authority,
    limits,
  ).unwrap()
  let (evidence, evidence_cid) = @checkpoint.seal_prepared_effect_approval_proof(
    approval, key, signature,
  ).unwrap()
  let proof = @checkpoint.prepare_resolution_proof(
    artifact,
    shared_effect_response_fixture_wire({
      "version": Json::string("actql-checkpoint-resolution/0.1"),
      "actor": Json::string(reviewer),
      "approval_evidence_cid": Json::string(evidence_cid),
      "checkpoint_cid": Json::string(artifact.checkpoint_cid),
      "checkpoint_id": Json::string(artifact.checkpoint.checkpoint_id),
      "decided_at": Json::string(at),
      "decision": Json::string("approved"),
      "required_artifact_cid": Json::string(
        artifact.checkpoint.required_artifact_cid,
      ),
      "review_projection_cid": Json::string(
        artifact.checkpoint.review_projection_cid,
      ),
      "resolution_id": Json::string("fixture-resolution"),
      "run_definition_cid": Json::string(definition_cid),
      "run_id": Json::string(run_id),
    }),
    limits,
  ).unwrap()
  let signed = @checkpoint.seal_prepared_resolution_proof(proof, key, signature).unwrap()
  let admitted = @checkpoint.admit_checkpoint_resolution(
    artifact,
    signed,
    Some(evidence),
    {
      key_id: key,
      reviewer_id: reviewer,
      expected_authority_scope_cid: authority,
      authority_context_cid: authority,
      policy_cid: "sha256:" + "5".repeat(64),
      proof_preimage: proof.preimage(),
    },
    [{ key_id: key, reviewer_id: reviewer, }],
    at,
    limits,
  ).unwrap()
  @checkpoint.seal_verified_resolution(
    admitted, "fixture-host-key", signature, limits,
  ).unwrap()
}

///|
extern "js" fn shared_effect_response_storage_counts(
  database : OriginalModelStateTestDatabase,
) -> FixedArray[Int32] =
  #|db => { const row = db.prepare(`
  #|  SELECT COUNT(*) FILTER (WHERE namespace = 'client_effect_response_bytes') AS bodies,
  #|    COALESCE(SUM(length(body)) FILTER (WHERE namespace = 'client_effect_response_bytes'), 0) AS bytes,
  #|    COUNT(*) FILTER (WHERE namespace = 'client_effect_response_meta') AS bindings
  #|  FROM actql_records
  #|`).get(); return [row.bodies, row.bytes, row.bindings]; }

///|
extern "js" fn move_shared_effect_response_binding(
  database : OriginalModelStateTestDatabase,
  from : String,
  to : String,
) -> Int32 =
  #|(db, from, to) => db.prepare(
  #|  "UPDATE actql_records SET record_key = ? WHERE namespace = 'client_effect_response_meta' AND record_key = ?"
  #|).run(to, from).changes

///|
priv struct SharedEffectResponseFixture {
  input : ClientNodeEffectResumeAdmissionInput
  claims : FixedArray[@publication_host.ClientEffectDispatchClaim]
  dispatches : FixedArray[@effect.EffectLedgerEntry]
  access : ClientNodeEffectJournalAccess
}

///|
extern "js" fn replace_shared_effect_response_body(
  database : OriginalModelStateTestDatabase,
  body : Bytes,
) -> Int32 =
  #|(db, body) => db.prepare(
  #|  "UPDATE actql_records SET body = ? WHERE namespace = 'client_effect_response_bytes'"
  #|).run(body).changes

///|
fn shared_effect_response_fixture(
  root : String,
  request_cid : String,
  dispatched : Bool,
) -> SharedEffectResponseFixture raise {
  let (_, _, _, definition, request) = source_free_effect_originals_fixture()
  fn cid(digit : String) {
    "sha256:" + digit.repeat(64)
  }
  let authority = @publication_host.client_request_authority_scope_cid(request)
  let scope = @publication_host.client_request_logical_scope(request)
  let run_key = @publication_host.client_request_scope_cid(request)
  let run_id = @publication.run_definition_run_id(definition).unwrap()
  let definition_cid = @publication.publication_contract_identity(definition)
  let namespace_id = @publication.run_definition_namespace(definition).unwrap()
  let checkpoint_id = "shared-response"
  let preview = cid("4")
  let at = "2026-10-20T00:00:03.000Z"
  let limits = @publication_host.client_effect_ledger_wire_limits()
  let artifact = @checkpoint.seal_checkpoint(
    {
      checkpoint_id,
      continuation_state_cid: cid("3"),
      subject: RunUnit(
        run_id~,
        unit_id="fixture-unit",
        run_definition_cid=definition_cid,
      ),
      phase: Commit,
      kind: EffectSet,
      required_artifact_cid: preview,
      review_projection_cid: cid("6"),
      requirements: [EffectScopeApproved],
      reason_code: "review_required",
      human_summary: "Review the two rows",
      created_at: "2026-10-20T00:00:01.000Z",
      expires_at: "2026-10-21T00:00:00.000Z",
    },
    limits,
  ).unwrap()
  let decision = shared_effect_response_fixture_approval(
    artifact, definition_cid, run_id, authority, at, limits,
  )
  let intent_id = @checkpoint.resume_intent_id(
    artifact.checkpoint_cid,
    decision.resolution_cid,
    limits,
  ).unwrap()
  let claim : @checkpoint.ResumeClaim = {
    claimant: "fixture-host",
    generation: 1L,
  }
  guard @json.parse(@publication.publication_contract_json(definition))
    is Object(fields) &&
    fields.get("authorization_context_cid")
    is Some(String(authorization_context_cid)) else {
    fail("the original Run Definition has no authorization context")
  }
  let resume_binding : @checkpoint.ResumeBinding = {
    authorization_context_cid,
    environment_binding_cid: cid("b"),
  }
  let claims : FixedArray[@publication_host.ClientEffectDispatchClaim] = FixedArray::makei(
    2,
    index => {
      let correlation = "\"" + index.to_string() + "\""
      let locator = @effect.prepare_logical_item_locator(
        scope, "original-program", "original-node", "WriteOne", correlation, 64,
        128, 16, 4,
      ).unwrap()
      let key = @effect.prepare_effect_dispatch_key(
        scope, preview, correlation, 128, 16, 4,
      ).unwrap()
      let basis = @effect.prepare_effect_ledger_basis(
        scope,
        locator,
        key,
        cid("c"),
        cid("d"),
        cid("e"),
        request_cid,
        cid("0"),
        "unavailable",
        cid("1"),
        cid("2"),
      ).unwrap()
      { locator, key, basis, }
    },
  )
  let prepared = claims.map(item => {
    @effect.issue_prepared_effect_ledger_entry(
      item.basis,
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    ).unwrap()
  })
  let dispatches = prepared.map(entry => {
    @effect.issue_next_effect_ledger_entry(
      entry,
      "dispatching",
      None,
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    ).unwrap()
  })
  let checkpoint : @publication_host.ClientCheckpointJournalRecord = {
    artifact,
    declared_results: [],
    unknown_effects: [],
    updated_at: at,
    state: @checkpoint.admit_run_state_wire(
      @checkpoint.issue_lifecycle_run_state(run_id, Resuming, at, [], limits).unwrap(),
      limits,
    ).unwrap(),
    resolution_cid: Some(decision.resolution_cid),
    verified_wire: Some(decision.wire),
    resume_intent_id: Some(intent_id),
    resume_intent: Some({
      state: ResumeClaimed,
      generation: claim.generation,
      claimant: claim.claimant,
      lease_expires_ms: 1792454460000L,
    }),
    source_read_entered_generation: None,
    settlement_only: false,
    effect_ledger: if dispatched {
      prepared.iter().concat(dispatches.iter()).collect()
    } else {
      prepared.iter().collect()
    },
    binding: resume_binding,
    effect_authorization: Some({
      authorities: [
        { key_id: "fixture-reviewer-key", reviewer_id: "fixture-reviewer", },
      ],
      decision_subject_cid: preview,
      requested_claims: [EffectScopeApproved],
      configuration_cid: None,
    }),
  }
  let store_binding = "fixture-store"
  let run : @publication_host.ClientRunJournalEncoding = {
    request,
    definition,
    dispatch_reserved: true,
    physical_start_claimed: true,
    cancellation_head: None,
    publication_binding: Some(store_binding),
    publication_policy_originals: None,
    effect_material_originals: Some("{}"),
    task_materials_cid: None,
    debug_park: None,
    checkpoint: Some(
      @publication_host.client_checkpoint_journal_companion_row_body(checkpoint).unwrap(),
    ),
  }
  let input : ClientNodeEffectResumeAdmissionInput = {
    scope: { namespace_id, authority_scope_cid: authority, store_binding, },
    checkpoint_id,
    checkpoint_cid: artifact.checkpoint_cid,
    intent_id,
    claim,
    resume_binding,
  }
  let access : ClientNodeEffectJournalAccess = {
    current: () => true,
    fund_body: _ => true,
    fund_construction: None,
    fund_run: (_, _, _, _, _, _) => true,
    fund_submission: None,
    fund_nested: (_, _, _) => true,
    with_dispatch_original: None,
  }
  let run_body = @publication_host.client_run_journal_row_body(
    run,
    checkpoint_companion=true,
  ).unwrap()
  let database = open_original_model_state_test_database(
    root, run_key, run_body,
  )
  defer close_original_model_state_test_database(database)
  let locator_key = @publication_host.client_checkpoint_locator_key(
    authority, checkpoint_id,
  )
  add_original_model_state_test_row(
    database,
    "client_checkpoint_id_index",
    locator_key,
    @publication_host.client_checkpoint_locator_body(request, artifact, 0L).unwrap(),
  )
  advance_original_model_state_test_revision(database, "client_runs", run_key)
  let mut previous = artifact.checkpoint_cid
  for entry in checkpoint.effect_ledger {
    let key = @publication_host.client_effect_ledger_entry_key(
      run_key,
      artifact.checkpoint_cid,
      previous,
    )
    previous = entry.cid
    add_original_model_state_test_row(
      database,
      "client_effect_ledger_entries",
      key,
      @utf8.encode(entry.wire),
    )
  }
  let (witness, revision) = @publication_host.client_effect_ledger_witness(
    request,
    definition,
    checkpoint,
    _ => Ok(None),
    _ => Err(()),
    (),
  ).unwrap()
  add_original_model_state_test_row(
    database, "client_effect_custody", run_key, witness,
  )
  replace_original_model_state_test_row(
    database, "client_effect_custody", run_key, revision, witness,
  )
  { input, claims, dispatches, access, }
}

///|
fn shared_effect_response_journal(
  database : OriginalModelStateTestDatabase,
  fault~ : String = "",
) -> @node_journal.Journal {
  original_model_state_test_journal(
    database,
    bind_original_model_state_test_points(database),
    fault,
  )
}

///|
fn save_shared_effect_response(
  journal : @node_journal.Journal,
  fixture : SharedEffectResponseFixture,
  body : Bytes,
) -> Result[Unit, ClientNodeEffectResolutionIssue] {
  client_record_node_effect_dispatch_batch_response(
    journal,
    fixture.input,
    fixture.dispatches,
    "sha256:" + "9".repeat(64),
    200,
    body,
    fixture.access,
  )
}

///|
test "combined Journal reopens one saved response for two ordered Effect dispatches" {
  let root = model_state_test_directory()
  defer remove_model_state_test_directory(root)
  let fixture = shared_effect_response_fixture(
    root,
    "sha256:" + "f".repeat(64),
    true,
  )
  let { input, claims, dispatches, access, } = fixture
  let body = b"[{\"success\":true},{\"success\":false}]"
  {
    let database = reopen_source_capture_test_database(root)
    defer close_original_model_state_test_database(database)
    save_shared_effect_response(
      shared_effect_response_journal(database),
      fixture,
      body,
    ).unwrap()
  }
  let reopened = reopen_source_capture_test_database(root)
  defer close_original_model_state_test_database(reopened)
  assert_eq(shared_effect_response_storage_counts(reopened), [
    1,
    body.length(),
    2,
  ])
  let journal = shared_effect_response_journal(reopened)
  let authorized = client_select_node_unsettled_effect_response_reads(
    journal,
    input,
    [claims],
    access,
    false,
  ).unwrap()
  let responses = client_read_node_unsettled_effect_responses(
    journal,
    input,
    [claims],
    access,
    false,
    authorized,
  ).unwrap()
  assert_eq(responses.length(), 2)
  for index in 0..<2 {
    let response = responses[index].response.unwrap()
    assert_eq(responses[index].member_index, 0)
    assert_eq(responses[index].row_index, index)
    assert_eq(responses[index].dispatch.cid, dispatches[index].cid)
    assert_eq(response.body, body)
    assert_eq(response.credential_use_cid, "sha256:" + "9".repeat(64))
    assert_eq(response.status_code, 200)
  }

  assert_eq(
    replace_shared_effect_response_body(
      reopened,
      Bytes::make(body.length(), b'x'),
    ),
    1,
  )
  assert_true(
    client_read_node_unsettled_effect_responses(
      journal,
      input,
      [claims],
      access,
      false,
      authorized,
    )
    is Err(Dispatch(@publication_host.DispatchOriginalChanged)),
  )
  assert_eq(replace_shared_effect_response_body(reopened, body), 1)

  // Move the original response metadata off the second dispatch's key.
  // A surviving member must never turn a partially bound batch into a reply.
  assert_eq(
    move_shared_effect_response_binding(
      reopened,
      dispatches[1].cid,
      "sha256:" + "7".repeat(64),
    ),
    1,
  )
  assert_true(
    client_read_node_unsettled_effect_responses(
      journal,
      input,
      [claims],
      access,
      false,
      authorized,
    )
    is Err(Dispatch(@publication_host.DispatchOriginalChanged)),
  )
}

///|
fn shared_gcs_upload_fixture() -> (
  @gcs_catalog.ObjectUploadBinding,
  @gcs_catalog.ObjectUploadRequest,
  Bytes,
) {
  let collection = @gcs_catalog.prepare_object_collection_binding(
    "project",
    "bucket",
    "in/",
    "connector://exports/objects",
    "file_collection",
    "sha256:" + "a".repeat(64),
    "sha256:" + "b".repeat(64),
    { max_bytes: 8192, max_nodes: 100, max_depth: 8, },
  ).unwrap()
  let binding = @gcs_catalog.prepare_object_upload_binding(
    collection,
    "sha256:" + "c".repeat(64),
    ["storage.objects.create", "storage.objects.delete", "storage.objects.get"],
    {
      metadata: {
        max_bytes: 8192,
        max_nodes: 100,
        max_depth: 8,
        max_metadata_entries: 4,
      },
      max_content_bytes: 32,
      max_body_bytes: 2048,
      max_path_bytes: 4096,
      max_identity_bytes: 4096,
    },
  ).unwrap()
  let before = @gcs_catalog.admit_object_upload_observation(
    binding, "in/a.bin", 404, b"{}",
  ).unwrap()
  let request = @gcs_catalog.prepare_object_multipart_upload(
    binding,
    before,
    b"\x00\xff\x0d\x0a",
    "sha256:" + "f".repeat(64),
    "sha256:e9489f37fb3051e9efa1dc916004d7274e7b63975e3209708947267f2393a9be",
    "application/octet-stream",
    None,
    "sha256:" + "d".repeat(64),
  ).unwrap()
  let reply = @utf8.encode(
    "{\"bucket\":\"bucket\",\"name\":\"in/a.bin\",\"generation\":\"9007199254740994\",\"metageneration\":\"1\",\"size\":\"4\",\"contentType\":\"application/octet-stream\",\"crc32c\":\"crxyRA==\",\"metadata\":{\"actql-request\":\"sha256:" +
    "d".repeat(64) +
    "\"}}",
  )
  (binding, request, reply)
}

///|
test "a saved GCS Upload reply projects from the same request after the Journal reopens" {
  let (binding, request, reply) = shared_gcs_upload_fixture()
  let original_cid = @gcs_catalog.object_upload_cid(request)
  let root = model_state_test_directory()
  defer remove_model_state_test_directory(root)
  let fixture = shared_effect_response_fixture(root, original_cid, true)
  let { input, claims, access, .. } = fixture
  {
    let database = reopen_source_capture_test_database(root)
    defer close_original_model_state_test_database(database)
    save_shared_effect_response(
      shared_effect_response_journal(database),
      fixture,
      reply,
    ).unwrap()
  }

  let database = reopen_source_capture_test_database(root)
  defer close_original_model_state_test_database(database)
  let journal = shared_effect_response_journal(database)
  let authorized = client_select_node_unsettled_effect_response_reads(
    journal,
    input,
    [claims],
    access,
    false,
  ).unwrap()
  assert_eq(authorized.length(), 1)
  let response_reads = Ref(0)
  let observed_access = {
    ..access,
    fund_body: bytes => {
      if bytes == reply.length().to_int64() {
        response_reads.val += 1
      }
      true
    },
  }
  assert_true(
    client_read_node_unsettled_effect_responses(
      journal,
      input,
      [claims],
      observed_access,
      false,
      [],
    )
    is Err(Dispatch(@publication_host.DispatchOriginalChanged)),
  )
  let foreign = {
    ..input,
    scope: { ..input.scope, authority_scope_cid: "sha256:" + "b".repeat(64), },
  }
  assert_true(
    client_read_node_unsettled_effect_responses(
      journal,
      foreign,
      [claims],
      observed_access,
      false,
      authorized,
    )
    is Err(_),
  )
  assert_eq(response_reads.val, 0)
  let replies = client_read_node_unsettled_effect_responses(
    journal,
    input,
    [claims],
    access,
    false,
    authorized,
  ).unwrap()
  assert_eq(replies.length(), 2)
  for row in replies {
    let response = row.response.unwrap()
    assert_eq(row.dispatch.canonical_request_cid, original_cid)
    assert_eq(response.body, reply)
    assert_eq(
      @gcs_catalog.classify_object_upload_response(
        binding,
        request,
        response.status_code,
        response.body,
      ),
      Ok(Applied),
    )
  }
  assert_true(
    client_commit_node_effect_dispatch_batch(journal, input, claims, access, () => {
      1792454403000L
    })
    is Err(
      Dispatch(
        @publication_host.DispatchPlanRefused(
          @publication_host.EffectDispatchNeedsReconciliation,
        ),
      ),
    ),
  )
}

///|
test "a lost GCS Upload reply reopens as unanswered without a second claim" {
  let (_, request, _) = shared_gcs_upload_fixture()
  let original_cid = @gcs_catalog.object_upload_cid(request)
  let root = model_state_test_directory()
  defer remove_model_state_test_directory(root)
  let fixture = shared_effect_response_fixture(root, original_cid, true)
  let { input, claims, dispatches, access, } = fixture
  {
    let database = reopen_source_capture_test_database(root)
    defer close_original_model_state_test_database(database)
    client_record_node_effect_dispatch_batch_unknown(
      shared_effect_response_journal(database),
      input,
      dispatches,
      access,
    ).unwrap()
  }
  let database = reopen_source_capture_test_database(root)
  defer close_original_model_state_test_database(database)
  let journal = shared_effect_response_journal(database)
  assert_eq(shared_effect_response_storage_counts(database), [0, 0, 0])
  assert_eq(
    client_select_node_unsettled_effect_response_reads(
      journal,
      input,
      [claims],
      access,
      true,
    )
    .unwrap()
    .length(),
    0,
  )
  let unanswered = client_read_node_unsettled_effect_responses(
    journal,
    input,
    [claims],
    access,
    true,
    [],
  ).unwrap()
  assert_eq(unanswered.length(), 2)
  for row in unanswered {
    assert_eq(row.dispatch.canonical_request_cid, original_cid)
    assert_true(row.response is None)
  }
  assert_true(
    client_commit_node_effect_dispatch_batch(journal, input, claims, access, () => {
      1792454403000L
    })
    is Err(
      Dispatch(
        @publication_host.DispatchPlanRefused(
          @publication_host.EffectDispatchNeedsReconciliation,
        ),
      ),
    ),
  )
}

///|
test "a lost Effect batch claim acknowledgement leaves no second send permit after reopen" {
  let root = model_state_test_directory()
  defer remove_model_state_test_directory(root)
  let fixture = shared_effect_response_fixture(
    root,
    "sha256:" + "f".repeat(64),
    false,
  )
  let { input, claims, access, .. } = fixture
  let clock = () => 1792454403000L
  {
    let database = reopen_source_capture_test_database(root)
    defer close_original_model_state_test_database(database)
    let journal = shared_effect_response_journal(database, fault="unknown")
    assert_true(
      client_commit_node_effect_dispatch_batch(
        journal, input, claims, access, clock,
      )
      is Err(Commit(_)),
    )
  }
  let database = reopen_source_capture_test_database(root)
  defer close_original_model_state_test_database(database)
  let journal = shared_effect_response_journal(database)
  let originals = client_read_node_unsettled_effect_responses(
    journal,
    input,
    [claims],
    access,
    true,
    [],
  ).unwrap()
  assert_eq(originals.length(), 2)
  assert_true(originals.iter().all(row => row.response is None))
  assert_true(
    client_commit_node_effect_dispatch_batch(
      journal, input, claims, access, clock,
    )
    is Err(
      Dispatch(
        @publication_host.DispatchPlanRefused(
          @publication_host.EffectDispatchNeedsReconciliation,
        ),
      ),
    ),
  )
}

///|
extern "js" fn refuse_second_effect_insert(
  database : OriginalModelStateTestDatabase,
  namespace_name : String,
  initial_count : Int32,
) -> Unit =
  #|(db, namespace, count) => {
  #|  if (!['client_effect_ledger_entries', 'client_effect_response_meta'].includes(namespace)) throw new Error('invalid fixture namespace');
  #|  db.exec(`
  #|    CREATE TEMP TRIGGER refuse_second_effect_row
  #|    BEFORE INSERT ON actql_records
  #|    WHEN NEW.namespace = '${namespace}'
  #|      AND (SELECT COUNT(*) FROM actql_records WHERE namespace = NEW.namespace) = ${count + 1}
  #|    BEGIN SELECT RAISE(ABORT, 'refuse second Effect row'); END;
  #|  `);
  #|}

///|
extern "js" fn shared_effect_originals(
  database : OriginalModelStateTestDatabase,
) -> String =
  #|db => JSON.stringify(db.prepare(`
  #|  SELECT namespace, record_key, revision, hex(body) AS body FROM actql_records
  #|  WHERE namespace IN ('client_runs','client_effect_ledger_entries','client_effect_custody',
  #|    'client_effect_response_bytes','client_effect_response_meta')
  #|  ORDER BY namespace, record_key
  #|`).all())

///|
test "a late SQLite refusal rolls back the entire Effect batch claim and allows one exact claim" {
  let root = model_state_test_directory()
  defer remove_model_state_test_directory(root)
  let fixture = shared_effect_response_fixture(
    root,
    "sha256:" + "f".repeat(64),
    false,
  )
  let { input, claims, access, .. } = fixture
  let clock = () => 1792454403000L
  {
    let database = reopen_source_capture_test_database(root)
    defer close_original_model_state_test_database(database)
    let before = shared_effect_originals(database)
    refuse_second_effect_insert(database, "client_effect_ledger_entries", 2)
    assert_true(
      client_commit_node_effect_dispatch_batch(
        shared_effect_response_journal(database),
        input,
        claims,
        access,
        clock,
      )
      is Err(Commit(_)),
    )
    assert_eq(shared_effect_originals(database), before)
  }
  let database = reopen_source_capture_test_database(root)
  defer close_original_model_state_test_database(database)
  let journal = shared_effect_response_journal(database)
  guard client_commit_node_effect_dispatch_batch(
      journal, input, claims, access, clock,
    ).unwrap()
    is DispatchBatchAcknowledged(entries, _) else {
    fail("the rolled-back claim must still be acquirable")
  }
  assert_eq(entries.length(), 2)
  assert_true(
    client_commit_node_effect_dispatch_batch(
      journal, input, claims, access, clock,
    )
    is Err(
      Dispatch(
        @publication_host.DispatchPlanRefused(
          @publication_host.EffectDispatchNeedsReconciliation,
        ),
      ),
    ),
  )
}

///|
test "a late SQLite refusal leaves no partial Effect response and preserves its size limit" {
  let root = model_state_test_directory()
  defer remove_model_state_test_directory(root)
  let fixture = shared_effect_response_fixture(
    root,
    "sha256:" + "f".repeat(64),
    true,
  )
  let limit = @publication_host.CLIENT_EFFECT_SAVED_RESPONSE_BYTES
  {
    let database = reopen_source_capture_test_database(root)
    defer close_original_model_state_test_database(database)
    let before = shared_effect_originals(database)
    let journal = shared_effect_response_journal(database)
    assert_true(
      save_shared_effect_response(
        journal,
        fixture,
        Bytes::make(limit + 1, b'a'),
      )
      is Err(Dispatch(_)),
    )
    assert_eq(shared_effect_originals(database), before)

    refuse_second_effect_insert(database, "client_effect_response_meta", 0)
    assert_true(
      save_shared_effect_response(journal, fixture, b"both rows")
      is Err(Commit(_)),
    )
    assert_eq(shared_effect_originals(database), before)
  }
  let database = reopen_source_capture_test_database(root)
  defer close_original_model_state_test_database(database)
  save_shared_effect_response(
    shared_effect_response_journal(database),
    fixture,
    Bytes::make(limit, b'a'),
  ).unwrap()
  assert_eq(shared_effect_response_storage_counts(database), [1, limit, 2])
}
