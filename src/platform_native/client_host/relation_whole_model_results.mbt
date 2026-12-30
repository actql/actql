///|
// The fixed Native acceptance recorder emits only the first binding refusal.
// The existing typed error, retained work and original cleanup still return.
priv enum NativeWholeModelBindingStage {
  ProducerOutput
  ProducerTerminal
  ProducerInvocation
  ProducerSelection
  ProducerCompletion
  SourceInvocation
  ProducerPublication
  ProducerArtifact
  ProducerManifest
  ReceiverSelection
  ReceiverReader
  ReceiverRetain
}

///|
fn native_whole_model_binding_issue(
  stage : NativeWholeModelBindingStage,
  reason~ : Int32 = 0,
) -> NativeClientSourceWorkIssue {
  let number = match stage {
    ProducerOutput => 1
    ProducerTerminal => 2
    ProducerInvocation => 3
    ProducerSelection => 4
    ProducerCompletion => 5
    SourceInvocation => 6
    ProducerPublication => 7
    ProducerArtifact => 8
    ProducerManifest => 9
    ReceiverSelection => 10
    ReceiverReader => 11
    ReceiverRetain => 12
  }
  native_model_dependency_failure(number, reason)
  FileWorkSourceBinding
}

///|
fn native_whole_model_invocation_reason(
  issue : @host.ClientEffectLocalInvocationIssue,
) -> Int32 {
  match issue {
    MissingUnit => 1
    NotSourceFree => 2
    ForeignCapturedInput => 3
    MissingCapturedInput => 4
    ForeignSourceObservation => 5
    IncompleteResultImports => 6
    ForeignResultImport => 7
    Encoding => 8
  }
}

///|
/// The selected Native Model consumer keeps the adopted retention and the
/// exact selected Model Reads and completed outputs. Each receiver accepts only its
/// own view of the already issued producer Result.
pub(all) struct NativeWholeModelResults {
  scope : (Int32) -> @host.ClientModelReadScope?
  completed : (Int32) -> @infer.OutputUse?
  retention : @publication.PublicationContract
  requires_dependencies : (Int32) -> Bool
  retain : (
    Int32,
    NativeWholeModelResultInputs,
    @strategy.CapturedDAG,
    @strategy.CapturedManagedRelationRead?,
    (@execution.ExecutionCapacity) -> Bool,
    (@execution.ExecutionCapacity) -> Bool,
  ) -> Bool
}

///|
pub type NativeWholeModelResultInputs = Array[
  (
    Int32,
    @host.ClientWholeLocalResultArtifact,
    @host.ClientWholeLocalResultManifest,
    Int32,
    @execution.ProducerRead,
  ),
]

///|
priv struct NativeModelPredecessorUnits {
  receivers : FixedArray[Int32?]
  count : Int64
}

///|
// Follow checked edges in reverse physical order. Each original Model owns
// its own Task even if another Model shares its authored Unit.
fn native_model_predecessor_units(
  graph : @strategy.CheckedDAG,
  plans : Array[@host.ClientInferPlanGraph],
) -> NativeModelPredecessorUnits? {
  let tasks = @strategy.graph_task_count(graph)
  let receivers = FixedArray::make(tasks, None)
  for index, plan in plans {
    let (task, stage, position) = @host.client_infer_occurrence_coordinates(
      plan.occurrence,
    )
    guard task >= 0 &&
      task < tasks &&
      receivers[task] is None &&
      @strategy.graph_stage_operation_task(graph, stage, position) == Some(task) else {
      return None
    }
    receivers[task] = Some(index)
  }
  let mut count = 0L
  let mut next_consumer = tasks
  for index = @strategy.graph_data_count(graph) - 1
      index >= 0
      index = index - 1 {
    let edge = @strategy.graph_data_at(graph, index).unwrap()
    let task = @strategy.data_edge_consumer(edge)
    let producer = @strategy.data_edge_producer(edge)
    guard task <= next_consumer &&
      task < tasks &&
      producer >= 0 &&
      producer < task else {
      return None
    }
    next_consumer = task
    guard receivers[task] is Some(receiver) else { continue }
    match @strategy_view.graph_result_input_port(graph, index) {
      Ok(Some(_)) => count += 1L
      Ok(None) => ()
      Err(_) => return None
    }
    if receivers[producer] is None {
      receivers[producer] = Some(receiver)
    }
  }
  Some({ receivers, count, })
}

