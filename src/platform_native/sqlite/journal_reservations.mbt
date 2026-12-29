///|
fn[T] Database::with_pinned_capacity_write(
  self : Database,
  journal : PinnedJournal,
  caller_transaction : Bool,
  change : () -> Result[T, NativeSqliteIssue],
) -> Result[T, NativeSqliteIssue] {
  if journal.fenced {
    return Err(Physical("Local Journal transaction is fenced"))
  }
  if caller_transaction {
    journal.note_mutation_attempt()
    return change()
  }
  match self.begin_journal_write() {
    Ok(_) => ()
    Err(failure) => return Err(failure.issue)
  }
  journal.note_mutation_attempt()
  match change() {
    Ok(value) =>
      match self.commit_journal_write() {
        Ok(_) => Ok(value)
        Err(failure) if failure.outcome is CommitNotApplied =>
          Err(failure.primary.issue)
        Err(_) => Err(Physical("Local Journal capacity commit is uncertain"))
      }
    Err(issue) =>
      match self.rollback_journal_write() {
        Ok(_) => Err(issue)
        Err(_) => Err(Physical("Local Journal capacity rollback is uncertain"))
      }
  }
}

///|
pub fn Database::grow_pinned_capacity(
  self : Database,
  scope : @host.ClientJournalPhysicalCapacityScope,
  key : @host.ClientJournalPhysicalKey,
  previous : @host.ClientJournalPhysicalCapacity,
  amount : @host.ClientJournalPhysicalCapacity,
  maximum : @host.ClientJournalPhysicalCapacity,
) -> Result[Unit, NativeSqliteIssue]? {
  guard self is Pinned(journal) else { return None }
  Some(
    self.with_pinned_capacity_write(journal, true, () => {
      (journal.connection.grow_capacity)(scope, key, previous, amount, maximum)
    }),
  )
}

///|
fn Database::apply_key_capacity_growth(
  self : Database,
  scope : String,
  key : String,
  previous : NativeCapacityUsage,
  next : (Int64, Int64),
  valid_limits : Bool,
) -> Result[Unit, NativeSqliteIssue] {
  if self is Pinned(_) {
    guard valid_name(@utf8.encode(scope)) && valid_name(@utf8.encode(key)) else {
      return Err(InvalidName)
    }
    guard valid_limits else { return Err(InvalidLimit) }
    guard next.0 >= 0L && next.1 >= 0L else { return Err(CapacityExceeded) }
    let amount : @host.ClientJournalPhysicalCapacity = {
      reserved_bytes: next.0 - previous.reserved_bytes,
      reserved_objects: next.1 - previous.reserved_objects,
    }
    return self
      .grow_pinned_capacity(
        @host.PerKey,
        { namespace_name: scope, key, },
        {
          reserved_bytes: previous.reserved_bytes,
          reserved_objects: previous.reserved_objects,
        },
        amount,
        { reserved_bytes: next.0, reserved_objects: next.1, },
      )
      .unwrap()
  }
  self.legacy_apply_key_capacity_growth(
    scope, key, previous, next, valid_limits,
  )
}

///|
fn Database::reserve_capacity_transaction(
  self : Database,
  scope : String,
  key : String,
  reserved_bytes : Int64,
  reserved_objects : Int64,
  max_bytes : Int64,
  max_objects : Int64,
  caller_transaction : Bool,
) -> Result[Bool, NativeSqliteIssue] {
  if self is Pinned(journal) {
    guard valid_name(@utf8.encode(scope)) && valid_name(@utf8.encode(key)) else {
      return Err(InvalidName)
    }
    guard reserved_bytes >= 0L &&
      reserved_objects >= 0L &&
      max_bytes >= 0L &&
      max_objects >= 0L else {
      return Err(InvalidLimit)
    }
    return self.with_pinned_capacity_write(journal, caller_transaction, () => {
      (journal.connection.reserve_capacity)(
        { namespace_name: scope, key, },
        { reserved_bytes, reserved_objects, },
        { reserved_bytes: max_bytes, reserved_objects: max_objects, },
      )
    })
  }
  self.legacy_reserve_capacity_transaction(
    scope, key, reserved_bytes, reserved_objects, max_bytes, max_objects, caller_transaction,
  )
}

///|
fn Database::release_capacity_transaction(
  self : Database,
  scope : String,
  key : String,
  reserved_bytes : Int64,
  reserved_objects : Int64,
  caller_transaction : Bool,
) -> Result[Bool, NativeSqliteIssue] {
  if self is Pinned(journal) {
    guard valid_name(@utf8.encode(scope)) && valid_name(@utf8.encode(key)) else {
      return Err(InvalidName)
    }
    guard reserved_bytes >= 0L && reserved_objects >= 0L else {
      return Err(InvalidLimit)
    }
    return self.with_pinned_capacity_write(journal, caller_transaction, () => {
      (journal.connection.release_capacity)({ namespace_name: scope, key, }, {
        reserved_bytes,
        reserved_objects,
      })
    })
  }
  self.legacy_release_capacity_transaction(
    scope, key, reserved_bytes, reserved_objects, caller_transaction,
  )
}

