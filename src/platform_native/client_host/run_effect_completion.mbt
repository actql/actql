///|
/// Retain the original attempt and its payloads until the Store acknowledges
/// publication or cleanup. Command cleanup uses this same owner after refusal.
pub(all) struct NativeFileEffectPublication {
  members : Array[@publication.PublicationContract]
  bindings : Array[@publication.PublicationContract]
  schemas : Array[String]
  generations : Array[String]
  mut failed_generation : String?
  mut output_failure : @native_publication.NativePublicationOutputIssue?
  mut pending : @native_publication.NativePreparedEffectfulRunPublication?
  mut retained_cleanup_failure : @native_publication.NativeEffectfulPublicationCancellationIssue?
  mut commit_attempted : Bool
  mut committed : @native_publication.NativeRunPublicationResult?
}

///|
fn NativeFileEffectPublication::new(
  members : Array[@publication.PublicationContract],
) -> NativeFileEffectPublication {
  {
    members,
    bindings: [],
    schemas: [],
    generations: [],
    failed_generation: None,
    output_failure: None,
    pending: None,
    retained_cleanup_failure: None,
    commit_attempted: false,
    committed: None,
  }
}

///|
pub(all) struct NativeFileEffectPreparedPublication {
  publisher : NativeLocalPublisherBinding
  pending : @native_publication.NativePreparedEffectfulRunPublication
  limits : @checkpoint.WireLimits
}

///|
pub(all) suberror NativeFileEffectCompletionIssue {
  FileEffectSaveCancelled(NativeLocalPublisherBinding)
  FileEffectCommitFailed(@native_publication.NativeRunPublicationIssue)
  FileEffectServiceFailed(NativeLocalSavedEffectPublicationIssue)
  FileEffectReceiptUnavailable(NativeFileEffectEvidenceIssue)
  FileEffectPublisherUnavailable(NativeLocalPublisherBindingIssue)
  FileEffectOutputFailed(@native_publication.NativePublicationOutputIssue)
  FileEffectGenerationUnavailable
  FileEffectResultUnavailable
  FileEffectCleanupPending
  FileEffectObservationFailed(NativeLocalObservedRunStateIssue)
  FileEffectSettlementFailed(NativeLocalSavedEffectPublicationIssue)
  FileEffectNeedsReconciliation
}

///|
/// Publish the restored computation in its original Store, keeping the
/// private attempt on the same Work until commit or cleanup is acknowledged.
pub fn NativeLocalEffectResumeOriginal::publish_completed_file_effect_in_original_read(
  self : Self,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  work : NativeLocalSavedEffectFileWork,
  run_installation : String,
  max_payload_bytes : Int64,
  now : () -> String,
  retain_publisher : (NativeLocalPublisherBinding) -> Unit,
  retain_service : (@native_publication.NativeRunPublicationService) -> Unit,
  remember_failure : (@native_publication.NativeRunPublicationIssue) -> Unit,
  remember_observation : (NativeLocalObservedRunState) -> Unit,
  sdk_policy? : NativeLocalRunPolicyBinding,
) -> NativeClientSavedRunState raise {
  native_timing_begin(37)
  defer native_timing_end(37)
  let saved = NativeFileEffectPublication::new([])
  let retained : Ref[NativeClientSavedRunState?] = Ref(None)
  @publication.client_publish_completed_effect({
    confirm_capture: next => next(self.saved_effect_application_subject()),
    confirm_record: (read, next) => {
      next(self.same_saved_effect_application_record(read))
    },
    open_private: read => {
      work.publication = Some(saved)
      next => {
        let prepared = Ok(
          self.prepare_file_effect_publication_in_original_read(
            operation,
            store,
            read.original,
            work,
            saved,
            run_installation,
            max_payload_bytes,
            now(),
            retain_publisher,
            retain_service,
            sdk_policy,
          ),
        ) catch {
          error => Err(error)
        }
        next(prepared)
      }
    },
    publish: (prepared, next) => {
      let outcome = Ok(saved.commit_publication(prepared)) catch {
        error => {
          let cause : Error = error
          Err(cause)
        }
      }
      next(outcome)
    },
    remember_failure: error => {
      if error is FileEffectCommitFailed(issue) {
        remember_failure(issue)
      }
    },
    succeeded: _ => true,
    mark_published: entry => {
      let (prepared, _) = entry
      let state = self.finish_committed_file_effect_publication(
        prepared,
        saved.members,
        now(),
        remember_observation,
      )
      retained.val = Some(state)
    },
    idempotent: entry => entry.1.idempotent,
    release_payloads: (_, finish) => {
      // An existing index was validated against these exact durable bindings.
      // Its material generations remain public. Return the private handles.
      saved.pending = None
      saved.generations.clear()
      finish()
    },
    finish: result => result,
  })
  |> ignore
  retained.val.unwrap_or_else(() => raise FileEffectNeedsReconciliation)
}

