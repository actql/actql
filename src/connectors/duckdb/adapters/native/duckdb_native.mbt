///|
/// Native DuckDB runtime library loaded from an explicitly selected path.
/// The loader is physical adapter code; query admission remains in the
/// portable Connector packages.
type Library

///|
/// Native DuckDB database and connection owned by one runtime library.
type Database

///|
/// One streaming query owned by its database connection. The query retains
/// the database until explicit close or finalization and never materializes
/// the complete result in the Host process.
struct Query {
  raw : NativeQuery
  limits : @operation.ReadLimits
  mut budget : @operation.ReadBudget
  mut binding : @operation.BindingOrder
  max_chunk_rows : Int32
  max_chunk_bytes : Int32
  mut columns : Int64
  mut chunk_remaining : Int64
  mut failure : NativeDuckDBIssue?
  mut finished : Bool
}

///|
priv type NativeQuery

///|
priv type VerifiedLibraryCandidate

///|
#borrow(root, name)
extern "C" fn open_candidate_ffi(
  root : Bytes,
  root_length : Int32,
  name : Bytes,
  name_length : Int32,
  device : UInt64,
  inode : UInt64,
  maximum : Int64,
) -> VerifiedLibraryCandidate = "actql_native_duckdb_open_candidate"

///|
#borrow(candidate)
extern "C" fn candidate_ready_ffi(candidate : VerifiedLibraryCandidate) -> Bool = "actql_native_duckdb_candidate_ready"

///|
#borrow(candidate)
extern "C" fn candidate_error_ffi(
  candidate : VerifiedLibraryCandidate,
) -> Bytes = "actql_native_duckdb_candidate_error"

///|
#borrow(candidate)
extern "C" fn candidate_next_ffi(candidate : VerifiedLibraryCandidate) -> Int32 = "actql_native_duckdb_candidate_next"

///|
#borrow(candidate)
extern "C" fn candidate_chunk_ffi(
  candidate : VerifiedLibraryCandidate,
) -> Bytes = "actql_native_duckdb_candidate_chunk"

///|
#borrow(candidate)
extern "C" fn candidate_total_ffi(
  candidate : VerifiedLibraryCandidate,
) -> Int64 = "actql_native_duckdb_candidate_total"

///|
#borrow(candidate)
extern "C" fn candidate_close_ffi(
  candidate : VerifiedLibraryCandidate,
) -> Int32 = "actql_native_duckdb_candidate_close"

///|
#borrow(candidate)
extern "C" fn candidate_load_ffi(
  candidate : VerifiedLibraryCandidate,
) -> Library = "actql_native_duckdb_candidate_load"

///|
#borrow(path)
extern "C" fn load_library_ffi(path : Bytes, length : Int32) -> Library = "actql_native_duckdb_load_library"

///|
#borrow(library)
extern "C" fn library_ready_ffi(library : Library) -> Bool = "actql_native_duckdb_library_ready"

///|
#borrow(library)
extern "C" fn library_error_ffi(library : Library) -> Bytes = "actql_native_duckdb_library_error"

///|
#borrow(library)
extern "C" fn library_version_ffi(library : Library) -> Bytes = "actql_native_duckdb_library_version"

///|
#borrow(library, path)
extern "C" fn open_database_ffi(
  library : Library,
  path : Bytes,
  length : Int32,
  memory_bytes : Int64,
  threads : Int32,
  external_access : Bool,
  read_only : Bool,
) -> Database = "actql_native_duckdb_open_database"

///|
#borrow(database)
extern "C" fn database_ready_ffi(database : Database) -> Bool = "actql_native_duckdb_database_ready"

///|
#borrow(database)
extern "C" fn database_error_ffi(database : Database) -> Bytes = "actql_native_duckdb_database_error"

///|
#borrow(database, sql)
extern "C" fn query_i64_ffi(
  database : Database,
  sql : Bytes,
  length : Int32,
) -> Int64 = "actql_native_duckdb_query_i64"

