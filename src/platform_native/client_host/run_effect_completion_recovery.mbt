///|
// Confirm actual terminal rows on the original Journal before exposing even
// an observation. Neither a Dispatching row nor a missing receipt is unsent.
fn NativeClientRunJournal::recover_effect_members_locked(
  self : Self,
  record : NativeClientRunRecord,
  original : NativeLocalSavedEffectApprovalOriginal,
  reads : NativeClientJournalReadAccess,
  cancellation_expected~ : Bool = false,
) -> Result[
  Array[@publication.PublicationContract],
  NativeClientRunJournalIssue,
] {
  let preview = original.preview
  let limits = original.wire_limits
  guard self.transaction_active &&
    record.checkpoint is Some(checkpoint) &&
    checkpoint.state.status == @publication.Resuming &&
    !checkpoint.settlement_only &&
    record.cancellation_requested() == cancellation_expected &&
    checkpoint.unknown_effects.is_empty() &&
    @publication.effect_preview_run_identity(preview) ==
    @publication.publication_contract_identity(record.definition) &&
    @publication.effect_preview_semantic_identity(preview) ==
    checkpoint.artifact.checkpoint.required_artifact_cid else {
    return Err(Checkpoint(InvalidMaterial))
  }
  let rows : Array[
    (
      String,
      String,
      @effect.EffectLedgerEntry,
      @effect.EffectLedgerEntry,
      @publication.PublicationContract,
    ),
  ] = []
  for head in checkpoint.effect_ledger {
    if effect_ledger_head(
        checkpoint.effect_ledger,
        head.logical_item_locator_cid,
      ).map(entry => entry.cid) !=
      Some(head.cid) {
      continue
    }
    if @effect.effect_ledger_entry_state_code(head) != 2 {
      return Err(Checkpoint(NeedsOriginalContinuation))
    }
    let receipt = match
      read_client_effect_receipt(self.database, head, reads=Some(reads)) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    guard @publication.effect_row_outcome_receipt_member_identity(receipt)
      is Some(member_cid) &&
      @publication.effect_row_outcome_receipt_row_identity(receipt)
      is Some(row_cid) &&
      @publication.effect_row_outcome_receipt_dispatch_identity(receipt)
      is Some(dispatch_cid) &&
      checkpoint.effect_ledger
      .iter()
      .find_first(entry => entry.cid == dispatch_cid)
      is Some(dispatch) else {
      return Err(CustodyLost)
    }
    rows.push((member_cid, row_cid, head, dispatch, receipt))
  }
  let members : Array[@publication.PublicationContract] = []
  let mut matched = 0
  for member_index in 0..<@publication.effect_preview_member_count(preview) {
    guard @publication.effect_preview_member_identity(preview, member_index)
      is Some(member_cid) &&
      @publication.effect_preview_row_count(preview, member_index)
      is Some(count) else {
      return Err(CustodyLost)
    }
    let heads = []
    let receipts = []
    for ordinal in 0..<count {
      guard @publication.effect_preview_ordered_row_identity(
          preview, member_index, ordinal,
        )
        is Some(row_cid) &&
        rows
        .iter()
        .find_first(item => item.0 == member_cid && item.1 == row_cid)
        is Some((_, _, head, dispatch, receipt)) else {
        return Err(Checkpoint(NeedsOriginalContinuation))
      }
      guard retained_effect_ordered_row_key(
          preview,
          original.row_keys,
          member_index,
          ordinal,
        )
        is Some(key) else {
        return Err(CustodyLost)
      }
      let response = match
        read_client_effect_response_record(
          self.database,
          record.request,
          dispatch.cid,
          reads=Some(reads),
        ) {
        Ok(Some(value)) => value
        Err(issue) => return Err(issue)
        _ => return Err(CustodyLost)
      }
      match
        require_saved_effect_terminal_response(
          record,
          head,
          dispatch,
          key,
          response,
          preview,
          member_index,
          ordinal,
          receipt,
          native_client_effect_storage_profile.response_bytes,
          native_client_effect_ledger_limits(),
        ) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
      heads.push(Some(head))
      receipts.push(Some(receipt))
      matched += 1
    }
    match
      @effect.issue_effect_member_receipt_from_recovered_rows(
        preview,
        member_index,
        heads,
        receipts,
        limits.max_wire_bytes,
        limits.max_nodes,
        limits.max_depth,
      ) {
      Ok(value) => members.push(value)
      Err(_) => return Err(Checkpoint(InvalidMaterial))
    }
  }
  if matched != rows.length() {
    return Err(CustodyLost)
  }
  Ok(members)
}

