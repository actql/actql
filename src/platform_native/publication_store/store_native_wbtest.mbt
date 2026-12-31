///|
#borrow(root)
extern "C" fn test_fail_root_sync(
  root : @filesystem.Root,
  failures : Int32,
) -> Unit = "actql_native_filesystem_test_fail_root_sync"

///|
fn native_payload_cid(label : String) -> String {
  "sha256:" + @sha.hex(@utf8.encode(label))
}

///|
fn native_payload_request(
  authority : String,
  token : String,
  max_bytes : Int64,
  row_count~ : Int64 = 2L,
) -> @payload.PublicationPayloadRequest {
  @payload.prepare_publication_payload_request(
    authority,
    native_payload_cid(token + "-attempt"),
    native_payload_cid(token + "-material"),
    native_payload_cid(token + "-definition"),
    native_payload_cid(token + "-relation"),
    native_payload_cid(token + "-schema"),
    native_payload_cid(token + "-ordering"),
    native_payload_cid(token + "-codec"),
    max_bytes,
    row_count,
  ).unwrap()
}

///|
fn native_contract(
  name : String,
  body : String,
) -> @publication.PublicationContract {
  @publication.seal_publication_contract(name, body, 65536, 512, 16).unwrap()
}

///|
fn open_native_delivery_for_test(
  store : Store,
  material : String,
  format : String,
  schema_wire : String,
  fields : Array[String],
  chunk_bytes : Int32,
  row_bytes : Int32,
  schema : @publication.CommittedPublicationLimits,
  delivery_bytes : Int64,
) -> Result[PayloadDelivery, NativePublicationStoreIssue] {
  store.with_read(read => {
    store.open_payload_delivery_in_scope(
      read,
      material,
      format,
      schema_wire,
      fields,
      chunk_bytes,
      @publication.durable_result_row_limits(row_bytes, schema.depth),
      schema,
      delivery_bytes,
    )
  })
}

///|
fn open_native_confirmed_delivery_for_test(
  store : Store,
  material : String,
  format : String,
  schema_wire : String,
  fields : Array[String],
  chunk_bytes : Int32,
  row_bytes : Int32,
  schema : @publication.CommittedPublicationLimits,
  delivery_bytes : Int64,
) -> Result[ConfirmedPayloadDelivery, NativePublicationStoreIssue] {
  store.with_read(read => {
    store.open_confirmed_payload_delivery_in_scope(
      read, material, format, schema_wire, fields, chunk_bytes, row_bytes, schema,
      delivery_bytes,
    )
  })
}

///|
// These fixtures start below Result admission. The delivery state still
// borrows the physical Store Read and cleanup scopes used by ResultDelivery.
fn PayloadDelivery::next_for_test(
  self : PayloadDelivery,
  chunk_bytes : Int32,
) -> Result[NativePublicationDeliveryChunk, NativePublicationStoreIssue] {
  self.reader.store.with_read(_ => self.next_in_scope(chunk_bytes))
}

///|
fn PayloadDelivery::finish_for_test(
  self : PayloadDelivery,
) -> Result[NativePublicationDeliverySummary, NativePublicationStoreIssue] {
  self.reader.store.with_read(_ => self.finish_in_scope())
}

///|
fn ConfirmedPayloadDelivery::confirm_sink_for_test(
  self : ConfirmedPayloadDelivery,
) -> Result[NativePublicationDeliverySummary, NativePublicationStoreIssue] {
  self.source.reader.store.with_read(_ => self.confirm_sink_finished_in_scope())
}

///|
fn ConfirmedPayloadDelivery::return_for_test(
  self : ConfirmedPayloadDelivery,
) -> Result[Unit, NativePublicationStoreIssue] {
  self.source.reader.store.with_write(
    _ => self.close_in_scope(),
    physical_cleanup=true,
    cleanup_work=true,
  )
}

///|
fn native_delivery_all(
  stream : PayloadDelivery,
  chunk_bytes : Int32,
) -> (String, NativePublicationDeliverySummary) {
  let output : Array[Byte] = []
  while true {
    let chunk = stream.next_for_test(chunk_bytes).unwrap()
    for byte in chunk.bytes {
      output.push(byte)
    }
    if chunk.eof {
      break
    }
  }
  let summary = stream.finish_for_test().unwrap()
  (@utf8.decode_lossy(Bytes::from_array(output)), summary)
}

///|
fn native_payload_test_location(
  label : String,
) -> (String, @sqlite.Library, String)? {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY")
    is Some(library_path) else {
    return None
  }
  // The full Core caller deliberately leaves the optional shared Store root
  // unset. Its actual private SQLite namespace also owns these per-case roots;
  // selecting it here must not activate other packages' shared-root fixtures.
  let selected_root = match @env.get_env_var("ACTQL_TEST_NATIVE_STORE_ROOT") {
    Some(root) => Some(root)
    None => @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_ROOT")
  }
  guard selected_root is Some(root) else { return None }
  let token = label + "-" + @env.now().to_string()
  let authority = native_payload_cid(token + "-authority")
  let library = @sqlite.load_library(library_path).unwrap()
  // Independent cases own independent durable capacity. Reopen tests retain
  // this exact selected path instead of reopening the invocation parent.
  let parent = @filesystem.open_root(root).unwrap()
  parent.create_directory(token).unwrap() |> ignore
  parent.close().unwrap()
  let selected = root + "/" + token
  Some((authority, library, selected))
}

///|
fn native_payload_fixture(
  label : String,
  capacity_bytes : Int64,
  max_record_bytes~ : Int64 = 65536L,
) -> (Store, String, @sqlite.Library, String)? {
  guard native_payload_test_location(label)
    is Some((authority, library, selected)) else {
    return None
  }
  let store = open_store(
    library, selected, authority, capacity_bytes, 8L, max_record_bytes,
  ).unwrap()
  Some((store, authority, library, selected))
}

///|
test "native publication Store refuses old and unidentified roots without writes" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY")
    is Some(library_path) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_LEGACY_STORE_ROOT")
    is Some(legacy_root) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_UNKNOWN_STORE_ROOT")
    is Some(unknown_root) else {
    return
  }
  let library = @sqlite.load_library(library_path).unwrap()
  let authority = native_payload_cid("format-test-authority")
  guard open_store(library, legacy_root, authority, 64L, 8L, 65536L)
    is Err(UnknownStoreFormat(path)) &&
    path == legacy_root else {
    fail("legacy Store root was accepted or relabeled")
  }
  guard open_store(library, unknown_root, authority, 64L, 8L, 65536L)
    is Err(UnknownStoreFormat(path)) &&
    path == unknown_root else {
    fail("unidentified Store root was accepted or relabeled")
  }
}

///|
test "native publication payload streams, verifies and reclaims exactly" {
  guard native_payload_fixture("stream", 16L) is Some((store, authority, _, _)) else {
    return
  }
  let request = native_payload_request(authority, @env.now().to_string(), 16L)
  assert_true(store.reconcile_payload(request).unwrap() is None)
  let writer = store.begin_payload(request).unwrap()
  writer.append(b"abc").unwrap()
  writer.append(b"def").unwrap()
  let info = writer.seal().unwrap()
  guard store
    .with_read(store_read => recorded_allocation(store_read, request))
    .unwrap()
    is Some({ name, identity: Some(identity), }) else {
    fail("sealed payload has no owned allocation")
  }
  assert_eq(store.root.inspect_directory(name).unwrap(), Some(identity))
  guard store.reconcile_payload(request).unwrap() is Some(reconciled) else {
    fail("sealed payload was not reconciled")
  }
  assert_eq(reconciled.physical_digest, info.physical_digest)
  assert_eq(reconciled.generation, info.generation)
  assert_eq(info.generation.size, 6L)
  assert_eq(info.row_count, 2L)
  let usage = store.capacity_usage().unwrap()
  assert_eq(usage.reserved_bytes, 16L)
  assert_eq(usage.reserved_objects, 1L)
  let reader = store.open_payload_reader(info.material_generation_cid).unwrap()
  assert_true(
    store.reclaim_payload(info.material_generation_cid) is Err(ReaderBusy),
  )
  assert_eq(reader.next(2).unwrap().bytes, b"ab")
  assert_eq(reader.next(4).unwrap().bytes, b"cdef")
  assert_true(reader.next(4).unwrap().eof)
  reader.finish().unwrap()
  store.reclaim_payload(info.material_generation_cid).unwrap()
  assert_eq(store.root.inspect_directory(name).unwrap(), None)
  let released = store.capacity_usage().unwrap()
  assert_eq(released.reserved_bytes, 0L)
  assert_eq(released.reserved_objects, 0L)
  assert_true(store.close().unwrap())
}

///|
extern "C" fn payload_writer_counter(tag : Int32) -> Int64 = "actql_native_timing_counter_value"

///|
test "native publication writes a fragmented Result with the existing custody checks" {
  let measured = @env.get_env_var("ACTQL_NATIVE_TIMINGS") == Some("1")
  guard native_payload_fixture("fragmented-result", 16L)
    is Some((store, authority, _, _)) else {
    if measured {
      fail("Native Store fixture is required for the writer counters")
    }
    return
  }
  // The same SELECT 19 AS id Result bytes as the configured Node Local case.
  let bytes = b"[{\"id\":19}]"
  let request = native_payload_request(
    authority,
    "fragmented-result",
    11L,
    row_count=1L,
  )
  let writer = store.begin_payload(request).unwrap()
  let counters = [
    PUBLICATION_STORE_CURRENT_COUNT,
    PUBLICATION_STORE_SCOPE_COUNT,
    2,
    1,
  ]
  let before = counters.map(payload_writer_counter)
  let chunks = [b"[{\"id\":19}"].iter()
  writer
  .append_stream(() => Ok(chunks.next()), () => (Ok(b"]") : Result[Bytes, Unit]))
  .unwrap()
  .unwrap()
  if measured {
    assert_true(before.all(count => count >= 0L))
    // A query must step even if a previous operation prepared its statement.
    let after = counters.map(payload_writer_counter)
    assert_eq(after.mapi((index, count) => count - before[index]), [
      1L, 0L, 0L, 0L,
    ])
  }
  let selected = writer.seal().unwrap()
  assert_eq(selected.generation.size, 11L)
  assert_eq(selected.row_count, 1L)
  assert_eq(selected.physical_digest, "sha256:" + @sha.hex(bytes))
  let reader = store
    .open_payload_reader(selected.material_generation_cid)
    .unwrap()
  assert_eq(reader.next(16).unwrap().bytes, bytes)
  assert_true(reader.next(16).unwrap().eof)
  reader.finish().unwrap()
  store.reclaim_payload(selected.material_generation_cid).unwrap()
  assert_true(store.close().unwrap())
}

///|
test "reads a fragmented Result with the existing custody checks" {
  let measured = @env.get_env_var("ACTQL_NATIVE_TIMINGS") == Some("1")
  guard native_payload_fixture("fragmented-result-read", 16L)
    is Some((store, authority, _, _)) else {
    if measured {
      fail("Native Store fixture is required for the reader counters")
    }
    return
  }
  let bytes = b"[{\"id\":19}]"
  let writer = store
    .begin_payload(
      native_payload_request(
        authority,
        "fragmented-result-read",
        11L,
        row_count=1L,
      ),
    )
    .unwrap()
  writer.append(bytes).unwrap()
  let selected = writer.seal().unwrap()
  let reader = store
    .open_payload_reader(selected.material_generation_cid)
    .unwrap()
  let counters = [
    PUBLICATION_STORE_CURRENT_COUNT,
    PUBLICATION_STORE_SCOPE_COUNT,
    2,
    1,
  ]
  let before = counters.map(payload_writer_counter)
  assert_eq(reader.next(4).unwrap().bytes, b"[{\"i")
  assert_eq(reader.next(4).unwrap().bytes, b"d\":1")
  assert_eq(reader.next(4).unwrap().bytes, b"9}]")
  assert_true(reader.next(4).unwrap().eof)
  reader.finish().unwrap()
  if measured {
    let after = counters.map(payload_writer_counter)
    assert_eq(after.mapi((index, count) => count - before[index]), [
      0L, 5L, 0L, 0L,
    ])
  }
  assert_eq(selected.physical_digest, "sha256:" + @sha.hex(bytes))
  let corrupt = store
    .open_inspected_payload_reader({
      ..selected,
      physical_digest: native_payload_cid("different-bytes"),
    })
    .unwrap()
  assert_eq(corrupt.next(16).unwrap().bytes, bytes)
  assert_true(corrupt.next(16).unwrap().eof)
  assert_true(corrupt.finish() is Err(DigestMismatch))
  store.reclaim_payload(selected.material_generation_cid).unwrap()
  assert_true(store.close().unwrap())
}

///|
test "native publication payload survives restart and recovers cancellation" {
  guard native_payload_fixture("restart", 32L)
    is Some((store, authority, library, root)) else {
    return
  }
  let first_request = native_payload_request(
    authority,
    "retained-" + @env.now().to_string(),
    16L,
  )
  let first = store.begin_payload(first_request).unwrap()
  let chunks = [b"re", b"tai"].iter()
  first
  .append_stream(() => Ok(chunks.next()), () => {
    (Ok(b"ned") : Result[Bytes, String])
  })
  .unwrap()
  .unwrap()
  let retained = first.seal().unwrap()
  let cancelled_request = native_payload_request(
    authority,
    "cancelled-" + @env.now().to_string(),
    16L,
  )
  let cancelled = store.begin_payload(cancelled_request).unwrap()
  let chunks = Ref(0)
  let tail_started = Ref(false)
  let stopped = cancelled
    .append_stream(
      () => {
        chunks.val += 1
        if chunks.val == 1 {
          Ok(Some(b"partial"))
        } else {
          Err("cancelled")
        }
      },
      () => {
        tail_started.val = true
        Ok(b"tail")
      },
    )
    .unwrap()
  assert_true(stopped is Err("cancelled"))
  assert_eq(chunks.val, 2)
  assert_false(tail_started.val)
  cancelled.cancel().unwrap()
  assert_true(store.close().unwrap())
  let reopened = open_store(library, root, authority, 32L, 8L, 65536L).unwrap()
  let recovery = reopened.recover().unwrap()
  assert_eq(recovery.retained, 1)
  assert_eq(recovery.reclaimed, 0)
  guard reopened.reconcile_payload(first_request).unwrap() is Some(reconciled) else {
    fail("restarted payload was not reconciled")
  }
  assert_eq(reconciled.physical_digest, retained.physical_digest)
  let reader = reopened
    .open_payload_reader(retained.material_generation_cid)
    .unwrap()
  assert_eq(reader.next(32).unwrap().bytes, b"retained")
  reader.finish().unwrap()
  reopened.reclaim_payload(retained.material_generation_cid).unwrap()
  assert_true(reopened.close().unwrap())
}

///|
test "native publication capacity rejects before payload allocation" {
  guard native_payload_fixture("capacity", 8L) is Some((store, authority, _, _)) else {
    return
  }
  let first_request = native_payload_request(
    authority,
    "capacity-a-" + @env.now().to_string(),
    8L,
  )
  let first = store.begin_payload(first_request).unwrap()
  let first_key = record_key(first_request)
  let original_row = store.database
    .read("publication_payload", first_key)
    .unwrap()
  let allocation_namespace = @payload.publication_payload_allocation_namespace()
  let original_allocation = store.database
    .read(allocation_namespace, first_key)
    .unwrap()
  let original_capacity = store.database
    .read_capacity("publication_payload", first_key)
    .unwrap()
  assert_eq(original_capacity.reserved_bytes, 8L)
  assert_eq(original_capacity.reserved_objects, 1L)
  let allocation_events = []
  store.observe_allocation(event => allocation_events.push(event))
  let second_request = native_payload_request(
    authority,
    "capacity-b-" + @env.now().to_string(),
    1L,
  )
  assert_true(
    store.begin_payload(second_request)
    is Err(Database(@sqlite.CapacityExceeded)),
  )
  let rejected_key = record_key(second_request)
  assert_true(
    store.database.read("publication_payload", rejected_key)
    is Err(@sqlite.NotFound),
  )
  assert_true(
    store.database.read_capacity("publication_payload", rejected_key)
    is Err(@sqlite.NotFound),
  )
  assert_true(
    store.database.read(allocation_namespace, rejected_key)
    is Err(@sqlite.NotFound),
  )
  assert_true(allocation_events.is_empty())
  let retained_row = store.database
    .read("publication_payload", first_key)
    .unwrap()
  assert_eq(retained_row.revision, original_row.revision)
  assert_eq(retained_row.body, original_row.body)
  let retained_allocation = store.database
    .read(allocation_namespace, first_key)
    .unwrap()
  assert_eq(retained_allocation.revision, original_allocation.revision)
  assert_eq(retained_allocation.body, original_allocation.body)
  let retained_capacity = store.database
    .read_capacity("publication_payload", first_key)
    .unwrap()
  assert_eq(retained_capacity.reserved_bytes, original_capacity.reserved_bytes)
  assert_eq(
    retained_capacity.reserved_objects,
    original_capacity.reserved_objects,
  )
  first.append(b"original").unwrap()
  first.cancel().unwrap()
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 0L)
  assert_true(store.close().unwrap())
}

///|
#borrow(database)
extern "C" fn legacy_test_payload_admission_lose_commit_reply(
  database : @legacy_handle.LegacyDatabase,
  failures : Int32,
) -> Unit = "actql_native_sqlite_test_fail_commit_reply"

///|
fn test_payload_admission_lose_commit_reply(
  database : @sqlite.Database,
  failures : Int32,
) -> Unit {
  legacy_test_payload_admission_lose_commit_reply(
    database.legacy_sqlite_original().unwrap(),
    failures,
  )
}

///|
test "native publication keeps original quota and rows after an initial COMMIT reply is lost" {
  let (store, authority, library, root) = native_payload_fixture(
    "initial-payload-commit-reply", 16L,
  ).unwrap()
  let first_request = native_payload_request(authority, "first-writer", 8L)
  let first = store.begin_payload(first_request).unwrap()
  first.append(b"original").unwrap()
  let first_key = record_key(first_request)
  let original = store.database.read("publication_payload", first_key).unwrap()
  let (generated, _) = native_generated_jsonl(authority, {
    max_bytes: 4096,
    max_nodes: 100,
    max_depth: 8,
    max_text_units: 4096,
  })
  let content = store
    .prepare_generated_content_custody(
      generated,
      native_payload_cid("unpublished-unknown-payload"),
    )
    .unwrap()
  let second_request = native_payload_request(authority, "unacknowledged", 8L)
  let second_key = record_key(second_request)
  let events : Array[String] = []
  store.observe_allocation(event => events.push(event))
  test_payload_admission_lose_commit_reply(store.database, 1)
  assert_true(store.begin_payload(second_request) is Err(Database(_)))
  guard store.payload_admission_failure is Some(Commit(failure)) else {
    fail("missing original COMMIT failure")
  }
  assert_true(failure.outcome is @sqlite.CommitUnknown)
  assert_true(failure.primary.reply is @sqlite.SqlReplyLost)
  assert_true(
    store.database.transaction_state() is Ok(@sqlite.NoActiveSqliteTransaction),
  )
  assert_true(events.is_empty())
  assert_true(store.begin_payload(second_request) is Err(CleanupPending))
  assert_true(store.inspect_payload(second_key) is Err(CleanupPending))
  assert_true(content.abandon_unpublished_generated() is Err(CleanupPending))
  assert_false(content.closed)
  assert_true(store.close() is Err(CleanupPending))
  assert_false(first.closed)
  assert_true(first.cancel() is Err(CleanupPending))
  assert_true(first.closed)
  assert_true(store.close().unwrap())
  assert_false(store.close().unwrap())
  let reopened = open_store(library, root, authority, 16L, 8L, 65536L).unwrap()
  let first = reopened.database.read("publication_payload", first_key).unwrap()
  assert_eq(first.revision, original.revision)
  assert_eq(first.body, original.body)
  let second = reopened.database
    .read("publication_payload", second_key)
    .unwrap()
  assert_eq(second.revision, 0L)
  let retained = @payload.admit_durable_publication_payload_record(second.body).unwrap()
  assert_eq(
    @payload.durable_publication_payload_record_material_identity(retained),
    second_key,
  )
  assert_true(
    reopened.database.read(
      @payload.publication_payload_allocation_namespace(),
      second_key,
    )
    is Err(@sqlite.NotFound),
  )
  assert_eq(reopened.capacity_usage().unwrap().reserved_bytes, 16L)
  assert_eq(reopened.capacity_usage().unwrap().reserved_objects, 2L)
  assert_true(reopened.close().unwrap())
}

///|
#borrow(database)
extern "C" fn legacy_terminal_test_fail_commit(
  database : @legacy_handle.LegacyDatabase,
  skip : Int32,
  reply_lost : Bool,
) -> Unit = "actql_native_sqlite_test_fail_commit_after"

///|
fn terminal_test_fail_commit(
  database : @sqlite.Database,
  skip : Int32,
  reply_lost : Bool,
) -> Unit {
  legacy_terminal_test_fail_commit(
    database.legacy_sqlite_original().unwrap(),
    skip,
    reply_lost,
  )
}

///|
#borrow(database)
extern "C" fn legacy_terminal_test_lookup_fault(
  database : @legacy_handle.LegacyDatabase,
  kind : Int32,
) -> Unit = "actql_native_sqlite_test_lookup_fault"

///|
fn terminal_test_lookup_fault(
  database : @sqlite.Database,
  kind : Int32,
) -> Unit {
  legacy_terminal_test_lookup_fault(
    database.legacy_sqlite_original().unwrap(),
    kind,
  )
}

///|
#borrow(database)
extern "C" fn legacy_terminal_test_lookup_count(
  database : @legacy_handle.LegacyDatabase,
  kind : Int32,
) -> Int32 = "actql_native_sqlite_test_lookup_count"

///|
fn terminal_test_lookup_count(
  database : @sqlite.Database,
  kind : Int32,
) -> Int32 {
  legacy_terminal_test_lookup_count(
    database.legacy_sqlite_original().unwrap(),
    kind,
  )
}

