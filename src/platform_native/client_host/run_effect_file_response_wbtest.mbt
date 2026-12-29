///|
// Real original file/Journal component, with explicit fixture declarations,
// Account/current ports and Arena backing. Not the normal installed caller,
// full constructor geometry or README/Result/Saved/cleanup acceptance.
#cfg(target="native")
let file_receipt_original_version = "sha256:7ffebacc55e69ab6c975ab6c3808f478035ef93db564a0f66a80c2e643496773"

///|
test "export original Native file receipt Checkpoint signing references" {
  let (_, _, _, definition) = journal_test_run(
    "checkpoint-request", "checkpoint-run",
  )
  println(
    "ACTQL_CLIENT_CHECKPOINT " +
    receipt_test_checkpoint(definition, file=true).wire,
  )
}

///|
#cfg(target="native")
#borrow(path)
extern "C" fn file_receipt_fixture_open(path : Bytes, flags : Int32) -> Int32 = "open"

///|
#cfg(target="native")
extern "C" fn file_receipt_fixture_close(fd : Int32) -> Int32 = "close"

///|
#cfg(target="native")
fn file_receipt_fixture_work(
  directory : String,
  binding_case : Int32,
) -> Unit raise {
  let declaration = @rows.generate_row_declaration(
    "native-file-fixture",
    "fixture",
    "fixture/0.1",
    [
      {
        resource: "records",
        resource_kind: "record",
        fields: [
          { name: "id", value_type: "string", nullable: false, },
          { name: "value", value_type: "number", nullable: false, },
        ],
      },
    ],
    {
      max_bytes: 1000000,
      max_nodes: 100000,
      max_depth: 100,
      max_views: 1,
      max_fields: 2,
    },
  ).unwrap()
  let provider = @row_file.prepare_native_relation_file_provider(
    declaration,
    {
      directory,
      name: "original.json",
      resource: "records",
      items_path: ["items"],
      key_path: None,
      primary_identity: "id",
    },
    {
      page: { max_bytes: 4096, max_nodes: 128, max_depth: 8, max_rows: 1, },
      max_work: 1000000,
      chunk_bytes: 32,
      diagnostic_ceiling: 256,
    },
  ).unwrap()
  let sqlite_path = @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY").unwrap_or_else(() => {
      abort("file SQLite path")
    },
  )
  let library = @sqlite.load_library(sqlite_path).unwrap_or_else(() => {
    abort("file SQLite library")
  })
  let original_database = library
    .open_database(directory + "/client-file-receipt.sqlite3", 65536L)
    .unwrap_or_else(() => abort("file SQLite database"))
  let calls : Array[String] = []
  let measured = binding_case == 0 || binding_case == 3
  let response_prefix = if binding_case == 3 { 8 } else { 0 }
  let routed = if measured {
    Some({
      ..journal_test_operation_access(original_database, calls),
      construction: OriginalConstruction((_, _, _) => {
        calls.push("construct")
        Ok(())
      }),
    })
  } else {
    None
  }
  let (database, journal, dispatch, preview, locator, key, basis) = receipt_test_dispatch(
    "client-file-receipt",
    file=true,
    original_database=Some(original_database),
    response_prefix~,
    operations=routed,
  )
  let access = routed.unwrap_or_else(() => standalone_journal_access(database))
  let limits = native_client_effect_storage_profile.receipt
  let installation = @publication.effect_preview_member_source_binding_cid(
    preview, 0,
  ).unwrap()
  let target = @publication.effect_file_target_cid(
    installation,
    directory,
    "original.json",
    "records",
    "\"row-1\"",
    limits.max_wire_bytes,
    limits.max_nodes,
    limits.max_depth,
  ).unwrap()
  guard journal.lookup(dispatch.request, true) is Ok(Retained(record)) else {
    fail("Run missing")
  }
  let operation = @publication.prepare_effect_file_operation(
    preview,
    0,
    0,
    installation,
    target,
    basis.canonical_request_cid,
    dispatch.dispatching.cid,
    @host.client_request_authority_scope_cid(dispatch.request),
    FileResolution(record.checkpoint.unwrap().resolution_cid.unwrap()),
    file_receipt_original_version,
  ).unwrap()
  // The actual durable dispatch above precedes this original physical child.
  let child = @row_file.prepare_native_relation_file_target_io(
    provider,
    ["value"],
    "row-1",
    update=Some(
      (file_receipt_original_version, "{\"value\":9}", "original-stage"),
    ),
  ).unwrap()
  assert_true(child.replacement_acknowledgment() is None)
  let mut complete = false
  for _ in 0..<100 {
    if child.advance().unwrap() {
      complete = true
      break
    }
  }
  assert_true(complete)
  let ack = child.replacement_acknowledgment().unwrap()
  assert_true(child.close().unwrap())
  assert_true(child.advance() is Err(_))
  let outcome = "{\"result\":{\"id\":\"row-1\"},\"state\":\"applied\"}"
  if binding_case == 1 {
    let (foreign, foreign_key) = receipt_test_preview(
      run_identity="sha256:" + "9".repeat(64),
      file=true,
    )
    assert_eq(
      @publication.effect_preview_semantic_identity(foreign),
      @publication.effect_preview_semantic_identity(preview),
    )
    assert_eq(foreign_key.cid, key.cid)
    assert_true(
      @publication.effect_preview_run_identity(foreign) !=
      @publication.effect_preview_run_identity(preview),
    )
    let observed = match
      journal.record_effect_file_response_with_operations(
        dispatch,
        foreign,
        0,
        0,
        locator,
        key,
        operation,
        ack,
        outcome,
        () => true,
        4096,
        standalone_journal_access(journal.database),
      ) {
      Err(Checkpoint(InvalidMaterial)) => -1
      Err(_) => -2
      Ok(_) => 1
    }
    // A typed refusal is required BEFORE either immutable response row exists.
    assert_eq(observed, -1)
    assert_true(
      database.read("client_effect_response_meta", dispatch.dispatching.cid)
      is Err(@sqlite.NotFound),
    )
    assert_true(
      database.read("client_effect_response_bytes", dispatch.dispatching.cid)
      is Err(@sqlite.NotFound),
    )
    assert_true(journal.lookup(dispatch.request, true) is Ok(Retained(_)))
    database.close_checked().unwrap()
    return
  }
  if binding_case == 2 {
    let (other_locator, other_key, _) = effect_row_test_binding(
      dispatch.request,
      row="row-2",
      preview=@publication.effect_preview_semantic_identity(preview),
    )
    for
      (selected_locator, selected_key) in [
        (other_locator, key),
        (locator, other_key),
        (other_locator, other_key),
      ] {
      assert_true(
        journal.record_effect_file_response_with_operations(
          dispatch,
          preview,
          0,
          0,
          selected_locator,
          selected_key,
          operation,
          ack,
          outcome,
          () => true,
          4096,
          standalone_journal_access(journal.database),
        )
        is Err(Checkpoint(InvalidMaterial)),
      )
      assert_true(
        database.read("client_effect_response_meta", dispatch.dispatching.cid)
        is Err(@sqlite.NotFound),
      )
      assert_true(
        database.read("client_effect_response_bytes", dispatch.dispatching.cid)
        is Err(@sqlite.NotFound),
      )
      assert_true(journal.lookup(dispatch.request, true) is Ok(Retained(_)))
    }
    // Rejected foreign associations have not poisoned the correct original.
    journal
    .record_effect_file_response_with_operations(
      dispatch,
      preview,
      0,
      0,
      locator,
      key,
      operation,
      ack,
      outcome,
      () => true,
      4096,
      standalone_journal_access(journal.database),
    )
    .unwrap()
    assert_true(
      read_client_effect_response_record(
        database,
        dispatch.request,
        dispatch.dispatching.cid,
      ).unwrap()
      is Some(_),
    )
    database.close_checked().unwrap()
    return
  }
  // Neither a missing current Read nor another Resolution can store this ACK.
  assert_true(
    journal.record_effect_file_response_with_operations(
      dispatch,
      preview,
      0,
      0,
      locator,
      key,
      operation,
      ack,
      outcome,
      () => false,
      4096,
      standalone_journal_access(journal.database),
    )
    is Err(AuthorizationDenied),
  )
  let foreign = @publication.prepare_effect_file_operation(
    preview,
    0,
    0,
    installation,
    target,
    basis.canonical_request_cid,
    dispatch.dispatching.cid,
    @host.client_request_authority_scope_cid(dispatch.request),
    FileResolution("sha256:" + "0".repeat(64)),
    file_receipt_original_version,
  ).unwrap()
  assert_true(
    journal.record_effect_file_response_with_operations(
      dispatch,
      preview,
      0,
      0,
      locator,
      key,
      foreign,
      ack,
      outcome,
      () => true,
      4096,
      standalone_journal_access(journal.database),
    )
    is Err(CustodyLost),
  )
  let scope = @host.client_request_scope_cid(dispatch.request)
  let before_run = database.read("client_runs", scope).unwrap()
  let before_witness = database.read("client_effect_custody", scope).unwrap()
  if binding_case == 3 {
    // Refuse the body only after both rows were written in the original
    // transaction. A witness for an unobserved pair must never survive.
    let staged_body = Ref(false)
    let missing_body = {
      ..access,
      insert: (table, key, bytes) => {
        (access.insert)(table, key, bytes).map(revision => {
          if table == "client_effect_response_bytes" {
            staged_body.val = true
          }
          revision
        })
      },
      reads: {
        ..access.reads,
        read_bounded: (table, key, limit) => {
          if staged_body.val && table == "client_effect_response_bytes" {
            Err(@sqlite.NotFound)
          } else {
            (access.reads.read_bounded)(table, key, limit)
          }
        },
      },
    }
    assert_true(
      journal.record_effect_file_response_with_operations(
        dispatch,
        preview,
        0,
        0,
        locator,
        key,
        operation,
        ack,
        outcome,
        () => true,
        4096,
        missing_body,
      )
      is Err(CustodyLost),
    )
    assert_true(staged_body.val)
    for table in ["client_effect_response_meta", "client_effect_response_bytes"] {
      assert_true(
        database.read(table, dispatch.dispatching.cid) is Err(@sqlite.NotFound),
      )
    }
    let run = database.read("client_runs", scope).unwrap()
    let witness = database.read("client_effect_custody", scope).unwrap()
    assert_eq(run.revision, before_run.revision)
    assert_eq(run.body, before_run.body)
    assert_eq(witness.revision, before_witness.revision)
    assert_eq(witness.body, before_witness.body)
    assert_true(dispatch.ledger_tip.val is None)
  }
  if measured {
    // Isolate the hot ACK cost from the first admission or the deliberate
    // rollback above. The loan must retain the original physical witness.
    journal
    .with_effect_ledger_write(
      dispatch.ledger_tip,
      dispatch.dispatching.logical_item_locator_cid,
      access,
      write => {
        journal
        .require_effect_dispatch_locked(
          dispatch,
          reads=Some(access.reads),
          ledger_write=Some(write),
        )
        .map(_ => ())
      },
    )
    .unwrap()
  }
  let first_ack_call = calls.length()
  journal
  .record_effect_file_response_with_operations(
    dispatch,
    preview,
    0,
    0,
    locator,
    key,
    operation,
    ack,
    outcome,
    () => true,
    4096,
    access,
  )
  .unwrap()
  journal
  .record_effect_file_response_with_operations(
    dispatch,
    preview,
    0,
    0,
    locator,
    key,
    operation,
    ack,
    outcome,
    () => true,
    4096,
    access,
  )
  .unwrap()
  if measured {
    let selected_read = "read-bounded:client_effect_response_meta:" +
      dispatch.dispatching.cid
    let historical_responses = calls[first_ack_call:]
      .iter()
      .filter(call => {
        call.has_prefix("read-bounded:client_effect_response_meta:") &&
        call != selected_read
      })
      .count()
    assert_eq(historical_responses, 0)
    println(
      "local ACK rows=\{response_prefix + 1} historical response reads=\{historical_responses}",
    )
  }
  let acknowledged = database.read("client_runs", scope).unwrap()
  let witness = database.read("client_effect_custody", scope).unwrap()
  assert_eq(acknowledged.revision, before_run.revision + 1L)
  assert_eq(witness.revision, before_witness.revision + 1L)
  let restored = journal.lookup(dispatch.request, true).unwrap()
  guard restored is Retained(record) else { fail("missing acknowledged Run") }
  let expected = effect_ledger_custody_with_responses(database, record).unwrap()
  assert_eq(witness.body, expected.0)
  assert_eq(witness.revision, expected.1)
  // The HTTP facade cannot invent a status or credential use for this record.
  assert_true(
    journal.effect_row_response(dispatch, () => true, 4096)
    is Err(Checkpoint(InvalidMaterial)),
  )
  if binding_case != 3 {
    journal.record_effect_row_unknown(dispatch).unwrap() |> ignore
  }
  assert_true(
    journal.record_effect_row_receipt_with_operations(
      dispatch,
      preview,
      0,
      0,
      locator,
      key,
      basis.canonical_request_cid,
      "{\"result\":{},\"state\":\"applied\"}",
      () => true,
      4096,
      access,
    )
    is Err(_),
  )
  if binding_case == 3 {
    let run_key = @host.client_request_scope_cid(dispatch.request)
    let before = database.read("client_runs", run_key).unwrap()
    let before_custody = database
      .read("client_effect_custody", run_key)
      .unwrap()
    let refused_receipt : Ref[String?] = Ref(None)
    let refuses_receipt = {
      ..access,
      insert: (table, receipt_key, body) => {
        if table == "client_effect_row_receipt" {
          refused_receipt.val = Some(receipt_key)
          Err(@sqlite.Collision)
        } else {
          (access.insert)(table, receipt_key, body)
        }
      },
    }
    let failed_write_start = calls.length()
    assert_true(
      journal.record_effect_row_receipt_with_operations(
        dispatch,
        preview,
        0,
        0,
        locator,
        key,
        basis.canonical_request_cid,
        outcome,
        () => true,
        4096,
        refuses_receipt,
      )
      is Err(Physical(@sqlite.Collision)),
    )
    assert_true(
      database.read("client_effect_row_receipt", refused_receipt.val.unwrap())
      is Err(@sqlite.NotFound),
    )
    let after = database.read("client_runs", run_key).unwrap()
    let after_custody = database.read("client_effect_custody", run_key).unwrap()
    assert_eq((after.revision, after.body), (before.revision, before.body))
    assert_eq(
      (after_custody.revision, after_custody.body),
      (before_custody.revision, before_custody.body),
    )
    assert_false(
      calls[failed_write_start:]
      .iter()
      .any(call => call == "commit" || call.has_prefix("compare_exchange:")),
    )
  }
  let receipt_write_start = calls.length()
  let (receipt, terminal) = journal
    .record_effect_row_receipt_with_operations(
      dispatch,
      preview,
      0,
      0,
      locator,
      key,
      basis.canonical_request_cid,
      outcome,
      () => true,
      4096,
      access,
    )
    .unwrap()
  assert_eq(@effect.effect_ledger_entry_state_code(terminal), 2)
  let (saved, head) = journal
    .effect_row_receipt(
      dispatch,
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
  assert_eq(
    @publication.publication_contract_identity(saved),
    @publication.publication_contract_identity(receipt),
  )
  assert_eq(head.cid, terminal.cid)
  let saved_response = read_client_effect_response_record(
      database,
      dispatch.request,
      dispatch.dispatching.cid,
    )
    .unwrap()
    .unwrap()
  assert_eq(saved_response.body, ack.replacement())
  assert_true(saved_response.protocol is @host.FileOriginal(_))
  if binding_case == 3 {
    assert_true(calls.contains("construct"))
    for table in ["client_effect_custody", "client_effect_row_receipt"] {
      assert_true(calls.any(value => value.has_prefix("read:" + table + ":")))
    }
    for table in ["client_effect_response_meta", "client_effect_response_bytes"] {
      assert_true(
        calls.any(value => value.has_prefix("read-bounded:" + table + ":")),
      )
    }
    assert_true(
      calls.any(value => value.has_prefix("insert:client_effect_response_meta:")),
    )
    assert_true(
      calls.any(value => {
        value.has_prefix("insert:client_effect_response_bytes:")
      }),
    )
    let written = Array::from_iter(
      calls[receipt_write_start:]
      .iter()
      .filter(call => {
        call.has_prefix("insert:client_effect_row_receipt:") ||
        call.has_prefix("compare_exchange:client_effect_custody:") ||
        call.has_prefix("compare_exchange:client_runs:") ||
        call == "commit"
      }),
    )
    let receipt_cid = @publication.publication_contract_identity(receipt)
    let run_key = @host.client_request_scope_cid(dispatch.request)
    assert_eq(written, [
      "insert:client_effect_row_receipt:" + receipt_cid,
      "compare_exchange:client_effect_custody:" + run_key,
      "compare_exchange:client_runs:" + run_key,
      "commit",
    ])
    assert_true(calls.contains("begin"))
    assert_true(calls.contains("commit"))
  }
  // Losing both rows cannot turn the recorded physical outcome back to unsent.
  // Exact retirement requires an original transaction, even for this fixture.
  database
  .begin_immediate()
  .unwrap_or_else(() => abort("file custody-loss transaction"))
  database
  .remove_exact(
    "client_effect_response_meta",
    dispatch.dispatching.cid,
    0L,
    saved_response.metadata,
  )
  .unwrap()
  database
  .remove_exact(
    "client_effect_response_bytes",
    dispatch.dispatching.cid,
    0L,
    saved_response.body,
  )
  .unwrap()
  database.commit().unwrap_or_else(() => abort("file custody-loss commit"))
  assert_true(journal.lookup(dispatch.request, true) is Err(CustodyLost))
  database.close_checked().unwrap()
}

