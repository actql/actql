///|
priv enum NativeDeliveryTerminalWrite {
  Applied(Int64)
  Observed(Int64)
}

///|
priv struct NativeDeliveryTerminalOriginal {
  terminal : @publication.PublicationContract
  receipt : @publication.PublicationContract?
  predecessor_revision : Int64
  mut commit_failure : @sqlite.NativeSqliteJournalCommitFailure?
}

///|
fn NativeDeliveryTerminalOriginal::refusal(
  self : NativeDeliveryTerminalOriginal,
) -> NativePublicationStoreIssue {
  match self.commit_failure {
    Some(failure) => DeliveryTerminalCommit(failure)
    None => DeliveryAttemptUnresolved
  }
}

///|
fn native_delivery_terminal_same_contract(
  left : @publication.PublicationContract,
  right : @publication.PublicationContract,
) -> Bool {
  @publication.publication_contract_identity(left) ==
  @publication.publication_contract_identity(right) &&
  @publication.publication_contract_json(left) ==
  @publication.publication_contract_json(right)
}

///|
fn NativeDeliveryTerminalOriginal::matches(
  self : NativeDeliveryTerminalOriginal,
  terminal : @publication.PublicationContract,
  receipt : @publication.PublicationContract?,
) -> Bool {
  native_delivery_terminal_same_contract(self.terminal, terminal) &&
  (match (self.receipt, receipt) {
    (None, None) => true
    (Some(left), Some(right)) =>
      native_delivery_terminal_same_contract(left, right)
    _ => false
  })
}

///|
fn require_native_delivery_terminal_contract_rows(
  database : @sqlite.Database,
  rows : Array[(String, String, Int64?, Bytes)],
) -> Result[Unit, NativePublicationStoreIssue] {
  // Common's final position owns the mutable head. Earlier records are
  // immutable and must already exist exactly at their first revision.
  for position in 0..<(rows.length() - 1) {
    let (namespace_name, key, _, body) = rows[position]
    match
      database.read_with_body_limit(
        namespace_name,
        key,
        body.length().to_int64(),
      ) {
      Ok(row) if row.revision == 0L && row.body == body => ()
      Ok(_) | Err(@sqlite.NotFound) => return Err(StateCollision)
      Err(issue) => return Err(Database(issue))
    }
  }
  Ok(())
}

///|
fn ResultDelivery::observe_canonical_terminal_delivery(
  self : ResultDelivery,
  original : NativeDeliveryTerminalOriginal,
) -> Result[Int64, NativePublicationStoreIssue] {
  let rows = @publication.publication_store_terminal_delivery_rows(
    self.attempt,
    original.terminal,
    original.receipt,
  )
  let (namespace_name, key, _, body) = rows[rows.length() - 1]
  let database = self.store.database
  self.store.with_canonical_publication_snapshot(() => {
    let successor = original.predecessor_revision + 1L
    match
      database.read_with_body_limit(
        namespace_name,
        key,
        body.length().to_int64(),
      ) {
      Ok(row) if row.revision == successor && row.body == body =>
        require_native_delivery_terminal_contract_rows(database, rows).bind(_ => {
          Ok(successor)
        })
      Ok(_) | Err(@sqlite.NotFound) => Err(DeliveryAttemptUnresolved)
      Err(issue) => Err(Database(issue))
    }
  })
}

