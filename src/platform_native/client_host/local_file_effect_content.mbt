///|
/// The original Work keeps the encoder's physical holding and its checked
/// generation until its consumers return their borrows.
pub struct NativeLocalScheduledContent {
  compiled : @host.ClientCompiledRun
  task : Int32
  mut active : (
    @local.ClientLocalContentStep,
    @local.ClientSerializationWorkspaceLimits,
  )?
  mut custody : @publication_store.CapturedContentCustody?
  mut generation : @host.ClientSerializationGeneration?
  mut result_limits : @host.PublicationOutputExportLimits?
  mut model_issue : NativeClientSourceWorkIssue?
  mut source_input : @host.ClientSerializationCapturedInput?
}

///|
fn NativeLocalScheduledContent::new(
  compiled : @host.ClientCompiledRun,
  task : Int32,
) -> Self {
  {
    compiled,
    task,
    active: None,
    custody: None,
    generation: None,
    result_limits: None,
    model_issue: None,
    source_input: None,
  }
}

///|
// The physical serializer and the Effect's Result import borrow the same
// checked Model occurrence. Group observation and return keep their own Work.
fn NativeLocalScheduledContent::model_producer(
  self : Self,
  works : Array[NativeClientMockModelWork],
) -> NativeClientMockModelWork? {
  guard @host.client_compiled_run_terminal_model_content(self.compiled)
    is Some((slot, plan, content)) &&
    content.task == self.task &&
    works.get(slot) is Some(work) &&
    physical_equal(work.compiled, self.compiled) &&
    physical_equal(work.graph, plan) else {
    return None
  }
  Some(work)
}

///|
fn NativeLocalScheduledContent::retain_step(
  self : Self,
  step : @local.ClientLocalContentStep,
  limits : @local.ClientSerializationWorkspaceLimits,
) -> Bool {
  guard self.active is None && self.generation is None else { return false }
  self.active = Some((step, limits))
  true
}

///|
fn native_scheduled_content_physical() -> @local.ClientLocalContentPhysicalPort {
  { cancel: () => true, stopped: () => true, cleanup: () => Ok(true), }
}

///|
fn NativeLocalScheduledContent::ports(
  self : Self,
) -> @local.ClientTerminalModelContentPorts {
  {
    physical: native_scheduled_content_physical(),
    retain: (step, demand) => {
      if !self.retain_step(step, demand.limits) {
        return false
      }
      self.result_limits = demand.result_limits
      true
    },
  }
}

///|
fn scheduled_content_progress(
  progress : @local_driver.LocalManagedAdvance,
  settle : () -> Result[Unit, @local.LocalValuesExecutionIssue],
) -> Result[@local.LocalScheduledModelStep, @local.LocalValuesExecutionIssue] {
  if progress.complete {
    return Ok(@local.ModelComplete)
  }
  if progress.settlement is Some(1) {
    return Ok(@local.ModelAwaitPhysical(settle))
  }
  if progress.waiting || progress.await_io || progress.settlement is Some(_) {
    return Err(@local.UnsupportedGraph)
  }
  Ok(@local.ModelYield)
}

///|
priv enum NativeFileEffectContentInput {
  Acquired(NativeLocalFileEffectEvidence)
  Model(
    NativeClientMockModelWork,
    @local.ClientInstalledManagedRun,
    @local.ClientInstalledEffectManagedPlan,
    @strategy.CapturedEffectRunDAG,
  )
}

///|
/// The original Request is either held by the running task or lent by its
/// Read owner. Only the latter must return the writer before borrowing again.
priv enum NativeScheduledContentOwner[ScopeIssue] {
  ActiveRequest(
    NativeLocalModelReadOwnership,
    Array[NativeClientMockModelWork],
    @strategy.CapturedDAG,
    (@execution.ExecutionCapacity) -> Result[Unit, NativeClientSourceWorkIssue],
    (NativeLocalValuesPublicationStage) -> Unit,
  )
  CapturedRequest(
    NativeClientRelationFileWork,
    (NativeLocalValuesPublicationStage) -> Unit,
  )
  SourceFreeRequest(
    NativeClientValuesWork,
    (NativeLocalValuesPublicationStage) -> Unit,
  )
  BorrowRequest(
    NativeLocalJournalCapture,
    NativeLocalFileEffectPorts[ScopeIssue],
    NativeFileEffectContentInput,
  )
}

///|
priv suberror NativeScheduledContentSourceStop {
  NativeScheduledContentSourceStop(NativeClientSourceWorkIssue)
}

