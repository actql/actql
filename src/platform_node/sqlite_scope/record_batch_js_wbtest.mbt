///|
test "Node Journal batch uses one statement and caps before selected body copies" {
  let database = batch_test_database()
  let targets : Array[@batch.Target] = [
    { namespace_name: "rows", key: "B", max_body_bytes: 8L, },
    { namespace_name: "rows", key: "missing", max_body_bytes: 8L, },
    { namespace_name: "rows", key: "é", max_body_bytes: 8L, },
  ]
  let original : @batch.ExactRow = {
    namespace_name: "guard",
    key: "current",
    revision: 0L,
    body: b"original",
  }
  fn read(targets, guards, limit) raise {
    let before = batch_test_counts(database)
    let result = read_record_batch(database, targets, guards, limit, 16L, 32L).unwrap()
    assert_eq(batch_test_counts(database), before.map(count => count + 1))
    result
  }
  guard read(targets, [original], 119L) is @batch.Rows(rows) else {
    fail("original prefix missing")
  }
  assert_eq(rows.length(), 3)
  assert_true(rows[0] is Ok(Some({ revision: 0L, body: b"BBB", })))
  assert_true(rows[1] is Ok(None))
  assert_true(rows[2] is Ok(Some({ revision: 0L, body: b"e", })))
  assert_true(read(targets, [original], 118L) is @batch.ResponseTooSmall(119L))
  for
    changed in [
      { ..original, body: b"physical", },
      { ..original, revision: 1L, },
      { ..original, key: "missing", },
    ] {
    assert_true(read(targets, [changed], 119L) is @batch.ExactRowsChanged)
  }
  targets[1] = { namespace_name: "rows", key: "B", max_body_bytes: 2L, }
  guard read(targets, [original], 84L) is @batch.Rows(rows) else {
    fail("oversized body must retain the valid prefix")
  }
  assert_eq(rows.length(), 2)
  assert_true(rows[0] is Ok(Some({ revision: 0L, body: b"BBB", })))
  assert_true(rows[1] is Err(@batch.BodyTooLarge))
  assert_true(read(targets, [original], 83L) is @batch.ResponseTooSmall(84L))
  assert_true(read([], [original], 16L) is @batch.Rows([]))
  let empty : @batch.Target = {
    namespace_name: "rows",
    key: "empty",
    max_body_bytes: 0L,
  }
  let empty_guard : @batch.ExactRow = {
    namespace_name: "rows",
    key: "empty",
    revision: 0L,
    body: b"",
  }
  guard read([empty], [empty_guard], 53L) is @batch.Rows(empty_rows) else {
    fail("empty BLOB was not returned as a present original")
  }
  assert_true(empty_rows[0] is Ok(Some({ revision: 0L, body: b"", })))
  targets[1] = { namespace_name: "rows", key: "bad", max_body_bytes: 8L, }
  guard read(targets, [], 84L) is @batch.Rows(rows) else {
    fail("malformed body must retain the valid prefix")
  }
  assert_eq(rows.length(), 2)
  assert_true(rows[0] is Ok(Some({ revision: 0L, body: b"BBB", })))
  assert_true(rows[1] is Err(@batch.InvalidRecord))
  assert_true(read(targets, [], 83L) is @batch.ResponseTooSmall(84L))
  batch_test_close(database)
}

///|
extern "js" fn batch_test_database() -> SqliteDatabase =
  #|() => {
  #|  const db = new (process.getBuiltinModule('node:sqlite').DatabaseSync)(':memory:');
  #|  db.exec(`CREATE TABLE actql_records(namespace TEXT, record_key TEXT, revision INTEGER, body BLOB,
  #|    PRIMARY KEY(namespace, record_key));
  #|    INSERT INTO actql_records VALUES
  #|      ('rows', 'B', 0, x'424242'), ('rows', 'é', 0, x'65'), ('rows', 'bad', 0, 'text'),
  #|      ('rows', 'empty', 0, x''), ('guard', 'current', 0, x'6f726967696e616c');`);
  #|  const counts = [0, 0];
  #|  return {
  #|    counts, close: () => db.close(),
  #|    prepare(sql) {
  #|      counts[0]++;
  #|      const select = db.prepare(sql);
  #|      return {
  #|        setReadBigInts: value => select.setReadBigInts(value),
  #|        setReturnArrays: value => select.setReturnArrays(value),
  #|        all(...parameters) { counts[1]++; return select.all(...parameters); },
  #|      };
  #|    },
  #|  };
  #|}

///|
extern "js" fn batch_test_counts(
  database : SqliteDatabase,
) -> FixedArray[Int32] = "(database) => database.counts.slice()"

///|
extern "js" fn batch_test_close(database : SqliteDatabase) -> Unit = "(database) => database.close()"

///|
extern "js" fn batch_text(value : String) -> SqliteValue = "(value) => value"

///|
extern "js" fn batch_int(value : Int64) -> SqliteValue = "(value) => value"

///|
extern "js" fn batch_bytes(value : Bytes) -> SqliteValue = "(value) => value"

///|
extern "js" fn batch_select(
  database : SqliteDatabase,
  sql : String,
  operands : FixedArray[SqliteValue],
) -> FixedArray[FixedArray[SqliteValue]] =
  #|(database, sql, operands) => {
  #|  const statement = database.prepare(sql);
  #|  statement.setReadBigInts(true);
  #|  statement.setReturnArrays(true);
  #|  return statement.all(...operands);
  #|}

///|
fn read_record_batch(
  database : SqliteDatabase,
  targets : Array[@batch.Target],
  guards : Array[@batch.ExactRow],
  maximum : Int64,
  base_bytes : Int64,
  slot_bytes : Int64,
) -> Result[@batch.BatchResult, String] {
  let parameters = []
  for target in targets {
    parameters.push(batch_text(target.namespace_name))
    parameters.push(batch_text(target.key))
    parameters.push(batch_int(target.max_body_bytes))
  }
  for original in guards {
    parameters.push(batch_text(original.namespace_name))
    parameters.push(batch_text(original.key))
    parameters.push(batch_int(original.revision))
    parameters.push(batch_bytes(original.body))
  }
  parameters.push(batch_int(base_bytes))
  parameters.push(batch_int(slot_bytes))
  parameters.push(batch_int(maximum))
  let rows = batch_select(
    database,
    @batch.select(targets.length(), guards.length()),
    FixedArray::from_array(parameters),
  )
  let mut index = -1
  @batch.collect(
    targets,
    maximum,
    () => {
      index += 1
      Ok(index < rows.length())
    },
    column => {
      let value = rows[index][column]
      if sqlite_value_is_integer(value) {
        Some(sqlite_integer_value(value))
      } else {
        None
      }
    },
    () => {
      let value = rows[index][6]
      if sqlite_value_is_bytes(value) {
        Some(sqlite_bytes_value(value))
      } else {
        None
      }
    },
    message => message,
  )
}
