///|
// Pure protocol DATA plus the real checked compiler/Run originals. No actual
// Journal, provider outcome, Account, physical stop or publication is issued.
struct CheckpointReconciliationFixture {
  allowed : ClientEffectAllowedRun
  definition : @publication.PublicationContract
  checkpoint : @checkpoint.SealedCheckpoint
  preview_wire : String
  invocation_wire : String
  set_wire : String
  members : Array[String]
}

///|
fn checkpoint_reconciliation_limits() -> @checkpoint.WireLimits {
  { max_wire_bytes: 1048576, max_nodes: 65536, max_depth: 64, }
}

///|
fn checkpoint_reconciliation_fixture(
  unknown~ : Bool = true,
) -> CheckpointReconciliationFixture {
  let (allowed, definition, body) = checkpoint_binding_fixture()
  let owner = allowed.compilation.owner
  let (_, invocation) = issue_client_effect_source_free_invocation(
    allowed.compilation,
    "sha256:" + "4".repeat(64),
    100000,
    10000,
    100,
  ).unwrap()
  let authoring = issue_prepared_client_authoring_context(
    client_effect_program_view(owner),
    100000,
    10000,
    100,
  ).unwrap()
  let template =
    #|{"authoring_context":"AUTHORING","barrier_provenance_cids":[],"check_environment_cid":"ENVIRONMENT","compiled_plan_cid":"PLAN","effect_preview_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","effects":[{"approval":"none","authority_scope_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","capability_evidence_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","changes":[{"after":{"state":"present","value":{"Name":"After"}},"before":{"state":"present","value":{"Name":"Before"}},"intended_changes":{"state":"present","value":{"Name":"After"}},"row_idempotency_key":"sha256:4444444444444444444444444444444444444444444444444444444444444444","row_preview_cid":"sha256:3333333333333333333333333333333333333333333333333333333333333333","target_guard":{"state":"version","version_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"},"target_row_identity":"row-1"}],"count":1,"effect_id":"save","effect_identity_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","effect_kind":"update","effect_member_preview_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","executed":false,"mapping":"mapping:fixture","max_items":1,"on_item_failure":"halt","preview_strength":"full_diff","required_permissions":["write"],"resolved_mapping_contract_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","row_order":["sha256:3333333333333333333333333333333333333333333333333333333333333333"],"source_binding_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","target":"Object","write_footprint":{"kind":"exact_targets","provider_boundary_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","provider_namespace":"provider","provider_object_identity_cids":["sha256:1111111111111111111111111111111111111111111111111111111111111111"],"resource_identity_scheme_cid":"sha256:aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa","resource_kind":"Object"}}],"encryption_required":true,"executed":false,"invocation_cid":"INVOCATION","model_derived":false,"model_invocation_evidence_cids":[],"model_response_artifact_cids":[],"model_task_contract_cids":[],"program_definition_cid":"DEFINITION","program_semantics_cid":"SEMANTICS","retention_class":"authority-evidence","run_identity_cid":"RUN","sensitivity":"private","version":"actql-effect-preview/0.1"}
  let template = template
    .replace_all(
      old="SEMANTICS",
      new=prepared_client_effect_computation_semantics_cid(owner),
    )
    .replace_all(
      old="DEFINITION",
      new=prepared_client_effect_computation_definition_cid(owner),
    )
    .replace_all(
      old="ENVIRONMENT",
      new=prepared_client_effect_computation_environment_cid(owner),
    )
    .replace_all(
      old="RUN",
      new=@publication.publication_contract_identity(definition),
    )
    .replace_all(
      old="INVOCATION",
      new=@publication.publication_contract_identity(invocation),
    )
    .replace_all(
      old="PLAN",
      new=@publication.publication_contract_identity(
        client_effect_compilation_compiled_plan(allowed.compilation),
      ),
    )
    .replace_all(
      old="\"AUTHORING\"",
      new=@publication.run_evidence_value_json(authoring),
    )
  let (preview_wire, preview) = match
    @publication.author_effect_preview_semantic_wire(
      template,
      @publication.publication_contract_identity(definition),
      @publication.run_evidence_value_identity(authoring),
      100000,
      10000,
      100,
    ) {
    Ok(value) => value
    Err(issue) => {
      println("Preview fixture: " + @debug.to_string(issue))
      abort("Preview fixture")
    }
  }
  let checkpoint = @checkpoint.seal_checkpoint(
    {
      ..body,
      required_artifact_cid: @publication.effect_preview_semantic_identity(
        preview,
      ),
    },
    checkpoint_reconciliation_limits(),
  ).unwrap()
  let state = if unknown { "unknown" } else { "applied" }
  let details = if unknown {
    "\"ledger_head_cid\":\"sha256:" + "e".repeat(64) + "\""
  } else {
    "\"outcome_receipt_cid\":\"sha256:" + "e".repeat(64) + "\""
  }
  let receipt_body = "{\"version\":\"actql-effect-apply-receipt/0.1\",\"run_identity_cid\":\"" +
    @publication.publication_contract_identity(definition) +
    "\",\"effect_preview_cid\":\"" +
    @publication.effect_preview_semantic_identity(preview) +
    "\",\"effect_member_preview_cid\":\"" +
    @publication.effect_preview_member_identity(preview, 0).unwrap() +
    "\",\"rows\":[{\"row_index\":0,\"row_preview_cid\":\"" +
    @publication.effect_preview_ordered_row_identity(preview, 0, 0).unwrap() +
    "\",\"state\":\"" +
    state +
    "\",\"dispatch_entry_cid\":\"sha256:" +
    "d".repeat(64) +
    "\",\"attempt_sequence\":1," +
    details +
    "}],\"status\":\"" +
    (if unknown { "unknown_outcome" } else { "applied" }) +
    "\"}"
  let publication_member = @publication.seal_publication_contract(
    "effect_apply_receipt", receipt_body, 100000, 10000, 100,
  ).unwrap()
  let set = @publication.issue_effect_set_apply_receipt_from_members(
    preview,
    [publication_member],
    [false],
    100000,
    10000,
    100,
  ).unwrap()
  {
    allowed,
    definition,
    checkpoint,
    preview_wire,
    invocation_wire: @publication.publication_contract_json(invocation),
    set_wire: @publication.publication_contract_json(set),
    members: [@publication.publication_contract_json(publication_member)],
  }
}

