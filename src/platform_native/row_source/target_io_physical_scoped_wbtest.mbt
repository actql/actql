///|
#borrow(path)
extern "C" fn capture_fixture_open(path : Bytes, flags : Int32) -> Int32 = "open"

///|
extern "C" fn capture_fixture_close(fd : Int32) -> Int32 = "close"

///|
// This is an explicit physical-component fixture, not Account, Effect claim,
// operation-ledger, ordinary CLI or complete constructor-envelope acceptance.
let target_io_fixture_text = " {\"items\":[{\"id\":\"first\",\"value\":1},{\"id\":\"second\",\"value\":2}],\"keep\":\"untouched\"}\n"

///|
fn target_io_fixture_provider(
  directory : String,
  name : String,
  items~ : String = "items",
  max_rows~ : Int32 = 2,
) -> NativeRelationFilePreparedProvider {
  prepare_native_relation_file_provider(
    capture_fixture_declaration(),
    {
      directory,
      name,
      resource: "records",
      items_path: [items],
      key_path: None,
      primary_identity: "id",
    },
    {
      page: { max_bytes: 4096, max_nodes: 128, max_depth: 8, max_rows, },
      max_work: 1000000,
      chunk_bytes: 32,
      diagnostic_ceiling: 256,
    },
  ).unwrap()
}

///|
fn target_io_fixture_run(child : NativeRelationFileTargetIO) -> Unit raise {
  let mut complete = false
  for _ in 0..<100 {
    if child.advance().unwrap() {
      complete = true
      break
    }
  }
  assert_true(complete)
}