///|
fn NativeLocalEffectResumeOriginal::finish_committed_file_effect_publication(
  self : Self,
  prepared : NativeFileEffectPreparedPublication,
  members : Array[@publication.PublicationContract],
  now : String,
  remember_observation : (NativeLocalObservedRunState) -> Unit,
) -> NativeClientSavedRunState raise NativeFileEffectCompletionIssue {
  let observed = prepared.observe_committed_run(now)
  remember_observation(observed)
  match
    self.settle_saved_publication_in_original_read(
      observed,
      members,
      @env.now().to_double(),
    ) {
    Ok(value) => value
    Err(issue) => raise FileEffectSettlementFailed(issue)
  }
}

///|
fn NativeFileEffectPreparedPublication::observe_committed_run(
  prepared : Self,
  now : String,
) -> NativeLocalObservedRunState raise NativeFileEffectCompletionIssue {
  match
    prepared.publisher.authority.host.observe_effectful_publication_run_state(
      prepared.publisher,
      prepared.pending,
      now,
      prepared.limits.max_nodes,
      @publication.STORED_READ_VALIDATION_QUANTUM,
      @publication.STORED_READ_VALIDATION_ROUNDS,
    ) {
    Ok(value) => value
    Err(issue) => raise FileEffectObservationFailed(issue)
  }
}

///|
/// The caller retains this publication before handing its original snapshots
/// to the writer. The witness authorizes only the same completed ledger.
fn NativeFileEffectPublication::stage_completed_direct_effect_publication(
  saved : Self,
  publisher : NativeLocalPublisherBinding,
  first : NativeClientWorkFirstStart,
  ledger : @host.ClientDirectEffectLedgerPlan,
  receipts : @host.ClientDirectEffectReceipts,
  material : NativeFileEffectFinalMaterials,
  original : NativeLocalEffectReviewMaterials,
  max_payload_bytes : Int64,
  now : String,
  available : () -> Bool,
  current : () -> Bool,
) -> (NativeFileEffectPreparedPublication, NativeDirectEffectPublicationWitness) raise NativeFileEffectCompletionIssue {
  let evidence = match
    saved.prepare_direct_effect_evidence(material, receipts) {
    Ok(value) => value
    Err(issue) => raise FileEffectReceiptUnavailable(issue)
  }
  let witness = match
    NativeDirectEffectPublicationWitness::prepare(
      first,
      ledger,
      receipts,
      evidence.final_evidence,
    ) {
    Ok(value) => value
    Err(issue) => raise FileEffectServiceFailed(issue)
  }
  let prepared = saved.stage_effect_publication(
    publisher,
    fn() raise NativeFileEffectCompletionIssue {
      match
        publisher.direct_effect_publication_service(
          witness,
          material.limits,
          available,
          current,
        ) {
        Ok(service) => service
        Err(issue) => raise FileEffectServiceFailed(issue)
      }
    },
    evidence,
    material.limits,
    original.retentions,
    original.snapshots.length(),
    index => original.snapshots.get(index),
    fn(index) raise NativeFileEffectCompletionIssue {
      guard original.schema_wires.get(index) is Some(schema) &&
        original.codec_cids.get(index) is Some(codec) else {
        raise FileEffectResultUnavailable
      }
      (schema, codec, None)
    },
    max_payload_bytes,
    now,
  )
  (prepared, witness)
}

