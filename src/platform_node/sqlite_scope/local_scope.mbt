///|
#external
pub type NodeSqliteLoanIdentity

///|
#external
priv type SqliteStatement

///|
#external
priv type SqliteRow

///|
type NodeSqliteBody = (() -> NodeSqliteLoanIdentity, Int32) -> Unit

///|
type NodeSqliteScope = (Bool, Bool, NodeSqliteBody, () -> Unit) -> Unit

///|
#export_name("clientBindNodeSqliteScope")
pub fn client_bind_node_sqlite_scope(
  database : SqliteDatabase,
  current : () -> Unit,
  physical : () -> Unit,
  stamped : Bool,
) -> NodeSqliteScope {
  let statement = if stamped {
    sqlite_check_current(physical)
    Some(sqlite_prepare_stamp(database))
  } else {
    None
  }
  let owner = { database, prefix: "LocalSqliteStore", usable: true, }
  let busy = Ref(false)
  (write, sample, consume, acknowledge_rollback) => {
    if busy.val {
      sqlite_scope_refusal("LocalSqliteStoreScopeActive")
      return
    }
    if sample && statement is None {
      sqlite_scope_refusal("LocalSqliteReadStampUnavailable")
      return
    }
    let identity = sqlite_loan_identity()
    let active = Ref(true)
    let release = () => {
      active.val = false
      busy.val = false
    }
    busy.val = true
    sqlite_finally(
      () => {
        sqlite_check_current(current)
        sqlite_check_current(physical)
        owner.run(
          write,
          () => {
            let stamp = if sample && statement is Some(statement) {
              sqlite_sample_stamp(statement, sqlite_project_stamp)
            } else {
              0
            }
            consume(
              () => {
                if !active.val {
                  sqlite_scope_refusal("LocalSqliteStoreScopeUnavailable")
                }
                // A supplied body can replace the database before requesting a row.
                sqlite_check_current(physical)
                identity
              },
              stamp,
            )
            sqlite_check_current(current)
            sqlite_check_current(physical)
          },
          () => {
            release()
            acknowledge_rollback()
          },
        )
        if sample {
          sqlite_check_current(physical)
        }
      },
      release,
    )
  }
}

///|
extern "js" fn sqlite_check_current(current : () -> Unit) -> Unit =
  #|(current) => {
  #|  if (current() !== undefined) throw new TypeError('LocalSqliteStoreCurrentMustBeSynchronous');
  #|}

///|
extern "js" fn sqlite_scope_refusal(code : String) -> Unit =
  #|(code) => { throw Object.assign(new Error(code), {code}); }

///|
extern "js" fn sqlite_loan_identity() -> NodeSqliteLoanIdentity = "() => Object.freeze({})"

///|
extern "js" fn sqlite_prepare_stamp(
  database : SqliteDatabase,
) -> SqliteStatement = "(database) => database.prepare('PRAGMA main.data_version')"

///|
extern "js" fn sqlite_sample_stamp(
  statement : SqliteStatement,
  accept : (SqliteRow) -> Int32,
) -> Int32 =
  #|(statement, accept) => {
  #|  const row = statement.get();
  #|  if (row === undefined) throw new Error('LocalSqliteReadStampUnavailable');
  #|  return accept(row);
  #|}

///|
extern "js" fn sqlite_project_stamp(row : SqliteRow) -> Int32 =
  #|(row) => {
  #|  const raw = row?.data_version;
  #|  if (typeof raw !== 'number' || raw !== (raw | 0)) throw new Error('LocalSqliteReadStampUnavailable');
  #|  return raw;
  #|}

///|
extern "js" fn sqlite_finally(body : () -> Unit, release : () -> Unit) -> Unit =
  #|(body, release) => {
  #|  try { body(); }
  #|  finally { release(); }
  #|}