///|
#cfg(target="native")
fn file_receipt_fixture_physical(binding_case : Int32) -> Unit raise {
  let directory = @env.get_env_var("ACTQL_TEST_NATIVE_FILE_RECEIPT_ROOT").unwrap()
  let path = @utf8.encode(directory + "/backing\u{0000}")
  let descriptor = file_receipt_fixture_open(path, 2)
  assert_true(descriptor >= 0)
  let parent_bytes = 384L * 1024L * 1024L
  let arena = @arena.prepare_installed_arena_host(
    "0123456789012345678901234567890123456789",
    Bytes::make(32, 17),
    1L,
    parent_bytes,
    {
      planning_work: 20,
      attempts: 8,
      holdings: 4,
      transfer_bytes: 65536L,
      retained_bytes: 0L,
      execution_bytes: parent_bytes,
    },
    65536L,
  ).unwrap()
  arena.acquire_fd(descriptor).unwrap()
  let backing = arena.borrow_backing().unwrap()
  arena.enter_backing_borrow_scope(backing).unwrap()
  let domain = match
    arena
    .prepare_domain(backing, descriptor, 256L * 1024L * 1024L, {
      planning_work: 8,
      attempts: 4,
      holdings: 2,
      transfer_bytes: 16384L,
      retained_bytes: 16L * 1024L * 1024L,
      execution_bytes: 64L * 1024L * 1024L,
    })
    .unwrap() {
    @arena.PreparedDomain(value) => value
    _ => fail("file receipt fixture domain refused")
  }
  arena.transfer_domain(domain).unwrap()
  arena.leave_backing_borrow_scope(backing).unwrap()
  arena.return_backing_borrow(backing).unwrap()
  arena.prepare_domain_read(domain).unwrap()
  let execution = match
    arena.prepare_domain_retained_execution(domain).unwrap() {
    @arena.ReadyRetainedExecution(value) => value
    _ => fail("file receipt fixture execution partial")
  }
  arena.enter_domain_retained_execution(execution).unwrap()
  file_receipt_fixture_work(directory, binding_case)
  arena.leave_domain_retained_execution(execution).unwrap()
  arena.close_domain_retained_execution(execution).unwrap()
  arena.close_domain_after_owner_ack(domain).unwrap()
  arena.try_close().unwrap()
  assert_eq(file_receipt_fixture_close(descriptor), 0)
}

///|
#cfg(target="native")
test "Native file ACK and exact bytes settle the same dispatch without HTTP or resend" {
  file_receipt_fixture_physical(0)
}

///|
#cfg(target="native")
test "Native file response refuses foreign Run before retaining either row" {
  file_receipt_fixture_physical(1)
}

///|
#cfg(target="native")
test "Native file response refuses foreign row locator and key before retaining either row" {
  file_receipt_fixture_physical(2)
}

///|
#cfg(target="native")
test "Native original operations carry claim dispatch actual file ACK and receipt through one SQLite" {
  file_receipt_fixture_physical(3)
}
