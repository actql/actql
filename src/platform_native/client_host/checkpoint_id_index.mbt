///|
// Called only after the Run CAS inside its existing transaction. Replacement
// removes the prior locator in that same transaction, so retained index size
// does not grow with historical checkpoints. Legacy missing entries never
// backfill when an unchanged checkpoint is merely observed or updated.
fn NativeClientRunJournal::save_checkpoint_id_index(
  self : NativeClientRunJournal,
  before : NativeClientRunRecord,
  after : NativeClientRunRecord,
  operations~ : NativeClientJournalOperationAccess? = None,
) -> Result[Unit, NativeClientRunJournalIssue] {
  if !self.transaction_active {
    return Err(CustodyLost)
  }
  let reads = operations.map(value => value.reads)
  let scope = @host.client_request_authority_scope_cid(after.request)
  let previous = before.checkpoint.map(value => value.artifact)
  let next = after.checkpoint.map(value => value.artifact)
  if previous == next {
    return Ok(())
  }
  if previous is Some(original) {
    let key = @host.client_checkpoint_locator_key(
      scope,
      original.checkpoint.checkpoint_id,
    )
    match
      read_client_journal_value(
        self.database,
        "client_checkpoint_id_index",
        key,
        reads,
      ) {
      Err(@sqlite.NotFound) => ()
      Err(issue) => return Err(Physical(issue))
      Ok(row) => {
        let expected = match
          @host.client_checkpoint_locator_body(before.request, original) {
          Ok(value) => value
          Err(_) => return Err(Encoding)
        }
        if row.revision != 0L || row.body != expected {
          return Err(CustodyLost)
        }
        match
          remove_exact_client_journal_value(
            self.database,
            "client_checkpoint_id_index",
            key,
            row.revision,
            row.body,
            operations,
          ) {
          Ok(_) => ()
          Err(issue) => return Err(Physical(issue))
        }
      }
    }
  }
  if next is Some(original) {
    let key = @host.client_checkpoint_locator_key(
      scope,
      original.checkpoint.checkpoint_id,
    )
    let body = match
      @host.client_checkpoint_locator_body(after.request, original) {
      Ok(value) => value
      Err(_) => return Err(Encoding)
    }
    // A live same-scope ID cannot silently select another original Run.
    match
      read_client_journal_value(
        self.database,
        "client_checkpoint_id_index",
        key,
        reads,
      ) {
      Err(@sqlite.NotFound) => ()
      Err(issue) => return Err(Physical(issue))
      Ok(_) => return Err(CustodyLost)
    }
    match
      insert_client_journal_value(
        self.database,
        "client_checkpoint_id_index",
        key,
        body,
        operations,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(Physical(issue))
    }
  }
  Ok(())
}

///|
// Exact locator read followed by the complete original Run row validator.
// The inherited transaction custody checks remain unchanged; no claim is made
// that all Journal work is scan-free. This operation never searches unknown IDs.
fn NativeClientRunJournal::checkpoint_request_by_id_locked(
  self : NativeClientRunJournal,
  scope : String,
  id : String,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[@host.ClientRequestIdentity?, NativeClientRunJournalIssue] {
  if !self.transaction_active {
    return Err(CustodyLost)
  }
  let key = @host.client_checkpoint_locator_key(scope, id)
  let row = match
    read_client_journal_value(
      self.database,
      "client_checkpoint_id_index",
      key,
      reads,
    ) {
    Ok(value) => value
    Err(@sqlite.NotFound) => return Ok(None)
    Err(issue) => return Err(Physical(issue))
  }
  guard @host.decode_client_checkpoint_locator({
      key,
      revision: row.revision,
      body: row.body,
    })
    is Ok(
      {
        request,
        checkpoint_id: retained_id,
        checkpoint_cid: cid,
        state: @host.ActiveCheckpointLocator,
      },
    ) &&
    retained_id == id &&
    @host.client_request_authority_scope_cid(request) == scope else {
    return Err(CustodyLost)
  }
  let record = match self.retained(request, reads~) {
    Ok(Some(value)) => value
    Ok(None) => return Err(CustodyLost)
    Err(issue) => return Err(issue)
  }
  guard record.checkpoint is Some(checkpoint) &&
    checkpoint.artifact.checkpoint.checkpoint_id == id &&
    checkpoint.artifact.checkpoint_cid == cid &&
    @host.client_checkpoint_locator_body(record.request, checkpoint.artifact)
    is Ok(body) &&
    body == row.body else {
    return Err(CustodyLost)
  }
  Ok(Some(record.request))
}
