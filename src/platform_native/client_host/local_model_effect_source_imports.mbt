///|
// Bind every declared producer Result and every checked consumer import.
// Source/Model are already complete and stay with their original owners.
fn NativeLocalFileEffectWork::prepare_keyed_model_effect_source_imports(
  self : Self,
  held : NativeLocalEffectProposals,
  occurrence : @host.ClientInferOccurrence,
  lookup : @host.ClientKeyedLookupInput,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> Unit raise Error {
  let program = @checked.effect_program_static_checked_computation(
    @host.prepared_client_effect_computation_candidate(self._retained_prepared),
  )
  let unit = @host.client_infer_occurrence_coordinates(occurrence).1
  let count = @checked.unit_result_import_count(program, unit).unwrap_or_else(() => {
    refuse_model_effect_input("LocalOriginalEffectImportsUnavailable")
  })
  if count == 0 {
    return
  }
  guard held.imports is None &&
    held.source_imports.is_empty() &&
    held.publication_context is Some((observation, invocation, retention)) else {
    refuse_model_effect_input("LocalOriginalEffectImportsUnavailable")
  }
  let limits = self.first._retained_models[0]._retained_limits
  let wire = limits.identity.wire
  let construction = held.construction.unwrap_or_else(() => {
    refuse_model_effect_input("LocalOriginalEffectImportsUnavailable")
  })
  // The complete original source occurrence inventory, not import names or
  // counts as a substitute for producer custody. Canonical metadata is funded
  // in this same capture extent before any of these constructors are called.
  let direct = @host.select_client_effect_direct_acquisition_occurrences(
    self._retained_prepared,
    limits.output_work,
  ).unwrap_or_else(() => {
    refuse_model_effect_input("LocalOriginalEffectImportsUnavailable")
  })
  for
    source_index in 0..<@host.client_direct_acquisition_occurrence_count(direct) {
    let (stage, _, _) = @host.client_direct_acquisition_occurrence_at(
      direct, source_index,
    ).unwrap()
    let acquired = @host.issue_client_keyed_native_effect_source_unit(
        self._retained_prepared,
        lookup,
        source_index,
        retention,
        16384,
        1024,
        20,
      )
      .map_err(issue => NativeLocalEffectProposalIssue::Source(issue))
      .require_native_local_effect_proposal(report)
    let source : NativeLocalEffectSourceImport = {
      source: acquired,
      artifacts: [],
      names: [],
      captures: [],
      snapshot: None,
      _snapshot_wire: None,
      manifest: None,
      managed_export: None,
      exported: None,
      stream: None,
      receipt: None,
    }
    held.source_imports.push(source)
    construction
    .retain_wire(
      @host.client_effect_local_invocation_json(
        @host.client_effect_acquired_invocation(acquired),
      ),
    )
    .require_native_local_effect_proposal(report)
    for index in 0..<@strategy.captured_effect_local_result_count(held.inputs) {
      let result = @strategy.captured_effect_local_result_at(held.inputs, index).unwrap_or_else(() => {
          refuse_model_effect_input("LocalOriginalEffectImportsUnavailable")
        },
      )
      if @strategy.captured_effect_local_result_stage(result) != stage {
        continue
      }
      guard construction.source_copy is None &&
        construction.source_snapshot is None else {
        refuse_model_effect_input("LocalOriginalEffectImportsUnavailable")
      }
      fn capture_result() -> Unit raise Error {
        let rows = @strategy.captured_any_result_borrow_row_count(
          @strategy.captured_effect_local_result_borrow(result),
        ).unwrap_or(limits.output_workspace)
        if !construction.fund_proposal_export_order(report, limits, rows) {
          refuse_model_effect_input("LocalOriginalEffectImportsUnavailable")
        }
        let exported = if !@strategy.captured_any_result_borrow_requires_managed_export(
            @strategy.captured_effect_local_result_borrow(result),
          ) {
          self.prepare_model_effect_direct_result_export(held, index, report)
        } else {
          construction.begin_source_copy()
          let managed = self.prepare_model_effect_local_result_export(
            held,
            index,
            report,
            scoped_source_copy=true,
          )
          source.managed_export = Some(managed)
          managed
          .captured_export()
          .unwrap_or_else(() => {
            refuse_model_effect_input("LocalOriginalEffectImportsUnavailable")
          })
        }
        source.exported = Some(exported)
        let (stream, receipt) = finish_original_effect_source_result_export(
          exported,
          31,
          wire,
          limits.output_work,
          capacity => construction.prepare_body(report, capacity),
          stream => source.stream = Some(stream),
          receipt => source.receipt = Some(receipt),
          report,
        )
        let name = @execution.managed_result_occurrence_name(
          @strategy.captured_any_result_borrow_occurrence(
            @strategy.captured_effect_local_result_borrow(result),
          ),
        )
        let definition = construction
          .issue_result_definition(self._retained_prepared, stage, name)
          .require_native_local_effect_proposal(report)
        let artifact = @host.issue_acquired_client_effect_local_result_artifact(
            self._retained_prepared,
            held.inputs,
            exported,
            acquired,
            definition,
            receipt,
            @host.client_effect_allowed_run_admission(self.first.allowed),
            self.first.definition,
            invocation,
            observation,
            16384,
            1024,
            20,
          )
          .map_err(issue => NativeLocalEffectProposalIssue::Artifact(issue))
          .require_native_local_effect_proposal(report)
        source.artifacts.push(artifact)
        source.names.push(name)
        construction
        .retain_result_artifact(artifact, 1024, 20)
        .require_native_local_effect_proposal(report)
        construction.begin_source_snapshot()
        let (bytes, nodes, _, depth) = @execution.completed_relation_export_snapshot_extent(
            stream, receipt,
          )
          .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
          .require_native_local_effect_proposal(report)
        // Original writer measurements precede snapshot allocation. This is an
        // additional retained original, not an assumption that parsing freed it.
        if !construction.prepare_snapshot(
            report,
            Int32::max(1, bytes),
            Int32::max(1, nodes),
            Int32::max(1, depth),
          ) {
          refuse_model_effect_input("LocalOriginalEffectProposalsUnavailable")
        }
        let snapshot = @execution.start_completed_relation_export_snapshot(
            stream,
            receipt,
            wire.max_bytes,
            wire.max_nodes,
            wire.max_depth,
            limits.output_workspace,
          )
          .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
          .require_native_local_effect_proposal(report)
        source.snapshot = Some(snapshot)
        while !snapshot
              .advance(256)
              .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
              .require_native_local_effect_proposal(report).0 {
          continue
        }
        let (rows_wire, _) = snapshot
          .finish()
          .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
          .require_native_local_effect_proposal(report)
        snapshot.cancel()
        source.snapshot = None
        source._snapshot_wire = Some(rows_wire)
        source.captures.push(
          @host.admit_client_effect_dependency_capture(
            held.materials.unwrap(),
            held.inputs,
            artifact,
            index,
            exported,
            receipt,
            rows_wire,
            wire.max_bytes,
            wire.max_nodes,
            wire.max_depth,
            before_body=Some((bytes, nodes, depth) => {
              construction.prepare_canonical(report, bytes, nodes, depth)
            }),
          )
          .map_err(issue => NativeLocalEffectProposalIssue::Dependency(issue))
          .require_native_local_effect_proposal(report),
        )
        source.close_export()
      }
      capture_result()
      // The successful capture owns its immutable dependency bodies and the
      // Artifact's metadata receipt. Close cut the row/reference views;
      // this return also ends the last local bridge, stream and snapshot
      // aliases. Reuse their allowance without lowering the Ledger peak.
      construction.return_source_workspace()
    }
    source.manifest = Some(
      @host.issue_client_effect_local_manifest(
        self._retained_prepared,
        @host.client_effect_acquired_invocation(acquired),
        source.artifacts,
        16384,
        1024,
        20,
      )
      .map_err(issue => NativeLocalEffectProposalIssue::Manifest(issue))
      .require_native_local_effect_proposal(report),
    )
    construction
    .retain_wire(
      @host.client_effect_local_manifest_json(source.manifest.unwrap()),
    )
    .require_native_local_effect_proposal(report)
  }
  for index in 0..<count {
    let captured = @strategy.capture_effect_result_import(
        held.inputs,
        unit,
        index,
        limits.output_work,
      )
      .map_err(issue => NativeLocalEffectProposalIssue::Capture(issue))
      .require_native_local_effect_proposal(report)
    let producer = @strategy.captured_effect_result_import_producer(captured)
    let stage = @strategy.captured_effect_local_result_stage(producer)
    let name = @execution.managed_result_occurrence_name(
      @strategy.captured_any_result_borrow_occurrence(
        @strategy.captured_effect_local_result_borrow(producer),
      ),
    )
    let mut selected = None
    for source in held.source_imports {
      if @host.client_effect_local_invocation_matches(
          @host.client_effect_acquired_invocation(source.source),
          self._retained_prepared,
          stage,
        ) {
        for index, artifact in source.artifacts {
          if source.names[index] == name {
            selected = Some((source, artifact))
          }
        }
      }
    }
    guard selected is Some((source, artifact)) &&
      source.manifest is Some(manifest) else {
      refuse_model_effect_input("LocalOriginalEffectImportsUnavailable")
    }
    let observed = @host.issue_client_effect_result_import_observation(
        self._retained_prepared,
        held.inputs,
        captured,
        manifest,
        artifact,
        16384,
        1024,
        20,
      )
      .map_err(issue => NativeLocalEffectProposalIssue::ImportObservation(issue))
      .require_native_local_effect_proposal(report)
    held.import_observations.push(observed)
    if !construction.prepare_body(
        report,
        @host.client_effect_result_import_observation_retained_capacity(
          observed,
        ),
      ) {
      refuse_model_effect_input("LocalOriginalEffectProposalsUnavailable")
    }
  }
  held.imports = Some(
    @host.issue_client_effect_imported_evidence(
      self._retained_prepared,
      held.inputs,
      unit,
      held.import_observations,
      16384,
      1024,
      20,
    )
    .map_err(issue => NativeLocalEffectProposalIssue::Imports(issue))
    .require_native_local_effect_proposal(report),
  )
  let imported = held.imports.unwrap()
  // Issuance used the complete original recipe. Its temporary containers
  // have returned. This walk prices the adopted holder without rebuilding
  // any wire, and the holder stays attached if growth refuses.
  if !construction.prepare_body(
      report,
      native_local_effect_contract_extent_walk_capacity(20),
      previous_workspace_returned=true,
    ) {
    refuse_model_effect_input("LocalOriginalEffectProposalsUnavailable")
  }
  let backing = @host.client_effect_imported_evidence_retained_bytes(
    imported, 1024, 20,
  ).bind(retained => @execution.execution_capacity(retained, retained))
  if !construction.prepare_body(
      report,
      backing,
      previous_workspace_returned=true,
    ) {
    refuse_model_effect_input("LocalOriginalEffectProposalsUnavailable")
  }
}

///|
// The saved Model borrowed these Query Results from this same captured DAG.
// Reuse their producer custody and the original member's construction fund.
fn NativeLocalFileEffectWork::prepare_restored_model_effect_source_imports(
  self : Self,
  held : NativeLocalEffectProposals,
  consumer : Int32,
  max_work : Int32,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> Unit raise Error {
  let prepared = self._retained_prepared
  let program = @checked.effect_program_static_checked_computation(
    @host.prepared_client_effect_computation_candidate(prepared),
  )
  guard held.construction is Some(construction) &&
    self.effect_capture is Some(captured) &&
    @checked.unit_result_import_count(program, consumer) is Some(count) &&
    count > 0 &&
    count <= max_work &&
    held.import_observations.is_empty() else {
    raise NativeLocalEffectProposalStop::ImportsUnavailable
  }
  let inventory = @execution.preparation_array_representation(
      1L,
      count.to_int64(),
      true,
    )
    .bind(@execution.preparation_representation_cost)
    .bind(bytes => @execution.execution_capacity(bytes, bytes))
  if !construction.prepare_body(report, inventory) {
    raise NativeLocalEffectProposalStop::ImportsUnavailable
  }
  for index in 0..<count {
    let edge = @strategy.capture_effect_result_import(
        held.inputs,
        consumer,
        index,
        max_work,
      )
      .map_err(issue => NativeLocalEffectProposalIssue::Capture(issue))
      .require_native_local_effect_proposal(report)
    let producer = @strategy.captured_effect_result_import_producer(edge)
    let stage = @strategy.captured_effect_local_result_stage(producer)
    let interface = @strategy.captured_effect_result_import_interface(edge)
    guard self.retained_model_source_unit(stage) is Some(unit) &&
      unit.manifest is Some(manifest) &&
      unit.results.length() <= max_work &&
      @strategy.captured_effect_local_unit_inputs_match_inputs(
        unit.inputs,
        held.inputs,
      ) &&
      retained_effect_model_unit_result(captured, unit, interface.result_name)
      is Some(result) &&
      result.artifact is Some(artifact) else {
      raise NativeLocalEffectProposalStop::ImportsUnavailable
    }
    observe_native_local_effect_result_import(
      held,
      held.import_observations,
      prepared,
      edge,
      manifest,
      artifact,
      report,
    )
  }
  held.imports = Some(
    prepare_native_local_effect_result_imports(
      held,
      prepared,
      consumer,
      held.import_observations,
      report,
    ),
  )
}
