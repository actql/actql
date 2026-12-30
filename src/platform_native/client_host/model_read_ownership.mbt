///|
/// The already admitted Model scopes and their original read and output
/// loans. Both entry points keep this owner until Work and settlement retire.
pub struct NativeLocalModelReadOwnership {
  compiled : @host.ClientCompiledRun
  definition : @publication.PublicationContract
  graphs : Array[@host.ClientInferPlanGraph]
  scopes : Array[@host.ClientModelReadScope]
  reads : Array[@host.ClientModelReadPreparation?]
  completions : Array[@infer.OutputUse?]
  priv mut whole_inputs : NativeLocalWholeModelInputs?
  priv mut terminal_content : NativeLocalScheduledContent?
  mut returned : Bool
}

///|
priv struct NativeLocalWholeModelInputs {
  sources : Array[@host.ClientInferComposedSources]
  file_work : NativeClientRelationFileWork
  mut pending : (Int32, NativeWholeModelResultInputs)?
  source_settlement : Ref[NativeModelSourceSettlement[@publication_store.Store]]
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
    completions: Array::make(scopes.length(), None),
    whole_inputs: None,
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
pub fn NativeLocalModelReadOwnership::completions(
  self : Self,
) -> Array[@infer.OutputUse?] {
  self.completions
}

///|
/// Retain each Whole Source on its exact checked Model occurrence.
pub fn NativeLocalModelReadOwnership::retain_whole_sources(
  self : Self,
  sources : Array[@host.ClientInferComposedSources],
  file_work : NativeClientRelationFileWork,
) -> Bool {
  guard self.whole_inputs is None && sources.length() == self.graphs.length() else {
    return false
  }
  for index, source in sources {
    if !@host.client_infer_composed_sources_matches(
        source,
        self.graphs[index].occurrence,
      ) {
      return false
    }
  }
  self.whole_inputs = Some({
    sources,
    file_work,
    pending: None,
    source_settlement: Ref(UnselectedModelSource),
  })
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
}

///|
/// Retain the checked producer Reads only after their own preparation finishes.
pub fn NativeLocalModelReadOwnership::retain_whole_result_inputs(
  self : Self,
  task : Int32,
  results : NativeWholeModelResultInputs,
  prepare : () -> Bool,
) -> Bool {
  guard self.whole_inputs is Some(inputs) && inputs.pending is None else {
    return false
  }
  if !prepare() ||
    !(self.whole_inputs is Some(current) && physical_equal(current, inputs)) ||
    inputs.pending is Some(_) {
    return false
  }
  inputs.pending = Some((task, results))
  true
}

///|
pub fn NativeLocalModelReadOwnership::open(
  self : Self,
  index : Int32,
  work : NativeClientMockModelWork,
  prefix : @execution.GeneratedSequence,
  suffix : @execution.GeneratedSequence?,
  inputs : Array[@compute_local.ManagedProviderInput],
  works~ : Array[NativeClientMockModelWork]? = None,
) -> Result[@infer.Execution, NativeClientMockModelIssue] {
  guard self.scopes.get(index) is Some(scope) && self.reads[index] is None else {
    return Err(ForeignOriginal)
  }
  let sources = self.whole_inputs.bind(values => values.sources.get(index))
  let graph = self.graphs[index]
  let (task, _, _) = @host.client_infer_occurrence_coordinates(graph.occurrence)
  let count = @host.client_infer_occurrence_result_import_count(
    graph.occurrence,
  )
  let bindings = if sources is Some(_) && count > 0 {
    guard self.whole_inputs is Some(original) &&
      original.pending is Some((selected, bindings)) &&
      selected == task &&
      bindings.length() == count else {
      return Err(ForeignOriginal)
    }
    match
      work.check_model_output_dependency_ports(
        works.unwrap_or([]),
        self.completions,
        bindings,
      ) {
      Ok(_) => ()
      Err(issue) => return Err(issue)
    }
    // Local supplies its task inputs in the same order checked at staging.
    // Refuse a different Read before opening the Model child, even when it
    // was made from the same Result. The completed prefix will still prove
    // which original input it actually consumed before issuing CallScope.
    let mut prior = -1
    for (slot, _, _, position, read) in bindings {
      guard slot > prior &&
        @host.client_infer_occurrence_result_import_at(graph.occurrence, slot)
        is Some(_) &&
        inputs.get(position) is Some(@compute_local.RelationInput(actual)) &&
        physical_equal(actual, read) &&
        @execution.producer_read_available(actual) else {
        return Err(ForeignOriginal)
      }
      prior = slot
    }
    if !self.whole_result_inputs_current(original, task, bindings) {
      return Err(ForeignOriginal)
    }
    Some((original, bindings))
  } else {
    None
  }
  let (task_sources, task_inputs) = match
    work.original_model_task_ports(sources, inputs) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  work
  .open_with_original_model_scope(
    scope,
    prefix,
    suffix,
    task_inputs,
    read => self.reads[index] = Some(read),
    sources=task_sources,
  )
  .bind(active => {
    if bindings is Some((original, bindings)) {
      for (slot, artifact, manifest, _, _) in bindings {
        match
          @infer.bind_whole_result_artifact_input(
            active,
            slot,
            artifact,
            manifest,
            reader=work.model_output_dependency_reader(slot),
          ) {
          Err(issue) => return Err(Model(issue))
          Ok(_) => ()
        }
      }
      if !self.whole_result_inputs_current(original, task, bindings) {
        return Err(ForeignOriginal)
      }
      original.pending = None
    }
    Ok(active)
  })
}

///|
fn NativeLocalModelReadOwnership::whole_result_inputs_current(
  self : Self,
  original : NativeLocalWholeModelInputs,
  task : Int32,
  bindings : NativeWholeModelResultInputs,
) -> Bool {
  self.whole_inputs is Some(current) &&
  physical_equal(current, original) &&
  current.pending is Some((selected, retained)) &&
  selected == task &&
  physical_equal(retained, bindings)
}

///|
pub fn NativeLocalModelReadOwnership::retain_completed(
  self : Self,
  index : Int32,
  active : @infer.Execution,
) -> Bool {
  guard self.completions.get(index) is Some(None) &&
    @infer.acquire_output(active) is Some(held) else {
    return false
  }
  self.completions[index] = Some(held)
  true
}

///|
pub fn NativeLocalModelReadOwnership::release_completions(self : Self) -> Unit {
  for index, held in self.completions {
    if held is Some(held) {
      ignore(@infer.release_output(held))
      self.completions[index] = None
    }
  }
}

///|
pub enum NativeModelInputRefusal {
  NoModelInputRefusal
  RecordedModelInputRefusal(NativeClientSavedRunState)
  DeferredModelInputRefusal
}

///|
// Only the stopped, unpublished Run returned by the original writer can
// replace the dispatch error. A pending stop or an unknown is not a reply.
fn confirmed_model_dispatch_refusal(
  issue : @local.LocalValuesExecutionIssue,
  saved : NativeClientSavedRunState?,
) -> NativeClientSavedRunState? {
  guard issue is ModelDispatchRefused(_) &&
    saved is Some(state) &&
    state.is_unpublished_terminal() &&
    state.owner_observation()
    is Some({ status: Failed, physical_stop_confirmed: true, .. }) else {
    return None
  }
  Some(state)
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
  model_issue~ : NativeClientMockModelIssue? = None,
  retain_capacity~ : ((NativeLocalValuesPublicationStage) -> Unit)? = None,
) -> Result[NativeModelInputRefusal, NativeLocalStoreOperationIssue] noraise {
  if failure.issue is Execution(ModelDispatchRefused(_) as issue) {
    let (attempted, owner) = unsettled_model_owner(works, work => {
      work.dispatch_terminal is Some(_)
    })
    if attempted {
      guard owner is Some(work) &&
        work.dispatch_terminal is Some((submitted, Ok(saved))) &&
        submitted == reference.wire &&
        work.capture.read_operation_issue is None &&
        physical_equal(work.capture, operation.receiver.capture) &&
        work.matches_model_publisher(publisher) &&
        confirmed_model_dispatch_refusal(issue, Some(saved)) is Some(state) else {
        return Ok(NoModelInputRefusal)
      }
      return Ok(RecordedModelInputRefusal(state))
    }
  }
  if works is [work] &&
    original_overrun_failure(failure.issue, model_issue) &&
    work.resumption is None &&
    work.capture.read_operation_issue is None &&
    physical_equal(work.capture, operation.receiver.capture) &&
    physical_equal(work.definition, publisher.definition) &&
    work.closed_http_failure() is Some(Ledger(TokenLimit)) &&
    work.settlement is Some(saved) &&
    saved.store is Some(store) &&
    physical_equal(store, publisher.store) &&
    saved.overrun_terminal is Some(state) &&
    state.is_unpublished_terminal() {
    return Ok(RecordedModelInputRefusal(state))
  }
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
    (None, Some(start)) if refused is None => FirstValuesStart(start)
    _ => return Ok(NoModelInputRefusal)
  }
  let dispatch_refusal = match failure.issue {
    Execution(ModelDispatchRefused(refusal)) =>
      Some(ModelDispatchFailure(refusal))
    _ => None
  }
  if refused is None && dispatch_refusal is None {
    // Only an entered execution/export selects this cleanup. A suspension,
    // stale fence, or unacknowledged Journal operation is not its failure.
    match failure.issue {
      Execution(
        ModelApprovalPending(_)
        | Fenced
        | Driver(
          Execution(
            Stopped
            | ForeignCapture
            | ForeignCandidate
            | ActivationNotAuthorized,
          ),
        ),
      ) => return Ok(NoModelInputRefusal)
      Execution(_) | Export(_) => ()
      _ => return Ok(NoModelInputRefusal)
    }
    if operation.receiver.capture.defer_returned_model_result_failure(
        operation,
        start,
        publisher,
        reference,
        self.compiled,
        works,
        original_values_terminal_failure(failure.issue),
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
    self.release_completions()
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
  if !stopped && dispatch_refusal is Some(_) {
    // The transport was never invoked. If its local children still need to
    // return, use the existing deferred terminal write after cleanup.
    let capture = operation.receiver.capture
    operation.receiver.run_stop_after_return = Some(() => {
      capture
      .with_original_read(_ => {
        capture
        .retain_original_work_failure_in_original_read(
          start,
          publisher,
          reference,
          @host.client_compiled_run_result_names(self.compiled),
          observed_at(),
          values_failure=dispatch_refusal,
          returned_models=None,
          returned_source_credentials=[],
        )
        .map(_ => None)
      })
      .bind(result => result)
    })
    return Ok(DeferredModelInputRefusal)
  }
  let failure_message = if stopped &&
    failure.issue is Execution(ModelActivationRefused) {
    Some("The Host refused Model activation")
  } else {
    None
  }
  operation.observe_original_model_status(
    capture => {
      capture
      .retain_original_work_failure_in_original_read(
        start,
        publisher,
        reference,
        @host.client_compiled_run_result_names(self.compiled),
        observed_at(),
        execution_unknown=!stopped,
        model_settlement_refusal=refused,
        failure_message~,
        values_failure=match refused {
          Some(original) => original.values_failure()
          None => dispatch_refusal
        },
        returned_models=None,
        returned_source_credentials=[],
      )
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
  issue : NativeClientMockModelIssue?,
) -> Bool {
  failure is Execution(Driver(Configuration(ComputeUnsupported))) &&
  issue is Some(Model(@infer.Model(@model.Ledger(TokenLimit))))
}
