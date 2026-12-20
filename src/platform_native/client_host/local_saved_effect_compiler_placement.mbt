///|
pub(all) enum NativeLocalSavedEffectPlacementIssue {
  PlacementCapacity
  PlacementEntry(@arena.InstalledArenaNonModelWorkEntryIssue)
}

///|
// Native placement from original measured wire/container facts, independently
// of the byte tariff. No policy maximum or unused R/E becomes a raw request.
fn saved_effect_compiler_native_raw(
  value : @host.ClientPureCompilationConstruction,
) -> Int64? {
  let mut bytes = 0L
  let mut nodes = 0L
  for
    extent in [
      value.nodes,
      value.edges,
      value.roots,
      value.graph,
      value.program,
      value.material,
      value.fact_manifest,
      value.executable_plan,
    ] {
    bytes = Int64::max(bytes, extent.0.to_int64())
    nodes = Int64::max(nodes, extent.1.to_int64())
  }
  for
    group in [
      value.borrowed_inputs,
      value.results,
      value.facts.limits,
      value.facts.bindings,
      value.facts.entries,
      value.witnesses.bodies,
    ] {
    for extent in group {
      bytes = Int64::max(bytes, extent.0.to_int64())
      nodes = Int64::max(nodes, extent.1.to_int64())
    }
  }
  for fragment in value.fragments {
    for
      extent in [
        fragment.initial_pipeline,
        fragment.pipeline,
        fragment.fragment,
        fragment.output_contract,
      ] {
      bytes = Int64::max(bytes, extent.0.to_int64())
      nodes = Int64::max(nodes, extent.1.to_int64())
    }
    for extent in fragment.input_contracts {
      bytes = Int64::max(bytes, extent.0.to_int64())
      nodes = Int64::max(nodes, extent.1.to_int64())
    }
  }
  for projection in value.projections {
    for
      extent in [
        projection.pipeline,
        projection.node,
        projection.edge,
        projection.root,
        projection.parts,
        projection.direct_root,
      ] {
      bytes = Int64::max(bytes, extent.0.to_int64())
      nodes = Int64::max(nodes, extent.1.to_int64())
    }
  }
  native_saved_effect_constructor_placement(bytes, 16L + 4L * nodes)
}

///|
// The existing full recovery envelope already covers input+compiler. Only
// temporary measurement metadata extends its phase peak; never add a second
// compiler allowance to that whole-operation reservation.
fn prepare_saved_effect_compiler_placement(
  entry : @arena.InstalledArenaNonModelWorkEntry,
  original_capacity : @execution.ExecutionCapacity,
  retain_capacity : (@execution.ExecutionCapacity) -> Unit,
  input : @host.ClientEffectCompilationConstructionInput,
  limits : @host.ClientValuesRunMaterialsLimits,
  report : (NativeLocalSavedEffectPlacementIssue) -> Unit,
) -> Result[Unit, @host.ClientEffectRunMaterialsIssue] {
  let selected : @host.ClientPureCompilationLimits = {
    max_facts: limits.max_sequence_steps,
    max_witnesses: limits.max_sequence_work,
    max_wire_bytes: limits.max_evidence_bytes,
    max_nodes: limits.max_evidence_nodes,
    max_depth: limits.max_evidence_depth,
  }
  let storage = match
    @host.prepared_client_effect_measurement_storage(input, selected) {
    // Unmeasured families keep their existing complete conservative recipe;
    // observation support must not become another semantic admission guard.
    Err(_) => return Ok(())
    Ok(value) => value
  }
  guard @execution.preparation_representation_cost(storage) is Some(metadata) &&
    @execution.checked_preparation_add_product(
      @execution.execution_capacity_retained_bytes(original_capacity),
      metadata,
      1L,
    )
    is Some(peak) &&
    @execution.execution_capacity(
      @execution.execution_capacity_retained_bytes(original_capacity),
      Int64::max(
        @execution.execution_capacity_execution_bytes(original_capacity),
        peak,
      ),
    )
    is Some(capacity) &&
    native_saved_effect_constructor_placement(
      Int64::max(storage.owned_utf16_units, storage.owned_wire_bytes),
      16L + 4L * Int64::max(storage.reference_slots, storage.scalar_words),
    )
    is Some(raw) else {
    report(PlacementCapacity)
    return Err(Compilation(Encoding))
  }
  retain_capacity(capacity)
  match
    entry.prepare_constructor_in_entered_scope(
      @execution.execution_capacity_retained_bytes(capacity),
      @execution.execution_capacity_execution_bytes(capacity),
      raw,
    ) {
    Err(issue) => {
      report(PlacementEntry(issue))
      // Unwind only. The actual original Native cause remains primary above.
      return Err(Compilation(Encoding))
    }
    Ok(_) => ()
  }
  let measured = match
    @host.measure_prepared_client_effect_compilation_construction(
      input,
      native_local_request_compilation_manifests(),
      limits.sequence,
      selected,
    ) {
    Err(_) => return Ok(())
    Ok(value) => value
  }
  guard saved_effect_compiler_native_raw(
      @host.client_effect_compilation_construction_geometry(measured),
    )
    is Some(raw) else {
    report(PlacementCapacity)
    return Err(Compilation(Encoding))
  }
  match
    entry.prepare_constructor_in_entered_scope(
      @execution.execution_capacity_retained_bytes(capacity),
      @execution.execution_capacity_execution_bytes(capacity),
      raw,
    ) {
    Err(issue) => {
      report(PlacementEntry(issue))
      Err(Compilation(Encoding))
    }
    Ok(_) => Ok(())
  }
}

///|
// Both initial Request and Saved restoration use the SAME subject recipe.
// Retain these actual constructor extents on the original business entry;
// there is no spare-capacity guess, new Request, or second compiler envelope.
fn reserve_saved_effect_policy_inventory(
  entry : @arena.InstalledArenaNonModelWorkEntry,
  original_capacity : @execution.ExecutionCapacity,
  retain_capacity : (@execution.ExecutionCapacity) -> Unit,
  inventory : @execution.PreparationRepresentationUnits,
  report : (NativeLocalSavedEffectPlacementIssue) -> Unit,
) -> Result[Unit, @host.ClientEffectComputationIssue] {
  guard @execution.preparation_representation_cost(inventory) is Some(bytes) &&
    @execution.checked_preparation_add_product(
      @execution.execution_capacity_retained_bytes(original_capacity),
      bytes,
      1L,
    )
    is Some(retained) &&
    @execution.checked_preparation_add_product(
      @execution.execution_capacity_execution_bytes(original_capacity),
      bytes,
      1L,
    )
    is Some(execution) &&
    @execution.execution_capacity(retained, execution) is Some(capacity) &&
    native_saved_effect_constructor_placement(
      Int64::max(inventory.owned_utf16_units, inventory.owned_wire_bytes),
      16L + 4L * Int64::max(inventory.reference_slots, inventory.scalar_words),
    )
    is Some(raw) else {
    return Err(@host.RequestValuePolicyConstruction)
  }
  retain_capacity(capacity)
  match entry.prepare_constructor_in_entered_scope(retained, execution, raw) {
    Ok(_) => Ok(())
    Err(issue) => {
      report(PlacementEntry(issue))
      Err(@host.RequestValuePolicyConstruction)
    }
  }
}