///|
fn checkpoint_reconciliation_project(
  f : CheckpointReconciliationFixture,
) -> Result[String, ClientEffectCheckpointReconciliationIssue] {
  client_effect_review_checkpoint_reconciliation_state(
    f.checkpoint,
    f.allowed,
    f.definition,
    f.checkpoint.wire,
    f.preview_wire,
    f.invocation_wire,
    f.set_wire,
    f.members,
    "2026-10-09T03:00:00.000Z",
    ["published"],
    checkpoint_reconciliation_limits(),
  )
}

///|
test "Effect settlement retains the receipt and terminal head in the same original write" {
  let fixture = checkpoint_reconciliation_fixture()
  let (checkpoint, _) = checkpoint_journal_test_original()
  let run = { ..journal_encoding_original(), definition: fixture.definition, }
  let scope = client_request_logical_scope(run.request)
  let limits = checkpoint_reconciliation_limits()
  let semantic = admit_client_effect_review_checkpoint_preview(
    fixture.checkpoint,
    fixture.allowed,
    fixture.definition,
    fixture.checkpoint.wire,
    fixture.preview_wire,
    limits,
  ).unwrap()
  let preview_cid = fixture.checkpoint.checkpoint.required_artifact_cid
  let correlation = @publication.effect_preview_row_correlation_wire(
    semantic, 0, 0,
  ).unwrap()
  let key = @effect.prepare_effect_dispatch_key(
    scope, preview_cid, correlation, 4096, 256, 16,
  ).unwrap()
  let (completed_preview_wire, preview) = @publication.complete_effect_preview_dispatch_keys_with_identity(
    fixture.preview_wire,
    [[key.cid]],
    @publication.publication_contract_identity(fixture.definition),
    @publication.effect_preview_authoring_context_cid(semantic),
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).unwrap()
  let locator = @effect.prepare_logical_item_locator(
    scope, "original-program", "original-unit", "save", correlation, 512, 4096, 256,
    16,
  ).unwrap()
  fn cid(digit : String) {
    "sha256:" + digit.repeat(64)
  }
  let basis = @effect.prepare_effect_ledger_basis(
    scope,
    locator,
    key,
    cid("3"),
    @publication.effect_preview_member_identity(preview, 0).unwrap(),
    cid("5"),
    cid("6"),
    cid("7"),
    "unavailable",
    cid("8"),
    cid("9"),
  ).unwrap()
  let ledger_limits = client_effect_ledger_wire_limits()
  let prepared = @effect.issue_prepared_effect_ledger_entry(
    basis,
    ledger_limits.max_wire_bytes,
    ledger_limits.max_nodes,
    ledger_limits.max_depth,
  ).unwrap()
  let authority = client_request_authority_scope_cid(run.request)
  let review = @publication.project_effect_review_projection(
    preview,
    completed_preview_wire,
    authority,
    ["effect_scope_approved"],
    client_local_effect_review_redaction_policy_cid(),
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).unwrap()
  let artifact = @checkpoint.seal_checkpoint(
    {
      ..fixture.checkpoint.checkpoint,
      review_projection_cid: @publication.run_evidence_value_identity(review),
    },
    limits,
  ).unwrap()
  let checkpoint = { ..checkpoint, artifact, effect_ledger: [prepared], }
  let refused_at = 1791514800000L
  let claim : @checkpoint.ResumeClaim = {
    claimant: "test-owner",
    generation: 2L,
  }
  let revoked_checkpoint = {
    ..checkpoint,
    state: @checkpoint.admit_run_state_wire(
      @checkpoint.issue_lifecycle_run_state(
        checkpoint.state.run_id,
        @publication.Resuming,
        "2026-10-09T03:00:00.000Z",
        checkpoint.declared_results,
        limits,
      ).unwrap(),
      limits,
    ).unwrap(),
    resume_intent_id: Some("effect-resume"),
    resume_intent: Some({
      state: @checkpoint.ResumeClaimed,
      claimant: claim.claimant,
      generation: claim.generation,
      lease_expires_ms: refused_at + 1L,
    }),
    settlement_only: true,
    effect_authorization: Some({
      authorities: [],
      decision_subject_cid: preview_cid,
      requested_claims: [EffectScopeApproved],
      configuration_cid: None,
    }),
  }
  let revoked_run = {
    ..run,
    dispatch_reserved: true,
    physical_start_claimed: true,
    checkpoint: Some(
      client_checkpoint_journal_companion_row_body(revoked_checkpoint).unwrap(),
    ),
  }
  let revoked_row = inventory_row(
    client_request_scope_cid(run.request),
    client_run_journal_row_body(revoked_run, checkpoint_companion=true).unwrap(),
    revision=7L,
  )
  let revoked : ClientEffectClosedOriginal = {
    request: run.request,
    current: Some((revoked_row, (revoked_run, None, None))),
    checkpoint: revoked_checkpoint,
    companion: true,
    approval: None,
  }
  let binding = { ..checkpoint.binding, authorization_context_cid: cid("a"), }
  fn close_revoked(selected : ClientEffectClosedOriginal, now) {
    selected.prepare_unsent_revalidation_refusal(
      @publication.publication_contract_identity(run.definition),
      "effect-resume",
      claim,
      binding,
      preview,
      now,
      (_, _, _) => Ok(()),
    )
  }
  guard close_revoked(revoked, refused_at) is Ok(Some((receipt, refusal))) else {
    fail(
      "the exact prepared original must issue a failed Set and terminal Write",
    )
  }
  let set : Json = @json.parse(
    @publication.publication_contract_json(receipt.set),
  )
  let row : Json = @json.parse(
    @publication.publication_contract_json(receipt.members[0]),
  )
  assert_true(set is { "status": String("failed"), .. })
  assert_true(
    row is { "rows": Array([{ "state": String("unattempted"), .. }]), .. },
  )
  assert_eq(refusal.guards.length(), 2)
  assert_eq(refusal.mutations.length(), 1)
  assert_true(close_revoked(revoked, refused_at + 1L) is Err(ResumeFenceStale))
  assert_true(
    close_revoked(
      { ..revoked, checkpoint: { ..revoked_checkpoint, effect_ledger: [], }, },
      refused_at,
    )
    is Err(_),
  )
  guard plan_prepared_effect_dispatch_batch(run.request, checkpoint, [
      { locator, key, basis, },
    ])
    is Ok(AppendEffectDispatchBatch(_, [dispatch], _)) else {
    fail("original dispatch must be reserved")
  }
  assert_true(
    close_revoked(
      {
        ..revoked,
        checkpoint: {
          ..revoked_checkpoint,
          effect_ledger: [prepared, dispatch],
        },
      },
      refused_at,
    )
    is Ok(None),
  )
  let checkpoint = { ..checkpoint, effect_ledger: [prepared, dispatch], }
  let run = {
    ..run,
    dispatch_reserved: true,
    physical_start_claimed: true,
    checkpoint: Some(
      client_checkpoint_journal_companion_row_body(checkpoint).unwrap(),
    ),
  }
  let run_key = client_request_scope_cid(run.request)
  let run_row = inventory_row(
    run_key,
    client_run_journal_row_body(run, checkpoint_companion=true).unwrap(),
    revision=7L,
  )
  let original : ClientEffectClosedOriginal = {
    request: run.request,
    current: Some((run_row, (run, None, None))),
    checkpoint,
    companion: true,
    approval: None,
  }
  let bytes = b"{}"
  let use_cid = cid("a")
  let response = @effect.prepare_effect_response_record_metadata(
    use_cid, 200, bytes, 1024L,
  ).unwrap()
  let response_wire = response.wire()
  let raw_key = client_effect_http_response_key(run_key, response)
  let base = @utf8.decode(
    client_effect_ledger_base_witness(run.request, run.definition, checkpoint).unwrap(),
  )
  let witness_suffix = "\nsha256:" +
    @sha.text_hex(
      "actql-effect-ledger-evidence/0.1\nresponse\n" +
      dispatch.cid +
      "\n" +
      @sha.hex(response_wire),
    ).unwrap()
  let records : Map[ClientJournalPhysicalKey, ClientJournalPhysicalRow] = Map([])
  records[{ namespace_name: "client_runs", key: run_key, }] = run_row
  records[{ namespace_name: "client_effect_custody", key: run_key, }] = inventory_row(
    run_key,
    @utf8.encode(base + witness_suffix),
    revision=2L,
  )
  let metadata_key = {
    namespace_name: "client_effect_response_meta",
    key: dispatch.cid,
  }
  records[metadata_key] = inventory_row(dispatch.cid, response_wire)
  records[{ namespace_name: "client_effect_response_bytes", key: raw_key, }] = inventory_row(
    raw_key, bytes,
  )
  let outcome_wire = "{\"result\":{\"nested\":" +
    "[".repeat(18) +
    "0" +
    "]".repeat(18) +
    "},\"state\":\"applied\"}"
  let receipt = @publication.issue_effect_row_outcome_receipt(
    preview,
    0,
    0,
    dispatch.cid,
    use_cid,
    bytes,
    200,
    outcome_wire,
    1024,
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).unwrap()
  let receipt_cid = @publication.publication_contract_identity(receipt)
  let receipt_wire = @publication.publication_contract_json(receipt)
  let outcome : ClientEffectDispatchOutcome = {
    dispatch,
    locator,
    key,
    member_index: 0,
    row_index: 0,
    outcome_wire,
  }
  let mut raw_reads = 0
  fn read(table, key, _) {
    if table == "client_effect_response_bytes" {
      raw_reads += 1
    }
    Ok(records.get({ namespace_name: table, key, }))
  }
  let claims : FixedArray[FixedArray[ClientEffectDispatchClaim]] = [
    [{ locator, key, basis, }],
  ]
  let selected : Result[_, ClientEffectDispatchWriteIssue[String]] = original.select_saved_response_reads(
    claims, read,
  )
  guard selected is Ok([selected_response]) else {
    fail("missing response selection")
  }
  assert_eq(
    selected_response.canonical_request_cid,
    dispatch.canonical_request_cid,
  )
  assert_eq(raw_reads, 0)
  let unauthorized : Result[_, ClientEffectDispatchWriteIssue[String]] = original.read_unsettled_dispatches(
    claims,
    read,
    authorized=[],
  )
  assert_true(unauthorized is Err(DispatchOriginalChanged))
  assert_eq(raw_reads, 0)
  let authorized : FixedArray[ClientEffectSavedResponseRead] = [
    selected_response,
  ]
  let saved : Result[_, ClientEffectDispatchWriteIssue[String]] = original.read_unsettled_dispatches(
    claims,
    read,
    authorized~,
  )
  guard saved is Ok([recovered]) else {
    fail("the original response must be recoverable")
  }
  assert_eq(raw_reads, 1)
  assert_eq(recovered.dispatch.cid, dispatch.cid)
  assert_eq(recovered.member_index, 0)
  assert_eq(recovered.row_index, 0)
  guard recovered.response is Some(response) else { fail("missing response") }
  assert_eq(response.body, bytes)
  assert_true(
    response.protocol is HttpOriginal(credential, 200) && credential == use_cid,
  )
  let original_metadata = records[metadata_key]
  let replaced = @effect.prepare_effect_response_record_metadata(
      use_cid, 201, bytes, 1024L,
    )
    .unwrap()
    .wire()
  records[metadata_key] = { ..original_metadata, body: replaced, }
  let replaced_after_authorization : Result[
    _,
    ClientEffectDispatchWriteIssue[String],
  ] = original.read_unsettled_dispatches(claims, read, authorized~)
  assert_true(replaced_after_authorization is Err(DispatchOriginalChanged))
  assert_eq(raw_reads, 1)
  records[metadata_key] = original_metadata
  let bytes_key = {
    namespace_name: "client_effect_response_bytes",
    key: raw_key,
  }
  let original_bytes = records[bytes_key]
  let replaced_bytes = b"[]"
  assert_eq(replaced_bytes.length(), original_bytes.body.length())
  // Keep key, revision and extent unchanged so only the original body
  // identity can refuse this otherwise valid response.
  records[bytes_key] = { ..original_bytes, body: replaced_bytes, }
  let bytes_replaced_after_authorization : Result[
    _,
    ClientEffectDispatchWriteIssue[String],
  ] = original.read_unsettled_dispatches(claims, read, authorized~)
  assert_true(
    bytes_replaced_after_authorization is Err(DispatchOriginalChanged),
  )
  assert_eq(raw_reads, 2)
  records[bytes_key] = original_bytes
  let custody_key = { namespace_name: "client_effect_custody", key: run_key, }
  let custody = records[custody_key]
  records[custody_key] = { ..custody, body: @utf8.encode(base), }
  let missing_witness : Result[_, ClientEffectDispatchWriteIssue[String]] = original.read_unsettled_dispatches(
    claims,
    read,
    authorized~,
  )
  assert_true(missing_witness is Err(DispatchOriginalChanged))
  records.remove(metadata_key)
  records.remove(bytes_key)
  records[custody_key] = { ..custody, revision: 1L, body: @utf8.encode(base), }
  let unanswered : Result[_, ClientEffectDispatchWriteIssue[String]] = original.read_unsettled_dispatches(
    claims,
    read,
    authorized=[],
  )
  guard unanswered is Ok([attempt]) else {
    fail(
      "the acknowledged dispatch must be recoverable after its reply is lost",
    )
  }
  assert_eq(attempt.dispatch.cid, dispatch.cid)
  assert_true(attempt.response is None)
  records[custody_key] = custody
  records[metadata_key] = original_metadata
  records[bytes_key] = original_bytes
  fn prepare(selected : ClientEffectClosedOriginal, use_id, body, outcome) {
    let result : Result[_, ClientEffectDispatchWriteIssue[String]] = selected.prepare_dispatch_batch_outcomes(
      preview,
      [outcome],
      use_id,
      200,
      body,
      read,
      (_, _, _) => Ok(()),
      before_receipt_encode=(_, _, _) => Ok(()),
    )
    result
  }
  assert_true(
    prepare(original, cid("b"), bytes, outcome) is Err(DispatchOriginalChanged),
  )
  assert_true(
    prepare(original, use_cid, b"[]", outcome) is Err(DispatchOriginalChanged),
  )
  assert_true(
    prepare(original, use_cid, bytes, { ..outcome, row_index: 1, })
    is Err(DispatchOriginalChanged),
  )
  records.remove(metadata_key)
  assert_true(
    prepare(original, use_cid, bytes, outcome) is Err(DispatchOriginalChanged),
  )
  records[metadata_key] = inventory_row(dispatch.cid, response_wire)
  raw_reads = 0
  guard prepare(original, use_cid, bytes, outcome)
    is Ok(([terminal], Some(plan))) else {
    fail("original result must stage one terminal write")
  }
  assert_eq(raw_reads, 1)
  assert_true(terminal.state is @effect.Applied)
  assert_eq(terminal.outcome_receipt_cid, Some(receipt_cid))
  assert_eq(plan.mutations.length(), 3)
  guard plan.exact_replacement is Some(replacement) else {
    fail("the same write must advance the original witness")
  }
  assert_eq(replacement.revision, 3L)
  assert_eq(replacement.original.row.key, run_key)
  let final_outcome = original
    .hold_final_catalog_outcome([terminal], Some(plan))
    .unwrap()
  let receipt_key : ClientJournalPhysicalKey = {
    namespace_name: "client_effect_row_receipt",
    key: receipt_cid,
  }
  assert_true(records.get(receipt_key) is None)
  let projected = original
    .read_catalog_dispatch_receipt_set(
      preview,
      claims,
      Some(final_outcome),
      read,
      (_, _, _) => Ok(()),
    )
    .unwrap()
  assert_eq(
    @publication.effect_set_apply_receipt_disposition(projected.outcomes),
    0,
  )
  let final_write = projected.terminal_plan(run_row, b"terminal Checkpoint")
  assert_eq(final_write.mutations.length(), 3)
  assert_eq(final_write.mutations[0].expected_revision, Some(run_row.revision))
  assert_eq(final_write.mutations[0].body, b"terminal Checkpoint")
  guard final_write.exact_replacement is Some(final_witness) else {
    fail("the terminal Run needs the original custody comparison")
  }
  assert_eq(final_witness.original.row.revision, custody.revision)
  assert_eq(final_witness.body, replacement.body)
  assert_true(records.get(receipt_key) is None)
  for mutation in plan.mutations {
    records[mutation.target] = inventory_row(
      mutation.target.key,
      mutation.body,
      revision=mutation.successor_revision(),
    )
  }
  records[{ namespace_name: "client_effect_custody", key: run_key, }] = inventory_row(
    run_key,
    replacement.body,
    revision=replacement.revision,
  )
  assert_eq(records.get(receipt_key).unwrap().body, @utf8.encode(receipt_wire))
  let advanced = records
    .get({ namespace_name: "client_runs", key: run_key, })
    .unwrap()
  let next = { ..checkpoint, effect_ledger: [prepared, dispatch, terminal], }
  let reopened = {
    ..original,
    current: Some((advanced, (run, None, None))),
    checkpoint: next,
  }
  assert_true(
    prepare(reopened, use_cid, bytes, outcome) is Ok(([same], None)) &&
    same.cid == terminal.cid,
  )
  let claims : FixedArray[FixedArray[ClientEffectDispatchClaim]] = [
    [{ locator, key, basis, }],
  ]
  let persisted = @checkpoint.confirm_checkpoint_persisted(
    artifact,
    artifact.wire,
  ).unwrap()
  let review_wire = @publication.run_evidence_value_json(review)
  let frame = @utf8.encode(
    artifact.checkpoint.checkpoint_id + "\n" + review_wire,
  )
  let charges = []
  fn reserve_review(bytes : Int32) -> Bool {
    charges.push(bytes)
    true
  }
  for limit in [-2147483648, frame.length() - 1] {
    assert_true(
      client_checkpoint_review_body(artifact, review, limit, reserve_review)
      is Err(InvalidMaterial),
    )
  }
  assert_eq(
    client_checkpoint_review_body(
      artifact,
      review,
      frame.length(),
      reserve_review,
    ),
    Ok(frame),
  )
  assert_eq(charges, [frame.length()])
  // Supply the answered original at the data boundary. This fixture concerns
  // the two saved proofs and the real receipt planner, not decision signing.
  let answered = ClosedEffect({
    ..reopened,
    checkpoint: { ..next, resolution_cid: Some(cid("b")), },
  })
  let projection = answered
    .project_saved_answer(persisted, preview, review_wire, limits)
    .unwrap()
  assert_eq(
    @publication.run_evidence_value_identity(projection.review),
    artifact.checkpoint.review_projection_cid,
  )
  assert_eq(
    @publication.effect_preview_semantic_identity(projection.preview),
    artifact.checkpoint.required_artifact_cid,
  )
  let other_review = @publication.project_effect_review_projection(
    preview,
    completed_preview_wire,
    authority,
    ["effect_scope_approved"],
    cid("9"),
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).unwrap()
  assert_true(
    answered.project_saved_answer(
      persisted,
      preview,
      @publication.run_evidence_value_json(other_review),
      limits,
    )
    is Err(InvalidMaterial),
  )
  assert_true(
    answered.project_saved_answer(
      persisted, preview, completed_preview_wire, limits,
    )
    is Err(InvalidMaterial),
  )
  let other_checkpoint = @checkpoint.confirm_checkpoint_persisted(
    fixture.checkpoint,
    fixture.checkpoint.wire,
  ).unwrap()
  assert_true(
    answered.project_saved_answer(
      other_checkpoint, preview, review_wire, limits,
    )
    is Err(InvalidMaterial),
  )
  let foreign_run = cid("e")
  let foreign_wire = completed_preview_wire.replace_all(
    old=@publication.publication_contract_identity(fixture.definition),
    new=foreign_run,
  )
  let foreign_preview = @publication.admit_effect_preview_identity(
    foreign_wire,
    foreign_run,
    @publication.effect_preview_authoring_context_cid(preview),
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).unwrap()
  assert_eq(
    @publication.effect_preview_semantic_identity(foreign_preview),
    preview_cid,
  )
  assert_true(
    answered.project_saved_answer(
      persisted, foreign_preview, review_wire, limits,
    )
    is Err(InvalidMaterial),
  )
  let foreign_authoring = @publication.seal_run_evidence_value(
    "review_projection",
    review_wire
    .replace_all(
      old="\"review_projection_cid\":\"" +
        artifact.checkpoint.review_projection_cid +
        "\",",
      new="",
    )
    .replace_all(
      old=@publication.effect_preview_authoring_context_cid(preview),
      new=cid("f"),
    ),
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).unwrap()
  let changed_artifact = @checkpoint.seal_checkpoint(
    {
      ..artifact.checkpoint,
      review_projection_cid: @publication.run_evidence_value_identity(
        foreign_authoring,
      ),
    },
    limits,
  ).unwrap()
  let changed = ClosedEffect({
    ..reopened,
    checkpoint: {
      ..next,
      artifact: changed_artifact,
      resolution_cid: Some(cid("b")),
    },
  })
  let changed_wire = @publication.run_evidence_value_json(foreign_authoring)
  let changed_persisted = @checkpoint.confirm_checkpoint_persisted(
    changed_artifact,
    changed_artifact.wire,
  ).unwrap()
  assert_true(
    changed.confirm_review_original(
      changed_artifact.checkpoint_cid,
      changed_wire,
      limits,
    )
    is Ok(_),
  )
  assert_true(
    changed.project_saved_answer(
      changed_persisted, preview, changed_wire, limits,
    )
    is Err(InvalidMaterial),
  )
  assert_true(
    ClosedEffect(reopened).project_saved_answer(
      persisted, preview, review_wire, limits,
    )
    is Err(InvalidMaterial),
  )
  raw_reads = 0
  guard projection.read_receipt_set(claims, read, (_, _, _) => Ok(()))
    is Ok(evidence) else {
    fail("the original terminal write must substantiate the Effect Set")
  }
  assert_eq(evidence.members.length(), 1)
  assert_eq(
    @publication.effect_set_apply_receipt_disposition(evidence.outcomes),
    0,
  )
  assert_eq(raw_reads, 1)
  let observed = @checkpoint.issue_waiting_exit_run_state(
      checkpoint.state.run_id,
      checkpoint.updated_at,
      checkpoint.declared_results,
      [preview_cid],
      limits,
    )
    .bind(wire => @checkpoint.admit_run_state_wire(wire, limits))
    .unwrap()
  let uncertain = { ..reopened, checkpoint: { ..next, state: observed, }, }
  let checkpoint_cid = next.artifact.checkpoint_cid
  assert_true(
    uncertain.matches_catalog_reconciliation(checkpoint_cid, advanced),
  )
  assert_false(
    uncertain.matches_catalog_reconciliation(checkpoint_cid, run_row),
  )
  assert_false(uncertain.matches_catalog_reconciliation(cid("b"), advanced))
  assert_false(
    uncertain.matches_catalog_reconciliation(checkpoint_cid, {
      ..advanced,
      body: b"other original",
    }),
  )
  assert_false(
    reopened.matches_catalog_reconciliation(checkpoint_cid, advanced),
  )
  records.remove(receipt_key)
  assert_true(
    prepare(reopened, use_cid, bytes, outcome) is Err(DispatchOriginalChanged),
  )
  assert_true(
    projection.read_receipt_set(claims, read, (_, _, _) => Ok(()))
    is Err(DispatchOriginalChanged),
  )
}

