///|
/// A private nominal child of the SAME fenced Database. No wire scalar can
/// construct it. Pending acquisition and failed stop retain this exact child;
/// physical cleanup is distinct from completion of an observation.
struct NativeLookupRead {
  database : Database
  mut legacy_generation : Int64
  mut ready : Bool
  mut retired : Bool
  mut completed : Bool
}

///|
/// Allocate custody before the first foreign read-start operation. Claiming
/// requires the actual original fenced connection to be physically NoActive.
/// A pending result MUST be retained for cleanup; it cannot repeat acquisition.
pub fn Database::prepare_lookup_read(
  self : Database,
) -> Result[NativeLookupReadAcquisition, NativeSqliteIssue] {
  let child : NativeLookupRead = {
    database: self,
    legacy_generation: 0L,
    ready: false,
    retired: false,
    completed: false,
  }
  if self is Pinned(journal) {
    guard journal.fenced &&
      !journal.lookup_active &&
      (journal.connection.transaction_active)() is Ok(false) else {
      return Err(
        Physical("original fenced Database cannot lend a read snapshot"),
      )
    }
    journal.lookup_active = true
    let begun = (journal.connection.transaction_step)(@host.BeginDeferred)
    match (begun.result, begun.state) {
      (Ok(_), Some(Ok(@host.ActiveTransaction))) => {
        child.ready = true
        return Ok(ReadyLookupRead(child))
      }
      (Err(failure), _) => return Ok(PendingLookupRead(child, failure.cause))
      _ =>
        return Ok(
          PendingLookupRead(child, Physical("lookup Read did not begin")),
        )
    }
  }
  child.start_legacy_lookup(generation => child.legacy_generation = generation)
}

///|
/// Nominal connection identity, not a path/generation scalar supplied by Python.
pub fn Database::owns_lookup_read(
  self : Database,
  child : NativeLookupRead,
) -> Bool {
  physical_equal(self, child.database)
}

///|
pub fn NativeLookupRead::require_current(
  self : NativeLookupRead,
) -> Result[Unit, NativeSqliteIssue] {
  let current = self.database.with_original_store_sql(true, fn() {
    self.require_current_in_original_sql()
  })
  if current is Err(_) {
    self.ready = false
  }
  current
}

///|
fn NativeLookupRead::require_current_in_original_sql(
  self : NativeLookupRead,
) -> Result[Unit, NativeSqliteIssue] {
  if self.database is Pinned(journal) {
    guard self.ready &&
      !self.retired &&
      journal.lookup_active &&
      (journal.connection.transaction_active)() is Ok(true) else {
      self.ready = false
      return Err(Physical("original read snapshot is not current"))
    }
    return Ok(())
  }
  if !self.ready ||
    self.retired ||
    !self.legacy_lookup_current(self.legacy_generation) {
    self.ready = false
    Err(Physical("original read snapshot is not current"))
  } else {
    Ok(())
  }
}

///|
/// Only this read child's physical stop can complete its observation. Neither
/// success nor retry_cleanup acknowledges the older uncertain COMMIT.
pub fn NativeLookupRead::finish(
  self : NativeLookupRead,
) -> Result[Unit, NativeSqliteIssue] {
  if self.completed {
    return Ok(())
  }
  let finished = self.database.with_original_store_sql(true, fn() {
    self
    .require_current_in_original_sql()
    .bind(_ => self.stop_read_snapshot())
    .bind(_ => {
      if self.database is Pinned(_) {
        return Ok(())
      }
      if !self.legacy_lookup_stopped_current(self.legacy_generation) {
        return Err(
          Physical("read snapshot stopped without a current observation"),
        )
      }
      Ok(())
    })
  })
  if finished is Err(_) {
    self.ready = false
  }
  finished.map(_ => self.completed = true)
}

///|
/// Drain/inspect the SAME start/stop attempt. No re-BEGIN or lost-stop resend.
/// This returns cleanup ACK only; a failed observation stays incomplete.
pub fn NativeLookupRead::retry_cleanup(
  self : NativeLookupRead,
) -> Result[Unit, NativeSqliteIssue] {
  if self.retired {
    return Ok(())
  }
  self.database.with_original_store_sql(true, fn() { self.stop_read_snapshot() })
}

