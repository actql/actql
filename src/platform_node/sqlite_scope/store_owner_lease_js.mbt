///|
#external
pub type NodeStoreOwnerLease

///|
#external
priv type StoreOwnerReceipt

///|
const STORE_OWNER_FILE : String = ".actql-publication-owner.sqlite3"

///|
#export_name("clientIsNodeStoreOwnerArtifact")
pub fn client_is_node_store_owner_artifact(name : String) -> Bool {
  let journal = STORE_OWNER_FILE + "-journal"
  guard name.length() == STORE_OWNER_FILE.length() ||
    name.length() == journal.length() else {
    return false
  }
  let folded = name.to_lower()
  folded == STORE_OWNER_FILE || folded == journal
}

///|
#external
pub type StoreOwnerRoot

///|
priv enum StoreOwnerLeaseIssue {
  Busy
  Unavailable
  LegacyFormat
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
    LegacyFormat => "LegacyPublicationStoreFormat"
    Changed => "PublicationStoreLeaseChanged"
    CleanupPending => "PublicationStoreLeaseCleanupPending"
  }
  sqlite_throw(sqlite_store_owner_error(code, cause))
  abort("SQLite owner lease refusal did not throw")
}

///|
#export_name("clientOpenNodeStoreOwnerLease")
pub fn client_open_node_store_owner_lease(
  root : String,
  lock_directory : (String, StoreOwnerRoot) -> () -> Bool,
) -> NodeStoreOwnerLease {
  let original_root = match
    sqlite_attempt(() => sqlite_store_owner_root(root)) {
    Ok(original) => original
    Err(cause) => return refuse_store_owner_lease(Unavailable, cause~)
  }
  // A prior Node process can still hold the flock anchor. Never open the
  // SQLite lock on a root carrying either original ownership marker.
  match
    sqlite_attempt(() => {
      sqlite_store_owner_marker_exists(root, "owner-lease") ||
      sqlite_store_owner_marker_exists(root, "owner")
    }) {
    Ok(false) => ()
    Ok(true) => return refuse_store_owner_lease(LegacyFormat)
    Err(cause) => return refuse_store_owner_lease(Unavailable, cause~)
  }
  let release_directory = lock_directory(root, original_root)
  let directory_closed = Ref(false)
  let close_directory = () => {
    if !directory_closed.val {
      guard release_directory() else {
        return refuse_store_owner_lease(CleanupPending)
      }
      directory_closed.val = true
    }
    true
  }
  let database = match
    sqlite_attempt(() => sqlite_open_owner_database(root, STORE_OWNER_FILE)) {
    Ok(database) => database
    Err(cause) => {
      store_owner_close_failed_open(cause, close_directory, () => {
        !directory_closed.val
      })
      return refuse_store_owner_lease(Unavailable, cause~)
    }
  }
  let closing = Ref(false)
  let closed = Ref(false)
  let close = () => {
    closing.val = true
    if !closed.val {
      match sqlite_attempt(() => sqlite_close_owner_database(database)) {
        Ok(true) => ()
        Ok(false) => return refuse_store_owner_lease(CleanupPending)
        Err(cause) => return refuse_store_owner_lease(CleanupPending, cause~)
      }
      closed.val = true
    }
    close_directory()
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
    if sqlite_owner_text(
        sqlite_prepare_record(database, "PRAGMA journal_mode"),
        "journal_mode",
      ) !=
      "delete" {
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
      database, "SELECT CASE WHEN length(CAST(identity AS BLOB)) = 36 THEN identity END AS identity FROM store_owner WHERE slot = 1",
    )
    let identity = sqlite_owner_text(lookup, "identity")
    if !valid_store_owner_uuid(identity) {
      return refuse_store_owner_lease(Unavailable)
    }
    let receipt = sqlite_store_owner_receipt(
      identity,
      sqlite_store_owner_uuid(),
    )
    // Exclusive locking mode retains the physical lock across COMMIT.
    ignore(sqlite_exec(database, "COMMIT"))
    if !sqlite_store_owner_root_current(root, original_root) {
      return refuse_store_owner_lease(Changed)
    }
    ignore(close_directory())
    (lookup, identity, receipt)
  })
  let (lookup, identity, receipt) = match admitted {
    Ok(original) => original
    Err(cause) => {
      store_owner_close_failed_open(cause, close, () => {
        !closed.val || !directory_closed.val
      })
      let issue = match sqlite_owner_error_kind(cause) & 255 {
        5 | 6 => Busy
        _ => Unavailable
      }
      return refuse_store_owner_lease(issue, cause~)
    }
  }
  let current = () => {
    guard !closing.val &&
      sqlite_attempt(() => {
        sqlite_store_owner_root_current(root, original_root) &&
        sqlite_owner_text(lookup, "identity") == identity
      })
      is Ok(true) else {
      return refuse_store_owner_lease(Changed)
    }
    receipt
  }
  sqlite_node_owner_lease(
    current,
    (previous_identity, previous_token) => {
      previous_identity == identity &&
      valid_store_owner_uuid(previous_token) &&
      previous_token != sqlite_owner_token(receipt) &&
      sqlite_attempt(current) is Ok(_)
    },
    close,
  )
}

