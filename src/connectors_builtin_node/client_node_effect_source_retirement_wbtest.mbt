///|
extern "js" fn reset_and_count_effect_custody_key_reads(
  db : OriginalModelStateTestDatabase,
) -> () -> Int32 =
  #|db => {
  #|  db.exec('DELETE FROM actql_records');
  #|  let count = 0;
  #|  const prepare = db.prepare.bind(db);
  #|  db.prepare = sql => {
  #|    const statement = prepare(sql);
  #|    if (sql.includes('INDEXED BY actql_effect_source_holding_pending')) {
  #|      const all = statement.all.bind(statement);
  #|      statement.all = (...args) => { count++; return all(...args); };
  #|    }
  #|    return statement;
  #|  };
  #|  return () => count;
  #|}

///|
test "Effect custody discovery makes one indexed read with zero candidates regardless of Run history" {
  let root = model_state_test_directory()
  defer remove_model_state_test_directory(root)
  let database = open_original_model_state_test_database(
    root, "fixture", b"Run",
  )
  defer close_original_model_state_test_database(database)
  let reads = reset_and_count_effect_custody_key_reads(database)
  let journal = original_model_state_test_journal(
    database,
    bind_original_model_state_test_points(database),
    "",
  )
  let mut inserted = 0
  for runs in [0, 100, 1000] {
    while inserted < runs {
      add_original_model_state_test_row(
        database,
        "client_runs",
        inserted.to_string(),
        b"Run",
      )
      inserted += 1
    }
    let before = reads()
    let page = client_read_node_effect_source_retirement_page(journal, "").unwrap()
    assert_true(page.holdings.is_empty())
    assert_eq(page.next, None)
    assert_eq(reads() - before, 1)
  }
}

///|
test "Effect custody discovery excludes shared markers and keeps the last holding as cursor" {
  let root = model_state_test_directory()
  defer remove_model_state_test_directory(root)
  let database = open_original_model_state_test_database(
    root, "fixture", b"Run",
  )
  defer close_original_model_state_test_database(database)
  let journal = original_model_state_test_journal(
    database,
    bind_original_model_state_test_points(database),
    "",
  )
  let expected : Array[String] = []
  for digit in "0123456789abcdef" {
    let holding = "sha256:" + digit.to_string().repeat(64)
    expected.push(holding)
    add_original_model_state_test_row(
      database,
      NODE_EFFECT_CUSTODY_NAMESPACE,
      holding,
      b"holding",
    )
  }
  let marker = @publication.effect_source_custody_share_index_key(expected[14])
  add_original_model_state_test_row(
    database,
    NODE_EFFECT_CUSTODY_NAMESPACE,
    marker,
    @utf8.encode(expected[14]),
  )
  let first = client_read_node_effect_source_retirement_page(journal, "").unwrap()
  assert_eq(first.holdings, FixedArray::from_array(expected))
  assert_eq(first.next, Some(expected[15]))
  let last = client_read_node_effect_source_retirement_page(
    journal,
    expected[15],
  ).unwrap()
  assert_true(last.holdings.is_empty())
  assert_eq(last.next, None)
}

///|
extern "js" fn seed_effect_source_retirement_capacity(
  database : OriginalModelStateTestDatabase,
  material : String,
) -> Unit =
  #|(db, key) => {
  #|  db.prepare("INSERT INTO actql_capacity VALUES ('publication_payload', ?, 742, 1)").run(key);
  #|  db.exec(`INSERT INTO usage VALUES ('publication_payload', 742, 1, 1)
  #|    ON CONFLICT(namespace) DO UPDATE SET bytes=bytes+742, objects=objects+1, reservations=reservations+1;
  #|    UPDATE totals SET reservations=reservations+1;`);
  #|}

