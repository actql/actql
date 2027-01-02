///|
// These are selectors from the exact saved Journal rows. Store authentication
// and current RunRead are still mandatory before restoring a public status.
priv struct NativeSavedModelSettlement {
  scope_cid : String
  slot_cid : String
  call : @publication.RunEvidenceValue
  attempt : @publication.RunEvidenceValue
  authority : @publication.RunEvidenceValue
  accounting_cid : String
  outcome_cid : String
  capture_cid : String
  raw_cid : String?
  raw_policy : String?
  attachment_cid : String?
  success : NativeSavedModelSuccessLeaves?
}

///|
priv struct NativeSavedModelSuccessLeaves {
  observation_cid : String
  bundle_cid : String
}

///|
priv struct NativeSavedModelSuccessSelection {
  recovery : (NativeModelWorkResumption, String)?
  slot : Int32
  scope_cid : String
  observation_cid : String
  dependency : NativeModelEntryDependency?
  require_raw : Bool
}

///|
priv enum NativeSavedModelSettlementSelection {
  SavedFailure(String, String) // exact Attempt and Raw from initial terminal status
  ApprovedFailure(
    String,
    String,
    (String) -> Result[
      @publication.BoundModelInvocationScope,
      NativeClientRunJournalIssue,
    ],
  )
  DependentSuccess(String, NativeSavedModelSuccessSelection)
  ReferencedSuccess(String, NativeCompletedModelDependencySlot) // producer Scope and exact slot identities
  ResumeSettlement(NativeSavedModelResumeSettlement)
}

///|
priv struct NativeSavedModelResumeSettlement {
  claim : NativeClaimedModelResume?
  scope : @publication.BoundModelInvocationScope
  slot : Int32
  attempt : NativeRecoveredModelAttempt
  require_raw : Bool
  at : String
}

///|
fn fund_native_saved_model_parse(
  reads : NativeClientJournalReadAccess,
  bytes : Int32,
  nodes : Int32,
  depth : Int32,
) -> Result[Unit, NativeClientRunJournalIssue] {
  guard @decode.preserving_json_admission_construction_inventory(
      bytes, nodes, depth,
    )
    is Some(inventory) &&
    @execution.preparation_representation_cost({
      record_headers: inventory.record_headers,
      reference_slots: inventory.reference_slots,
      scalar_words: inventory.scalar_words,
      owned_utf16_units: inventory.owned_utf16_units,
      owned_wire_bytes: 0L,
    })
    is Some(peak) else {
    return Err(CapacityExceeded)
  }
  let block = @sqlite.publication_construction_block_bound(nodes, nodes, bytes)
  fund_native_saved_model_construction(reads, peak, peak, block)
}

///|
fn fund_native_saved_model_selection(
  reads : NativeClientJournalReadAccess,
) -> Result[Unit, NativeClientRunJournalIssue] {
  // Hashing the Entry and each holding uses the same synchronous workspace.
  // Both observed rows and the admitted Entry leaves are still held.
  guard @encode.hash_writer_construction_inventory(64, 4) is Some(hash) &&
    @execution.preparation_representation_cost({
      record_headers: 80L,
      reference_slots: 160L,
      scalar_words: 96L,
      owned_utf16_units: 256L,
      owned_wire_bytes: 0L,
    })
    is Some(retained) &&
    @execution.preparation_representation_cost({
      record_headers: hash.record_headers,
      reference_slots: hash.reference_slots,
      scalar_words: hash.scalar_words,
      owned_utf16_units: hash.owned_utf16_units,
      owned_wire_bytes: hash.owned_wire_bytes,
    })
    is Some(workspace) &&
    @execution.checked_preparation_add_product(retained, workspace, 1L)
    is Some(execution) else {
    return Err(CapacityExceeded)
  }
  let block = @sqlite.publication_construction_block_bound(64, 64, 2048)
  fund_native_saved_model_construction(reads, retained, execution, block)
}

