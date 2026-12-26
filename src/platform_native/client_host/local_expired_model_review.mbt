///|
// A completed Run can still carry the historical claimed Checkpoint. Check
// terminal state at the originating Submission and committed publication.
fn NativeLocalHostConnection::expire_answered_model_review(
  self : NativeLocalHostConnection,
  capture : NativeLocalJournalCapture,
  store : @publication_store.Store,
  namespace_id : String,
  binding : String,
  policy : NativeLocalRunPolicyBinding,
  location : @host.ClientCheckpointLocator,
  locator_body : Bytes,
  now : String,
  operations : NativeClientJournalOperationAccess,
  write : @sqlite.NativeStoreWrite,
) -> Result[Unit, NativeClientRunJournalIssue] {
  match
    write
    .read_access()
    .observe_body_extent("effect_review_custody", location.checkpoint_cid) {
    Ok(_) => ()
    Err(@sqlite.NotFound) => return Ok(())
    Err(issue) => return Err(Physical(issue))
  }
  let reads = Some(operations.reads)
  let request = location.request
  let run = match self.journal.retained(request, reads~) {
    Ok(Some(run)) => run
    Ok(None) => return Err(CustodyLost)
    Err(issue) => return Err(issue)
  }
  guard run.publication_binding == Some(binding) else { return Ok(()) }
  self.journal.transaction_with_reads(
    () => {
      let original = match
        self.journal.retained(request, reads~, observe_fresh_run=true) {
        Ok(Some(value)) if value.revision == run.revision => value
        Ok(_) => return Err(Checkpoint(StaleRevision))
        Err(issue) => return Err(issue)
      }
      let limits = native_checkpoint_limits()
      let checkpoint = match location.state {
        @host.ActiveCheckpointLocator => {
          guard original.checkpoint is Some(value) &&
            location.matches_active(
              locator_body,
              request,
              value.artifact,
              original.revision,
            ) else {
            return Err(CustodyLost)
          }
          value
        }
        @host.PreparationCheckpointLocator(_) => return Err(CustodyLost)
        @host.ArchivedCheckpointLocator(_)
        | @host.CheckpointArchiveReference(_) => {
          let wire = match
            @host.read_client_checkpoint_archive(
              location,
              (table, key) => {
                client_journal_read(self.database, table, key, reads~)
              },
              (bytes, nodes, depth) => {
                capture
                .prepare_model_entry_construction(Some(bytes), nodes~, depth~)
                .map_err(_ => CustodyLost)
              },
              CustodyLost,
            ) {
            Ok(wire) => wire
            Err(issue) => return Err(issue)
          }
          guard location.waiting_revision < original.revision &&
            capture.prepare_model_entry_construction(
              Some(wire.length() * 3),
              nodes=limits.max_nodes,
              depth=limits.max_depth,
            )
            is Ok(_) else {
            return Err(CustodyLost)
          }
          match
            @host.decode_client_checkpoint_journal_row(
              wire,
              original.definition,
              limits,
            ) {
            Ok(value) => value
            Err(_) => return Err(CustodyLost)
          }
        }
      }
      guard checkpoint.resolution_cid is Some(_) &&
        checkpoint.artifact.checkpoint.kind == @checkpoint.ModelInvocation &&
        checkpoint.artifact.checkpoint.checkpoint_id == location.checkpoint_id &&
        checkpoint.artifact.checkpoint_cid == location.checkpoint_cid else {
        return Ok(())
      }
      let (reference, retention) = match
        policy.restore_read_original(original, reads~, capture=Some(capture)) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      guard @publication.result_retention_delete_by(
          @host.client_local_run_policy_original_retention(retention),
        )
        is Some(deadline) &&
        now >= deadline else {
        return Ok(())
      }
      let submission = match
        self.journal.retained_submission(reference, reads~) {
        Ok(Some(value)) => value
        Ok(None) => return Err(CustodyLost)
        Err(issue) => return Err(issue)
      }
      guard submission.restored_state_original is Some(state) &&
        state.resolve() is Ok(terminal) &&
        terminal.original_manifest() is Some(_) else {
        return Ok(())
      }
      let publication = match
        install_native_client_cancellation_publication(
          store,
          namespace_id,
          limits.max_wire_bytes,
          limits.max_nodes,
          limits.max_depth,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      match (publication.observe)(original, operations) {
        Ok(true) => ()
        Ok(false) => return Err(CustodyLost)
        Err(issue) => return Err(issue)
      }
      native_content_evidence_key(self, operations.reads)
      .map_err(_ => NativeClientRunJournalIssue::CustodyLost)
      .bind(key => {
        store
        .retire_answered_model_review_in_journal_write(
          write,
          checkpoint.artifact,
          capture.crypto,
          key,
          bytes => {
            bytes <= 2147483647L &&
            capture.prepare_model_entry_construction(
              Some(bytes.to_int()),
              nodes=16,
              depth=2,
            )
            is Ok(_)
          },
        )
        .map_err(issue => PublicationObservation(issue))
      })
    },
    reads~,
  )
}
