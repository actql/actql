///|
#cfg(target="native")
priv struct NativePublicationStampOwner {
  connection : @run_host.ClientJournalPhysicalConnection
  generation : @run_host.ClientJournalFactGeneration
  mut write_attempt : Int64
}

///|
#cfg(target="native")
priv struct PublicationStamp {
  mut owner : NativePublicationStampOwner?
}

///|
#cfg(target="js")
priv enum PublicationStamp {
  NoNativePublicationStamp
}

///|
#cfg(target="native")
fn new_publication_stamp() -> PublicationStamp {
  { owner: None, }
}

///|
#cfg(target="js")
fn new_publication_stamp() -> PublicationStamp {
  NoNativePublicationStamp
}

///|
#cfg(target="native")
extern "C" fn publication_result_timing_count_ffi(tag : Int32) -> Unit = "actql_native_timing_count"

///|
#cfg(target="native")
let publication_result_counter : ((Int32) -> Unit)? = Some(
  publication_result_timing_count_ffi,
)

///|
// Native timing is an optional diagnostic and does not fund the Read.
#cfg(not(target="native"))
let publication_result_counter : ((Int32) -> Unit)? = None

///|
fn native_publication_result_timing_count(tag : Int32) -> Unit {
  if publication_result_counter is Some(count) {
    count(tag)
  }
}

///|
/// The publication shares the installed Run Journal's SQLite database.
pub fn Store::uses_combined_publication(self : Store) -> Bool {
  self.canonical_publication
}

///|
fn Store::invalidate_publication_read_generation(self : Store) -> Unit {
  self.publication_stamp.invalidate()
}

///|
#cfg(target="native")
fn PublicationStamp::invalidate(self : PublicationStamp) -> Unit {
  if self.owner is Some(owner) {
    owner.generation.invalidate()
  }
}

///|
/// JS has no Native capture stamp to invalidate.
#cfg(target="js")
fn PublicationStamp::invalidate(_self : PublicationStamp) -> Unit {

}

