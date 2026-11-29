///|
test "Native companion reopens 101 original chains beyond the old expanded Checkpoint bound" {
  let database = epoch_test_database("client-row-companion-legacy-bound")
  let (journal, request, _) = resume_test_approved(database)
  let claim = effect_row_test_claim(journal, request)
  let scope = @host.client_request_scope_cid(request)
  let before = database.read("client_runs", scope).unwrap()
  assert_true(
    @host.decode_client_run_journal_row_with_observation_originals(before.body)
    is Ok(_),
  )
  guard journal.lookup(request, true) is Ok(Retained(original)) else {
    fail("Run missing")
  }
  assert_false(original.checkpoint_companion)
  assert_eq(database.read("client_runs", scope).unwrap().body, before.body)
  let expected : Array[String] = []
  for index in 0..<101 {
    let (locator, key, basis) = effect_row_test_binding(
      request,
      row="row-" + index.to_string(),
    )
    guard journal.record_effect_row_dispatch(
        claim,
        locator,
        key,
        basis,
        () => true,
        () => 1001L,
      )
      is Ok(DispatchRecorded(dispatch)) else {
      fail("original dispatch missing")
    }
    let limits = native_client_effect_ledger_limits()
    let prepared = @effect.issue_prepared_effect_ledger_entry(
      basis,
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
    ).unwrap()
    expected.push(@effect.effect_ledger_entry_wire(prepared))
    expected.push(@effect.effect_ledger_entry_wire(dispatch.dispatching))
    let unknown = journal.record_effect_row_unknown(dispatch).unwrap()
    assert_eq(
      journal.record_effect_row_unknown(dispatch).unwrap().cid,
      unknown.cid,
    )
    expected.push(@effect.effect_ledger_entry_wire(unknown))
  }
  assert_eq(expected.length(), 303)
  let mut expanded_entry_bytes = 0L
  for wire in expected {
    expanded_entry_bytes += @utf8.encode(wire).length().to_int64()
  }
  assert_true(expanded_entry_bytes > 262144L)
  database.close_checked().unwrap()
  let reopened = epoch_test_database("client-row-companion-legacy-bound")
  let journal = open_native_client_run_journal(reopened, 8).unwrap()
  guard journal.lookup(request, true) is Ok(Retained(restored)) else {
    fail("companion Run missing after reopen")
  }
  let checkpoint = restored.checkpoint.unwrap()
  assert_eq(
    checkpoint.artifact.checkpoint_cid,
    original.checkpoint.unwrap().artifact.checkpoint_cid,
  )
  assert_eq(
    checkpoint.resolution_cid,
    original.checkpoint.unwrap().resolution_cid,
  )
  assert_eq(
    checkpoint.effect_ledger.map(entry => {
      @effect.effect_ledger_entry_wire(entry)
    }),
    expected,
  )
  assert_true(
    @host.decode_client_run_journal_row_with_observation_originals(
      reopened.read("client_runs", scope).unwrap().body,
    )
    is Err(_),
  )
  reopened.close_checked().unwrap()
}

///|
test "Native companion refuses missing changed and underfunded entry custody" {
  let database = epoch_test_database("client-row-companion-custody")
  let (journal, request, _) = resume_test_approved(database)
  let claim = effect_row_test_claim(journal, request)
  let (locator, key, basis) = effect_row_test_binding(request)
  guard journal.record_effect_row_dispatch(
      claim,
      locator,
      key,
      basis,
      () => true,
      () => 1001L,
    )
    is Ok(DispatchRecorded(dispatch)) else {
    fail("original dispatch missing")
  }
  let entry = @effect.effect_ledger_entry_cid(dispatch.dispatching)
  let scope = @host.client_request_scope_cid(request)
  let checkpoint = dispatch.checkpoint_cid
  let key = native_effect_ledger_entry_key(scope, checkpoint, entry)
  let physical = database.read(effect_ledger_entry_table, key).unwrap()
  let geometry = native_effect_ledger_entry_admission_quote(
    physical.body.length(),
    native_client_effect_ledger_limits(),
  ).unwrap()
  for short in [true, false] {
    let requests : Array[(Int64, Int64, Int64)] = []
    let before = if short { geometry.1 - 1L } else { geometry.1 }
    let reads = {
      ..journal_test_read_access(database, []),
      before_metadata_construction: Some((retained, execution, raw) => {
        requests.push((retained, execution, raw))
        if execution > before {
          Err(CapacityExceeded)
        } else {
          Ok(())
        }
      }),
    }
    let read = read_native_client_effect_ledger_entry(
      database,
      scope,
      checkpoint,
      entry,
      Some(reads),
    )
    assert_eq(requests.length(), 2)
    assert_eq(requests[1], geometry)
    if short {
      assert_true(read is Err(CapacityExceeded))
    } else {
      assert_eq(
        @effect.effect_ledger_entry_wire(read.unwrap()),
        @effect.effect_ledger_entry_wire(dispatch.dispatching),
      )
    }
    assert_eq(
      database.read(effect_ledger_entry_table, key).unwrap().body,
      physical.body,
    )
  }
  let changed_revision = database
    .compare_exchange(
      effect_ledger_entry_table,
      key,
      physical.revision,
      physical.body,
    )
    .unwrap()
  assert_true(journal.lookup(request, true) is Err(CustodyLost))
  database.begin_immediate().unwrap()
  database
  .remove_exact(effect_ledger_entry_table, key, changed_revision, physical.body)
  .unwrap()
  database.commit().unwrap()
  assert_true(journal.lookup(request, true) is Err(CustodyLost))
  database.close_checked().unwrap()
}

