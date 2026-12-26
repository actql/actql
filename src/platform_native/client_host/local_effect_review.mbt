///|
pub(all) enum NativeClientMockEffectReviewIssue {
  Binding(@publication.RunEvidenceChainIssue)
  Checkpoint(@host.ClientEffectCheckpointBindingIssue)
  Journal(NativeClientRunJournalIssue)
}

///|
// A child of the original command. Store owns encryption/persistence/retirement;
// Journal owns waiting. This record retains their partial outcomes before the
// next call/Read return. It issues no new Run, execution or approval authority.
struct NativeLocalEffectReview {
  _retained_store : @publication_store.Store
  holdings : NativeEffectCaptureHoldings
  preview_wire_cid : String
  mut checkpoint : @publication_store.EffectCheckpointCustody?
  mut checkpoint_confirmed : Bool
  mut waiting_attempted : Bool
  mut waiting : NativeClientRunRecord?
  mut _retained_display_constructor_bytes : Int64
}

///|
// Retain the same Store children from acquisition through their final return.
struct NativeEffectCaptureHoldings {
  mut capture : @publication_store.EffectCaptureCustody?
  mut preview : @publication_store.EffectPreviewCustody?
  mut capture_confirmed : Bool
  mut preview_confirmed : Bool
}

///|
fn NativeEffectCaptureHoldings::new() -> Self {
  {
    capture: None,
    preview: None,
    capture_confirmed: false,
    preview_confirmed: false,
  }
}

///|
fn NativeEffectCaptureHoldings::save_in_original_write(
  self : Self,
  store : @publication_store.Store,
  write : @sqlite.NativeStoreWrite,
  binding : @publication.EffectCaptureHoldingBinding,
  preview : @publication.EffectPreviewIdentity,
  preview_wire : String,
  authoring_cid : String,
  authority : String,
  crypto : @crypto.Library,
  key : Bytes,
  limits : @checkpoint.WireLimits,
  results : Array[
    (
      @publication.CapturedResultSnapshot,
      @publication.PublicationContract,
      String,
    ),
  ],
  current : () -> Result[Unit, NativeClientRunJournalIssue],
  checkpoint_owner~ : (String, String)? = None,
  direct_owner~ : @host.ClientDirectEffectLedgerPlan? = None,
) -> Result[Unit, NativeClientMockModelIssue] {
  store
  .require_borrowed_journal_write(write)
  .map_err(issue => NativeClientMockModelIssue::Store(issue))
  .bind(_ => {
    store
    .save_effect_capture_in_journal_write(
      write,
      binding,
      crypto,
      key,
      capture => self.capture = Some(capture),
      results~,
      journal_owner=checkpoint_owner,
      direct_owner~,
    )
    .map_err(issue => NativeClientMockModelIssue::Store(issue))
  })
  .bind(_ => {
    self.capture_confirmed = true
    // The Store has committed its reservation and payload; Account authority
    // can change before the subsequent independent Preview write.
    current().map_err(issue => {
      NativeClientMockModelIssue::Review(
        NativeClientMockEffectReviewIssue::Journal(issue),
      )
    })
  })
  .bind(_ => {
    store
    .save_effect_preview_in_journal_write(
      write,
      preview,
      preview_wire,
      authoring_cid,
      authority,
      crypto,
      key,
      limits.max_wire_bytes,
      limits.max_nodes,
      limits.max_depth,
      custody => self.preview = Some(custody),
    )
    .map_err(issue => NativeClientMockModelIssue::Store(issue))
  })
  .map(_ => self.preview_confirmed = true)
}

///|
fn NativeEffectCaptureHoldings::retire_uncommitted(
  self : Self,
) -> Result[Unit, NativeClientMockModelIssue] {
  if self.preview is Some(child) {
    match child.retry_cleanup() {
      Err(issue) => return Err(Store(issue))
      Ok(_) => self.preview = None
    }
  }
  if self.capture is Some(child) {
    match child.retry_cleanup() {
      Err(issue) => return Err(Store(issue))
      Ok(_) => self.capture = None
    }
  }
  Ok(())
}