///|
test "native terminal commit confirms only the exact original with a returned lookup" {
  for
    (name, committed, lookup_fault, shared) in [
      ("before", false, 0, false),
      ("after", true, 0, false),
      ("lookup-stop", true, 2, false),
      ("shared-after", true, 0, true),
      ("shared-lookup-unissued", true, 6, true),
      ("shared-lookup-start", true, 1, true),
      ("shared-lookup-stop", true, 2, true),
    ] {
    let label = "terminal-" + name
    let (store, authority, library, root) = native_payload_fixture(label, 256L).unwrap()
    let fixture = native_commit_fixture(store, authority, label)
    let index = fixture.index
    let manifest = fixture.manifest
    let grant = @publication.issue_result_read_grant(
      index,
      manifest,
      ["answer"],
      ["jsonl"],
      "principal",
      "download",
      native_payload_cid(label + "-ceiling"),
      64L,
      1,
      "2026-09-21T00:00:00.000Z",
      native_payload_cid(label + "-authorization"),
      native_payload_cid(label + "-egress"),
      65536,
      512,
      16,
    ).unwrap()
    let at = "2026-09-20T01:00:00.000Z"
    let attempt = @publication.issue_delivery_attempt(
      index, manifest, grant, "answer", "jsonl", label, at, 65536, 512, 16,
    ).unwrap()
    let streaming = @publication.issue_delivery_start_record(
      attempt, at, 65536, 512, 16,
    ).unwrap()
    let digest = @sha.text_hex("{\"value\":7}\n").unwrap()
    let (receipt, terminal) = @publication.prepare_result_delivery_success(
      index, manifest, grant, attempt, streaming, 12L, digest, at, 65536, 512, 16,
    ).unwrap()
    let original : NativeDeliveryTerminalOriginal = {
      proposal: @publication.publication_store_terminal_proposal(
        attempt,
        streaming,
        terminal,
        Some(receipt),
      ),
      commit_failure: None,
      lookup: None,
    }
    let (key, revision, body) = original.proposal.streaming_head()
    let head = @publication.PUBLICATION_STORE_DELIVERY_HEAD_NAMESPACE
    let database = store.database
    assert_eq(database.insert(head, key, body).unwrap(), revision)
    database.begin_journal_write().unwrap()
    assert_true(
      store.with_write(store_write => {
        store.apply_canonical_terminal_delivery(store_write, original, revision)
      })
      is Ok(Applied(1L)),
    )
    terminal_test_fail_commit(database, 0, committed)
    if lookup_fault != 0 {
      terminal_test_lookup_fault(database, lookup_fault)
    }
    if shared {
      let failure = database.commit_journal_write().unwrap_err()
      assert_true(failure.outcome is @sqlite.CommitUnknown)
      let next = @utf8.encode(@publication.publication_contract_json(terminal))
      let mutations : FixedArray[@run_host.ClientJournalPhysicalMutation] = [
        {
          target: { namespace_name: head, key, },
          expected_revision: Some(revision),
          body: next,
        },
      ]
      let compare = (rows : FixedArray[@run_host.ClientJournalPhysicalRow?]) => {
        let reentrant = store.observe_saved_result_commit(database, mutations, _ => {
          false
        })
        reentrant is Err(StateCollision) &&
        rows is [Some(row)] &&
        row.revision == 1L &&
        row.body == next
      }
      let result = store.observe_saved_result_commit(
        database, mutations, compare,
      )
      if lookup_fault != 0 {
        if lookup_fault == 2 {
          assert_true(result is Err(OperationCleanup(None, Database(_))))
        } else {
          assert_true(result is Err(Database(_)))
        }
        assert_true(
          store.saved_result_lookup is Some(SavedResultLookupCleanup(_, _)),
        )
        let foreign = FixedArray::make(1, mutations[0])
        assert_true(
          store.observe_saved_result_commit(database, foreign, compare)
          is Err(StateCollision),
        )
        assert_eq(
          terminal_test_lookup_count(database, 1),
          if lookup_fault == 6 {
            0
          } else {
            1
          },
        )
        assert_true(
          store
          .observe_saved_result_commit(database, mutations, compare)
          .unwrap(),
        )
      } else {
        assert_true(result.unwrap())
      }
      assert_true(store.saved_result_lookup is None)
    } else {
      let result = store.commit_delivery_terminal_write(original, 1L)
      let failure = original.commit_failure.unwrap()
      if !committed {
        assert_true(result is Err(DeliveryTerminalCommit(_)))
        assert_true(failure.outcome is @sqlite.CommitNotApplied)
      } else if lookup_fault == 2 {
        assert_true(
          result
          is Err(OperationCleanup(Some(DeliveryTerminalCommit(_)), Database(_))),
        )
        assert_true(
          store.recover_delivery_terminal_commit(original, failure)
          is Err(DeliveryTerminalCommit(_)),
        )
        original.lookup.unwrap().retry_cleanup().unwrap()
        original.lookup = None
      } else {
        assert_eq(result.unwrap(), 1L)
        assert_true(original.lookup is None)
      }
    }
    let lookups = if !committed {
      0
    } else if shared && (lookup_fault == 1 || lookup_fault == 2) {
      2
    } else {
      1
    }
    assert_eq(terminal_test_lookup_count(database, 1), lookups)
    assert_eq(terminal_test_lookup_count(database, 2), lookups)
    assert_eq(database.transaction_fenced(), committed)
    assert_true(store.close().unwrap())
    let reopened = open_store(library, root, authority, 256L, 8L, 65536L).unwrap()
    let actual = reopened.database.read(head, key).unwrap()
    assert_eq(actual.revision, if committed { 1L } else { 0L })
    let expected = if committed { terminal } else { streaming }
    assert_eq(
      actual.body,
      @utf8.encode(@publication.publication_contract_json(expected)),
    )
    let receipt_row = reopened.database.read(
      @publication.PUBLICATION_STORE_CONTRACT_NAMESPACE,
      @publication.publication_contract_identity(receipt),
    )
    if committed {
      assert_eq(
        receipt_row.unwrap().body,
        @utf8.encode(@publication.publication_contract_json(receipt)),
      )
    } else {
      assert_true(receipt_row is Err(@sqlite.NotFound))
    }
    assert_true(reopened.close().unwrap())
  }
}

///|
test "native publication does not adopt a matching reservation without its original payload" {
  let (store, authority, library, root) = native_payload_fixture(
    "orphan-payload-reservation", 8L,
  ).unwrap()
  let request = native_payload_request(authority, "orphan", 8L)
  let key = record_key(request)
  assert_true(
    store.database
    .reserve_capacity("publication_payload", key, 8L, 1L, 8L, 8L)
    .unwrap(),
  )
  let events : Array[String] = []
  store.observe_allocation(event => events.push(event))
  assert_true(store.begin_payload(request) is Err(StateCollision))
  assert_true(events.is_empty())
  assert_true(
    store.database.read("publication_payload", key) is Err(@sqlite.NotFound),
  )
  assert_true(store.close().unwrap())
  let reopened = open_store(library, root, authority, 8L, 8L, 65536L).unwrap()
  assert_true(
    reopened.database.read("publication_payload", key) is Err(@sqlite.NotFound),
  )
  let hold = reopened.database
    .read_capacity("publication_payload", key)
    .unwrap()
  assert_eq(hold.reserved_bytes, 8L)
  assert_eq(hold.reserved_objects, 1L)
  assert_true(reopened.close().unwrap())
}

///|
test "native publication Store root has one live recovery owner" {
  guard native_payload_fixture("shared-capacity", 8L)
    is Some((first, authority, library, root)) else {
    return
  }
  let token = "shared-capacity-" + @env.now().to_string()
  let writer = first
    .begin_payload(native_payload_request(authority, token + "-a", 8L))
    .unwrap()
  assert_true(
    open_store(library, root, authority, 8L, 8L, 65536L)
    is Err(Filesystem(@filesystem.AdvisoryLockHeld)),
  )
  writer.cancel().unwrap()
  assert_true(first.close().unwrap())
  let successor = open_store(library, root, authority, 8L, 8L, 65536L).unwrap()
  assert_eq(successor.capacity_usage().unwrap().reserved_bytes, 0L)
  assert_true(successor.close().unwrap())
}

///|
test "native publication Store enforces cross-process root ownership" {
  guard @env.get_env_var("ACTQL_TEST_PUBLICATION_LOCK_MODE") is Some(mode) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY")
    is Some(library_path) else {
    return
  }
  guard @env.get_env_var("ACTQL_TEST_NATIVE_STORE_ROOT") is Some(root) else {
    return
  }
  let authority = native_payload_cid("cross-process-lock-authority")
  let library = @sqlite.load_library(library_path).unwrap()
  if mode == "held" {
    assert_true(
      open_store(library, root, authority, 8L, 8L, 65536L)
      is Err(Filesystem(@filesystem.AdvisoryLockHeld)),
    )
  } else if mode == "released" {
    let successor = open_store(library, root, authority, 8L, 8L, 65536L).unwrap()
    assert_true(successor.close().unwrap())
  } else {
    fail("invalid cross-process lock test mode")
  }
}

///|
test "native publication create conflict preserves the foreign staging allocation" {
  guard native_payload_fixture("foreign-staging", 64L)
    is Some((store, authority, _, _)) else {
    return
  }
  let request = native_payload_request(
    authority,
    "foreign-staging-" + @env.now().to_string(),
    32L,
  )
  let name = @payload.publication_payload_staging_name(request)
  let foreign = store.root.create_writer(name, 32L).unwrap()
  foreign.append(b"foreign").unwrap()
  let before = store.root.inspect_generation(name).unwrap().unwrap()
  assert_true(
    store.begin_payload(request) is Err(Filesystem(@filesystem.Conflict)),
  )
  assert_eq(store.root.inspect_generation(name).unwrap(), Some(before))
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 0L)
  foreign.cancel().unwrap()
  assert_true(store.close().unwrap())
}

///|
test "native publication seal conflict reclaims only its owned staging allocation" {
  guard native_payload_fixture("foreign-object", 64L)
    is Some((store, authority, _, _)) else {
    return
  }
  let request = native_payload_request(
    authority,
    "foreign-object-" + @env.now().to_string(),
    32L,
  )
  let object_name = @payload.publication_payload_object_name(request)
  let foreign = store.root.create_writer(object_name, 32L).unwrap()
  foreign.append(b"foreign").unwrap()
  let before = store.root.inspect_generation(object_name).unwrap().unwrap()
  let writer = store.begin_payload(request).unwrap()
  writer.append(b"owned").unwrap()
  assert_true(writer.seal() is Err(Filesystem(@filesystem.Conflict)))
  writer.cancel().unwrap()
  assert_eq(store.root.inspect_generation(object_name).unwrap(), Some(before))
  foreign.cancel().unwrap()
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 0L)
  assert_true(store.close().unwrap())
}

///|
test "native publication retains failed writer cleanup for Store retry" {
  guard native_payload_fixture("writer-cleanup", 64L)
    is Some((store, authority, _, _)) else {
    return
  }
  let request = native_payload_request(
    authority,
    "writer-cleanup-" + @env.now().to_string(),
    32L,
  )
  let writer = store.begin_payload(request).unwrap()
  writer.append(b"partial").unwrap()
  let independent_request = native_payload_request(
    authority,
    "writer-cleanup-independent-" + @env.now().to_string(),
    32L,
  )
  let independent = store.begin_payload(independent_request).unwrap()
  independent.append(b"live").unwrap()
  test_fail_root_sync(store.root, 2)
  assert_true(writer.cancel() is Err(Filesystem(@filesystem.Cleanup(_))))
  let cleanup = store.acquire_payload_cleanup(request).unwrap()
  assert_true(cleanup.pending())
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 64L)
  assert_true(cleanup.retry() is Err(Filesystem(@filesystem.Cleanup(_))))
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 64L)
  test_fail_root_sync(store.root, 0)
  assert_true(cleanup.retry().unwrap())
  assert_false(cleanup.pending())
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 32L)
  independent.cancel().unwrap()
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 0L)
  assert_true(store.close().unwrap())
}

///|
test "native publication retries directory sync before close and retains the sealed sibling" {
  guard native_payload_fixture("reclaim-sync", 64L)
    is Some((store, authority, library, root)) else {
    return
  }
  let retained_request = native_payload_request(
    authority, "retained-sibling", 16L,
  )
  let retained_writer = store.begin_payload(retained_request).unwrap()
  retained_writer.append(b"retained").unwrap()
  let retained = retained_writer.seal().unwrap()
  let store_identity = store.custody_location().unwrap()
  let request = native_payload_request(
    authority,
    "reclaim-sync-" + @env.now().to_string(),
    32L,
  )
  let writer = store.begin_payload(request).unwrap()
  writer.append(b"payload").unwrap()
  let info = writer.seal().unwrap()
  test_fail_root_sync(store.root, 3)
  assert_true(
    store.reclaim_payload(info.material_generation_cid)
    is Err(Filesystem(@filesystem.Cleanup(_))),
  )
  let cleanup = store.acquire_payload_cleanup(request).unwrap()
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 48L)
  assert_true(
    store.reclaim_payload(info.material_generation_cid)
    is Err(Filesystem(@filesystem.Cleanup(_))),
  )
  assert_true(store.close() is Err(Filesystem(@filesystem.Cleanup(_))))
  assert_true(cleanup.pending())
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 48L)
  assert_true(cleanup.retry().unwrap())
  assert_false(cleanup.pending())
  assert_false(cleanup.retry().unwrap())
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 16L)
  assert_true(store.close().unwrap())
  assert_false(store.close().unwrap())

  let reopened = open_store(library, root, authority, 64L, 8L, 65536L).unwrap()
  assert_eq(reopened.custody_location().unwrap(), store_identity)
  let saved = reopened
    .inspect_payload(retained.material_generation_cid)
    .unwrap()
  assert_eq(saved.generation, retained.generation)
  assert_eq(saved.physical_digest, retained.physical_digest)
  let reader = reopened
    .open_payload_reader(retained.material_generation_cid)
    .unwrap()
  assert_eq(reader.next(16).unwrap().bytes, b"retained")
  assert_true(reader.next(16).unwrap().eof)
  reader.finish().unwrap()
  assert_eq(reopened.root.inspect_generation(info.object_name).unwrap(), None)
  let usage = reopened.capacity_usage().unwrap()
  assert_eq((usage.reserved_bytes, usage.reserved_objects), (16L, 1L))
  reopened.reclaim_payload(retained.material_generation_cid).unwrap()
  let returned = reopened.capacity_usage().unwrap()
  assert_eq((returned.reserved_bytes, returned.reserved_objects), (0L, 0L))
  assert_true(reopened.close().unwrap())
}

///|
test "native publication delivers JSON JSONL and CSV without Node" {
  guard native_payload_fixture("delivery", 1024L)
    is Some((store, authority, _, _)) else {
    return
  }
  let token = "delivery-" + @env.now().to_string()
  let payload = "[{\"n\":1,\"t\":\"x\"},{\"n\":null,\"t\":\"日本語\"}]"
  let request = native_payload_request(authority, token, 256L)
  let writer = store.begin_payload(request).unwrap()
  writer.append(@utf8.encode(payload)).unwrap()
  let info = writer.seal().unwrap()
  let schema = "{\"n\":{\"nullable\":true,\"type\":\"integer\"}," +
    "\"t\":{\"nullable\":false,\"type\":\"string\"}}"
  let expected = [
    ("json", payload),
    ("jsonl", "{\"n\":1,\"t\":\"x\"}\n{\"n\":null,\"t\":\"日本語\"}\n"),
    ("csv", "\"n\",\"t\"\n1,\"x\"\n\\N,\"日本語\"\n"),
  ]
  for entry in expected {
    let stream = open_native_delivery_for_test(
      store,
      info.material_generation_cid,
      entry.0,
      schema,
      ["n", "t"],
      5,
      256,
      { wire_bytes: 256, nodes: 32, depth: 8, },
      1024L,
    ).unwrap()
    let (actual, summary) = native_delivery_all(stream, 3)
    assert_eq(actual, entry.1)
    assert_eq(summary.rows, 2L)
    assert_eq(summary.bytes, @utf8.encode(entry.1).length().to_int64())
    assert_eq(
      summary.delivery_digest,
      "sha256:" + @sha.text_hex(entry.1).unwrap(),
    )
  }
  store.reclaim_payload(info.material_generation_cid).unwrap()
  assert_true(store.close().unwrap())
}

///|
test "empty native JSONL still reaches an explicit delivery end" {
  guard native_payload_fixture("empty-delivery", 128L)
    is Some((store, authority, _, _)) else {
    return
  }
  let token = "empty-delivery-" + @env.now().to_string()
  let request = native_payload_request(authority, token, 16L, row_count=0L)
  let writer = store.begin_payload(request).unwrap()
  writer.append(b"[]").unwrap()
  let info = writer.seal().unwrap()
  let stream = open_native_delivery_for_test(
    store,
    info.material_generation_cid,
    "jsonl",
    "{\"n\":{\"nullable\":false,\"type\":\"integer\"}}",
    ["n"],
    2,
    64,
    { wire_bytes: 256, nodes: 8, depth: 4, },
    0L,
  ).unwrap()
  let terminal = stream.next_for_test(1).unwrap()
  assert_true(terminal.eof)
  assert_eq(terminal.bytes, b"")
  let summary = stream.finish_for_test().unwrap()
  assert_eq(summary.bytes, 0L)
  assert_eq(summary.rows, 0L)
  assert_eq(
    summary.delivery_digest,
    "sha256:e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
  )
  store.reclaim_payload(info.material_generation_cid).unwrap()
  assert_true(store.close().unwrap())
}

///|
test "native delivery separates source reads from sink confirmation" {
  guard native_payload_fixture("confirmed-delivery", 128L)
    is Some((store, authority, _, _)) else {
    return
  }
  let token = "confirmed-delivery-" + @env.now().to_string()
  let request = native_payload_request(authority, token, 64L, row_count=1L)
  let writer = store.begin_payload(request).unwrap()
  writer.append(b"[{\"n\":1}]").unwrap()
  let info = writer.seal().unwrap()
  let stream = open_native_confirmed_delivery_for_test(
    store,
    info.material_generation_cid,
    "jsonl",
    "{\"n\":{\"nullable\":false,\"type\":\"integer\"}}",
    ["n"],
    3,
    64,
    { wire_bytes: 256, nodes: 8, depth: 4, },
    64L,
  ).unwrap()
  let first = stream.next(4).unwrap()
  assert_true(
    stream.next(4)
    is Err(SinkProgress(@publication.DeliverySinkChunkOutstanding)),
  )
  assert_eq(stream.confirm_chunk().unwrap(), first.bytes.length().to_int64())
  let output : Array[Byte] = []
  for byte in first.bytes {
    output.push(byte)
  }
  while true {
    let chunk = stream.next(4).unwrap()
    for byte in chunk.bytes {
      output.push(byte)
    }
    if chunk.bytes.length() > 0 {
      ignore(stream.confirm_chunk().unwrap())
    }
    if chunk.eof {
      break
    }
  }
  let summary = stream.confirm_sink_for_test().unwrap()
  let expected = "{\"n\":1}\n"
  assert_eq(@utf8.decode_lossy(Bytes::from_array(output)), expected)
  assert_eq(summary.bytes, @utf8.encode(expected).length().to_int64())
  assert_eq(
    summary.delivery_digest,
    "sha256:" + @sha.text_hex(expected).unwrap(),
  )
  store.reclaim_payload(info.material_generation_cid).unwrap()
  assert_true(store.close().unwrap())
}

///|
test "empty native delivery needs explicit sink finish confirmation" {
  guard native_payload_fixture("confirmed-empty", 128L)
    is Some((store, authority, _, _)) else {
    return
  }
  let token = "confirmed-empty-" + @env.now().to_string()
  let request = native_payload_request(authority, token, 16L, row_count=0L)
  let writer = store.begin_payload(request).unwrap()
  writer.append(b"[]").unwrap()
  let info = writer.seal().unwrap()
  let stream = open_native_confirmed_delivery_for_test(
    store,
    info.material_generation_cid,
    "jsonl",
    "{\"n\":{\"nullable\":false,\"type\":\"integer\"}}",
    ["n"],
    2,
    64,
    { wire_bytes: 256, nodes: 8, depth: 4, },
    0L,
  ).unwrap()
  let terminal = stream.next(1).unwrap()
  assert_true(terminal.eof)
  assert_eq(terminal.bytes, b"")
  let summary = stream.confirm_sink_for_test().unwrap()
  assert_eq(summary.bytes, 0L)
  assert_eq(
    summary.delivery_digest,
    "sha256:e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855",
  )
  store.reclaim_payload(info.material_generation_cid).unwrap()
  assert_true(store.close().unwrap())
}

///|
priv struct NativePublicationCommitFixture {
  run_definition : @publication.PublicationContract
  invocation : @publication.PublicationContract
  definitions : Array[@publication.PublicationContract]
  artifacts : Array[@publication.PublicationContract]
  derivations : Array[@publication.PublicationContract]
  orderings : Array[@publication.PublicationContract]
  retentions : Array[@publication.PublicationContract]
  bindings : Array[@publication.PublicationContract]
  manifest : @publication.PublicationContract
  receipt : @publication.PublicationContract
  captured_run : @publication.PublicationContract
  request : @publication.PublicationContract
  attempt : @publication.PublicationContract
  index : @publication.PublicationContract
  authority_scope_cid : String
  material_generation_cid : String
  schema_wire : String
}

///|
fn native_commit_plan(
  program_cid : String,
  token : String,
) -> @publication.PublicationContract {
  native_contract(
    "compiled_plan",
    "{\"version\":\"actql-compiled-plan/0.1\"," +
    "\"compiler_version\":\"compiler-0.1\"," +
    "\"aoa_ir_version\":\"aoa-ir-0.1\"," +
    "\"executable_plan_cid\":\"" +
    native_payload_cid(token + "-executable") +
    "\",\"program_definition_cid\":\"" +
    program_cid +
    "\",\"program_semantics_cid\":\"" +
    native_payload_cid(token + "-semantics") +
    "\",\"aoa_contract_cid\":\"" +
    native_payload_cid(token + "-aoa-contract") +
    "\",\"aoa_logical_cid\":\"" +
    native_payload_cid(token + "-aoa-logical") +
    "\"}",
  )
}

///|
fn native_commit_evidence(
  name : String,
  body : String,
) -> @publication.RunEvidenceValue {
  @publication.seal_run_evidence_value(name, body, 65536, 4096, 32).unwrap()
}

