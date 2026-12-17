///|
// Private physical ports borrow the SAME opaque SQLite holder. No raw pointer,
// JSON database identity, permission or independent SQLite library is issued.
#borrow(database)
extern "C" fn legacy_submission_name_install_ffi(
  database : @legacy_handle.LegacyDatabase,
) -> Bool = "actql_native_client_submission_name_install"

///|
#borrow(database)
extern "C" fn legacy_submission_name_schema_ffi(
  database : @legacy_handle.LegacyDatabase,
) -> Int32 = "actql_native_client_submission_name_schema"

///|
#borrow(database)
extern "C" fn legacy_submission_name_census_ffi(
  database : @legacy_handle.LegacyDatabase,
) -> Int64 = "actql_native_client_submission_name_census"

///|
fn install_legacy_submission_names(database : @sqlite.Database) -> Bool {
  guard database.legacy_sqlite_original() is Some(legacy) else { return false }
  legacy_submission_name_install_ffi(legacy)
}

///|
fn observe_legacy_submission_name_schema(database : @sqlite.Database) -> Int32 {
  guard database.legacy_sqlite_original() is Some(legacy) else { return -1 }
  legacy_submission_name_schema_ffi(legacy)
}

///|
fn observe_legacy_submission_name_census(database : @sqlite.Database) -> Int64 {
  guard database.legacy_sqlite_original() is Some(legacy) else { return -1L }
  legacy_submission_name_census_ffi(legacy)
}
