///|
priv struct NativeBoundModelSettlementRefusal {
  reason : NativeModelSettlementRefusalReason
  scope : @publication.BoundModelInvocationScope
  slot : Int32
  attempt : String
  entry_digest : String
  predecessors : Array[@publication.BoundModelInvocationScope]
}

///|
// Only the entered ordinal can supply the capacity refusal. A pending
// settlement, a lost acknowledgement or an overrun is not this proof.
fn NativeClientMockModelWork::has_capacity_refusal(self : Self) -> Bool {
  self.settlement is Some({ refusal: Some((reason, _)), .. }) &&
  reason.values_failure() is Some(ResultStoreCapacityExceeded)
}

///|
fn NativeClientMockModelWork::owns_refused_entry(self : Self) -> Bool {
  self.settlement is Some(saved) &&
  !saved.journal_recorded &&
  self.entry_recorded &&
  self.entry_attempt == Some((saved.slot, saved.attempt_cid)) &&
  self.scope is Some(scope) &&
  @publication.model_invocation_scope_cid(scope) == saved.scope_cid
}

///|
fn selected_model_settlement_refusal(
  works : Array[NativeClientMockModelWork],
  operation : NativeLocalStoreOperation,
  publisher : NativeLocalPublisherBinding,
) -> NativeBoundModelSettlementRefusal? {
  let mut selected = None
  for index, work in works {
    guard work.settlement is Some(saved) &&
      saved.refusal is Some((reason, entry_digest)) else {
      continue
    }
    guard selected is None &&
      !saved.journal_recorded &&
      work.capture.read_operation_issue is None &&
      work.scope is Some(scope) &&
      saved.store is Some(store) &&
      physical_equal(store, publisher.store) &&
      physical_equal(work.capture, operation.receiver.capture) &&
      physical_equal(work.definition, publisher.definition) else {
      return None
    }
    if reason is RefusedOverrun {
      guard work.provider_role is PortableHttp(http) &&
        http.cooperative_calls.get(saved.slot) is Some(Some(call)) &&
        call.io is Stopped &&
        !call.interrupted_response &&
        call.entry is Some(entry) &&
        work.entry is Some(original) &&
        physical_equal(entry, original) else {
        return None
      }
    }
    guard model_refusal_predecessors(works, index, publisher)
      is Some(predecessors) else {
      return None
    }
    selected = Some({
      reason,
      scope,
      slot: saved.slot,
      attempt: saved.attempt_cid,
      entry_digest,
      predecessors,
    })
  }
  selected
}

///|
fn model_refusal_predecessors(
  works : Array[NativeClientMockModelWork],
  index : Int32,
  publisher : NativeLocalPublisherBinding,
) -> Array[@publication.BoundModelInvocationScope]? {
  guard !works[index + 1:].any(work => work.entry_recorded) else { return None }
  let predecessors = Array(capacity=index)
  for earlier in 0..<index {
    guard works[earlier].scope is Some(original) &&
      physical_equal(works[earlier].definition, publisher.definition) else {
      return None
    }
    predecessors.push(original)
  }
  Some(predecessors)
}

///|
fn NativeClientMockModelWork::refused_raw_capture(
  self : Self,
) -> (
  NativeClientModelHttpWork,
  Int32,
  String,
  NativeModelCooperativeCall,
  NativeClientModelRawCapture,
)? {
  guard self.provider_role is PortableHttp(http) &&
    self.entry_attempt is Some((slot, attempt)) &&
    http.cooperative_calls.get(slot) is Some(Some(call)) &&
    call.raw is Some(raw) &&
    raw.phase is StoreCapacityRefused else {
    return None
  }
  Some((http, slot, attempt, call, raw))
}

///|
fn selected_model_raw_capacity_refusal(
  works : Array[NativeClientMockModelWork],
  operation : NativeLocalStoreOperation,
  publisher : NativeLocalPublisherBinding,
) -> (NativeClientModelRawCapture, NativeBoundModelSettlementRefusal)? {
  let mut selected = None
  for index, work in works {
    guard work.refused_raw_capture() is Some((http, slot, attempt, call, raw)) else {
      continue
    }
    guard selected is None &&
      work.settlement is None &&
      work.entry_recorded &&
      work.capture.read_operation_issue is None &&
      work.scope is Some(scope) &&
      call.io is Stopped &&
      call.call is Some(original_call) &&
      raw.view.belongs_to_call(original_call) &&
      call.entry is Some(entry) &&
      entry.slot == slot &&
      work.entry is Some(original_entry) &&
      physical_equal(entry, original_entry) &&
      physical_equal(work.capture, operation.receiver.capture) &&
      physical_equal(raw.capture, work.capture) &&
      physical_equal(raw.definition, publisher.definition) &&
      physical_equal(work.definition, publisher.definition) &&
      physical_equal(http.store, publisher.store) &&
      raw.binding == publisher.store_binding &&
      raw.request == publisher.request &&
      model_refusal_predecessors(works, index, publisher) is Some(predecessors) else {
      return None
    }
    let entry_body = work.capture.with_current_adoption_material_in_original_read((
        _,
        _,
        operations,
      ) => {
        read_native_saved_model_row(
          operations.reads,
          "client_model_call_originals",
          attempt,
          work.capture.max_snapshot_bytes,
        ).map_err(issue => Journal(issue))
      },
    )
    guard entry_body is Ok(body) else { return None }
    selected = Some(
      (
        raw,
        {
          reason: EvidenceCapacity,
          scope,
          slot,
          attempt,
          entry_digest: @sha.hex(body),
          predecessors,
        },
      ),
    )
  }
  selected
}

