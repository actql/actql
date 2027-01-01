///|
/// Commit only after every original proof/response cell has confirmed. Keep
/// this original attempt sticky and the known COMMIT BEFORE returning Read;
/// a later current/return failure cannot erase that historical observation.
/// Existing/missing rows never grant an automatic save, resend or Model ACK.
pub fn NativeClientMockModelWork::commit_settlement_in_original_read(
  self : NativeClientMockModelWork,
) -> Result[Unit, NativeClientMockModelIssue] {
  self.commit_original_model_settlement(None)
}

///|
fn NativeClientMockModelWork::commit_original_model_settlement(
  self : Self,
  initial_input : NativeInitialModelSettlementInput?,
) -> Result[Unit, NativeClientMockModelIssue] {
  try {
    guard !self.closing &&
      !self.closed &&
      !self.advancing &&
      self.settlement is Some(saved) &&
      saved.store_complete &&
      saved.stored == saved.leaves.length() &&
      saved.store is Some(store) &&
      !saved.journal_attempted else {
      return Err(ForeignOriginal)
    }
    self.advancing = true
    defer {
      self.advancing = false
    }
    saved.journal_attempted = true
    mock_model_require(
      self.capture
      .with_original_model_settlement_journal((host, operations, borrowed) => {
        let (authority, device, inode) = match store.custody_location() {
          Ok(value) => value
          Err(issue) => return Err(Journal(PublicationObservation(issue)))
        }
        let binding = match
          installed_publication_binding(
            self.namespace_id,
            authority,
            device,
            inode,
          ) {
          Ok(value) => value
          Err(issue) => return Err(Journal(issue))
        }
        let entry = match
          read_client_journal_value(
            host.database,
            "client_model_call_originals",
            saved.attempt_cid,
            Some(operations.reads),
          ) {
          Ok(value) if value.revision == 0L => value
          Ok(_) | Err(@sqlite.NotFound) => return Err(Journal(CustodyLost))
          Err(issue) => return Err(Journal(Physical(issue)))
        }
        // Actual immutable strings plus closed punctuation/longest Int.
        // A canonical holding/semantic digest has exactly 71 ASCII units.
        let fixed = "{\"attempt_cid\":\"\",\"entry_digest\":\"\",\"request_scope_cid\":\"\",\"run_definition_cid\":\"\",\"scope_cid\":\"\",\"settled_at\":\"\",\"store_binding\":\"\",\"slot\":2147483647,\"evidence\":[],\"version\":\"actql-native-model-call-settlement-original/0.1\"}"
          .length()
          .to_int64()
        let mut units = saved.attempt_cid.length().to_int64() +
          71L +
          @host.client_request_scope_cid(self.request).length().to_int64() +
          @publication.publication_contract_identity(self.definition)
          .length()
          .to_int64() +
          saved.scope_cid.length().to_int64() +
          binding.length().to_int64()
        for original in saved.leaves {
          units += @publication.run_evidence_value_name(original)
            .length()
            .to_int64() +
            142L
        }
        // The observed UTC timestamp occupies 24 ASCII bytes.
        let syntax = fixed +
          24L +
          saved.leaves.length().to_int64() *
          "{\"cid\":\"\",\"holding_cid\":\"\",\"role\":\"\"},"
          .length()
          .to_int64()
        guard @execution.checked_preparation_add_product(syntax, units, 6L)
          is Some(bound) &&
          bound > 0L &&
          bound < 2147483519L &&
          bound <= self.capture.max_snapshot_bytes else {
          return Err(Journal(CapacityExceeded))
        }
        // Both the expected original Entry and new metadata remain live until
        // Read returns. Fund their combined writer/parse/byte geometry first.
        let dependency = match self.model_entry_dependency(saved.scope_cid) {
          Ok(value) => value
          Err(issue) => return Err(Journal(issue))
        }
        guard native_model_entry_dependency_geometry(dependency)
          is Some((_, nodes, depth)) else {
          return Err(Journal(CapacityExceeded))
        }
        match
          self.capture.prepare_model_entry_construction(
            Some(entry.body.length()),
            nodes~,
            depth~,
            additional=Some((bound.to_int(), 48, 4)),
          ) {
          Ok(_) => ()
          Err(issue) => return Err(issue)
        }
        let raw_policy = match self.entry_raw_policy() {
          Ok(value) => value
          Err(issue) => return Err(Journal(issue))
        }
        let expected_entry = match
          native_model_entry_body(
            self.request,
            self.definition,
            saved.slot,
            saved.call,
            saved.leaves[0],
            saved.leaves[3],
            entry.body.length(),
            dependency~,
            raw_policy~,
          ) {
          Ok(value) => value
          Err(issue) => return Err(Journal(issue))
        }
        if entry.body != expected_entry {
          return Err(Journal(CustodyLost))
        }
        let mut refused = None
        let mut holdings_staged = false
        let mut staging_entered = false
        let committed = host.journal.with_model_clocked_write(
          Some(self.current_time),
          operations.reads,
          settled_at => {
            guard settled_at is Some(at) &&
              @values.timestamp_epoch_milliseconds(at) is Some(_) else {
              return Err(CustodyLost)
            }
            let record = match
              host.journal.retained_for_run_observation(
                self.request,
                operations.reads,
              ) {
              Ok(Some(value)) => value
              Ok(None) => return Err(CustodyLost)
              Err(issue) => return Err(issue)
            }
            let owns_recorded = match self.resumption {
              Some(resumed) =>
                resumed.owner.owns_recorded_model_response(record, at)
              None => self.owns_initial_model_run(record)
            }
            if !self.matches_model_call_journal_run(record) ||
              !owns_recorded ||
              record.publication_binding != Some(binding) {
              return Err(ForeignRun)
            }
            if dependency is Some(_) {
              // The earlier reconstruction quoted this original body. Bind
              // its exact generation and bytes inside the same transaction
              // that records settlement, before changing the scope census.
              match
                read_native_saved_model_row(
                  operations.reads,
                  "client_model_call_originals",
                  saved.attempt_cid,
                  expected_entry.length().to_int64(),
                ) {
                Ok(current) if current == expected_entry => ()
                Ok(_) => return Err(CustodyLost)
                Err(issue) => return Err(issue)
              }
            }
            let usage = match
              read_client_journal_capacity(
                host.database,
                "client_model_call_originals",
                saved.scope_cid,
                operations,
              ) {
              Ok(value) => value
              Err(@sqlite.NotFound) => return Err(CustodyLost)
              Err(issue) => return Err(Physical(issue))
            }
            let recovered = self.resumption.bind(resumed => {
              resumed.inventory().map(prefix => prefix.inventory)
            })
            if @model.model_call_predecessor_rows(saved.slot, true, recovered) !=
              Some(usage.reserved_objects) {
              return Err(CustodyLost)
            }
            // Approval must already own this input before dispatch. Bind
            // that same receipt in its first settlement without replacing it.
            if saved.slot == 0 &&
              @host.prepared_client_has_checked_sources(self.compiled.owner) &&
              self.resumption
              is Some({ mode: ClaimedModel, owner: CheckpointOwner(claim), .. }) {
              let input = claim.original.input
              guard @publication.model_invocation_scope_cid(input.scope) ==
                saved.scope_cid &&
                input.receipt.run_definition_cid ==
                @publication.publication_contract_identity(record.definition) else {
                return Err(CustodyLost)
              }
              match
                read_native_model_captured_input_scope_index(
                  operations.reads.read_bounded,
                  input.receipt.run_definition_cid,
                  (bytes, nodes, depth) => {
                    fund_native_saved_model_parse(
                      operations.reads,
                      bytes,
                      nodes,
                      depth,
                    )
                  },
                ) {
                Ok(Some((_, locations))) if locations.any(location => {
                    location.scope_cid == saved.scope_cid &&
                    location.input_cid == input.receipt.cid
                  }) => ()
                Ok(_) => return Err(CustodyLost)
                Err(issue) => return Err(issue)
              }
            }
            match self.verify_original_model_source_receipts(record) {
              Ok(_) => ()
              Err(issue) => return Err(issue)
            }
            // Retain the invocation inventory with its first settlement.
            // A later Read can authenticate the saved prefix even if no
            // subsequent slot ever enters. Whole inputs follow that same cut.
            if initial_input is Some(original) &&
              (
                self.resumption is None ||
                (self.resumption is Some(resumed) && resumed.direct_successor())
              ) &&
              saved.slot == 0 &&
              !record.cancellation_requested() &&
              self.initial_settlement_input_current(
                original.authority,
                host,
                record,
                store,
                operations.reads,
              ) {
              guard borrowed is Some(write) else { return Err(CustodyLost) }
              staging_entered = true
              match
                self.stage_initial_model_settlement_input(
                  host,
                  operations,
                  write,
                  store,
                  record,
                  original.submitted,
                  saved.scope_cid,
                ) {
                Ok(_) => holdings_staged = true
                Err(PublicationObservation(Database(CapacityExceeded)) as issue) => {
                  refused = Some(InputCapacity)
                  return Err(issue)
                }
                Err(issue) => return Err(issue)
              }
            }
            let body = match
              @model.encode_model_call_settlement_index(
                self.request,
                self.definition,
                saved.slot,
                saved.scope_cid,
                saved.slot_cid,
                saved.attempt_cid,
                authority,
                binding,
                "sha256:" + @sha.hex(entry.body),
                saved.leaves,
                bound.to_int(),
                settled_at=Some(at),
              ) {
              Ok(value) => value
              Err(@model.ForeignOriginal) => return Err(ForeignRun)
              Err(@model.Limit) => {
                refused = Some(SettlementIndexCapacity)
                return Err(CapacityExceeded)
              }
              Err(@model.Encoding) => return Err(Encoding)
            }
            match
              grow_client_journal_key_capacity(
                host.database,
                "client_model_call_originals",
                saved.scope_cid,
                usage,
                body.length().to_int64(),
                1L,
                self.capture.max_snapshot_bytes,
                saved.count.to_int64() * 2L,
                operations,
              ) {
              Ok(_) => ()
              Err(@sqlite.CapacityExceeded) => {
                refused = Some(SettlementIndexCapacity)
                return Err(CapacityExceeded)
              }
              Err(issue) => return Err(Physical(issue))
            }
            insert_client_journal_value(
              host.database,
              "client_model_call_settlements",
              saved.attempt_cid,
              body,
              operations,
            )
            .map(_ => ())
            .map_err(issue => {
              if issue is @sqlite.CapacityExceeded {
                refused = Some(SettlementIndexCapacity)
                return CapacityExceeded
              }
              if issue is @sqlite.Physical(_) &&
                holdings_staged &&
                self.resumption is None &&
                saved.slot == 0 &&
                record.initial_compute_started() &&
                !@host.prepared_client_has_checked_sources(self.compiled.owner) {
                if @model.model_call_settlement_failure_raw(saved.original)
                  is Some(_) {
                  refused = Some(RefusedOverrun)
                }
              }
              Physical(issue)
            })
          },
        )
        match committed {
          Ok(_) => {
            saved.journal_recorded = true
            // The exact acknowledged bundle outlives this settlement only
            // for an opted-in full disclosure with its own retained funding.
            if self.full_evaluation &&
              self.evidence_slots is Some(_) &&
              !saved.wire.is_empty() &&
              self.capture.prepare_model_entry_construction(
                None,
                retain_output=true,
                additional_controls=Some({
                  record_headers: 1L,
                  reference_slots: 2L,
                  scalar_words: 0L,
                  owned_utf16_units: saved.wire.length().to_int64(),
                  owned_wire_bytes: 0L,
                }),
              )
              is Ok(_) {
              saved.evaluation_wire = Some(saved.wire)
            }
            if self.capture.installed_run_observation() is Some(observer) &&
              (
                @model.model_call_settlement_success_raw(saved.original)
                is Some(_) ||
                @model.model_call_settlement_failure_raw(saved.original)
                is Some(_)
              ) {
              (observer.emit)(
                {
                  namespace_id: self.namespace_id,
                  authority_scope_cid: @host.client_request_authority_scope_cid(
                    self.request,
                  ),
                  definition_cid: @publication.publication_contract_identity(
                    self.definition,
                  ),
                },
                ObservedModelResponse(saved.attempt_cid),
              )
            }
            if holdings_staged && borrowed is Some(write) {
              return store
                .recover_model_evidence_before_journal_write(write.rows, bytes => {
                  self.capture.fund_model_captured_input_store(bytes)
                })
                .map(_ => ())
                .map_err(issue => Journal(PublicationObservation(issue)))
            }
            Ok(())
          }
          // Only the original mutation error survives a confirmed rollback.
          // An uncertain COMMIT or failed ROLLBACK returns JournalStepFailed.
          Err(issue) => {
            let confirmed = confirmed_model_settlement_refusal(refused, issue)
            if confirmed is Some(InputCapacity | SettlementIndexCapacity) &&
              staging_entered &&
              borrowed is Some(write) {
              match
                store.recover_model_evidence_before_journal_write(write.rows, bytes => {
                  self.capture.fund_model_captured_input_store(bytes)
                }) {
                Ok(_) => ()
                Err(cleanup) =>
                  return Err(Journal(PublicationObservation(cleanup)))
              }
            }
            saved.refusal = confirmed.map(reason => {
              (reason, @sha.hex(entry.body))
            })
            Err(Journal(issue))
          }
        }
      })
      .map_err(issue => NativeClientMockModelIssue::Original(issue)),
    )
    Ok(())
  } catch {
    NativeMockModelStop(issue) => Err(issue)
  }
}

