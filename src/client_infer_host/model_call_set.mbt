///|
/// Enable durable physical entry before any input or provider work. A Run
/// binding alone is never an implicit permit to bypass this Host boundary.
pub fn require_model_call_entry(
  active : Execution,
) -> Result[Unit, InvocationBindingIssue] {
  if active.reclaimed ||
    active.cancelled ||
    active.advancing ||
    !(active.phase is Input) ||
    !execution_input_unadvanced(active) ||
    !(active.source is Physical(_)) {
    return Err(IncompleteExecution)
  }
  active.durable_calls = true
  Ok(())
}

///|
pub fn prepared_call_set(active : Execution) -> @model.ModelPreparedCallSet? {
  if active.reclaimed ||
    active.cancelled ||
    active.advancing ||
    !(active.phase is Model) {
    return None
  }
  match active.model {
    Some(model) => @model.prepared_model_call_set(model)
    None => None
  }
}

///|
pub fn bind_model_scope(
  active : Execution,
  prepared : @model.ModelPreparedCallSet,
  scope : @publication.RunEvidenceValue,
  provider : @publication.RunEvidenceValue,
  expected : @publication.ModelInvocationBoundary,
) -> Result[@publication.BoundModelInvocationScope, InvocationBindingIssue] {
  guard !active.reclaimed &&
    !active.cancelled &&
    !active.advancing &&
    active.run_binding is Some(run) &&
    active.model is Some(model) &&
    @model.prepared_model_matches(prepared, model) &&
    @model.prepared_model_input_artifact(prepared) is Some(input) &&
    @model.prepared_model_call_count(prepared) is Some(count) else {
    return Err(ForeignRun)
  }
  let (task, _, _) = @publication_host.client_infer_occurrence_coordinates(
    active.occurrence,
  )
  guard active.plan is Some(plan) &&
    active.call_scope is Some(call_scope) &&
    expected.task_index == task.to_int64() &&
    expected.strategy_revision == 0L &&
    expected.inference_barrier_cid ==
    @publication_host.client_infer_plan_graph_barrier_cid(plan) &&
    @publication_host.client_infer_call_scope_unit_id(call_scope) ==
    Some(expected.unit_id) else {
    return Err(ForeignRun)
  }
  let slots = []
  for index in 0..<count {
    guard @model.prepared_model_call_at(prepared, index) is Some(call) else {
      return Err(IncompleteExecution)
    }
    slots.push(call)
  }
  let bound = match
    @publication_host.bind_client_model_invocation_scope(
      run.compiled,
      run.definition,
      scope,
      provider,
      input,
      slots,
      expected,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Evidence(issue))
  }
  if @model.bind_prepared_model_scope(prepared, bound) is Err(_) {
    return Err(ForeignRun)
  }
  Ok(bound)
}

///|
pub fn bind_model_dispatch(
  active : Execution,
  prepared : @model.ModelPreparedCallSet,
  admission : @publication_host.ClientInferDispatchAdmission,
  enter : (@model.ModelCallEntry) -> Bool,
) -> Result[Unit, InvocationBindingIssue] {
  guard !active.reclaimed &&
    !active.cancelled &&
    !active.advancing &&
    active.run_binding is Some(run) &&
    active.model is Some(model) &&
    @model.prepared_model_matches(prepared, model) &&
    @publication_host.client_infer_dispatch_matches_run(
      admission,
      run.compiled,
      run.definition,
    ) else {
    return Err(ForeignRun)
  }
  if @model.bind_prepared_model_dispatch(prepared, admission, enter) is Err(_) {
    return Err(ForeignRun)
  }
  active.dispatch_admission = Some(admission)
  Ok(())
}

///|
/// Private physical-port preparation, not an installed Host capability.
/// A synchronous Local component cannot suspend while an entry save is
/// pending. Only the Local component bound to the Host wake can do so.
pub fn bind_model_entry_persistence(
  active : Execution,
  prepared : @model.ModelPreparedCallSet,
  admission : @publication_host.ClientInferDispatchAdmission,
  begin : (@model.ModelCallEntry) -> @model.ModelCallEntryPersistence?,
) -> Result[Unit, InvocationBindingIssue] {
  guard !active.reclaimed &&
    !active.cancelled &&
    !active.advancing &&
    !(active.local_component_binding is Synchronous) &&
    active.run_binding is Some(run) &&
    active.model is Some(model) &&
    @model.prepared_model_matches(prepared, model) &&
    @publication_host.client_infer_dispatch_matches_run(
      admission,
      run.compiled,
      run.definition,
    ) else {
    return Err(ForeignRun)
  }
  if @model.bind_prepared_model_entry_persistence(prepared, admission, begin)
    is Err(_) {
    return Err(ForeignRun)
  }
  active.dispatch_admission = Some(admission)
  Ok(())
}

