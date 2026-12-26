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
  guard @admitted.canonical_base64_wire_length(bytes) is Some(encoded_units) else {
    return None
  }
  let recovery_units = Int64::min(
    kintone_mutation_recovery_bytes.to_int64(),
    encoded_units,
  )
  // The borrowed provider bytes are already charged to the Host. This quote
  // covers the Base64 representation, copies during restore, and row CIDs.
  guard @execution.preparation_layout_units(
      [Records(1L, headers=24L, references=80L, words=16L)],
      [
        OwnedText(recovery_units, copies=2L),
        OwnedText(input.to_int64(), copies=8L),
        OwnedText(512L, copies=1L),
        OwnedWire(bytes.to_int64(), copies=1L),
        OwnedWire(input.to_int64(), copies=1L),
      ],
    )
    is Some(recovery) &&
    @execution.preparation_closed_capacity(
      [recovery],
      [
        {
          ..@execution.empty_preparation_units(),
          owned_utf16_units: recovery_units,
        },
      ],
      retained_bytes=512L,
    )
    is Some(wire) &&
    @execution.preparation_layout_units(
      [Records(1L, headers=16L, references=48L, words=16L)],
      [
        OwnedText(input.to_int64(), copies=6L),
        OwnedText(512L, copies=1L),
        OwnedWire(input.to_int64(), copies=1L),
      ],
    )
    is Some(request_ids) &&
    @execution.preparation_closed_capacity(
      [request_ids],
      [],
      retained_bytes=512L,
    )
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