///|
/// Read an already stored claim without assigning an ordinal, reserving
/// capacity or changing the caller's transaction. Absence is not evidence of
/// nonexecution or permission to claim again. The caller separately checks the
/// original grant/use binding, current authority, expiry and cleanup custody.
pub fn Database::lookup_claim_ordinal(
  self : Database,
  scope : String,
  key : String,
) -> Result[Int64?, NativeSqliteIssue] {
  if self is Pinned(journal) {
    guard valid_name(@utf8.encode(scope)) && valid_name(@utf8.encode(key)) else {
      return Err(InvalidName)
    }
    return (journal.connection.lookup_claim_ordinal)({
      namespace_name: scope,
      key,
    })
  }
  self.legacy_lookup_claim_ordinal(scope, key)
}

///|
fn Database::claim_ordinal_owned(
  self : Database,
  scope : String,
  key : String,
  max_claims : Int64,
  caller_transaction : Bool,
) -> Result[NativeOrdinalClaim, NativeSqliteIssue] {
  if self is Pinned(journal) {
    guard valid_name(@utf8.encode(scope)) && valid_name(@utf8.encode(key)) else {
      return Err(InvalidName)
    }
    guard max_claims >= 1L else { return Err(InvalidLimit) }
    return self.with_pinned_capacity_write(journal, caller_transaction, () => {
      (journal.connection.claim_ordinal)(
        { namespace_name: scope, key, },
        max_claims,
      ).map(claim => if claim.1 { Fresh(claim.0) } else { Retained(claim.0) })
    })
  }
  self.legacy_claim_ordinal_owned(scope, key, max_claims, caller_transaction)
}

///|
/// Lookup only: neither a missing reservation nor its retained amounts permit
/// another reserve, physical launch, release or mutation.
pub fn Database::read_capacity(
  self : Database,
  scope : String,
  key : String,
) -> Result[NativeCapacityUsage, NativeSqliteIssue] {
  if self is Pinned(journal) {
    guard valid_name(@utf8.encode(scope)) && valid_name(@utf8.encode(key)) else {
      return Err(InvalidName)
    }
    return (journal.connection.read_capacity)({ namespace_name: scope, key, }).bind(amount => {
        match amount {
          Some(value) =>
            Ok({
              reserved_bytes: value.reserved_bytes,
              reserved_objects: value.reserved_objects,
            })
          None => Err(NotFound)
        }
      },
    )
  }
  self.legacy_read_capacity(scope, key)
}

///|
/// Physical totals only, in the same connection's current SQLite view. A
/// caller-owned transaction may include uncommitted rows; this is no durable
/// publication fact and never completes the caller's transaction.
pub fn Database::database_usage(
  self : Database,
) -> Result[NativeDatabaseUsage, NativeSqliteIssue] {
  if self is Pinned(journal) {
    return (journal.connection.database_usage)()
  }
  self.legacy_database_usage()
}

///|
pub fn Database::capacity_usage(
  self : Database,
  scope : String,
) -> Result[NativeCapacityUsage, NativeSqliteIssue] {
  if self is Pinned(journal) {
    guard valid_name(@utf8.encode(scope)) else { return Err(InvalidName) }
    return (journal.connection.capacity_usage)(scope).map(value => {
      reserved_bytes: value.reserved_bytes,
      reserved_objects: value.reserved_objects,
    })
  }
  self.legacy_capacity_usage(scope)
}

///|
/// Atomically installs one exact reservation when both scope limits permit it.
/// Repeating the same key and quantities is idempotent and returns false.
pub fn Database::reserve_capacity(
  self : Database,
  scope : String,
  key : String,
  reserved_bytes : Int64,
  reserved_objects : Int64,
  max_bytes : Int64,
  max_objects : Int64,
) -> Result[Bool, NativeSqliteIssue] {
  self.reserve_capacity_transaction(
    scope, key, reserved_bytes, reserved_objects, max_bytes, max_objects, false,
  )
}

///|
/// Add an exact reservation to the caller's active transaction. This operation
/// never commits or rolls back; the caller must finish or retain that obligation.
/// Calling it outside a transaction is refused before any reservation is added.
pub fn Database::reserve_capacity_in_transaction(
  self : Database,
  scope : String,
  key : String,
  reserved_bytes : Int64,
  reserved_objects : Int64,
  max_bytes : Int64,
  max_objects : Int64,
) -> Result[Bool, NativeSqliteIssue] {
  self.reserve_capacity_transaction(
    scope, key, reserved_bytes, reserved_objects, max_bytes, max_objects, true,
  )
}

///|
/// Atomically releases only the exact reservation. A missing reservation is
/// idempotent and returns false; a mismatched reservation is a collision.
pub fn Database::release_capacity(
  self : Database,
  scope : String,
  key : String,
  reserved_bytes : Int64,
  reserved_objects : Int64,
) -> Result[Bool, NativeSqliteIssue] {
  self.release_capacity_transaction(
    scope, key, reserved_bytes, reserved_objects, false,
  )
}

