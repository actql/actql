///|
#external
pub type SqliteReservationAccess

///|
#external
pub type SqliteUsageOutput

///|
fn write_reserved_usage(
  statement : SqliteStatement,
  operands : FixedArray[SqliteValue],
) -> Unit {
  let changed = sqlite_reservation_write(statement, operands)
  if !@arithmetic.journal_usage_write_confirmed(changed) {
    sqlite_usage_write_refused()
  }
}

///|
fn write_namespace_successor(
  namespace_name : String,
  previous : (Int64, Int64, Int64)?,
  successor : (Int64, Int64, Int64),
  insert : SqliteStatement,
  replace : SqliteStatement,
  remove : SqliteStatement,
) -> Unit {
  let (count, bytes, objects) = previous.unwrap_or((0L, 0L, 0L))
  let (next_count, next_bytes, next_objects) = successor
  let namespace_operand = sqlite_text_operand(namespace_name)
  let operation = if previous is Some(_) && count == 0L {
    @arithmetic.ReplaceNamespaceUsage
  } else {
    @arithmetic.journal_namespace_usage_write(count, next_count)
  }
  match operation {
    InsertNamespaceUsage =>
      write_reserved_usage(insert, [
        namespace_operand,
        sqlite_integer_operand(next_count),
        sqlite_integer_operand(next_bytes),
        sqlite_integer_operand(next_objects),
      ])
    ReplaceNamespaceUsage =>
      write_reserved_usage(replace, [
        namespace_operand,
        sqlite_integer_operand(count),
        sqlite_integer_operand(bytes),
        sqlite_integer_operand(objects),
        sqlite_integer_operand(next_count),
        sqlite_integer_operand(next_bytes),
        sqlite_integer_operand(next_objects),
      ])
    RemoveNamespaceUsage =>
      write_reserved_usage(remove, [
        namespace_operand,
        sqlite_integer_operand(count),
        sqlite_integer_operand(bytes),
        sqlite_integer_operand(objects),
      ])
  }
}

///|
fn prepare_usage_read(
  database : SqliteDatabase,
  sql : String,
) -> SqliteStatement {
  let statement = sqlite_prepare_record(database, sql)
  sqlite_read_integer_columns(statement)
  statement
}

///|
fn usage_count(value : SqliteValue) -> Int64? {
  guard sqlite_value_is_integer(value) else { return None }
  let count = sqlite_integer_value(value)
  if count < 0L {
    None
  } else {
    Some(count)
  }
}

///|
#export_name("clientPrepareNodeSqliteStoreUsage")
pub fn client_prepare_node_sqlite_store_usage(
  database : SqliteDatabase,
) -> (Int64, () -> SqliteUsageOutput) -> SqliteUsageOutput {
  let statement = prepare_usage_read(database, @batch.SQLITE_READ_STORE_USAGE)
  (singleton, fail) => {
    let row = sqlite_store_usage_row(statement, singleton)
    if sqlite_row_missing(row) {
      return sqlite_no_usage()
    }
    guard usage_count(sqlite_usage_column(row, "reservations"))
      is Some(reservations) else {
      return fail()
    }
    let records = sqlite_usage_column(row, "records")
    let payload = sqlite_usage_column(row, "payload_bytes")
    if sqlite_value_is_null(records) && sqlite_value_is_null(payload) {
      return sqlite_store_reservation_count(reservations)
    }
    guard usage_count(records) is Some(records) &&
      usage_count(payload) is Some(payload) else {
      return fail()
    }
    sqlite_store_totals(reservations, records, payload)
  }
}

///|
fn sqlite_read_reserved_amount(
  statement : SqliteStatement,
  namespace_name : String,
  key : String,
) -> SqliteUsageOutput {
  let row = sqlite_point_header(statement, namespace_name, key)
  if sqlite_row_missing(row) {
    return sqlite_no_usage()
  }
  guard usage_count(sqlite_usage_column(row, "reserved_bytes")) is Some(bytes) &&
    usage_count(sqlite_usage_column(row, "reserved_objects")) is Some(objects) else {
    return sqlite_invalid_usage()
  }
  sqlite_reserved_amount(bytes, objects)
}

///|
fn sqlite_read_namespace_usage(
  statement : SqliteStatement,
  namespace_name : String,
) -> SqliteUsageOutput {
  let row = sqlite_namespace_usage_row(statement, namespace_name)
  if sqlite_row_missing(row) {
    return sqlite_no_usage()
  }
  guard usage_count(sqlite_usage_column(row, "reservations")) is Some(count) &&
    usage_count(sqlite_usage_column(row, "reserved_bytes")) is Some(bytes) &&
    usage_count(sqlite_usage_column(row, "reserved_objects")) is Some(objects) else {
    return sqlite_invalid_usage()
  }
  sqlite_namespace_totals(count, bytes, objects)
}