///|
/// Save the original complete computation/Preview/Checkpoint, then commit
/// waiting to this SAME accepted/started Request. No ResidentSourceCompute is
/// manufactured for the Native multi-Source/Model path. A failed/unknown
/// persistence or Journal return retains the original child and prohibits retry.
/// The caller can use the waiting projection after this Journal loan returns.
fn NativeLocalJournalCapture::save_effect_review_original_in_scope(
  self : Self,
  first : NativeClientWorkFirstStart,
  definition : @publication.PublicationContract,
  namespace_id : String,
  principal : String,
  current_time : () -> String,
  owner_current : () -> Bool,
  retain : (NativeLocalEffectReview) -> Unit,
  store : @publication_store.Store,
  allowed : @host.ClientEffectAllowedRun,
  binding : @publication.EffectCaptureHoldingBinding,
  preview_identity : @publication.EffectPreviewIdentity,
  review_wire : String,
  preview_wire_cid : String,
  review : @publication.RunEvidenceValue,
  authoring_cid : String,
  checkpoint : @checkpoint.SealedCheckpoint,
  continuation_wire : String,
  resume_binding : @checkpoint.ResumeBinding,
  connection : String,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  retained_metadata : Int64,
  results : Array[
    (
      @publication.CapturedResultSnapshot,
      @publication.PublicationContract,
      String,
    ),
  ],
  https_write~ : NativeLocalConfiguredHttpsWrite? = None,
) -> Result[@host.ClientCheckpointWaitingProjection, NativeClientMockModelIssue] {
  try {
    let saved : NativeLocalEffectReview = {
      _retained_store: store,
      holdings: NativeEffectCaptureHoldings::new(),
      preview_wire_cid,
      checkpoint: None,
      checkpoint_confirmed: false,
      waiting_attempted: false,
      waiting: None,
      _retained_display_constructor_bytes: 0L,
    }
    retain(saved)
    let capture_wire = @publication.publication_contract_json(
      @publication.effect_capture_holding_contract(binding),
    )
    let (bytes, nodes, depth) = native_private_evidence_read_codec_limits
    mock_model_require(
      self
      .prepare_model_entry_construction(
        Some(bytes),
        nodes~,
        depth~,
        additional=Some((32, 1, 1)),
      )
      .map_err(issue => Original(issue)),
    )
    guard self.original_resources is Some(resources) else {
      return Err(Original(OriginalResourceScopePending))
    }
    let existing_metadata = resources.metadata_retained()
    let retained_construction = mock_model_require(
      self.prepare_private_store_layouts_construction(
        4 + results.length(),
        index => {
          if index >= 4 {
            return store.effect_result_payload_construction(
              results[index - 4].0,
            )
          }
          store.private_evidence_custody_construction(
            match index {
              0 => capture_wire
              1 => review_wire
              2 => continuation_wire
              _ => checkpoint.wire
            },
          )
        },
        additional_retained=retained_metadata + existing_metadata,
      ),
    )
    saved._retained_display_constructor_bytes = retained_construction
    guard @publication.effect_computation_record_holding_cid(
        definition,
        @publication.effect_capture_holding_authority(binding),
      ) ==
      Some(@publication.effect_capture_holding_identity(binding)) &&
      @publication.effect_preview_run_identity(preview_identity) ==
      @publication.publication_contract_identity(definition) &&
      checkpoint.checkpoint.required_artifact_cid ==
      @publication.effect_preview_semantic_identity(preview_identity) &&
      checkpoint.checkpoint.review_projection_cid ==
      @publication.run_evidence_value_identity(review) else {
      return Err(ForeignOriginal)
    }
    mock_model_require(
      @host.admit_client_effect_review_checkpoint_binding(
        allowed,
        definition,
        checkpoint.wire,
        native_checkpoint_limits(),
      ).map_err(issue => Review(Checkpoint(issue))),
    )
    |> ignore
    let result = self.with_borrowed_journal_in_original_read(
      () => Err(OriginalResourceScopePending),
      (host, material, operations, borrowed) => {
        let write = borrowed.rows
        let record = match
          host.journal.retained(first.request, reads=Some(operations.reads)) {
          Ok(Some(value)) => value
          Ok(None) => return Err(Journal(CustodyLost))
          Err(issue) => return Err(Journal(issue))
        }
        let (authority, device, inode) = match store.custody_location() {
          Ok(value) => value
          Err(issue) => return Err(Journal(PublicationObservation(issue)))
        }
        let store_binding = match
          installed_publication_binding(namespace_id, authority, device, inode) {
          Ok(value) => value
          Err(issue) => return Err(Journal(issue))
        }
        if !physical_equal(first.journal, host.journal) ||
          first.definition_cid !=
          @publication.publication_contract_identity(definition) ||
          record.revision < first.observed_revision ||
          !record.dispatch_reserved ||
          !record.physical_start_claimed ||
          record.cancellation_requested() ||
          record.checkpoint is Some(_) ||
          record.effect_material_originals is None ||
          record.publication_binding != Some(store_binding) ||
          authority != @publication.effect_capture_holding_authority(binding) ||
          @publication.publication_contract_identity(record.definition) !=
          @publication.publication_contract_identity(definition) {
          return Err(Journal(ForeignRun))
        }
        let scope = @host.client_request_authority_scope_cid(first.request)
        let current = () => {
          if !owner_current() {
            return false
          }
          match https_write {
            Some(write) =>
              // The first-start proof already selected this Run. Reobserve its
              // live authority after Store admission, which can replace the
              // cached Read decision without changing the original owner.
              write.authority.capture is Some(capture) &&
              physical_equal(capture, self) &&
              write.authority.current_for(host.journal, first.request)
            None =>
              self.original_submit_allowed(
                host, material, principal, connection, scope,
              )
              is Ok(true)
          }
        }
        if !current() {
          return Err(Journal(AuthorizationDenied))
        }
        let key = match native_content_evidence_key(host, operations.reads) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        let persist = fn() -> Result[
          NativeClientCheckpointRecord,
          NativeClientMockModelIssue,
        ] raise NativeMockModelStop {
          mock_model_require(
            saved.holdings.save_in_original_write(
              store,
              write,
              binding,
              preview_identity,
              review_wire,
              authoring_cid,
              authority,
              self.crypto,
              key,
              { max_wire_bytes: max_bytes, max_nodes, max_depth, },
              results,
              () => if current() { Ok(()) } else { Err(AuthorizationDenied) },
              checkpoint_owner=Some(
                (
                  @host.client_request_scope_cid(first.request),
                  checkpoint.checkpoint_cid,
                ),
              ),
            ),
          )
          if !current() {
            return Err(Review(Journal(AuthorizationDenied)))
          }
          let persisted = mock_model_require(
            store
            .save_effect_checkpoint_in_journal_write(
              write,
              checkpoint,
              continuation_wire,
              authority,
              self.crypto,
              key,
              checkpoint => saved.checkpoint = Some(checkpoint),
            )
            .map_err(issue => Store(issue)),
          )
          saved.checkpoint_confirmed = true
          // Store confirmations precede this independent Journal transition.
          // Keep known COMMIT inside the callback BEFORE Read return can fail.
          saved.waiting_attempted = true
          let waiting = match
            host.journal.wait_effect_checkpoint_with_operations(
              first.request,
              allowed,
              persisted,
              record.revision,
              resume_binding,
              [],
              current_time(),
              current,
              operations~,
              stage_review=Some(() => {
                if !current() {
                  return Err(AuthorizationDenied)
                }
                store
                .stage_effect_checkpoint_review_in_journal_write(
                  write,
                  checkpoint,
                  review,
                  self.crypto,
                  key,
                  bytes => {
                    let retained = retained_construction +
                      (resources.metadata_retained() - existing_metadata).max(
                        0L,
                      )
                    resources.host.prepare_domain_original_read_construction(
                      resources.read,
                      retained,
                      retained + bytes,
                      bytes,
                    )
                    is Ok(_)
                  },
                )
                .map_err(issue => PublicationObservation(issue))
              }),
            ) {
            Ok(value) => value
            Err(issue) => {
              // The original transaction Owner retains uncertainty for
              // lost COMMIT/rollback. All other failures precede COMMIT or have
              // its successful rollback. This clears no Read/Store duty and
              // never retries waiting; it only permits their actual cleanup.
              if !issue.requires_transaction_reconciliation() {
                saved.waiting_attempted = false
              }
              return Err(Review(Journal(issue)))
            }
          }
          saved.waiting = Some(waiting)
          guard waiting.checkpoint is Some(original) else {
            return Err(ForeignOriginal)
          }
          Ok(original)
        }
        Ok(persist() catch { NativeMockModelStop(issue) => Err(issue) })
      },
    )
    match result {
      Ok(value) => value.map(@host.client_checkpoint_waiting_projection)
      Err(issue) => Err(Original(issue))
    }
  } catch {
    NativeMockModelStop(issue) => Err(issue)
  }
}

