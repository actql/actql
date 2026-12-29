///|
#external
priv type SqliteValue

///|
#external
pub type SqlitePointBindings

///|
pub(all) enum SqlitePointIssue {
  PointHeaderInvalid
  PointChanged
  PointUnfunded
}

///|
struct SqliteRecordLoan {
  database : SqliteDatabase
  header : SqliteStatement
  body : SqliteStatement
  exact : SqliteStatement
  body_slice : Ref[SqliteStatement?]
  key_scan : Ref[SqliteStatement?]
  bounded_key_scan : Ref[SqliteStatement?]
  bounded_key_range : Ref[SqliteStatement?]
  pending_effect_holdings : Ref[SqliteStatement?]
  current : () -> NodeSqliteLoanIdentity
}

///|
/// Select pending holding keys through the combined catalog's partial index.
pub fn SqliteRecordLoan::pending_effect_holding_keys(
  self : Self,
  after : String,
  limit : Int32,
) -> FixedArray[String] {
  self.require_current()
  let statement = match self.pending_effect_holdings.val {
    Some(value) => value
    None => {
      let value = sqlite_prepare_record(
        self.database,
        READ_PENDING_EFFECT_HOLDINGS,
      )
      self.pending_effect_holdings.val = Some(value)
      value
    }
  }
  sqlite_pending_effect_holding_rows(statement, after, limit).map(row => {
    sqlite_text_value(sqlite_header_key(row))
  })
}

///|
extern "js" fn sqlite_pending_effect_holding_rows(
  statement : SqliteStatement,
  after : String,
  limit : Int32,
) -> FixedArray[SqliteRow] = "(statement, after, limit) => statement.all(after, limit)"

///|
struct SqliteRecordWriteLoan {
  records : SqliteRecordLoan
  insert : SqliteStatement
  replace : SqliteStatement
  replace_exact : Ref[SqliteStatement?]
  insert_if_absent : SqliteStatement
  remove : SqliteStatement
}

///|
pub(all) struct SqliteRecordPoint {
  revision : Int64
  body : Bytes
}

///|
pub struct SqliteRecordHeader {
  revision : Int64
  body_bytes : Int64
}

///|
/// Observe the physical row's key, revision and size without loading its body.
pub fn SqliteRecordLoan::observe(
  self : Self,
  namespace_name : String,
  key : String,
) -> Result[SqliteRecordHeader?, SqlitePointIssue] {
  self.require_current()
  let header = sqlite_point_header(self.header, namespace_name, key)
  if sqlite_row_missing(header) {
    return Ok(None)
  }
  let observed_key = sqlite_header_key(header)
  guard sqlite_value_is_text(observed_key) &&
    sqlite_text_value(observed_key) == key &&
    point_geometry(sqlite_header_revision(header), sqlite_header_extent(header))
    is Some((revision, extent)) else {
    return Err(PointHeaderInvalid)
  }
  Ok(Some({ revision, body_bytes: extent, }))
}

///|
pub fn SqliteRecordLoan::read(
  self : Self,
  namespace_name : String,
  key : String,
  max_body_bytes : Int64,
  fund : (Int64) -> Bool,
) -> Result[SqliteRecordPoint?, SqlitePointIssue] {
  let { revision, body_bytes: extent, } = match
    self.observe(namespace_name, key) {
    Ok(None) => return Ok(None)
    Ok(Some(header)) => header
    Err(issue) => return Err(issue)
  }
  guard extent <= max_body_bytes && fund(extent) else {
    return Err(PointUnfunded)
  }
  self.require_current()
  match copy_original_point(self.body, namespace_name, key, revision, extent) {
    Some(body) => Ok(Some({ revision, body, }))
    None => Err(PointChanged)
  }
}

