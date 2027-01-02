///|
/// The already admitted Model scopes and their original read and output
/// loans. Both entry points keep this owner until Work and settlement retire.
pub struct NativeLocalModelReadOwnership {
  compiled : @host.ClientCompiledRun
  definition : @publication.PublicationContract
  graphs : Array[@host.ClientInferPlanGraph]
  scopes : Array[@host.ClientModelReadScope]
  reads : Array[@host.ClientModelReadPreparation?]
  priv mut whole_inputs : NativeLocalWholeModelInputs?
  priv mut whole_results : (
    @strategy.CapturedDAG,
    Int32,
    NativeWholeModelResultInputs,
  )?
  priv mut terminal_content : NativeLocalScheduledContent?
  mut returned : Bool
}

///|
priv struct NativeLocalWholeModelInputs {
  sources : Array[NativeFileModelSourceBinding]
  file_work : NativeClientRelationFileWork
}

///|
priv enum NativeFileModelSourceBinding {
  AwaitingFileModelSources
  PreparedFileModelSources(@host.ClientInferComposedSources?)
}

///|
pub fn native_local_model_read_ownership(
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  graphs : Array[@host.ClientInferPlanGraph],
  scopes : Array[@host.ClientModelReadScope],
) -> NativeLocalModelReadOwnership {
  {
    compiled,
    definition,
    graphs,
    scopes,
    reads: Array::make(scopes.length(), None),
    whole_inputs: None,
    whole_results: None,
    terminal_content: None,
    returned: false,
  }
}

///|
pub fn NativeLocalModelReadOwnership::graphs(
  self : Self,
) -> Array[@host.ClientInferPlanGraph] {
  self.graphs
}

///|
pub fn NativeLocalModelReadOwnership::compiled(
  self : Self,
) -> @host.ClientCompiledRun {
  self.compiled
}

///|
pub fn NativeLocalModelReadOwnership::definition(
  self : Self,
) -> @publication.PublicationContract {
  self.definition
}

///|
pub fn NativeLocalModelReadOwnership::scope(
  self : Self,
  index : Int32,
) -> @host.ClientModelReadScope? {
  self.scopes.get(index)
}

///|
// Keep the original File Work from admission through the last Model Read.
fn NativeLocalModelReadOwnership::bind_file_work(
  self : Self,
  file_work : NativeClientRelationFileWork,
) -> Bool {
  guard self.whole_inputs is None &&
    physical_equal(self.compiled, file_work.compiled) &&
    physical_equal(self.definition, file_work.definition) else {
    return false
  }
  self.whole_inputs = Some({
    sources: Array::make(self.graphs.length(), AwaitingFileModelSources),
    file_work,
  })
  true
}

///|
fn NativeLocalModelReadOwnership::retain_file_model_sources(
  self : Self,
  index : Int32,
  sources : @host.ClientInferComposedSources?,
) -> Bool {
  guard self.whole_inputs is Some(original) &&
    original.sources.get(index) is Some(AwaitingFileModelSources) &&
    self.graphs.get(index) is Some(graph) &&
    sources.map_or(true, source => {
      @host.client_infer_composed_sources_matches(source, graph.occurrence)
    }) else {
    return false
  }
  original.sources[index] = PreparedFileModelSources(sources)
  true
}

///|
pub fn NativeLocalModelReadOwnership::file_work(
  self : Self,
) -> NativeClientRelationFileWork? {
  self.whole_inputs.map(input => input.file_work)
}

///|
fn NativeLocalModelReadOwnership::file_children_closed(self : Self) -> Bool? {
  self.file_work().map(file => file.physical_children_closed)
}

///|
pub fn NativeLocalModelReadOwnership::retire_whole_sources(self : Self) -> Unit {
  self.whole_inputs = None
  self.whole_results = None
}

///|
/// Retain the checked producer Reads only after their own preparation finishes.
fn NativeLocalModelReadOwnership::retain_whole_result_inputs(
  self : Self,
  run : @strategy.CapturedDAG,
  task : Int32,
  results : NativeWholeModelResultInputs,
  prepare : () -> Bool,
) -> Bool {
  guard !self.returned &&
    self.whole_results is None &&
    @strategy.next_captured_task(run) == Some(task) else {
    return false
  }
  if !prepare() ||
    self.returned ||
    @strategy.next_captured_task(run) != Some(task) ||
    self.whole_results is Some(_) {
    return false
  }
  self.whole_results = Some((run, task, results))
  true
}

