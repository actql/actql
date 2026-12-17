///|
#borrow(database, receiver)
extern "C" fn legacy_journal_database_matches_store_receiver_ffi(
  database : @legacy_handle.LegacyDatabase,
  receiver : NativeLocalStoreOperationReceiver,
) -> Bool = "actql_native_sqlite_database_matches_store_receiver"

///|
let legacy_journal_receiver_matches : ((
  @sqlite.Database,
  NativeLocalStoreOperationReceiver,
) -> Bool)? = Some((database, receiver) => {
  database.legacy_sqlite_original() is Some(legacy) &&
  legacy_journal_database_matches_store_receiver_ffi(legacy, receiver)
})
