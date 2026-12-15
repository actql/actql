///|
/// A transaction-local physical writer for a checked DOUBLE-only import.
type NumericAppender

///|
#borrow(database)
extern "C" fn numeric_vector_size_ffi(database : Database) -> Int32 = "actql_duckdb_numeric_vector_size"

///|
#borrow(database, table)
extern "C" fn numeric_appender_open_ffi(
  database : Database,
  table : Bytes,
  length : Int32,
  columns : Int32,
) -> NumericAppender = "actql_duckdb_numeric_appender_open"

///|
#borrow(appender, values, valid)
extern "C" fn numeric_appender_append_ffi(
  appender : NumericAppender,
  values : FixedArray[Double],
  valid : FixedArray[UInt64],
  stride : Int32,
  rows : Int32,
) -> Bool = "actql_duckdb_numeric_appender_append"

///|
#borrow(appender)
extern "C" fn numeric_appender_status_ffi(appender : NumericAppender) -> Int32 = "actql_duckdb_numeric_appender_status"

///|
#borrow(appender)
extern "C" fn numeric_appender_error_ffi(appender : NumericAppender) -> Bytes = "actql_duckdb_numeric_appender_error"

///|
#borrow(appender)
extern "C" fn numeric_appender_close_ffi(appender : NumericAppender) -> Bool = "actql_duckdb_numeric_appender_close"

///|
pub fn Database::numeric_vector_size(self : Database) -> Int32 {
  numeric_vector_size_ffi(self)
}

///|
fn numeric_appender_issue(appender : NumericAppender) -> NativeDuckDBIssue {
  observed_native_duckdb_failure(numeric_appender_status_ffi(appender), () => {
    decode_message(numeric_appender_error_ffi(appender))
  })
}

///|
pub fn Database::open_numeric_appender(
  self : Database,
  table : String,
  columns : Int32,
) -> Result[NumericAppender, NativeDuckDBIssue] {
  let name = @utf8.encode(table)
  let appender = numeric_appender_open_ffi(self, name, name.length(), columns)
  if numeric_appender_status_ffi(appender) == 0 {
    Ok(appender)
  } else {
    Err(numeric_appender_issue(appender))
  }
}

///|
pub fn NumericAppender::append_columns(
  self : NumericAppender,
  values : FixedArray[Double],
  valid : FixedArray[UInt64],
  stride : Int32,
  rows : Int32,
) -> Result[Unit, NativeDuckDBIssue] {
  if numeric_appender_append_ffi(self, values, valid, stride, rows) {
    Ok(())
  } else {
    Err(numeric_appender_issue(self))
  }
}

///|
pub fn NumericAppender::close(
  self : NumericAppender,
) -> Result[Unit, NativeDuckDBIssue] {
  if numeric_appender_close_ffi(self) {
    Ok(())
  } else {
    Err(numeric_appender_issue(self))
  }
}
