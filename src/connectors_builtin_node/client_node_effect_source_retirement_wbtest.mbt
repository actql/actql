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
test "Effect retirement reports a corrupt final key and continues with the next page" {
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
  for digit in "0123456789abcde" {
    add_original_model_state_test_row(
      database,
      NODE_EFFECT_CUSTODY_NAMESPACE,
      "sha256:" + "0".repeat(63) + digit.to_string(),
      b"holding",
    )
  }
  let corrupt = "sha256:az" + "a".repeat(62)
  let tail = "sha256:" + "b".repeat(64)
  for key in [corrupt, tail] {
    add_original_model_state_test_row(
      database,
      NODE_EFFECT_CUSTODY_NAMESPACE,
      key,
      b"holding",
    )
  }
  let first = client_read_node_effect_source_retirement_page(journal, "").unwrap()
  assert_eq(first.next, Some(corrupt))
  let mut attempts = 0
  let mut problems = 0
  client_run_node_effect_source_retirement_page(
    first.holdings,
    _ => attempts += 1,
    _ => problems += 1,
  )
  assert_eq(attempts, 15)
  assert_eq(problems, 1)
  let second = client_read_node_effect_source_retirement_page(journal, corrupt).unwrap()
  assert_eq(second.holdings, [tail])
  assert_eq(second.next, None)
}

///|
extern "js" fn unused_retirement_test_policy() -> @publication_host.ClientLocalNodeValuesInstalledPolicy = "() => Object.freeze({})"

///|
test "the Effect holding entry skips published and fenced originals before loading Run or shared evidence" {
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
  let (_, _, _, definition, _) = source_free_effect_originals_fixture()
  let saved = seed_effect_source_reclamation(database)
  let request = @payload.publication_payload_record_request(saved.record)
  let authority = @payload.publication_payload_request_store_authority(request)
  let scope_cid = "sha256:" + "a".repeat(64)
  let max_record_bytes = 65536
  let custody = Json::object({
    "cleanup_complete": Json::boolean(false),
    "holding_cid": Json::string(saved.custody.unwrap().0.key),
    "payload_request": Json::string(
      @payload.publication_payload_request_json(request).unwrap(),
    ),
    "physical_bytes": Json::string("742"),
    "physical_digest": Json::string("sha256:" + "e".repeat(64)),
    "run_definition": Json::string(
      @publication.publication_contract_json(definition),
    ),
    "source_artifact": Json::string(""),
    "store_authority_cid": Json::string(authority),
    "version": Json::string("actql-native-effect-source-custody/0.1"),
  })
  let wire = @identity.stringify_value(
    @identity.from_json(custody, 128, 4, max_record_bytes),
    max_record_bytes,
    128,
    4,
  )
  set_effect_retirement_test_custody(
    database,
    saved.custody.unwrap().0.key,
    @utf8.encode(wire),
    0,
  )
  let publication = @publication.publication_index_scope_storage_key(
    "source-free-policy-scope",
    scope_cid,
    @publication.publication_contract_identity(definition),
    262144,
    65536,
    64,
  ).unwrap()
  let scope : ClientNodeEffectSourceRetirementScope = {
    namespace_id: "source-free-policy-scope",
    authority_scope_cid: scope_cid,
    store_authority_cid: authority,
    installed: unused_retirement_test_policy(),
    max_record_bytes,
  }
  let access : ClientNodeEffectJournalAccess = {
    with_dispatch_original: None,
    current: () => true,
    fund_body: _ => true,
    fund_construction: None,
    fund_run: (_, _, _, _, _, _) => {
      abort("Published input attempted to restore a Run")
    },
    fund_submission: None,
    fund_nested: (_, _, _) => {
      abort("Published input attempted to read nested Run material")
    },
  }
  let originals : ClientNodeEffectSourceRetirementOriginals = {
    features: [],
    fund_submission: (_, _, _, _, _, _) => {
      abort("Published input attempted to restore a Submission")
    },
    with_captured_sources: (_, _, _) => {
      abort("Published input attempted to restore shared evidence")
    },
    fund_capture: _ => {
      abort("Published input attempted to open encrypted evidence")
    },
    live: _ => false,
    stopped: _ => {
      abort("Published input attempted to inspect the execution owner")
    },
    drained_owner: None,
  }
  for
    namespace_name in [
      @publication.PUBLICATION_STORE_INDEX_NAMESPACE,
      "metadata_deletion_fences",
    ] {
    add_original_model_state_test_row(
      database, namespace_name, publication, b"physical retained marker",
    )
    assert_true(
      client_retire_node_effect_source_holding(
        journal,
        saved.custody.unwrap().0.key,
        scope,
        access,
        originals,
        effect_retirement_test_files(),
        effect_retirement_test_root(root, false),
      )
      is Ok(_),
    )
    clear_effect_retirement_test_marker(database, namespace_name, publication)
    assert_eq(original_model_state_test_footprint(database)[1:].to_owned(), [
      1, 1, 742,
    ])
  }
  // At expiry the public pointer can be gone while its deletion fence remains.
  // The publication mark still excludes custody from both recovery scans.
  set_effect_retirement_test_custody(
    database,
    saved.custody.unwrap().0.key,
    @utf8.encode(wire),
    2,
  )
  add_original_model_state_test_row(
    database, "metadata_deletion_fences", publication, b"physical retained marker",
  )
  let page = client_read_node_effect_source_retirement_page(journal, "").unwrap()
  assert_true(page.holdings.is_empty())
  assert_true(
    client_retire_node_effect_source_holding(
      journal,
      saved.custody.unwrap().0.key,
      scope,
      access,
      originals,
      effect_retirement_test_files(),
      effect_retirement_test_root(root, false),
    )
    is Ok(_),
  )
  assert_true(
    journal
    .read_snapshot(rows => {
      rows
      .record_reader()
      .matches(
        NODE_EFFECT_CUSTODY_NAMESPACE,
        saved.custody.unwrap().0.key,
        Some({ revision: 2L, body: @utf8.encode(wire), }),
      ) &&
      rows
      .record_reader()
      .matches(
        @publication.PUBLICATION_STORE_INDEX_NAMESPACE,
        publication,
        None,
      )
    })
    .unwrap(),
  )
  assert_eq(original_model_state_test_footprint(database)[1:].to_owned(), [
    1, 1, 742,
  ])
}