///|
fn NativeLocalModelReadOwnership::open(
  self : Self,
  index : Int32,
  work : NativeClientMockModelWork,
  task_sequence : @execution.GeneratedSequence,
  prefix : @execution.GeneratedSequence,
  suffix : @execution.GeneratedSequence?,
  inputs : Array[@compute_local.ManagedProviderInput],
  works~ : Array[NativeClientMockModelWork]? = None,
) -> Result[@infer.Execution, NativeClientMockModelIssue] {
  guard self.scopes.get(index) is Some(scope) && self.reads[index] is None else {
    return Err(ForeignOriginal)
  }
  let sources = match self.whole_inputs {
    None => None
    Some(values) =>
      match values.sources.get(index) {
        Some(PreparedFileModelSources(sources)) => sources
        _ => return Err(ForeignOriginal)
      }
  }
  let graph = self.graphs[index]
  let (task, _, _) = @host.client_infer_occurrence_coordinates(graph.occurrence)
  let count = @host.client_infer_occurrence_result_import_count(
    graph.occurrence,
  )
  let bindings = if count > 0 || self.whole_results is Some(_) {
    guard self.whole_results is Some((dag, selected, bindings)) &&
      selected == task else {
      return Err(ForeignOriginal)
    }
    match
      work.check_model_output_dependency_ports(works.unwrap_or([]), bindings) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    // Local supplies its task inputs in the same order checked at staging.
    // Refuse a different Read before opening the Model child, even when it
    // was made from the same Result. The completed prefix will still prove
    // which original input it actually consumed before issuing CallScope.
    let mut direct = 0
    for binding in bindings {
      guard @host.client_infer_occurrence_uses_result_input(
        graph.occurrence,
        binding,
      ) else {
        return Err(ForeignOriginal)
      }
      if binding.task == task {
        let position = @strategy.graph_data_at(
          @strategy.captured_dag_graph(dag),
          binding.edge,
        ).map(@strategy.data_edge_input)
        guard position is Some(position) &&
          inputs.get(position) is Some(@compute_local.RelationInput(actual)) &&
          physical_equal(actual, binding.read) &&
          @execution.producer_read_available(actual) else {
          return Err(ForeignOriginal)
        }
        direct += 1
      }
    }
    if direct != count || !self.whole_result_inputs_current(dag, task, bindings) {
      return Err(ForeignOriginal)
    }
    Some((dag, bindings))
  } else {
    None
  }
  guard @execution.borrow_generated_component_workspace(task_sequence, prefix)
    is Some(prefix) else {
    return Err(ForeignOriginal)
  }
  let suffix = match suffix {
    Some(original) => {
      guard @execution.borrow_generated_component_workspace(
          task_sequence, original,
        )
        is Some(selected) else {
        return Err(ForeignOriginal)
      }
      Some(selected)
    }
    None => None
  }
  match work.check_original_model_task_ports(inputs) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  work
  .open_with_original_model_scope(
    scope,
    prefix,
    suffix,
    inputs,
    read => self.reads[index] = Some(read),
    sources~,
  )
  .bind(active => {
    if bindings is Some((dag, bindings)) {
      for binding in bindings {
        let reader = match work.model_output_dependency_reader(binding.index) {
          Some(reader) => Some(reader)
          None =>
            @host.retain_client_infer_whole_result_reader(
              graph.occurrence,
              binding,
            )
        }
        guard reader is Some(reader) else { return Err(ForeignOriginal) }
        match
          @infer.bind_whole_result_artifact_input(
            active,
            binding.index,
            binding.artifact,
            binding.manifest,
            reader,
          ) {
          Err(issue) => return Err(Model(issue))
          Ok(_) => ()
        }
      }
      if !self.whole_result_inputs_current(dag, task, bindings) {
        return Err(ForeignOriginal)
      }
      self.whole_results = None
    }
    Ok(active)
  })
}

///|
fn NativeLocalModelReadOwnership::whole_result_inputs_current(
  self : Self,
  original : @strategy.CapturedDAG,
  task : Int32,
  bindings : NativeWholeModelResultInputs,
) -> Bool {
  !self.returned &&
  self.whole_results is Some((run, selected, retained)) &&
  physical_equal(run, original) &&
  selected == task &&
  physical_equal(retained, bindings)
}

///|
pub enum NativeModelInputRefusal {
  NoModelInputRefusal
  RecordedModelInputRefusal(NativeClientSavedRunState)
  DeferredModelInputRefusal
}

