///|
// A read-only alias child of the original command Read. Store remains the
// physical custody/cleanup owner. Reading a saved review must never run its
// cleanup operation, repeat its Model, or manufacture a Resident compute owner.
struct NativeLocalSavedEffectReview {
  capture : NativeLocalJournalCapture
  store : @publication_store.Store
  selected : NativeLocalCheckpointSelection
  principal : String
  connection : String
  namespace_id : String
  mut attempted : Bool
  mut retired : Bool
  mut approval_attempted : Bool
  mut approval_original : NativeLocalSavedEffectApprovalOriginal?
  mut target_inputs : (NativeLocalSavedEffectOriginal, NativeLocalFileRun)?
  mut operator_signer : String?
  answer_origin : NativeLocalCheckpointAnswerOrigin
  mut target_reads : NativeLocalEffectReadPermits?
  mut target_original : NativeLocalSavedTargetRead?
  mut retained_persisted : @checkpoint.PersistedCheckpoint?
  mut _retained_checkpoint : (
    @publication_store.EffectCheckpointCustody,
    Int64,
    Int64,
  )?
  mut _retained_continuation : String?
  mut _checkpoint_approval_read : NativeSavedEffectCheckpointApprovalRead?
  mut _retained_original : NativeClientOriginalCheckpointMetadata?
  mut _retained_store_location : (String, UInt64, UInt64)?
  mut _retained_restoration : NativeLocalSavedEffectRestoration?
  mut _retained_file_entry_control : Result[
    Unit,
    NativeLocalInitialHostAttestationIssue,
  ]?
  mut _retained_publication_construction : Result[
    Unit,
    NativeLocalSavedEffectPublicationIssue,
  ]?
  mut _retained_constructor_bytes : Int64
}

///|
priv enum NativeSavedEffectCheckpointApprovalRead {
  PrepareCheckpointApproval(NativeLocalStoreOperationReceiver)
  CompleteCheckpointApproval(NativeLocalStoreOperationReceiver)
}

