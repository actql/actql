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
test "combined Journal reopens one saved response for two ordered Effect dispatches" {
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
        cid("f"),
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
    effect_ledger: prepared.iter().concat(dispatches.iter()).collect(),
    binding: resume_binding,
    effect_authorization: None,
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
  let root = model_state_test_directory()
  defer remove_model_state_test_directory(root)
  let body = b"[{\"success\":true},{\"success\":false}]"
  {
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
    for entry in checkpoint.effect_ledger {
      let key = @publication_host.client_effect_ledger_entry_key(
        run_key,
        artifact.checkpoint_cid,
        entry.cid,
      )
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
    let journal = original_model_state_test_journal(
      database,
      bind_original_model_state_test_points(database),
      "",
    )
    match
      client_record_node_effect_dispatch_batch_response(
        journal,
        input,
        dispatches,
        cid("9"),
        200,
        body,
        access,
      ) {
      Ok(_) => ()
      Err(Dispatch(@publication_host.DispatchOriginalChanged)) =>
        fail("dispatch original changed")
      Err(Dispatch(_)) => fail("dispatch response planning failed")
      Err(Commit(cause)) =>
        fail("commit: " + shared_effect_response_error(cause))
      Err(_) => fail("other response write failure")
    }
  }

  let reopened = reopen_source_capture_test_database(root)
  defer close_original_model_state_test_database(reopened)
  assert_eq(shared_effect_response_storage_counts(reopened), [
    1,
    body.length(),
    2,
  ])
  let journal = original_model_state_test_journal(
    reopened,
    bind_original_model_state_test_points(reopened),
    "",
  )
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
    assert_eq(response.credential_use_cid, cid("9"))
    assert_eq(response.status_code, 200)
  }

  // Move the original response metadata off the second dispatch's key.
  // A surviving member must never turn a partially bound batch into a reply.
  assert_eq(
    move_shared_effect_response_binding(reopened, dispatches[1].cid, cid("7")),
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
extern "js" fn shared_effect_response_error(
  error : @node_journal.HostError,
) -> String = "error => String(error)"
