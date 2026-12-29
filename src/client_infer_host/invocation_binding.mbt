///|
/// Exact completed execution-to-Run binding for the initial INFER route.
/// Structural observation verification is retained separately from admission
/// of attempts, accounting, egress and private Store custody. A publisher must
/// still obtain those authorities before it can commit a Named Result.
struct ExecutionRunBinding {
  compiled : @publication_host.ClientCompiledRun
  definition : @publication.PublicationContract
}

///|
pub struct InvocationBinding {
  output_use : OutputUse
  observation : @publication.RunEvidenceValue
  invocation : @publication.PublicationContract
  issuance : ObservationIssuance
}

///|
#derive(Eq, Debug)
pub(all) enum InvocationBindingIssue {
  ForeignRun
  IncompleteExecution
  UnverifiedSlots
  Evidence(@publication.RunEvidenceValueIssue)
}

///|
/// The installed Run owner binds its checked admission before the first
/// advance. Completed work cannot be retroactively adopted by another Run.
/// This grants neither model egress nor publication permission.
pub fn bind_run(
  active : Execution,
  compiled : @publication_host.ClientCompiledRun,
  definition : @publication.PublicationContract,
) -> Result[Unit, InvocationBindingIssue] {
  if !@publication_host.client_infer_occurrence_matches_compiled_run(
      active.occurrence,
      compiled,
    ) ||
    @publication_host.check_client_compiled_run_definition(compiled, definition)
    is Err(_) {
    return Err(ForeignRun)
  }
  guard active.plan is Some(plan) &&
    @publication_host.client_compiled_run_has_infer(compiled, plan) else {
    return Err(ForeignRun)
  }
  if active.serialized_generation is Some(generation) &&
    @publication_host.client_serialization_generation_capture_for(
      generation, compiled, definition,
    )
    is None {
    return Err(ForeignRun)
  }
  if active.saved_call_scope is Some(saved) &&
    !@publication_host.client_infer_saved_call_scope_matches_run(
      saved, compiled, definition,
    ) {
    return Err(ForeignRun)
  }
  if active.reclaimed || active.cancelled || active.advancing {
    return Err(IncompleteExecution)
  }
  if active.run_binding is Some(bound) {
    if physical_equal(bound.compiled, compiled) &&
      @publication.publication_contract_identity(bound.definition) ==
      @publication.publication_contract_identity(definition) {
      return Ok(())
    }
    return Err(ForeignRun)
  }
  if !(active.phase is Input) || !execution_input_unadvanced(active) {
    return Err(IncompleteExecution)
  }
  active.run_binding = Some({ compiled, definition, })
  Ok(())
}

///|
/// Bind existing dispatch authority before any progress; evidence cannot
/// retrospectively legitimize a physical call. Replay never needs this.
pub fn bind_dispatch_admission(
  active : Execution,
  admission : @publication_host.ClientInferDispatchAdmission,
) -> Result[Unit, InvocationBindingIssue] {
  guard active.run_binding is Some(bound) &&
    @publication_host.client_infer_dispatch_matches_run(
      admission,
      bound.compiled,
      bound.definition,
    ) else {
    return Err(ForeignRun)
  }
  if active.reclaimed ||
    active.cancelled ||
    active.advancing ||
    !(active.phase is Input) ||
    !execution_input_unadvanced(active) ||
    !(active.source is Physical(_)) ||
    active.dispatch_admission is Some(_) {
    return Err(IncompleteExecution)
  }
  active.dispatch_admission = Some(admission)
  Ok(())
}

///|
pub fn stopped_attempt_count(active : Execution) -> Int32? {
  if active.reclaimed || !(active.phase is Terminal) {
    return None
  }
  match active.model {
    Some(model) => @model.stopped_model_attempt_count(model)
    None => Some(0)
  }
}

///|
pub fn attempt_evidence(
  active : Execution,
  slot : Int32,
) -> Result[@model.ModelAttemptEvidence, @model.ModelExecutionIssue] {
  guard active.model is Some(model) else { return Err(@model.OutputIdentity) }
  @model.model_execution_attempt_evidence(model, slot)
}

///|
/// Same original stopped Model cleanup observation, before immutable proof.
/// Reader retirement is neither a successful Run nor physical cleanup ACK.
pub fn advance_stopped_attempt_raw_usage(
  active : Execution,
  slot : Int32,
  quantum : Int32,
) -> Result[
  (Bool, Int64, @model.ModelExecutionIssue?),
  @model.ModelExecutionIssue,
] {
  guard !active.reclaimed &&
    !active.advancing &&
    active.phase is Terminal &&
    active.model is Some(model) else {
    return Err(@model.OutputIdentity)
  }
  active.advancing = true
  let result = @model.advance_model_stopped_raw_usage(model, slot, quantum)
  active.advancing = false
  result
}

///|
pub fn issued_slot_capture(
  active : Execution,
  slot : Int32,
) -> Result[@publication.RunEvidenceValue, @model.ModelExecutionIssue] {
  guard active.model is Some(model) else { return Err(@model.OutputIdentity) }
  @model.model_execution_issued_slot_capture(model, slot)
}

///|
pub fn issued_attachment_admission(
  active : Execution,
  slot : Int32,
) -> Result[@publication.RunEvidenceValue?, @model.ModelExecutionIssue] {
  guard active.model is Some(model) else { return Err(@model.OutputIdentity) }
  @model.model_execution_issued_attachment_admission(model, slot)
}

///|
/// Independent publication custody does not revoke another output consumer.
pub fn invocation_binding_output(
  binding : InvocationBinding,
) -> @relation.CompletedOutput? {
  if !invocation_binding_available(binding) {
    return None
  }
  output(binding.output_use)
}

///|
fn invocation_binding_available(binding : InvocationBinding) -> Bool {
  !binding.output_use.released &&
  !binding.output_use.owner.reclaimed &&
  observation_issuance_value(binding.issuance) is Some(_)
}

///|
pub fn invocation_binding_observation(
  binding : InvocationBinding,
) -> @publication.RunEvidenceValue? {
  if !invocation_binding_available(binding) {
    None
  } else {
    Some(binding.observation)
  }
}

///|
pub fn invocation_binding_invocation(
  binding : InvocationBinding,
) -> @publication.PublicationContract? {
  if !invocation_binding_available(binding) {
    None
  } else {
    Some(binding.invocation)
  }
}

///|
pub fn release_invocation_binding(binding : InvocationBinding) -> Bool {
  if !release_output(binding.output_use) {
    return false
  }
  binding.issuance.uses -= 1
  true
}
