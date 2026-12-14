///|
#export_name("clientInitializeNodeSqliteCatalog")
pub fn client_initialize_node_sqlite_catalog(
  database : SqliteDatabase,
  role : String,
) -> Bool {
  @batch.local_sqlite_catalog(role).initialize(
    () => {
      sqlite_connection_integer_matches(
        sqlite_connection_pragma(
          database, "PRAGMA main.application_id", "application_id",
        ),
        "0",
      )
    },
    sql => !sqlite_catalog_has_first(database, sql),
    sql => sqlite_exec(database, sql),
    application_first=true,
  )
}

///|
#export_name("clientMatchNodeSqliteCatalog")
pub fn client_match_node_sqlite_catalog(
  database : SqliteDatabase,
  role : String,
) -> Bool {
  let catalog = @batch.local_sqlite_catalog(role)
  guard sqlite_connection_integer_matches(
    sqlite_connection_pragma(
      database, "PRAGMA main.application_id", "application_id",
    ),
    catalog.application_id.to_string(),
  ) else {
    return false
  }
  let rows = sqlite_read_catalog(database, catalog.query)
  let mut index = 0
  catalog.matches(
    () => {
      if index == rows.length() {
        101
      } else {
        index += 1
        100
      }
    },
    entry => {
      let row = rows[index - 1]
      sqlite_catalog_row_shape(row) &&
      sqlite_catalog_text(row, 0) == entry.kind &&
      sqlite_catalog_text(row, 1) == entry.name &&
      sqlite_catalog_text(row, 2) == entry.table &&
      sqlite_catalog_text(row, 3) == entry.ddl
    },
  ) ==
  0
}

///|
#external
type SqliteOperandBindings

///|
#export_name("clientBindNodeSqliteNamedArguments")
pub fn client_bind_node_sqlite_named_arguments(
  database : SqliteDatabase,
  bindings : SqliteOperandBindings,
) -> SqliteDatabase {
  sqlite_named_arguments(database, bindings)
}

///|
extern "js" fn sqlite_catalog_has_first(
  database : SqliteDatabase,
  sql : String,
) -> Bool = "(database, sql) => database.prepare(sql).get() !== undefined"

///|
extern "js" fn sqlite_read_catalog(
  database : SqliteDatabase,
  sql : String,
) -> FixedArray[SqliteRow] =
  #|(database, sql) => {
  #|  const statement = database.prepare(sql);
  #|  statement.setReturnArrays(true);
  #|  return statement.all();
  #|}

///|
extern "js" fn sqlite_catalog_row_shape(row : SqliteRow) -> Bool = "(row) => Array.isArray(row) && row.length === 4"

///|
extern "js" fn sqlite_catalog_text(row : SqliteRow, column : Int32) -> String = "(row, column) => row[column]"

///|
extern "js" fn sqlite_named_arguments(
  database : SqliteDatabase,
  bindings : SqliteOperandBindings,
) -> SqliteDatabase =
  #|(database, bindings) => ({
  #|  prepare(sql) {
  #|    const statement = database.prepare(sql);
  #|    const {get, setReadBigInts} = statement;
  #|    return {
  #|      get(...values) { return Reflect.apply(get, statement, bindings(sql, values)); },
  #|      setReadBigInts(enabled) { Reflect.apply(setReadBigInts, statement, [enabled]); },
  #|    };
  #|  },
  #|})