///|
fn native_commit_fixture(
  store : Store,
  store_authority_cid : String,
  token : String,
  staged~ : Bool = false,
) -> NativePublicationCommitFixture {
  let program_cid = native_payload_cid(token + "-program")
  let template = native_commit_evidence(
    "bound_invocation_template",
    "{\"version\":\"actql-bound-invocation-template/0.1\"," +
    "\"program_definition_cid\":\"" +
    program_cid +
    "\",\"parameter_values_cid\":\"" +
    native_payload_cid(token + "-parameters") +
    "\",\"invocation_bindings_cid\":\"" +
    native_payload_cid(token + "-bindings") +
    "\",\"check_environment_cid\":\"" +
    native_payload_cid(token + "-environment") +
    "\",\"grammar_manifest_cid\":\"" +
    native_payload_cid(token + "-grammar") +
    "\",\"required_profile_contracts\":[]," +
    "\"barrier_contract_manifest_cid\":\"" +
    native_payload_cid(token + "-barriers") +
    "\",\"source_evidence\":\"unbound\"}",
  )
  let plan = native_commit_plan(program_cid, token)
  let execution_context_cid = native_payload_cid(token + "-execution")
  let host_policy_cid = native_payload_cid(token + "-host-policy")
  let prepared = native_commit_evidence(
    "prepared_invocation",
    "{\"version\":\"actql-prepared-invocation/0.1\"," +
    "\"invocation_template_cid\":\"" +
    @publication.run_evidence_value_identity(template) +
    "\",\"compiled_plan_cid\":\"" +
    @publication.publication_contract_identity(plan) +
    "\",\"execution_context_cid\":\"" +
    execution_context_cid +
    "\",\"host_policy_cid\":\"" +
    host_policy_cid +
    "\",\"policy_decision\":\"allow\"," +
    "\"expires_at\":\"2026-09-21T04:00:00.000Z\"}",
  )
  let authorization = native_commit_evidence(
    "run_authorization",
    "{\"version\":\"actql-run-authorization/0.1\"," +
    "\"prepared_invocation_cid\":\"" +
    @publication.run_evidence_value_identity(prepared) +
    "\",\"execution_context_cid\":\"" +
    execution_context_cid +
    "\",\"host_policy_cid\":\"" +
    host_policy_cid +
    "\",\"decision\":\"allowed\"}",
  )
  let admission = @publication.admit_run_publication(
    template, prepared, authorization, plan,
  ).unwrap()
  let run_definition = @publication.issue_run_definition(
    admission,
    "scope",
    token + "-run",
    native_payload_cid(token + "-inputs"),
    "2026-09-20T00:00:00.000Z",
    "2026-09-21T04:00:00.000Z",
    65536,
    4096,
    32,
  ).unwrap()
  let observation = native_commit_evidence(
    "observation_set",
    "{\"version\":\"actql-observation-set/0.1\"," +
    "\"invocation_template_cid\":\"" +
    @publication.run_evidence_value_identity(template) +
    "\",\"source_evidence_cids\":[]," +
    "\"captured_input_artifact_cids\":[]," +
    "\"consistency\":\"no_external_sources\"," +
    "\"capture_started_at\":null,\"capture_completed_at\":null," +
    "\"replayability\":{\"materialized\":false," +
    "\"availability_evidence_cids\":[]},\"data_policy_cid\":\"" +
    native_payload_cid(token + "-observation-policy") +
    "\"}",
  )
  let invocation = @publication.issue_run_invocation_from_originals(
    template,
    observation,
    @publication.NoModelSlots,
    @publication.NoContentGenerations,
    65536,
    4096,
    32,
  ).unwrap()
  let definition = @publication.result_definition_contract(
    @publication.prepare_result_definition(program_cid, "answer").unwrap(),
  )
  let row_wire = "[{\"value\":7}]"
  let schema_wire = "{\"value\":{\"nullable\":false,\"type\":\"integer\"}}"
  let rows_source = @source.parse_json(row_wire, {
    max_input_bytes: 65536,
    max_nodes: 4096,
    max_depth: 32,
  }).unwrap()
  let rows = @json.from_source(rows_source, 4096, 32, 65536) catch {
    _ => abort("invalid native publication rows fixture")
  }
  let relation_writer = @encode.hashing_writer(65536, 4096, 32) catch {
    _ => abort("invalid native publication Relation writer")
  }
  let logical_cid = try {
    @encode.begin_object(relation_writer)
    @encode.key(relation_writer, "sort")
    @encode.string_value(relation_writer, "relation")
    @encode.key(relation_writer, "value")
    @json.emit_value(rows, relation_writer)
    @encode.end_object(relation_writer)
    let (digest, _, _) = @encode.finish_hash_usage(relation_writer)
    "sha256:" + digest
  } catch {
    _ => abort("invalid native publication Relation identity")
  }
  let schema_cid = native_payload_cid(schema_wire)
  let data_policy_cid = native_payload_cid(token + "-data-policy")
  let authority_scope_cid = native_payload_cid(token + "-authority-scope")
  let evidence = @publication.issue_result_occurrence_evidence(
    definition,
    logical_cid,
    schema_cid,
    native_payload_cid(token + "-compute"),
    [],
    native_payload_cid(token + "-result-scope"),
    data_policy_cid,
    "actql-native-host",
    authority_scope_cid,
    65536,
    4096,
    32,
  ).unwrap()
  let ordering = @publication.result_ordering_evidence_contract(evidence)
  let derivation = @publication.result_ordering_derivation_contract(evidence)
  let retention = native_contract(
    "result_retention_policy",
    "{\"version\":\"actql-result-retention-policy/0.1\"," +
    "\"retention_contract_cid\":\"" +
    native_payload_cid(token + "-retention") +
    "\",\"effective_data_policy_cid\":\"" +
    data_policy_cid +
    "\",\"available_until\":\"2026-09-21T00:00:00.000Z\"," +
    "\"delete_by\":\"2026-09-22T00:00:00.000Z\"," +
    "\"extension_ceiling_at\":\"2026-09-22T00:00:00.000Z\"," +
    "\"metadata_retention_policy_cid\":\"" +
    native_payload_cid(token + "-metadata-policy") +
    "\",\"metadata_delete_by\":\"2026-09-23T00:00:00.000Z\"," +
    "\"clock_contract_cid\":\"" +
    native_payload_cid(token + "-clock") +
    "\"}",
  )
  let artifact = @publication.issue_complete_result_artifact(
    definition, invocation, evidence, retention, 1, 65536, 4096, 32,
  ).unwrap()
  let manifest = @publication.issue_result_manifest(
    run_definition,
    invocation,
    [definition],
    [artifact],
    65536,
    4096,
    32,
  ).unwrap()
  let journal = native_commit_evidence(
    "normalization_journal",
    "{\"version\":\"actql-normalization-journal/0.1\"," +
    "\"rule_catalog_cid\":\"" +
    native_payload_cid(token + "-rules") +
    "\",\"entries\":[]}",
  )
  let receipt = @publication.issue_effect_free_run_receipt(
    admission,
    run_definition,
    invocation,
    observation,
    [definition],
    [artifact],
    manifest,
    journal,
    [],
    [],
    [],
    [],
    [],
    65536,
    4096,
    32,
  ).unwrap()
  let snapshot = match
    @publication.admit_captured_result_snapshot(
      definition,
      artifact,
      row_wire,
      ["value"],
      65536,
      4096,
      32,
    ) {
    Ok(value) => value
    Err(@publication.CaptureIssuanceReferenceMismatch(field)) =>
      abort("native publication snapshot reference: " + field)
    Err(@publication.CaptureIssuanceInvalidRows(field)) =>
      abort("native publication snapshot rows: " + field)
    Err(@publication.CaptureIssuanceInvalidFields(field)) =>
      abort("native publication snapshot fields: " + field)
    Err(_) => abort("invalid native publication snapshot")
  }
  let authoring = native_commit_evidence(
    "authoring_context",
    "{\"version\":\"actql-authoring-context/0.1\"," +
    "\"program_definition_cid\":\"" +
    program_cid +
    "\",\"annotations\":[]}",
  )
  let captured_run = @publication.issue_effect_free_captured_run(
    run_definition,
    invocation,
    [definition],
    [artifact],
    manifest,
    receipt,
    [snapshot],
    [],
    authoring,
    [],
    65536,
    4096,
    32,
  ).unwrap()
  let codec_cid = native_payload_cid(token + "-codec")
  let request = @publication.issue_publication_request(
    run_definition,
    [definition],
    "namespace_id",
    authority_scope_cid,
    native_payload_cid(token + "-publication-policy"),
    native_payload_cid(token + "-publication-target"),
    "2026-09-20T00:00:00.000Z",
    65536,
    4096,
    32,
  ).unwrap()
  let attempt = @publication.issue_publication_attempt(
    request,
    run_definition,
    token + "-publication-attempt",
    native_payload_cid(token + "-fence"),
    None,
    "2026-09-20T00:00:01.000Z",
    65536,
    4096,
    32,
  ).unwrap()
  let bytes = @utf8.encode(row_wire)
  let payload_request = @payload.prepare_publication_payload_request(
    store_authority_cid,
    if staged {
      @publication.publication_contract_identity(attempt)
    } else {
      native_payload_cid(token + "-payload-attempt")
    },
    native_payload_cid(token + "-material"),
    @publication.publication_contract_identity(definition),
    logical_cid,
    schema_cid,
    @publication.publication_contract_identity(ordering),
    codec_cid,
    if staged {
      bytes.length().to_int64()
    } else {
      64L
    },
    1L,
  ).unwrap()
  let payload = if staged {
    let index_key = @publication.publication_index_scope_storage_key(
      "namespace_id",
      authority_scope_cid,
      @publication.publication_contract_identity(run_definition),
      65536,
      4096,
      32,
    ).unwrap()
    let writer = store
      .begin_staged_result(
        run_definition,
        attempt,
        @payload.publication_payload_material_identity(payload_request),
        index_key,
        64L,
      )
      .unwrap()
    writer.append(bytes).unwrap()
    writer
    .seal_staged_payload(payload_request, "sha256:" + @sha.hex(bytes))
    .unwrap()
  } else {
    let writer = store.begin_payload(payload_request).unwrap()
    writer.append(bytes).unwrap()
    writer.seal().unwrap()
  }
  let binding = @publication.issue_durable_result_binding(
    run_definition,
    definition,
    invocation,
    artifact,
    ordering,
    retention,
    codec_cid,
    ["value"],
    schema_wire,
    payload.material_generation_cid,
    store_authority_cid,
    1,
    payload.generation.size,
    payload.physical_digest[7:].to_owned(),
    65536,
    4096,
    32,
  ).unwrap()
  let index = @publication.issue_public_index_entry(
    run_definition,
    invocation,
    manifest,
    receipt,
    captured_run,
    [binding],
    request,
    attempt,
    "2026-09-20T00:00:02.000Z",
    65536,
    4096,
    32,
  ).unwrap()
  {
    run_definition,
    invocation,
    definitions: [definition],
    artifacts: [artifact],
    derivations: [derivation],
    orderings: [ordering],
    retentions: [retention],
    bindings: [binding],
    manifest,
    receipt,
    captured_run,
    request,
    attempt,
    index,
    authority_scope_cid,
    material_generation_cid: payload.material_generation_cid,
    schema_wire,
  }
}

///|
fn commit_native_fixture(
  store : Store,
  fixture : NativePublicationCommitFixture,
) -> Result[NativePublicationCommit, NativePublicationStoreIssue] {
  store.with_publication_write(fn(write) {
    write.commit_publication(
      fixture.run_definition,
      fixture.invocation,
      fixture.definitions,
      fixture.artifacts,
      fixture.derivations,
      fixture.orderings,
      fixture.retentions,
      fixture.bindings,
      [fixture.schema_wire],
      fixture.manifest,
      fixture.receipt,
      fixture.captured_run,
      fixture.request,
      fixture.attempt,
      fixture.index,
      65536,
      4096,
      32,
    )
  })
}

///|
#borrow(database)
extern "C" fn legacy_lose_index_insert_reply(
  database : @legacy_handle.LegacyDatabase,
  after : Int32,
) -> Unit = "actql_native_sqlite_test_lose_index_insert_reply"

///|
fn lose_index_insert_reply(database : @sqlite.Database, after : Int32) -> Unit {
  legacy_lose_index_insert_reply(
    database.legacy_sqlite_original().unwrap(),
    after,
  )
}

///|
test "native visibility insert reconciles a reply lost before or after the write" {
  for after in [false, true] {
    let label = if after { "after-index-insert" } else { "before-index-insert" }
    guard native_payload_fixture(label, 512L)
      is Some((store, authority, library, root)) else {
      return
    }
    let fixture = native_commit_fixture(store, authority, label)
    let index = @publication.project_public_index_read(fixture.index).unwrap()
    let read = (original : Store) => {
      original
      .with_publication_read(fn(read) {
        read.inspect_committed_publication(
          index.namespace_id,
          index.authority_scope_cid,
          index.run_definition_cid,
          65536,
          4096,
          32,
        )
      })
      .unwrap()
    }
    assert_true(read(store) is None)
    lose_index_insert_reply(store.database, if after { 1 } else { 0 })
    assert_true(
      commit_native_fixture(store, fixture)
      is Err(Database(@sqlite.Physical("injected lost journal insert reply"))),
    )
    assert_true(
      store.database.transaction_state().unwrap()
      is @sqlite.NoActiveSqliteTransaction,
    )
    assert_true(store.close().unwrap())
    let reopened = open_store_owned_with_custody(
      StandaloneJournal(library),
      root,
      authority,
      512L,
      8L,
      65536L,
      true,
    ).unwrap()
    assert_eq(read(reopened) is Some(_), after)
    let recovered = commit_native_fixture(reopened, fixture).unwrap()
    assert_eq(recovered.committed, !after)
    assert_eq(recovered.idempotent, after)
    let visible = read(reopened).unwrap()
    assert_eq(
      @publication.publication_contract_identity(visible),
      @publication.publication_contract_identity(fixture.index),
    )
    assert_eq(
      @publication.project_public_index_read(visible).unwrap().publication_attempt_cid,
      @publication.publication_contract_identity(fixture.attempt),
    )
    let namespace_name = @publication.PUBLICATION_STORE_INDEX_NAMESPACE
    let row = reopened.database.scan_after(namespace_name, "").unwrap()
    assert_eq(row.revision, 0L)
    assert_true(
      reopened.database.scan_after(namespace_name, row.key)
      is Err(@sqlite.NotFound),
    )
    assert_true(reopened.close().unwrap())
  }
}

///|
test "native File publication preparation retains the original occurrence and stays private" {
  let (store, authority, library, root) = native_payload_fixture(
    "prepared-publication-locator", 512L,
  ).unwrap()
  let fixture = native_commit_fixture(store, authority, "prepared-publication")
  let definition = @publication.publication_contract_identity(
    fixture.run_definition,
  )
  let scope = fixture.authority_scope_cid
  let find = () => {
    store.inspect_prepared_effectful_publication(
      "namespace_id", scope, definition, 65536, 4096, 32,
    )
  }
  assert_true(find().unwrap() is None)
  let later_generation = native_payload_cid("not-yet-persisted")
  let preparation : NativePreparedFilePublication = {
    request: fixture.request,
    attempt: fixture.attempt,
    receipt: fixture.receipt,
    committed_at: @publication.public_index_committed_at(fixture.index).unwrap(),
    material_generations: [fixture.material_generation_cid, later_generation],
  }
  store.retain_prepared_file_publication(preparation, 65536, 4096, 32).unwrap()
  store.retain_prepared_file_publication(preparation, 65536, 4096, 32).unwrap()
  assert_true(
    store.retain_prepared_file_publication(
      {
        ..preparation,
        material_generations: [
          later_generation,
          fixture.material_generation_cid,
        ],
      },
      65536,
      4096,
      32,
    )
    is Err(StateCollision),
  )
  let stored = find().unwrap().unwrap()
  assert_eq(
    @publication.publication_contract_json(stored.request),
    @publication.publication_contract_json(fixture.request),
  )
  assert_eq(
    @publication.publication_contract_json(stored.attempt),
    @publication.publication_contract_json(fixture.attempt),
  )
  assert_eq(
    @publication.publication_contract_json(stored.receipt),
    @publication.publication_contract_json(fixture.receipt),
  )
  assert_eq(stored.committed_at, preparation.committed_at)
  assert_eq(stored.material_generations, [
    fixture.material_generation_cid,
    later_generation,
  ])
  assert_true(
    store.inspect_payload(later_generation) is Err(Database(@sqlite.NotFound)),
  )
  assert_true(
    store
    .with_publication_read(fn(read) {
      read.inspect_committed_publication(
        "namespace_id", scope, definition, 65536, 4096, 32,
      )
    })
    .unwrap()
    is None,
  )
  let other = @publication.publication_index_scope_storage_key(
    "other_namespace", scope, definition, 65536, 4096, 32,
  ).unwrap()
  // A well-formed different scoped row is not an original for this Run.
  let original_key = @publication.publication_index_storage_key(
    fixture.index,
    65536,
    4096,
    32,
  ).unwrap()
  let body = store.database
    .read("prepared_publication_index", original_key)
    .unwrap().body
  store
  .with_write(store_write => {
    retain_exact_publication_body(
      store_write, "prepared_publication_index", other, body,
    )
  })
  .unwrap()
  assert_true(
    store.inspect_prepared_effectful_publication(
      "other_namespace", scope, definition, 65536, 4096, 32,
    )
    is Err(StateCollision),
  )
  let payload = store.inspect_payload(fixture.material_generation_cid).unwrap()
  store
  .with_read(_ => {
    store.verify_recovered_payload_digest_in_scope(payload, () => true)
  })
  .unwrap()
  assert_true(
    store.with_read(_ => {
      store.verify_recovered_payload_digest_in_scope(
        { ..payload, physical_digest: native_payload_cid("different-bytes"), },
        () => true,
      )
    })
    is Err(DigestMismatch),
  )
  assert_true(
    store.with_read(_ => {
      store.verify_recovered_payload_digest_in_scope(payload, () => false)
    })
    is Err(RecoveryRequired),
  )
  assert_true(store.pending_payload_verification is None)
  let legacy_scope = native_payload_cid("standalone-index-cid-locator")
  let legacy_key = @publication.publication_index_scope_storage_key(
    "namespace_id", legacy_scope, definition, 65536, 4096, 32,
  ).unwrap()
  store
  .with_write(store_write => {
    retain_exact_publication_body(
      store_write,
      "prepared_publication_index",
      legacy_key,
      @utf8.encode(@publication.publication_contract_identity(fixture.index)),
    )
  })
  .unwrap()
  assert_true(
    store.inspect_prepared_effectful_publication(
      "namespace_id", legacy_scope, definition, 65536, 4096, 32,
    )
    is Err(StateCollision),
  )
  assert_true(store.close().unwrap())
  let reopened = open_store(library, root, authority, 512L, 8L, 65536L).unwrap()
  let original = reopened
    .inspect_prepared_effectful_publication(
      "namespace_id", scope, definition, 65536, 4096, 32,
    )
    .unwrap()
    .unwrap()
  assert_eq(original.material_generations, preparation.material_generations)
  assert_eq(
    @publication.publication_contract_identity(original.attempt),
    @publication.publication_contract_identity(preparation.attempt),
  )
  assert_true(reopened.close().unwrap())
}

///|
fn Store::read_saved_result_publication_row(
  self : Store,
  namespace_name : String,
  key : String,
  max_body_bytes : Int64,
) -> Result[Bytes?, NativePublicationStoreIssue] {
  self
  .with_read(store_read => {
    self.read_publication_point(store_read, {
      key: { namespace_name, key, },
      max_body_bytes,
    })
  })
  .bind(row => {
    match row {
      Some(row) if row.revision == 0L => Ok(Some(row.body))
      None => Ok(None)
      _ => Err(StateCollision)
    }
  })
}

///|
test "native publication wire uses its original bound on the shared SQLite loan" {
  guard native_payload_fixture(
      "publication-wire-bound",
      512L,
      max_record_bytes=@run_host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64(),
    )
    is Some((store, _, _, _)) else {
    return
  }
  let body = Bytes::make(131074, b'x')
  let namespace_name = @publication.PUBLICATION_STORE_CONTRACT_NAMESPACE
  let key = "capture"
  store
  .with_write(write => {
    write
    .insert_with_body_extent(namespace_name, key, body, 131074L)
    .map_err(issue => Database(issue))
  })
  .unwrap()
  |> ignore
  let (journal, publication, limited) = store
    .with_read(read => {
      Ok(
        (
          read.read_with_body_limit(namespace_name, key, 131074L),
          read_publication_bounded_row(read, namespace_name, key, 131074L),
          read_publication_bounded_row(read, namespace_name, key, 131073L),
        ),
      )
    })
    .unwrap()
  assert_true(journal is Err(@sqlite.Physical(_)))
  let row = publication.unwrap()
  assert_eq(row.revision, 0L)
  assert_eq(row.body, body)
  assert_true(limited is Err(@sqlite.BodyTooLarge))
  store.close().unwrap() |> ignore
}

///|
fn native_completed_publication_fixture(
  fixture : NativePublicationCommitFixture,
  limits : @publication.CommittedPublicationLimits,
) -> @publication.PublicationCommitPreparation {
  let preparation = @publication.start_effect_free_publication_commit_check(
    fixture.run_definition,
    fixture.invocation,
    fixture.definitions,
    fixture.artifacts,
    fixture.derivations,
    fixture.orderings,
    fixture.retentions,
    fixture.bindings,
    fixture.manifest,
    fixture.receipt,
    fixture.captured_run,
    fixture.request,
    fixture.attempt,
    fixture.index,
    limits.wire_bytes,
    limits.nodes,
    limits.depth,
    1048576,
  )
  while !preparation.advance(32).unwrap().0 {
    ()
  }
  preparation
}

///|
test "native captured publication reserves split records at the exact Store limit" {
  let (original, authority, library, root) = native_payload_fixture(
    "captured-publication-parts", 65536L,
  ).unwrap()
  let fixture = native_commit_fixture(
    original, authority, "captured-publication-parts",
  )
  let capture = fixture.captured_run
  let identity = @publication.publication_contract_identity(capture)
  let text = @publication.publication_contract_json(capture)
  let wire = @utf8.encode(text)
  let width = wire.length() - 1
  let (bytes, objects) = private_evidence_parts_reservation(
    wire.length(),
    width,
  )
  let base = original.capacity_usage().unwrap()
  let limit = base.reserved_bytes + bytes
  let slots = base.reserved_objects + objects
  let table = @publication.PUBLICATION_STORE_CONTRACT_NAMESPACE
  let holding = captured_publication_part_key(identity)
  assert_true(original.close().unwrap())
  let open = (byte_limit, object_limit, record_limit : Int64) => {
    open_store(library, root, authority, byte_limit, object_limit, record_limit).unwrap()
  }
  for (byte_limit, object_limit) in [(limit - 1L, slots), (limit, slots - 1L)] {
    let short = open(byte_limit, object_limit, width.to_int64())
    short.database.begin_journal_write().unwrap()
    assert_true(
      short.with_write(write => {
        short.retain_captured_publication(write, capture)
      })
      is Err(PublicationStorageCapacityRefused),
    )
    short.database.rollback_journal_write().unwrap()
    assert_true(short.database.read(table, identity) is Err(@sqlite.NotFound))
    assert_true(
      short.database.read(effect_capture_parts_namespace, holding + ":0")
      is Err(@sqlite.NotFound),
    )
    assert_true(
      short.database.read_capacity("publication_payload", holding)
      is Err(@sqlite.NotFound),
    )
    assert_true(short.close().unwrap())
  }
  let inline = open(limit, slots, wire.length().to_int64())
  inline.database.begin_journal_write().unwrap()
  assert_true(
    inline
    .with_write(write => inline.retain_captured_publication(write, capture))
    .unwrap(),
  )
  assert_eq(inline.database.read(table, identity).unwrap().body, wire)
  assert_true(
    inline.database.read_capacity("publication_payload", holding)
    is Err(@sqlite.NotFound),
  )
  inline.database.rollback_journal_write().unwrap()
  assert_true(inline.close().unwrap())

  let split = open(limit, slots, width.to_int64())
  assert_true(
    split.with_write(write => split.retain_captured_publication(write, capture))
    is Err(InvalidConfiguration),
  )
  assert_true(split.database.read(table, identity) is Err(@sqlite.NotFound))
  let unchanged = split.capacity_usage().unwrap()
  assert_eq(unchanged.reserved_bytes, base.reserved_bytes)
  assert_eq(unchanged.reserved_objects, base.reserved_objects)
  split.database.begin_journal_write().unwrap()
  assert_true(
    split
    .with_write(write => split.retain_captured_publication(write, capture))
    .unwrap(),
  )
  split.database.rollback_journal_write().unwrap()
  assert_true(split.database.read(table, identity) is Err(@sqlite.NotFound))
  assert_true(
    split.database.read(effect_capture_parts_namespace, holding + ":0")
    is Err(@sqlite.NotFound),
  )
  assert_true(
    split.database.read_capacity("publication_payload", holding)
    is Err(@sqlite.NotFound),
  )
  split.database.begin_journal_write().unwrap()
  assert_true(
    split
    .with_write(write => split.retain_captured_publication(write, capture))
    .unwrap(),
  )
  assert_true(
    split
    .with_write(write => split.retain_captured_publication(write, capture))
    .unwrap(),
  )
  split.database.commit_journal_write().unwrap()
  assert_eq(split.capacity_usage().unwrap().reserved_bytes, limit)
  assert_eq(split.capacity_usage().unwrap().reserved_objects, slots)
  assert_true(split.close().unwrap())

  // A wider reader can fit the whole wire in one row. It still observes the
  // original locator and must neither replace it nor reserve another body.
  let cold = open(limit, slots, wire.length().to_int64())
  cold.database.begin_journal_write().unwrap()
  assert_true(
    cold
    .with_write(write => cold.retain_captured_publication(write, capture))
    .unwrap(),
  )
  cold.database.commit_journal_write().unwrap()
  assert_eq(
    cold.database.read(table, identity).unwrap().body.length(),
    effect_capture_parts_reference_bytes,
  )
  assert_eq(cold.capacity_usage().unwrap().reserved_bytes, limit)
  assert_eq(cold.capacity_usage().unwrap().reserved_objects, slots)
  let saved = cold.read_publication_contract("captured_run", identity).unwrap()
  assert_eq(@publication.publication_contract_json(saved), text)
  assert_eq(@publication.publication_contract_identity(saved), identity)
  cold.database.fence_transactions()
  cold
  .observe_fenced_store_rows(PublicationRows, read => {
    cold.match_retained_publication_contract(read, identity, wire)
  })
  .unwrap()
  assert_true(cold.close().unwrap())

  let cold = open(limit, slots, wire.length().to_int64())
  cold.database
  .compare_exchange(effect_capture_parts_namespace, holding + ":1", 0L, b"!")
  .unwrap()
  |> ignore
  assert_true(
    cold.read_publication_contract("captured_run", identity)
    is Err(StateCollision | DigestMismatch),
  )
  cold.database.fence_transactions()
  assert_true(
    cold.observe_fenced_store_rows(PublicationRows, read => {
      cold.match_retained_publication_contract(read, identity, wire)
    })
    is Err(StateCollision),
  )
  assert_true(cold.close().unwrap())
}

