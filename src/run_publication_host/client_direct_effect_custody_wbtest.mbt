///|
fn direct_effect_test_plan(
  request_cid~ : String = "sha256:" + "6".repeat(64),
) -> (
  ClientRunJournalEncoding,
  ClientDirectEffectLedgerPlan,
  ClientEffectDispatchClaim,
  @publication.EffectPreviewIdentity,
) {
  let fixture = checkpoint_reconciliation_fixture()
  let limits = checkpoint_reconciliation_limits()
  let semantic = admit_client_effect_review_checkpoint_preview(
    fixture.checkpoint,
    fixture.allowed,
    fixture.definition,
    fixture.checkpoint.wire,
    fixture.preview_wire,
    limits,
  ).unwrap()
  let run = {
    ..journal_encoding_original(),
    request: prepare_client_effect_request_identity(
      fixture.allowed.compilation.owner,
      "sha256:" + "a".repeat(64),
      "direct-effect-request",
      source_free_caller_input_intent_cid(),
    ).unwrap(),
    definition: fixture.definition,
    publication_binding: Some("original publication binding"),
    effect_material_originals: Some("retained original materials"),
    dispatch_reserved: true,
    physical_start_claimed: true,
    source_progress: Some("[]"),
  }
  let scope = client_request_logical_scope(run.request)
  let preview_cid = @publication.effect_preview_semantic_identity(semantic)
  let correlation = @publication.effect_preview_row_correlation_wire(
    semantic, 0, 0,
  ).unwrap()
  let key = @effect.prepare_effect_dispatch_key(
    scope, preview_cid, correlation, 4096, 256, 16,
  ).unwrap()
  let (_, preview) = @publication.complete_effect_preview_dispatch_keys_with_identity(
    fixture.preview_wire,
    [[key.cid]],
    @publication.publication_contract_identity(run.definition),
    @publication.effect_preview_authoring_context_cid(semantic),
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).unwrap()
  let locator = @effect.prepare_logical_item_locator(
    scope, "original-program", "original-unit", "save", correlation, 512, 4096, 256,
    16,
  ).unwrap()
  fn cid(digit : String) -> String {
    "sha256:" + digit.repeat(64)
  }
  let basis = @effect.prepare_effect_ledger_basis(
    scope,
    locator,
    key,
    cid("3"),
    @publication.effect_preview_member_identity(preview, 0).unwrap(),
    @publication.effect_preview_ordered_row_identity(preview, 0, 0).unwrap(),
    request_cid,
    cid("7"),
    "unavailable",
    cid("8"),
    cid("9"),
  ).unwrap()
  let original = inventory_row(
    client_request_scope_cid(run.request),
    client_run_journal_row_body(run).unwrap(),
    revision=7L,
  )
  let claim : ClientEffectDispatchClaim = { locator, key, basis, }
  let prepared = ClientDirectEffectLedgerPlan::prepare_original_start(
    run.request,
    run.definition,
    original,
    run.publication_binding.unwrap(),
    preview,
    cid("c"),
    [claim],
    _ => Ok(()),
    (_, _, _, _) => Ok(()),
  ).unwrap()
  (run, prepared, claim, preview)
}

