///|
pub struct NativeEvaluationSlot {
  index : Int32
  slot : String
  attempt : String
  bundle : String
  geometry : (Int32, Int32, Int32)
}

///|
pub fn NativeClientMockModelWork::select_evaluation(
  self : Self,
  targets : Array[String],
) -> Unit {
  if !self.closed &&
    !self.closing &&
    (match self.resumption {
      None => true
      Some({ mode: ClaimedModel, owner: CheckpointOwner(claim), .. }) =>
        claim.original.inventory.slots.iter().all(slot => slot is Untouched)
      _ => false
    }) &&
    self.active is None &&
    @host.client_infer_occurrence_target_name(self.graph.occurrence)
    is Some(target) &&
    targets.contains(target) {
    self.evidence_slots = Some([])
  }
}

///|
pub fn NativeClientMockModelWork::evaluation_current(self : Self) -> Bool {
  guard self.evidence_slots is Some(_) &&
    self.observation_original() is Some(_) &&
    self.scope is Some(scope) else {
    return false
  }
  let boundary = @publication.model_invocation_scope_boundary(scope)
  self.capture.with_current_adoption_material_in_original_read((
    host,
    material,
    _,
  ) => {
    self
    .current_model_execution_account(host, material)
    .map(account => {
      account.configuration_cid() == boundary.configuration_cid &&
      account.account_id() == boundary.account_id &&
      boundary.principal == self.principal &&
      @authorization.evaluate_account(account, {
        principal: self.principal,
        connection: boundary.connection,
        resource: boundary.resource,
        operation: "model_raw_capture",
      })
      is Allow(_)
    })
  })
  is Ok(true)
}

///|
pub struct NativeEvaluationInventory {
  target : String
  run_id : String
  definition : String
  authority : String
  program : String
  provider : String
  task : String
  policy : (String, String, String)
  slots : Array[NativeEvaluationSlot]
}

///|
pub fn NativeClientMockModelWork::evaluation_inventory(
  self : Self,
) -> NativeEvaluationInventory? {
  guard self.observation_original() is Some(_) &&
    self.evidence_slots is Some(slots) &&
    self.active is Some(active) &&
    self.publication_capacity is Some(capacity) &&
    self.scope is Some(scope) &&
    @host.client_infer_occurrence_target_name(self.graph.occurrence)
    is Some(target) &&
    @publication.run_definition_run_id(self.definition) is Ok(run_id) &&
    @infer.original_infer_capture_inventory_capacity(active, capacity)
    is Ok((count, r, e)) &&
    count > 0 &&
    count == slots.length() &&
    @publication.model_invocation_scope_slot_count(scope) == count &&
    @execution.checked_preparation_add_product(self.publication_retained, r, 1L)
    is Some(retained) &&
    @execution.checked_preparation_add_product(
      self.publication_execution,
      e,
      1L,
    )
    is Some(execution) &&
    @infer.grow_original_infer_publication_capacity(
      active, capacity, retained, execution,
    )
    is Ok(_) else {
    return None
  }
  self.publication_retained = retained
  self.publication_execution = execution
  let task = @environment.model_task_identity(
      @environment.model_execution_task(self.graph.execution),
    ).2
  for i, entry in slots {
    guard entry.index == i &&
      @publication.model_invocation_scope_slot(scope, i) is Some((slot, cid, _)) &&
      slot == entry.slot &&
      cid == task &&
      @infer.attempt_evidence(active, i) is Ok(proof) &&
      @publication.run_evidence_value_identity(
        @model.model_attempt_identity(proof),
      ) ==
      entry.attempt &&
      @infer.invocation_evidence(active, i) is Some(_) else {
      return None
    }
  }
  guard @host.client_compiled_run_evaluation_policy_body(self.compiled)
    is Some(policy) else {
    return None
  }
  Some({
    target,
    run_id,
    definition: @publication.publication_contract_identity(self.definition),
    authority: @host.client_request_authority_scope_cid(self.request),
    program: @host.client_request_program_cid(self.request),
    provider: @publication.model_invocation_scope_provider_cid(scope),
    task,
    policy,
    slots,
  })
}

