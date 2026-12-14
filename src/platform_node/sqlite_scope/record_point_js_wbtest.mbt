///|
test "record key scans prepare once per projection across SQLite Read loans" {
  let database = record_scan_test_database()
  let scope = client_bind_node_sqlite_scope(database, () => (), () => (), false)
  let points = client_bind_node_sqlite_record_points(
    database, "SELECT 1", "SELECT 1", "SELECT 1",
  )
  let expired = Ref(None)
  let pages = []
  let prepares = []
  let prior_refused = Ref(false)
  record_scan_test_read(scope, points, loan => {
    expired.val = Some(loan)
    pages.push(loan.keys_after("first", "", 1))
    pages.push(loan.keys_after("first", "a", 1))
    pages.push(loan.keys_after("second", "", 2))
    prepares.push(record_scan_test_prepares(database))
    pages.push(loan.keys_after("first", "a", 1, max_key_bytes=1))
    pages.push(loan.keys_after("first", "a", 1, max_key_bytes=2))
    pages.push(loan.keys_after("second", "", 1, max_key_bytes=0))
    prepares.push(record_scan_test_prepares(database))
    pages.push(loan.keys_between("first", "", "é", 2, 2))
    pages.push(loan.keys_between("first", "a", "ê", 2, 1))
    prepares.push(record_scan_test_prepares(database))
  })
  record_scan_test_read(scope, points, loan => {
    let prior = expired.val.unwrap()
    prior_refused.val = sqlite_attempt(() => prior.keys_after("first", "", 1))
      is Err(_)
    pages.push(loan.keys_after("first", "é", 2))
    pages.push(loan.keys_after("second", "", 1, max_key_bytes=1))
    pages.push(loan.keys_between("first", "a", "ê", 2, 2))
    prepares.push(record_scan_test_prepares(database))
  })
  record_scan_test_close(database)
  assert_eq(pages, [
    ["a"],
    ["é"],
    ["b"],
    [""],
    ["é"],
    [""],
    ["a"],
    [""],
    [],
    ["b"],
    ["é"],
  ])
  assert_true(prior_refused.val)
  assert_eq(prepares, [1, 2, 3, 3])
}

///|
test "Relation Sample points retain ordinal and port selection with funded receipt-only reads" {
  let database = sample_point_test_database()
  let scope = client_bind_node_sqlite_scope(database, () => (), () => (), false)
  let points = client_bind_node_sqlite_record_points(
    database, "SELECT record_key, revision, length(body) AS body_bytes FROM actql_records WHERE namespace = ? AND record_key = ?",
    "SELECT 1", "SELECT 1",
  )
  let run = "sha256:" + "a".repeat(64)
  let first = "sha256:" + "b".repeat(64)
  let second = "sha256:" + "c".repeat(64)
  let port = "sha256:" + "d".repeat(64)
  let sample_namespace = "client_relation_sample_adoptions"
  let key = run + "/" + first
  let reads = []
  fn verify(loan : SqliteRecordLoan) -> Unit raise {
    let ordinals = loan.relation_sample_ordinals(run).unwrap()
    assert_eq(ordinals.journal, 258L)
    assert_eq(ordinals.run, 2L)
    assert_true(loan.relation_sample_generation_exists(run, first))
    assert_false(loan.relation_sample_generation_exists(run, port))
    assert_eq(loan.relation_sample_keys_for_port(run, port), [
      key,
      run + "/" + second,
    ])
    let point = loan.observe(sample_namespace, key).unwrap().unwrap()
    assert_eq(point.body_bytes, 480L)
    let receipt = loan
      .read_slice(sample_namespace, key, point, 478, 1, bytes => {
        reads.push(bytes)
        true
      })
      .unwrap()
    assert_eq(receipt, b"R")
    assert_true(
      loan.read_slice(sample_namespace, key, point, 478, 2, _ => false)
      is Err(PointUnfunded),
    )
    assert_true(
      loan.read_slice(
        sample_namespace,
        key,
        { ..point, revision: point.revision + 1L, },
        478,
        1,
        _ => true,
      )
      is Err(PointChanged),
    )
  }
  record_scan_test_read(scope, points, loan => try! verify(loan))
  record_scan_test_close(database)
  assert_eq(reads, [1L])
}

