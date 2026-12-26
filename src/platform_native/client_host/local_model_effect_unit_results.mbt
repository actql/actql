///|
// Complete the SAME Unit Manifest. Select each original borrow's physical
// exporter, never a Model task number, failed export or equal row contents.
fn NativeLocalFileEffectWork::prepare_model_effect_unit_results(
  self : Self,
  held : NativeLocalEffectProposals,
  work : NativeClientMockModelWork,
  max_bytes : Int32,
  report : (NativeLocalEffectProposalIssue) -> Unit,
  measure_results~ : Bool = false,
) -> Unit raise Error {
  guard held.construction is Some(construction) &&
    held.materials is Some(materials) &&
    held.acquired is Some(acquired) &&
    self.model_use is Some(_) &&
    held.unit_results.is_empty() else {
    refuse_model_effect_input("LocalOriginalEffectUnitResultsUnavailable")
  }
  let (_, unit, _) = @host.client_infer_plan_graph_coordinates(work.graph)
  let limits = work._retained_limits
  let wire = limits.identity.wire
  let expected = native_local_effect_extra_unit_results(
    self._retained_prepared,
    unit,
  )
  for index in 0..<@strategy.captured_effect_local_result_count(held.inputs) {
    let result = @strategy.captured_effect_local_result_at(held.inputs, index).unwrap()
    if @strategy.captured_effect_local_result_stage(result) != unit {
      continue
    }
    let borrow = @strategy.captured_effect_local_result_borrow(result)
    let occurrence = @strategy.captured_any_result_borrow_occurrence(borrow)
    let name = @execution.managed_result_occurrence_name(occurrence)
    if native_local_effect_result_consumed(self._retained_prepared, unit, name) {
      continue
    }
    let entry = native_local_effect_unit_result(index)
    held.unit_results.push(entry)
    // The order and reference collector survive through the returned
    // receipt. A Carrier without a checked count keeps the original basis.
    let before_metadata = if measure_results &&
      @strategy.captured_any_result_borrow_row_count(borrow) is Some(rows) {
      guard construction.fund_proposal_export_order(report, limits, rows) else {
        refuse_model_effect_input("LocalOriginalEffectUnitResultsUnavailable")
      }
      Some(construction.export_metadata_funding(report))
    } else {
      None
    }
    let exported = if !@strategy.captured_any_result_borrow_requires_managed_export(
        borrow,
      ) {
      self.prepare_model_effect_direct_result_export(held, index, report)
    } else {
      let managed = self.prepare_model_effect_local_result_export(
        held, index, report,
      )
      entry.managed_export = Some(managed)
      managed
      .captured_export()
      .unwrap_or_else(() => {
        refuse_model_effect_input("LocalOriginalEffectUnitResultsUnavailable")
      })
    }
    entry.exported = Some(exported)
    let preparation = @strategy.captured_effect_local_result_export_preparation(
      exported,
    )
    while !@execution.advance_completed_result_relation_export(
            preparation,
            31,
            before_metadata~,
          )
          .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
          .require_native_local_effect_proposal(report).0 {
      ()
    }
    let stream = @execution.finish_completed_result_relation_export_preparation(
        preparation,
      )
      .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
      .require_native_local_effect_proposal(report)
    entry.stream = Some(stream)
    let funding = if measure_results {
      let workspace = if before_metadata is Some(_) {
        native_local_effect_open_export_metadata(preparation, stream).require_native_local_effect_proposal(
          report,
        )
      } else {
        let fixed = construction.recipe[0]
        @execution.execution_capacity_execution_bytes(fixed) -
        @execution.execution_capacity_retained_bytes(fixed)
      }
      Some(construction.export_row_funding(workspace, issue => report(issue)))
    } else {
      None
    }
    let before_emit = funding.map(original => original.0)
    let before_decode = funding.map(original => original.1)
    let fund_references = funding.map(original => original.3)
    let before_measure = if before_metadata is Some(_) {
      before_emit
    } else {
      None
    }
    while @execution.next_completed_output_export_canonical_row(
            stream,
            wire.max_nodes,
            wire.max_depth,
            limits.output_work,
            before_emit~,
            before_decode~,
            before_measure=before_emit,
            fund_references~,
          )
          .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
          .require_native_local_effect_proposal(report)
          is Some(_) {
      ()
    }
    let (receipt, _) = @execution.finish_completed_relation_export(
        stream,
        before_finish=before_measure,
      )
      .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
      .require_native_local_effect_proposal(report)
    entry.receipt = Some(receipt)
    if before_metadata is Some(_) {
      construction
      .retain_export_metadata(preparation, receipt)
      .require_native_local_effect_proposal(report)
    }
    let definition = construction
      .issue_result_definition(self._retained_prepared, unit, name)
      .require_native_local_effect_proposal(report)
    entry._retained_definition = Some(definition)
    let funding = if measure_results {
      Some(construction.model_result_artifact_funding(report, definition))
    } else {
      None
    }
    let artifact = work
      .local_effect_model_artifact(
        materials,
        held.inputs,
        exported,
        acquired,
        definition,
        receipt,
        16384,
        1024,
        20,
        funding~,
      )
      .map_err(issue => NativeLocalEffectProposalIssue::Artifact(issue))
      .require_native_local_effect_proposal(report)
    entry.artifact = Some(artifact)
    if funding is None {
      for
        body in [
          @host.client_effect_local_result_artifact_json(artifact),
          @host.client_effect_local_result_derivation_json(artifact),
          @host.client_effect_local_result_ordering_json(artifact),
        ] {
        construction
        .retain_wire(body)
        .require_native_local_effect_proposal(report)
      }
    }
    let rows = entry.snapshot_effect_model_result(
      construction, limits, stream, receipt, report,
    )
    entry._retained_dependency = Some(
      @host.admit_client_effect_dependency_capture(
        materials,
        held.inputs,
        artifact,
        entry.index,
        exported,
        receipt,
        rows,
        max_bytes,
        wire.max_nodes,
        wire.max_depth,
        before_body=Some((bytes, nodes, depth) => {
          construction.prepare_canonical(report, bytes, nodes, depth)
        }),
      )
      .map_err(issue => NativeLocalEffectProposalIssue::Dependency(issue))
      .require_native_local_effect_proposal(report),
    )
  }
  if held.unit_results.length() != expected {
    refuse_model_effect_input("LocalOriginalEffectUnitResultsUnavailable")
  }
}