///|
fn ResultDelivery::apply_canonical_terminal_delivery(
  self : ResultDelivery,
  original : NativeDeliveryTerminalOriginal,
) -> Result[NativeDeliveryTerminalWrite, NativePublicationStoreIssue] {
  let rows = @publication.publication_store_terminal_delivery_rows(
    self.attempt,
    original.terminal,
    original.receipt,
  )
  let (head_namespace, head_key, previous, next_body) = rows[rows.length() - 1]
  guard previous is Some(revision) && revision == original.predecessor_revision else {
    return Err(StateCollision)
  }
  let streaming_body = @utf8.encode(
    @publication.publication_contract_json(self.streaming),
  )
  let database = self.store.database
  let head = match
    database.read_with_body_limit(
      head_namespace,
      head_key,
      Int::max(streaming_body.length(), next_body.length()).to_int64(),
    ) {
    Ok(row) => row
    Err(@sqlite.NotFound) => return Err(StateCollision)
    Err(issue) => return Err(Database(issue))
  }
  if head.revision == revision + 1L && head.body == next_body {
    return require_native_delivery_terminal_contract_rows(database, rows).map(_ => {
      Observed(head.revision)
    })
  }
  if head.revision != revision || head.body != streaming_body {
    return Err(StateCollision)
  }
  self.store.invalidate_publication_read_generation()
  for (namespace_name, key, expected, body) in rows {
    let written = match expected {
      Some(prior) => database.compare_exchange(namespace_name, key, prior, body)
      None => database.insert(namespace_name, key, body)
    }
    match written {
      Ok(actual) if actual == expected.map(prior => prior + 1L).unwrap_or(0L) =>
        ()
      Ok(_) | Err(@sqlite.Collision) => return Err(StateCollision)
      Err(issue) => return Err(Database(issue))
    }
  }
  Ok(Applied(revision + 1L))
}

///|
fn ResultDelivery::commit_canonical_terminal_delivery(
  self : ResultDelivery,
  terminal : @publication.PublicationContract,
  receipt : @publication.PublicationContract?,
) -> Result[Int64, NativePublicationStoreIssue] {
  let store = self.store
  guard store.canonical_publication &&
    store.operation_body_active &&
    store.operation_original is Some(owner) &&
    store.database.matches_original_store_operation(owner) else {
    return Err(InvalidConfiguration)
  }
  if self.terminal_original is Some(original) {
    // After any possibly issued COMMIT, only current physical observation is
    // allowed, including when the retained head still contains Streaming.
    if original.commit_failure is Some(failure) {
      if failure.outcome is @sqlite.CommitNotApplied ||
        !original.matches(terminal, receipt) {
        return Err(DeliveryTerminalCommit(failure))
      }
      return match self.observe_canonical_terminal_delivery(original) {
        Ok(value) => Ok(value)
        Err(OperationCleanup(_, cleanup)) =>
          Err(OperationCleanup(Some(DeliveryTerminalCommit(failure)), cleanup))
        Err(_) => Err(DeliveryTerminalCommit(failure))
      }
    }
    if !original.matches(terminal, receipt) {
      return Err(StateCollision)
    }
    return self.observe_canonical_terminal_delivery(original)
  }
  match store.require_original_publication_database_file() {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let original : NativeDeliveryTerminalOriginal = {
    terminal,
    receipt,
    predecessor_revision: self.record_revision,
    commit_failure: None,
  }
  let database = store.database
  match database.begin_journal_write() {
    Ok(_) => ()
    Err(issue) => return Err(Database(issue.issue))
  }
  match self.apply_canonical_terminal_delivery(original) {
    Ok(Applied(revision)) => {
      self.terminal_original = Some(original)
      match database.commit_journal_write() {
        Ok(_) => Ok(revision)
        Err(failure) => {
          original.commit_failure = Some(failure)
          Err(DeliveryTerminalCommit(failure))
        }
      }
    }
    Ok(Observed(revision)) => {
      self.terminal_original = Some(original)
      match database.rollback_journal_write() {
        Ok(_) => Ok(revision)
        Err(stop) => {
          store.invalidate_publication_read_generation()
          Err(Database(native_payload_stop_issue(stop)))
        }
      }
    }
    Err(primary) =>
      match database.rollback_journal_write() {
        Ok(_) => Err(primary)
        Err(stop) => {
          store.invalidate_publication_read_generation()
          Err(
            OperationCleanup(
              Some(primary),
              Database(native_payload_stop_issue(stop)),
            ),
          )
        }
      }
  }
}
