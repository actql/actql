///|
#external
pub type SqliteInitializationValue

///|
priv enum SqliteInitializationClose {
  Pending
  Closing
  Closed
}

///|
#export_name("clientThrowSqliteInitializationFailure")
pub fn client_throw_sqlite_initialization_failure(
  database : SqliteDatabase,
  primary : SqliteInitializationValue,
  owner : String,
) -> Unit {
  let original_close = Ref(None)
  fn close() {
    let callback = match original_close.val {
      Some(callback) => callback
      None => {
        let selected = sqlite_initialization_close_method(database)
        if !sqlite_initialization_callable(selected) {
          sqlite_throw(
            sqlite_initialization_invalid_close(
              "SqliteInitializationCloseUnavailable",
            ),
          )
        }
        original_close.val = Some(selected)
        selected
      }
    }
    let observation = sqlite_initialization_call_close(callback, database)
    if !sqlite_initialization_is_void(observation) {
      sqlite_throw(
        sqlite_initialization_type_error(
          "SqliteInitializationClosePending",
          sqlite_initialization_original(observation),
        ),
      )
    }
  }
  match sqlite_attempt(close) {
    Ok(_) => sqlite_throw(sqlite_initialization_original(primary))
    Err(close_failure) => {
      let first = sqlite_initialization_issue(owner, close_failure)
      let latest = Ref(None)
      let state = Ref(Pending)
      let failure = sqlite_initialization_failure(
        "SqliteJournalInitializationCleanupPending", primary,
      )
      fn errors() {
        let snapshot : FixedArray[SqliteInitializationValue] = match
          latest.val {
          None => [first]
          Some(issue) => [first, issue]
        }
        sqlite_initialization_freeze_list(snapshot)
      }
      fn status() {
        let pending = !(state.val is Closed)
        let owners : FixedArray[String] = if pending { [owner] } else { [] }
        sqlite_initialization_status(pending, owners, errors())
      }
      fn retry() {
        match state.val {
          Closing => return status()
          Pending => {
            state.val = Closing
            match sqlite_attempt(close) {
              Ok(_) => state.val = Closed
              Err(cause) => {
                state.val = Pending
                latest.val = Some(sqlite_initialization_issue(owner, cause))
              }
            }
          }
          Closed => ()
        }
        sqlite_initialization_update(failure, !(state.val is Closed), errors())
        status()
      }
      sqlite_initialization_attach(failure, errors(), status, retry)
      sqlite_throw(failure)
    }
  }
}

///|
extern "js" fn sqlite_initialization_close_method(
  database : SqliteDatabase,
) -> SqliteInitializationValue = "database => database.close"

///|
extern "js" fn sqlite_initialization_callable(
  callback : SqliteInitializationValue,
) -> Bool = "method => typeof method === 'function'"

///|
extern "js" fn sqlite_initialization_call_close(
  callback : SqliteInitializationValue,
  database : SqliteDatabase,
) -> SqliteInitializationValue = "(method, database) => Reflect.apply(method, database, [])"

///|
extern "js" fn sqlite_initialization_is_void(
  value : SqliteInitializationValue,
) -> Bool = "value => value === undefined"

///|
extern "js" fn sqlite_initialization_original(
  value : SqliteInitializationValue,
) -> SqliteError = "cause => ({cause})"

///|
extern "js" fn sqlite_initialization_invalid_close(
  code : String,
) -> SqliteError = "code => ({cause: new TypeError(code)})"

///|
extern "js" fn sqlite_initialization_type_error(
  code : String,
  original : SqliteError,
) -> SqliteError = "(code, original) => ({cause: new TypeError(code, original)})"

///|
extern "js" fn sqlite_initialization_issue(
  owner : String,
  original : SqliteError,
) -> SqliteInitializationValue = "(owner, original) => Object.freeze({owner, error: original.cause})"

///|
extern "js" fn sqlite_initialization_freeze_list(
  values : FixedArray[SqliteInitializationValue],
) -> SqliteInitializationValue = "values => Object.freeze(values)"

///|
extern "js" fn sqlite_initialization_status(
  pending : Bool,
  owners : FixedArray[String],
  errors : SqliteInitializationValue,
) -> SqliteInitializationValue =
  #|(pending, owners, errors) => Object.freeze({pending, owners: Object.freeze(owners), errors})

///|
extern "js" fn sqlite_initialization_failure(
  code : String,
  primary : SqliteInitializationValue,
) -> SqliteError =
  #|(code, primaryFailure) => ({cause: Object.assign(new Error(code, {cause: primaryFailure}),
  #|  {code, primaryFailure, cleanupPending: true})})

///|
extern "js" fn sqlite_initialization_update(
  failure : SqliteError,
  pending : Bool,
  errors : SqliteInitializationValue,
) -> Unit =
  #|(failure, pending, errors) => {
  #|  failure.cause.cleanupPending = pending;
  #|  failure.cause.cleanupErrors = errors;
  #|}

///|
extern "js" fn sqlite_initialization_attach(
  failure : SqliteError,
  errors : SqliteInitializationValue,
  status : () -> SqliteInitializationValue,
  retry : () -> SqliteInitializationValue,
) -> Unit =
  #|(failure, errors, status, retry) => {
  #|  failure.cause.cleanupErrors = errors;
  #|  failure.cause.cleanupHandle = Object.freeze({status, retry});
  #|}
