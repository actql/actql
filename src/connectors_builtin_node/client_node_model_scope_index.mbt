///|
let node_model_scope_index_namespace = "client_model_call_scopes"

///|
/// Read only definition keys from the existing index. The caller supplies a
/// bounded page size and independently admits each candidate for its purpose.
fn read_node_model_scope_index_page(
  reader : @node_sqlite.SqliteRecordLoan,
  after : String,
  limit : Int32,
) -> (FixedArray[String], String?) {
  let definitions = reader.keys_after(
    node_model_scope_index_namespace,
    after,
    limit,
    max_key_bytes=@model.MODEL_SCOPE_INDEX_CID_BYTES,
  )
  let next = if !definitions.is_empty() && definitions.length() == limit {
    Some(definitions[limit - 1])
  } else {
    None
  }
  (definitions, next)
}

///|
fn node_model_scope_index_point(
  reader : @node_sqlite.SqliteRecordLoan,
  definition_cid : String,
  fund : (Int64) -> Bool,
) -> Result[@node_sqlite.SqliteRecordPoint?, @node_sqlite.SqlitePointIssue] {
  reader.read(
    node_model_scope_index_namespace,
    definition_cid,
    @model.MODEL_SCOPE_INDEX_MAX_BYTES.to_int64(),
    bytes => fund(5L * bytes + 512L),
  )
}