///|
/// Reopen the original publication authority for the same recovered File Run.
fn NativeLocalEffectResumeOriginal::settle_original_file_effect_in_original_read(
  self : Self,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  answer : NativeLocalSavedEffectAnswer,
  installed : NativeLocalSavedEffectOriginal,
  now : String,
) -> Result[NativeClientSavedRunState, NativeLocalSavedEffectPublicationIssue] {
  let original = match self.application_original_in_original_read() {
    Ok(value) => value
    Err(issue) => return Err(Original(issue))
  }
  let materials = original.run_materials()
  guard materials.request is Some(request) && request == self.request else {
    return Err(Construction)
  }
  let publisher = match
    self.host.bind_original_run_publisher(
      operation,
      self.principal,
      self.connection,
      request,
      materials.run_definition,
      installed.run_file,
      store,
      journal_operation=Some(operation),
      sdk_policy=installed.policy,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Publisher(issue))
  }
  answer._retained_publisher = Some(publisher)
  self.settle_recovered_file_effect_in_original_read(publisher, original, now, members => {
    self.restore_unstaged_file_effect_publication(
      publisher, original, members, installed, answer, now,
    )
  })
}

///|
/// Settle the original File publication without another compute or dispatch.
/// The cold continuation checks the durable responses and Result custody. A
/// prepared index requires a live original claim before it can become public.
fn NativeLocalEffectResumeOriginal::settle_recovered_file_effect_in_original_read(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  original : NativeLocalSavedEffectApprovalOriginal,
  observed_at : String,
  restore_unstaged : (Array[@publication.PublicationContract]) -> Result[
    NativeClientSavedRunState,
    NativeLocalSavedEffectPublicationIssue,
  ],
) -> Result[NativeClientSavedRunState, NativeLocalSavedEffectPublicationIssue] {
  guard self.settlement_only() &&
    !self.attempted &&
    !self.retired &&
    self.subject is Some(SavedSigningSubject(read)) &&
    physical_equal(publisher.store, read.owner.store) &&
    publisher.request == self.request &&
    publisher.current() else {
    return Err(Construction)
  }
  match self.prepare_saved_publication_construction_in_original_read() {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  self
  .read_recovered_file_effect_members(publisher, original)
  .bind(members => {
    self.complete_recovered_file_effect(
      publisher, original, members, observed_at, restore_unstaged,
    )
  })
}

///|
fn NativeLocalEffectResumeOriginal::read_recovered_file_effect_members(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  original : NativeLocalSavedEffectApprovalOriginal,
) -> Result[
  Array[@publication.PublicationContract],
  NativeLocalSavedEffectPublicationIssue,
] {
  publisher
  .with_original_journal_read((host, operations) => {
    if !physical_equal(host, self.host) {
      return Err(SelectionMismatch)
    }
    let reads = operations.reads
    host.journal
    .transaction_with_reads(
      () => {
        if !self.authority_current(publication=Some(publisher)) {
          return Err(AuthorizationDenied)
        }
        let record = match
          host.journal.retained(self.request, reads=Some(reads)) {
          Ok(Some(value)) if value.revision == self.record.revision => value
          Ok(_) => return Err(Checkpoint(StaleRevision))
          Err(issue) => return Err(issue)
        }
        host.journal.recover_effect_members_locked(record, original, reads)
      },
      reads=Some(reads),
    )
    .map_err(issue => Journal(issue))
  })
  .map_err(issue => Publisher(issue))
}

///|
fn NativeLocalEffectResumeOriginal::complete_recovered_file_effect(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  original : NativeLocalSavedEffectApprovalOriginal,
  members : Array[@publication.PublicationContract],
  observed_at : String,
  restore_unstaged : (Array[@publication.PublicationContract]) -> Result[
    NativeClientSavedRunState,
    NativeLocalSavedEffectPublicationIssue,
  ],
) -> Result[NativeClientSavedRunState, NativeLocalSavedEffectPublicationIssue] {
  let limits = original.wire_limits
  let store = publisher.store
  let definition = original.materials.run_definition
  let definition_cid = @publication.publication_contract_identity(definition)
  let scope = @host.client_request_authority_scope_cid(self.request)
  let committed = match
    store.with_publication_read(fn(read) {
      read.inspect_committed_publication(
        publisher.namespace_id,
        scope,
        definition_cid,
        limits.max_wire_bytes,
        limits.max_nodes,
        limits.max_depth,
      )
    }) {
    Ok(value) => value
    Err(issue) => return Err(Service(@native_publication.Store(issue)))
  }
  let (receipt, request, prepared, bindings, schemas) = match committed {
    Some(index) => {
      guard @publication.project_publication_index_audit(index) is Ok(projected) &&
        projected.namespace_id == publisher.namespace_id &&
        projected.authority_scope_cid == scope &&
        projected.run_definition_cid == definition_cid &&
        @publication.public_index_run_observation_cids(index)
        is Ok((receipt_cid, captured_cid)) &&
        captured_cid ==
        @publication.publication_contract_identity(original.captured_contract()) else {
        return Err(Construction)
      }
      let receipt = match
        store.read_publication_contract("run_receipt", receipt_cid) {
        Ok(value) => value
        Err(issue) => return Err(Service(@native_publication.Store(issue)))
      }
      let request = match
        store.read_publication_contract(
          "publication_request",
          projected.publication_request_cid,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Service(@native_publication.Store(issue)))
      }
      let (bindings, schemas) = match
        recover_committed_file_effect_bindings(
          store,
          original,
          projected.durable_result_binding_cids,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      (receipt, request, None, bindings, schemas)
    }
    None => {
      let prepared = match
        store.inspect_prepared_effectful_publication(
          publisher.namespace_id,
          scope,
          definition_cid,
          limits.max_wire_bytes,
          limits.max_nodes,
          limits.max_depth,
        ) {
        Ok(Some(value)) => value
        Ok(None) => return restore_unstaged(members)
        Err(issue) => return Err(Service(@native_publication.Store(issue)))
      }
      let bindings = match
        recover_prepared_file_effect_bindings(publisher, original, prepared) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      (
        prepared.receipt,
        prepared.request,
        Some(prepared),
        bindings,
        original.schema_wires,
      )
    }
  }
  guard @publication.project_publication_request_context(request) is Ok(context) &&
    context.namespace_id == publisher.namespace_id &&
    context.authority_scope_cid == scope &&
    context.run_definition_cid == definition_cid &&
    context.publication_policy_cid == publisher.policy_cid &&
    context.publication_target_cid == publisher.target_cid &&
    @publication.publication_request_requested_at(request) is Some(requested_at) else {
    return Err(Construction)
  }
  let final_materials = match original.final_materials() {
    Ok(value) => value
    Err(issue) => return Err(Completion(FileEffectReceiptUnavailable(issue)))
  }
  let set = match final_materials.issue_applied_file_effect_set(members) {
    Ok(value) => value
    Err(issue) =>
      return Err(Completion(FileEffectReceiptUnavailable(Set(issue))))
  }
  let final_evidence = match
    final_materials.admit_file_effect_final(
      @publication.publication_contract_json(set),
      members.map(@publication.publication_contract_json),
      receipt,
    ) {
    Ok(value) => value
    Err(issue) =>
      return Err(
        Service(
          @native_publication.Store(
            @publication_store.EffectfulPublication(issue),
          ),
        ),
      )
  }
  let authority = match
    self.host.prepare_publication_observation_authority(publisher) {
    Ok(value) => value
    Err(issue) => return Err(Observation(issue))
  }
  let evidence : @native_publication.NativeEffectfulPublicationEvidence = {
    final_evidence,
    run_definition: definition,
    invocation: original.invocation,
    definitions: original.definitions,
    artifacts: original.artifacts,
    derivations: original.derivations,
    orderings: original.orderings,
    retentions: final_materials.retentions,
    bindings,
    binding_schema_wires: schemas,
    manifest: original.manifest,
    receipt,
    captured_run: original.captured_contract(),
  }
  let intent : @native_publication.NativeRunPublicationIntent = {
    namespace_id: publisher.namespace_id,
    authority_scope_cid: scope,
    publication_policy_cid: publisher.policy_cid,
    publication_target_cid: publisher.target_cid,
    requested_at,
  }
  let service = match
    self.saved_publication_service(
      publisher,
      recover_prepared=prepared is Some(_),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if prepared is Some(original_preparation) {
    let attempt = original_preparation.attempt
    let index = match
      @publication.issue_public_index_entry(
        definition,
        original.invocation,
        original.manifest,
        receipt,
        original.captured_contract(),
        bindings,
        request,
        attempt,
        original_preparation.committed_at,
        limits.max_wire_bytes,
        limits.max_nodes,
        limits.max_depth,
      ) {
      Ok(value) => value
      Err(issue) => return Err(Service(@native_publication.Issuance(issue)))
    }
    let claim = match
      self.claim_for_recovered_file_publication(
        publisher,
        expected_revision=Some(self.record.revision),
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    match
      @native_publication.commit_recovered_effectful_index_native(
        service,
        evidence,
        intent,
        request,
        attempt,
        index,
        () => @env.now().reinterpret_as_int64() < claim.acknowledged_expiry_ms,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(Service(issue))
    }
  }
  let candidate = match
    @native_publication.prepare_recovered_effectful_run_state_candidate(
      service,
      evidence,
      intent,
      request,
      observed_at,
      limits.max_nodes,
      @publication.STORED_READ_VALIDATION_QUANTUM,
      @publication.STORED_READ_VALIDATION_ROUNDS,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Observation(Candidate(issue)))
  }
  let observed = self.host.finalize_observed_run_state_candidate(
    publisher, authority, candidate,
  )
  let returned = candidate.release()
  let observed = match (observed, returned) {
    (Err(issue), _) => return Err(Observation(issue))
    (Ok(_), Err(issue)) => return Err(Observation(Candidate(issue)))
    (Ok(value), Ok(_)) => value
  }
  if prepared is None {
    match self.claim_for_recovered_file_publication(publisher) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  self.settle_saved_publication_in_original_read(
    observed,
    members,
    @env.now().to_double(),
  )
}

///|
/// All receipts were recovered before borrowing a fresh publication attempt.
/// Stage only the saved Results, under the same original resume claim.
fn NativeLocalEffectResumeOriginal::restore_unstaged_file_effect_publication(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  original : NativeLocalSavedEffectApprovalOriginal,
  members : Array[@publication.PublicationContract],
  installed : NativeLocalSavedEffectOriginal,
  answer : NativeLocalSavedEffectAnswer,
  now : String,
) -> Result[NativeClientSavedRunState, NativeLocalSavedEffectPublicationIssue] {
  let saved = NativeFileEffectPublication::new(members)
  let evidence = match saved.prepare_file_effect_members_evidence(original) {
    Ok(value) => value
    Err(issue) => return Err(Completion(FileEffectReceiptUnavailable(issue)))
  }
  match
    self.claim_for_recovered_file_publication(
      publisher,
      expected_revision=Some(self.record.revision),
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  answer.recovered_publication = Some(saved)
  try {
    let prepared = self.stage_file_effect_publication_in_original_read(
      publisher,
      original,
      saved,
      evidence,
      installed.installation.result_payload_bytes,
      now,
      service => answer._retained_publication_service = Some(service),
      restore_unstaged=true,
    )
    guard saved.commit_publication(prepared) is @publication.Published(_) else {
      return Err(
        Service(@native_publication.Store(@publication_store.RecoveryRequired)),
      )
    }
    Ok(
      self.finish_committed_file_effect_publication(
        prepared,
        members,
        now,
        installed.observe_publication,
      ),
    )
  } catch {
    FileEffectSaveCancelled(publisher) =>
      self.retain_cancelled_file_save_in_original_read(publisher, now)
    FileEffectCommitFailed(issue) => Err(Service(issue))
    FileEffectServiceFailed(issue) | FileEffectSettlementFailed(issue) =>
      Err(issue)
    issue => Err(Completion(issue))
  }
}

///|
fn recover_committed_file_effect_bindings(
  store : @publication_store.Store,
  original : NativeLocalSavedEffectApprovalOriginal,
  binding_cids : Array[String],
) -> Result[
  (Array[@publication.PublicationContract], Array[String]),
  NativeLocalSavedEffectPublicationIssue,
] {
  let bindings : Array[@publication.PublicationContract] = []
  let schemas : Array[String] = []
  for cid in binding_cids {
    match store.read_publication_contract("durable_result_binding", cid) {
      Ok(value) => {
        guard @publication.project_durable_result_binding_read(value)
          is Ok(facts) else {
          return Err(Construction)
        }
        let schema = for ordinal in 0..<original.schema_originals.length() {
          if @publication.captured_effect_dependency_body_cid(
              original.schema_originals[ordinal],
            ) ==
            facts.result_schema_cid {
            break Some(original.schema_wires[ordinal])
          }
        } nobreak {
          None
        }
        guard schema is Some(wire) else { return Err(Construction) }
        bindings.push(value)
        schemas.push(wire)
      }
      Err(issue) => return Err(Service(@native_publication.Store(issue)))
    }
  }
  Ok((bindings, schemas))
}

///|
fn recover_prepared_file_effect_bindings(
  publisher : NativeLocalPublisherBinding,
  original : NativeLocalSavedEffectApprovalOriginal,
  prepared : @publication_store.NativePreparedFilePublication,
) -> Result[
  Array[@publication.PublicationContract],
  NativeLocalSavedEffectPublicationIssue,
] {
  let count = @publication.retained_effectful_computation_result_count(
    original.computation,
  )
  if prepared.material_generations.length() != count ||
    original.definitions.length() != count {
    return Err(Construction)
  }
  let limits = original.wire_limits
  let bindings = []
  for ordinal, generation in prepared.material_generations {
    guard @publication.retained_effectful_computation_result_at(
        original.computation,
        ordinal,
      )
      is Some(snapshot) &&
      original.schema_originals.get(ordinal) is Some(schema_original) else {
      return Err(Construction)
    }
    let payload = match publisher.store.inspect_payload(generation) {
      Ok(value) => value
      Err(@publication_store.Database(@sqlite.NotFound)) =>
        return Err(
          Service(
            @native_publication.Store(@publication_store.RecoveryRequired),
          ),
        )
      Err(issue) => return Err(Service(@native_publication.Store(issue)))
    }
    let (_, _, _, _, bytes) = @publication.captured_result_snapshot_payload_identity(
      snapshot,
    )
    let binding = match
      @native_publication.bind_sealed_effectful_result_snapshot_native(
        snapshot,
        {
          run_definition: original.materials.run_definition,
          invocation: original.invocation,
          retention: original.retentions[ordinal],
          publication_attempt: prepared.attempt,
          store_authority_cid: publisher.target_cid,
          material_generation_cid: generation,
          max_payload_bytes: bytes.to_int64(),
        },
        original.orderings[ordinal],
        original.schema_wires[ordinal],
        original.codec_cids[ordinal],
        payload,
        limits.max_wire_bytes,
        limits.max_nodes,
        limits.max_depth,
        schema_original=Some(schema_original),
      ) {
      Ok(value) => value
      Err(issue) =>
        return Err(Completion(FileEffectOutputFailed(Binding(issue))))
    }
    bindings.push(binding)
  }
  Ok(bindings)
}

///|
fn NativeLocalEffectResumeOriginal::claim_for_recovered_file_publication(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  expected_revision~ : Int64? = None,
) -> Result[
  NativeClientEffectResumeClaim,
  NativeLocalSavedEffectPublicationIssue,
] {
  let claimed = publisher.with_original_journal_read((host, _) => {
    if !physical_equal(host, self.host) {
      return Err(SelectionMismatch)
    }
    Ok(self.claim_original_resume(30000L, expected_revision~))
  })
  match claimed {
    Ok(Ok(Claimed(claim))) => Ok(claim)
    Ok(Ok(Busy | SettlementOnly(_))) => Err(Construction)
    Ok(Err(issue)) => Err(Original(issue))
    Err(issue) => Err(Publisher(issue))
  }
}