///|
test "Native companion refuses superseded inline Effect history without rewriting it" {
  let database = epoch_test_database("client-row-companion-inline")
  let (journal, request, _) = resume_test_approved(database)
  let claim = effect_row_test_claim(journal, request)
  let (locator, key, basis) = effect_row_test_binding(request)
  guard journal.record_effect_row_dispatch(
      claim,
      locator,
      key,
      basis,
      () => true,
      () => 1001L,
    )
    is Ok(DispatchRecorded(_)) else {
    fail("original dispatch missing")
  }
  guard journal.lookup(request, true) is Ok(Retained(first)) else {
    fail("Run missing")
  }
  let scope = @host.client_request_scope_cid(request)
  let checkpoint = first.checkpoint.unwrap()
  let current = database.read("client_runs", scope).unwrap()
  let (outer, policy, observation, _, _) = @host.decode_native_client_run_journal_row_with_checkpoint_companion(
    current.body,
    Some((request, first.definition)),
  ).unwrap()
  // Use the shared inline codec to author the unsupported Native fixture.
  // The Native writer refuses the old form before entering SQLite.
  assert_true(
    run_record_body({ ..first, checkpoint_companion: false, }) is Err(Encoding),
  )
  let legacy = @host.client_run_journal_row_body(
    { ..outer, checkpoint: Some(checkpoint_record_body(checkpoint).unwrap()), },
    local_run_policy_originals=policy,
    run_observation_originals=observation,
  ).unwrap()
  database.begin_immediate().unwrap()
  database
  .compare_exchange("client_runs", scope, first.revision, legacy)
  .unwrap()
  |> ignore
  for entry in checkpoint.effect_ledger {
    let key = native_effect_ledger_entry_key(
      scope,
      checkpoint.artifact.checkpoint_cid,
      @effect.effect_ledger_entry_cid(entry),
    )
    let stored = database.read(effect_ledger_entry_table, key).unwrap()
    database
    .remove_exact(effect_ledger_entry_table, key, stored.revision, stored.body)
    .unwrap()
  }
  database.commit().unwrap()
  let original = database.read("client_runs", scope).unwrap()
  assert_true(
    @host.decode_client_run_journal_row_with_observation_originals(
      original.body,
    )
    is Ok(_),
  )
  assert_true(journal.lookup(request, true) is Err(CustodyLost))
  let (locator, key, basis) = effect_row_test_binding(request, row="row-2")
  assert_true(
    journal.record_effect_row_dispatch(claim, locator, key, basis, () => true, () => {
      1002L
    })
    is Err(CustodyLost),
  )
  assert_eq(database.read("client_runs", scope).unwrap().body, original.body)
  assert_eq(
    database.read("client_runs", scope).unwrap().revision,
    original.revision,
  )
  assert_true(
    database.scan_after(effect_ledger_entry_table, "") is Err(@sqlite.NotFound),
  )
  database.close_checked().unwrap()
}

