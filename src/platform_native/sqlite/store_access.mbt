///|
/// The opened Store operation lends this view without lending entry or return.
struct NativeStoreRead(Database)

///|
/// An opened Store operation that can also change rows.
struct NativeStoreWrite(Database)

///|
pub fn NativeStoreWrite::read_access(
  self : NativeStoreWrite,
) -> NativeStoreRead {
  NativeStoreRead(self.0)
}

///|
/// Observe the same pinned connection's confirmed Write without issuing SQL.
pub fn NativeStoreWrite::pinned_write_current(
  self : NativeStoreWrite,
) -> Result[Bool, NativeSqliteIssue] {
  guard self.0 is Pinned(journal) && !journal.fenced else { return Ok(false) }
  (journal.connection.write_active)()
}

///|
/// Enter the selected original Store operation before lending its rows.
/// A standalone Store already owns its connection. The Store owner remains
/// responsible for returning the original and retaining a failed return.
pub fn Database::enter_store_operation(
  self : Database,
  original : NativeStoreOperationOriginal?,
  cleanup_work~ : Bool = false,
  final_close~ : Bool = false,
) -> Result[NativeStoreWrite, NativeSqliteIssue] {
  if original is Some(original) {
    let entered = if final_close {
      original.enter_cleanup()
    } else if cleanup_work {
      original.enter_cleanup_work()
    } else {
      original.enter_store()
    }
    match entered {
      Err(issue) => return Err(issue)
      Ok(_) => ()
    }
  }
  Ok(NativeStoreWrite(self))
}

///|
/// Observe whether SQLite has entered the caller's original transaction.
/// A loan may exist before BEGIN or after its physical return.
pub fn NativeStoreRead::transaction_active(
  self : NativeStoreRead,
) -> Result[Bool, NativeSqliteIssue] {
  self.0.transaction_state().map(state => state is ActiveSqliteTransaction)
}

///|
pub fn NativeStoreRead::read(
  self : NativeStoreRead,
  scope : String,
  key : String,
) -> Result[NativeJournalValue, NativeSqliteIssue] {
  self.0.read(scope, key)
}

///|
pub fn NativeStoreRead::read_header(
  self : NativeStoreRead,
  scope : String,
  key : String,
) -> Result[NativeJournalHeader, NativeSqliteIssue] {
  self.0.read_header(scope, key)
}

///|
pub fn NativeStoreRead::read_with_body_limit(
  self : NativeStoreRead,
  scope : String,
  key : String,
  max_body_bytes : Int64,
) -> Result[NativeJournalValue, NativeSqliteIssue] {
  self.0.read_with_body_limit(scope, key, max_body_bytes)
}

///|
pub fn NativeStoreRead::scan_after(
  self : NativeStoreRead,
  scope : String,
  after_key : String,
) -> Result[NativeJournalEntry, NativeSqliteIssue] {
  self.0.scan_after(scope, after_key)
}

///|
pub fn NativeStoreRead::observe_body_extent(
  self : NativeStoreRead,
  scope : String,
  key : String,
) -> Result[NativeJournalHeader, NativeSqliteIssue] {
  self.0.observe_body_extent(scope, key)
}

///|
pub fn NativeStoreRead::observe_scan_body_extent(
  self : NativeStoreRead,
  scope : String,
  after : String,
) -> Result[(String, NativeJournalHeader), NativeSqliteIssue] {
  self.0.observe_scan_body_extent(scope, after)
}

///|
/// Check the selected Store's reservation keys without reading their bodies.
pub fn NativeStoreRead::has_reservation_in_range(
  self : NativeStoreRead,
  scope : String,
  lower : String,
  upper : String,
) -> Result[Bool, NativeSqliteIssue] {
  guard valid_name(@utf8.encode(scope)) &&
    valid_name(@utf8.encode(lower)) &&
    valid_name(@utf8.encode(upper)) else {
    return Err(InvalidName)
  }
  guard self.0 is Pinned(journal) else { return Err(UnsupportedTarget) }
  self.0.with_original_store_sql(true, () => {
    (journal.connection.has_reservation_in_range)(scope, lower, upper)
  })
}

///|
pub fn NativeStoreRead::read_exact_body_extent(
  self : NativeStoreRead,
  scope : String,
  key : String,
  original : NativeJournalHeader,
) -> Result[NativeJournalValue, NativeSqliteIssue] {
  self.0.read_exact_body_extent(scope, key, original)
}

///|
pub fn NativeStoreRead::read_capacity(
  self : NativeStoreRead,
  scope : String,
  key : String,
) -> Result[NativeCapacityUsage, NativeSqliteIssue] {
  self.0.read_capacity(scope, key)
}

///|
pub fn NativeStoreRead::capacity_usage(
  self : NativeStoreRead,
  scope : String,
) -> Result[NativeCapacityUsage, NativeSqliteIssue] {
  self.0.capacity_usage(scope)
}

