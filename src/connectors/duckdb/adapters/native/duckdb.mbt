///|
#derive(Eq, Debug)
pub(all) enum NativeDuckDBIssue {
  UnsupportedTarget
  InvalidLimits
  LibraryLoad(String)
  DatabaseOpen(String)
  Query(String)
  CapacityExceeded
  Closed
}

///|
/// Physical engine allocation selected before opening DuckDB. The enclosing
/// execution reservation also includes the Connector's separate scratch.
#derive(Eq, Debug)
pub(all) struct NativeDuckDBOpenLimits {
  memory_bytes : Int64
  threads : Int32
  external_access : Bool
  read_only : Bool
}

///|
pub fn restricted_open_limits(memory_bytes : Int64) -> NativeDuckDBOpenLimits {
  { memory_bytes, threads: 1, external_access: false, read_only: false, }
}

///|
/// One bounded physical DuckDB batch. `columns_json` is connector-private
/// column-major transport, not canonical ActQL data or completion evidence.
#derive(Eq, Debug)
pub(all) struct NativeDuckDBChunk {
  row_count : Int32
  columns_json : String
}

///|
/// One already admitted physical value for a prepared DuckDB parameter. This
/// is an adapter value, not a logical ActQL value or an admission shortcut.
#derive(Eq, Debug)
pub(all) enum NativeDuckDBParameter {
  NullValue
  BooleanValue(Bool)
  DoubleValue(Double)
  TextValue(String)
  DecimalValue(String, Int32, Int32)
  DateValue(Int32)
  TimestampValue(Int64)
}

///|
pub fn observed_native_duckdb_failure(
  status : Int32,
  error : () -> String,
) -> NativeDuckDBIssue {
  match @operation.classify_fetch(false, 0L, true, status == 3, status == 2) {
    ReadCapacity => CapacityExceeded
    ReadClosed => Closed
    _ => Query(error())
  }
}