///|
test "original Checkpoint Preview admits the same Run and original authoring data" {
  let f = checkpoint_reconciliation_fixture()
  let preview = admit_client_effect_review_checkpoint_preview(
    f.checkpoint,
    f.allowed,
    f.definition,
    f.checkpoint.wire,
    f.preview_wire,
    checkpoint_reconciliation_limits(),
  ).unwrap()
  assert_eq(
    @publication.effect_preview_semantic_identity(preview),
    f.checkpoint.checkpoint.required_artifact_cid,
  )
  assert_eq(@publication.effect_preview_member_count(preview), 1)
}

///|
test "original Checkpoint Preview refuses changed stored bytes and another Run" {
  let f = checkpoint_reconciliation_fixture()
  let limits = checkpoint_reconciliation_limits()
  assert_true(
    admit_client_effect_review_checkpoint_preview(
      f.checkpoint,
      f.allowed,
      f.definition,
      f.checkpoint.wire + " ",
      f.preview_wire,
      limits,
    )
    is Err(Checkpoint(_)),
  )
  let other = issue_client_effect_run_definition(
    f.allowed,
    "scope",
    "other-run",
    "2026-10-09T00:00:00.000Z",
    "2026-10-10T00:00:00.000Z",
  ).unwrap()
  assert_true(
    admit_client_effect_review_checkpoint_preview(
      f.checkpoint,
      f.allowed,
      other,
      f.checkpoint.wire,
      f.preview_wire,
      limits,
    )
    is Err(Binding(ForeignSubject)),
  )
}

