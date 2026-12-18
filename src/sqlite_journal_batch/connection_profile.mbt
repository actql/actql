///|
/// Select and verify the live profile of the original Local database. Only
/// a new database can select WAL; a retained database must already use it.
pub fn configure_local_sqlite_connection(
  fresh : Bool,
  observe : (String, String, String) -> Bool,
  execute : (String) -> Bool,
  foreign_keys_in_sql~ : Bool = false,
) -> Bool {
  let synchronous = LOCAL_SQLITE_SYNCHRONOUS.to_string()
  let sync_sql = "PRAGMA main.synchronous = " + synchronous
  observe(
    "PRAGMA main.locking_mode = " + LOCAL_SQLITE_LOCKING_MODE,
    "locking_mode",
    LOCAL_SQLITE_LOCKING_MODE,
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

///|
/// Compute the original Journal's Pager page bound for SQLite's page geometry.
pub fn local_sqlite_pager_max_pages(
  page_bytes : Int64,
  max_database_bytes : Double,
) -> Int64? {
  guard page_bytes >= 512L &&
    page_bytes <= 65536L &&
    (page_bytes & (page_bytes - 1L)) == 0L else {
    return None
  }
  let pages = (max_database_bytes / page_bytes.to_double()).floor()
  guard pages >= 1.0 && pages <= 4294967294.0 else { return None }
  Some(pages.to_int64())
}

///|
/// A returned page count above the request cannot enforce the selected bound.
pub fn local_sqlite_pager_limit_applied(
  observed : Double,
  requested : Double,
) -> Bool {
  observed >= 1.0 && observed <= requested
}