///|
/// Publish from the same live first-start Work, then retain its stop only
/// through the cleanup boundary shared with the existing approved path.
fn NativeLocalFileEffectWork::publish_direct_effect_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  operation : NativeLocalStoreOperation,
  reference : NativeClientSubmissionReference,
  publisher : NativeLocalPublisherBinding,
  completed : NativeDirectEffectPrepared,
  receipts : @host.ClientDirectEffectReceipts,
  max_payload_bytes : Int64,
  now : String,
  current : () -> Bool,
) -> NativeClientSavedRunState raise NativeFileEffectCompletionIssue {
  guard self.source_start is Some(first) &&
    self._retained_direct_publication is None else {
    raise FileEffectServiceFailed(Construction)
  }
  let saved = NativeFileEffectPublication::new(receipts.members)
  self._retained_direct_publication = Some((publisher.store, saved))
  let (prepared, witness) = saved.stage_completed_direct_effect_publication(
    publisher,
    first,
    completed.ledger,
    receipts,
    completed.material,
    completed.original,
    max_payload_bytes,
    now,
    () => self.read_lifetime.is_live(),
    current,
  )
  guard saved.commit_publication(prepared) is @publication.Published(_) else {
    raise FileEffectNeedsReconciliation
  }
  let observed = prepared.observe_committed_run(now)
  let saved = match
    witness.settle_publication_in_original_read(
      reference,
      observed,
      @env.now().to_double(),
    ) {
    Ok(value) => value
    Err(issue) => raise FileEffectSettlementFailed(issue)
  }
  operation.receiver.run_stop_after_return = Some(() => {
    journal
    .retain_published_run_stop_in_original_read(
      reference,
      observed,
      self.acquisition.returned_source_credentials,
    )
    .map(stopped => Some(stopped))
  })
  saved
}

///|
/// Bind the approved Run's Results and receipts to the caller's existing Store.
fn NativeLocalEffectResumeOriginal::prepare_file_effect_publication_in_original_read(
  self : Self,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  selection : NativeLocalSavedEffectApprovalOriginal,
  work : NativeLocalSavedEffectFileWork,
  saved : NativeFileEffectPublication,
  run_installation : String,
  max_payload_bytes : Int64,
  now : String,
  retain_publisher : (NativeLocalPublisherBinding) -> Unit,
  retain_service : (@native_publication.NativeRunPublicationService) -> Unit,
  sdk_policy : NativeLocalRunPolicyBinding?,
) -> NativeFileEffectPreparedPublication raise {
  let materials = selection.run_materials()
  guard materials.request is Some(request) else {
    raise @publication.ClientEffectCaptureRecordUnavailable
  }
  let evidence = match
    saved.prepare_file_effect_evidence(selection, work.receipts) {
    Ok(value) => value
    Err(issue) => raise FileEffectReceiptUnavailable(issue)
  }
  let publisher = match
    self.host.bind_original_run_publisher(
      operation,
      self.principal,
      self.connection,
      request,
      materials.run_definition,
      run_installation,
      store,
      journal_operation=Some(operation),
      sdk_policy~,
    ) {
    Ok(value) => value
    Err(issue) => raise FileEffectPublisherUnavailable(issue)
  }
  retain_publisher(publisher)
  self.stage_file_effect_publication_in_original_read(
    publisher, selection, saved, evidence, max_payload_bytes, now, retain_service,
  )
}

///|
/// Stage the original approved File Effect's Results in its checked Store.
/// Keep the service and each generation on the caller's existing owner.
fn NativeLocalEffectResumeOriginal::stage_file_effect_publication_in_original_read(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  original : NativeLocalSavedEffectApprovalOriginal,
  saved : NativeFileEffectPublication,
  evidence : @native_publication.NativeEffectfulPublicationEvidence,
  max_payload_bytes : Int64,
  now : String,
  retain_service : (@native_publication.NativeRunPublicationService) -> Unit,
  restore_unstaged~ : Bool = false,
) -> NativeFileEffectPreparedPublication raise NativeFileEffectCompletionIssue {
  let computation = original.computation
  saved.stage_effect_publication(
    publisher,
    fn() raise NativeFileEffectCompletionIssue {
      guard self.action is Some(Claimed(_)) else {
        raise FileEffectServiceFailed(Construction)
      }
      let service = match
        self.saved_publication_service(
          publisher,
          recover_prepared=restore_unstaged,
          restore_unstaged~,
        ) {
        Ok(value) => value
        Err(issue) => raise FileEffectServiceFailed(issue)
      }
      retain_service(service)
      service
    },
    evidence,
    original.wire_limits,
    original.retentions,
    @publication.retained_effectful_computation_result_count(computation),
    index => {
      @publication.retained_effectful_computation_result_at(computation, index)
    },
    fn(index) raise NativeFileEffectCompletionIssue {
      let schema = original
        .result_schema_original(index)
        .unwrap_or_else(() => raise FileEffectResultUnavailable)
      (original.schema_wires[index], original.codec_cids[index], Some(schema))
    },
    max_payload_bytes,
    now,
  )
}