///|
priv struct NativeInitialModelSettlementInput {
  submitted : NativeClientSubmittedIntentRecord
  authority : NativeInitialModelSettlementAuthority
}

///|
priv enum NativeInitialModelSettlementAuthority {
  ModelPublisher(NativeLocalPublisherBinding)
  EffectFirstStart(NativeInitialEffectSettlementAuthority)
}

///|
priv struct NativeInitialEffectSettlementAuthority {
  work : NativeLocalFileEffectWork
  start : NativeClientWorkFirstStart
  policy : NativeLocalRunPolicyBinding
}

///|
fn NativeClientMockModelWork::initial_settlement_input_current(
  self : Self,
  authority : NativeInitialModelSettlementAuthority,
  host : NativeLocalHostConnection,
  record : NativeClientRunRecord,
  store : @publication_store.Store,
  reads : NativeClientJournalReadAccess,
) -> Bool {
  match authority {
    ModelPublisher(publisher) =>
      physical_equal(publisher.store, store) &&
      publisher.current_in_mode(true, reads=Some(reads))
    EffectFirstStart(original) => {
      let start = original.start
      let policy = original.policy
      guard self.resumption is None &&
        start.request == self.request &&
        original.work.source_start is Some(current_start) &&
        physical_equal(current_start, start) &&
        physical_equal(original.work.first.definition, self.definition) &&
        record.effect_material_originals is Some(_) &&
        record.checkpoint is None &&
        (
          start.origin is FirstPhysicalStart(_, _) ||
          start.recorded_source_handoff()
        ) &&
        physical_equal(start.journal, host.journal) &&
        start.request == record.request &&
        start.definition_cid ==
        @publication.publication_contract_identity(record.definition) &&
        start.owns_execution(record) &&
        original.work.read_lifetime.is_live() else {
        return false
      }
      self.capture.original_publication_submit_authority(
        host,
        policy.principal,
        policy.connection,
        record.request,
        policy.configured_https_write().map(pair => pair.1),
      )
      is Ok(current) &&
      current.current_for(host.journal, record.request)
    }
  }
}

