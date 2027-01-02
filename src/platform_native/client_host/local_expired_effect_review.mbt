///|
fn native_expired_effect_review_marker(
  database : @sqlite.Database,
  reads : NativeClientJournalReadAccess?,
  artifact : @checkpoint.SealedCheckpoint,
) -> Result[Bool, NativeClientRunJournalIssue] {
  let table = @checkpoint.EXPIRED_CHECKPOINT_REVIEW_NAMESPACE
  let key = artifact.checkpoint_cid
  let original = match reads {
    Some(access) if physical_equal(access.database, database) =>
      (access.read_bounded)(table, key, 520L)
    Some(_) => return Err(CustodyLost)
    None => database.read_with_body_limit(table, key, 520L)
  }
  match original {
    Ok(row) if row.revision == 0L &&
      row.body == @checkpoint.expired_checkpoint_review_marker(artifact) =>
      Ok(true)
    Ok(_) => Err(CustodyLost)
    Err(@sqlite.NotFound) => Ok(false)
    Err(issue) => Err(Physical(issue))
  }
}

///|
/// Rejoin the selected Checkpoint to its exact retained Run and adopted Store
/// before retiring its Review in the original Journal.
pub fn NativeLocalJournalCapture::recover_expired_effect_review_in_original_read(
  self : NativeLocalJournalCapture,
  store : @publication_store.Store,
  namespace_id : String,
  now_ms : Int64,
  selected : NativeLocalCheckpointSelection,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  guard @values.epoch_milliseconds_timestamp(now_ms) is Some(at) else {
    return Err(Encoding)
  }
  self
  .retain_effect_journal_route_controls()
  .bind(_ => {
    self.with_borrowed_journal_in_original_read(
      () => Err(OriginalResourceScopePending),
      (host, _, operations, borrowed) => {
        let (authority, device, inode) = match store.custody_location() {
          Ok(value) => value
          Err(issue) => return Err(Journal(PublicationObservation(issue)))
        }
        let binding = match
          installed_publication_binding(namespace_id, authority, device, inode) {
          Ok(value) => value
          Err(issue) => return Err(Journal(issue))
        }
        host
        .expire_original_effect_review(
          self,
          store,
          binding,
          authority,
          selected.request,
          selected.checkpoint_id,
          selected.checkpoint_cid,
          at,
          operations,
          borrowed.rows,
        )
        .map_err(issue => Journal(issue))
      },
    )
  })
  .map(expired => {
    if expired {
      // A refused return stays eligible for bounded recovery. The confirmed
      // expiry remains the outcome of the selected Review operation.
      let _ = self.retire_selected_terminal_effect_in_original_read(
        store,
        namespace_id,
        selected,
        optional_limit=true,
      )
    }
  })
}

///|
fn NativeLocalHostConnection::expire_original_effect_review(
  self : NativeLocalHostConnection,
  capture : NativeLocalJournalCapture,
  store : @publication_store.Store,
  binding : String,
  authority : String,
  request : @host.ClientRequestIdentity,
  checkpoint_id : String,
  checkpoint_cid : String,
  now : String,
  operations : NativeClientJournalOperationAccess,
  write : @sqlite.NativeStoreWrite,
  current~ : () -> Bool = () => true,
) -> Result[Bool, NativeClientRunJournalIssue] {
  let reads = Some(operations.reads)
  let selected = match self.journal.retained(request, reads~) {
    Ok(Some(value)) => value
    Ok(None) => return Err(CustodyLost)
    Err(issue) => return Err(issue)
  }
  guard selected.publication_binding == Some(binding) &&
    !selected.cancellation_requested() &&
    selected.checkpoint is Some(checkpoint) &&
    checkpoint.resolution_cid is None &&
    @host.client_effect_run_checkpoint(checkpoint.artifact) &&
    checkpoint.artifact.checkpoint.checkpoint_id == checkpoint_id &&
    checkpoint.artifact.checkpoint_cid == checkpoint_cid &&
    @checkpoint.checkpoint_expired_at(checkpoint.artifact, now) == Ok(true) else {
    return Ok(false)
  }
  if checkpoint.state.status == @publication.Cancelled {
    return Ok(
      native_expired_effect_review_marker(
        self.database,
        reads,
        checkpoint.artifact,
      )
      is Ok(true),
    )
  }
  guard checkpoint.state.status == @publication.WaitingCheckpoint else {
    return Ok(false)
  }
  self.journal.transaction_with_reads(
    () => {
      let original = match self.journal.retained(request, reads~) {
        Ok(Some(record)) if record.revision == selected.revision => record
        Ok(_) => return Err(Checkpoint(StaleRevision))
        Err(issue) => return Err(issue)
      }
      guard current() else { return Err(AuthorizationDenied) }
      self
      .close_expired_effect_review_in_transaction(
        capture, store, authority, original, checkpoint, now, operations, write,
      )
      .bind(_ => if current() { Ok(true) } else { Err(AuthorizationDenied) })
    },
    reads~,
  )
}

