///|
#cfg(target="native")
fn registered_journal_cold_claim(
  journal : NativeClientRunJournal,
  request : @host.ClientRequestIdentity,
) -> NativeClientEffectResumeClaim raise {
  guard resume_test_claim(
      journal,
      request,
      "host-reopened",
      1101L,
      100L,
      resume_test_binding(),
      () => true,
      resolution_mode="RECEIPT_APPROVE",
      operations=standalone_journal_access(journal.database),
    )
    is Ok(Claimed(claim)) else {
    fail("the expired original claim must admit a fresh generation")
  }
  assert_eq(claim.claim.generation, 2L)
  claim
}

///|
#cfg(target="native")
test "partial target refusal preserves the applied receipt and only prepares the unsent row" {
  let name = "registered-journal-partial-target-refusal"
  let (database, journal, dispatch, preview, locator, key, basis) = receipt_test_dispatch(
    name,
  )
  journal
  .record_effect_row_response(
    dispatch,
    { ..response_test_value(), status_code: 201, },
    4096,
  )
  .unwrap()
  let (receipt, applied) = receipt_test_settle(
    journal, dispatch, preview, locator, key, basis,
  ).unwrap()
  assert_true(applied.state is @effect.Applied)
  let receipt_cid = @publication.publication_contract_identity(receipt)
  let original_receipt = database
    .read("client_effect_row_receipt", receipt_cid)
    .unwrap()
  database.close_checked().unwrap()

  let reopened = epoch_test_database(name)
  let cold = open_native_client_run_journal(reopened, 8).unwrap()
  let claim = registered_journal_cold_claim(cold, dispatch.request)
  let operations = standalone_journal_access(reopened)
  let (unsent_locator, _, unsent_basis) = effect_row_test_binding(
    dispatch.request,
    row="row-2",
    preview=@publication.effect_preview_semantic_identity(preview),
  )
  let limits = native_client_effect_ledger_limits()
  let unsent = @effect.issue_prepared_effect_ledger_entry(
    unsent_basis,
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).unwrap()
  let before = cold.retained(dispatch.request).unwrap().unwrap()
  let checkpoint = before.checkpoint.unwrap()
  let at = "2026-10-10T00:03:00.000Z"
  let limits = native_checkpoint_limits()
  let refusal = @checkpoint.issue_revalidation_failed_run_state(
      checkpoint.state.run_id,
      at,
      checkpoint.declared_results,
      [],
      limits,
    )
    .bind(wire => @checkpoint.admit_run_state_wire(wire, limits))
    .unwrap()
  cold
  .transaction(() => {
    guard cold.effect_resume_fence_locked(claim, 1102L) is Ok(Current) else {
      return Err(AuthorizationDenied)
    }
    cold.save_effect_ledger(
      before,
      {
        ..checkpoint,
        state: refusal,
        updated_at: at,
        resume_intent: Some({
          ..checkpoint.resume_intent.unwrap(),
          state: @checkpoint.ResumeCompleted,
        }),
        effect_ledger: checkpoint.effect_ledger + [unsent],
      },
      operations~,
    )
  })
  .unwrap()
  |> ignore
  reopened.close_checked().unwrap()

  let reopened = epoch_test_database(name)
  defer reopened.close_checked().unwrap()
  let cold = open_native_client_run_journal(reopened, 8).unwrap()
  let saved = cold.retained(dispatch.request).unwrap().unwrap()
  let closed = saved.checkpoint.unwrap()
  assert_eq(saved.revision, before.revision + 1L)
  assert_eq(closed.state.run_id, checkpoint.state.run_id)
  assert_true(closed.state.status is @publication.Failed)
  assert_eq(
    closed.effect_ledger.map(entry => entry.cid),
    checkpoint.effect_ledger.map(entry => entry.cid) + [unsent.cid],
  )
  assert_eq(
    effect_ledger_head(closed.effect_ledger, locator.cid).unwrap().cid,
    applied.cid,
  )
  assert_true(
    effect_ledger_head(closed.effect_ledger, unsent_locator.cid).unwrap().state
    is @effect.Prepared,
  )
  let only_receipt = reopened
    .scan_after("client_effect_row_receipt", "")
    .unwrap()
  assert_eq(only_receipt.key, receipt_cid)
  assert_eq(only_receipt.revision, original_receipt.revision)
  assert_eq(only_receipt.body, original_receipt.body)
  assert_true(
    reopened.scan_after("client_effect_row_receipt", receipt_cid)
    is Err(@sqlite.NotFound),
  )
  assert_true(reopened.scan_after("public_index", "") is Err(@sqlite.NotFound))
}