///|
/// The one completed encoder and its input proof belong to the selected task.
priv struct NativeScheduledContentInput {
  step : @local.ClientLocalContentStep
  limits : @local.ClientSerializationWorkspaceLimits
  input : @host.ClientSerializationInput
  receipt : @execution.CompletedRelationExportReceipt
  encoder : @publication.ContentByteEncoder
  backing : @publication.GeneratedContentBacking
}

///|
fn NativeLocalScheduledContent::completion_input(
  self : Self,
) -> Result[NativeScheduledContentInput, NativeTerminalContentIssue] {
  guard self.active is Some((step, limits)) &&
    self.custody is None &&
    self.generation is None &&
    @local.client_local_content_generation_input(step)
    is Some((input, receipt, encoder)) &&
    @local.client_local_content_generated_backing(step) is Some(backing) else {
    return Err(TerminalContentOriginal)
  }
  Ok({ step, limits, input, receipt, encoder, backing, })
}

///|
fn NativeScheduledContentInput::bind_model(
  self : Self,
  output : @infer.OutputUse,
  compiled : @host.ClientCompiledRun,
  definition : @publication.PublicationContract,
  graph : @host.ClientInferPlanGraph,
  captured : @strategy.CapturedDAG,
) -> Result[
  @host.ClientSerializationInputEvidence,
  @publication.RunEvidenceValueIssue,
] {
  @infer.bind_original_model_serialization_input(
    output,
    compiled,
    definition,
    graph,
    self.input,
    self.receipt,
    captured,
    self.limits.contract_bytes,
    self.limits.contract_nodes,
    self.limits.contract_depth,
  )
}

///|
fn[T, ScopeIssue] NativeScheduledContentOwner::in_request(
  self : Self[ScopeIssue],
  action : () -> T raise Error,
) -> T raise Error {
  match self {
    ActiveRequest(_, _, _, _, _)
    | CapturedRequest(_, _)
    | SourceFreeRequest(_, _) => action()
    BorrowRequest(journal, ports, _) => ports.with_request(journal, action)
  }
}

///|
fn[T, ScopeIssue] NativeScheduledContentOwner::require_content(
  self : Self[ScopeIssue],
  result : Result[T, NativeTerminalContentIssue],
) -> T raise Error {
  match result {
    Ok(value) => value
    Err(issue) =>
      match self {
        ActiveRequest(_, _, _, _, _)
        | CapturedRequest(_, _)
        | SourceFreeRequest(_, _) =>
          raise NativeScheduledContentSourceStop(
            match issue {
              TerminalContentCapacity => FileWorkControlQuote
              _ => ModelContent(issue)
            },
          )
        BorrowRequest(_, _, _) =>
          raise NativeLocalDirectFileEffectIssue::Evidence(Content(issue))
      }
  }
}

///|
fn[ScopeIssue] NativeScheduledContentOwner::input_evidence(
  self : Self[ScopeIssue],
  content : NativeLocalScheduledContent,
  completion : NativeScheduledContentInput,
  publisher : NativeLocalPublisherBinding,
  current : () -> Bool,
) -> @host.ClientSerializationInputEvidence raise Error {
  let unavailable : Result[
    @host.ClientSerializationInputEvidence,
    NativeTerminalContentIssue,
  ] = Err(TerminalContentOriginal)
  let evidence = match self {
    ActiveRequest(reads, works, captured, _, _) => {
      guard physical_equal(reads.compiled(), content.compiled) &&
        physical_equal(reads.definition(), publisher.definition) &&
        @host.client_compiled_run_terminal_model_content(content.compiled)
        is Some((slot, model, original)) &&
        content.task == original.task &&
        reads.graphs().get(slot) is Some(original_model) &&
        physical_equal(original_model, model) &&
        works.get(slot) is Some(work) &&
        physical_equal(work.graph, original_model) &&
        work.managed_task_output is Some(output) else {
        return self.require_content(unavailable)
      }
      if !current() {
        return self.require_content(Err(TerminalContentCurrent))
      }
      completion.bind_model(
        output,
        content.compiled,
        publisher.definition,
        model,
        captured,
      )
    }
    CapturedRequest(work, _) => {
      guard physical_equal(work.compiled, content.compiled) &&
        physical_equal(work.definition, publisher.definition) &&
        physical_equal(work.start.request(), publisher.request) &&
        content.source_input is Some(original) else {
        return self.require_content(unavailable)
      }
      if !current() {
        return self.require_content(Err(TerminalContentCurrent))
      }
      let { input, receipt, limits, .. } = completion
      @host.bind_client_acquired_serialization_input_identity(
        work.compiled,
        input,
        receipt,
        original,
        limits.contract_bytes,
        limits.contract_nodes,
        limits.contract_depth,
      )
    }
    SourceFreeRequest(work, _) => {
      guard physical_equal(work.compiled, content.compiled) &&
        physical_equal(work.definition, publisher.definition) &&
        physical_equal(work.start.request(), publisher.request) else {
        return self.require_content(unavailable)
      }
      if !current() {
        return self.require_content(Err(TerminalContentCurrent))
      }
      let { input, receipt, limits, .. } = completion
      @host.bind_client_serialization_input_identity(
        work.compiled,
        input,
        receipt,
        limits.contract_bytes,
        limits.contract_nodes,
        limits.contract_depth,
      )
    }
    BorrowRequest(_, _, Acquired(evidence)) => {
      let { input, receipt, limits, .. } = completion
      @host.bind_client_effect_content_input(
        content.compiled,
        evidence.content_inputs,
        input,
        receipt,
        limits.contract_bytes,
        limits.contract_nodes,
        limits.contract_depth,
      )
    }
    BorrowRequest(_, _, Model(work, _, _, captured)) => {
      guard work.managed_task_output is Some(output) &&
        physical_equal(work.compiled, content.compiled) &&
        physical_equal(work.definition, publisher.definition) &&
        physical_equal(work.request, publisher.request) else {
        return self.require_content(unavailable)
      }
      completion.bind_model(
        output,
        work.compiled,
        work.definition,
        work.graph,
        @strategy.captured_effect_run_dag(captured),
      )
    }
  }
  self.require_content(
    evidence.map_err(issue => TerminalContentEvidence(issue)),
  )
}

