///|
/// Select a receptacle for the checked downstream task. The common Request
/// preparation still checks its exact producer, component and Definition.
fn native_scheduled_model_content(
  compiled : @host.ClientCompiledRun,
  compilation : @host.ClientTaskCompilation,
) -> NativeLocalScheduledContent? {
  native_file_model_content_task(compilation).map(task => {
    NativeLocalScheduledContent::new(compiled, task)
  })
}

///|
fn native_file_model_content_task(
  compilation : @host.ClientTaskCompilation,
) -> Int32? {
  @host.client_task_compilation_terminal_model_content(compilation).map(content => {
    content.task
  })
}

///|
fn NativeLocalScheduledContent::with_model_driver(
  self : Self,
  model : @local.LocalScheduledModelDriver,
  finish : () -> Result[Unit, NativeClientSourceWorkIssue],
) -> @local.LocalScheduledModelDriver {
  (task, operations) => {
    if task != self.task {
      return model(task, operations)
    }
    Some(quantum => {
      (operations.advance)(quantum)
      .map_err(issue => @local.Driver(issue))
      .bind(progress => {
        scheduled_content_progress(progress, () => {
          finish().map_err(issue => {
            self.model_issue = Some(issue)
            @local.Fenced
          })
        })
      })
    })
  }
}

///|
fn NativeLocalScheduledContent::finish_file_model_generation(
  self : Self,
  reads : NativeLocalModelReadOwnership,
  publisher : NativeLocalPublisherBinding,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
) -> Result[Unit, NativeClientSourceWorkIssue] {
  guard self.model_issue is None &&
    reads.file_work() is Some(work) &&
    work.run is Some(captured) &&
    work.model_content is None &&
    physical_equal(reads.compiled(), work.compiled) &&
    physical_equal(reads.definition(), work.definition) &&
    physical_equal(publisher.request, work.start.request()) else {
    return Err(ModelContent(TerminalContentOriginal))
  }
  self
  .finish_model_generation(
    reads,
    captured,
    publisher,
    () => work.require_publication_current() is Ok(_) && publisher.current(),
    capacity => work.grow_publication_identity(0L, capacity, coheld=true),
    retain,
  )
  .map(_ => work.model_content = Some(self))
}

///|
fn NativeLocalScheduledContent::finish_model_generation(
  self : Self,
  reads : NativeLocalModelReadOwnership,
  captured : @strategy.CapturedDAG,
  publisher : NativeLocalPublisherBinding,
  current : () -> Bool,
  fund : (@execution.ExecutionCapacity) -> Result[
    Unit,
    NativeClientSourceWorkIssue,
  ],
  retain : (NativeLocalValuesPublicationStage) -> Unit,
) -> Result[Unit, NativeClientSourceWorkIssue] {
  guard self.active is Some((step, limits)) &&
    self.generation is None &&
    self.custody is None &&
    physical_equal(reads.compiled(), self.compiled) &&
    physical_equal(reads.definition(), publisher.definition) &&
    @host.client_compiled_run_terminal_model_content(self.compiled)
    is Some((slot, model, content)) &&
    self.task == content.task &&
    reads.graphs().get(slot) is Some(original) &&
    physical_equal(original, model) &&
    reads.completions().get(slot) is Some(Some(output)) &&
    @local.client_local_content_generation_input(step)
    is Some((input, receipt, encoder)) &&
    @local.client_local_content_generated_backing(step) is Some(backing) else {
    return Err(ModelContent(TerminalContentOriginal))
  }
  if !current() {
    return Err(ModelContent(TerminalContentCurrent))
  }
  // The input artifact is a contract document. Its funded codec bounds
  // remain independent of the narrowed Relation wire used for the rows.
  let evidence = match
    @infer.bind_original_model_serialization_input(
      output,
      self.compiled,
      publisher.definition,
      model,
      input,
      receipt,
      captured,
      limits.contract_bytes,
      limits.contract_nodes,
      limits.contract_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(ModelContent(TerminalContentEvidence(issue)))
  }
  let body = limits.export_limits
  let limits = native_content_workspace_reference_limits(limits)
  let (candidate, holding, capacity) = match
    publisher.quote_generated_content_backing(self.compiled, encoder, limits) {
    Ok(value) => value
    Err(TerminalContentCapacity) => return Err(FileWorkControlQuote)
    Err(issue) => return Err(ModelContent(issue))
  }
  // The holding stays live while the Result writer runs. Reserve its actual
  // Store construction alongside all currently live Model and Source data.
  match fund(capacity) {
    Ok(_) => ()
    Err(
      InstalledRun(
        Resource(Resource(ExecutionLimit | RetentionLimit)) as limits,
      ),
    ) => return Err(ModelContent(TerminalContentPlan(limits)))
    Err(issue) => return Err(issue)
  }
  let (_, reference, available) = match
    persist_native_generated_content_backing_in_read(
      publisher.store,
      candidate,
      holding,
      backing,
      limits,
      read_current=current,
      reference_current=current,
      retain=custody => {
        self.custody = Some(custody)
        retain(GeneratedTerminalContent(custody))
      },
    ) {
    Ok(value) => value
    Err(issue) => return Err(ModelContent(issue))
  }
  finish_native_generated_content_step(
    ActiveStep(step),
    self.compiled,
    publisher.definition,
    evidence,
    candidate,
    reference,
    available,
    body.values,
  )
  .map(generation => {
    self.generation = Some(generation)
    self.active = None
  })
  .map_err(issue => ModelContent(issue))
}

///|
priv struct NativeFileModelContentResult {
  task : Int32
  input : String
  policy : String
}

///|
/// Result publication cites the exact Model relation consumed by Content,
/// with that task's policy. Other results retain the original Model context.
fn NativeClientRelationFileWork::model_content_result_binding(
  self : Self,
) -> Result[NativeFileModelContentResult?, NativeClientSourceWorkIssue] {
  native_model_content_result_binding(
    self.compiled,
    self.definition,
    self.model_content.bind(value => value.generation),
  )
}

///|
fn native_model_content_result_binding(
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  generation : @host.ClientSerializationGeneration?,
) -> Result[NativeFileModelContentResult?, NativeClientSourceWorkIssue] {
  let task = match compiled.compilation {
    @host.Tasks(compilation) => native_file_model_content_task(compilation)
    _ => None
  }
  if task is None && generation is None {
    return Ok(None)
  }
  guard task is Some(task) &&
    generation is Some(original) &&
    @host.client_serialization_generation_capture_for(
      original, compiled, definition,
    )
    is Some(content) &&
    @publication.bound_content_generation_input_relation_cid(content)
    is Some(input) &&
    @host.client_compiled_run_serialization_policy_body(compiled)
    is Some(policy) else {
    return Err(ModelContent(TerminalContentOriginal))
  }
  Ok(
    Some({
      task,
      input,
      policy: @publication.captured_effect_dependency_body_cid(policy),
    }),
  )
}
