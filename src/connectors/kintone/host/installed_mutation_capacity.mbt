///|
priv struct KintoneInstalledMutationCapacity {
  form : @execution.ExecutionCapacity
  request : @execution.ExecutionCapacity
  target : @execution.ExecutionCapacity
  restore : @execution.ExecutionCapacity
  response : @execution.ExecutionCapacity
}

///|
fn KintoneInstalledMutationOriginal::mutation_capacity(
  self : Self,
  limits : KintoneInstalledMutationLimits,
) -> KintoneInstalledMutationCapacity? {
  let profile = self.profile
  let bytes = profile.form.max_bytes
  let input = profile.max_request_bytes
  let values = profile.values
  let pages = limits.pages
  let request = limits.request
  let response = limits.response
  let (form, propose, target, write, outcome) = match self.mapping {
    Delete(mapping) =>
      (
        record_delete_form_construction_capacity(mapping, bytes, profile.form),
        record_delete_target_read_construction_capacity(
          mapping,
          profile.form.max_fields,
          request,
        ),
        record_delete_target_construction_capacity(
          mapping, bytes, pages, values, response,
        ),
        // The existing DELETE target constructor also produces the conditional body.
        @execution.execution_capacity(0L, 0L),
        record_delete_response_construction_capacity(mapping, bytes, response),
      )
    Update(mapping) =>
      (
        record_update_form_construction_capacity(mapping, bytes, profile.form),
        record_update_proposal_construction_capacity(
          mapping,
          input,
          limits.write,
          request,
        ),
        record_update_target_construction_capacity(
          mapping, bytes, pages, values, response,
        ),
        record_update_finalization_construction_capacity(mapping, request),
        record_update_response_construction_capacity(mapping, bytes, response),
      )
    Upsert(mapping) =>
      (
        record_key_upsert_form_construction_capacity(
          mapping,
          bytes,
          profile.form,
        ),
        record_key_upsert_proposal_construction_capacity(
          mapping,
          input,
          limits.write,
          request,
          limits.lookup,
        ),
        record_key_upsert_before_construction_capacity(
          mapping, bytes, pages, values, response,
        ),
        record_key_upsert_finalization_construction_capacity(
          mapping,
          limits.write,
          request,
        ),
        record_key_upsert_response_construction_capacity(
          mapping, bytes, response,
        ),
      )
  }
  let recovery_units = Int64::min(
    kintone_mutation_recovery_bytes.to_int64(),
    4L * ((bytes.to_int64() + 2L) / 3L),
  )
  // The borrowed provider bytes are already charged to the Host. This quote
  // covers the Base64 representation, copies during restore, and row CIDs.
  guard @execution.preparation_representation_cost({
      record_headers: 24L,
      reference_slots: 80L,
      scalar_words: 16L,
      owned_utf16_units: 2L * recovery_units + 8L * input.to_int64() + 512L,
      owned_wire_bytes: bytes.to_int64() + input.to_int64(),
    })
    is Some(workspace) &&
    @execution.execution_capacity(2L * recovery_units + 512L, workspace)
    is Some(wire) &&
    @execution.preparation_representation_cost({
      record_headers: 16L,
      reference_slots: 48L,
      scalar_words: 16L,
      owned_utf16_units: 6L * input.to_int64() + 512L,
      owned_wire_bytes: input.to_int64(),
    })
    is Some(correlation_workspace) &&
    @execution.execution_capacity(512L, correlation_workspace)
    is Some(correlation) &&
    form is Some(form) &&
    propose is Some(propose) &&
    target is Some(target) &&
    write is Some(write) &&
    outcome is Some(outcome) &&
    @execution.add_execution_capacity(propose, correlation) is Some(request) &&
    @execution.add_execution_capacity(target, write) is Some(target) &&
    @execution.add_execution_capacity(target, wire) is Some(target) &&
    @execution.add_execution_capacity(target, request) is Some(restore) else {
    return None
  }
  Some({ form, request, target, restore, response: outcome, })
}