///|
test "original Checkpoint reconciliation projects exact admitted Unknown receipts" {
  let f = checkpoint_reconciliation_fixture()
  let wire = checkpoint_reconciliation_project(f).unwrap()
  assert_eq(
    wire, "{\"next_action\":{\"effects\":[\"save\"],\"kind\":\"reconcile\"},\"result_availability\":{\"published\":{\"observed_at\":\"2026-10-09T03:00:00.000Z\",\"reason\":\"not_published\",\"state\":\"unavailable\"}},\"result_available\":false,\"run_id\":\"original-run\",\"status\":\"needs_reconciliation\",\"updated_at\":\"2026-10-09T03:00:00.000Z\",\"version\":\"actql-run-state/0.1\"}",
  )
}

///|
test "original Checkpoint reconciliation refuses changed original and incomplete receipts" {
  let f = checkpoint_reconciliation_fixture()
  let limits = checkpoint_reconciliation_limits()
  assert_true(
    client_effect_review_checkpoint_reconciliation_state(
      f.checkpoint,
      f.allowed,
      f.definition,
      f.checkpoint.wire + " ",
      "invalid",
      "invalid",
      "invalid",
      [],
      "invalid",
      [],
      limits,
    )
    is Err(Checkpoint(@checkpoint.PersistedWireMismatch)),
  )
  let wrong = @checkpoint.seal_checkpoint(
    {
      ..f.checkpoint.checkpoint,
      required_artifact_cid: "sha256:" + "f".repeat(64),
    },
    limits,
  ).unwrap()
  assert_true(
    checkpoint_reconciliation_project({ ..f, checkpoint: wrong, })
    is Err(ForeignPreview),
  )
  assert_true(
    checkpoint_reconciliation_project({ ..f, invocation_wire: "{}", })
    is Err(Invocation(_)),
  )
  assert_true(
    checkpoint_reconciliation_project({ ..f, members: [], })
    is Err(RunState(@publication.EffectSetMismatch)),
  )
  assert_true(
    checkpoint_reconciliation_project({
      ..f,
      members: [f.members[0], f.members[0]],
    })
    is Err(RunState(@publication.EffectSetMismatch)),
  )
  assert_true(
    checkpoint_reconciliation_project(
      checkpoint_reconciliation_fixture(unknown=false),
    )
    is Err(RunState(@publication.ActionStatusMismatch)),
  )
}

