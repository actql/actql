///|
/// Exact file identity supplied by the admitted physical adapter.
#derive(Eq)
pub(all) struct ClientJournalPhysicalDatabaseIdentity {
  device : UInt64
  inode : UInt64
}

///|
/// The existing Store adapter binds one token per admitted physical open.
struct ClientJournalPhysicalConnection {
  database : ClientJournalPhysicalDatabaseIdentity
}

///|
/// A connection-local SQLite mark sampled from the original transaction.
struct ClientJournalPhysicalReadStamp {
  connection : ClientJournalPhysicalConnection
  data_version : UInt32
}

///|
pub fn bind_client_journal_physical_connection(
  database : ClientJournalPhysicalDatabaseIdentity,
) -> ClientJournalPhysicalConnection {
  { database, }
}

///|
/// SQLite exposes the pager's unsigned 32-bit bits through a signed SQL
/// integer. Reject values outside that representation before converting.
pub fn client_journal_physical_data_version(raw : Int64) -> UInt32? {
  if raw < -2147483648L || raw > 2147483647L {
    None
  } else {
    Some(raw.reinterpret_as_uint64().to_uint())
  }
}

///|
/// The adapter checks the original connection and database path, then samples
/// main.data_version as the first read of the same physical transaction.
/// A read error or a changed file cannot produce a usable stamp.
pub fn ClientJournalPhysicalConnection::observe_read_stamp(
  self : ClientJournalPhysicalConnection,
  actual : ClientJournalPhysicalDatabaseIdentity,
  data_version : UInt32,
) -> ClientJournalPhysicalReadStamp? {
  if self.database != actual {
    None
  } else {
    Some({ connection: self, data_version, })
  }
}

///|
/// Compare the physical marks only. Common also tracks confirmed writes
/// from this connection. A match alone does not establish current authority,
/// return acknowledgment or validity outside the observed transaction.
pub fn ClientJournalPhysicalReadStamp::same_physical_mark(
  self : ClientJournalPhysicalReadStamp,
  other : ClientJournalPhysicalReadStamp,
) -> Bool {
  physical_equal(self.connection, other.connection) &&
  self.data_version == other.data_version
}

///|
/// The unsigned physical value used by the existing read counters.
pub fn ClientJournalPhysicalReadStamp::data_version(
  self : ClientJournalPhysicalReadStamp,
) -> UInt32 {
  self.data_version
}