///|
/// Copy a funded slice of an observed row without materializing its suffix.
pub fn SqliteRecordLoan::read_slice(
  self : Self,
  namespace_name : String,
  key : String,
  observed : SqliteRecordHeader,
  offset : Int32,
  length : Int32,
  fund : (Int64) -> Bool,
) -> Result[Bytes, SqlitePointIssue] {
  guard offset >= 0 &&
    length > 0 &&
    offset.to_int64() + length.to_int64() <= observed.body_bytes &&
    fund(length.to_int64()) else {
    return Err(PointUnfunded)
  }
  self.require_current()
  let statement = match self.body_slice.val {
    Some(statement) => statement
    None => {
      let statement = sqlite_prepare_record(
        self.database,
        (
          #|SELECT substr(body, ?5, ?6) AS body FROM main.actql_records
          #|WHERE namespace = ?1 AND record_key = ?2 AND revision = ?3 AND length(body) = ?4
        ),
      )
      self.body_slice.val = Some(statement)
      statement
    }
  }
  let row = sqlite_point_body_slice(
    statement,
    namespace_name,
    key,
    observed,
    offset.to_int64() + 1L,
    length,
  )
  guard !sqlite_row_missing(row) else { return Err(PointChanged) }
  let body = sqlite_body_value(row)
  guard sqlite_value_is_bytes(body) else { return Err(PointChanged) }
  let bytes = sqlite_bytes_value(body)
  if bytes.length() == length {
    Ok(bytes)
  } else {
    Err(PointChanged)
  }
}

///|
extern "js" fn sqlite_point_body_slice(
  statement : SqliteStatement,
  namespace_name : String,
  key : String,
  observed : SqliteRecordHeader,
  start : Int64,
  length : Int32,
) -> SqliteRow = "(statement, namespaceName, key, observed, start, length) => statement.get(namespaceName, key, observed.revision, observed.body_bytes, start, length)"

///|
/// Select the next bounded set of keys from one borrowed Read. The caller
/// reads and funds the corresponding bodies only when it needs them.
pub fn SqliteRecordLoan::keys_after(
  self : Self,
  namespace_name : String,
  after : String,
  limit : Int32,
  max_key_bytes? : Int32,
) -> FixedArray[String] {
  self.require_current()
  let rows = match max_key_bytes {
    None => {
      let scan = self.key_scan_statement(self.key_scan, false)
      sqlite_key_scan_rows(scan, namespace_name, after, limit)
    }
    Some(bytes) => {
      let scan = self.key_scan_statement(self.bounded_key_scan, true)
      sqlite_bounded_key_scan_rows(scan, bytes, namespace_name, after, limit)
    }
  }
  rows.map(row => sqlite_text_value(sqlite_header_key(row)))
}

///|
extern "js" fn sqlite_key_scan_rows(
  statement : SqliteStatement,
  namespace_name : String,
  after : String,
  count : Int32,
) -> FixedArray[SqliteRow] = "(statement, namespaceName, after, count) => statement.all(namespaceName, after, count)"

///|
/// Read between two exclusive keys using the namespace and key index. An
/// empty returned key reports an over-sized key, as in the forward scan.
pub fn SqliteRecordLoan::keys_between(
  self : Self,
  namespace_name : String,
  after : String,
  before : String,
  limit : Int32,
  max_key_bytes : Int32,
) -> FixedArray[String] {
  self.require_current()
  let scan = self.key_scan_statement(
    self.bounded_key_range,
    true,
    upper_bound=true,
  )
  sqlite_bounded_key_range_rows(
    scan, max_key_bytes, namespace_name, after, before, limit,
  ).map(row => sqlite_text_value(sqlite_header_key(row)))
}

///|
fn SqliteRecordLoan::key_scan_statement(
  self : Self,
  cached : Ref[SqliteStatement?],
  max_key : Bool,
  upper_bound~ : Bool = false,
) -> SqliteStatement {
  match cached.val {
    Some(statement) => statement
    None => {
      let statement = sqlite_prepare_record(
        self.database,
        @batch.buffered_scan_keys_sql(max_key, upper_bound),
      )
      cached.val = Some(statement)
      statement
    }
  }
}

///|
pub fn SqliteRecordLoan::matches(
  self : Self,
  namespace_name : String,
  key : String,
  original : SqliteRecordPoint?,
) -> Bool {
  self.require_current()
  match original {
    None =>
      sqlite_row_missing(sqlite_point_header(self.header, namespace_name, key))
    Some(point) =>
      !sqlite_row_missing(
        sqlite_point_exact(
          self.exact,
          namespace_name,
          key,
          point.revision,
          point.body,
        ),
      )
  }
}

