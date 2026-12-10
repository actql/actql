///|
#external
pub type NodeStoreOwnerLease

///|
#external
priv type StoreOwnerReceipt

///|
priv enum StoreOwnerLeaseIssue {
  Busy
  Unavailable
  Changed
  CleanupPending
}

///|
fn[T] refuse_store_owner_lease(
  issue : StoreOwnerLeaseIssue,
  cause~ : SqliteError = sqlite_missing_cause(),
) -> T {
  let code = match issue {
    Busy => "PublicationStoreBusy"
    Unavailable => "PublicationStoreLeaseUnavailable"
    Changed => "PublicationStoreLeaseChanged"
    CleanupPending => "PublicationStoreLeaseCleanupPending"
  }
  sqlite_throw(sqlite_store_owner_error(code, cause))
  abort("SQLite owner lease refusal did not throw")
}

///|
#export_name("clientOpenNodeStoreOwnerLease")
pub fn client_open_node_store_owner_lease(path : String) -> NodeStoreOwnerLease {
  let database = match sqlite_attempt(() => sqlite_open_owner_database(path)) {
    Ok(database) => database
    Err(cause) => return refuse_store_owner_lease(Unavailable, cause~)
  }
  let admitted = sqlite_attempt(() => {
    ignore(sqlite_exec(database, "PRAGMA busy_timeout = 0"))
    if sqlite_owner_text(
        sqlite_prepare_record(database, "PRAGMA locking_mode = EXCLUSIVE"),
        "locking_mode",
      ) !=
      "exclusive" {
      return refuse_store_owner_lease(Unavailable)
    }
    ignore(sqlite_exec(database, "BEGIN EXCLUSIVE"))
    if sqlite_owner_has_foreign_schema(
        sqlite_prepare_record(
          database, "SELECT 1 FROM sqlite_schema WHERE name <> 'store_owner' OR type <> 'table' LIMIT 1",
        ),
      ) {
      return refuse_store_owner_lease(Unavailable)
    }
    ignore(
      sqlite_exec(
        database, "CREATE TABLE IF NOT EXISTS store_owner (slot INTEGER PRIMARY KEY CHECK (slot = 1), identity TEXT NOT NULL) STRICT",
      ),
    )
    sqlite_insert_store_owner_identity(
      sqlite_prepare_record(
        database, "INSERT INTO store_owner VALUES (1, ?) ON CONFLICT (slot) DO NOTHING",
      ),
      sqlite_store_owner_uuid(),
    )
    let lookup = sqlite_prepare_record(
      database, "SELECT identity FROM store_owner WHERE slot = 1",
    )
    let identity = sqlite_owner_text(lookup, "identity")
    if identity == "" {
      return refuse_store_owner_lease(Unavailable)
    }
    let receipt = sqlite_store_owner_receipt(
      identity,
      sqlite_store_owner_uuid(),
    )
    // Exclusive locking mode retains the physical lock across COMMIT.
    ignore(sqlite_exec(database, "COMMIT"))
    (lookup, identity, receipt)
  })
  let (lookup, identity, receipt) = match admitted {
    Ok(original) => original
    Err(cause) => {
      if sqlite_attempt(() => sqlite_close_owner_database(database))
        is Err(cleanup) {
        return refuse_store_owner_lease(CleanupPending, cause=cleanup)
      }
      let issue = match sqlite_owner_error_kind(cause) & 255 {
        5 | 6 => Busy
        _ => Unavailable
      }
      return refuse_store_owner_lease(issue, cause~)
    }
  }
  let closing = Ref(false)
  let closed = Ref(false)
  sqlite_node_owner_lease(
    () => {
      guard !closing.val &&
        sqlite_attempt(() => sqlite_owner_text(lookup, "identity"))
        is Ok(current) &&
        current == identity else {
        return refuse_store_owner_lease(Changed)
      }
      receipt
    },
    () => {
      closing.val = true
      if !closed.val {
        if sqlite_attempt(() => sqlite_close_owner_database(database))
          is Err(cause) {
          return refuse_store_owner_lease(CleanupPending, cause~)
        }
        closed.val = true
      }
      true
    },
  )
}

///|
extern "js" fn sqlite_open_owner_database(path : String) -> SqliteDatabase =
  #| (path) => new (process.getBuiltinModule('node:sqlite').DatabaseSync)(path, {allowExtension: false})

///|
extern "js" fn sqlite_close_owner_database(database : SqliteDatabase) -> Unit = "database => database.close()"

///|
extern "js" fn sqlite_insert_store_owner_identity(
  statement : SqliteStatement,
  identity : String,
) -> Unit =
  #| (statement, identity) => { statement.run(identity); }

///|
extern "js" fn sqlite_owner_has_foreign_schema(
  statement : SqliteStatement,
) -> Bool = "statement => statement.get() !== undefined"

///|
extern "js" fn sqlite_owner_text(
  statement : SqliteStatement,
  field : String,
) -> String =
  #| (statement, field) => {
  #|   const value = statement.get()?.[field];
  #|   return typeof value === 'string' ? value : '';
  #| }

///|
extern "js" fn sqlite_owner_error_kind(cause : SqliteError) -> Int32 = "(cause) => cause.cause?.errcode ?? -1"

///|
extern "js" fn sqlite_store_owner_uuid() -> String = "() => process.getBuiltinModule('node:crypto').randomUUID()"

///|
extern "js" fn sqlite_store_owner_receipt(
  identity : String,
  token : String,
) -> StoreOwnerReceipt = "(identity, token) => Object.freeze({identity, token})"

///|
extern "js" fn sqlite_node_owner_lease(
  current : () -> StoreOwnerReceipt,
  close : () -> Bool,
) -> NodeStoreOwnerLease = "(current, close) => Object.freeze({current, close})"

///|
extern "js" fn sqlite_store_owner_error(
  code : String,
  cause : SqliteError,
) -> SqliteError =
  #| (code, cause) => ({cause: Object.assign(new Error(code, {cause: cause.cause}), {code})})