///|
#borrow(database)
extern "C" fn query_ok_ffi(database : Database) -> Bool = "actql_native_duckdb_query_ok"

///|
#borrow(database)
extern "C" fn transaction_ffi(database : Database, action : Int32) -> Bool = "actql_native_duckdb_transaction"

///|
#borrow(database, sql)
extern "C" fn prepare_stream_query_ffi(
  database : Database,
  sql : Bytes,
  length : Int32,
) -> NativeQuery = "actql_native_duckdb_prepare_stream_query"

///|
#borrow(query)
extern "C" fn stream_query_parameter_count_ffi(query : NativeQuery) -> Int64 = "actql_native_duckdb_stream_query_parameter_count"

///|
#borrow(query)
extern "C" fn bind_null_ffi(query : NativeQuery, index : Int32) -> Bool = "actql_native_duckdb_stream_query_bind_null"

///|
#borrow(query)
extern "C" fn bind_boolean_ffi(
  query : NativeQuery,
  index : Int32,
  value : Int32,
) -> Bool = "actql_native_duckdb_stream_query_bind_boolean"

///|
#borrow(query)
extern "C" fn bind_double_ffi(
  query : NativeQuery,
  index : Int32,
  value : Double,
) -> Bool = "actql_native_duckdb_stream_query_bind_double"

///|
#borrow(query, value)
extern "C" fn bind_text_ffi(
  query : NativeQuery,
  index : Int32,
  value : Bytes,
  length : Int32,
) -> Bool = "actql_native_duckdb_stream_query_bind_text"

///|
#borrow(query)
extern "C" fn bind_date_ffi(
  query : NativeQuery,
  index : Int32,
  days : Int32,
) -> Bool = "actql_native_duckdb_stream_query_bind_date"

///|
#borrow(query)
extern "C" fn bind_timestamp_ffi(
  query : NativeQuery,
  index : Int32,
  micros : Int64,
) -> Bool = "actql_native_duckdb_stream_query_bind_timestamp"

///|
#borrow(query, coefficient)
extern "C" fn bind_decimal_ffi(
  query : NativeQuery,
  index : Int32,
  coefficient : Bytes,
  length : Int32,
  width : Int32,
  scale : Int32,
) -> Bool = "actql_native_duckdb_stream_query_bind_decimal"

///|
#borrow(query)
extern "C" fn execute_stream_query_ffi(query : NativeQuery) -> Bool = "actql_native_duckdb_stream_query_execute"

///|
#borrow(query)
extern "C" fn reset_stream_query_ffi(query : NativeQuery) -> Bool = "actql_native_duckdb_stream_query_reset"

///|
#borrow(query)
extern "C" fn stream_query_ready_ffi(query : NativeQuery) -> Bool = "actql_native_duckdb_stream_query_ready"

///|
#borrow(query)
extern "C" fn stream_query_accepting_ffi(query : NativeQuery) -> Bool = "actql_native_duckdb_stream_query_accepting"

///|
#borrow(query)
extern "C" fn stream_query_executed_ffi(query : NativeQuery) -> Bool = "actql_native_duckdb_stream_query_executed"

///|
#borrow(query)
extern "C" fn stream_query_error_ffi(query : NativeQuery) -> Bytes = "actql_native_duckdb_stream_query_error"

///|
#borrow(query)
extern "C" fn stream_query_fields_ffi(query : NativeQuery) -> Bytes = "actql_native_duckdb_stream_query_fields"

///|
#borrow(query)
extern "C" fn stream_query_next_ffi(
  query : NativeQuery,
  rows : Int32,
  bytes : Int32,
) -> Bytes = "actql_native_duckdb_stream_query_next"

///|
#borrow(query)
extern "C" fn stream_query_columns_ffi(query : NativeQuery) -> Int64 = "actql_native_duckdb_stream_query_columns"

