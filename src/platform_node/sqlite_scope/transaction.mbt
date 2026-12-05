///|
#external
pub type SqliteDatabase

///|
#external
pub type SqliteError

///|
#external
priv type SqliteCommitError

///|
#external
pub type SqliteTransaction

///|
priv struct TransactionOwner {
  database : SqliteDatabase
  prefix : String
  mut usable : Bool
}

///|
fn TransactionOwner::assert_usable(self : Self) -> Unit {
  if !self.usable {
    sqlite_throw(sqlite_unusable(self.prefix + "ConnectionUnusable"))
  }
}

///|
fn TransactionOwner::begin(self : Self, write : Bool) -> Unit {
  let sql = if write { "BEGIN IMMEDIATE" } else { "BEGIN" }
  if sqlite_attempt(() => sqlite_exec(self.database, sql)) is Err(primary) {
    let state = sqlite_attempt(() => sqlite_active(self.database))
    if state is Ok(false) {
      sqlite_throw(primary)
      return
    }
    self.usable = false
    sqlite_throw(
      sqlite_failure(
        self.prefix + "ConnectionUnusable",
        "begin",
        "unknown",
        primary,
        sqlite_missing_cause(),
        state.cause(),
        false,
      ),
    )
  }
}

///|
fn TransactionOwner::abandon(
  self : Self,
  primary : SqliteError,
  committing : Bool,
  ack_rollback : () -> Unit,
) -> SqliteError {
  let mut state = sqlite_attempt(() => sqlite_active(self.database))
  let mut rollback_cause = sqlite_missing_cause()
  let mut acknowledged = false
  if state is Ok(true) {
    match sqlite_attempt(() => sqlite_exec(self.database, "ROLLBACK")) {
      Ok(ack) => acknowledged = ack
      Err(cause) => rollback_cause = cause
    }
    state = sqlite_attempt(() => sqlite_active(self.database))
  }
  let inactive = state is Ok(false)
  if !inactive {
    self.usable = false
  }
  if !committing && inactive && !sqlite_has_cause(rollback_cause) {
    if acknowledged {
      ignore(sqlite_attempt(ack_rollback))
    }
    return primary
  }
  let failure = if committing {
    "CommitOutcomeUnknown"
  } else {
    "RollbackFailed"
  }
  let operation = if committing { "commit" } else { "body" }
  let outcome = if !committing && inactive { "failed" } else { "unknown" }
  sqlite_failure(
    self.prefix + failure,
    operation,
    outcome,
    primary,
    rollback_cause,
    state.cause(),
    self.usable,
  )
}

///|
fn TransactionOwner::run(
  self : Self,
  write : Bool,
  action : () -> Unit,
  ack_rollback : () -> Unit,
  commit_unknown~ : (SqliteCommitError, Bool) -> Unit = (_, _) => (),
) -> Unit {
  self.assert_usable()
  self.begin(write)
  if sqlite_attempt(action) is Err(primary) {
    sqlite_throw(self.abandon(primary, false, ack_rollback))
    return
  }
  if sqlite_attempt(() => sqlite_exec(self.database, "COMMIT")) is Err(primary) {
    let failure = self.abandon(primary, true, ack_rollback)
    commit_unknown(sqlite_commit_error(failure), self.usable)
    sqlite_throw(failure)
  }
}

///|
fn Result::cause(self : Result[Bool, SqliteError]) -> SqliteError {
  match self {
    Err(cause) => cause
    Ok(_) => sqlite_missing_cause()
  }
}

///|
#export_name("clientBindSqliteTransaction")
pub fn client_bind_sqlite_transaction(
  database : SqliteDatabase,
  prefix : String,
) -> SqliteTransaction {
  let owner = { database, prefix, usable: true, }
  sqlite_transaction_facade(
    (write, action, ack) => owner.run(write, action, ack),
    () => owner.assert_usable(),
    () => owner.usable,
  )
}