///|
fn[ScopeIssue] NativeScheduledContentOwner::fund(
  self : Self[ScopeIssue],
  capacity : @execution.ExecutionCapacity,
) -> Unit raise Error {
  let funded = match self {
    ActiveRequest(_, _, _, fund, _) => fund(capacity)
    CapturedRequest(work, _) =>
      work.grow_publication_identity(0L, capacity, coheld=true)
    SourceFreeRequest(work, _) => work.fund_scheduled_content(capacity)
    BorrowRequest(_, _, Acquired(evidence)) => return evidence.grow(capacity)
    BorrowRequest(_, _, Model(work, run, plan, _)) =>
      match
        @local.reserve_effect_unit_publication_capacity(
          run,
          plan,
          work.request,
          capacity,
        ) {
        Ok(_) => return
        Err(issue) =>
          raise NativeLocalDirectFileEffectIssue::Evidence(Installed(issue))
      }
  }
  match funded {
    Ok(_) => ()
    Err(
      InstalledRun(
        Resource(Resource(ExecutionLimit | RetentionLimit)) as limits,
      ),
    ) =>
      raise NativeScheduledContentSourceStop(
        ModelContent(TerminalContentPlan(limits)),
      )
    Err(issue) => raise NativeScheduledContentSourceStop(issue)
  }
}

///|
fn[ScopeIssue] NativeLocalScheduledContent::finish_generation(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  owner : NativeScheduledContentOwner[ScopeIssue],
  current : () -> Bool,
) -> Unit raise Error {
  if owner is BorrowRequest(_, _, _) && (!current() || !publisher.current()) {
    return owner.require_content(Err(TerminalContentCurrent))
  }
  let completion = owner.require_content(self.completion_input())
  let ref_limits = native_content_workspace_reference_limits(completion.limits)
  let (evidence, candidate, holding) = owner.in_request(() => {
    let evidence = owner.input_evidence(self, completion, publisher, current)
    let quote = publisher.quote_generated_content_backing(
      self.compiled,
      completion.encoder,
      ref_limits,
    )
    let (candidate, holding, capacity) = owner.require_content(quote)
    owner.fund(capacity)
    (evidence, candidate, holding)
  })
  let (custody, reference, available) = owner.require_content(
    persist_native_generated_content_backing_in_read(
      publisher.store,
      candidate,
      holding,
      completion.backing,
      ref_limits,
      read_current=() => {
        current() && (!(owner is BorrowRequest(_, _, _)) || publisher.current())
      },
      reference_current=current,
      retain=custody => {
        self.custody = Some(custody)
        if owner
          is (ActiveRequest(_, _, _, _, retain)
          | CapturedRequest(_, retain)
          | SourceFreeRequest(_, retain)) {
          retain(GeneratedTerminalContent(custody))
        }
      },
    ),
  )
  if owner is BorrowRequest(_, _, _) {
    // The confirmed reference keeps its original proof after the writer
    // returns. A failed return keeps that same child for cleanup.
    match custody.retry_cleanup() {
      Ok(true) => ()
      Ok(false) =>
        return owner.require_content(Err(TerminalContentStore(CleanupPending)))
      Err(issue) =>
        return owner.require_content(Err(TerminalContentStore(issue)))
    }
    if !publisher.current() || !available() {
      return owner.require_content(Err(TerminalContentCurrent))
    }
    self.custody = None
  }
  let generation = owner.in_request(() => {
    owner.require_content(
      @local.complete_client_local_content_step(
        completion.step,
        self.compiled,
        publisher.definition,
        evidence,
        candidate,
        reference,
        available,
        self.result_limits
        .map(limits => limits.values)
        .unwrap_or(completion.limits.export_limits.values),
        256,
      ).map_err(issue => TerminalContentGeneration(issue)),
    )
  })
  if owner is BorrowRequest(_, _, _) && (!available() || !publisher.current()) {
    return owner.require_content(Err(TerminalContentCurrent))
  }
  self.generation = Some(generation)
  self.active = None
}

