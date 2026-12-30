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
  let owner : NativeScheduledContentOwner[Unit] = ActiveRequest(
    reads, captured, fund, retain,
  )
  try {
    self.finish_generation(publisher, owner, current)
    Ok(())
  } catch {
    NativeScheduledContentSourceStop(issue) => Err(issue)
    _ => Err(ModelContent(TerminalContentOriginal))
  }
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