///|
priv struct NativeWholeModelProducer {
  pins : @strategy.CapturedCompletedUnitResults
  results : Array[@local.LocalWholeUnitResultExport]
  mut outcome : @execution.CompletedRelationExportReceipt?
  mut issued : (
    Array[@host.ClientWholeLocalResultArtifact],
    @host.ClientWholeLocalResultManifest,
  )?
}

///|
// All Local consumers have returned before this closes the shared views.
// There is no new attempt, storage transaction or public Result here.
fn retire_native_whole_model_producers(
  values : FixedArray[NativeWholeModelProducer?],
) -> Bool {
  // Checked imports only point to earlier Units. Retire each borrower before
  // releasing the earlier producer whose Manifest it can still reference.
  for index = values.length() - 1; index >= 0; index = index - 1 {
    guard values[index] is Some(producer) else { continue }
    producer.issued = None
    if producer.outcome is Some(receipt) {
      @execution.cancel_completed_relation_export_receipt(receipt)
      producer.outcome = None
    }
    for result in producer.results {
      result.close()
    }
    producer.results.clear()
    producer.results.shrink_to_fit()
    if !@strategy.release_captured_completed_unit_results(producer.pins) {
      return false
    }
    values[index] = None
  }
  true
}

///|
priv struct NativeWholeModelProducerFunding {
  retain : (@execution.ExecutionCapacity) -> Bool
  cover : (@execution.ExecutionCapacity) -> Bool
}

///|
// Keep the first typed backing/currentness refusal for the outer File Work.
// Retained bodies accumulate; a finished synchronous constructor contributes
// only its retained extent to the next phase, in addition to the prior Work.
fn NativeClientRelationFileWork::whole_model_producer_funding(
  self : Self,
  managed : @local.ClientInstalledManagedRun,
  failure : Ref[NativeClientSourceWorkIssue?],
  initial : @execution.ExecutionCapacity,
) -> NativeWholeModelProducerFunding? {
  guard @local.installed_managed_preparation_admission_original(
      managed,
      self.prepared,
      self.start.request(),
    )
    is Some(admission) else {
    return None
  }
  let ledger = @strategy.captured_dag_ledger(self.run.unwrap())
  let (base_r, base_e) = match
    @resources.prepared_run_native_capacity(admission, self.prepared, ledger) {
    Ok(value) => value
    Err(issue) => {
      failure.val = Some(InstalledRun(@local.Resource(issue)))
      return None
    }
  }
  let controls = @execution.execution_capacity_retained_bytes(initial)
  guard @execution.checked_preparation_add_product(base_r, controls, 1L)
    is Some(initial_r) &&
    @execution.checked_preparation_add_product(
      base_e,
      @execution.execution_capacity_execution_bytes(initial),
      1L,
    )
    is Some(initial_e) else {
    return None
  }
  match
    @resources.grow_prepared_run_native_work_capacity(
      admission,
      self.prepared,
      ledger,
      initial_r,
      initial_e,
    ) {
    Err(issue) => {
      failure.val = Some(InstalledRun(@local.Resource(issue)))
      return None
    }
    Ok(_) => ()
  }
  let held = Ref(controls)
  let retained_peak = Ref(initial_r)
  let execution_peak = Ref(initial_e)
  let reserve = (capacity, keep) => {
    if failure.val is Some(_) {
      return false
    }
    match self.require_current() {
      Err(issue) => {
        failure.val = Some(issue)
        return false
      }
      Ok(_) => ()
    }
    guard @execution.checked_preparation_add_product(
        held.val,
        @execution.execution_capacity_retained_bytes(capacity),
        1L,
      )
      is Some(next) &&
      @execution.checked_preparation_add_product(base_r, next, 1L)
      is Some(retained) &&
      @execution.checked_preparation_add_product(base_e, held.val, 1L)
      is Some(previous) &&
      @execution.checked_preparation_add_product(
        previous,
        @execution.execution_capacity_execution_bytes(capacity),
        1L,
      )
      is Some(executing) else {
      failure.val = Some(Configuration)
      return false
    }
    let retained = Int64::max(retained_peak.val, retained)
    let executing = Int64::max(execution_peak.val, executing)
    // The quote includes every live producer loan. Source snapshot scratch
    // can have already secured this extent on the same prepared Work.
    let (current_retained, current_execution) = match
      @resources.prepared_run_native_capacity(admission, self.prepared, ledger) {
      Ok(value) => value
      Err(issue) => {
        failure.val = Some(InstalledRun(@local.Resource(issue)))
        return false
      }
    }
    if retained > current_retained || executing > current_execution {
      match
        @resources.grow_prepared_run_native_work_capacity(
          admission,
          self.prepared,
          ledger,
          Int64::max(retained, current_retained),
          Int64::max(executing, current_execution),
        ) {
        Err(issue) => {
          failure.val = Some(InstalledRun(@local.Resource(issue)))
          return false
        }
        Ok(_) => ()
      }
    }
    if keep {
      held.val = next
    }
    retained_peak.val = retained
    execution_peak.val = executing
    match self.require_current() {
      Err(issue) => {
        failure.val = Some(issue)
        false
      }
      Ok(_) => true
    }
  }
  Some({
    retain: value => reserve(value, true),
    cover: value => reserve(value, false),
  })
}