///|
fn NativeLookupRead::stop_read_snapshot(
  self : NativeLookupRead,
) -> Result[Unit, NativeSqliteIssue] {
  self.ready = false
  if self.database is Pinned(journal) {
    guard journal.lookup_active else {
      return Err(Physical("original read snapshot is not current"))
    }
    match (journal.connection.transaction_active)() {
      Err(issue) => return Err(issue)
      Ok(false) => ()
      Ok(true) => {
        let stopped = (journal.connection.transaction_step)(@host.Rollback)
        match stopped.state {
          Some(Ok(@host.NoActiveTransaction)) => {
            journal.lookup_active = false
            self.retired = true
            return stopped.result.map_err(failure => failure.cause)
          }
          _ =>
            return stopped.result
              .map_err(failure => failure.cause)
              .bind(_ => Err(Physical("original read snapshot remains active")))
        }
      }
    }
    journal.lookup_active = false
    self.retired = true
    return Ok(())
  }
  self.stop_legacy_lookup(self.legacy_generation)
}

///|
/// Closed bounded observation on this original read child; no mutation port.
pub fn NativeLookupRead::read_with_body_limit(
  self : NativeLookupRead,
  scope : String,
  key : String,
  max_body_bytes : Int64,
) -> Result[NativeJournalValue, NativeSqliteIssue] {
  match self.require_current() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let result = self.database.read_with_body_limit(scope, key, max_body_bytes)
  match self.require_current() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  result
}

///|
/// Compare one retained successor on this snapshot. The pinned Journal
/// compares the known bytes in SQLite without copying the durable row.
pub fn NativeLookupRead::matches_exact_record(
  self : NativeLookupRead,
  scope : String,
  key : String,
  revision : Int64,
  body : Bytes,
) -> Result[Bool, NativeSqliteIssue] {
  if self.database is Pinned(journal) {
    return self
      .require_current()
      .bind(_ => {
        let matched = (journal.connection.match_exact_rows)([
          { namespace_name: scope, row: { key, revision, body, }, },
        ])
        self.require_current().bind(_ => matched)
      })
  }
  match self.read_with_body_limit(scope, key, body.length().to_int64()) {
    Ok(row) => Ok(row.revision == revision && row.body == body)
    Err(NotFound | Collision | BodyTooLarge) => Ok(false)
    Err(issue) => Err(issue)
  }
}

///|
/// Closed bounded observation on this original read child; no mutation port.
pub fn NativeLookupRead::scan_after_with_body_limit(
  self : NativeLookupRead,
  scope : String,
  after_key : String,
  max_body_bytes : Int64,
) -> Result[NativeJournalEntry, NativeSqliteIssue] {
  match self.require_current() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let result = self.database.scan_after_with_body_limit(
    scope, after_key, max_body_bytes,
  )
  match self.require_current() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  result
}

///|
/// Closed bounded observation on this original read child; no mutation port.
pub fn NativeLookupRead::read_header(
  self : NativeLookupRead,
  scope : String,
  key : String,
) -> Result[NativeJournalHeader, NativeSqliteIssue] {
  match self.require_current() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let result = self.database.read_header(scope, key)
  match self.require_current() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  result
}

///|
/// Closed bounded observation on this original read child; no mutation port.
pub fn NativeLookupRead::read_capacity(
  self : NativeLookupRead,
  scope : String,
  key : String,
) -> Result[NativeCapacityUsage, NativeSqliteIssue] {
  match self.require_current() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let result = self.database.read_capacity(scope, key)
  match self.require_current() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  result
}

///|
/// Closed bounded observation on this original read child; no mutation port.
pub fn NativeLookupRead::capacity_usage(
  self : NativeLookupRead,
  scope : String,
) -> Result[NativeCapacityUsage, NativeSqliteIssue] {
  match self.require_current() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let result = self.database.capacity_usage(scope)
  match self.require_current() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  result
}

///|
/// Closed bounded observation on this original read child; no mutation port.
pub fn NativeLookupRead::database_usage(
  self : NativeLookupRead,
) -> Result[NativeDatabaseUsage, NativeSqliteIssue] {
  match self.require_current() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let result = self.database.database_usage()
  match self.require_current() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  result
}
