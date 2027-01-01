///|
/// Caller-owned handles remain available for the original cleanup operation.
pub(all) enum NativeLocalValuesPublicationStage {
  BoundPublisher(NativeLocalPublisherBinding)
  ResultContexts(
    Array[@native_publication.NativeCapturedResultPublicationContext],
  )
  BusinessEntered(Bool)
  RetainedService(@native_publication.NativeRunPublicationService)
  PreparedSave(@native_publication.NativePreparedCapturedRunPublication)
  CommitEntered
  CommitObserved(@native_publication.NativeLocalPublicationAcknowledgement)
  ObservedReceipt(NativeLocalObservedRunState)
  ObservedCapacityFailure(NativeClientSavedRunState)
  GeneratedTerminalContent(@publication_store.CapturedContentCustody)
  AbandonedTerminalContent
}

///|
pub(all) enum NativeLocalValuesExecutionPublicationIssue {
  Generation(NativeLocalPublisherBindingIssue)
  BusinessEntry(NativeLocalStoreOperationIssue)
  BusinessReturn(NativeLocalStoreOperationIssue)
  Preparation(NativeOriginalValuesPublicationPreparationIssue)
  ValuesWork(NativeClientValuesWorkIssue?)
  ReturnedWorkStopPending
  ConfirmedIndexOnly
  CancelUnconfirmed
  Commit(@native_publication.NativeRunPublicationIssue)
  CancelledTerminal(NativeLocalAdoptionIssue)
  TerminalMissing
  TerminalContent(NativeTerminalContentIssue)
  SourceGeometry
  SourceWork(NativeClientSourceWorkIssue)
  SourceSave(NativeLocalSourceSavePreparationIssue)
  TerminalObservation(NativeLocalObservedRunStateIssue)
  TerminalRetention(NativeLocalAdoptionIssue)
}

///|
priv enum NativePreparedPureInput[E] {
  PreparedValues(
    NativeLocalValuesWorkInputs[E],
    Array[@native_publication.NativeCapturedResultPublicationContext],
  )
  PreparedFiles(
    NativeLocalFileWorkInputs[E],
    NativeClientRelationFileWorkEntry,
    Array[String],
  )
}

///|
priv enum NativeLocalPureSave {
  PureReady(
    @native_publication.NativePreparedCapturedRunPublication,
    NativeAtomicValuesTerminal,
    Int32,
  )
  CancelledBeforeStart
  CancelledSave
  PureRefused(NativeLocalValuesExecutionPublicationIssue)
}

///|
priv enum NativePureStop {
  StoppedSource(
    NativeLocalFailedSourceWork,
    Result[Unit, @local.ClientInstalledManagedRunIssue],
    Bool,
  )
  StoppedExecution(
    NativeClientWorkFirstStart,
    NativeLocalValuesTerminalFailure,
    String?,
  )
  DebugStop(NativeClientWorkFirstStart, @host.ClientDebugPark, Bool)
  PendingCarrier(NativeClientWorkFirstStart, NativeClientValuesWorkFailure)
}

///|
/// The checked inputs supply different physical Work. They borrow one
/// publication attempt and return their original handles to this owner.
priv struct NativePurePublication {
  journal : NativeLocalJournalCapture
  host : NativeLocalHostConnection
  run : NativeLocalValuesRunDefinition
  selection : NativeLocalValuesRunSelection
  operation : NativeLocalStoreOperation
  store : @publication_store.Store
  publisher : NativeLocalPublisherBinding
  authoring : @publication.RunEvidenceValue
  now : () -> String
  retain : (NativeLocalValuesPublicationStage) -> Unit
  intent : @native_publication.NativeRunPublicationIntent
  occurrence : @native_publication.NativeRunPublicationOccurrence
  mut stopped : NativePureStop?
  custody : Ref[@publication_store.CapturedContentCustody?]
  mut credentials : Array[@credential_resource.NativeReturnedSourceReadGrant]
}

