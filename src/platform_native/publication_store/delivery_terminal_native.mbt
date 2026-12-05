///|
priv enum NativeDeliveryTerminalWrite {
  Applied(Int64)
  Observed(Int64)
}

///|
priv struct NativeDeliveryTerminalOriginal {
  proposal : @publication.PublicationStoreTerminalProposal
  mut commit_failure : @sqlite.NativeSqliteJournalCommitFailure?
  mut lookup : @sqlite.NativeLookupRead?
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
type NativeDeliveryTerminalReader = (String, String, Int64) -> Result[
  @sqlite.NativeJournalValue,
  @sqlite.NativeSqliteIssue,
]

///|
fn require_native_delivery_terminal_contract_rows(
  read : NativeDeliveryTerminalReader,
  rows : Array[(String, String, Int64?, Bytes)],
) -> Result[Unit, NativePublicationStoreIssue] {
  // Common's final position owns the mutable head. Earlier records are
  // immutable and must already exist exactly at their first revision.
  for position in 0..<(rows.length() - 1) {
    let (namespace_name, key, _, body) = rows[position]
    match read(namespace_name, key, body.length().to_int64()) {
      Ok(row) if row.revision == 0L && row.body == body => ()
      Ok(_) | Err(@sqlite.NotFound) => return Err(StateCollision)
      Err(issue) => return Err(Database(issue))
    }
  }
  Ok(())
}

///|
fn observe_native_delivery_terminal(
  original : NativeDeliveryTerminalOriginal,
  read : NativeDeliveryTerminalReader,
) -> Result[Int64, NativePublicationStoreIssue] {
  let rows = original.proposal.mutations()
  let (namespace_name, key, previous, body) = rows[rows.length() - 1]
  guard previous is Some(prior) else { return Err(StateCollision) }
  let successor = prior + 1L
  match read(namespace_name, key, body.length().to_int64()) {
    Ok(row) if row.revision == successor && row.body == body =>
      require_native_delivery_terminal_contract_rows(read, rows).map(_ =>
        successor)
    Ok(_) | Err(@sqlite.NotFound) => Err(DeliveryAttemptUnresolved)
    Err(issue) => Err(Database(issue))
  }
}

///|
fn Store::observe_fenced_delivery_terminal(
  self : Store,
  original : NativeDeliveryTerminalOriginal,
) -> Result[Int64, NativePublicationStoreIssue] {
  guard original.lookup is None else { return Err(CleanupPending) }
  match self.require_original_publication_database_file() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let lookup = match self.database.prepare_lookup_read() {
    Ok(@sqlite.ReadyLookupRead(lookup)) => lookup
    Ok(@sqlite.PendingLookupRead(lookup, issue)) => {
      original.lookup = Some(lookup)
      return Err(OperationCleanup(None, Database(issue)))
    }
    Err(issue) => return Err(Database(issue))
  }
  original.lookup = Some(lookup)
  let observed = observe_native_delivery_terminal(original, (scope, key, limit) => {
    lookup.read_with_body_limit(scope, key, limit)
  })
  match lookup.finish() {
    Ok(_) => original.lookup = None
    Err(issue) =>
      // The same lookup remains with the delivery until its physical close.
      return Err(OperationCleanup(None, Database(issue)))
  }
  observed.bind(revision => {
    self.require_original_publication_database_file().map(_ => revision)
  })
}

///|
fn Store::recover_delivery_terminal_commit(
  self : Store,
  original : NativeDeliveryTerminalOriginal,
  failure : @sqlite.NativeSqliteJournalCommitFailure,
) -> Result[Int64, NativePublicationStoreIssue] {
  let primary = DeliveryTerminalCommit(failure)
  if failure.outcome is @sqlite.CommitNotApplied ||
    failure.primary.reply is @sqlite.SqlNotIssued {
    return Err(primary)
  }
  @publication.confirm_publication_store_commit(
    @publication.Unknown(primary),
    confirm_attempt=Some(() => self.observe_fenced_delivery_terminal(original)),
    retain_failure=(primary, observation) => {
      match observation {
        OperationCleanup(_, cleanup) => OperationCleanup(Some(primary), cleanup)
        _ => primary
      }
    },
  )
}

///|
fn Store::commit_delivery_terminal_write(
  self : Store,
  original : NativeDeliveryTerminalOriginal,
  revision : Int64,
) -> Result[Int64, NativePublicationStoreIssue] {
  match self.database.commit_journal_write() {
    Ok(_) => Ok(revision)
    Err(failure) => {
      original.commit_failure = Some(failure)
      self.recover_delivery_terminal_commit(original, failure)
    }
  }
}

///|
fn Store::apply_canonical_terminal_delivery(
  self : Store,
  original : NativeDeliveryTerminalOriginal,
  record_revision : Int64,
) -> Result[NativeDeliveryTerminalWrite, NativePublicationStoreIssue] {
  let (head_key, revision, streaming_body) = original.proposal.streaming_head()
  guard revision == record_revision else { return Err(StateCollision) }
  let rows = original.proposal.mutations()
  let (head_namespace, _, _, next_body) = rows[rows.length() - 1]
  let database = self.database
  let head = match
    database.read_with_body_limit(
      head_namespace,
      head_key,
      Int32::max(streaming_body.length(), next_body.length()).to_int64(),
    ) {
    Ok(row) => row
    Err(@sqlite.NotFound) => return Err(StateCollision)
    Err(issue) => return Err(Database(issue))
  }
  if head.revision == revision + 1L && head.body == next_body {
    return require_native_delivery_terminal_contract_rows(
      (scope, key, limit) => database.read_with_body_limit(scope, key, limit),
      rows,
    ).map(_ => Observed(head.revision))
  }
  if head.revision != revision || head.body != streaming_body {
    return Err(StateCollision)
  }
  self.invalidate_publication_read_generation()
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
    if !original.proposal.matches(terminal, receipt) {
      return Err(
        match original.commit_failure {
          Some(failure) => DeliveryTerminalCommit(failure)
          None => StateCollision
        },
      )
    }
    if original.commit_failure is Some(failure) {
      return store.recover_delivery_terminal_commit(original, failure)
    }
    return store.with_canonical_publication_snapshot(() => {
      observe_native_delivery_terminal(original, (scope, key, limit) => {
        store.database.read_with_body_limit(scope, key, limit)
      })
    })
  }
  match store.require_original_publication_database_file() {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let original : NativeDeliveryTerminalOriginal = {
    proposal: @publication.publication_store_terminal_proposal(
      self.attempt,
      self.streaming,
      terminal,
      receipt,
    ),
    commit_failure: None,
    lookup: None,
  }
  let database = store.database
  match database.begin_journal_write() {
    Ok(_) => ()
    Err(issue) => return Err(Database(issue.issue))
  }
  let applied = store
    .require_indexed_delivery_available(self.index)
    .bind(_ => {
      store.apply_canonical_terminal_delivery(original, self.record_revision)
    })
  match applied {
    Ok(Applied(revision)) => {
      self.terminal_original = Some(original)
      store.commit_delivery_terminal_write(original, revision)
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