///|
#cfg(target="native")
test "registered journal distinguishes a saved HTTP response from unresolved sending after reopen" {
  for
    (name, has_response) in [
      ("registered-journal-response", true),
      ("registered-journal-unresolved", false),
    ] {
    let (database, journal, dispatch, preview, locator, key, basis) = receipt_test_dispatch(
      name,
    )
    let expected = response_test_value()
    if has_response {
      journal.record_effect_row_response(dispatch, expected, 4096).unwrap()
    }
    database.close_checked().unwrap()

    let reopened = epoch_test_database(name)
    defer reopened.close_checked().unwrap()
    let cold = open_native_client_run_journal(reopened, 8).unwrap()
    let claim = registered_journal_cold_claim(cold, dispatch.request)
    let before = cold.retained(dispatch.request).unwrap().unwrap()
    let original = cold
      .restore_effect_row_observation(dispatch.request, locator, () => true)
      .unwrap()
      .unwrap()
    assert_eq(original.dispatching.cid, dispatch.dispatching.cid)
    let head = cold
      .lookup_effect_row(dispatch.request, locator, () => true)
      .unwrap()
      .unwrap()
    assert_true(head.state is @effect.Dispatching)
    assert_eq(head.cid, original.dispatching.cid)
    let raw = read_client_effect_response_record(
      reopened,
      dispatch.request,
      original.dispatching.cid,
    ).unwrap()
    if has_response {
      guard raw is Some(response) else {
        fail("missing the original HTTP response")
      }
      assert_true(
        response.protocol is @host.HttpOriginal(use_cid, 409) &&
        use_cid == expected.credential_use_cid,
      )
      assert_eq(response.body, expected.body)
      // The retained bytes still need a typed receipt before the registered
      // frontier can advance this original member.
      let pending = registered_http_set_progress([
          {
            effect_id: @publication.effect_preview_member_effect_id(preview, 0).unwrap(),
            policy: HaltMember,
            rows: [ItemSending],
          },
        ])
        .unwrap()
        .frontier()
      assert_eq(pending.outcome, @effect.SetRunning)
      assert_eq(pending.ready, [])
    } else {
      assert_true(raw is None)
      assert_true(
        receipt_test_settle(cold, original, preview, locator, key, basis)
        is Err(Checkpoint(NeedsOriginalContinuation)),
      )
    }
    assert_true(
      cold.effect_row_receipt(
        original,
        preview,
        0,
        0,
        locator,
        key,
        basis.canonical_request_cid,
        () => true,
        4096,
      )
      is Ok(None),
    )
    let staged_grants = Ref(0)
    guard cold.record_effect_row_dispatch_with_operations(
        claim,
        locator,
        key,
        basis,
        () => true,
        () => 1102L,
        standalone_journal_access(reopened),
        retain_resume_grant=(_, _) => {
          staged_grants.val += 1
          Ok(())
        },
      )
      is Ok(OriginalRowRetained(existing)) else {
      fail("the original possibly-sent row must not yield a second dispatch")
    }
    assert_eq(existing.cid, head.cid)
    assert_eq(staged_grants.val, 0)
    let after = cold.retained(dispatch.request).unwrap().unwrap()
    assert_eq(after.revision, before.revision)
    assert_true(
      reopened.scan_after("client_effect_row_receipt", "")
      is Err(@sqlite.NotFound),
    )
    let recovered = cold.record_effect_row_unknown_with_operations(
      original,
      standalone_journal_access(reopened),
      recovered=(claim, () => 1103L),
    )
    if has_response {
      assert_true(recovered is Err(Checkpoint(NeedsOriginalContinuation)))
      assert_eq(
        cold.retained(dispatch.request).unwrap().unwrap().revision,
        after.revision,
      )
    } else {
      let unknown = recovered.unwrap()
      assert_true(unknown.state is @effect.Unknown)
      assert_eq(unknown.attempt_sequence, original.dispatching.attempt_sequence)
      let stored = cold.retained(dispatch.request).unwrap().unwrap().checkpoint.unwrap()
      assert_eq(stored.resume_intent.unwrap().state, @checkpoint.ResumeClaimed)
      assert_eq(stored.effect_ledger.last().unwrap().cid, unknown.cid)
      assert_eq(staged_grants.val, 0)
      let partial : @effect.EffectMemberProgress = {
        effect_id: @publication.effect_preview_member_effect_id(preview, 0).unwrap(),
        policy: HaltMember,
        rows: [ItemUnknown, ItemUnattempted],
      }
      let halt = registered_http_set_progress([partial]).unwrap().frontier()
      assert_eq(halt.ready, [])
      assert_eq(halt.outcome, @effect.SetNeedsReconciliation)
      let continuation = registered_http_set_progress([
          { ..partial, policy: ContinueMember, },
        ])
        .unwrap()
        .frontier()
      assert_eq(continuation.ready, [(0, 1)])
      assert_eq(continuation.outcome, @effect.SetRunning)
    }
  }
}

