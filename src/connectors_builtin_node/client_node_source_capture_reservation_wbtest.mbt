///|
test "Source capture reservation has a fixed extent" {
  let run_id = "d504cd47-c25c-40a4-9c1a-c51dfdad4808"
  let key = Bytes::make(32, b'\x11')
  let (single, _) = seal_node_source_capture(run_id, key, "{\"rows\":[1]}", _ => {
    true
  }).unwrap()
  let rows = Array::make(10_000, "2").join(",")
  let (large, _) = seal_node_source_capture(
    run_id,
    key,
    "{\"rows\":[" + rows + "]}",
    _ => true,
  ).unwrap()
  assert_true(large.bytes > single.bytes)
  assert_eq(@utf8.encode(run_id).length(), 36)
  let inventories : Array[FixedArray[SourceCaptureHolding]] = [
    [single],
    [large],
    [single, large],
  ]
  for holdings in inventories {
    let reservation = source_capture_inventory(run_id, holdings, _ => true).unwrap()
    let encoded = reservation.encode()
    let restored = SourceCaptureReservation::decode(encoded).unwrap()
    assert_eq(encoded.length(), 41)
    assert_eq(restored.objects, holdings.length())
    assert_eq(restored.bytes, reservation.bytes)
    assert_eq(restored.holdings_digest, reservation.holdings_digest)
    assert_eq(restored.encode(), encoded)
  }
}

///|
test "Source capture reservation refuses corrupt extents and states" {
  let original : SourceCaptureReservation = {
    objects: 1,
    bytes: 512,
    state: SourceCaptureRetiring,
    holdings_digest: @sha.digest(b"Source holding"),
  }
  let encoded = original.encode()
  assert_true(SourceCaptureReservation::decode(encoded + b"\x00") is None)
  assert_true(
    SourceCaptureReservation::decode(
      encoded[:8].to_owned() + b"\x03" + encoded[9:].to_owned(),
    )
    is None,
  )
  assert_true(
    SourceCaptureReservation::decode({ ..original, objects: 100_001, }.encode())
    is None,
  )
}

///|
test "Source capture confirmation replaces only the exact preparing row" {
  let target : @publication_host.ClientJournalPhysicalKey = {
    namespace_name: @publication_host.CLIENT_SOURCE_CAPTURE_RESERVATION_NAMESPACE,
    key: "d504cd47-c25c-40a4-9c1a-c51dfdad4808",
  }
  let original : SourceCaptureReservation = {
    objects: 1,
    bytes: 512,
    state: SourceCapturePreparing,
    holdings_digest: @sha.digest(b"Source holding"),
  }
  let preparing : @node_sqlite.SqliteRecordPoint = {
    revision: 0L,
    body: original.encode(),
  }
  let plan = confirm_source_capture_plan(target, preparing, original).unwrap()
  assert_true(plan.mutations.is_empty())
  let replacement = plan.exact_replacement.unwrap()
  assert_eq(replacement.original.row.body, original.encode())
  assert_eq(replacement.original.row.revision, 0L)
  assert_eq(replacement.revision, 1L)
  let retained = { ..original, state: SourceCaptureRetained, }.encode()
  assert_true(
    plan.matches_successor((namespace_name, key, revision, body) => {
      namespace_name == target.namespace_name &&
      key == target.key &&
      revision == 1L &&
      body == retained
    }),
  )
  assert_false(
    plan.matches_successor((_, _, revision, body) => {
      revision == 0L && body == retained
    }),
  )
  assert_true(
    confirm_source_capture_plan(target, preparing, { ..original, bytes: 513, })
    is None,
  )
  assert_true(
    confirm_source_capture_plan(target, preparing, {
      ..original,
      holdings_digest: @sha.digest(b"different Source holding"),
    })
    is None,
  )
  assert_true(
    confirm_source_capture_plan(
      target,
      { revision: 1L, body: retained, },
      original,
    )
    is None,
  )
}