///|
test "Direct Effect custody checks the complete prepared witness without opening a continuation" {
  let (run, prepared, claim, preview) = direct_effect_test_plan()
  for binding in [None, Some("foreign publication binding")] {
    let body = client_run_journal_row_body({
      ..run,
      publication_binding: binding,
    }).unwrap()
    assert_true(
      ClientDirectEffectLedgerPlan::prepare_original_start(
        run.request,
        run.definition,
        { ..prepared.run_row, body, },
        prepared.binding,
        preview,
        "sha256:" + "c".repeat(64),
        [claim],
        _ => Ok(()),
        (_, _, _, _) => Ok(()),
      )
      is Err(InvalidEffectDispatch),
    )
  }
  assert_true(prepared.matches_continuation("sha256:" + "c".repeat(64)))
  assert_false(prepared.matches_continuation("sha256:" + "d".repeat(64)))
  let definition_cid = @publication.publication_contract_identity(
    run.definition,
  )
  assert_true(prepared.matches_first_start(run.request, definition_cid, 7L))
  assert_false(prepared.matches_first_start(run.request, definition_cid, 8L))
  assert_false(
    prepared.matches_first_start(
      { ..run.request, intent_fingerprint_cid: "sha256:" + "9".repeat(64), },
      definition_cid,
      7L,
    ),
  )
  let rows = prepared.write.mutations
    .iter()
    .map(mutation => {
      (
        mutation.target.namespace_name,
        inventory_row(mutation.target.key, mutation.body),
      )
    })
    .collect()
  let read = (table, key, _) => inventory_read(rows, table, key)
  let fund = (_, _, _) => Ok(())
  let entries = confirm_client_direct_effect_ledger_custody(
    run,
    prepared.witness,
    read,
    fund,
  ).unwrap()
  assert_eq(entries.length(), 1)
  assert_true(entries[0].state is @effect.Prepared)
  assert_true(
    confirm_client_direct_effect_ledger_custody(
      run,
      prepared.witness,
      (table, key, limit) => {
        if table == CLIENT_EFFECT_LEDGER_ENTRY_NAMESPACE {
          Ok(None)
        } else {
          read(table, key, limit)
        }
      },
      fund,
    )
    is Err(DispatchOriginalChanged),
  )
  assert_true(
    confirm_client_direct_effect_ledger_custody(
      run,
      { ..prepared.witness, revision: 1L, },
      read,
      fund,
    )
    is Err(DispatchOriginalChanged),
  )
  assert_true(
    confirm_client_direct_effect_ledger_custody(
      { ..run, physical_start_claimed: false, },
      prepared.witness,
      read,
      fund,
    )
    is Err(DispatchOriginalChanged),
  )
}

///|
async test "Direct Effect refusal and lost dispatch ACK both prevent a send" {
  let (_, prepared, claim, _) = direct_effect_test_plan()
  let sends = Ref(0)
  let observations = Ref(0)
  let journal : ClientDirectEffectHttpJournal[String] = {
    commit_dispatch: (_, _) => Err("not current"),
    with_response_read: _ => {
      abort("A refused dispatch cannot return a response")
    },
    commit_observation: (_, _) => {
      observations.val += 1
      Ok(())
    },
    fund_dispatch: (_, _, _) => Ok(()),
    fund_observation: (_, _, _) => Ok(()),
  }
  let send : ClientEffectHttpSend[String] = _ => {
    sends.val += 1
    Err(@effect.PossiblySent("lost reply"))
  }
  assert_true(
    prepared.drive_http_row(claim, journal, send, 4096)
    is Err(DirectHttpJournal("not current")),
  )
  let lost = { ..journal, commit_dispatch: (_, _) => Err("commit ACK lost"), }
  assert_true(
    prepared.drive_http_row(claim, lost, send, 4096)
    is Err(DirectHttpJournal("commit ACK lost")),
  )
  assert_eq(sends.val, 0)
  assert_eq(observations.val, 0)
}

///|
fn direct_effect_test_commit(
  rows : Map[(String, String), ClientJournalPhysicalRow],
  plan : ClientJournalPhysicalWritePlan,
) -> Result[Unit, String] {
  let matches = (expected : ClientJournalPhysicalExactRow) => {
    rows.get((expected.namespace_name, expected.row.key)) is Some(row) &&
    row.revision == expected.row.revision &&
    row.body == expected.row.body
  }
  if !plan.guards.iter().all(matches) ||
    (
      plan.exact_replacement is Some(replacement) &&
      !matches(replacement.original)
    ) {
    return Err("changed original")
  }
  for change in plan.mutations {
    let key = (change.target.namespace_name, change.target.key)
    if rows.get(key).map(row => row.revision) != change.expected_revision {
      return Err("changed row")
    }
    rows[key] = inventory_row(
      key.1,
      change.body,
      revision=change.successor_revision(),
    )
  }
  if plan.exact_replacement is Some(replacement) {
    let original = replacement.original
    let key = (original.namespace_name, original.row.key)
    rows[key] = inventory_row(
      key.1,
      replacement.body,
      revision=replacement.revision,
    )
  }
  Ok(())
}

