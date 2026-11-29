///|
/// Initial Run evidence on the same Request as the selected compiler. The
/// later managed Plan borrows the exact Definition and compiled Run here.
pub struct ClientRequestEffectKeyedRun {
  request : @publication_host.ClientRequestIdentity
  allowed : @publication_host.ClientEffectAllowedRun
  compiled : @publication_host.ClientCompiledRun
  definition : @publication.PublicationContract
}

///|
// String fields are NFC-normalized by the sealing codecs. Quote the actual
// JSON spelling and the canonical expansion of the original scalar, including
// six escaped bytes per possible UTF-16 unit.
fn keyed_effect_run_text_bytes(text : String) -> Int64? {
  guard @encode.quoted_string_construction_extent(text) is Some((raw, units)) else {
    return None
  }
  if raw == units {
    return Some(raw - 2L)
  }
  guard @canonical.nfc_lf_retained_output_units(text.length().to_int64())
    is Some(normalized) else {
    return None
  }
  Some(Int64::max(raw - 2L, 6L * normalized))
}

///|
// Both policy evidence issuers use one flat object with a fixed vocabulary.
// The body, complete forest and generated validator can coexist with the
// final wire. The flat raw issuer also constructs its concatenated body.
fn keyed_effect_run_evidence_extent(
  bytes : Int,
  fields : Int,
  raw_units : Int64,
  concat_parts : Int64,
) -> (Int64, Int64)? {
  guard @publication.run_evidence_admission_construction_inventory(
      bytes,
      fields + 1,
      3,
    )
    is Some(inventory) &&
    @execution.preparation_representation_cost({
      record_headers: inventory.retained.record_headers,
      reference_slots: inventory.retained.reference_slots,
      scalar_words: inventory.retained.scalar_words,
      owned_utf16_units: inventory.retained_utf16_units,
      owned_wire_bytes: 0L,
    })
    is Some(retained) &&
    @execution.preparation_representation_cost({
      record_headers: inventory.record_headers + concat_parts,
      reference_slots: inventory.reference_slots,
      scalar_words: inventory.scalar_words,
      owned_utf16_units: inventory.owned_utf16_units + concat_parts * raw_units,
      owned_wire_bytes: inventory.owned_wire_bytes,
    })
    is Some(execution) else {
    return None
  }
  Some((retained, execution))
}

