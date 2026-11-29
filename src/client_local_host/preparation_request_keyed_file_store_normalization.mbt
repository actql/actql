///|
// The same Request can finish it after its synchronous constructor returns.
// A refused finish leaves the original receipt registered for cleanup.
fn[I] finish_request_keyed_file_store_normalization_work(
  owner : ClientRequestPreparation[I],
) -> Result[Unit, ClientRequestPreparationIssue] {
  guard owner.keyed_file_store_normalization_work is Some(work) else {
    return Ok(())
  }
  match @resources.finish_preparation_phase_work_continuation64(work) {
    Err(issue) => Err(Work(issue))
    Ok(_) => {
      owner.keyed_file_store_normalization_work = None
      Ok(())
    }
  }
}

///|
// Both measurement Writers return before the other starts. The deepest
// journal stack is root, entry array, entry object. Root and entry have at
// most four keys each. Keep both returned nine-word geometry records.
fn keyed_file_store_normalization_measurement_workspace() -> Int64? {
  guard @encode.measuring_writer_construction_extent(8, 3) is Some(writer) else {
    return None
  }
  @execution.preparation_representation_cost({
    record_headers: writer.record_headers + 8L,
    reference_slots: writer.reference_slots + 9L,
    scalar_words: writer.scalar_words + 29L,
    owned_utf16_units: 71L,
    owned_wire_bytes: 0L,
  })
}