///|
/// The writer borrows admitted material and the caller's original service.
/// The service owns authorization and the transaction fence for the Run.
fn NativeFileEffectPublication::stage_effect_publication(
  saved : Self,
  publisher : NativeLocalPublisherBinding,
  acquire_service : () -> @native_publication.NativeRunPublicationService raise NativeFileEffectCompletionIssue,
  evidence : @native_publication.NativeEffectfulPublicationEvidence,
  limits : @checkpoint.WireLimits,
  retentions_by_result : Array[@publication.PublicationContract],
  count : Int32,
  snapshot_at : (Int32) -> @publication.CapturedResultSnapshot?,
  schema_at : (Int32) -> (
    String,
    String,
    @publication.CapturedEffectDependencyBody?,
  ) raise NativeFileEffectCompletionIssue,
  max_payload_bytes : Int64,
  now : String,
) -> NativeFileEffectPreparedPublication raise NativeFileEffectCompletionIssue {
  guard retentions_by_result.length() == count else {
    raise FileEffectResultUnavailable
  }
  let store = publisher.store
  let intent : @native_publication.NativeRunPublicationIntent = {
    namespace_id: publisher.namespace_id,
    authority_scope_cid: @host.client_request_authority_scope_cid(
      publisher.request,
    ),
    publication_policy_cid: publisher.policy_cid,
    publication_target_cid: publisher.target_cid,
    requested_at: now,
  }
  let occurrence : @native_publication.NativeRunPublicationOccurrence = {
    attempt_id: publisher
    .sample_original_generation_cid()
    .unwrap_or_else(() => raise FileEffectGenerationUnavailable),
    fence_cid: publisher
    .sample_original_generation_cid()
    .unwrap_or_else(() => raise FileEffectGenerationUnavailable),
    external_idempotency_key: None,
    started_at: now,
    committed_at: now,
  }
  let service = acquire_service()
  let material_generations = []
  for _ in 0..<count {
    material_generations.push(
      publisher
      .sample_original_generation_cid()
      .unwrap_or_else(() => raise FileEffectGenerationUnavailable),
    )
  }
  let preparation = match
    @native_publication.prepare_effectful_run_publication_native(
      service, evidence, intent, occurrence, material_generations,
    ) {
    Ok(value) => value
    Err(issue) => raise FileEffectCommitFailed(issue)
  }
  for index in 0..<count {
    let snapshot = snapshot_at(index).unwrap_or_else(() => {
      raise FileEffectResultUnavailable
    })
    let generation = material_generations[index]
    // Retain the original occurrence BEFORE the helper can acquire a writer.
    // Only its successful payload or an explicit cleanup failure is reclaimed.
    saved.failed_generation = Some(generation)
    let (schema_wire, codec_cid, schema_original) = schema_at(index)
    let result = match
      @native_publication.persist_effectful_result_snapshot_native(
        store,
        snapshot,
        {
          run_definition: evidence.run_definition,
          invocation: evidence.invocation,
          retention: retentions_by_result[index],
          publication_attempt: preparation.publication_attempt(),
          store_authority_cid: publisher.target_cid,
          material_generation_cid: generation,
          max_payload_bytes,
        },
        evidence.orderings[index],
        schema_wire,
        codec_cid,
        limits.max_wire_bytes,
        limits.max_nodes,
        limits.max_depth,
        save_service=Some(service),
        schema_original~,
      ) {
      Ok(value) => value
      Err(SaveCancelled) => {
        saved.failed_generation = None
        raise FileEffectSaveCancelled(publisher)
      }
      Err(issue) => {
        saved.output_failure = Some(issue)
        raise FileEffectOutputFailed(issue)
      }
    }
    saved.generations.push(generation)
    saved.failed_generation = None
    saved.bindings.push(result.binding)
    saved.schemas.push(result.binding_schema_wire)
  }
  let pending = match
    @native_publication.prepare_retained_effectful_run_publication_native(
      service, evidence, intent, occurrence, preparation,
    ) {
    Ok(value) => value
    Err(issue) => raise FileEffectCommitFailed(issue)
  }
  { publisher, pending, limits, }
}