///|
extern "js" fn set_effect_retirement_test_custody(
  database : OriginalModelStateTestDatabase,
  key : String,
  body : Bytes,
  revision : Int32,
) -> Unit =
  #|(db, key, body, revision) => db.prepare("UPDATE actql_records SET body=?, revision=? WHERE namespace='effect_source_custody' AND record_key=?").run(body, revision, key)

///|
extern "js" fn clear_effect_retirement_test_marker(
  database : OriginalModelStateTestDatabase,
  namespace_name : String,
  key : String,
) -> Unit =
  #|(db, namespace, key) => db.prepare('DELETE FROM actql_records WHERE namespace=? AND record_key=?').run(namespace, key)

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
    custody: Some(
      (
        { key: material, revision: 0L, body: b"original custody", },
        b"completed custody",
      ),
    ),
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
) -> Unit =
  #|(root, name) => {
  #|  const fs = process.getBuiltinModule('node:fs');
  #|  const file = process.getBuiltinModule('node:path').join(root, name);
  #|  fs.writeFileSync(file, Buffer.alloc(742), {flag: 'wx'});
  #|}

///|
extern "js" fn effect_retirement_test_root(
  root : String,
  fail_unlink : Bool,
) -> NodeEffectRetirementDirectory =
  #|(root, failUnlink) => {
  #|  const fs = process.getBuiltinModule('node:fs');
  #|  const path = process.getBuiltinModule('node:path');
  #|  const errno = process.getBuiltinModule('node:os').constants.errno;
  #|  return {
  #|    stat(name) {
  #|      try {
  #|        const {dev: device, ino: inode, size, mode} = fs.lstatSync(path.join(root, name), {bigint: true});
  #|        return {mode: Number(mode & 0xf000n), device, inode, size};
  #|      } catch (error) { return errno[error.code]; }
  #|    },
  #|    unlink(name) {
  #|      if (failUnlink) return errno.EIO;
  #|      fs.unlinkSync(path.join(root, name));
  #|      return 0;
  #|    },
  #|    sync() {
  #|      const fd = fs.openSync(root, 'r');
  #|      try { fs.fsyncSync(fd); } finally { fs.closeSync(fd); }
  #|      return 0;
  #|    },
  #|  };
  #|}

///|
extern "js" fn effect_retirement_test_file_present(
  root : String,
  name : String,
) -> Bool =
  #|(root, name) => process.getBuiltinModule('node:fs').existsSync(process.getBuiltinModule('node:path').join(root, name))

///|
extern "js" fn effect_retirement_test_files() -> NodeEffectRetirementFiles = "() => Object.freeze({})"