///|
test "Source capture cold discovery pages only reservation keys" {
  let namespace_name = @publication_host.CLIENT_SOURCE_CAPTURE_RESERVATION_NAMESPACE
  for count in [0, 100, 1_000] {
    let root = model_state_test_directory()
    defer remove_model_state_test_directory(root)
    let database = open_original_model_state_test_database(root, "run", b"Run")
    defer close_original_model_state_test_database(database)
    let points = bind_original_model_state_test_points(database)
    let journal = original_model_state_test_journal(
      database, points, "committed",
    )
    for index in 0..<count {
      add_original_model_state_test_row(
        database,
        "client_runs",
        index.to_string(),
        b"Unrelated Run",
      )
    }
    let empty = client_list_node_source_capture_recovery(journal, "").unwrap()
    assert_true(empty.run_ids.is_empty())
    assert_eq(empty.next, None)
    for index in 0..<count {
      let run_id = "d504cd47-c25c-40a4-9c1a-\{100000000000L + index.to_int64()}"
      add_original_model_state_test_row(
        database, namespace_name, run_id, b"Unread reservation",
      )
    }
    let first = client_list_node_source_capture_recovery(journal, "").unwrap()
    assert_eq(first.run_ids.length(), count.min(ORIGINAL_MODEL_RETIREMENT_PAGE))
    let mut keys = first.run_ids.length()
    let mut pages = 1
    let mut after = first.next
    while after is Some(cursor) {
      let page = client_list_node_source_capture_recovery(journal, cursor).unwrap()
      assert_true(page.run_ids.length() <= ORIGINAL_MODEL_RETIREMENT_PAGE)
      assert_true(page.run_ids.all(key => key > cursor))
      keys += page.run_ids.length()
      pages += 1
      after = page.next
    }
    println(
      "Source capture recovery: \{count} Runs, \{empty.run_ids.length()} keys without reservations, \{keys} from \{pages} page reads with reservations",
    )
    assert_eq(keys, count)
  }
}

///|
extern "js" fn reopen_source_capture_test_database(
  root : String,
) -> OriginalModelStateTestDatabase =
  #| root => new (process.getBuiltinModule('node:sqlite').DatabaseSync)(
  #|   process.getBuiltinModule('node:path').join(root, 'client.sqlite3'))

///|
test "Source capture confirmation survives a lost reply after Retained commits" {
  let target : @publication_host.ClientJournalPhysicalKey = {
    namespace_name: @publication_host.CLIENT_SOURCE_CAPTURE_RESERVATION_NAMESPACE,
    key: "d504cd47-c25c-40a4-9c1a-c51dfdad4808",
  }
  let preparing : SourceCaptureReservation = {
    objects: 1,
    bytes: 512,
    state: SourceCapturePreparing,
    holdings_digest: @sha.digest(b"Source holding"),
  }
  let body = preparing.encode()
  let plan = confirm_source_capture_plan(
    target,
    { revision: 0L, body, },
    preparing,
  ).unwrap()
  let root = model_state_test_directory()
  defer remove_model_state_test_directory(root)
  {
    let database = open_original_model_state_test_database(root, "run", b"Run")
    defer close_original_model_state_test_database(database)
    let points = bind_original_model_state_test_points(database)
    add_original_model_state_test_row(
      database,
      target.namespace_name,
      target.key,
      body,
    )
    let lost = original_model_state_test_journal(database, points, "unknown")
    assert_true(
      commit_source_capture_plan(lost, () => true, _ => Ok(plan)) is Err(_),
    )
  }
  let reopened_database = reopen_source_capture_test_database(root)
  defer close_original_model_state_test_database(reopened_database)
  let reopened = original_model_state_test_journal(
    reopened_database,
    bind_original_model_state_test_points(reopened_database),
    "",
  )
  let retained = { ..preparing, state: SourceCaptureRetained, }.encode()
  let matched = reopened
    .read_snapshot(rows => {
      rows.matches_exact(target.namespace_name, target.key, 1L, retained)
    })
    .unwrap()
  assert_true(matched)
  assert_true(
    commit_source_capture_plan(reopened, () => true, _ => Ok(plan)) is Err(_),
  )
}