///|
test "native combined publication reads the common head at its exact SQLite row" {
  guard native_payload_fixture("combined-head", 512L)
    is Some((store, authority, library, root)) else {
    return
  }
  let fixture = native_commit_fixture(store, authority, "combined-head")
  let limits : @publication.CommittedPublicationLimits = {
    wire_bytes: 65536,
    nodes: 4096,
    depth: 32,
  }
  let preparation = native_completed_publication_fixture(fixture, limits)
  let view = preparation.finish_view().unwrap()
  let rows = preparation
    .prepare_store_commit_rows(
      view,
      [fixture.schema_wire],
      limits.wire_bytes,
      limits.nodes,
      limits.depth,
    )
    .unwrap()
  let request = @publication.project_publication_request_context(
    fixture.request,
  ).unwrap()
  let context = native_payload_cid("combined-context")
  let plan = rows
    .prepare_committed_publication(request, context, limits)
    .unwrap()
  assert_true(
    store.with_write(write => {
      store.apply_committed_publication_rows(write, plan)
    })
    is Err(InvalidConfiguration),
  )
  let (head_key, _) = plan.head_row()
  store.database.begin_journal_write().unwrap()
  assert_true(
    store.with_write(write => {
      store.apply_committed_publication_rows(
        write,
        plan,
        lease_current=Some(() => false),
      )
    })
    is Err(RecoveryRequired),
  )
  assert_true(
    store.database.read(
      @publication.PUBLICATION_STORE_INDEX_NAMESPACE,
      head_key,
    )
    is Err(@sqlite.NotFound),
  )
  store.database.rollback_journal_write().unwrap()
  assert_true(
    store.database.read(
      @publication.PUBLICATION_STORE_CONTRACT_NAMESPACE,
      @publication.publication_contract_identity(fixture.request),
    )
    is Err(@sqlite.NotFound),
  )
  store.database.begin_journal_write().unwrap()
  assert_true(
    store.with_write(write => {
      store.apply_committed_publication_rows(write, plan)
    })
    is Ok(true),
  )
  store.database.commit_journal_write().unwrap()
  store.database.begin_journal_write().unwrap()
  assert_true(
    store.with_write(write => {
      store.apply_committed_publication_rows(write, plan)
    })
    is Ok(false),
  )
  store.database.commit_journal_write().unwrap()
  let (_, head_body) = plan.head_row()
  store.database.begin_journal_write().unwrap()
  store.database
  .compare_exchange(
    @publication.PUBLICATION_STORE_INDEX_NAMESPACE,
    head_key,
    0L,
    head_body,
  )
  .unwrap()
  |> ignore
  assert_true(
    store.with_write(write => {
      store.apply_committed_publication_rows(write, plan)
    })
    is Err(PublicationCommitConflict),
  )
  store.database.rollback_journal_write().unwrap()
  let key = @publication.publication_index_storage_key(
    fixture.index,
    limits.wire_bytes,
    limits.nodes,
    limits.depth,
  ).unwrap()
  preparation.release_view(view).unwrap()
  assert_true(store.close().unwrap())
  let reopened = open_store(library, root, authority, 512L, 8L, 65536L).unwrap()
  let (head, exact) = reopened
    .with_read(read => store.read_combined_publication_head(read, key, limits))
    .unwrap()
  assert_eq(
    head.index_cid(),
    @publication.publication_contract_identity(fixture.index),
  )
  assert_eq(exact.row.key, key)
  assert_eq(exact.row.body, head.encode(limits).unwrap())
  let cold = @publication.read_committed_publication(
    head,
    exact.row.body.length(),
    request,
    (namespace_name, key) => {
      if namespace_name == exact.namespace_name {
        return Err(StateCollision)
      }
      reopened.read_saved_result_publication_row(
        namespace_name,
        key,
        limits.wire_bytes.to_int64(),
      )
    },
    () => reopened.require_original_publication_database_file(),
    24,
    1048576,
    limits,
    32768,
  ).unwrap()
  while !cold.advance(32).unwrap().0 {
    ()
  }
  let checked = cold.finish_view().unwrap()
  let admitted = cold
    .admit_stored_publication(
      checked,
      request,
      context,
      limits,
      _ => StateCollision,
      (namespace_name, key, length) => {
        if namespace_name == @publication.PUBLICATION_STORE_SCHEMA_NAMESPACE {
          return Err(StateCollision)
        }
        reopened.read_saved_result_publication_row(namespace_name, key, length)
      },
    )
    .unwrap()
  cold.release_view(checked).unwrap()
  let result_key = @publication.committed_result_record_key(
    head.index_cid(),
    "answer",
    limits,
  ).unwrap()
  let result = reopened
    .read_saved_result_publication_row(
      @publication.COMMITTED_RESULT_RECORD_NAMESPACE,
      result_key,
      limits.wire_bytes.to_int64(),
    )
    .unwrap()
    .unwrap()
  let result = @publication.decode_committed_result_record(result, limits).unwrap()
  let schema = reopened
    .read_saved_result_publication_row(
      @publication.PUBLICATION_STORE_SCHEMA_NAMESPACE,
      result.schema_cid(),
      limits.wire_bytes.to_int64(),
    )
    .unwrap()
    .unwrap()
  let selected = admitted
    .select(request, context, "answer", result, Some(schema), limits)
    .unwrap()
  assert_eq(selected.material().result_name, "answer")
  reopened.database
  .compare_exchange(exact.namespace_name, key, 0L, exact.row.body)
  .unwrap()
  |> ignore
  assert_true(
    reopened.with_read(read => {
      reopened.read_combined_publication_head(read, key, limits)
    })
    is Err(StateCollision),
  )
  assert_true(reopened.close().unwrap())
}

///|
async test "native publication commit is unique durable and restart-visible" {
  guard native_payload_fixture("publication-commit", 512L)
    is Some((store, authority, library, root)) else {
    return
  }
  let token = "publication-commit-" + @env.now().to_string()
  let fixture = native_commit_fixture(store, authority, token)
  let binding_read = @publication.project_durable_result_binding_read(
    fixture.bindings[0],
  ).unwrap()
  assert_true(
    store.read_result_schema(binding_read.result_schema_cid)
    is Err(Database(@sqlite.NotFound)),
  )
  assert_true(
    store
    .with_publication_read(fn(read) {
      read.inspect_committed_publication(
        "namespace_id",
        fixture.authority_scope_cid,
        @publication.publication_contract_identity(fixture.run_definition),
        65536,
        4096,
        32,
      )
    })
    .unwrap()
    is None,
  )
  assert_true(
    store.with_publication_write(fn(write) {
      write.commit_publication(
        fixture.run_definition,
        fixture.invocation,
        fixture.definitions,
        fixture.artifacts,
        fixture.derivations,
        fixture.orderings,
        fixture.retentions,
        [],
        [],
        fixture.manifest,
        fixture.receipt,
        fixture.captured_run,
        fixture.request,
        fixture.attempt,
        fixture.index,
        65536,
        4096,
        32,
      )
    })
    is Err(PublicationCommit(_)),
  )
  assert_true(
    store
    .with_publication_read(fn(read) {
      read.inspect_committed_publication(
        "namespace_id",
        fixture.authority_scope_cid,
        @publication.publication_contract_identity(fixture.run_definition),
        65536,
        4096,
        32,
      )
    })
    .unwrap()
    is None,
  )
  assert_true(
    store.with_publication_write(fn(write) {
      write.commit_publication(
        fixture.run_definition,
        fixture.invocation,
        fixture.definitions,
        fixture.artifacts,
        fixture.derivations,
        fixture.orderings,
        fixture.retentions,
        fixture.bindings,
        ["{\"other\":{\"nullable\":false,\"type\":\"integer\"}}"],
        fixture.manifest,
        fixture.receipt,
        fixture.captured_run,
        fixture.request,
        fixture.attempt,
        fixture.index,
        65536,
        4096,
        32,
      )
    })
    is Err(DeliveryIssuance(_)),
  )
  assert_true(
    store.read_result_schema(binding_read.result_schema_cid)
    is Err(Database(@sqlite.NotFound)),
  )
  let committed = commit_native_fixture(store, fixture).unwrap()
  assert_true(committed.committed)
  assert_false(committed.idempotent)
  let retry = commit_native_fixture(store, fixture).unwrap()
  assert_false(retry.committed)
  assert_true(retry.idempotent)
  let competing_attempt = @publication.issue_publication_attempt(
    fixture.request,
    fixture.run_definition,
    token + "-competing-attempt",
    native_payload_cid(token + "-competing-fence"),
    None,
    "2026-09-20T00:00:03.000Z",
    65536,
    4096,
    32,
  ).unwrap()
  let competing_index = @publication.issue_public_index_entry(
    fixture.run_definition,
    fixture.invocation,
    fixture.manifest,
    fixture.receipt,
    fixture.captured_run,
    fixture.bindings,
    fixture.request,
    competing_attempt,
    "2026-09-20T00:00:04.000Z",
    65536,
    4096,
    32,
  ).unwrap()
  assert_true(
    store.with_publication_write(fn(write) {
      write.commit_publication(
        fixture.run_definition,
        fixture.invocation,
        fixture.definitions,
        fixture.artifacts,
        fixture.derivations,
        fixture.orderings,
        fixture.retentions,
        fixture.bindings,
        [fixture.schema_wire],
        fixture.manifest,
        fixture.receipt,
        fixture.captured_run,
        fixture.request,
        competing_attempt,
        competing_index,
        65536,
        4096,
        32,
      )
    })
    is Err(PublicationCommitConflict),
  )
  assert_true(store.close().unwrap())
  let reopened = open_store(library, root, authority, 512L, 8L, 65536L).unwrap()
  let visible = reopened
    .with_publication_read(fn(read) {
      read.inspect_committed_publication(
        "namespace_id",
        fixture.authority_scope_cid,
        @publication.publication_contract_identity(fixture.run_definition),
        65536,
        4096,
        32,
      )
    })
    .unwrap()
    .unwrap()
  assert_eq(
    @publication.publication_contract_identity(visible),
    committed.public_index_entry_cid,
  )
  assert_eq(
    reopened.read_result_schema(binding_read.result_schema_cid).unwrap(),
    fixture.schema_wire,
  )
  let resolved = reopened
    .with_publication_read(fn(read) {
      read.resolve_committed_result(
        "namespace_id",
        fixture.authority_scope_cid,
        @publication.publication_contract_identity(fixture.run_definition),
        "answer",
        65536,
        4096,
        32,
      )
    })
    .unwrap()
    .unwrap()
  assert_eq(
    resolved.read.material_generation_cid,
    fixture.material_generation_cid,
  )
  assert_eq(resolved.read.result_schema_cid, binding_read.result_schema_cid)
  assert_eq(
    @publication.publication_contract_identity(resolved.result_manifest),
    @publication.publication_contract_identity(fixture.manifest),
  )
  assert_true(
    reopened.with_publication_read(fn(read) {
      read.resolve_committed_result(
        "namespace_id",
        fixture.authority_scope_cid,
        @publication.publication_contract_identity(fixture.run_definition),
        "missing",
        65536,
        4096,
        32,
      )
    })
    is Err(
      DeliveryIssuance(@publication.DeliveryIssuanceUnknownResult("missing")),
    ),
  )
  let stored_manifest = reopened
    .read_publication_contract(
      "result_manifest",
      @publication.publication_contract_identity(fixture.manifest),
    )
    .unwrap()
  assert_eq(
    @publication.publication_contract_identity(stored_manifest),
    @publication.publication_contract_identity(fixture.manifest),
  )
  let limits : @publication.CommittedPublicationLimits = {
    wire_bytes: 65536,
    nodes: 4096,
    depth: 32,
  }
  let material = reopened
    .open_saved_result_material(
      resolved.read,
      "jsonl",
      fixture.schema_wire,
      64,
      @publication.durable_result_row_limits(64, limits.depth),
      limits,
      512L,
    )
    .unwrap()
  assert_true((material.read)(1L, 5) is Err(StateCollision))
  let first = (material.read)(0L, 5).unwrap().unwrap()
  let second = (material.read)(5L, 5).unwrap().unwrap()
  let final_chunk = (material.read)(10L, 5).unwrap().unwrap()
  assert_eq(first.bytes, b"{\"val")
  assert_eq(second.bytes, b"ue\":7")
  assert_eq(final_chunk.bytes, b"}\n")
  assert_eq((first.rows, second.rows, final_chunk.rows), (0L, 0L, 1L))
  assert_true((material.read)(12L, 5).unwrap() is None)
  (material.release)().unwrap()
  let next = reopened
    .open_saved_result_material(
      resolved.read,
      "jsonl",
      fixture.schema_wire,
      64,
      @publication.durable_result_row_limits(64, limits.depth),
      limits,
      512L,
    )
    .unwrap()
  (material.release)().unwrap()
  assert_true((next.read)(0L, 5).unwrap() is Some(_))
  (next.release)().unwrap()
  assert_true(reopened.close().unwrap())
}

///|
test "native trusted clock remains monotonic across restart" {
  guard native_payload_fixture("trusted-clock", 64L)
    is Some((store, authority, library, root)) else {
    return
  }
  let clock = native_payload_cid("trusted-clock-contract")
  assert_eq(
    store.observe_trusted_clock(clock, "2026-09-20T01:00:00.000Z").unwrap(),
    "2026-09-20T01:00:00.000Z",
  )
  assert_true(
    store.observe_trusted_clock(clock, "2026-09-20T00:59:59.999Z")
    is Err(ClockRegression),
  )
  assert_eq(
    store.observe_trusted_clock(clock, "2026-09-20T01:00:00.001Z").unwrap(),
    "2026-09-20T01:00:00.001Z",
  )
  assert_true(store.close().unwrap())
  let reopened = open_store(library, root, authority, 64L, 8L, 65536L).unwrap()
  assert_true(
    reopened.observe_trusted_clock(clock, "2026-09-20T01:00:00.000Z")
    is Err(ClockRegression),
  )
  assert_eq(
    reopened.observe_trusted_clock(clock, "2026-09-20T01:00:00.002Z").unwrap(),
    "2026-09-20T01:00:00.002Z",
  )
  assert_true(reopened.close().unwrap())
}

///|
test "native Store refuses to recreate its confirmed clock while the owner is open" {
  guard native_payload_fixture("trusted-clock-loss", 64L)
    is Some((store, authority, library, root)) else {
    return
  }
  let clock = native_payload_cid("trusted-clock-loss-contract")
  let first = "2026-09-20T01:00:00.000Z"
  let later = "2026-09-20T01:00:00.001Z"
  assert_eq(store.observe_trusted_clock(clock, first).unwrap(), first)
  let database = store.database
  let original = database.read("trusted_clock", clock).unwrap()
  database.begin_journal_write().unwrap()
  database
  .remove_exact("trusted_clock", clock, original.revision, original.body)
  .unwrap()
  database.commit_journal_write().unwrap()

  assert_true(store.observe_trusted_clock(clock, later) is Err(ClockRegression))
  assert_true(database.read("trusted_clock", clock) is Err(@sqlite.NotFound))
  assert_true(store.close().unwrap())

  let reopened = open_store(library, root, authority, 64L, 8L, 65536L).unwrap()
  assert_eq(reopened.observe_trusted_clock(clock, later).unwrap(), later)
  assert_true(reopened.close().unwrap())
}

///|
test "native Store refuses a durable clock below its live confirmed floor" {
  guard native_payload_fixture("trusted-clock-rollback", 64L)
    is Some((store, _, _, _)) else {
    return
  }
  let clock = native_payload_cid("trusted-clock-rollback-contract")
  let first = "2026-09-20T01:00:00.000Z"
  let later = "2026-09-20T01:00:00.001Z"
  let earlier = b"2026-09-20T00:59:59.999Z"
  assert_eq(store.observe_trusted_clock(clock, first).unwrap(), first)
  let database = store.database
  let original = database.read("trusted_clock", clock).unwrap()
  let revision = database
    .compare_exchange("trusted_clock", clock, original.revision, earlier)
    .unwrap()

  assert_true(store.observe_trusted_clock(clock, later) is Err(ClockRegression))
  let replaced = database.read("trusted_clock", clock).unwrap()
  assert_eq(replaced.revision, revision)
  assert_eq(replaced.body, earlier)

  for
    (malformed, invalid_utf8) in [
      (b"\xef\xbb\xbf2026-09-20T01:00:00.000Z", false),
      (b"\xff", true),
    ] {
    let before = database.read("trusted_clock", clock).unwrap()
    let revision = database
      .compare_exchange("trusted_clock", clock, before.revision, malformed)
      .unwrap()
    match store.observe_trusted_clock(clock, later) {
      Err(MalformedClock) => assert_true(invalid_utf8)
      Err(ClockRegression) => assert_false(invalid_utf8)
      _ => fail("unexpected trusted clock refusal")
    }
    let retained = database.read("trusted_clock", clock).unwrap()
    assert_eq(retained.revision, revision)
    assert_eq(retained.body, malformed)
  }
  assert_true(store.close().unwrap())
}

///|
test "native formal delivery durably binds attempt receipt and success" {
  guard native_payload_fixture("formal-delivery", 256L)
    is Some((store, authority, library, root)) else {
    return
  }
  let token = "formal-delivery-" + @env.now().to_string()
  let fixture = native_commit_fixture(store, authority, token)
  ignore(commit_native_fixture(store, fixture).unwrap())
  let schema_wire = fixture.schema_wire
  let retention = fixture.retentions[0]
  let manifest = fixture.manifest
  let binding = fixture.bindings[0]
  let index = fixture.index
  let info = store.inspect_payload(fixture.material_generation_cid).unwrap()
  let grant = @publication.issue_result_read_grant(
    index,
    manifest,
    ["answer"],
    ["jsonl"],
    "principal",
    "download",
    native_payload_cid(token + "-ceiling"),
    64,
    2,
    "2026-09-21T00:00:00.000Z",
    native_payload_cid(token + "-authorization"),
    native_payload_cid(token + "-egress"),
    65536,
    512,
    16,
  ).unwrap()
  let success_attempt_id = token + "-delivery-attempt"
  let delivery = store
    .begin_result_delivery(
      index,
      manifest,
      grant,
      retention,
      binding,
      info.material_generation_cid,
      "answer",
      "jsonl",
      success_attempt_id,
      "2026-09-20T01:00:00.000Z",
      schema_wire,
      ["value"],
      3,
      64,
      65536,
      512,
      16,
      64L,
    )
    .unwrap()
  let delivered : Array[Byte] = []
  // Explicit constructor port exercises chunk aggregation beneath the same
  // durable attempt/confirmation/reopen protocol; this is not Read funding.
  delivery.source.source.chunk_construction = Some(_ => Ok(()))
  let key = @publication.publication_index_storage_key(index, 65536, 512, 16).unwrap()
  let index_scope = @publication.PUBLICATION_STORE_INDEX_NAMESPACE
  let pointer = store.database.read(index_scope, key).unwrap()
  let first = delivery.next(3).unwrap()
  assert_false(first.eof)
  for byte in first.bytes {
    delivered.push(byte)
  }
  let changed = store.database
    .compare_exchange(
      index_scope,
      key,
      pointer.revision,
      @utf8.encode(native_payload_cid(token + "-replacement")),
    )
    .unwrap()
  assert_eq(delivery.confirm_chunk().unwrap(), 3L)
  while true {
    let chunk = delivery.next(3).unwrap()
    for byte in chunk.bytes {
      delivered.push(byte)
    }
    if chunk.bytes.length() > 0 {
      ignore(delivery.confirm_chunk().unwrap())
    }
    if chunk.eof {
      break
    }
  }
  let success = delivery
    .confirm_sink_finished("2026-09-20T01:00:02.000Z")
    .unwrap()
  assert_eq(@utf8.decode_lossy(Bytes::from_array(delivered)), "{\"value\":7}\n")
  assert_eq(success.confirmed_bytes, 12L)
  assert_eq(success.delivered_sha256, @sha.text_hex("{\"value\":7}\n").unwrap())
  assert_true(success.delivery_attempt_cid == delivery.attempt_cid())
  store.database
  .compare_exchange(index_scope, key, changed, pointer.body)
  .unwrap()
  |> ignore
  assert_true(
    store.begin_result_delivery(
      index,
      manifest,
      grant,
      retention,
      binding,
      info.material_generation_cid,
      "answer",
      "jsonl",
      success_attempt_id,
      "2026-09-20T01:00:00.000Z",
      schema_wire,
      ["value"],
      3,
      64,
      65536,
      512,
      16,
      64L,
    )
    is Err(ExistingDeliveryAttempt),
  )
  let cancelled_attempt_id = token + "-cancelled-attempt"
  let cancelled = store
    .begin_result_delivery(
      index,
      manifest,
      grant,
      retention,
      binding,
      info.material_generation_cid,
      "answer",
      "jsonl",
      cancelled_attempt_id,
      "2026-09-20T01:00:03.000Z",
      schema_wire,
      ["value"],
      3,
      64,
      65536,
      512,
      16,
      64L,
    )
    .unwrap()
  cancelled.source.source.chunk_construction = Some(_ => Ok(()))
  let exposed = cancelled.next(3).unwrap()
  assert_eq(exposed.bytes.length(), 3)
  let failure = cancelled
    .terminate(
      Some(1),
      true,
      "unknown_additional",
      Some(2),
      Some(native_payload_cid(token + "-failure")),
      "2026-09-20T01:00:05.000Z",
    )
    .unwrap()
  assert_eq(failure.state, "cancelled")
  assert_eq(failure.confirmed_bytes, 1L)
  let context = @publication.project_publication_request_context(
    fixture.request,
  ).unwrap()
  let lookup = (selected_store : Store, attempt_id : String) => {
    selected_store.with_publication_read(read => {
      read.lookup_result_delivery({
        namespace_id: context.namespace_id,
        authority_scope_cid: context.authority_scope_cid,
        run_definition_cid: context.run_definition_cid,
        principal_id: "principal",
        purpose: "download",
        result_name: "answer",
        attempt_id,
      })
    })
  }
  let saved_success = lookup(store, success_attempt_id).unwrap().unwrap()
  let durable_success = @publication.project_delivery_record(
    saved_success.record.unwrap(),
  ).unwrap()
  assert_eq(durable_success.state, "succeeded")
  assert_eq(
    durable_success.result_delivery_receipt_cid,
    Some(success.result_delivery_receipt_cid),
  )
  let saved_failure = lookup(store, cancelled_attempt_id).unwrap().unwrap()
  let durable_failure = @publication.project_delivery_record(
    saved_failure.record.unwrap(),
  ).unwrap()
  assert_eq(durable_failure.state, "cancelled")
  assert_eq(durable_failure.confirmed_byte_count, 1L)
  assert_true(store.close().unwrap())
  let reopened = open_store(library, root, authority, 256L, 8L, 65536L).unwrap()
  let durable_schema_wire = reopened
    .read_result_schema(info.result_schema_cid)
    .unwrap()
  assert_true(
    reopened.begin_result_delivery(
      index,
      manifest,
      grant,
      retention,
      binding,
      info.material_generation_cid,
      "answer",
      "jsonl",
      token + "-exhausted-attempt",
      "2026-09-20T01:00:06.000Z",
      durable_schema_wire,
      ["value"],
      3,
      64,
      65536,
      512,
      16,
      64L,
    )
    is Err(DeliveryGrantUsage(@publication.DeliveryGrantUsageExhausted)),
  )
  let reopened_success = lookup(reopened, success_attempt_id).unwrap().unwrap()
  assert_eq(
    @publication.project_delivery_record(reopened_success.record.unwrap()).unwrap().state,
    "succeeded",
  )
  reopened.reclaim_payload(info.material_generation_cid).unwrap()
  assert_true(reopened.inspect_payload(info.material_generation_cid) is Err(_))
  assert_true(reopened.close().unwrap())
}