///|
// Read only after the asynchronous decision. Never rebuild a logical request
// from stored call JSON or claim that a logical frame is a rendered prompt.
pub fn NativeClientMockModelWork::evaluation_wire(
  self : Self,
  index : Int32,
  kind : String,
  remaining : Int32,
) -> (String, String, Int32)? {
  guard self.evaluation_current() &&
    remaining > 0 &&
    self.evidence_slots is Some(slots) &&
    slots.get(index) is Some(entry) &&
    self.active is Some(active) &&
    self.publication_capacity is Some(capacity) &&
    self.scope is Some(scope) &&
    @publication.model_invocation_scope_slot(scope, index)
    is Some((slot, _, semantic)) &&
    slot == entry.slot &&
    @infer.acquire_capture(active) is Some(capture) else {
    return None
  }
  defer ignore(@model.release_verified_model_capture(capture))
  guard @model.verified_model_capture_call_at(capture, index) is Some(original) &&
    @publication.run_evidence_value_identity(original) == slot else {
    return None
  }
  let wire = {
    let limit = Int32::min(65536, remaining)
    guard kind == "typed-input" &&
      self.prepared is Some(prepared) &&
      @model.verified_model_capture_outcome(capture, index) == Some("ok") &&
      @model.prepared_model_request(prepared, index) is Some(request) &&
      request.slot_cid == slot &&
      request.fixed_request_cid == semantic &&
      @model.client_program_model_request_input_frame_geometry(request, limit)
      is Ok(layout) &&
      @local.client_effect_model_evidence_copy_capacity(
        entry.geometry.0,
        entry.geometry.1,
        entry.geometry.2,
        layout,
        0,
        1,
      )
      is Some(cost) else {
      return None
    }
    // One copy window is reused after each awaited handoff.
    guard @execution.checked_preparation_add_product(
        self.publication_retained,
        @execution.execution_capacity_retained_bytes(cost),
        1L,
      )
      is Some(r) &&
      @execution.checked_preparation_add_product(
        self.publication_execution,
        @execution.execution_capacity_execution_bytes(cost),
        1L,
      )
      is Some(e) &&
      @infer.grow_original_infer_publication_capacity(active, capacity, r, e)
      is Ok(_) else {
      return None
    }
    guard @model.client_program_model_request_input_frame_bounded(
        request, limit,
      )
      is Some(wire) else {
      return None
    }
    wire
  }
  @scalar.utf8_length_within(wire, remaining).map(size => (semantic, wire, size))
}

///|
// The caller retires the usage child before returning this exact capture.
pub fn NativeClientMockModelWork::begin_evaluation_usage(
  self : Self,
  limit : Int32,
) -> (@infer.OriginalInferUsagePublication, @model.VerifiedModelCapture)? {
  guard self.active is Some(active) &&
    self.publication_capacity is Some(capacity) &&
    @infer.acquire_capture(active) is Some(capture) else {
    return None
  }
  match
    @infer.begin_original_infer_usage_publication(
      active,
      capacity,
      capture,
      self.publication_retained,
      self.publication_execution,
      limit,
    ) {
    Ok(usage) => Some((usage, capture))
    Err(_) => {
      ignore(@model.release_verified_model_capture(capture))
      None
    }
  }
}

///|
pub fn NativeClientMockModelWork::evaluation_semantic(
  self : Self,
  index : Int32,
) -> String? {
  guard self.scope is Some(scope) &&
    self.evidence_slots is Some(slots) &&
    slots.get(index) is Some(entry) &&
    @publication.model_invocation_scope_slot(scope, index)
    is Some((slot, _, semantic)) &&
    slot == entry.slot else {
    return None
  }
  Some(semantic)
}
