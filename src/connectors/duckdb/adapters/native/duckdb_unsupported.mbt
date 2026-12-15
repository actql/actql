///|
/// Non-native targets expose the same capability surface but cannot construct
/// native resource handles.
type Library

///|
type Database

///|
type Query

///|
pub fn load_library(_path : String) -> Result[Library, NativeDuckDBIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn load_verified_component(
  _source : @bundle.NativeRuntimeBundleComponentSource,
  _crypto : @signature.Library,
) -> Result[Library, NativeDuckDBIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Library::version(_self : Library) -> String {
  ""
}

///|
pub fn Library::open_database(
  _self : Library,
  limits : NativeDuckDBOpenLimits,
  path~ : String = "",
) -> Result[Database, NativeDuckDBIssue] {
  ignore(limits)
  ignore(path)
  Err(UnsupportedTarget)
}

///|
pub fn Database::query_i64(
  _self : Database,
  sql : String,
) -> Result[Int64, NativeDuckDBIssue] {
  ignore(sql)
  Err(UnsupportedTarget)
}

///|
pub fn Database::begin_transaction(
  _self : Database,
) -> Result[Unit, NativeDuckDBIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Database::commit_transaction(
  _self : Database,
) -> Result[Unit, NativeDuckDBIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Database::rollback_transaction(
  _self : Database,
) -> Result[Unit, NativeDuckDBIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Database::stream_query(
  _self : Database,
  sql : String,
  max_columns : Int32,
  max_rows : Int64,
  max_chunk_rows : Int32,
  max_chunk_bytes : Int32,
) -> Result[Query, NativeDuckDBIssue] {
  ignore(sql)
  ignore(max_columns)
  ignore(max_rows)
  ignore(max_chunk_rows)
  ignore(max_chunk_bytes)
  Err(UnsupportedTarget)
}

///|
pub fn Database::prepare_stream_query(
  _self : Database,
  sql : String,
  max_columns : Int32,
  max_rows : Int64,
  max_chunk_rows : Int32,
  max_chunk_bytes : Int32,
) -> Result[Query, NativeDuckDBIssue] {
  ignore(sql)
  ignore(max_columns)
  ignore(max_rows)
  ignore(max_chunk_rows)
  ignore(max_chunk_bytes)
  Err(UnsupportedTarget)
}

///|
pub fn Query::parameter_count(_self : Query) -> Int32 {
  0
}

///|
pub fn Query::bind_parameter(
  _self : Query,
  index : Int32,
  parameter : NativeDuckDBParameter,
) -> Result[Unit, NativeDuckDBIssue] {
  ignore(index)
  ignore(parameter)
  Err(UnsupportedTarget)
}

///|
pub fn Query::execute(_self : Query) -> Result[Unit, NativeDuckDBIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Query::fields_json(_self : Query) -> Result[String, NativeDuckDBIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Query::next(
  _self : Query,
) -> Result[NativeDuckDBChunk?, NativeDuckDBIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Query::reset_after_drain(
  _self : Query,
) -> Result[Unit, NativeDuckDBIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn Query::close(_self : Query) -> Bool {
  false
}

///|
pub fn Database::close(_self : Database) -> Unit {
  ()
}

///|
// MoonBit does not support target-conditional imports. Keep the common package
// interface identical without hiding that the UTF-8 conversion is native-only.
#warnings("-unused_value")
fn retain_native_import() -> Unit {
  ignore(@utf8.encode(""))
}

///|
type NumericAppender

///|
pub fn Database::numeric_vector_size(_self : Database) -> Int32 {
  0
}

///|
pub fn Database::open_numeric_appender(
  _self : Database,
  _table : String,
  _columns : Int32,
) -> Result[NumericAppender, NativeDuckDBIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NumericAppender::append_columns(
  _self : NumericAppender,
  _values : FixedArray[Double],
  _valid : FixedArray[UInt64],
  _stride : Int32,
  _rows : Int32,
) -> Result[Unit, NativeDuckDBIssue] {
  Err(UnsupportedTarget)
}

///|
pub fn NumericAppender::close(
  _self : NumericAppender,
) -> Result[Unit, NativeDuckDBIssue] {
  Err(UnsupportedTarget)
}