///|
// The original receiving Task wrote the receipt and its body atomically.
// Settlement reuses the Run observed in its own fenced Write.
fn NativeClientMockModelWork::verify_original_model_source_receipts(
  self : Self,
  record : NativeClientRunRecord,
) -> Result[Unit, NativeClientRunJournalIssue] {
  guard @host.client_infer_occurrence_source_receipts(self.graph.occurrence)
    is Ok(required) else {
    return Err(CustodyLost)
  }
  self.verify_original_source_receipts(record, required)
}

///|
fn NativeClientMockModelWork::verify_original_source_receipts(
  self : Self,
  record : NativeClientRunRecord,
  required : @set.Set[@strategy_view.SourceOccurrenceAddress],
) -> Result[Unit, NativeClientRunJournalIssue] {
  guard record.source_progress is Some(wire) else { return Err(CustodyLost) }
  let (fund_read, _) = self.capture.original_model_resume_read_funding()
  let mut funding_issue = None
  let decoded = @host.read_client_run_source_progress_from_graph(
    wire,
    @host.prepared_client_graph(self.compiled.owner),
    @host.CLIENT_RUN_JOURNAL_BODY_BYTES,
    @host.CLIENT_RUN_JOURNAL_BODY_BYTES,
    (bytes, nodes, depth) => {
      match fund_read(bytes, nodes, depth) {
        Ok(_) => true
        Err(issue) => {
          funding_issue = Some(issue)
          false
        }
      }
    },
  )
  match decoded {
    Ok(progress) =>
      progress.verify_receipts(required).map_err(native_source_progress_issue)
    Err(issue) =>
      Err(
        funding_issue.unwrap_or_else(() => native_source_progress_issue(issue)),
      )
  }
}