///|
#borrow(query)
extern "C" fn stream_query_prepare_fields_ffi(
  query : NativeQuery,
  bytes : Int32,
) -> Bool = "actql_native_duckdb_stream_query_prepare_fields"

///|
#borrow(query)
extern "C" fn stream_query_probe_ffi(query : NativeQuery) -> Int64 = "actql_native_duckdb_stream_query_probe"

///|
#borrow(query)
extern "C" fn stream_query_chunk_columns_ffi(query : NativeQuery) -> Int64 = "actql_native_duckdb_stream_query_chunk_columns"

///|
#borrow(query)
extern "C" fn stream_query_release_chunk_ffi(query : NativeQuery) -> Unit = "actql_native_duckdb_stream_query_release_chunk"

///|
#borrow(query)
extern "C" fn stream_query_status_ffi(query : NativeQuery) -> Int32 = "actql_native_duckdb_stream_query_status"

///|
#borrow(query)
extern "C" fn close_stream_query_ffi(query : NativeQuery) -> Bool = "actql_native_duckdb_close_stream_query"

///|
#borrow(database)
extern "C" fn close_database_ffi(database : Database) -> Unit = "actql_native_duckdb_close_database"

///|
fn decode_message(bytes : Bytes) -> String {
  @utf8.decode_lossy(bytes)
}

///|
pub fn load_library(path : String) -> Result[Library, NativeDuckDBIssue] {
  let encoded = @utf8.encode(path)
  let library = load_library_ffi(encoded, encoded.length())
  if library_ready_ffi(library) {
    Ok(library)
  } else {
    Err(LibraryLoad(decode_message(library_error_ffi(library))))
  }
}

///|
/// Hash the exact Store-owned component on a held descriptor before dlopen.
/// The signed component identity is supplied by the admitted bundle Store,
/// not by a caller-selected path or digest.
pub fn load_verified_component(
  source : @bundle.NativeRuntimeBundleComponentSource,
  crypto : @signature.Library,
) -> Result[Library, NativeDuckDBIssue] {
  let (_, role, expected_cid, expected_bytes, name, generation, offset) = @bundle.native_bundle_component_source_projection(
    source,
  )
  let root = @bundle.native_bundle_component_source_root(source)
  if expected_bytes <= 0L ||
    generation.size != expected_bytes ||
    offset != 0L ||
    role != "duckdb_library" ||
    expected_cid.length() != 71 ||
    !expected_cid.has_prefix("sha256:") {
    return Err(LibraryLoad("invalid DuckDB library component"))
  }
  let encoded_root = @utf8.encode(root)
  let encoded_name = @utf8.encode(name)
  let candidate = open_candidate_ffi(
    encoded_root,
    encoded_root.length(),
    encoded_name,
    encoded_name.length(),
    generation.device,
    generation.inode,
    expected_bytes,
  )
  if !candidate_ready_ffi(candidate) {
    return Err(LibraryLoad(decode_message(candidate_error_ffi(candidate))))
  }
  let hash = match crypto.sha256_hasher() {
    Ok(value) => value
    Err(_) => {
      ignore(candidate_close_ffi(candidate))
      return Err(LibraryLoad("DuckDB library hash initialization failed"))
    }
  }
  let mut issue : String? = None
  let mut finished = false
  while !finished && issue is None {
    match candidate_next_ffi(candidate) {
      0 => {
        let chunk = candidate_chunk_ffi(candidate)
        if chunk.is_empty() || chunk.length() > 65536 {
          issue = Some("invalid DuckDB library chunk")
        } else {
          match hash.update(chunk) {
            Ok(_) => ()
            Err(_) => issue = Some("DuckDB library hash failed")
          }
        }
      }
      1 => finished = true
      _ => issue = Some(decode_message(candidate_error_ffi(candidate)))
    }
  }
  if issue is Some(message) {
    ignore(candidate_close_ffi(candidate))
    return Err(LibraryLoad(message))
  }
  let matched = match hash.finish_hex() {
    Ok(value) => "sha256:" + value == expected_cid
    Err(_) => {
      ignore(candidate_close_ffi(candidate))
      return Err(LibraryLoad("DuckDB library hash failed"))
    }
  }
  if candidate_total_ffi(candidate) != expected_bytes || !matched {
    ignore(candidate_close_ffi(candidate))
    return Err(LibraryLoad("DuckDB library component mismatch"))
  }
  let library = candidate_load_ffi(candidate)
  if library_ready_ffi(library) {
    Ok(library)
  } else {
    Err(LibraryLoad(decode_message(library_error_ffi(library))))
  }
}