///|
/// The original Values start already owns this refusal. Obtain the same
/// Model and Compute cleanup acknowledgements before recording a stopped Run.
pub async fn NativeLocalModelReadOwnership::retain_values_input_refusal(
  self : Self,
  operation : NativeLocalStoreOperation,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  failure : NativeClientValuesWorkFailure,
  works : Array[NativeClientMockModelWork],
  observed_at : () -> String,
  retain_stage : (NativeLocalValuesPublicationStage) -> Unit,
) -> Result[NativeModelInputRefusal, NativeLocalStoreOperationIssue] noraise {
  let (_, overrun) = unsettled_model_owner(works, work => {
    original_overrun_failure(failure.issue, work.closed_http_failure())
  })
  if overrun is Some(work) &&
    work.capture.read_operation_issue is None &&
    physical_equal(work.capture, operation.receiver.capture) &&
    work.matches_model_publisher(publisher) &&
    work.settlement is Some(saved) &&
    saved.store is Some(store) &&
    physical_equal(store, publisher.store) &&
    saved.overrun_terminal is Some((submitted, state)) &&
    submitted == reference.wire &&
    ReturnedUnpublished(state).returned_unpublished() is Some(original) {
    return Ok(RecordedModelInputRefusal(original))
  }
  let retain_capacity = Some(retain_stage)
  if failure.issue is Execution(Fenced) &&
    failure.model_start is Some(start) &&
    operation.defer_model_raw_capacity_refusal(
      publisher,
      reference,
      self.compiled,
      start,
      works,
      observed_at,
      retain_capacity~,
    ) {
    return Ok(DeferredModelInputRefusal)
  }
  let refused = if failure.issue is Execution(Fenced) {
    selected_model_settlement_refusal(works, operation, publisher)
  } else {
    None
  }
  let start = match (failure.model_start, failure.failed_start) {
    (Some(start), _) => start
    (None, Some(start)) if refused is None => start
    _ => return Ok(NoModelInputRefusal)
  }
  if refused is None {
    // The scheduler observes the original HTTP terminal before returning
    // the Values failure. Let that Model owner finish with its live proof.
    // Unsent dispatch refusals still use the returned-work writer below.
    if works.any(work => {
        work.matches_model_publisher(publisher) &&
        work.terminal_evidence()
        is Some(SettledFailure(_) | UnknownResponse | AwaitingStop)
      }) {
      return Ok(NoModelInputRefusal)
    }
    // A suspension, stale fence, or unacknowledged Journal operation is
    // not a terminal failure. A scheduled Content refusal additionally
    // needs the original unpublished holding returned before saving.
    let terminal = match failure.issue {
      Execution(_) if failure.failed_start is Some(_) =>
        confirmed_values_work_diagnostic(failure.issue)
      Export(_) => original_values_terminal_failure(failure.issue)
      Start(ModelContent(_) as issue) => {
        guard self.terminal_content is Some(content) &&
          original_publication_capacity_failure(SourceWork(issue))
          is Some(reason) &&
          return_unpublished_model_content(
            operation,
            content.custody,
            retain_stage,
          ) else {
          return Ok(NoModelInputRefusal)
        }
        content.custody = None
        reason
      }
      _ => return Ok(NoModelInputRefusal)
    }
    if operation.receiver.capture.defer_returned_model_result_failure(
        operation,
        start,
        publisher,
        reference,
        self.compiled,
        works,
        terminal,
        retain_capacity,
        returned_source_credentials=[],
      ) {
      return Ok(DeferredModelInputRefusal)
    }
    return Ok(NoModelInputRefusal)
  }
  async fn stop() -> Bool noraise {
    for work in works {
      if !work.retire_cooperative_model_http() {
        return false
      }
    }
    close_original_model_works(works) is Ok(true) && failure.close()
  }
  let stopped = stop()
  if !stopped && refused is Some(original) {
    if operation.defer_model_settlement_refusal(
        publisher,
        reference,
        self.compiled,
        start,
        original,
        observed_at,
        retain_capacity~,
      ) {
      return Ok(DeferredModelInputRefusal)
    }
    return Ok(NoModelInputRefusal)
  }
  guard refused is Some(original) else { return Ok(NoModelInputRefusal) }
  operation.observe_original_model_status(
    capture => {
      capture
      .retain_original_work_failure_in_original_read(
        start,
        publisher,
        reference,
        @host.client_compiled_run_result_names(self.compiled),
        observed_at(),
        outcome=if stopped {
          ConfirmedWorkFailure
        } else {
          ExternalOutcomeUnconfirmed
        },
        model_settlement_refusal=Some(original),
        values_failure=original.values_failure(),
        returned_models=None,
        returned_source_credentials=[],
      )
      .bind(require_retained_work_failure)
      .map(state => RecordedModelInputRefusal(state))
      .map_err(issue => StoreOperationCapture(issue))
    },
    issue => issue,
  )
}

