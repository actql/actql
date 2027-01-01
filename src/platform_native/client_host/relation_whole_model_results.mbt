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
  works : ArrayView[NativeClientMockModelWork]
  scope : (Int32) -> @host.ClientModelReadScope?
  completed : (Int32) -> @infer.OutputUse?
  retention : @publication.PublicationContract
  requires_dependencies : (Int32) -> Bool
  retain : (
    Int32,
    NativeWholeModelResultInputs,
    @strategy.CapturedDAG,
    @strategy.CapturedManagedRelationRead?,
    @resources.PreparationDependencyFunding[@host.PreparedClientProgram],
  ) -> Bool
}

///|
pub type NativeWholeModelResultInputs = Array[@host.ClientWholeUnitResultInput]

///|
priv struct NativeModelPredecessorUnits {
  receivers : FixedArray[Int32?]
  count : Int64
}

///|
// Each original Model owns its own Task even if another Model shares its
// authored Unit.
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
  retain_native_model_predecessor_units(graph, receivers).map(count => {
    receivers,
    count,
  })
}

///|
// The checked edge array retains its original ordinals. Unsplit consumer
// edges can precede later-added edges for earlier split Tasks. Walk the
// existing producer index in reverse Task order, keeping the same downstream
// receiver priority as a reverse traversal of a consumer-ordered graph.
fn retain_native_model_predecessor_units(
  graph : @strategy.CheckedDAG,
  receivers : FixedArray[Int32?],
) -> Int64? {
  let tasks = receivers.length()
  for producer = tasks - 1; producer >= 0; producer = producer - 1 {
    if receivers[producer] is Some(_) {
      continue
    }
    guard @strategy.graph_task_output_ports(graph, producer) is Some(outputs) else {
      return None
    }
    let mut latest_consumer = producer
    for output in outputs {
      guard output is @strategy_view.TaskDataOutput(edge) else { continue }
      let consumer = @strategy.data_edge_consumer(edge)
      guard @strategy.data_edge_producer(edge) == producer &&
        consumer > producer &&
        consumer < tasks else {
        return None
      }
      if consumer > latest_consumer && receivers[consumer] is Some(receiver) {
        latest_consumer = consumer
        receivers[producer] = Some(receiver)
      }
    }
  }
  // Quote one import only for each original Result edge that reaches the
  // selected Model frontier. Resolve it by the original edge ordinal.
  let mut count = 0L
  for index in 0..<@strategy.graph_data_count(graph) {
    let edge = @strategy.graph_data_at(graph, index).unwrap()
    let task = @strategy.data_edge_consumer(edge)
    let producer = @strategy.data_edge_producer(edge)
    guard task < tasks && producer >= 0 && producer < task else { return None }
    guard receivers[task] is Some(_) else { continue }
    match @strategy_view.graph_result_input_port(graph, index) {
      Ok(Some(_)) => count += 1L
      Ok(None) => ()
      Err(_) => return None
    }
  }
  Some(count)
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
  work : NativeClientRelationFileWork
  backing : @resources.PreparationDependencyFunding[@host.PreparedClientProgram]
  failure : Ref[NativeClientSourceWorkIssue?]
}

///|
// Keep the producer's Source/Run fence around the existing physical resize.
fn NativeWholeModelProducerFunding::reserve(
  self : Self,
  retained : Int64,
  execution : Int64,
) -> Bool {
  if self.failure.val is Some(_) {
    return false
  }
  if self.work.require_current() is Err(issue) {
    self.failure.val = Some(issue)
    return false
  }
  if self.backing.reserve(retained, execution) is Err(issue) {
    self.failure.val = Some(
      match issue {
        InvalidExtent => Configuration
        Resource(resource) => InstalledRun(@local.Resource(Resource(resource)))
        _ => InstalledRun(@local.Resource(Unavailable))
      },
    )
    return false
  }
  match self.work.require_current() {
    Ok(_) => true
    Err(issue) => {
      self.failure.val = Some(issue)
      false
    }
  }
}

