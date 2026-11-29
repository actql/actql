///|
/// Measure and issue the Source-only keyed component on its actual Request.
/// The existing four-reference domain-input slot retains the lowering before
/// the next fallible reservation. No Model occurrence, compiler or Root is
/// manufactured for this checked Effect.
pub fn[I] prepare_request_effect_keyed_plan(
  owner : ClientRequestPreparation[I],
  input : I,
  keyed : @publication_host.ClientKeyedAcquisition,
  contracts : ClientInstalledSequenceContracts,
  declarations : Array[@row_source_host.RowDeclaration],
) -> Result[
  @publication_host.ClientEffectKeyedPlanGraph,
  ClientRequestProgramPlanIssue,
] {
  guard owner.phase == EffectPlanReserved &&
    owner.compiled_effect is Some(prepared) &&
    owner.effect_capacity is Some(_) &&
    owner.effect_plan is None &&
    owner.input is Some(original) &&
    physical_equal(original, input) &&
    owner.program_domain_compilation_inputs is None &&
    @publication_host.client_keyed_acquisition_matches_effect_program(
      keyed, prepared,
    ) &&
    @publication_host.prepared_client_effect_infer_count(prepared) == Some(0) else {
    return Err(Preparation(ForeignOriginal))
  }
  guard @publication_host.client_keyed_acquisition_source_evidence_facts(keyed)
    is Some(facts) else {
    return Err(Preparation(ForeignOriginal))
  }
  let mut profile = None
  for declaration in declarations {
    if @row_source_host.row_declaration_file_read_profile(
        declaration,
        facts.source_ref,
      )
      is Some(selected) {
      guard profile is None &&
        @publication.file_read_profile_contract_bindings(selected)
        is Some((original_cid, _, _)) &&
        original_cid == facts.source_contract_cid else {
        return Err(Preparation(ForeignOriginal))
      }
      profile = Some(selected)
    }
  }
  owner.phase = Selecting
  preparation_module_call(
    () => {
      guard @publication_host.prepared_client_effect_keyed_plan_measurement_storage(
          prepared,
          keyed,
          generic=profile is None,
        )
        is Some(storage) &&
        @execution.compose_preparation_representation([
          storage,
          @publication_host.client_effect_allowed_keyed_run_construction_inventory(),
          keyed_initial_definition_view_representation(),
          // Node's compact nominal token (1H1R), its existing WeakMap entry
          // (1H3R1W), and immutable selected tuple (1H5R). Two existing
          // Request/Run fields borrow those exact selected originals. The actual
          // Source identity and managed-parent tuple add two borrowed slots.
          {
            record_headers: 3L,
            reference_slots: 13L,
            scalar_words: 1L,
            owned_utf16_units: 0L,
            owned_wire_bytes: 0L,
          },
        ])
        is Some(storage) &&
        @execution.preparation_representation_cost(storage) is Some(bytes) &&
        owner.program_data is Some(data) &&
        program_check_data_extent_cost(data) is Some(variable) &&
        // The selected Source component has two actual Fragment lowerings.
        @execution.checked_preparation_add_product(bytes, variable, 2L)
        is Some(bytes) else {
        return Err(Preparation(Policy))
      }
      match
        reserve_request_model_graph_construction(
          owner,
          input,
          Effect(prepared),
          bytes,
        ) {
        Err(issue) => return Err(issue)
        Ok(_) => ()
      }
      let measurement = match profile {
        Some(profile) =>
          @publication_host.measure_client_effect_keyed_plan_construction(
            prepared,
            keyed,
            profile,
            client_local_owner_sequence_limits(Effect(prepared)),
            100000,
            10000,
            100,
          )
        None =>
          // The compiler itself checks actual file-content facts and Carrier.
          // No absent Native profile is replaced by a declaration or permission.
          @publication_host.measure_client_effect_generic_keyed_plan_construction(
            prepared,
            keyed,
            client_local_owner_sequence_limits(Effect(prepared)),
            100000,
            10000,
            100,
          )
      }
      let measured = match measurement {
        Err(issue) => return Err(ModelGraph(issue))
        Ok(value) => value
      }
      owner.program_domain_compilation_inputs = Some(
        RequestEffectKeyedGraphConstruction(
          prepared, keyed, contracts, measured,
        ),
      )
      guard effect_keyed_graph_construction_cost(measured) is Some(bytes) else {
        return Err(Preparation(Policy))
      }
      match
        reserve_request_model_graph_construction(
          owner,
          input,
          Effect(prepared),
          bytes,
        ) {
        Err(issue) => return Err(issue)
        Ok(_) => ()
      }
      guard owner.program_domain_compilation_inputs
        is Some(RequestEffectKeyedGraphConstruction(p, k, c, original)) &&
        physical_equal(p, prepared) &&
        physical_equal(k, keyed) &&
        physical_equal(c, contracts) &&
        physical_equal(original, measured) else {
        return Err(Preparation(ForeignOriginal))
      }
      let graph = match
        @publication_host.issue_client_effect_keyed_plan_graph(
          original, 100000, 10000, 100,
        ) {
        Err(issue) => return Err(ModelGraph(issue))
        Ok(value) => value
      }
      owner.program_domain_compilation_inputs = Some(
        RequestEffectKeyedGraph(prepared, keyed, contracts, graph),
      )
      owner.program_domain_quote = None
      owner.phase = EffectPlanReserved
      Ok(graph)
    },
    () => if owner.phase == Selecting { owner.phase = EffectBodyFailed },
  )
}

