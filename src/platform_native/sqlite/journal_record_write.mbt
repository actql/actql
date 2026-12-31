///|
fn Database::write_record(
  self : Database,
  namespace_name : String,
  key : String,
  body : Bytes,
  mutation : @batch.RecordMutation,
  extent : Int64?,
) -> Result[Int64, NativeSqliteIssue] {
  if self is Pinned(journal) {
    guard valid_name(@utf8.encode(namespace_name)) &&
      valid_name(@utf8.encode(key)) else {
      return Err(InvalidName)
    }
    if journal.fenced {
      return Err(Physical("Local Journal transaction is fenced"))
    }
    journal.note_mutation_attempt()
    let result = (journal.connection.mutate_record)(
      mutation,
      { namespace_name, key, },
      body,
      extent.unwrap_or(journal.max_body_bytes),
    )
    if result is Ok(_) &&
      mutation is @batch.ReplaceRecord(_) &&
      @host.client_journal_snapshot_invalidation(Some(namespace_name))
      is @host.EpochCustodyRow &&
      key == "authority" &&
      journal.mutation_attempt < 9223372036854775807L {
      journal.acknowledged_epoch_updates = Some(
        journal.acknowledged_epoch_updates.unwrap_or(0L) + 1L,
      )
    }
    return result
  }
  self.legacy_write_record(namespace_name, key, body, mutation, extent)
}

///|
pub fn Database::insert(
  self : Database,
  scope : String,
  key : String,
  body : Bytes,
) -> Result[Int64, NativeSqliteIssue] {
  self.with_original_store_sql(false, () => {
    self.insert_in_scope(scope, key, body)
  })
}

///|
fn Database::insert_in_scope(
  self : Database,
  scope : String,
  key : String,
  body : Bytes,
) -> Result[Int64, NativeSqliteIssue] {
  self.write_record(scope, key, body, @batch.InsertRecord, None)
}

///|
/// Advance the exact original row to the revision selected by the shared
/// Journal plan. This never begins or acknowledges the caller's Write.
pub fn Database::replace_pinned_journal_exact_record(
  self : Self,
  replacement : @host.ClientJournalPhysicalExactReplacement,
  body_extent~ : Int64? = None,
) -> Result[Unit, NativeSqliteIssue] {
  guard self is Pinned(journal) else { return Err(UnsupportedTarget) }
  guard valid_name(@utf8.encode(replacement.original.namespace_name)) &&
    valid_name(@utf8.encode(replacement.original.row.key)) else {
    return Err(InvalidName)
  }
  if journal.fenced {
    return Err(Physical("Local Journal transaction is fenced"))
  }
  guard body_extent is None ||
    body_extent == Some(replacement.body.length().to_int64()) else {
    return Err(InvalidLimit)
  }
  journal.note_mutation_attempt()
  (journal.connection.replace_exact_record)(
    replacement,
    body_extent.unwrap_or(journal.max_body_bytes),
  )
}

///|
pub fn Database::compare_exchange(
  self : Database,
  scope : String,
  key : String,
  expected_revision : Int64,
  body : Bytes,
) -> Result[Int64, NativeSqliteIssue] {
  self.with_original_store_sql(true, () => {
    if expected_revision < 0L {
      guard valid_name(@utf8.encode(scope)) && valid_name(@utf8.encode(key)) else {
        return Err(InvalidName)
      }
      return Err(Collision)
    }
    self.write_record(
      scope,
      key,
      body,
      @batch.ReplaceRecord(expected_revision),
      None,
    )
  })
}

///|
/// Accept a replacement only at the next revision, and a collision only when
/// the exact replacement is already present. The caller owns its transaction
/// and still has to confirm COMMIT before publishing a transition.
pub fn Database::compare_exchange_or_exact_replay(
  self : Database,
  scope : String,
  key : String,
  expected_revision : Int64,
  body : Bytes,
) -> Result[Bool, NativeSqliteIssue] {
  match self.compare_exchange(scope, key, expected_revision, body) {
    Ok(revision) => Ok(revision == expected_revision + 1L)
    Err(Collision) =>
      self
      .read(scope, key)
      .map(value => {
        value.revision == expected_revision + 1L && value.body == body
      })
    Err(issue) => Err(issue)
  }
}

///|
/// Remove the exact original row in the caller's own active Write, without
/// acknowledging its COMMIT or changing its reservation.
pub fn Database::remove_exact(
  self : Database,
  scope : String,
  key : String,
  expected_revision : Int64,
  expected_body : Bytes,
  body_extent~ : Int64? = None,
) -> Result[Unit, NativeSqliteIssue] {
  guard body_extent is None ||
    body_extent == Some(expected_body.length().to_int64()) else {
    return Err(InvalidLimit)
  }
  self.remove_exact_record(
    scope, key, expected_revision, expected_body, body_extent,
  )
}

///|
fn Database::remove_exact_record(
  self : Database,
  scope : String,
  key : String,
  expected_revision : Int64,
  expected_body : Bytes,
  extent : Int64?,
) -> Result[Unit, NativeSqliteIssue] {
  self.with_original_store_sql(true, () => {
    if expected_revision < 0L {
      guard valid_name(@utf8.encode(scope)) && valid_name(@utf8.encode(key)) else {
        return Err(InvalidName)
      }
      return Err(Collision)
    }
    self
    .write_record(
      scope,
      key,
      expected_body,
      @batch.RemoveRecord(expected_revision),
      extent,
    )
    .map(_ => ())
  })
}

///|
/// The enclosing original Owner has already backed these exact Bytes and
/// SQLite's transient binding. The extent is checked against the actual input;
/// it grants no capacity, changes no default ceiling and acknowledges no COMMIT.
pub fn Database::insert_with_body_extent(
  self : Database,
  scope : String,
  key : String,
  body : Bytes,
  body_extent : Int64,
) -> Result[Int64, NativeSqliteIssue] {
  if body_extent < 0L || body_extent != body.length().to_int64() {
    return Err(InvalidLimit)
  }
  self.with_original_store_sql(false, () => {
    self.write_record(scope, key, body, @batch.InsertRecord, Some(body_extent))
  })
}

///|
/// Same original revision CAS, with one already-backed input extent. This
/// leaves the Database ceiling and every other caller's admission unchanged.
pub fn Database::compare_exchange_with_body_extent(
  self : Database,
  scope : String,
  key : String,
  revision : Int64,
  body : Bytes,
  body_extent : Int64,
) -> Result[Int64, NativeSqliteIssue] {
  if body_extent < 0L || body_extent != body.length().to_int64() {
    return Err(InvalidLimit)
  }
  if revision < 0L {
    return Err(Collision)
  }
  self.with_original_store_sql(true, () => {
    self.write_record(
      scope,
      key,
      body,
      @batch.ReplaceRecord(revision),
      Some(body_extent),
    )
  })
}

///|
/// The Store supplies an already-owned allocation identity or terminal custody
/// record. Fresh claims/reservations keep the ordinary insert entrance. The
/// same bound original and actual SQL frame remain mandatory on this path.
pub fn Database::insert_original_store_cleanup(
  self : Database,
  original : NativeStoreOperationOriginal,
  scope : String,
  key : String,
  body : Bytes,
) -> Result[Int64, NativeSqliteIssue] {
  if !self.matches_original_store_operation(original) {
    return Err(OperationRoutingBefore(-1))
  }
  self.with_original_store_sql(true, fn() {
    self.insert_in_scope(scope, key, body)
  })
}
