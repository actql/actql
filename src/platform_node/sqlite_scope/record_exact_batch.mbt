///|
#external
pub type SqliteExactGuards

///|
#external
priv type SqliteExactGuard

///|
priv struct SqliteBatchLimits {
  max_parameters : Int64
  max_parameter_bytes : Int64
  max_sql_bytes : Int64
  max_prepared : Int64
  prepared : Int64
  max_retained_sql_bytes : Int64
  retained_sql_bytes : Int64
}

///|
const SQLITE_INTEGER_BYTES : Int64 = 8L

///|
let exact_batch_blob_slots : Map[String, FixedArray[Int32]] = {
  let slots : Map[String, FixedArray[Int32]] = Map([])
  for count in 2..<=@batch.BATCH_SLOTS {
    slots[@batch.select_exact_guards(count)] = FixedArray::from_array(
      @batch.exact_guard_blob_slots(count),
    )
  }
  slots
}

///|
#export_name("clientNodeSqliteBatchBlobSlots")
pub fn client_node_sqlite_batch_blob_slots(sql : String) -> FixedArray[Int32] {
  exact_batch_blob_slots.get(sql).unwrap_or([])
}

///|
fn exact_guard_width(entry : SqliteExactGuard) -> Int64 {
  sqlite_binding_text_bytes(sqlite_exact_namespace(entry)) +
  sqlite_binding_text_bytes(sqlite_exact_key(entry)) +
  SQLITE_INTEGER_BYTES +
  sqlite_exact_body(entry).length().to_int64()
}

///|
/// Choose each window under the same prepared-statement and operand limits as
/// its physical execution. An earlier mismatch prevents any later window.
fn match_original_guards(
  database : SqliteDatabase,
  first_statement : SqliteStatement,
  guards : SqliteExactGuards,
) -> Bool {
  let length = sqlite_exact_guard_count(guards)
  let mut start = 0
  while start < length {
    let limits = sqlite_batch_limits(
      database,
      (
        max_parameters,
        max_parameter_bytes,
        max_sql_bytes,
        max_prepared,
        prepared,
        max_retained_sql_bytes,
        retained_sql_bytes,
      ) => {
        Some({
          max_parameters,
          max_parameter_bytes,
          max_sql_bytes,
          max_prepared,
          prepared,
          max_retained_sql_bytes,
          retained_sql_bytes,
        })
      },
      () => None,
    )
    let next = Int32::min(@batch.BATCH_SLOTS, length - start)
    let mut count = 1
    let mut operand_bytes = exact_guard_width(
      sqlite_exact_guard_at(guards, start),
    )
    let mut sql = ""
    for extra in 1..<next {
      let width = exact_guard_width(
        sqlite_exact_guard_at(guards, start + extra),
      )
      let combined = operand_bytes + width
      if limits is Some(limits) &&
        (
          (extra + 1).to_int64() * @batch.EXACT_BINDINGS_PER_ROW.to_int64() >
          limits.max_parameters ||
          combined > limits.max_parameter_bytes
        ) {
        break
      }
      let candidate = @batch.select_exact_guards(extra + 1)
      let sql_bytes = candidate.length().to_int64()
      if limits is Some(limits) &&
        !sqlite_has_original_statement(database, candidate) &&
        (
          sql_bytes > limits.max_sql_bytes ||
          limits.prepared >= limits.max_prepared ||
          sql_bytes > limits.max_retained_sql_bytes - limits.retained_sql_bytes
        ) {
        break
      }
      count = extra + 1
      operand_bytes = combined
      sql = candidate
    }
    if count == 1 {
      let entry = sqlite_exact_guard_at(guards, start)
      let row = sqlite_point_exact(
        first_statement,
        sqlite_exact_namespace(entry),
        sqlite_exact_key(entry),
        sqlite_exact_revision(entry),
        sqlite_exact_body(entry),
      )
      if sqlite_row_missing(row) {
        return false
      }
    } else {
      let operands : Array[SqliteValue] = []
      for position in start..<(start + count) {
        let entry = sqlite_exact_guard_at(guards, position)
        operands.push(sqlite_text_operand(sqlite_exact_namespace(entry)))
        operands.push(sqlite_text_operand(sqlite_exact_key(entry)))
        operands.push(sqlite_integer_operand(sqlite_exact_revision(entry)))
        operands.push(sqlite_bytes_operand(sqlite_exact_body(entry)))
      }
      let statement = sqlite_prepare_record(database, sql)
      if sqlite_row_missing(
          sqlite_exact_batch_get(statement, FixedArray::from_array(operands)),
        ) {
        return false
      }
    }
    start += count
  }
  true
}

///|
#export_name("clientMatchNodeSqliteExactRows")
pub fn client_match_node_sqlite_exact_rows(
  database : SqliteDatabase,
  guards : SqliteExactGuards,
) -> Bool {
  let first = sqlite_prepare_record(database, @batch.select_exact_guards(1))
  match_original_guards(database, first, guards)
}

///|
extern "js" fn sqlite_batch_limits(
  database : SqliteDatabase,
  some : (Int64, Int64, Int64, Int64, Int64, Int64, Int64) -> SqliteBatchLimits?,
  none : () -> SqliteBatchLimits?,
) -> SqliteBatchLimits? =
  #|(database, some, none) => {
  #|  const value = database.readBatchLimits?.();
  #|  return value === undefined ? none() : some(...value.map(BigInt));
  #|}

///|
extern "js" fn sqlite_has_original_statement(
  database : SqliteDatabase,
  sql : String,
) -> Bool = "(database, sql) => database.hasPreparedSql?.(sql) === true"

///|
extern "js" fn sqlite_exact_guard_count(guards : SqliteExactGuards) -> Int32 = "(guards) => guards.length"

///|
extern "js" fn sqlite_exact_guard_at(
  guards : SqliteExactGuards,
  index : Int32,
) -> SqliteExactGuard = "(guards, index) => guards[index]"

///|
extern "js" fn sqlite_exact_namespace(row : SqliteExactGuard) -> String = "(row) => row.key.namespace"

///|
extern "js" fn sqlite_exact_key(row : SqliteExactGuard) -> String = "(row) => row.key.key"

///|
extern "js" fn sqlite_exact_revision(row : SqliteExactGuard) -> Int64 = "(row) => row.revision"

///|
extern "js" fn sqlite_exact_body(row : SqliteExactGuard) -> Bytes = "(row) => row.body"

///|
let sqlite_binding_text_bytes : (String) -> Int64 = sqlite_text_byte_counter()

///|
extern "js" fn sqlite_text_byte_counter() -> (String) -> Int64 =
  #|() => {
  #|  const {byteLength} = process.getBuiltinModule('node:buffer').Buffer;
  #|  return value => BigInt(byteLength(value, 'utf8'));
  #|}

///|
extern "js" fn sqlite_text_operand(value : String) -> SqliteValue = "(value) => value"

///|
extern "js" fn sqlite_integer_operand(value : Int64) -> SqliteValue = "(value) => value"

///|
extern "js" fn sqlite_bytes_operand(value : Bytes) -> SqliteValue = "(value) => value"

///|
extern "js" fn sqlite_exact_batch_get(
  statement : SqliteStatement,
  operands : FixedArray[SqliteValue],
) -> SqliteRow = "(statement, operands) => statement.get(...operands)"