///|
fn bind_file_effect_content_publisher(
  original_host : NativeLocalHostConnection,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  policy : NativeLocalRunPolicyBinding,
  first : NativeLocalEffectCompilation,
) -> NativeLocalPublisherBinding raise Error {
  let (principal, connection) = policy.subjects()
  match
    original_host.bind_original_run_publisher(
      operation,
      principal,
      connection,
      first.request,
      first.definition,
      policy.run_installation_name(),
      store,
      sdk_policy=policy.sdk_publication_store().map(_ => policy),
    ) {
    Ok(value) => value
    Err(issue) => raise FileEffectPublisherUnavailable(issue)
  }
}

///|
fn[ScopeIssue] NativeLocalScheduledContent::driver(
  self : Self,
  journal : NativeLocalJournalCapture,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  publisher : () -> NativeLocalPublisherBinding raise Error,
  original : () -> NativeFileEffectContentInput raise Error,
  current : () -> Bool,
  report : (Error) -> Unit,
) -> @local.LocalScheduledModelDriver {
  (task, steps) => {
    if task != self.task {
      return None
    }
    Some(quantum => {
      let advanced = ports.with_request(journal, () => (steps.advance)(quantum)) catch {
        issue => {
          report(issue)
          return Err(@local.Fenced)
        }
      }
      advanced
      .map_err(issue => @local.Driver(issue))
      .bind(progress => {
        scheduled_content_progress(progress, () => {
          try {
            self.finish_generation(
              publisher(),
              BorrowRequest(journal, ports, original()),
              current,
            )
            Ok(())
          } catch {
            issue => {
              report(issue)
              Err(@local.Fenced)
            }
          }
        })
      })
    })
  }
}

