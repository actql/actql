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
#export_name("clientRegisterNodeModelScope")
pub fn client_register_node_model_scope(
  journal : @node_journal.Journal,
  first : @publication_host.ClientLocalNodeValuesFirstWrite,
  run : ClientNodeModelInputRun,
  prepared : @model.ModelPreparedCallSet,
  receipt : NodeModelInputReceipt,
) -> Result[Unit, @node_journal.HostError] {
  let unavailable = node_publication_coded_error("ModelScopeJournalUnavailable")
  guard @model.prepared_model_scope(prepared) is Some(scope) &&
    receipt.aad() is Some(_) else {
    return Err(unavailable)
  }
  let (run_id, definition_cid, _) = @publication.model_invocation_scope_run(
    scope,
  )
  guard receipt.run_definition_cid == definition_cid && receipt.run_id == run_id else {
    return Err(unavailable)
  }
  let scope_cid = @publication.model_invocation_scope_cid(scope)
  let run_key = @publication_host.client_model_captured_input_run_key(first)
  let outcome = journal.commit_run_write(
    rows => {
      let reader = rows.record_reader()
      guard client_bind_node_publication_read(reader, run.fund_body, None).point(
          run_key.namespace_name,
          run_key.key,
          @publication_host.CLIENT_RUN_JOURNAL_BODY_BYTES.to_int64(),
        )
        is Ok(Some(original)) &&
        @publication_host.client_model_captured_input_matches_run(
          first,
          run_id,
          definition_cid,
          original,
          demand => client_fund_node_run_journal_decode(demand, run.fund_run),
        ) &&
        node_model_has_captured_input(reader, receipt) &&
        node_model_scope_index_point(reader, definition_cid, run.fund_body)
        is Ok(prior) else {
        @node_journal.abort_write(unavailable)
        return None
      }
      let body = match
        @model.prepare_model_scope_index_append(
          prior.map(row => (row.revision, row.body)),
          { scope_cid, input_cid: receipt.cid, },
          run.fund_body,
        ) {
        Ok(Some(value)) => value
        Ok(None) => return None
        Err(_) => {
          @node_journal.abort_write(unavailable)
          return None
        }
      }
      Some({
        guards: [],
        mutations: [
          {
            target: {
              namespace_name: node_model_scope_index_namespace,
              key: definition_cid,
            },
            expected_revision: prior.map(row => row.revision),
            body,
          },
        ],
        exact_replacement: None,
      })
    },
    () => if !(run.current)() { @node_journal.abort_write(unavailable) },
  )
  match outcome {
    Committed(_) => Ok(())
    Conflict(cause)
    | Unavailable(cause)
    | DefinitelyNotCommitted(cause)
    | OutcomeUnknown(_, Some(cause)) => Err(cause)
    OutcomeUnknown(_, None) => Err(unavailable)
  }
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
