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
  let size = sqlite_linked_page_size(
    extent,
    namespace_name,
    after,
    count,
    (bytes, rows) => Ok((bytes, rows)),
    () => Err(()),
  )
  guard size is Ok((bytes, rows)) else { return Err(PointChanged) }
  if rows == 0 {
    return Ok([])
  }
  if !fund(bytes, rows) {
    return Err(PointUnfunded)
  }
  self.require_current()
  let data = []
  for row in sqlite_linked_page_rows(bodies, namespace_name, after, count) {
    match
      sqlite_linked_page_decode(
        row,
        (
          key,
          revision,
          pointer,
          owner_namespace,
          owner_key,
          owner_revision,
          owner_body,
        ) => {
          Ok({
            key,
            revision,
            pointer,
            owner_namespace,
            owner_key,
            owner_revision,
            owner_body,
          })
        },
        () => Err(PointChanged),
      ) {
      Ok(value) => data.push(value)
      Err(issue) => return Err(issue)
    }
  }
  Ok(FixedArray::from_array(data))
}

///|
extern "js" fn sqlite_linked_page_size(
  statement : SqliteStatement,
  namespace_name : String,
  after : String,
  count : Int32,
  good : (Int64, Int32) -> Result[(Int64, Int32), Unit],
  bad : () -> Result[(Int64, Int32), Unit],
) -> Result[(Int64, Int32), Unit] =
  #|(statement, namespaceName, after, count, good, bad) => {
  #|  const {rows, owners, bytes} = statement.get(namespaceName, after, count);
  #|  return rows === owners && typeof bytes === 'bigint' ? good(bytes, Number(rows)) : bad();
  #|}

///|
extern "js" fn sqlite_linked_page_rows(
  statement : SqliteStatement,
  namespace_name : String,
  after : String,
  count : Int32,
) -> FixedArray[SqliteRow] = "(statement, namespaceName, after, count) => statement.all(namespaceName, after, count)"

///|
extern "js" fn sqlite_linked_page_decode(
  row : SqliteRow,
  good : (String, Int64, Bytes?, String, String, Int64, Bytes) -> Result[
    SqliteLinkedPageRow,
    SqlitePointIssue,
  ],
  bad : () -> Result[SqliteLinkedPageRow, SqlitePointIssue],
) -> Result[SqliteLinkedPageRow, SqlitePointIssue] =
  #|(row, good, bad) => {
  #|  const {record_key, revision, pointer, owner_namespace, owner_key, owner_revision, owner_body} = row;
  #|  return typeof record_key === 'string' && typeof revision === 'bigint' &&
  #|    (pointer === null || pointer instanceof Uint8Array) &&
  #|    typeof owner_namespace === 'string' && typeof owner_key === 'string' &&
  #|    typeof owner_revision === 'bigint' && owner_body instanceof Uint8Array
  #|    ? good(record_key, revision, pointer ?? undefined, owner_namespace, owner_key, owner_revision, owner_body) : bad();
  #|}