///|
test "Native companion refuses each superseded envelope with its original entries intact" {
  let versions = [
    (
      "native-row-superseded-run-envelope", "actql-native-client-run-row-with-item-chain-checkpoint/0.1",
      "actql-native-client-run-row-with-effect-ledger/0.1",
    ),
    (
      "native-row-superseded-checkpoint-envelope", "actql-native-client-checkpoint-item-chain-index/0.1",
      "actql-native-client-checkpoint-row-with-effect-ledger/0.1",
    ),
  ]
  for (fixture, current, superseded) in versions {
    let database = epoch_test_database(fixture)
    let (journal, request, _) = resume_test_approved(database)
    let claim = effect_row_test_claim(journal, request)
    let (locator, key, basis) = effect_row_test_binding(request)
    guard journal.record_effect_row_dispatch(
        claim,
        locator,
        key,
        basis,
        () => true,
        () => 1001L,
      )
      is Ok(DispatchRecorded(dispatch)) else {
      fail("original dispatch missing")
    }
    assert_true(journal.lookup(request, true) is Ok(Retained(_)))
    let scope = @host.client_request_scope_cid(request)
    let entry_key = native_effect_ledger_entry_key(
      scope,
      dispatch.checkpoint_cid,
      @effect.effect_ledger_entry_cid(dispatch.dispatching),
    )
    let entry = database.read(effect_ledger_entry_table, entry_key).unwrap()
    let row = database.read("client_runs", scope).unwrap()
    let original = @utf8.decode(row.body)
    let unsupported = original.replace(old=current, new=superseded)
    assert_false(original == unsupported)
    let bytes = @utf8.encode(unsupported)
    let revision = database
      .compare_exchange("client_runs", scope, row.revision, bytes)
      .unwrap()
    assert_true(journal.lookup(request, true) is Err(CustodyLost))
    let (locator, key, basis) = effect_row_test_binding(request, row="other")
    assert_true(
      journal.record_effect_row_dispatch(
        claim,
        locator,
        key,
        basis,
        () => true,
        () => 1002L,
      )
      is Err(CustodyLost),
    )
    database.close_checked().unwrap()
    let reopened = epoch_test_database(fixture)
    let journal = open_native_client_run_journal(reopened, 8).unwrap()
    assert_true(journal.lookup(request, true) is Err(CustodyLost))
    let retained = reopened.read("client_runs", scope).unwrap()
    assert_eq(retained.revision, revision)
    assert_eq(retained.body, bytes)
    let retained_entry = reopened
      .read(effect_ledger_entry_table, entry_key)
      .unwrap()
    assert_eq(retained_entry.revision, entry.revision)
    assert_eq(retained_entry.body, entry.body)
    reopened.close_checked().unwrap()
  }
}

///|
test "Native companion funds each SQLite write before retaining the original entry" {
  let database = epoch_test_database("client-row-companion-copy")
  let (journal, request, _) = resume_test_approved(database)
  let claim = effect_row_test_claim(journal, request)
  let (locator, key, basis) = effect_row_test_binding(request)
  let limits = native_client_effect_ledger_limits()
  let prepared = @effect.issue_prepared_effect_ledger_entry(
    basis,
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).unwrap()
  let dispatching = @effect.issue_next_effect_ledger_entry(
    prepared,
    "dispatching",
    None,
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).unwrap()
  let expected = [prepared, dispatching].map(entry => {
    let bytes = @utf8.encode(@effect.effect_ledger_entry_wire(entry))
      .length()
      .to_int64()
    let key_units = 71L + 1L + 71L + 1L + 71L
    let coheld_text = 2L * key_units * 2L
    let coheld_input = 3L * (16L + bytes)
    (coheld_input + coheld_text + 256L, Int64::max(16L + bytes, 448L))
  })
  let scope = @host.client_request_scope_cid(request)
  let before = database.read("client_runs", scope).unwrap()
  let custody = database.read("client_effect_custody", scope).unwrap()
  for short in [true, false] {
    let original = journal_test_operation_access(database, [])
    let observed : Array[(Int64, Int64)] = []
    let operations = {
      ..original,
      reads: {
        ..original.reads,
        before_metadata_construction: Some((retained, execution, raw) => {
          if retained > 0L {
            return Ok(())
          }
          let index = observed.length()
          observed.push((execution, raw))
          if index >= expected.length() ||
            execution > expected[index].0 - (if short { 1L } else { 0L }) {
            Err(CapacityExceeded)
          } else {
            Ok(())
          }
        }),
      },
    }
    let outcome = journal.record_effect_row_dispatch_with_operations(
      claim,
      locator,
      key,
      basis,
      () => true,
      () => 1001L,
      Some(operations),
    )
    if short {
      assert_true(outcome is Err(CapacityExceeded))
      assert_eq(observed, [expected[0]])
      assert_true(
        database.scan_after(effect_ledger_entry_table, "")
        is Err(@sqlite.NotFound),
      )
      assert_eq(database.read("client_runs", scope).unwrap().body, before.body)
      assert_eq(
        database.read("client_effect_custody", scope).unwrap().body,
        custody.body,
      )
    } else {
      assert_true(outcome is Ok(DispatchRecorded(_)))
      assert_eq(observed, expected)
    }
  }
  database.close_checked().unwrap()
}

