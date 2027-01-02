///|
// Only the current saved RunRead lends the original Store, epoch key and
// Journal transaction. The roles below are encrypted evidence metadata.
fn NativeLocalJournalCapture::restore_saved_model_failure_in_snapshot(
  self : NativeLocalJournalCapture,
  authority : NativeLocalPolicyAuthority,
  run : NativeClientRunRecord,
  store : @publication_store.Store,
  namespace_id : String,
  operation : NativeLocalStoreOperation,
  locator : (String, String),
  operations : NativeClientJournalOperationAccess,
) -> Result[@publication.BoundModelHttpFailure, NativeClientRunJournalIssue] {
  let host = authority.host
  let reads = operations.reads
  let entry = operations.publication_read
  guard authority.purpose is ReadRunMaterials &&
    authority.capture is Some(capture) &&
    physical_equal(capture, self) &&
    physical_equal(operation.receiver.capture, self) &&
    operation.receiver.domain is StoreRunObservationDomain &&
    operation.sqlite_original() is Ok(bridge) &&
    store.matches_original_operation(bridge) &&
    self.original_resources is Some(resources) &&
    !namespace_id.is_empty() else {
    return Err(ForeignRun)
  }
  match require_saved_model_read_current(authority, run, store, entry) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let (binding, store_authority) = match
    prepare_saved_model_store_binding(
      store,
      namespace_id,
      reads,
      resources.read,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let key = match self.read_saved_model_evidence_key(host, reads) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let (original, leaves) = match
    with_saved_model_read(store, entry, read => {
      let current = () => {
        require_entered_model_read_current(authority, run, read)
      }
      let selection = if run.checkpoint is None {
        SavedFailure(locator.0, locator.1)
      } else {
        ApprovedFailure(locator.0, locator.1, scope_cid => {
          self.read_saved_failure_scope(
            run, scope_cid, read, key, reads, current,
          )
        })
      }
      let original = match
        read_native_model_settlement_in_snapshot(
          run,
          binding,
          store_authority,
          selection,
          self.max_snapshot_bytes,
          reads,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      self
      .read_saved_model_leaves(
        resources,
        read,
        run.definition,
        original,
        key,
        reads,
        current,
      )
      .map(leaves => (original, leaves))
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let slot = match
    @publication.bind_model_slot_capture(original.call, leaves[2]) {
    Ok(value) => value
    Err(_) => return Err(CustodyLost)
  }
  require_saved_model_read_current(authority, run, store, entry).bind(_ => {
    @publication.bind_retained_model_http_failure(
      run.definition,
      original.scope_cid,
      store_authority,
      locator,
      slot,
      original.attempt,
      leaves[0],
      leaves[1],
      original.authority,
      leaves[3],
    ).map_err(_ => CustodyLost)
  })
}

///|
// The retained input supplies the original Scope for Entry verification.
// A terminal observation cannot reopen the approval or its transport.
fn NativeLocalJournalCapture::read_saved_failure_scope(
  self : Self,
  run : NativeClientRunRecord,
  scope_cid : String,
  read : @publication_store.NativePublicationRead,
  key : Bytes,
  reads : NativeClientJournalReadAccess,
  current : () -> Result[Unit, NativeClientRunJournalIssue],
) -> Result[@publication.BoundModelInvocationScope, NativeClientRunJournalIssue] {
  let definition_cid = @publication.publication_contract_identity(
    run.definition,
  )
  guard @publication.run_definition_run_id(run.definition) is Ok(run_id) else {
    return Err(CustodyLost)
  }
  current()
  .bind(_ => {
    read_native_model_captured_input_scope_index(
      reads.read_bounded,
      definition_cid,
      (bytes, nodes, depth) => {
        fund_native_saved_model_parse(reads, bytes, nodes, depth)
      },
    )
  })
  .bind(index => {
    guard index is Some((_, locations)) &&
      locations.iter().find_first(location => location.scope_cid == scope_cid)
      is Some(location) else {
      return Err(CustodyLost)
    }
    let receipt = @host.client_model_captured_input_receipt_from_cid(
      run_id,
      definition_cid,
      location.input_cid,
    )
    current()
    .bind(_ => {
      read
      .read_model_captured_input(receipt, self.crypto, key, bytes => {
        self.fund_model_captured_input_store(bytes)
      })
      .map_err(issue => PublicationObservation(issue))
    })
    .bind(bytes => {
      fund_native_saved_model_parse(
        reads,
        bytes.length(),
        bytes.length().min(100000),
        64,
      )
      .bind(_ => current())
      .bind(_ => {
        @host.read_client_captured_model_input_scope(bytes, scope_cid, receipt).map_err(_ => {
            CustodyLost
          },
        )
      })
    })
  })
}

///|
fn prepare_saved_model_store_binding(
  store : @publication_store.Store,
  namespace_id : String,
  reads : NativeClientJournalReadAccess,
  original_read : @arena.InstalledArenaOriginalRead,
) -> Result[(String, String), NativeClientRunJournalIssue] {
  let (store_authority, device, inode) = match store.custody_location() {
    Ok(value) => value
    Err(issue) => return Err(PublicationObservation(issue))
  }
  let (bytes, nodes, depth) = native_private_evidence_read_codec_limits
  guard journal_row_construction_working(bytes, nodes, depth)
    is Some((retained, working, block)) &&
    original_read.physical_copy_buffer_extent(32L) is Some(key_extent) else {
    return Err(CapacityExceeded)
  }
  match
    fund_native_saved_model_construction(
      reads,
      retained + Int64::max(32L, key_extent),
      working + Int64::max(32L, key_extent),
      Int64::max(block, key_extent),
    ) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  installed_publication_binding(namespace_id, store_authority, device, inode).map(binding => {
      (binding, store_authority)
    },
  )
}

///|
fn NativeLocalJournalCapture::read_saved_model_evidence_key(
  self : Self,
  host : NativeLocalHostConnection,
  reads : NativeClientJournalReadAccess,
) -> Result[Bytes, NativeClientRunJournalIssue] {
  match native_content_evidence_key(host, reads) {
    Ok(value) => Ok(value)
    Err(Epoch(issue)) => Err(Epoch(issue))
    Err(issue) => {
      if self.read_operation_issue is None {
        self.read_operation_issue = Some(issue)
      }
      Err(CustodyLost)
    }
  }
}

///|
fn NativeLocalJournalCapture::read_saved_model_store_leaf(
  self : Self,
  resources : NativeLocalJournalOriginalResources,
  read : @publication_store.NativePublicationRead,
  definition : @publication.PublicationContract,
  original : NativeSavedModelSettlement,
  role : @publication_store.ModelSettlementReadRole,
  cid : String,
  key : Bytes,
) -> Result[String, NativeClientRunJournalIssue] {
  let attempt_cid = @publication.run_evidence_value_identity(original.attempt)
  let (point, layout) = match
    read.model_settlement_restore_construction(
      definition,
      original.scope_cid,
      original.slot_cid,
      attempt_cid,
      role,
      cid,
    ) {
    Err(issue) => return Err(PublicationObservation(issue))
    Ok(value) => value
  }
  self
  .fund_saved_model_store_read(resources, layout, retained=true)
  .bind(_ => {
    read
    .read_original_wire(point, self.crypto, key)
    .map_err(issue => PublicationObservation(issue))
  })
}

///|
fn NativeLocalJournalCapture::read_saved_model_leaves(
  self : Self,
  resources : NativeLocalJournalOriginalResources,
  read : @publication_store.NativePublicationRead,
  definition : @publication.PublicationContract,
  original : NativeSavedModelSettlement,
  key : Bytes,
  reads : NativeClientJournalReadAccess,
  current : () -> Result[Unit, NativeClientRunJournalIssue],
) -> Result[Array[@publication.RunEvidenceValue], NativeClientRunJournalIssue] {
  let targets : Array[
    (@publication_store.ModelSettlementReadRole, String, String),
  ] = [
    (Accounting, "model_attempt_accounting", original.accounting_cid),
    (Outcome, "model_attempt_outcome", original.outcome_cid),
    (Capture, "model_slot_capture", original.capture_cid),
  ]
  if original.success is Some(success) {
    targets.push(
      (Invocation, "model_invocation_evidence", success.observation_cid),
    )
  }
  if original.raw_cid is Some(raw) {
    targets.push((RawDescriptor, "model_raw_response", raw))
  }
  let leaves = []
  for (role, kind, cid) in targets {
    if current() is Err(issue) {
      return Err(issue)
    }
    let (nodes, depth) = match role {
      Invocation => (1024, 16)
      _ => (256, 8)
    }
    match
      self
      .read_saved_model_store_leaf(
        resources, read, definition, original, role, cid, key,
      )
      .bind(wire => {
        admit_native_saved_model_leaf(reads, wire, kind, nodes~, depth~)
      }) {
      Ok(value) if @publication.run_evidence_value_identity(value) == cid => {
        native_timing_count(61)
        leaves.push(value)
      }
      Ok(_) => return Err(CustodyLost)
      Err(issue) => return Err(issue)
    }
  }
  Ok(leaves)
}

///|
// The owner returns the Store before exposing any verified model material.
// Keep Store failures as the primary cause if that return is itself refused.
fn[T] with_saved_model_read(
  store : @publication_store.Store,
  entry : @publication_store.NativePublicationReadEntry,
  run : (@publication_store.NativePublicationRead) -> Result[
    T,
    NativeClientRunJournalIssue,
  ],
) -> Result[T, NativeClientRunJournalIssue] {
  entry
  .with_read(store, read => {
    native_timing_count(60)
    match run(read) {
      Err(PublicationObservation(issue)) => Err(issue)
      value => Ok(value)
    }
  })
  .map_err(issue => PublicationObservation(issue))
  .bind(result => result)
}

///|
fn require_entered_model_read_current(
  authority : NativeLocalPolicyAuthority,
  run : NativeClientRunRecord,
  read : @publication_store.NativePublicationRead,
) -> Result[Unit, NativeClientRunJournalIssue] {
  if !authority.current_for(authority.host.journal, run.request) {
    return Err(AuthorizationDenied)
  }
  read.retained_data_current().map_err(issue => PublicationObservation(issue))
}

///|
fn NativeLocalJournalCapture::fund_saved_model_store_read(
  self : Self,
  resources : NativeLocalJournalOriginalResources,
  layout : @publication_store.PrivateEvidenceCustodyConstruction,
  retained~ : Bool,
) -> Result[Unit, NativeClientRunJournalIssue] {
  match
    self.prepare_private_store_layouts_construction(
      1,
      _ => Some(layout),
      additional_retained=resources.metadata_retained(),
    ) {
    Ok(quoted) => {
      if retained {
        resources.retain_metadata_total(quoted)
      }
      Ok(())
    }
    Err(Original(issue)) => {
      if self.read_operation_issue is None {
        self.read_operation_issue = Some(issue)
      }
      Err(CapacityExceeded)
    }
    Err(_) => Err(CapacityExceeded)
  }
}

///|
fn require_saved_model_read_current(
  authority : NativeLocalPolicyAuthority,
  run : NativeClientRunRecord,
  store : @publication_store.Store,
  entry : @publication_store.NativePublicationReadEntry,
) -> Result[Unit, NativeClientRunJournalIssue] {
  if !authority.current_for(authority.host.journal, run.request) {
    return Err(AuthorizationDenied)
  }
  entry
  .retained_data_current(store)
  .map_err(issue => PublicationObservation(issue))
}

///|
type NativeCompletedModelDependencySlot = (Int32, String, String?, String)

///|
/// One completed producer's authenticated durable references. Multiple
/// receiving ports may borrow this observation. It grants no dispatch.
priv struct NativeCompletedModelDependencyOriginal {
  producer : NativeClientMockModelWork
  held : @infer.OutputUse
  scope : @publication.BoundModelInvocationScope
  slots : Array[NativeCompletedModelDependencySlot]
  raw_read : @host.ClientModelRawCaptureRead?
  mut classification : @environment.DataClassification?
}

///|
fn native_completed_model_dependency_capacity(count : Int32) -> (Int64, Int64)? {
  let count = count.to_int64()
  guard count > 0L &&
    @execution.preparation_array_representation(1L, count, true) is Some(array) &&
    @execution.preparation_representation_cost({
      ..array,
      record_headers: array.record_headers + 4L * count + 6L,
      reference_slots: array.reference_slots + 3L * count + 13L,
      scalar_words: array.scalar_words + count + 4L,
      owned_utf16_units: 71L * (3L * count + 1L),
    })
    is Some(bytes) else {
    return None
  }
  @resources.managed_text_reference_placement(71L, reference_slots=count).map(block => {
    (bytes, Int64::max(block, @resources.managed_record_placement(9L, 0L)))
  })
}

///|
/// The recovery owner fences the Read. A predecessor still needs its own
/// complete inventory and original Account decision.
fn NativeClientMockModelWork::dependency_recovery(
  self : Self,
) -> Result[(NativeModelWorkResumption, String)?, NativeClientMockModelIssue] {
  guard self.resumption is Some(resumed) else { return Ok(None) }
  let replay = resumed.completion_only()
  if resumed.owner is SettledOwner(_) && !replay {
    return Ok(None)
  }
  guard self.observation_time is Some(at) else { return Err(ForeignOriginal) }
  if resumed.mode is ClaimedModel &&
    resumed.owner is CheckpointOwner(_) &&
    self.resume_authorization is None {
    return Err(ForeignOriginal)
  }
  if replay {
    guard self.account is Some(account) else { return Err(ForeignOriginal) }
    match (resumed.mode, resumed.owner) {
      (SettledPredecessor(saved), owner) => {
        let preceding = match owner {
          CheckpointOwner(claim) => claim.original.preceding
          SettledOwner(completion) => completion.preceding
        }
        guard saved.provider_failure is None &&
          preceding.any(item => physical_equal(item, saved)) else {
          return Err(ForeignOriginal)
        }
      }
      (ClaimedModel, SettledOwner(initial)) =>
        if initial.saved.provider_failure is Some(_) {
          return Err(ForeignOriginal)
        }
      (ClaimedModel, CheckpointOwner(_)) => ()
      _ => return Err(ForeignOriginal)
    }
    if resumed.check_replay_account(account, at) is Err(issue) {
      return Err(Original(Journal(issue)))
    }
  } else if !(resumed.mode is ClaimedModel) {
    return Err(ForeignOriginal)
  }
  Ok(Some((resumed, at)))
}

///|
/// A completed producer may retain the exact admission derived from its
/// still-owned Checkpoint. This only matches the recorded authority; it
/// does not grant entry or stand in for the saved response's Raw policy.
fn NativeClientMockModelWork::completed_replay_transport_current(
  self : Self,
) -> Bool {
  guard self.resumption is Some(resumed) &&
    resumed.completion_only() &&
    self.provider_role is PortableHttp(http) &&
    http.output_used &&
    http.registration is None else {
    return false
  }
  match self.admission {
    None => true
    Some(admission) =>
      resumed.mode is ClaimedModel &&
      resumed.owner is CheckpointOwner(_) &&
      resumed.replay_recorded_approval() is Some(approval) &&
      self.active is Some(active) &&
      active.dispatch_admission is Some(original) &&
      physical_equal(original, admission) &&
      @infer.call_scope(active) is Some(scope) &&
      @host.client_infer_dispatch_matches_scope(admission, scope) &&
      @host.client_infer_dispatch_matches_run(
        admission,
        self.compiled,
        self.definition,
      ) &&
      @publication.run_evidence_value_identity(
        @host.client_infer_dispatch_authority(admission),
      ) ==
      approval.authority_cid
  }
}

///|
/// Authenticate all entered successful slots on this one completed Work.
/// Borrow the same Journal transaction and stored response evidence for every point.
/// The retained summary contains original references and no response bytes.
fn NativeClientMockModelWork::read_completed_model_dependency_in_original_read(
  self : Self,
  held : @infer.OutputUse,
  maximum_bundle_bytes : Int32,
  input : NativeModelDependencyInput,
  effect_store~ : @publication_store.Store? = None,
) -> Result[NativeCompletedModelDependencyOriginal, NativeClientMockModelIssue] {
  guard !self.closing &&
    !self.closed &&
    !self.advancing &&
    self.settlement is None &&
    self.active is Some(active) &&
    physical_equal(held.owner, active) &&
    self.scope is Some(scope) &&
    (match self.provider_role {
      PortableHttp(http) => Some(http.store)
      Mock(_) => effect_store
    })
    is Some(store) &&
    self.capture.original_resources is Some(resources) &&
    @infer.stopped_attempt_count(active) is Some(count) &&
    count > 0 &&
    count <= self._retained_limits.model.max_items &&
    maximum_bundle_bytes > 0 else {
    return Err(ForeignOriginal)
  }
  let replay = self.resumption is Some(resumed) && resumed.completion_only()
  let registration = match self.provider_role {
    PortableHttp(http) => {
      guard http.output_used else { return Err(ForeignOriginal) }
      if replay {
        guard self.completed_replay_transport_current() else {
          return Err(ForeignOriginal)
        }
        None
      } else {
        guard http.registration is Some(registration) &&
          self.admission is Some(dispatch) &&
          @host.client_model_raw_capture_matches(registration, dispatch, scope) else {
          return Err(ForeignOriginal)
        }
        Some(registration)
      }
    }
    Mock(profile) => {
      guard @environment.model_mock_profile_current(profile) else {
        return Err(ForeignOriginal)
      }
      None
    }
  }
  match self.observe_model_step_in_original_read(physical=false) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  self.advancing = true
  defer self.release_observed_step()
  let model = match
    self.completed_dependency_current(held, registration, input) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let (store_authority, device, inode) = match store.custody_location() {
    Ok(value) => value
    Err(issue) => return Err(Store(issue))
  }
  let binding = match
    installed_publication_binding(
      self.namespace_id,
      store_authority,
      device,
      inode,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Original(Journal(issue)))
  }
  guard native_completed_model_dependency_capacity(count)
    is Some((retained, block)) else {
    return Err(Original(ConfigurationLimit))
  }
  match
    self.capture.fund_model_http_material_in_original_read(retained, block) {
    Ok(_) => ()
    Err(issue) => return Err(Transport(issue))
  }
  let limits = @model.model_call_settlement_export_limits(
    Int32::min(maximum_bundle_bytes, 1048576),
    self._retained_limits.model.max_work,
  )
  let scope_cid = @publication.model_invocation_scope_cid(scope)
  let recovery = match self.dependency_recovery() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if replay && recovery is None {
    return Err(ForeignOriginal)
  }
  let origin = if replay && self.provider_role is PortableHttp(_) {
    guard @infer.call_scope(active) is Some(call) &&
      active.saved_call_scope is Some(saved) &&
      @host.client_model_raw_capture_origin(
        self.compiled,
        self.definition,
        call,
        saved,
        scope,
      )
      is Some(original) &&
      !self.closing &&
      !self.closed &&
      @infer.output(held) is Some(_) &&
      active.saved_call_scope is Some(current) &&
      physical_equal(current, saved) else {
      return Err(ForeignOriginal)
    }
    Some(original)
  } else {
    None
  }
  let mut raw_read : @host.ClientModelRawCaptureRead? = None
  if recovery is Some(_) {
    guard @infer.execution_stopped(active) &&
      !@infer.unknown_calls(active) &&
      count == @publication.model_invocation_scope_slot_count(scope) else {
      return Err(ForeignOriginal)
    }
  }
  let dependency = match self.model_entry_dependency(scope_cid) {
    Ok(value) => value
    Err(issue) => return Err(Original(Journal(issue)))
  }
  // Every verified value shares this producing Task's finite Work allowance.
  // The Store and Journal reads also retain their existing bounded arenas.
  let remaining = Ref(self._retained_limits.model.max_work)
  let slots : Array[NativeCompletedModelDependencySlot] = Array(capacity=count)
  self.capture
  .with_current_adoption_material_in_original_read((host, _, operations) => {
    let reads = operations.reads
    let (bytes, nodes, depth) = native_private_evidence_read_codec_limits
    guard journal_row_construction_working(bytes, nodes, depth)
      is Some((retained, working, block)) &&
      self.capture.original_resources is Some(original) &&
      original.read.physical_copy_buffer_extent(32L) is Some(key_extent) else {
      return Err(Journal(CapacityExceeded))
    }
    match
      fund_native_saved_model_construction(
        reads,
        retained + Int64::max(32L, key_extent),
        working + Int64::max(32L, key_extent),
        Int64::max(block, key_extent),
      ) {
      Ok(_) => ()
      Err(issue) => return Err(Journal(issue))
    }
    let key = match native_content_evidence_key(host, reads) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    host.journal
    .transaction_with_reads(
      () => {
        let run = match
          host.journal.retained_for_run_observation(self.request, reads) {
          Ok(Some(value)) => value
          Ok(None) => return Err(ForeignRun)
          Err(issue) => return Err(issue)
        }
        // Replay checks the recorded Run and complete Scope in the
        // settlement read below, without claiming a new Model Entry.
        guard !run.cancellation_requested() &&
          (replay || self.matches_model_call_journal_run(run)) else {
          return Err(ForeignRun)
        }
        for index in 0..<count {
          if remaining.val <= 0 {
            return Err(CapacityExceeded)
          }
          remaining.val -= 1
          guard @infer.stopped_attempt_slot(active, index) is Some(slot) &&
            @infer.attempt_evidence(active, slot) is Ok(evidence) &&
            @infer.invocation_evidence(active, slot) is Some(observation) else {
            return Err(CustodyLost)
          }
          let attempt = @model.model_attempt_identity(evidence)
          let attempt_cid = @publication.run_evidence_value_identity(attempt)
          let observation_cid = @publication.run_evidence_value_identity(
            observation,
          )
          let original = match
            host.journal.read_saved_model_settlement_locked(
              run,
              binding,
              store_authority,
              DependentSuccess(attempt_cid, {
                recovery,
                slot,
                scope_cid,
                observation_cid,
                dependency,
                require_raw: self.provider_role is PortableHttp(_),
              }),
              self.capture.max_snapshot_bytes,
              reads,
            ) {
            Ok(value) => value
            Err(issue) => return Err(issue)
          }
          if recovery is Some((resumed, _)) &&
            resumed.completion_only() &&
            !original.matches_predecessor_authority(
              resumed.replay_recorded_approval(),
            ) {
            return Err(CustodyLost)
          }
          let policy = if replay && self.provider_role is PortableHttp(http) {
            guard self.account is Some(account) &&
              self.observation_time is Some(at) &&
              origin is Some(source) else {
              return Err(CustodyLost)
            }
            let selected = match original.original_raw_policy(reads) {
              Ok(value) => value
              Err(issue) => return Err(issue)
            }
            let config = http.installation
            let raw = config.run_policy.raw
            guard @publication.bind_model_raw_capture_policy(
                selected,
                raw.retention,
                raw.metadata,
                raw.clock,
                raw.data,
              )
              is Ok(bound) else {
              return Err(CustodyLost)
            }
            let checked = match
              source.restore_read(
                bound,
                config.response,
                config.profile,
                config.provider.decision_probability(),
                account,
                at,
                store_authority,
                (
                  raw.available_until,
                  raw.delete_by,
                  raw.extension_ceiling_at,
                  raw.metadata_delete_by,
                ),
              ) {
              Ok(value) => value
              Err(Authorization(_)) | Err(Expired) =>
                return Err(AuthorizationDenied)
              Err(_) => return Err(CustodyLost)
            }
            // All Entries share a Scope and the installed expiry. The latest
            // original selection is the lower time bound for the entire set.
            raw_read = match raw_read {
              None => Some(checked)
              Some(first) => first.later_selection(checked)
            }
            if raw_read is None {
              return Err(CustodyLost)
            }
            Some(bound)
          } else {
            registration.map(@host.client_model_raw_capture_policy)
          }
          match
            self.verify_completed_dependency_store(
              resources, store, policy, scope, model, evidence, observation, original,
              slot, limits, key, operations, remaining,
            ) {
            Ok(value) => slots.push(value)
            Err(issue) => return Err(issue)
          }
        }
        host.journal.recheck_model_run_cut(self.request, reads)
      },
      reads=Some(reads),
    )
    .map_err(issue => Journal(issue))
  })
  .map_err(issue => NativeClientMockModelIssue::Original(issue))
  .bind(_ => {
    // Time and Account can change during the Store call. The same Work stays
    // guarded while the original observer refreshes both before delivery.
    // A settled predecessor can only observe its response. The active
    // Task owns the physical authorization, never this restored producer.
    self
    .observe_model_step_in_original_read(physical=!replay, under_advance=true)
    .bind(_ => self.completed_dependency_current(held, registration, input))
    .bind(_ => {
      if recovery is Some((original, _)) {
        match self.dependency_recovery() {
          Ok(Some((current, _))) if physical_equal(current, original) => ()
          Err(issue) => return Err(issue)
          _ => return Err(ForeignOriginal)
        }
      }
      guard self.scope is Some(current) &&
        physical_equal(current, scope) &&
        @infer.stopped_attempt_count(active) == Some(count) else {
        return Err(ForeignOriginal)
      }
      if replay && self.provider_role is PortableHttp(_) {
        guard raw_read is Some(read) &&
          self.account is Some(account) &&
          self.observation_time is Some(at) else {
          return Err(ForeignOriginal)
        }
        if read.check_at(account, at) is Err(issue) {
          return Err(Transport(RawPolicy(issue)))
        }
      }
      Ok({ producer: self, held, scope, slots, raw_read, classification: None, })
    })
  })
}

///|
fn NativeClientMockModelWork::completed_dependency_current(
  self : Self,
  held : @infer.OutputUse,
  registration : @host.ClientModelRawCaptureRegistration?,
  input : NativeModelDependencyInput,
) -> Result[@model.ModelExecution, NativeClientMockModelIssue] {
  match self.capture.check_current_in_original_read() {
    Ok(_) => ()
    Err(issue) => return Err(Original(issue))
  }
  match (self.provider_role, registration) {
    (PortableHttp(http), Some(original)) if http.registration is Some(current) &&
      physical_equal(original, current) =>
      if @host.check_client_model_raw_capture_current(original) is Err(issue) {
        return Err(Transport(RawPolicy(issue)))
      }
    (PortableHttp(_), None) if self.completed_replay_transport_current() =>
      // The selected Entry and its private policy must be checked before
      // opening any saved raw object. This check only borrows the Model.
      ()
    (Mock(profile), None) if @environment.model_mock_profile_current(profile) =>
      ()
    _ => return Err(ForeignOriginal)
  }
  guard self.active is Some(active) &&
    physical_equal(active, held.owner) &&
    @infer.call_scope(active) is Some(call) &&
    @infer.output(held) is Some(output) &&
    @execution.completed_output_available(output) &&
    @infer.borrow_original_completed_host_output(
      held,
      self.compiled,
      self.definition,
      self.graph,
    )
    is Some((_, model)) &&
    @infer.call_scope(active) is Some(current) &&
    physical_equal(call, current) &&
    (match input {
      WholeModelInput(_) =>
        @host.client_whole_model_terminal_output_matches(call, output)
      InternalModelInput(_, _, _) =>
        @execution.completed_output_matches_port(
          output,
          @host.client_infer_occurrence_preparation(self.graph.occurrence),
          @pipeline_typing.Step(
            @host.client_infer_occurrence_coordinates(self.graph.occurrence).2,
          ),
        )
      EffectModelInput(original) =>
        @infer.preconsumer_model_unit_output_matches(
          original.evidence,
          held,
          self.graph,
        )
    }) else {
    return Err(ForeignOriginal)
  }
  Ok(model)
}

///|
fn NativeClientMockModelWork::verify_completed_dependency_store(
  self : Self,
  resources : NativeLocalJournalOriginalResources,
  store : @publication_store.Store,
  policy : @publication.BoundModelRawCapturePolicy?,
  scope : @publication.BoundModelInvocationScope,
  model : @model.ModelExecution,
  evidence : @model.ModelAttemptEvidence,
  observation : @publication.RunEvidenceValue,
  original : NativeSavedModelSettlement,
  slot : Int32,
  limits : @model.ModelCaptureExportLimits,
  key : Bytes,
  operations : NativeClientJournalOperationAccess,
  remaining_work : Ref[Int32],
) -> Result[NativeCompletedModelDependencySlot, NativeClientRunJournalIssue] {
  let reads = operations.reads
  let attempt = @model.model_attempt_identity(evidence)
  let authority = @model.model_attempt_authority(evidence)
  let accounting = @model.model_attempt_accounting(evidence)
  let outcome = @model.model_attempt_outcome(evidence)
  guard original.success is Some(success) &&
    (original.raw_cid is Some(_)) == (policy is Some(_)) &&
    @publication.model_invocation_scope_slot(scope, slot)
    is Some((slot_cid, _, _)) &&
    original.slot_cid == slot_cid &&
    @publication.run_evidence_value_identity(authority) ==
    @publication.run_evidence_value_identity(original.authority) &&
    @publication.run_evidence_value_identity(accounting) ==
    original.accounting_cid &&
    @publication.run_evidence_value_identity(outcome) == original.outcome_cid &&
    @publication.check_model_invocation_attempt(
      scope, slot, attempt, authority, 1L,
    )
    is Ok(_) else {
    return Err(CustodyLost)
  }
  let capture = self.capture
  let wire = match
    with_saved_model_read(store, operations.publication_read, read => {
      let leaves = match
        capture.read_saved_model_leaves(
          resources,
          read,
          self.definition,
          original,
          key,
          reads,
          () => Ok(()),
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      guard @publication.bind_model_slot_capture(original.call, leaves[2])
        is Ok(captured) &&
        @publication.bind_model_slot_attempt_evidence(
          captured,
          original.attempt,
          leaves[0],
          leaves[1],
          original.authority,
          self.compiled.admission,
          self.definition,
        )
        is Ok(bound) &&
        success.observation_cid ==
        @publication.run_evidence_value_identity(observation) else {
        return Err(CustodyLost)
      }
      match policy {
        Some(policy) => {
          guard @publication.bind_model_raw_response(
              policy,
              leaves[4],
              scope,
              slot,
              original.attempt,
              original.authority,
            )
            is Ok(raw) &&
            @publication.verify_model_attempt_success_raw(
              bound,
              scope,
              leaves[3],
              raw,
            )
            is Ok(_) else {
            return Err(CustodyLost)
          }
          let (point, layout) = match
            read.model_entered_raw_read_construction(raw) {
            Err(issue) => return Err(PublicationObservation(issue))
            Ok(value) => value
          }
          if capture.fund_saved_model_store_read(
              resources,
              layout,
              retained=false,
            )
            is Err(issue) {
            return Err(issue)
          }
          if read.verify_original(point, capture.crypto, key) is Err(issue) {
            return Err(PublicationObservation(issue))
          }
        }
        None =>
          if @publication.verify_model_attempt_success_without_raw(
              bound,
              leaves[3],
            )
            is Err(_) {
            return Err(CustodyLost)
          }
      }
      capture.read_saved_model_store_leaf(
        resources,
        read,
        self.definition,
        original,
        @publication_store.CaptureBundle(limits.max_bytes),
        success.bundle_cid,
        key,
      )
    }) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let bundle = match
    read_native_saved_model_capture_bundle(
      reads,
      wire,
      success.bundle_cid,
      limits,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  defer @publication.release_model_capture_bundle_read(bundle) |> ignore
  guard @publication.model_capture_bundle_count(bundle) == 1 &&
    @publication.model_capture_bundle_record(bundle, 0) is Ok(record) &&
    @publication.run_evidence_value_identity(
      @publication.model_capture_record_evidence(record),
    ) ==
    success.observation_cid else {
    return Err(CustodyLost)
  }
  match
    @model.verify_completed_model_capture_value(
      model,
      slot,
      record,
      peak => {
        fund_native_saved_model_construction(reads, 0L, peak, peak) is Ok(_)
      },
      remaining_work=Some(remaining_work),
    ) {
    Ok(_) => ()
    Err(@model.Ledger(_) | @model.WorkLimit) => return Err(CapacityExceeded)
    Err(_) => return Err(CustodyLost)
  }
  Ok(
    (
      slot,
      @publication.run_evidence_value_identity(attempt),
      original.raw_cid,
      success.bundle_cid,
    ),
  )
}