///|
#cfg(target="native")
test "registered journal keeps the exact Failed receipt when the same Run closes after reopen" {
  let name = "registered-journal-terminal-failure"
  let (database, journal, dispatch, preview, locator, key, basis) = receipt_test_dispatch(
    name,
  )
  let response = {
    ..response_test_value(),
    status_code: 400,
    body: b"[{\"message\":\"provider detail\",\"errorCode\":\"INVALID_FIELD\",\"fields\":[\"Name\"]}]",
  }
  let outcome =
    #|{"error":{"code":"SalesforceWriteRejected","details":{"errors":[{"error_code":"INVALID_FIELD","fields":["Name"]}],"http_status":400},"message":"Salesforce rejected the write before saving it"},"state":"failed"}
  journal.record_effect_row_response(dispatch, response, 4096).unwrap()
  let (receipt, failed) = receipt_test_settle(
    journal,
    dispatch,
    preview,
    locator,
    key,
    basis,
    outcome~,
  ).unwrap()
  assert_true(failed.state is @effect.Failed)
  assert_eq(failed.attempt_sequence, 1L)
  database.close_checked().unwrap()

  let reopened = epoch_test_database(name)
  defer reopened.close_checked().unwrap()
  let cold = open_native_client_run_journal(reopened, 8).unwrap()
  let claim = registered_journal_cold_claim(cold, dispatch.request)
  let original = cold
    .restore_effect_row_observation(dispatch.request, locator, () => true)
    .unwrap()
    .unwrap()
  let (restored, head) = cold
    .effect_row_receipt(
      original,
      preview,
      0,
      0,
      locator,
      key,
      basis.canonical_request_cid,
      () => true,
      4096,
    )
    .unwrap()
    .unwrap()
  assert_eq(head.cid, failed.cid)
  assert_true(head.state is @effect.Failed)
  let restored_wire = @publication.publication_contract_json(restored)
  assert_eq(restored_wire, @publication.publication_contract_json(receipt))
  guard @json.parse(restored_wire) is Object(fields) else {
    fail("the restored receipt is an object")
  }
  assert_eq(fields.get("typed_outcome"), Some(@json.parse(outcome)))
  assert_false(restored_wire.contains("provider detail"))
  let frontier = registered_http_set_progress([
      {
        effect_id: @publication.effect_preview_member_effect_id(preview, 0).unwrap(),
        policy: HaltMember,
        rows: [ItemFailed],
      },
    ])
    .unwrap()
    .frontier()
  assert_eq(frontier.outcome, @effect.SetFailed)
  assert_eq(frontier.ready, [])
  let member_receipt = @effect.issue_effect_member_receipt_from_row_partition(
    preview,
    0,
    [@host.client_request_logical_scope(dispatch.request)],
    [locator],
    [key],
    [basis],
    [Some(head)],
    [false],
    [Some(restored)],
    1,
    8192,
    256,
    12,
  ).unwrap()
  let outcomes = @publication.issue_effect_set_apply_receipt_evidence(
    preview,
    [member_receipt],
    [false][:],
    8192,
    256,
    12,
  ).unwrap()
  assert_true(
    @publication.effect_set_apply_receipt_publication_disposition(outcomes)
    is @publication.Failed,
  )

  let operations = standalone_journal_access(reopened)
  let before = cold.retained(dispatch.request).unwrap().unwrap()
  let saved = cold
    .transaction(() => {
      guard cold.effect_resume_fence_locked(claim, 1102L) is Ok(Current) else {
        return Err(AuthorizationDenied)
      }
      let checkpoint = before.checkpoint.unwrap()
      @host.complete_unpublished_effect_checkpoint(
        {
          ..checkpoint,
          resume_intent: Some({
            ..checkpoint.resume_intent.unwrap(),
            state: @checkpoint.ResumeCompleted,
          }),
        },
        "2026-10-10T00:03:00.000Z",
        [],
      )
      .map_err(_ => NativeClientRunJournalIssue::Checkpoint(InvalidMaterial))
      .bind(next => {
        cold.save_observed_run(
          { ..before, checkpoint: Some(next), },
          before,
          operations,
        )
      })
    })
    .unwrap()
  let terminal = cold.retained(dispatch.request).unwrap().unwrap()
  let closed = terminal.checkpoint.unwrap()
  assert_eq(terminal.revision, saved.revision)
  assert_eq(terminal.revision, before.revision + 1L)
  assert_eq(closed.state.run_id, before.checkpoint.unwrap().state.run_id)
  assert_true(closed.state.status is @publication.Failed)
  assert_true(
    closed.resume_intent.unwrap().state is @checkpoint.ResumeCompleted,
  )
  assert_true(closed.unknown_effects.is_empty())
  assert_eq(
    effect_ledger_head(closed.effect_ledger, locator.cid).unwrap().cid,
    failed.cid,
  )
  assert_true(
    stopped_effect_with_definitive_failure(
      terminal,
      closed,
      Some(terminal.revision),
    ),
  )
  assert_false(stopped_effect_with_definitive_failure(terminal, closed, None))
  assert_false(
    stopped_effect_with_definitive_failure(
      terminal,
      closed,
      Some(before.revision),
    ),
  )
  assert_false(
    stopped_effect_with_definitive_failure(
      terminal,
      { ..closed, unknown_effects: ["WriteOne"], },
      Some(terminal.revision),
    ),
  )
  assert_false(
    stopped_effect_with_definitive_failure(
      terminal,
      { ..closed, effect_ledger: [], },
      Some(terminal.revision),
    ),
  )
  assert_eq(
    cold
    .effect_resume_fence_with_operations(
      claim,
      () => true,
      () => 1103L,
      operations,
    )
    .unwrap(),
    Stale,
  )
}

