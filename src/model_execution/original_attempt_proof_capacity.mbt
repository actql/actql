///|
// Construction state on the existing Model Task, not another owner, Ledger,
// send authority or publication purpose. Its one token precedes physical send.
priv struct ModelAttemptProofCapacity {
  capacity : @resources.CapacityReservation
  mut retained : Int64
  mut execution : Int64
}

///|
priv enum ModelAttemptProofReport {
  BaseProof
  WithProviderReport
}

///|
let model_attempt_proof_codec_bytes : Int32 = 16384

///|
fn model_attempt_proof_report(
  plan : ModelPhysicalRequestPlan,
) -> ModelAttemptProofReport {
  match plan.invocation {
    AsynchronousSavedStructured(_, _, _)
    | AsynchronousHttpChat(_, _)
    | AsynchronousMeasuredHttpChat(_, _) => WithProviderReport
    _ => BaseProof
  }
}

///|
// The proof control and its references remain after its constructors return.
let model_attempt_proof_controls : @relation.PreparationRepresentationUnits = {
  record_headers: 12L,
  reference_slots: 24L,
  scalar_words: 16L,
  owned_utf16_units: 0L,
  owned_wire_bytes: 0L,
}

///|
// Quote the checked inventory alongside the other Model reservations. Proofs
// stay live across attempts; one writer's workspace overlaps that inventory.
pub fn durable_model_attempt_proof_bounds(
  task : @environment.ModelTaskContract,
  items : Int32,
) -> (Int64, Int64)? {
  if items == 0 {
    return Some((0L, 0L))
  }
  guard model_attempt_proof_construction(task, WithProviderReport)
    is Some((per_item, workspace)) &&
    @relation.checked_preparation_add_product(0L, per_item, items.to_int64())
    is Some(retained) else {
    return None
  }
  @relation.checked_preparation_add_product(retained, workspace, 1L).map(execution => {
    (retained, execution)
  })
}

///|
// The three existing flat codecs are attempt/accounting/outcome. They own
// fixed keys, SHA256 IDs, scalar quantities and a closed failure vocabulary;
// no response/input tree or maximum permitted call inventory is copied here.
fn model_attempt_proof_construction(
  task : @environment.ModelTaskContract,
  report : ModelAttemptProofReport,
) -> (Int64, Int64)? {
  let names = "actql-model-call-attempt/0.1actql-model-attempt-accounting/0.1actql-model-attempt-outcome/0.1versionattempt_cidslot_cidrun_definition_cidmodel_task_cidfixed_request_cidauthority_evidence_cidprovider_idattemptcumulative_workuncertain_wire_bytesinput_tokensoutput_tokenscost_unitsduration_msreservationtokenscategoryfailure"
  let report_keys = "reported_responseraw_response_artifact_cidresponse_profile_cidobserved_atprovider_reported_model_idprovider_request_idfinish_reasonresponse_completeprovider_metadata"
  let report_text = if report is WithProviderReport {
    report_keys.length().to_int64() +
    2L * 71L +
    64L +
    3L * 256L +
    5L +
    64L +
    256L
  } else {
    0L
  }
  let text = names.length().to_int64() +
    report_text +
    @environment.model_task_connector(task).length().to_int64() +
    // Six protocol-sized CID fields and closed outcome/failure tags. The
    // quantities use at most20 decimal units in these SAME fixed codecs.
    6L * 71L +
    "result_unknownokprovider_failurecontract_violationcancelleddeadlineoutput_identityoutput_valuebudget_exceeded"
    .length()
    .to_int64() +
    12L * 20L
  // Count the closed report fields plus its optional one-pair metadata.
  // Include their parser/converter records and writer key/value tuples.
  let report_fields = if report is WithProviderReport { 9L } else { 0L }
  let maps = if report is WithProviderReport { 5L } else { 3L }
  let entries = 48L +
    report_fields +
    (if report is WithProviderReport { 1L } else { 0L })
  // These three sealed values keep their canonical trees and final Strings.
  // Count repeated keys, all nine body CIDs, and the three added self CIDs.
  let leaf_count = 3L
  let cid_length = 71L
  let canonical_text = text +
    "versionversionslot_cidslot_cidattempt_cid".length().to_int64() +
    6L * cid_length +
    leaf_count * "self_cid".length().to_int64()
  // JSON scalar punctuation and object delimiters are independent of the
  // UTF-16 owned by the tree. All three wire ceilings apply after sealing.
  let wire = model_attempt_proof_codec_bytes.to_int64()
  let sealed_wire = Int64::min(
    leaf_count * wire,
    6L * canonical_text + 8L * entries + 2L * (maps + leaf_count),
  )
  let sealed_text = canonical_text +
    sealed_wire +
    leaf_count * cid_length +
    "model_call_attemptmodel_attempt_accountingmodel_attempt_outcome"
    .length()
    .to_int64()
  guard @shape.collection_construction_extent({
      records: 96L + 8L * report_fields,
      record_references: 256L + 16L * report_fields,
      record_words: 96L + 8L * report_fields,
      reference_arrays: 16L + report_fields,
      reference_items: 192L + 8L * report_fields,
      scalar_arrays: 0L,
      scalar_items: 0L,
      maps,
      map_entries: entries,
    })
    is Some(tree) &&
    @encode.text_writer_construction_inventory(wire.to_int(), 256, 8)
    is Some(writer) &&
    @relation.preparation_representation_cost({
      record_headers: tree.record_headers +
      model_attempt_proof_controls.record_headers,
      reference_slots: tree.reference_slots +
      model_attempt_proof_controls.reference_slots,
      scalar_words: tree.scalar_words +
      model_attempt_proof_controls.scalar_words,
      owned_utf16_units: sealed_text,
      owned_wire_bytes: 0L,
    })
    is Some(retained) &&
    @relation.preparation_representation_cost({
      record_headers: writer.record_headers + tree.record_headers + 16L,
      reference_slots: writer.reference_slots + tree.reference_slots + 32L,
      scalar_words: writer.scalar_words + tree.scalar_words + 16L,
      owned_utf16_units: writer.owned_utf16_units + 8L * wire,
      owned_wire_bytes: 4L * wire,
    })
    is Some(workspace) else {
    return None
  }
  Some((retained, workspace))
}