///|
fn SqliteRecordLoan::require_current(self : Self) -> Unit {
  ignore((self.current)())
  if !sqlite_active(self.database) {
    sqlite_scope_refusal("LocalSqliteRecordTransactionRequired")
  }
}

///|
pub fn SqliteRecordWriteLoan::matches(
  self : Self,
  namespace_name : String,
  key : String,
  original : SqliteRecordPoint,
) -> Bool {
  self.records.matches(namespace_name, key, Some(original))
}

///|
pub fn SqliteRecordWriteLoan::stage(
  self : Self,
  namespace_name : String,
  key : String,
  expected_revision : Int64?,
  body : Bytes,
) -> Bool {
  self.records.require_current()
  match expected_revision {
    None => {
      let mutation : @batch.RecordMutation = InsertRecord
      mutation.changed_rows(
        sqlite_insert_record(self.insert, namespace_name, key, body),
      )
      is Ok(_)
    }
    Some(revision) => {
      let mutation : @batch.RecordMutation = ReplaceRecord(revision)
      mutation.changed_rows(
        sqlite_change_record(self.replace, namespace_name, key, revision, body),
      )
      is Ok(_)
    }
  }
}

///|
pub fn SqliteRecordWriteLoan::replace_exact_at(
  self : Self,
  namespace_name : String,
  key : String,
  original : SqliteRecordPoint,
  revision : Int64,
  body : Bytes,
) -> Bool {
  self.records.require_current()
  let statement = match self.replace_exact.val {
    Some(statement) => statement
    None => {
      let statement = sqlite_prepare_record(
        self.records.database,
        REPLACE_EXACT_RECORD,
      )
      self.replace_exact.val = Some(statement)
      statement
    }
  }
  let mutation : @batch.RecordMutation = ReplaceRecord(original.revision)
  mutation.changed_rows(
    sqlite_replace_exact_record(
      statement, namespace_name, key, original, revision, body,
    ),
  )
  is Ok(_)
}

///|
pub fn SqliteRecordWriteLoan::remove_exact(
  self : Self,
  namespace_name : String,
  key : String,
  original : SqliteRecordPoint,
) -> Bool {
  self.records.require_current()
  let mutation : @batch.RecordMutation = RemoveRecord(original.revision)
  mutation.changed_rows(
    sqlite_change_record(
      self.remove,
      namespace_name,
      key,
      original.revision,
      original.body,
    ),
  )
  is Ok(_)
}

///|
pub fn SqliteRecordWriteLoan::insert_if_absent(
  self : Self,
  namespace_name : String,
  key : String,
  body : Bytes,
) -> Bool {
  self.records.require_current()
  let mutation : @batch.RecordMutation = InsertRecord
  mutation.changed_rows(
    sqlite_insert_record(self.insert_if_absent, namespace_name, key, body),
  )
  is Ok(_)
}

///|
/// Borrow each bounded pending Content record from the Write that retires it.
pub fn SqliteRecordWriteLoan::scan_pending_content(
  self : Self,
  max_body_bytes : Int32,
) -> (String) -> Result[(String, Bytes)?, SqlitePointIssue] {
  self.records.require_current()
  let statement = sqlite_prepare_record(
    self.records.database,
    READ_PENDING_CONTENT,
  )
  after => {
    self.records.require_current()
    let row = sqlite_record_after(statement, max_body_bytes, after)
    if sqlite_row_missing(row) {
      return Ok(None)
    }
    let key = sqlite_header_key(row)
    let body = sqlite_body_value(row)
    guard sqlite_value_is_text(key) else { return Err(PointHeaderInvalid) }
    guard sqlite_value_is_bytes(body) else { return Err(PointUnfunded) }
    Ok(Some((sqlite_text_value(key), sqlite_bytes_value(body))))
  }
}

