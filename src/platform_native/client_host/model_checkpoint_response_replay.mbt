///|
/// Authenticated response leaves and the original retained capture. The
/// borrower returns the Store and Journal before offering them to Core.
priv struct NativeRecordedModelResponse {
  slot : Int32
  failure : NativeRecordedModelFailure?
  capture : @publication.RunEvidenceValue
  proof : @model.ModelAttemptRecords
  bundle : @publication.ModelCaptureBundleRead?
  attachment : @publication.RunEvidenceValue?
  evaluation : NativeEvaluationSlot?
}

///|
priv enum NativeRecordedModelFailure {
  ProviderResponse(@publication.BoundModelHttpFailure)
  UsageOverrun(@publication.BoundModelHttpFailure)
}

///|
/// Restore one settled call into the same original prepared Model scope.
/// The physical reads return before Core replaces the slot; no Entry is made
/// and the provider is never called by this operation.
fn NativeClientMockModelWork::restore_recorded_model_response(
  self : Self,
  resumed : NativeModelWorkResumption,
  store : @publication_store.Store,
  prepared : @model.ModelPreparedCallSet,
  slot : Int32,
) -> Result[Unit, NativeClientMockModelIssue] {
  guard resumed.input() is Some(input) && resumed.inventory() is Some(inventory) else {
    return Err(ForeignOriginal)
  }
  let scope = input.scope
  let claim = resumed.owner.checkpoint_claim()
  guard @model.prepared_model_scope(prepared) is Some(prepared_scope) &&
    @publication.model_invocation_scope_cid(prepared_scope) ==
    @publication.model_invocation_scope_cid(scope) else {
    return Err(ForeignOriginal)
  }
  let check_account = resumed
    .settled_predecessor()
    .map(previous => {
      (host, material, at) => {
        self
        .current_model_execution_account(host, material)
        .bind(account => {
          previous
          .check_predecessor(account, at)
          .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
        })
      }
    })
  let require_raw = self.requires_model_output_dependencies()
  let mut held = None
  let returned = resumed.owner.with_recorded_model_run(
    self.capture,
    self.principal,
    resumed.connection,
    self.current_time,
    (record, queries, current, at) => {
      self.capture
      .read_resumed_model_response_locked(
        claim,
        resumed.settled_predecessor().bind(saved => saved.previous_approval),
        record,
        store,
        self.namespace_id,
        scope,
        inventory,
        slot,
        require_raw,
        at,
        queries,
        current,
        retain_evaluation=self.evidence_slots is Some(_) &&
          input.evaluation is Some(_),
      )
      .map(response => held = Some(response))
    },
    check_account~,
  )
  match (returned, held) {
    (Ok(_), Some(response)) =>
      response
      .restore(prepared)
      .map_err(issue => NativeClientMockModelIssue::Capture(issue))
      .map(_ => {
        if self.evidence_slots is Some(slots) &&
          response.evaluation is Some(original) {
          slots.push(original)
        }
      })
    (Err(issue), response) => {
      if response is Some(response) {
        response.release()
      }
      Err(Original(issue))
    }
    _ => Err(ForeignOriginal)
  }
}

