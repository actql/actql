///|
fn[T] Option::require_original_effect_model_source_input(
  self : Self[T],
) -> T raise NativeLocalFileEffectModelIssue {
  self.unwrap_or_else(() => {
    refuse_model_effect_input("LocalOriginalEffectImportsUnavailable")
  })
}

///|
// Unit numbers come from checked producer edges, not retention order. The
// array owns the original pins and still releases consumers before producers.
fn NativeLocalFileEffectWork::retained_model_source_unit(
  self : Self,
  unit : Int32,
) -> NativeLocalEffectModelSourceUnit? {
  guard self.model_source_positions.get(unit) is Some(index) &&
    self.model_source_units.get(index) is Some(held) &&
    held.unit == unit else {
    return None
  }
  Some(held)
}

///|
// Bind the checked upstream Result, exported from the same acquired Source
// task, before the Model derives its CallScope from the completed input.
fn NativeLocalFileEffectWork::bind_original_effect_model_source_units(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  held : NativeLocalEffectModelRead,
  work : NativeClientMockModelWork,
  retention : @publication.PublicationContract,
  report : (NativeLocalEffectProposalIssue) -> Unit,
  sources~ : @host.ClientInferComposedSources?,
) -> Unit raise Error {
  let occurrence = work.graph.occurrence
  let mut needs_keyed_result = sources
    .map(original => {
      @host.client_infer_composed_sources_needs_keyed_result(
        original, occurrence,
      )
    })
    .unwrap_or(false)
  if @host.client_infer_occurrence_result_import_bound(occurrence) == 0 {
    return
  }
  guard self.effect_capture is Some(captured) else {
    refuse_model_effect_input("LocalOriginalEffectImportsUnavailable")
  }
  self.materialize_preconsumer_effect_units(
    run, captured, held, work, retention, report,
  )
  let active = require_model_effect_step(work.borrow_opened_original_model())
  for index in 0..<@host.client_infer_occurrence_result_import_bound(occurrence) {
    guard @host.client_infer_occurrence_reached_result_import_at(
        occurrence, index,
      )
      is Some((unit, name)) else {
      continue
    }
    let selected = self
      .retained_model_source_unit(unit)
      .require_original_effect_model_source_input()
    let result = retained_effect_model_unit_result(captured, selected, name).require_original_effect_model_source_input()
    let artifact = result.artifact.require_original_effect_model_source_input()
    if needs_keyed_result &&
      sources is Some(original) &&
      @host.client_effect_keyed_model_result_lends_original(
        original, occurrence, index, artifact,
      ) {
      needs_keyed_result = false
    }
    require_model_effect_step(
      @infer.bind_result_artifact_input(
        active,
        index,
        artifact,
        selected.manifest.require_original_effect_model_source_input(),
      ).map_err(issue => NativeClientMockModelIssue::Model(issue)),
    )
  }
  if needs_keyed_result {
    require_model_effect_step(
      Err(
        NativeClientMockModelIssue::Model(
          @infer.CallScope(@host.UnsupportedBindings),
        ),
      ),
    )
  }
}