///|
test "Native companion audits authenticated entries with headers only" {
  let database = epoch_test_database("client-row-companion-header-audit")
  let (journal, request, _) = resume_test_approved(database)
  let claim = effect_row_test_claim(journal, request)
  let (locator, key, basis) = effect_row_test_binding(request)
  guard journal.record_effect_row_dispatch(
      claim,
      locator,
      key,
      basis,
      () => true,
      () => 1001L,
    )
    is Ok(DispatchRecorded(dispatch)) else {
    fail("original dispatch missing")
  }
  let calls : Array[String] = []
  let ordinary = journal_test_read_access(database, calls)
  let reads = {
    ..ordinary,
    scan: (table, cursor) => {
      if table == effect_ledger_entry_table {
        return Err(@sqlite.Busy)
      }
      (ordinary.scan)(table, cursor)
    },
  }
  database.begin_deferred().unwrap()
  assert_eq(run_journal_custody(database, 8, reads=Some(reads)).unwrap().0, 1)
  database.commit().unwrap()
  assert_eq(
    calls
    .filter(call => call.has_prefix("read:" + effect_ledger_entry_table + ":"))
    .length(),
    2,
  )
  assert_eq(
    calls
    .filter(call => {
      call.has_prefix("scan-extent:" + effect_ledger_entry_table + ":")
    })
    .length(),
    3,
  )

  database
  .insert(effect_ledger_entry_table, "foreign-entry", b"unrelated")
  .unwrap()
  |> ignore
  database.begin_deferred().unwrap()
  assert_true(
    run_journal_custody(database, 8, reads=Some(reads)) is Err(CustodyLost),
  )
  database.commit().unwrap()

  let key = native_effect_ledger_entry_key(
    @host.client_request_scope_cid(request),
    dispatch.checkpoint_cid,
    @effect.effect_ledger_entry_cid(dispatch.dispatching),
  )
  let original = database.read(effect_ledger_entry_table, key).unwrap()
  database.begin_immediate().unwrap()
  database
  .remove_exact(
    effect_ledger_entry_table,
    key,
    original.revision,
    original.body,
  )
  .unwrap()
  database.commit().unwrap()
  database.begin_deferred().unwrap()
  assert_true(
    run_journal_custody(database, 8, reads=Some(reads)) is Err(CustodyLost),
  )
  database.commit().unwrap()
  database.close_checked().unwrap()
}

///|
test "Native companion dispatch admits the same pre-CAS Run before changing its witness" {
  let database = epoch_test_database("client-row-companion-before-cas")
  let (journal, request, _) = resume_test_approved(database)
  let claim = effect_row_test_claim(journal, request)
  let (locator, key, basis) = effect_row_test_binding(request)
  assert_true(
    journal.record_effect_row_dispatch(claim, locator, key, basis, () => true, () => {
      1001L
    })
    is Ok(DispatchRecorded(_)),
  )
  let calls : Array[String] = []
  let operations = journal_test_operation_access(database, calls)
  let (locator, key, basis) = effect_row_test_binding(request, row="row-2")
  assert_true(
    journal.record_effect_row_dispatch_with_operations(
      claim,
      locator,
      key,
      basis,
      () => true,
      () => 1002L,
      Some(operations),
    )
    is Ok(DispatchRecorded(_)),
  )
  // Exactly two preexisting immutable entries in the first parsed Run. A
  // second admission after rewriting the witness would reread both payloads.
  assert_eq(
    calls
    .filter(call => call.has_prefix("read:" + effect_ledger_entry_table + ":"))
    .length(),
    2,
  )
  guard journal.lookup(request, true) is Ok(Retained(record)) else {
    fail("Run missing")
  }
  assert_eq(record.checkpoint.unwrap().effect_ledger.length(), 4)
  database.close_checked().unwrap()
}

