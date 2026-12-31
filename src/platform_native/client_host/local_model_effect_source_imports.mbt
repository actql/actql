///|
// Borrow each ordinal from its retained producer Unit. The original Model
// acquisition verifies ModelPort / CommittedPredecessor against CallScope.
fn NativeLocalFileEffectWork::prepare_original_model_effect_result_imports(
  self : Self,
  held : NativeLocalEffectProposals,
  scope : @host.ClientInferCallScope,
  max_work : Int32,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> Unit raise Error {
  let prepared = self._retained_prepared
  let occurrence = scope.plan.occurrence
  let (_, consumer, _) = @host.client_infer_occurrence_coordinates(occurrence)
  let count = @host.client_infer_occurrence_result_import_bound(occurrence)
  guard @host.client_infer_occurrence_matches_effect(occurrence, prepared) &&
    @host.client_infer_result_input_inventory_current(scope) else {
    raise NativeLocalEffectProposalStop::ImportsUnavailable
  }
  guard held.construction is Some(construction) &&
    self.effect_capture is Some(captured) &&
    count <= max_work &&
    held.imports is None &&
    held.import_observations.is_empty() else {
    raise NativeLocalEffectProposalStop::ImportsUnavailable
  }
  if count == 0 {
    return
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