///|
test "publication metadata funds the selected SQLite row before copying its body" {
  let database = publication_point_test_database()
  let scope = client_bind_node_sqlite_scope(database, () => (), () => (), false)
  let points = publication_point_test_bindings(database)
  let funded : Array[Int64] = []
  fn verify(loan : SqliteRecordLoan) -> Unit raise {
    let contract = "publication_contract"
    assert_true(
      loan.read(contract, "missing", 8L, _ => abort("absent row")) is Ok(None),
    )
    assert_true(
      loan.read(contract, "selected", 7L, _ => abort("over limit"))
      is Err(PointUnfunded),
    )
    assert_true(
      loan.read(contract, "selected", 8L, extent => {
        funded.push(extent)
        false
      })
      is Err(PointUnfunded),
    )
    assert_eq(publication_point_test_copies(database), 0)
    for
      (namespace_name, extent, body) in [
        (contract, 8L, b"{\"\xc3\xa9\":7}"),
        ("public_index", 2L, b"{}"),
        ("delivery_record_head", 9L, b"{\"seq\":0}"),
        ("result_read_grant_usage", 10L, b"{\"uses\":1}"),
      ] {
      let copied_before = publication_point_test_copies(database)
      let copied_at_funding = Ref(-1)
      let selected = loan
        .read(namespace_name, "selected", extent, bytes => {
          copied_at_funding.val = publication_point_test_copies(database)
          funded.push(bytes)
          true
        })
        .unwrap()
        .unwrap()
      assert_eq(copied_at_funding.val, copied_before)
      assert_eq(selected.revision, 0L)
      assert_eq(selected.body, body)
      assert_eq(publication_point_test_copies(database), copied_before + 1)
    }
  }
  let expired = Ref(None)
  record_scan_test_read(scope, points, loan => {
    expired.val = Some(loan)
    try! verify(loan)
  })
  assert_eq(funded, [8L, 8L, 2L, 9L, 10L])
  fn verify_next(loan : SqliteRecordLoan) -> Unit raise {
    let prior = expired.val.unwrap()
    assert_true(
      sqlite_attempt(() => {
        prior.read("publication_contract", "selected", 8L, _ => true)
      })
      is Err(_),
    )
    let sibling = loan
      .read("publication_contract", "sibling", 8L, _ => true)
      .unwrap()
      .unwrap()
    assert_eq(sibling.body, b"{\"\xc3\xa9\":0}")
  }
  record_scan_test_read(scope, points, loan => try! verify_next(loan))
  assert_eq(publication_point_test_prepares(database), 1)
  fn verify_current(loan : SqliteRecordLoan) -> Unit raise {
    let original = loan
      .read("publication_contract", "selected", 8L, _ => {
        publication_point_test_replace(database, "sibling")
        true
      })
      .unwrap()
      .unwrap()
    assert_eq(original.body, b"{\"\xc3\xa9\":7}")
    assert_true(
      loan.read("publication_contract", "selected", 8L, _ => {
        publication_point_test_replace(database, "selected")
        true
      })
      is Err(PointChanged),
    )
    let changed = loan
      .read("publication_contract", "selected", 8L, _ => true)
      .unwrap()
      .unwrap()
    assert_eq(changed.revision, 1L)
    assert_eq(changed.body, b"{\"\xc3\xa9\":8}")
  }
  publication_point_test_write(scope, points, loan => try! verify_current(loan))
  record_scan_test_close(database)
}