///|
pub fn Library::version(self : Library) -> String {
  decode_message(library_version_ffi(self))
}

///|
pub fn Library::open_database(
  self : Library,
  limits : NativeDuckDBOpenLimits,
  path~ : String = "",
) -> Result[Database, NativeDuckDBIssue] {
  if limits.memory_bytes <= 0L ||
    limits.threads <= 0 ||
    (limits.read_only && path == "") {
    return Err(InvalidLimits)
  }
  let encoded = @utf8.encode(path)
  let database = open_database_ffi(
    self,
    encoded,
    encoded.length(),
    limits.memory_bytes,
    limits.threads,
    limits.external_access,
    limits.read_only,
  )
  if database_ready_ffi(database) {
    Ok(database)
  } else {
    Err(DatabaseOpen(decode_message(database_error_ffi(database))))
  }
}

///|
pub fn Database::query_i64(
  self : Database,
  sql : String,
) -> Result[Int64, NativeDuckDBIssue] {
  let encoded = @utf8.encode(sql)
  let value = query_i64_ffi(self, encoded, encoded.length())
  if query_ok_ffi(self) {
    Ok(value)
  } else {
    Err(Query(decode_message(database_error_ffi(self))))
  }
}

///|
fn Database::transaction(
  self : Database,
  action : Int32,
) -> Result[Unit, NativeDuckDBIssue] {
  if transaction_ffi(self, action) {
    Ok(())
  } else {
    Err(Query(decode_message(database_error_ffi(self))))
  }
}

///|
pub fn Database::begin_transaction(
  self : Database,
) -> Result[Unit, NativeDuckDBIssue] {
  self.transaction(0)
}

///|
pub fn Database::commit_transaction(
  self : Database,
) -> Result[Unit, NativeDuckDBIssue] {
  self.transaction(1)
}

///|
pub fn Database::rollback_transaction(
  self : Database,
) -> Result[Unit, NativeDuckDBIssue] {
  self.transaction(2)
}

///|
/// Prepare a bounded streaming query. SQL and parameter admission remain the
/// owning Connector's responsibility. The physical adapter requires exact,
/// ordered binding before execution and exposes no result before then.
pub fn Database::prepare_stream_query(
  self : Database,
  sql : String,
  max_columns : Int32,
  max_rows : Int64,
  max_chunk_rows : Int32,
  max_chunk_bytes : Int32,
) -> Result[Query, NativeDuckDBIssue] {
  if sql.is_empty() ||
    max_columns < 0 ||
    max_rows < 0L ||
    max_chunk_rows < 1 ||
    max_chunk_bytes < 1 {
    return Err(InvalidLimits)
  }
  let encoded = @utf8.encode(sql)
  let raw = prepare_stream_query_ffi(self, encoded, encoded.length())
  if !stream_query_ready_ffi(raw) {
    let issue = stream_failure(raw)
    close_stream_query_ffi(raw) |> ignore
    return Err(issue)
  }
  let limits : @operation.ReadLimits = {
    max_columns: max_columns.to_int64(),
    max_rows,
    max_cells: None,
    max_transport_bytes: None,
    max_container_bytes: None,
    max_native_vector_rows: None,
  }
  Ok({
    raw,
    limits,
    budget: @operation.ReadBudget::new(limits),
    binding: @operation.BindingOrder::new(stream_query_parameter_count_ffi(raw)),
    max_chunk_rows,
    max_chunk_bytes,
    columns: 0L,
    chunk_remaining: 0L,
    failure: None,
    finished: false,
  })
}

