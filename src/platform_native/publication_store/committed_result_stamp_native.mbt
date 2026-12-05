///|
priv struct NativePublicationStampOwner {
  connection : @run_host.ClientJournalPhysicalConnection
  generation : @run_host.ClientJournalFactGeneration
  mut write_attempt : Int64
}

///|
#derive(Eq)
priv struct NativeCommittedResultSelection {
  namespace_id : String
  authority_scope_cid : String
  run_definition_cid : String
  result_name : String
  max_wire_bytes : Int32
  max_nodes : Int32
  max_depth : Int32
}

///|
struct NativeCommittedResultFact {
  original : @run_host.ClientJournalSelectedFact[
    NativeCommittedResultSelection,
    NativeCommittedResult,
  ]
}

///|
extern "C" fn native_publication_result_timing_count(tag : Int32) -> Unit = "actql_native_timing_count"

///|
/// Whether this is the installed AQLP Store. Its independent physical Read
/// supplies the generation for retained publication data.
pub fn Store::uses_stamped_publication_reads(self : Store) -> Bool {
  self.canonical_publication
}

///|
/// Test a held fact against the most recent observed generation, after the
/// actual Store scope returned. No current observation or permission is made.
pub fn NativeCommittedResultFact::retained_generation_current(
  self : NativeCommittedResultFact,
) -> Bool {
  self.original.is_current()
}

///|
fn Store::invalidate_publication_read_generation(self : Store) -> Unit {
  if self.publication_stamp_owner is Some(owner) {
    owner.generation.invalidate()
  }
}

///|
fn Store::observe_publication_read_stamp(
  self : Store,
  store_read : @sqlite.NativeStoreRead,
) -> Result[
  @run_host.ClientJournalOriginalDataStamp?,
  NativePublicationStoreIssue,
] {
  let (raw, attempt) = match store_read.read_data_version() {
    Ok(value) => value
    Err(issue) if issue is @sqlite.Physical(_) => {
      self.invalidate_publication_read_generation()
      // A declined PRAGMA may have ended the transaction. A fallback body
      // read is allowed only inside the still-active original snapshot.
      return match self.database.transaction_state() {
        Ok(@sqlite.ActiveSqliteTransaction) => Ok(None)
        Ok(@sqlite.NoActiveSqliteTransaction) => Err(Database(issue))
        Err(state) => Err(Database(state))
      }
    }
    Err(issue) => return Err(Database(issue))
  }
  guard @run_host.client_journal_physical_data_version(raw) is Some(version) &&
    attempt < 9223372036854775807L else {
    self.invalidate_publication_read_generation()
    return Ok(None)
  }
  // The physical acquisition below checked this inode immediately before
  // BEGIN. The Common connection token is nominal for this Store alone.
  let identity : @run_host.ClientJournalPhysicalDatabaseIdentity = {
    device: self.journal_identity.device,
    inode: self.journal_identity.inode,
  }
  let owner = match self.publication_stamp_owner {
    Some(owner) => {
      if owner.write_attempt != attempt {
        owner.generation.invalidate()
        owner.write_attempt = attempt
      }
      owner
    }
    None => {
      let connection = @run_host.bind_client_journal_physical_connection(
        identity,
      )
      let owner = {
        connection,
        generation: @run_host.bind_client_journal_fact_generation(connection),
        write_attempt: attempt,
      }
      self.publication_stamp_owner = Some(owner)
      owner
    }
  }
  guard owner.connection.observe_read_stamp(identity, version) is Some(stamp) else {
    owner.generation.invalidate()
    return Err(StateCollision)
  }
  Ok(owner.generation.admit_read(stamp))
}

///|
fn Store::observe_committed_result_on_snapshot(
  self : Store,
  store_read : @sqlite.NativeStoreRead,
  selection : NativeCommittedResultSelection,
  prior : NativeCommittedResultFact?,
  stamp : @run_host.ClientJournalOriginalDataStamp?,
) -> Result[
  (NativeCommittedResult?, NativeCommittedResultFact?),
  NativePublicationStoreIssue,
] {
  if stamp is Some(stamp) &&
    prior is Some(fact) &&
    fact.original.read(selection, stamp) is Some(result) {
    return Ok((Some(result), prior))
  }
  // The counter represents the real body path, including a physical refusal.
  native_publication_result_timing_count(43)
  let observed = self.resolve_committed_result_in_scope(
    store_read,
    selection.namespace_id,
    selection.authority_scope_cid,
    selection.run_definition_cid,
    selection.result_name,
    selection.max_wire_bytes,
    selection.max_nodes,
    selection.max_depth,
  )
  observed.map(result => {
    let fact = match (stamp, result) {
      (Some(stamp), Some(result)) =>
        Some({
          original: @run_host.retain_client_journal_selection(
            selection, stamp, result,
          ),
        })
      _ => None
    }
    (result, fact)
  })
}

