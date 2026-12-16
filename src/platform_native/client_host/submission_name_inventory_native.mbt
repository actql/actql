///|
// Private physical ports borrow the SAME opaque SQLite holder. No raw pointer,
// JSON database identity, permission or independent SQLite library is issued.
#borrow(database)
extern "C" fn legacy_submission_name_install_ffi(
  database : @sqlite.LegacyDatabase,
) -> Bool = "actql_native_client_submission_name_install"

///|
#borrow(database)
extern "C" fn legacy_submission_name_schema_ffi(
  database : @sqlite.LegacyDatabase,
) -> Int32 = "actql_native_client_submission_name_schema"

///|
#borrow(database)
extern "C" fn legacy_submission_name_census_ffi(
  database : @sqlite.LegacyDatabase,
) -> Int64 = "actql_native_client_submission_name_census"

///|
let legacy_submitted_name_catalog : LegacySubmittedNameCatalog? = Some({
  install: database => {
    legacy_submission_name_install_ffi(database.legacy_fixture_database())
  },
  schema: database => {
    legacy_submission_name_schema_ffi(database.legacy_fixture_database())
  },
  census: database => {
    legacy_submission_name_census_ffi(database.legacy_fixture_database())
  },
})