///|
fn NativeFileEffectPublication::commit_publication(
  self : Self,
  prepared : NativeFileEffectPreparedPublication,
) -> @publication.ClientEffectPublication[
  (
    NativeFileEffectPreparedPublication,
    @native_publication.NativeRunPublicationResult,
  ),
] raise NativeFileEffectCompletionIssue {
  let pending = prepared.pending
  self.pending = Some(pending)
  self.commit_attempted = true
  match pending.commit() {
    Ok(committed) => {
      self.committed = Some(committed)
      if committed.committed || committed.idempotent {
        @publication.Published((prepared, committed))
      } else {
        @publication.NeedsReconciliation
      }
    }
    Err(SaveCancelled) => {
      self.commit_attempted = false
      if !(pending.cancel() is Ok(true)) {
        raise FileEffectCleanupPending
      }
      self.pending = None
      raise FileEffectSaveCancelled(prepared.publisher)
    }
    Err(issue) => raise FileEffectCommitFailed(issue)
  }
}

///|
pub(all) enum NativeFileEffectPublicationCleanupIssue {
  Pending
  Store(@publication_store.NativePublicationStoreIssue)
}

///|
/// Return the private publication through the existing Store and generation
/// holders. Committed payloads remain on their original public index.
pub fn NativeFileEffectPublication::close(
  saved : Self,
  store : @publication_store.Store,
) -> Result[Unit, NativeFileEffectPublicationCleanupIssue] {
  // A lost pending original cannot be reconstructed from an error flag.
  // With the SAME pending original, its existing cancel first reconciles the
  // actual Store index/attempt, then reclaims ONLY proven uncommitted payloads.
  // Committed/Unknown outcomes remain held and never authorize a resend.
  if saved.commit_attempted && saved.committed is None && saved.pending is None {
    return Err(Pending)
  }
  if saved.committed is None {
    if saved.output_failure is Some(Store(_)) &&
      saved.failed_generation is Some(_) {
      // begin_payload did not supply a writer/cancellation acknowledgment.
      // The original Store's pending constructor/recovery remains required;
      // absence or a thrown reply cannot clear its generation/custody here.
      return Err(Pending)
    }
    if saved.pending is Some(pending) {
      match pending.cancel() {
        Ok(true) => ()
        Ok(false) => return Err(Pending)
        Err(issue) => {
          saved.retained_cleanup_failure = Some(issue)
          return Err(Pending)
        }
      }
    } else {
      if saved.output_failure
        is Some(
          SnapshotCleanup(_, _)
          | OutputCleanup(_, _)
          | StoreCleanup(_, _)
          | BindingCleanup(_, _)
          | SaveCancellationCleanup(_, _),
        ) &&
        saved.failed_generation is Some(generation) {
        match store.reclaim_payload(generation) {
          Ok(_) => saved.failed_generation = None
          Err(issue) => return Err(Store(issue))
        }
      }
      for generation in saved.generations {
        match store.reclaim_payload(generation) {
          Ok(_) => ()
          Err(issue) => return Err(Store(issue))
        }
      }
    }
  }
  saved.pending = None
  saved.generations.clear()
  saved.bindings.clear()
  saved.schemas.clear()
  saved.members.clear()
  saved.failed_generation = None
  saved.output_failure = None
  saved.retained_cleanup_failure = None
  Ok(())
}

///|
priv struct NativeLocalEffectPublicationSettlement {
  claim : NativeClientEffectResumeClaim
  preview : @publication.EffectPreviewIdentity
  outcomes : @publication.EffectSetApplyReceiptEvidence
  members : Array[@publication.PublicationContract]
  current : () -> Bool
}

///|
priv enum NativeLocalEffectObservationSettlement {
  ApprovedEffectObservation(NativeLocalEffectPublicationSettlement)
  DirectEffectObservation(NativeDirectEffectPublicationWitness)
}

///|
/// The first-start owner has the direct ledger's complete stored outcomes.
/// The observation writer can check the same successor without a resume claim.
priv struct NativeDirectEffectPublicationWitness {
  first : NativeClientWorkFirstStart
  ledger : @host.ClientDirectEffectLedgerPlan
  rows : FixedArray[@host.ClientJournalPhysicalExactRow]
  final_receipt_cid : String
}