///|
fn NativeLocalStoreOperation::defer_model_raw_capacity_refusal(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  compiled : @host.ClientCompiledRun,
  start : NativeValuesWorkStart,
  works : Array[NativeClientMockModelWork],
  clock : () -> String,
  retain_capacity~ : ((NativeLocalValuesPublicationStage) -> Unit)? = None,
  effect~ : NativeLocalEffectCompilation? = None,
  returned_source_credentials~ : Array[
    @credential_resource.NativeReturnedSourceReadGrant,
  ] = [],
) -> Bool {
  guard selected_model_raw_capacity_refusal(works, self, publisher)
    is Some((raw, refusal)) &&
    self.defer_model_settlement_refusal(
      publisher,
      reference,
      compiled,
      start,
      refusal,
      clock,
      retain_capacity~,
      effect~,
      returned_source_credentials~,
    ) else {
    return false
  }
  raw.phase = ReturningCapacityRefusal
  true
}

///|
fn NativeBoundModelSettlementRefusal::values_failure(
  self : Self,
) -> NativeLocalValuesTerminalFailure? {
  self.reason.values_failure()
}

///|
fn NativeModelSettlementRefusalReason::values_failure(
  self : Self,
) -> NativeLocalValuesTerminalFailure? {
  match self {
    RefusedOverrun => None
    EvidenceCapacity | InputCapacity | SettlementIndexCapacity =>
      Some(ResultStoreCapacityExceeded)
  }
}

///|
// Nothing in an earlier ordinal is reissued. Its settlement index must still
// authenticate its own Entry, and the refused ordinal must remain unsettled.
fn recheck_model_settlement_refusal_prefix(
  run : NativeClientRunRecord,
  binding : String,
  scope_cid : String,
  count : Int32,
  pending : (Int32, String)?,
  maximum : Int64,
  reads : NativeClientJournalReadAccess,
) -> Result[Unit, NativeClientRunJournalIssue] {
  let (slot, attempt) = pending.unwrap_or((count, ""))
  guard slot >= 0 && slot <= count && !(slot == count && pending is Some(_)) else {
    return Err(CustodyLost)
  }
  for ordinal in 0..<count {
    if ordinal == slot {
      match require_unsettled_model_ordinal(reads, scope_cid, slot, attempt) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
      continue
    }
    let key = @model.model_call_entry_journal_scope_ordinal_key(
      scope_cid, ordinal,
    )
    let indexed = (reads.read_bounded)(
      key.namespace_name,
      key.key,
      @model.MODEL_SCOPE_INDEX_CID_BYTES.to_int64(),
    )
    if ordinal > slot {
      match indexed {
        Err(@sqlite.NotFound) => continue
        Ok(_) | Err(@sqlite.BodyTooLarge) => return Err(CustodyLost)
        Err(issue) => return Err(Physical(issue))
      }
    }
    let previous = match indexed {
      Ok(row) =>
        match @model.read_model_call_recovery_ordinal(row.revision, row.body) {
          Ok(key) => key
          Err(_) => return Err(CustodyLost)
        }
      Err(issue) => return Err(Physical(issue))
    }
    if previous == attempt {
      return Err(CustodyLost)
    }
    match
      recheck_model_settled_ordinal(
        run, binding, scope_cid, ordinal, previous, maximum, reads,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  Ok(())
}

///|
fn recheck_model_settled_ordinal(
  run : NativeClientRunRecord,
  binding : String,
  scope_cid : String,
  ordinal : Int32,
  attempt : String,
  maximum : Int64,
  reads : NativeClientJournalReadAccess,
) -> Result[Unit, NativeClientRunJournalIssue] {
  let entry = match
    read_native_saved_model_row(
      reads, "client_model_call_originals", attempt, maximum,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let remaining = maximum - entry.length().to_int64()
  if remaining <= 0L {
    return Err(CapacityExceeded)
  }
  let settlement = match
    read_native_saved_model_row(
      reads, "client_model_call_settlements", attempt, remaining,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let cursor = match parse_native_saved_model_cursor(reads, settlement, 48, 4) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @model.read_model_call_settlement_index(
      cursor,
      run.request,
      run.definition,
      binding,
      attempt,
      entry,
    )
    is Ok(original) &&
    original.scope_cid == scope_cid &&
    original.slot == ordinal &&
    original.settled_at is Some(_) else {
    return Err(CustodyLost)
  }
  Ok(())
}

///|
fn NativeLocalStoreOperation::defer_model_settlement_refusal(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  compiled : @host.ClientCompiledRun,
  start : NativeValuesWorkStart,
  refusal : NativeBoundModelSettlementRefusal,
  clock : () -> String,
  retain_capacity~ : ((NativeLocalValuesPublicationStage) -> Unit)? = None,
  effect~ : NativeLocalEffectCompilation? = None,
  returned_source_credentials~ : Array[
    @credential_resource.NativeReturnedSourceReadGrant,
  ] = [],
) -> Bool {
  guard self.receiver.run_stop_after_return is None else { return false }
  let capture = self.receiver.capture
  self.receiver.run_stop_after_return = Some(() => {
    capture
    .with_original_read(_ => {
      capture
      .retain_original_work_failure_in_original_read(
        start,
        publisher,
        reference,
        @host.client_compiled_run_result_names(compiled),
        clock(),
        outcome=ConfirmedWorkFailure,
        model_settlement_refusal=Some(refusal),
        values_failure=refusal.values_failure(),
        stopped_effect=effect,
        returned_models=None,
        returned_source_credentials~,
      )
      .bind(require_retained_work_failure)
    })
    .bind(result => result)
    .map(state => {
      if refusal.values_failure() is Some(_) && retain_capacity is Some(retain) {
        retain(ObservedCapacityFailure(state))
      }
      Some(ReturnedUnpublished(state))
    })
  })
  true
}