///|
#export_name("clientBindNodeSqliteReservations")
pub fn client_bind_node_sqlite_reservations(
  database : SqliteDatabase,
) -> SqliteReservationAccess {
  let read_reservation = prepare_usage_read(
    database,
    @batch.SQLITE_READ_RESERVATION,
  )
  let read_namespace = prepare_usage_read(
    database,
    @batch.SQLITE_READ_CAPACITY_USAGE,
  )
  let read_store = client_prepare_node_sqlite_store_usage(database)
  let insert_store = sqlite_prepare_record(
    database,
    @batch.SQLITE_INSERT_STORE_USAGE,
  )
  let insert_reservation = sqlite_prepare_record(
    database,
    @batch.SQLITE_INSERT_RESERVATION,
  )
  let replace_reservation = sqlite_prepare_record(
    database,
    @batch.SQLITE_REPLACE_RESERVATION,
  )
  let delete_reservation = sqlite_prepare_record(
    database,
    @batch.SQLITE_DELETE_RESERVATION,
  )
  let insert_namespace = sqlite_prepare_record(
    database,
    @batch.SQLITE_INSERT_CAPACITY_USAGE,
  )
  let replace_namespace = sqlite_prepare_record(
    database,
    @batch.SQLITE_REPLACE_CAPACITY_USAGE,
  )
  let delete_namespace = sqlite_prepare_record(
    database,
    @batch.SQLITE_DELETE_CAPACITY_USAGE,
  )
  let replace_store = sqlite_prepare_record(
    database,
    @batch.SQLITE_REPLACE_STORE_USAGE,
  )
  sqlite_reservation_access(
    (namespace_name, key) => {
      sqlite_read_reserved_amount(read_reservation, namespace_name, key)
    },
    namespace_name => {
      sqlite_read_namespace_usage(read_namespace, namespace_name)
    },
    singleton => read_store(singleton, sqlite_invalid_usage),
    (action, operands) => {
      let statement = match action {
        "insertStore" => insert_store
        "insertReservation" => insert_reservation
        "replaceReservation" => replace_reservation
        "deleteReservation" => delete_reservation
        "insertNamespace" => insert_namespace
        "replaceNamespace" => replace_namespace
        "deleteNamespace" => delete_namespace
        "replaceStore" => replace_store
        _ => abort("invalid SQLite reservation write")
      }
      write_reserved_usage(statement, operands)
    },
    (namespace_name, key, prior, next, maximum, current, fail) => {
      current()
      let previous_usage = sqlite_read_namespace_usage(
        read_namespace, namespace_name,
      )
      let previous = node_namespace_usage_tuple(previous_usage)
      let prior = node_reserved_amount_tuple(prior)
      guard node_reserved_amount_tuple(next) is Some((bytes, objects)) &&
        @arithmetic.journal_reservation_totals_after(
          previous.unwrap_or((0L, 0L, 0L)),
          prior,
          Some((bytes, objects)),
        )
        is Ok(successor) else {
        return fail()
      }
      let namespace_operand = sqlite_text_operand(namespace_name)
      let record = sqlite_text_operand(key)
      let bytes = sqlite_integer_operand(bytes)
      let objects = sqlite_integer_operand(objects)
      match prior {
        None => {
          current()
          let store = read_store(1L, sqlite_invalid_usage)
          guard !sqlite_usage_absent(store) &&
            sqlite_usage_reservations(store) < maximum else {
            return fail()
          }
          let original_count = sqlite_usage_reservations(store)
          let records = sqlite_usage_slot(store, "records")
          let payload = sqlite_usage_slot(store, "payloadBytes")
          current()
          write_reserved_usage(insert_reservation, [
            namespace_operand, record, bytes, objects,
          ])
          current()
          write_reserved_usage(replace_store, [
            sqlite_integer_operand(1L),
            sqlite_integer_operand(original_count),
            records,
            payload,
            sqlite_integer_operand(original_count + 1L),
            records,
            payload,
          ])
        }
        Some((prior_bytes, prior_objects)) => {
          current()
          write_reserved_usage(replace_reservation, [
            namespace_operand,
            record,
            sqlite_integer_operand(prior_bytes),
            sqlite_integer_operand(prior_objects),
            bytes,
            objects,
          ])
        }
      }
      current()
      write_namespace_successor(
        namespace_name, previous, successor, insert_namespace, replace_namespace,
        delete_namespace,
      )
    },
    (namespace_name, previous, next) => {
      guard node_namespace_usage_tuple(next) is Some(successor) else {
        return sqlite_usage_write_refused()
      }
      write_namespace_successor(
        namespace_name,
        node_namespace_usage_tuple(previous),
        successor,
        insert_namespace,
        replace_namespace,
        delete_namespace,
      )
    },
  )
}