///|
test "native lookup keeps retained admission without a streaming record unresolved" {
  guard native_payload_fixture("partial-delivery-admission", 256L)
    is Some((store, authority, _, _)) else {
    abort("Native delivery lookup requires its actual SQLite Store")
  }
  let token = "partial-delivery-" + @env.now().to_string()
  let fixture = native_commit_fixture(store, authority, token)
  commit_native_fixture(store, fixture).unwrap() |> ignore
  let grant = @publication.issue_result_read_grant(
    fixture.index,
    fixture.manifest,
    ["answer"],
    ["jsonl"],
    "principal",
    "download",
    native_payload_cid(token + "-ceiling"),
    64,
    1,
    "2026-09-21T00:00:00.000Z",
    native_payload_cid(token + "-authorization"),
    native_payload_cid(token + "-egress"),
    65536,
    512,
    16,
  ).unwrap()
  let attempt_id = token + "-original-opening"
  let attempt = @publication.issue_delivery_attempt(
    fixture.index,
    fixture.manifest,
    grant,
    "answer",
    "jsonl",
    attempt_id,
    "2026-09-20T01:00:00.000Z",
    65536,
    512,
    16,
  ).unwrap()
  // Persist the actual admission substeps, then stop before the next Owner
  // substep writes its initial record. No acceptance/terminal receipt is faked.
  store
  .with_write(store_write => put_publication_contract(store_write, grant))
  .unwrap()
  store
  .with_write(store_write => put_publication_contract(store_write, attempt))
  .unwrap()
  assert_true(
    store
    .with_write(store_write => {
      claim_result_read_grant_use(store_write, grant, attempt, 65536, 512, 16)
    })
    .unwrap(),
  )
  store
  .with_write(store_write => {
    claim_delivery_attempt(store_write, attempt_id, attempt)
  })
  .unwrap()
  let grant_cid = @publication.publication_contract_identity(grant)
  let before = store.database
    .read("result_read_grant_usage", grant_cid)
    .unwrap()
  let scope : @publication.DeliveryAttemptLookupScope = {
    namespace_id: "namespace_id",
    authority_scope_cid: fixture.authority_scope_cid,
    run_definition_cid: @publication.publication_contract_identity(
      fixture.run_definition,
    ),
    principal_id: "principal",
    purpose: "download",
    result_name: "answer",
    attempt_id,
  }
  let detached = store.with_write(write => Ok(write)).unwrap()
  assert_true(
    store.with_journal_publication_read(detached.read_access(), read => {
      read.lookup_result_delivery(scope)
    })
    is Err(InvalidConfiguration),
  )
  for _ in 0..<2 {
    guard store.with_publication_read(fn(read) {
        read.lookup_result_delivery(scope)
      })
      is Ok(Some(value)) else {
      fail("durable original admission is not absence")
    }
    assert_eq(
      @publication.publication_contract_identity(value.attempt),
      @publication.publication_contract_identity(attempt),
    )
    assert_true(value.record is None)
    assert_true(value.host_release_receipt is None)
  }
  let after = store.database.read("result_read_grant_usage", grant_cid).unwrap()
  assert_eq(after.body, before.body)
  assert_eq(after.revision, before.revision)
  assert_true(store.close().unwrap())
}

///|
test "native delivery limit failure keeps its reader until explicit close" {
  guard native_payload_fixture("delivery-limit", 128L)
    is Some((store, authority, _, _)) else {
    return
  }
  let token = "delivery-limit-" + @env.now().to_string()
  let request = native_payload_request(authority, token, 64L, row_count=1L)
  let writer = store.begin_payload(request).unwrap()
  writer.append(b"[{\"n\":123}]").unwrap()
  let info = writer.seal().unwrap()
  let stream = open_native_delivery_for_test(
    store,
    info.material_generation_cid,
    "json",
    "{\"n\":{\"nullable\":false,\"type\":\"integer\"}}",
    ["n"],
    4,
    64,
    { wire_bytes: 256, nodes: 8, depth: 4, },
    2L,
  ).unwrap()
  assert_eq(stream.next_for_test(1).unwrap().bytes, b"[")
  assert_true(stream.next_for_test(1) is Err(DeliveryLimit))
  assert_true(
    store.reclaim_payload(info.material_generation_cid) is Err(ReaderBusy),
  )
  stream.close().unwrap()
  store.reclaim_payload(info.material_generation_cid).unwrap()
  assert_true(store.close().unwrap())
}

///|
/// The Store's own allocation steps, as begin_payload takes them, stopped as
/// a killed process would: records and files are left, the writer is never
/// cancelled. `stage` names the stop: "recorded" before the area is created,
/// "allocated" after the file exists, "owned" after its ownership is durable.
fn native_stopped_allocation(
  store : Store,
  request : @payload.PublicationPayloadRequest,
  stage : String,
) -> (String, @filesystem.Writer?) {
  let key = record_key(request)
  let record = @payload.prepare_publication_payload_record(request)
  ignore(
    store.database
    .insert(
      "publication_payload",
      key,
      @utf8.encode(
        @payload.publication_payload_record_durable_json(record).unwrap(),
      ),
    )
    .unwrap(),
  )
  ignore(
    store.database
    .reserve_capacity(
      "publication_payload",
      key,
      @payload.publication_payload_request_max_bytes(request),
      1L,
      store.capacity_bytes,
      store.max_objects,
    )
    .unwrap(),
  )
  let reserved = store
    .with_write(store_write => {
      persist_transition(
        store_write,
        store,
        @payload.prepare_publication_payload_reserved(record).unwrap(),
      )
    })
    .unwrap()
  let writing = store
    .with_write(store_write => {
      persist_transition(
        store_write,
        store,
        @payload.prepare_publication_payload_writing(reserved).unwrap(),
      )
    })
    .unwrap()
  let name = allocation_name(
    request,
    store
    .with_read(store_read => next_allocation_ordinal(store_read, request))
    .unwrap(),
  )
  store
  .with_write(store_write => {
    record_allocation(store_write, store, key, { name, identity: None, })
  })
  .unwrap()
  if stage == "recorded" {
    return (name, None)
  }
  let identity = store.root.create_directory(name).unwrap()
  store
  .with_write(store_write => {
    record_allocation(store_write, store, key, {
      name,
      identity: Some(identity),
    })
  })
  .unwrap()
  let area = store.root.open_child(name).unwrap()
  let stopped = area.create_writer(ALLOCATION_FILE, 32L).unwrap()
  stopped.append(b"partial").unwrap()
  if stage == "owned" {
    ignore(
      store
      .with_write(store_write => {
        persist_transition(
          store_write,
          store,
          @payload.prepare_publication_payload_owned(
            writing,
            payload_ownership(stopped.ownership()),
          ).unwrap(),
        )
      })
      .unwrap(),
    )
  }
  (name, Some(stopped))
}

///|
test "native publication allocation uses the original name ordinal and exact SQLite successor" {
  guard native_payload_fixture("allocation-ordinal", 64L)
    is Some((store, authority, _, _)) else {
    return
  }
  let request = native_payload_request(authority, "selected", 32L)
  let foreign = native_payload_request(authority, "foreign", 32L)
  let foreign_store = native_payload_request(
    native_payload_cid("foreign-store"),
    "selected",
    32L,
  )
  let key = record_key(request)
  assert_eq(record_key(foreign_store), key)
  assert_true(store.begin_payload(foreign_store) is Err(StateCollision))
  let namespace_name = @payload.publication_payload_allocation_namespace()
  let foreign_body = @payload.encode_publication_payload_allocation(
    allocation_name(foreign, 7L),
    None,
  )
  store.database.insert(namespace_name, key, foreign_body).unwrap() |> ignore
  let original = store.database.read(namespace_name, key).unwrap()
  assert_true(
    store.with_read(read => next_allocation_ordinal(read, request))
    is Err(StateCollision),
  )
  let unchanged = store.database.read(namespace_name, key).unwrap()
  assert_eq(unchanged.revision, original.revision)
  assert_eq(unchanged.body, foreign_body)
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 0L)

  let prior_name = allocation_name(request, 7L)
  let prior_revision = store.database
    .compare_exchange(
      namespace_name,
      key,
      original.revision,
      @payload.encode_publication_payload_allocation(prior_name, None),
    )
    .unwrap()
  assert_not_eq(prior_revision, 7L)
  let writer = store.begin_payload(request).unwrap()
  let next_name = allocation_name(request, 8L)
  let identity = store.root.inspect_directory(next_name).unwrap().unwrap()
  let saved = store.database.read(namespace_name, key).unwrap()
  assert_eq(saved.revision, prior_revision + 2L)
  assert_eq(
    saved.body,
    allocation_body({ name: next_name, identity: Some(identity), }),
  )
  assert_eq(store.root.inspect_directory(prior_name).unwrap(), None)
  assert_true(
    store.database.compare_exchange(
      namespace_name, key, prior_revision, foreign_body,
    )
    is Err(@sqlite.Collision),
  )
  let after_refusal = store.database.read(namespace_name, key).unwrap()
  assert_eq(after_refusal.revision, saved.revision)
  assert_eq(after_refusal.body, saved.body)

  writer.cancel().unwrap()
  assert_eq(store.root.inspect_directory(next_name).unwrap(), None)
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 0L)
  assert_true(store.close().unwrap())
}

///|
test "native publication recovery reclaims an allocation stopped before or after its ownership is durable and leaves foreign staging" {
  guard native_payload_fixture("allocation-window", 4096L)
    is Some((store, authority, _, _)) else {
    return
  }
  // The root's capacity namespace is shared with the other tests' Stores,
  // some of which keep a sealed payload: only this test's delta is checked.
  let base = store.capacity_usage().unwrap().reserved_bytes
  for stage in ["allocated", "owned"] {
    let request = native_payload_request(
      authority,
      "allocation-window-" + stage + "-" + @env.now().to_string(),
      32L,
    )
    // A foreign file at the public staging name that no record owns.
    let public_name = @payload.publication_payload_staging_name(request)
    let foreign = store.root.create_writer(public_name, 32L).unwrap()
    foreign.append(b"foreign").unwrap()
    let foreign_before = store.root
      .inspect_generation(public_name)
      .unwrap()
      .unwrap()
    let (name, stopped) = native_stopped_allocation(store, request, stage)
    assert_eq(store.capacity_usage().unwrap().reserved_bytes, base + 32L)
    assert_true(store.root.inspect_directory(name).unwrap() is Some(_))
    // Recovery, as the next Store open runs it: the area the Store proved
    // it created goes with its file, the capacity is released, and the
    // foreign file stays.
    let recovered = store.recover().unwrap()
    assert_eq(recovered.reclaimed, 1)
    assert_eq(store.root.inspect_directory(name).unwrap(), None)
    assert_eq(
      store.root.inspect_generation(public_name).unwrap(),
      Some(foreign_before),
    )
    assert_eq(store.capacity_usage().unwrap().reserved_bytes, base)
    // The same request is reclaimed once; a second recovery changes nothing.
    assert_eq(store.recover().unwrap().reclaimed, 0)
    assert_eq(
      store.root.inspect_generation(public_name).unwrap(),
      Some(foreign_before),
    )
    ignore(stopped)
    foreign.cancel().unwrap()
  }
  assert_true(store.close().unwrap())
}

///|
test "native publication close rejects a missing or replaced unselected sealed payload" {
  for replace in [false, true] {
    guard native_payload_fixture("close-unselected-\{replace}", 64L)
      is Some((store, authority, _, _)) else {
      return
    }
    let chosen = store
      .begin_payload(native_payload_request(authority, "chosen", 16L))
      .unwrap()
    chosen.append(b"chosen").unwrap()
    let selected = chosen.seal().unwrap()
    let other = store
      .begin_payload(native_payload_request(authority, "unselected", 16L))
      .unwrap()
    other.append(b"other").unwrap()
    let unselected = other.seal().unwrap()
    let replacement = if replace {
      let writer = store.root.create_writer("replacement-stage", 16L).unwrap()
      writer.append(b"other").unwrap()
      Some(writer)
    } else {
      None
    }
    store.root
    .reclaim_generation(unselected.object_name, unselected.generation)
    .unwrap()
    if replacement is Some(writer) {
      let generation = writer.seal(unselected.object_name).unwrap()
      assert_eq(generation.size, unselected.generation.size)
      assert_not_eq(generation.inode, unselected.generation.inode)
      assert_true(
        store.open_payload_reader(
          unselected.material_generation_cid,
          expected_seal=unselected,
        )
        is Err(Filesystem(@filesystem.GenerationMismatch)),
      )
      assert_true(store.active_readers.is_empty())
      assert_eq(
        store.root.inspect_generation(unselected.object_name).unwrap(),
        Some(generation),
      )
    }
    let reader = store
      .open_payload_reader(selected.material_generation_cid)
      .unwrap()
    assert_eq(reader.next(16).unwrap().bytes, b"chosen")
    reader.finish().unwrap()
    assert_true(
      store.close() is Err(Filesystem(@filesystem.GenerationMismatch)),
    )
    assert_false(store.closed)
    assert_eq(store.capacity_usage().unwrap().reserved_objects, 2L)
    // This fixture deliberately leaves inconsistent durable state. Release
    // its physical owners after checking that ordinary close refused it.
    ignore(store.database.close_checked().unwrap())
    store.lock.unwrap().close_checked().unwrap()
    store.root.close().unwrap()
  }
}

///|
test "native publication close reclaims a stopped allocation and releases its capacity" {
  guard native_payload_fixture("close-reclaim", 64L)
    is Some((store, authority, library, root)) else {
    return
  }
  let writer = store
    .begin_payload(native_payload_request(authority, "retained", 16L))
    .unwrap()
  writer.append(b"retained").unwrap()
  let retained = writer.seal().unwrap()
  let stopped = native_payload_request(authority, "stopped-before-seal", 32L)
  let (name, stopped_file) = native_stopped_allocation(store, stopped, "owned")
  stopped_file.unwrap().close_retaining_files().unwrap()
  let reserved = store.capacity_usage().unwrap()
  assert_eq((reserved.reserved_bytes, reserved.reserved_objects), (48L, 2L))
  assert_true(store.root.inspect_directory(name).unwrap() is Some(_))
  assert_true(store.close().unwrap())

  let reopened = open_store(library, root, authority, 64L, 8L, 65536L).unwrap()
  let released = reopened.capacity_usage().unwrap()
  assert_eq((released.reserved_bytes, released.reserved_objects), (16L, 1L))
  assert_eq(reopened.root.inspect_directory(name).unwrap(), None)
  reopened.inspect_payload(retained.material_generation_cid).unwrap() |> ignore
  assert_eq(reopened.recover().unwrap().reclaimed, 0)
  assert_true(reopened.close().unwrap())
}

///|
test "native publication allocation preparation failures reclaim the acquired area" {
  guard native_payload_fixture("allocation-failure", 4096L)
    is Some((store, authority, _, _)) else {
    return
  }
  let base = store.capacity_usage().unwrap()
  for step in ["identity", "open", "writer"] {
    let request = native_payload_request(
      authority,
      "allocation-failure-" + step + "-" + @env.now().to_string(),
      32L,
    )
    let name = allocation_name(request, 1L)
    let issue = Filesystem(@filesystem.WriterCreate("injected-" + step))
    let injected = Ref(false)
    store.allocation_failure.val = Some(fn(actual) {
      if actual == step && !injected.val {
        injected.val = true
        Some(issue)
      } else {
        None
      }
    })
    guard store.begin_payload(request) is Err(actual) else {
      fail("allocation preparation fault was not injected")
    }
    assert_true(
      actual is Filesystem(@filesystem.WriterCreate(message)) &&
      message == "injected-" + step,
    )
    store.allocation_failure.val = None
    assert_eq(store.root.inspect_directory(name).unwrap(), None)
    let usage = store.capacity_usage().unwrap()
    assert_eq(usage.reserved_bytes, base.reserved_bytes)
    assert_eq(usage.reserved_objects, base.reserved_objects)
    assert_eq(store.recover().unwrap().reclaimed, 0)
  }
  assert_true(store.close().unwrap())
}

///|
test "native publication nonempty allocation keeps capacity and does not delete unrelated files" {
  guard native_payload_fixture("allocation-not-empty", 4096L)
    is Some((store, authority, _, _)) else {
    return
  }
  let base = store.capacity_usage().unwrap()
  let request = native_payload_request(
    authority,
    "allocation-not-empty-" + @env.now().to_string(),
    32L,
  )
  let name = allocation_name(request, 1L)
  let unrelated : Ref[@filesystem.Writer?] = Ref(None)
  store.allocation_failure.val = Some(fn(step) {
    if step == "writer" {
      let file = store.root
        .open_child(name)
        .unwrap()
        .create_writer("unrelated", 16L)
        .unwrap()
      file.append(b"foreign").unwrap()
      unrelated.val = Some(file)
      Some(Filesystem(@filesystem.WriterCreate("injected-writer")))
    } else {
      None
    }
  })
  assert_true(store.begin_payload(request) is Err(CleanupPending))
  store.allocation_failure.val = None
  let identity = store.root.inspect_directory(name).unwrap()
  let before = store.root
    .open_child(name)
    .unwrap()
    .inspect_generation("unrelated")
    .unwrap()
  let cleanup = store.acquire_payload_cleanup(request).unwrap()
  assert_true(cleanup.retry() is Err(CleanupPending))
  assert_true(cleanup.pending())
  assert_eq(store.root.inspect_directory(name).unwrap(), identity)
  assert_eq(
    store.root
    .open_child(name)
    .unwrap()
    .inspect_generation("unrelated")
    .unwrap(),
    before,
  )
  assert_eq(
    store.capacity_usage().unwrap().reserved_bytes,
    base.reserved_bytes + 32L,
  )
  unrelated.val.unwrap().cancel().unwrap()
  assert_true(cleanup.retry().unwrap())
  assert_false(cleanup.retry().unwrap())
  assert_eq(store.root.inspect_directory(name).unwrap(), None)
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, base.reserved_bytes)
  assert_true(store.close().unwrap())
}

///|
test "native publication allocation creation sync failure retains its exact cleanup owner" {
  guard native_payload_fixture("allocation-create-sync", 4096L)
    is Some((store, authority, _, _)) else {
    return
  }
  let base = store.capacity_usage().unwrap()
  let request = native_payload_request(
    authority,
    "allocation-create-sync-" + @env.now().to_string(),
    32L,
  )
  let name = allocation_name(request, 1L)
  // Actual mkdir succeeds, but the first durability confirmation and the
  // cleanup's directory sync fail. This is not a simulated create result.
  test_fail_root_sync(store.root, 2)
  assert_true(store.begin_payload(request) is Err(CleanupPending))
  assert_eq(
    store.capacity_usage().unwrap().reserved_bytes,
    base.reserved_bytes + 32L,
  )
  let cleanup = store.acquire_payload_cleanup(request).unwrap()
  assert_true(cleanup.pending())
  assert_true(cleanup.retry().unwrap())
  assert_false(cleanup.pending())
  assert_false(cleanup.retry().unwrap())
  assert_eq(store.root.inspect_directory(name).unwrap(), None)
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, base.reserved_bytes)
  assert_true(store.close().unwrap())
}

///|
#borrow(root)
extern "C" fn test_fail_created_directory_inspect(
  root : @filesystem.Root,
  failures : Int32,
) -> Unit = "actql_native_filesystem_test_fail_created_directory_inspect"

///|
test "native publication allocation without confirmed identity stays pending" {
  guard native_payload_fixture("allocation-inspect", 4096L)
    is Some((store, authority, _, _)) else {
    return
  }
  let base = store.capacity_usage().unwrap().reserved_bytes
  let request = native_payload_request(
    authority,
    "allocation-inspect-" + @env.now().to_string(),
    32L,
  )
  let name = allocation_name(request, 1L)
  test_fail_created_directory_inspect(store.root, 1)
  assert_true(store.begin_payload(request) is Err(CleanupPending))
  let directory = store.root.inspect_directory(name).unwrap().unwrap()
  assert_true(
    store
    .with_read(store_read => recorded_allocation(store_read, request))
    .unwrap()
    is Some({ identity: None, .. }),
  )
  let cleanup = store.acquire_payload_cleanup(request).unwrap()
  assert_true(cleanup.retry() is Err(RecoveryRequired))
  assert_true(cleanup.pending())
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, base + 32L)
  assert_eq(store.root.inspect_directory(name).unwrap(), Some(directory))
  // Test-fixture disposal uses the separately captured identity, not a
  // product repair API or an inferred ownership record.
  assert_true(store.root.remove_directory(name, directory).unwrap())
  assert_true(cleanup.retry().unwrap())
  assert_false(cleanup.retry().unwrap())
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, base)
  assert_true(store.close().unwrap())
}

///|
test "native publication failed allocation ownership keeps cleanup and capacity until retry" {
  guard native_payload_fixture("allocation-owner-retry", 4096L)
    is Some((store, authority, _, _)) else {
    return
  }
  let base = store.capacity_usage().unwrap()
  let request = native_payload_request(
    authority,
    "allocation-owner-retry-" + @env.now().to_string(),
    32L,
  )
  let key = record_key(request)
  let name = allocation_name(request, 1L)
  store.allocation_failure.val = Some(fn(step) {
    if step == "identity" {
      Some(Database(@sqlite.DatabaseClosed))
    } else {
      None
    }
  })
  assert_true(store.begin_payload(request) is Err(CleanupPending))
  let identity = store.root.inspect_directory(name).unwrap().unwrap()
  assert_true(
    store.pending_allocations.get(key) is Some({ identity: Some(owned), .. }) &&
    owned == identity,
  )
  assert_eq(
    store.capacity_usage().unwrap().reserved_bytes,
    base.reserved_bytes + 32L,
  )
  assert_true(store.begin_payload(request) is Err(RecoveryRequired))
  let cleanup = store.acquire_payload_cleanup(request).unwrap()
  assert_true(cleanup.retry() is Err(Database(@sqlite.DatabaseClosed)))
  assert_true(cleanup.pending())
  assert_true(store.close() is Err(Database(@sqlite.DatabaseClosed)))
  assert_eq(store.root.inspect_directory(name).unwrap(), Some(identity))
  assert_true(
    @payload.publication_payload_record_state(
      store.with_read(store_read => load_record(store_read, key)).unwrap(),
    ) !=
    @payload.Reclaimed,
  )
  store.allocation_failure.val = None
  assert_true(cleanup.retry().unwrap())
  assert_false(cleanup.pending())
  assert_false(cleanup.retry().unwrap())
  assert_false(store.pending_allocations.contains(key))
  assert_eq(store.root.inspect_directory(name).unwrap(), None)
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, base.reserved_bytes)
  assert_true(store.close().unwrap())
  assert_false(store.close().unwrap())
}

///|
test "native publication allocation preparation cleanup survives sync failure and restart" {
  guard native_payload_fixture("allocation-failure-restart", 4096L)
    is Some((initial, authority, library, root)) else {
    return
  }
  let base = initial.capacity_usage().unwrap()
  let current = Ref(initial)
  for step in ["identity", "open", "writer"] {
    let store = current.val
    let request = native_payload_request(
      authority,
      "allocation-restart-" + step + "-" + @env.now().to_string(),
      32L,
    )
    let name = allocation_name(request, 1L)
    let foreign_name = @payload.publication_payload_staging_name(request)
    let foreign = store.root.create_writer(foreign_name, 16L).unwrap()
    foreign.append(b"foreign").unwrap()
    let before = store.root.inspect_generation(foreign_name).unwrap()
    let injected = Ref(false)
    store.allocation_failure.val = Some(fn(actual) {
      if actual == step && !injected.val {
        injected.val = true
        test_fail_root_sync(store.root, 1)
        Some(Filesystem(@filesystem.WriterCreate("injected-" + step)))
      } else {
        None
      }
    })
    assert_true(store.begin_payload(request) is Err(CleanupPending))
    assert_eq(
      store.capacity_usage().unwrap().reserved_bytes,
      base.reserved_bytes + 32L,
    )
    assert_true(
      @payload.publication_payload_record_state(
        store
        .with_read(store_read => load_record(store_read, record_key(request)))
        .unwrap(),
      )
      is @payload.Reclaiming,
    )
    // Simulate process death: no Store cleanup or mutation of its payload records.
    store.database.close()
    assert_true(store.lock.unwrap().close())
    let reopened = open_store(library, root, authority, 4096L, 8L, 65536L).unwrap()
    assert_eq(reopened.recover().unwrap().reclaimed, 1)
    assert_eq(reopened.root.inspect_directory(name).unwrap(), None)
    assert_eq(reopened.root.inspect_generation(foreign_name).unwrap(), before)
    assert_eq(
      reopened.capacity_usage().unwrap().reserved_bytes,
      base.reserved_bytes,
    )
    assert_eq(
      reopened.capacity_usage().unwrap().reserved_objects,
      base.reserved_objects,
    )
    assert_eq(reopened.recover().unwrap().reclaimed, 0)
    foreign.cancel().unwrap()
    current.val = reopened
  }
  assert_true(current.val.close().unwrap())
}

