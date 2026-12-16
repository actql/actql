///|
#external
pub type SqliteJournalDirectoryValue

///|
#external
pub type SqliteJournalDirectoryNames

///|
/// Keep every directory name for the existing Journal currentness check.
/// The original Dir owns the bounded scan and any unconfirmed close.
#export_name("clientInspectSqliteJournalDirectory")
pub fn client_inspect_sqlite_journal_directory(
  input : SqliteJournalDirectoryValue,
  open_directory : () -> SqliteJournalDirectoryValue,
) -> SqliteJournalDirectoryNames {
  let options = if sqlite_directory_is_undefined(input) {
    sqlite_directory_empty_options()
  } else {
    input
  }
  let max_entries = sqlite_directory_field(options, "maxEntries")
  let unavailable_code = sqlite_directory_field(options, "unavailableCode")
  let cleanup_code = sqlite_directory_field(options, "cleanupCode")
  let maximum = if sqlite_directory_is_undefined(max_entries) {
    100000.0
  } else if sqlite_directory_safe_integer(max_entries) {
    sqlite_directory_number(max_entries)
  } else {
    0.0
  }
  if maximum < 1.0 {
    sqlite_throw(
      sqlite_unusable("InvalidJournalDirectoryInspectionConfiguration"),
    )
    return sqlite_directory_names()
  }
  let unavailable = if sqlite_directory_is_undefined(unavailable_code) {
    sqlite_directory_code("JournalDirectoryInspectionUnavailable")
  } else {
    unavailable_code
  }
  let cleanup_failure = if sqlite_directory_is_undefined(cleanup_code) {
    sqlite_directory_code("JournalDirectoryInspectionCleanupPending")
  } else {
    cleanup_code
  }
  let original = Ref(Some(open_directory()))
  let original_close = Ref(None)
  fn capture_close(
    directory : SqliteJournalDirectoryValue,
  ) -> SqliteJournalDirectoryValue {
    match original_close.val {
      Some(captured) => captured
      None => {
        let selected = sqlite_directory_field(directory, "closeSync")
        if !sqlite_directory_callable(selected) {
          sqlite_throw(
            sqlite_directory_type_error("JournalDirectoryCloseUnavailable"),
          )
        }
        original_close.val = Some(selected)
        selected
      }
    }
  }
  fn close() {
    if original.val is Some(directory) {
      let observation = sqlite_directory_call(
        capture_close(directory),
        directory,
      )
      if !sqlite_directory_is_undefined(observation) {
        sqlite_throw(
          sqlite_directory_type_error("JournalDirectoryCleanupPending"),
        )
      }
      original.val = None
      original_close.val = None
    }
  }
  let result = sqlite_attempt(() => {
    let directory = original.val.unwrap()
    ignore(capture_close(directory))
    let read = sqlite_directory_field(directory, "readSync")
    if !sqlite_directory_callable(read) {
      sqlite_throw(
        sqlite_directory_type_error("JournalDirectoryReadUnavailable"),
      )
    }
    let entries = sqlite_directory_names()
    while true {
      let entry = sqlite_directory_call(read, directory)
      if sqlite_directory_end(entry) {
        break
      }
      if sqlite_directory_name_count(entries) == maximum {
        sqlite_throw(sqlite_directory_unavailable(unavailable))
      }
      sqlite_directory_append(entries, sqlite_directory_entry_name(entry))
    }
    sqlite_directory_sort(entries, (left, right) => left.lexical_compare(right))
    entries
  })
  match sqlite_attempt(close) {
    Ok(_) =>
      match result {
        Ok(entries) => entries
        Err(primary) => {
          sqlite_throw(primary)
          sqlite_directory_names()
        }
      }
    Err(first) => {
      let primary = match result {
        Ok(_) => first
        Err(cause) => cause
      }
      let latest = Ref(first)
      fn pending() {
        original.val is Some(_)
      }
      fn status() {
        let errors : FixedArray[SqliteError] = if sqlite_directory_same_error(
            first,
            latest.val,
          ) {
          [first]
        } else {
          [first, latest.val]
        }
        sqlite_directory_status(pending(), errors)
      }
      fn retry() {
        if sqlite_attempt(close) is Err(cause) {
          latest.val = cause
        }
        status()
      }
      sqlite_throw(
        sqlite_directory_cleanup_error(
          cleanup_failure, primary, pending, status, retry,
        ),
      )
      sqlite_directory_names()
    }
  }
}