///|
#export_name("clientBindNodeSqliteRecordPoints")
pub fn client_bind_node_sqlite_record_points(
  database : SqliteDatabase,
) -> SqlitePointBindings {
  let header = sqlite_prepare_record(
    database,
    @batch.buffered_point_header_sql(false),
  )
  sqlite_read_integer_columns(header)
  let body = sqlite_prepare_record(
    database,
    @batch.buffered_point_copy_sql(false),
  )
  let exact = sqlite_prepare_record(database, @batch.select_exact_guards(1))
  let scan_header = sqlite_prepare_record(
    database,
    @batch.buffered_scan_header_sql(),
  )
  sqlite_read_integer_columns(scan_header)
  let scan_body = sqlite_prepare_record(
    database,
    @batch.buffered_scan_copy_sql(),
  )
  let body_slice = Ref(None)
  // The connection owns these statements. Each loan still checks its own
  // lifetime before using them.
  let key_scan = Ref(None)
  let bounded_key_scan = Ref(None)
  let bounded_key_range = Ref(None)
  let pending_effect_holdings = Ref(None)
  let replace_exact = Ref(None)
  let custody : SqlitePointCustody = {
    database,
    header,
    body,
    singleton_header: Ref(None),
    singleton_body: Ref(None),
    scan_header,
    scan_body,
    originals: sqlite_create_header_origins(),
  }
  let bind = current => {
    database,
    header,
    body,
    exact,
    body_slice,
    key_scan,
    bounded_key_scan,
    bounded_key_range,
    pending_effect_holdings,
    current,
  }
  sqlite_point_bindings(
    bind,
    (current, insert, replace, insert_if_absent, remove) => {
      records: bind(current),
      insert,
      replace,
      replace_exact,
      insert_if_absent,
      remove,
    },
    (scope, namespace_name, key, kind) => {
      custody.observe(scope, namespace_name, key, sqlite_read_target(kind))
    },
    (scope, namespace_name, key, kind, original) => {
      custody.copy(
        scope,
        namespace_name,
        key,
        sqlite_read_target(kind),
        original,
      )
    },
    (scope, namespace_name, key, revision, extent) => {
      custody.remember(scope, namespace_name, key, Key, key, revision, extent)
    },
    guards => match_original_guards(database, exact, guards),
  )
}

///|
extern "js" fn sqlite_prepare_record(
  database : SqliteDatabase,
  sql : String,
) -> SqliteStatement = "(database, sql) => database.prepare(sql)"

///|
extern "js" fn sqlite_bounded_key_scan_rows(
  statement : SqliteStatement,
  max_key_bytes : Int32,
  namespace_name : String,
  after : String,
  limit : Int32,
) -> FixedArray[SqliteRow] = "(statement, bytes, namespaceName, after, limit) => statement.all(bytes, namespaceName, after, limit)"

///|
extern "js" fn sqlite_bounded_key_range_rows(
  statement : SqliteStatement,
  max_key_bytes : Int32,
  namespace_name : String,
  after : String,
  before : String,
  limit : Int32,
) -> FixedArray[SqliteRow] = "(statement, bytes, namespaceName, after, before, limit) => statement.all(bytes, namespaceName, after, before, limit)"

///|
extern "js" fn sqlite_read_integer_columns(statement : SqliteStatement) -> Unit = "(statement) => { statement.setReadBigInts(true); }"

///|
extern "js" fn sqlite_point_header(
  statement : SqliteStatement,
  namespace_name : String,
  key : String,
) -> SqliteRow = "(statement, namespaceName, key) => statement.get(namespaceName, key)"

///|
extern "js" fn sqlite_record_after(
  statement : SqliteStatement,
  max_body_bytes : Int32,
  after : String,
) -> SqliteRow = "(statement, bodyBytes, after) => statement.get(bodyBytes, after)"

///|
extern "js" fn sqlite_point_body(
  statement : SqliteStatement,
  namespace_name : String,
  key : String,
  revision : Int64,
  body_bytes : Int64,
) -> SqliteRow = "(statement, namespaceName, key, revision, bodyBytes) => statement.get(namespaceName, key, revision, bodyBytes)"

///|
extern "js" fn sqlite_point_exact(
  statement : SqliteStatement,
  namespace_name : String,
  key : String,
  revision : Int64,
  body : Bytes,
) -> SqliteRow = "(statement, namespaceName, key, revision, body) => statement.get(namespaceName, key, revision, body)"

///|
extern "js" fn sqlite_insert_record_changes(
  statement : SqliteStatement,
  namespace_name : String,
  key : String,
  body : Bytes,
) -> SqliteValue = "(statement, namespaceName, key, body) => statement.run(namespaceName, key, body).changes"