///|
/// One Business scope, one original publication and one terminal Write.
/// The input owner supplies the physical Work and its return evidence.
async fn[E] NativeLocalJournalCapture::publish_original_local_pure(
  self : Self,
  host : NativeLocalHostConnection,
  policy : NativeLocalRunPolicyBinding,
  prepared : @host.PreparedClientProgram,
  run : NativeLocalValuesRunDefinition,
  selection : NativeLocalValuesRunSelection,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  publisher : NativeLocalPublisherBinding,
  input : NativeLocalPureInput[E],
  authoring : () -> Result[@publication.RunEvidenceValue, E],
  now : () -> String,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
  refuse : (NativeLocalValuesExecutionPublicationIssue) -> E,
  yield_turn~ : (async () -> Bool noraise)?,
  observe_values_failure~ : ((String) -> Unit)?,
) -> Result[(NativeClientSavedRunState, E?), E] noraise {
  let { compiled, definition, retention, } = run
  let { result_payload_bytes, attempt, request, .. } = selection
  let reference = selection.original.reference
  let physical = match input {
    Values(values) => {
      let contexts = match
        publisher.original_values_result_contexts(
          compiled,
          retention,
          values.result_policy_cid,
          [],
          result_payload_bytes,
        ) {
        Ok(value) => value
        Err(issue) => return Err(refuse(Generation(issue)))
      }
      retain(ResultContexts(contexts))
      let evidence = match authoring() {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      (PreparedValues(values, contexts), evidence)
    }
    File(file, delegation) => {
      let evidence = match authoring() {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      let (entry, generations) = match (file.prepare)(run, publisher) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      if delegation is Some(original) &&
        !entry.bind_row_source_delegation(original) {
        return Err(refuse(SourceGeometry))
      }
      (PreparedFiles(file, entry, generations), evidence)
    }
  }
  let (physical, authoring) = physical
  let (intent, occurrence) = match
    publisher.original_values_publication_intent(attempt, now()) {
    Ok(value) => value
    Err(issue) => return Err(refuse(Generation(issue)))
  }
  retain(BusinessEntered(true))
  if operation.enter_business_from_original_read() is Err(issue) {
    return Err(refuse(BusinessEntry(issue)))
  }
  let publication : NativePurePublication = {
    journal: self,
    host,
    run,
    selection,
    operation,
    store,
    publisher,
    authoring,
    now,
    retain,
    intent,
    occurrence,
    stopped: None,
    custody: Ref(None),
    credentials: [],
  }
  let saved = match physical {
    PreparedValues(input, contexts) =>
      publication.stage_values(
        input,
        contexts,
        policy,
        prepared,
        yield_turn,
        observe_values_failure is Some(_),
      )
    PreparedFiles(file, entry, generations) =>
      Ok(publication.stage_acquired(file, entry, generations))
  }
  // Only this original Business return allows a terminal Write. Preserve the
  // primary refusal if the return itself failed, leaving ownership intact.
  let returned = return_original_publication_to_read(Some(operation), retain)
  let saved = match saved {
    Err(issue) => return Err(issue)
    Ok(value) => value
  }
  if returned is Err(issue) {
    return match saved {
      PureRefused(primary) if !primary.cancelled_save() &&
        !(primary is ReturnedWorkStopPending) => Err(refuse(primary))
      _ => Err(refuse(issue))
    }
  }
  match saved {
    PureReady(pending, terminal, evidence_entries) =>
      self
      .finish_original_local_publication(
        publisher,
        reference,
        compiled,
        pending,
        Atomic(terminal),
        evidence_entries,
        retain,
        terminal_content=publication.custody.val,
      )
      .map(value => (value, None))
      .map_err(refuse)
    CancelledBeforeStart => {
      let (principal, connection) = policy.subjects()
      let authority = self
        .admit_run_read_in_original_read(principal, connection)
        .map_err(issue => {
          refuse(
            match issue {
              RunReadUnavailable => CancelUnconfirmed
              RunReadDenied => CancelledTerminal(Journal(AuthorizationDenied))
              RunReadScope(issue) => CancelledTerminal(issue)
            },
          )
        })
      authority.bind(read => {
        let original : NativeClientOriginalRunSelection = {
          selected_rows: None,
          reference,
          request,
          definition,
          scope: publisher.authority.scope,
        }
        match
          self.restore_status_original_in_original_read(
            read,
            original,
            @env.now().to_double(),
          ) {
          Ok(Ok(state)) => Ok((state, None))
          Ok(Err(Journal(issue))) =>
            Err(refuse(CancelledTerminal(Journal(issue))))
          Ok(Err(_)) => Err(refuse(CancelUnconfirmed))
          Err(issue) => Err(refuse(CancelledTerminal(issue)))
        }
      })
    }
    PureRefused(issue) if publication.stopped is Some(stopped) =>
      self
      .finish_closed_original_pure_in_original_read(
        operation, stopped, publisher, reference, compiled, now, issue, observe_values_failure,
      )
      .map(pair => (pair.0, pair.1.map(refuse)))
      .map_err(refuse)
    PureRefused(issue) if !issue.cancelled_save() => Err(refuse(issue))
    CancelledSave | PureRefused(_) =>
      self
      .finish_original_pure_cancelled(
        publisher,
        reference,
        compiled,
        terminal_content=publication.custody.val,
        retain~,
        returned_source_credentials=publication.credentials,
      )
      .map(value => (value, None))
      .map_err(refuse)
  }
}

///|
async fn[E] NativePurePublication::stage_values(
  self : Self,
  input : NativeLocalValuesWorkInputs[E],
  contexts : Array[@native_publication.NativeCapturedResultPublicationContext],
  policy : NativeLocalRunPolicyBinding,
  prepared : @host.PreparedClientProgram,
  yield_turn : (async () -> Bool noraise)?,
  diagnostics : Bool,
) -> Result[NativeLocalPureSave, E] noraise {
  let {
    host,
    run,
    selection,
    operation,
    store,
    publisher,
    authoring,
    now,
    retain,
    intent,
    occurrence,
    ..
  } = self
  let { compiled, definition, .. } = run
  let { result_payload_bytes, request, .. } = selection
  let reference = selection.original.reference
  let cancelled_at_turn = Ref(false)
  let debug_stop = () => {
    policy.debug_resume.bind(debug => debug.session.stop_reason)
  }
  // The combined Store lends its original Read to control operations while
  // the Values scheduler is waiting. Fence the next advance on a committed stop.
  let cooperative_turn = if store.uses_combined_publication() {
    yield_turn
  } else {
    None
  }
  let run_observation = self.journal.installed_run_observation()
  let observe_task = run_observation.map(observer => {
    let key = publisher.observation_key()
    (ordinal, duration) => {
      let fact = match duration {
        None => ObservedTaskStart(ordinal)
        Some(elapsed) => ObservedTaskCompletion(ordinal, elapsed)
      }
      (observer.emit)(key, fact)
    }
  })
  let managed = match (input.borrow_managed)() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard input.requirements is Some(requirements) else {
    return Ok(PureRefused(ValuesWork(None)))
  }
  let (principal, connection) = policy.subjects()
  let opened = host.open_original_values_work(
    operation,
    principal,
    connection,
    request,
    prepared,
    compiled,
    definition,
    input.installed_contracts,
    input.values_body,
    input.fragment_body,
    input.ordered_body,
    requirements,
    content=None,
    managed~,
    publisher=Some(publisher),
    debug_start=policy.debug_resume.map(requested => {
      live: None,
      policy,
      requested,
      result_policy_cid: input.result_policy_cid,
      retain: input.retain_work,
    }),
    decision_store=Some(store),
    observe_task~,
    schedule_clock=match run_observation {
      Some(observer) => observer.now
      None => () => 0.0
    },
    yield_turn=async fn() noraise {
      match cooperative_turn {
        None => true
        Some(turn) => {
          let (proceed, stop_requested) = operation.with_original_run_control(
            publisher.namespace_id,
            publisher.authority.scope,
            @publication.publication_contract_identity(definition),
            turn,
          )
          cancelled_at_turn.val = stop_requested
          proceed && !stop_requested
        }
      }
    },
  )
  guard opened is Some(opened) else { return Ok(PureRefused(ValuesWork(None))) }
  let work = match opened {
    Ok(value) => {
      (input.retain_work)(opened)
      value
    }
    Err(issue) if issue.issue is Start(CancelledBeforeStart) && issue.close() =>
      return Ok(CancelledBeforeStart)
    Err(issue) if cancelled_at_turn.val &&
      issue.issue is Execution(Fenced) &&
      issue.close() => return Ok(CancelledSave)
    Err(issue) => {
      // A stop reason alone is not confirmation. Retain the exact
      // parked generation only after the original driver returns cleanup.
      if issue.issue is Execution(Fenced) &&
        debug_stop() is Some(reason) &&
        issue.close() {
        match reason {
          ClosedWhilePaused(start, park) =>
            self.stopped = Some(DebugStop(start, park, true))
          ExpiredWhilePaused(start, park) =>
            self.stopped = Some(DebugStop(start, park, false))
          CancelledByControl => return Ok(CancelledSave)
        }
        return Ok(PureRefused(ValuesWork(Some(issue.issue))))
      }
      if issue.carrier_start is Some(start) {
        (input.retain_work)(opened)
        self.stopped = Some(PendingCarrier(start, issue))
      } else if issue.failed_start is Some(FirstValuesStart(start)) {
        let reason = confirmed_values_work_diagnostic(issue.issue)
        if issue.close() {
          self.stopped = Some(
            StoppedExecution(
              start,
              reason,
              if diagnostics {
                original_values_budget_event(issue, publisher, start)
              } else {
                None
              },
            ),
          )
        } else {
          (input.retain_work)(opened)
          if self.journal.defer_returned_work_failure(
              operation,
              FirstValuesStart(start),
              publisher,
              reference,
              @host.client_compiled_run_result_names(compiled),
              None,
              ValuesRefusal(reason),
              now,
              Some(state => retain(ObservedCapacityFailure(state))),
              [],
            ) {
            return Ok(PureRefused(ReturnedWorkStopPending))
          }
        }
      } else {
        (input.retain_work)(opened)
      }
      return Ok(
        PureRefused(
          ValuesWork(Some(native_client_values_work_failure_issue(issue))),
        ),
      )
    }
  }
  match
    work.prepare_original_values_publication(
      publisher,
      reference,
      contexts,
      authoring,
      intent,
      occurrence,
      result_payload_bytes.to_int(),
      retain_service=Some(service => retain(RetainedService(service))),
    ) {
    Ok((pending, terminal, evidence_entries)) => {
      retain(PreparedSave(pending))
      Ok(PureReady(pending, terminal, evidence_entries))
    }
    Err(issue) => {
      let primary = NativeLocalValuesExecutionPublicationIssue::Preparation(
        issue,
      )
      if primary.pending_writer() && work.start is FirstValuesStart(start) {
        // The original writer can still have a partial payload. Close
        // returns it and its Work before reopening this terminal Read.
        operation.receiver.run_stop_after_return = Some(() => {
          self.journal
          .with_original_read(_ => {
            self.journal.finish_returned_run_in_original_read(
              FirstValuesStart(start),
              publisher,
              reference,
              compiled,
              now(),
              outcome=ConfirmedWorkFailure,
              returned_models=None,
              returned_source_credentials=[],
            )
          })
          .bind(result => result)
        })
      } else if original_publication_capacity_failure(primary) is Some(failure) &&
        work.start is FirstValuesStart(start) &&
        work.close() {
        self.stopped = Some(StoppedExecution(start, failure, None))
      }
      Ok(PureRefused(primary))
    }
  }
}

///|
async fn[E] NativePurePublication::stage_acquired(
  self : Self,
  file : NativeLocalFileWorkInputs[E],
  entry : NativeClientRelationFileWorkEntry,
  generations : Array[String],
) -> NativeLocalPureSave noraise {
  let {
    host,
    run,
    selection,
    operation,
    store,
    publisher,
    authoring,
    now,
    retain,
    intent,
    occurrence,
    custody,
    ..
  } = self
  let reference = selection.original.reference
  let original = file.original
  let normalization = file.normalization
  let yield_turn = file.yield_turn
  let terminal = publisher.atomic_values_terminal(reference)
  let (acquired, stop_requested) = operation.with_original_run_control(
    publisher.namespace_id,
    publisher.authority.scope,
    @publication.publication_contract_identity(run.definition),
    () => {
      let opened = host.open_original_managed_relation_files_source_work(
        operation,
        entry,
        selection.attempt,
        16,
        100000,
        now,
        scheduled_content=original.model_content.map(content => {
          (
            content,
            stage => {
              if stage is GeneratedTerminalContent(value) {
                custody.val = Some(value)
              }
              retain(stage)
            },
          )
        }),
        decision_store=Some(store),
        keyed_publisher=Some(publisher),
        project_file_site=original.project_site,
        yield_turn~,
        select_placed=original.select_placed_task(publisher, intent, occurrence),
        compute_engine=original.compute,
      )
      let mut stopped_source = match opened {
        Ok(_) => None
        Err(failure) => {
          let stopped = failure.take_closed_acquisition()
          original.retain_source_failure(
            operation,
            failure,
            publisher,
            reference,
            run.compiled,
            now,
            retain,
            model_reads=None,
            returned_models=None,
          )
          stopped
        }
      }
      if stopped_source is None {
        original.retain_work(opened)
      }
      let saved = opened
        .map_err(failure => SourceWork(failure.issue()))
        .bind(work => {
          guard selection.result_payload_bytes > 0L &&
            selection.result_payload_bytes <= 2147483647L &&
            work.publication_limits(selection.result_payload_bytes.to_int())
            is Some((_, limits)) &&
            work.publication_entry_limits() is Some((_, evidence_entries)) else {
            return Err(SourceGeometry)
          }
          work
          .prepare_original_local_file_publication(
            publisher,
            normalization,
            run,
            generations,
            selection.result_payload_bytes,
            authoring,
            intent,
            occurrence,
            limits,
            retain,
            terminal=Some(terminal),
          )
          .map(value => {
            terminal.observe_source_return(
              work,
              work.retire_sealed_file_execution(),
            )
            (value, evidence_entries)
          })
        })
      if saved is Err(issue) &&
        opened is Ok(work) &&
        work.start is FirstValuesStart(start) {
        let start_fenced = work.access.base.primary
          is Some(Start(NeedsOriginalReconciliation))
        let capacity_failure = original_publication_capacity_failure(issue)
        let needs_return = capacity_failure is Some(_) ||
          start_fenced ||
          issue.pending_writer()
        let managed = match work.access.source {
          ManagedRelationFiles(owner, _, _) if work.placed_execution =>
            Some(owner)
          ManagedRelationFiles(owner, _, _)
          | ManagedWholeRelationFiles(owner, _, _) if needs_return =>
            Some(owner)
          _ => None
        }
        if managed is Some(managed) {
          let source : NativeLocalFailedSourceWork = {
            start: FirstValuesStart(start),
            managed,
            exit: ReturnedSourceFailure(
              ConfirmedWorkFailure,
              None,
              capacity_failure,
            ),
            placed: work.placed_execution,
            returned_source_credentials: work.returned_source_credentials,
          }
          if (start_fenced || capacity_failure is Some(_)) &&
            !work.placed_execution &&
            custody.val is None &&
            work.close() {
            original.work = None
            stopped_source = Some(source)
          } else {
            original.acquisition_failure = Some(
              operation.defer_late_source_failure(
                source,
                publisher,
                selection.original.reference,
                run.compiled,
                now,
                model_reads=None,
                returned_models=None,
                observe_capacity_failure=capacity_failure.map(_ => {
                  state => retain(ObservedCapacityFailure(state))
                }),
              ),
            )
          }
        }
      }

      (saved, stopped_source)
    },
    stop=file.stop,
  )
  self.credentials = terminal.returned_source_credentials
  let (saved, source) = acquired
  if source is Some(source) {
    self.stopped = Some(
      StoppedSource(
        source,
        @local.retire_installed_managed_run(source.managed),
        stop_requested,
      ),
    )
  }
  match saved {
    Ok((pending, entries)) => PureReady(pending, terminal, entries)
    Err(_) if self.stopped is None &&
      original.acquisition_failure
      is Some(
        {
          source: {
            exit: ReturnedSourceFailure(ConfirmedWorkFailure, _, _),
            ..
          },
          ..
        },
      ) => PureRefused(ReturnedWorkStopPending)
    Err(issue) => PureRefused(issue)
  }
}

///|
// Only the captured writer knows whether it returned a partial payload.
// Keep that distinction for cancellation, late cleanup and capacity refusal.
fn NativeLocalValuesExecutionPublicationIssue::captured_preparation(
  self : Self,
) -> @native_publication.NativeCapturedRunPublicationPreparationIssue? {
  match self {
    Preparation(Prepare(Publication(original)))
    | SourceSave(Prepare(CapturedPublication(original)))
    | SourceWork(ModelContent(TerminalContentPublication(original)))
    | TerminalContent(TerminalContentPublication(original)) => Some(original)
    _ => None
  }
}

///|
fn NativeLocalValuesExecutionPublicationIssue::pending_writer(
  self : Self,
) -> Bool {
  self.captured_preparation() is Some(PrepareCleanup(_, failures)) &&
  failures.any(failure => failure.return_writer is Some(_))
}

///|
fn NativeLocalValuesExecutionPublicationIssue::cancelled_save(
  self : Self,
) -> Bool {
  self.captured_preparation() is Some(Prepare(Output(_, SaveCancelled)))
}

///|
fn NativeLocalValuesExecutionPublicationIssue::confirmed_constructor_issue(
  self : Self,
) -> @local.ClientClosedValuesPreparationIssue? {
  match self {
    Preparation(Prepare(Preparation(issue)))
    | SourceSave(
      Prepare(Work(Preparation(issue) | LocalExport(Preparation(issue)))),
    ) => Some(issue)
    _ =>
      match self.captured_preparation() {
        Some(
          Prepare(Output(_, Preparation(issue)) | Assembly(Preparation(issue))),
        ) => Some(issue)
        _ => None
      }
  }
}

///|
fn original_publication_capacity_failure(
  issue : NativeLocalValuesExecutionPublicationIssue,
) -> NativeLocalValuesTerminalFailure? {
  let issue : NativeLocalValuesExecutionPublicationIssue = match issue {
    SourceWork(ModelContent(content)) => TerminalContent(content)
    _ => issue
  }
  match issue {
    Commit(issue) if issue.confirmed_storage_capacity_refusal() =>
      return Some(ResultStoreCapacityExceeded)
    TerminalContent(TerminalContentWorkspaceRefusal(issue)) =>
      return Some(original_values_terminal_failure(Execution(Driver(issue))))
    TerminalContent(
      TerminalContentPlan(
        Ledger(ExecutionLimit)
        | Resource(Resource(ExecutionLimit)),
      ),
    ) =>
      return Some(
        ValuesCapacityExceeded(
          "Serializing the completed input exceeded the Run's execution_bytes limit",
        ),
      )
    TerminalContent(
      TerminalContentPlan(
        Ledger(RetentionLimit)
        | Resource(Resource(RetentionLimit)),
      ),
    ) =>
      return Some(
        ValuesCapacityExceeded(
          "Serializing the completed input exceeded the Run's retained_bytes limit",
        ),
      )
    TerminalContent(
      TerminalContentStore(
        Database(CapacityExceeded)
        | Filesystem(CapacityExceeded),
      ),
    ) => return Some(ResultStoreCapacityExceeded)
    SourceWork(InstalledRun(Resource(Resource(ExecutionLimit)))) =>
      return Some(
        ValuesCapacityExceeded(
          "File publication exceeded its execution_bytes limit",
        ),
      )
    Preparation(Prepare(Work(Export(Export(Output(Admission(CaptureLimit)))))))
    | SourceSave(
      Prepare(Work(LocalExport(Export(Output(Admission(CaptureLimit)))))),
    ) =>
      return Some(
        ValuesCapacityExceeded(
          "Result publication exceeded the captured output capacity.",
        ),
      )
    _ => ()
  }
  // PrepareCleanup, uncertain ACKs and authority failures are not proof of
  // refusal. Only the original, returned preparation may settle the Run.
  if issue.confirmed_constructor_issue()
    is Some(PublicationCapacityExceeded(refusal)) {
    return @local.publication_capacity_failure(refusal).map(problem => {
      ValuesCapacityExceeded(problem.1)
    })
  }
  guard issue.captured_preparation() is Some(Prepare(primary)) else {
    return None
  }
  match primary {
    Output(_, ResultByteLimit(refusal)) =>
      Some(
        ValuesCapacityExceeded(
          "Result publication exceeded its byte limit of \{refusal.limit}; requested \{refusal.requested} with \{refusal.available} available.",
        ),
      )
    Output(_, Store(Database(CapacityExceeded) | Filesystem(CapacityExceeded))) =>
      Some(ResultStoreCapacityExceeded)
    _ => None
  }
}

///|
/// An evidence issuer can refuse because its original owner or Read was
/// lost. OutputIdentity alone cannot distinguish that from malformed output.
fn returned_model_observation_refusal(
  issue : NativeClientMockModelIssue,
) -> Bool {
  match issue {
    Model(
      Model(
        OutputIdentity
        | Authorization(_)
        | Egress(_)
        | Cancelled
        | Deadline
        | Provider(_)
        | UnknownCalls
        | Session(_)
        | CallEntryRefused
        | Ledger(
          ForeignOwner
          | ClosedHolding
          | ClosedReservation
          | ResourceParked,
        ),
      ),
    ) => false
    Model(_) | Encoding => true
    _ => false
  }
}

///|
/// Both original publishers enter here only after Business returned. Keep
/// the primary issue for the caller and leave unproved outcomes with their Work.
fn NativeLocalJournalCapture::defer_returned_model_evidence_refusal(
  self : Self,
  operation : NativeLocalStoreOperation,
  start : NativeValuesWorkStart,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  compiled : @host.ClientCompiledRun,
  models : Array[NativeClientMockModelWork],
  cause : NativeClientMockModelIssue,
  custody : @publication_store.CapturedContentCustody?,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
  returned_source_credentials : Array[
    @credential_resource.NativeReturnedSourceReadGrant,
  ],
) -> Unit {
  if returned_model_observation_refusal(cause) &&
    return_unpublished_model_content(operation, custody, retain) {
    self.defer_returned_model_result_failure(
      operation,
      start,
      publisher,
      reference,
      compiled,
      models,
      UnpublishedValues(None),
      Some(retain),
      returned_source_credentials~,
    )
    |> ignore
  }
}

///|
/// Publish the scheduled Model's original Values result using the same
/// prepared save and terminal acknowledgement as ordinary Local execution.
fn[E] NativeLocalJournalCapture::publish_completed_original_model_values(
  self : Self,
  operation : NativeLocalStoreOperation,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  run : NativeLocalValuesRunDefinition,
  work : NativeClientValuesWork,
  models : Array[NativeClientMockModelWork],
  graphs : Array[@host.ClientInferPlanGraph],
  result_policy_cid : String,
  result_payload_bytes : Int64,
  authoring : @publication.RunEvidenceValue,
  intent : @native_publication.NativeRunPublicationIntent,
  occurrence : @native_publication.NativeRunPublicationOccurrence,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
  refuse_model : (NativeClientMockModelIssue) -> E,
  refuse : (NativeLocalValuesExecutionPublicationIssue) -> E,
) -> Result[NativeClientSavedRunState, E] {
  guard models.get(0) is Some(model) else {
    return Err(refuse_model(ForeignOriginal))
  }
  guard result_payload_bytes > 0L && result_payload_bytes <= 2147483647L else {
    return Err(refuse(Preparation(Limits)))
  }
  if !operation.receiver.borrowed_read || operation.receiver.business_pending {
    if operation.enter_business_from_original_read() is Err(issue) {
      return Err(refuse(BusinessEntry(issue)))
    }
    retain(BusinessEntered(true))
  }
  let observed = model.finish_model_run_observation(
    models,
    graphs,
    generations=match
      work.terminal_content.bind(content => content.generation) {
      Some(generation) => [generation]
      None => []
    },
  )
  let inputs = observed
    .map_err(refuse_model)
    .bind(_ => {
      work
      .bind_model_publication(model)
      .map_err(issue => refuse(Preparation(Invocation(issue))))
    })
  let returned = operation
    .return_business_to_original_read()
    .map(_ => retain(BusinessEntered(false)))
    .map_err(issue => refuse(BusinessReturn(issue)))
  let inputs = match inputs.bind(value => returned.map(_ => value)) {
    Ok(value) => value
    Err(issue) => {
      if returned is Ok(_) && observed is Err(cause) {
        self.defer_returned_model_evidence_refusal(
          operation,
          work.start,
          publisher,
          reference,
          run.compiled,
          models,
          cause,
          work.terminal_content.bind(content => content.custody),
          retain,
          [],
        )
      }
      return Err(issue)
    }
  }
  let content = match
    native_model_content_result_binding(
      run.compiled,
      run.definition,
      work.terminal_content.bind(content => content.generation),
    ) {
    Ok(value) => value
    Err(issue) => return Err(refuse(SourceWork(issue)))
  }
  let generations = []
  for _ in @host.client_compiled_run_result_names(run.compiled) {
    match publisher.sample_original_generation_cid() {
      Ok(value) => generations.push(value)
      Err(issue) => return Err(refuse(Generation(issue)))
    }
  }
  let contexts = match
    original_source_result_contexts(
      run.compiled,
      run.definition,
      run.retention,
      result_policy_cid,
      inputs,
      intent,
      generations[:],
      result_payload_bytes,
      content~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(refuse(SourceSave(ResultContexts(issue))))
  }
  retain(ResultContexts(contexts))
  if operation.enter_business_from_original_read() is Err(issue) {
    return Err(refuse(BusinessEntry(issue)))
  }
  retain(BusinessEntered(true))
  self.finish_original_local_values(
    { contexts, authoring, intent, occurrence, },
    work,
    operation,
    publisher,
    reference,
    run.compiled,
    result_payload_bytes,
    retain,
    refuse,
    model,
    models,
  )
}

///|
/// Publish completed Model Work through its original terminal.
pub fn[E] NativeLocalJournalCapture::publish_completed_original_model(
  self : Self,
  operation : NativeLocalStoreOperation,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  run : NativeLocalValuesRunDefinition,
  work : NativeCompletedOriginalModelWork,
  models : Array[NativeClientMockModelWork],
  graphs : Array[@host.ClientInferPlanGraph],
  result_payload_bytes : Int64,
  authoring : @publication.RunEvidenceValue,
  intent : @native_publication.NativeRunPublicationIntent,
  occurrence : @native_publication.NativeRunPublicationOccurrence,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
  refuse_model : (NativeClientMockModelIssue) -> E,
  refuse : (NativeLocalValuesExecutionPublicationIssue) -> E,
) -> Result[NativeClientSavedRunState, E] {
  match work {
    ObservedOriginalModelRefusal(state) => Ok(state)
    UnresolvedOriginalModel => {
      guard restored_unknown_work(models) is Some(model) &&
        physical_equal(self, model.capture) else {
        return Err(refuse(TerminalMissing))
      }
      model
      .retain_restored_model_unknown(publisher, reference)
      .map_err(issue => refuse(TerminalRetention(issue)))
    }
    WaitingOriginalModel(_)
    | CompletedOriginalEffectModel(_)
    | DeferredOriginalModelRefusal => Err(refuse(TerminalMissing))
    DeferredOriginalFileSourceRefusal(issue) => Err(refuse(SourceWork(issue)))
    CompletedOriginalModelValues(values, policy) =>
      self.publish_completed_original_model_values(
        operation, publisher, reference, run, values, models, graphs, policy, result_payload_bytes,
        authoring, intent, occurrence, retain, refuse_model, refuse,
      )
    CompletedOriginalWholeModelFiles(work, generations) => {
      guard models.get(0) is Some(leader) else {
        return Err(refuse_model(ForeignOriginal))
      }
      self.publish_completed_original_model_file(
        operation, publisher, reference, run, work, leader, models, graphs, generations,
        result_payload_bytes, authoring, intent, occurrence, retain, refuse_model,
        refuse,
      )
    }
  }
}

///|
pub fn NativeLocalPublisherBinding::original_values_publication_intent(
  self : Self,
  attempt : String,
  now : String,
) -> Result[
  (
    @native_publication.NativeRunPublicationIntent,
    @native_publication.NativeRunPublicationOccurrence,
  ),
  NativeLocalPublisherBindingIssue,
] {
  let fence = match self.sample_original_generation_cid() {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let intent : @native_publication.NativeRunPublicationIntent = {
    namespace_id: self.namespace_id,
    authority_scope_cid: @host.client_request_authority_scope_cid(self.request),
    publication_policy_cid: self.publication_policy_cid(),
    publication_target_cid: self.target_cid,
    requested_at: now,
  }
  let occurrence : @native_publication.NativeRunPublicationOccurrence = {
    attempt_id: attempt,
    fence_cid: fence,
    external_idempotency_key: None,
    started_at: now,
    committed_at: now,
  }
  Ok((intent, occurrence))
}

///|
fn return_original_publication_to_read(
  operation : NativeLocalStoreOperation?,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
) -> Result[Unit, NativeLocalValuesExecutionPublicationIssue] {
  match operation {
    None => Ok(())
    Some(operation) =>
      operation
      .return_business_to_original_read()
      .map(_ => retain(BusinessEntered(false)))
      .map_err(issue => BusinessReturn(issue))
  }
}

///|
pub fn NativeLocalJournalCapture::finish_original_pure_cancelled(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  compiled : @host.ClientCompiledRun,
  model~ : NativeClientMockModelWork? = None,
  operation~ : NativeLocalStoreOperation? = None,
  terminal_content~ : @publication_store.CapturedContentCustody? = None,
  retain~ : (NativeLocalValuesPublicationStage) -> Unit = _ => (),
  returned_source_credentials~ : Array[
    @credential_resource.NativeReturnedSourceReadGrant,
  ],
) -> Result[
  NativeClientSavedRunState,
  NativeLocalValuesExecutionPublicationIssue,
] {
  if return_original_publication_to_read(operation, retain) is Err(issue) {
    return Err(issue)
  }
  if terminal_content is Some(custody) {
    guard custody.abandon_unpublished_generated() is Ok(true) else {
      return Err(CancelUnconfirmed)
    }
    retain(AbandonedTerminalContent)
  }
  self
  .finish_cancelled_local_values_in_original_read(
    publisher,
    reference,
    compiled,
    model~,
    returned_source_credentials~,
  )
  .map_err(issue => CancelledTerminal(issue))
}

///|
pub(all) enum NativeLocalPublicationObservation {
  Atomic(NativeAtomicValuesTerminal)
  SavedRead(
    () -> String,
    () -> Double,
    Array[@credential_resource.NativeReturnedSourceReadGrant],
  )
}

///|
/// The Store decides whether the Result and original Run state share a commit.
fn NativeLocalPublisherBinding::original_publication_observation(
  self : Self,
  terminal : () -> NativeAtomicValuesTerminal,
  now : () -> String,
  retained_at : () -> Double,
  returned_source_credentials : Array[
    @credential_resource.NativeReturnedSourceReadGrant,
  ],
) -> NativeLocalPublicationObservation {
  if self.store.uses_combined_publication() {
    Atomic(terminal())
  } else {
    SavedRead(now, retained_at, returned_source_credentials)
  }
}

///|
fn NativeLocalPublicationObservation::atomic_terminal(
  self : Self,
) -> NativeAtomicValuesTerminal? {
  match self {
    Atomic(value) => Some(value)
    SavedRead(_, _, _) => None
  }
}

///|
fn NativeLocalPublisherBinding::observation_key(
  self : Self,
) -> @sqlite.NativeJournalObservationKey {
  {
    namespace_id: self.namespace_id,
    authority_scope_cid: self.authority.scope,
    definition_cid: @publication.publication_contract_identity(self.definition),
  }
}

///|
/// Finish the original pending Save once. Atomic Values and captured output
/// use the same acknowledgement. Separately retained output still requires
/// its original independent RunRead and receipt before recording saved state.
pub fn NativeLocalJournalCapture::finish_original_local_publication(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  compiled : @host.ClientCompiledRun,
  pending : @native_publication.NativePreparedCapturedRunPublication,
  observation : NativeLocalPublicationObservation,
  evidence_entries : Int32,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
  model~ : NativeClientMockModelWork? = None,
  operation~ : NativeLocalStoreOperation? = None,
  terminal_content~ : @publication_store.CapturedContentCustody? = None,
) -> Result[
  NativeClientSavedRunState,
  NativeLocalValuesExecutionPublicationIssue,
] {
  if return_original_publication_to_read(operation, retain) is Err(issue) {
    return Err(issue)
  }
  if observation is Atomic(terminal) &&
    model is Some(work) &&
    work.resumption is Some(resumption) {
    terminal.model_claim = resumption.owner.checkpoint_claim()
  }
  retain(CommitEntered)
  let acknowledgement = pending.commit_original_local_save()
  retain(CommitObserved(acknowledgement))
  match acknowledgement {
    Published(_) => {
      if self.installed_run_observation() is Some(observer) {
        (observer.emit)(publisher.observation_key(), ObservedResultCommit)
      }
      let confirmed = match observation {
        Atomic(terminal) =>
          match terminal.observe_publication(pending, evidence_entries) {
            Some(Ok((saved, receipt))) => {
              retain(ObservedReceipt(receipt))
              Ok((saved, receipt))
            }
            Some(Err(issue)) => Err(TerminalObservation(issue))
            None => Err(TerminalMissing)
          }
        SavedRead(now, retained_at, _) => {
          let authority = publisher.authority
          authority.host
          .observe_publication_run_state(
            publisher,
            pending,
            now(),
            evidence_entries,
            @publication.STORED_READ_VALIDATION_QUANTUM,
            @publication.STORED_READ_VALIDATION_ROUNDS,
          )
          .map_err(issue => TerminalObservation(issue))
          .bind(receipt => {
            retain(ObservedReceipt(receipt))
            self
            .retain_observed_run_state_in_original_read(
              authority.principal,
              authority.connection,
              reference,
              publisher.request,
              receipt,
              retained_at(),
            )
            .map_err(issue => TerminalRetention(issue))
            .map(saved => (saved, receipt))
          })
        }
      }
      confirmed.map(pair => {
        let (saved, receipt) = pair
        if model is Some(model) && publisher.operation is Some(owner) {
          let source_checkpoint = model.resumption.bind(resumption => {
            resumption.owner
            .checkpoint_claim()
            .bind(claim => {
              if claim.source_captures().is_empty() {
                None
              } else {
                Some(claim.selected.checkpoint_cid)
              }
            })
          })
          owner.receiver.model_values_stop = Some({
            reference,
            observed: receipt,
            source_checkpoint,
          })
        }
        saved
      })
    }
    RecordedIndexOnly(_) => Err(ConfirmedIndexOnly)
    SaveCancellationConfirmed =>
      self.finish_original_pure_cancelled(
        publisher,
        reference,
        compiled,
        model~,
        terminal_content~,
        retain~,
        returned_source_credentials=match observation {
          Atomic(terminal) => terminal.returned_source_credentials
          SavedRead(_, _, credentials) => credentials
        },
      )
    SaveCancellationCleanupPending => Err(CancelUnconfirmed)
    SaveRefused(issue) | SaveOutcomeUnconfirmed(issue) => Err(Commit(issue))
  }
}

///|
fn finish_stopped_source_execution(
  operation : NativeLocalStoreOperation,
  managed : @local.ClientInstalledManagedRun,
  returned : Result[Unit, @local.ClientInstalledManagedRunIssue],
) -> Bool {
  match returned {
    Ok(_) => true
    Err(Resource(Unavailable)) =>
      (
        operation.source_execution_retired() ||
        operation.retire_source_execution_in_original_read() is Ok(_)
      ) &&
      @local.retire_installed_managed_run(managed) is Ok(_)
    Err(_) => false
  }
}

///|
let file_publication_contract_limits : (Int32, Int32, Int32) = (65536, 8192, 64)

///|
pub fn NativeClientRelationFileWork::prepare_original_local_file_publication(
  self : Self,
  publisher : NativeLocalPublisherBinding,
  normalization : @host.ClientLocalNormalization,
  run : NativeLocalValuesRunDefinition,
  generations : Array[String],
  maximum_payload : Int64,
  authoring : @publication.RunEvidenceValue,
  intent : @native_publication.NativeRunPublicationIntent,
  occurrence : @native_publication.NativeRunPublicationOccurrence,
  limits : @host.PublicationOutputExportLimits,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
  model~ : NativeClientMockModelWork? = None,
  terminal~ : NativeAtomicValuesTerminal? = None,
) -> Result[
  @native_publication.NativePreparedCapturedRunPublication,
  NativeLocalValuesExecutionPublicationIssue,
] {
  let (max_wire_bytes, max_nodes, max_depth) = file_publication_contract_limits
  let (_, _, _, _, input, policy) = match
    self.publication_invocation(max_wire_bytes, max_nodes, max_depth) {
    Ok(value) => value
    Err(issue) => return Err(SourceWork(issue))
  }
  let content = match self.model_content_result_binding() {
    Ok(value) => value
    Err(issue) => return Err(SourceWork(issue))
  }
  let results = match
    original_source_result_contexts(
      run.compiled,
      run.definition,
      run.retention,
      policy,
      input,
      intent,
      generations[:],
      maximum_payload,
      content~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(SourceSave(ResultContexts(issue)))
  }
  retain(ResultContexts(results))
  let service = match
    self.install_publication_service(
      publisher.store,
      publisher.namespace_id,
      _ => publisher.current(),
      max_wire_bytes,
      max_nodes,
      max_depth,
      request_authorize=Some((context, facts) => {
        publisher.authorize_request(context, facts)
      }),
      terminal~,
    ) {
    Ok(value) => value
    Err(issue) => return Err(SourceSave(PublicationService(issue)))
  }
  retain(RetainedService(service))
  match
    self.prepare_local_publication(
      service,
      results,
      normalization,
      authoring,
      intent,
      occurrence,
      limits,
      max_wire_bytes,
      max_nodes,
      max_depth,
      model_leader=model,
    ) {
    Ok(value) => {
      retain(PreparedSave(value))
      Ok(value)
    }
    Err(issue) => Err(SourceSave(Prepare(issue)))
  }
}

///|
priv struct NativeLocalValuesPublicationAttempt {
  contexts : Array[@native_publication.NativeCapturedResultPublicationContext]
  authoring : @publication.RunEvidenceValue
  intent : @native_publication.NativeRunPublicationIntent
  occurrence : @native_publication.NativeRunPublicationOccurrence
}

///|
fn[E] NativeLocalJournalCapture::finish_original_local_values(
  self : Self,
  staged : NativeLocalValuesPublicationAttempt,
  work : NativeClientValuesWork,
  operation : NativeLocalStoreOperation,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  compiled : @host.ClientCompiledRun,
  result_payload_bytes : Int64,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
  refuse : (NativeLocalValuesExecutionPublicationIssue) -> E,
  model : NativeClientMockModelWork,
  models : Array[NativeClientMockModelWork],
) -> Result[NativeClientSavedRunState, E] {
  let return_original_read = () => {
    operation
    .return_business_to_original_read()
    .map(_ => retain(BusinessEntered(false)))
    .map_err(issue => refuse(BusinessReturn(issue)))
  }
  let terminal_content = work.terminal_content.bind(content => content.custody)
  let (pending, terminal, evidence_entries) = match
    work.prepare_original_values_publication(
      publisher,
      reference,
      staged.contexts,
      staged.authoring,
      staged.intent,
      staged.occurrence,
      result_payload_bytes.to_int(),
      model_leader=Some(model),
      retain_service=Some(service => retain(RetainedService(service))),
    ) {
    Ok(value) => value
    Err(issue) if issue.save_was_cancelled() =>
      return return_original_read().bind(_ => {
        self
        .finish_original_pure_cancelled(
          publisher,
          reference,
          compiled,
          model=Some(model),
          terminal_content~,
          retain~,
          returned_source_credentials=[],
        )
        .map_err(refuse)
      })
    Err(issue) => {
      let returned = return_original_read()
      if returned is Ok(_) &&
        original_publication_capacity_failure(Preparation(issue))
        is Some(failure) {
        if !return_unpublished_model_content(
            operation, terminal_content, retain,
          ) {
          return Err(refuse(Preparation(issue)))
        }
        self.defer_returned_model_result_failure(
          operation,
          work.start,
          publisher,
          reference,
          compiled,
          models,
          failure,
          Some(retain),
          returned_source_credentials=[],
        )
        |> ignore
      }
      return Err(refuse(Preparation(issue)))
    }
  }
  retain(PreparedSave(pending))
  if return_original_read() is Err(issue) {
    return Err(issue)
  }
  self
  .finish_original_local_publication(
    publisher,
    reference,
    compiled,
    pending,
    Atomic(terminal),
    evidence_entries,
    retain,
    model=Some(model),
    terminal_content~,
  )
  .map_err(refuse)
}

///|
fn return_unpublished_model_content(
  operation : NativeLocalStoreOperation,
  content : @publication_store.CapturedContentCustody?,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
) -> Bool {
  guard content is Some(custody) else { return true }
  guard operation.sqlite_original() is Ok(original) &&
    custody.abandon_unpublished_generated(before_stop=original) is Ok(true) else {
    return false
  }
  retain(AbandonedTerminalContent)
  true
}

///|
fn NativeValuesWorkStart::publication_clock(self : Self) -> () -> String {
  match self {
    FirstValuesStart(_) | ResumedTargetReadValuesStart(_) =>
      () => {
        @values.epoch_milliseconds_timestamp(@env.now().reinterpret_as_int64()).unwrap_or(
          "",
        )
      }
    ResumedModelValuesStart(original) => original.clock
  }
}

///|
/// Retain the original Model identities before returning the Result work.
fn NativeLocalJournalCapture::defer_returned_model_result_failure(
  self : Self,
  operation : NativeLocalStoreOperation,
  start : NativeValuesWorkStart,
  publisher : NativeLocalPublisherBinding,
  reference : NativeClientSubmissionReference,
  compiled : @host.ClientCompiledRun,
  works : Array[NativeClientMockModelWork],
  failure : NativeLocalValuesTerminalFailure,
  retain : ((NativeLocalValuesPublicationStage) -> Unit)?,
  returned_source_credentials~ : Array[
    @credential_resource.NativeReturnedSourceReadGrant,
  ],
) -> Bool {
  guard operation.receiver.run_stop_after_return is None &&
    capture_returned_work_model_scopes(start, works, self, publisher.definition)
    is Some(returned) else {
    return false
  }
  self.defer_returned_work_failure(
    operation,
    start,
    publisher,
    reference,
    @host.client_compiled_run_result_names(compiled),
    Some(returned),
    ValuesRefusal(failure),
    start.publication_clock(),
    retain.map(observe => saved => observe(ObservedCapacityFailure(saved))),
    returned_source_credentials,
  )
}
