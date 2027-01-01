///|
// Complete the SAME Unit Manifest. Select each original borrow's physical
// exporter, never a Model task number, failed export or equal row contents.
fn NativeLocalFileEffectWork::prepare_model_effect_unit_results(
  self : Self,
  held : NativeLocalEffectProposals,
  work : NativeClientMockModelWork,
  models : Array[NativeClientMockModelWork],
  unit : Int32,
  max_bytes : Int32,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> Unit raise Error {
  guard held.construction is Some(construction) &&
    held.materials is Some(materials) &&
    held.origin is Some(ModelAcquired(_, _, _)) &&
    self.model_use is Some(_) else {
    refuse_model_effect_input("LocalOriginalEffectUnitResultsUnavailable")
  }
  let start = held.unit_results.length()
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
    let rows = @strategy.captured_any_result_borrow_row_count(borrow).unwrap_or(
      limits.output_workspace,
    )
    if !construction.fund_proposal_export_order(report, limits, rows) {
      refuse_model_effect_input("LocalOriginalEffectUnitResultsUnavailable")
    }
    let before_metadata = Some(construction.export_metadata_funding(report))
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
    let workspace = native_local_effect_open_export_metadata(
      preparation, stream,
    ).require_native_local_effect_proposal(report)
    let (emit, decode, _, references) = construction.export_row_funding(
      workspace, report,
    )
    let before_emit = Some(emit)
    let before_decode = Some(decode)
    let fund_references = Some(references)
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
        before_finish=before_emit,
      )
      .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
      .require_native_local_effect_proposal(report)
    entry.receipt = Some(receipt)
    construction
    .retain_export_metadata(preparation, receipt)
    .require_native_local_effect_proposal(report)
    let definition = construction
      .issue_result_definition(self._retained_prepared, unit, name)
      .require_native_local_effect_proposal(report)
    entry._retained_definition = Some(definition)
    let funding = Some(
      construction.model_result_artifact_funding(report, definition),
    )
    let artifact = self
      .issue_model_effect_unit_artifact(
        held, work, models, exported, definition, receipt, funding,
      )
      .map_err(issue => NativeLocalEffectProposalIssue::Artifact(issue))
      .require_native_local_effect_proposal(report)
    entry.artifact = Some(artifact)
    let (rows, keys) = snapshot_effect_result(
      construction,
      stream,
      receipt,
      wire,
      limits.output_workspace,
      snapshot => entry.snapshot = snapshot,
      report,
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
        max_bytes.min(@publication.CAPTURED_EFFECT_DEPENDENCY_MAX_BYTES),
        wire.max_nodes,
        wire.max_depth,
        before_body=Some(construction.snapshot_dependency_funding(report, keys)),
      )
      .map_err(issue => NativeLocalEffectProposalIssue::Dependency(issue))
      .require_native_local_effect_proposal(report),
    )
    construction.return_source_snapshot()
  }
  if held.unit_results.length() - start != expected {
    refuse_model_effect_input("LocalOriginalEffectUnitResultsUnavailable")
  }
}

///|
fn snapshot_effect_result(
  construction : NativeLocalEffectCaptureConstruction,
  stream : @execution.CompletedOutputExport,
  receipt : @execution.CompletedRelationExportReceipt,
  wire : @execution.RowWireLimits,
  workspace : Int32,
  retain : (@execution.CompletedRelationSnapshotPreparation?) -> Unit,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> (String, (Int32, Int32)) raise NativeLocalEffectProposalStop {
  let (bytes, nodes, _, depth) = @execution.completed_relation_export_snapshot_extent(
      stream, receipt,
    )
    .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
    .require_native_local_effect_proposal(report)
  guard construction.source_snapshot is None else {
    report(Managed(InsufficientCapacity))
    raise NativeLocalEffectProposalStop::Unavailable
  }
  let slots = Int32::min(
    workspace,
    @execution.completed_relation_export_snapshot_workspace_slots(
      receipt, depth,
    ),
  )
  let fields = @execution.completed_relation_export_field_names_view(receipt)
  construction.begin_source_snapshot()
  if !construction.prepare_snapshot(
      report,
      bytes,
      nodes,
      depth,
      slots,
      fields.length(),
    ) {
    raise NativeLocalEffectProposalStop::Unavailable
  }
  let keys = @execution.completed_relation_export_snapshot_key_extent(
      stream, receipt,
    )
    .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
    .require_native_local_effect_proposal(report)
  let snapshot = @execution.start_completed_relation_export_snapshot(
      stream,
      receipt,
      wire.max_bytes,
      wire.max_nodes,
      wire.max_depth,
      slots,
    )
    .map_err(issue => NativeLocalEffectProposalIssue::Completed(issue))
    .require_native_local_effect_proposal(report)
  retain(Some(snapshot))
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
  retain(None)
  (rows, keys)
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
  let wire = limits.identity.wire
  let (rows, keys) = snapshot_effect_result(
    construction,
    stream,
    receipt,
    wire,
    limits.output_workspace,
    snapshot => entry.snapshot = snapshot,
    report,
  )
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
      before_body=Some(construction.snapshot_dependency_funding(report, keys)),
    )
    .map_err(issue => NativeLocalEffectProposalIssue::Dependency(issue))
    .require_native_local_effect_proposal(report)
  entry._retained_dependency = Some(capture)
  construction.return_source_snapshot()
  capture
}