///|
async test "Direct Effect records a possibly sent request and refuses another send for the same row" {
  let (_, prepared, claim, preview) = direct_effect_test_plan()
  let rows : Map[(String, String), ClientJournalPhysicalRow] = Map([])
  rows[("client_runs", prepared.run_row.key)] = prepared.run_row
  direct_effect_test_commit(rows, prepared.write).unwrap()
  let read : ClientDirectEffectHttpRead[String] = (table, key, _) => {
    Ok(rows.get((table, key)))
  }
  let fund = (_, _, _) => Ok(())
  let unattempted = prepared
    .read_receipts(preview, [[claim]], read, fund)
    .unwrap()
  assert_true(
    prepared.unpublished_guards(unattempted, ObservedOutcomes)
    is Err(InvalidOriginal),
  )
  assert_true(
    prepared.unpublished_guards(unattempted, RefusedPreflight) is Ok(_),
  )
  let sends = Ref(0)
  let dispatches = Ref(0)
  let observations = Ref(0)
  let journal : ClientDirectEffectHttpJournal[String] = {
    commit_dispatch: (write, _) => {
      dispatches.val += 1
      direct_effect_test_commit(rows, write)
    },
    with_response_read: _ => abort("A lost response supplies no body"),
    commit_observation: (_, next) => {
      observations.val += 1
      direct_effect_test_commit(rows, next.write)
    },
    fund_dispatch: (_, _, _) => Ok(()),
    fund_observation: (_, _, _) => Ok(()),
  }
  let send : ClientEffectHttpSend[String] = _ => {
    sends.val += 1
    Err(@effect.PossiblySent("lost reply"))
  }
  let dispatched = prepared.drive_http_row(claim, journal, send, 4096)
  guard dispatched
    is Ok(
      @effect.Acquired(
        (observed, DirectHttpUnknown(@http.BodyTransport("lost reply"))),
      ),
    ) else {
    fail("The original dispatch and its uncertainty must remain observable")
  }
  assert_true(observed.entries.last() is Some({ state: @effect.Unknown, .. }))
  let receipts = observed.read_receipts(preview, [[claim]], read, fund).unwrap()
  assert_true(
    @publication.effect_set_apply_receipt_publication_disposition(
      receipts.outcomes,
    )
    is NeedsReconciliation,
  )
  let exact = observed.unpublished_guards(receipts, ObservedOutcomes).unwrap()
  assert_true(
    observed.unpublished_guards(receipts, RefusedPreflight)
    is Err(InvalidOriginal),
  )
  assert_eq(exact.guards.length(), 2)
  assert_true(direct_effect_test_commit(rows, exact) is Ok(_))
  assert_true(
    prepared.unpublished_guards(receipts, ObservedOutcomes)
    is Err(InvalidOriginal),
  )
  assert_true(
    observed.drive_http_row(claim, journal, send, 4096)
    is Err(DirectHttpDispatch(EffectDispatchNeedsReconciliation)),
  )
  assert_eq(dispatches.val, 1)
  assert_eq(sends.val, 1)
  assert_eq(observations.val, 1)
}

///|
fn direct_effect_two_member_test_plan() -> (
  ClientDirectEffectLedgerPlan,
  Array[ClientEffectDispatchClaim],
  @publication.EffectPreviewIdentity,
) raise {
  let (run, original, _, original_preview) = direct_effect_test_plan()
  let fixture = checkpoint_reconciliation_fixture()
  guard @json.parse(fixture.preview_wire) is Object(document) &&
    document.get("effects") is Some(Array([Object(first_member)])) &&
    first_member.get("changes") is Some(Array([Object(change)])) &&
    first_member.get("write_footprint") is Some(Object(footprint)) else {
    fail("missing original Effect Preview fixture")
  }
  fn cid(digit : String) -> String {
    "sha256:" + digit.repeat(64)
  }
  let other = first_member.copy()
  let other_change = change.copy()
  let other_footprint = footprint.copy()
  other["effect_id"] = Json::string("second")
  other["effect_identity_cid"] = Json::string(cid("f"))
  other_change["target_row_identity"] = Json::string("row-2")
  other["changes"] = Json([Json::object(other_change)])
  other_footprint["provider_object_identity_cids"] = Json([
    Json::string(cid("2")),
  ])
  other["write_footprint"] = Json::object(other_footprint)
  document["effects"] = Json([Json::object(first_member), Json::object(other)])
  let limits = checkpoint_reconciliation_limits()
  let definition_cid = @publication.publication_contract_identity(
    run.definition,
  )
  let authoring_cid = @publication.effect_preview_authoring_context_cid(
    original_preview,
  )
  let (wire, semantic) = @publication.author_effect_preview_semantic_wire(
    Json::object(document).stringify(),
    definition_cid,
    authoring_cid,
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).unwrap()
  let scope = client_request_logical_scope(run.request)
  let preview_cid = @publication.effect_preview_semantic_identity(semantic)
  let claims = []
  let keys = []
  for index in 0..<2 {
    let correlation = @publication.effect_preview_row_correlation_wire(
      semantic, index, 0,
    ).unwrap()
    let key = @effect.prepare_effect_dispatch_key(
      scope, preview_cid, correlation, 4096, 256, 16,
    ).unwrap()
    let effect_id = @publication.effect_preview_member_effect_id(
      semantic, index,
    ).unwrap()
    let locator = @effect.prepare_logical_item_locator(
      scope, "original-program", "original-unit", effect_id, correlation, 512, 4096,
      256, 16,
    ).unwrap()
    let basis = @effect.prepare_effect_ledger_basis(
      scope,
      locator,
      key,
      cid("3"),
      @publication.effect_preview_member_identity(semantic, index).unwrap(),
      @publication.effect_preview_ordered_row_identity(semantic, index, 0).unwrap(),
      cid("6"),
      cid("7"),
      "unavailable",
      cid("8"),
      cid("9"),
    ).unwrap()
    keys.push([key.cid])
    claims.push(ClientEffectDispatchClaim::{ locator, key, basis, })
  }
  let (_, preview) = @publication.complete_effect_preview_dispatch_keys_with_identity(
    wire,
    keys,
    definition_cid,
    authoring_cid,
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).unwrap()
  let prepared = prepare_direct_effect_ledger_for_run(
    original.run_row,
    run,
    original.binding,
    preview,
    cid("c"),
    FixedArray::from_array(claims),
    (_, _, _, _) => Ok(()),
  ).unwrap()
  (prepared, claims, preview)
}