///|
/// Emit the Source-only Effect compiler output from this Request's exact
/// retained Plan. Its returned artifact stays on the same Request even when
/// final work settlement fails.
pub fn[I] prepare_request_effect_keyed_compilation(
  owner : ClientRequestPreparation[I],
  input : I,
  plan : @publication_host.ClientEffectKeyedPlanGraph,
  manifests : @publication_host.ClientCompilationManifests,
  limits : @publication_host.ClientPureCompilationLimits,
) -> Result[
  @publication_host.ClientEffectCompilation,
  ClientRequestProgramPlanIssue,
] {
  guard owner.phase == EffectPlanReserved &&
    owner.input is Some(original) &&
    physical_equal(original, input) &&
    owner.effect_capacity is Some(capacity) &&
    owner.effect_plan is None &&
    owner.program_artifact_work is None &&
    owner.program_domain_compilation_inputs
    is Some(RequestEffectKeyedGraph(prepared, keyed, contracts, original)) &&
    physical_equal(plan, original) &&
    owner.compiled_effect is Some(original) &&
    physical_equal(prepared, original) else {
    return Err(Preparation(ForeignOriginal))
  }
  owner.phase = Selecting
  preparation_module_call(
    () => {
      if @publication_host.client_keyed_file_store_normalization_required(plan) {
        match
          prepare_request_keyed_file_store_normalization(
            owner, input, capacity, prepared, plan,
          ) {
          Err(issue) => return Err(issue)
          Ok(_) => ()
        }
      }
      let storage = match
        @publication_host.prepared_client_keyed_effect_measurement_storage(
          plan, limits,
        ) {
        Err(issue) => return Err(Construction(issue))
        Ok(value) => value
      }
      guard @execution.preparation_representation_cost(storage) is Some(bytes) else {
        return Err(Preparation(Policy))
      }
      match
        reserve_request_model_graph_construction(
          owner,
          input,
          Effect(prepared),
          bytes,
        ) {
        Err(issue) => return Err(issue)
        Ok(_) => ()
      }
      let sequence = @publication_host.prepared_client_effect_sequence_limits(
        prepared,
      )
      let measured = match
        @publication_host.measure_prepared_client_keyed_effect_compilation_construction(
          plan, manifests, sequence, limits,
        ) {
        Err(issue) => return Err(Construction(issue))
        Ok(value) => value
      }
      let geometry = @publication_host.client_effect_compilation_construction_geometry(
        measured,
      )
      guard program_artifact_construction_extents(geometry)
        is Some((retained, scratch)) else {
        return Err(Preparation(Policy))
      }
      let (r, e) = match
        @resources.preparation_capacity_working_extents(capacity, input) {
        Err(issue) => return Err(Preparation(Capacity(issue)))
        Ok(value) => value
      }
      guard @execution.checked_preparation_add_product(r, retained, 1L)
        is Some(r) &&
        @execution.checked_preparation_add_product(e, retained, 1L) is Some(e) &&
        @execution.checked_preparation_add_product(e, scratch, 1L) is Some(peak) else {
        return Err(Preparation(Policy))
      }
      match
        @resources.reserve_working_preparation_phase(capacity, input, r, peak) {
        Err(issue) => return Err(Preparation(Capacity(issue)))
        Ok(_) => ()
      }
      guard owner.phase == Selecting &&
        owner.program_domain_compilation_inputs
        is Some(RequestEffectKeyedGraph(p, k, c, g)) &&
        physical_equal(p, prepared) &&
        physical_equal(k, keyed) &&
        physical_equal(c, contracts) &&
        physical_equal(g, plan) else {
        return Err(Preparation(ForeignOriginal))
      }
      let work = match
        @resources.begin_preparation_phase_work64(
          capacity,
          input,
          @resources.ExecutionPlan,
          2L * geometry.executable_plan.1.to_int64(),
        ) {
        Err(issue) => return Err(Preparation(Work(issue)))
        Ok(value) => value
      }
      owner.program_artifact_work = Some(work)
      let attempted = @publication_host.observe_prepared_client_keyed_effect_plan_encoding(
        plan,
        manifests,
        sequence,
        limits,
        nodes_out=owner.program_artifact_plan_encoding_nodes,
      )
      if attempted is Ok(artifact) {
        owner.program_domain_compilation_inputs = Some(
          RequestEffectKeyedCompilation(keyed, contracts, plan, artifact),
        )
      }
      let settled = finish_request_program_artifact_work(owner)
      let artifact = match attempted {
        Err(issue) => return Err(EffectMaterials(Compilation(issue)))
        Ok(value) => value
      }
      if settled is Err(issue) {
        return Err(Preparation(issue))
      }
      // The report and earlier Request values remain covered. Only the real
      // compiler's returned workspace can leave this working extent.
      match
        @resources.reconcile_working_preparation_phase(capacity, input, r, e) {
        Err(issue) => return Err(Preparation(Capacity(issue)))
        Ok(_) => ()
      }
      owner.program_domain_quote = None
      owner.phase = EffectPlanReserved
      Ok(artifact)
    },
    () => if owner.phase == Selecting { owner.phase = EffectBodyFailed },
  )
}

