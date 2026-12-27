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
  computation : (NativeEffectCaptureHoldings, String, @checkpoint.WireLimits)?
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
priv struct NativeEffectPreviewMaterial {
  binding : @publication.EffectCaptureHoldingBinding
  preview_identity : @publication.EffectPreviewIdentity
  review_wire : String
  preview_wire_cid : String
  review : @publication.RunEvidenceValue
  authoring_cid : String
  limits : @checkpoint.WireLimits
  results : Array[
    (
      @publication.CapturedResultSnapshot,
      @publication.PublicationContract,
      String,
    ),
  ]
}

///|
priv enum NativeEffectWaitingMaterial {
  Computed(NativeEffectPreviewMaterial)
  BeforeRead(@host.ClientEffectReadWaiting)
}

///|
/// Persist a preflight read or a complete computation and Preview, then commit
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
  material : NativeEffectWaitingMaterial,
  checkpoint : @checkpoint.SealedCheckpoint,
  continuation_wire : String,
  resume_binding : @checkpoint.ResumeBinding,
  connection : String,
  retained_metadata : Int64,
  https_write~ : NativeLocalConfiguredHttpsWrite? = None,
) -> Result[@host.ClientCheckpointWaitingProjection, NativeClientMockModelIssue] {
  try {
    let saved : NativeLocalEffectReview = {
      _retained_store: store,
      computation: match material {
        Computed(value) =>
          Some(
            (
              NativeEffectCaptureHoldings::new(),
              value.preview_wire_cid,
              value.limits,
            ),
          )
        BeforeRead(_) => None
      },
      checkpoint: None,
      checkpoint_confirmed: false,
      waiting_attempted: false,
      waiting: None,
      _retained_display_constructor_bytes: 0L,
    }
    retain(saved)
    let (review, target, extra, results, expected_authority) : (
      @host.ClientEffectWaitingReview,
      @host.ClientEffectReadWaiting?,
      Array[String],
      Array[
        (
          @publication.CapturedResultSnapshot,
          @publication.PublicationContract,
          String,
        ),
      ],
      String?,
    ) = match material {
      Computed(value) => {
        let capture_wire = @publication.publication_contract_json(
          @publication.effect_capture_holding_contract(value.binding),
        )
        let authority = @publication.effect_capture_holding_authority(
          value.binding,
        )
        guard @publication.effect_computation_record_holding_cid(
            definition, authority,
          ) ==
          Some(@publication.effect_capture_holding_identity(value.binding)) &&
          @publication.effect_preview_run_identity(value.preview_identity) ==
          @publication.publication_contract_identity(definition) &&
          checkpoint.checkpoint.required_artifact_cid ==
          @publication.effect_preview_semantic_identity(value.preview_identity) &&
          checkpoint.checkpoint.review_projection_cid ==
          @publication.run_evidence_value_identity(value.review) else {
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
        (
          Preview(value.review),
          None,
          [capture_wire, value.review_wire],
          value.results,
          Some(authority),
        )
      }
      BeforeRead(waiting) => {
        guard waiting.matches_run(
            first.request,
            allowed,
            definition,
            checkpoint,
            resume_binding,
          ) &&
          waiting.review.continuation() == continuation_wire else {
          return Err(ForeignOriginal)
        }
        (Target(waiting), Some(waiting), [], [], None)
      }
    }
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
    extra.push(continuation_wire)
    extra.push(checkpoint.wire)
    let retained_construction = mock_model_require(
      self.prepare_private_store_layouts_construction(
        extra.length() + results.length(),
        index => {
          if index >= extra.length() {
            return store.effect_result_payload_construction(
              results[index - extra.length()].0,
            )
          }
          store.private_evidence_custody_construction(extra[index])
        },
        additional_retained=retained_metadata + existing_metadata,
      ),
    )
    saved._retained_display_constructor_bytes = retained_construction
    let selected = material
    let result = self.with_borrowed_journal_queries(
      () => Err(OriginalResourceScopePending),
      (host, material, queries, borrowed) => {
        let operations = queries.operation_access()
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
          !first.owns_execution(record) ||
          record.effect_material_originals is None ||
          record.publication_binding != Some(store_binding) ||
          (expected_authority is Some(original) && authority != original) ||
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
          if selected is Computed(value) {
            guard saved.computation is Some((holdings, _, _)) else {
              return Err(ForeignOriginal)
            }
            mock_model_require(
              holdings.save_in_original_write(
                store,
                write,
                value.binding,
                value.preview_identity,
                value.review_wire,
                value.authoring_cid,
                authority,
                self.crypto,
                key,
                value.limits,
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
          }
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
          let stage = fn() -> Result[Unit, NativeClientRunJournalIssue] {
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
                  (resources.metadata_retained() - existing_metadata).max(0L)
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
          }
          let waiting = match
            (if first.target_claim is Some(claim) {
              self.wait_after_target_read(
                host,
                queries,
                namespace_id,
                store_binding,
                first,
                claim,
                persisted,
                resume_binding,
                target,
                current_time(),
                current,
                stage,
              )
            } else {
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
                target~,
                stage_review=Some(stage),
              )
            }) {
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
    if !saved.checkpoint_confirmed ||
      (
        saved.computation is Some((holdings, _, _)) &&
        (!holdings.capture_confirmed || !holdings.preview_confirmed)
      ) {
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
  match saved.computation {
    Some((holdings, _, _)) => holdings.retire_uncommitted().map(_ => true)
    None => Ok(true)
  }
}