///|
fn fund_native_saved_model_construction(
  reads : NativeClientJournalReadAccess,
  retained : Int64,
  execution : Int64,
  raw : Int64,
) -> Result[Unit, NativeClientRunJournalIssue] {
  // Whitebox SQL-only fixtures have no installed Domain reservation. The
  // consuming Native status reader supplies the original funded Read.
  match reads.before_metadata_construction {
    Some(prepare) if @resources.valid_working_placement(raw) =>
      prepare(retained, execution, raw)
    Some(_) => Err(CapacityExceeded)
    None => Ok(())
  }
}

///|
fn parse_native_saved_model_cursor(
  reads : NativeClientJournalReadAccess,
  body : Bytes,
  nodes : Int32,
  depth : Int32,
) -> Result[@decode.Cursor, NativeClientRunJournalIssue] {
  let bytes = body.length()
  match fund_native_saved_model_parse(reads, bytes, nodes, depth) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  guard @source.parse_json_bytes_preserving(body, {
      max_input_bytes: bytes,
      max_nodes: nodes,
      max_depth: depth,
    })
    is Ok(source) &&
    @decode.admit(source, {
      max_nodes: nodes,
      max_depth: depth,
      max_string_bytes: bytes,
      max_total_string_bytes: bytes,
    })
    is Ok(cursor) else {
    return Err(CustodyLost)
  }
  Ok(cursor)
}

///|
fn read_native_saved_model_entry_leaf(
  reads : NativeClientJournalReadAccess,
  fields : @decode.ObjectView,
  field : String,
  kind : String,
) -> Result[@publication.RunEvidenceValue, NativeClientRunJournalIssue] {
  guard epoch_text(fields, field) is Some(wire) else { return Err(CustodyLost) }
  admit_native_saved_model_leaf(reads, wire, kind)
}

///|
fn NativeSavedModelSettlement::original_raw_policy(
  self : Self,
  reads : NativeClientJournalReadAccess,
) -> Result[@publication.RunEvidenceValue, NativeClientRunJournalIssue] {
  guard self.raw_policy is Some(wire) else { return Err(CustodyLost) }
  admit_native_saved_model_leaf(
    reads,
    wire,
    "model_raw_capture_policy",
    nodes=128,
  )
}

///|
fn admit_native_saved_model_leaf(
  reads : NativeClientJournalReadAccess,
  wire : String,
  kind : String,
  nodes~ : Int32 = 256,
  depth~ : Int32 = 8,
) -> Result[@publication.RunEvidenceValue, NativeClientRunJournalIssue] {
  fund_native_saved_model_leaf(reads, wire, 16384, nodes, depth).bind(_ => {
    @publication.admit_run_evidence_value(kind, wire, 16384, nodes, depth).map_err(_ => {
        CustodyLost
      },
    )
  })
}

///|
fn fund_native_saved_model_leaf(
  reads : NativeClientJournalReadAccess,
  wire : String,
  maximum : Int32,
  nodes : Int32,
  depth : Int32,
  capture_bundle~ : Bool = false,
) -> Result[Unit, NativeClientRunJournalIssue] {
  guard @scalar.admit_utf8_length(wire, maximum) is Ok(bytes) else {
    return Err(CustodyLost)
  }
  let inventory = if capture_bundle {
    @publication.model_capture_bundle_read_construction_inventory(
      bytes, nodes, depth,
    )
  } else {
    @publication.run_evidence_admission_construction_inventory(
      bytes, nodes, depth,
    )
  }
  guard inventory is Some(quote) &&
    @execution.preparation_representation_cost({
      record_headers: quote.retained.record_headers,
      reference_slots: quote.retained.reference_slots,
      scalar_words: quote.retained.scalar_words,
      owned_utf16_units: quote.retained_utf16_units,
      owned_wire_bytes: 0L,
    })
    is Some(retained) &&
    @execution.preparation_representation_cost({
      record_headers: quote.record_headers,
      reference_slots: quote.reference_slots,
      scalar_words: quote.scalar_words,
      owned_utf16_units: quote.owned_utf16_units,
      owned_wire_bytes: quote.owned_wire_bytes,
    })
    is Some(workspace) &&
    @execution.checked_preparation_add_product(retained, workspace, 1L)
    is Some(execution) else {
    return Err(CustodyLost)
  }
  let block = @sqlite.publication_construction_block_bound(nodes, nodes, bytes)
  fund_native_saved_model_construction(reads, retained, execution, block)
}

