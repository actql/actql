///|
priv enum NativeDeliveryTerminalWrite {
  Applied(Int64)
  Observed(Int64)
}

///|
priv enum NativeFencedStoreLookupOriginal {
  SavedResultRows(FixedArray[@run_host.ClientJournalPhysicalMutation])
  JournalPlan(@run_host.ClientJournalPhysicalWritePlan)
  PublicationRows
}

///|
fn NativeFencedStoreLookupOriginal::same_observation(
  self : Self,
  other : Self,
) -> Bool {
  match (self, other) {
    (SavedResultRows(original), SavedResultRows(current)) =>
      physical_equal(original, current)
    (JournalPlan(original), JournalPlan(current)) =>
      physical_equal(original, current)
    _ => false
  }
}

///|
priv enum NativeSavedResultLookup {
  SavedResultLookupActive
  SavedResultLookupCleanup(
    NativeFencedStoreLookupOriginal,
    @sqlite.NativeLookupRead,
  )
}

///|
fn Store::retire_saved_result_lookup(
  self : Store,
) -> Result[Unit, NativePublicationStoreIssue] {
  match self.saved_result_lookup {
    None => Ok(())
    Some(SavedResultLookupActive) => Err(CleanupPending)
    Some(SavedResultLookupCleanup(_, lookup)) =>
      lookup
      .retry_cleanup()
      .map(_ => self.saved_result_lookup = None)
      .map_err(issue => Database(issue))
  }
}

///|
/// The original connection is already fenced. Return the exact lookup Read
/// before acknowledging its observation, including on a failed comparison.
pub fn Store::observe_saved_result_commit(
  self : Store,
  database : @sqlite.Database,
  mutations : FixedArray[@run_host.ClientJournalPhysicalMutation],
  confirm : (FixedArray[@run_host.ClientJournalPhysicalRow?]) -> Bool,
) -> Result[Bool, NativePublicationStoreIssue] {
  self.observe_owned_fenced_store_rows(database, SavedResultRows(mutations), lookup => {
    observe_saved_result_commit_rows(lookup, mutations).map(confirm)
  })
}

///|
/// Confirm the complete successor of this plan on the original fenced
/// connection. Keep the plan itself if returning the Read needs a retry.
/// This observation does not acknowledge COMMIT or grant execution authority.
pub fn Store::observe_journal_plan_commit(
  self : Store,
  database : @sqlite.Database,
  plan : @run_host.ClientJournalPhysicalWritePlan,
) -> Result[Bool, NativePublicationStoreIssue] {
  self.observe_owned_fenced_store_rows(database, JournalPlan(plan), lookup => {
    let mut failure = None
    let confirmed = plan.matches_successor((namespace_name, key, revision, body) => {
      match
        self.match_fenced_journal_successor(
          database, lookup, namespace_name, key, revision, body,
        ) {
        Ok(matches) => matches
        Err(issue) => {
          failure = Some(issue)
          false
        }
      }
    })
    match failure {
      Some(issue) => Err(issue)
      None => Ok(confirmed)
    }
  })
}

///|
fn Store::match_fenced_journal_successor(
  self : Store,
  database : @sqlite.Database,
  lookup : @sqlite.NativeLookupRead,
  namespace_name : String,
  key : String,
  revision : Int64,
  body : Bytes,
) -> Result[Bool, NativePublicationStoreIssue] {
  match_fenced_store_row(lookup, namespace_name, key, revision, body).bind(matches => {
    guard matches &&
      namespace_name == MODEL_EVIDENCE_CUSTODY &&
      key.has_prefix("captured-input:") else {
      return Ok(matches)
    }
    self
    .decode_private_evidence_parts(body, @publication.ModelInput)
    .bind(parts => {
      guard parts is Some(parts) else { return Ok(true) }
      parts
      .visit(
        key,
        (part_key, length) => {
          let table = effect_capture_parts_namespace
          lookup
          .read_header(table, part_key)
          .bind(header => {
            guard header.revision == 0L && header.body_bytes == length else {
              return Err(@sqlite.Collision)
            }
            // This fenced lookup stays on the same original database. The
            // portion was already funded by the staged Write's part geometry.
            database
            .read_exact_body_extent(table, part_key, header)
            .bind(row => lookup.require_current().map(_ => row))
          })
        },
        part_key => lookup.read_header(effect_capture_parts_namespace, part_key),
        _ => (),
      )
      .map(_ => true)
    })
  })
}

///|
fn[T] Store::observe_owned_fenced_store_rows(
  self : Store,
  database : @sqlite.Database,
  original : NativeFencedStoreLookupOriginal,
  observe : (@sqlite.NativeLookupRead) -> Result[T, NativePublicationStoreIssue],
) -> Result[T, NativePublicationStoreIssue] {
  if !physical_equal(self.database, database) {
    return Err(StateCollision)
  }
  match self.saved_result_lookup {
    Some(SavedResultLookupCleanup(pending, _)) if pending.same_observation(
        original,
      ) => ()
    Some(_) => return Err(StateCollision)
    None => ()
  }
  self.with_write(
    _ => self.observe_fenced_store_rows(original, observe),
    cleanup_work=true,
    final_close=true,
    physical_cleanup=true,
  )
}

