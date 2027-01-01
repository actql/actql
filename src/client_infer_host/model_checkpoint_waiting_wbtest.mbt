///|
test "Model waiting requires the exact original Run and commits the scoped indexes" {
  let account = Ref(evidence_account(@authorization.Allow))
  let at = "2026-10-02T00:00:00.000Z"
  let (active, prepared, _, prefix_work) = entry_gate_fixture(
    Ref(0),
    account,
    Ref(at),
    Ref(Some(egress_fixture_observation())),
  )
  let run = active.run_binding.unwrap()
  let publication = @publication_host.client_compiled_run_admission(
    run.compiled,
  )
  let scope = @model.prepared_model_scope(prepared).unwrap()
  let (run_id, definition_cid, unit_id) = @publication.model_invocation_scope_run(
    scope,
  )
  let scope_cid = @publication.model_invocation_scope_cid(scope)
  let field_cid = "sha256:" + "a".repeat(64)
  let review_body = fixture_canonical(
    Json::object({
      "version": Json::string("actql-run-review-projection/0.1"),
      "prepared_invocation_cid": Json::string(
        @publication.model_invocation_scope_prepared_cid(scope),
      ),
      "execution_context_cid": Json::string(
        @publication.run_publication_execution_context(publication),
      ),
      "host_policy_cid": Json::string(
        @publication.run_publication_host_policy(publication),
      ),
      "approval_claims": Json::array([Json::string("invocation_scope_approved")]),
      "authoring_context_cid": Json::string(field_cid),
      "redaction_policy_cid": Json::string(field_cid),
      "sensitivity": Json::string("restricted"),
      "retention_class": Json::string("approval-evidence"),
      "encryption_required": Json::boolean(true),
      "expires_at": Json::string("2026-10-04T00:00:00.000Z"),
      "displayed_scope": Json::object({
        "model_invocation_scope_cid": Json::string(scope_cid),
        "model_call_slot_cids": Json::array(
          @publication.model_invocation_scope_slots(scope).map(Json::string),
        ),
      }),
      "displayed_authoring_context": Json::array([]),
    }),
  )
  fn seal_review(body : String) {
    @publication.seal_run_evidence_value(
      "run_review_projection", body, 65536, 4096, 64,
    ).unwrap()
  }
  let review = seal_review(review_body)
  let review_wire = @publication.run_evidence_value_json(review)
  let review_bytes = @utf8.encode(review_wire)
  let review_storage_cid = "sha256:" + @sha.hex(review_bytes)
  let review_cid = @publication.run_evidence_value_identity(review)
  assert_false(review_storage_cid == review_cid)
  let original_input = @publication_host.client_model_captured_input_receipt(
    run_id, definition_cid, b"original fixed input",
  )
  let continuation_wire = fixture_canonical(
    Json::object({
      "version": Json::string("actql-installed-model-continuation/0.1"),
      "scopeCid": Json::string(scope_cid),
      "receipt": Json::object({
        "ownerId": Json::string(original_input.owner_id),
        "cid": Json::string(original_input.cid),
        "runId": Json::string(original_input.run_id),
        "runDefinitionCid": Json::string(original_input.run_definition_cid),
      }),
    }),
  )
  let source_captures = ["sha256:" + "c".repeat(64), "sha256:" + "b".repeat(64)]
  let with_file = @publication_host.prepare_client_model_waiting_material(
    scope,
    review,
    continuation_wire,
    at,
    "2026-10-03T00:00:00.000Z",
    65536,
    (_, _, _) => true,
    source_captures=source_captures[:],
  ).unwrap()
  let restored_file = @publication_host.admit_client_model_review_continuation(
    with_file.artifact,
    with_file.continuation,
    65536,
    (_, _, _) => true,
    at,
    () => true,
  ).unwrap()
  assert_eq(restored_file.source_captures().to_owned(), source_captures)
  let changed_file = @utf8.decode(with_file.continuation).replace(
    old=source_captures[0],
    new=field_cid,
  )
  assert_true(
    @publication_host.admit_client_model_review_continuation(
      with_file.artifact,
      @utf8.encode(changed_file),
      65536,
      (_, _, _) => true,
      at,
      () => true,
    )
    is Err(_),
  )
  let continuation = @utf8.encode(
    fixture_canonical(
      Json::object({
        "version": Json::string("actql-installed-model-checkpoint-storage/0.1"),
        "run_definition_cid": Json::string(definition_cid),
        "model_invocation_scope_cid": Json::string(scope_cid),
        "review_projection_cid": Json::string(review_cid),
        "review_storage_cid": Json::string(review_storage_cid),
        "continuation_wire": Json::string(continuation_wire),
        "source_captures": Json::array([]),
      }),
    ),
  )
  let continuation_cid = "sha256:" + @sha.hex(continuation)
  let checkpoint = @checkpoint.seal_checkpoint(
    {
      checkpoint_id: "model-original",
      continuation_state_cid: continuation_cid,
      subject: @checkpoint.RunUnit(
        run_id~,
        unit_id~,
        run_definition_cid=definition_cid,
      ),
      phase: Preflight,
      kind: ModelInvocation,
      required_artifact_cid: scope_cid,
      review_projection_cid: @publication.run_evidence_value_identity(review),
      requirements: [InvocationScopeApproved],
      reason_code: "delegated_decision_deferred",
      human_summary: "Approve fixed Model calls",
      created_at: at,
      expires_at: "2026-10-03T00:00:00.000Z",
    },
    { max_wire_bytes: 65536, max_nodes: 4096, max_depth: 64, },
  ).unwrap()
  // Public Reference shape for this Journal fixture. The host's current
  // Account and physical authentication are supplied by the test callback.
  let epoch_wire =
    #|{"authenticator":"cccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccccc","authorityScopeCid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","epochNonce":"bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb","expiresAt":2000,"notBefore":1000,"version":"actql-submission-epoch/0.1"}
  let reference = @publication_host.prepare_client_submission_reference_record(
    @publication_host.admit_client_submission_epoch_token(epoch_wire).unwrap(),
    "waiting-original",
  ).unwrap()
  let submission_key = @publication_host.client_submission_reference_record_request_id(
    reference,
  )
  let request = @publication_host.prepare_source_free_client_request_identity(
    active.prepared.unwrap(),
    field_cid,
    submission_key,
  ).unwrap()
  fn retained_run_body(observation : String) {
    @publication_host.client_run_journal_row_body(
      {
        request,
        definition: run.definition,
        dispatch_reserved: true,
        physical_start_claimed: true,
        cancellation_head: None,
        publication_binding: Some("retained-publisher-binding"),
        publication_policy_originals: None,
        effect_material_originals: None,
        task_materials_cid: None,
        source_progress: Some("[]"),
        checkpoint: None,
        debug_park: None,
      },
      local_run_policy_originals=Some("{}"),
      run_observation_originals=Some(observation),
    ).unwrap()
  }
  let observation_wire = @publication_host.capture_client_run_observation_originals(
      run.compiled,
      run.definition,
    )
    .unwrap()
    .wire()
    .unwrap()
  let body = retained_run_body(observation_wire)
  let before : @publication_host.ClientJournalPhysicalRow = {
    key: @publication_host.client_request_scope_cid(request),
    revision: 2L,
    body,
  }
  let written_at = "2026-10-02T00:00:00.007Z"
  let decoded = Ref(0)
  let observation_charges = Ref(0)
  fn prepare_selected(
    before : @publication_host.ClientJournalPhysicalRow,
    current : () -> Bool,
    selected_scope : @publication.BoundModelInvocationScope,
    selected_artifact : @checkpoint.SealedCheckpoint,
    selected_review : @publication.RunEvidenceValue,
  ) {
    @publication_host.prepare_client_model_waiting_checkpoint_write(
      request,
      run.compiled,
      run.definition,
      before,
      selected_artifact,
      selected_scope,
      selected_review,
      {
        authorization_context_cid: field_cid,
        environment_binding_cid: field_cid,
      },
      written_at,
      current,
      _ => {
        decoded.val += 1
        Ok(())
      },
      (bytes, nodes, depth) => {
        observation_charges.val += 1
        bytes > 0 && nodes > 0 && depth == 64
      },
      () => true,
      (_, _, _) => Ok(()),
    )
  }
  let prepare = (before, current) => {
    prepare_selected(before, current, scope, checkpoint, review)
  }
  assert_true(prepare(before, () => false) is Err(@publication_host.NotCurrent))
  assert_true(
    prepare({ ..before, key: "foreign", }, () => true)
    is Err(@publication_host.ForeignOriginal),
  )
  let (foreign, other_prepared, _, other_work) = entry_gate_fixture(
    Ref(0),
    account,
    Ref(at),
    Ref(Some(egress_fixture_observation())),
    configure=active => {
      invocation_fixture_compiled(
        active,
        prepare_expires_at="2099-01-02T00:00:00.000Z",
      )
      |> ignore
    },
  )
  let other_scope = @model.prepared_model_scope(other_prepared).unwrap()
  let (_, other_definition, _) = @publication.model_invocation_scope_run(
    other_scope,
  )
  assert_eq(other_definition, definition_cid)
  let other_prepared_cid = @publication.model_invocation_scope_prepared_cid(
    other_scope,
  )
  let prepared_cid = @publication.model_invocation_scope_prepared_cid(scope)
  assert_false(prepared_cid == other_prepared_cid)
  assert_eq(@publication.model_invocation_scope_cid(other_scope), scope_cid)
  let alternate_review = seal_review(
    review_body.replace(old=prepared_cid, new=other_prepared_cid),
  )
  let alternate = @checkpoint.seal_checkpoint(
    {
      ..checkpoint.checkpoint,
      review_projection_cid: @publication.run_evidence_value_identity(
        alternate_review,
      ),
    },
    { max_wire_bytes: 65536, max_nodes: 4096, max_depth: 64, },
  ).unwrap()
  assert_true(
    @checkpoint.bind_model_checkpoint(alternate, other_scope, alternate_review)
    is Ok(_),
  )
  assert_true(
    prepare_selected(
      before,
      () => true,
      other_scope,
      alternate,
      alternate_review,
    )
    is Err(@publication_host.ForeignOriginal),
  )
  assert_eq(decoded.val, 0)
  assert_eq(observation_charges.val, 0)
  let other_run = foreign.run_binding.unwrap()
  let other_observation = @publication_host.capture_client_run_observation_originals(
      other_run.compiled,
      other_run.definition,
    )
    .unwrap()
    .wire()
    .unwrap()
  assert_true(
    prepare({ ..before, body: retained_run_body(other_observation), }, () => {
      true
    })
    is Err(@publication_host.ForeignOriginal),
  )
  assert_eq(observation_charges.val, 1)
  cancel(foreign) |> ignore
  assert_true(fixture_finish(foreign, initial_work=other_work) is Stopped(_))
  assert_true(cleanup(foreign).unwrap())
  let plan = prepare(before, () => true).unwrap()
  let (original, mutations) = @publication_host.client_model_waiting_checkpoint_storage(
    plan,
  )
  assert_eq(original.row.body, before.body)
  assert_eq(mutations.length(), 3)
  assert_eq(mutations[0].target.namespace_name, "client_runs")
  assert_eq(mutations[0].expected_revision, Some(2L))
  assert_eq(mutations[1].target.namespace_name, "client_checkpoint_id_index")
  assert_eq(
    mutations[1].target.key,
    @publication_host.client_checkpoint_locator_key(field_cid, "model-original"),
  )
  assert_eq(mutations[1].expected_revision, None)
  assert_eq(
    mutations[2].target.namespace_name,
    "client_pending_checkpoints/" + field_cid,
  )
  assert_eq(
    mutations[2].target.key,
    @sha.hex_bytes(@utf8.encode(written_at)) + "!" + checkpoint.checkpoint_cid,
  )
  assert_eq(mutations[2].expected_revision, None)
  let (restored, policy, observation) = @publication_host.decode_client_run_journal_row_with_retained_identity(
    mutations[0].body,
    request,
    run.definition,
    require_retained_identity=true,
  ).unwrap()
  assert_eq(restored.publication_binding, Some("retained-publisher-binding"))
  assert_eq(policy, Some("{}"))
  assert_eq(observation, Some(observation_wire))
  assert_true(restored.checkpoint is Some(_))
  let points = Ref(0)
  let confirm = (locator_revision : Int64, pending_revision : Int64) => {
    @publication_host.confirm_client_model_waiting_checkpoint_write(
      plan,
      (namespace_name, key, extent) => {
        let index = points.val
        points.val += 1
        let mutation = mutations[index]
        if namespace_name != mutation.target.namespace_name ||
          key != mutation.target.key ||
          extent != mutation.body.length().to_int64() {
          return Err(7)
        }
        Ok(
          Some({
            key,
            revision: if index == 0 {
              3L
            } else if index == 1 {
              locator_revision
            } else {
              pending_revision
            },
            body: mutation.body,
          }),
        )
      },
      9,
    )
  }
  let observed = confirm(0L, 0L).unwrap()
  assert_eq(observed.artifact.checkpoint_cid, checkpoint.checkpoint_cid)
  assert_true(observed.state.status == @publication.WaitingCheckpoint)
  assert_eq(points.val, 3)
  points.val = 0
  assert_true(confirm(1L, 0L) is Err(9))
  assert_eq(points.val, 2)
  points.val = 0
  assert_true(confirm(0L, 1L) is Err(9))
  assert_eq(points.val, 3)

  let file_plan = prepare_selected(
    before,
    () => true,
    scope,
    with_file.artifact,
    review,
  ).unwrap()
  let (_, file_mutations) = @publication_host.client_model_waiting_checkpoint_storage(
    file_plan,
  )
  let (file_run, _, _) = @publication_host.decode_client_run_journal_row_with_retained_identity(
    file_mutations[0].body,
    request,
    run.definition,
    require_retained_identity=true,
  ).unwrap()
  let expires_at = with_file.artifact.checkpoint.expires_at
  let limits = @checkpoint.installed_checkpoint_wire_limits()
  let file_checkpoint = @publication_host.decode_client_checkpoint_journal_row(
    file_run.checkpoint.unwrap(),
    run.definition,
    limits,
  ).unwrap()
  let authorize_retirement = (
    original,
    continued,
    stored_review,
    observed_at,
    current,
  ) => {
    @publication_host.confirm_expired_client_model_review_original(
      original,
      continued,
      stored_review,
      limits,
      observed_at,
      (_, _, _) => true,
      current,
    )
  }
  assert_true(
    authorize_retirement(
      file_checkpoint,
      with_file.continuation,
      review_bytes,
      "2026-10-02T23:59:59.999Z",
      () => true,
    )
    is Err(@publication_host.InvalidMaterial),
  )
  for
    (original, continued, stored_review, current) in [
      (observed, with_file.continuation, review_bytes, true),
      (file_checkpoint, @utf8.encode(changed_file), review_bytes, true),
      (file_checkpoint, with_file.continuation, b"{}", true),
      (file_checkpoint, with_file.continuation, review_bytes, false),
    ] {
    assert_true(
      authorize_retirement(original, continued, stored_review, expires_at, () =>
        current)
      is Err(@publication_host.InvalidMaterial),
    )
  }
  let expired_original = authorize_retirement(
    file_checkpoint,
    with_file.continuation,
    review_bytes,
    expires_at,
    () => true,
  ).unwrap()
  assert_eq(
    expired_original.artifact.checkpoint_cid,
    with_file.artifact.checkpoint_cid,
  )
  assert_eq(expired_original.source_captures().to_owned(), source_captures)

  let (index_key, index_body) = @publication_host.client_saved_run_reference_locator(
    reference,
    request,
    run.definition,
  ).unwrap()
  let intent_wire =
    #|{"kind":"aql","input":{"format":"sql","text":"SELECT 1"},"parameters":null}
  let intent = @publication_host.prepare_client_submitted_intent(
    intent_wire, 65536, 4096, 64,
  ).unwrap()
  // A Review can exceed the Checkpoint envelope while keeping the same
  // invocation scope. Exercise the saved Review reader with that envelope
  // unchanged, and use the authenticated original fixed input.
  let exported = export_original_model_captured_input(active, prepared).unwrap()
  let fixed = seal_original_model_captured_input(
    active,
    prepared,
    intent,
    exported,
    (_, _, _) => true,
  ).unwrap()
  let fixed_continuation_wire = fixed
    .continuation(active, prepared, intent, (_, _, _) => true)
    .unwrap()
  let large_review = @publication.seal_run_evidence_value(
    "run_review_projection",
    review_body.replace(
      old="\"displayed_authoring_context\":[]",
      new="\"displayed_authoring_context\":[{\"note\":\"" +
        "x".repeat(66000) +
        "\"}]",
    ),
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).unwrap()
  let large_bytes = @utf8.encode(
    @publication.run_evidence_value_json(large_review),
  )
  let checkpoint_limits : @checkpoint.WireLimits = {
    max_wire_bytes: 65536,
    max_nodes: 4096,
    max_depth: 64,
  }
  assert_true(large_bytes.length() > checkpoint_limits.max_wire_bytes)
  let exact = large_bytes.length()
  fn prepare_large_review(maximum : Int32) {
    @publication_host.prepare_client_model_waiting_material(
      scope,
      large_review,
      fixed_continuation_wire,
      at,
      expires_at,
      maximum,
      (_, _, _) => true,
    )
  }
  assert_true(prepare_large_review(exact - 1) is Err(_))
  let large = prepare_large_review(exact).unwrap()
  let selected_large = @publication_host.admit_client_model_review_continuation(
    large.artifact,
    large.continuation,
    checkpoint_limits.max_wire_bytes,
    (_, _, _) => true,
    written_at,
    () => true,
  ).unwrap()
  let same_review = @publication.run_evidence_value_identity(large_review)
  let current_large_review = Ref(true)
  let measured = Ref((0, 0))
  fn fund_large_review(bytes : Int32, nodes : Int32, depth : Int32) -> Bool {
    if bytes == exact && nodes > 1 {
      measured.val = (nodes, depth)
    }
    true
  }
  fn read_input(
    receipt : @publication_host.ClientModelCapturedInputReceipt,
    aad : Bytes,
  ) -> Result[Bytes, @publication_host.ClientCheckpointJournalIssue] {
    guard receipt.cid == fixed.receipt.cid &&
      receipt.owner_id == fixed.receipt.owner_id &&
      Some(aad) == fixed.receipt.aad() else {
      return Err(@publication_host.InvalidMaterial)
    }
    Ok(fixed.body)
  }
  fn read_waiting_review(body : Bytes, maximum : Int32) {
    @publication_host.read_client_model_resume_input(
      large.artifact,
      large.continuation,
      body,
      checkpoint_limits,
      written_at,
      () => current_large_review.val,
      (bytes, nodes, depth) => {
        (bytes != exact || bytes <= maximum) &&
        fund_large_review(bytes, nodes, depth)
      },
      read_input,
    )
  }
  assert_true(read_waiting_review(large_bytes, exact) is Ok(_))
  let (nodes, depth) = measured.val
  assert_true(nodes > 1 && nodes < 10000 && depth > 1 && depth < 64)
  assert_true(read_waiting_review(large_bytes, exact - 1) is Err(_))
  assert_true(
    selected_large.confirm_public_review(
      large_bytes,
      exact,
      fund_large_review,
      written_at,
      () => true,
    )
    is Ok(cid) &&
    cid == same_review,
  )
  assert_true(
    selected_large.confirm_public_review(
      large_bytes,
      exact - 1,
      fund_large_review,
      written_at,
      () => true,
    )
    is Err(_),
  )
  let large_plan = prepare_selected(
    before,
    () => true,
    scope,
    large.artifact,
    large_review,
  ).unwrap()
  let (_, large_mutations) = @publication_host.client_model_waiting_checkpoint_storage(
    large_plan,
  )
  let (large_run, _, _) = @publication_host.decode_client_run_journal_row_with_retained_identity(
    large_mutations[0].body,
    request,
    run.definition,
    require_retained_identity=true,
  ).unwrap()
  let large_checkpoint = @publication_host.decode_client_checkpoint_journal_row(
    large_run.checkpoint.unwrap(),
    run.definition,
    limits,
  ).unwrap()
  fn retire_large_review(body : Bytes, maximum : Int32, time : String) {
    @publication_host.confirm_expired_client_model_review_original(
      large_checkpoint,
      large.continuation,
      body,
      checkpoint_limits,
      time,
      (bytes, nodes, depth) => {
        (bytes != exact || bytes <= maximum) &&
        fund_large_review(bytes, nodes, depth)
      },
      () => current_large_review.val,
    )
  }
  assert_true(retire_large_review(large_bytes, exact, written_at) is Err(_))
  assert_true(retire_large_review(large_bytes, exact, expires_at) is Ok(_))
  assert_true(retire_large_review(large_bytes, exact - 1, expires_at) is Err(_))
  assert_true(
    @publication_host.read_expired_client_model_answer_binding(
      large_checkpoint,
      large.continuation,
      large_bytes,
      checkpoint_limits,
      expires_at,
      () => current_large_review.val,
      fund_large_review,
      read_input,
    )
    is Ok(_),
  )
  let altered = @utf8.encode(
    @utf8.decode(large_bytes).replace(old="xxxx", new="yxxx"),
  )
  assert_eq(altered.length(), exact)
  assert_true(read_waiting_review(altered, exact) is Err(_))
  assert_true(retire_large_review(altered, exact, expires_at) is Err(_))
  current_large_review.val = false
  assert_true(read_waiting_review(large_bytes, exact) is Err(_))
  assert_true(retire_large_review(large_bytes, exact, expires_at) is Err(_))
  let submission_body = @publication_host.client_submitted_intent_journal_row_body(
    @publication_host.client_submission_reference_record_wire(reference),
    intent,
    run_admission=Some((request, definition_cid, 0L)),
  ).unwrap()
  let locator : @publication_host.ClientJournalPhysicalRow = {
    key: mutations[1].target.key,
    revision: 0L,
    body: mutations[1].body,
  }
  let physical_points : Array[String] = []
  let entitled = Ref(true)
  let selected_index_revision = Ref(0L)
  let refuse_submit = Ref(false)
  let waiting_row : @publication_host.ClientJournalPhysicalRow = {
    key: before.key,
    revision: 3L,
    body: mutations[0].body,
  }
  let model_row = Ref(waiting_row)
  let read : (String, String) -> Result[
    @publication_host.ClientJournalPhysicalRow?,
    Int32,
  ] = (table, key) => {
    physical_points.push(table)
    match table {
      "client_runs" if key == before.key => Ok(Some(model_row.val))
      "client_run_reference_index" if key == index_key =>
        Ok(
          Some({ key, revision: selected_index_revision.val, body: index_body, }),
        )
      "client_submitted_intents" if key == submission_key => {
        if refuse_submit.val {
          entitled.val = false
        }
        Ok(Some({ key, revision: 1L, body: submission_body, }))
      }
      _ => Err(7)
    }
  }
  let lookup = (
    locator : @publication_host.ClientJournalPhysicalRow,
    scope : String,
    store_binding : String,
  ) => {
    @publication_host.read_client_checkpoint_review_original(
      @publication.run_definition_namespace(run.definition).unwrap(),
      scope,
      store_binding,
      locator,
      read,
      row => {
        @publication_host.decode_client_run_journal_row_with_observation_originals(
          row.body,
        )
        .map(value => (value.0, value.1, value.2, false))
        .map_err(_ => 8)
      },
      9,
      (_, _, _) => Ok(()),
      _ => Ok(()),
    )
  }
  let store_binding = "retained-publisher-binding"
  guard lookup(locator, field_cid, store_binding)
    is Ok(Some(@publication_host.ModelReview(original))) else {
    abort("Expected the original waiting Model Review")
  }
  let (submission, retained) = @publication_host.client_model_waiting_originals(
    original,
  )
  assert_eq(retained.artifact.checkpoint_cid, checkpoint.checkpoint_cid)
  assert_eq(retained.updated_at, written_at)
  assert_true(
    retained.state.wire.contains("\"updated_at\":\"" + written_at + "\""),
  )
  assert_eq(
    @publication_host.client_saved_submission_row(submission).body,
    submission_body,
  )
  assert_eq(physical_points, [
    "client_runs", "client_run_reference_index", "client_submitted_intents",
  ])
  let summary = @encode.writer(8192, 50, 4)
  assert_true(
    original.write_summary(scope, review, at, () => entitled.val, summary),
  )
  let body = @encode.finish(summary)
  assert_eq(
    body,
    "{\"checkpointId\":\"model-original\",\"checkpointCid\":\"" +
    checkpoint.checkpoint_cid +
    "\",\"kind\":\"model_invocation\",\"phase\":\"preflight\",\"subject\":{\"kind\":\"run_unit\",\"runId\":\"" +
    run_id +
    "\",\"runDefinitionCid\":\"" +
    definition_cid +
    "\"},\"requiredArtifact\":{\"type\":\"model_invocation_scope\",\"cid\":\"" +
    scope_cid +
    "\"},\"reviewProjectionCid\":\"" +
    review_cid +
    "\",\"requirements\":[\"invocation_scope_approved\"],\"createdAt\":\"2026-10-02T00:00:00.000Z\",\"expiresAt\":\"2026-10-03T00:00:00.000Z\",\"humanSummary\":\"Approve fixed Model calls\",\"preparedInvocationCid\":\"" +
    prepared_cid +
    "\"}",
  )
  // Use the actual Model index written above and a separate Effect index in
  // the same ordered page. A settled Model leaves the Effect visible once the
  // write retires its index. A stale index alone cannot authenticate a Run.
  let effect = @checkpoint.seal_checkpoint(
    {
      ..checkpoint.checkpoint,
      checkpoint_id: "effect-original",
      subject: @checkpoint.RunUnit(
        run_id="effect-run",
        unit_id~,
        run_definition_cid="sha256:" + "e".repeat(64),
      ),
      phase: Commit,
      kind: EffectSet,
      requirements: [EffectScopeApproved],
      human_summary: "Approve fixed Effect rows",
    },
    { max_wire_bytes: 65536, max_nodes: 4096, max_depth: 64, },
  ).unwrap()
  let effect_at = "2026-10-02T00:00:00.008Z"
  let effect_original : @publication_host.ClientCheckpointPendingOriginal = {
    scope: field_cid,
    persisted_at: effect_at,
    checkpoint: effect,
    request_id: None,
    prepared_invocation_cid: None,
    cancelled: false,
    targets: [{ namespace_name: "client_runs", key: "effect-run", }],
  }
  let effect_index = @publication_host.client_checkpoint_pending_insert(
    field_cid,
    effect_at,
    effect,
    effect_original.targets,
  ).unwrap()
  fn index_row(
    mutation : @publication_host.ClientJournalPhysicalMutation,
  ) -> @publication_host.ClientCheckpointPendingRow {
    {
      order: { key: mutation.target.key, revision: 0L, body: mutation.body, },
      originals: [],
    }
  }
  let model_index = index_row(mutations[2])
  let effect_index = index_row(effect_index)
  let namespace_id = @publication.run_definition_namespace(run.definition).unwrap()
  let decode_waiting = (row : @publication_host.ClientJournalPhysicalRow) => {
    @publication_host.decode_native_client_run_journal_row_with_checkpoint_companion(
      row.body,
      None,
    )
    .map(decoded => (decoded.0, decoded.1, decoded.2, decoded.3))
    .map_err(_ => 8)
  }
  let pending_model = (read_original, observed_at) => {
    @publication_host.read_client_pending_run_checkpoint(
      namespace_id,
      field_cid,
      store_binding,
      locator,
      read_original,
      decode_waiting,
      (_, cid) => Ok(cid == scope_cid),
      9,
      (_, _, _) => Ok(()),
      _ => Ok(()),
      observed_at~,
    )
  }
  let page = @publication_host.client_checkpoint_pending_page(field_cid, "", 2).unwrap()
  let list = (rows, read_original) => {
    let page_wire = @encode.writer(16384, 256, 8)
    page
    .write(
      page_wire,
      rows,
      selected => {
        if selected.order.key == model_index.order.key {
          pending_model(read_original, None).bind(waiting => {
            match waiting {
              Some(model) => Ok(model)
              None => Err(9)
            }
          })
        } else {
          Ok(effect_original)
        }
      },
      9,
      observed_at=Some(at),
    )
    .map(_ => @encode.finish(page_wire))
  }
  let mixed = list([model_index, effect_index], read).unwrap()
  assert_true(mixed.contains(body))
  assert_true(mixed.contains("effect-original"))
  model_row.val = { ..waiting_row, revision: 4L, body: before.body, }
  assert_true(list([model_index, effect_index], read) is Err(9))
  let remaining = list([effect_index], read).unwrap()
  assert_true(remaining.contains("effect-original"))
  assert_false(remaining.contains("model-original"))
  model_row.val = waiting_row
  guard @publication_host.prepare_client_cancellation_journal_append(
      request,
      namespace_id,
      "cancel-model-review",
      3,
      16,
      Some(store_binding),
      () => Ok((0, 0L)),
      () => Ok(Some(waiting_row)),
      row => {
        request,
        definition: run.definition,
        revision: row.revision,
        cancellation_requested: false,
        publication_binding: Some(store_binding),
      },
      (_ : String) => Ok(None),
      _ => (Ok(false) : Result[Bool, Int32]),
      () => true,
    )
    is Ok(@publication_host.AppendCancellation(cancellation)) else {
    abort("The waiting Model Run must accept the cancellation")
  }
  let (cancel_key, cancel_body, witness, _, _) = @publication_host.client_cancellation_append_rows(
    cancellation,
  ).unwrap()
  let cancellation_head = @publication_host.client_cancellation_append_accepted_head(
    cancellation,
  )
  model_row.val = {
    ..waiting_row,
    revision: 4L,
    body: @publication_host.client_run_journal_row_body(
      { ..restored, cancellation_head, },
      local_run_policy_originals=policy,
      run_observation_originals=observation,
    ).unwrap(),
  }
  let read_cancelled : (String, String) -> Result[
    @publication_host.ClientJournalPhysicalRow?,
    Int32,
  ] = (namespace_name, key) => {
    if key == cancel_key && namespace_name == "client_cancellations" {
      Ok(Some({ key, revision: 0L, body: cancel_body, }))
    } else if key == cancel_key && namespace_name == "client_cancel_originals" {
      Ok(Some({ key, revision: 0L, body: witness, }))
    } else {
      read(namespace_name, key)
    }
  }
  let after_cancel = list([model_index, effect_index], read_cancelled).unwrap()
  assert_false(after_cancel.contains("model-original"))
  assert_true(after_cancel.contains("effect-original"))
  assert_true(pending_model(read_cancelled, Some(at)) is Ok(None))
  assert_true(list([model_index, effect_index], read) is Err(_))
  let select_cancelled = close_cancelled_model => {
    @publication_host.read_client_checkpoint_review_original(
      namespace_id,
      field_cid,
      store_binding,
      locator,
      read_cancelled,
      decode_waiting,
      9,
      (_, _, _) => Ok(()),
      _ => Ok(()),
      close_cancelled_model~,
    )
  }
  assert_true(select_cancelled(false) is Ok(None))
  guard select_cancelled(true)
    is Ok(Some(@publication_host.ModelReview(cancelled))) else {
    abort(
      "An answer-only Host must distinguish the cancelled Model from a missing checkpoint",
    )
  }
  let (_, cancelled_record) = @publication_host.client_model_waiting_originals(
    cancelled,
  )
  assert_eq(cancelled_record.artifact.checkpoint_cid, checkpoint.checkpoint_cid)
  model_row.val = waiting_row
  let other_review = seal_review(
    review_body.replace(
      old="2026-10-04T00:00:00.000Z",
      new="2026-10-05T00:00:00.000Z",
    ),
  )
  let denied = @encode.writer(8192, 50, 4)
  assert_false(
    original.write_summary(scope, other_review, at, () => true, denied),
  )
  assert_false(original.write_summary(scope, review, at, () => false, denied))
  assert_false(
    original.write_summary(
      scope,
      review,
      checkpoint.checkpoint.expires_at,
      () => true,
      denied,
    ),
  )
  assert_false(
    original.write_summary(scope, review, "invalid-clock", () => true, denied),
  )
  @encode.string_value(denied, "untouched")
  assert_eq(@encode.finish(denied), "\"untouched\"")
  let (chosen_checkpoint, chosen_continuation) = original
    .review_opening(field_cid, store_binding, written_at, () => true)
    .unwrap()
  assert_eq(chosen_checkpoint, checkpoint.checkpoint_cid)
  assert_eq(chosen_continuation, continuation_cid)
  assert_true(
    original.review_opening(field_cid, "foreign-store", written_at, () => true)
    is Err(_),
  )
  assert_true(
    original.review_opening(
      field_cid,
      store_binding,
      checkpoint.checkpoint.expires_at,
      () => true,
    )
    is Err(_),
  )
  let funded = Ref(0)
  let fund = (bytes, _, _) => {
    funded.val += bytes
    true
  }
  let selected = @publication_host.admit_client_model_review_continuation(
    checkpoint,
    continuation,
    continuation.length(),
    fund,
    written_at,
    () => true,
  ).unwrap()
  let (named_input, aad) = selected.captured_input().unwrap()
  assert_eq(named_input.run_id, original_input.run_id)
  assert_eq(named_input.run_definition_cid, original_input.run_definition_cid)
  assert_eq(named_input.cid, original_input.cid)
  assert_eq(Some(aad), original_input.aad())
  assert_eq(selected.storage_cid(), review_storage_cid)
  assert_true(selected.source_captures().is_empty())
  assert_eq(funded.val, continuation.length())
  assert_true(
    @publication_host.admit_client_model_review_continuation(
      checkpoint,
      continuation,
      continuation.length() - 1,
      fund,
      written_at,
      () => true,
    )
    is Err(_),
  )
  assert_eq(funded.val, continuation.length())
  assert_true(
    @publication_host.admit_client_model_review_continuation(
      checkpoint,
      @utf8.encode("{}"),
      continuation.length(),
      fund,
      written_at,
      () => true,
    )
    is Err(_),
  )
  let retained_review = selected
    .confirm_review(
      scope,
      review_bytes,
      review_bytes.length(),
      fund,
      written_at,
      () => true,
    )
    .unwrap()
  assert_eq(retained_review, review_bytes)
  assert_true(
    selected.confirm_review(
      scope,
      @utf8.encode(" " + review_wire),
      review_bytes.length() + 1,
      fund,
      written_at,
      () => true,
    )
    is Err(_),
  )
  assert_true(
    selected.confirm_review(
      other_scope,
      review_bytes,
      review_bytes.length(),
      fund,
      written_at,
      () => true,
    )
    is Err(_),
  )
  let current_review = Ref(true)
  assert_true(
    selected.confirm_review(
      scope,
      review_bytes,
      review_bytes.length(),
      (_, _, _) => {
        current_review.val = false
        true
      },
      written_at,
      () => current_review.val,
    )
    is Err(_),
  )
  physical_points.clear()
  assert_true(
    lookup({ ..locator, revision: 1L, }, field_cid, store_binding) is Err(9),
  )
  assert_true(
    lookup(locator, "sha256:" + "b".repeat(64), store_binding) is Ok(None),
  )
  assert_eq(physical_points.length(), 0)
  assert_true(lookup(locator, field_cid, "different-store") is Err(9))
  assert_eq(physical_points, ["client_runs"])
  selected_index_revision.val = 1L
  assert_true(lookup(locator, field_cid, store_binding) is Err(9))
  selected_index_revision.val = 0L
  refuse_submit.val = true
  guard lookup(locator, field_cid, store_binding)
    is Ok(Some(@publication_host.ModelReview(revoked))) else {
    abort("Expected the original Model Review before publication")
  }
  // The Journal snapshot is DATA. The public projection still checks the
  // current authority after its original Submission has been read.
  assert_false(entitled.val)
  assert_true(
    revoked.review_opening(field_cid, store_binding, written_at, () => {
      entitled.val
    })
    is Err(_),
  )
  let revoked_output = @encode.writer(8192, 50, 4)
  assert_false(
    revoked.write_summary(scope, review, at, () => entitled.val, revoked_output),
  )
  @encode.string_value(revoked_output, "untouched")
  assert_eq(@encode.finish(revoked_output), "\"untouched\"")
  cancel(active) |> ignore
  assert_true(fixture_finish(active, initial_work=prefix_work) is Stopped(_))
  assert_true(cleanup(active).unwrap())
}