///|
test "publication metadata reads only the selected keys in a populated Journal" {
  let database = publication_point_test_database()
  let scope = client_bind_node_sqlite_scope(database, () => (), () => (), false)
  let points = publication_point_test_bindings(database)
  let selected : Array[String] = []
  let funded = Ref(0L)
  fn verify(loan : SqliteRecordLoan) -> Unit raise {
    for index = 0; index < 65; index = index + 1 {
      let key = "contract-" + index.to_string()
      selected.push(key)
      let stored = loan
        .read("publication_contract", key, 2L, bytes => {
          funded.val += bytes
          true
        })
        .unwrap()
      if index == 17 || index == 64 {
        assert_true(stored is None)
      } else {
        assert_eq(stored.unwrap().body, b"{}")
      }
    }
  }
  record_scan_test_read(scope, points, loan => try! verify(loan))
  assert_eq(
    publication_point_test_selected(database).iter().to_array(),
    selected,
  )
  assert_eq(publication_point_test_copies(database), 63)
  assert_eq(publication_point_test_prepares(database), 1)
  assert_eq(funded.val, 126L)
  record_scan_test_close(database)
}

///|
fn publication_point_test_bindings(
  database : SqliteDatabase,
) -> SqlitePointBindings {
  client_bind_node_sqlite_record_points(
    database, "SELECT record_key, revision, length(body) AS body_bytes FROM main.actql_records WHERE namespace = ?1 AND record_key = ?2",
    "SELECT body FROM main.actql_records WHERE namespace = ?1 AND record_key = ?2 AND revision = ?3 AND length(body) = ?4",
    "SELECT 1",
  )
}

///|
extern "js" fn publication_point_test_database() -> SqliteDatabase =
  #|() => {
  #|  const {DatabaseSync} = process.getBuiltinModule('node:sqlite');
  #|  const {Buffer} = process.getBuiltinModule('node:buffer');
  #|  const database = new DatabaseSync(':memory:');
  #|  database.exec(`CREATE TABLE actql_records (namespace TEXT NOT NULL, record_key TEXT NOT NULL,
  #|    revision INTEGER NOT NULL, body BLOB NOT NULL, PRIMARY KEY (namespace, record_key)) STRICT`);
  #|  const insert = database.prepare("INSERT INTO actql_records VALUES (?, ?, 0, ?)");
  #|  for (const [namespace, key, body] of [
  #|    ['publication_contract', 'selected', '{"é":7}'],
  #|    ['publication_contract', 'sibling', '{"é":0}'],
  #|    ['public_index', 'selected', '{}'],
  #|    ['delivery_record_head', 'selected', '{"seq":0}'],
  #|    ['result_read_grant_usage', 'selected', '{"uses":1}'],
  #|  ]) insert.run(namespace, key, Buffer.from(body));
  #|  for (let index = 0; index < 65; index++) {
  #|    const key = `contract-${index}`;
  #|    if (index !== 17 && index !== 64) insert.run('publication_contract', key, Buffer.from('{}'));
  #|    insert.run('unrelated_namespace', key, Buffer.from('[]'));
  #|  }
  #|  for (let index = 0; index < 8; index++) {
  #|    insert.run('publication_contract', `unselected-${index}`, Buffer.from('[]'));
  #|  }
  #|  const prepare = database.prepare.bind(database);
  #|  database.selectedKeys = [];
  #|  database.bodyCopies = 0;
  #|  database.bodyPrepares = 0;
  #|  database.prepare = sql => {
  #|    const statement = prepare(sql);
  #|    if (sql.includes('length(body) AS body_bytes')) {
  #|      const get = statement.get.bind(statement);
  #|      statement.get = (...args) => { database.selectedKeys.push(args[1]); return get(...args); };
  #|    }
  #|    if (sql.startsWith('SELECT body FROM main.actql_records')) {
  #|      database.bodyPrepares++;
  #|      const get = statement.get.bind(statement);
  #|      statement.get = (...args) => { database.bodyCopies++; return get(...args); };
  #|    }
  #|    return statement;
  #|  };
  #|  return database;
  #|}

///|
extern "js" fn publication_point_test_selected(
  database : SqliteDatabase,
) -> FixedArray[String] = "database => database.selectedKeys"

///|
extern "js" fn publication_point_test_copies(
  database : SqliteDatabase,
) -> Int32 = "(database) => database.bodyCopies"

///|
extern "js" fn publication_point_test_prepares(
  database : SqliteDatabase,
) -> Int32 = "(database) => database.bodyPrepares"