///|
fn native_whole_result_controls(
  tasks : Int32,
  sources : Int32,
  units : Int32,
  imports : Int64,
) -> @execution.ExecutionCapacity? {
  let tasks = tasks.to_int64()
  let sources = sources.to_int64()
  let units = units.to_int64()
  // The Local next-task observation, exact pin and export wrappers,
  // retained vectors and Scope inputs coexist with the Source and Manifest.
  // Each import also carries the task input position and the exact staged
  // Read. The retained and completed Scope variants each reserve a Reader
  // reference for dependent Model inputs. The DAG books only the immutable
  // binding and port. At most one growing vector and Some per import.
  guard @execution.preparation_array_representation(imports, imports, true)
    is Some(bindings) &&
    @execution.checked_preparation_add_product(sources, imports, 1L)
    is Some(items) &&
    @execution.checked_preparation_add_product(
      32L + tasks + imports,
      items,
      16L,
    )
    is Some(headers) &&
    @execution.checked_preparation_add_product(
      56L + 3L * tasks + 4L * imports,
      items,
      36L,
    )
    is Some(references) &&
    @execution.checked_preparation_add_product(
      36L + tasks + 2L * imports,
      items,
      24L,
    )
    is Some(words) &&
    @execution.compose_preparation_representation([
      bindings,
      {
        record_headers: headers + 2L * imports,
        reference_slots: references + units + 2L * imports,
        scalar_words: words + 2L * imports,
        owned_utf16_units: 71L * (2L + sources),
        owned_wire_bytes: 0L,
      },
    ]).bind(@execution.preparation_representation_cost)
    is Some(bytes) else {
    return None
  }
  @execution.execution_capacity(bytes, bytes)
}

///|
fn native_whole_producer_controls(
  count : Int32,
) -> @execution.ExecutionCapacity? {
  let count = count.to_int64()
  @execution.preparation_representation_cost({
    record_headers: 2L + 16L * count,
    reference_slots: 9L + 36L * count,
    scalar_words: 4L + 24L * count,
    owned_utf16_units: 142L * count,
    owned_wire_bytes: 0L,
  }).bind(bytes => @execution.execution_capacity(bytes, bytes))
}