///|
test "Source capture inventory binds original holdings and counts unique ciphertext" {
  let run_id = "d504cd47-c25c-40a4-9c1a-c51dfdad4808"
  let semantic_a = "sha256:" + "a".repeat(64)
  let semantic_b = "sha256:" + "b".repeat(64)
  let object = "sha256:" + "c".repeat(64)
  let first : SourceCaptureHolding = {
    holding_cid: @publication.source_capture_holding_cid(run_id, semantic_a).unwrap(),
    semantic_cid: semantic_a,
    object_cid: object,
    bytes: 512,
  }
  let second : SourceCaptureHolding = {
    ..first,
    holding_cid: @publication.source_capture_holding_cid(run_id, semantic_b).unwrap(),
    semantic_cid: semantic_b,
  }
  let single = source_capture_inventory(run_id, [first], _ => true).unwrap()
  let together = source_capture_inventory(run_id, [first, second], _ => true).unwrap()
  let reversed = source_capture_inventory(run_id, [second, first], _ => true).unwrap()
  assert_eq(together.objects, 1)
  assert_eq(together.bytes, 512)
  assert_eq(together.encode(), reversed.encode())
  assert_false(together.holdings_digest == single.holdings_digest)
  let separate = source_capture_inventory(
    run_id,
    [first, { ..second, object_cid: "sha256:" + "d".repeat(64), }],
    _ => true,
  ).unwrap()
  assert_eq(separate.objects, 2)
  assert_eq(separate.bytes, 1024)
  assert_eq(
    source_capture_holdings_digest(run_id, [
      (second.holding_cid, second.semantic_cid),
      (first.holding_cid, first.semantic_cid),
    ]),
    Some(separate.holdings_digest),
  )
  assert_true(
    source_capture_inventory(run_id, [first, first], _ => true) is None,
  )
  assert_true(
    source_capture_inventory(run_id, [first, { ..second, bytes: 513, }], _ => {
      true
    })
    is None,
  )
  assert_true(
    source_capture_inventory(run_id, [{ ..first, semantic_cid: semantic_b, }], _ => {
      true
    })
    is None,
  )
}

///|
test "Source capture ciphertext opens under the existing continuation role and key" {
  let run_id = "d504cd47-c25c-40a4-9c1a-c51dfdad4808"
  let key = Bytes::make(32, b'\x11')
  let wire = "{\"rows\":[1]}"
  let (holding, ciphertext) = seal_node_source_capture(run_id, key, wire, _ => {
    true
  }).unwrap()
  let plaintext = @utf8.encode(wire)
  let semantic_cid = "sha256:" + @sha.hex(plaintext)
  let legacy_aad = @utf8.encode(
    "actql-private-publication-evidence/0.1\u0000source_capture\u0000" +
    semantic_cid,
  )
  assert_eq(holding.semantic_cid, semantic_cid)
  assert_eq(holding.object_cid, "sha256:" + @sha.hex(ciphertext))
  assert_eq(holding.bytes, ciphertext.length())
  assert_eq(open_node_source_capture(holding, ciphertext, key), Some(plaintext))
  assert_eq(
    open_node_private_evidence(
      ciphertext,
      legacy_aad,
      key,
      @publication.SourceCapture,
    ),
    Some(plaintext),
  )
  assert_true(
    open_node_source_capture(holding, ciphertext, Bytes::make(32, b'\x12'))
    is None,
  )
  assert_true(
    open_node_source_capture(
      { ..holding, bytes: holding.bytes + 1, },
      ciphertext,
      key,
    )
    is None,
  )
  assert_true(
    open_node_source_capture(
      { ..holding, object_cid: "sha256:" + "0".repeat(64), },
      ciphertext,
      key,
    )
    is None,
  )
}

///|
extern "js" fn with_source_capture_file_fixture(
  cid_hex : String,
  ciphertext : Bytes,
  read : (String) -> Unit,
) -> Unit =
  #| (cid, bytes, read) => {
  #|   const fs = process.getBuiltinModule('node:fs');
  #|   const {join} = process.getBuiltinModule('node:path');
  #|   const builds = join(process.cwd(), '_build');
  #|   fs.mkdirSync(builds, {recursive: true});
  #|   const scratch = fs.mkdtempSync(join(builds, 'source-capture-file-'));
  #|   try {
  #|     const store = join(scratch, 'private-store');
  #|     fs.mkdirSync(join(store, 'objects'), {recursive: true});
  #|     const object = join(store, 'objects', cid);
  #|     fs.writeFileSync(object, bytes);
  #|     read(store);
  #|     fs.renameSync(object, join(scratch, 'outside'));
  #|     fs.symlinkSync(join(scratch, 'outside'), object);
  #|     read(store);
  #|   } finally {
  #|     fs.rmSync(scratch, {recursive: true, force: true});
  #|   }
  #| }

///|
test "Source capture reads its original object name and refuses a symbolic link" {
  let run_id = "d504cd47-c25c-40a4-9c1a-c51dfdad4808"
  let key = Bytes::make(32, b'\x11')
  let (holding, ciphertext) = seal_node_source_capture(
    run_id,
    key,
    "{\"rows\":[1]}",
    _ => true,
  ).unwrap()
  let reads : Array[Result[Bytes, @node_journal.HostError]] = []
  with_source_capture_file_fixture(
    holding.object_cid[7:].to_owned(),
    ciphertext,
    store => {
      reads.push(read_node_source_capture_file(store, holding, key, _ => true))
    },
  )
  assert_eq(reads.length(), 2)
  assert_eq(reads[0].unwrap(), b"{\"rows\":[1]}")
  assert_true(reads[1] is Err(_))
}