///|
fn NativeWholeModelProducerFunding::retain(
  self : Self,
  capacity : @execution.ExecutionCapacity,
) -> Bool {
  self.reserve(
    @execution.execution_capacity_retained_bytes(capacity),
    @execution.execution_capacity_execution_bytes(capacity),
  )
}

///|
fn NativeWholeModelProducerFunding::cover(
  self : Self,
  capacity : @execution.ExecutionCapacity,
) -> Bool {
  self.reserve(0L, @execution.execution_capacity_execution_bytes(capacity))
}

///|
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
  let backing = match
    @resources.prepared_run_native_dependency_funding(
      admission,
      self.prepared,
      ledger,
    ) {
    Ok(value) => value
    Err(issue) => {
      failure.val = Some(InstalledRun(@local.Resource(issue)))
      return None
    }
  }
  let funding = { work: self, backing, failure, }
  if funding.retain(initial) {
    Some(funding)
  } else {
    None
  }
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
    funding.cover(start) else {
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
      funding.cover(frame) else {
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
        funding.cover(finish) else {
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
        funding.retain(capacity) else {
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
      capacity => funding.retain(capacity),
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
  selected : @local.LocalTaskPreparation,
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
    funding.retain(controls) &&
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
    @local.prepare_local_unit_result_export(
      selected,
      managed,
      self.prepared,
      self.start.request(),
      unit,
      pins,
      index,
      quantum,
      max_rounds,
      capacity => funding.retain(capacity),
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
    .map(capacity => funding.retain(capacity))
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
        funding.retain(frame) else {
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
// Whole Model inputs and ordinary Local tasks select the exact same checked
// Result occurrence. A producer Task can own several distinct named views.
fn native_completed_unit_result_input_index(
  pins : @strategy.CapturedCompletedUnitResults,
  port : @results.ResultPort,
) -> Result[Int32, @strategy.RunIssue] {
  let mut matched = None
  for index in 0..<@strategy.captured_completed_unit_result_count(pins) {
    guard @strategy.captured_completed_unit_result_at(pins, index)
      is Some(borrow) else {
      return Err(MissingOutput)
    }
    if physical_equal(
        port,
        @execution.managed_result_occurrence_port(
          @strategy.captured_any_result_borrow_occurrence(borrow),
        ),
      ) {
      guard matched is None else { return Err(ForeignCandidate) }
      matched = Some(index)
    }
  }
  match matched {
    Some(index) => Ok(index)
    None => Err(MissingOutput)
  }
}

///|
fn NativeClientRelationFileWork::stage_model_result_dependencies(
  self : Self,
  managed : @local.ClientInstalledManagedRun,
  task : Int32,
  selected : @local.LocalTaskPreparation,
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
  guard @local.local_task_preparation_matches(selected, run, task) &&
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
    guard @strategy_view.graph_result_input_port(graph, edge) is Ok(Some(port)) &&
      native_completed_unit_result_input_index(producer.pins, port)
      is Ok(result_index) &&
      producer.results.get(result_index).bind(value => value.handoff())
      is Some(handoff) &&
      @strategy.captured_completed_unit_result_export_original(
        handoff,
        producer.pins,
        result_index,
      )
      is Some(_) &&
      @strategy.retain_captured_completed_unit_result_input(
        handoff, edge, max_entries, 65536,
      )
      is Ok((_, read)) else {
      return Err(native_whole_model_binding_issue(ReceiverReader))
    }
    let artifact = artifacts[result_index]
    guard @host.prepare_client_whole_unit_result_input(
        task, index, artifact, manifest, read,
      )
      is Some(input) else {
      return Err(native_whole_model_binding_issue(ReceiverReader))
    }
    if model_task {
      selected_results.push(input)
    } else {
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
  if model_task {
    for input in staged_imports[stage].unwrap_or([]) {
      if @host.client_infer_occurrence_uses_result_input(occurrence, input) &&
        !selected_results.any(selected => selected.index == input.index) {
        selected_results.push(input)
      }
    }
    @host.order_client_whole_unit_result_inputs(selected_results)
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
        funding.backing,
      ) {
      return Err(native_whole_model_binding_issue(ReceiverRetain))
    }
    self.require_current()
  })
}