///|
fn store_owner_close_failed_open(
  cause : SqliteError,
  close : () -> Bool,
  pending : () -> Bool,
) -> Unit {
  if sqlite_attempt(close) is Err(cleanup) {
    sqlite_throw(sqlite_owner_failed_open(cause, cleanup, close, pending))
    abort("SQLite owner cleanup refusal did not throw")
  }
}

///|
fn valid_store_owner_uuid(value : String) -> Bool {
  guard value.length() == 36 else { return false }
  for index in 0..<36 {
    let unit = value[index].to_int()
    if index == 8 || index == 13 || index == 18 || index == 23 {
      if unit != 45 {
        return false
      }
    } else if !((48 <= unit && unit <= 57) || (97 <= unit && unit <= 102)) {
      return false
    }
  }
  true
}

///|
extern "js" fn sqlite_open_owner_database(
  root : String,
  name : String,
) -> SqliteDatabase =
  #| (root, name) => {
  #|   const path = process.getBuiltinModule('node:path').join(root, name);
  #|   return new (process.getBuiltinModule('node:sqlite').DatabaseSync)(path, {allowExtension: false});
  #| }

///|
extern "js" fn sqlite_store_owner_root(root : String) -> StoreOwnerRoot =
  #| (root) => {
  #|   const {lstatSync} = process.getBuiltinModule('node:fs');
  #|   const entry = lstatSync(root, {bigint: true});
  #|   if (!entry.isDirectory()) throw new TypeError('InvalidPublicationStoreRoot');
  #|   return entry;
  #| }

///|
extern "js" fn sqlite_store_owner_marker_exists(
  root : String,
  name : String,
) -> Bool =
  #| (root, name) => {
  #|   const path = process.getBuiltinModule('node:path').join(root, name);
  #|   return process.getBuiltinModule('node:fs').lstatSync(path, {throwIfNoEntry: false}) !== undefined;
  #| }

///|
extern "js" fn sqlite_store_owner_root_current(
  root : String,
  original : StoreOwnerRoot,
) -> Bool =
  #| (root, original) => {
  #|   const entry = process.getBuiltinModule('node:fs').lstatSync(root, {bigint: true});
  #|   return entry.isDirectory() && entry.dev === original.dev && entry.ino === original.ino;
  #| }

///|
extern "js" fn sqlite_close_owner_database(database : SqliteDatabase) -> Bool = "database => database.close() === undefined"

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
  prior_stopped : (String, String) -> Bool,
  close : () -> Bool,
) -> NodeStoreOwnerLease = "(current, priorStopped, close) => Object.freeze({current, priorStopped, close})"

///|
extern "js" fn sqlite_owner_token(receipt : StoreOwnerReceipt) -> String = "receipt => receipt.token"

///|
extern "js" fn sqlite_owner_failed_open(
  primary : SqliteError,
  cleanup : SqliteError,
  close : () -> Bool,
  pending : () -> Bool,
) -> SqliteError =
  #| (primary, cleanup, close, pending) => {
  #|   const code = 'PublicationStoreLeaseCleanupPending';
  #|   const status = () => Object.freeze({pending: pending()});
  #|   return {cause: Object.assign(new Error(code, {cause: primary.cause}), {
  #|     code, cleanupPending: true, primaryFailure: primary.cause, cleanupError: cleanup.cause,
  #|     cleanupHandle: Object.freeze({status, retry() { close(); return status(); }}),
  #|   })};
  #| }

///|
extern "js" fn sqlite_store_owner_error(
  code : String,
  cause : SqliteError,
) -> SqliteError =
  #| (code, cause) => ({cause: Object.assign(new Error(code, {cause: cause.cause}), {code})})
