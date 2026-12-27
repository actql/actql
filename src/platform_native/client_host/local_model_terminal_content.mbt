///|
priv struct NativeFileModelContentRun {
  task : Int32
  mut active : (
    @local.ClientLocalContentStep,
    @local.ClientSerializationOutputDemand,
  )?
  mut issue : NativeClientSourceWorkIssue?
}

///|
priv struct NativeCompletedFileModelContent {
  generation : @host.ClientSerializationGeneration
  custody : @publication_store.CapturedContentCustody
}

///|
/// Select a receptacle for the checked downstream task. The common Request
/// preparation still checks its exact producer, component and Definition.
fn native_file_model_content(
  compilation : @host.ClientTaskCompilation,
) -> NativeFileModelContentRun? {
  native_file_model_content_task(compilation).map(task => {
    task,
    active: None,
    issue: None,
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
fn NativeFileModelContentRun::ports(
  self : Self,
) -> @local.ClientTerminalModelContentPorts {
  {
    // The bounded memory encoder has no outstanding external piece. At
    // settlement the synchronous Store child is owned by publication cleanup.
    physical: {
      cancel: () => true,
      stopped: () => true,
      cleanup: () => Ok(true),
    },
    retain: (step, demand) => {
      guard self.active is None else { return false }
      self.active = Some((step, demand))
      true
    },
  }
}

///|
fn NativeFileModelContentRun::with_driver(
  self : Self,
  model : @local.LocalScheduledModelDriver,
  reads : NativeLocalModelReadOwnership,
  publisher : NativeLocalPublisherBinding,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
) -> @local.LocalScheduledModelDriver {
  (task, operations) => {
    if task != self.task {
      return model(task, operations)
    }
    Some(quantum => {
      (operations.advance)(quantum)
      .map_err(issue => @local.Driver(issue))
      .bind(progress => {
        if progress.complete {
          return Ok(@local.ModelComplete)
        }
        if progress.settlement is Some(1) {
          return Ok(
            @local.ModelAwaitPhysical(() => {
              self
              .finish_original_generation(reads, publisher, retain)
              .map_err(issue => {
                self.issue = Some(issue)
                @local.Fenced
              })
            }),
          )
        }
        if progress.waiting ||
          progress.await_io ||
          progress.settlement is Some(_) {
          return Err(@local.UnsupportedGraph)
        }
        Ok(@local.ModelYield)
      })
    })
  }
}

///|
fn NativeFileModelContentRun::finish_original_generation(
  self : Self,
  reads : NativeLocalModelReadOwnership,
  publisher : NativeLocalPublisherBinding,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
) -> Result[Unit, NativeClientSourceWorkIssue] {
  guard self.active is Some((step, demand)) &&
    self.issue is None &&
    reads.file_work() is Some(work) &&
    work.model_content is None &&
    reads.graphs() is [model] &&
    reads.completions() is [Some(output)] &&
    physical_equal(reads.compiled(), work.compiled) &&
    physical_equal(reads.definition(), work.definition) &&
    physical_equal(publisher.definition, work.definition) &&
    physical_equal(publisher.request, work.start.request()) &&
    @host.client_compiled_run_serialization(work.compiled) is Some(content) &&
    self.task == content.task &&
    @local.client_local_content_generation_input(step)
    is Some((input, receipt, encoder)) &&
    @local.client_local_content_generated_backing(step) is Some(backing) else {
    return Err(ModelContent(TerminalContentOriginal))
  }
  let current = () => {
    work.require_publication_current() is Ok(_) && publisher.current()
  }
  if !current() {
    return Err(ModelContent(TerminalContentCurrent))
  }
  let body = demand.limits.export_limits
  let evidence = match
    @infer.bind_original_model_serialization_input(
      output,
      work.compiled,
      work.definition,
      model,
      input,
      receipt,
      body.logical_wire.max_bytes,
      body.logical_wire.max_nodes,
      body.logical_wire.max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(ModelContent(TerminalContentEvidence(issue)))
  }
  let limits = native_generated_content_reference_limits(demand)
  let (candidate, holding, inventory) = match
    publisher.generated_content_reference_selection(
      work.compiled,
      encoder,
      limits,
    ) {
    Ok(value) => value
    Err(issue) => return Err(ModelContent(issue))
  }
  // The retained generation/custody pair and its Some stay on the Work
  // through publication. The Store inventory owns the issuing temporaries.
  let completion : @execution.PreparationRepresentationUnits = {
    record_headers: 2L,
    reference_slots: 3L,
    scalar_words: 1L,
    owned_utf16_units: 0L,
    owned_wire_bytes: 0L,
  }
  guard @execution.compose_preparation_representation([inventory, completion])
    is Some(total) &&
    @execution.preparation_representation_cost(total) is Some(bytes) &&
    @execution.execution_capacity(bytes, bytes) is Some(capacity) else {
    return Err(FileWorkControlQuote)
  }
  // The holding stays live while the Result writer runs. Reserve its actual
  // Store construction alongside all currently live Model and Source data.
  match work.grow_publication_identity(0L, capacity, coheld=true) {
    Ok(_) => ()
    Err(issue) => return Err(issue)
  }
  let custody = match
    publisher.store.prepare_generated_content_custody(candidate, holding) {
    Ok(value) => value
    Err(issue) => return Err(ModelContent(TerminalContentStore(issue)))
  }
  retain(GeneratedTerminalContent(custody))
  // The callback has taken ownership before I/O; ensure the Work is still
  // current after the handoff before borrowing the encoder's original bytes.
  if !current() {
    return Err(ModelContent(TerminalContentCurrent))
  }
  match custody.persist_generated_backing(backing) {
    Ok(_) => ()
    Err(issue) => return Err(ModelContent(TerminalContentStore(issue)))
  }
  let (reference, available) = match
    confirm_native_generated_content_reference(
      candidate, custody, limits, current,
    ) {
    Ok(value) => value
    Err(issue) => return Err(ModelContent(issue))
  }
  @local.complete_client_local_content_step(
    step,
    work.compiled,
    work.definition,
    evidence,
    candidate,
    reference,
    available,
    body.values,
    256,
  )
  .map(generation => {
    work.model_content = Some({ generation, custody, })
    self.active = None
  })
  .map_err(issue => ModelContent(TerminalContentGeneration(issue)))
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
  let task = match self.compiled.compilation {
    @host.Tasks(compilation) => native_file_model_content_task(compilation)
    _ => None
  }
  if task is None && self.model_content is None {
    return Ok(None)
  }
  guard task is Some(task) &&
    self.model_content is Some(original) &&
    @host.client_serialization_generation_capture_for(
      original.generation,
      self.compiled,
      self.definition,
    )
    is Some(content) &&
    @publication.bound_content_generation_input_relation_cid(content)
    is Some(input) &&
    @host.client_compiled_run_serialization_policy_body(self.compiled)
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