///|
/// Restore an entered attempt without a response into a prepared call set.
/// The Entry must still be present, and no settlement may have appeared since
/// the original inventory. This operation cannot grant a fresh send.
fn NativeModelWorkResumption::restore_pending_model_attempt(
  self : Self,
  capture : NativeLocalJournalCapture,
  principal : String,
  connection : String,
  prepared : @model.ModelPreparedCallSet,
  slot : Int32,
  clock : () -> String,
) -> Result[Unit, NativeClientMockModelIssue] {
  guard self.pending_scope() is Some(scope) &&
    self.inventory() is Some(inventory) else {
    return Err(ForeignOriginal)
  }
  let slots = inventory.slots
  guard @model.prepared_model_scope(prepared) is Some(prepared_scope) &&
    @publication.model_invocation_scope_cid(prepared_scope) ==
    @publication.model_invocation_scope_cid(scope) &&
    slot >= 0 &&
    slot < slots.length() &&
    slots[slot] is Pending(recorded) &&
    @publication.model_invocation_scope_slot(scope, slot)
    is Some((expected_call, _, _)) else {
    return Err(ForeignOriginal)
  }
  let attempt_cid = recorded.cid
  let scope_cid = @publication.model_invocation_scope_cid(scope)
  self.owner
  .with_recorded_model_run(capture, principal, connection, clock, (
    record,
    queries,
    current,
    _,
  ) => {
    let maximum = capture.max_snapshot_bytes
    let reads = queries.operation_access().reads
    if self.owner is SettledOwner(_) {
      guard recorded.has_ordinal else { return Err(CustodyLost) }
      if require_unsettled_model_ordinal(reads, scope_cid, slot, attempt_cid)
        is Err(issue) {
        return Err(issue)
      }
    } else {
      match
        queries.physical_header(
          @host.ReadKey({
            namespace_name: "client_model_call_settlements",
            key: attempt_cid,
          }),
        ) {
        Ok(None) => ()
        Ok(Some(_)) => return Err(CustodyLost)
        Err(issue) => return Err(Physical(issue))
      }
    }
    read_native_saved_model_row(
      reads, "client_model_call_originals", attempt_cid, maximum,
    ).bind(body => {
      read_native_saved_model_entry(
        record,
        reads,
        body,
        attempt_cid,
        scope_cid,
        slot,
        true,
        None,
        resumed_scope=Some(scope),
      ).bind(original => {
        let (call, attempt, authority, _) = original
        guard current() &&
          @publication.run_evidence_value_identity(call) == expected_call else {
          return Err(CustodyLost)
        }
        Ok((attempt, authority))
      })
    })
  })
  .map_err(issue => NativeClientMockModelIssue::Original(issue))
  .bind(pair => {
    let (attempt, authority) = pair
    if self.mode is DirectSuccessor(_, _) {
      // The first Entry predates the captured input. Its reconstructed scope
      // was only available after Core reserved a fresh send. Never convert
      // that reservation into a historical call or give it to the transport.
      guard slot == 0 &&
        inventory.is_uncaptured_successor() &&
        @publication.check_model_invocation_attempt(
          scope, slot, attempt, authority, 1L,
        )
        is Ok(_) else {
        return Err(ForeignOriginal)
      }
      return Err(Capture(@model.UnknownCalls))
    }
    @model.restore_prepared_model_unknown(prepared, slot, attempt, authority).map_err(issue => {
        NativeClientMockModelIssue::Capture(issue)
      },
    )
  })
}

///|
fn[T] NativeModelCompletionOwner::with_recorded_model_run(
  self : Self,
  capture : NativeLocalJournalCapture,
  principal : String,
  connection : String,
  clock : () -> String,
  consume : (
    NativeClientRunRecord,
    NativeLocalJournalReadQueries,
    () -> Bool,
    String,
  ) -> Result[T, NativeClientRunJournalIssue],
  check_account~ : ((
    NativeLocalHostConnection,
    NativeLocalAdoptionMaterial,
    String,
  ) -> Result[Unit, NativeLocalAdoptionIssue])? = None,
) -> Result[T, NativeLocalAdoptionIssue] {
  let request = self.request()
  let authority_scope = @host.client_request_authority_scope_cid(request)
  capture.with_original_journal_queries((host, queries) => {
    let material = match
      capture.current_original_adoption_material(host, queries) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    let current = () => {
      capture.original_run_operation_allowed(
        host, material, principal, connection, authority_scope, "read",
      )
      is Ok(true)
    }
    let reads = queries.access()
    match host.journal.check_transaction_context(reads=Some(reads)) {
      Ok(_) => ()
      Err(issue) => return Err(Journal(issue))
    }
    queries.with_original_journal_snapshot(reads, () => {
      // Use the same time for the Run fence and its settlement lookup.
      let at = clock()
      if !current() {
        return Err(Journal(AuthorizationDenied))
      }
      let record = match host.journal.retained(request, reads=Some(reads)) {
        Ok(Some(run)) => run
        Ok(None) => return Err(Journal(CustodyLost))
        Err(issue) => return Err(Journal(issue))
      }
      guard self.owns_recorded_model_response(record, at) else {
        return Err(Journal(CustodyLost))
      }
      if check_account is Some(check) && check(host, material, at) is Err(issue) {
        return Err(issue)
      }
      host.journal
      .recheck_model_run_cut(request, reads)
      .bind(_ => consume(record, queries, current, at))
      .map_err(issue => Journal(issue))
    })
  })
}