///|
fn seed_effect_source_reclamation(
  database : OriginalModelStateTestDatabase,
  material~ : String = "sha256:" + "3".repeat(64),
) -> NodeEffectSourceReclamation {
  fn cid(digit : String) {
    "sha256:" + digit.repeat(64)
  }
  let request = @payload.prepare_publication_payload_request(
    cid("1"),
    cid("2"),
    material,
    cid("4"),
    cid("5"),
    cid("6"),
    cid("7"),
    cid("8"),
    742L,
    1L,
  ).unwrap()
  let record = @payload.prepare_publication_payload_record(request)
  let payload = @utf8.encode(
    @payload.publication_payload_record_durable_json(record).unwrap(),
  )
  add_original_model_state_test_row(
    database,
    NODE_EFFECT_CUSTODY_NAMESPACE,
    material,
    b"original custody",
  )
  add_original_model_state_test_row(
    database,
    @payload.PUBLICATION_PAYLOAD_NAMESPACE,
    material,
    payload,
  )
  add_original_model_state_test_row(
    database,
    @payload.publication_payload_allocation_namespace(),
    material,
    b"original allocation",
  )
  seed_effect_source_retirement_capacity(database, material)
  {
    custody: { key: material, revision: 0L, body: b"original custody", },
    completed_custody: b"completed custody",
    payload: { key: material, revision: 0L, body: payload, },
    allocation: Some({
      key: material,
      revision: 0L,
      body: b"original allocation",
    }),
    record,
    peers: [],
  }
}

///|
extern "js" fn create_effect_retirement_test_file(
  root : String,
  name : String,
) -> NodeEffectRetirementFileObservation =
  #|(root, name) => {
  #|  const fs = process.getBuiltinModule('node:fs');
  #|  const file = process.getBuiltinModule('node:path').join(root, name);
  #|  fs.writeFileSync(file, Buffer.alloc(742), {flag: 'wx'});
  #|  const {dev: device, ino: inode, size} = fs.statSync(file, {bigint: true});
  #|  return {status: 0, device, inode, size};
  #|}

///|
extern "js" fn effect_retirement_test_root(
  root : String,
) -> NodeEffectRetirementDirectory = "root => root"

///|
extern "js" fn effect_retirement_test_file_present(
  root : String,
  name : String,
) -> Bool =
  #|(root, name) => process.getBuiltinModule('node:fs').existsSync(process.getBuiltinModule('node:path').join(root, name))

///|
extern "js" fn effect_retirement_test_files(
  fail_unlink : Bool,
) -> NodeEffectRetirementFiles =
  #|failUnlink => {
  #|  const fs = process.getBuiltinModule('node:fs');
  #|  const path = process.getBuiltinModule('node:path');
  #|  return {
  #|    inspectFileGeneration(root, name) {
  #|      try {
  #|        const {dev: device, ino: inode, size} = fs.lstatSync(path.join(root, name), {bigint: true});
  #|        return {status: 0, device, inode, size};
  #|      } catch (err) { if (err.code === 'ENOENT') return {status: 1}; throw err; }
  #|    },
  #|    reclaimFileGeneration(root, name) {
  #|      if (failUnlink) return {status: 2};
  #|      fs.unlinkSync(path.join(root, name));
  #|      return {status: 0};
  #|    },
  #|    syncFileRoot(root) {
  #|      const fd = fs.openSync(root, 'r');
  #|      try { fs.fsyncSync(fd); } finally { fs.closeSync(fd); }
  #|      return {status: 0};
  #|    },
  #|  };
  #|}

///|
extern "js" fn set_effect_retirement_test_payload(
  database : OriginalModelStateTestDatabase,
  key : String,
  revision : Int32,
  body : Bytes,
) -> Unit =
  #|(db, key, revision, body) => {
  #|  db.prepare("UPDATE actql_records SET revision=?, body=? WHERE namespace='publication_payload' AND record_key=?").run(revision, body, key);
  #|  db.prepare("DELETE FROM actql_records WHERE namespace='publication_payload_allocation' AND record_key=?").run(key);
  #|}

