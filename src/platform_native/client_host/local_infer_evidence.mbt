///|
pub struct NativeEvaluationSlot {
  index : Int32
  slot : String
  attempt : String
  bundle : String
  geometry : (Int32, Int32, Int32)
  priv wire : String?
}

///|
pub fn NativeClientMockModelWork::select_evaluation(
  self : Self,
  targets : Array[String],
  full~ : Bool = false,
  preparation~ : NativeModelEvaluationPreflight? = None,
) -> Unit {
  if !self.closed &&
    !self.closing &&
    (match self.resumption {
      None => true
      Some({ mode: ClaimedModel, owner: CheckpointOwner(_), .. }) => true
      Some(resumed) if full && resumed.completion_only() =>
        resumed.input() is Some({ evaluation: Some(_), .. })
      Some(resumed) => resumed.direct_successor()
    }) &&
    self.active is None &&
    @host.client_infer_occurrence_target_name(self.graph.occurrence)
    is Some(target) &&
    targets.contains(target) {
    self.full_evaluation = full
    self.evidence_slots = Some([])
    if full && @host.prepared_client_has_checked_sources(self.compiled.owner) {
      self.evaluation_preparation = preparation.map(configuration => {
        configuration,
        decision: None,
        receipt: None,
      })
    }
  }
}

///|
pub fn NativeClientMockModelWork::evaluation_current(
  self : Self,
  view : NativeEvaluationInventory,
) -> Bool {
  guard !self.closing &&
    !self.closed &&
    !self.advancing &&
    self.evidence_slots is Some(slots) &&
    physical_equal(view.slots, slots) &&
    self.active is Some(active) &&
    physical_equal(view.active, active) &&
    self.publication_capacity is Some(_) &&
    view.issuer.observation is Some(observation) &&
    physical_equal(observation, view.observation) &&
    view.issuer.observation_original() is Some(_) &&
    self.scope is Some(scope) &&
    physical_equal(scope, view.scope) else {
    return false
  }
  self.evaluation_scope_current(view.scope)
}