///|
fn target_io_fixture_update_work(directory : String) -> Unit raise {
  let provider = target_io_fixture_provider(directory, "target-update.json")
  let read = prepare_native_relation_file_target_io(
    provider,
    ["value"],
    "first",
  ).unwrap()
  assert_eq(read.snapshot(), None)
  assert_true(read.replacement_acknowledgment() is None)
  assert_eq(read.byte_counts(), (0L, 0L))
  target_io_fixture_run(read)
  let (before, version) = read.snapshot().unwrap()
  assert_eq(before, "{\"id\":\"first\",\"value\":1}")
  // Independent literal canonical-row digest, not a product-generated oracle.
  assert_eq(
    version, "sha256:a77b7acbf9bec014f38f734e7a6a4aad2907d4ca590d3a5e25cd108485f356b1",
  )
  assert_eq(
    read.byte_counts(),
    (target_io_fixture_text.length().to_int64(), 0L),
  )
  // Preview preparation validates against the SAME complete observed target,
  // without acquiring a Writer or changing either original observation.
  read.check_update("{\"value\":9}").unwrap()
  assert_true(read.check_update("{\"value\":\"bad\"}") is Err(Document(_)))
  assert_eq(read.snapshot(), Some((before, version)))
  assert_false(read.replacement_attempted)
  assert_eq(read.byte_counts().1, 0L)
  assert_true(read.close().unwrap())
  assert_true(read.check_update("{\"value\":9}") is Err(Unavailable))
  assert_true(read.close().unwrap())
  assert_eq(read.snapshot(), None)

  let update = prepare_native_relation_file_target_io(
    provider,
    ["value"],
    "first",
    update=Some((version, "{\"value\":9}", "target-update-stage")),
  ).unwrap()
  target_io_fixture_run(update)
  assert_eq(update.snapshot(), Some((before, version)))
  assert_eq(
    update.byte_counts(),
    (
      target_io_fixture_text.length().to_int64(),
      target_io_fixture_text.length().to_int64(),
    ),
  )
  assert_true(update.replacement_attempted)
  let ack = update.replacement_acknowledgment().unwrap()
  assert_false(ack.is_delete())
  assert_eq(ack.identity(), "first")
  assert_eq(ack.expected_version(), version)
  assert_eq(ack.changes_wire(), "{\"value\":9}")
  assert_eq(ack.selection().name, "target-update.json")
  let expected = target_io_fixture_text.replace_all(
    old="\"value\":1",
    new="\"value\":9",
  )
  assert_eq(ack.replacement(), @utf8.encode(expected))
  assert_eq(ack.generation().size, expected.length().to_int64())
  assert_true(
    update.root
    .unwrap()
    .verify_file_generation("target-update.json", ack.generation()),
  )
  assert_true(update.close().unwrap())
  assert_true(update.replacement_acknowledgment() is None)
  // This retained immutable observation is historical evidence, not another
  // physical child, current target proof or permission to repeat replacement.
  assert_eq(ack.replacement(), @utf8.encode(expected))
  let fresh = prepare_native_relation_file_target_io(
    provider,
    ["value"],
    "first",
  ).unwrap()
  target_io_fixture_run(fresh)
  let (after, after_version) = fresh.snapshot().unwrap()
  assert_eq(after, "{\"id\":\"first\",\"value\":9}")
  assert_true(after_version != version)
  assert_true(fresh.close().unwrap())

  let stale = prepare_native_relation_file_target_io(
    provider,
    ["value"],
    "first",
    update=Some((version, "{\"value\":7}", "target-stale-stage")),
  ).unwrap()
  let mut refused = false
  for _ in 0..<100 {
    match stale.advance() {
      Ok(false) => ()
      Err(Document(@rows.ForeignSource)) => {
        refused = true
        break
      }
      _ => fail("stale original target version did not refuse before write")
    }
  }
  assert_true(refused)
  assert_false(stale.replacement_attempted)
  assert_eq(
    stale.byte_counts(),
    (target_io_fixture_text.length().to_int64(), 0L),
  )
  assert_true(stale.advance() is Err(Document(@rows.ForeignSource)))
  assert_eq(stale.snapshot(), None)
  assert_true(stale.replacement_acknowledgment() is None)
  assert_true(stale.close().unwrap())

  // A fieldless DELETE Preview observes the same row/version without
  // acquiring a Writer. The existing UPDATE entrance still requires fields.
  assert_true(
    prepare_native_relation_file_target_io(provider, [], "first")
    is Err(InvalidInput),
  )
  assert_true(native_relation_file_target_io_capacity(provider, 0) is None)
  assert_true(native_relation_file_target_read_io_capacity(provider, 0) is None)
  let delete_maximum = native_relation_file_delete_target_io_capacity(provider).unwrap()
  let observed_size = Ref(None)
  let delete_preview = prepare_native_relation_file_delete_target_observation(
    provider,
    "first",
    bytes => {
      observed_size.val = Some(bytes)
      native_relation_file_delete_target_read_io_capacity(
        provider,
        response_bytes=Some(bytes),
      )
      is Some(_)
    },
  ).unwrap()
  target_io_fixture_run(delete_preview)
  assert_eq(observed_size.val, Some(expected.length()))
  assert_eq(delete_preview.snapshot(), Some((after, after_version)))
  assert_eq(delete_preview.byte_counts(), (expected.length().to_int64(), 0L))
  assert_true(delete_preview.check_update("{\"value\":8}") is Err(Unavailable))
  assert_false(delete_preview.replacement_attempted)
  assert_true(delete_preview.replacement_acknowledgment() is None)
  assert_true(delete_preview.close().unwrap())
  assert_true(delete_preview.snapshot() is None)

  let staged = Ref(None)
  let delete = prepare_native_relation_file_target_delete_io(
    provider,
    "first",
    after_version,
    "target-delete-stage",
    bytes => {
      staged.val = Some(bytes)
      guard native_relation_file_target_delete_construction(provider, bytes)
        is Some((actual, _)) else {
        return false
      }
      @execution.execution_capacity_retained_bytes(actual) <=
      @execution.execution_capacity_retained_bytes(delete_maximum) &&
      @execution.execution_capacity_execution_bytes(actual) <=
      @execution.execution_capacity_execution_bytes(delete_maximum)
    },
    predecessor=Some(ack),
  ).unwrap()
  target_io_fixture_run(delete)
  assert_eq(staged.val, Some(expected.length()))
  let removal = delete.replacement_acknowledgment().unwrap()
  let remaining = " {\"items\":[{\"id\":\"second\",\"value\":2}],\"keep\":\"untouched\"}\n"
  assert_true(removal.is_delete())
  assert_eq(removal.expected_version(), after_version)
  assert_eq(removal.replacement(), @utf8.encode(remaining))
  assert_eq(
    delete.byte_counts(),
    (expected.length().to_int64(), remaining.length().to_int64()),
  )
  assert_true(delete.close().unwrap())
  assert_true(delete.replacement_acknowledgment() is None)
  let sibling = prepare_native_relation_file_target_io(
    provider,
    ["value"],
    "second",
  ).unwrap()
  target_io_fixture_run(sibling)
  assert_eq(sibling.snapshot().unwrap().0, "{\"id\":\"second\",\"value\":2}")
  assert_true(sibling.close().unwrap())
}

///|
fn target_io_fixture_cancel_work(directory : String) -> Unit raise {
  let provider = target_io_fixture_provider(directory, "target-cancel.json")
  let child = prepare_native_relation_file_target_io(
    provider,
    ["value"],
    "first",
  ).unwrap()
  assert_false(child.advance().unwrap())
  assert_false(child.advance().unwrap())
  assert_eq(child.byte_counts(), (32L, 0L))
  assert_eq(child.snapshot(), None)
  assert_true(child.reader is Some(_))
  assert_true(child.close().unwrap())
  assert_true(child.reader is None && child.root is None)
  assert_true(child.close().unwrap())
  assert_true(child.advance() is Err(Unavailable))
  assert_eq(child.byte_counts(), (32L, 0L))
}

