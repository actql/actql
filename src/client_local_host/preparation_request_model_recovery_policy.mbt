///|
// Keep the measured verifier work on the same recovered Request. This grows
// its working reservation under the existing limits, without a second Ledger.
fn[I] reserve_model_recovery_policy_inventory(
  owner : ClientRequestPreparation[I],
  input : I,
  inventory : @execution.PreparationRepresentationUnits,
) -> Bool {
  guard @execution.preparation_representation_cost(inventory) is Some(bytes) &&
    @resources.preparation_capacity_working_extents(owner.capacity, input)
    is Ok((r, e)) &&
    @execution.checked_preparation_add_product(r, bytes, 1L) is Some(next_r) &&
    @execution.checked_preparation_add_product(e, bytes, 1L) is Some(next_e) else {
    return false
  }
  @resources.reserve_working_preparation_phase(
    owner.capacity,
    input,
    next_r,
    next_e,
  )
  is Ok(_)
}

///|
pub async fn[I] verify_request_model_recovery_policies(
  owner : ClientRequestPreparation[I],
  input : I,
  request : @publication_host.ClientRequestIdentity,
  definition : @publication.PublicationContract,
  prepared : @publication_host.PreparedClientProgram,
  saved_binding : String?,
  limits : @checked.CompileLimits,
  verify : async (String) -> String?,
) -> Result[@publication_host.ClientInferRestoredRequestPolicies?, String] {
  guard @publication_host.client_infer_request_value_policy_binding_sha256(
      prepared,
    )
    is Some(_) else {
    return Ok(None)
  }
  guard saved_binding is Some(binding) else {
    return Err("InstalledModelRequestValuePolicyBindingMissing")
  }
  let identity = @publication_host.prepared_client_identity(prepared)
  guard request_model_recovery_ledger(owner, input, request, definition)
    is Ok(_) &&
    identity.program_definition_cid ==
    @publication_host.client_request_program_cid(request) &&
    identity.parameter_values_cid ==
    @publication_host.client_request_parameters_cid(request) else {
    return Err("InstalledModelRecoveryPreparationUnavailable")
  }
  let original = @strategy.graph_program(
    @publication_host.prepared_client_graph(prepared),
  )
  guard request_policy_subject_prelude_inventory(original, None, limits)
    is Some((inventory, inspection)) &&
    request_policy_subject_work_limit(inspection, limits) is Some(maximum) else {
    return Err("InstalledModelRecoveryPreparationUnavailable")
  }
  owner.phase = Selecting
  defer (if owner.phase == Selecting { owner.phase = ModelRecovery })
  guard reserve_model_recovery_policy_inventory(owner, input, inventory) else {
    return Err("InstalledModelRecoveryPreparationUnavailable")
  }
  let subjects = @checked.begin_request_policy_subjects(
    original,
    limits,
    cumulative_work=Some(maximum - inspection.to_int64()),
  ) catch {
    _ => return Err("InstalledModelRecoveryPreparationUnavailable")
  }
  defer @checked.retire_request_policy_subjects(subjects)
  try {
    @checked.measure_request_policy_subjects(subjects)
    let count = @checked.request_policy_subject_count(subjects)
    if count == 0 {
      return if @publication_host.client_infer_request_value_policy_binding_sha256(
          prepared,
        ) ==
        Some(binding) {
        Ok(None)
      } else {
        Err("InstalledModelRequestValuePolicyChanged")
      }
    }
    guard request_policy_subject_output_inventory(subjects) is Some(output) &&
      reserve_model_recovery_policy_inventory(owner, input, output) else {
      return Err("InstalledModelRecoveryPreparationUnavailable")
    }
    @checked.construct_request_policy_subjects(subjects)
    let evidence = []
    for index in 0..<count {
      let wire = @checked.request_policy_subject_wire(subjects, index)
      let selected = verify(wire)
      guard owner.phase == Selecting &&
        @resources.check_working_preparation_capacity_current(
          owner.capacity,
          input,
        )
        is Ok(_) else {
        return Err("InstalledModelRecoveryPreparationUnavailable")
      }
      let bound = @checked.bind_prepared_request_policy_subject(
        subjects, index, selected,
      ) catch {
        _ => return Err("InstalledModelRequestValuePolicyChanged")
      }
      guard bound is Some(proof) else {
        return Err("InstalledModelRequestValuePolicyChanged")
      }
      evidence.push(proof)
    }
    match
      @publication_host.client_infer_restore_request_policies(
        prepared, evidence, binding, limits,
      ) {
      Some(policies) => Ok(Some(policies))
      None => Err("InstalledModelRequestValuePolicyChanged")
    }
  } catch {
    _ => Err("InstalledModelRecoveryPreparationUnavailable")
  }
}