///|
async test "Direct HTTP advances an independent member after durable uncertainty or proven no send" {
  let (prepared, claims, preview) = direct_effect_two_member_test_plan()
  for proven_unsent in [true, false] {
    let rows : Map[(String, String), ClientJournalPhysicalRow] = Map([])
    rows[("client_runs", prepared.run_row.key)] = prepared.run_row
    direct_effect_test_commit(rows, prepared.write).unwrap()
    let fund = (_, _, _) => Ok(())
    let sends : Array[String] = []
    let mut started = None
    let journal : ClientDirectEffectHttpJournal[String] = {
      commit_dispatch: (write, _) => direct_effect_test_commit(rows, write),
      with_response_read: _ => abort("No response bytes are available"),
      commit_observation: (_, next) => {
        direct_effect_test_commit(rows, next.write)
      },
      fund_dispatch: fund,
      fund_observation: fund,
    }
    let send : ClientEffectHttpSend[String] = dispatch => {
      if proven_unsent &&
        dispatch.logical_item_locator_cid == claims[0].locator.cid {
        started = Some(dispatch)
        return Err(@effect.DefinitelyNotSent("proven unsent"))
      }
      sends.push(dispatch.logical_item_locator_cid)
      Err(@effect.PossiblySent("lost reply"))
    }
    guard prepared.prepare_dispatch([claims[0]], fund)
      is Ok(AppendEffectDispatchBatch(active, _, _)) else {
      fail("expected fresh original dispatch")
    }
    assert_true(
      active.prepare_dispatch([claims[1]], fund)
      is Err(EffectDispatchNeedsReconciliation),
    )
    let next = match prepared.drive_http_row(claims[0], journal, send, 4096) {
      Ok(@effect.Acquired((next, DirectHttpUnknown(_)))) if !proven_unsent =>
        next
      Ok(@effect.Acquired((next, DirectHttpUnsent("proven unsent")))) if started
        is Some(dispatch) => {
        assert_eq(sends, [])
        assert_true(
          next.prepare_dispatch([claims[1]], fund)
          is Err(EffectDispatchNeedsReconciliation),
        )
        let stage : Result[
          ClientDirectEffectLedgerPlan?,
          ClientEffectDispatchWriteIssue[String],
        ] = next.prepare_unknown([dispatch], fund)
        let returned = stage.unwrap().unwrap()
        direct_effect_test_commit(rows, returned.write).unwrap()
        returned
      }
      _ =>
        fail("expected the acknowledged dispatch and its original observation")
    }
    assert_true(
      next.drive_http_row(claims[0], journal, send, 4096)
      is Err(DirectHttpDispatch(EffectDispatchNeedsReconciliation)),
    )
    guard next.drive_http_row(claims[1], journal, send, 4096)
      is Ok(@effect.Acquired((finished, DirectHttpUnknown(_)))) else {
      fail("the independent member must get its own first dispatch")
    }
    assert_eq(
      sends,
      if proven_unsent {
        [claims[1].locator.cid]
      } else {
        [claims[0].locator.cid, claims[1].locator.cid]
      },
    )
    assert_true(next.entries.last() is Some({ state: @effect.Unknown, .. }))
    let observed : Result[
      ClientDirectEffectReceipts,
      ClientEffectDispatchWriteIssue[String],
    ] = finished.read_receipts(
      preview,
      [[claims[0]], [claims[1]]],
      (table, key, _) => Ok(rows.get((table, key))),
      fund,
    )
    let receipts = observed.unwrap()
    assert_true(
      @publication.effect_set_apply_receipt_publication_disposition(
        receipts.outcomes,
      )
      is NeedsReconciliation,
    )
  }
}