///|
extern "js" fn sqlite_directory_empty_options() -> SqliteJournalDirectoryValue = "() => ({})"

///|
extern "js" fn sqlite_directory_field(
  value : SqliteJournalDirectoryValue,
  key : String,
) -> SqliteJournalDirectoryValue = "(value, key) => value[key]"

///|
extern "js" fn sqlite_directory_code(
  code : String,
) -> SqliteJournalDirectoryValue = "code => code"

///|
extern "js" fn sqlite_directory_is_undefined(
  value : SqliteJournalDirectoryValue,
) -> Bool = "value => value === undefined"

///|
extern "js" fn sqlite_directory_safe_integer(
  value : SqliteJournalDirectoryValue,
) -> Bool = "value => Number.isSafeInteger(value)"

///|
extern "js" fn sqlite_directory_number(
  value : SqliteJournalDirectoryValue,
) -> Double = "value => value"

///|
extern "js" fn sqlite_directory_callable(
  value : SqliteJournalDirectoryValue,
) -> Bool = "value => typeof value === 'function'"

///|
extern "js" fn sqlite_directory_call(
  callback : SqliteJournalDirectoryValue,
  directory : SqliteJournalDirectoryValue,
) -> SqliteJournalDirectoryValue = "(callback, directory) => Reflect.apply(callback, directory, [])"

///|
extern "js" fn sqlite_directory_end(
  value : SqliteJournalDirectoryValue,
) -> Bool = "value => value === null"

///|
extern "js" fn sqlite_directory_entry_name(
  value : SqliteJournalDirectoryValue,
) -> String = "entry => entry.name"

///|
extern "js" fn sqlite_directory_names() -> SqliteJournalDirectoryNames = "() => []"

///|
extern "js" fn sqlite_directory_name_count(
  entries : SqliteJournalDirectoryNames,
) -> Double = "entries => entries.length"

///|
extern "js" fn sqlite_directory_append(
  entries : SqliteJournalDirectoryNames,
  name : String,
) -> Unit = "(entries, name) => { entries.push(name); }"

///|
extern "js" fn sqlite_directory_sort(
  entries : SqliteJournalDirectoryNames,
  compare_names : (String, String) -> Int32,
) -> Unit = "(entries, compareNames) => { entries.sort(compareNames); }"

///|
extern "js" fn sqlite_directory_type_error(code : String) -> SqliteError = "code => ({cause: new TypeError(code)})"

///|
extern "js" fn sqlite_directory_unavailable(
  code : SqliteJournalDirectoryValue,
) -> SqliteError = "code => ({cause: Object.assign(new Error(code), {code})})"

///|
extern "js" fn sqlite_directory_same_error(
  first : SqliteError,
  latest : SqliteError,
) -> Bool = "(first, latest) => first.cause === latest.cause"

///|
extern "js" fn sqlite_directory_status(
  pending : Bool,
  errors : FixedArray[SqliteError],
) -> SqliteJournalDirectoryValue = "(pending, errors) => Object.freeze({pending, errors: Object.freeze(errors.map(error => error.cause))})"

///|
extern "js" fn sqlite_directory_cleanup_error(
  code : SqliteJournalDirectoryValue,
  primary : SqliteError,
  pending : () -> Bool,
  status : () -> SqliteJournalDirectoryValue,
  retry : () -> SqliteJournalDirectoryValue,
) -> SqliteError =
  #|(code, original, pending, status, retry) => {
  #|  const cause = Object.assign(new Error(code, {cause: original.cause}), {
  #|    code, primaryFailure: original.cause, cleanupHandle: Object.freeze({status, retry}),
  #|  });
  #|  Object.defineProperty(cause, 'cleanupPending', {get: pending});
  #|  return {cause};
  #|}