///|
fn original_model_attempt_proof_capacity_current(state : ModelState) -> Bool {
  guard state.original_startup is Some(startup) &&
    startup.used &&
    physical_equal(startup.ledger, state.ledger) &&
    physical_equal(startup.rows, state.rows) &&
    state.prepared_capacity is Some(prepared) &&
    physical_equal(prepared, startup.capacity) &&
    state.call_scope is Some(scope) &&
    startup.scope is Some(original) &&
    physical_equal(scope, original) &&
    state.attempt_proof_capacity is Some(proof) else {
    return false
  }
  @resources.capacity_reservation_covers(
    state.ledger,
    proof.capacity,
    proof.retained,
    proof.execution,
  )
}

///|
fn prepare_original_model_attempt_proof(
  state : ModelState,
  slot : Int32,
  slot_cid : String,
) -> Result[Unit, ModelExecutionIssue] {
  if state.original_startup is None ||
    !model_slot_send_eligible(state, slot) ||
    !(state.source is Provider(_)) {
    return Ok(())
  }
  // This one call has actually completed preparation. A Task/item/token
  // maximum is never interpreted as a constructed call or a numeric grant.
  guard slot >= 0 &&
    slot < @relation.prepared_infer_rows_count(state.rows) &&
    slot == state.requests.length() &&
    state.request is Some(request) &&
    request.slot == slot &&
    request.slot_cid is Some(prepared_slot) &&
    prepared_slot == slot_cid &&
    !state.reclaimed &&
    !state.stop_requested &&
    state.original_startup is Some(startup) &&
    startup.used &&
    physical_equal(startup.ledger, state.ledger) &&
    physical_equal(startup.rows, state.rows) &&
    state.prepared_capacity is Some(prepared) &&
    physical_equal(prepared, startup.capacity) &&
    state.call_scope is Some(scope) &&
    startup.scope is Some(original) &&
    physical_equal(scope, original) &&
    model_attempt_proof_construction(state.task, BaseProof) is Some((r, e)) else {
    return Err(OutputIdentity)
  }
  grow_original_model_attempt_proof(state, r, e)
}

///|
fn prepare_original_model_attempt_report(
  state : ModelState,
  request : ModelRequest,
) -> Result[Unit, ModelExecutionIssue] {
  if state.original_startup is None {
    return Ok(())
  }
  // The original flat proof was prepaid during request construction. Only
  // the selected closed response Plan can add a failure report to that proof.
  guard request.slot == state.physical_next_slot &&
    model_slot_send_eligible(state, request.slot) &&
    original_model_attempt_proof_capacity_current(state) &&
    model_attempt_proof_construction(state.task, BaseProof) is Some((base, _)) &&
    model_attempt_proof_construction(state.task, WithProviderReport)
    is Some((retained, workspace)) &&
    retained >= base else {
    return Err(OutputIdentity)
  }
  grow_original_model_attempt_proof(state, retained - base, workspace)
}