///|
fn target_io_fixture_physical(kind : Int32) -> Unit raise {
  let directory = @env.get_env_var("ACTQL_TEST_NATIVE_TARGET_IO_ROOT").unwrap()
  let suffix = match kind {
    0 => "update"
    1 => "cancel"
    2 => "sync"
    4 => "chain"
    5 => "inplace"
    6 => "replaced"
    7 => "insert"
    _ => "funding"
  }
  let path = @utf8.encode(directory + "/target-backing-" + suffix + "\u{0000}")
  let descriptor = capture_fixture_open(path, 2)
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
    _ =>
      fail("selected Native target fixture did not prepare its original domain")
  }
  arena.transfer_domain(domain).unwrap()
  arena.leave_backing_borrow_scope(backing).unwrap()
  arena.return_backing_borrow(backing).unwrap()
  arena.prepare_domain_read(domain).unwrap()
  let execution = match
    arena.prepare_domain_retained_execution(domain).unwrap() {
    @arena.ReadyRetainedExecution(value) => value
    _ => fail("selected Native target fixture retained execution is partial")
  }
  arena.enter_domain_retained_execution(execution).unwrap()
  match kind {
    0 => target_io_fixture_update_work(directory)
    1 => target_io_fixture_cancel_work(directory)
    2 => target_io_fixture_sync_work(directory)
    4 | 5 | 6 => target_io_fixture_lineage_work(directory, kind)
    7 => {
      target_io_fixture_insert_work(directory)
      target_io_fixture_ordered_before_work(directory)
      target_io_fixture_ordered_insert_work(directory)
    }
    _ => target_io_fixture_funding_work(directory)
  }
  arena.leave_domain_retained_execution(execution).unwrap()
  arena.close_domain_retained_execution(execution).unwrap()
  arena.close_domain_after_owner_ack(domain).unwrap()
  arena.try_close().unwrap()
  assert_eq(capture_fixture_close(descriptor), 0)
}

///|
test "Native target I/O reads original before and updates only the checked row once" {
  target_io_fixture_physical(0)
}

///|
test "Native target I/O retires its same partial Reader without refunding bytes" {
  target_io_fixture_physical(1)
}

///|
#borrow(root)
extern "C" fn target_io_fail_root_sync(
  root : @files.Root,
  failures : Int32,
) -> Unit = "actql_native_filesystem_test_fail_root_sync"

///|
fn target_io_fixture_sync_work(directory : String) -> Unit raise {
  let provider = target_io_fixture_provider(directory, "target-sync.json")
  let read = prepare_native_relation_file_target_io(
    provider,
    ["value"],
    "first",
  ).unwrap()
  target_io_fixture_run(read)
  let (_, version) = read.snapshot().unwrap()
  assert_true(read.close().unwrap())
  let child = prepare_native_relation_file_target_io(
    provider,
    ["value"],
    "first",
    update=Some((version, "{\"value\":9}", "target-sync-stage")),
  ).unwrap()
  let mut prepared = false
  for _ in 0..<100 {
    assert_false(child.advance().unwrap())
    if child.phase is TargetWriting {
      prepared = true
      break
    }
  }
  assert_true(prepared)
  // Fail the replacement sync and the first return of that same Writer.
  target_io_fail_root_sync(child.root.unwrap(), 2)
  guard child.advance() is Err(Filesystem(@files.Write(primary))) else {
    fail("expected the original replacement sync failure")
  }
  let original_writer = child.writer.unwrap()
  assert_true(child.replacement_outcome_unresolved())
  assert_true(child.replacement_attempted)
  assert_true(child.replacement_acknowledgment() is None)
  assert_eq(child.snapshot(), None)
  let observed = child.byte_counts()
  assert_eq(
    observed,
    (
      target_io_fixture_text.length().to_int64(),
      target_io_fixture_text.length().to_int64(),
    ),
  )
  // A failed durable replacement has no normal result or retry entrance.
  assert_true(
    child.advance() is Err(Filesystem(@files.Write(same))) && same == primary,
  )
  assert_true(child.close() is Err(Filesystem(@files.Cleanup(_))))
  assert_false(child.replacement_outcome_unresolved())
  assert_true(
    child.writer is Some(retained) && physical_equal(retained, original_writer),
  )
  assert_true(
    child.issue is Some(Filesystem(@files.Write(same))) && same == primary,
  )
  assert_true(child.advance() is Err(Unavailable))
  assert_eq(child.byte_counts(), observed)
  assert_true(child.close().unwrap())
  assert_true(child.writer is None)
  assert_true(
    child.issue is Some(Filesystem(@files.Write(same))) && same == primary,
  )
  assert_true(child.close().unwrap())
  assert_eq(child.byte_counts(), observed)
  // The independent physical File can use its own original version after
  // the first Writer returns, without borrowing the uncertain generation.
  let sibling = prepare_native_relation_file_target_io(
    target_io_fixture_provider(directory, "target-sync-sibling.json"),
    ["value"],
    "first",
    update=Some((version, "{\"value\":8}", "target-sync-sibling-stage")),
  ).unwrap()
  assert_eq(sibling.byte_counts(), (0L, 0L))
  target_io_fixture_run(sibling)
  let sibling_ack = sibling.replacement_acknowledgment().unwrap()
  assert_eq(sibling_ack.selection().name, "target-sync-sibling.json")
  assert_eq(
    sibling_ack.replacement(),
    @utf8.encode(
      target_io_fixture_text.replace_all(old="\"value\":1", new="\"value\":8"),
    ),
  )
  assert_false(sibling.replacement_outcome_unresolved())
  assert_true(sibling.close().unwrap())
  // Physical cleanup preserves the already replaced business file. This
  // independent read is not a business success or a claim/Journal ACK.
  let fresh = prepare_native_relation_file_target_io(
    provider,
    ["value"],
    "first",
  ).unwrap()
  target_io_fixture_run(fresh)
  assert_eq(fresh.snapshot().unwrap().0, "{\"id\":\"first\",\"value\":9}")
  assert_true(fresh.close().unwrap())
}

