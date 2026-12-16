///|
#external
pub type SqliteInspectionFileClose

///|
priv enum InspectionFileCloseState {
  Acquired
  Unconfirmed(SqliteError)
  Closed
}

///|
/// A numeric descriptor can already have been consumed when its close fails.
/// Retain the original outcome on both reentry and later cleanup attempts.
#export_name("clientRetainSqliteInspectionFileClose")
pub fn client_retain_sqlite_inspection_file_close(
  fd : Int32,
  close : SqliteInspectionFileClose,
) -> () -> Unit {
  let state = Ref(Acquired)
  () => {
    match state.val {
      Closed => ()
      Unconfirmed(cause) => sqlite_throw(cause)
      Acquired => {
        let unknown = sqlite_inspection_close_unknown()
        state.val = Unconfirmed(unknown)
        match
          sqlite_attempt(() => sqlite_inspection_close_original(close, fd)) {
          Ok(true) => state.val = Closed
          Ok(false) => sqlite_throw(unknown)
          Err(cause) => {
            state.val = Unconfirmed(cause)
            sqlite_throw(cause)
          }
        }
      }
    }
  }
}

///|
extern "js" fn sqlite_inspection_close_original(
  close : SqliteInspectionFileClose,
  fd : Int32,
) -> Bool = "(close, fd) => Reflect.apply(close, undefined, [fd]) === undefined"

///|
extern "js" fn sqlite_inspection_close_unknown() -> SqliteError = "() => ({cause: new TypeError('SqliteInspectionFileCloseUnknown')})"