///|
fn NativeLocalHostConnection::close_expired_effect_review_in_transaction(
  self : NativeLocalHostConnection,
  capture : NativeLocalJournalCapture,
  store : @publication_store.Store,
  authority : String,
  original : NativeClientRunRecord,
  checkpoint : NativeClientCheckpointRecord,
  now : String,
  operations : NativeClientJournalOperationAccess,
  write : @sqlite.NativeStoreWrite,
) -> Result[NativeClientRunRecord, NativeClientRunJournalIssue] {
  guard self.journal.transaction_active &&
    !original.cancellation_requested() &&
    checkpoint.state.status == @publication.WaitingCheckpoint &&
    checkpoint.resolution_cid is None &&
    @checkpoint.checkpoint_expired_at(checkpoint.artifact, now) == Ok(true) else {
    return Err(Checkpoint(Expired))
  }
  let key = match native_content_evidence_key(self, operations.reads) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  let retained = store.observe_restored_effect_checkpoint(
    checkpoint.artifact,
    authority,
    capture.crypto,
    layout => {
      capture
      .prepare_private_store_layouts_construction(1, _ => Some(layout))
      .map(retained => (key, retained))
    },
    operations.publication_read,
    journal_write=Some(write),
  )
  let (persisted, continuation, retained_bytes) = match retained {
    Ok(Ok(((_, persisted, continuation), bytes))) =>
      (persisted, continuation, bytes)
    Ok(Err(_)) => return Err(CapacityExceeded)
    Err(issue) => return Err(PublicationObservation(issue))
  }
  guard persisted.artifact == checkpoint.artifact else {
    return Err(CustodyLost)
  }
  // Target preflight has authenticated checkpoint and continuation originals,
  // but computation and the associated Preview have not started.
  if checkpoint.artifact.checkpoint.kind == @checkpoint.EffectSet {
    guard checkpoint_cursor(continuation) is Some(value) &&
      @decode.open_object(value) is Ok(fields) &&
      epoch_text(fields, "authoring_context_cid") is Some(authoring) &&
      saved_effect_preview_wire_cid(fields) is Ok(preview_wire_cid) &&
      epoch_text(fields, "review_projection_cid") ==
      Some(checkpoint.artifact.checkpoint.review_projection_cid) else {
      return Err(CustodyLost)
    }
    let (extent, layout) = match
      operations.publication_read.with_read(store, read => {
        read.effect_preview_restore_construction(
          persisted, authoring, preview_wire_cid,
        )
      }) {
      Ok(value) => value
      Err(issue) => return Err(PublicationObservation(issue))
    }
    match
      capture.prepare_private_store_layouts_construction(
        1,
        _ => Some(layout),
        additional_retained=retained_bytes,
      ) {
      Ok(_) => ()
      Err(_) => return Err(CapacityExceeded)
    }
    match
      operations.publication_read.with_read(store, read => {
        read
        .read_effect_preview_original_wire(extent, capture.crypto, key)
        .map(_ => ())
      }) {
      Ok(_) => ()
      Err(issue) => return Err(PublicationObservation(issue))
    }
  }
  // The expired Review marker authenticates the existing terminal shape.
  // Return from the terminal COMMIT before touching private custody.
  match
    (operations.insert)(
      @checkpoint.EXPIRED_CHECKPOINT_REVIEW_NAMESPACE,
      checkpoint.artifact.checkpoint_cid,
      @checkpoint.expired_checkpoint_review_marker(checkpoint.artifact),
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Physical(issue))
  }
  let limits = native_checkpoint_limits()
  let state = match
    @checkpoint.issue_waiting_exit_run_state(
      checkpoint.state.run_id,
      now,
      checkpoint.declared_results,
      checkpoint.unknown_effects,
      limits,
    ).bind(wire => @checkpoint.admit_run_state_wire(wire, limits)) {
    Ok(value) => value
    Err(issue) => return Err(Checkpoint(State(issue)))
  }
  self.journal.save_with_operations(
    { ..original, checkpoint: Some({ ..checkpoint, state, updated_at: now, }), },
    operations~,
  )
}