///|
fn seed_effect_retirement_file(
  database : OriginalModelStateTestDatabase,
  root : String,
) -> (NodeEffectSourceReclamation, String) {
  let selected = seed_effect_source_reclamation(database)
  let request = @payload.publication_payload_record_request(selected.record)
  let name = @payload.publication_payload_object_name(request)
  let generation = observed_effect_retirement_generation(
    create_effect_retirement_test_file(root, name),
  ).unwrap()
  let reserved = @payload.prepare_observed_publication_payload_reserved(
      selected.record,
      @payload.publication_payload_request_store_authority(request),
      @payload.PUBLICATION_PAYLOAD_NAMESPACE,
      selected.payload.key,
      742L,
      1L,
    )
    .bind(value => @payload.commit_publication_payload_transition(value, true))
    .unwrap()
  let writing = @payload.prepare_publication_payload_writing(reserved)
    .bind(value => @payload.commit_publication_payload_transition(value, true))
    .unwrap()
  let owned = @payload.prepare_publication_payload_owned(writing, {
      device: generation.device,
      inode: generation.inode,
    })
    .bind(value => @payload.commit_publication_payload_transition(value, true))
    .unwrap()
  let sealed_record = @payload.prepare_publication_payload_sealed(
      owned,
      generation,
      "sha256:" + "e".repeat(64),
    )
    .bind(value => @payload.commit_publication_payload_transition(value, true))
    .unwrap()
  let revision = @payload.publication_payload_record_revision(sealed_record)
  let body = @utf8.encode(
    @payload.publication_payload_record_durable_json(sealed_record).unwrap(),
  )
  set_effect_retirement_test_payload(
    database,
    selected.payload.key,
    revision,
    body,
  )
  (
    {
      ..selected,
      payload: { ..selected.payload, revision: revision.to_int64(), body, },
      allocation: None,
      record: sealed_record,
    },
    name,
  )
}

///|
fn read_effect_retirement_test_payload(
  journal : @node_journal.Journal,
  selected : NodeEffectSourceReclamation,
) -> NodeEffectSourceReclamation {
  let payload = journal
    .read((rows, _) => {
      client_bind_node_publication_read(rows.record_reader(), _ => true, None).point(
        @payload.PUBLICATION_PAYLOAD_NAMESPACE,
        selected.payload.key,
        65536L,
      )
    })
    .unwrap()
    .unwrap()
    .unwrap()
  let durable = @payload.admit_observed_publication_payload_record(
    payload.key,
    payload.revision,
    payload.body,
  ).unwrap()
  {
    ..selected,
    payload,
    record: @payload.restore_durable_publication_payload_record(durable).unwrap(),
  }
}

///|
test "Effect retirement recovers the same real file after unlink failure or interruption before finish" {
  for failed_unlink in [true, false] {
    let root = model_state_test_directory()
    defer remove_model_state_test_directory(root)
    let database = open_original_model_state_test_database(
      root, "fixture", b"Run",
    )
    defer close_original_model_state_test_database(database)
    let (selected, name) = seed_effect_retirement_file(database, root)
    let points = bind_original_model_state_test_points(database)
    let journal = original_model_state_test_journal(database, points, "")
    let directory = effect_retirement_test_root(root)
    let first = reclaim_node_effect_source_last_holding(
      journal,
      selected,
      _ => true,
      () => (),
      reclaiming => {
        remove_effect_retirement_files(
          effect_retirement_test_files(failed_unlink),
          directory,
          reclaiming.record,
          None,
        )
        if !failed_unlink {
          effect_retirement_files_pending()
        }
      },
    )
    assert_true(first is Err(_))
    assert_eq(effect_retirement_test_file_present(root, name), failed_unlink)
    assert_eq(original_model_state_test_footprint(database)[1:].to_owned(), [
      1, 1, 742,
    ])
    let reopened = original_model_state_test_journal(database, points, "")
    let retained = read_effect_retirement_test_payload(reopened, selected)
    assert_true(
      @payload.publication_payload_record_state(retained.record) is Reclaiming,
    )
    reclaim_node_effect_source_last_holding(
      reopened,
      retained,
      _ => true,
      () => (),
      reclaiming => {
        remove_effect_retirement_files(
          effect_retirement_test_files(false),
          directory,
          reclaiming.record,
          None,
        )
      },
    ).unwrap()
    assert_false(effect_retirement_test_file_present(root, name))
    assert_eq(original_model_state_test_footprint(database)[1:].to_owned(), [
      0, 0, 0,
    ])
  }
}

