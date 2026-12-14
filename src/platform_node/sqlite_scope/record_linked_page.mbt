///|
pub struct SqliteLinkedPageRow {
  key : String
  revision : Int64
  pointer : Bytes?
  owner_namespace : String
  owner_key : String
  owner_revision : Int64
  owner_body : Bytes
}

///|
/// Sample the bounded page's total extent before borrowing its bodies. Both
/// statements use the same physical snapshot and original prepared handles.
pub fn SqliteRecordLoan::read_linked_page(
  self : Self,
  namespace_name : String,
  after : String,
  count : Int32,
  fund : (Int64, Int32) -> Bool,
) -> Result[FixedArray[SqliteLinkedPageRow], SqlitePointIssue] {
  guard count >= 1 && count <= 101 else { return Err(PointHeaderInvalid) }
  self.require_current()
  let (extent, bodies) = match self.linked_page.val {
    Some(statements) => statements
    None => {
      let extent = sqlite_prepare_record(
        self.database,
        READ_PENDING_CHECKPOINT_EXTENT,
      )
      let bodies = sqlite_prepare_record(
        self.database,
        READ_PENDING_CHECKPOINT_BODIES,
      )
      sqlite_read_integer_columns(extent)
      sqlite_read_integer_columns(bodies)
      self.linked_page.val = Some((extent, bodies))
      (extent, bodies)
    }
  }
  let size = sqlite_linked_page_size(extent, namespace_name, after, count)
  guard sqlite_value_is_integer(size[0]) &&
    sqlite_value_is_integer(size[1]) &&
    sqlite_value_is_integer(size[2]) else {
    return Err(PointChanged)
  }
  let observed_rows = sqlite_integer_value(size[0])
  guard observed_rows == sqlite_integer_value(size[1]) &&
    observed_rows >= 0L &&
    observed_rows <= 2147483647L else {
    return Err(PointChanged)
  }
  let rows = observed_rows.to_int()
  let bytes = sqlite_integer_value(size[2])
  if rows == 0 {
    return Ok([])
  }
  if !fund(bytes, rows) {
    return Err(PointUnfunded)
  }
  self.require_current()
  let data = []
  for row in sqlite_linked_page_rows(bodies, namespace_name, after, count) {
    let columns = sqlite_linked_page_values(row)
    guard sqlite_value_is_text(columns[0]) &&
      sqlite_value_is_integer(columns[1]) &&
      sqlite_value_is_text(columns[3]) &&
      sqlite_value_is_text(columns[4]) &&
      sqlite_value_is_integer(columns[5]) &&
      sqlite_value_is_bytes(columns[6]) else {
      return Err(PointChanged)
    }
    let pointer = if sqlite_value_is_null(columns[2]) {
      None
    } else {
      guard sqlite_value_is_bytes(columns[2]) else { return Err(PointChanged) }
      Some(sqlite_bytes_value(columns[2]))
    }
    data.push({
      key: sqlite_text_value(columns[0]),
      revision: sqlite_integer_value(columns[1]),
      pointer,
      owner_namespace: sqlite_text_value(columns[3]),
      owner_key: sqlite_text_value(columns[4]),
      owner_revision: sqlite_integer_value(columns[5]),
      owner_body: sqlite_bytes_value(columns[6]),
    })
  }
  Ok(FixedArray::from_array(data))
}

///|
extern "js" fn sqlite_linked_page_size(
  statement : SqliteStatement,
  namespace_name : String,
  after : String,
  count : Int32,
) -> FixedArray[SqliteValue] =
  #|(statement, namespaceName, after, count) => {
  #|  const {rows, owners, bytes} = statement.get(namespaceName, after, count);
  #|  return [rows, owners, bytes];
  #|}

///|
extern "js" fn sqlite_linked_page_rows(
  statement : SqliteStatement,
  namespace_name : String,
  after : String,
  count : Int32,
) -> FixedArray[SqliteRow] = "(statement, namespaceName, after, count) => statement.all(namespaceName, after, count)"

///|
extern "js" fn sqlite_linked_page_values(
  row : SqliteRow,
) -> FixedArray[SqliteValue] =
  #|(row) => [row.record_key, row.revision, row.pointer, row.owner_namespace, row.owner_key, row.owner_revision, row.owner_body]

///|
extern "js" fn sqlite_value_is_null(value : SqliteValue) -> Bool = "(value) => value === null"