///|
test "Native target I/O preserves a replaced file after ambiguous directory sync" {
  target_io_fixture_physical(2)
}

///|
// Explicit quota callbacks, not a normal operation/Account supplier. Actual
// original FS observations/readers prove the callback precedes body allocation.
fn target_io_fixture_funding_work(directory : String) -> Unit raise {
  target_update_quote_work()
  let provider = target_io_fixture_provider(directory, "target-funding.json")
  let calls = Ref(0)
  let measured = Ref(-1)
  let before_body = Ref(false)
  let holder : Ref[NativeRelationFileTargetIO?] = Ref(None)
  let child = prepare_native_relation_file_target_io(
    provider,
    ["value"],
    "first",
    before_response=Some(bytes => {
      calls.val += 1
      measured.val = bytes
      let original = holder.val.unwrap()
      before_body.val = original.observation is Some(_) &&
        original.reader is None &&
        original.buffer is None &&
        original.advance() is Err(Unavailable) &&
        original.close() is Err(Unavailable)
      true
    }),
  ).unwrap()
  holder.val = Some(child)
  target_io_fixture_run(child)
  assert_eq(calls.val, 1)
  assert_eq(measured.val, target_io_fixture_text.length())
  assert_true(before_body.val)
  assert_eq(
    child.byte_counts(),
    (target_io_fixture_text.length().to_int64(), 0L),
  )
  assert_eq(child.snapshot().unwrap().0, "{\"id\":\"first\",\"value\":1}")
  assert_false(child.replacement_attempted)
  assert_true(child.close().unwrap())
  holder.val = None
  let refusals = Ref(0)
  let refused = prepare_native_relation_file_target_io(
    provider,
    ["value"],
    "first",
    before_response=Some(_ => {
      refusals.val += 1
      false
    }),
  ).unwrap()
  assert_true(refused.advance() is Err(Capacity))
  assert_true(refused.reader is None && refused.buffer is None)
  assert_true(refused.root is Some(_) && refused.observation is Some(_))
  assert_eq(refused.byte_counts(), (0L, 0L))
  assert_true(refused.advance() is Err(Capacity))
  assert_eq(refusals.val, 1)
  assert_true(refused.close().unwrap())
  assert_true(refused.root is None && refused.observation is None)
  assert_true(
    prepare_native_relation_file_target_io(
      provider,
      ["value"],
      "first",
      update=Some(("version", "{}", "stage")),
      before_response=Some(_ => true),
    )
    is Err(InvalidInput),
  )
  // A distinct named update entrance stages its SAME response outside locks.
  // Decline happens before Reader/body/write and keeps the partial Root for
  // the original close; the general update+callback refusal above stays exact.
  let update_holder : Ref[NativeRelationFileTargetIO?] = Ref(None)
  let update_calls = Ref(0)
  let update_before_body = Ref(false)
  let update = prepare_native_relation_file_target_update_io(
    provider,
    ["value"],
    "first",
    (
      "sha256:a77b7acbf9bec014f38f734e7a6a4aad2907d4ca590d3a5e25cd108485f356b1",
      "{\"value\":9}", "target-staged-update",
    ),
    bytes => {
      let current = update_holder.val.unwrap()
      update_calls.val += 1
      update_before_body.val = bytes == target_io_fixture_text.length() &&
        current.lock is None &&
        current.reader is None &&
        current.buffer is None &&
        current.advance() is Err(Unavailable) &&
        current.close() is Err(Unavailable)
      true
    },
  ).unwrap()
  update_holder.val = Some(update)
  target_io_fixture_run(update)
  assert_eq(update_calls.val, 1)
  assert_true(update_before_body.val)
  assert_true(update.replacement_attempted)
  assert_eq(
    update.replacement_acknowledgment().unwrap().replacement(),
    @utf8.encode(
      target_io_fixture_text.replace_all(old="\"value\":1", new="\"value\":9"),
    ),
  )
  assert_true(update.close().unwrap())
  update_holder.val = None
  let declined = prepare_native_relation_file_target_update_io(
    provider,
    ["value"],
    "first",
    ("version", "{}", "declined-update"),
    _ => false,
  ).unwrap()
  assert_true(declined.advance() is Err(Capacity))
  assert_true(
    declined.lock is None && declined.reader is None && declined.buffer is None,
  )
  assert_false(declined.replacement_attempted)
  assert_eq(declined.byte_counts(), (0L, 0L))
  assert_true(declined.close().unwrap())
  let external = @utf8.encode(
    target_io_fixture_text.replace_all(old="\"value\":1", new="\"value\":7"),
  )
  let descriptor = capture_fixture_open(
    @utf8.encode(directory + "/target-funding.json\u{0000}"),
    2,
  )
  assert_true(descriptor >= 0)
  let mutated = Ref(false)
  let stale_after_callback = prepare_native_relation_file_target_update_io(
    provider,
    ["value"],
    "first",
    (
      "sha256:286d43ac0985c9c0fcba88ffdf628b47d1cd3ded536717747180f7364501d408",
      "{\"value\":8}", "stale-after-callback",
    ),
    _ => {
      mutated.val = target_lineage_pwrite(
          descriptor,
          external,
          external.length().to_int64(),
          0L,
        ) ==
        external.length().to_int64() &&
        target_lineage_sync(descriptor) == 0
      true
    },
  ).unwrap()
  let mut refused_after_callback = false
  for _ in 0..<100 {
    match stale_after_callback.advance() {
      Ok(false) => ()
      Err(Document(@rows.ForeignSource)) => {
        refused_after_callback = true
        break
      }
      _ => fail("post-callback original version must refuse before replacement")
    }
  }
  assert_true(mutated.val && refused_after_callback)
  assert_false(stale_after_callback.replacement_attempted)
  assert_true(stale_after_callback.close().unwrap())
  assert_eq(capture_fixture_close(descriptor), 0)
  for bytes in [-1, provider.limits.page.max_bytes + 1] {
    assert_true(
      native_relation_file_target_read_io_capacity(
        provider,
        1,
        response_bytes=Some(bytes),
      )
      is None,
    )
  }
  let initial = native_relation_file_target_read_io_capacity(
    provider,
    1,
    response_bytes=Some(0),
  ).unwrap()
  let actual = native_relation_file_target_read_io_capacity(
    provider,
    1,
    response_bytes=Some(target_io_fixture_text.length()),
  ).unwrap()
  let maximum = native_relation_file_target_read_io_capacity(provider, 1).unwrap()
  assert_true(
    @execution.execution_capacity_retained_bytes(initial) <=
    @execution.execution_capacity_retained_bytes(actual),
  )
  assert_true(
    @execution.execution_capacity_retained_bytes(actual) <=
    @execution.execution_capacity_retained_bytes(maximum),
  )
}

