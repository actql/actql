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
  works : Array[NativeClientMockModelWork],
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
    works,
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
  works : Array[NativeClientMockModelWork],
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
    reads, works, captured, fund, retain,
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
/// Seal the captured Source evidence and Content on the existing scheduled
/// Task while the original acquisition Work still holds its receipts.
fn NativeLocalScheduledContent::finish_captured_generation(
  self : Self,
  work : NativeClientRelationFileWork,
  publisher : NativeLocalPublisherBinding,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
) -> Result[Unit, NativeClientSourceWorkIssue] {
  guard work.model_content is Some(original) &&
    physical_equal(original, self) &&
    physical_equal(work.compiled, self.compiled) &&
    physical_equal(work.start.request(), publisher.request) &&
    physical_equal(work.definition, publisher.definition) &&
    self.source_input is None else {
    return Err(ModelContent(TerminalContentOriginal))
  }
  let (bytes, nodes, depth) = file_publication_contract_limits
  match work.require_current() {
    Err(issue) => return Err(issue)
    Ok(_) => ()
  }
  let (managed, sources) = match
    work.capture_source_publication_originals(bytes, nodes) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  match
    @local.prepare_program_captured_serialization_sources(
      managed,
      work.prepared,
      work.compiled,
      work.definition,
      sources.captures,
      sources.identities,
      sources.requirements,
      sources.evidences,
      sources.logicals,
      sources.keyed,
      sources.scope,
      sources.policy,
      sources.started,
      sources.completed,
      bytes,
      nodes,
      depth,
      retained_source_metadata=sources.retained_source_metadata,
    ) {
    Err(issue) => return Err(Preparation(issue))
    Ok(input) => self.source_input = Some(input)
  }
  let original : NativeScheduledContentOwner[Unit] = CapturedRequest(
    work, retain,
  )
  try {
    self.finish_generation(publisher, original, () => {
      work.require_publication_current() is Ok(_) && publisher.current()
    })
    guard self.generation is Some(generation) else {
      return Err(ModelContent(TerminalContentOriginal))
    }
    @local.finish_program_serialization_invocation(
      managed,
      work.prepared,
      work.compiled,
      work.definition,
      generation,
      bytes,
      nodes,
      depth,
    )
    .map_err(issue => NativeClientSourceWorkIssue::Preparation(issue))
    .bind(value => {
      work
      .retain_source_publication_invocation(sources, value.0, value.1)
      .map(_ => ())
    })
  } catch {
    NativeScheduledContentSourceStop(issue) => Err(issue)
    _ => Err(ModelContent(TerminalContentOriginal))
  }
}

///|
fn NativeLocalScheduledContent::finish_source_free_generation(
  self : Self,
  work : NativeClientValuesWork,
  publisher : NativeLocalPublisherBinding,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
) -> Result[Unit, NativeClientSourceWorkIssue] {
  guard work.terminal_content is Some(original) &&
    physical_equal(original, self) &&
    physical_equal(work.compiled, self.compiled) &&
    physical_equal(work.start.request(), publisher.request) &&
    physical_equal(work.definition, publisher.definition) else {
    return Err(ModelContent(TerminalContentOriginal))
  }
  let owner : NativeScheduledContentOwner[Unit] = SourceFreeRequest(
    work, retain,
  )
  try {
    self.finish_generation(publisher, owner, () => {
      work.require_current() is Ok(_) && publisher.current()
    })
    Ok(())
  } catch {
    NativeScheduledContentSourceStop(issue) => Err(issue)
    _ => Err(ModelContent(TerminalContentOriginal))
  }
}

///|
priv struct NativeFileModelContentResult {
  task : Int32
  target : @pipeline_typing.Target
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
  let graph = @host.prepared_client_graph(compiled.owner)
  let result = @host.client_compiled_run_serialization(compiled).bind(component => {
    let target = @pipeline_typing.Step(component.step)
    for index in 0..<@strategy.graph_result_count(graph) {
      if native_content_result_port_matches(
          graph,
          index,
          component.task,
          target,
        ) {
        return Some((component.task, target))
      }
    }
    None
  })
  if result is None && generation is None {
    return Ok(None)
  }
  guard result is Some((task, target)) &&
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
      target,
      input,
      policy: @publication.captured_effect_dependency_body_cid(policy),
    }),
  )
}

///|
fn native_content_result_port_matches(
  graph : @strategy.CheckedDAG,
  index : Int32,
  task : Int32,
  target : @pipeline_typing.Target,
) -> Bool {
  @strategy.graph_result_task(graph, index) == Some(task) &&
  @strategy.graph_result_occurrence(graph, index) is Some(original) &&
  @results.target(
    @results.port_result(@execution.managed_result_occurrence_port(original)),
  ) ==
  target
}