///|
// Do not erase retained capture/Preview on an unknown waiting COMMIT. After
// known waiting, disk custody belongs to the original Run; dropping aliases
// neither deletes its evidence nor acknowledges a Store capacity release.
fn NativeClientMockModelWork::close_effect_review(
  self : NativeClientMockModelWork,
) -> Result[Bool, NativeClientMockModelIssue] {
  guard self.effect_review is Some(saved) else { return Ok(true) }
  match saved.close() {
    Err(issue) => Err(issue)
    Ok(false) => Ok(false)
    Ok(true) => {
      self.effect_review = None
      Ok(true)
    }
  }
}

///|
pub fn NativeLocalEffectReview::close(
  saved : Self,
) -> Result[Bool, NativeClientMockModelIssue] {
  if saved.waiting is Some(_) {
    if !saved.holdings.capture_confirmed ||
      !saved.holdings.preview_confirmed ||
      !saved.checkpoint_confirmed {
      return Err(ForeignOriginal)
    }
    return Ok(true)
  }
  if saved.waiting_attempted {
    return Err(CleanupPending)
  }
  // Each Store wrapper confirms terminal readback/retirement before returning
  // Ok(changed). False means no quota row changed (including never reserved
  // and already released), not a pending child. Every Err retains that child.
  if saved.checkpoint is Some(child) {
    match child.retry_cleanup() {
      Err(issue) => return Err(Store(issue))
      Ok(_) => saved.checkpoint = None
    }
  }
  saved.holdings.retire_uncommitted().map(_ => true)
}