///|
test "Native target response funding uses the original size before Reader and buffer" {
  target_io_fixture_physical(3)
}

///|
fn target_io_fixture_insert_work(directory : String) -> Unit raise {
  let provider = target_io_fixture_provider(
    directory,
    "target-insert.json",
    max_rows=3,
  )
  let mapped_wire = "{\"value\":3}"
  let original_bytes = target_io_fixture_text.length()
  let (initial, _) = native_relation_file_target_insert_construction(
    provider,
    None,
    None,
  ).unwrap()
  assert_true(
    native_relation_file_target_insert_construction(
      provider,
      Some(provider.limits.page.max_bytes),
      Some(mapped_wire),
    )
    is None,
  )
  let placed = Ref(0)
  let insert = prepare_native_relation_file_target_insert_io(
    provider,
    "third",
    mapped_wire,
    "target-insert-stage",
    bytes => {
      placed.val = bytes
      guard native_relation_file_target_insert_construction(
          provider,
          Some(bytes),
          Some(mapped_wire),
        )
        is Some((actual, _)) else {
        return false
      }
      @execution.execution_capacity_execution_bytes(actual) >
      @execution.execution_capacity_execution_bytes(initial)
    },
  ).unwrap()
  target_io_fixture_run(insert)
  assert_eq(placed.val, original_bytes)
  let acknowledgment = insert.replacement_acknowledgment().unwrap()
  let expected = " {\"items\":[{\"id\":\"first\",\"value\":1},{\"id\":\"second\",\"value\":2},{\"id\":\"third\",\"value\":3}],\"keep\":\"untouched\"}\n"
  assert_true(acknowledgment.is_insert())
  assert_false(acknowledgment.is_delete())
  assert_eq(acknowledgment.identity(), "third")
  assert_eq(acknowledgment.changes_wire(), mapped_wire)
  assert_eq(acknowledgment.replacement(), @utf8.encode(expected))
  assert_eq(
    insert.byte_counts(),
    (original_bytes.to_int64(), expected.length().to_int64()),
  )
  assert_eq(insert.snapshot(), None)
  assert_true(insert.close().unwrap())
  assert_true(
    insert.root is None && insert.lock is None && insert.writer is None,
  )
  assert_true(insert.replacement_acknowledgment() is None)

  // The same path can be locked again after the first owner's actual close.
  // A full collection must still refuse before creating a replacement.
  let refused = prepare_native_relation_file_target_insert_io(
    provider,
    "fourth",
    "{\"value\":4}",
    "target-refused-insert",
    _ => true,
  ).unwrap()
  let mut stopped = false
  for _ in 0..<100 {
    match refused.advance() {
      Ok(false) => ()
      Err(Document(@rows.InvalidPage)) => {
        stopped = true
        break
      }
      _ => fail("full collection did not refuse before native replacement")
    }
  }
  assert_true(stopped)
  assert_eq(refused.byte_counts(), (expected.length().to_int64(), 0L))
  assert_true(refused.replacement_acknowledgment() is None)
  assert_true(refused.close().unwrap())
  let reopened = prepare_native_relation_file_target_io(
    provider,
    ["value"],
    "third",
  ).unwrap()
  target_io_fixture_run(reopened)
  assert_eq(reopened.snapshot().unwrap().0, "{\"id\":\"third\",\"value\":3}")
  assert_true(reopened.close().unwrap())
}