///|
test "registered Effect target reads preserve a refused claim revision" {
  assert_true(
    registered_effect_read_issue(Journal(Checkpoint(StaleRevision)))
    is HostAttestationJournal(Checkpoint(StaleRevision)),
  )
  assert_true(
    registered_effect_read_issue(CustodyLost)
    is HostAttestationOriginal(CustodyLost),
  )
}

///|
test "registered members retain independent ordered frontiers across a cold partial outcome" {
  let first : @effect.EffectMemberProgress = {
    effect_id: "save_0",
    policy: HaltMember,
    rows: [ItemApplied, ItemUnattempted],
  }
  let second : @effect.EffectMemberProgress = {
    effect_id: "save_1",
    policy: HaltMember,
    rows: [ItemUnattempted, ItemUnattempted],
  }
  let progress = [first, second]
  let delivery = registered_http_set_progress(progress).unwrap()
  assert_eq(delivery.frontier().ready, [(0, 1), (1, 0)])
  settle_registered_row(delivery, 0, 1, RegisteredUnsent, ItemUnknown).unwrap()
  assert_eq(delivery.frontier().ready, [(1, 0)])
  assert_true(
    settle_registered_row(delivery, 0, 1, RegisteredUnknown, ItemApplied)
    is Err(SavedEffectAnswerResume(HostAttestationJournal(ChangedIntent))),
  )
  settle_registered_row(delivery, 0, 1, RegisteredUnknown, ItemUnknown).unwrap()
  settle_registered_row(delivery, 1, 0, RegisteredUnsent, ItemApplied).unwrap()
  assert_eq(delivery.frontier().ready, [(1, 1)])
  settle_registered_row(delivery, 1, 1, RegisteredUnsent, ItemApplied).unwrap()
  let unresolved = delivery.frontier()
  assert_true(unresolved.ready.is_empty())
  assert_true(unresolved.outcome is SetNeedsReconciliation)
  // A fresh Read may supply a resolved original. It cannot rewrite the
  // previous unknown outcome in the live cursor.
  second.rows[0] = ItemApplied
  second.rows[1] = ItemApplied
  first.rows[1] = ItemFailed
  assert_true(
    registered_http_set_progress(progress).unwrap().frontier().outcome
    is SetFailed,
  )
  first.rows[1] = ItemApplied
  assert_true(
    registered_http_set_progress(progress).unwrap().frontier().outcome
    is SetSucceeded,
  )
  assert_eq(delivery.outcome(), SetNeedsReconciliation)
  second.rows[0] = ItemUnattempted
  assert_true(registered_http_set_progress(progress) is Err(_))
  assert_true(registered_http_set_progress([first, first]) is Err(_))
}

