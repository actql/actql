///|
/// The configured HTTPS service's original database and inspection ceiling.
/// Retained intents and individual record bodies have separate limits.
pub const CONFIGURED_HTTPS_JOURNAL_STORAGE_BYTES : Int64 = 67108864L

///|
pub fn configured_https_journal_extent_admitted(
  database_bytes : Int64,
  wal_bytes : Int64,
) -> Bool {
  database_bytes >= 0L &&
  database_bytes <= CONFIGURED_HTTPS_JOURNAL_STORAGE_BYTES &&
  wal_bytes >= 0L &&
  wal_bytes <= CONFIGURED_HTTPS_JOURNAL_STORAGE_BYTES - database_bytes
}
