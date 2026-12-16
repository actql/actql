///|
/// Configure the already-selected SQLite connection. The backend supplies the
/// physical statement execution and retains any failed-open custody.
pub fn configure_selected_journal_profile(
  existing : Bool,
  observe : (Bytes, Bytes) -> Bool,
  execute : (Bytes) -> Bool,
) -> Bool {
  @batch.configure_local_sqlite_connection(
    !existing,
    (sql, _, expected) => {
      observe(@utf8.encode(sql + "\u{0}"), @utf8.encode(expected + "\u{0}"))
    },
    sql => execute(@utf8.encode(sql + "\u{0}")),
    foreign_keys_in_sql=true,
  )
}