///|
fn NativeClientMockModelWork::evaluation_scope_current(
  self : Self,
  scope : @publication.BoundModelInvocationScope,
) -> Bool {
  guard @values.timestamp_epoch_milliseconds(
      @publication.model_invocation_scope_valid_until(scope),
    )
    is Some(until) &&
    @env.now().reinterpret_as_int64() < until else {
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
pub fn NativeClientMockModelWork::evaluation_subject(
  self : Self,
  fresh~ : Self? = None,
) -> (String, String, String)? {
  // A completed predecessor owns no new Entry. Only the first publication
  // with a newly entered sibling can report its missing inventory. Never
  // select its old response for capture or issue a receipt on a cold read.
  if !self.evaluation_processed {
    guard self.resumption is Some(resumed) &&
      resumed.completion_only() &&
      fresh is Some(work) &&
      work.evaluation_processed &&
      !work.closed &&
      !work.closing &&
      physical_equal(self.capture, work.capture) &&
      physical_equal(self.definition, work.definition) &&
      physical_equal(self.request, work.request) else {
      return None
    }
  }
  guard !self.closed &&
    !self.closing &&
    @host.client_infer_occurrence_target_name(self.graph.occurrence)
    is Some(target) else {
    return None
  }
  Some(
    (
      target,
      @publication.publication_contract_identity(self.definition),
      @host.client_request_authority_scope_cid(self.request),
    ),
  )
}

///|
pub struct NativeEvaluationInventory {
  priv issuer : NativeClientMockModelWork
  priv observation : @infer.ObservationIssuance
  priv active : @infer.Execution
  priv scope : @publication.BoundModelInvocationScope
  run_id : String
  program : String
  provider : String
  task : String
  policy : (String, String, String)
  slots : Array[NativeEvaluationSlot]
}

///|
/// The completed Run has one observation issuer for its Model group. Verify
/// exact membership before projecting the Work's own Scope and acknowledged
/// slots. The issuer's Ledger can quote an unfunded ordinary sibling, while
/// its publication reservation must be owned by that sibling.
pub fn NativeClientMockModelWork::evaluation_inventory(
  self : Self,
  issuer : Self,
) -> NativeEvaluationInventory? {
  guard !self.closing &&
    !self.closed &&
    !self.advancing &&
    physical_equal(self.capture, issuer.capture) &&
    physical_equal(self.definition, issuer.definition) &&
    physical_equal(self.request, issuer.request) &&
    issuer.observation_original() is Some(_) &&
    issuer.observation is Some(observation) &&
    self.evidence_slots is Some(slots) &&
    self.active is Some(active) &&
    @infer.observation_issuance_owner_slot_offset(observation, active)
    is Some(_) &&
    issuer.publication_capacity is Some(issuer_capacity) &&
    self.scope is Some(scope) &&
    self.prepared is Some(prepared) &&
    @model.prepared_model_scope(prepared) is Some(bound) &&
    physical_equal(scope, bound) &&
    @publication.run_definition_run_id(self.definition) is Ok(run_id) &&
    @infer.original_infer_capture_inventory_capacity(
      active,
      self.publication_capacity.unwrap_or(issuer_capacity),
    )
    is Ok((count, r, e)) &&
    count > 0 &&
    count == slots.length() &&
    @publication.model_invocation_scope_slot_count(scope) == count else {
    return None
  }
  let (retained, execution) = match self.publication_capacity {
    Some(capacity) => {
      guard @execution.checked_preparation_add_product(
          self.publication_retained,
          r,
          1L,
        )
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
      (retained, execution)
    }
    None => {
      // File Effect Work already supplies the reservation for its receipt.
      // An ordinary sibling reserves the measured inventory on the same Run
      // Ledger. Its later capture must use its own Model and CallScope.
      guard issuer.grouped_observation_extent is None &&
        @infer.reserve_original_infer_publication_capacity(active, r, e)
        is Ok(capacity) else {
        return None
      }
      self.publication_capacity = Some(capacity)
      (
        @model.original_model_publication_retained_bytes(capacity),
        @model.original_model_publication_execution_bytes(capacity),
      )
    }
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
    issuer,
    observation,
    active,
    scope,
    run_id,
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
  view : NativeEvaluationInventory,
  capture : @model.VerifiedModelCapture,
  index : Int32,
  kind : String,
  remaining : Int32,
  audience : @host.ClientModelEvaluationAudience,
) -> Result[@model.ModelEvaluationWires, @model.ModelUsageCompletion] {
  guard self.evaluation_current(view) &&
    remaining > 0 &&
    self.evidence_slots is Some(slots) &&
    slots.get(index) is Some(entry) &&
    self.active is Some(active) &&
    self.publication_capacity is Some(capacity) &&
    self.scope is Some(scope) &&
    @publication.model_invocation_scope_slot(scope, index)
    is Some((slot, _, semantic)) &&
    slot == entry.slot else {
    return Err(RequiredUnavailable)
  }
  guard @model.verified_model_capture_call_at(capture, index) is Some(original) &&
    @publication.run_evidence_value_identity(original) == slot else {
    return Err(RequiredUnavailable)
  }
  let full = kind == "full"
  let limit = Int32::min(65536, remaining)
  guard (kind == "typed-input" || full) &&
    self.prepared is Some(prepared) &&
    @model.verified_model_capture_outcome(capture, index) == Some("ok") &&
    @model.prepared_model_request(prepared, index) is Some(request) &&
    request.slot_cid == slot &&
    request.fixed_request_cid == semantic else {
    return Err(RequiredUnavailable)
  }
  let physical = if full {
    guard self.full_evaluation && entry.wire is Some(_) else {
      return Err(RequiredUnavailable)
    }
    let original = if @infer.evaluation_request(active, index)
      is Some((projected, evidence)) &&
      physical_equal(projected, request) {
      Some(evidence)
    } else {
      self.resumption
      .bind(resumed => resumed.input())
      .bind(input => {
        input.evaluation.bind(saved => {
          saved
          .original_at(scope, audience, index)
          .map(pair => { rendered_input: pair.0, context_manifest: pair.1, })
        })
      })
    }
    guard original is Some(_) else { return Err(RequiredUnavailable) }
    original
  } else {
    None
  }
  let units = physical
    .map(evidence => {
      evidence.rendered_input.length().to_int64() +
      evidence.context_manifest.length().to_int64()
    })
    .unwrap_or(0L)
  if units > remaining.to_int64() {
    return Err(BudgetExceeded)
  }
  guard @model.client_program_model_request_input_frame_geometry(request, limit)
    is Ok(layout) &&
    @local.client_effect_model_evidence_copy_capacity(
      entry.geometry.0,
      entry.geometry.1,
      entry.geometry.2,
      layout,
      units.to_int(),
      1,
    )
    is Some(cost) else {
    return Err(RequiredUnavailable)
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
    return Err(RequiredUnavailable)
  }
  guard @model.client_program_model_request_input_frame_bounded(request, limit)
    is Some(wire) else {
    return Err(RequiredUnavailable)
  }
  guard physical is Some(evidence) else { return Ok(InputWire(wire)) }
  guard entry.wire is Some(bundle) &&
    @infer.invocation_evidence(active, index) is Some(invocation) else {
    return Err(RequiredUnavailable)
  }
  entry.full_wires(bundle, invocation, original, wire, evidence, remaining)
}

///|
/// Read the single-slot bundle selected at the Store and Journal ACK.
/// The typed response and validation refer to this same physical attempt.
fn NativeEvaluationSlot::full_wires(
  self : Self,
  bundle : String,
  invocation : @publication.RunEvidenceValue,
  call : @publication.RunEvidenceValue,
  input : String,
  physical : @model.ModelPhysicalRequestEvidence,
  remaining : Int32,
) -> Result[@model.ModelEvaluationWires, @model.ModelUsageCompletion] {
  let (bytes, nodes, depth) = self.geometry
  guard @publication.read_model_capture_bundle(
      bundle,
      self.bundle,
      bytes,
      nodes,
      depth,
    )
    is Ok(read) else {
    return Err(RequiredUnavailable)
  }
  defer ignore(@publication.release_model_capture_bundle_read(read))
  guard @publication.model_capture_bundle_count(read) == 1 &&
    @publication.model_capture_bundle_record(read, 0) is Ok(record) &&
    @publication.run_evidence_value_identity(
      @publication.model_capture_record_evidence(record),
    ) ==
    @publication.run_evidence_value_identity(invocation) &&
    @publication.model_capture_record_text(
      record, "validated_structured_output_cid",
    )
    is Some(cid) else {
    return Err(RequiredUnavailable)
  }
  try {
    let output = @encode.writer(remaining, nodes, depth)
    @encode.begin_object(output)
    @encode.key(output, "outcome")
    @encode.string_value(output, "ok")
    @encode.key(output, "validatedOutputCid")
    @encode.string_value(output, cid)
    @encode.key(output, "value")
    @canonical.emit_value(
      @publication.model_capture_record_response(record),
      output,
    )
    @encode.end_object(output)
    let typed = @encode.finish(output)
    let validation = @encode.writer(remaining, nodes, depth)
    @encode.begin_object(validation)
    @encode.key(validation, "callWire")
    @encode.string_value(validation, @publication.run_evidence_value_json(call))
    @encode.key(validation, "captureBundleWire")
    @encode.string_value(validation, bundle)
    @encode.key(validation, "evidence")
    @canonical.emit_value(
      @publication.run_evidence_value_data(invocation),
      validation,
    )
    @encode.key(validation, "outcome")
    @encode.string_value(validation, "accepted")
    @encode.end_object(validation)
    Ok(
      FullWires(
        input,
        typed,
        physical.rendered_input,
        physical.context_manifest,
        @encode.finish(validation),
      ),
    )
  } catch {
    _ => Err(BudgetExceeded)
  }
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