///|
async test "Direct Effect settles the saved HTTP reply without another dispatch" {
  let (_, prepared, claim, preview) = direct_effect_test_plan()
  let rows : Map[(String, String), ClientJournalPhysicalRow] = Map([])
  rows[("client_runs", prepared.run_row.key)] = prepared.run_row
  let raw_reads = Ref(0)
  let read = (table, key, _) => {
    if table == "client_effect_response_bytes" {
      raw_reads.val += 1
    }
    Ok(rows.get((table, key)))
  }
  let commit = plan => direct_effect_test_commit(rows, plan)
  commit(prepared.write).unwrap()
  let fund = (_, _, _) => Ok(())
  let journal : ClientDirectEffectHttpJournal[String] = {
    commit_dispatch: (plan, _) => commit(plan),
    with_response_read: observe => observe(read),
    commit_observation: (_, next) => commit(next.write),
    fund_dispatch: fund,
    fund_observation: fund,
  }
  let sends = Ref(0)
  let use_cid = "sha256:" + "e".repeat(64)
  let body = b"{\"id\":\"original\"}"
  let send : ClientEffectHttpSend[String] = _ => {
    sends.val += 1
    Ok({
      use_cid,
      response: { accepted: true, status: 200, headers: [], body, },
    })
  }
  guard prepared.drive_http_row(claim, journal, send, 4096)
    is Ok(@effect.Acquired((received, DirectHttpSaved(dispatch)))) else {
    fail("the original HTTP response must be retained")
  }
  let outcome : ClientEffectDispatchOutcome = {
    dispatch,
    locator: claim.locator,
    key: claim.key,
    member_index: 0,
    row_index: 0,
    outcome_wire: "{\"result\":{\"id\":\"original\"},\"state\":\"applied\"}",
  }
  assert_true(
    received.prepare_outcomes(
      preview,
      [outcome],
      use_cid,
      200,
      b"changed",
      read,
      fund,
      before_receipt_encode=fund,
    )
    is Err(DispatchOriginalChanged),
  )
  guard received.prepare_outcomes(
      preview,
      [outcome],
      use_cid,
      200,
      body,
      read,
      fund,
      before_receipt_encode=fund,
    )
    is Ok(([{ state: @effect.Applied, .. }], Some(settled))) else {
    fail("the matching response must produce the original terminal receipt")
  }
  commit(settled.write).unwrap()
  raw_reads.val = 0
  let receipts = settled.read_receipts(preview, [[claim]], read, fund).unwrap()
  assert_eq(receipts.members.length(), 1)
  assert_eq(raw_reads.val, 1)
  assert_eq(
    @publication.effect_set_apply_receipt_disposition(receipts.outcomes),
    0,
  )
  assert_true(
    settled.unpublished_guards(receipts, ObservedOutcomes)
    is Err(InvalidOriginal),
  )
  assert_true(
    settled.drive_http_row(claim, journal, send, 4096)
    is Ok(@effect.Retained(_)),
  )
  let receipt_cid = settled.entries.last().unwrap().outcome_receipt_cid.unwrap()
  let receipt_key = ("client_effect_row_receipt", receipt_cid)
  assert_true(rows.contains(receipt_key))
  rows.remove(receipt_key)
  assert_true(
    settled.read_receipts(preview, [[claim]], read, fund)
    is Err(DispatchOriginalChanged),
  )
  assert_eq(sends.val, 1)
}

