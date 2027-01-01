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
  mut prior_waiting_revision : Int64?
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
  BeforeRead(@host.ClientEffectReadWaiting, NativeEffectSourceReviewBodies?)
}

///|
/// Persist a preflight read or a complete computation and Preview, then commit
/// waiting to this SAME accepted/started Request. No ResidentSourceCompute is
/// manufactured for the Native multi-Source/Model path. A failed/unknown
/// persistence or Journal return retains the original child and prohibits retry.
/// The caller can use the waiting projection after this Journal loan returns.
fn NativeLocalJournalCapture::save_effect_review_original_in_scope(
  self : Self,
  origin : NativeEffectReviewOrigin,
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
  let request = origin.request()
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
        BeforeRead(_, _) => None
      },
      checkpoint: None,
      checkpoint_confirmed: false,
      waiting_attempted: false,
      waiting: None,
      prior_waiting_revision: None,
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
      BeforeRead(waiting, _) => {
        guard origin is StartedEffectReview(_) &&
          waiting.matches_run(
            request, allowed, definition, checkpoint, resume_binding,
          ) &&
          waiting.review.continuation() == continuation_wire else {
          return Err(ForeignOriginal)
        }
        (ReadAccess(waiting), Some(waiting), [], [], None)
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
          if index == 0 && material is Computed(_) {
            effect_capture_store_layout(store, extra[index])
          } else {
            store.private_evidence_custody_construction(extra[index])
          }
        },
        additional_retained=retained_metadata + existing_metadata,
      ),
    )
    saved._retained_display_constructor_bytes = retained_construction
    let source_bodies = match material {
      BeforeRead(_, bodies) => bodies
      Computed(_) => None
    }
    let source_update = source_bodies.map(value => value.update)
    let selected = material
    let result = self.with_borrowed_journal_queries(
      () => Err(OriginalResourceScopePending),
      (host, material, queries, borrowed) => {
        let operations = queries.operation_access()
        let write = borrowed.rows
        let record = match
          host.journal.retained(request, reads=Some(operations.reads)) {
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
        let owns = match origin {
          StartedEffectReview(first) => {
            if first.target_claim() is Some(claim) &&
              physical_equal(first.journal, host.journal) &&
              claim.lease.request == record.request &&
              claim.replacement_expired((claim.clock)()) {
              return Err(Journal(Checkpoint(Expired)))
            }
            physical_equal(first.journal, host.journal) &&
            record.revision >= first.observed_revision &&
            first.owns_execution(record)
          }
          RecoveredModelEffectReview(CheckpointOwner(claim) as owner, _, _) => {
            let at = current_time()
            if claim.matches_run(record) &&
              @values.timestamp_epoch_milliseconds(at) is Some(now) &&
              claim.effect_replacement_expired(at, now) {
              return Err(Journal(Checkpoint(Expired)))
            }
            owner.permits_effect_progress(record, at)
          }
          RecoveredModelEffectReview(SettledOwner(_) as owner, _, _) =>
            store.owns_exclusive_advisory_writer() &&
            owner.permits_effect_progress(record, current_time())
        }
        if !owns ||
          origin.definition_cid() !=
          @publication.publication_contract_identity(definition) ||
          !record.dispatch_reserved ||
          !record.physical_start_claimed ||
          record.cancellation_requested() ||
          record.effect_material_originals is None ||
          record.publication_binding != Some(store_binding) ||
          (expected_authority is Some(original) && authority != original) ||
          @publication.publication_contract_identity(record.definition) !=
          @publication.publication_contract_identity(definition) {
          return Err(Journal(ForeignRun))
        }
        let scope = @host.client_request_authority_scope_cid(request)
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
              write.authority.current_for(host.journal, request)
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
                    @host.client_request_scope_cid(request),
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
            if origin is StartedEffectReview(first) &&
              first.target_claim() is Some(claim) &&
              claim.review.source_continuation() is Some(_) {
              guard record.checkpoint is Some(prior) &&
                prior.artifact.checkpoint_cid == claim.lease.checkpoint_cid &&
                (
                  claim.entered ||
                  (
                    source_update is Some(update) &&
                    update.retains_pending_answer(prior.artifact)
                  )
                ) else {
                return Err(CustodyLost)
              }
            }
            if review is ReadAccess(waiting) &&
              waiting.review.source_reference() is Some(_) {
              let original = @host.client_effect_compilation_owner(
                allowed.compilation,
              )
              let graph = @strategy.checked_effect_computation_graph(
                @host.prepared_client_effect_computation_graph(original),
              )
              let (fund, _) = self.model_review_funding()
              guard waiting.review.source_continuation() is Some(prefix) &&
                record.source_progress is Some(wire) else {
                return Err(CustodyLost)
              }
              if source_bodies is Some(bodies) {
                guard bodies.update.matches_before(wire) &&
                  prefix.matches_body_update(bodies.update) else {
                  return Err(CustodyLost)
                }
                for (ordinal, body) in bodies.bodies {
                  match
                    store.stage_captured_model_source_in_journal_write(
                      write,
                      record.definition,
                      ordinal,
                      body,
                      self.crypto,
                      key,
                      bytes => self.fund_model_captured_input_store(bytes),
                    ) {
                    Ok(_) => ()
                    Err(issue) => return Err(PublicationObservation(issue))
                  }
                }
              } else {
                match
                  @host.read_client_run_source_progress_from_graph(
                    wire,
                    graph,
                    @host.CLIENT_RUN_JOURNAL_BODY_BYTES,
                    @host.CLIENT_RUN_JOURNAL_BODY_BYTES,
                    (bytes, nodes, depth) => fund(bytes, nodes, depth) is Ok(_),
                  ) {
                  Ok(progress) if prefix.matches_source_progress(progress) => ()
                  Ok(_) => return Err(CustodyLost)
                  Err(issue) => return Err(native_source_progress_issue(issue))
                }
              }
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
            (match origin {
              StartedEffectReview(first) if first.target_claim() is Some(claim) =>
                self.wait_after_target_read(
                  host, queries, namespace_id, store_binding, first, claim, persisted,
                  resume_binding, target, current, stage, source_update,
                )
              StartedEffectReview(_)
              | RecoveredModelEffectReview(SettledOwner(_), _, _) =>
                host.journal.wait_effect_checkpoint_with_operations(
                  request,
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
                  source_update~,
                )
              RecoveredModelEffectReview(
                CheckpointOwner(claim),
                preparation,
                restored,
              ) =>
                self
                .wait_after_effect_model(
                  host,
                  queries,
                  namespace_id,
                  (authority, device, inode),
                  claim,
                  preparation,
                  restored,
                  persisted,
                  resume_binding,
                  current_time,
                  current,
                  stage,
                )
                .map(pair => {
                  let (waiting, prior) = pair
                  saved.prior_waiting_revision = Some(prior)
                  waiting
                })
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
fn NativeClaimedModelResume::effect_replacement_expired(
  self : Self,
  at : String,
  now : Int64,
) -> Bool {
  now >= self.acknowledged_expiry_ms ||
  at >= @checkpoint.model_invocation_grant_expires_at(self.original.grant)
}

///|
fn NativeLocalJournalCapture::read_model_effect_predecessor_in_write(
  self : Self,
  host : NativeLocalHostConnection,
  queries : NativeLocalJournalReadQueries,
  namespace_id : String,
  store_binding : String,
  claim : NativeClaimedModelResume,
) -> Result[
  (@host.ClientJournalPhysicalRow, @host.ClientClosedModelCheckpointOriginal),
  NativeClientRunJournalIssue,
] {
  guard host.journal.transaction_active && claim.permits_entry else {
    return Err(ForeignRun)
  }
  let scope = @host.client_request_authority_scope_cid(claim.original.request)
  client_journal_read(
    host.database,
    "client_checkpoint_id_index",
    @host.client_checkpoint_locator_key(scope, claim.selected.checkpoint_id()),
    reads=Some(queries.access()),
  ).bind(locator => {
    guard locator is Some(locator) else { return Err(CustodyLost) }
    match
      self.read_checkpoint_at_locator(
        host,
        queries,
        namespace_id,
        scope,
        store_binding,
        locator,
        retain_output=true,
      ) {
      Ok(Some(ClosedModelReview(original))) if original.checkpoint.artifact.checkpoint_cid ==
        claim.selected.checkpoint_cid() => Ok((locator, original))
      Ok(_) => Err(CustodyLost)
      Err(issue) => Err(issue)
    }
  })
}

///|
fn NativeClaimedModelResume::select_effect_capture_in_original_write(
  self : Self,
  host : NativeLocalHostConnection,
  original : @host.ClientClosedModelCheckpointOriginal,
  preparation : @host.ClientModelResumePreparationOriginal,
  restored : @host.ClientEffectRunMaterials,
  publication : @host.ClientLocalNodeValuesPublicationBinding,
  now : Int64,
) -> @host.ClientEffectCaptureOriginal? {
  match host.configured_https_policy {
    Some(policy) =>
      original.effect_capture_original(
        self.lease,
        now,
        preparation,
        restored,
        publication,
        policy,
      )
    None =>
      original.effect_capture_from_local_original(
        self.lease,
        now,
        preparation,
        restored,
        publication,
        @host.client_request_authority_scope_cid(self.original.request),
      )
  }
}

///|
/// Archive the original Model checkpoint and install the separate Effect
/// review in the same write. The current Model lease never grants Effect I/O.
fn NativeLocalJournalCapture::wait_after_effect_model(
  self : Self,
  host : NativeLocalHostConnection,
  queries : NativeLocalJournalReadQueries,
  namespace_id : String,
  store_identity : (String, UInt64, UInt64),
  claim : NativeClaimedModelResume,
  preparation : @host.ClientModelResumePreparationOriginal,
  restored : @host.ClientEffectRunMaterials,
  persisted : @checkpoint.PersistedCheckpoint,
  next_binding : @checkpoint.ResumeBinding,
  clock : () -> String,
  current : () -> Bool,
  stage : () -> Result[Unit, NativeClientRunJournalIssue],
) -> Result[(NativeClientRunRecord, Int64), NativeClientRunJournalIssue] {
  let (authority, device, inode) = store_identity
  let request = claim.original.request
  let definition = preparation.definition
  let definition_cid = @publication.publication_contract_identity(definition)
  guard claim.permits_entry &&
    claim.selected.run_definition_cid() == definition_cid &&
    @host.select_client_local_node_values_publication_binding(
      definition, namespace_id, authority, device, inode,
    )
    is Some(publication) &&
    @host.client_local_node_values_publication_binding_originals(
      publication, definition,
    )
    is Some((_, store_binding)) else {
    return Err(CustodyLost)
  }
  let reads = Some(queries.access())
  host.journal.transaction_with_reads(
    () => {
      guard current() else { return Err(AuthorizationDenied) }
      let (locator, original) = match
        self.read_model_effect_predecessor_in_write(
          host, queries, namespace_id, store_binding, claim,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let before = match
        client_journal_read(
          host.database,
          "client_runs",
          @host.client_request_scope_cid(request),
          reads~,
        ) {
        Ok(Some(before)) => before
        Ok(None) => return Err(CustodyLost)
        Err(issue) => return Err(issue)
      }
      let at = clock()
      guard @values.timestamp_epoch_milliseconds(at) is Some(now) else {
        return Err(CustodyLost)
      }
      if claim.effect_replacement_expired(at, now) {
        return Err(Checkpoint(Expired))
      }
      guard claim.select_effect_capture_in_original_write(
          host, original, preparation, restored, publication, now,
        )
        is Some(capture) else {
        return Err(CustodyLost)
      }
      let construction_unavailable = Ref(false)
      let replacement = match
        @host.prepare_client_checkpoint_replacement(
          before,
          locator,
          claim.lease.claim,
          claim.lease.binding,
          store_binding,
          now,
          persisted.artifact,
          at,
          (bytes, nodes, depth) => {
            self.fund_checkpoint_replacement(
              bytes, nodes, depth, construction_unavailable,
            )
          },
          value => queries.prepare_run_decode(value),
          model_lease=Some(claim.lease),
          next_binding=Some(next_binding),
          target_capture=Some((capture, [])),
          source_update=None,
        ) {
        Ok(replacement) => replacement
        Err(ReplacementCapacityExceeded) if construction_unavailable.val =>
          return Err(CustodyLost)
        Err(ReplacementCapacityExceeded) => return Err(CapacityExceeded)
        Err(ReplacementLeaseEnded) => return Err(Checkpoint(Expired))
        Err(_) => return Err(Checkpoint(NeedsOriginalContinuation))
      }
      host.journal.stage_original_waiting_replacement(
        queries,
        request,
        before.revision,
        replacement,
        () => @values.timestamp_epoch_milliseconds(clock()),
        _ => if current() { Ok(()) } else { Err(AuthorizationDenied) },
        stage,
      )
    },
    reads~,
  )
}

///|
/// A finite construction refusal may be settled after rollback. Losing the
/// original Read or its backing does not establish that refusal.
fn NativeLocalJournalCapture::fund_checkpoint_replacement(
  self : Self,
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
  construction_unavailable : Ref[Bool],
) -> Bool {
  match
    self.prepare_model_entry_construction(
      Some(bytes),
      nodes~,
      depth~,
      retain_output=true,
      optional_limit=true,
    ) {
    Ok(_) => true
    Err(
      ConfigurationLimit
      | OriginalResources(Read(Domain(Accounting(Resource(InvalidLimits))))),
    ) => false
    Err(OriginalResources(Read(issue))) if original_effect_capacity_limit(
        Read(issue),
      )
      is Some(_) => false
    Err(_) => {
      construction_unavailable.val = true
      false
    }
  }
}

///|
/// The evidence and both journal rows are staged inside the caller's single
/// Write. Refusing any check rolls that Write back before custody can move.
fn NativeClientRunJournal::stage_original_waiting_replacement(
  self : Self,
  queries : NativeLocalJournalReadQueries,
  request : @host.ClientRequestIdentity,
  prior_revision : Int64,
  replacement : @host.ClientCheckpointReplacement,
  clock : () -> Int64?,
  require_current : (Int64) -> Result[Unit, NativeClientRunJournalIssue],
  stage : () -> Result[Unit, NativeClientRunJournalIssue],
) -> Result[(NativeClientRunRecord, Int64), NativeClientRunJournalIssue] {
  fn current_plan() -> Result[
    @host.ClientJournalPhysicalWritePlan,
    NativeClientRunJournalIssue,
  ] {
    guard clock() is Some(now) && now >= 0L else {
      return Err(AuthorizationDenied)
    }
    guard replacement.write_plan(now) is Ok(plan) else {
      return Err(Checkpoint(Expired))
    }
    require_current(now).map(_ => plan)
  }
  if current_plan() is Err(issue) {
    return Err(issue)
  }
  if stage() is Err(issue) {
    return Err(issue)
  }
  let plan = match current_plan() {
    Ok(plan) => plan
    Err(issue) => return Err(issue)
  }
  if queries.stage_journal_write_plan(plan)
    is Err(JournalStageConflict(issue) | JournalStageFailed(issue)) {
    return Err(issue)
  }
  if current_plan() is Err(issue) {
    return Err(issue)
  }
  match self.retained(request, reads=Some(queries.access())) {
    Ok(Some(record)) if record.revision == prior_revision + 1L &&
      record.checkpoint is Some(saved) &&
      saved.artifact == replacement.next.artifact &&
      saved.binding == replacement.next.binding &&
      saved.state == replacement.next.state &&
      saved.effect_authorization == replacement.next.effect_authorization =>
      Ok((record, replacement.prior_waiting_revision))
    Ok(_) => Err(CustodyLost)
    Err(issue) => Err(issue)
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