///|
test "Native companion funds the exact next witness before changing original custody" {
  let database = epoch_test_database("client-row-companion-witness")
  let (journal, request, _) = resume_test_approved(database)
  let claim = effect_row_test_claim(journal, request)
  let (locator, key, basis) = effect_row_test_binding(request)
  let scope = @host.client_request_scope_cid(request)
  let run_before = database.read("client_runs", scope).unwrap()
  let witness_before = database.read("client_effect_custody", scope).unwrap()
  // Three header identities, two entries, then one potential response mark.
  let units = 3L * 72L + 2L * 71L + 1L + 146L
  let expected = @execution.preparation_representation_cost({
    record_headers: 4L,
    reference_slots: 2L,
    scalar_words: 2L,
    owned_utf16_units: 2L * units,
    owned_wire_bytes: units,
  }).unwrap()
  let (header, unit, terminator, _, _) = @bootstrap.native_managed_value_layout()
  let expected_raw = header + units * unit + terminator
  for short in [true, false] {
    let original = journal_test_operation_access(database, [])
    let observed : Array[Int64] = []
    let operations = {
      ..original,
      reads: {
        ..original.reads,
        before_metadata_construction: Some((retained, execution, raw) => {
          if raw != expected_raw || retained != expected {
            return Ok(())
          }
          observed.push(execution)
          let available = if short { expected - 1L } else { expected }
          if execution > available {
            Err(CapacityExceeded)
          } else {
            Ok(())
          }
        }),
      },
    }
    let outcome = journal.record_effect_row_dispatch_with_operations(
      claim,
      locator,
      key,
      basis,
      () => true,
      () => 1001L,
      Some(operations),
    )
    assert_false(observed.is_empty())
    assert_true(observed.all(execution => execution == expected))
    if short {
      assert_true(outcome is Err(CapacityExceeded))
      let run = database.read("client_runs", scope).unwrap()
      let custody = database.read("client_effect_custody", scope).unwrap()
      assert_eq(run.body, run_before.body)
      assert_eq(run.revision, run_before.revision)
      assert_eq(custody.body, witness_before.body)
      assert_eq(custody.revision, witness_before.revision)
      assert_true(
        database.scan_after(effect_ledger_entry_table, "")
        is Err(@sqlite.NotFound),
      )
    } else {
      assert_true(outcome is Ok(DispatchRecorded(_)))
      let custody = database.read("client_effect_custody", scope).unwrap()
      // Dispatch writes no response data. The reserved response mark remains
      // absent until the same operation retains its actual response.
      assert_eq(custody.body.length().to_int64(), units - 146L)
    }
  }
  database.close_checked().unwrap()
}

///|
test "Native successor funding refuses before durable dispatch and admits the exact quote" {
  let database = epoch_test_database("client-row-companion-successors")
  let (journal, request, _) = resume_test_approved(database)
  let claim = effect_row_test_claim(journal, request)
  let (locator, key, basis) = effect_row_test_binding(request)
  let limits = native_client_effect_ledger_limits()
  let prepared = @effect.issue_prepared_effect_ledger_entry(
    basis,
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).unwrap()
  let dispatch = @effect.issue_next_effect_ledger_entry(
    prepared,
    "dispatching",
    None,
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).unwrap()
  let unknown = @effect.issue_next_effect_ledger_entry(
    dispatch,
    "unknown",
    None,
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).unwrap()
  let terminal = @effect.issue_next_effect_ledger_entry(
    unknown,
    "accepted",
    Some("sha256:" + "a".repeat(64)),
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).unwrap()
  let wire_bound = @utf8.encode(dispatch.wire).length() + 69
  assert_true(@utf8.encode(unknown.wire).length() <= wire_bound)
  assert_true(@utf8.encode(terminal.wire).length() <= wire_bound)

  let expected : Array[(Int64, Int64, Int64)] = []
  prepare_native_effect_ledger_successors(
    dispatch,
    Some((r, e, raw) => {
      expected.push((r, e, raw))
      Ok(())
    }),
  ).unwrap()
  assert_eq(expected.length(), 1)
  let (retained, execution, raw) = expected[0]
  assert_true(retained > 0L && execution >= retained && raw > 0L)

  let scope = @host.client_request_scope_cid(request)
  let before = database.read("client_runs", scope).unwrap()
  let witness = database.read("client_effect_custody", scope).unwrap()
  for short in [true, false] {
    let original = journal_test_operation_access(database, [])
    let mut matched = 0
    let operations = {
      ..original,
      reads: {
        ..original.reads,
        before_metadata_construction: Some((r, e, block) => {
          if (r, e, block) != expected[0] {
            return Ok(())
          }
          matched += 1
          let available = if short { execution - 1L } else { execution }
          if e > available {
            Err(CapacityExceeded)
          } else {
            Ok(())
          }
        }),
      },
    }
    let observed = journal.record_effect_row_dispatch_with_operations(
      claim,
      locator,
      key,
      basis,
      () => true,
      () => 1001L,
      Some(operations),
    )
    assert_eq(matched, 1)
    if short {
      assert_true(observed is Err(CapacityExceeded))
      let after = database.read("client_runs", scope).unwrap()
      let unchanged = database.read("client_effect_custody", scope).unwrap()
      assert_eq(after.revision, before.revision)
      assert_eq(after.body, before.body)
      assert_eq(unchanged.revision, witness.revision)
      assert_eq(unchanged.body, witness.body)
      assert_true(
        database.scan_after(effect_ledger_entry_table, "")
        is Err(@sqlite.NotFound),
      )
    } else {
      assert_true(observed is Ok(DispatchRecorded(_)))
    }
  }
  database.close_checked().unwrap()
}