///|
fn grow_original_model_attempt_proof(
  state : ModelState,
  retained : Int64,
  workspace : Int64,
) -> Result[Unit, ModelExecutionIssue] {
  let old_r = state.attempt_proof_capacity
    .map(value => value.retained)
    .unwrap_or(0L)
  let old_e = state.attempt_proof_capacity
    .map(value => value.execution)
    .unwrap_or(0L)
  let workspace = Int64::max(old_e - old_r, workspace)
  guard @relation.checked_preparation_add_product(old_r, retained, 1L)
    is Some(next_r) &&
    @relation.checked_preparation_add_product(next_r, workspace, 1L)
    is Some(next_e) else {
    return Err(InvalidLimits)
  }
  match check_original_mock_capacity(state, next_r - old_r, next_e - old_e) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  match state.attempt_proof_capacity {
    None => {
      let token = match
        @resources.reserve_capacity(state.ledger, next_r, next_e) {
        Err(issue) => return Err(Ledger(issue))
        Ok(value) => value
      }
      // Keep the exact token before any following constructor/liveness check.
      state.attempt_proof_capacity = Some({
        capacity: token,
        retained: next_r,
        execution: next_e,
      })
    }
    Some(value) =>
      match
        @resources.grow_capacity_reservation(
          state.ledger,
          value.capacity,
          next_r,
          next_e,
        ) {
        Err(issue) => return Err(Ledger(issue))
        Ok(_) => {
          value.retained = next_r
          value.execution = next_e
        }
      }
  }
  if state.stop_requested || state.reclaimed {
    return Err(OutputIdentity)
  }
  Ok(())
}

///|
// After both original acknowledgements, the proof's sealed values remain
// live, but their construction backing no longer does. Preserve the same
// token, the other slots' retains and the shared writer workspace.
fn retain_settled_model_attempt_proof(state : ModelState, slot : Int32) -> Bool {
  guard !state.restored_calls.contains(slot) &&
    model_slot_send_eligible(state, slot) &&
    model_outcome_at(state, slot) is Some(Success(_) | NoResponseFailure(_)) &&
    state.attempt_proof_capacity is Some(capacity) &&
    state.attempts.get(slot) is Some(trace) &&
    trace.evidence is Some(evidence) else {
    return true
  }
  guard model_attempt_proof_sealed_capacity(state, slot, evidence)
    is Some((prepaid, retained)) else {
    return false
  }
  let released = prepaid - retained
  if released == 0L {
    return true
  }
  let remaining_retained = capacity.retained - released
  let remaining_execution = capacity.execution - released
  match
    @resources.shrink_capacity_reservation(
      state.ledger,
      capacity.capacity,
      remaining_retained,
      remaining_execution,
    ) {
    Err(_) => false
    Ok(_) => {
      capacity.retained = remaining_retained
      capacity.execution = remaining_execution
      true
    }
  }
}

///|
// A finished leaf can outlive a writer and can coexist with the other
// unreturned frames. Each admitted slot funds its own retained share of this
// same token, including through the settlement/physical return cut.
fn model_attempt_proof_sealed_capacity(
  state : ModelState,
  slot : Int32,
  evidence : ModelAttemptEvidence,
) -> (Int64, Int64)? {
  let report = match state.physical_plans.get(slot) {
    Some(plan) => model_attempt_proof_report(plan)
    None => BaseProof
  }
  guard original_model_attempt_proof_capacity_current(state) &&
    model_attempt_proof_construction(state.task, report) is Some((prepaid, _)) &&
    settled_model_attempt_proof_retained_bytes(evidence) is Some(retained) &&
    retained <= prepaid else {
    return None
  }
  Some((prepaid, retained))
}

///|
fn settled_model_attempt_proof_retained_bytes(
  evidence : ModelAttemptEvidence,
) -> Int64? {
  guard @relation.preparation_representation_cost(model_attempt_proof_controls)
    is Some(controls) else {
    return None
  }
  let mut total = controls
  for original in [evidence.attempt, evidence.accounting, evidence.outcome] {
    guard @publication.run_evidence_value_representation_extent(
        original, 256, 8, 2147483647,
      )
      is Ok(extent) &&
      @publication_host.publication_protocol_extent_cost(extent) is Some(bytes) &&
      @relation.checked_preparation_add_product(total, bytes, 1L) is Some(next) else {
      return None
    }
    total = next
  }
  Some(total)
}

///|
/// Cleanup walks the actual stopped trace inventory only with its pre-send
/// Task-owned token. This issues no capacity, attempt, publication or current
/// authorization and keeps the legacy/unfunded path separately bounded.
pub fn funded_stopped_model_attempt_count(execution : ModelExecution) -> Int32? {
  guard @bounded.session_stopped(execution.session) &&
    !execution.state.reclaimed &&
    original_model_attempt_proof_capacity_current(execution.state) else {
    return None
  }
  Some(execution.state.attempt_slots.length())
}
