///|
fn Database::run_local_catalog(
  self : Database,
  role : Int32,
  first : Bool,
) -> Int32 {
  guard catalog_begin_ffi(self.legacy_handle(), role, first) else { return 5 }
  let catalog = @batch.local_sqlite_catalog(
    if role == 0 {
      "combined"
    } else {
      "publication"
    },
  )
  let status = if first {
    let mut code = 0
    ignore(
      catalog.initialize(
        () => {
          code = catalog_application_id_ffi(self.legacy_handle(), b"0\x00")
          code == 0
        },
        sql => {
          code = self.query_local_catalog(sql, () => {
            match catalog_step_ffi(self.legacy_handle()) {
              100 => 20
              101 => 0
              status => status
            }
          })
          code == 0
        },
        sql => {
          code = catalog_exec_ffi(
            self.legacy_handle(),
            @utf8.encode(sql + "\u{0}"),
          )
          code == 0
        },
        application_first=false,
      ),
    )
    code
  } else {
    let code = catalog_application_id_ffi(
      self.legacy_handle(),
      @utf8.encode(catalog.application_id.to_string() + "\u{0}"),
    )
    if code != 0 {
      code
    } else {
      self.query_local_catalog(catalog.query, () => {
        catalog.matches(() => catalog_step_ffi(self.legacy_handle()), entry => {
          self.matches_catalog_column(0, entry.kind) &&
          self.matches_catalog_column(1, entry.name) &&
          self.matches_catalog_column(2, entry.table) &&
          self.matches_catalog_column(3, entry.ddl)
        })
      })
    }
  }
  catalog_finish_ffi(self.legacy_handle(), status, first, role)
}

///|
fn Database::query_local_catalog(
  self : Database,
  sql : String,
  inspect : () -> Int32,
) -> Int32 {
  let prepared = catalog_prepare_ffi(
    self.legacy_handle(),
    @utf8.encode(sql + "\u{0}"),
  )
  guard prepared == 0 else { return prepared }
  let result = inspect()
  let finished = catalog_finalize_ffi(self.legacy_handle())
  if result == 0 {
    finished
  } else {
    result
  }
}

///|
fn Database::matches_catalog_column(
  self : Database,
  column : Int32,
  expected : String,
) -> Bool {
  catalog_column_matches_ffi(
    self.legacy_handle(),
    column,
    @utf8.encode(expected + "\u{0}"),
  )
}

///|
#borrow(database)
extern "C" fn catalog_begin_ffi(
  database : LegacyDatabase,
  role : Int32,
  first : Bool,
) -> Bool = "actql_native_sqlite_catalog_begin"

///|
#borrow(database, expected)
extern "C" fn catalog_application_id_ffi(
  database : LegacyDatabase,
  expected : Bytes,
) -> Int32 = "actql_native_sqlite_catalog_application_id"

///|
#borrow(database, sql)
extern "C" fn catalog_prepare_ffi(
  database : LegacyDatabase,
  sql : Bytes,
) -> Int32 = "actql_native_sqlite_catalog_prepare"

///|
#borrow(database)
extern "C" fn catalog_step_ffi(database : LegacyDatabase) -> Int32 = "actql_native_sqlite_catalog_step"

///|
#borrow(database, expected)
extern "C" fn catalog_column_matches_ffi(
  database : LegacyDatabase,
  column : Int32,
  expected : Bytes,
) -> Bool = "actql_native_sqlite_catalog_column_matches"

///|
#borrow(database)
extern "C" fn catalog_finalize_ffi(database : LegacyDatabase) -> Int32 = "actql_native_sqlite_catalog_finalize"

///|
#borrow(database, sql)
extern "C" fn catalog_exec_ffi(database : LegacyDatabase, sql : Bytes) -> Int32 = "actql_native_sqlite_catalog_exec"

///|
#borrow(database)
extern "C" fn catalog_finish_ffi(
  database : LegacyDatabase,
  status : Int32,
  first : Bool,
  role : Int32,
) -> Int32 = "actql_native_sqlite_catalog_finish"