///|
test "Native File STORE funds its ACK and row receipt before durable dispatch" {
  let database = epoch_test_database("client-row-file-store-response")
  let (journal, request, _) = resume_test_approved(database)
  let claim = effect_row_test_claim(journal, request)
  let (locator, key, basis) = effect_row_test_binding(request)
  let path = "inputs/元\n結果.jsonl"
  let extent = native_file_store_response_extent(path, 65536).unwrap()
  let max_ack = extent.acknowledgment.max_wire_bytes
  assert_true(native_file_store_response_extent(path, max_ack - 1) is None)
  assert_true(native_file_store_response_extent(path, max_ack) is Some(_))

  let quote : Array[(Int64, Int64, Int64)] = []
  prepare_native_file_store_dispatch_response(
    extent,
    Some((retained, execution, raw) => {
      quote.push((retained, execution, raw))
      Ok(())
    }),
  ).unwrap()
  assert_eq(quote.length(), 1)
  let (r, e, raw) = quote[0]
  assert_true(r > 0L && e >= r && raw > 0L)
  let scope = @host.client_request_scope_cid(request)
  let run = database.read("client_runs", scope).unwrap()
  let witness = database.read("client_effect_custody", scope).unwrap()
  // No unmanaged call can return the live pre-funded File STORE handle.
  assert_true(
    journal.record_effect_row_dispatch_with_operations(
      claim,
      locator,
      key,
      basis,
      () => true,
      () => 1001L,
      None,
      file_store_response=Some(extent),
    )
    is Err(CapacityExceeded),
  )
  for short in [true, false] {
    let caller = journal_test_operation_access(database, [])
    let mut matches = 0
    let mut before_begin = true
    let operations = {
      ..caller,
      reads: {
        ..caller.reads,
        before_metadata_construction: Some((retained, execution, block) => {
          if (retained, execution, block) != quote[0] {
            return Ok(())
          }
          matches += 1
          before_begin = before_begin && !journal.transaction_active
          let available = if short { e - 1L } else { e }
          if execution > available {
            Err(CapacityExceeded)
          } else {
            Ok(())
          }
        }),
      },
    }
    let result = journal.record_effect_row_dispatch_with_operations(
      claim,
      locator,
      key,
      basis,
      () => true,
      () => 1001L,
      Some(operations),
      file_store_response=Some(extent),
    )
    assert_eq(matches, 1)
    assert_true(before_begin)
    if short {
      assert_true(result is Err(CapacityExceeded))
      let actual = database.read("client_runs", scope).unwrap()
      let custody = database.read("client_effect_custody", scope).unwrap()
      assert_eq((actual.revision, actual.body), (run.revision, run.body))
      assert_eq(
        (custody.revision, custody.body),
        (witness.revision, witness.body),
      )
      assert_true(
        database.scan_after(effect_ledger_entry_table, "")
        is Err(@sqlite.NotFound),
      )
    } else {
      guard result is Ok(DispatchRecorded(dispatch)) else {
        fail("pre-funded live dispatch missing")
      }
      let cid = dispatch.dispatching.cid
      assert_eq(dispatch.funded_file_store_dispatch_cid(), Some(cid))
      assert_true(
        database.read("client_effect_response_meta", cid)
        is Err(@sqlite.NotFound),
      )
      assert_true(
        database.read("client_effect_response_bytes", cid)
        is Err(@sqlite.NotFound),
      )
      let restored = journal
        .restore_effect_row_observation(request, locator, () => true)
        .unwrap()
        .unwrap()
      assert_eq(restored.dispatching.cid, cid)
      assert_eq(restored.funded_file_store_dispatch_cid(), None)
      assert_true(
        journal.effect_resume_fence_with_operations(
          claim,
          () => true,
          () => 1002L,
          Some(operations),
          file_store_dispatch=Some(dispatch),
        )
        is Ok(Current),
      )
      assert_true(
        journal.effect_resume_fence_with_operations(
          claim,
          () => true,
          () => 1002L,
          Some(operations),
          file_store_dispatch=Some(restored),
        )
        is Ok(Stale),
      )
      assert_true(
        journal.effect_resume_fence_with_operations(
          claim,
          () => true,
          () => 1101L,
          Some(operations),
          file_store_dispatch=Some(dispatch),
        )
        is Ok(Stale),
      )
      // A possible outcome uses the same scoped Journal and one successor.
      // It stops this same dispatch from reaching another send after reopen.
      let unknown = journal
        .record_effect_row_unknown_with_operations(dispatch, Some(operations))
        .unwrap()
      assert_eq(@effect.effect_ledger_entry_state_code(unknown), 5)
      assert_eq(
        journal
        .record_effect_row_unknown_with_operations(dispatch, Some(operations))
        .unwrap().cid,
        unknown.cid,
      )
      assert_true(
        journal.effect_resume_fence_with_operations(
          claim,
          () => true,
          () => 1003L,
          Some(operations),
          file_store_dispatch=Some(dispatch),
        )
        is Ok(SettlementOnly),
      )
      assert_true(
        journal.record_effect_row_dispatch_with_operations(
          claim,
          locator,
          key,
          basis,
          () => true,
          () => 1003L,
          Some(operations),
          file_store_response=Some(extent),
        )
        is Ok(OriginalRowRetained(_)),
      )
    }
  }
  database.close_checked().unwrap()
}

