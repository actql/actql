///|
// Called only after the Run CAS inside its existing transaction. Replacement
// removes the prior locator in that same transaction, so retained index size
// does not grow with historical checkpoints. An unchanged Checkpoint keeps
// its original locator.
fn NativeClientRunJournal::save_checkpoint_id_index(
  self : NativeClientRunJournal,
  before : NativeClientRunRecord,
  after : NativeClientRunRecord,
  operations : NativeClientJournalOperationAccess,
) -> Result[Unit, NativeClientRunJournalIssue] {
  if !self.transaction_active {
    return Err(CustodyLost)
  }
  let reads = Some(operations.reads)
  let scope = @host.client_request_authority_scope_cid(after.request)
  let previous = before.checkpoint.map(value => value.artifact)
  let next = after.checkpoint.map(value => value.artifact)
  if before.checkpoint is Some(waiting) &&
    waiting.state.status == @publication.WaitingCheckpoint &&
    (
      (
        @host.client_effect_run_checkpoint(waiting.artifact) &&
        !before.cancellation_requested() &&
        (
          previous != next ||
          after.cancellation_requested() ||
          after.checkpoint.map(value => value.state.status) !=
          Some(@publication.WaitingCheckpoint)
        )
      ) ||
      (
        waiting.artifact.checkpoint.kind == @checkpoint.ModelInvocation &&
        after.cancellation_requested() &&
        after.checkpoint
        is Some({ state: { status: @publication.Cancelled, .. }, .. })
      )
    ) {
    let (_, pending) = match
      @host.client_waiting_checkpoint_indexes(
        before.request,
        before.definition,
        waiting.artifact,
        before.revision,
        waiting.updated_at,
      ) {
      Ok(indexes) => indexes
      Err(_) => return Err(Encoding)
    }
    if self.remove_pending_checkpoint_locked(pending, operations) is Err(issue) {
      return Err(issue)
    }
  }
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
      Err(@sqlite.NotFound) => return Err(CustodyLost)
      Err(issue) => return Err(Physical(issue))
      Ok(row) => {
        guard @host.decode_client_checkpoint_locator({
            key,
            body: row.body,
            revision: row.revision,
          })
          is Ok(location) &&
          location.matches_active(
            row.body,
            before.request,
            original,
            before.revision,
          ) else {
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
  if after.checkpoint is Some(checkpoint) {
    let original = checkpoint.artifact
    let (locator, pending) = match
      @host.client_waiting_checkpoint_indexes(
        after.request,
        after.definition,
        original,
        after.revision,
        checkpoint.updated_at,
      ) {
      Ok(indexes) => indexes
      Err(_) => return Err(Encoding)
    }
    let key = locator.key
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
        locator.body,
        operations,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(Physical(issue))
    }
    if @host.client_effect_run_checkpoint(original) &&
      checkpoint.state.status == @publication.WaitingCheckpoint {
      match
        insert_client_journal_value(
          self.database,
          pending.target.namespace_name,
          pending.target.key,
          pending.body,
          operations,
        ) {
        Ok(_) => ()
        Err(issue) => return Err(Physical(issue))
      }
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
  self
  .checkpoint_locator_by_id_locked(scope, id, reads~)
  .map(value => value.map(location => location.request))
}

///|
fn NativeClientRunJournal::checkpoint_locator_by_id_locked(
  self : NativeClientRunJournal,
  scope : String,
  id : String,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[@host.ClientCheckpointLocator?, NativeClientRunJournalIssue] {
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
      body: row.body,
      revision: row.revision,
    })
    is Ok(location) &&
    location.checkpoint_id == id &&
    @host.client_request_authority_scope_cid(location.request) == scope else {
    return Err(CustodyLost)
  }
  let request = location.request
  let record = match self.retained(request, reads~) {
    Ok(Some(value)) => value
    Ok(None) => return Err(CustodyLost)
    Err(issue) => return Err(issue)
  }
  guard record.checkpoint is Some(checkpoint) &&
    location.matches_active(
      row.body,
      record.request,
      checkpoint.artifact,
      record.revision,
    ) else {
    return Err(CustodyLost)
  }
  Ok(Some(location))
}

///|
/// Remove only the exact original order row inside the answer transaction.
fn NativeClientRunJournal::remove_pending_checkpoint_locked(
  self : Self,
  pending : @host.ClientJournalPhysicalMutation,
  operations : NativeClientJournalOperationAccess,
) -> Result[Unit, NativeClientRunJournalIssue] {
  if !self.transaction_active || self.fenced {
    return Err(CustodyLost)
  }
  match
    read_client_journal_value(
      self.database,
      pending.target.namespace_name,
      pending.target.key,
      Some(operations.reads),
    ) {
    Ok(row) if row.revision == 0L && row.body == pending.body =>
      match
        remove_exact_client_journal_value(
          self.database,
          pending.target.namespace_name,
          pending.target.key,
          row.revision,
          row.body,
          operations,
        ) {
        Ok(_) => Ok(())
        Err(issue) => return Err(Physical(issue))
      }
    Ok(_) | Err(@sqlite.NotFound) => return Err(CustodyLost)
    Err(issue) => return Err(Physical(issue))
  }
}