///|
/// Keep the fenced Journal and its existing borrowed Store mark. This only
/// inspects the durable rows. It cannot grant another Write or Run state ACK.
pub fn Store::confirm_journal_publication(
  self : Self,
  write : @sqlite.NativeStoreWrite,
  expected : @publication.CommittedPublicationConfirmation,
  terminal_row~ : @run_host.ClientJournalPhysicalExactRow? = None,
) -> Result[Unit, NativePublicationStoreIssue] {
  guard write.read_access().belongs_to(self.database) else {
    return Err(StateCollision)
  }
  guard self.saved_result_lookup is None else { return Err(CleanupPending) }
  self
  .require_borrowed_journal_scope(write.read_access())
  .bind(_ => {
    self.operation_body_active = true
    defer {
      self.operation_body_active = false
    }
    self.observe_fenced_store_rows(PublicationRows, lookup => {
      let exact = (namespace_name, key, revision, body : Bytes) => {
        match
          match_fenced_store_row(lookup, namespace_name, key, revision, body) {
          Ok(true) => Ok(())
          Ok(false) => Err(StateCollision)
          Err(issue) => Err(issue)
        }
      }
      expected
      .compare(_ => StateCollision, (namespace_name, key, body) => {
        exact(namespace_name, key, 0L, body)
      })
      .bind(_ => {
        match terminal_row {
          None => Ok(())
          Some(expected) =>
            exact(
              expected.namespace_name,
              expected.row.key,
              expected.row.revision,
              expected.row.body,
            )
        }
      })
    })
  })
}

///|
fn match_fenced_store_row(
  lookup : @sqlite.NativeLookupRead,
  namespace_name : String,
  key : String,
  revision : Int64,
  body : Bytes,
) -> Result[Bool, NativePublicationStoreIssue] {
  lookup
  .matches_exact_record(namespace_name, key, revision, body)
  .map_err(issue => Database(issue))
}

///|
fn[T] Store::observe_fenced_store_rows(
  self : Store,
  original : NativeFencedStoreLookupOriginal,
  read : (@sqlite.NativeLookupRead) -> Result[T, NativePublicationStoreIssue],
) -> Result[T, NativePublicationStoreIssue] {
  self
  .require_original_publication_database_file()
  .bind(_ => self.retire_saved_result_lookup())
  .bind(_ => {
    let lookup = match self.database.prepare_lookup_read() {
      Ok(@sqlite.ReadyLookupRead(value)) => value
      Ok(@sqlite.PendingLookupRead(value, issue)) => {
        self.saved_result_lookup = Some(
          SavedResultLookupCleanup(original, value),
        )
        return Err(Database(issue))
      }
      Err(issue) => return Err(Database(issue))
    }
    self.saved_result_lookup = Some(SavedResultLookupActive)
    let observed = read(lookup)
    match lookup.finish() {
      Err(issue) => {
        self.saved_result_lookup = Some(
          SavedResultLookupCleanup(original, lookup),
        )
        Err(
          OperationCleanup(
            match observed {
              Ok(_) => None
              Err(primary) => Some(primary)
            },
            Database(issue),
          ),
        )
      }
      Ok(_) => {
        self.saved_result_lookup = None
        observed.bind(value => {
          self.require_original_publication_database_file().map(_ => value)
        })
      }
    }
  })
}