///|
fn Store::require_original_publication_database_file(
  self : Store,
) -> Result[Unit, NativePublicationStoreIssue] {
  let name = @run_host.client_local_publication_database_filename()
  match self.root.inspect_generation(name) {
    Ok(Some(file)) if file.device == self.journal_identity.device &&
      file.inode == self.journal_identity.inode => Ok(())
    Ok(_) => {
      self.invalidate_publication_read_generation()
      Err(StateCollision)
    }
    Err(issue) => {
      self.invalidate_publication_read_generation()
      Err(Filesystem(issue))
    }
  }
}

///|
fn[T] Store::with_canonical_publication_snapshot(
  self : Store,
  read : () -> Result[T, NativePublicationStoreIssue],
) -> Result[T, NativePublicationStoreIssue] {
  match self.require_original_publication_database_file() {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let data = match self.database.transaction_step(@sqlite.BeginDeferred) {
    Ok(_) => read()
    // A SQL-confirmed BEGIN owns a real snapshot even if its return refused.
    // Keep its primary cause through the exact original stop attempt.
    Err(failure) if failure.reply is @sqlite.SqlConfirmed =>
      Err(Database(failure.issue))
    Err(failure) => {
      // A rejected/unissued BEGIN cannot authorize stopping another scope.
      // A lost original reply keeps cleanup with this same physical owner.
      let routing_failed = match failure.issue {
        @sqlite.OperationRoutingBefore(_)
        | @sqlite.OperationRoutingAfter(_, _) => true
        _ => false
      }
      if failure.reply is @sqlite.SqlReplyLost || routing_failed {
        self.database.fence_transactions()
      }
      return Err(Database(failure.issue))
    }
  }
  match self.database.rollback_journal_write() {
    Ok(_) => {
      // An open SQLite connection can continue reading a replaced pathname's
      // prior inode. Keep the result provisional through the final file check.
      if data is Ok(_) {
        match self.require_original_publication_database_file() {
          Ok(_) => ()
          Err(issue) => return Err(issue)
        }
      }
      data
    }
    Err(stop) =>
      Err(
        OperationCleanup(
          match data {
            Ok(_) => None
            Err(primary) => Some(primary)
          },
          Database(native_payload_stop_issue(stop)),
        ),
      )
  }
}

///|
/// Reuse a positive result only inside a fresh read of the same AQLP Store
/// and the same physical generation. A changed or unavailable stamp never
/// narrows the existing authorization or supplies a missing result.
pub fn Store::resolve_stamped_committed_result(
  self : Store,
  namespace_id : String,
  authority_scope_cid : String,
  run_definition_cid : String,
  result_name : String,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  prior~ : NativeCommittedResultFact? = None,
) -> Result[
  (NativeCommittedResult?, NativeCommittedResultFact?),
  NativePublicationStoreIssue,
] {
  guard self.canonical_publication && self.operation_original is Some(original) else {
    return Err(InvalidConfiguration)
  }
  let observed = self.with_read(fn(store_read) {
    // The mark owner, scope replies and optional positive fact coexist with
    // the pre-existing bounded result bodies. Retained output stays in Read.
    let peak = @execution.preparation_representation_cost({
      record_headers: 15L,
      reference_slots: 28L,
      scalar_words: 18L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    }).unwrap()
    let block = @sqlite.publication_construction_block_bound(8, 0, 0)
    match
      original.prepare_publication_construction(
        peak,
        Int64::max(peak, block),
        block,
        true,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(Database(issue))
    }
    self.with_canonical_publication_snapshot(() => {
      self
      .observe_publication_read_stamp(store_read)
      .bind(stamp => {
        self.observe_committed_result_on_snapshot(
          store_read,
          {
            namespace_id,
            authority_scope_cid,
            run_definition_cid,
            result_name,
            max_wire_bytes,
            max_nodes,
            max_depth,
          },
          prior,
          stamp,
        )
      })
    })
  })
  if observed is Err(_) {
    // A successfully sampled mark is usable only after the original SQLite
    // stop and the actual Store scope both return.
    self.invalidate_publication_read_generation()
  }
  observed
}