///|
// Quote and admit the very same authenticated CaptureBundle limits on both
// dependent Model readers. The caller still owns the selected raw/record
// references and retires its one admitted Bundle at the end of the Read.
fn read_native_saved_model_capture_bundle(
  reads : NativeClientJournalReadAccess,
  wire : String,
  expected_cid : String,
  limits : @model.ModelCaptureExportLimits,
) -> Result[@publication.ModelCaptureBundleRead, NativeClientRunJournalIssue] {
  let nodes = Int32::min(limits.max_nodes, wire.length())
  fund_native_saved_model_leaf(
    reads,
    wire,
    limits.max_bytes,
    nodes,
    limits.max_depth,
    capture_bundle=true,
  ).bind(_ => {
    @publication.read_model_capture_bundle(
      wire,
      expected_cid,
      limits.max_bytes,
      nodes,
      limits.max_depth,
    ).map_err(_ => CustodyLost)
  })
}

///|
fn read_native_saved_model_row(
  reads : NativeClientJournalReadAccess,
  table : String,
  key : String,
  maximum : Int64,
) -> Result[Bytes, NativeClientRunJournalIssue] {
  match (reads.read_bounded)(table, key, maximum) {
    Ok(row) if row.revision == 0L &&
      row.body.length() > 0 &&
      row.body.length().to_int64() <= maximum => Ok(row.body)
    Ok(_) | Err(@sqlite.NotFound) => Err(CustodyLost)
    Err(@sqlite.BodyTooLarge) => Err(CapacityExceeded)
    Err(issue) => Err(Physical(issue))
  }
}

///|
// The saved approval is evidence of the issuing claim, not a renewed lease.
fn read_saved_failed_model_approval(
  reads : NativeClientJournalReadAccess,
  checkpoint : NativeClientCheckpointRecord,
) -> Result[@checkpoint.ResumedApproval, NativeClientRunJournalIssue] {
  let limits = @checkpoint.installed_checkpoint_wire_limits()
  guard checkpoint.verified_wire is Some(wire) &&
    checkpoint.resume_intent_id is Some(_) &&
    checkpoint.resume_intent is Some(intent) &&
    intent.generation > 0L &&
    !intent.claimant.is_empty() &&
    @scalar.utf8_length_within(wire, limits.max_wire_bytes) is Some(bytes) else {
    return Err(CustodyLost)
  }
  fund_native_saved_model_parse(
    reads,
    bytes,
    bytes.min(limits.max_nodes),
    limits.max_depth,
  ).bind(_ => {
    guard @checkpoint.resumed_approval(wire, limits) is Ok(approval) &&
      approval.checkpoint_cid == checkpoint.artifact.checkpoint_cid &&
      checkpoint.resolution_cid == Some(approval.resolution_cid) else {
      return Err(CustodyLost)
    }
    Ok(approval)
  })
}