///|
fn NativeDirectEffectPublicationWitness::prepare(
  first : NativeClientWorkFirstStart,
  ledger : @host.ClientDirectEffectLedgerPlan,
  receipts : @host.ClientDirectEffectReceipts,
  evidence : @publication.EffectfulFinalRunEvidence,
) -> Result[
  NativeDirectEffectPublicationWitness,
  NativeLocalSavedEffectPublicationIssue,
] {
  guard first.direct_dispatch_revision() is Some(revision) &&
    ledger.matches_first_start(first.request, first.definition_cid, revision) &&
    @publication.effectful_final_run_evidence_matches_definition(
      evidence,
      ledger.publication_definition(),
    ) &&
    ledger.publication_guards(receipts, evidence) is Ok(plan) else {
    return Err(Construction)
  }
  Ok({
    first,
    ledger,
    rows: plan.guards,
    final_receipt_cid: @publication.publication_contract_identity(
      @publication.effectful_final_run_evidence_receipt(evidence),
    ),
  })
}

///|
fn NativeDirectEffectPublicationWitness::matches_locked(
  self : Self,
  operations : NativeClientJournalOperationAccess,
) -> Bool {
  self.rows
  .iter()
  .all(row => (operations.matches_row)(row.namespace_name, row.row) is Ok(true))
}

///|
// Match every original head to the exact receipt referenced by the committed
// Set. The Run reader and CAS independently authenticate ledger, receipt and
// response bodies against the original physical witness in this transaction.
fn NativeClientRunJournal::require_file_effect_completion_locked(
  self : Self,
  record : NativeClientRunRecord,
  settlement : NativeLocalEffectPublicationSettlement,
  reads : NativeClientJournalReadAccess?,
) -> Result[Unit, NativeClientRunJournalIssue] {
  guard self.transaction_active &&
    record.checkpoint is Some(checkpoint) &&
    checkpoint.unknown_effects.is_empty() &&
    !checkpoint.settlement_only &&
    !record.cancellation_requested() &&
    @publication.effect_preview_run_identity(settlement.preview) ==
    @publication.publication_contract_identity(record.definition) &&
    @publication.effect_preview_semantic_identity(settlement.preview) ==
    checkpoint.artifact.checkpoint.required_artifact_cid &&
    @publication.effect_set_apply_receipt_publication_disposition(
      settlement.outcomes,
    )
    is @publication.Publishable &&
    @publication.effect_set_apply_receipt_matches_members(
      settlement.outcomes,
      settlement.preview,
      settlement.members,
    ) else {
    return Err(Checkpoint(InvalidMaterial))
  }
  let mut rows = 0
  for member_index, receipt in settlement.members {
    guard @publication.effect_preview_row_count(
        settlement.preview,
        member_index,
      )
      is Some(count) else {
      return Err(Checkpoint(InvalidMaterial))
    }
    for ordinal in 0..<count {
      guard @publication.effect_preview_ordered_row_identity(
          settlement.preview,
          member_index,
          ordinal,
        )
        is Some(row) &&
        @publication.effect_apply_receipt_ordered_row(receipt, ordinal, row)
        is Some(
          ("applied", Some(dispatch_cid), _, Some(outcome_cid), receipt_attempt),
        ) &&
        checkpoint.effect_ledger
        .iter()
        .find_first(entry => {
          entry.cid == dispatch_cid &&
          @effect.effect_ledger_entry_state_code(entry) == 1
        })
        is Some(dispatch) &&
        effect_ledger_head(
          checkpoint.effect_ledger,
          dispatch.logical_item_locator_cid,
        )
        is Some(head) &&
        @effect.effect_ledger_entry_state_code(head) == 2 &&
        head.outcome_receipt_cid == Some(outcome_cid) &&
        head.attempt_sequence == dispatch.attempt_sequence &&
        receipt_attempt == Some(dispatch.attempt_sequence) else {
        return Err(Checkpoint(InvalidMaterial))
      }
      let original = match
        read_client_effect_receipt(self.database, head, reads~) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      if @publication.effect_row_outcome_receipt_row_identity(original) !=
        Some(row) ||
        @publication.effect_row_outcome_receipt_dispatch_identity(original) !=
        Some(dispatch_cid) {
        return Err(CustodyLost)
      }
      rows += 1
    }
  }
  let mut heads = 0
  for entry in checkpoint.effect_ledger {
    if effect_ledger_head(
        checkpoint.effect_ledger,
        entry.logical_item_locator_cid,
      ).map(value => value.cid) ==
      Some(entry.cid) {
      if @effect.effect_ledger_entry_state_code(entry) != 2 {
        return Err(Checkpoint(InvalidMaterial))
      }
      heads += 1
    }
  }
  if rows != heads {
    return Err(Checkpoint(InvalidMaterial))
  }
  Ok(())
}