///|
fn NativeClientRelationFileWork::whole_model_outcome(
  self : Self,
  producer : NativeWholeModelProducer,
  held : @infer.OutputUse,
  plan : @host.ClientInferPlanGraph,
  quantum : Int32,
  max_rounds : Int32,
  funding : NativeWholeModelProducerFunding,
) -> Result[
  @execution.CompletedRelationExportReceipt,
  NativeClientSourceWorkIssue,
] {
  guard @infer.preconsumer_model_unit_identity_start_capacity(
      held,
      self.compiled,
      self.definition,
      plan,
      retain_body=false,
    )
    is Some(start) &&
    (funding.cover)(start) else {
    return Err(FileWorkControlQuote)
  }
  let scan = match
    @infer.start_preconsumer_model_unit_identity(
      held,
      self.compiled,
      self.definition,
      plan,
      retain_body=false,
    ) {
    Ok(value) => value
    Err(issue) => return Err(WholeModelOutcomeExport(issue))
  }
  defer @execution.cancel_completed_relation_identity_scan(scan) |> ignore
  for _ in 0..<max_rounds {
    guard @execution.completed_relation_identity_scan_next_construction_capacity(
        scan,
      )
      is Some(frame) &&
      (funding.cover)(frame) else {
      return Err(FileWorkControlQuote)
    }
    let finished = match
      @execution.advance_completed_relation_identity_scan(
        scan,
        quantum,
        construction_capacity=Some(frame),
      ) {
      Ok((value, _)) => value
      Err(issue) => return Err(WholeModelOutcomeExport(issue))
    }
    if finished {
      guard @execution.completed_relation_identity_scan_next_construction_capacity(
          scan,
        )
        is Some(finish) &&
        (funding.cover)(finish) else {
        return Err(FileWorkControlQuote)
      }
      let receipt = match
        @execution.finish_completed_relation_identity_scan(scan) {
        Ok(value) => value
        Err(issue) => return Err(WholeModelOutcomeExport(issue))
      }
      producer.outcome = Some(receipt)
      guard @execution.completed_relation_export_retained_capacity(receipt)
        is Some(capacity) &&
        (funding.retain)(capacity) else {
        return Err(FileWorkControlQuote)
      }
      return Ok(receipt)
    }
  }
  Err(WholeModelOutcomeExport(NotFinished))
}

///|
fn NativeClientRelationFileWork::materialize_whole_model_invocation(
  self : Self,
  producer : NativeWholeModelProducer,
  held : @infer.OutputUse,
  plan : @host.ClientInferPlanGraph,
  scope : @host.ClientModelReadScope,
  quantum : Int32,
  max_rounds : Int32,
  funding : NativeWholeModelProducerFunding,
  fund_original : (Int32) -> Bool,
  fund_body : (String, @encode.EncodingConstructionGeometry) -> Bool,
) -> Result[@host.ClientWholeLocalUnitInvocation, NativeClientSourceWorkIssue] {
  guard @infer.borrow_original_completed_host_output(
      held,
      self.compiled,
      self.definition,
      plan,
    )
    is Some((output, _)) else {
    return Err(native_whole_model_binding_issue(ProducerOutput))
  }
  let (task, unit, _) = @host.client_infer_occurrence_coordinates(
    plan.occurrence,
  )
  let mut selected = None
  for index, result in producer.results {
    guard result.handoff() is Some(handoff) else {
      return Err(native_whole_model_binding_issue(ProducerTerminal))
    }
    if @strategy.captured_completed_unit_result_export_matches_output(
        handoff,
        self.run.unwrap(),
        unit,
        task,
        output,
      ) {
      selected = Some((index, handoff))
      break
    }
  }
  guard selected is Some((index, handoff)) else {
    return Err(native_whole_model_binding_issue(ProducerTerminal))
  }
  self
  .whole_model_outcome(producer, held, plan, quantum, max_rounds, funding)
  .bind(receipt => {
    @infer.issue_original_whole_model_unit_invocation(
      held,
      self.compiled,
      self.definition,
      plan,
      scope,
      self.start.request(),
      self.run.unwrap(),
      producer.pins,
      index,
      handoff,
      receipt,
      65536,
      8192,
      64,
      funding.retain,
      fund_original,
      fund_body,
    ).map_err(issue => {
      native_whole_model_binding_issue(
        ProducerInvocation,
        reason=native_whole_model_invocation_reason(issue),
      )
    })
  })
}