///|
// The driver retains each checked predecessor before its first consumer.
// Issue already completed ancestors in checked order within the Model Read;
// later consumers reuse the same artifacts and manifest.
fn NativeLocalFileEffectWork::materialize_preconsumer_effect_units(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  captured : @strategy.CapturedEffectRunDAG,
  held : NativeLocalEffectModelRead,
  work : NativeClientMockModelWork,
  retention : @publication.PublicationContract,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> Unit raise Error {
  let (_, receiver, _) = @host.client_infer_occurrence_coordinates(
    work.graph.occurrence,
  )
  let graph = @strategy.captured_dag_graph(
    @strategy.captured_effect_run_dag(captured),
  )
  let program = @strategy.graph_program(graph)
  let limits = work._retained_limits
  let wire = limits.identity.wire
  let plan = self._retained_plan
  let request = self.first.request
  for unit in 0..<receiver {
    guard self.retained_model_source_unit(unit) is Some(selected) &&
      selected.manifest is None else {
      continue
    }
    let provenance = match
      @host.client_effect_preconsumer_input_provenance(
        self._retained_prepared,
        selected.inputs,
        captured,
        unit,
      ) {
      Ok(value) => value
      Err(issue) => raise NativeLocalFileEffectModelIssue::UnitInvocation(issue)
    }
    if !provenance.result_ordinals.is_empty() {
      let originals = Array(capacity=provenance.result_ordinals.length())
      for index in provenance.result_ordinals {
        let (producer, name) = @host.client_unit_result_import_at(
          program, unit, index,
        ).require_original_effect_model_source_input()
        let previous = self
          .retained_model_source_unit(producer)
          .require_original_effect_model_source_input()
        let result = retained_effect_model_unit_result(captured, previous, name).require_original_effect_model_source_input()
        originals.push(
          @host.OriginalResult(
            index,
            result.artifact.require_original_effect_model_source_input(),
            previous.manifest.require_original_effect_model_source_input(),
          ),
        )
      }
      for lookup in self.model_lookups {
        if lookup.at.0 == unit && lookup.holding.val is Some(held) {
          originals.push(@host.OriginalLookup(held))
        }
      }
      if !provenance.direct_inputs.is_empty() {
        originals.push(
          @host.OriginalDirect(
            self.original_effect_model_source_unit_inputs(held, unit),
          ),
        )
      }
      let fund = (name, shape) => {
        @local.installed_effect_imported_model_evidence_body_capacity(
          name,
          shape,
          @publication.publication_contract_identity(self.first.definition),
          0L,
        )
        .map(value => {
          @local.reserve_effect_unit_publication_capacity(
            run, plan, request, value,
          )
          is Ok(_)
        })
        .unwrap_or(false)
      }
      let prepared = @host.issue_client_effect_preconsumer_unit_evidence(
        provenance,
        originals,
        retention,
        wire.max_bytes,
        wire.max_nodes,
        wire.max_depth,
        limits.output_work,
        fund,
      )
      let imported = match prepared {
        Ok(value) => value
        Err(Invocation(issue)) =>
          raise NativeLocalFileEffectModelIssue::UnitInvocation(issue)
        Err(issue) => {
          report(Imports(issue))
          raise NativeLocalEffectProposalStop::ImportsUnavailable
        }
      }
      self.prepare_effect_model_unit_results(
        run,
        captured,
        unit,
        ComputedUnit(work, retention, Some(imported)),
        report,
      )
      |> ignore
    } else if @host.client_captured_effect_unit_is_literal(
        self._retained_prepared,
        captured,
        selected.inputs,
        unit,
      ) {
      self.prepare_effect_model_unit_results(
        run,
        captured,
        unit,
        ComputedUnit(work, retention, None),
        report,
      )
      |> ignore
    } else {
      let originals = self.original_effect_model_source_unit_inputs(held, unit)
      self.prepare_effect_model_source_unit(
        run, captured, originals, unit, retention, report,
      )
      |> ignore
    }
  }
}

///|
fn retained_effect_model_unit_result(
  captured : @strategy.CapturedEffectRunDAG,
  selected : NativeLocalEffectModelSourceUnit,
  name : String,
) -> NativeLocalEffectUnitResult? {
  // Live and resumed consumers borrow the same completed producer. A
  // previous Model also owns a revocable preconsumer observation.
  guard selected.original is Some(original) && selected.manifest is Some(_) else {
    return None
  }
  if original is CompletedModel(evidence, issued) {
    guard @infer.preconsumer_model_unit_acquired_evidence(evidence)
      is Some(current) &&
      physical_equal(current, issued) else {
      return None
    }
  }
  guard @strategy.captured_effect_local_unit_inputs_match_run(
    selected.inputs,
    captured,
  ) else {
    return None
  }
  selected.results
  .iter()
  .find_first(result => {
    @strategy.captured_effect_local_unit_result_at(
      selected.inputs,
      result.index,
    )
    .map(value => {
      @execution.managed_result_occurrence_name(
        @strategy.captured_any_result_borrow_occurrence(
          @strategy.captured_effect_local_result_borrow(value),
        ),
      ) ==
      name
    })
    .unwrap_or(false)
  })
}

///|
fn NativeLocalFileEffectWork::open_effect_model_source_unit_host(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> @strategy.CapturedEffectRunDAG raise Error {
  let (host, captured, _) = @local.open_installed_effect_managed_host(
      run,
      self.first.bound,
      [],
    )
    .map_err(issue => NativeLocalEffectProposalIssue::Managed(issue))
    .require_native_local_effect_proposal(report)
    .require_original_effect_model_source_input()
  self.effect_host = Some(host)
  self.effect_capture = Some(captured)
  captured
}

///|
fn NativeLocalFileEffectWork::original_effect_model_source_unit_inputs(
  self : Self,
  held : NativeLocalEffectModelRead,
  unit : Int32,
) -> @host.ClientEffectSourceUnitInputs raise NativeLocalFileEffectModelIssue {
  let prepared = self._retained_prepared
  let plan = self._retained_plan
  let request = self.first.request
  let definition = self.first.definition
  let admission = @host.client_effect_allowed_run_admission(self.first.allowed)
  let limits = self.first._retained_models[0]._retained_limits.identity.wire
  let policy = @host.prepared_client_effect_publication_data_policy_cid(
    prepared,
  ).require_original_effect_model_source_input()
  guard @local.prepared_installed_effect_source_occurrences(
      plan, prepared, request,
    )
    is Ok(Some(occurrences)) else {
    refuse_model_effect_input("LocalOriginalModelSourcesUnavailable")
  }
  let originals = @host.prepare_client_effect_source_unit_receipts(
    prepared,
    self.first.allowed.compilation,
    admission,
    definition,
    occurrences,
    unit,
    held.receipts,
    @host.client_request_authority_scope_cid(request),
    policy,
    limits.max_bytes,
    limits.max_nodes,
    limits.max_depth,
    retained_source_metadata=held.retained_source_metadata,
  )
  match originals {
    Ok(value) => value
    Err(issue) => raise NativeLocalFileEffectModelIssue::SourceUnit(issue)
  }
}

///|
fn NativeLocalFileEffectWork::prepare_effect_model_source_unit(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  captured : @strategy.CapturedEffectRunDAG,
  originals : @host.ClientEffectSourceUnitInputs,
  unit : Int32,
  retention : @publication.PublicationContract,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> NativeLocalEffectModelSourceUnit raise Error {
  let plan = self._retained_plan
  let request = self.first.request
  let wire = self.first._retained_models[0]._retained_limits.identity.wire
  let (bytes, nodes, depth) = (wire.max_bytes, wire.max_nodes, wire.max_depth)
  let combined = @local.prepare_installed_effect_model_source_unit(
      run, plan, request, originals, unit, retention, bytes, nodes, depth,
    )
    .map_err(issue => NativeLocalEffectProposalIssue::UnitPublication(issue))
    .require_native_local_effect_proposal(report)
  self.prepare_effect_model_unit_results(
    run,
    captured,
    unit,
    AcquiredUnit(combined),
    report,
  )
}

///|
pub enum NativeEffectModelUnitOriginal {
  AcquiredSource(@host.ClientEffectCombinedSourceUnit)
  ComputedResult(
    @publication.PublicationContract,
    @host.ClientEffectImportedEvidence?,
  )
  CompletedModel(
    @infer.PreconsumerModelUnitEvidence,
    @host.ClientEffectModelAcquiredEvidence,
  )
}

///|
priv enum NativeEffectModelUnitPreparation {
  AcquiredUnit(@host.ClientEffectCombinedSourceUnit)
  ComputedUnit(
    NativeClientMockModelWork,
    @publication.PublicationContract,
    @host.ClientEffectImportedEvidence?,
  )
  CompletedUnit(
    @infer.PreconsumerModelUnitEvidence,
    @host.ClientEffectModelAcquiredEvidence,
  )
}

///|
// Pin the actual completed Task before its next checked consumer starts.
// The existing Effect owner retains each export before any later callback.
fn NativeLocalFileEffectWork::retain_effect_model_unit_exports(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  captured : @strategy.CapturedEffectRunDAG,
  unit : Int32,
  report : (NativeLocalEffectProposalIssue) -> Unit,
  managed_tasks~ : @local.LocalValuesTaskExecutionScope[
    @local.LocalValuesExecution,
  ]? = None,
) -> NativeLocalEffectModelSourceUnit raise Error {
  if self.retained_model_source_unit(unit) is Some(original) {
    return original
  }
  let plan = self._retained_plan
  let request = self.first.request
  let dag = @strategy.captured_effect_run_dag(captured)
  let graph = @strategy.captured_dag_graph(dag)
  guard self.model_producers is Some(producers) &&
    producers.get(unit) is Some(selected) else {
    refuse_model_effect_input("LocalOriginalEffectImportsUnavailable")
  }
  let producer = match selected {
    Some(original) => original
    None => {
      guard @checked.unit_publication_count(@strategy.graph_program(graph), unit)
        is Some(count) else {
        refuse_model_effect_input("LocalOriginalEffectImportsUnavailable")
      }
      let producer = match native_pin_whole_model_producer(
        dag, unit, count, 65536, capacity => {
          @local.reserve_effect_unit_publication_capacity(
            run, plan, request, capacity,
          ) is Ok(_)
        },
      ) {
        Ok(value) => value
        Err(@local.Driver(Execution(issue))) => {
          let refusal = NativeLocalEffectProposalIssue::UnitPublication(Pin(issue))
          Err(refusal).require_native_local_effect_proposal(report)
        }
        Err(_) => refuse_model_effect_input("LocalOriginalEffectImportsUnavailable")
      }
      producers[unit] = Some(producer)
      producer
    }
  }
  let inputs = @local.borrow_installed_effect_model_unit_results(
      run, plan, request, captured, unit, producer.pins,
    )
    .map_err(issue => NativeLocalEffectProposalIssue::UnitPublication(issue))
    .require_native_local_effect_proposal(report)
  let selected : NativeLocalEffectModelSourceUnit = {
    unit,
    inputs,
    results: [],
    manifest: None,
    original: None,
  }
  self.model_source_positions[unit] = self.model_source_units.length()
  self.model_source_units.push(selected)
  for index in 0..<@strategy.captured_effect_local_unit_result_count(inputs) {
    let entry = native_local_effect_unit_result(index)
    selected.results.push(entry)
    let exported = if managed_tasks is Some(tasks) &&
      @strategy.captured_effect_local_unit_result_at(inputs, index)
      is Some(result) &&
      @strategy.captured_any_result_borrow_requires_managed_export(
        @strategy.captured_effect_local_result_borrow(result),
      ) {
      let managed = tasks
        .prepare_effect_model_result_export(
          run, plan, request, captured, inputs, index,
        )
        .map_err(issue => NativeLocalEffectProposalIssue::ManagedExport(issue))
        .require_native_local_effect_proposal(report)
      entry.managed_export = Some(managed)
      managed.captured_export().require_original_effect_model_source_input()
    } else {
      @local.prepare_installed_effect_model_unit_result_export(
        run, plan, request, captured, inputs, index,
      )
      .map_err(issue => NativeLocalEffectProposalIssue::UnitPublication(issue))
      .require_native_local_effect_proposal(report)
    }
    entry.exported = Some(exported)
  }
  selected
}

///|
// Keep stream and receipt on the producer's existing Result owner. A
// consumer can demand the ordered view before the Manifest is issued.
fn NativeLocalEffectUnitResult::finish_model_export(
  self : Self,
  wire : @execution.RowWireLimits,
  work : Int32,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> @execution.CompletedRelationExportReceipt raise Error {
  let exported = self.exported.require_original_effect_model_source_input()
  if self.receipt is Some(receipt) {
    guard self.stream is Some(_) &&
      @execution.completed_result_export_preparation_matches_receipt(
        @strategy.captured_effect_local_result_export_preparation(exported),
        receipt,
      ) else {
      refuse_model_effect_input("LocalOriginalEffectImportsUnavailable")
    }
    return receipt
  }
  guard self.stream is None else {
    refuse_model_effect_input("LocalOriginalEffectImportsUnavailable")
  }
  let (_, receipt) = finish_original_effect_source_result_export(
    exported,
    256,
    wire,
    work,
    stream => self.stream = Some(stream),
    receipt => self.receipt = Some(receipt),
    report,
  )
  receipt
}

///|
fn NativeLocalFileEffectWork::stage_effect_model_result_input(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  captured : @strategy.CapturedEffectRunDAG,
  unit : Int32,
  edge : Int32,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> Unit raise Error {
  let graph = @strategy.captured_dag_graph(
    @strategy.captured_effect_run_dag(captured),
  )
  guard self.retained_model_source_unit(unit) is Some(selected) &&
    @strategy.captured_effect_local_unit_inputs_match_run(
      selected.inputs,
      captured,
    ) &&
    @strategy_view.graph_result_input_port(graph, edge) is Ok(Some(port)) else {
    refuse_model_effect_input("LocalOriginalEffectImportsUnavailable")
  }
  let entry = selected.results
    .iter()
    .find_first(entry => {
      guard @strategy.captured_effect_local_unit_result_at(
          selected.inputs,
          entry.index,
        )
        is Some(result) else {
        return false
      }
      let occurrence = @strategy.captured_any_result_borrow_occurrence(
        @strategy.captured_effect_local_result_borrow(result),
      )
      physical_equal(
        @execution.managed_result_occurrence_port(occurrence),
        port,
      )
    })
    .require_original_effect_model_source_input()
  let limits = self.first._retained_models[0]._retained_limits
  let receipt = entry.finish_model_export(
    limits.identity.wire,
    limits.output_work,
    report,
  )
  @local.retain_installed_effect_model_unit_result_input(
    run,
    self._retained_plan,
    self.first.request,
    entry.exported.require_original_effect_model_source_input(),
    receipt,
    edge,
  )
  .map_err(issue => NativeLocalEffectProposalIssue::UnitPublication(issue))
  .require_native_local_effect_proposal(report)
}

///|
// All issuers use the same checked Task pin, Result receipt and Unit manifest.
fn NativeLocalFileEffectWork::prepare_effect_model_unit_results(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  captured : @strategy.CapturedEffectRunDAG,
  unit : Int32,
  preparation : NativeEffectModelUnitPreparation,
  report : (NativeLocalEffectProposalIssue) -> Unit,
  managed_tasks~ : @local.LocalValuesTaskExecutionScope[
    @local.LocalValuesExecution,
  ]? = None,
) -> NativeLocalEffectModelSourceUnit raise Error {
  let plan = self._retained_plan
  let request = self.first.request
  let definition = self.first.definition
  let admission = @host.client_effect_allowed_run_admission(self.first.allowed)
  let limits = match preparation {
    ComputedUnit(work, _, _) => work._retained_limits
    _ => self.first._retained_models[0]._retained_limits
  }
  let wire = limits.identity.wire
  let (bytes, nodes, depth) = (wire.max_bytes, wire.max_nodes, wire.max_depth)
  let selected = self.retain_effect_model_unit_exports(
    run,
    captured,
    unit,
    report,
    managed_tasks~,
  )
  if preparation is ComputedUnit(_, _, _) {
    guard selected.original is None &&
      selected.results.all(entry => {
        entry.exported is Some(_) && entry.artifact is None
      }) else {
      refuse_model_effect_input("LocalOriginalEffectImportsUnavailable")
    }
  }
  let inputs = selected.inputs
  let artifacts = []
  let computed_results = []
  for entry in selected.results {
    let exported = entry.exported.require_original_effect_model_source_input()
    let receipt = entry.finish_model_export(wire, limits.output_work, report)
    let issued = match preparation {
      AcquiredUnit(combined) =>
        @local.prepare_installed_effect_model_source_unit_artifact(
          run, plan, request, inputs, exported, combined, receipt, admission, definition,
          bytes, nodes, depth,
        )
      ComputedUnit(_, _, _) => {
        computed_results.push((exported, receipt))
        continue
      }
      CompletedUnit(evidence, _) =>
        @infer.prepare_installed_effect_model_unit_artifact(
          run,
          plan,
          request,
          self._retained_prepared,
          evidence,
          inputs,
          exported,
          receipt,
          admission,
          bytes,
          nodes,
          depth,
        )
    }
    let artifact = issued
      .map_err(issue => NativeLocalEffectProposalIssue::UnitPublication(issue))
      .require_native_local_effect_proposal(report)
    entry.artifact = Some(artifact)
    artifacts.push(artifact)
  }
  let (invocation, original) = match preparation {
    AcquiredUnit(combined) =>
      (
        @host.client_effect_combined_source_unit_invocation(combined),
        AcquiredSource(combined),
      )
    ComputedUnit(work, retention, imported) => {
      let (invocation, issued, scope) = @local.prepare_installed_effect_model_computed_unit_artifacts(
          run,
          plan,
          request,
          work.compiled,
          work.graph,
          inputs,
          computed_results,
          retention,
          bytes,
          nodes,
          depth,
          imported~,
        )
        .map_err(issue => NativeLocalEffectProposalIssue::UnitPublication(issue))
        .require_native_local_effect_proposal(report)
      for index, artifact in issued {
        selected.results[index].artifact = Some(artifact)
        artifacts.push(artifact)
      }
      (invocation, ComputedResult(scope, imported))
    }
    CompletedUnit(evidence, acquired) =>
      (
        @host.client_effect_model_acquired_invocation(acquired),
        CompletedModel(evidence, acquired),
      )
  }
  selected.manifest = Some(
    @local.prepare_installed_effect_model_unit_manifest(
      run, plan, request, invocation, artifacts, bytes, nodes, depth,
    )
    .map_err(issue => NativeLocalEffectProposalIssue::UnitPublication(issue))
    .require_native_local_effect_proposal(report),
  )
  selected.original = Some(original)
  selected
}