///|
test "native publication recovery never takes what stands at an allocation name it did not create" {
  guard native_payload_fixture("allocation-foreign", 4096L)
    is Some((initial, authority, library, root)) else {
    return
  }
  let current = Ref(initial)
  let store = current.val
  let base = store.capacity_usage().unwrap().reserved_bytes
  // First a foreign file at the name; then a foreign directory holding a
  // file. In both, the Store recorded the name and stopped before creating
  // the area (or its creation conflicted and the stop came before the
  // failure was made durable): ownership is ambiguous after a stop. The
  // record and capacity remain pending; nothing at the name is touched.
  for kind in ["file", "directory"] {
    let store = current.val
    let request = native_payload_request(
      authority,
      "allocation-foreign-" + kind + "-" + @env.now().to_string(),
      32L,
    )
    let name = allocation_name(request, 1L)
    let foreign_file = if kind == "file" {
      store.root.create_writer(name, 32L).unwrap()
    } else {
      ignore(store.root.create_directory(name).unwrap())
      store.root
      .open_child(name)
      .unwrap()
      .create_writer(ALLOCATION_FILE, 32L)
      .unwrap()
    }
    foreign_file.append(b"foreign").unwrap()
    let before = if kind == "file" {
      store.root.inspect_generation(name).unwrap().unwrap()
    } else {
      store.root
      .open_child(name)
      .unwrap()
      .inspect_generation(ALLOCATION_FILE)
      .unwrap()
      .unwrap()
    }
    let (recorded, _) = native_stopped_allocation(store, request, "recorded")
    assert_eq(recorded, name)
    // The Store's own creation at that name is a conflict, never a claim.
    assert_true(store.root.create_directory(name) is Err(@filesystem.Conflict))
    assert_eq(store.capacity_usage().unwrap().reserved_bytes, base + 32L)
    assert_true(store.recover() is Err(RecoveryRequired))
    assert_eq(store.capacity_usage().unwrap().reserved_bytes, base + 32L)
    assert_true(store.begin_payload(request) is Err(RecoveryRequired))
    let cleanup = store.acquire_payload_cleanup(request).unwrap()
    assert_true(cleanup.retry() is Err(RecoveryRequired))
    assert_true(cleanup.pending())
    assert_true(store.close() is Err(RecoveryRequired))
    assert_eq(
      store
      .with_read(store_read => next_allocation_ordinal(store_read, request))
      .unwrap(),
      2L,
    )
    let durable_before = store.database
      .read("publication_payload", record_key(request))
      .unwrap()
    assert_true(
      @payload.publication_payload_record_state(
        store
        .with_read(store_read => load_record(store_read, record_key(request)))
        .unwrap(),
      )
      is @payload.Reclaiming,
    )
    // Simulate losing the live process's knowledge, then re-open.
    store.database.close()
    assert_true(store.lock.unwrap().close())
    let reopened = open_store(library, root, authority, 4096L, 8L, 65536L).unwrap()
    assert_true(reopened.recover() is Err(RecoveryRequired))
    assert_eq(reopened.capacity_usage().unwrap().reserved_bytes, base + 32L)
    assert_eq(
      reopened.database
      .read("publication_payload", record_key(request))
      .unwrap().body,
      durable_before.body,
    )
    assert_true(reopened.begin_payload(request) is Err(RecoveryRequired))
    let after = if kind == "file" {
      store.root.inspect_generation(name).unwrap().unwrap()
    } else {
      store.root
      .open_child(name)
      .unwrap()
      .inspect_generation(ALLOCATION_FILE)
      .unwrap()
      .unwrap()
    }
    assert_eq(after, before)
    // The next allocation of the same request never returns to that name.
    assert_eq(
      reopened
      .with_read(store_read => next_allocation_ordinal(store_read, request))
      .unwrap(),
      2L,
    )
    foreign_file.cancel().unwrap()
    if kind == "directory" {
      let identity = reopened.root.inspect_directory(name).unwrap().unwrap()
      assert_true(reopened.root.remove_directory(name, identity).unwrap())
    }
    // Only this test's separate, known foreign owner removed its entry.
    // Absence is then synchronized by the existing reclaim owner.
    let retry = reopened.acquire_payload_cleanup(request).unwrap()
    assert_true(retry.retry().unwrap())
    assert_false(retry.retry().unwrap())
    assert_eq(reopened.capacity_usage().unwrap().reserved_bytes, base)
    current.val = reopened
  }
  assert_true(current.val.close().unwrap())
}

///|
// Executed only by a Native fixture with explicitly installed SQLite/root.
// Reopening never grants original Run custody or authorization.
test "Native original Store restoration refuses missing marker and database without initialization" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY")
    is Some(library_path) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_STORE_ROOT") is Some(root_path) else {
    return
  }
  let library = @sqlite.load_library(library_path).unwrap()
  let root = @filesystem.open_root(root_path).unwrap()
  let name = "reopen-missing-" + @env.now().to_string()
  root.create_directory(name).unwrap() |> ignore
  let selected = root_path + "/" + name
  let child = root.open_child(name).unwrap()
  let authority = native_payload_cid("existing-store-authority")
  guard open_store_owned_with_custody(
      StandaloneJournal(library),
      selected,
      authority,
      64L,
      8L,
      65536L,
      true,
    )
    is Err(CleanupRequired(failure)) else {
    fail("missing Store format marker must retain its open failure")
  }
  assert_true(failure.issue() is UnknownStoreFormat(_))
  failure.retry_cleanup().unwrap()
  assert_true(
    child.inspect_generation("publication-format.json").unwrap() is None,
  )
  assert_true(
    child.inspect_generation(".actql-publication.sqlite3").unwrap() is None,
  )
  let marker_root = @filesystem.open_root(selected).unwrap()
  admit_store_format(marker_root, selected, true).unwrap()
  marker_root.close().unwrap()
  assert_true(
    admit_store_format(marker_root, selected, false) is Err(StoreFormatIo(path)) &&
    path == selected,
  )
  let marker = child
    .inspect_generation("publication-format.json")
    .unwrap()
    .unwrap()
  guard open_store_owned_with_custody(
      StandaloneJournal(library),
      selected,
      authority,
      64L,
      8L,
      65536L,
      true,
    )
    is Err(CleanupRequired(failure)) else {
    fail("missing Store database must retain its open failure")
  }
  assert_true(failure.issue() is Database(_))
  failure.retry_cleanup().unwrap()
  assert_eq(
    child.inspect_generation("publication-format.json").unwrap(),
    Some(marker),
  )
  assert_true(
    child.inspect_generation(".actql-publication.sqlite3").unwrap() is None,
  )
}

///|
test "Native original Store restoration reuses durable payload and exact database custody" {
  guard @env.get_env_var("ACTQL_TEST_NATIVE_SQLITE_LIBRARY")
    is Some(library_path) &&
    @env.get_env_var("ACTQL_TEST_NATIVE_STORE_ROOT") is Some(root_path) else {
    return
  }
  let library = @sqlite.load_library(library_path).unwrap()
  let root = @filesystem.open_root(root_path).unwrap()
  let name = "reopen-original-" + @env.now().to_string()
  root.create_directory(name).unwrap() |> ignore
  let selected = root_path + "/" + name
  let authority = native_payload_cid("retained-store-authority")
  let original = open_store(library, selected, authority, 16L, 8L, 65536L).unwrap()
  let request = native_payload_request(authority, name, 16L)
  let writer = original.begin_payload(request).unwrap()
  writer.append(b"exact-original").unwrap()
  let info = writer.seal().unwrap()
  let custody = original.custody_location().unwrap()
  assert_true(original.close().unwrap())
  let restored = open_store_owned_with_custody(
    StandaloneJournal(library),
    selected,
    authority,
    16L,
    8L,
    65536L,
    true,
  ).unwrap()
  assert_eq(restored.custody_location().unwrap(), custody)
  assert_eq(
    restored.reconcile_payload(request).unwrap().unwrap().material_generation_cid,
    info.material_generation_cid,
  )
  let reader = restored
    .open_payload_reader(info.material_generation_cid)
    .unwrap()
  assert_eq(reader.next(16).unwrap().bytes, b"exact-original")
  assert_true(reader.next(1).unwrap().eof)
  reader.close().unwrap()
  assert_eq(restored.capacity_usage().unwrap().reserved_bytes, 16L)
  restored.reclaim_payload(info.material_generation_cid).unwrap()
  assert_eq(restored.capacity_usage().unwrap().reserved_bytes, 0L)
  assert_true(restored.close().unwrap())
}

///|
test "independent Native Store fixtures cannot consume another case retained capacity" {
  guard native_payload_fixture("retained-fixture-capacity", 128L)
    is Some((first, authority, library, original_root)) else {
    return
  }
  let request = native_payload_request(authority, "retained-fixture", 128L)
  let writer = first.begin_payload(request).unwrap()
  writer.append(Bytes::make(128, b'\x00')).unwrap()
  let retained = writer.seal().unwrap()
  assert_eq(first.capacity_usage().unwrap().reserved_bytes, 128L)
  assert_true(first.close().unwrap())
  // Closing preserves the first case's durable allocation. Reusing that same
  // root for an unrelated test cannot pretend the capacity became fresh.
  let same = open_store(library, original_root, authority, 128L, 8L, 65536L).unwrap()
  assert_true(
    same.begin_payload(
      native_payload_request(authority, "unrelated-on-shared", 64L),
    )
    is Err(Database(@sqlite.CapacityExceeded)),
  )
  guard native_payload_fixture("fresh-fixture-capacity", 128L)
    is Some((fresh, fresh_authority, _, fresh_root)) else {
    fail("second Native Store fixture unavailable")
  }
  assert_true(fresh_root != original_root)
  assert_eq(fresh.capacity_usage().unwrap().reserved_bytes, 0L)
  let independent = fresh
    .begin_payload(
      native_payload_request(fresh_authority, "independent-fresh", 64L),
    )
    .unwrap()
  independent.cancel().unwrap()
  assert_eq(same.capacity_usage().unwrap().reserved_bytes, 128L)
  same.reclaim_payload(retained.material_generation_cid).unwrap()
  assert_true(same.close().unwrap())
  assert_true(fresh.close().unwrap())
}

///|
test "native publication recovery refuses a foreign Intent before any durable transition" {
  guard native_payload_fixture("foreign-intent-recovery", 32L)
    is Some((store, authority, _, _)) else {
    return
  }
  let foreign = native_payload_cid(authority + "-foreign")
  assert_true(foreign != authority)
  let request = native_payload_request(foreign, "retained-intent", 16L)
  let key = record_key(request)
  let initial = @payload.prepare_publication_payload_record(request)
  let body = @utf8.encode(
    @payload.publication_payload_record_durable_json(initial).unwrap(),
  )
  // Seed only the actual durable metadata and reservation an interrupted
  // foreign owner could have left before opening an allocation.
  store
  .with_write(store_write => {
    store.admit_initial_payload(store_write, request, key, body)
  })
  .unwrap()
  let before = store.database.read("publication_payload", key).unwrap()
  assert_eq(before.revision, 0L)
  assert_eq(before.body, body)
  let result = store.recover()
  let after = store.database.read("publication_payload", key).unwrap()
  assert_true(result is Err(StateCollision))
  assert_eq(after.revision, before.revision)
  assert_eq(after.body, before.body)
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 16L)
  assert_eq(store.capacity_usage().unwrap().reserved_objects, 1L)

  // Retire only the exact injected negative control, then prove the same
  // recovery operation still advances an admissible original and closes.
  store.database.begin_immediate().unwrap()
  store.database
  .remove_exact("publication_payload", key, after.revision, after.body)
  .unwrap()
  assert_true(
    store.database
    .release_capacity_in_transaction("publication_payload", key, 16L, 1L)
    .unwrap(),
  )
  store.database.commit().unwrap()
  let original = native_payload_request(authority, "same-store", 16L)
  let original_body = @utf8.encode(
    @payload.publication_payload_record_durable_json(
      @payload.prepare_publication_payload_record(original),
    ).unwrap(),
  )
  store
  .with_write(store_write => {
    store.admit_initial_payload(
      store_write,
      original,
      record_key(original),
      original_body,
    )
  })
  .unwrap()
  assert_eq(store.recover().unwrap().reclaimed, 1)
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 0L)
  assert_true(store.close().unwrap())
}

///|
test "native publication confirms only the exact SQLite collision successor" {
  guard native_payload_fixture("transition-collision-successor", 32L)
    is Some((store, authority, _, _)) else {
    return
  }
  let unrelated_request = native_payload_request(
    authority, "collision-other", 16L,
  )
  let unrelated_record = @payload.prepare_publication_payload_record(
    unrelated_request,
  )
  let unrelated_transition = @payload.prepare_publication_payload_reserved(
    unrelated_record,
  ).unwrap()
  let unrelated_body = @utf8.encode(
    @payload.publication_payload_transition_durable_json(unrelated_transition).unwrap(),
  )
  for (token, exact) in [("collision-first", true), ("collision-wrong", false)] {
    let request = native_payload_request(authority, token, 16L)
    let key = record_key(request)
    let initial = @payload.prepare_publication_payload_record(request)
    let body = @utf8.encode(
      @payload.publication_payload_record_durable_json(initial).unwrap(),
    )
    store
    .with_write(store_write => {
      store.admit_initial_payload(store_write, request, key, body)
    })
    .unwrap()
    let transition = @payload.prepare_publication_payload_reserved(initial).unwrap()
    let exact_body = @utf8.encode(
      @payload.publication_payload_transition_durable_json(transition).unwrap(),
    )
    assert_eq(unrelated_body.length(), exact_body.length())
    assert_true(unrelated_body != exact_body)
    let actual_body = if exact { exact_body } else { unrelated_body }
    // The known SQLite successor is already durable while the original
    // live record still offers expected revision 0.
    assert_eq(
      store.database
      .compare_exchange("publication_payload", key, 0L, actual_body)
      .unwrap(),
      1L,
    )
    let result = store.with_write(store_write => {
      persist_transition(store_write, store, transition)
    })
    let observed = store.database.read("publication_payload", key).unwrap()
    assert_eq(observed.revision, 1L)
    assert_eq(observed.body, actual_body)
    if exact {
      assert_true(result is Ok(_))
      assert_true(
        @payload.publication_payload_record_state(initial) is @payload.Reserved,
      )
    } else {
      assert_true(result is Err(StateCollision))
      assert_true(
        @payload.publication_payload_record_state(initial) is @payload.Intent,
      )
      store.database.begin_immediate().unwrap()
      store.database
      .remove_exact("publication_payload", key, 1L, actual_body)
      .unwrap()
      assert_true(
        store.database
        .release_capacity_in_transaction("publication_payload", key, 16L, 1L)
        .unwrap(),
      )
      store.database.commit().unwrap()
    }
  }
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 16L)
  assert_eq(store.recover().unwrap().reclaimed, 1)
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 0L)
  assert_true(store.close().unwrap())
}

///|
test "Native cancelled save proof survives reopen and loses preallocation status with the first reservation" {
  guard native_payload_fixture("save-entry", 4096L)
    is Some((fixture_store, authority, library, root)) else {
    fail("original SQLite fixture is required")
  }
  let fixture = native_commit_fixture(fixture_store, authority, "save-entry")
  assert_true(fixture_store.close().unwrap())
  let parent = @filesystem.open_root(root).unwrap()
  parent.create_directory("state").unwrap() |> ignore
  let expected_root = parent.create_directory("results").unwrap()
  parent.close().unwrap()
  let state = @filesystem.open_root(root + "/state").unwrap()
  let name = @run_host.client_local_journal_database_filename()
  let path = root + "/state/" + name
  let open_combined = (database : @sqlite.Database) => {
    let original = state.inspect_generation(name).unwrap().unwrap()
    open_store_owned_with_custody(
      CombinedJournal(
        (
          database,
          state,
          { device: original.device, inode: original.inode, },
          @run_host.ClientPublicationClockConfirmation::new(),
        ),
      ),
      root + "/results",
      authority,
      4096L,
      8L,
      65536L,
      false,
      root_ownership=Some(expected_root),
    ).unwrap()
  }
  let database = library.open_database(path, 65536L).unwrap()
  let store = open_combined(database)
  let run = fixture.run_definition
  let attempt = fixture.attempt
  let run_cid = @publication.publication_contract_identity(run)
  let binding = @run_host.client_publication_store_binding_body(
    "namespace_id",
    authority,
    expected_root.device,
    expected_root.inode,
  ).unwrap()
  assert_true(
    store.confirm_cancelled_save_before_allocation(run_cid, binding)
    is Ok(false),
  )
  store.retain_cancellable_save_entry(run, attempt, binding).unwrap()
  store.close().unwrap() |> ignore
  database.close_checked().unwrap()

  let database = library.open_existing_database(path, 65536L).unwrap()
  let store = open_combined(database)
  assert_true(
    store.confirm_cancelled_save_before_allocation(run_cid, binding) is Ok(true),
  )
  assert_true(
    store.confirm_cancelled_save_before_allocation(
      native_payload_cid("foreign"),
      binding,
    )
    is Ok(false),
  )
  assert_true(
    store.confirm_cancelled_save_before_allocation(run_cid, "foreign")
    is Err(StateCollision),
  )
  let request = (capacity : Int64) => {
    @payload.prepare_publication_payload_request(
      authority,
      @publication.publication_contract_identity(attempt),
      native_payload_cid("save-entry-result"),
      @publication.publication_contract_identity(fixture.definitions[0]),
      native_payload_cid("save-entry-relation"),
      native_payload_cid("save-entry-schema"),
      @publication.publication_contract_identity(fixture.orderings[0]),
      native_payload_cid("save-entry-codec"),
      capacity,
      1L,
    ).unwrap()
  }
  assert_true(store.begin_run_payload(request(4097L), attempt, run) is Err(_))
  assert_true(
    store.confirm_cancelled_save_before_allocation(run_cid, binding) is Ok(true),
  )
  let writer = store.begin_run_payload(request(64L), attempt, run).unwrap()
  assert_true(
    store.confirm_cancelled_save_before_allocation(run_cid, binding)
    is Ok(false),
  )
  writer.cancel().unwrap() |> ignore
  store.close().unwrap() |> ignore
  database.close_checked().unwrap()
  state.close().unwrap()
}

///|
fn native_result_staging_test_store(
  label : String,
  capacity : Int64,
) -> (
  Store,
  @sqlite.Database,
  @filesystem.Root,
  String,
  NativePublicationCommitFixture,
  @sqlite.Library,
  String,
) raise {
  let (fixture_store, authority, library, root) = native_payload_fixture(
    label, capacity,
  ).unwrap()
  let fixture = native_commit_fixture(fixture_store, authority, label)
  assert_true(fixture_store.close().unwrap())
  let parent = @filesystem.open_root(root).unwrap()
  parent.create_directory("state").unwrap() |> ignore
  let output_root = parent.create_directory("results").unwrap()
  parent.close().unwrap()
  let state = @filesystem.open_root(root + "/state").unwrap()
  let name = @run_host.client_local_journal_database_filename()
  let database = library.open_database(root + "/state/" + name, 65536L).unwrap()
  let original = state.inspect_generation(name).unwrap().unwrap()
  let store = open_store_owned_with_custody(
    CombinedJournal(
      (
        database,
        state,
        { device: original.device, inode: original.inode, },
        @run_host.ClientPublicationClockConfirmation::new(),
      ),
    ),
    root + "/results",
    authority,
    capacity,
    8L,
    65536L,
    false,
    root_ownership=Some(output_root),
  ).unwrap()
  (store, database, state, authority, fixture, library, root)
}

///|
fn reopen_native_result_staging_test_store(
  library : @sqlite.Library,
  root : String,
  state : @filesystem.Root,
  output_root : @filesystem.NativeFileOwnership,
  authority : String,
  capacity : Int64,
  preserve_abandoned_results~ : Bool = false,
) -> (Store, @sqlite.Database) {
  let name = @run_host.client_local_journal_database_filename()
  let journal = state.inspect_generation(name).unwrap().unwrap()
  let database = library
    .open_existing_database(root + "/state/" + name, 65536L)
    .unwrap()
  let store = open_store_owned_with_custody(
    CombinedJournal(
      (
        database,
        state,
        { device: journal.device, inode: journal.inode, },
        @run_host.ClientPublicationClockConfirmation::new(),
      ),
    ),
    root + "/results",
    authority,
    capacity,
    8L,
    65536L,
    true,
    root_ownership=Some(output_root),
    preserve_abandoned_results~,
  ).unwrap()
  (store, database)
}

///|
test "cold Store reclaims the original carrier staging files and capacity" {
  let capacity = 4096L
  let (store, db, state, authority, fixture, library, root) = native_result_staging_test_store(
    "cold-carrier-stage", capacity,
  )
  let output_root = store.root.private_ownership().unwrap()
  let run = @publication.publication_contract_identity(fixture.run_definition)
  let staged : Array[CarrierStagingRecord] = []
  for task in 0..<2 {
    let record = CarrierStagingRecord::prepare(run, task, 32L).unwrap()
    let area = store
      .with_write(write => {
        store
        .reserve_staging_allocation(
          write,
          record.generation,
          record.directory(),
          record.reservation(),
          () => {
            database(
              write.insert(
                RESULT_STAGING_NAMESPACE,
                record.generation,
                record.encode(),
              ),
            ).map(_ => ())
          },
        )
        .bind(_ => {
          store.record_staging_directory(
            write,
            record.generation,
            record.directory(),
          )
        })
        .bind(_ => filesystem(store.root.open_child(record.directory())))
      })
      .unwrap()
    assert_eq(
      store
      .grow_staging_reservation(record.reservation(), record.max_bytes, 0L, 3L)
      .unwrap(),
      3L,
    )
    let writer = area.create_writer("stage-graph", record.max_bytes).unwrap()
    writer.append(b"abc").unwrap()
    if task == 0 {
      writer.seal("output-graph").unwrap() |> ignore
    }
    writer.close_retaining_files().unwrap()
    area.close().unwrap()
    staged.push(record)
  }
  let before = store.capacity_usage().unwrap()
  assert_eq((before.reserved_bytes, before.reserved_objects), (6L, 2L))
  let foreign = store.root.create_directory("foreign").unwrap()
  // Stop the prior physical owner without invoking its Store recovery.
  store.root.close().unwrap()
  db.close_checked().unwrap()
  let (reopened, db) = reopen_native_result_staging_test_store(
    library, root, state, output_root, authority, capacity,
  )
  reopened.recover().unwrap() |> ignore
  for record in staged {
    assert_true(reopened.root.inspect_directory(record.directory()) is Ok(None))
    assert_true(
      db.read(RESULT_STAGING_NAMESPACE, record.generation)
      is Err(@sqlite.NotFound),
    )
  }
  let after = reopened.capacity_usage().unwrap()
  assert_eq((after.reserved_bytes, after.reserved_objects), (0L, 0L))
  assert_true(
    reopened.root.inspect_directory("foreign") is Ok(Some(original)) &&
    original == foreign,
  )
  assert_true(
    db.scan_after(@publication.PUBLICATION_STORE_INDEX_NAMESPACE, "")
    is Err(@sqlite.NotFound),
  )
  assert_true(reopened.close().unwrap())
  db.close_checked().unwrap()
  state.close().unwrap()
}