///|
test "lost Effect retirement finish COMMIT does not return capacity twice" {
  let root = model_state_test_directory()
  defer remove_model_state_test_directory(root)
  let database = open_original_model_state_test_database(
    root, "fixture", b"Run",
  )
  defer close_original_model_state_test_database(database)
  let (selected, name) = seed_effect_retirement_file(database, root)
  let points = bind_original_model_state_test_points(database)
  let journal = original_model_state_test_journal(database, points, "")
  let started = begin_node_effect_source_reclamation(
    journal,
    selected,
    _ => true,
    () => (),
  ).unwrap()
  let uncertain = original_model_state_test_journal(database, points, "unknown")
  assert_true(
    reclaim_node_effect_source_last_holding(
      uncertain,
      started,
      _ => true,
      () => (),
      reclaiming => {
        remove_effect_retirement_files(
          effect_retirement_test_files(false),
          effect_retirement_test_root(root),
          reclaiming.record,
          None,
        )
      },
    )
    is Err(_),
  )
  assert_false(effect_retirement_test_file_present(root, name))
  assert_eq(original_model_state_test_footprint(database)[1:].to_owned(), [
    0, 0, 0,
  ])
  let reopened = original_model_state_test_journal(database, points, "")
  let retained = read_effect_retirement_test_payload(reopened, started)
  assert_true(
    @payload.publication_payload_record_state(retained.record) is Reclaimed,
  )
  assert_true(
    finish_node_effect_source_reclamation(reopened, started, _ => true, () => ())
    is Err(_),
  )
  assert_eq(original_model_state_test_footprint(database)[1:].to_owned(), [
    0, 0, 0,
  ])
}

///|
extern "js" fn preserve_effect_retirement_test_file(
  root : String,
  name : String,
) -> Unit =
  #|(root, name) => {
  #|  const fs = process.getBuiltinModule('node:fs');
  #|  const path = process.getBuiltinModule('node:path');
  #|  fs.renameSync(path.join(root, name), path.join(root, 'original-generation'));
  #|}

///|
test "Effect retirement preserves a foreign staging name and refuses a replaced sealed generation" {
  for committed in [false, true] {
    let root = model_state_test_directory()
    defer remove_model_state_test_directory(root)
    let database = open_original_model_state_test_database(
      root, "fixture", b"Run",
    )
    defer close_original_model_state_test_database(database)
    let (selected, name) = seed_effect_retirement_file(database, root)
    let request = @payload.publication_payload_record_request(selected.record)
    let foreign = if committed {
      preserve_effect_retirement_test_file(root, name)
      name
    } else {
      @payload.publication_payload_staging_name(request)
    }
    ignore(create_effect_retirement_test_file(root, foreign))
    let journal = original_model_state_test_journal(
      database,
      bind_original_model_state_test_points(database),
      "",
    )
    let result = reclaim_node_effect_source_last_holding(
      journal,
      selected,
      _ => true,
      () => (),
      reclaiming => {
        remove_effect_retirement_files(
          effect_retirement_test_files(false),
          effect_retirement_test_root(root),
          reclaiming.record,
          None,
        )
      },
    )
    assert_true(effect_retirement_test_file_present(root, foreign))
    if committed {
      assert_true(result is Err(_))
      assert_true(
        effect_retirement_test_file_present(root, "original-generation"),
      )
      assert_eq(original_model_state_test_footprint(database)[1:].to_owned(), [
        1, 1, 742,
      ])
    } else {
      assert_true(result is Ok(_))
      assert_false(effect_retirement_test_file_present(root, name))
      assert_eq(original_model_state_test_footprint(database)[1:].to_owned(), [
        0, 0, 0,
      ])
    }
  }
}