///|
test "Saved Effect owner page keeps a cursor at the ledger head" {
  let (run, prepared, _, _) = direct_effect_test_plan()
  let run_ref : Json = {
    "namespaceId": @publication.publication_contract_run_definition_scope(
      run.definition,
    ).unwrap(),
    "authorityScopeCid": "sha256:" + "a".repeat(64),
    "runDefinitionCid": @publication.publication_contract_identity(
      run.definition,
    ),
  }
  let signed = Ref(None)
  let key : ClientSavedOwnerCursorKey = {
    sign: claim => {
      signed.val = Some(claim)
      Some("signature")
    },
    verify: (claim, signature) => {
      signed.val == Some(claim) && signature == "signature"
    },
  }
  let request : Map[String, Json] = {
    "ref": run_ref,
    "maxEntries": 1,
    "maxWireBytes": 65536,
  }
  let read_history = () => {
    let wire = client_saved_owner_observations(
      Json::object(request),
      { "status": "running" },
      7L,
      prepared.entries[:],
      1.0,
      Some(key),
    ).unwrap()
    guard owner_observation_field(@json.parse(wire), "owners")
      is Array([_, effect]) else {
      fail("saved Effect owner absent")
    }
    owner_observation_field(effect, "history")
  }
  let first = read_history()
  guard owner_observation_field(first, "cursor") is Object(cursor) &&
    cursor.get("value") is Some(String(token)) else {
    fail("missing cursor at the ledger head")
  }
  assert_true(owner_observation_field(first, "entries") is Array([_]))
  request["cursors"] = Json::array([Json::object(cursor)])
  assert_true(owner_observation_field(read_history(), "entries") is Array([]))
  cursor["value"] = Json::string(token + "changed")
  assert_eq(read_history(), { "kind": "cursor_mismatch" })
}

///|
test "Direct file Allow binds the original Account and the same returned replacement through cold custody" {
  let (run, prepared, claim, preview) = direct_effect_test_plan()
  let allowed = checkpoint_reconciliation_fixture().allowed
  fn cid(digit : String) -> String {
    "sha256:" + digit.repeat(64)
  }
  let account = cid("b")
  assert_true(
    prepared.bind_original_file_account(allowed, cid("d"))
    is Err(InvalidEffectDispatch),
  )
  let prepared = prepared.bind_original_file_account(allowed, account).unwrap()
  let rows : Map[(String, String), ClientJournalPhysicalRow] = Map([])
  rows[("client_runs", prepared.run_row.key)] = prepared.run_row
  let read : (String, String, Int64) -> Result[
    ClientJournalPhysicalRow?,
    String,
  ] = (table, key, _) => Ok(rows.get((table, key)))
  let commit = plan => direct_effect_test_commit(rows, plan)
  let fund = (_, _, _) => Ok(())
  commit(prepared.write).unwrap()
  assert_true(
    prepared.prepare_dispatch([claim], (_, _, _) => Err(CapacityExceeded))
    is Err(EffectDispatchCapacity),
  )
  guard prepared.prepare_dispatch([claim], fund)
    is Ok(AppendEffectDispatchBatch(active, [dispatch], _)) else {
    fail("a single fresh dispatch is required")
  }
  assert_true(
    prepared.prepare_dispatch([claim], fund) is Err(InvalidEffectDispatch),
  )
  assert_true(
    active.prepare_dispatch([claim], fund)
    is Err(EffectDispatchNeedsReconciliation),
  )
  commit(active.write).unwrap()
  let replacement = b"[{\"id\":\"row-1\",\"Name\":\"After\"}]"
  let evidence = @publication.admit_effect_file_replacement_evidence(
    replacement,
    "1",
    "2",
    replacement.length().to_int64(),
    1024,
  ).unwrap()
  fn response(
    authority : @publication.EffectFileAuthority,
    dispatch_cid : String,
  ) -> @publication.EffectFileOperationReceipt {
    let operation = @publication.prepare_effect_file_operation(
      preview,
      0,
      0,
      cid("a"),
      cid("7"),
      claim.basis.canonical_request_cid,
      dispatch_cid,
      cid("a"),
      authority,
      cid("a"),
    ).unwrap()
    @publication.prepare_effect_file_operation_receipt(
      operation, evidence, "{\"result\":{\"id\":\"row-1\"},\"state\":\"applied\"}",
      65536, 4096, 64,
    ).unwrap()
  }
  let saved = response(FileAccountAllow(account), dispatch.cid)
  let outcome = response => {
    active.prepare_file_outcome(preview, 0, 0, claim, dispatch, response, fund)
  }
  for
    foreign in [
      response(FileAccountAllow(cid("d")), dispatch.cid),
      response(FileResolution(account), dispatch.cid),
      response(FileAccountAllow(account), cid("c")),
    ] {
    assert_true(outcome(foreign) is Err(InvalidEffectDispatch))
  }
  assert_true(
    active.file_original
    .unwrap()
    .matches_direct_file_response(run, dispatch, saved),
  )
  guard outcome(saved) is Ok(settled) else {
    fail("the exact replacement must settle")
  }
  assert_true(outcome(saved) is Err(InvalidEffectDispatch))
  assert_true(
    active.read_receipts(preview, [[claim]], read, fund)
    is Err(DispatchOriginalChanged),
  )
  assert_true(commit(settled.write) is Ok(_))
  assert_eq(
    rows[("client_effect_response_bytes", dispatch.cid)].body,
    replacement,
  )
  assert_true(commit(settled.write) is Err("changed original"))
  guard settled.read_receipts(preview, [[claim]], read, fund) is Ok(receipts) else {
    fail("the new witness must admit its row receipt")
  }
  assert_true(
    @publication.effect_set_apply_receipt_publication_disposition(
      receipts.outcomes,
    )
    is Publishable,
  )
  let observation = capture_client_effect_run_observation_originals(
    allowed.compilation.owner,
    allowed,
    run.definition,
  ).unwrap()
  let cold = original => {
    confirm_client_direct_effect_ledger_custody(
      run,
      settled.witness,
      read,
      fund,
      observation=original,
    )
  }
  assert_true(cold(None) is Err(DispatchOriginalChanged))
  guard cold(Some(observation)) is Ok(entries) else {
    fail("the original receipt must survive readmission")
  }
  assert_eq(entries.length(), 3)
  assert_true(entries[2].state is @effect.Applied)
  assert_true(
    settled.prepare_dispatch([claim], fund) is Ok(RetainEffectDispatchBatch(_)),
  )
  let key = ("client_effect_response_bytes", dispatch.cid)
  rows[key] = inventory_row(dispatch.cid, b"changed")
  assert_true(cold(Some(observation)) is Err(DispatchOriginalChanged))
  rows[key] = inventory_row(dispatch.cid, replacement)
  let other = response(FileAccountAllow(cid("d")), dispatch.cid)
  let metadata = @utf8.encode(
    @publication.effect_file_operation_receipt_wire(other),
  )
  rows[("client_effect_response_meta", dispatch.cid)] = inventory_row(
    dispatch.cid,
    metadata,
  )
  assert_true(cold(Some(observation)) is Err(DispatchOriginalChanged))
}