///|
async test "the common Effect row loop waits for the original response and preserves each member policy" {
  for policy in [@effect.HaltMember, @effect.ContinueMember] {
    let cursor = registered_http_set_progress([
      { effect_id: "z_sibling", policy: HaltMember, rows: [ItemUnattempted], },
      {
        effect_id: "a_original",
        policy,
        rows: [ItemSending, ItemUnattempted, ItemUnattempted],
      },
    ]).unwrap()
    let starts : Array[(Int32, Int32)] = []
    let attempt : async (Int32, Int32) -> Result[
      @effect.EffectItemProgress,
      Unit,
    ] noraise = async fn(member_index, ordinal) noraise {
      @async.pause()
      starts.push((member_index, ordinal))
      let state : @effect.EffectItemProgress = if (member_index, ordinal) ==
        (1, 1) {
        ItemUnknown
      } else {
        ItemApplied
      }
      Ok(state)
    }
    assert_true(
      drive_effect_application_ready_rows(
        cursor,
        cursor.frontier().ready,
        attempt,
      )
      is EffectApplicationAdvanced,
    )
    assert_eq(starts, [])
    cursor.settle(1, 0, ItemApplied).unwrap()
    assert_true(
      drive_effect_application_ready_rows(
        cursor,
        cursor.frontier().ready,
        attempt,
      )
      is EffectApplicationAdvanced,
    )
    let expected = match policy {
      HaltMember => [(1, 1), (0, 0)]
      ContinueMember => [(1, 1), (1, 2), (0, 0)]
    }
    assert_eq(starts, expected)
    assert_true(cursor.outcome() is SetNeedsReconciliation)
  }
}