///|
// The empty strings in these shells stand for fixed-width CIDs or borrowed
// scalar arguments. Include the final self CID on each document. The original
// template, compiled Plan and Request are already retained.
fn keyed_effect_run_metadata_extent(
  scope_id : String,
  run_id : String,
  created_at : String,
  valid_until : String,
) -> (Int64, Int64)? {
  let prepared =
    #|{"version":"actql-prepared-invocation/0.1","invocation_template_cid":"","compiled_plan_cid":"","execution_context_cid":"","host_policy_cid":"","policy_decision":"allow","expires_at":"","prepared_invocation_cid":""}
  let authorization =
    #|{"version":"actql-run-authorization/0.1","prepared_invocation_cid":"","execution_context_cid":"","host_policy_cid":"","decision":"allowed","run_authorization_cid":""}
  let definition =
    #|{"authorization_context_cid":"","compiled_plan_cid":"","created_at":"","effect_target_selections_cid":"","input_artifact_set_cid":"","invocation_template_cid":"","run_id":"","scope_id":"","valid_until":"","version":"actql-run-definition/0.1","run_definition_cid":""}
  guard keyed_effect_run_text_bytes(scope_id) is Some(scope_bytes) &&
    keyed_effect_run_text_bytes(run_id) is Some(run_bytes) &&
    keyed_effect_run_text_bytes(created_at) is Some(created_bytes) &&
    keyed_effect_run_text_bytes(valid_until) is Some(until_bytes) else {
    return None
  }
  // Each issuer retains its original 100000-byte output limit. The Definition
  // raw writer and its complete seal each need a body of at most this extent.
  let prepared_fixed = prepared.length().to_int64() + 5L * 71L
  let prepared_bytes = Int64::min(100000L, prepared_fixed + until_bytes).to_int()
  let authorization_bytes = authorization.length() + 4 * 71
  let definition_bytes = Int64::min(
    100000L,
    definition.length().to_int64() +
    6L * 71L +
    scope_bytes +
    run_bytes +
    created_bytes +
    until_bytes,
  ).to_int()
  guard keyed_effect_run_evidence_extent(
      prepared_bytes,
      8,
      prepared_fixed + valid_until.length().to_int64(),
      12L,
    )
    is Some((prepared_live, prepared_peak)) &&
    keyed_effect_run_evidence_extent(
      authorization_bytes,
      6,
      authorization_bytes.to_int64(),
      8L,
    )
    is Some((authorization_live, authorization_peak)) &&
    @publication.publication_wire_construction_inventory({
      bytes: definition_bytes,
      nodes: 12,
      depth: 3,
      arrays: 0,
      objects: 1,
      fields: 11,
      largest_object: 11,
      // The parser counts key Strings via fields and value Strings here.
      strings: 11,
      text_units: definition_bytes,
    })
    is Some((definition_live, definition_peak)) &&
    installed_effect_publication_inventory_bytes(definition_live)
    is Some(definition_live) &&
    installed_effect_publication_inventory_bytes(definition_peak)
    is Some(definition_peak) &&
    @encode.text_writer_construction_inventory(definition_bytes, 12, 3)
    is Some(body_writer) &&
    @execution.preparation_representation_cost({
      record_headers: body_writer.record_headers + 12L,
      reference_slots: body_writer.reference_slots + 12L,
      scalar_words: body_writer.scalar_words + 12L,
      owned_utf16_units: body_writer.owned_utf16_units +
      definition_bytes.to_int64(),
      owned_wire_bytes: 0L,
    })
    is Some(body_peak) &&
    @execution.preparation_representation_cost(
      @publication_host.client_effect_allowed_keyed_run_construction_inventory(),
    )
    is Some(compiled_peak) &&
    @execution.preparation_representation_cost({
      // Admission, allowed, Run record, adopted slot, result/option carriers.
      record_headers: 10L,
      reference_slots: 31L,
      scalar_words: 12L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(record_bytes) else {
    return None
  }
  let retained = prepared_live +
    authorization_live +
    definition_live +
    compiled_peak +
    record_bytes
  let workspace = Int64::max(
    Int64::max(prepared_peak, authorization_peak),
    definition_peak + body_peak + compiled_peak,
  )
  Some((retained, retained + workspace))
}

///|
/// Issue the original allowed evidence and Definition within the same Request
/// working reservation. The installing Host has already checked authority.
pub fn[I] prepare_request_effect_keyed_run(
  owner : ClientRequestPreparation[I],
  input : I,
  request : @publication_host.ClientRequestIdentity,
  configuration : String,
  scope_id : String,
  created_at : String,
  valid_until : String,
) -> Result[ClientRequestEffectKeyedRun, ClientRequestProgramPlanIssue] {
  guard owner.phase == EffectPlanReserved &&
    owner.input is Some(original) &&
    physical_equal(original, input) &&
    owner.effect_capacity is Some(capacity) &&
    owner.effect_plan is None &&
    owner.compiled_effect is Some(prepared) &&
    owner.program_domain_compilation_inputs
    is Some(RequestEffectKeyedCompilation(keyed, contracts, plan, compilation)) &&
    physical_equal(
      @publication_host.client_effect_compilation_owner(compilation),
      prepared,
    ) &&
    configuration.length() == 71 &&
    @encode.quoted_string_construction_extent(configuration) == Some((73L, 73L)) &&
    @publication_host.prepared_client_effect_request_scope(prepared, request)
    is Ok(_) else {
    return Err(Preparation(ForeignOriginal))
  }
  // This expiry is interpolated by the original evidence issuer before its
  // shape check. Keep its input a single JSON string on failure as well.
  let expiry_extent = valid_until.length().to_int64() + 2L
  guard @encode.quoted_string_construction_extent(valid_until) ==
    Some((expiry_extent, expiry_extent)) else {
    return Err(Preparation(Policy))
  }
  let run_id = @publication_host.client_request_caller_id(request)
  guard keyed_effect_run_metadata_extent(
      scope_id, run_id, created_at, valid_until,
    )
    is Some((retained, peak)) else {
    return Err(Preparation(Policy))
  }
  owner.phase = Selecting
  preparation_module_call(
    () => {
      let (r, e) = match
        @resources.preparation_capacity_working_extents(capacity, input) {
        Err(issue) => return Err(Preparation(Capacity(issue)))
        Ok(value) => value
      }
      guard @execution.checked_preparation_add_product(r, retained, 1L)
        is Some(r) &&
        @execution.checked_preparation_add_product(e, retained, 1L)
        is Some(held) &&
        @execution.checked_preparation_add_product(e, peak, 1L) is Some(e) else {
        return Err(Preparation(Policy))
      }
      match
        @resources.reserve_working_preparation_phase(capacity, input, r, e) {
        Err(issue) => return Err(Preparation(Capacity(issue)))
        Ok(_) => ()
      }
      guard owner.phase == Selecting &&
        owner.input is Some(selected_input) &&
        physical_equal(selected_input, input) &&
        owner.effect_capacity is Some(selected_capacity) &&
        physical_equal(selected_capacity, capacity) &&
        owner.program_domain_compilation_inputs
        is Some(RequestEffectKeyedCompilation(k, c, g, artifact)) &&
        physical_equal(k, keyed) &&
        physical_equal(c, contracts) &&
        physical_equal(g, plan) &&
        physical_equal(artifact, compilation) else {
        return Err(Preparation(ForeignOriginal))
      }
      let allowed = match
        @publication_host.issue_client_effect_allowed_run(
          compilation,
          @publication_host.client_request_authority_scope_cid(request),
          configuration,
          valid_until,
        ) {
        Err(issue) => return Err(EffectMaterials(Binding(issue)))
        Ok(value) => value
      }
      let definition = match
        @publication_host.issue_client_effect_run_definition(
          allowed, scope_id, run_id, created_at, valid_until,
        ) {
        Err(issue) => return Err(EffectMaterials(Binding(issue)))
        Ok(value) => value
      }
      let compiled = match
        @publication_host.client_effect_allowed_keyed_run(
          allowed, plan, definition,
        ) {
        Err(@publication_host.EffectBinding(issue)) =>
          return Err(EffectMaterials(Binding(issue)))
        Err(_) => return Err(Preparation(ForeignOriginal))
        Ok(value) => value
      }
      let run : ClientRequestEffectKeyedRun = {
        request,
        allowed,
        compiled,
        definition,
      }
      owner.program_domain_compilation_inputs = Some(
        RequestEffectKeyedRun(keyed, contracts, plan, run),
      )
      match
        @resources.reconcile_working_preparation_phase(capacity, input, r, held) {
        Err(issue) => return Err(Preparation(Capacity(issue)))
        Ok(_) => ()
      }
      owner.phase = EffectPlanReserved
      Ok(run)
    },
    () => if owner.phase == Selecting { owner.phase = EffectBodyFailed },
  )
}

///|
/// Before managed adoption, construct the original Journal packet on the same
/// Request and already-bound keyed census. The selected Plan keeps it through
/// adoption or Request cleanup, including a failed workspace settlement.
pub fn[I] prepare_request_effect_keyed_materials(
  owner : ClientRequestPreparation[I],
  input : I,
  run : ClientRequestEffectKeyedRun,
  intent_cid~ : String,
  submission_reference~ : String,
) -> Result[Unit, ClientRequestProgramPlanIssue] {
  guard owner.phase == EffectPlanReserved &&
    owner.input is Some(selected_input) &&
    physical_equal(selected_input, input) &&
    owner.compiled_effect is Some(prepared) &&
    owner.program_domain_compilation_inputs
    is Some(RequestEffectKeyedRun(keyed, _, graph, original)) &&
    physical_equal(original, run) &&
    owner.effect_plan is Some(plan) &&
    physical_equal(plan.request, run.request) &&
    plan.keyed_original is Some(binding) &&
    plan.keyed_inventory is Some(inventory) &&
    inventory.issued_run is None &&
    @publication_host.client_effect_keyed_original_matches(
      binding,
      prepared,
      run.compiled,
      run.definition,
      run.request,
      graph,
      keyed,
      owner.ledger,
    ) else {
    return Err(Preparation(ForeignOriginal))
  }
  let result = construct_request_effect_materials(owner, input, prepared, fund => {
    @publication_host.issue_client_effect_keyed_original_run_materials(
      binding,
      original.allowed,
      intent_cid~,
      submission_reference~,
      fund,
    ).map(materials => inventory.issued_run = Some((original, materials)))
  })
  if result is Err(_) && owner.phase == EffectPlanReserved {
    owner.phase = EffectBodyFailed
  }
  result
}
