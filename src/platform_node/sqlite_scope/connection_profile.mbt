///|
#export_name("clientConfigureNodeLocalSqlite")
pub fn client_configure_node_local_sqlite(
  database : SqliteDatabase,
  fresh : Bool,
) -> Bool {
  @batch.configure_local_sqlite_connection(
    fresh,
    (sql, column, expected) => {
      let row = sqlite_connection_pragma(database, sql, column)
      if column == "synchronous" {
        sqlite_connection_integer_matches(row, expected)
      } else {
        sqlite_value_is_text(row) && sqlite_text_value(row) == expected
      }
    },
    sql => sqlite_exec(database, sql),
  )
}

///|
extern "js" fn sqlite_connection_pragma(
  database : SqliteDatabase,
  sql : String,
  column : String,
) -> SqliteValue = "(database, sql, column) => database.prepare(sql).get()?.[column]"

///|
extern "js" fn sqlite_connection_integer_matches(
  value : SqliteValue,
  expected : String,
) -> Bool = "(value, expected) => typeof value === 'number' && String(value) === expected"

///|
/// The Node journal has a connection-local Pager ceiling in addition to the
/// storage owner's original shared-WAL admission.
#export_name("clientNodeJournalGeometry")
pub fn client_node_journal_geometry(
  database : SqliteDatabase,
  max_database_bytes : Double,
  configure_wal : (Int32) -> Unit,
  fail : () -> NodeJournalGeometry,
) -> NodeJournalGeometry {
  let page = sqlite_safe_integer(
    sqlite_connection_pragma(database, "PRAGMA page_size", "page_size"),
  )
  guard page >= 512.0 && page <= 65536.0 else { return fail() }
  let page = page.to_int()
  guard (page & (page - 1)) == 0 else { return fail() }
  let pages = (max_database_bytes / page.to_double()).floor()
  guard pages >= 1.0 && pages <= 4294967294.0 else { return fail() }
  configure_wal(page)
  sqlite_geometry(page, pages)
}

///|
#export_name("clientNodeSelectJournalTemporaryStorage")
pub fn client_node_select_journal_temporary_storage(
  database : SqliteDatabase,
) -> Bool {
  sqlite_connection_integer_matches(
    sqlite_connection_pragma(
      database, "SELECT sqlite_compileoption_used('TEMP_STORE=1') AS supported",
      "supported",
    ),
    "1",
  ) &&
  sqlite_exec(database, "PRAGMA temp_store = MEMORY") &&
  sqlite_connection_integer_matches(
    sqlite_connection_pragma(database, "PRAGMA temp_store", "temp_store"),
    "2",
  )
}

///|
#export_name("clientNodeBoundJournalPages")
pub fn client_node_bound_journal_pages(
  database : SqliteDatabase,
  pages : Double,
) -> Bool {
  let observed = sqlite_safe_integer(
    sqlite_connection_pragma(
      database,
      "PRAGMA max_page_count = " + sqlite_number_string(pages),
      "max_page_count",
    ),
  )
  observed >= 1.0 && observed <= pages
}

///|
#export_name("clientNodeConfigureObservationBusyTimeout")
pub fn client_node_configure_observation_busy_timeout(
  database : SqliteDatabase,
) -> Unit {
  ignore(sqlite_exec(database, "PRAGMA busy_timeout = 0"))
}

///|
#export_name("clientCreateNodeJournalDatabase")
pub fn client_create_node_journal_database(
  path : String,
  closed_options : Bool,
  primary : Bool,
) -> SqliteDatabase {
  if primary {
    sqlite_create_closed_primary(path, closed_options)
  } else {
    sqlite_create_closed_observation(path, closed_options)
  }
}

///|
#external
type NodeJournalGeometry

///|
extern "js" fn sqlite_geometry(
  page : Int32,
  pages : Double,
) -> NodeJournalGeometry = "(page, pages) => ({page, pages})"

///|
extern "js" fn sqlite_safe_integer(value : SqliteValue) -> Double = "(value) => Number.isSafeInteger(value) ? value : NaN"

///|
extern "js" fn sqlite_number_string(value : Double) -> String = "(value) => String(value)"

///|
extern "js" fn sqlite_create_closed_primary(
  path : String,
  closed_options : Bool,
) -> SqliteDatabase =
  #|(path, closed) => {
  #|  const {DatabaseSync} = process.getBuiltinModule('node:sqlite');
  #|  return new DatabaseSync(path, closed
  #|    ? {__proto__: null, open: false, readOnly: false, enableForeignKeyConstraints: true}
  #|    : {open: false, readOnly: false, enableForeignKeyConstraints: true});
  #|}

///|
extern "js" fn sqlite_create_closed_observation(
  path : String,
  closed_options : Bool,
) -> SqliteDatabase =
  #|(path, closed) => {
  #|  const {DatabaseSync} = process.getBuiltinModule('node:sqlite');
  #|  return new DatabaseSync(path, closed ? {__proto__: null, open: false} : {open: false});
  #|}