///|
test "Native Effect dispatch keeps its exact Submission through acknowledged COMMIT" {
  let name = "submitted-effect-custody-dispatch"
  let (database, journal, authority, reference) = submitted_test_setup(name)
  let (intent, preparation, request, compiled, definition) = submitted_run_test_input(
    reference, "checkpoint-run",
  )
  let scope = "sha256:" + "a".repeat(64)
  journal
  .record_submitted_intent(authority, reference, intent, scope, true, 1001.0)
  .unwrap()
  |> ignore
  journal
  .accept_submitted_run(
    authority, reference, preparation, request, compiled, definition, scope, true,
    1002.0,
  )
  .unwrap()
  |> ignore
  journal.reserve_dispatch(request, true).unwrap() |> ignore
  assert_true(journal.claim_physical_start(request, true).unwrap())
  guard journal.lookup(request, true) is Ok(Retained(before)) else {
    fail("original Run missing")
  }
  let artifact = checkpoint_test_artifact(definition)
  let payload = @utf8.encode(artifact.wire)
  database
  .insert("test_checkpoint_artifacts", artifact.checkpoint_cid, payload)
  .unwrap()
  |> ignore
  let persisted = @checkpoint.confirm_checkpoint_persisted(
    artifact,
    @utf8.decode(
      database
      .read("test_checkpoint_artifacts", artifact.checkpoint_cid)
      .unwrap().body,
    ),
  ).unwrap()
  journal
  .wait_checkpoint(
    request,
    compiled,
    persisted,
    before.revision,
    resume_test_binding(),
    [],
    "2026-10-10T00:00:30.000Z",
    () => true,
  )
  .unwrap()
  |> ignore
  assert_true(
    checkpoint_test_resolve(journal, request, "APPROVE", () => true, () => {
      "2026-10-10T00:02:00.000Z"
    })
    is Ok(_),
  )
  let claim = effect_row_test_claim(journal, request)
  let calls : Array[String] = []
  let operations = journal_test_operation_access(database, calls)
  let reads = Some(operations.reads)
  let run_key = @host.client_request_scope_cid(request)
  let dispatch = (row, access) => {
    let (locator, key, basis) = effect_row_test_binding(request, row~)
    journal.record_effect_row_dispatch_with_operations(
      claim,
      locator,
      key,
      basis,
      () => true,
      () => 1001L,
      Some(access),
    )
  }
  journal.operation_active = true
  let (submission, first) = journal
    .retained_submission_with_run(reference, reads~)
    .unwrap()
    .unwrap()
  assert_true(dispatch("row-1", operations) is Ok(DispatchRecorded(_)))
  let (original, stale) = journal.operation_submission.unwrap()
  assert_true(physical_equal(submission, original) && stale is None)
  calls.clear()
  let (original, current) = journal
    .retained_submission_with_run(reference, reads~)
    .unwrap()
    .unwrap()
  let current = current.unwrap()
  assert_true(physical_equal(submission, original))
  assert_eq(current.revision, first.unwrap().revision + 1L)
  assert_true(calls.contains("read:client_runs:" + run_key))
  assert_false(
    calls.contains("read:client_submitted_intents:" + reference.request_id),
  )
  let compare_exchange : NativeClientJournalOperationAccess = {
    ..operations,
    compare_exchange: (table, key, revision, body) => {
      if table == "client_runs" {
        Err(@sqlite.Busy)
      } else {
        (operations.compare_exchange)(table, key, revision, body)
      }
    },
  }
  calls.clear()
  assert_true(
    dispatch("row-2", compare_exchange) is Err(Physical(@sqlite.Busy)),
  )
  assert_true(
    calls.contains("compare_exchange:client_effect_custody:" + run_key),
  )
  assert_true(
    calls.contains("rollback") && journal.operation_submission is None,
  )
  let (readmitted, unchanged) = journal
    .retained_submission_with_run(reference, reads~)
    .unwrap()
    .unwrap()
  assert_false(physical_equal(readmitted, submission))
  assert_eq(unchanged.unwrap().revision, current.revision)
  submitted_test_fail_commit_after(database, 0, true)
  assert_true(dispatch("row-2", operations) is Err(JournalStepFailed(_, _)))
  assert_true(journal.operation_submission is None)
  assert_true(
    journal.retained_submission_with_run(reference, reads~) is Err(Fenced),
  )
  database.close_checked().unwrap()
  let reopened = epoch_test_database(name)
  let durable = open_native_client_run_journal(reopened, 8).unwrap()
  guard durable.lookup(request, true) is Ok(Retained(saved)) else {
    fail("Run missing after lost COMMIT reply")
  }
  assert_eq(saved.revision, current.revision + 1L)
  assert_eq(saved.checkpoint.unwrap().effect_ledger.length(), 4)
  reopened.close_checked().unwrap()
  authority.crypto.close_checked().unwrap()
}

