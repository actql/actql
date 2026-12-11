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