///|
fn NativeClientRelationFileWork::issue_whole_model_producer(
  self : Self,
  managed : @local.ClientInstalledManagedRun,
  selected : @local.LocalWholeTaskPreparation,
  configuration : NativeWholeModelResults,
  plans : Array[@host.ClientInferPlanGraph],
  sources : @host.ClientInferComposedSources,
  receiver : Int32,
  producer_task : Int32,
  unit : Int32,
  count : Int32,
  cached : FixedArray[NativeWholeModelProducer?],
  inputs : Array[@host.ClientWholeUnitResultInput],
  quantum : Int32,
  max_rounds : Int32,
  funding : NativeWholeModelProducerFunding,
) -> Result[NativeWholeModelProducer, NativeClientSourceWorkIssue] {
  let mut modeled = None
  for index, plan in plans {
    let (task, stage, step) = @host.client_infer_occurrence_coordinates(
      plan.occurrence,
    )
    if task == producer_task {
      guard stage == unit &&
        @strategy.graph_stage_operation_task(
          @strategy.captured_dag_graph(self.run.unwrap()),
          stage,
          step,
        ) ==
        Some(task) else {
        return Err(native_whole_model_binding_issue(ProducerSelection))
      }
      guard modeled is None else {
        return Err(native_whole_model_binding_issue(ProducerSelection))
      }
      modeled = Some(index)
    }
  }
  guard cached[unit] is None &&
    (configuration.scope)(modeled.unwrap_or(receiver)) is Some(scope) &&
    native_whole_producer_controls(count) is Some(controls) &&
    (funding.retain)(controls) &&
    @strategy.pin_captured_completed_unit_results(
      self.run.unwrap(),
      unit,
      count,
      100000,
    )
    is Ok(pins) else {
    return Err(native_whole_model_binding_issue(ProducerSelection))
  }
  let producer : NativeWholeModelProducer = {
    pins,
    results: Array(capacity=count),
    outcome: None,
    issued: None,
  }
  // Record the root before any publication or conversion callback can fail.
  cached[unit] = Some(producer)
  let prepare_export = index => {
    @local.prepare_local_whole_unit_result_export(
      selected,
      managed,
      self.prepared,
      self.start.request(),
      unit,
      pins,
      index,
      quantum,
      max_rounds,
      funding.retain,
    )
    .map(value => {
      producer.results.push(value)
      value
    })
    .map_err(issue => WholeModelProducerExport(issue))
  }
  let original_cid = @publication.publication_contract_identity(self.definition)
  let workspace : Ref[Int64?] = Ref(None)
  let fund_body = (name, geometry) => {
    @local.installed_effect_imported_model_evidence_body_capacity(
      name,
      geometry,
      original_cid,
      workspace.val.unwrap_or(0L),
    )
    .map(funding.retain)
    .unwrap_or(false)
  }
  let fund_sources = (length : Int32) => {
    if length <= 0 || self.require_current() is Err(_) {
      return false
    }
    if (modeled is Some(_) || !inputs.is_empty()) && workspace.val is None {
      // Each original scope is drawn from this same bounded Source inventory.
      // Price duplicate scope entries as well as the canonical output keys.
      let entries = Int64::min(8192L, length.to_int64() * length.to_int64()).to_int()
      guard @local.installed_effect_imported_model_evidence_frame_capacity(
          length.to_int64(),
          entries,
          64,
        )
        is Some(frame) &&
        (funding.retain)(frame) else {
        return false
      }
      workspace.val = Some(
        @execution.execution_capacity_execution_bytes(frame) -
        @execution.execution_capacity_retained_bytes(frame),
      )
    }
    true
  }
  let invocation = match modeled {
    None =>
      @host.prepare_client_whole_local_unit_invocation(
        scope,
        self.definition,
        self.start.request(),
        self.run.unwrap(),
        pins,
        sources,
        unit,
        65536,
        8192,
        64,
        fund_sources,
        fund_body,
        imports=inputs,
      ).map_err(issue => {
        native_whole_model_binding_issue(
          SourceInvocation,
          reason=native_whole_model_invocation_reason(issue),
        )
        |> ignore
        match self.require_current() {
          Ok(_) => SiteReadFailure(ModelUnitInvocation(issue))
          Err(failure) => failure
        }
      })
    Some(model) => {
      guard (configuration.completed)(model) is Some(held) else {
        return Err(native_whole_model_binding_issue(ProducerCompletion))
      }
      // The actual terminal export supplies the one checked Model occurrence
      // required by the shared issuer. Each declared view is constructed once.
      for index in 0..<count {
        match prepare_export(index) {
          Ok(_) => ()
          Err(issue) => return Err(issue)
        }
      }
      self.materialize_whole_model_invocation(
        producer,
        held,
        plans[model],
        scope,
        quantum,
        max_rounds,
        funding,
        fund_sources,
        fund_body,
      )
    }
  }
  let invocation = match invocation {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let publication = match
    @host.prepare_client_whole_local_unit_publication(
      invocation,
      configuration.retention,
      65536,
      8192,
      64,
      fund_sources,
      fund_body,
    ) {
    Ok(value) => value
    Err(_) => return Err(native_whole_model_binding_issue(ProducerPublication))
  }
  workspace.val = None
  let artifacts = Array(capacity=count)
  for index in 0..<count {
    let result = match producer.results.get(index) {
      Some(value) => value
      None =>
        match prepare_export(index) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
    }
    guard result.handoff() is Some(handoff) else {
      return Err(native_whole_model_binding_issue(ProducerArtifact))
    }
    match
      @host.issue_client_whole_local_result_artifact(
        publication,
        index,
        handoff,
        100000,
        65536,
        8192,
        64,
        () => self.require_current() is Ok(_),
        fund_body,
      ) {
      Ok(value) => artifacts.push(value)
      Err(_) => return Err(native_whole_model_binding_issue(ProducerArtifact))
    }
  }
  let manifest = match
    @host.issue_client_whole_local_result_manifest(
      publication,
      artifacts,
      65536,
      8192,
      64,
      length => length == count && self.require_current() is Ok(_),
      shape => fund_body("local_manifest", shape),
    ) {
    Ok(value) => value
    Err(_) => return Err(native_whole_model_binding_issue(ProducerManifest))
  }
  producer.issued = Some((artifacts, manifest))
  Ok(producer)
}

///|
fn NativeClientRelationFileWork::stage_whole_model_results(
  self : Self,
  managed : @local.ClientInstalledManagedRun,
  task : Int32,
  selected : @local.LocalWholeTaskPreparation,
  plans : Array[@host.ClientInferPlanGraph],
  sources : Array[@host.ClientInferComposedSources],
  configuration : NativeWholeModelResults,
  cached : FixedArray[NativeWholeModelProducer?],
  dependencies : NativeModelPredecessorUnits,
  staged_imports : FixedArray[Array[@host.ClientWholeUnitResultInput]?],
  quantum : Int32,
  max_rounds : Int32,
  max_entries : Int32,
  funding : NativeWholeModelProducerFunding,
) -> Result[Unit, NativeClientSourceWorkIssue] {
  let run = self.run.unwrap()
  guard @local.local_whole_task_preparation_matches(selected, run, task) &&
    self.require_current() is Ok(_) else {
    return Err(OriginalRunNotCurrent)
  }
  let graph = @strategy.captured_dag_graph(run)
  guard @strategy.graph_task_unit_index(graph, task) is Some(stage) &&
    dependencies.receivers.get(task) is Some(Some(receiver)) else {
    return Ok(())
  }
  let occurrence = plans[receiver].occurrence
  let model_task = @host.client_infer_occurrence_coordinates(occurrence).0 ==
    task
  let program = @strategy.graph_program(graph)
  let count = @checked.unit_result_import_count(program, stage).unwrap_or(0)
  let selected_results : NativeWholeModelResultInputs = Array(capacity=count)
  for index in 0..<count {
    guard @host.client_whole_unit_result_import_edge(run, task, index)
      is Some(edge) else {
      continue
    }
    guard @strategy.graph_data_at(graph, edge) is Some(data) &&
      @strategy.graph_task_unit_index(graph, @strategy.data_edge_producer(data))
      is Some(unit) &&
      unit < stage else {
      return Err(native_whole_model_binding_issue(ReceiverSelection))
    }
    let producer = match cached[unit] {
      Some(value) => value
      None => {
        guard @checked.unit_publication_count(program, unit)
          is Some(result_count) &&
          result_count > 0 &&
          result_count <= max_entries else {
          return Err(native_whole_model_binding_issue(ReceiverSelection))
        }
        let inputs = staged_imports[unit].unwrap_or([])
        @host.order_client_whole_unit_result_inputs(inputs)
        match
          self.issue_whole_model_producer(
            managed,
            selected,
            configuration,
            plans,
            sources[receiver],
            receiver,
            @strategy.data_edge_producer(data),
            unit,
            result_count,
            cached,
            inputs,
            quantum,
            max_rounds,
            funding,
          ) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
      }
    }
    guard producer.issued is Some((artifacts, manifest)) else {
      return Err(native_whole_model_binding_issue(ReceiverReader))
    }
    let mut matched = None
    for result_index, original in producer.results {
      guard original.handoff() is Some(handoff) &&
        @strategy.captured_completed_unit_result_export_original(
          handoff,
          producer.pins,
          result_index,
        )
        is Some((port, _)) else {
        return Err(native_whole_model_binding_issue(ReceiverReader))
      }
      guard @strategy_view.graph_result_input_port(graph, edge)
        is Ok(Some(actual)) else {
        return Err(native_whole_model_binding_issue(ReceiverReader))
      }
      if physical_equal(actual, port) {
        guard matched is None else {
          return Err(native_whole_model_binding_issue(ReceiverReader))
        }
        matched = Some((result_index, handoff))
      }
    }
    guard matched is Some((result_index, handoff)) &&
      @strategy.retain_captured_completed_unit_result_input(
        handoff, edge, max_entries, 65536,
      )
      is Ok((position, read)) else {
      return Err(native_whole_model_binding_issue(ReceiverReader))
    }
    let artifact = artifacts[result_index]
    if model_task {
      selected_results.push((index, artifact, manifest, position, read))
    } else {
      guard @host.prepare_client_whole_unit_result_input(
          task, index, artifact, manifest, read,
        )
        is Some(input) else {
        return Err(native_whole_model_binding_issue(ReceiverReader))
      }
      let inputs = match staged_imports[stage] {
        Some(values) => values
        None => {
          let values = Array(capacity=count)
          staged_imports[stage] = Some(values)
          values
        }
      }
      inputs.push(input)
    }
  }
  self
  .require_current()
  .bind(_ => {
    if model_task &&
      (
        !selected_results.is_empty() ||
        (configuration.requires_dependencies)(receiver)
      ) &&
      !(configuration.retain)(
        task,
        selected_results,
        run,
        selected.borrow_predecessors(run, task),
        funding.retain,
        funding.cover,
      ) {
      return Err(native_whole_model_binding_issue(ReceiverRetain))
    }
    self.require_current()
  })
}