///|
test "Native companion borrows only byte-exact entries of the same observed Run" {
  let database = epoch_test_database("native-companion-byte-exact-reuse")
  let (journal, request, _) = resume_test_approved(database)
  let claim = effect_row_test_claim(journal, request)
  let access = journal_test_operation_access(database, [])
  let dispatch = row => {
    let (locator, key, basis) = effect_row_test_binding(request, row~)
    journal.record_effect_row_dispatch_with_operations(
      claim,
      locator,
      key,
      basis,
      () => true,
      () => 1001L,
      Some(access),
    )
  }
  journal.operation_active = true
  assert_true(dispatch("row-1") is Ok(DispatchRecorded(_)))
  let first = journal
    .retained(request, reads=Some(access.reads))
    .unwrap()
    .unwrap()
  let original = first.checkpoint.unwrap()
  guard dispatch("row-2") is Ok(DispatchRecorded(second)) else {
    fail("second original dispatch missing")
  }
  let current = journal
    .retained(request, reads=Some(access.reads))
    .unwrap()
    .unwrap()
  let later = current.checkpoint.unwrap()
  assert_eq(current.revision, first.revision + 1L)
  assert_eq(later.effect_ledger.length(), 4)
  assert_true(physical_equal(later.effect_ledger[0], original.effect_ledger[0]))
  assert_true(physical_equal(later.effect_ledger[1], original.effect_ledger[1]))
  assert_eq(later.effect_ledger[3].cid, second.dispatching.cid)
  assert_false(physical_equal(later.effect_ledger[3], second.dispatching))

  let entry = original.effect_ledger[1]
  let scope = @host.client_request_scope_cid(request)
  let checkpoint = original.artifact.checkpoint_cid
  let requests : Array[(Int64, Int64, Int64)] = []
  let reads = Some({
    ..access.reads,
    before_metadata_construction: Some((retained, execution, raw) => {
      requests.push((retained, execution, raw))
      if retained == 0L {
        Ok(())
      } else {
        Err(CapacityExceeded)
      }
    }),
  })
  let original_read = () => {
    read_native_client_effect_ledger_entry(
      database,
      scope,
      checkpoint,
      entry.cid,
      reads,
      admitted_entry=Some(entry),
    )
  }
  assert_true(physical_equal(original_read().unwrap(), entry))
  assert_eq(requests.length(), 1)
  assert_true(
    read_native_client_effect_ledger_entry(
      database,
      scope,
      checkpoint,
      entry.cid,
      reads,
    )
    is Err(CapacityExceeded),
  )
  assert_eq(requests.length(), 3)
  let key = native_effect_ledger_entry_key(scope, checkpoint, entry.cid)
  let row = database.read(effect_ledger_entry_table, key).unwrap()
  let superseded = database
    .compare_exchange(effect_ledger_entry_table, key, row.revision, row.body)
    .unwrap()
  assert_true(original_read() is Err(CustodyLost))
  database.begin_immediate().unwrap()
  database
  .remove_exact(effect_ledger_entry_table, key, superseded, row.body)
  .unwrap()
  database.commit().unwrap()
  assert_true(original_read() is Err(CustodyLost))
  let altered = Bytes::makei(row.body.length(), index => {
    if index == 0 {
      0x5b
    } else {
      row.body[index]
    }
  })
  assert_false(altered == row.body)
  assert_eq(
    database.insert(effect_ledger_entry_table, key, altered).unwrap(),
    0L,
  )
  assert_true(original_read() is Err(CustodyLost))
  let foreign_scope = "sha256:" + "9".repeat(64)
  let foreign_key = native_effect_ledger_entry_key(
    foreign_scope,
    checkpoint,
    entry.cid,
  )
  database.insert(effect_ledger_entry_table, foreign_key, row.body).unwrap()
  |> ignore
  assert_true(
    read_native_client_effect_ledger_entry(
      database,
      foreign_scope,
      checkpoint,
      entry.cid,
      reads,
      admitted_entry=Some(entry),
    )
    is Err(CustodyLost),
  )
  database.close_checked().unwrap()
}
