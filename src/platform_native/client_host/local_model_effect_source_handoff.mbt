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
  work : NativeClientMockModelWork,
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
  let limits = work._retained_limits
  for unit in 0..<receiver {
    guard self.retained_model_source_unit(unit) is Some(selected) &&
      selected.manifest is None else {
      continue
    }
    let imported = self.prepare_retained_effect_unit_inputs(
      run,
      captured,
      selected,
      BorrowedModel(held),
      retention,
      limits.identity.wire,
      limits.output_work,
      report,
    )
    self.prepare_effect_model_unit_results(
      run,
      captured,
      unit,
      ComputedUnit(work, retention, imported),
      report,
    )
    |> ignore
  }
}

///|
priv enum NativeRetainedEffectUnitSourceOwner {
  BorrowedModel(NativeLocalEffectModelRead)
  PublishedUnitSources(String)
}

///|
fn NativeLocalFileEffectWork::prepare_retained_effect_unit_inputs(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  captured : @strategy.CapturedEffectRunDAG,
  selected : NativeLocalEffectModelSourceUnit,
  source_owner : NativeRetainedEffectUnitSourceOwner,
  retention : @publication.PublicationContract,
  wire : @execution.RowWireLimits,
  work : Int32,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> @host.ClientEffectImportedEvidence? raise Error {
  let graph = @strategy.captured_dag_graph(
    @strategy.captured_effect_run_dag(captured),
  )
  let program = @strategy.graph_program(graph)
  let plan = self._retained_plan
  let request = self.first.request
  let unit = selected.unit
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
  let mut selected_lookup = None
  let lookups = self.model_lookups
    .iter()
    .filter_map(entry => entry.holding.val)
    .concat(self.lookup_holdings.iter().filter_map(entry => entry.val))
  for lookup in lookups {
    if !@host.client_effect_preconsumer_uses_lookup(provenance, lookup) {
      continue
    }
    if !originals.any(original => {
        original is @host.OriginalLookup(retained) &&
        physical_equal(retained, lookup)
      }) {
      originals.push(@host.OriginalLookup(lookup))
      guard selected_lookup is None else {
        raise NativeLocalFileEffectModelIssue::UnitInvocation(
          ForeignSourceObservation,
        )
      }
      selected_lookup = Some(lookup)
    }
  }
  if !provenance.direct_inputs.is_empty() {
    guard @local.prepared_installed_effect_source_occurrences(
        plan,
        self._retained_prepared,
        request,
      )
      is Ok(Some(occurrences)) else {
      refuse_model_effect_input("LocalOriginalModelSourcesUnavailable")
    }
    let slots = match
      @host.client_effect_preconsumer_direct_slots(provenance, occurrences) {
      Ok(value) => value
      Err(issue) => raise NativeLocalFileEffectModelIssue::UnitInvocation(issue)
    }
    let authority = @host.client_request_authority_scope_cid(request)
    let direct = match source_owner {
      BorrowedModel(held) => {
        self.retain_original_effect_model_source_receipts(
          held,
          run,
          plan,
          authority,
          slots[:],
          selected_lookup,
        )
        let prepared = self._retained_prepared
        let policy = @host.prepared_client_effect_publication_data_policy_cid(
          prepared,
        ).require_original_effect_model_source_input()
        match
          @host.prepare_client_effect_source_unit_receipts(
            prepared,
            self.first.allowed.compilation,
            @host.client_effect_allowed_run_admission(self.first.allowed),
            self.first.definition,
            occurrences,
            slots[:],
            slot => held.receipts.get(slot),
            authority,
            policy,
            wire.max_bytes,
            wire.max_nodes,
            wire.max_depth,
            retained_source_metadata=held.retained_source_metadata,
          ) {
          Ok(Some(value)) => value
          Ok(None) =>
            raise NativeLocalFileEffectModelIssue::UnitInvocation(
              MissingCapturedInput,
            )
          Err(issue) => raise NativeLocalFileEffectModelIssue::SourceUnit(issue)
        }
      }
      PublishedUnitSources(completed) => {
        let acquired = self.retain_selected_effect_unit_source_receipts(
          run,
          captured,
          occurrences,
          slots[:],
          completed,
        )
        match
          acquired.prepare_completed_effect_direct_inputs(
            self.first,
            plan,
            occurrences,
            slots[:],
          ) {
          Ok(Some(value)) => value
          Ok(None) =>
            raise NativeLocalFileEffectModelIssue::UnitInvocation(
              MissingCapturedInput,
            )
          Err(issue) => raise NativeLocalDirectFileEffectIssue::Evidence(issue)
        }
      }
    }
    originals.push(@host.OriginalDirect(direct))
  }
  let imported = if originals.is_empty() &&
    @host.client_captured_effect_unit_is_literal(
      self._retained_prepared,
      captured,
      selected.inputs,
      unit,
    ) {
    None
  } else {
    let fund = (name, shape, _) => {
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
    match
      @host.issue_completed_client_effect_unit_evidence(
        @host.AcquiredProducer(provenance, originals, work),
        retention,
        wire.max_bytes,
        wire.max_nodes,
        wire.max_depth,
        fund,
      ) {
      Ok((_, value)) => value
      Err(Invocation(issue)) =>
        raise NativeLocalFileEffectModelIssue::UnitInvocation(issue)
      Err(issue) => {
        report(Imports(issue))
        raise NativeLocalEffectProposalStop::ImportsUnavailable
      }
    }
  }
  imported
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
pub enum NativeEffectModelUnitOriginal {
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
  ComputedUnit(
    NativeClientMockModelWork,
    @publication.PublicationContract,
    @host.ClientEffectImportedEvidence?,
  )
  CompletedUnit(
    @infer.PreconsumerModelUnitEvidence,
    @host.ClientEffectModelAcquiredEvidence,
  )
  PublishedUnit(
    @host.ClientCompiledRun,
    @publication.PublicationContract,
    @host.ClientEffectImportedEvidence?,
  )
}

///|
// Both the Result receiver and Effect publication borrow this Work's table.
fn NativeLocalFileEffectWork::fund_effect_unit_producers(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  captured : @strategy.CapturedEffectRunDAG,
) -> Result[
  FixedArray[NativeWholeModelProducer?],
  @local.ClientInstalledManagedRunIssue,
] {
  guard self.effect_capture is Some(original) &&
    physical_equal(original, captured) else {
    return Err(ForeignOriginal)
  }
  if self.model_producers is Some(producers) {
    return Ok(producers)
  }
  let graph = @strategy.captured_dag_graph(
    @strategy.captured_effect_run_dag(captured),
  )
  let units = @checked.unit_count(@strategy.graph_program(graph))
  guard @execution.preparation_array_representation(1L, units.to_int64(), false)
    .bind(@execution.preparation_representation_cost)
    .bind(bytes => @execution.execution_capacity(bytes, bytes))
    is Some(capacity) else {
    return Err(InsufficientCapacity)
  }
  @local.reserve_effect_unit_publication_capacity(
    run,
    self._retained_plan,
    self.first.request,
    capacity,
  ).map(_ => {
    let producers = FixedArray::make(units, None)
    self.model_producers = Some(producers)
    if self.result_inputs is Some(inputs) {
      inputs.model_producers = Some(producers)
    }
    producers
  })
}

///|
// Retain the checked producer before its first Effect or Result consumer.
fn NativeLocalFileEffectWork::retain_effect_unit_producer(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  captured : @strategy.CapturedEffectRunDAG,
  unit : Int32,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> NativeWholeModelProducer raise Error {
  let plan = self._retained_plan
  let request = self.first.request
  let dag = @strategy.captured_effect_run_dag(captured)
  let graph = @strategy.captured_dag_graph(dag)
  let producers = self
    .fund_effect_unit_producers(run, captured)
    .map_err(issue => NativeLocalEffectProposalIssue::Managed(issue))
    .require_native_local_effect_proposal(report)
  guard producers.get(unit) is Some(selected) &&
    @checked.unit_publication_count(@strategy.graph_program(graph), unit)
    is Some(count) else {
    refuse_model_effect_input("LocalOriginalEffectImportsUnavailable")
  }
  let producer = match
    retain_native_whole_model_producer(selected, dag, unit, count, 65536, capacity => {
      @local.reserve_effect_unit_publication_capacity(
        run, plan, request, capacity,
      )
      is Ok(_)
    }) {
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

///|
// Pin the actual completed Task before its next checked consumer starts.
// The existing Effect owner retains each export before any later callback.
fn NativeLocalFileEffectWork::retain_effect_unit_exports(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  captured : @strategy.CapturedEffectRunDAG,
  unit : Int32,
  report : (NativeLocalEffectProposalIssue) -> Unit,
  result_read~ : @local.LocalEffectResultRead? = None,
) -> NativeLocalEffectModelSourceUnit raise Error {
  if self.retained_model_source_unit(unit) is Some(original) {
    return original
  }
  let plan = self._retained_plan
  let request = self.first.request
  let producer = self.retain_effect_unit_producer(run, captured, unit, report)
  let inputs = @local.borrow_installed_effect_model_unit_results(
      run,
      plan,
      request,
      captured,
      unit,
      producer.pins,
      self.first.result_units,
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
    let exported = if result_read is Some(read) &&
      @strategy.captured_effect_local_unit_result_at(inputs, index)
      is Some(result) &&
      @strategy.captured_any_result_borrow_requires_managed_export(
        @strategy.captured_effect_local_result_borrow(result),
      ) {
      let managed = read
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
  run : @local.ClientInstalledManagedRun,
  plan : @local.ClientInstalledEffectManagedPlan,
  request : @host.ClientRequestIdentity,
  inputs : @strategy.CapturedEffectLocalUnitInputs,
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
  let (stream, receipt) = @local.finish_installed_effect_model_unit_result_export(
      run, plan, request, inputs, exported, 256, wire, work,
    )
    .map_err(issue => {
      match issue {
        @local.Export(@strategy.Export(error)) =>
          NativeLocalEffectProposalIssue::Completed(error)
        other => NativeLocalEffectProposalIssue::UnitPublication(other)
      }
    })
    .require_native_local_effect_proposal(report)
  self.stream = Some(stream)
  self.receipt = Some(receipt)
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
    run,
    self._retained_plan,
    self.first.request,
    selected.inputs,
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
  result_read~ : @local.LocalEffectResultRead? = None,
) -> NativeLocalEffectModelSourceUnit raise Error {
  let plan = self._retained_plan
  let request = self.first.request
  let admission = @host.client_effect_allowed_run_admission(self.first.allowed)
  let (wire, work) = match preparation {
    ComputedUnit(work, _, _) => {
      let limits = work._retained_limits
      (limits.identity.wire, limits.output_work)
    }
    CompletedUnit(_, _) => {
      let limits = self.first._retained_models[0]._retained_limits
      (limits.identity.wire, limits.output_work)
    }
    PublishedUnit(_, _, _) => {
      let limits = @local.installed_effect_unit_publication_limits(
        run, plan, request,
      ).require_original_effect_model_source_input()
      (limits.payload_wire, limits.max_result_order_work)
    }
  }
  let (bytes, nodes, depth) = (wire.max_bytes, wire.max_nodes, wire.max_depth)
  let selected = self.retain_effect_unit_exports(
    run,
    captured,
    unit,
    report,
    result_read~,
  )
  if preparation is (ComputedUnit(_, _, _) | PublishedUnit(_, _, _)) {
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
    let receipt = entry.finish_model_export(
      run, plan, request, inputs, wire, work, report,
    )
    let issued = match preparation {
      ComputedUnit(_, _, _) | PublishedUnit(_, _, _) => {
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
  let computed = match preparation {
    ComputedUnit(work, retention, imported) =>
      Some((work.compiled, @host.ModelInput(work.graph), retention, imported))
    PublishedUnit(compiled, retention, imported) =>
      Some(
        (
          compiled,
          @host.PublishedResult(self.first.result_units),
          retention,
          imported,
        ),
      )
    CompletedUnit(_, _) => None
  }
  let (invocation, original) = match computed {
    Some((compiled, audience, retention, imported)) => {
      let (invocation, issued, scope) = @local.prepare_installed_effect_computed_unit_artifacts(
          run,
          plan,
          request,
          compiled,
          self.first.definition,
          audience,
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
    None => {
      guard preparation is CompletedUnit(evidence, acquired) else {
        raise NativeLocalFileEffectModelIssue::PlanUnavailable
      }
      (
        @host.client_effect_model_acquired_invocation(acquired),
        CompletedModel(evidence, acquired),
      )
    }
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

///|
fn NativeLocalFileEffectWork::completed_effect_publication_unit(
  self : Self,
  captured : @strategy.CapturedEffectRunDAG,
  task : Int32,
) -> Int32? {
  let dag = @strategy.captured_effect_run_dag(captured)
  let graph = @strategy.captured_dag_graph(dag)
  let units = self.first.result_units
  guard units.matches_run_original(captured) &&
    @strategy.graph_task_unit_index(graph, task) is Some(unit) &&
    units.requires_public_result_evidence(unit) &&
    graph.stage_tasks_iter_at(unit) is Some(tasks) &&
    tasks.all(original => @strategy.captured_task_completed(dag, original)) else {
    return None
  }
  Some(unit)
}

///|
fn NativeLocalFileEffectWork::retain_completed_effect_publication_unit(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  captured : @strategy.CapturedEffectRunDAG,
  unit : Int32,
  read : @local.LocalEffectResultRead,
  retention : @publication.PublicationContract,
  completed : String,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> Unit raise Error {
  if self.retained_model_source_unit(unit)
    is Some({ original: Some(_), manifest: Some(_), .. }) {
    return
  }
  let compiled = match self.first.model_compiled {
    Some(original) => original
    None =>
      match @host.client_effect_allowed_serialization_run(self.first.allowed) {
        Ok(original) => original
        Err(_) => raise NativeLocalFileEffectModelIssue::PlanUnavailable
      }
  }
  let selected = self.retain_effect_unit_exports(
    run,
    captured,
    unit,
    report,
    result_read=Some(read),
  )
  let limits = @local.installed_effect_unit_publication_limits(
    run,
    self._retained_plan,
    self.first.request,
  ).require_original_effect_model_source_input()
  let imported = self.prepare_retained_effect_unit_inputs(
    run,
    captured,
    selected,
    PublishedUnitSources(completed),
    retention,
    limits.payload_wire,
    limits.max_result_order_work,
    report,
  )
  self.prepare_effect_model_unit_results(
    run,
    captured,
    unit,
    PublishedUnit(compiled, retention, imported),
    report,
    result_read=Some(read),
  )
  |> ignore
}
