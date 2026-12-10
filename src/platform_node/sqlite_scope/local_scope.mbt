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
#external
pub type NodeSqliteScope

///|
pub(all) enum NodeSqliteWriteOutcome {
  ScopeCommitted
  ScopeWriteRefused(SqliteError)
  ScopeCommitUnknown(SqliteError)
}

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
  let current_loan : Ref[(() -> NodeSqliteLoanIdentity)?] = Ref(None)
  let invalidate_unstamped = Ref(() => ())
  let before_commit : Ref[((() -> NodeSqliteLoanIdentity) -> Unit)?] = Ref(None)
  let run = fn(
    write : Bool,
    sample : Bool,
    consume : NodeSqliteBody,
    acknowledge_rollback : () -> Unit,
    commit_unknown : (SqliteCommitError, Bool) -> Unit,
    recover : Bool,
  ) {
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
        // Reconciliation must not see another transaction's uncommitted rows.
        if recover && sqlite_active(database) {
          sqlite_scope_refusal("LocalSqliteStoreScopeActive")
          return
        }
        // SQLite data_version does not advance for writes on this connection.
        if write && !sample {
          (invalidate_unstamped.val)()
        }
        owner.run(
          write,
          () => {
            let stamp = if sample && statement is Some(statement) {
              sqlite_sample_stamp(statement, sqlite_project_stamp)
            } else {
              0
            }
            let loan = () => {
              if !active.val {
                sqlite_scope_refusal("LocalSqliteStoreScopeUnavailable")
              }
              identity
            }
            current_loan.val = Some(loan)
            sqlite_finally(() => consume(loan, stamp), () => {
              current_loan.val = None
            })
            sqlite_check_current(current)
            if write && before_commit.val is Some(check) {
              sqlite_check_current(() => check(loan))
            }
          },
          () => {
            release()
            acknowledge_rollback()
          },
          commit_unknown~,
        )
        if sample {
          sqlite_check_current(physical)
        }
      },
      release,
    )
  }
  let unchanged = () => ()
  let borrow_read = consume => {
    match current_loan.val {
      None => false
      Some(loan) => {
        consume(loan)
        true
      }
    }
  }
  let observe_write = (consume, commit_unknown) => {
    let unknown = Ref(false)
    match
      sqlite_attempt(() => {
        run(
          true,
          false,
          consume,
          unchanged,
          (cause, usable) => {
            unknown.val = true
            commit_unknown(cause, usable)
          },
          false,
        )
      }) {
      Ok(_) => ScopeCommitted
      Err(cause) if unknown.val => ScopeCommitUnknown(cause)
      Err(cause) => ScopeWriteRefused(cause)
    }
  }
  sqlite_scope_facade(
    run,
    borrow_read,
    observe_write,
    confirm_sqlite_write,
    invalidate => invalidate_unstamped.val = invalidate,
    check => {
      if busy.val || before_commit.val is Some(_) {
        sqlite_scope_refusal("LocalSqliteWriteCheckAlreadyBound")
      } else {
        before_commit.val = Some(check)
      }
    },
  )
}

///|
fn confirm_sqlite_write(
  outcome : NodeSqliteWriteOutcome,
  observe : () -> Unit,
) -> Unit {
  match outcome {
    ScopeCommitted => ()
    ScopeWriteRefused(cause) => sqlite_throw(cause)
    ScopeCommitUnknown(cause) =>
      if sqlite_attempt(observe) is Err(_) {
        sqlite_throw(cause)
      }
  }
}

///|
extern "js" fn sqlite_scope_facade(
  run : (
    Bool,
    Bool,
    NodeSqliteBody,
    () -> Unit,
    (SqliteCommitError, Bool) -> Unit,
    Bool,
  ) -> Unit,
  borrow_read : ((() -> NodeSqliteLoanIdentity) -> Unit) -> Bool,
  observe_write : (NodeSqliteBody, (SqliteCommitError, Bool) -> Unit) -> NodeSqliteWriteOutcome,
  confirm_write : (NodeSqliteWriteOutcome, () -> Unit) -> Unit,
  bind_unstamped_write : (() -> Unit) -> Unit,
  bind_before_commit : ((() -> NodeSqliteLoanIdentity) -> Unit) -> Unit,
) -> NodeSqliteScope =
  #|(run, borrowRead, observeWrite, confirmWrite, bindUnstampedWrite, bindBeforeCommit) => ({
  #|  run: (write, sample, use, rollback, commitLost, recover = false) =>
  #|    run(write, sample, use, rollback, commitLost, recover === true),
  #|  borrowRead, observeWrite, confirmWrite, bindUnstampedWrite, bindBeforeCommit})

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