///|
// The caller has already selected the exact original Request/Plan association.
// All throws and refusals unwind through that Request's existing cleanup.
fn[I] prepare_request_keyed_file_store_normalization(
  owner : ClientRequestPreparation[I],
  input : I,
  capacity : @resources.PreparationCapacity[I, ClientInstalledEffectManagedPlan],
  prepared : @publication_host.PreparedClientEffectComputation,
  plan : @publication_host.ClientEffectKeyedPlanGraph,
) -> Result[Unit, ClientRequestProgramPlanIssue] {
  guard owner.program_data is Some(data) &&
    owner.keyed_file_store_normalization_work is None else {
    return Err(Preparation(ForeignOriginal))
  }
  let current = () => {
    owner.phase == Selecting &&
    owner.input is Some(selected) &&
    physical_equal(selected, input) &&
    owner.effect_capacity is Some(selected) &&
    physical_equal(selected, capacity) &&
    owner.compiled_effect is Some(selected) &&
    physical_equal(selected, prepared) &&
    owner.program_domain_compilation_inputs
    is Some(RequestEffectKeyedGraph(_, _, _, selected)) &&
    physical_equal(selected, plan)
  }
  let original = @checked.effect_program_static_checked_computation(
    @publication_host.prepared_client_effect_computation_candidate(prepared),
  )
  let sources = @checked.source_execution_count(original).to_int64()
  let base = match
    @resources.preparation_capacity_working_extents(capacity, input) {
    Ok(value) => value
    Err(issue) => return Err(Preparation(Capacity(issue)))
  }
  let receipt = @resources.preparation_phase_work_continuation64_construction_inventory()
  guard request_normalization_audit_extent_cost(data, sources)
    is Some(audit_bytes) &&
    @execution.preparation_representation_cost({
      // Earlier receipt and its registered Some, observed-work Ref/Some,
      // opaque Plan/Audit wrappers and returned success/current controls.
      record_headers: receipt.record_headers + 12L,
      reference_slots: receipt.reference_slots + 16L,
      scalar_words: receipt.scalar_words + 12L,
      owned_utf16_units: 0L,
      owned_wire_bytes: 0L,
    })
    is Some(control) &&
    @execution.checked_preparation_add_product(audit_bytes, control, 1L)
    is Some(audit_peak) &&
    @execution.checked_preparation_add_product(base.0, audit_peak, 1L)
    is Some(audit_r) &&
    @execution.checked_preparation_add_product(base.1, audit_peak, 1L)
    is Some(audit_e) else {
    return Err(Preparation(Policy))
  }
  match
    @resources.reserve_working_preparation_phase(
      capacity, input, audit_r, audit_e,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Preparation(Capacity(issue)))
  }
  guard current() else { return Err(Preparation(ForeignOriginal)) }

  // The audit has its own unchanged catalog cap. Its phase also accounts for
  // the retained-entry census, both measured encodings and the sealer.
  let audit_limit = 10000
  let phase_limit = 3L * audit_limit.to_int64() +
    1L +
    2L * (1024L + 32L) +
    4L * 1024L
  let work = match
    @resources.begin_preparation_phase_work_continuation64(
      capacity,
      input,
      @resources.NormalizationAudit,
      phase_limit,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Preparation(Work(issue)))
  }
  owner.keyed_file_store_normalization_work = Some(work)
  let (result_r, result_e) = {
    let (attempted, known) = @publication_host.observe_client_keyed_file_store_normalization(
      plan, audit_limit,
    )
    let charged = @resources.spend_preparation_phase_work_continuation64(
      work,
      known.to_int64(),
    )
    let audit = match attempted {
      Err(issue) => return Err(EffectMaterials(Normalization(issue)))
      Ok(value) => value
    }
    match charged {
      Ok(_) => ()
      Err(issue) => return Err(Preparation(Work(issue)))
    }
    guard @publication_host.client_keyed_file_store_normalization_retained_extent(
        audit,
      )
      is Some((extent, units, inspected)) &&
      @execution.preparation_representation_cost({
        record_headers: extent.record_headers,
        reference_slots: extent.reference_slots,
        scalar_words: extent.scalar_words,
        owned_utf16_units: units,
        owned_wire_bytes: 0L,
      })
      is Some(retained) &&
      @execution.checked_preparation_add_product(retained, control, 1L)
      is Some(retained) &&
      @execution.checked_preparation_add_product(base.0, retained, 1L)
      is Some(retained_r) &&
      @execution.checked_preparation_add_product(base.1, retained, 1L)
      is Some(retained_e) &&
      keyed_file_store_normalization_measurement_workspace()
      is Some(measure_workspace) &&
      @execution.checked_preparation_add_product(
        retained_e, measure_workspace, 1L,
      )
      is Some(measure_e) else {
      return Err(Preparation(Policy))
    }
    match
      @resources.spend_preparation_phase_work_continuation64(work, inspected) {
      Ok(_) => ()
      Err(issue) => return Err(Preparation(Work(issue)))
    }
    match @resources.return_preparation_phase_work_continuation64(work) {
      Ok(_) => ()
      Err(issue) => return Err(Preparation(Work(issue)))
    }
    match
      @resources.reconcile_working_preparation_phase(
        capacity, input, retained_r, retained_e,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(Preparation(Capacity(issue)))
    }
    match
      @resources.reserve_working_preparation_phase(
        capacity, input, retained_r, measure_e,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(Preparation(Capacity(issue)))
    }
    guard current() else { return Err(Preparation(ForeignOriginal)) }
    match @resources.resume_preparation_phase_work_continuation64(work) {
      Ok(_) => ()
      Err(issue) => return Err(Preparation(Work(issue)))
    }
    let measured = match
      @publication_host.measure_client_keyed_file_store_normalization(
        plan, audit,
      ) {
      Ok(value) => value
      Err(issue) => return Err(EffectMaterials(Normalization(issue)))
    }
    let geometry = measured.geometry
    let measurement_work = geometry.body.bytes.to_int64() +
      geometry.body.nodes.to_int64() +
      geometry.complete.bytes.to_int64() +
      geometry.complete.nodes.to_int64()
    match
      @resources.spend_preparation_phase_work_continuation64(
        work, measurement_work,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(Preparation(Work(issue)))
    }
    match @resources.return_preparation_phase_work_continuation64(work) {
      Ok(_) => ()
      Err(issue) => return Err(Preparation(Work(issue)))
    }
    guard request_normalization_publication_extents(geometry)
      is Some((output, scratch)) &&
      @execution.checked_preparation_add_product(retained_r, output, 1L)
      is Some(result_r) &&
      @execution.checked_preparation_add_product(retained_e, output, 1L)
      is Some(result_e) &&
      @execution.checked_preparation_add_product(result_e, scratch, 1L)
      is Some(seal_e) else {
      return Err(Preparation(Policy))
    }
    match
      @resources.reserve_working_preparation_phase(
        capacity,
        input,
        result_r,
        Int64::max(measure_e, seal_e),
      ) {
      Ok(_) => ()
      Err(issue) => return Err(Preparation(Capacity(issue)))
    }
    guard current() else { return Err(Preparation(ForeignOriginal)) }
    match @resources.resume_preparation_phase_work_continuation64(work) {
      Ok(_) => ()
      Err(issue) => return Err(Preparation(Work(issue)))
    }
    match
      @resources.spend_preparation_phase_work_continuation64(
        work,
        4L * geometry.body.bytes.to_int64(),
      ) {
      Ok(_) => ()
      Err(issue) => return Err(Preparation(Work(issue)))
    }
    match
      @publication_host.finish_client_keyed_file_store_normalization(
        plan, measured,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(EffectMaterials(Normalization(issue)))
    }
    match finish_request_keyed_file_store_normalization_work(owner) {
      Ok(_) => ()
      Err(issue) => return Err(Preparation(issue))
    }
    (result_r, result_e)
  }
  match
    @resources.reconcile_current_working_preparation_phase(
      capacity, input, result_r, result_e,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Preparation(Capacity(issue)))
  }
  if !current() {
    return Err(Preparation(ForeignOriginal))
  }
  Ok(())
}
