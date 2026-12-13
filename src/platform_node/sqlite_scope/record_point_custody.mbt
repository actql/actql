///|
#external
priv type SqliteObservedHeader

///|
#external
priv type SqliteHeaderOrigins

///|
priv struct SqlitePointOriginal {
  scope : NodeSqliteLoanIdentity
  namespace_name : String
  key : String
  singleton : Bool
  revision : Int64
  extent : Int64
}

///|
priv struct SqlitePointCustody {
  database : SqliteDatabase
  header : SqliteStatement
  body : SqliteStatement
  singleton_header : Ref[SqliteStatement?]
  singleton_body : Ref[SqliteStatement?]
  originals : SqliteHeaderOrigins
}

///|
fn point_geometry(
  revision_column : SqliteValue,
  extent_column : SqliteValue,
) -> (Int64, Int64)? {
  guard sqlite_value_is_integer(revision_column) &&
    sqlite_value_is_integer(extent_column) else {
    return None
  }
  let revision = sqlite_integer_value(revision_column)
  let extent = sqlite_integer_value(extent_column)
  let selected : @batch.PointRead = PointExtent
  guard selected.validate_row(0L, revision, extent, true) is Ok(_) else {
    return None
  }
  Some((revision, extent))
}

///|
fn copy_original_point(
  statement : SqliteStatement,
  namespace_name : String,
  key : String,
  revision : Int64,
  extent : Int64,
) -> Bytes? {
  let row = sqlite_point_body(statement, namespace_name, key, revision, extent)
  guard !sqlite_row_missing(row) else { return None }
  let body = sqlite_body_value(row)
  guard sqlite_value_is_bytes(body) else { return None }
  let body = sqlite_bytes_value(body)
  let selected : @batch.PointRead = PointOriginal(revision, extent)
  guard selected.validate_row(0L, revision, body.length().to_int64(), true)
    is Ok(_) else {
    return None
  }
  Some(body)
}

///|
#export_name("clientReadNodeSqliteSingleton")
pub fn client_read_node_sqlite_singleton(
  database : SqliteDatabase,
  namespace_name : String,
  key : String,
  max_body_bytes : Int64,
  admit : (Int64, Int64) -> Bool,
  fail : () -> Bytes,
) -> Bytes {
  let statement = sqlite_prepare_record(
    database,
    @batch.buffered_point_header_sql(true),
  )
  sqlite_read_integer_columns(statement)
  let row = sqlite_point_header(statement, namespace_name, key)
  guard !sqlite_row_missing(row) &&
    point_geometry(sqlite_header_revision(row), sqlite_header_extent(row))
    is Some((revision, extent)) &&
    extent > 0L &&
    extent <= max_body_bytes &&
    admit(revision, extent) else {
    return fail()
  }
  let copy = sqlite_prepare_record(
    database,
    @batch.buffered_point_copy_sql(true),
  )
  match copy_original_point(copy, namespace_name, key, revision, extent) {
    Some(body) => body
    None => fail()
  }
}

///|
fn SqlitePointCustody::observe(
  self : Self,
  scope : NodeSqliteLoanIdentity,
  namespace_name : String,
  key : String,
  singleton : Bool,
) -> SqliteObservedHeader {
  let statement = if singleton {
    match self.singleton_header.val {
      Some(statement) => statement
      None => {
        let statement = sqlite_prepare_record(
          self.database,
          @batch.buffered_point_header_sql(true),
        )
        sqlite_read_integer_columns(statement)
        self.singleton_header.val = Some(statement)
        statement
      }
    }
  } else {
    self.header
  }
  let row = sqlite_point_header(statement, namespace_name, key)
  if sqlite_row_missing(row) {
    return sqlite_absent_observed_header()
  }
  if !singleton {
    let observed_key = sqlite_header_key(row)
    guard sqlite_value_is_text(observed_key) &&
      sqlite_text_value(observed_key) == key else {
      return sqlite_invalid_observed_header()
    }
  }
  self.remember(
    scope,
    namespace_name,
    key,
    singleton,
    sqlite_header_revision(row),
    sqlite_header_extent(row),
  )
}

///|
fn SqlitePointCustody::remember(
  self : Self,
  scope : NodeSqliteLoanIdentity,
  namespace_name : String,
  key : String,
  singleton : Bool,
  revision_column : SqliteValue,
  extent_column : SqliteValue,
) -> SqliteObservedHeader {
  guard point_geometry(revision_column, extent_column)
    is Some((revision, extent)) else {
    return sqlite_invalid_observed_header()
  }
  let original = { scope, namespace_name, key, singleton, revision, extent, }
  sqlite_retain_observed_header(self.originals, key, revision, extent, original)
}

///|
fn SqlitePointCustody::copy(
  self : Self,
  scope : NodeSqliteLoanIdentity,
  namespace_name : String,
  key : String,
  singleton : Bool,
  header : SqliteObservedHeader,
) -> Bytes {
  guard sqlite_get_observed_origin(
      self.originals,
      header,
      value => Some(value),
      () => None,
    )
    is Some(original) &&
    sqlite_same_loan(original.scope, scope) &&
    original.namespace_name == namespace_name &&
    original.key == key &&
    original.singleton == singleton else {
    return sqlite_changed_observed_body()
  }
  let statement = if singleton {
    match self.singleton_body.val {
      Some(statement) => statement
      None => {
        let statement = sqlite_prepare_record(
          self.database,
          @batch.buffered_point_copy_sql(true),
        )
        self.singleton_body.val = Some(statement)
        statement
      }
    }
  } else {
    self.body
  }
  match
    copy_original_point(
      statement,
      namespace_name,
      key,
      original.revision,
      original.extent,
    ) {
    Some(body) => body
    None => sqlite_changed_observed_body()
  }
}

///|
extern "js" fn sqlite_create_header_origins() -> SqliteHeaderOrigins = "() => new WeakMap()"

///|
extern "js" fn sqlite_retain_observed_header(
  origins : SqliteHeaderOrigins,
  key : String,
  revision : Int64,
  body_bytes : Int64,
  original : SqlitePointOriginal,
) -> SqliteObservedHeader =
  #|(origins, key, revision, bodyBytes, original) => {
  #|  const header = Object.freeze({key, revision, bodyBytes});
  #|  origins.set(header, original);
  #|  return header;
  #|}

///|
extern "js" fn sqlite_get_observed_origin(
  origins : SqliteHeaderOrigins,
  header : SqliteObservedHeader,
  some : (SqlitePointOriginal) -> SqlitePointOriginal?,
  none : () -> SqlitePointOriginal?,
) -> SqlitePointOriginal? = "(origins, header, some, none) => { const original = origins.get(header); return original === undefined ? none() : some(original); }"

///|
extern "js" fn sqlite_same_loan(
  first : NodeSqliteLoanIdentity,
  second : NodeSqliteLoanIdentity,
) -> Bool = "(first, second) => first === second"

///|
extern "js" fn sqlite_absent_observed_header() -> SqliteObservedHeader = "() => undefined"

///|
extern "js" fn sqlite_invalid_observed_header() -> SqliteObservedHeader =
  #|() => { throw new Error('LocalSqliteRecordHeaderUnavailable'); }

///|
extern "js" fn sqlite_changed_observed_body() -> Bytes =
  #|() => { throw new Error('LocalSqliteRecordChanged'); }