///|
fn NativeRecordedModelResponse::restore(
  self : Self,
  prepared : @model.ModelPreparedCallSet,
) -> Result[Unit, @model.ModelExecutionIssue] {
  defer self.release()
  @model.restore_prepared_model_call(
    prepared,
    self.slot,
    self.capture,
    self.proof,
    self.bundle,
    self.attachment,
    settlement=@model.ConfirmedSettlement,
  )
}

///|
fn NativeRecordedModelResponse::release(self : Self) -> Unit {
  if self.bundle is Some(bundle) {
    @publication.release_model_capture_bundle_read(bundle) |> ignore
  }
}

///|
fn NativeModelRecoveryInventory::settled_attempt(
  self : Self,
  slot : Int32,
) -> NativeRecoveredModelAttempt? {
  guard slot >= 0 &&
    slot < self.slots.length() &&
    self.slots[slot] is Settled(attempt) else {
    return None
  }
  Some(attempt)
}

///|
fn NativeSavedModelSettlement::matches_predecessor_authority(
  self : Self,
  approval : @host.ClientModelPredecessorApproval?,
) -> Bool {
  match approval {
    None => true
    Some(previous) =>
      previous.authority_cid ==
      @publication.run_evidence_value_identity(self.authority)
  }
}

///|
/// Load a recorded response under the current claim. The Raw
/// descriptor and retained capture identify the completed HTTP exchange;
/// the provider body is neither opened nor submitted again.
fn NativeLocalJournalCapture::read_resumed_model_response_locked(
  self : Self,
  claim : NativeClaimedModelResume?,
  previous_approval : @host.ClientModelPredecessorApproval?,
  run : NativeClientRunRecord,
  store : @publication_store.Store,
  namespace_id : String,
  scope : @publication.BoundModelInvocationScope,
  inventory : NativeModelRecoveryInventory,
  slot : Int32,
  require_raw : Bool,
  at : String,
  queries : NativeLocalJournalReadQueries,
  current : () -> Bool,
  retain_evaluation~ : Bool = false,
) -> Result[NativeRecordedModelResponse, NativeClientRunJournalIssue] {
  guard current() &&
    inventory.settled_attempt(slot) is Some(attempt) &&
    queries.write_host is Some(host) &&
    (match claim {
      Some(claim) =>
        @publication.publication_contract_identity(run.definition) ==
        claim.original.input.receipt.run_definition_cid
      None => attempt.has_ordinal
    }) else {
    return Err(CustodyLost)
  }
  let operations = queries.operation_access()
  let reads = operations.reads
  let (binding, store_authority) = match
    prepare_saved_model_store_binding(
      store,
      namespace_id,
      reads,
      queries.original.read,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let original = match
    read_native_model_settlement_in_snapshot(
      run,
      binding,
      store_authority,
      ResumeSettlement({ claim, scope, slot, attempt, require_raw, at, }),
      self.max_snapshot_bytes,
      reads,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if !original.matches_predecessor_authority(previous_approval) {
    return Err(CustodyLost)
  }
  self.read_selected_model_response_locked(
    host,
    run,
    store,
    store_authority,
    scope,
    slot,
    original,
    queries,
    current,
    retain_evaluation~,
  )
}

///|
/// Borrow the already verified settlement from the same Journal snapshot.
fn NativeLocalJournalCapture::read_selected_model_response_locked(
  self : Self,
  host : NativeLocalHostConnection,
  run : NativeClientRunRecord,
  store : @publication_store.Store,
  store_authority : String,
  scope : @publication.BoundModelInvocationScope,
  slot : Int32,
  original : NativeSavedModelSettlement,
  queries : NativeLocalJournalReadQueries,
  current : () -> Bool,
  retain_evaluation~ : Bool = false,
) -> Result[NativeRecordedModelResponse, NativeClientRunJournalIssue] {
  let operations = queries.operation_access()
  let reads = operations.reads
  guard @publication.model_invocation_scope_slot(scope, slot)
    is Some((expected, _, _)) &&
    original.slot_cid == expected else {
    return Err(CustodyLost)
  }
  let key = match self.read_saved_model_evidence_key(host, reads) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let mut held = None
  let returned = with_saved_model_read(store, operations.publication_read, read => {
    self
    .read_resumed_model_response(
      read,
      queries.original,
      run.definition,
      store_authority,
      original,
      slot,
      key,
      reads,
      current,
      retain_evaluation~,
    )
    .map(response => held = Some(response))
  })
  match (returned, held) {
    (Ok(_), Some(response)) if current() => Ok(response)
    (result, response) => {
      if response is Some(response) {
        response.release()
      }
      match result {
        Ok(_) => Err(AuthorizationDenied)
        Err(issue) => Err(issue)
      }
    }
  }
}

///|
fn NativeLocalJournalCapture::read_resumed_model_response(
  self : Self,
  read : @publication_store.NativePublicationRead,
  resources : NativeLocalJournalOriginalResources,
  definition : @publication.PublicationContract,
  store_authority : String,
  original : NativeSavedModelSettlement,
  slot : Int32,
  key : Bytes,
  reads : NativeClientJournalReadAccess,
  current : () -> Bool,
  retain_evaluation~ : Bool = false,
) -> Result[NativeRecordedModelResponse, NativeClientRunJournalIssue] {
  let leaves = match
    self.read_saved_model_leaves(
      resources,
      read,
      definition,
      original,
      key,
      reads,
      () => {
        if current() {
          read
          .retained_data_current()
          .map_err(issue => PublicationObservation(issue))
        } else {
          Err(AuthorizationDenied)
        }
      },
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let accounting = leaves[0]
  let outcome = leaves[1]
  let capture = leaves[2]
  guard @publication.bind_model_slot_capture(original.call, capture)
    is Ok(bound) else {
    return Err(CustodyLost)
  }
  let attachment = if original.attachment_cid is Some(cid) {
    let value = self
      .read_saved_model_store_leaf(
        resources,
        read,
        definition,
        original,
        Attachment,
        cid,
        key,
      )
      .bind(wire => {
        admit_native_saved_model_leaf(reads, wire, "model_attachment_admission")
      })
    match value {
      Ok(value) if @publication.run_evidence_value_identity(value) == cid =>
        Some(value)
      Ok(_) => return Err(CustodyLost)
      Err(issue) => return Err(issue)
    }
  } else {
    None
  }
  let response : NativeRecordedModelResponse = {
    slot,
    failure: None,
    capture,
    proof: {
      attempt: original.attempt,
      accounting,
      outcome,
      authority: original.authority,
    },
    bundle: None,
    attachment,
    evaluation: None,
  }
  let success = match original.success {
    Some(success) => success
    None => {
      guard original.raw_cid is Some(raw) else { return Err(CustodyLost) }
      let locator = (
        @publication.run_evidence_value_identity(original.attempt),
        raw,
      )
      guard @publication.bound_model_slot_capture_outcome(bound) is Some(label) &&
        @model.saved_model_failure_is_overrun(label) is Some(overrun) else {
        return Err(CustodyLost)
      }
      return @publication.bind_retained_model_http_failure(
          definition,
          original.scope_cid,
          store_authority,
          locator,
          bound,
          original.attempt,
          accounting,
          outcome,
          original.authority,
          leaves[3],
        )
        .map_err(_ => NativeClientRunJournalIssue::CustodyLost)
        .map(proof => {
          let failure = if overrun {
            NativeRecordedModelFailure::UsageOverrun(proof)
          } else {
            NativeRecordedModelFailure::ProviderResponse(proof)
          }
          { ..response, failure: Some(failure), }
        })
    }
  }
  let observation = leaves[3]
  // Core's restore binds the authenticated Entry and attempt evidence. A
  // terminal-only call has no retained Raw descriptor to authenticate here.
  let checked = if original.raw_cid is Some(_) {
    @publication.verify_retained_model_http_success(
      definition,
      original.scope_cid,
      store_authority,
      bound,
      original.attempt,
      accounting,
      outcome,
      original.authority,
      observation,
      leaves[4],
    )
  } else {
    @publication.verify_model_slot_success_observation(bound, observation)
  }
  guard checked is Ok(_) else { return Err(CustodyLost) }
  let maximum = Int64::min(self.max_snapshot_bytes, 1048576L).to_int()
  let limits = @model.model_call_settlement_export_limits(maximum, maximum)
  self
  .read_saved_model_store_leaf(
    resources,
    read,
    definition,
    original,
    CaptureBundle(maximum),
    success.bundle_cid,
    key,
  )
  .bind(wire => {
    read_native_saved_model_capture_bundle(
      reads,
      wire,
      success.bundle_cid,
      limits,
    ).bind(bundle => {
      guard @publication.verify_model_slot_capture_bundle([bound], bundle)
        is Ok(_) &&
        @publication.model_capture_bundle_record(bundle, 0) is Ok(record) &&
        @publication.run_evidence_value_identity(record.evidence) ==
        @publication.run_evidence_value_identity(observation) else {
        @publication.release_model_capture_bundle_read(bundle) |> ignore
        return Err(CustodyLost)
      }
      let evaluation = if retain_evaluation &&
        @scalar.utf8_length_within(wire, maximum) is Some(bytes) &&
        self.prepare_model_entry_construction(
          Some(bytes),
          nodes=1,
          depth=1,
          retain_output=true,
        )
        is Ok(_) {
        Some({
          index: slot,
          slot: original.slot_cid,
          attempt: @publication.run_evidence_value_identity(original.attempt),
          bundle: success.bundle_cid,
          geometry: (
            bytes,
            limits.max_nodes.min(wire.length()),
            limits.max_depth,
          ),
          wire: Some(wire),
        })
      } else {
        None
      }
      Ok({ ..response, bundle: Some(bundle), evaluation, })
    })
  })
}

///|
// The normal Work pauses after binding its prepared scope. Restore only the
// Entry prefix already observed by the claimed Read before another Core step.
fn NativeClientMockModelWork::restore_resumed_model_history(
  self : Self,
  prepared : @model.ModelPreparedCallSet,
) -> Result[Unit, NativeClientMockModelIssue] {
  guard self.resumption is Some(resumed) &&
    self.provider_role is PortableHttp(work) else {
    return Err(ForeignOriginal)
  }
  guard resumed.inventory() is Some(inventory) else {
    return Err(ForeignOriginal)
  }
  for slot in self.restored_model_entries..<inventory.inventory.entered_slots {
    let restored = match inventory.slots[slot] {
      Settled(_) =>
        self.restore_recorded_model_response(
          resumed,
          work.store,
          prepared,
          slot,
        )
      Pending(_) if resumed.pending_scope() is Some(_) =>
        resumed.restore_pending_model_attempt(
          self.capture,
          self.principal,
          resumed.connection,
          prepared,
          slot,
          self.current_time,
        )
      Pending(_) | Untouched => Err(ForeignOriginal)
    }
    if restored is Err(Capture(@model.UnknownCalls)) &&
      resumed.mode is DirectSuccessor(_, _) &&
      self.entry is None {
      // Only the new, unsent Core can stop here. The earlier PID's
      // unanswered Entry remains unknown.
      guard self.stop_unsent_model_execution(() => ()) is Ok(_) &&
        self.active is Some(active) &&
        @infer.execution_stopped(active) else {
        return Err(CleanupPending)
      }
    }
    if restored is Err(issue) {
      return Err(issue)
    }
    self.restored_model_entries = slot + 1
  }
  Ok(())
}