///|
fn sqlite_insert_record(
  statement : SqliteStatement,
  namespace_name : String,
  key : String,
  body : Bytes,
) -> Int64 {
  sqlite_affected_row_count(
    sqlite_insert_record_changes(statement, namespace_name, key, body),
  )
}

///|
extern "js" fn sqlite_change_record_changes(
  statement : SqliteStatement,
  namespace_name : String,
  key : String,
  revision : Int64,
  body : Bytes,
) -> SqliteValue = "(statement, namespaceName, key, revision, body) => statement.run(namespaceName, key, revision, body).changes"

///|
fn sqlite_change_record(
  statement : SqliteStatement,
  namespace_name : String,
  key : String,
  revision : Int64,
  body : Bytes,
) -> Int64 {
  sqlite_affected_row_count(
    sqlite_change_record_changes(statement, namespace_name, key, revision, body),
  )
}

///|
extern "js" fn sqlite_replace_exact_record_changes(
  statement : SqliteStatement,
  namespace_name : String,
  key : String,
  original : SqliteRecordPoint,
  revision : Int64,
  body : Bytes,
) -> SqliteValue = "(statement, namespaceName, key, original, revision, body) => statement.run(namespaceName, key, original.revision, original.body, revision, body).changes"

///|
fn sqlite_replace_exact_record(
  statement : SqliteStatement,
  namespace_name : String,
  key : String,
  original : SqliteRecordPoint,
  revision : Int64,
  body : Bytes,
) -> Int64 {
  sqlite_affected_row_count(
    sqlite_replace_exact_record_changes(
      statement, namespace_name, key, original, revision, body,
    ),
  )
}

///|
extern "js" fn sqlite_row_missing(row : SqliteRow) -> Bool = "(row) => row === undefined"

///|
extern "js" fn sqlite_header_key(row : SqliteRow) -> SqliteValue = "(row) => row.record_key"

///|
extern "js" fn sqlite_header_revision(row : SqliteRow) -> SqliteValue = "(row) => row.revision"

///|
extern "js" fn sqlite_header_extent(row : SqliteRow) -> SqliteValue = "(row) => row.body_bytes"

///|
extern "js" fn sqlite_body_value(row : SqliteRow) -> SqliteValue = "(row) => row.body"

///|
extern "js" fn sqlite_value_is_text(value : SqliteValue) -> Bool = "(value) => typeof value === 'string'"

///|
extern "js" fn sqlite_value_is_integer(value : SqliteValue) -> Bool = "(value) => typeof value === 'bigint'"

///|
extern "js" fn sqlite_value_is_bytes(value : SqliteValue) -> Bool = "(value) => value instanceof Uint8Array"

///|
extern "js" fn sqlite_text_value(value : SqliteValue) -> String = "(value) => value"

///|
extern "js" fn sqlite_integer_value(value : SqliteValue) -> Int64 = "(value) => value"

///|
extern "js" fn sqlite_bytes_value(value : SqliteValue) -> Bytes = "(value) => value"

///|
extern "js" fn sqlite_point_bindings(
  bind : (() -> NodeSqliteLoanIdentity) -> SqliteRecordLoan,
  bind_write : (
    () -> NodeSqliteLoanIdentity,
    SqliteStatement,
    SqliteStatement,
    SqliteStatement,
    SqliteStatement,
  ) -> SqliteRecordWriteLoan,
  observe : (NodeSqliteLoanIdentity, String, String, String) -> SqliteObservedHeader,
  copy : (NodeSqliteLoanIdentity, String, String, String, SqliteObservedHeader) -> Bytes,
  remember : (NodeSqliteLoanIdentity, String, String, SqliteValue, SqliteValue) -> SqliteObservedHeader,
  match_exact : (SqliteExactGuards) -> Bool,
) -> SqlitePointBindings = "(bind, bindWrite, observe, copy, remember, matchExact) => ({bind, bindWrite, observe, copy, remember, matchExact})"

///|
extern "js" fn sqlite_affected_row_count(value : SqliteValue) -> Int64 = "(value) => Number.isSafeInteger(value) ? BigInt(value) : -1n"

///|
extern "js" fn sqlite_value_is_null(value : SqliteValue) -> Bool = "(value) => value === null"