///|
test "Direct file dispatch loses the original generation on a changed head or Run" {
  for change in ["head", "run", "custody"] {
    let (_, original, claim, _) = direct_effect_test_plan()
    let prepared = original
      .bind_original_file_account(
        checkpoint_reconciliation_fixture().allowed,
        "sha256:" + "b".repeat(64),
      )
      .unwrap()
    let rows : Map[(String, String), ClientJournalPhysicalRow] = Map([])
    let scope = prepared.run_row.key
    rows[("client_runs", scope)] = prepared.run_row
    direct_effect_test_commit(rows, prepared.write).unwrap()
    let fund = (_, _, _) => Ok(())
    guard prepared.prepare_dispatch([claim], fund)
      is Ok(AppendEffectDispatchBatch(active, [dispatch], _)) else {
      fail("missing first File dispatch")
    }
    let first = client_effect_ledger_entry_key(
      scope,
      prepared.anchor_cid,
      prepared.anchor_cid,
    )
    let key = match change {
      "head" => (CLIENT_EFFECT_LEDGER_ENTRY_NAMESPACE, first)
      "run" => ("client_runs", scope)
      _ => ("client_effect_custody", scope)
    }
    let prior = rows[key]
    rows[key] = if change == "head" {
      { ..prior, body: b"changed", }
    } else {
      { ..prior, revision: prior.revision + 1L, }
    }
    assert_true(
      direct_effect_test_commit(rows, active.write) is Err("changed original"),
    )
    let slot = client_effect_ledger_entry_key(
      scope,
      prepared.anchor_cid,
      dispatch.prior_entry_cid.unwrap(),
    )
    assert_false(rows.contains((CLIENT_EFFECT_LEDGER_ENTRY_NAMESPACE, slot)))
    assert_true(
      prepared.prepare_dispatch([claim], fund) is Err(InvalidEffectDispatch),
    )
  }
}