///|
// Actual measured parser/writer coexistence, never max codec bytes. Reuse the
// same compiler layout recipes and tariff as the existing Model/Content graph.
fn effect_keyed_graph_construction_cost(
  value : @publication_host.ClientEffectKeyedPlanConstruction,
) -> Int64? {
  let bodies = [value.barrier, value.node]
  let wires = [value.node]
  let mut labels = 0L
  for fragment in value.fragments {
    bodies.push(fragment.initial_pipeline)
    bodies.push(fragment.pipeline)
    bodies.push(fragment.fragment)
    bodies.push(fragment.output_contract)
    for contract in fragment.input_contracts {
      bodies.push(contract)
    }
    wires.push(fragment.fragment)
    labels += fragment.node_id.length().to_int64()
  }
  let mut held : @execution.PreparationRepresentationUnits = {
    record_headers: 0L,
    reference_slots: 0L,
    scalar_words: 0L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
  let mut scratch = held
  for body in bodies {
    guard program_artifact_parse_layout(body) is Some(parsed) &&
      @execution.compose_preparation_representation([held, parsed.value])
      is Some(next) &&
      compilation_writer_ancestry_layout(body.1, body.2, body.1, 1, 1, body.0)
      is Some(writer) &&
      compilation_canonical_emitter_layout(body.2) is Some(emitter) &&
      @execution.compose_preparation_representation([writer, emitter])
      is Some(active) else {
      return None
    }
    held = next
    scratch = compilation_scratch_max(
      scratch,
      compilation_scratch_max(parsed.temporary, active),
    )
  }
  let mut text = labels
  for wire in wires {
    guard @execution.checked_preparation_add_product(
        text,
        wire.0.to_int64(),
        1L,
      )
      is Some(next) else {
      return None
    }
    text = next
  }
  guard @execution.compose_preparation_representation([
      held,
      scratch,
      {
        record_headers: 3L * wires.length().to_int64(),
        reference_slots: 0L,
        scalar_words: 0L,
        owned_utf16_units: text,
        owned_wire_bytes: 0L,
      },
    ])
    is Some(peak) else {
    return None
  }
  @execution.preparation_representation_cost(peak)
}

///|
// The selected Node preparation borrows the SAME initial checked Definition
// through the existing publication-control view before compiled/Plan binding.
// Four records coexist: admission view H1R1, contract view H1R4, three bound
// scalars H1W3, return pair H1R2; three existing WeakMap entries each H1R3W1.
// One more existing per-handle compiler-thunk reference carries that checked
// tuple from admission to the winning start claim; it is deleted on transfer.
// Wire/name/CID strings remain borrowed; no parser or new admission is funded.
fn keyed_initial_definition_view_representation() -> @execution.PreparationRepresentationUnits {
  {
    record_headers: 7L,
    reference_slots: 17L,
    scalar_words: 6L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
}