///|
pub fn call_settlement(active : Execution) -> @model.ModelCallSettlement? {
  if active.reclaimed || active.advancing {
    None
  } else {
    match active.model {
      Some(model) => @model.model_call_settlement(model)
      None => None
    }
  }
}

///|
/// Optional observation is bound to the existing live Run and Model owner.
/// This does not grant physical entry or reconstruct any historical attempt.
pub fn bind_model_observation(
  active : Execution,
  prepared : @model.ModelPreparedCallSet,
  observe : (@model.ModelPhysicalObservation) -> Unit,
) -> Bool {
  guard !active.reclaimed &&
    !active.cancelled &&
    !active.advancing &&
    active.run_binding is Some(_) &&
    active.model is Some(model) &&
    @model.prepared_model_matches(prepared, model) else {
    return false
  }
  @model.bind_prepared_model_observation(prepared, observe)
}

///|
pub fn unknown_calls(active : Execution) -> Bool {
  active.model.map(@model.model_execution_unknown_calls).unwrap_or(false)
}

///|
pub fn stopped_calls_resolved_except_unsent(
  active : Execution,
  entry : @model.ModelCallEntry,
) -> Bool {
  active.model is Some(model) &&
  @model.stopped_model_calls_resolved_except_unsent(model, entry)
}

///|
pub fn stopped_attempt_slot(active : Execution, index : Int32) -> Int32? {
  match active.model {
    Some(model) => @model.stopped_model_attempt_slot(model, index)
    None => None
  }
}

///|
/// The verified Journal prefix only removes send eligibility. Fund both
/// copies on the started original Read before making the first one. Saved
/// responses and unknown attempts still undergo their original proof checks.
pub fn restrict_model_send_slots(
  active : Execution,
  inventory : @model.ModelCallRecoveryInventory,
) -> Result[Unit, Issue] {
  guard active.durable_calls &&
    !active.reclaimed &&
    !active.cancelled &&
    !active.advancing &&
    execution_input_unadvanced(active) &&
    active.model_send_mask is None &&
    active.identity_body is Some(body) else {
    return Err(InvalidAdvance)
  }
  let count = inventory.slots
  active.advancing = true
  defer {
    active.advancing = false
  }
  guard restored_model_send_originals_match(active, count) else {
    return Err(InvalidAdvance)
  }
  guard @relation.preparation_array_representation(
      2L,
      2L * count.to_int64(),
      true,
    )
    is Some(arrays) &&
    @relation.preparation_representation_cost({
      ..arrays,
      record_headers: arrays.record_headers + 12L,
      reference_slots: arrays.reference_slots + 24L,
      scalar_words: arrays.scalar_words + 16L,
    })
    is Some(bytes) &&
    @relation.execution_capacity(bytes, bytes) is Some(next) else {
    return Err(InvalidAdvance)
  }
  match grow_original_infer_facts_span(active, next) {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  guard restored_model_send_originals_match(active, count) &&
    active.identity_body is Some(current) &&
    physical_equal(current, body) &&
    !active.cancelled &&
    !active.reclaimed &&
    execution_input_unadvanced(active) else {
    return Err(InvalidAdvance)
  }
  active.model_send_mask = Some(
    Array::makei(count, slot => inventory.allows_new_entry(slot)),
  )
  Ok(())
}

///|
fn restored_model_send_originals_match(
  active : Execution,
  count : Int32,
) -> Bool {
  guard count >= 0 &&
    active.original_preparation is Some(original) &&
    original.read is Claimed(_) &&
    active.run_binding is Some(bound) &&
    active.plan is Some(plan) else {
    return false
  }
  // A saved input already has a checked extent. A successor may still be
  // computing its input; Model startup compares its actual row count to the
  // verified Journal inventory before any eligible slot can be sent.
  match active.saved_call_scope {
    None => true
    Some(saved) =>
      @input.client_infer_completed_input(active.input) is Some(input) &&
      @relation.completed_row_count(input) == count &&
      @publication_host.client_infer_saved_call_scope_matches_originals(
        saved,
        bound.compiled,
        bound.definition,
        active.occurrence,
        plan,
      )
  }
}

///|
pub fn model_cleanup_progress(active : Execution) -> Int32 {
  active.model.map(@model.model_cleanup_progress).unwrap_or(0)
}

///|
/// Actual stopped traces with the SAME Task's pre-send proof reservation.
/// This selects no new cleanup/publication grant after cancellation.
pub fn funded_stopped_attempt_count(active : Execution) -> Int32? {
  if active.reclaimed {
    return None
  }
  match active.model {
    None => None
    Some(model) => @model.funded_stopped_model_attempt_count(model)
  }
}