///|
test "live carrier staging returns the original reservation after file release" {
  let (store, db, state, authority, fixture, library, root) = native_result_staging_test_store(
    "live-carrier-stage", 64L,
  )
  let first = store
    .prepare_carrier_snapshot_stage(fixture.run_definition, 0, 64)
    .unwrap()
  let second = store
    .prepare_carrier_snapshot_stage(fixture.run_definition, 1, 64)
    .unwrap()
  first.open().unwrap()
  second.open().unwrap()
  first.append(b"abc").unwrap()
  assert_true(
    second.append(Bytes::make(62, 0)) is Err(Database(@sqlite.CapacityExceeded)),
  )
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 3L)
  second.append(b"XYZ").unwrap()
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 6L)
  first.seal("sha256:" + @sha.hex(b"abc"), 3).unwrap()
  assert_true(first.available())
  let reader = first.open_reader().unwrap()
  assert_eq(reader.next(2).unwrap().bytes, b"ab")
  assert_eq(reader.next(2).unwrap().bytes, b"c")
  assert_true(reader.next(2).unwrap().eof)
  reader.finish().unwrap()
  let pending_reader = first.open_reader().unwrap()
  assert_eq(pending_reader.next(1).unwrap().bytes, b"a")
  assert_true(first.file.unwrap().release() is Err(@retained_file.InvalidState))
  assert_true(store.close() is Err(CleanupPending))
  assert_true(
    db.scan_after(@publication.PUBLICATION_STORE_INDEX_NAMESPACE, "")
    is Err(@sqlite.NotFound),
  )
  let name = @run_host.client_local_journal_database_filename()
  let journal = state.inspect_generation(name).unwrap().unwrap()
  let ownership = store.root.private_ownership().unwrap()
  fn require_writer_refused() -> Unit raise {
    let contender = library
      .open_existing_database(root + "/state/" + name, 65536L)
      .unwrap()
    defer contender.close_checked().unwrap()
    let refused = open_store_owned_with_custody(
      CombinedJournal(
        (
          contender,
          state,
          { device: journal.device, inode: journal.inode, },
          @run_host.ClientPublicationClockConfirmation::new(),
        ),
      ),
      root + "/results",
      authority,
      64L,
      8L,
      65536L,
      true,
      root_ownership=Some(ownership),
    )
    guard refused is Err(CleanupRequired(failure)) else {
      fail("another writer acquired the original carrier's Store")
    }
    assert_true(failure.issue() is Filesystem(@filesystem.AdvisoryLockHeld))
    failure.retry_cleanup().unwrap()
  }
  require_writer_refused()
  test_fail_root_sync(first.area.unwrap(), 1)
  assert_true(first.release() is Err(Filesystem(@filesystem.Cleanup(_))))
  assert_false(first.release_confirmed())
  assert_true(pending_reader.next(1) is Err(@retained_file.InvalidState))
  require_writer_refused()
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 6L)
  second.release().unwrap()
  let remaining = store.capacity_usage().unwrap()
  assert_eq((remaining.reserved_bytes, remaining.reserved_objects), (3L, 1L))
  assert_true(store.close() is Err(CleanupPending))
  require_writer_refused()
  first.release().unwrap()
  assert_true(first.release_confirmed())
  let remaining = store.capacity_usage().unwrap()
  assert_eq((remaining.reserved_bytes, remaining.reserved_objects), (0L, 0L))
  assert_true(store.close().unwrap())
  db.close_checked().unwrap()
  let (reopened, reopened_db) = reopen_native_result_staging_test_store(
    library, root, state, ownership, authority, 64L,
  )
  assert_eq(reopened.capacity_usage().unwrap().reserved_bytes, 0L)
  assert_true(reopened.close().unwrap())
  reopened_db.close_checked().unwrap()
  state.close().unwrap()
}

///|
test "observation Store close retains the staged Result and reservation for a writer" {
  let capacity = 4096L
  let (store, database, state, authority, fixture, library, root) = native_result_staging_test_store(
    "reference-keeps-result-staging", capacity,
  )
  let generation = native_payload_cid(
    "reference-keeps-result-staging-generation",
  )
  let staged = store
    .begin_staged_result(
      fixture.run_definition,
      fixture.attempt,
      generation,
      @sha.hex(@utf8.encode("reference-keeps-result-staging-index")),
      capacity,
    )
    .unwrap()
  staged.append(b"partial").unwrap()
  let key = staged.record.reservation()
  let directory = staged.record.directory()
  let original = database.read(RESULT_STAGING_NAMESPACE, generation).unwrap()
  let reserved = database.read_capacity("publication_payload", key).unwrap()
  assert_eq(reserved.reserved_bytes, 7L)
  let output_root = store.root.private_ownership().unwrap()
  let original_directory = store.root.inspect_directory(directory).unwrap()
  assert_true(original_directory is Some(_))
  let (live_observation, live_database) = reopen_native_result_staging_test_store(
    library,
    root,
    state,
    output_root,
    authority,
    capacity,
    preserve_abandoned_results=true,
  )
  assert_true(live_observation.close().unwrap())
  live_database.close_checked().unwrap()
  assert_eq(
    store.root.inspect_directory(directory).unwrap(),
    original_directory,
  )
  assert_eq(
    database.read(RESULT_STAGING_NAMESPACE, generation).unwrap().body,
    original.body,
  )
  assert_eq(
    database.read_capacity("publication_payload", key).unwrap().reserved_bytes,
    reserved.reserved_bytes,
  )
  guard store.root.acquire_available_lock_with_custody(
      publication_store_lock_name,
    )
    is Err(failure) else {
    fail("The live writer should still own the Store lock")
    return
  }
  assert_true(failure.issue() is @filesystem.AdvisoryLockHeld)
  failure.retry_cleanup().unwrap()
  private_result_test_crash(store)

  let (observation, database) = reopen_native_result_staging_test_store(
    library,
    root,
    state,
    output_root,
    authority,
    capacity,
    preserve_abandoned_results=true,
  )
  assert_true(observation.close().unwrap())
  let observed = database.read(RESULT_STAGING_NAMESPACE, generation).unwrap()
  assert_eq(observed.revision, original.revision)
  assert_eq(observed.body, original.body)
  let retained = database.read_capacity("publication_payload", key).unwrap()
  assert_eq(retained.reserved_bytes, reserved.reserved_bytes)
  assert_eq(retained.reserved_objects, reserved.reserved_objects)
  database.close_checked().unwrap()

  let (writer, database) = reopen_native_result_staging_test_store(
    library, root, state, output_root, authority, capacity,
  )
  assert_true(writer.root.inspect_directory(directory).unwrap() is Some(_))
  assert_eq(writer.recover().unwrap().reclaimed, 1)
  assert_true(writer.root.inspect_directory(directory).unwrap() is None)
  assert_true(
    database.read(RESULT_STAGING_NAMESPACE, generation) is Err(@sqlite.NotFound),
  )
  assert_true(
    database.read_capacity("publication_payload", key) is Err(@sqlite.NotFound),
  )
  assert_true(writer.close().unwrap())
  database.close_checked().unwrap()
  state.close().unwrap()
}

///|
test "combined Journal refuses a changed publication contract and rolls back neighbouring rows" {
  let capacity = 4096L
  let (store, database, state, authority, fixture, library, root) = native_result_staging_test_store(
    "combined-contract-collision", capacity,
  )
  let output_root = store.root.private_ownership().unwrap()
  let limits : @publication.CommittedPublicationLimits = {
    wire_bytes: 65536,
    nodes: 4096,
    depth: 32,
  }
  let preparation = native_completed_publication_fixture(fixture, limits)
  let view = preparation.finish_view().unwrap()
  let request = @publication.project_publication_request_context(
    fixture.request,
  ).unwrap()
  let plan = preparation
    .prepare_store_commit_rows(
      view,
      [fixture.schema_wire],
      limits.wire_bytes,
      limits.nodes,
      limits.depth,
    )
    .unwrap()
    .prepare_committed_publication(
      request,
      native_payload_cid("combined-contract-collision"),
      limits,
    )
    .unwrap()
  let (head_key, head_body) = plan.head_row()
  let contract_namespace = @publication.PUBLICATION_STORE_CONTRACT_NAMESPACE
  let schema_namespace = @publication.PUBLICATION_STORE_SCHEMA_NAMESPACE
  let result_namespace = @publication.COMMITTED_RESULT_RECORD_NAMESPACE
  let contracts : Array[(String, Bytes)] = []
  let schemas : Array[(String, Bytes)] = []
  plan
  .visit_store_rows(issue => issue, (namespace_name, key, body) => {
    if namespace_name == contract_namespace {
      contracts.push((key, body))
    } else if namespace_name == schema_namespace {
      schemas.push((key, body))
    }
    Ok(())
  })
  .unwrap()
  assert_true(contracts.length() > 2)
  let (first_key, _) = contracts[0]
  let (reused_key, reused_body) = contracts[1]
  let (selected_key, selected_body) = contracts[contracts.length() - 1]
  assert_true(first_key != selected_key && reused_key != selected_key)
  let unrelated_key = native_payload_cid("unselected-contract")
  let unrelated_body = @utf8.encode("not a publication contract")
  let changed_body = Bytes::make(selected_body.length(), b'!')
  database.begin_journal_write().unwrap()
  database.insert(contract_namespace, selected_key, changed_body).unwrap()
  |> ignore
  database.insert(contract_namespace, reused_key, reused_body).unwrap()
  |> ignore
  database.insert(contract_namespace, unrelated_key, unrelated_body).unwrap()
  |> ignore
  database.commit_journal_write().unwrap()
  database.begin_journal_write().unwrap()
  assert_true(
    store.with_write(write => {
      store.apply_committed_publication_rows(write, plan)
    })
    is Err(StateCollision),
  )
  assert_true(database.read(contract_namespace, first_key) is Ok(_))
  database.rollback_journal_write().unwrap()
  assert_true(
    database.read(contract_namespace, first_key) is Err(@sqlite.NotFound),
  )
  assert_eq(
    database.read(contract_namespace, selected_key).unwrap().body,
    changed_body,
  )
  assert_true(
    database.read(@publication.PUBLICATION_STORE_INDEX_NAMESPACE, head_key)
    is Err(@sqlite.NotFound),
  )
  assert_eq(
    database.read(contract_namespace, unrelated_key).unwrap().body,
    unrelated_body,
  )
  database.begin_journal_write().unwrap()
  database
  .remove_exact(contract_namespace, selected_key, 0L, changed_body)
  .unwrap()
  database.insert(contract_namespace, selected_key, selected_body).unwrap()
  |> ignore
  assert_eq(schemas.length(), 1)
  let (schema_key, schema_body) = schemas[0]
  let changed_schema = Bytes::make(schema_body.length(), b'!')
  database.insert(schema_namespace, schema_key, changed_schema).unwrap()
  |> ignore
  database.commit_journal_write().unwrap()
  let reserved = store.capacity_usage().unwrap()
  database.begin_journal_write().unwrap()
  assert_true(
    store.with_write(write => {
      store.apply_committed_publication_rows(write, plan)
    })
    is Err(StateCollision),
  )
  assert_true(database.read(contract_namespace, first_key) is Ok(_))
  database.rollback_journal_write().unwrap()
  assert_true(
    database.read(contract_namespace, first_key) is Err(@sqlite.NotFound),
  )
  assert_true(
    database.scan_after(result_namespace, "") is Err(@sqlite.NotFound),
  )
  assert_true(
    database.read(@publication.PUBLICATION_STORE_INDEX_NAMESPACE, head_key)
    is Err(@sqlite.NotFound),
  )
  let after_refusal = store.capacity_usage().unwrap()
  assert_eq(after_refusal.reserved_bytes, reserved.reserved_bytes)
  assert_eq(after_refusal.reserved_objects, reserved.reserved_objects)
  let refused_schema = database.read(schema_namespace, schema_key).unwrap()
  assert_eq(
    (refused_schema.revision, refused_schema.body),
    (0L, changed_schema),
  )
  database.begin_journal_write().unwrap()
  database
  .remove_exact(schema_namespace, schema_key, 0L, changed_schema)
  .unwrap()
  assert_true(
    store.with_write(write => {
      store.apply_committed_publication_rows(write, plan)
    })
    is Ok(true),
  )
  database.commit_journal_write().unwrap()
  preparation.release_view(view).unwrap()
  assert_true(store.close().unwrap())
  database.close_checked().unwrap()
  let (reopened, cold) = reopen_native_result_staging_test_store(
    library, root, state, output_root, authority, capacity,
  )
  assert_eq(
    cold.read(@publication.PUBLICATION_STORE_INDEX_NAMESPACE, head_key).unwrap().body,
    head_body,
  )
  for contract in contracts {
    let (key, body) = contract
    let row = cold.read(contract_namespace, key).unwrap()
    assert_eq((row.revision, row.body), (0L, body))
  }
  let unrelated = cold.read(contract_namespace, unrelated_key).unwrap()
  assert_eq((unrelated.revision, unrelated.body), (0L, unrelated_body))
  assert_true(reopened.close().unwrap())
  cold.close_checked().unwrap()
  state.close().unwrap()
}

///|
test "combined Journal admits only one attempt for a single-use delivery grant" {
  let label = "combined-delivery-grant"
  let capacity = 4096L
  let (store, database, state, authority, fixture, library, root) = native_result_staging_test_store(
    label, capacity,
  )
  let output_root = store.root.private_ownership().unwrap()
  let request = private_result_test_request(fixture, label)
  let body = @run_host.encode_client_local_read_evidence_body(
    @run_host.client_request_identity_record_wire(request).unwrap(),
    "{}",
    "{}",
    "{}",
  ).unwrap()
  let evidence_cid = native_payload_cid("{}")
  let identity = @publication.publication_contract_identity
  let grant = @publication.issue_result_read_grant(
    fixture.index,
    fixture.manifest,
    ["answer"],
    ["jsonl"],
    "principal",
    "download",
    evidence_cid,
    64,
    1,
    "2026-09-21T00:00:00.000Z",
    evidence_cid,
    evidence_cid,
    65536,
    512,
    16,
  ).unwrap()
  let at = "2026-09-20T01:00:00.000Z"
  let issue = id => {
    let attempt = @publication.issue_delivery_attempt(
      fixture.index,
      fixture.manifest,
      grant,
      "answer",
      "jsonl",
      id,
      at,
      65536,
      512,
      16,
    ).unwrap()
    let streaming = @publication.issue_delivery_start_record(
      attempt, at, 65536, 512, 16,
    ).unwrap()
    (attempt, streaming)
  }
  let first_id = label + "-first"
  let contender_id = label + "-contender"
  let (first, first_streaming) = issue(first_id)
  let (contender, contender_streaming) = issue(contender_id)
  let usage_namespace = @publication.PUBLICATION_STORE_GRANT_USAGE_NAMESPACE
  let grant_cid = identity(grant)
  let claim = (db : @sqlite.Database, attempt) => {
    let previous = match db.read(usage_namespace, grant_cid) {
      Ok(row) => Some((row.revision, row.body))
      Err(@sqlite.NotFound) => None
      Err(_) => abort("could not read delivery grant")
    }
    @publication.prepare_first_delivery_grant_use(
      grant, attempt, previous, 65536, 512, 16,
    )
  }
  let stage = (db : @sqlite.Database, id, attempt, streaming, planned_usage) => {
    db.begin_journal_write().unwrap()
    let write = db.enter_store_operation(None).unwrap()
    let result = @publication.stage_publication_store_first_delivery(
      (@publication.delivery_attempt_storage_key(id), body),
      grant,
      attempt,
      streaming,
      planned_usage,
      (table, key, previous, wire) => {
        match previous {
          None => write.insert(table, key, wire)
          Some(revision) => write.compare_exchange(table, key, revision, wire)
        }
      },
      @sqlite.Collision,
    )
    match result {
      Ok(_) => db.commit_journal_write().unwrap()
      Err(_) => db.rollback_journal_write().unwrap()
    }
    result
  }
  let first_claim = claim(database, first).unwrap()
  let stale_claim = claim(database, contender).unwrap()
  assert_eq(first_claim.0, None)
  assert_eq(stale_claim.0, None)
  stage(database, first_id, first, first_streaming, first_claim).unwrap()
  let usage = database.read(usage_namespace, grant_cid).unwrap()
  assert_eq(usage.revision, 0L)
  assert_eq(
    usage.body,
    @utf8.encode(@publication.delivery_grant_usage_claim_wire(first_claim.1)),
  )
  let contender_key = @publication.delivery_attempt_storage_key(contender_id)
  let check_contender = (db : @sqlite.Database) => {
    for
      (namespace_name, key) in [
        (@publication.PUBLICATION_STORE_READ_EVIDENCE_NAMESPACE, contender_key),
        (
          @publication.PUBLICATION_STORE_DELIVERY_ATTEMPT_NAMESPACE,
          contender_key,
        ),
        (@publication.PUBLICATION_STORE_CONTRACT_NAMESPACE, identity(contender)),
        (
          @publication.PUBLICATION_STORE_DELIVERY_HEAD_NAMESPACE,
          identity(contender),
        ),
      ] {
      assert_true(db.read(namespace_name, key) is Err(@sqlite.NotFound))
    }
    let current = db.read(usage_namespace, grant_cid).unwrap()
    assert_eq(current.revision, usage.revision)
    assert_eq(current.body, usage.body)
  }
  assert_true(
    stage(database, contender_id, contender, contender_streaming, stale_claim)
    is Err(@sqlite.Collision),
  )
  assert_true(
    claim(database, contender)
    is Err(@publication.GrantUseRefused(DeliveryGrantUsageExhausted)),
  )
  assert_true(
    claim(database, first) is Err(@publication.PreviouslyClaimedGrantUse),
  )
  check_contender(database)
  assert_true(store.close().unwrap())
  database.close_checked().unwrap()

  let (reopened, database) = reopen_native_result_staging_test_store(
    library, root, state, output_root, authority, capacity,
  )
  assert_true(
    claim(database, contender)
    is Err(@publication.GrantUseRefused(DeliveryGrantUsageExhausted)),
  )
  check_contender(database)
  let stored = database
    .read(
      @publication.PUBLICATION_STORE_DELIVERY_HEAD_NAMESPACE,
      identity(first),
    )
    .unwrap()
  assert_eq(stored.revision, 0L)
  assert_eq(
    stored.body,
    @utf8.encode(@publication.publication_contract_json(first_streaming)),
  )
  assert_true(reopened.close().unwrap())
  database.close_checked().unwrap()
  state.close().unwrap()
}

///|
#borrow(path)
extern "C" fn open_published_test_payload(path : Bytes, flags : Int32) -> Int32 = "open"

///|
#borrow(data)
extern "C" fn overwrite_published_test_payload(
  fd : Int32,
  data : Bytes,
  size : Int64,
  offset : Int64,
) -> Int64 = "pwrite"

///|
extern "C" fn close_published_test_payload(fd : Int32) -> Int32 = "close"

///|
test "corrupt committed staged Result retires its receipt and leaves unrelated recovery live" {
  let label = "corrupt-committed-stage"
  let capacity = 4096L
  let (store, database, state, authority, other, library, root) = native_result_staging_test_store(
    label, capacity,
  )
  let fixture = native_commit_fixture(
    store,
    authority,
    label + "-published",
    staged=true,
  )
  let limits : @publication.CommittedPublicationLimits = {
    wire_bytes: 65536,
    nodes: 4096,
    depth: 32,
  }
  let preparation = native_completed_publication_fixture(fixture, limits)
  let view = preparation.finish_view().unwrap()
  let plan = preparation
    .prepare_store_commit_rows(view, [fixture.schema_wire], 65536, 4096, 32)
    .unwrap()
    .prepare_committed_publication(
      @publication.project_publication_request_context(fixture.request).unwrap(),
      native_payload_cid(label + "-context"),
      limits,
    )
    .unwrap()
  let (index_key, index_body) = plan.head_row()
  let identity = @publication.publication_contract_identity
  database.begin_journal_write().unwrap()
  store
  .with_write(write => {
    store
    .apply_committed_publication_rows(write, plan)
    .bind(_ => {
      store.confirm_result_staging_for_publication(
        write,
        fixture.bindings,
        identity(fixture.run_definition),
        identity(fixture.attempt),
        index_key,
        identity(fixture.index),
      )
    })
  })
  .unwrap()
  database.commit_journal_write().unwrap()
  preparation.release_view(view).unwrap()

  let generation = fixture.material_generation_cid
  let receipt = database.read(RESULT_STAGING_NAMESPACE, generation).unwrap()
  assert_eq(receipt.revision, 1L)
  let stage_key = "stage-" + generation[7:].to_owned()
  let final_capacity = database
    .read_capacity("publication_payload", generation)
    .unwrap()
  let info = store.inspect_payload(generation).unwrap()
  let output_root = store.root.private_ownership().unwrap()
  let other_generation = native_payload_cid(label + "-interrupted")
  let interrupted = store
    .begin_staged_result(
      other.run_definition,
      other.attempt,
      other_generation,
      @sha.hex(@utf8.encode(label + "-other-index")),
      capacity,
    )
    .unwrap()
  interrupted.append(b"partial").unwrap()
  let interrupted_directory = interrupted.record.directory()
  let interrupted_key = interrupted.record.reservation()
  assert_eq(
    database.read(RESULT_STAGING_NAMESPACE, other_generation).unwrap().revision,
    0L,
  )
  assert_eq(
    database.read_capacity("publication_payload", interrupted_key).unwrap().reserved_bytes,
    7L,
  )
  let sealed_candidate = native_commit_fixture(
    store,
    authority,
    label + "-unpublished-seal",
    staged=true,
  )
  let sealed_generation = sealed_candidate.material_generation_cid
  let sealed_stage_key = "stage-" + sealed_generation[7:].to_owned()
  let sealed_info = store.inspect_payload(sealed_generation).unwrap()
  assert_eq(
    database.read(RESULT_STAGING_NAMESPACE, sealed_generation).unwrap().revision,
    0L,
  )
  // Stop after the publication COMMIT without acknowledging it to the Store.
  private_result_test_crash(store)

  let path = @utf8.encode(root + "/results/" + info.object_name + "\u{0000}")
  let fd = open_published_test_payload(path, 1)
  assert_true(fd >= 0)
  assert_eq(overwrite_published_test_payload(fd, b"8", 1L, 10L), 1L)
  assert_eq(close_published_test_payload(fd), 0)

  let (recovery, database) = reopen_native_result_staging_test_store(
    library, root, state, output_root, authority, capacity,
  )
  assert_eq(recovery.recover().unwrap().reclaimed, 2)
  assert_true(
    recovery.root.inspect_generation(sealed_info.object_name).unwrap() is None,
  )
  assert_true(recovery.close().unwrap())

  for
    (owner, reserved) in [
      (generation, stage_key),
      (other_generation, interrupted_key),
      (sealed_generation, sealed_stage_key),
    ] {
    assert_true(
      database.read(RESULT_STAGING_NAMESPACE, owner) is Err(@sqlite.NotFound),
    )
    assert_true(
      database.read_capacity("publication_payload", reserved)
      is Err(@sqlite.NotFound),
    )
  }
  let retained_capacity = database
    .read_capacity("publication_payload", generation)
    .unwrap()
  assert_eq(
    (retained_capacity.reserved_bytes, retained_capacity.reserved_objects),
    (final_capacity.reserved_bytes, final_capacity.reserved_objects),
  )
  let public_namespace = @publication.PUBLICATION_STORE_INDEX_NAMESPACE
  let public_row = database.scan_after(public_namespace, "").unwrap()
  assert_eq(
    (public_row.key, public_row.revision, public_row.body),
    (index_key, 0L, index_body),
  )
  assert_true(
    database.scan_after(public_namespace, index_key) is Err(@sqlite.NotFound),
  )

  database.close_checked().unwrap()
  let (reopened, database) = reopen_native_result_staging_test_store(
    library, root, state, output_root, authority, capacity,
  )
  assert_true(
    reopened.root.inspect_directory(interrupted_directory).unwrap() is None,
  )
  let after = reopened.root
    .inspect_generation(info.object_name)
    .unwrap()
    .unwrap()
  assert_eq(
    (after.device, after.inode, after.size),
    (info.generation.device, info.generation.inode, info.generation.size),
  )
  let reader = reopened.open_payload_reader(generation).unwrap()
  assert_eq(reader.next(64).unwrap().bytes, b"[{\"value\":8}]")
  assert_true(reader.finish() is Err(DigestMismatch))
  reader.close().unwrap()
  let later = native_commit_fixture(
    reopened,
    authority,
    label + "-later-run",
    staged=true,
  )
  let later_info = reopened
    .inspect_payload(later.material_generation_cid)
    .unwrap()
  assert_eq(later_info.row_count, 1L)
  reopened.reclaim_payload(later.material_generation_cid).unwrap()
  assert_true(reopened.close().unwrap())
  database.close_checked().unwrap()
  state.close().unwrap()
}

