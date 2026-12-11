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
  #|    if (sql.includes('ORDER BY actql_records.record_key LIMIT ?')) {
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
test "Effect custody discovery advances past a shared marker without listing it as a holding" {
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
  assert_eq(first.holdings, FixedArray::from_array(expected[:15].to_owned()))
  assert_eq(first.next, Some(marker))
  let last = client_read_node_effect_source_retirement_page(journal, marker).unwrap()
  assert_eq(last.holdings, [expected[15]])
  assert_eq(last.next, None)
}

///|
extern "js" fn seed_effect_source_retirement_capacity(
  database : OriginalModelStateTestDatabase,
  material : String,
) -> Unit =
  #|(db, key) => {
  #|  db.prepare("INSERT INTO actql_capacity VALUES ('publication_payload', ?, 742, 1)").run(key);
  #|  db.exec("INSERT INTO usage VALUES ('publication_payload', 742, 1, 1); UPDATE totals SET reservations=1;");
  #|}

///|
fn seed_effect_source_reclamation(
  database : OriginalModelStateTestDatabase,
) -> NodeEffectSourceReclamation {
  fn cid(digit : String) {
    "sha256:" + digit.repeat(64)
  }
  let material = cid("3")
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