///|
test "original Checkpoint reconciliation retains full Preview Invocation and finite writer checks" {
  let f = checkpoint_reconciliation_fixture()
  let limits = checkpoint_reconciliation_limits()
  let owner = f.allowed.compilation.owner
  let original_authoring = issue_prepared_client_authoring_context(
    client_effect_program_view(owner),
    100000,
    10000,
    100,
  ).unwrap()
  let foreign_authoring = @publication.seal_run_evidence_value(
    "authoring_context",
    "{\"version\":\"actql-authoring-context/0.1\",\"program_definition_cid\":\"" +
    prepared_client_effect_computation_definition_cid(owner) +
    "\",\"annotations\":[{\"target\":{\"kind\":\"program\",\"source_path\":\"$\",\"name\":\"client-effect\"},\"meta\":{\"note\":\"foreign\"}}]}",
    100000,
    10000,
    100,
  ).unwrap()
  let foreign_preview = f.preview_wire.replace_all(
    old=@publication.run_evidence_value_json(original_authoring),
    new=@publication.run_evidence_value_json(foreign_authoring),
  )
  assert_true(foreign_preview != f.preview_wire)
  assert_true(
    checkpoint_reconciliation_project({ ..f, preview_wire: foreign_preview, })
    is Err(Preview(@publication.AuthoringBindingMismatch)),
  )
  let (_, other_invocation) = issue_client_effect_source_free_invocation(
    f.allowed.compilation,
    "sha256:" + "5".repeat(64),
    100000,
    10000,
    100,
  ).unwrap()
  assert_true(
    checkpoint_reconciliation_project({
      ..f,
      invocation_wire: @publication.publication_contract_json(other_invocation),
    })
    is Err(RunBinding(@publication.PreviewRunForeignInvocation)),
  )
  let other_definition = issue_client_effect_run_definition(
    f.allowed,
    "scope",
    "other-run",
    "2026-10-09T00:00:00.000Z",
    "2026-10-10T00:00:00.000Z",
  ).unwrap()
  assert_true(
    checkpoint_reconciliation_project({ ..f, definition: other_definition, })
    is Err(Binding(ForeignSubject)),
  )
  let bytes = @utf8.encode(f.preview_wire).length()
  assert_true(
    client_effect_review_checkpoint_reconciliation_state(
      f.checkpoint,
      f.allowed,
      f.definition,
      f.checkpoint.wire,
      f.preview_wire,
      f.invocation_wire,
      f.set_wire,
      f.members,
      "2026-10-09T03:00:00.000Z",
      [],
      { ..limits, max_wire_bytes: bytes, },
    )
    is Ok(_),
  )
  assert_true(
    client_effect_review_checkpoint_reconciliation_state(
      f.checkpoint,
      f.allowed,
      f.definition,
      f.checkpoint.wire,
      f.preview_wire,
      f.invocation_wire,
      f.set_wire,
      f.members,
      "2026-10-09T03:00:00.000Z",
      [],
      { ..limits, max_wire_bytes: bytes - 1, },
    )
    is Err(Preview(_)),
  )
  assert_true(
    client_effect_review_checkpoint_reconciliation_state(
      f.checkpoint,
      f.allowed,
      f.definition,
      f.checkpoint.wire,
      f.preview_wire,
      f.invocation_wire,
      f.set_wire,
      f.members,
      "invalid-time",
      [],
      limits,
    )
    is Err(RunState(@publication.InvalidObservationTime("run"))),
  )
  assert_true(
    client_effect_review_checkpoint_reconciliation_state(
      f.checkpoint,
      f.allowed,
      f.definition,
      f.checkpoint.wire,
      f.preview_wire,
      f.invocation_wire,
      f.set_wire,
      f.members,
      "2026-10-09T03:00:00.000Z",
      ["same", "same"],
      limits,
    )
    is Err(RunState(@publication.DuplicateDeclaredResult("same"))),
  )
}