///|
async test "only a returned unresolved Effect projection advances an independent member" {
  assert_true(
    observe_registered_effect_projection(Ok(RegisteredObserved("receipt")))
    is Ok(Some("receipt")),
  )
  let cases : Array[
    (
      Result[
        NativeRegisteredEffectObservation[String],
        NativeLocalInitialHostAttestationIssue,
      ],
      Bool,
    ),
  ] = [
    (Ok(RegisteredOutcomeUnresolved), true),
    (Err(HostAttestationUnavailable), false),
    (Err(HostAttestationJournal(CapacityExceeded)), false),
    (Err(HostAttestationJournal(AuthorizationDenied)), false),
    (Err(HostAttestationOriginal(OriginalResourceScopePending)), false),
  ]
  for (projected, known_unresolved) in cases {
    let cursor = registered_http_set_progress([
      {
        effect_id: "a_original",
        policy: HaltMember,
        rows: [ItemUnattempted, ItemUnattempted],
      },
      { effect_id: "z_sibling", policy: HaltMember, rows: [ItemUnattempted], },
    ]).unwrap()
    let starts = []
    let outcome = drive_effect_application_ready_rows(
      cursor,
      cursor.frontier().ready,
      fn(member_index, ordinal) {
        starts.push((member_index, ordinal))
        let original = if member_index == 0 {
          projected
        } else {
          Ok(RegisteredObserved("sibling receipt"))
        }
        observe_registered_effect_projection(original).map(projected => {
          match projected {
            Some(_) => @effect.ItemApplied
            None => @effect.ItemUnknown
          }
        })
      },
    )
    if known_unresolved {
      assert_true(outcome is EffectApplicationAdvanced)
      assert_true(cursor.outcome() is SetNeedsReconciliation)
      assert_eq(starts, [(0, 0), (1, 0)])
    } else {
      assert_true(outcome is EffectApplicationStopped(_))
      assert_eq(starts, [(0, 0)])
    }
  }
}

///|
test "registered progress funds member positions separately from row storage" {
  let base = registered_effect_application_controls(1L, 3L).unwrap()
  let split = registered_effect_application_controls(2L, 3L).unwrap()
  let extra = registered_effect_application_controls(2L, 4L).unwrap()
  // A second member needs another position, projection and history array.
  // It does not duplicate row backing, request bytes or borrowed IDs.
  assert_eq(split.record_headers - base.record_headers, 7L)
  assert_eq(split.reference_slots - base.reference_slots, 15L)
  assert_eq(split.scalar_words - base.scalar_words, 24L)
  assert_eq(split.owned_wire_bytes, base.owned_wire_bytes)
  assert_eq(split.owned_utf16_units, 0L)
  // One more request, its discriminated row, and its progress code.
  assert_eq(extra.record_headers - split.record_headers, 2L)
  assert_eq(extra.reference_slots - split.reference_slots, 14L)
  assert_eq(extra.scalar_words - split.scalar_words, 4L)
  assert_true(registered_effect_application_controls(-1L, 1L) is None)
  assert_true(registered_effect_application_controls(1L, -1L) is None)
  assert_true(
    registered_effect_application_controls(9223372036854775807L, 1L) is None,
  )
}