///|
fn target_io_fixture_ordered_declaration(
  label_nullable : Bool,
) -> @rows.RowDeclaration {
  @rows.restore_relation_row_declaration(
    "ordered",
    "fixture",
    "fixture/0.1",
    @rows.project_relation_declaration_input(
      {
        "views": [
          {
            "resource": "records",
            "resource_kind": "record",
            "schema": {
              "site": { "type": "string", "nullable": false },
              "serial": { "type": "int64", "nullable": false },
              "label": { "type": "string", "nullable": label_nullable },
            },
            "facts": {
              "relation_keys": { "candidate_keys": [["site", "serial"]] },
            },
          },
        ],
      },
      65536,
      8192,
      32,
    ).unwrap(),
    None,
  ).unwrap()
}

///|
fn target_io_fixture_ordered_before_work(directory : String) -> Unit raise {
  let target = prepare_native_relation_file_provider(
    target_io_fixture_ordered_declaration(false),
    {
      directory,
      name: "target-ordered-before.json",
      resource: "records",
      items_path: ["items"],
      key_path: Some(["keys"]),
      primary_identity: "site",
    },
    {
      page: { max_bytes: 65536, max_nodes: 128, max_depth: 8, max_rows: 4, },
      max_work: 1000000,
      chunk_bytes: 32,
      diagnostic_ceiling: 256,
    },
    ordered_fields=Some(["site", "serial"]),
  ).unwrap()
  let contract = @rows.relation_document_prepared_contract(
    target.prepared_contract,
  )
  let initial = native_ordered_target_capture_initial_capacity(target, 1).unwrap()
  let initial_bytes = @execution.execution_capacity_execution_bytes(initial)
  let legacy = native_relation_file_target_read_io_capacity(
    target,
    1,
    response_bytes=Some(0),
  ).unwrap()
  assert_true(
    initial_bytes < @execution.execution_capacity_execution_bytes(legacy),
  )
  let physical_bytes = 167
  let before_bound = native_ordered_target_before_wire_bound(
    contract,
    target.limits.page.max_bytes,
    physical_bytes,
  )
  assert_eq(before_bound, 4138)
  // U+0344 expands in NFC. The original typed Text emission preserves it;
  // neither the quote nor verification replaces that spelling in Before.
  assert_eq(
    @canonical.normalize_nfc_lf("\u{0344}").unwrap(),
    "\u{0308}\u{0301}",
  )
  for
    (key, expected_before, expected_version) in [
      (
        "[\"west\",\"-9223372036854775808\"]", "{\"label\":\"\u{0344}\\n\\\"\\\\😀\",\"serial\":\"-9223372036854775808\",\"site\":\"west\"}",
        "sha256:ec5812890f6d2fc41f42abafde54bfd4e736376ed90fcf4d4618eb678da6ce58",
      ),
      (
        "[\"east\",\"9223372036854775807\"]", "{\"label\":\"plain\",\"serial\":\"9223372036854775807\",\"site\":\"east\"}",
        "sha256:f6f0b644bb748811cdbf0aff84be6bba17bc07b667295a6abe838613b643847e",
      ),
    ] {
    let quote = bytes => {
      let (value, _) = native_relation_file_ordered_target_construction(
        target,
        1,
        key,
        ObserveTarget,
        Some(bytes),
      ).unwrap()
      @execution.execution_capacity_execution_bytes(value)
    }
    let exact = Int64::max(initial_bytes, quote(physical_bytes))
    let observed = Ref(0)
    let open = budget => {
      assert_true(native_ordered_target_capture_selector_valid(target, key))
      prepare_native_relation_file_ordered_target_io(
        target,
        ["label"],
        key,
        ObserveTarget,
        bytes => {
          observed.val += 1
          bytes == physical_bytes &&
          Int64::max(initial_bytes, quote(bytes)) <= budget
        },
      ).unwrap()
    }
    let unopened = open(exact)
    assert_true(unopened.root is None && unopened.observation is None)
    assert_true(unopened.close().unwrap())
    assert_eq(observed.val, 0)
    let short = open(exact - 1L)
    assert_true(short.advance() is Err(Capacity))
    assert_eq(observed.val, 1)
    assert_eq(short.byte_counts(), (0L, 0L))
    assert_true(short.reader is None && short.buffer is None)
    assert_eq(short.snapshot(), None)
    assert_true(short.close().unwrap())
    assert_true(short.root is None && short.observation is None)
    let child = open(exact)
    target_io_fixture_run(child)
    assert_eq(observed.val, 2)
    let (before, version) = child.snapshot().unwrap()
    assert_true(@utf8.encode(before).length() <= before_bound)
    assert_eq((before, version), (expected_before, expected_version))
    // Replacement DATA can grow beyond the received file even for this
    // closed schema. Its existing validation and limits are independent.
    let expanded = "{\"label\":\"" + "x".repeat(512) + "\"}"
    child.check_update(expanded).unwrap()
    assert_true(
      child.check_update("{\"serial\":\"9223372036854775806\"}")
      is Err(Document(_)),
    )
    assert_eq(child.byte_counts(), (physical_bytes.to_int64(), 0L))
    assert_true(child.replacement_acknowledgment() is None)
    assert_true(child.close().unwrap())
  }
}