///|
#cfg(target="native")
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
  let owner = match self.publication_stamp.owner {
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
      self.publication_stamp.owner = Some(owner)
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
// Without a physical generation stamp, the original Read verifies the full
// saved evidence before reusing it.
#cfg(target="js")
fn Store::observe_publication_read_stamp(
  _self : Store,
  _store_read : @sqlite.NativeStoreRead,
) -> Result[
  @run_host.ClientJournalOriginalDataStamp?,
  NativePublicationStoreIssue,
] {
  Ok(None)
}

///|
/// The committed head identifies one shared manifest. Use the original Store's
/// record extent in this snapshot, retaining the immutable revision check.
fn Store::original_manifest_read(
  self : Store,
  rows : @sqlite.NativeStoreRead,
) -> @publication.StoredManifestRead[NativePublicationStoreIssue] {
  {
    wire_bytes: self.max_record_bytes,
    read: cid => {
      @run_host.read_client_publication_store_body(
        target => self.read_publication_point(rows, target),
        @run_host.ReadPublicationContract(
          cid,
          self.max_record_bytes.to_int64(),
          Some(0L),
        ),
        StateCollision,
      )
    },
  }
}

///|
/// Select one Result through the original combined Store snapshot.
pub fn[Run, T] Store::read_saved_result_original(
  self : Store,
  store_read : @sqlite.NativeStoreRead,
  namespace_id : String,
  authority_scope_cid : String,
  run_definition_cid : String,
  result_name : String,
  original_store : @run_host.ClientLocalPublicationStoreOriginal,
  policy : @run_host.ClientLocalRunPolicyOriginal,
  observed_at : String,
  limits : @publication.CommittedPublicationLimits,
  prepare_run : () -> Result[Run, NativePublicationStoreIssue],
  bind_original : (Run, @publication.PublicationContract) -> Result[
    @run_host.CommittedReadContext,
    NativePublicationStoreIssue,
  ],
  select_policy : (Run, String) -> Result[
    @publication.CapturedEffectDependencyBody,
    NativePublicationStoreIssue,
  ],
  admit : (
    @sqlite.NativeStoreRead,
    Run,
    @run_host.ClientCommittedResultRead,
    (@run_host.ClientJournalPhysicalBodyTarget) -> Result[
      @run_host.ClientJournalPhysicalRow?,
      NativePublicationStoreIssue,
    ],
  ) -> Result[T, NativePublicationStoreIssue],
  confirm_unpublished~ : (() -> Result[Bool, NativePublicationStoreIssue])? = None,
) -> Result[T, NativePublicationStoreIssue] {
  guard self.operation_original is Some(original) &&
    store_read.matches_original_store_operation(original) else {
    return Err(InvalidConfiguration)
  }
  let deletion = match
    @run_host.local_sdk_delivery_deletion_fence_coordinates(
      namespace_id, authority_scope_cid, run_definition_cid,
    ) {
    Ok(value) => value
    Err(_) => return Err(StateCollision)
  }
  self.with_canonical_publication_snapshot(() => {
    let run = match prepare_run() {
      Ok(run) => run
      Err(issue) => return Err(issue)
    }
    self
    .require_publication_delivery_available(
      store_read,
      namespace_id,
      authority_scope_cid,
      run_definition_cid,
      retired=confirm_unpublished.map(_ => SelectedResultMissing),
    )
    .bind(_ => {
      let read = target => self.read_publication_point(store_read, target)
      @run_host.read_client_committed_result_in_original(
        original_store,
        deletion,
        result_name,
        limits,
        policy,
        self.original_manifest_read(store_read),
        read,
        request => bind_original(run, request),
        issue => {
          match issue {
            @publication.CommittedPublicationBounds => DeliveryLimit
            _ => StateCollision
          }
        },
        () => {
          match confirm_unpublished.map(confirm => confirm()) {
            Some(Ok(true)) => SelectedResultMissing
            Some(Err(issue)) => issue
            None | Some(Ok(false)) => Database(@sqlite.NotFound)
          }
        },
        SelectedResultMissing,
        ReadResultWithSchema(observed_at),
        select_policy=cid => select_policy(run, cid),
      ).bind(result => admit(store_read, run, result, read))
    })
  })
}

///|
fn Store::require_original_publication_database_file(
  self : Store,
) -> Result[Unit, NativePublicationStoreIssue] {
  let (root, name) = match self.borrowed_journal_root {
    Some(root) => (root, @run_host.client_local_journal_database_filename())
    None => (self.root, @run_host.client_local_publication_database_filename())
  }
  match root.inspect_generation(name) {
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
fn Store::prepare_combined_result_construction(
  self : Store,
) -> Result[Unit, NativePublicationStoreIssue] {
  guard self.operation_original is Some(original) else {
    return Err(InvalidConfiguration)
  }
  match original.has_publication_constructor() {
    Err(issue) => return Err(Database(issue))
    Ok(false) => return Ok(())
    Ok(true) => ()
  }
  let peak = @execution.preparation_representation_cost({
    record_headers: 15L,
    reference_slots: 28L,
    scalar_words: 18L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }).unwrap()
  let block = @sqlite.publication_construction_block_bound(8, 0, 0)
  original
  .prepare_publication_construction(peak, Int64::max(peak, block), block, true)
  .map_err(issue => Database(issue))
}

///|
fn Store::resolve_combined_store_result(
  self : Store,
  store_read : @sqlite.NativeStoreRead,
  namespace_id : String,
  authority_scope_cid : String,
  run_definition_cid : String,
  result_name : String,
  limits : @publication.CommittedPublicationLimits,
) -> Result[NativeCommittedResult?, NativePublicationStoreIssue] {
  native_publication_result_timing_count(43)
  self
  .require_publication_delivery_available(
    store_read, namespace_id, authority_scope_cid, run_definition_cid,
  )
  .bind(_ => {
    publication_commit_key(
      @publication.publication_index_scope_storage_key(
        namespace_id,
        authority_scope_cid,
        run_definition_cid,
        limits.wire_bytes,
        limits.nodes,
        limits.depth,
      ),
    )
  })
  .bind(key => {
    let head = match
      self.read_combined_publication_head(store_read, key, limits) {
      Ok((value, _)) => value
      Err(Database(@sqlite.NotFound)) => return Ok(None)
      Err(issue) => return Err(issue)
    }
    let invalid = issue => {
      match issue {
        @publication.CommittedPublicationBounds => DeliveryLimit
        _ => StateCollision
      }
    }
    let read = (namespace_name, key) => {
      @run_host.read_client_publication_store_row(
        target => self.read_publication_point(store_read, target),
        {
          key: { namespace_name, key, },
          max_body_bytes: limits.wire_bytes.to_int64(),
        },
        Some(0L),
        StateCollision,
      ).map(row => row.map(row => row.body))
    }
    let manifest_read = Some(self.original_manifest_read(store_read))
    @publication.committed_result_record_key(
      head.index_cid(),
      result_name,
      limits,
    )
    .map_err(invalid)
    .bind(key => read(@publication.COMMITTED_RESULT_RECORD_NAMESPACE, key))
    .bind(body => {
      match body {
        Some(body) =>
          @publication.read_stored_committed_result(
            head,
            result_name,
            body,
            read,
            limits,
            invalid,
            manifest_read~,
          ).map(value => Some(value))
        None =>
          @publication.confirm_undeclared_committed_result(
            head,
            result_name,
            read,
            limits,
            manifest_read~,
          )
          .map_err(issue => {
            @publication.map_stored_committed_result_issue(issue, invalid)
          })
          .map(_ => None)
      }
    })
  })
}