///|
test "one pending Effect holding leaves fifteen other holdings reclaimable during close" {
  let root = model_state_test_directory()
  defer remove_model_state_test_directory(root)
  let database = open_original_model_state_test_database(
    root, "fixture", b"Run",
  )
  defer close_original_model_state_test_database(database)
  let journal = original_model_state_test_journal(
    database,
    bind_original_model_state_test_points(database),
    "",
  )
  let records : Map[String, NodeEffectSourceReclamation] = Map([])
  for digit in "0123456789abcdef" {
    let material = "sha256:" + digit.to_string().repeat(64)
    records[material] = seed_effect_source_reclamation(database, material~)
  }
  let pending = "sha256:" + "3".repeat(64)
  let page = client_read_node_effect_source_retirement_page(journal, "").unwrap()
  assert_eq(page.holdings.length(), 16)
  let mut diagnostics = 0
  let mut reclaimed = 0
  client_run_node_effect_source_retirement_page(
    page.holdings,
    holding => {
      match
        reclaim_node_effect_source_last_holding(
          journal,
          records[holding],
          _ => true,
          () => (),
          _ => if holding == pending { effect_retirement_files_pending() },
        ) {
        Ok(_) => reclaimed += 1
        Err(cause) => @node_journal.abort_write(cause)
      }
    },
    _ => diagnostics += 1,
  )
  assert_eq(reclaimed, 15)
  assert_eq(diagnostics, 1)
  assert_eq(original_model_state_test_footprint(database)[1:].to_owned(), [
    1, 1, 742,
  ])
}

///|
extern "js" fn effect_retirement_usage_rows(
  database : OriginalModelStateTestDatabase,
) -> Int32 =
  #|db => db.prepare("SELECT count(*) AS n FROM usage WHERE namespace = 'publication_payload'").get().n

///|
test "Generated Content retirement and startup recovery both remove the last real SQLite usage row" {
  for recover in [false, true] {
    let root = model_state_test_directory()
    defer remove_model_state_test_directory(root)
    let database = open_original_model_state_test_database(
      root, "fixture", b"Run",
    )
    defer close_original_model_state_test_database(database)
    let journal = original_model_state_test_journal(
      database,
      bind_original_model_state_test_points(database),
      "",
    )
    let holding = "sha256:" + "3".repeat(64)
    let store = client_bind_node_generated_content_store(
      journal,
      root,
      holding,
      () => { bytes: 4096L, objects: 2L, },
      2L,
      () => (),
    )
    let schema = @schema.from_fields(
      [
        (
          @schema.Unqualified("id"),
          @parameter_contract.primitive(NumberType, nullable=false),
        ),
      ],
      max_fields=1,
      max_name_bytes=64,
    ).unwrap()
    let profile = @publication.prepare_content_serialization_profile(
      ContentJsonl,
      schema,
      ["id"],
      "{\"name\":\"fixture.jsonl\"}",
      {
        max_fields: 1,
        max_name_bytes: 64,
        max_work: 1000,
        max_options_bytes: 4096,
        max_options_nodes: 100,
        max_options_depth: 8,
      },
    ).unwrap()
    let encoder = @publication.start_content_byte_encoder(
      profile,
      max_rows=10,
      max_bytes=4096,
      max_value_nodes=100,
      max_value_depth=8,
      max_frames=20,
    ).unwrap()
    let original : ClientNodeGeneratedContentHolding = {
      store,
      holding,
      encoder,
      plan: @publication_host.prepare_client_captured_content_storage(
        holding, "", node_content_record_limit,
      ).unwrap(),
      max_bytes: 4096L,
      written: 0L,
      reserved: None,
      fd: None,
      file: None,
      staged: false,
      linked: false,
      final_record: None,
    }
    if original.reserve(742L) is Err(cause) {
      @node_journal.abort_write(cause)
    }
    assert_eq(effect_retirement_usage_rows(database), 1)
    let result = if recover {
      client_recover_node_generated_content(journal, root)
    } else {
      original.client_retire_node_generated_content()
    }
    if result is Err(cause) {
      @node_journal.abort_write(cause)
    }
    assert_eq(effect_retirement_usage_rows(database), 0)
    assert_eq(original_model_state_test_footprint(database)[1:].to_owned(), [
      0, 0, 0,
    ])
  }
}

