///|
/// The same installed authorizeCapture callback used for disclosure of an
/// original Model call set. No Model dispatch or retention privilege is
/// implied by selecting this optional port.
pub(all) struct NativeModelEvaluationPreflight {
  destination : String
  max_bytes : Int32
  authorize : async (Json) -> Bool noraise
}

///|
priv struct NativeModelEvaluationPreparation {
  configuration : NativeModelEvaluationPreflight
  mut decision : @model.ModelUsageCompletion?
  mut receipt : @host.ClientModelCapturedInputReceipt?
}

///|
priv enum NativeModelCapturedInput {
  Exported(@local.ClientInferRetainedInputExport)
  Sealed(@infer.CapturedModelInput)
}

///|
fn NativeClientMockModelWork::advance_with_original_model_input(
  self : Self,
  advance : (Int32) -> Result[
    @local_driver.LocalManagedAdvance,
    @local_driver.LocalDispatchIssue,
  ],
  quantum : Int32,
  submitted : NativeClientSubmittedIntentRecord?,
  model_issue : (NativeClientMockModelIssue) -> @local.LocalValuesExecutionIssue,
) -> Result[@local_driver.LocalManagedAdvance, @local_driver.LocalDispatchIssue] {
  advance(quantum).bind(progress => {
    self
    .export_model_input_in_request(submitted)
    .map_err(issue => {
      model_issue(issue) |> ignore
      @local_driver.LocalDispatchIssue::Configuration(ComputeUnsupported)
    })
    .map(_ => progress)
  })
}

///|
fn NativeClientMockModelWork::export_model_input_in_request(
  self : Self,
  submission : NativeClientSubmittedIntentRecord?,
) -> Result[Unit, NativeClientMockModelIssue] {
  guard (
      self.awaiting_model_approval() ||
      (
        submission is Some(_) &&
        (
          self.resumption is None ||
          (self.resumption is Some(resumed) && resumed.direct_successor())
        )
      )
    ) &&
    self.captured_input is None &&
    self.active is Some(active) &&
    self.prepared is Some(prepared) &&
    self.scope is Some(scope) else {
    return Ok(())
  }
  if !self.awaiting_model_approval() &&
    self.saved_preflight_evaluation_input(scope) is Some(_) {
    return Ok(())
  }
  @infer.export_original_model_captured_input(active, prepared)
  .map_err(model_captured_input_issue)
  .map(exported => self.captured_input = Some(Exported(exported)))
}

///|
fn model_captured_input_issue(
  issue : @local.ClientInferRetainedInputIssue,
) -> NativeClientMockModelIssue {
  Model(@infer.Input(@local.RetainedInput(issue)))
}

///|
fn NativeClientMockModelWork::seal_model_input_in_original_read(
  self : Self,
  submitted : NativeClientSubmittedIntentRecord,
  evaluation~ : @infer.ClientPreparedModelEvaluationInput? = None,
) -> Result[@infer.CapturedModelInput, NativeClientMockModelIssue] {
  guard self.active is Some(active) && self.prepared is Some(prepared) else {
    return Err(ForeignOriginal)
  }
  match self.captured_input {
    Some(Sealed(input)) if input.matches(active, prepared, submitted.intent) =>
      Ok(input)
    Some(Exported(exported)) =>
      @infer.seal_original_model_captured_input(
        active,
        prepared,
        submitted.intent,
        exported,
        (bytes, nodes, depth) => {
          self.capture.prepare_model_entry_construction(
            Some(bytes),
            nodes~,
            depth~,
            retain_output=true,
          )
          is Ok(_)
        },
        evaluation~,
      ).map_err(model_captured_input_issue)
    _ => Err(ForeignOriginal)
  }
}

///|
fn NativeClientMockModelWork::retain_initial_model_input_before_entry(
  self : Self,
  submitted : NativeClientSubmittedIntentRecord?,
) -> Result[Unit, NativeClientMockModelIssue] {
  guard submitted is Some(submitted) &&
    (
      self.resumption is None ||
      (self.resumption is Some(resumed) && resumed.direct_successor())
    ) &&
    self.scope is Some(scope) &&
    self.entry is Some(entry) &&
    self.prepared is Some(prepared) &&
    self.admission is Some(admission) &&
    @model.model_call_entry_persistence_originals(entry, prepared, admission)
    is Some((_, 0, _, _, _, entry_scope)) &&
    physical_equal(scope, entry_scope) else {
    return Ok(())
  }
  if self.saved_preflight_evaluation_input(scope) is Some(_) {
    return Ok(())
  }
  self
  .seal_model_input_in_original_read(submitted)
  .map(input => self.captured_input = Some(Sealed(input)))
}