///|
// Check the same original Entry whether a response has settled or its outcome
// is still unknown. The saved Scope is required even for a Pending Entry.
fn read_native_saved_model_entry(
  run : NativeClientRunRecord,
  reads : NativeClientJournalReadAccess,
  entry : Bytes,
  attempt_cid : String,
  scope_cid : String,
  slot : Int32,
  referenced : Bool,
  expected_dependency : NativeModelEntryDependency?,
  resumed_scope~ : @publication.BoundModelInvocationScope? = None,
  failure_approval~ : (
    NativeClientCheckpointRecord,
    @checkpoint.ResumedApproval,
  )? = None,
) -> Result[
  (
    @publication.RunEvidenceValue,
    @publication.RunEvidenceValue,
    @publication.RunEvidenceValue,
    String?,
  ),
  NativeClientRunJournalIssue,
] {
  let definition = run.definition
  guard native_model_entry_dependency_geometry(expected_dependency)
    is Some((_, expected_nodes, expected_depth)) else {
    return Err(CapacityExceeded)
  }
  let (entry_nodes, entry_depth) = if referenced {
    (24 + 16 * (entry.length() / 71), 7)
  } else {
    (expected_nodes, expected_depth)
  }
  let cursor = match
    parse_native_saved_model_cursor(reads, entry, entry_nodes, entry_depth) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @model.read_model_call_entry_wire_fields(cursor) is Ok(original) else {
    return Err(CustodyLost)
  }
  let entry_fields = original.fields
  let has_identity = original.shape == @model.IdentityModelCallEntry
  if has_identity {
    guard entry.length() <= @model.MODEL_CALL_ENTRY_JOURNAL_BODY_BYTES &&
      resumed_scope is Some(scope) &&
      @publication.model_invocation_scope_cid(scope) == scope_cid else {
      return Err(CustodyLost)
    }
    let fund = bytes => {
      fund_native_saved_model_construction(
        reads,
        bytes,
        bytes,
        @sqlite.publication_construction_block_bound(256, 256, entry.length()),
      )
      is Ok(_)
    }
    return @model.read_saved_model_call_entry_fields(
        scope,
        slot,
        run.request,
        attempt_cid,
        original,
        fund,
      )
      .map_err(issue => {
        match issue {
          @model.Limit => CapacityExceeded
          _ => CustodyLost
        }
      })
      .bind(saved => {
        match
          @model.read_saved_model_response_admission(saved, scope, slot, fund) {
          Ok(@model.DeferredResponseLookup(claim)) if failure_approval
            is Some((checkpoint, approval)) => {
            guard checkpoint.resume_intent is Some(intent) &&
              claim.checkpoint_cid == approval.checkpoint_cid &&
              claim.resolution_cid == approval.resolution_cid &&
              checkpoint.resume_intent_id == Some(claim.intent_id) &&
              claim.generation <= intent.generation.to_double() &&
              (
                claim.generation < intent.generation.to_double() ||
                claim.claimant == intent.claimant
              ) else {
              return Err(CustodyLost)
            }
          }
          Ok(_) if failure_approval is None => ()
          Ok(_) => return Err(CustodyLost)
          Err(@model.Limit) => return Err(CapacityExceeded)
          Err(_) => return Err(CustodyLost)
        }
        read_native_saved_model_entry_leaf(
          reads, entry_fields, "call", "model_call_slot",
        ).map(call => (call, saved.attempt, saved.authority, None))
      })
  }
  let dependency = if referenced {
    match
      (
        epoch_text(entry_fields, "version"),
        @decode.lookup(entry_fields, "dependency"),
      ) {
      (Some(version), Some(cursor)) if version ==
        native_dependent_model_entry_version =>
        match
          admit_native_saved_dependent_inventory(
            reads, cursor, attempt_cid, entry_nodes,
          ) {
          Ok(value) => Some(value)
          Err(issue) => return Err(issue)
        }
      (Some(version), None) if version == native_plain_model_entry_version =>
        None
      _ => return Err(CustodyLost)
    }
  } else {
    expected_dependency
  }
  let entry_version = if dependency is Some(_) {
    native_dependent_model_entry_version
  } else {
    native_plain_model_entry_version
  }
  guard epoch_text(entry_fields, "version") == Some(entry_version) &&
    epoch_text(entry_fields, "request_scope_cid") ==
    Some(@host.client_request_scope_cid(run.request)) &&
    epoch_text(entry_fields, "run_definition_cid") ==
    Some(@publication.publication_contract_identity(definition)) &&
    @decode.lookup(entry_fields, "slot") is Some(entry_slot) &&
    @decode.int32(entry_slot) is Ok(observed_slot) &&
    observed_slot == slot &&
    slot >= 0 else {
    return Err(CustodyLost)
  }
  let call = match
    read_native_saved_model_entry_leaf(
      reads, entry_fields, "call", "model_call_slot",
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let attempt = match
    read_native_saved_model_entry_leaf(
      reads, entry_fields, "attempt", "model_call_attempt",
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let authority = match
    read_native_saved_model_entry_leaf(
      reads, entry_fields, "authority", "model_dispatch_authority",
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let raw_policy = epoch_text(entry_fields, "raw_capture_policy")
  if referenced || dependency is Some(_) || raw_policy is Some(_) {
    if dependency is Some(original) && original.scope != scope_cid {
      return Err(CustodyLost)
    }
    guard native_model_entry_dependency_geometry(dependency)
      is Some((_, nodes, depth)) &&
      journal_row_construction_working(entry.length(), nodes, depth)
      is Some((retained, execution, block)) else {
      return Err(CapacityExceeded)
    }
    match
      fund_native_saved_model_construction(reads, retained, execution, block) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    match
      native_model_entry_body(
        run.request,
        definition,
        slot,
        call,
        attempt,
        authority,
        entry.length(),
        dependency~,
        raw_policy~,
      ) {
      Ok(expected) if expected == entry => ()
      _ => return Err(CustodyLost)
    }
  }
  match fund_native_saved_model_selection(reads) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  // Native persists this same Entry shape before and after approval. A
  // selected Scope checks the exact fixed call; an unscoped saved locator
  // continues to use the historical Entry's own scope check.
  let original = match resumed_scope {
    Some(scope) if @publication.model_invocation_scope_cid(scope) == scope_cid =>
      @publication.check_model_invocation_entry_original(
        scope,
        slot,
        @publication.run_evidence_value_json(call),
        attempt,
        authority,
      )
    Some(_) => return Err(CustodyLost)
    None =>
      @publication.check_retained_model_call_entry_scope(
        definition, scope_cid, call, attempt, authority,
      )
  }
  guard @publication.run_evidence_value_identity(attempt) == attempt_cid &&
    original is Ok(_) else {
    return Err(CustodyLost)
  }
  Ok((call, attempt, authority, raw_policy))
}

///|
// The enclosing status reader owns authorization and a live Store Read.
// Both points stay in the original Journal transaction. Success is selected
// from the actual producing Attempt and its original successful observation;
// a retained failure locator cannot select success evidence.
fn NativeClientRunJournal::read_saved_model_settlement_locked(
  self : NativeClientRunJournal,
  run : NativeClientRunRecord,
  binding : String,
  store_authority : String,
  selection : NativeSavedModelSettlementSelection,
  max_bytes : Int64,
  reads : NativeClientJournalReadAccess,
) -> Result[NativeSavedModelSettlement, NativeClientRunJournalIssue] {
  guard self.transaction_active && physical_equal(self.database, reads.database) else {
    return Err(CustodyLost)
  }
  read_native_model_settlement_in_snapshot(
    run, binding, store_authority, selection, max_bytes, reads,
  )
}

///|
fn NativeModelRecoveryInventory::matches_settled_dependency(
  self : Self,
  slot : Int32,
  attempt_cid : String,
) -> Bool {
  self.is_complete() &&
  self.settled_attempt(slot) is Some(attempt) &&
  attempt.has_ordinal &&
  attempt.cid == attempt_cid
}

///|
fn native_saved_model_success_locations(
  count : Int32,
  response_role : @model.ModelCallSettlementEvidenceLocation?,
  require_raw : Bool?,
) -> (Int32?, Int32?)? {
  guard response_role is Some(location) else { return None }
  match location.role {
    "model_raw_response" if require_raw != Some(false) &&
      (count == 8 || count == 9) =>
      Some((Some(6), if count == 9 { Some(7) } else { None }))
    "model_capture_bundle" if require_raw != Some(true) && count == 7 =>
      Some((None, None))
    "model_attachment_admission" if require_raw != Some(true) && count == 8 =>
      Some((None, Some(6)))
    _ => None
  }
}

///|
/// A cancellation observation can authenticate the original HTTP response
/// but cannot admit replay or entry. Require its exact accepted head at this
/// revision. The ordinary initial read remains fenced by any cancellation.
fn NativeClientRunRecord::admits_initial_settlement_read(
  self : Self,
  cancelled : @host.ClientAcceptedCancellationHead?,
  require_raw : Bool,
  has_ordinal : Bool,
) -> Bool {
  match cancelled {
    None => self.checkpoint is None && !self.cancellation_requested()
    Some(head) =>
      require_raw &&
      has_ordinal &&
      self.initial_compute_claimed() &&
      self.cancellation_head == Some(head) &&
      head.observed_revision == self.revision
  }
}

///|
/// Read one settled call from the caller's entered Journal snapshot. A
/// response replay can use a deferred Read without reserving a writer.
fn read_native_model_settlement_in_snapshot(
  run : NativeClientRunRecord,
  binding : String,
  store_authority : String,
  selection : NativeSavedModelSettlementSelection,
  max_bytes : Int64,
  reads : NativeClientJournalReadAccess,
  cancelled~ : @host.ClientAcceptedCancellationHead? = None,
) -> Result[NativeSavedModelSettlement, NativeClientRunJournalIssue] {
  let (attempt_cid, selection_valid) = match selection {
    SavedFailure(attempt, raw) | ApprovedFailure(attempt, raw, _) =>
      (attempt, saved_effect_capture_cid_valid(raw))
    DependentSuccess(attempt, expected) =>
      (
        attempt,
        expected.slot >= 0 &&
        saved_effect_capture_cid_valid(expected.scope_cid) &&
        saved_effect_capture_cid_valid(expected.observation_cid),
      )
    ReferencedSuccess(scope, (slot, attempt, raw, bundle)) =>
      (
        attempt,
        slot >= 0 &&
        saved_effect_capture_cid_valid(scope) &&
        raw.map(saved_effect_capture_cid_valid).unwrap_or(true) &&
        saved_effect_capture_cid_valid(bundle),
      )
    ResumeSettlement(recorded) =>
      (
        recorded.attempt.cid,
        recorded.slot >= 0 &&
        (match recorded.claim {
          Some(claim) => claim.owns_recorded_model_response(run, recorded.at)
          None =>
            run.admits_initial_settlement_read(
              cancelled,
              recorded.require_raw,
              recorded.attempt.has_ordinal,
            )
        }),
      )
  }
  let resuming = selection is ResumeSettlement(_)
  let failure_checkpoint = match selection {
    ApprovedFailure(_, _, _) => {
      guard run.checkpoint is Some(checkpoint) &&
        checkpoint.artifact.checkpoint.kind == @checkpoint.ModelInvocation &&
        checkpoint.state.status == @publication.Resuming &&
        !run.cancellation_requested() else {
        return Err(CustodyLost)
      }
      Some(checkpoint)
    }
    _ => None
  }
  let recovered_scope = match selection {
    DependentSuccess(_, { recovery: Some((resumed, at)), .. } as expected) => {
      guard !run.cancellation_requested() &&
        resumed.owner.owns_recorded_model_response(run, at) &&
        resumed.input() is Some(input) else {
        return Err(CustodyLost)
      }
      let scope = input.scope
      if resumed.completion_only() &&
        !(resumed.inventory() is Some(inventory) &&
        inventory.matches_settled_dependency(expected.slot, attempt_cid)) {
        return Err(CustodyLost)
      }
      guard @publication.model_invocation_scope_cid(scope) == expected.scope_cid &&
        expected.slot >= 0 &&
        expected.slot < @publication.model_invocation_scope_slot_count(scope) else {
        return Err(CustodyLost)
      }
      Some(scope)
    }
    _ => None
  }
  guard run.dispatch_reserved &&
    run.physical_start_claimed &&
    (
      resuming ||
      recovered_scope is Some(_) ||
      failure_checkpoint is Some(_) ||
      run.checkpoint is None
    ) &&
    run.publication_binding == Some(binding) &&
    selection_valid &&
    saved_effect_capture_cid_valid(attempt_cid) &&
    saved_effect_capture_cid_valid(store_authority) &&
    max_bytes > 0L &&
    max_bytes < 2147483519L else {
    return Err(CustodyLost)
  }
  // A recovered producer's acknowledged call must be the exact ordinal in
  // this same Read. Keep the success selector and all of its leaf checks.
  if recovered_scope is Some(_) && selection is DependentSuccess(_, expected) {
    match
      require_original_model_ordinal(
        reads,
        expected.scope_cid,
        expected.slot,
        attempt_cid,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
  }
  let entry = match
    read_native_saved_model_row(
      reads, "client_model_call_originals", attempt_cid, max_bytes,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let remaining = max_bytes - entry.length().to_int64()
  if remaining <= 0L {
    return Err(CapacityExceeded)
  }
  let settlement = match
    read_native_saved_model_row(
      reads, "client_model_call_settlements", attempt_cid, remaining,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let definition = run.definition
  let expected_dependency = match selection {
    DependentSuccess(_, original) => original.dependency
    _ => None
  }
  let referenced = resuming || selection is ReferencedSuccess(_, _)
  let settlement_cursor = match
    parse_native_saved_model_cursor(reads, settlement, 48, 4) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @model.read_model_call_settlement_index(
      settlement_cursor,
      run.request,
      definition,
      binding,
      attempt_cid,
      entry,
    )
    is Ok(settlement_original) else {
    return Err(CustodyLost)
  }
  let ordinal_entry = match selection {
    ResumeSettlement(recorded) => recorded.attempt.has_ordinal
    _ => recovered_scope is Some(_) || failure_checkpoint is Some(_)
  }
  guard (!ordinal_entry || settlement_original.settled_at is Some(_)) &&
    settlement_original.location_count() is Some(count) &&
    count >= 7 &&
    count <= 9 else {
    return Err(CustodyLost)
  }
  let slot = settlement_original.slot
  let scope_cid = settlement_original.scope_cid
  let resumed_scope = match selection {
    ResumeSettlement(recorded) => Some(recorded.scope)
    ApprovedFailure(_, _, read_scope) => {
      guard failure_checkpoint is Some(checkpoint) &&
        checkpoint.artifact.checkpoint.required_artifact_cid == scope_cid else {
        return Err(CustodyLost)
      }
      match
        require_original_model_ordinal(reads, scope_cid, slot, attempt_cid) {
        Ok(_) => ()
        Err(issue) => return Err(issue)
      }
      match read_scope(scope_cid) {
        Ok(scope) => Some(scope)
        Err(issue) => return Err(issue)
      }
    }
    _ => recovered_scope
  }
  let failure_approval = match failure_checkpoint {
    Some(checkpoint) => {
      guard resumed_scope is Some(scope) else { return Err(CustodyLost) }
      match read_saved_failed_model_approval(reads, checkpoint) {
        Ok(approval) if approval.prepared_invocation_cid ==
          Some(@publication.model_invocation_scope_prepared_cid(scope)) =>
          Some((checkpoint, approval))
        Ok(_) => return Err(CustodyLost)
        Err(issue) => return Err(issue)
      }
    }
    None => None
  }
  let (call, attempt, authority, raw_policy) = match
    read_native_saved_model_entry(
      run,
      reads,
      entry,
      attempt_cid,
      scope_cid,
      slot,
      referenced,
      expected_dependency,
      resumed_scope~,
      failure_approval~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  if failure_approval is Some((_, approval)) {
    let saved_authority = @publication.run_evidence_value_data(authority)
    guard @canonical.object_field(saved_authority, "basis")
      is Some(@canonical.String("host_permit")) &&
      @canonical.object_field(saved_authority, "answering_authority")
      is Some(@canonical.String(reviewer)) &&
      reviewer == approval.reviewer_id else {
      return Err(CustodyLost)
    }
  }
  let slot_cid = @publication.run_evidence_value_identity(call)
  let authority_cid = @publication.run_evidence_value_identity(authority)
  let read_location = index => {
    settlement_original.read_location(index, store_authority, slot_cid)
  }
  let resume_location = if resuming { read_location(5) } else { None }
  let (raw_index, attachment_index) = match selection {
    SavedFailure(_, _) | ApprovedFailure(_, _, _) if count == 7 || count == 8 =>
      (Some(5), if count == 8 { Some(6) } else { None })
    DependentSuccess(_, expected) if slot == expected.slot &&
      scope_cid == expected.scope_cid =>
      match
        native_saved_model_success_locations(
          count,
          read_location(6),
          Some(expected.require_raw),
        ) {
        Some(value) => value
        None => return Err(CustodyLost)
      }
    ReferencedSuccess(scope, (original, _, raw, _)) if slot == original &&
      scope_cid == scope =>
      match
        native_saved_model_success_locations(
          count,
          read_location(6),
          Some(raw is Some(_)),
        ) {
        Some(value) => value
        None => return Err(CustodyLost)
      }
    ResumeSettlement(recorded) if slot == recorded.slot &&
      scope_cid == @publication.model_invocation_scope_cid(recorded.scope) =>
      match resume_location {
        Some(location) if (recorded.claim is Some(_) || ordinal_entry) &&
          location.role == "model_raw_response" &&
          (count == 7 || count == 8) =>
          (Some(5), if count == 8 { Some(6) } else { None })
        Some(location) if location.role == "model_invocation_evidence" =>
          match
            native_saved_model_success_locations(
              count,
              read_location(6),
              if recorded.require_raw {
                Some(true)
              } else {
                None
              },
            ) {
            Some(value) => value
            None => return Err(CustodyLost)
          }
        _ => return Err(CustodyLost)
      }
    _ => return Err(CustodyLost)
  }
  let selected : Array[String] = Array(capacity=count)
  let roles = [
    "model_call_attempt", "model_attempt_accounting", "model_attempt_outcome", "model_dispatch_authority",
    "model_slot_capture",
  ]
  for index in 0..<count {
    let role = if index < roles.length() {
      roles[index]
    } else if index == count - 1 {
      "model_capture_bundle"
    } else if raw_index == Some(index) {
      "model_raw_response"
    } else if attachment_index == Some(index) {
      "model_attachment_admission"
    } else {
      "model_invocation_evidence"
    }
    let location = if resuming && index == 5 {
      resume_location
    } else {
      read_location(index)
    }
    guard location is Some(location) && location.role == role else {
      return Err(CustodyLost)
    }
    selected.push(location.cid)
  }
  guard selected[0] == attempt_cid && selected[3] == authority_cid else {
    return Err(CustodyLost)
  }
  let raw_cid = raw_index.map(index => selected[index])
  let success = match selection {
    SavedFailure(_, expected) | ApprovedFailure(_, expected, _) if raw_cid ==
      Some(expected) => None
    DependentSuccess(_, expected) if selected[5] == expected.observation_cid =>
      Some({ observation_cid: selected[5], bundle_cid: selected[count - 1], })
    ReferencedSuccess(_, (_, _, raw, bundle)) if raw_cid == raw &&
      selected[count - 1] == bundle =>
      Some({ observation_cid: selected[5], bundle_cid: bundle, })
    ResumeSettlement(_) if raw_index == Some(5) => None
    ResumeSettlement(_) =>
      Some({ observation_cid: selected[5], bundle_cid: selected[count - 1], })
    _ => return Err(CustodyLost)
  }
  Ok({
    scope_cid,
    slot_cid,
    call,
    attempt,
    authority,
    accounting_cid: selected[1],
    outcome_cid: selected[2],
    capture_cid: selected[4],
    raw_cid,
    raw_policy,
    attachment_cid: attachment_index.map(index => selected[index]),
    success,
  })
}