///|
test "uncertain Effect reclamation COMMIT performs no physical removal or capacity return" {
  let root = model_state_test_directory()
  defer remove_model_state_test_directory(root)
  let database = open_original_model_state_test_database(
    root, "fixture", b"Run",
  )
  defer close_original_model_state_test_database(database)
  let selected = seed_effect_source_reclamation(database)
  let points = bind_original_model_state_test_points(database)
  let journal = original_model_state_test_journal(database, points, "unknown")
  let mut removed = 0
  let result = reclaim_node_effect_source_last_holding(
    journal,
    selected,
    _ => true,
    () => (),
    _ => removed += 1,
  )
  assert_true(result is Err(_))
  assert_eq(removed, 0)
  assert_eq(original_model_state_test_footprint(database)[1:].to_owned(), [
    1, 1, 742,
  ])
  let acknowledged = original_model_state_test_journal(database, points, "")
  let reclaiming = @payload.prepare_publication_payload_reclaiming(
    selected.record,
  ).unwrap()
  let restored = {
    ..selected,
    record: @payload.commit_publication_payload_transition(reclaiming, true).unwrap(),
    payload: {
      ..selected.payload,
      revision: 1L,
      body: @utf8.encode(
        @payload.publication_payload_transition_durable_json(reclaiming).unwrap(),
      ),
    },
  }
  reclaim_node_effect_source_last_holding(
    acknowledged,
    restored,
    _ => true,
    () => (),
    _ => removed += 1,
  ).unwrap()
  assert_eq(removed, 1)
  assert_eq(original_model_state_test_footprint(database)[1:].to_owned(), [
    0, 0, 0,
  ])
  assert_true(
    finish_node_effect_source_reclamation(acknowledged, restored, _ => true, () => {
      ()
    })
    is Err(_),
  )
  assert_eq(original_model_state_test_footprint(database)[1:].to_owned(), [
    0, 0, 0,
  ])
}

///|
test "retiring an earlier Effect holding leaves the shared payload and reservation for the last holding" {
  let root = model_state_test_directory()
  defer remove_model_state_test_directory(root)
  let database = open_original_model_state_test_database(
    root, "fixture", b"Run",
  )
  defer close_original_model_state_test_database(database)
  let selected = seed_effect_source_reclamation(database)
  let shared_key = "sha256:" + "9".repeat(64)
  let shared : @publication_host.ClientJournalPhysicalRow = {
    key: shared_key,
    revision: 0L,
    body: b"shared custody",
  }
  add_original_model_state_test_row(
    database,
    NODE_EFFECT_CUSTODY_NAMESPACE,
    shared_key,
    shared.body,
  )
  let journal = original_model_state_test_journal(
    database,
    bind_original_model_state_test_points(database),
    "",
  )
  complete_node_effect_source_earlier_holding(
    journal,
    {
      ..selected,
      peers: [{ namespace_name: NODE_EFFECT_CUSTODY_NAMESPACE, row: shared, }],
    },
    _ => true,
    () => (),
  ).unwrap()
  assert_eq(original_model_state_test_footprint(database)[1:].to_owned(), [
    1, 1, 742,
  ])
  let retired : @publication_host.ClientJournalPhysicalRow = {
    ..selected.custody,
    revision: 1L,
    body: selected.completed_custody,
  }
  let mut erased = 0
  reclaim_node_effect_source_last_holding(
    journal,
    {
      ..selected,
      custody: shared,
      peers: [{ namespace_name: NODE_EFFECT_CUSTODY_NAMESPACE, row: retired, }],
    },
    _ => true,
    () => (),
    _ => erased += 1,
  ).unwrap()
  assert_eq(erased, 1)
  assert_eq(original_model_state_test_footprint(database)[1:].to_owned(), [
    0, 0, 0,
  ])
}