///|
fn NativeClientMockModelWork::prepare_evaluation_before_entry(
  self : Self,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  publication : (NativeClientSubmittedIntentRecord, NativeLocalPublisherBinding)?,
  model_issue : (NativeClientMockModelIssue) -> @local.LocalValuesExecutionIssue,
  operation_issue : (NativeLocalStoreOperationIssue) -> @local.LocalValuesExecutionIssue,
) -> Result[@local.LocalScheduledModelStep?, @local.LocalValuesExecutionIssue] {
  guard self.evaluation_preparation is Some(original) &&
    original.decision is None &&
    publication is Some((submitted, publisher)) &&
    self.prepared is Some(prepared) &&
    self.scope is Some(scope) &&
    self.entry is Some(entry) &&
    self.admission is Some(admission) &&
    @model.model_call_entry_persistence_originals(entry, prepared, admission)
    is Some((count, 0, _, _, _, entry_scope)) &&
    physical_equal(scope, entry_scope) &&
    count > 0 else {
    return Ok(None)
  }
  if self.saved_preflight_evaluation_input(scope) is Some(_) {
    return Ok(None)
  }
  let original_current = () => {
    !self.closing &&
    !self.closed &&
    !self.advancing &&
    self.needs_entry_persistence() &&
    self.entry is Some(current) &&
    physical_equal(current, entry) &&
    self.scope is Some(current_scope) &&
    physical_equal(current_scope, scope) &&
    @model.prepared_model_call_count(prepared) == Some(count) &&
    self.evaluation_scope_current(scope)
  }
  self.with_scheduled_model_original_read(
    operation,
    () => {
      if !original_current() {
        return Ok(None)
      }
      guard @host.client_infer_occurrence_target_name(self.graph.occurrence)
        is Some(target) &&
        @host.client_compiled_run_evaluation_policy_body(self.compiled)
        is Some((kind, policy_cid, wire)) else {
        return Ok(None)
      }
      let (run_id, definition, _) = @publication.model_invocation_scope_run(
        scope,
      )
      // Fund the one callback's slot objects and escaped scope before building
      // them. The physical originals remain borrowed from the prepared call set.
      let count64 = count.to_int64()
      let text_units = wire.length().to_int64() +
        run_id.length().to_int64() +
        target.length().to_int64() +
        original.configuration.destination.length().to_int64() +
        kind.length().to_int64()
      if self.capture.prepare_model_entry_construction(
          None,
          additional_controls=Some({
            record_headers: count64 + 8L,
            reference_slots: 3L * count64 + 24L,
            scalar_words: 2L,
            owned_utf16_units: 6L * text_units + 104L * count64 + 640L,
            owned_wire_bytes: 0L,
          }),
        )
        is Err(_) {
        original.decision = Some(RequiredUnavailable)
        return Ok(None)
      }
      let authority_scope_cid = @host.client_request_authority_scope_cid(
        self.request,
      )
      let audience : @host.ClientModelEvaluationAudience = {
        target,
        authority_scope_cid,
        policy_cid,
        destination: original.configuration.destination,
        max_bytes: original.configuration.max_bytes,
      }
      let calls : Array[Json] = []
      for i in 0..<count {
        guard @publication.model_invocation_scope_slot(scope, i)
          is Some((slot, _, _)) else {
          return Ok(None)
        }
        calls.push({ "modelCallSlotCid": slot })
      }
      let facts : Json = {
        "runId": run_id,
        "subject": {
          "runDefinitionCid": definition,
          "authorityScopeCid": authority_scope_cid,
        },
        "target": target,
        "destination": audience.destination,
        "purpose": "capture",
        "kind": "full",
        "policy": { "kind": kind, "cid": policy_cid, "wire": wire },
        "calls": calls,
        "maxCalls": count,
        "maxBytes": audience.max_bytes,
      }
      original.decision = Some(RequiredUnavailable)
      Ok(
        Some(
          @local.ModelAwaitIo(async fn() noraise {
            let allowed = (original.configuration.authorize)(facts)
            if !allowed {
              original.decision = Some(ReadDenied)
              return Ok(())
            }
            self.with_scheduled_model_original_read(
              operation,
              () => {
                if original_current() &&
                  @infer.prepare_client_model_evaluation_input(
                    prepared, audience,
                  )
                  is Some(evaluation) {
                  return self
                    .retain_original_evaluation_input(
                      store, submitted, publisher, scope, evaluation,
                    )
                    .map_err(issue => model_issue(Original(issue)))
                    .map(receipt => {
                      original.receipt = receipt
                      original.decision = Some(
                        model_evaluation_input_completion(receipt),
                      )
                    })
                }
                Ok(())
              },
              operation_issue,
            )
          }),
        ),
      )
    },
    operation_issue,
  )
}