///|
test "Direct file Unknown consumes the dispatch and never allows another send" {
  let (_, original, claim, _) = direct_effect_test_plan()
  let prepared = original
    .bind_original_file_account(
      checkpoint_reconciliation_fixture().allowed,
      "sha256:" + "b".repeat(64),
    )
    .unwrap()
  let rows : Map[(String, String), ClientJournalPhysicalRow] = Map([])
  rows[("client_runs", prepared.run_row.key)] = prepared.run_row
  let fund = (_, _, _) => Ok(())
  direct_effect_test_commit(rows, prepared.write).unwrap()
  guard prepared.prepare_dispatch([claim], fund)
    is Ok(AppendEffectDispatchBatch(active, [dispatch], _)) else {
    fail("missing first File dispatch")
  }
  direct_effect_test_commit(rows, active.write).unwrap()
  let attempted : Result[
    ClientDirectEffectLedgerPlan?,
    ClientEffectDispatchWriteIssue[Unit],
  ] = active.prepare_unknown([dispatch], fund)
  guard attempted is Ok(Some(unknown)) else { fail("missing uncertainty") }
  direct_effect_test_commit(rows, unknown.write).unwrap()
  assert_true(
    unknown.prepare_dispatch([claim], fund)
    is Err(EffectDispatchNeedsReconciliation),
  )
  let repeated : Result[
    ClientDirectEffectLedgerPlan?,
    ClientEffectDispatchWriteIssue[Unit],
  ] = unknown.prepare_unknown([dispatch], fund)
  assert_true(repeated is Ok(None))
  let stale : Result[
    ClientDirectEffectLedgerPlan?,
    ClientEffectDispatchWriteIssue[Unit],
  ] = active.prepare_unknown([dispatch], fund)
  assert_true(stale is Err(DispatchOriginalChanged))
}

///|
test "Direct File requires a durable unknown before an independent member may dispatch" {
  for confirmed in [false, true] {
    let (original, claims, preview) = direct_effect_two_member_test_plan()
    let prepared = original
      .bind_original_file_account(
        checkpoint_reconciliation_fixture().allowed,
        "sha256:" + "b".repeat(64),
      )
      .unwrap()
    let rows : Map[(String, String), ClientJournalPhysicalRow] = Map([])
    rows[("client_runs", prepared.run_row.key)] = prepared.run_row
    let fund = (_, _, _) => Ok(())
    direct_effect_test_commit(rows, prepared.write).unwrap()
    guard prepared.prepare_dispatch([claims[0]], fund)
      is Ok(AppendEffectDispatchBatch(active, [first], _)) else {
      fail("missing original File dispatch")
    }
    direct_effect_test_commit(rows, active.write).unwrap()
    assert_true(
      active.prepare_dispatch([claims[1]], fund)
      is Err(EffectDispatchNeedsReconciliation),
    )
    let unknown : Result[
      ClientDirectEffectLedgerPlan?,
      ClientEffectDispatchWriteIssue[Unit],
    ] = active.prepare_unknown([first], fund)
    let unknown = unknown.unwrap().unwrap()
    if confirmed {
      direct_effect_test_commit(rows, unknown.write).unwrap()
      let read : (String, String, Int64) -> Result[
        ClientJournalPhysicalRow?,
        String,
      ] = (table, key, _) => Ok(rows.get((table, key)))
      let receipts = unknown
        .read_receipts(preview, [[claims[0]], [claims[1]]], read, fund)
        .unwrap()
      let skipped_row = @publication.effect_preview_ordered_row_identity(
        preview, 1, 0,
      ).unwrap()
      assert_eq(
        @publication.effect_apply_receipt_ordered_row(
          receipts.members[1],
          0,
          skipped_row,
        ),
        Some(("unattempted", None, None, None, None)),
      )
      assert_true(
        @publication.effect_set_apply_receipt_publication_disposition(
          receipts.outcomes,
        )
        is NeedsReconciliation,
      )
      assert_eq(
        @publication.effect_set_apply_reconciliation_effects(receipts.outcomes).unwrap(),
        [@publication.effect_preview_member_effect_id(preview, 0).unwrap()],
      )
    }
    assert_true(
      unknown.prepare_dispatch([claims[0]], fund)
      is Err(EffectDispatchNeedsReconciliation),
    )
    guard unknown.prepare_dispatch([claims[1]], fund)
      is Ok(AppendEffectDispatchBatch(next, [sibling], _)) else {
      fail("missing the independent File dispatch plan")
    }
    assert_eq(sibling.logical_item_locator_cid, claims[1].locator.cid)
    assert_true(
      sibling.logical_item_locator_cid != first.logical_item_locator_cid,
    )
    let committed = match direct_effect_test_commit(rows, next.write) {
      Ok(_) => true
      Err(_) => false
    }
    assert_eq(committed, confirmed)
  }
}