///|
fn[T] NativeLocalJournalCapture::with_original_model_settlement_journal(
  self : Self,
  commit : (
    NativeLocalHostConnection,
    NativeClientJournalOperationAccess,
    NativeClientBorrowedJournalWrite?,
  ) -> Result[T, NativeLocalAdoptionIssue],
) -> Result[T, NativeLocalAdoptionIssue] {
  self.with_original_journal_loan((host, queries, write) => {
    self
    .current_original_adoption_material(host, queries)
    .bind(_ => commit(host, queries.operation_access(), write))
  })
}

///|
/// A completed empty Work supplies no Entry or settlement to carry its
/// fixed input. Retain the proved zero-slot scope on the original Write.
fn NativeClientMockModelWork::retain_empty_model_input_in_original_read(
  self : Self,
  store : @publication_store.Store,
  submitted : NativeClientSubmittedIntentRecord,
  publisher : NativeLocalPublisherBinding,
) -> Result[Unit, NativeClientMockModelIssue] {
  guard self.scope is Some(scope) && physical_equal(publisher.store, store) else {
    return Err(ForeignOriginal)
  }
  let fixed = match self.seal_model_input_in_original_read(submitted) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  self.captured_input = Some(Sealed(fixed))
  let scope_cid = @publication.model_invocation_scope_cid(scope)
  let boundary = @publication.model_invocation_scope_boundary(scope)
  self.capture
  .with_borrowed_journal_in_original_read(() => Err(Journal(CustodyLost)), (
    host,
    material,
    operations,
    write,
  ) => {
    let reads = operations.reads
    host.journal
    .with_model_clocked_write(Some(self.current_time), reads, observed_at => {
      let record = match
        host.journal.retained_for_run_observation(self.request, reads) {
        Ok(Some(record)) => record
        Ok(None) => return Err(CustodyLost)
        Err(issue) => return Err(issue)
      }
      guard self.matches_model_call_journal_run(
          record,
          empty_completion_at=observed_at,
        ) &&
        !record.cancellation_requested() &&
        record.publication_binding == Some(publisher.store_binding) &&
        publisher.current_in_mode(true, reads=Some(reads)) &&
        self.current_model_execution_account(host, material) is Ok(account) &&
        account.account_id() == boundary.account_id &&
        account.configuration_cid() == boundary.configuration_cid &&
        @authorization.evaluate_account(account, {
          principal: boundary.principal,
          connection: boundary.connection,
          resource: boundary.resource,
          operation: "infer",
        })
        is Allow(entry) &&
        entry == boundary.entry_id else {
        return Err(AuthorizationDenied)
      }
      match self.verify_original_model_source_receipts(record) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
      self.stage_initial_model_settlement_input(
        host,
        operations,
        write,
        store,
        record,
        submitted,
        scope_cid,
        completed_empty=true,
      )
    })
    .map_err(issue => NativeLocalAdoptionIssue::Journal(issue))
    .bind(_ => {
      store
      .recover_model_evidence_before_journal_write(write.rows, bytes => {
        self.capture.fund_model_captured_input_store(bytes)
      })
      .map_err(issue => Journal(PublicationObservation(issue)))
    })
  })
  .map_err(issue => Original(issue))
}