///|
/// Begin a zero-parameter streaming query.
pub fn Database::stream_query(
  self : Database,
  sql : String,
  max_columns : Int32,
  max_rows : Int64,
  max_chunk_rows : Int32,
  max_chunk_bytes : Int32,
) -> Result[Query, NativeDuckDBIssue] {
  let query = match
    self.prepare_stream_query(
      sql, max_columns, max_rows, max_chunk_rows, max_chunk_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if query.parameter_count() != 0 {
    query.close() |> ignore
    return Err(Query("DuckDB stream query requires parameters"))
  }
  match query.execute() {
    Ok(_) => Ok(query)
    Err(issue) => {
      query.close() |> ignore
      Err(issue)
    }
  }
}

///|
pub fn Query::parameter_count(self : Query) -> Int32 {
  stream_query_parameter_count_ffi(self.raw).to_int()
}

///|
pub fn Query::bind_parameter(
  self : Query,
  index : Int32,
  parameter : NativeDuckDBParameter,
) -> Result[Unit, NativeDuckDBIssue] {
  if !stream_query_accepting_ffi(self.raw) ||
    stream_query_executed_ffi(self.raw) {
    return self.refuse(Closed)
  }
  if !self.binding.allows(index.to_int64()) {
    return self.refuse(Query("DuckDB parameter binding is out of order"))
  }
  let raw = self.raw
  let bound = match parameter {
    NullValue => bind_null_ffi(raw, index)
    BooleanValue(value) =>
      bind_boolean_ffi(raw, index, if value { 1 } else { 0 })
    DoubleValue(value) => bind_double_ffi(raw, index, value)
    TextValue(value) => {
      let encoded = @utf8.encode(value)
      bind_text_ffi(raw, index, encoded, encoded.length())
    }
    DecimalValue(coefficient, width, scale) => {
      let encoded = @utf8.encode(coefficient)
      bind_decimal_ffi(raw, index, encoded, encoded.length(), width, scale)
    }
    DateValue(days) => bind_date_ffi(raw, index, days)
    TimestampValue(micros) => bind_timestamp_ffi(raw, index, micros)
  }
  if bound {
    self.binding.bound()
    Ok(())
  } else {
    self.refuse(stream_failure(raw))
  }
}

///|
fn stream_failure(raw : NativeQuery) -> NativeDuckDBIssue {
  observed_native_duckdb_failure(stream_query_status_ffi(raw), () => {
    decode_message(stream_query_error_ffi(raw))
  })
}

///|
fn[T] Query::refuse(
  self : Query,
  issue : NativeDuckDBIssue,
) -> Result[T, NativeDuckDBIssue] {
  self.failure = Some(issue)
  Err(issue)
}

///|
pub fn Query::execute(self : Query) -> Result[Unit, NativeDuckDBIssue] {
  if !stream_query_accepting_ffi(self.raw) {
    return self.refuse(Closed)
  }
  if !self.binding.complete() {
    return self.refuse(Query("DuckDB stream parameters are incomplete"))
  }
  let raw = self.raw
  if !execute_stream_query_ffi(raw) {
    return self.refuse(stream_failure(raw))
  }
  let columns = stream_query_columns_ffi(raw)
  if self.budget.observe_columns(columns) is Err(_) {
    return self.refuse(CapacityExceeded)
  }
  if !stream_query_prepare_fields_ffi(raw, self.max_chunk_bytes) {
    return self.refuse(stream_failure(raw))
  }
  self.columns = columns
  self.failure = None
  Ok(())
}

///|
pub fn Query::fields_json(self : Query) -> Result[String, NativeDuckDBIssue] {
  if !stream_query_executed_ffi(self.raw) {
    return match self.failure {
      Some(issue) => Err(issue)
      None => Err(stream_failure(self.raw))
    }
  }
  Ok(decode_message(stream_query_fields_ffi(self.raw)))
}

///|
pub fn Query::next(
  self : Query,
) -> Result[NativeDuckDBChunk?, NativeDuckDBIssue] {
  let raw = self.raw
  if !stream_query_executed_ffi(raw) {
    return match self.failure {
      Some(issue) => Err(issue)
      None => Err(stream_failure(raw))
    }
  }
  if self.failure is Some(issue) {
    return Err(issue)
  }
  if self.finished {
    return if stream_query_accepting_ffi(raw) { Ok(None) } else { Err(Closed) }
  }
  if self.chunk_remaining > 0L && !stream_query_accepting_ffi(raw) {
    return self.refuse(Closed)
  }
  while self.chunk_remaining == 0L {
    let available_rows = stream_query_probe_ffi(raw)
    let mut status = 0
    let mut error = ""
    if available_rows < 0L {
      status = stream_query_status_ffi(raw)
      if status != 2 && status != 3 {
        error = decode_message(stream_query_error_ffi(raw))
      }
    } else if stream_query_chunk_columns_ffi(raw) != self.columns {
      return self.refuse(Query("DuckDB chunk shape changed"))
    }
    match
      @operation.classify_fetch(
        available_rows >= 0L,
        available_rows,
        !error.is_empty() || status == 4,
        status == 3,
        status == 2,
      ) {
      EmptyChunk => stream_query_release_chunk_ffi(raw)
      EndOfResult => {
        self.finished = true
        return Ok(None)
      }
      ReadFailed => return self.refuse(Query(error))
      ReadClosed => return self.refuse(Closed)
      ReadCapacity => return self.refuse(CapacityExceeded)
      ResultRows => self.chunk_remaining = available_rows
    }
  }
  let rows = @operation.frame_rows(
    self.chunk_remaining,
    self.max_chunk_rows.to_int64(),
  )
  if self.budget.observe_rows(rows, self.columns) is Err(_) {
    return self.refuse(CapacityExceeded)
  }
  let bytes = stream_query_next_ffi(raw, rows.to_int(), self.max_chunk_bytes)
  if stream_query_status_ffi(raw) != 0 {
    return self.refuse(stream_failure(raw))
  }
  self.chunk_remaining -= rows
  Ok(Some({ row_count: rows.to_int(), columns_json: decode_message(bytes), }))
}

///|
/// Reuse only a fully drained execution on its original open connection.
/// Rebinding and result accounting begin again with the original limits.
pub fn Query::reset_after_drain(
  self : Query,
) -> Result[Unit, NativeDuckDBIssue] {
  if !stream_query_accepting_ffi(self.raw) {
    return self.refuse(Closed)
  }
  if !self.finished || self.failure is Some(_) {
    return Err(Query("DuckDB stream has not been drained"))
  }
  if !reset_stream_query_ffi(self.raw) {
    return self.refuse(stream_failure(self.raw))
  }
  self.budget = @operation.ReadBudget::new(self.limits)
  self.binding = @operation.BindingOrder::new(
    stream_query_parameter_count_ffi(self.raw),
  )
  self.columns = 0L
  self.chunk_remaining = 0L
  self.finished = false
  Ok(())
}

///|
pub fn Query::close(self : Query) -> Bool {
  if stream_query_ready_ffi(self.raw) {
    self.failure = Some(Closed)
  }
  close_stream_query_ffi(self.raw)
}

///|
pub fn Database::close(self : Database) -> Unit {
  close_database_ffi(self)
}