///|
test "Source capture retirement returns the selected usage at most once" {
  let run_id = "d504cd47-c25c-40a4-9c1a-c51dfdad4808"
  let semantic = "sha256:" + "a".repeat(64)
  let holding = @publication.source_capture_holding_cid(run_id, semantic).unwrap()
  let retained : FixedArray[SourceCaptureLogicalHolding] = [
    { source_holding_cid: holding, source_semantic_cid: semantic, },
  ]
  let original : SourceCaptureRetirementOriginal = {
    publication: None,
    run: { key: "run", revision: 0L, body: b"terminal Run", },
    submission: {
      key: "submission",
      revision: 0L,
      body: b"original submission",
    },
  }
  let target : @publication_host.ClientJournalPhysicalKey = {
    namespace_name: @publication_host.CLIENT_SOURCE_CAPTURE_RESERVATION_NAMESPACE,
    key: run_id,
  }
  let reservation : SourceCaptureReservation = {
    objects: 1,
    bytes: 100,
    state: SourceCaptureRetiring,
    holdings_digest: source_capture_holdings_digest(run_id, [
      (holding, semantic),
    ]).unwrap(),
  }
  for fault in ["", "rollback", "unknown"] {
    let root = model_state_test_directory()
    defer remove_model_state_test_directory(root)
    let db = open_original_model_state_test_database(
      root,
      original.run.key,
      original.run.body,
    )
    defer close_original_model_state_test_database(db)
    let points = bind_original_model_state_test_points(db)
    let writer = original_model_state_test_journal(db, points, "")
    add_original_model_state_test_row(
      db,
      "client_submitted_intents",
      original.submission.key,
      original.submission.body,
    )
    add_original_model_state_test_row(
      db,
      target.namespace_name,
      target.key,
      reservation.encode(),
    )
    let debit = writer.drive_write(
      (rows, _) => {
        guard reserve_node_model_file_capacity(
            rows,
            @publication_host.CLIENT_MODEL_RESOURCE_CUT_NAMESPACE,
            original_model_state_capacity,
            (300L, 3L),
            100L,
            () => true,
          )
          is Ok(_) else {
          @node_journal.abort_write(node_model_evidence_file_failure())
          return
        }
      },
      () => (),
      cause => @node_journal.JournalFailed(cause),
    )
    assert_true(debit is Committed(_))
    let untouched : FixedArray[Int32] = [41, 3, 1, 300]
    let remainder : FixedArray[Int32] = [0, 2, 1, 200]
    let selected : ClientNodeSourceCaptureRetirement = {
      journal: original_model_state_test_journal(db, points, fault),
      original,
      target,
      point: { revision: 0L, body: reservation.encode(), },
      reservation,
      ledger: retained,
      current: () => true,
    }
    assert_true(
      client_finish_node_source_capture_retirement(selected, []) is Err(_),
    )
    assert_true(
      client_finish_node_source_capture_retirement(
        { ..selected, current: () => false, },
        retained,
      )
      is Err(_),
    )
    advance_original_model_state_test_revision(
      db,
      "client_submitted_intents",
      original.submission.key,
    )
    assert_true(
      client_finish_node_source_capture_retirement(selected, retained) is Err(_),
    )
    replace_original_model_state_test_row(
      db,
      "client_submitted_intents",
      original.submission.key,
      original.submission.revision,
      original.submission.body,
    )
    assert_eq(original_model_state_test_footprint(db), untouched)
    let released = client_finish_node_source_capture_retirement(
      selected, retained,
    )
    if fault == "rollback" {
      assert_true(released is Err(_))
      assert_eq(original_model_state_test_footprint(db), untouched)
      assert_true(
        client_finish_node_source_capture_retirement(
          { ..selected, journal: writer, },
          retained,
        )
        is Ok(_),
      )
    } else if fault == "unknown" {
      assert_true(released is Err(_))
    } else {
      assert_true(released is Ok(_))
    }
    assert_eq(original_model_state_test_footprint(db), remainder)
    assert_true(
      client_finish_node_source_capture_retirement(
        { ..selected, journal: writer, },
        retained,
      )
      is Err(_),
    )
    assert_eq(original_model_state_test_footprint(db), remainder)
  }
}