///|
fn NativeLocalEffectUnitResult::snapshot_effect_model_result(
  entry : Self,
  construction : NativeLocalEffectCaptureConstruction,
  limits : @infer.Limits,
  stream : @execution.CompletedOutputExport,
  receipt : @execution.CompletedRelationExportReceipt,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> String raise Error {
  let wire = limits.identity.wire
  let (bytes, nodes, _, depth) = @execution.completed_relation_export_snapshot_extent(
      stream, receipt,
    )
    .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
    .require_native_local_effect_proposal(report)
  if !construction.prepare_snapshot(
      report,
      Int32::max(1, bytes),
      Int32::max(1, nodes),
      Int32::max(1, depth),
    ) {
    refuse_model_effect_input("LocalOriginalEffectUnitResultsUnavailable")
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
  entry.snapshot = Some(snapshot)
  while !snapshot
        .advance(256)
        .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
        .require_native_local_effect_proposal(report).0 {
    ()
  }
  let (rows, _) = snapshot
    .finish()
    .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
    .require_native_local_effect_proposal(report)
  snapshot.cancel()
  entry.snapshot = None
  entry._retained_wire = Some(rows)
  rows
}

///|
/// The producer still holds its original completed stream and receipt.
fn NativeLocalEffectUnitResult::capture_original_effect_model_dependency(
  entry : Self,
  materials : @host.ClientEffectRunMaterials,
  inputs : @strategy.CapturedEffectInputs,
  unit : @strategy.CapturedEffectLocalUnitInputs,
  construction : NativeLocalEffectCaptureConstruction,
  limits : @infer.Limits,
  max_bytes : Int32,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> @host.ClientEffectDependencyCapture raise Error {
  guard entry.artifact is Some(artifact) &&
    entry.stream is Some(stream) &&
    entry.receipt is Some(receipt) &&
    entry.exported is Some(exported) else {
    raise NativeLocalEffectPreviewIssue::DependencyInventoryUnavailable
  }
  let rows = entry.snapshot_effect_model_result(
    construction, limits, stream, receipt, report,
  )
  let wire = limits.identity.wire
  let capture = @host.admit_client_effect_unit_dependency_capture(
      materials,
      inputs,
      unit,
      artifact,
      entry.index,
      exported,
      receipt,
      rows,
      max_bytes,
      wire.max_nodes,
      wire.max_depth,
      before_body=Some((bytes, nodes, depth) => {
        construction.prepare_canonical(report, bytes, nodes, depth)
      }),
    )
    .map_err(issue => NativeLocalEffectProposalIssue::Dependency(issue))
    .require_native_local_effect_proposal(report)
  entry._retained_dependency = Some(capture)
  entry._retained_wire = None
  capture
}