///|
fn node_reserved_amount_tuple(value : SqliteUsageOutput) -> (Int64, Int64)? {
  if sqlite_usage_absent(value) {
    None
  } else {
    Some((sqlite_usage_bytes(value), sqlite_usage_objects(value)))
  }
}

///|
fn node_namespace_usage_tuple(
  value : SqliteUsageOutput,
) -> (Int64, Int64, Int64)? {
  if sqlite_usage_absent(value) {
    None
  } else {
    Some(
      (
        sqlite_usage_reservations(value),
        sqlite_usage_bytes(value),
        sqlite_usage_objects(value),
      ),
    )
  }
}

///|
extern "js" fn sqlite_reservation_access(
  reservation : (String, String) -> SqliteUsageOutput,
  namespace_usage : (String) -> SqliteUsageOutput,
  store_usage : (Int64) -> SqliteUsageOutput,
  write : (String, FixedArray[SqliteValue]) -> Unit,
  advance_keyed : (
    String,
    String,
    SqliteUsageOutput,
    SqliteUsageOutput,
    Int64,
    () -> Unit,
    () -> Unit,
  ) -> Unit,
  apply_namespace : (String, SqliteUsageOutput, SqliteUsageOutput) -> Unit,
) -> SqliteReservationAccess = "(reservation, namespaceUsage, storeUsage, write, advanceKeyed, applyNamespace) => ({reservation, namespaceUsage, storeUsage, write, advanceKeyed, applyNamespace})"

///|
extern "js" fn sqlite_usage_absent(value : SqliteUsageOutput) -> Bool = "(value) => value === undefined"

///|
extern "js" fn sqlite_usage_reservations(value : SqliteUsageOutput) -> Int64 = "(value) => value.reservations"

///|
extern "js" fn sqlite_usage_bytes(value : SqliteUsageOutput) -> Int64 = "(value) => value.bytes"

///|
extern "js" fn sqlite_usage_objects(value : SqliteUsageOutput) -> Int64 = "(value) => value.objects"

///|
extern "js" fn sqlite_usage_slot(
  value : SqliteUsageOutput,
  field : String,
) -> SqliteValue = "(value, field) => value[field]"

///|
extern "js" fn sqlite_store_usage_row(
  statement : SqliteStatement,
  singleton : Int64,
) -> SqliteRow = "(statement, singleton) => statement.get(singleton)"

///|
extern "js" fn sqlite_namespace_usage_row(
  statement : SqliteStatement,
  namespace_name : String,
) -> SqliteRow = "(statement, namespace) => statement.get(namespace)"

///|
extern "js" fn sqlite_usage_column(
  row : SqliteRow,
  field : String,
) -> SqliteValue = "(row, field) => row[field]"

///|
extern "js" fn sqlite_no_usage() -> SqliteUsageOutput = "() => undefined"

///|
extern "js" fn sqlite_invalid_usage() -> SqliteUsageOutput = "() => { throw new Error('LocalSqliteUsageUnavailable'); }"

///|
extern "js" fn sqlite_reserved_amount(
  bytes : Int64,
  objects : Int64,
) -> SqliteUsageOutput = "(bytes, objects) => ({bytes, objects})"

///|
extern "js" fn sqlite_namespace_totals(
  reservations : Int64,
  bytes : Int64,
  objects : Int64,
) -> SqliteUsageOutput = "(reservations, bytes, objects) => ({reservations, bytes, objects})"

///|
extern "js" fn sqlite_store_reservation_count(
  reservations : Int64,
) -> SqliteUsageOutput = "(reservations) => ({reservations, records: null, payloadBytes: null})"

///|
extern "js" fn sqlite_store_totals(
  reservations : Int64,
  records : Int64,
  payload_bytes : Int64,
) -> SqliteUsageOutput = "(reservations, records, payloadBytes) => ({reservations, records, payloadBytes})"

///|
extern "js" fn sqlite_reservation_write(
  statement : SqliteStatement,
  operands : FixedArray[SqliteValue],
) -> Int64 =
  #|(statement, operands) => {
  #|  const {changes} = statement.run(...operands);
  #|  return typeof changes === 'number' ? BigInt(changes) : -1n;
  #|}

///|
extern "js" fn sqlite_usage_write_refused() -> Unit =
  #|() => { throw new Error('LocalSqliteRecordWriteNotApplied'); }
