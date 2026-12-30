///|
/// The original Effect Work keeps the encoder's physical holding and its
/// checked generation until the Preview and captured Run return their borrows.
pub struct NativeFileEffectContent {
  compiled : @host.ClientCompiledRun
  task : Int32
  mut active : (
    @local.ClientLocalContentStep,
    @local.ClientSerializationWorkspaceLimits,
  )?
  mut custody : @publication_store.CapturedContentCustody?
  mut generation : @host.ClientSerializationGeneration?
}

///|
fn NativeFileEffectContent::new(
  compiled : @host.ClientCompiledRun,
  task : Int32,
) -> Self {
  { compiled, task, active: None, custody: None, generation: None, }
}

///|
fn NativeFileEffectContent::retain_step(
  self : Self,
  step : @local.ClientLocalContentStep,
  limits : @local.ClientSerializationWorkspaceLimits,
) -> Bool {
  guard self.active is None && self.generation is None else { return false }
  self.active = Some((step, limits))
  true
}

///|
priv enum NativeFileEffectContentInput {
  Acquired(NativeLocalFileEffectEvidence)
  Model(
    NativeClientMockModelWork,
    @local.ClientInstalledManagedRun,
    @local.ClientInstalledEffectManagedPlan,
  )
}

///|
fn[ScopeIssue] NativeFileEffectContent::complete_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  publisher : NativeLocalPublisherBinding,
  original : NativeFileEffectContentInput,
  current : () -> Bool,
) -> Unit raise Error {
  let unavailable = NativeLocalDirectFileEffectIssue::Evidence(Coverage)
  guard self.active is Some((step, limits)) &&
    self.custody is None &&
    self.generation is None &&
    current() &&
    publisher.current() &&
    @local.client_local_content_generation_input(step)
    is Some((input, receipt, encoder)) &&
    @local.client_local_content_generated_backing(step) is Some(backing) else {
    raise unavailable
  }
  let ref_limits = native_content_workspace_reference_limits(limits)
  let (generation_input, candidate, holding) = ports.with_request(journal, () => {
    let bound = match original {
      Acquired(evidence) =>
        @host.bind_client_effect_content_input(
          self.compiled,
          evidence.content_inputs,
          input,
          receipt,
          limits.contract_bytes,
          limits.contract_nodes,
          limits.contract_depth,
        )
      Model(work, _, _) => {
        guard work.effect_model_output is Some(output) &&
          physical_equal(work.compiled, self.compiled) &&
          physical_equal(work.definition, publisher.definition) &&
          physical_equal(work.request, publisher.request) else {
          raise unavailable
        }
        @infer.bind_original_model_serialization_input(
          output,
          work.compiled,
          work.definition,
          work.graph,
          input,
          receipt,
          limits.contract_bytes,
          limits.contract_nodes,
          limits.contract_depth,
        )
      }
    }
    guard bound is Ok(generation_input) &&
      publisher.generated_content_reference_selection(
        self.compiled,
        encoder,
        ref_limits,
      )
      is Ok((candidate, holding, inventory)) else {
      raise unavailable
    }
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
      raise unavailable
    }
    match original {
      Acquired(evidence) => evidence.grow(capacity)
      Model(work, run, plan) =>
        match
          @local.reserve_effect_unit_publication_capacity(
            run,
            plan,
            work.request,
            capacity,
          ) {
          Ok(_) => ()
          Err(issue) =>
            raise NativeLocalDirectFileEffectIssue::Evidence(Installed(issue))
        }
    }
    (generation_input, candidate, holding)
  })
  guard current() &&
    publisher.current() &&
    publisher.store.prepare_generated_content_custody(candidate, holding)
    is Ok(custody) else {
    raise unavailable
  }
  self.custody = Some(custody)
  // This availability callback also guards the checked Result inside the
  // Request, when its parent Read is suspended. Check the publisher on the
  // actual Read before issuing the reference and again after returning.
  guard current() &&
    publisher.current() &&
    custody.persist_generated_backing(backing) is Ok(_) &&
    publisher.current() &&
    confirm_native_generated_content_reference(
      candidate, custody, ref_limits, current,
    )
    is Ok((reference, reference_current)) &&
    custody.retry_cleanup() is Ok(true) &&
    publisher.current() &&
    reference_current() else {
    raise unavailable
  }
  // The verified holding can still supply its reference after its physical
  // child returns. Keep that proof without lending a live Store child to the
  // subsequent Request.
  self.custody = None
  let generation = ports.with_request(journal, () => {
    guard @local.complete_client_local_content_step(
        step,
        self.compiled,
        publisher.definition,
        generation_input,
        candidate,
        reference,
        reference_current,
        limits.export_limits.values,
        256,
      )
      is Ok(generation) else {
      raise unavailable
    }
    generation
  })
  guard reference_current() && publisher.current() else { raise unavailable }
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
fn[ScopeIssue] NativeFileEffectContent::driver(
  self : Self,
  journal : NativeLocalJournalCapture,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  publisher : () -> NativeLocalPublisherBinding raise Error,
  original : NativeFileEffectContentInput,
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
        if progress.complete {
          return Ok(@local.ModelComplete)
        }
        if progress.settlement is Some(1) {
          return Ok(
            @local.ModelAwaitPhysical(() => {
              try {
                self.complete_in_original_read(
                  journal,
                  ports,
                  publisher(),
                  original,
                  current,
                )
                Ok(())
              } catch {
                issue => {
                  report(issue)
                  Err(@local.Fenced)
                }
              }
            }),
          )
        }
        if progress.waiting ||
          progress.await_io ||
          progress.settlement is Some(_) {
          Err(@local.UnsupportedGraph)
        } else {
          Ok(@local.ModelYield)
        }
      })
    })
  }
}

///|
/// Lend the existing task scheduler the Content settlement on its same Task.
/// Compute quotes and polls in the original Request. Store I/O runs after the
/// task returned that Request to its existing Read owner.
async fn[ScopeIssue] NativeLocalFileEffectWork::execute_store_content_capture(
  self : Self,
  content : NativeFileEffectContent,
  journal : NativeLocalJournalCapture,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  policy : NativeLocalRunPolicyBinding,
  run : @local.ClientInstalledManagedRun,
  host : @builtin.ConfiguredComputeHost[@strategy.RunIssue],
  captured : @strategy.CapturedEffectRunDAG,
  direct : NativeLocalFileEffectEvidence,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  current : () -> Bool,
) -> @local.LocalValuesExecution raise Error {
  let unavailable = NativeLocalDirectFileEffectIssue::Evidence(Coverage)
  guard journal.opening is JournalAcquired(original_host) &&
    self.store_content is Some(selected) &&
    physical_equal(selected, content) else {
    raise unavailable
  }
  let publisher = bind_file_effect_content_publisher(
    original_host,
    operation,
    store,
    policy,
    self.first,
  )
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
  let driver = content.driver(
    journal,
    ports,
    () => publisher,
    Acquired(direct),
    current,
    issue => failure = Some(issue),
  )
  let execution_current = () => {
    (ports.execution_current)() &&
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
  let tasks = match
    @local.open_retained_effect_local_tasks_guarded(
      host,
      captured,
      256,
      100000,
      execution_current,
      scheduled_model=Some(driver),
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
    task => task == content.task,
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
    with_task_boundary_turn=Some(boundary_turn),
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
  ports.with_request(journal, () => {
    guard content.generation is Some(generation) &&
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