///|
extern "js" fn create_effect_retirement_test_directory(
  root : String,
  name : String,
) -> Unit =
  #|(root, name) => process.getBuiltinModule('node:fs').mkdirSync(process.getBuiltinModule('node:path').join(root, name))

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
  create_effect_retirement_test_file(root, name)
  let generation = observed_effect_retirement_generation(
    effect_retirement_test_root(root, false),
    name,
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
    let first = reclaim_node_effect_source_last_holding(
      journal,
      selected,
      _ => true,
      () => (),
      reclaiming => {
        remove_effect_retirement_files(
          effect_retirement_test_files(),
          effect_retirement_test_root(root, failed_unlink),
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
          effect_retirement_test_files(),
          effect_retirement_test_root(root, false),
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
test "Node Published Result retirement retains an active delivery and recovers the exact sealed generation" {
  let root = model_state_test_directory()
  defer remove_model_state_test_directory(root)
  let database = open_original_model_state_test_database(
    root, "fixture", b"Run",
  )
  defer close_original_model_state_test_database(database)
  let (original, name) = seed_effect_retirement_file(database, root)
  create_effect_retirement_test_file(root, "other-result")
  let points = bind_original_model_state_test_points(database)
  let journal = original_model_state_test_journal(database, points, "")
  let head_namespace = @publication.PUBLICATION_STORE_INDEX_NAMESPACE
  let result_namespace = @publication.COMMITTED_RESULT_RECORD_NAMESPACE
  add_original_model_state_test_row(database, head_namespace, "head", b"head")
  add_original_model_state_test_row(
    database, result_namespace, "result", b"result",
  )
  let head : @publication_host.ClientJournalPhysicalExactRow = {
    namespace_name: head_namespace,
    row: { key: "head", revision: 0L, body: b"head", },
  }
  let result : @publication_host.ClientJournalPhysicalExactRow = {
    namespace_name: result_namespace,
    row: { key: "result", revision: 0L, body: b"result", },
  }
  let request = @payload.publication_payload_record_request(original.record)
  let attempt = @payload.publication_payload_request_attempt(request)
  fn cid(character : String) {
    "sha256:" + character.repeat(64)
  }
  let material : @publication.CommittedResultRead = {
    result_name: "selected",
    result_artifact_cid: cid("a"),
    result_definition_cid: @payload.publication_payload_request_result_definition(
      request,
    ),
    logical_result_cid: @payload.publication_payload_request_logical_relation(
      request,
    ),
    result_schema_cid: @payload.publication_payload_request_schema(request),
    ordering_evidence_cid: @payload.publication_payload_request_ordering_evidence(
      request,
    ),
    effective_data_policy_cid: cid("b"),
    effective_retention_policy_cid: cid("c"),
    durable_result_binding_cid: cid("d"),
    material_generation_cid: original.payload.key,
    store_authority_cid: @payload.publication_payload_request_store_authority(
      request,
    ),
    codec_contract_cid: @payload.publication_payload_request_codec(request),
    result_fields: ["value"],
    row_count: 1L,
    byte_count: 742L,
    physical_sha256: "e".repeat(64),
  }
  fn reclaim(journal, head, attempt, idle, fail_unlink) {
    reclaim_selected_node_result_payload(
      journal,
      head,
      result,
      attempt,
      material,
      _ => true,
      _ => idle,
      () => (),
      effect_retirement_test_files(),
      effect_retirement_test_root(root, fail_unlink),
    )
  }
  assert_eq(reclaim(journal, head, attempt, false, false).unwrap(), false)
  assert_true(reclaim(journal, head, attempt, true, false) is Err(_))
  clear_effect_retirement_test_marker(
    database,
    NODE_EFFECT_CUSTODY_NAMESPACE,
    original.payload.key,
  )
  let allocation_namespace = @payload.publication_payload_allocation_namespace()
  let allocation_body = @payload.encode_publication_payload_allocation(
    @payload.prepare_publication_payload_allocation_name(request, 1L),
    Some({ device: 1UL, inode: 2UL, }),
  )
  add_original_model_state_test_row(
    database,
    allocation_namespace,
    original.payload.key,
    allocation_body,
  )
  replace_original_model_state_test_row(
    database,
    allocation_namespace,
    original.payload.key,
    1L,
    allocation_body,
  )
  for
    key in [
      original.payload.key,
      @publication.effect_source_custody_share_index_key(original.payload.key),
    ] {
    add_original_model_state_test_row(
      database,
      NODE_EFFECT_CUSTODY_NAMESPACE,
      key,
      b"held",
    )
    assert_true(reclaim(journal, head, attempt, true, false) is Err(_))
    assert_true(effect_retirement_test_file_present(root, name))
    clear_effect_retirement_test_marker(
      database,
      NODE_EFFECT_CUSTODY_NAMESPACE,
      key,
    )
  }
  assert_true(reclaim(journal, head, cid("f"), true, false) is Err(_))
  assert_true(
    reclaim(
      journal,
      { ..head, row: { ..head.row, revision: 1L, }, },
      attempt,
      true,
      false,
    )
    is Err(_),
  )
  assert_true(effect_retirement_test_file_present(root, name))
  let retained = read_effect_retirement_test_payload(journal, original)
  assert_true(
    @payload.publication_payload_record_state(retained.record) is Sealed,
  )
  assert_true(reclaim(journal, head, attempt, true, true) is Err(_))
  assert_true(effect_retirement_test_file_present(root, name))
  assert_eq(original_model_state_test_footprint(database)[1:].to_owned(), [
    1, 1, 742,
  ])
  let reopened = original_model_state_test_journal(database, points, "")
  let retained = read_effect_retirement_test_payload(reopened, original)
  assert_true(
    @payload.publication_payload_record_state(retained.record) is Reclaiming,
  )
  assert_eq(reclaim(reopened, head, attempt, true, false).unwrap(), true)
  assert_eq(reclaim(reopened, head, attempt, true, false).unwrap(), false)
  assert_false(effect_retirement_test_file_present(root, name))
  assert_true(effect_retirement_test_file_present(root, "other-result"))
  assert_eq(original_model_state_test_footprint(database)[1:].to_owned(), [
    0, 0, 0,
  ])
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
          effect_retirement_test_files(),
          effect_retirement_test_root(root, false),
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
          effect_retirement_test_files(),
          effect_retirement_test_root(root, false),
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
    ..selected.custody.unwrap().0,
    revision: 1L,
    body: selected.custody.unwrap().1,
  }
  let mut erased = 0
  reclaim_node_effect_source_last_holding(
    journal,
    {
      ..selected,
      custody: Some((shared, selected.custody.unwrap().1)),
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

///|
test "aborted result reclamation returns only an exact unpublished generation's capacity" {
  for replaced in [false, true] {
    let root = model_state_test_directory()
    defer remove_model_state_test_directory(root)
    let database = open_original_model_state_test_database(
      root, "fixture", b"Run",
    )
    defer close_original_model_state_test_database(database)
    let seeded = seed_effect_source_reclamation(database)
    let request = @payload.publication_payload_record_request(seeded.record)
    let key = seeded.payload.key
    let name = @payload.publication_payload_object_name(request)
    create_effect_retirement_test_file(root, name)
    let generation = observed_effect_retirement_generation(
      effect_retirement_test_root(root, false),
      name,
    ).unwrap()
    let record = seeded.record
    @payload.commit_publication_payload_transition(
      @payload.prepare_publication_payload_reserved(record).unwrap(),
      true,
    ).unwrap()
    |> ignore
    @payload.commit_publication_payload_transition(
      @payload.prepare_publication_payload_writing(record).unwrap(),
      true,
    ).unwrap()
    |> ignore
    @payload.commit_publication_payload_transition(
      @payload.prepare_publication_payload_owned(record, {
        device: generation.device,
        inode: generation.inode,
      }).unwrap(),
      true,
    ).unwrap()
    |> ignore
    set_effect_retirement_test_payload(
      database,
      key,
      @payload.publication_payload_record_revision(record),
      @utf8.encode(
        @payload.publication_payload_record_durable_json(record).unwrap(),
      ),
    )
    let allocation = @payload.encode_publication_payload_allocation(
      @payload.prepare_publication_payload_allocation_name(request, 1L),
      Some({ device: 1UL, inode: 2UL, }),
    )
    add_original_model_state_test_row(
      database,
      @payload.publication_payload_allocation_namespace(),
      key,
      allocation,
    )
    let original : ClientNodeValuesResultPayload = {
      request,
      record,
      confirm_digest: _ => panic(),
      start_replay: () => panic(),
      bind_result: Some((_, _, _, _) => panic()),
      effect_source: None,
      effect_dependency_digest: None,
      result_staging: None,
      allocation_record: Some((0, allocation)),
      replay: Finished,
    }
    if replaced {
      preserve_effect_retirement_test_file(root, name)
      ignore(create_effect_retirement_test_file(root, name))
    }
    let journal = original_model_state_test_journal(
      database,
      bind_original_model_state_test_points(database),
      "",
    )
    let outcome = client_reclaim_node_aborted_result_payload(
      journal,
      original,
      effect_retirement_test_files(),
      effect_retirement_test_root(root, false),
      [],
      [],
      () => (),
    )
    if replaced {
      assert_true(outcome is Err(_))
      assert_true(effect_retirement_test_file_present(root, name))
      assert_eq(original_model_state_test_footprint(database)[1:].to_owned(), [
        1, 1, 742,
      ])
    } else {
      assert_true(outcome is Ok(_))
      assert_false(effect_retirement_test_file_present(root, name))
      assert_eq(@payload.publication_payload_record_state(record), Reclaimed)
      assert_eq(original_model_state_test_footprint(database)[1:].to_owned(), [
        0, 0, 0,
      ])
    }
  }
}

///|
test "aborted result reclamation retains a replaced directory before the ownership write" {
  let root = model_state_test_directory()
  defer remove_model_state_test_directory(root)
  let database = open_original_model_state_test_database(
    root, "fixture", b"Run",
  )
  defer close_original_model_state_test_database(database)
  let seeded = seed_effect_source_reclamation(database)
  let key = seeded.payload.key
  let record = seeded.record
  let request = @payload.publication_payload_record_request(record)
  @payload.commit_publication_payload_transition(
    @payload.prepare_publication_payload_reserved(record).unwrap(),
    true,
  ).unwrap()
  |> ignore
  @payload.commit_publication_payload_transition(
    @payload.prepare_publication_payload_writing(record).unwrap(),
    true,
  ).unwrap()
  |> ignore
  set_effect_retirement_test_payload(
    database,
    key,
    @payload.publication_payload_record_revision(record),
    @utf8.encode(
      @payload.publication_payload_record_durable_json(record).unwrap(),
    ),
  )
  let name = @payload.prepare_publication_payload_allocation_name(request, 1L)
  let allocation = @payload.encode_publication_payload_allocation(name, None)
  add_original_model_state_test_row(
    database,
    @payload.publication_payload_allocation_namespace(),
    key,
    allocation,
  )
  let original : ClientNodeValuesResultPayload = {
    request,
    record,
    confirm_digest: _ => panic(),
    start_replay: () => panic(),
    bind_result: Some((_, _, _, _) => panic()),
    effect_source: None,
    effect_dependency_digest: None,
    result_staging: None,
    allocation_record: Some((0, allocation)),
    replay: Pending,
  }
  create_effect_retirement_test_directory(root, name)
  let directory = effect_retirement_test_root(root, false)
  let identity = observed_effect_retirement_generation(
    directory,
    name,
    is_directory=true,
  ).unwrap()
  let device = @publication_host.client_journal_physical_split_word64(
    identity.device,
  )
  let inode = @publication_host.client_journal_physical_split_word64(
    identity.inode,
  )
  preserve_effect_retirement_test_file(root, name)
  create_effect_retirement_test_directory(root, name)
  let replacement = observed_effect_retirement_generation(
    directory,
    name,
    is_directory=true,
  ).unwrap()
  assert_true(replacement != identity)
  let journal = original_model_state_test_journal(
    database,
    bind_original_model_state_test_points(database),
    "",
  )
  assert_true(
    client_reclaim_node_aborted_result_payload(
      journal,
      original,
      effect_retirement_test_files(),
      directory,
      [
        device.low.to_double(),
        device.high.to_double(),
        inode.low.to_double(),
        inode.high.to_double(),
      ],
      [],
      () => (),
    )
    is Err(_),
  )
  assert_eq(
    observed_effect_retirement_generation(directory, name, is_directory=true),
    Some(replacement),
  )
  assert_eq(original_model_state_test_footprint(database)[1:].to_owned(), [
    1, 1, 742,
  ])
}

///|
test "Effect retirement yields between successful pages and retries pending Source or Capture pages" {
  assert_eq(client_node_effect_retirement_delay_ms(false, true, true, false), 1)
  assert_eq(
    client_node_effect_retirement_delay_ms(false, false, true, false),
    1,
  )
  assert_eq(
    client_node_effect_retirement_delay_ms(false, true, false, true),
    1000,
  )
  assert_eq(
    client_node_effect_retirement_delay_ms(false, false, true, true),
    1000,
  )
}

///|
test "Effect retirement schedules nothing after the last page or Host close" {
  for failed in [false, true] {
    assert_eq(
      client_node_effect_retirement_delay_ms(false, false, false, failed),
      0,
    )
    assert_eq(
      client_node_effect_retirement_delay_ms(true, true, false, failed),
      0,
    )
    assert_eq(
      client_node_effect_retirement_delay_ms(true, false, true, failed),
      0,
    )
  }
}