///|
pub fn NativeStoreRead::publication_read_evidence_scope_usage(
  self : NativeStoreRead,
  scope_cid : String,
  max_entries : Int64,
  max_body_bytes : Int64,
) -> Result[(Int64, Int64), NativeSqliteIssue] {
  self.0.publication_read_evidence_scope_usage(
    scope_cid, max_entries, max_body_bytes,
  )
}

///|
pub fn NativeStoreRead::read_data_version(
  self : NativeStoreRead,
) -> Result[(Int64, Int64), NativeSqliteIssue] {
  self.0.read_data_version()
}

///|
pub fn NativeStoreWrite::insert(
  self : NativeStoreWrite,
  scope : String,
  key : String,
  body : Bytes,
) -> Result[Int64, NativeSqliteIssue] {
  self.0.insert(scope, key, body)
}

///|
pub fn NativeStoreWrite::insert_with_body_extent(
  self : NativeStoreWrite,
  scope : String,
  key : String,
  body : Bytes,
  max_body_bytes : Int64,
) -> Result[Int64, NativeSqliteIssue] {
  self.0.insert_with_body_extent(scope, key, body, max_body_bytes)
}

///|
/// Insert cleanup evidence through the same bound original operation.
pub fn NativeStoreWrite::insert_original_store_cleanup(
  self : NativeStoreWrite,
  original : NativeStoreOperationOriginal,
  scope : String,
  key : String,
  body : Bytes,
) -> Result[Int64, NativeSqliteIssue] {
  self.0.insert_original_store_cleanup(original, scope, key, body)
}

///|
pub fn NativeStoreWrite::compare_exchange(
  self : NativeStoreWrite,
  scope : String,
  key : String,
  expected_revision : Int64,
  body : Bytes,
) -> Result[Int64, NativeSqliteIssue] {
  self.0.compare_exchange(scope, key, expected_revision, body)
}

///|
pub fn NativeStoreWrite::remove_exact(
  self : NativeStoreWrite,
  scope : String,
  key : String,
  expected_revision : Int64,
  body : Bytes,
) -> Result[Unit, NativeSqliteIssue] {
  self.0.remove_exact(scope, key, expected_revision, body)
}

///|
/// Remove an already-backed body by exact revision and bytes in the original
/// Write. The owner backs these bytes and SQLite's transient binding.
pub fn NativeStoreWrite::remove_exact_with_body_extent(
  self : NativeStoreWrite,
  scope : String,
  key : String,
  expected_revision : Int64,
  body : Bytes,
  body_extent : Int64,
) -> Result[Unit, NativeSqliteIssue] {
  guard body_extent == body.length().to_int64() else {
    return Err(InvalidLimit)
  }
  self.0.remove_exact_record(
    scope,
    key,
    expected_revision,
    body,
    Some(body_extent),
  )
}

///|
pub fn NativeStoreWrite::reserve_capacity(
  self : NativeStoreWrite,
  scope : String,
  key : String,
  reserved_bytes : Int64,
  reserved_objects : Int64,
  max_bytes : Int64,
  max_objects : Int64,
) -> Result[Bool, NativeSqliteIssue] {
  self.0.reserve_capacity(
    scope, key, reserved_bytes, reserved_objects, max_bytes, max_objects,
  )
}

///|
pub fn NativeStoreWrite::reserve_capacity_in_transaction(
  self : NativeStoreWrite,
  scope : String,
  key : String,
  reserved_bytes : Int64,
  reserved_objects : Int64,
  max_bytes : Int64,
  max_objects : Int64,
) -> Result[Bool, NativeSqliteIssue] {
  self.0.reserve_capacity_in_transaction(
    scope, key, reserved_bytes, reserved_objects, max_bytes, max_objects,
  )
}

///|
pub fn NativeStoreWrite::release_capacity(
  self : NativeStoreWrite,
  scope : String,
  key : String,
  reserved_bytes : Int64,
  reserved_objects : Int64,
) -> Result[Bool, NativeSqliteIssue] {
  self.0.release_capacity(scope, key, reserved_bytes, reserved_objects)
}

///|
pub fn NativeStoreWrite::release_capacity_in_transaction(
  self : NativeStoreWrite,
  scope : String,
  key : String,
  reserved_bytes : Int64,
  reserved_objects : Int64,
) -> Result[Bool, NativeSqliteIssue] {
  self.0.release_capacity_in_transaction(
    scope, key, reserved_bytes, reserved_objects,
  )
}

///|
pub fn NativeStoreRead::matches_original_store_operation(
  self : NativeStoreRead,
  original : NativeStoreOperationOriginal,
) -> Bool {
  self.0.matches_original_store_operation(original)
}

///|
pub fn NativeStoreRead::belongs_to(self : Self, database : Database) -> Bool {
  physical_equal(self.0, database)
}