///|
test "staged Result reservation grows at most twelve times and covered appends need no SQLite" {
  let label = "bounded-staging-growth"
  let capacity = 32L * 1024L * 1024L
  let (store, database, state, authority, fixture, library, root) = native_result_staging_test_store(
    label, capacity,
  )
  let chunk = Bytes::make(16 * 1024, 0x20)
  let extent = chunk.length().to_int64()
  let batches = (capacity / extent).to_int()
  let generation = native_payload_cid(label + "-generation")
  let staged = store
    .begin_staged_result(
      fixture.run_definition,
      fixture.attempt,
      generation,
      @sha.hex(@utf8.encode(label + "-index")),
      capacity,
    )
    .unwrap()
  let stage_key = staged.record.reservation()
  // Native SQL counters observe open, prepare, step and exec when enabled.
  let sql_counts = [0, 1, 2, 3]
  let measured = @env.get_env_var("ACTQL_NATIVE_TIMINGS") == Some("1")
  let mut growths = 0
  for batch in 1..<batches {
    let needed = batch.to_int64() * extent
    let before = staged.reserved_bytes
    let counters = if measured {
      sql_counts.map(payload_writer_counter)
    } else {
      []
    }
    staged.append(chunk).unwrap()
    assert_eq(staged.writer.written(), needed)
    if measured {
      assert_true(counters.all(count => count >= 0L))
      let after = sql_counts.map(payload_writer_counter)
      if needed <= before {
        assert_eq(after, counters)
      } else {
        // Each successful extension uses one BEGIN and one COMMIT.
        assert_eq(after[3] - counters[3], 2L)
      }
    }
    if staged.reserved_bytes != before {
      growths += 1
      let durable = database
        .read_capacity("publication_payload", stage_key)
        .unwrap()
      assert_eq(durable.reserved_bytes, staged.reserved_bytes)
    }
    assert_true(
      needed <= staged.reserved_bytes && staged.reserved_bytes <= capacity,
    )
  }
  assert_true(growths > 0 && growths <= 12)
  assert_eq(staged.reserved_bytes, capacity)
  // The last chunk fits the existing reservation even without a SQLite handle.
  let output_root = store.root.private_ownership().unwrap()
  database.close_checked().unwrap()
  assert_true(
    database.read_capacity("publication_payload", stage_key)
    is Err(@sqlite.DatabaseClosed),
  )
  staged.append(chunk).unwrap()
  assert_eq(staged.writer.written(), capacity)
  if measured {
    println(
      "staged Result growth writes=\{growths} covered appends=\{batches - growths}",
    )
  }
  private_result_test_crash(store)

  let (reopened, database) = reopen_native_result_staging_test_store(
    library, root, state, output_root, authority, capacity,
  )
  assert_eq(reopened.recover().unwrap().reclaimed, 1)
  assert_eq(reopened.capacity_usage().unwrap().reserved_bytes, 0L)
  assert_true(reopened.close().unwrap())
  database.close_checked().unwrap()
  state.close().unwrap()
}

///|
test "independent staged Result writers share capacity and isolate a refused append" {
  let label = "overlapping-staged-results"
  let capacity = 4096L
  let (store, database, state, authority, fixture, _, _) = native_result_staging_test_store(
    label, capacity,
  )
  let other = native_commit_fixture(store, authority, label + "-other-run")
  store.reclaim_payload(other.material_generation_cid).unwrap()
  let generation = name => native_payload_cid(label + name)
  let open = (owner : NativePublicationCommitFixture, name : String) => {
    store
    .begin_staged_result(
      owner.run_definition,
      owner.attempt,
      generation(name),
      @sha.hex(@utf8.encode(label + "-" + name + "-index")),
      capacity,
    )
    .unwrap()
  }
  let first = open(fixture, "first")
  first.append(b"[{").unwrap()
  let second = open(other, "second")
  second.append(b"[{\"value\":2}]").unwrap()
  first.append(b"\"value\":1}]").unwrap()
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 26L)
  let allocation_rows = () => {
    let table = @payload.publication_payload_allocation_namespace()
    let rows : Array[(String, Int64, Bytes)] = []
    let mut cursor = ""
    while true {
      match database.scan_after(table, cursor) {
        Ok(row) => {
          rows.push((row.key, row.revision, row.body))
          cursor = row.key
        }
        Err(@sqlite.NotFound) => break
        Err(_) => abort("could not read the retained allocation rows")
      }
    }
    rows
  }
  let retained = allocation_rows()
  assert_true(!retained.is_empty())
  for trial in 0..<3 {
    let refused = open(other, "refused-\{trial}")
    refused.append(b"[").unwrap()
    assert_true(
      refused.append(Bytes::make(4095, 0x20))
      is Err(Database(@sqlite.CapacityExceeded)),
    )
    assert_eq(refused.writer.written(), 1L)
    assert_eq(store.capacity_usage().unwrap().reserved_bytes, 27L)
    refused.cancel().unwrap()
    assert_eq(store.capacity_usage().unwrap().reserved_bytes, 26L)
    assert_eq(allocation_rows(), retained)
  }
  for
    (owner, name, staged, body) in [
      (fixture, "first", first, b"[{\"value\":1}]"),
      (other, "second", second, b"[{\"value\":2}]"),
    ] {
    let request = @payload.prepare_publication_payload_request(
      authority,
      @publication.publication_contract_identity(owner.attempt),
      generation(name),
      @publication.publication_contract_identity(owner.definitions[0]),
      native_payload_cid(label + name + "-relation"),
      native_payload_cid(label + "-schema"),
      @publication.publication_contract_identity(owner.orderings[0]),
      native_payload_cid(label + "-codec"),
      body.length().to_int64(),
      1L,
    ).unwrap()
    let digest = "sha256:" + @sha.hex(body)
    let info = staged.seal_staged_payload(request, digest).unwrap()
    assert_eq(info.physical_digest, digest)
    assert_eq(info.generation.size, 13L)
  }
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 26L)
  assert_eq(store.capacity_usage().unwrap().reserved_objects, 2L)
  store.reclaim_payload(generation("first")).unwrap()
  store.reclaim_payload(generation("second")).unwrap()
  assert_true(store.close().unwrap())
  assert_eq(
    database.capacity_usage("publication_payload").unwrap().reserved_bytes,
    0L,
  )
  database.close_checked().unwrap()
  state.close().unwrap()
}

///|
#borrow(from, to)
extern "C" fn move_staged_result_test_file(from : Bytes, to : Bytes) -> Int32 = "rename"

///|
test "Native staged Result cancel keeps its writer for Store close retry" {
  let label = "staged-result-cancel-retry"
  let capacity = 4096L
  let (store, database, state, _, fixture, _, root) = native_result_staging_test_store(
    label, capacity,
  )
  let generation = native_payload_cid(label + "-generation")
  let staged = store
    .begin_staged_result(
      fixture.run_definition,
      fixture.attempt,
      generation,
      @sha.hex(@utf8.encode(label + "-index")),
      capacity,
    )
    .unwrap()
  staged.append(b"partial").unwrap()
  let directory = staged.record.directory()
  let reservation = staged.record.reservation()
  let area = store.root.open_child(directory).unwrap()
  let directory_path = root + "/results/" + directory + "/"
  let path = @utf8.encode(directory_path + ALLOCATION_FILE + "\u{0000}")
  let held = @utf8.encode(directory_path + "held-payload\u{0000}")
  assert_eq(move_staged_result_test_file(path, held), 0)
  let foreign = area.create_writer(ALLOCATION_FILE, 64L).unwrap()
  foreign.append(b"foreign").unwrap()
  let original_foreign = area.inspect_generation(ALLOCATION_FILE).unwrap()
  assert_true(
    staged.cancel() is Err(Filesystem(@filesystem.GenerationMismatch)),
  )
  assert_true(store.close() is Err(_))
  assert_eq(area.inspect_generation(ALLOCATION_FILE).unwrap(), original_foreign)
  assert_eq(
    database.read_capacity("publication_payload", reservation).unwrap().reserved_bytes,
    7L,
  )
  foreign.cancel().unwrap()
  assert_eq(move_staged_result_test_file(held, path), 0)
  area.close().unwrap()

  guard store.close() is Ok(true) else {
    fail("The original staged Result did not return through Store close")
  }
  assert_true(
    database.read(RESULT_STAGING_NAMESPACE, generation) is Err(@sqlite.NotFound),
  )
  assert_true(
    database.read_capacity("publication_payload", reservation)
    is Err(@sqlite.NotFound),
  )
  assert_true(
    database.scan_after(@publication.PUBLICATION_STORE_INDEX_NAMESPACE, "")
    is Err(@sqlite.NotFound),
  )
  database.close_checked().unwrap()
  state.close().unwrap()
}

///|
test "Native staged Result returns only its original pending writer before Store close" {
  let label = "staged-result-original-return"
  let capacity = 4096L
  let (store, database, state, authority, fixture, _, root) = native_result_staging_test_store(
    label, capacity,
  )
  let other = native_commit_fixture(store, authority, label + "-other-run")
  let reader = store.open_payload_reader(other.material_generation_cid).unwrap()
  let generation = native_payload_cid(label + "-generation")
  let staged = store
    .begin_staged_result(
      fixture.run_definition,
      fixture.attempt,
      generation,
      @sha.hex(@utf8.encode(label + "-index")),
      capacity,
    )
    .unwrap()
  staged.append(b"partial").unwrap()
  let area = store.root.open_child(staged.record.directory()).unwrap()
  let directory = root + "/results/" + staged.record.directory() + "/"
  assert_true(
    store.pending_result_writer_return(staged.record.run, generation) is None,
  )
  let path = @utf8.encode(directory + ALLOCATION_FILE + "\u{0000}")
  let held = @utf8.encode(directory + "held-payload\u{0000}")
  assert_eq(move_staged_result_test_file(path, held), 0)
  let foreign = area.create_writer(ALLOCATION_FILE, 64L).unwrap()
  foreign.append(b"foreign").unwrap()
  let foreign_generation = area.inspect_generation(ALLOCATION_FILE).unwrap()
  assert_true(
    staged.cancel() is Err(Filesystem(@filesystem.GenerationMismatch)),
  )
  assert_true(
    store.pending_result_writer_return(
      @publication.publication_contract_identity(other.run_definition),
      generation,
    )
    is None,
  )
  assert_true(
    store.pending_result_writer_return(
      staged.record.run,
      native_payload_cid(label),
    )
    is None,
  )
  let retry = store
    .pending_result_writer_return(staged.record.run, generation)
    .unwrap()
  assert_false(retry())
  assert_eq(
    area.inspect_generation(ALLOCATION_FILE).unwrap(),
    foreign_generation,
  )
  assert_eq(
    database
    .read_capacity("publication_payload", staged.record.reservation())
    .unwrap().reserved_bytes,
    7L,
  )
  foreign.cancel().unwrap()
  assert_eq(move_staged_result_test_file(held, path), 0)
  area.close().unwrap()
  // The existing staged cancellation can win before this owner retries.
  staged.cancel().unwrap()
  assert_true(retry())
  assert_true(retry())
  assert_true(
    database.read(RESULT_STAGING_NAMESPACE, generation) is Err(@sqlite.NotFound),
  )
  assert_true(
    database.read_capacity("publication_payload", staged.record.reservation())
    is Err(@sqlite.NotFound),
  )
  assert_eq(reader.next(1).unwrap().bytes, b"[")
  reader.close().unwrap() |> ignore
  store.reclaim_payload(other.material_generation_cid).unwrap()
  assert_true(store.close().unwrap())
  database.close_checked().unwrap()
  state.close().unwrap()
}

///|
test "Native staged Result does not confirm writer return after losing cleanup COMMIT" {
  let label = "staged-result-cleanup-commit-unknown"
  let capacity = 4096L
  let (store, database, state, _, fixture, _, _) = native_result_staging_test_store(
    label, capacity,
  )
  let generation = native_payload_cid(label + "-generation")
  let staged = store
    .begin_staged_result(
      fixture.run_definition,
      fixture.attempt,
      generation,
      @sha.hex(@utf8.encode(label + "-index")),
      capacity,
    )
    .unwrap()
  staged.append(b"partial").unwrap()
  store
  .retain_pending_writer_for_key(staged.record.reservation(), {
    physical: staged.writer,
    staged: Some(staged.record),
    stopped: false,
    reclaimed: false,
  })
  .unwrap()
  let retry = store
    .pending_result_writer_return(staged.record.run, generation)
    .unwrap()
  test_payload_admission_lose_commit_reply(database, 1)
  assert_false(retry())
  assert_eq(
    store.root.inspect_directory(staged.record.directory()).unwrap(),
    None,
  )
  guard store.payload_admission_failure is Some(Commit(failure)) else {
    fail("missing original staging cleanup COMMIT failure")
  }
  assert_true(failure.outcome is @sqlite.CommitUnknown)
  assert_true(database.transaction_fenced())
  assert_false(retry())
  assert_true(store.close().unwrap())
  database.close_checked().unwrap()
  state.close().unwrap()
}

///|
test "Native staged Result releases its allocation after its staging name fails to sync" {
  let label = "staged-result-name-sync-failure"
  let capacity = 4096L
  let (store, database, state, authority, fixture, library, root) = native_result_staging_test_store(
    label, capacity,
  )
  let generation = native_payload_cid(label + "-generation")
  let staged = store
    .begin_staged_result(
      fixture.run_definition,
      fixture.attempt,
      generation,
      @sha.hex(@utf8.encode(label + "-index")),
      capacity,
    )
    .unwrap()
  let body = b"[{\"value\":1}]"
  staged.append(body).unwrap()
  let directory = staged.record.directory()
  let reservation = staged.record.reservation()
  let usage = store.capacity_usage().unwrap()
  assert_eq(usage.reserved_bytes, body.length().to_int64())
  let request = @payload.prepare_publication_payload_request(
    authority,
    @publication.publication_contract_identity(fixture.attempt),
    generation,
    @publication.publication_contract_identity(fixture.definitions[0]),
    native_payload_cid(label + "-relation"),
    native_payload_cid(label + "-schema"),
    @publication.publication_contract_identity(fixture.orderings[0]),
    native_payload_cid(label + "-codec"),
    body.length().to_int64(),
    1L,
  ).unwrap()
  test_fail_root_sync(store.root, 1)
  guard staged.seal_staged_payload(request, "sha256:" + @sha.hex(body))
    is Err(Filesystem(@filesystem.Write(message))) else {
    abort("expected the staging name sync to fail")
  }
  assert_true(message.contains("sync Store root"))
  // The combined publication caller cancels this exact staged owner on failure.
  staged.cancel().unwrap()
  assert_eq(store.capacity_usage().unwrap().reserved_bytes, 0L)
  assert_true(
    database.read(RESULT_STAGING_NAMESPACE, generation) is Err(@sqlite.NotFound),
  )
  assert_true(
    database.read_capacity("publication_payload", reservation)
    is Err(@sqlite.NotFound),
  )
  assert_eq(store.root.inspect_directory(directory).unwrap(), None)
  let name = @payload.publication_payload_staging_name(request)
  assert_eq(store.root.inspect_generation(name).unwrap(), None)
  let output_root = store.root.private_ownership().unwrap()
  assert_true(store.close().unwrap())
  database.close_checked().unwrap()

  let (reopened, database) = reopen_native_result_staging_test_store(
    library, root, state, output_root, authority, capacity,
  )
  assert_eq(reopened.capacity_usage().unwrap().reserved_bytes, 0L)
  assert_eq(reopened.root.inspect_directory(directory).unwrap(), None)
  assert_eq(reopened.root.inspect_generation(name).unwrap(), None)
  assert_true(reopened.close().unwrap())
  database.close_checked().unwrap()
  state.close().unwrap()
}

///|
test "sealed Result verification during recovery stops at a later cancellation window" {
  let label = "wide-staged-verification"
  let capacity = 262144L
  let (store, database, state, authority, fixture, _, _) = native_result_staging_test_store(
    label, capacity,
  )
  let row = "{\"value\":\"" + "q".repeat(280) + "\"}"
  let text = StringBuilder()
  text.write_char('[')
  for i in 0..<550 {
    if i > 0 {
      text.write_char(',')
    }
    text.write_string(row)
  }
  text.write_char(']')
  let bytes = @utf8.encode(text.to_string())
  assert_true(bytes.length() > 131072)
  let generation = native_payload_cid(label + "-generation")
  let index_key = @sha.hex(@utf8.encode(label + "-index"))
  let request = @payload.prepare_publication_payload_request(
    authority,
    @publication.publication_contract_identity(fixture.attempt),
    generation,
    @publication.publication_contract_identity(fixture.definitions[0]),
    native_payload_cid(label + "-relation"),
    native_payload_cid(label + "-schema"),
    @publication.publication_contract_identity(fixture.orderings[0]),
    native_payload_cid(label + "-codec"),
    bytes.length().to_int64(),
    550L,
  ).unwrap()
  let original_capacity = store.capacity_usage().unwrap()
  let staged = store
    .begin_staged_result(
      fixture.run_definition,
      fixture.attempt,
      generation,
      index_key,
      capacity,
    )
    .unwrap()
  staged.append(bytes).unwrap()
  let info = staged
    .seal_staged_payload(request, "sha256:" + @sha.hex(bytes))
    .unwrap()
  let checks = Ref(0)
  assert_true(
    store.verify_recovered_payload_digest_in_scope(info, () => {
      checks.val += 1
      checks.val <= 4
    })
    is Err(RecoveryRequired),
  )
  assert_eq(checks.val, 5)
  assert_true(store.active_readers.is_empty())
  assert_true(store.pending_payload_verification is None)
  staged.cancel().unwrap()
  assert_true(database.read("public_index", index_key) is Err(@sqlite.NotFound))
  assert_true(
    database.read(RESULT_STAGING_NAMESPACE, generation) is Err(@sqlite.NotFound),
  )
  assert_true(
    store.root
    .inspect_generation("payload-" + generation[7:].to_owned())
    .unwrap()
    is None,
  )
  let capacity_after = store.capacity_usage().unwrap()
  assert_eq(capacity_after.reserved_bytes, original_capacity.reserved_bytes)
  assert_eq(capacity_after.reserved_objects, original_capacity.reserved_objects)
  assert_true(store.close().unwrap())
  database.close_checked().unwrap()
  state.close().unwrap()
}

///|
fn assert_native_publication_deletion_marker_close(fault : Bool?) -> Unit raise {
  let label = match fault {
    Some(false) => "refused"
    Some(true) => "lost-reply"
    None => "normal"
  }
  let (store, authority, library, root) = native_payload_fixture(
    "original-publication-deletion-fence-" + label,
    128L,
  ).unwrap()
  let run = native_payload_cid("expiring-publication")
  let sibling = native_payload_cid("unrelated-publication")
  let selected = @run_host.local_sdk_delivery_deletion_fence_coordinates(
    "local", authority, run,
  ).unwrap()
  let other = @run_host.local_sdk_delivery_deletion_fence_coordinates(
    "local", authority, sibling,
  ).unwrap()
  let key = selected.target()
  let pending = selected.body(false)
  let retired = selected.body(true)
  let point : (@sqlite.Database, @run_host.ClientJournalPhysicalKey, Int32) -> Result[
    @run_host.ClientJournalPhysicalRow?,
    @sqlite.NativeSqliteIssue,
  ] = (db, target, limit) => {
    match
      db.read_with_body_limit(
        target.namespace_name,
        target.key,
        limit.to_int64(),
      ) {
      Ok(row) =>
        Ok(Some({ key: target.key, revision: row.revision, body: row.body, }))
      Err(@sqlite.NotFound) => Ok(None)
      Err(issue) => Err(issue)
    }
  }
  let current = () => Ok(())
  let observe = (db : @sqlite.Database) => {
    selected.observe((target, limit) => point(db, target, limit), current)
  }
  let available = (
    original : @run_host.LocalSDKDeliveryDeletionFence,
    db : @sqlite.Database,
  ) => {
    original.require_available(
      (target, limit) => point(db, target, limit),
      current,
      @sqlite.Busy,
      @sqlite.Collision,
    )
  }

  let unrelated = other.target()
  let assert_unrelated = fn(db : @sqlite.Database) raise {
    if fault is None {
      assert_true(available(other, db) is Ok(_))
      return
    }
    let sibling = db.read(unrelated.namespace_name, unrelated.key).unwrap()
    assert_eq(sibling.revision, 0L)
    assert_eq(sibling.body, other.body(false))
  }
  assert_true(available(selected, store.database) is Ok(_))
  assert_true(observe(store.database) is Ok(Absent))
  assert_true(
    selected.observe(
      (_, _) => Ok(Some({ key: unrelated.key, revision: 0L, body: pending, })),
      current,
    )
    is Err(ChangedOriginal),
  )
  store.database.begin_journal_write().unwrap()
  if fault is Some(_) {
    store.database
    .insert(unrelated.namespace_name, unrelated.key, other.body(false))
    .unwrap()
    |> ignore
  }
  store.database.insert(key.namespace_name, key.key, pending).unwrap() |> ignore
  store.database.commit_journal_write().unwrap()
  assert_true(store.close().unwrap())

  let cold = open_store(library, root, authority, 128L, 8L, 65536L).unwrap()
  let original = cold.database.read(key.namespace_name, key.key).unwrap()
  assert_eq(original.revision, 0L)
  assert_eq(original.body, pending)
  assert_true(observe(cold.database) is Ok(Started))
  assert_true(available(selected, cold.database) is Err(@sqlite.Busy))
  assert_unrelated(cold.database)
  cold.database.begin_journal_write().unwrap()
  assert_true(observe(cold.database) is Ok(Started))
  cold.database
  .compare_exchange(key.namespace_name, key.key, original.revision, retired)
  .unwrap()
  |> ignore
  match fault {
    None => cold.database.commit_journal_write().unwrap()
    Some(applied) => {
      terminal_test_fail_commit(cold.database, 0, applied)
      let refusal = cold.database.commit_journal_write().unwrap_err()
      if applied {
        assert_true(refusal.outcome is @sqlite.CommitUnknown)
      } else {
        assert_true(refusal.outcome is @sqlite.CommitNotApplied)
        match cold.database.transaction_state().unwrap() {
          @sqlite.ActiveSqliteTransaction =>
            cold.database.rollback_journal_write().unwrap()
          @sqlite.NoActiveSqliteTransaction => ()
        }
      }
    }
  }
  assert_true(cold.close().unwrap())

  let reopened = open_store(library, root, authority, 128L, 8L, 65536L).unwrap()
  let original = reopened.database.read(key.namespace_name, key.key).unwrap()
  if fault is Some(false) {
    assert_eq(original.revision, 0L)
    assert_eq(original.body, pending)
    assert_true(observe(reopened.database) is Ok(Started))
    assert_true(available(selected, reopened.database) is Err(@sqlite.Busy))
    assert_unrelated(reopened.database)
    assert_true(reopened.close().unwrap())
    return
  }
  assert_eq(original.revision, 1L)
  assert_eq(original.body, retired)
  assert_true(available(selected, reopened.database) is Err(@sqlite.Busy))
  assert_unrelated(reopened.database)
  assert_true(observe(reopened.database) is Ok(Retired))
  assert_true(reopened.close().unwrap())
}

///|
test "native publication deletion marker keeps its own generation across Store close" {
  assert_native_publication_deletion_marker_close(None)
}

///|
test "native publication deletion marker observes both sides of a Finish COMMIT fault" {
  assert_native_publication_deletion_marker_close(Some(false))
  assert_native_publication_deletion_marker_close(Some(true))
}