///|
extern "js" fn publication_point_test_write(
  scope : NodeSqliteScope,
  points : SqlitePointBindings,
  consume : (SqliteRecordLoan) -> Unit,
) -> Unit = "(scope, points, consume) => scope.run(true, false, current => consume(points.bind(current)), () => {}, () => {})"

///|
extern "js" fn publication_point_test_replace(
  database : SqliteDatabase,
  key : String,
) -> Unit =
  #|(database, key) => {
  #|  const {Buffer} = process.getBuiltinModule('node:buffer');
  #|  const replace = database.prepare("UPDATE actql_records SET revision = revision + 1, body = ? WHERE namespace = 'publication_contract' AND record_key = ?");
  #|  if (replace.run(Buffer.from('{"é":8}'), key).changes !== 1) throw new Error('Missing selected fixture row');
  #|}

///|
extern "js" fn sample_point_test_database() -> SqliteDatabase =
  #|() => {
  #|  const {DatabaseSync} = process.getBuiltinModule('node:sqlite');
  #|  const {Buffer} = process.getBuiltinModule('node:buffer');
  #|  const database = new DatabaseSync(':memory:');
  #|  database.exec(`CREATE TABLE actql_records (namespace TEXT NOT NULL, record_key TEXT NOT NULL,
  #|    revision INTEGER NOT NULL, body BLOB NOT NULL, PRIMARY KEY (namespace, record_key)) STRICT`);
  #|  database.exec(`CREATE UNIQUE INDEX actql_relation_sample_adoption_ordinal
  #|    ON actql_records(substr(body, 364, 8)) WHERE namespace = 'client_relation_sample_adoptions'`);
  #|  const insert = database.prepare("INSERT INTO actql_records VALUES ('client_relation_sample_adoptions', ?, 0, ?)");
  #|  const cid = digit => 'sha256:' + digit.repeat(64);
  #|  for (const [run, sample, journalOrdinal, runOrdinal] of [['a', 'c', 13n, 2n], ['a', 'b', 12n, 1n], ['e', 'b', 258n, 1n]]) {
  #|    const body = Buffer.alloc(480);
  #|    body.write(cid(sample), 142);
  #|    body.writeBigUInt64BE(journalOrdinal, 363);
  #|    body.writeBigUInt64BE(runOrdinal, 371);
  #|    body.write(cid('d'), 407);
  #|    body.write('RP', 478);
  #|    insert.run(cid(run) + '/' + cid(sample), body);
  #|  }
  #|  return database;
  #|}

///|
extern "js" fn record_scan_test_database() -> SqliteDatabase =
  #|() => {
  #|  const {DatabaseSync} = process.getBuiltinModule('node:sqlite');
  #|  const database = new DatabaseSync(':memory:');
  #|  database.exec(`CREATE TABLE actql_records (
  #|    namespace TEXT NOT NULL, record_key TEXT NOT NULL,
  #|    PRIMARY KEY (namespace, record_key)
  #|  );
  #|  INSERT INTO actql_records VALUES ('first', 'é'), ('first', 'a'), ('second', 'b')`);
  #|  const prepare = database.prepare.bind(database);
  #|  database.keyScanPrepares = 0;
  #|  database.prepare = sql => {
  #|    if (sql.includes('ORDER BY actql_records.record_key LIMIT ?')) database.keyScanPrepares++;
  #|    return prepare(sql);
  #|  };
  #|  return database;
  #|}

///|
extern "js" fn record_scan_test_read(
  scope : NodeSqliteScope,
  points : SqlitePointBindings,
  consume : (SqliteRecordLoan) -> Unit,
) -> Unit = "(scope, points, consume) => scope.run(false, false, current => consume(points.bind(current)), () => {}, () => {})"

///|
extern "js" fn record_scan_test_prepares(database : SqliteDatabase) -> Int32 = "(database) => database.keyScanPrepares"

///|
extern "js" fn record_scan_test_close(database : SqliteDatabase) -> Unit = "(database) => database.close()"