///|
/// This optional write uses the same encrypted fixed-input holding and scope
/// locator as settlement. A locator alone never proves a settled Entry.
fn NativeClientMockModelWork::retain_original_evaluation_input(
  self : Self,
  store : @publication_store.Store,
  submitted : NativeClientSubmittedIntentRecord,
  publisher : NativeLocalPublisherBinding,
  scope : @publication.BoundModelInvocationScope,
  evaluation : @infer.ClientPreparedModelEvaluationInput,
) -> Result[@host.ClientModelCapturedInputReceipt?, NativeLocalAdoptionIssue] {
  let capture = self.capture
  let fund_physical = bytes => capture.fund_model_captured_input_store(bytes)
  guard self.active is Some(active) &&
    self.prepared is Some(prepared) &&
    self.seal_model_input_in_original_read(
      submitted,
      evaluation=Some(evaluation),
    )
    is Ok(input) else {
    return Ok(None)
  }
  let scope_cid = @publication.model_invocation_scope_cid(scope)
  capture.with_borrowed_journal_in_original_read(() => Ok(None), (
    host,
    _,
    operations,
    write,
  ) => {
    let reads = operations.reads
    let mut staged = false
    let committed = host.journal.with_model_clocked_write(
      Some(self.current_time),
      reads,
      _ => {
        guard self.needs_entry_persistence() &&
          self.evaluation_scope_current(scope) &&
          input.matches(active, prepared, submitted.intent) &&
          host.journal.retained(self.request, reads=Some(reads))
          is Ok(Some(record)) &&
          self.matches_model_call_journal_run(record) &&
          !record.cancellation_requested() &&
          submitted.owns_model_run(record) &&
          record.publication_binding == Some(publisher.store_binding) &&
          publisher.current_in_mode(true, reads=Some(reads)) else {
          return Err(AuthorizationDenied)
        }
        prepare_native_model_captured_input_scope_index(
          reads,
          input.receipt,
          scope_cid,
          fund_physical,
        ).bind(index => {
          // This key is optional here. A missing key must not mark the
          // original Read failed as it would for required replay custody.
          let key = match
            optional_model_evaluation_key(
              native_content_evidence_key(host, reads),
            ) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
          staged = true
          store
          .stage_model_captured_input_in_journal_write(
            write.rows,
            input.receipt,
            input.body,
            capture.crypto,
            key,
            fund_physical,
          )
          .map_err(issue => PublicationObservation(issue))
          .bind(_ => {
            apply_client_journal_mutation(host.database, index, operations)
            .map(_ => ())
            .map_err(issue => Physical(issue))
          })
        })
      },
    )
    if staged {
      match
        store.recover_model_evidence_before_journal_write(
          write.rows,
          fund_physical,
        ) {
        Ok(_) => ()
        Err(issue) => return Err(Journal(PublicationObservation(issue)))
      }
    }
    confirm_optional_model_evaluation_input(input.receipt, committed).map(receipt => {
      if receipt is Some(_) {
        self.captured_input = Some(Sealed(input))
      }
      receipt
    })
  })
}

///|
fn optional_model_evaluation_key(
  key : Result[Bytes, NativeLocalAdoptionIssue],
) -> Result[Bytes, NativeClientRunJournalIssue] {
  match key {
    Ok(value) => Ok(value)
    Err(Epoch(issue)) => Err(Epoch(issue))
    Err(_) => Err(CustodyLost)
  }
}

///|
fn confirm_optional_model_evaluation_input(
  input : @host.ClientModelCapturedInputReceipt,
  committed : Result[Unit, NativeClientRunJournalIssue],
) -> Result[@host.ClientModelCapturedInputReceipt?, NativeLocalAdoptionIssue] {
  match committed {
    Ok(_) => Ok(Some(input))
    Err(
      AuthorizationDenied
      | CapacityExceeded
      | CustodyLost
      | PublicationObservation(Database(CapacityExceeded)),
    ) => Ok(None)
    Err(issue) => Err(Journal(issue))
  }
}

///|
fn NativeClientMockModelWork::saved_preflight_evaluation_input(
  self : Self,
  scope : @publication.BoundModelInvocationScope,
) -> @host.ClientModelResumeInputOriginal? {
  guard self.resumption is Some(resumed) &&
    resumed.direct_successor() &&
    resumed.owner is SettledOwner(original) &&
    original.preflight_input is Some(input) &&
    @publication.model_invocation_scope_cid(input.scope) ==
    @publication.model_invocation_scope_cid(scope) else {
    return None
  }
  Some(input)
}

///|
fn NativeClientMockModelWork::saved_evaluation_input(
  self : Self,
  scope : @publication.BoundModelInvocationScope,
) -> @host.ClientSavedModelEvaluationInput? {
  match self.resumption.bind(resumed => resumed.input()) {
    Some(input) => input.evaluation
    None =>
      self
      .saved_preflight_evaluation_input(scope)
      .bind(input => input.evaluation)
  }
}

///|
pub fn NativeClientMockModelWork::original_evaluation_policy(
  self : Self,
  audience : @host.ClientModelEvaluationAudience,
) -> (Int32, @model.ModelUsageCompletion?) {
  if self.scope is Some(scope) &&
    self.saved_evaluation_input(scope) is Some(evidence) {
    if evidence.max_bytes_for(scope, audience) is Some(max_bytes) &&
      evidence.original_at(scope, audience, 0) is Some(_) {
      return (max_bytes, Some(Complete))
    }
    return (audience.max_bytes, Some(RequiredUnavailable))
  }
  (
    audience.max_bytes,
    self.evaluation_preparation.bind(preparation => preparation.decision),
  )
}

///|
fn model_evaluation_input_completion(
  receipt : @host.ClientModelCapturedInputReceipt?,
) -> @model.ModelUsageCompletion {
  if receipt is Some(_) {
    Complete
  } else {
    RequiredUnavailable
  }
}
