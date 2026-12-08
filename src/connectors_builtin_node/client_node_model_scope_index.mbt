///|
let node_model_scope_index_namespace = "client_model_call_scopes"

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

///|
#export_name("clientReadNodeModelScopes")
pub fn client_read_node_model_scopes(
  journal : @node_journal.Journal,
  definition_cid : String,
  fund : (Int64) -> Bool,
) -> Result[FixedArray[@model.ModelScopeIndexLocation], @node_journal.HostError] {
  let unavailable = node_publication_coded_error("ModelScopeJournalUnavailable")
  guard @publication.valid_contract_cid(definition_cid) else {
    return Err(unavailable)
  }
  journal
  .read((rows, _) => {
    match
      node_model_scope_index_point(rows.record_reader(), definition_cid, fund) {
      Ok(Some(row)) =>
        match @model.read_model_scope_index(row.revision, row.body) {
          Some(items) => Ok(FixedArray::from_array(items))
          None => Err(unavailable)
        }
      Ok(None) => Ok([])
      Err(_) => Err(unavailable)
    }
  })
  .bind(result => result)
}