///|
/// Lend the existing task scheduler the Content settlement on its same Task.
/// Compute quotes and polls in the original Request. Store I/O runs after the
/// task returned that Request to its existing Read owner.
async fn[ScopeIssue] NativeLocalFileEffectWork::execute_direct_effect_capture(
  self : Self,
  journal : NativeLocalJournalCapture,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  policy : NativeLocalRunPolicyBinding,
  run : @local.ClientInstalledManagedRun,
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  captured : @strategy.CapturedEffectRunDAG,
  receive_lookup : (Int32, @strategy.CapturedManagedRelationRead) -> (async () -> Unit raise Error)?,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  current : () -> Bool,
  sources_current : () -> Bool,
) -> @local.LocalValuesExecution raise Error {
  let unavailable = NativeLocalDirectFileEffectIssue::Evidence(Coverage)
  let mut failure : Error? = None
  let in_request = fn(action : () -> Unit) {
    try {
      ports.with_request(journal, () => action())
      true
    } catch {
      issue => {
        failure = Some(issue)
        false
      }
    }
  }
  let driver = self.store_content.map(content => {
    content.driver(
      journal,
      ports,
      () => {
        guard journal.opening is JournalAcquired(original_host) else {
          raise unavailable
        }
        bind_file_effect_content_publisher(
          original_host,
          operation,
          store,
          policy,
          self.first,
        )
      },
      () => {
        guard self.direct_sources is Some(direct) else { raise unavailable }
        Acquired(direct)
      },
      sources_current,
      issue => failure = Some(issue),
    )
  })
  let execution_current = () => {
    current() &&
    (ports.execution_current)() &&
    self.direct_sources
    .map(evidence => {
      evidence.captures.all(@execution_query.captured_source_available)
    })
    .unwrap_or(true) &&
    @local.check_installed_effect_managed_run(
      run,
      self._retained_prepared,
      self.first.request,
    )
    is Ok(_) &&
    @host.client_effect_run_start_current(
      self.first.allowed,
      self.first.definition,
      (ports.clock)(),
    )
  }
  let captured_run = @strategy.captured_effect_run_dag(captured)
  if self.result_inputs is Some(_) {
    raise NativeLocalDirectFileEffectIssue::Execution(Fenced)
  }
  match NativeTaskResultInputs::new(captured_run) {
    Ok(inputs) => self.result_inputs = inputs
    Err(issue) => raise NativeLocalDirectFileEffectIssue::Execution(issue)
  }
  let tasks = match
    @local.open_retained_effect_local_tasks_guarded(
      host,
      captured,
      256,
      100000,
      execution_current,
      acquire_input=(task, borrow_managed) => {
        receive_lookup(task, borrow_managed).map(receive => {
          async fn() noraise {
            receive() catch {
              issue => {
                failure = Some(issue)
                return Err(@local.Compute(issue))
              }
            }
            Ok(())
          }
        })
      },
      prepare_task=self.result_inputs.map(inputs => {
        (task, selected) => {
          if !inputs.receives(task) {
            return Ok(())
          }
          guard @local.effect_model_dependency_funding(
              run,
              self._retained_plan,
              self.first.request,
            )
            is Ok(backing) else {
            return Err(@local.UnsupportedGraph)
          }
          inputs.stage(
            captured_run,
            run,
            self.first.request,
            task,
            selected,
            256,
            100000,
            backing,
            () => execution_current() && sources_current(),
          )
        }
      }),
      cleanup_ready=self.result_inputs.map(inputs => {
        () => {
          if !inputs.close() {
            return false
          }
          self.result_inputs = None
          true
        }
      }),
      scheduled_model=driver,
    ) {
    Ok(value) => value
    Err(issue) => {
      self.suffix_failure = Some(issue)
      raise NativeLocalDirectFileEffectIssue::Execution(
        @local.local_values_execution_failure_issue(issue),
      )
    }
  }
  let (task_turn, boundary_turn) = file_effect_task_request_turns(
    task => {
      self.store_content.map(content => task == content.task).unwrap_or(false)
    },
    in_request,
  )
  let outcome : Result[
    (@local.LocalValuesExecution, Array[(Int32, Double)]),
    (@local.LocalValuesExecutionFailure, Unit?),
  ] = @local.drive_scheduled_local_tasks(
    tasks,
    _ => if current() { Ok(()) } else { Err(()) },
    () => 0.0,
    () => current(),
    with_task_turn=Some(task_turn),
    with_task_boundary_turn=Some((task, advance) => {
      let mut admitted = false
      boundary_turn(task, () => {
        admitted = sources_current()
        if admitted {
          advance()
        }
      }) &&
      admitted
    }),
  )
  let execution = match outcome {
    Ok((value, _)) => value
    Err((issue, _)) => {
      self.suffix_failure = Some(issue)
      if failure is Some(cause) {
        raise cause
      }
      raise NativeLocalDirectFileEffectIssue::Execution(
        @local.local_values_execution_failure_issue(issue),
      )
    }
  }
  self.suffix = Some(execution)
  guard self.store_content is Some(content) else { return execution }
  ports.with_request(journal, () => {
    guard content.generation is Some(generation) &&
      self.direct_sources is Some(direct) &&
      direct._retained_values_publication is None else {
      raise unavailable
    }
    let first = self.first
    let limits = native_checkpoint_limits()
    let published = match
      @host.issue_client_effect_content_invocation_original(
        first.materials.compilation,
        content.compiled,
        first.definition,
        generation,
        limits.max_wire_bytes,
        limits.max_nodes,
        limits.max_depth,
      ) {
      Ok(value) => value
      Err(issue) =>
        raise NativeLocalDirectFileEffectIssue::Evidence(
          Invocation(PublicationInvocation(issue)),
        )
    }
    match
      @local.bind_installed_effect_original_invocation(
        run,
        self._retained_prepared,
        first.request,
        self._retained_plan,
        first.bound,
        captured,
        first.materials.compilation,
        @host.client_effect_allowed_run_admission(first.allowed),
        first.definition,
        published,
      ) {
      Ok(_) =>
        match @host.client_effect_invocation_direct_sources(published) {
          Some(publication) => direct._retained_publication = Some(publication)
          None => direct._retained_values_publication = Some(published)
        }
      Err(issue) =>
        raise NativeLocalDirectFileEffectIssue::Evidence(Invocation(issue))
    }
  })
  execution
}