///|
fn NativeClientRunJournal::require_current_file_effect_settlement_locked(
  self : Self,
  claim : NativeClientEffectResumeClaim,
  now : Int64,
  reads~ : NativeClientJournalReadAccess? = None,
) -> Result[Unit, NativeClientRunJournalIssue] {
  guard self.transaction_active else { return Err(CustodyLost) }
  match self.effect_resume_fence_locked(claim, now, reads~) {
    Ok(Current) => Ok(())
    Ok(SettlementOnly | Stale) => Err(Checkpoint(StaleRevision))
    Err(issue) => Err(issue)
  }
}

///|
fn NativeClientRunJournal::finish_file_effect_resume_locked(
  self : Self,
  record : NativeClientRunRecord,
  observed : NativeLocalObservedRunState,
  state_wire : String,
  settlement : NativeLocalEffectPublicationSettlement,
  operations : NativeClientJournalOperationAccess,
) -> Result[NativeClientRunRecord, NativeClientRunJournalIssue] {
  guard self.transaction_active &&
    record.checkpoint is Some(checkpoint) &&
    checkpoint.resume_intent is Some(intent) &&
    @host.client_request_identity_relation(
      record.request,
      settlement.claim.request,
    )
    is @host.SameRequest else {
    return Err(Checkpoint(InvalidMaterial))
  }
  let reads = Some(operations.reads)
  guard @scalar.admit_utf8_length(state_wire, 65536) is Ok(bytes) && bytes > 0 else {
    return Err(Checkpoint(InvalidMaterial))
  }
  let nodes = Int32::min(bytes, 4096)
  if run_metadata_construction(self.database, reads) is Some(reserve) {
    guard @publication.run_state_observation_construction_inventory(
        bytes, nodes, 64,
      )
      is Some((retained, workspace)) &&
      observed_read_inventory_cost(retained) is Some(r) &&
      observed_read_inventory_cost(workspace) is Some(w) &&
      @execution.checked_preparation_add_product(r, w, 1L) is Some(e) else {
      return Err(CapacityExceeded)
    }
    let raw = @sqlite.publication_construction_block_bound(nodes, nodes, bytes)
    if !@resources.valid_working_placement(raw) {
      return Err(CapacityExceeded)
    }
    match reserve(r, e, raw) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  guard @checkpoint.admit_run_state_wire(state_wire, {
      max_wire_bytes: bytes,
      max_nodes: nodes,
      max_depth: 64,
    })
    is Ok(state) &&
    state.status == @publication.Succeeded &&
    state.wire == state_wire &&
    @checkpoint.resume_completion_allowed(state.status) else {
    return Err(Checkpoint(InvalidMaterial))
  }
  if !(settlement.current)() {
    return Err(AuthorizationDenied)
  }
  match
    self.require_current_file_effect_settlement_locked(
      settlement.claim,
      @env.now().reinterpret_as_int64(),
      reads~,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let completed = {
    ..record,
    checkpoint: Some({
      ..checkpoint,
      state,
      updated_at: observed.observed_at,
      resume_intent: Some({ ..intent, state: @checkpoint.ResumeCompleted, }),
    }),
  }
  let saved = match self.save_with_operations(completed, operations~) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  // Recheck the generation's actual deadline after encoding and CAS. A late
  // refusal rolls back both the Run and its adjacent Submission projection.
  if !(settlement.current)() ||
    @checkpoint.decide_resume_fence(
      intent,
      settlement.claim.claim,
      @env.now().reinterpret_as_int64(),
    ) !=
    @checkpoint.FenceCurrent {
    return Err(Checkpoint(StaleRevision))
  }
  Ok(saved)
}