///|
async test "a changed or underfunded registered guard blocks every write" {
  assert_eq(
    complete_registered_preflight_read(Ok(false), Err("return unconfirmed")),
    Err("return unconfirmed"),
  )
  let make_extent = operation => {
    @local.prepare_installed_effect_operation_extent(
      operation,
      @execution.execution_capacity(128L, 128L).unwrap(),
      32L,
      true,
    ).unwrap()
  }
  let make_read = operation => {
    let path = "/" + operation
    let (request, authority) = portable_saved_effect_http_request(
      "https://fixture.example",
      {
        operation,
        verb: Get,
        path,
        headers: [],
        response_headers: [],
        body: b"",
        max_request_bytes: 0,
        max_response_bytes: 32,
      },
    ).unwrap()
    NativeRegisteredEffectRead::{
      resource: "records",
      request,
      operation: authority,
      extent: make_extent(operation),
      exchange: (_, _) => Err(@effect.DefinitelyNotSent(())),
      project: _ => Err(HostAttestationUnavailable),
    }
  }
  let describe : NativeRegisteredEffectRead[Bool, Unit] = make_read("describe")
  let observe : NativeRegisteredEffectRead[Bool, Unit] = make_read("observe")
  let physical : NativeRegisteredEffectApplication[Unit] = {
    extent: make_extent("update"),
    confirmation_extent: None,
    member_checks: [describe],
    row_checks: [
      {
        extent: observe.extent,
        checks_target: true,
        prepare: (_, _) => Ok(observe),
      },
    ],
    request: _ => Err(HostAttestationUnavailable),
    exchange: (_, _, _) => (_, _) => Err(@effect.DefinitelyNotSent(())),
    unsent: (),
    project: (_, _) => Err(HostAttestationUnavailable),
    return_transport: () => true,
  }
  let (write_request, write_operation) = portable_saved_effect_http_request(
    "https://fixture.example",
    {
      operation: "update",
      verb: Patch,
      path: "/records",
      headers: [],
      response_headers: [],
      body: b"{}",
      max_request_bytes: 2,
      max_response_bytes: 32,
    },
  ).unwrap()
  let rows : Array[NativeRegisteredEffectRow] = Array::makei(1000, index => {
    RegisteredHttpRow({
      authority: "fixture-issuer",
      registration: "fixture",
      connection: "fixture-connection",
      revision: "fixture/0.1",
      resource: "records",
      request_cid: "request-" + index.to_string(),
      dispatch_key_cid: "dispatch-" + index.to_string(),
      original_membership_cid: "member-" + (index / 500).to_string(),
      profile_selection: None,
      request: write_request,
      operation: write_operation,
      response_bytes: 32,
    })
  })
  let set : NativeRegisteredEffectSet[Unit] = {
    members: [
      { offset: 0, count: 500, physical: RegisteredHttp(physical), },
      { offset: 500, count: 500, physical: RegisteredHttp(physical), },
    ],
    rows,
  }
  let progress = registered_http_set_progress([
    {
      effect_id: "first",
      policy: HaltMember,
      rows: Array::make(500, ItemUnattempted),
    },
    {
      effect_id: "second",
      policy: HaltMember,
      rows: Array::make(500, ItemUnattempted),
    },
  ]).unwrap()
  let capacity = SavedEffectAnswerResume(
    HostAttestationJournal(CapacityExceeded),
  )
  let pending = SavedEffectAnswerAdoption(OriginalResourceScopePending)
  for check in [Ok(false), Err(capacity), Err(pending), Ok(true)] {
    let reads = []
    let metadata = []
    let writes = []
    let preflight = set.preflight_ready(progress.frontier(), async fn(
      member_index,
      first,
      selected,
    ) noraise {
      selected.preflight_http(set.rows, first, fn(
        ordinal,
        row,
        read,
        occurrence,
      ) noraise {
        let index = selected.offset + ordinal
        let foreign = SavedEffectAnswerResume(HostAttestationUnavailable)
        guard row.dispatch_key_cid == "dispatch-" + index.to_string() else {
          return Err(foreign)
        }
        match occurrence {
          MemberCheck(0) if read.request.operation == "describe" => {
            metadata.push(member_index)
            Ok(true)
          }
          RowCheck(0, checks_target=true) if read.request.operation == "observe" => {
            reads.push(index)
            if index != 512 {
              return Ok(true)
            }
            if check is Err(SavedEffectAnswerAdoption(_)) {
              return complete_registered_preflight_read(
                Err(capacity),
                Err(pending),
              )
            }
            complete_registered_preflight_read(check, Ok(()))
          }
          _ => Err(foreign)
        }
      })
    })
    match preflight {
      Ok(RegisteredPreflightReady(ready)) => {
        assert_true(check is Ok(true))
        assert_eq(reads, Array::makei(1000, index => index))
        for (member_index, first) in ready {
          let selected = set.members[member_index]
          for row in first..<selected.count {
            writes.push(selected.offset + row)
          }
        }
        assert_eq(writes, Array::makei(1000, index => index))
      }
      Ok(RegisteredPreflightRefused) => {
        assert_true(check is Ok(false))
        assert_eq(reads, Array::makei(513, index => index))
        assert_true(writes.is_empty())
      }
      Ok(RegisteredPreflightCapacityRefused(issue)) => {
        assert_true(check is Err(SavedEffectAnswerResume(_)))
        assert_true(issue.application_capacity_refusal())
        assert_eq(reads, Array::makei(513, index => index))
        assert_true(writes.is_empty())
      }
      Err(issue) => {
        assert_true(check is Err(SavedEffectAnswerAdoption(_)))
        assert_true(
          issue is SavedEffectAnswerAdoption(OriginalResourceScopePending),
        )
        assert_eq(reads, Array::makei(513, index => index))
        assert_true(writes.is_empty())
      }
    }
    assert_eq(metadata, [0, 1])
  }
}