///|
/// Retain this receiver before restore or a fallible Read return. It initially
/// owns no physical Store child, permission, signing operation or resume claim.
pub fn NativeLocalJournalCapture::prepare_saved_effect_review(
  self : NativeLocalJournalCapture,
  store : @publication_store.Store,
  selected : NativeLocalCheckpointSelection,
  principal : String,
  connection : String,
  namespace_id : String,
  answer_origin : NativeLocalCheckpointAnswerOrigin,
) -> Result[NativeLocalSavedEffectReview, NativeLocalAdoptionIssue] {
  match
    self.prepare_model_entry_construction(
      None,
      additional_controls=Some({
        // Receiver, returned Some/Result and the restoration callback. All
        // input identity/Store/String fields remain original borrowed values.
        // The restoration child retains one original material reference.
        // Approval alone adds the retained input proof and Some (2H/3R/1W)
        // plus the restoration slot (1R). The current reread coholds its
        // own proof and Some (2H/3R/1W) and returned pair (1H/2R).
        record_headers: 16L,
        reference_slots: 50L,
        scalar_words: 10L,
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      }),
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  Ok({
    capture: self,
    store,
    selected,
    principal,
    connection,
    namespace_id,
    attempted: false,
    retired: false,
    approval_attempted: false,
    approval_original: None,
    target_inputs: None,
    operator_signer: None,
    answer_origin,
    target_reads: None,
    target_original: None,
    retained_persisted: None,
    _retained_checkpoint: None,
    _retained_continuation: None,
    _checkpoint_approval_read: None,
    _retained_original: None,
    _retained_store_location: None,
    _retained_restoration: None,
    _retained_file_entry_control: None,
    _retained_publication_construction: None,
    _retained_constructor_bytes: 0L,
  })
}

///|
/// Recover expiry and restore the original Effect review in the same Read.
/// The caller keeps the review before any fallible restoration or Read return.
pub fn NativeLocalJournalCapture::restore_saved_effect_review_in_original_read(
  self : Self,
  store : @publication_store.Store,
  selected : NativeLocalCheckpointSelection,
  principal : String,
  connection : String,
  namespace_id : String,
  now : () -> Double,
  answer_origin : NativeLocalCheckpointAnswerOrigin,
  retain : (NativeLocalSavedEffectReview) -> Unit,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  native_timing_begin(38)
  defer native_timing_end(38)
  self
  .recover_expired_effect_review_in_original_read(
    store,
    namespace_id,
    now().to_int64(),
    selected,
  )
  .bind(_ => {
    self.prepare_saved_effect_review(
      store, selected, principal, connection, namespace_id, answer_origin,
    )
  })
  .bind(review => {
    retain(review)
    review.restore_in_original_read(now())
  })
}

///|
// A retained observer never turns a declined/failed restoration into another
// constructor attempt. The caller keeps the receiver across that failure.
pub fn NativeLocalSavedEffectReview::restore_in_original_read(
  self : NativeLocalSavedEffectReview,
  now : Double,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  if self.attempted || self.retired {
    return Err(Journal(CustodyLost))
  }
  self.attempted = true
  let capture = self.capture
  let (key_bytes, key_nodes, key_depth) = native_private_evidence_read_codec_limits
  match
    capture.prepare_model_entry_construction(
      Some(key_bytes),
      nodes=key_nodes,
      depth=key_depth,
      additional=Some((65536, 4096, 64)),
      additional_controls=Some({
        record_headers: 9L,
        reference_slots: 25L,
        scalar_words: 8L,
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      }),
    ) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  capture.with_current_adoption_material_in_original_read((
    host,
    material,
    operations,
  ) => {
    let metadata = match
      host.lookup_submitted_checkpoint_metadata_with_operations(
        capture.crypto,
        self.principal,
        self.connection,
        self.selected.reference,
        self.selected.request,
        now,
        operations~,
        capture=Some(capture),
      ) {
      Ok(Some(value)) => value
      Err(Journal(issue)) => return Err(Journal(issue))
      _ => return Err(Journal(CustodyLost))
    }
    if metadata.checkpoint_cid != self.selected.checkpoint_cid ||
      metadata.cancellation_requested ||
      self.retired {
      return Err(Journal(CustodyLost))
    }
    let record = match
      host.journal.retained(self.selected.request, reads=Some(operations.reads)) {
      Ok(Some(value)) => value
      Ok(None) => return Err(Journal(CustodyLost))
      Err(issue) => return Err(Journal(issue))
    }
    guard record.checkpoint is Some(checkpoint) &&
      checkpoint.artifact.checkpoint_cid == metadata.checkpoint_cid &&
      checkpoint.artifact.checkpoint.checkpoint_id ==
      self.selected.checkpoint_id &&
      @publication.publication_contract_identity(record.definition) ==
      metadata.run_definition_cid else {
      return Err(Journal(CustodyLost))
    }
    let location = match self.store.custody_location() {
      Ok(value) => value
      Err(issue) => return Err(Journal(PublicationObservation(issue)))
    }
    let (authority, device, inode) = location
    let binding = match
      installed_publication_binding(self.namespace_id, authority, device, inode) {
      Ok(value) => value
      Err(issue) => return Err(Journal(issue))
    }
    if record.publication_binding != Some(binding) || self.retired {
      return Err(Journal(CustodyLost))
    }
    if checkpoint.state.status != @publication.WaitingCheckpoint &&
      checkpoint.resolution_cid is None &&
      @checkpoint.checkpoint_expired_at(
        checkpoint.artifact,
        checkpoint.updated_at,
      ) ==
      Ok(true) {
      match
        native_expired_effect_review_marker(
          host.database,
          Some(operations.reads),
          checkpoint.artifact,
        ) {
        Ok(true) => return Err(Journal(Checkpoint(Expired)))
        Ok(false) => ()
        Err(issue) => return Err(Journal(issue))
      }
    }
    let current = () => {
      !self.retired &&
      capture.operation_scope(host, material, self.principal, self.connection)
      is Ok(scope) &&
      scope == @host.client_request_authority_scope_cid(self.selected.request) &&
      capture.operation_account(host, material, {
        principal: self.principal,
        connection: self.connection,
        resource: "run",
        operation: "read",
      })
      is Ok(@authorization.Allow(_))
    }
    let fund = fn(layout) {
      // Observe first; then grow this SAME Read before ciphertext/decrypt/JSON.
      // The Store rechecks the exact revision/extent, not a caller byte guess.
      // The stamped case coholds the captured pair, Store transition and
      // Common stamp/currentness owner across rollback and scope return.
      let (records, references, scalars) = if self.store.uses_combined_publication() {
        (22L, 42L, 24L)
      } else {
        (6L, 11L, 6L)
      }
      let controls = @execution.preparation_representation_cost({
        record_headers: records,
        reference_slots: references,
        scalar_words: scalars,
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      }).unwrap()
      match
        capture.prepare_private_store_layouts_construction(
          1,
          _ => Some(layout),
          additional_retained=controls,
        ) {
        Ok(retained) => self._retained_constructor_bytes = retained
        Err(Original(issue)) => return Err(issue)
        Err(_) => return Err(Encoding)
      }
      guard @execution.preparation_representation_cost(layout.workspace)
        is Some(workspace) &&
        native_private_store_layout_block(layout.envelope_bytes)
        is Some(fallback_block) else {
        return Err(Encoding)
      }
      let key = match native_content_evidence_key(host, operations.reads) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      if !current() {
        return Err(Journal(AuthorizationDenied))
      }
      Ok((key, (workspace, fallback_block)))
    }
    let observed = self.store.observe_restored_effect_checkpoint(
      checkpoint.artifact,
      authority,
      capture.crypto,
      fund,
      operations.publication_read,
    )
    let ((restored, persisted, continuation), (workspace, fallback_block)) = match
      observed {
      Ok(Ok(value)) => value
      Ok(Err(issue)) => return Err(issue)
      Err(issue) => return Err(Journal(PublicationObservation(issue)))
    }
    self._retained_checkpoint = Some((restored, workspace, fallback_block))
    self._retained_continuation = Some(continuation)
    self.retained_persisted = Some(persisted)
    self._retained_original = Some(metadata)
    if !current() {
      return Err(Journal(AuthorizationDenied))
    }
    // Rejoin the original Journal after Store/crypto callbacks. A changed
    // checkpoint/revision cannot leave an apparently current saved scope.
    match
      host.lookup_submitted_checkpoint_metadata_with_operations(
        capture.crypto,
        self.principal,
        self.connection,
        self.selected.reference,
        self.selected.request,
        now,
        operations~,
        capture=Some(capture),
      ) {
      Ok(Some(actual)) if actual.checkpoint_cid == metadata.checkpoint_cid &&
        actual.run_definition_cid == metadata.run_definition_cid &&
        actual.revision == metadata.revision &&
        !actual.cancellation_requested &&
        current() => {
        self._retained_store_location = Some(location)
        Ok(())
      }
      Err(Journal(issue)) => Err(Journal(issue))
      _ => Err(Journal(CustodyLost))
    }
  })
}

///|
fn NativeLocalSavedEffectReview::reobserve_saved_effect_checkpoint(
  self : Self,
  entry : @publication_store.NativePublicationReadEntry,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  if !self.store.uses_combined_publication() {
    return Ok(())
  }
  guard !self.retired &&
    self._retained_checkpoint is Some((custody, workspace, block)) else {
    return Err(Journal(CustodyLost))
  }
  custody
  .reobserve_saved_pair(
    self._retained_constructor_bytes,
    workspace,
    block,
    entry,
  )
  .map_err(issue => Journal(PublicationObservation(issue)))
}

///|
/// Observe the Publication pair just before the original Journal flight.
/// The caller consumes this proof on that same Journal owner; opening the
/// sibling Store from inside its flight would violate the shared Read.
pub fn NativeLocalSavedEffectReview::observe_checkpoint_before_approval_read(
  self : Self,
  journal : NativeLocalStoreOperation,
) -> Result[Unit, NativeLocalAdoptionIssue] {
  if !self.store.uses_combined_publication() {
    return Ok(())
  }
  self._checkpoint_approval_read = None
  let receiver = journal.receiver
  guard self.capture.original_resources is Some(resources) &&
    resources.store_operation is None &&
    self.capture.opening is JournalAcquired(host) &&
    physical_equal(receiver.capture, self.capture) &&
    receiver.domain is StoreRunObservationDomain &&
    receiver.phase == StoreRouteIdle &&
    !receiver.closing &&
    !receiver.closed &&
    journal.bridge is Some(bridge) &&
    self.store.matches_original_operation(bridge) &&
    (host.database.matches_original_store_operation(bridge) || !receiver.ready) else {
    return Err(OriginalResourceScopePending)
  }
  let observed = if !self.approval_attempted {
    PrepareCheckpointApproval(receiver)
  } else {
    guard self._retained_restoration is Some(restoration) &&
      restoration.phase is ConstructorAttempted &&
      restoration.candidate is Some(candidate) else {
      return Err(OriginalResourceScopePending)
    }
    if candidate is Err(_) {
      // The original Journal observes this failed constructor before it
      // returns the original cause. No approved material will be consumed.
      return Ok(())
    }
    CompleteCheckpointApproval(receiver)
  }
  match
    self
    .saved_capture_store_current()
    .bind(_ => {
      self.reobserve_saved_effect_checkpoint(
        @publication_store.standalone_publication_read_entry(),
      )
    }) {
    Err(issue) => Err(issue)
    Ok(_) => {
      self._checkpoint_approval_read = Some(observed)
      Ok(())
    }
  }
}

///|
fn NativeLocalSavedEffectReview::take_checkpoint_approval_read(
  self : Self,
  completing : Bool,
) -> Bool {
  if !self.store.uses_combined_publication() {
    return true
  }
  let proof = self._checkpoint_approval_read
  self._checkpoint_approval_read = None
  let receiver = match (proof, completing) {
    (Some(PrepareCheckpointApproval(receiver)), false)
    | (Some(CompleteCheckpointApproval(receiver)), true) => receiver
    _ => return false
  }
  self.capture.original_resources is Some(resources) &&
  resources.store_operation is Some(active) &&
  physical_equal(active, receiver) &&
  receiver.phase == StoreRouteRead
}

///|
/// Retire only this command's aliases, including failed/partial restoration.
/// This is not historical evidence deletion or a physical Store cleanup ACK.
pub fn NativeLocalSavedEffectReview::retire_read_aliases(
  self : NativeLocalSavedEffectReview,
) -> Unit {
  self.retired = true
  self._retained_checkpoint = None
  self._retained_continuation = None
  self._checkpoint_approval_read = None
  self._retained_original = None
  self._retained_store_location = None
  self.retained_persisted = None
  self.approval_original = None
  self.target_inputs = None
  self.target_reads = None
  self.target_original = None
  if self._retained_restoration is Some(restoration) &&
    restoration.materials is Some(materials) {
    @host.clear_prepared_client_effect_custody_after_cleanup(materials.prepared)
    restoration.materials = None
    restoration.candidate = None
  }
  self._retained_restoration = None
  self._retained_file_entry_control = None
  self._retained_publication_construction = None
}