///|
/// Retain the exact captured Model input in the
/// original settlement Write with the Run-keyed scope location.
fn NativeClientMockModelWork::stage_initial_model_settlement_input(
  self : Self,
  host : NativeLocalHostConnection,
  operations : NativeClientJournalOperationAccess,
  write : NativeClientBorrowedJournalWrite,
  store : @publication_store.Store,
  record : NativeClientRunRecord,
  submitted : NativeClientSubmittedIntentRecord,
  scope_cid : String,
  completed_empty~ : Bool = false,
) -> Result[Unit, NativeClientRunJournalIssue] {
  guard submitted.owns_model_run(record) &&
    self.active is Some(active) &&
    self.prepared is Some(prepared) &&
    self.scope is Some(scope) &&
    @publication.model_invocation_scope_cid(scope) == scope_cid &&
    (
      !completed_empty ||
      @publication.model_invocation_scope_slot_count(scope) == 0
    ) else {
    return Err(CustodyLost)
  }
  let fund = (bytes, nodes, depth) => {
    self.capture.prepare_model_entry_construction(
      Some(bytes),
      nodes~,
      depth~,
      retain_output=true,
    )
    is Ok(_)
  }
  let fund_physical = bytes => {
    self.capture.fund_model_captured_input_store(bytes)
  }
  let reads = operations.reads
  let saved_preflight = match
    self.evaluation_preparation.bind(original => original.receipt) {
    Some(receipt) => Some(receipt)
    None =>
      self.saved_preflight_evaluation_input(scope).map(input => input.receipt)
  }
  let (receipt, staged_input) = if !completed_empty &&
    saved_preflight is Some(receipt) {
    let definition = @publication.publication_contract_identity(
      record.definition,
    )
    guard receipt.run_definition_cid == definition else {
      return Err(CustodyLost)
    }
    match
      read_native_model_captured_input_scope_index(
        reads.read_bounded,
        definition,
        (bytes, nodes, depth) => {
          if fund(bytes, nodes, depth) {
            Ok(())
          } else {
            Err(CapacityExceeded)
          }
        },
      ) {
      Ok(Some((_, locations))) if locations.any(location => {
          location.scope_cid == scope_cid && location.input_cid == receipt.cid
        }) => ()
      Ok(_) => return Err(CustodyLost)
      Err(issue) => return Err(issue)
    }
    (receipt, None)
  } else {
    guard self.captured_input is Some(Sealed(input)) &&
      input.matches(active, prepared, submitted.intent) else {
      return Err(CustodyLost)
    }
    let index = match
      prepare_native_model_captured_input_scope_index(
        reads,
        input.receipt,
        scope_cid,
        fund_physical,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    (input.receipt, Some((input.body, index)))
  }
  self.capture
  .read_saved_model_evidence_key(host, reads)
  .bind(key => {
    let staged = match staged_input {
      Some((body, _)) =>
        store
        .stage_model_captured_input_in_journal_write(
          write.rows,
          receipt,
          body,
          self.capture.crypto,
          key,
          fund_physical,
        )
        .map(_ => ())
        .map_err(issue => {
          NativeClientRunJournalIssue::PublicationObservation(issue)
        })
      None => Ok(())
    }
    staged
    .bind(_ => {
      match staged_input {
        Some((_, index)) =>
          apply_client_journal_mutation(host.database, index, operations)
          .map(_ => ())
          .map_err(issue => Physical(issue))
        None => Ok(())
      }
    })
    .bind(_ => {
      if !completed_empty {
        return Ok(())
      }
      let target = empty_model_scope_completion_key(receipt, scope_cid)
      let body = @utf8.encode(receipt.cid)
      guard fund_physical(body.length().to_int64()) else {
        return Err(CapacityExceeded)
      }
      insert_client_journal_value(
        host.database,
        target.namespace_name,
        target.key,
        body,
        operations,
      )
      .map(_ => ())
      .map_err(issue => Physical(issue))
    })
  })
}

///|
/// Only back in the SAME original Model frame, after actual Store confirmation
/// and known original Journal COMMIT. Neither a CID, caller flag, terminal Run
/// state nor physical process exit can supply this acknowledgement.
pub fn NativeClientMockModelWork::acknowledge_saved_settlement(
  self : NativeClientMockModelWork,
) -> Result[Unit, NativeClientMockModelIssue] {
  try {
    guard !self.closed &&
      !self.advancing &&
      self.settlement is Some(saved) &&
      saved.store_complete &&
      saved.journal_recorded else {
      return Err(ForeignOriginal)
    }
    self.advancing = true
    defer {
      self.advancing = false
    }
    if saved.exporter is Some(exporter) {
      let retired = mock_model_require(
        @model.cleanup_model_capture_export(exporter).map_err(issue => {
          NativeClientMockModelIssue::Capture(issue)
        }),
      )
      if !retired {
        return Err(CleanupPending)
      }
      saved.exporter = None
    }
    let retain = !self.closing &&
      self.provider_role is PortableHttp(_) &&
      @model.model_call_settlement_retains_strict_failure(saved.original)
    let acknowledged_call = if !self.closing &&
      // An immediate Run may be cancelled after any saved prefix. The
      // stop observer checks this exact Entry and every entered Call's ACK.
      (
        self.resumption is None ||
        saved.count == 1 ||
        self.claimed_model_resume() is Some(_)
      ) &&
      @model.model_call_settlement_success_raw(saved.original) is Some(_) &&
      self.provider_role is PortableHttp(http) &&
      http.cooperative_calls.get(saved.slot) is Some(call) {
      call
    } else {
      None
    }
    if !@model.acknowledge_model_call_settlement(saved.original) {
      return Err(ForeignOriginal)
    }
    if self.evidence_slots is Some(slots) &&
      !self.closing &&
      saved.leaves.last() is Some(bundle) &&
      @publication.run_evidence_value_name(bundle) == "model_capture_bundle" &&
      @publication.run_evidence_value_wire_usage(bundle) is Some(geometry) {
      slots.push({
        index: saved.slot,
        slot: saved.slot_cid,
        attempt: saved.attempt_cid,
        bundle: @publication.run_evidence_value_identity(bundle),
        wire: saved.evaluation_wire,
        geometry,
      })
    }
    self.acknowledged_http_call = acknowledged_call
    if retain {
      saved.store_phase = ModelStoreAcknowledged
    } else {
      self.settlement = None
    }
    Ok(())
  } catch {
    NativeMockModelStop(issue) => Err(issue)
  }
}

///|
fn confirmed_model_settlement_refusal(
  selected : NativeModelSettlementRefusalReason?,
  returned : NativeClientRunJournalIssue,
) -> NativeModelSettlementRefusalReason? {
  match (selected, returned) {
    (Some(InputCapacity), PublicationObservation(Database(CapacityExceeded)))
    | (Some(SettlementIndexCapacity), CapacityExceeded)
    | (Some(RefusedOverrun), Physical(_)) => selected
    _ => None
  }
}