///|
pub fn NativeLocalModelReadOwnership::close(
  self : Self,
) -> Result[Bool, @host.ClientModelReadPreparationIssue] {
  if self.returned {
    return Ok(true)
  }
  @host.finish_client_model_work_reads(
    self.compiled,
    self.definition,
    self.graphs,
    self.scopes,
    self.reads,
    true,
  ).map(returned => {
    self.returned = returned
    if returned {
      self.whole_results = None
    }
    returned
  })
}

///|
fn NativeLocalModelReadOwnership::model_index_for_task(
  self : Self,
  task : Int32,
) -> Result[Int32?, @local.LocalValuesExecutionIssue] {
  let mut selected = None
  for index, graph in self.graphs {
    if @host.client_infer_occurrence_coordinates(graph.occurrence).0 == task {
      if selected is Some(_) {
        return Err(UnsupportedGraph)
      }
      selected = Some(index)
    }
  }
  Ok(selected)
}

///|
fn NativeLocalModelReadOwnership::model_work_for_task(
  self : Self,
  works : Array[NativeClientMockModelWork],
  task : Int32,
) -> Result[NativeClientMockModelWork?, NativeClientMockModelIssue] {
  guard self.model_index_for_task(task) is Ok(selected) else {
    return Err(ForeignOriginal)
  }
  guard selected is Some(index) else { return Ok(None) }
  guard works.length() == self.scopes.length() &&
    works.get(index) is Some(work) &&
    physical_equal(work.graph, self.graphs[index]) else {
    return Err(ForeignOriginal)
  }
  Ok(Some(work))
}

///|
/// Bind the selected checked Model occurrence to its original task.
pub fn NativeLocalModelReadOwnership::scheduled_driver(
  self : Self,
  bind : (Int32) -> @local.LocalScheduledModelDriver?,
) -> @local.LocalScheduledModelDriver {
  (task, operations) => {
    let index = match self.model_index_for_task(task) {
      Ok(Some(index)) => index
      Ok(None) => return None
      Err(issue) => return Some(_ => Err(issue))
    }
    guard bind(index) is Some(driver) else {
      return Some(_ => Err(UnsupportedGraph))
    }
    driver(task, operations)
  }
}

///|
/// Open the Model Read scopes under the same checked Request and keep the
/// single and grouped cases on their original admission methods.
pub fn[Input] prepare_original_model_read_ownership(
  parent : @local.ClientRequestPreparation[Input],
  input : Input,
  plan : @local.ClientInstalledManagedModelPlan,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  graphs : Array[@host.ClientInferPlanGraph],
  quantities : @resources.QuantityAmounts?,
) -> Result[
  NativeLocalModelReadOwnership,
  @local.ClientInstalledManagedRunIssue,
] {
  let scopes = if graphs.length() == 1 {
    @local.prepare_request_model_read_scope(
      parent,
      input,
      plan,
      quantity_limits=quantities,
    ).map(scope => [scope])
  } else {
    @local.prepare_request_models_read_scopes(
      parent,
      input,
      plan,
      quantity_limits=quantities,
    )
  }
  scopes.map(scopes => {
    native_local_model_read_ownership(compiled, definition, graphs, scopes)
  })
}

///|
pub fn[Input] NativeLocalModelReadOwnership::begin_managed_run(
  self : Self,
  parent : @local.ClientRequestPreparation[Input],
  request : @host.ClientRequestIdentity,
) -> Result[
  @local.ClientInstalledManagedRun,
  @local.ClientInstalledManagedRunIssue,
] {
  guard self.scopes.get(0) is Some(first) else { return Err(ForeignOriginal) }
  @local.begin_request_model_managed_run(
    parent,
    request,
    first,
    scopes=if self.scopes.length() == 1 { None } else { Some(self.scopes) },
  )
}

///|
fn original_overrun_failure(
  failure : NativeClientValuesWorkIssue,
  issue : @model.ModelExecutionIssue?,
) -> Bool {
  failure is Execution(Driver(Configuration(ComputeUnsupported))) &&
  issue is Some(Ledger(TokenLimit))
}
