///|
/// Select and verify the live profile of the original Local database. Only
/// a new database can select WAL; a retained database must already use it.
pub fn configure_local_sqlite_connection(
  fresh : Bool,
  observe : (String, String, String) -> Bool,
  execute : (String) -> Bool,
  foreign_keys_in_sql~ : Bool = false,
  exclusive~ : Bool = false,
) -> Bool {
  let synchronous = LOCAL_SQLITE_SYNCHRONOUS.to_string()
  let sync_sql = "PRAGMA main.synchronous = " + synchronous
  let locking_mode = if exclusive {
    "exclusive"
  } else {
    LOCAL_SQLITE_LOCKING_MODE
  }
  observe(
    "PRAGMA main.locking_mode = " + locking_mode,
    "locking_mode",
    locking_mode,
  ) &&
  execute(
    if foreign_keys_in_sql {
      sync_sql + ";PRAGMA foreign_keys=ON"
    } else {
      sync_sql
    },
  ) &&
  observe("PRAGMA main.synchronous", "synchronous", synchronous) &&
  observe(
    if fresh {
      "PRAGMA main.journal_mode = " + LOCAL_SQLITE_JOURNAL_MODE
    } else {
      "PRAGMA main.journal_mode"
    },
    "journal_mode",
    LOCAL_SQLITE_JOURNAL_MODE,
  )
}
