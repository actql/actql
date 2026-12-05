///|
fn[T] sqlite_attempt(action : () -> T) -> Result[T, SqliteError] {
  let result = Ref(None)
  sqlite_invoke(() => result.val = Some(Ok(action())), cause => {
    result.val = Some(Err(cause))
  })
  result.val.unwrap()
}

///|
extern "js" fn sqlite_invoke(
  action : () -> Unit,
  refused : (SqliteError) -> Unit,
) -> Unit =
  #|(action, refused) => {
  #|  try { action(); }
  #|  catch (cause) { refused({cause}); }
  #|}

///|
extern "js" fn sqlite_exec(database : SqliteDatabase, sql : String) -> Bool = "(database, sql) => database.exec(sql) === undefined"

///|
extern "js" fn sqlite_active(database : SqliteDatabase) -> Bool =
  #|(database) => {
  #|  const active = database.isTransaction;
  #|  if (typeof active !== 'boolean') throw new TypeError('DatabaseSync transaction state is unavailable');
  #|  return active;
  #|}

///|
extern "js" fn sqlite_throw(error : SqliteError) -> Unit = "(error) => { throw error.cause; }"

///|
extern "js" fn sqlite_commit_error(error : SqliteError) -> SqliteCommitError = "(error) => error.cause"

///|
extern "js" fn sqlite_missing_cause() -> SqliteError = "() => ({cause: undefined})"

///|
extern "js" fn sqlite_has_cause(error : SqliteError) -> Bool = "(error) => error.cause !== undefined"

///|
extern "js" fn sqlite_unusable(code : String) -> SqliteError = "(code) => ({cause: Object.assign(new Error(code), {code})})"

///|
extern "js" fn sqlite_failure(
  code : String,
  operation : String,
  outcome : String,
  primary : SqliteError,
  rollback : SqliteError,
  state : SqliteError,
  usable : Bool,
) -> SqliteError =
  #|(code, operation, outcome, primary, rollback, state, connectionUsable) => {
  #|  const details = {code, operation, outcome, stateCause: state.cause, connectionUsable};
  #|  if (operation !== 'begin') details.rollbackCause = rollback.cause;
  #|  return {cause: Object.assign(new Error(code, {cause: primary.cause}), details)};
  #|}

///|
extern "js" fn sqlite_transaction_facade(
  run : (Bool, () -> Unit, () -> Unit) -> Unit,
  assert_usable : () -> Unit,
  usable : () -> Bool,
) -> SqliteTransaction =
  #|(run, assertUsable, usable) => Object.freeze({run, assertUsable, usable})