///|
fn target_io_fixture_ordered_insert_work(directory : String) -> Unit raise {
  let declaration = target_io_fixture_ordered_declaration(true)
  let target = prepare_native_relation_file_provider(
    declaration,
    {
      directory,
      name: "target-ordered.json",
      resource: "records",
      items_path: ["items"],
      key_path: Some(["keys"]),
      primary_identity: "site",
    },
    {
      page: { max_bytes: 4096, max_nodes: 128, max_depth: 8, max_rows: 4, },
      max_work: 1000000,
      chunk_bytes: 32,
      diagnostic_ceiling: 256,
    },
    ordered_fields=Some(["site", "serial"]),
  ).unwrap()
  let key = "[\"west\",\"9223372036854775807\"]"
  let original = " {\"keys\":[\"site\",\"serial\"],\"items\":[{\"site\":\"west\",\"serial\":9223372036854775806,\"label\":\"keep\"},{\"site\":\"east\",\"serial\":9223372036854775807,\"label\":null}],\"control\":[\"untouched\"]}\n"
  assert_eq(
    native_ordered_target_before_wire_bound(
      @rows.relation_document_prepared_contract(target.prepared_contract),
      target.limits.page.max_bytes,
      original.length(),
    ),
    target.limits.page.max_bytes,
  )
  let expected = " {\"keys\":[\"site\",\"serial\"],\"items\":[{\"site\":\"west\",\"serial\":9223372036854775806,\"label\":\"keep\"},{\"site\":\"east\",\"serial\":9223372036854775807,\"label\":null},{\"label\":\"new\",\"serial\":9223372036854775807,\"site\":\"west\"}],\"control\":[\"untouched\"]}\n"
  let open = (mutation : NativeRelationFileTargetMutation) => {
    let writable = match mutation {
      InsertTarget(_, _) | DeleteTarget(_, _) | ObserveDeleteTarget => []
      _ => ["label"]
    }
    let (initial, _) = native_relation_file_ordered_target_construction(
      target,
      writable.length(),
      key,
      mutation,
      None,
    ).unwrap()
    prepare_native_relation_file_ordered_target_io(
      target,
      writable,
      key,
      mutation,
      bytes => {
        guard native_relation_file_ordered_target_construction(
            target,
            writable.length(),
            key,
            mutation,
            Some(bytes),
          )
          is Some((actual, _)) else {
          return false
        }
        @execution.execution_capacity_execution_bytes(actual) >
        @execution.execution_capacity_execution_bytes(initial)
      },
    ).unwrap()
  }
  let observed = open(ObserveOptionalTarget)
  assert_false(observed.target_absent())
  target_io_fixture_run(observed)
  assert_true(observed.target_absent())
  assert_eq(observed.snapshot(), None)
  assert_eq(observed.byte_counts(), (original.length().to_int64(), 0L))
  assert_true(observed.close().unwrap())
  assert_false(observed.target_absent())

  let mapped = "{\"label\":\"new\"}"
  let insert = open(InsertTarget(mapped, "target-ordered-insert"))
  target_io_fixture_run(insert)
  let ack = insert.replacement_acknowledgment().unwrap()
  assert_true(ack.is_insert())
  assert_eq(ack.identity(), key)
  assert_eq(ack.changes_wire(), mapped)
  assert_eq(ack.replacement(), @utf8.encode(expected))
  assert_true(insert.close().unwrap())
  assert_true(
    insert.root is None && insert.lock is None && insert.writer is None,
  )

  // The independently re-opened file now contains the approved tuple. A
  // second insert must refuse under the same original lock before replacement.
  let duplicate = open(InsertTarget(mapped, "target-ordered-duplicate"))
  let mut stopped = false
  for _ in 0..<100 {
    match duplicate.advance() {
      Ok(false) => ()
      Err(Document(@rows.InvalidPage)) => {
        stopped = true
        break
      }
      _ => fail("existing ordered key did not refuse before replacement")
    }
  }
  assert_true(stopped)
  assert_eq(duplicate.byte_counts(), (expected.length().to_int64(), 0L))
  assert_true(duplicate.replacement_acknowledgment() is None)
  assert_true(duplicate.close().unwrap())
  let reopened = open(ObserveOptionalTarget)
  target_io_fixture_run(reopened)
  assert_false(reopened.target_absent())
  let (before_update, before_version) = reopened.snapshot().unwrap()
  assert_eq(
    before_update, "{\"label\":\"new\",\"serial\":\"9223372036854775807\",\"site\":\"west\"}",
  )
  let changes = "{\"label\":\"updated\"}"
  reopened.check_update(changes).unwrap()
  assert_eq(reopened.byte_counts().1, 0L)
  assert_true(reopened.close().unwrap())

  let update = open(
    UpdateTarget(before_version, changes, "target-ordered-update"),
  )
  target_io_fixture_run(update)
  let updated = update.replacement_acknowledgment().unwrap()
  assert_eq(updated.identity(), key)
  assert_true(updated.has_ordered_key())
  assert_eq(updated.expected_version(), before_version)
  assert_false(updated.is_delete())
  assert_false(updated.is_insert())
  assert_eq(updated.changes_wire(), changes)
  let expected_update = expected.replace(
    old="\"label\":\"new\"",
    new="\"label\":\"updated\"",
  )
  assert_eq(updated.replacement(), @utf8.encode(expected_update))
  assert_true(update.close().unwrap())

  let stale = open(DeleteTarget(before_version, "target-ordered-stale-delete"))
  let mut stale_refused = false
  for _ in 0..<100 {
    match stale.advance() {
      Ok(false) => ()
      Err(Document(@rows.ForeignSource)) => {
        stale_refused = true
        break
      }
      _ => fail("stale ordered target version did not refuse before deletion")
    }
  }
  assert_true(stale_refused)
  assert_eq(stale.byte_counts(), (expected_update.length().to_int64(), 0L))
  assert_false(stale.replacement_attempted)
  assert_true(stale.close().unwrap())

  let read_delete = open(ObserveDeleteTarget)
  target_io_fixture_run(read_delete)
  let (before_delete, delete_version) = read_delete.snapshot().unwrap()
  assert_eq(
    before_delete, "{\"label\":\"updated\",\"serial\":\"9223372036854775807\",\"site\":\"west\"}",
  )
  assert_true(delete_version != before_version)
  assert_true(read_delete.close().unwrap())
  let delete = open(DeleteTarget(delete_version, "target-ordered-delete"))
  target_io_fixture_run(delete)
  let deleted = delete.replacement_acknowledgment().unwrap()
  assert_true(deleted.is_delete())
  assert_true(deleted.has_ordered_key())
  assert_eq(deleted.identity(), key)
  assert_eq(deleted.expected_version(), delete_version)
  assert_eq(deleted.replacement(), @utf8.encode(original))
  assert_true(delete.close().unwrap())

  let absent = open(ObserveOptionalTarget)
  target_io_fixture_run(absent)
  assert_true(absent.target_absent())
  assert_eq(absent.byte_counts(), (original.length().to_int64(), 0L))
  assert_true(absent.close().unwrap())
}

///|
test "Native target I/O inserts one typed row with original lock and cleanup" {
  target_io_fixture_physical(7)
}