///|
fn observe_saved_result_commit_rows(
  lookup : @sqlite.NativeLookupRead,
  mutations : FixedArray[@run_host.ClientJournalPhysicalMutation],
) -> Result[
  FixedArray[@run_host.ClientJournalPhysicalRow?],
  NativePublicationStoreIssue,
] {
  let rows : Array[@run_host.ClientJournalPhysicalRow?] = []
  for mutation in mutations {
    let key = mutation.target
    match
      lookup.read_with_body_limit(
        key.namespace_name,
        key.key,
        mutation.body.length().to_int64(),
      ) {
      Ok(row) =>
        rows.push(
          Some({ key: key.key, revision: row.revision, body: row.body, }),
        )
      Err(@sqlite.NotFound) => rows.push(None)
      Err(issue) => return Err(Database(issue))
    }
  }
  Ok(FixedArray::from_array(rows))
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
fn observe_native_delivery_terminal(
  original : NativeDeliveryTerminalOriginal,
  read : NativeDeliveryTerminalReader,
  observed_head~ : (Int64, Bytes)? = None,
) -> Result[Int64, NativePublicationStoreIssue] {
  original.proposal.observe_successor(
    (namespace_name, key, limit) => {
      match read(namespace_name, key, limit) {
        Ok(row) => Ok(Some((row.revision, row.body)))
        Err(@sqlite.NotFound) => Ok(None)
        Err(issue) => Err(Database(issue))
      }
    },
    mismatch => {
      match mismatch {
        @publication.MissingHead | @publication.ChangedHead =>
          if observed_head is Some(_) {
            StateCollision
          } else {
            DeliveryAttemptUnresolved
          }
        @publication.MissingContract | @publication.ChangedContract =>
          StateCollision
      }
    },
    observed_head~,
  )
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
  store_write : @sqlite.NativeStoreWrite,
  original : NativeDeliveryTerminalOriginal,
  record_revision : Int64,
) -> Result[NativeDeliveryTerminalWrite, NativePublicationStoreIssue] {
  let (head_key, revision, streaming_body) = original.proposal.streaming_head()
  guard revision == record_revision else { return Err(StateCollision) }
  let rows = original.proposal.mutations()
  let (head_namespace, _, _, next_body) = rows[rows.length() - 1]
  let head = match
    store_write
    .read_access()
    .read_with_body_limit(
      head_namespace,
      head_key,
      Int32::max(streaming_body.length(), next_body.length()).to_int64(),
    ) {
    Ok(row) => row
    Err(@sqlite.NotFound) => return Err(StateCollision)
    Err(issue) => return Err(Database(issue))
  }
  if head.revision == revision + 1L {
    return observe_native_delivery_terminal(
      original,
      (scope, key, limit) => {
        store_write.read_access().read_with_body_limit(scope, key, limit)
      },
      observed_head=Some((head.revision, head.body)),
    ).map(revision => Observed(revision))
  }
  if head.revision != revision || head.body != streaming_body {
    return Err(StateCollision)
  }
  self.invalidate_publication_read_generation()
  for (namespace_name, key, expected, body) in rows {
    let written = match expected {
      Some(prior) =>
        store_write.compare_exchange(namespace_name, key, prior, body)
      None => store_write.insert(namespace_name, key, body)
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
  store_write : @sqlite.NativeStoreWrite,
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
        store_write.read_access().read_with_body_limit(scope, key, limit)
      })
    })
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
  store
  .stage_canonical_delivery_terminal(
    store_write,
    self.index,
    original,
    self.record_revision,
    () => self.terminal_original = Some(original),
  )
  .bind(applied => {
    match applied {
      Applied(revision) =>
        store.commit_delivery_terminal_write(original, revision)
      Observed(revision) => Ok(revision)
    }
  })
}

///|
fn Store::stage_canonical_delivery_terminal(
  self : Store,
  store_write : @sqlite.NativeStoreWrite,
  index : @publication.PublicationContract,
  original : NativeDeliveryTerminalOriginal,
  record_revision : Int64,
  retain_original : () -> Unit,
) -> Result[NativeDeliveryTerminalWrite, NativePublicationStoreIssue] {
  match self.require_original_publication_database_file() {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let database = self.database
  match database.begin_journal_write() {
    Ok(_) => ()
    Err(issue) => return Err(Database(issue.issue))
  }
  let applied = self
    .require_indexed_delivery_available(store_write.read_access(), index)
    .bind(_ => {
      self.apply_canonical_terminal_delivery(
        store_write, original, record_revision,
      )
    })
  match applied {
    Ok(Applied(_)) => {
      retain_original()
      applied
    }
    Ok(Observed(_)) => {
      retain_original()
      match database.rollback_journal_write() {
        Ok(_) => applied
        Err(stop) => {
          self.invalidate_publication_read_generation()
          Err(Database(native_payload_stop_issue(stop)))
        }
      }
    }
    Err(primary) =>
      match database.rollback_journal_write() {
        Ok(_) => Err(primary)
        Err(stop) => {
          self.invalidate_publication_read_generation()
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

///|
fn Store::record_delivery_reader_preparation_failure(
  self : Store,
  store_write : @sqlite.NativeStoreWrite,
  index : @publication.PublicationContract,
  started : (
    @publication.PublicationContract,
    @publication.PublicationContract,
    Int64,
  ),
  observed_at : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[Unit, NativePublicationStoreIssue] {
  let (attempt, streaming, revision) = started
  let state = @publication.delivery_failure_terminal_state(
    @publication.prepare_delivery_failure_terminal(false),
  )
  let terminal = delivery_issuance(
    @publication.issue_delivery_record(
      attempt,
      Some(streaming),
      state,
      0L,
      "exact",
      None,
      None,
      None,
      None,
      observed_at,
      [],
      max_wire_bytes,
      max_nodes,
      max_depth,
    ),
  )
  terminal.bind(terminal => {
    if !self.canonical_publication {
      return append_next_delivery_record(
        store_write, attempt, revision, terminal,
      ).map(_ => ())
    }
    let original : NativeDeliveryTerminalOriginal = {
      proposal: @publication.publication_store_terminal_proposal(
        attempt,
        streaming,
        terminal,
        None,
      ),
      commit_failure: None,
      lookup: None,
    }
    self
    .stage_canonical_delivery_terminal(store_write, index, original, revision, () => {
      ()
    })
    .bind(applied => {
      match applied {
        // The regular attempt lookup observes a possibly issued terminal
        // after this caller returns without a live reader session.
        Applied(_) =>
          self.database
          .commit_journal_write()
          .map_err(issue => DeliveryTerminalCommit(issue))
        Observed(_) => Ok(())
      }
    })
  })
}