///|
/// Release the exact original reservation in the caller's active transaction.
/// Never commits, rolls back or supplies a physical cleanup/admission ACK.
pub fn Database::release_capacity_in_transaction(
  self : Database,
  scope : String,
  key : String,
  reserved_bytes : Int64,
  reserved_objects : Int64,
) -> Result[Bool, NativeSqliteIssue] {
  self.release_capacity_transaction(
    scope, key, reserved_bytes, reserved_objects, true,
  )
}

///|
/// Atomically assigns a stable one-based ordinal under a bounded namespace.
/// Repeating the same key returns its original ordinal without consuming a
/// second claim.
pub fn Database::claim_ordinal(
  self : Database,
  scope : String,
  key : String,
  max_claims : Int64,
) -> Result[Int64, NativeSqliteIssue] {
  self
  .claim_ordinal_action(scope, key, max_claims)
  .map(action => {
    match action {
      Fresh(ordinal) | Retained(ordinal) => ordinal
    }
  })
}

///|
/// Preserve the existing transaction's new/original result. A retained claim
/// must not be promoted to a fresh send when its separate use record is lost.
pub fn Database::claim_ordinal_action(
  self : Database,
  scope : String,
  key : String,
  max_claims : Int64,
) -> Result[NativeOrdinalClaim, NativeSqliteIssue] {
  self.claim_ordinal_owned(scope, key, max_claims, false)
}

///|
/// Assign or observe the same bounded ordinal inside the caller's active TX.
/// Does not begin, commit or roll back that TX, including on refusal. The caller
/// must atomically persist its original use and retain uncertain commit custody.
/// No transaction/fenced handle refuses; this is storage, not use permission.
pub fn Database::claim_ordinal_action_in_transaction(
  self : Database,
  scope : String,
  key : String,
  max_claims : Int64,
) -> Result[NativeOrdinalClaim, NativeSqliteIssue] {
  self.claim_ordinal_owned(scope, key, max_claims, true)
}

///|
/// Charge the observed scope in the original Write. The caller owns the
/// packet insert and rollback of the entire Write on any refusal.
pub fn Database::reserve_publication_read_evidence(
  self : Database,
  scope : String,
  maximum : @host.ClientJournalPhysicalCapacity,
  bytes : Int64,
) -> Result[Unit, NativeSqliteIssue] {
  let prepared = @host.prepare_client_publication_read_evidence_reservation(
    scope,
    maximum,
    bytes,
    (name, limit) => {
      self
      .publication_read_evidence_scope_usage(name, limit.rows, limit.body_bytes)
      .map(value => { rows: value.0, body_bytes: value.1, })
    },
  )
  match prepared {
    Ok(None) => Err(CapacityExceeded)
    Err(issue) => Err(issue)
    Ok(Some(plan)) => self.apply_read_evidence_charge(plan)
  }
}

///|
pub fn Database::apply_read_evidence_charge(
  self : Database,
  plan : @host.ClientPublicationReadEvidenceReservation,
) -> Result[Unit, NativeSqliteIssue] {
  let key = plan.key
  let previous = plan.previous
  let maximum = plan.maximum
  let amount = plan.amount
  let original = match self.read_capacity(key.namespace_name, key.key) {
    Err(NotFound) if previous.reserved_objects == 0L => None
    Err(NotFound) => return Err(Collision)
    Err(issue) => return Err(issue)
    Ok(charge) => {
      guard @host.client_read_evidence_charge_matches(previous, {
        reserved_bytes: charge.reserved_bytes,
        reserved_objects: charge.reserved_objects,
      }) else {
        return Err(Collision)
      }
      Some(charge)
    }
  }
  if original is None ||
    (
      original is Some(old) &&
      old.reserved_objects == previous.reserved_objects &&
      old.reserved_bytes == previous.reserved_bytes
    ) {
    if self.grow_pinned_capacity(
        @host.SharedNamespace,
        key,
        previous,
        amount,
        maximum,
      )
      is Some(result) {
      return result
    }
  }
  // Replace the exact prepaid legacy reservation only within this Write.
  if original is Some(old) {
    match
      self.release_capacity_in_transaction(
        key.namespace_name,
        key.key,
        old.reserved_bytes,
        old.reserved_objects,
      ) {
      Ok(true) => ()
      Ok(false) => return Err(Collision)
      Err(issue) => return Err(issue)
    }
  }
  match
    self.reserve_capacity_in_transaction(
      key.namespace_name,
      key.key,
      previous.reserved_bytes + amount.reserved_bytes,
      previous.reserved_objects + amount.reserved_objects,
      maximum.reserved_bytes,
      maximum.reserved_objects,
    ) {
    Ok(true) => Ok(())
    Ok(false) => Err(Collision)
    Err(issue) => Err(issue)
  }
}
