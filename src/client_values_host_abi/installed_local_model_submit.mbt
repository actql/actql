///|
priv struct InstalledLocalModelRequest {
  plan : @installed_host.NativeLocalModelCompilationPlan
  approval : @installed_host.NativeLocalModelApproval?
  source : @installed_host.NativeLocalModelSource?
  readers : @installed_host.NativeLocalRequestSourceReaders?
  query_contracts : (String, String)?
}

///|
/// Prepare the admitted Model occurrence on the installed submission's
/// original Request. Retain each borrow immediately for normal cleanup.
fn InstalledLocalSubmission::prepare_original_model_request(
  self : Self,
  journal : @installed_host.NativeLocalJournalCapture,
  runtime : @installed_host.NativeLocalPackagedRuntime,
  owner : InstalledLocalRuntime,
  configured : ArrayView[@installed_host.LocalModelHttpInstallationSettings],
  route : @installed_host.NativeLocalModelRoute,
  environment : @checked.CheckEnvironment,
  input : InstalledLocalSubmissionInput,
  prepared : @host.PreparedClientProgram,
  contracts : @client.ClientInstalledSequenceContracts,
  result_policy_wire : String,
  source : @installed_host.NativeLocalModelSource?,
  readers : @installed_host.NativeLocalRequestSourceReaders?,
) -> Result[InstalledLocalModelRequest, InstalledLocalSubmissionIssue] {
  self.model.evaluation = owner.evaluation
  let query_contracts = if readers is Some(_) {
    match runtime.query_contract_assets() {
      Ok(original) => original
      Err(issue) => return Err(OriginalRuntime(issue))
    }
  } else {
    None
  }
  let approval = if route is MockRoute {
    Ok(None)
  } else {
    journal
    .adopted_sdk_model_submission_approval_in_original_read(
      self.file,
      source,
      environment,
    )
    .map(value => Some(value))
    .map_err(issue => ModelApproval(issue))
  }
  approval.bind(approval => {
    self
    .prepare_original_model_plan(
      journal, runtime, owner, configured, route, input, prepared, contracts, result_policy_wire,
    )
    .map(plan => { plan, approval, source, readers, query_contracts, })
  })
}

///|
fn InstalledLocalSubmission::prepare_original_model_plan(
  self : Self,
  journal : @installed_host.NativeLocalJournalCapture,
  runtime : @installed_host.NativeLocalPackagedRuntime,
  owner : InstalledLocalRuntime,
  configured : ArrayView[@installed_host.LocalModelHttpInstallationSettings],
  route : @installed_host.NativeLocalModelRoute,
  input : InstalledLocalSubmissionInput,
  prepared : @host.PreparedClientProgram,
  contracts : @client.ClientInstalledSequenceContracts,
  result_policy_wire : String,
) -> Result[
  @installed_host.NativeLocalModelCompilationPlan,
  InstalledLocalSubmissionIssue,
] {
  guard self.parent is Some(parent) && self.body is Some(body) else {
    return Err(UnsupportedProfile)
  }
  let selected = self.with_request_preparation(journal, () => {
    @installed_host.borrow_original_local_model_plan(
      parent,
      input,
      body,
      prepared,
      original => self.body = original,
    ).map_err(issue => ModelPlanBorrow(issue))
  })
  selected.bind(occurrences => {
    let limits = @host.client_local_model_task_limits()
    let mut configurations = None
    journal.prepare_original_model_compilation_plan(
      parent,
      input,
      occurrences,
      contracts,
      result_policy_wire,
      self.file.model_listing_origins(None),
      step => self.with_request_preparation(journal, step),
      (http_plan, occurrence) => {
        if route is MockRoute {
          return journal
            .prepare_sdk_mock_model_occurrence(occurrence)
            .map_err(issue => ModelWork(issue))
        }
        owner
        .prepare_registered_model_materials(
          occurrence,
          limits,
          lend_transport=true,
        )
        .map_err(issue => ModelWork(Transport(issue)))
        .bind(registered => {
          match registered {
            Some((contract, recovery)) =>
              journal
              .admit_registered_sdk_model_in_original_read(
                runtime,
                occurrence,
                contract,
                recovery.dependencies,
                recovery.original,
                limits.bodies,
                recovery.port,
              )
              .map_err(issue => ModelWork(Transport(issue)))
              .map(installation => {
                (contract, @installed_host.HttpModel(installation))
              })
            None => {
              let originals = match configurations {
                Some(originals) => originals
                None =>
                  match
                    journal.read_original_model_http_configurations(
                      configured, limits,
                    ) {
                    Ok(originals) => {
                      configurations = Some(originals)
                      originals
                    }
                    Err(issue) => return Err(ModelWork(Transport(issue)))
                  }
              }
              journal
              .prepare_native_model_occurrence_in_original_read(
                runtime, http_plan, originals, occurrence, limits,
              )
              .map_err(issue => {
                ModelWork(
                  Transport(issue.transport_issue().unwrap_or(ForeignOriginal)),
                )
              })
              .map(pair => {
                (pair.0.execution_contract(), @installed_host.HttpModel(pair.1))
              })
            }
          }
        })
      },
      issue => ModelPlanning(issue),
    )
  })
}

///|
/// Admit the Model module on the accepted Run's original Request. Until the
/// driver opens it, its provider borrows the Work from the submission owner.
fn InstalledLocalSubmission::adopt_original_model_request(
  self : Self,
  journal : @installed_host.NativeLocalJournalCapture,
  input : InstalledLocalSubmissionInput,
  original : InstalledLocalModelRequest,
  prepared : @host.PreparedClientProgram,
  request : @host.ClientRequestIdentity,
  run : @installed_host.NativeLocalValuesRunDefinition,
  contracts : @client.ClientInstalledSequenceContracts,
) -> Result[
  (
    @client.ClientLocalRequirements?,
    @host.ClientLocalNodeInferFirstWriteMaterials,
  ),
  InstalledLocalSubmissionIssue,
] {
  guard self.parent is Some(parent) &&
    self.body is Some(body) &&
    self.managed is None else {
    return Err(Configuration)
  }
  self.with_request_preparation(journal, () => {
    try {
      let plan = self.prepare_original_model_run_plan(
        parent, input, original, prepared, request, run, contracts,
      )
      let (plan, requirements) = require_installed_local_submission(plan)
      let materials = original.plan.accept_prepared_request(
        parent,
        input,
        body,
        prepared,
        request,
        run.compiled,
        run.definition,
        plan,
        self.file,
        owner => self.model.reads = Some(owner),
        () => self.body = None,
        managed => {
          self.parent = None
          self.managed = Some(managed)
        },
        () => self.entered,
      ) catch {
        ModelQuantitiesUnavailable => return Err(Configuration)
        ModelManagedPlan(issue) => return Err(Managed(issue))
        ModelRunMaterial(issue) => return Err(Compilation(issue))
        ModelRequestPreparation(issue) => return Err(Request(issue))
        ModelRequestBodyReturn(issue) => return Err(RequestBody(issue))
        ModelJournalMaterial(_) => return Err(PublicationUnavailable)
      }
      Ok((requirements, materials))
    } catch {
      InstalledLocalSubmissionStop(issue) => Err(issue)
    }
  })
}

///|
/// Initial and resumed Model modules use the same admitted scope and retain
/// their live output on the submission until dependent Work has finished.
fn InstalledLocalSubmission::original_model_provider(
  self : Self,
  graph : @host.ClientInferPlanGraph,
  bounds : @infer.Limits,
  index : Int32,
  prefix : @execution.GeneratedSequence,
  suffix : @execution.GeneratedSequence?,
) -> @local_compute.ManagedProvider {
  @installed_host.native_original_managed_model_provider(
    graph,
    bounds,
    index,
    prefix,
    suffix,
    () => self.model.work.get(index),
    () => self.model.reads,
    issue => if self.model.issue is None { self.model.issue = Some(issue) },
    group=Some(() => self.model.work),
  )
}

///|
priv enum InstalledLocalInitialModelOutcome {
  ModelWorkReady(@installed_host.NativeCompletedOriginalModelWork)
  ModelStateObserved(@installed_host.NativeClientSavedRunState)
  ModelTerminalPending
}

///|
/// Drive the first occurrence on the same task owner used for recovery.
/// A waiting result is exposed only after the original Store confirms it.
async fn InstalledLocalSubmission::run_original_model(
  self : Self,
  host : @installed_host.NativeLocalHostConnection,
  operation : @installed_host.NativeLocalStoreOperation,
  publisher : @installed_host.NativeLocalPublisherBinding,
  store : @local_store.Store,
  store_record_bytes : Int64,
  policy : @installed_host.NativeLocalRunPolicyBinding,
  request : @host.ClientRequestIdentity,
  prepared : @host.PreparedClientProgram,
  run : @installed_host.NativeLocalValuesRunDefinition,
  accepted : @installed_host.NativeClientSubmittedIntentRecord,
  attempt : String,
  original : InstalledLocalModelRequest,
  requirements : @client.ClientLocalRequirements?,
  file_entry : (
    @installed_host.NativeClientRelationFileWorkEntry,
    Array[String],
  )?,
  namespace_id : String,
  contracts : @client.ClientInstalledSequenceContracts,
  assets : @host.ClientLocalProductAssets,
  result_policy_cid : String,
  now : () -> Double,
  yield_turn : async () -> Bool noraise,
) -> Result[InstalledLocalInitialModelOutcome, InstalledLocalSubmissionIssue] noraise {
  guard self.managed is Some(managed) && self.model.work.is_empty() else {
    return Err(Configuration)
  }
  let (principal, connection) = policy.subjects()
  let clock = () => {
    @values.epoch_milliseconds_timestamp(now().to_int64()).unwrap_or("")
  }
  guard self.model.reads is Some(reads) else { return Err(Configuration) }
  let prepared_works = original.plan.prepare_works(
    reads,
    operation,
    request,
    store,
    principal,
    connection,
    namespace_id,
    clock,
    work => self.model.retain_model_work(work),
    https_write=policy.configured_https_write().map(pair => pair.1),
  )
  match prepared_works {
    Ok(_) => ()
    Err(issue) => return Err(ModelWork(issue))
  }
  let mut failure = None
  let retain_issue = issue => {
    if failure is None {
      failure = Some(issue)
    }
    @client.Fenced
  }
  let mut cancellation = None
  let driver = match original.approval {
    Some(approval) =>
      reads.original_model_group_wait_driver(
        self.model.work,
        operation,
        publisher,
        store_record_bytes,
        accepted,
        connection,
        approval,
        issue => retain_issue(ModelWork(issue)),
        issue => retain_issue(StoreOperation(issue)),
        issue => retain_issue(Journal(issue)),
        policy=Some(policy),
        retain_cancellation=Some(stage => cancellation = Some(stage)),
      )
    None =>
      reads.original_mock_model_group_driver(
        self.model.work,
        operation,
        publisher,
        store_record_bytes,
        accepted,
        issue => retain_issue(ModelWork(issue)),
        issue => retain_issue(StoreOperation(issue)),
      )
  }
  let model = match driver {
    Ok(value) => value
    Err(issue) => return Err(ModelWork(issue))
  }
  let file_entry = match file_entry {
    None => None
    Some((entry, generations)) =>
      match
        entry.with_original_model_publication(
          publisher,
          @installed_host.native_client_submitted_intent_reference(accepted),
          stage => self.retain_publication_stage(stage),
        ) {
        Ok(original) => Some((original, generations))
        Err(issue) => return Err(SourceWork(issue))
      }
  }
  operation.with_original_controlled_work(
    namespace_id,
    @host.client_request_authority_scope_cid(request),
    @publication.publication_contract_identity(run.definition),
    async fn() noraise {
      if file_entry is Some((entry, generations)) {
        return self
          .run_original_file_model(
            host,
            operation,
            store,
            entry,
            generations,
            attempt,
            clock,
            model,
            reads,
            run.retention,
            () => failure,
            yield_turn,
          )
          .map(value => ModelWorkReady(value))
      }
      guard requirements is Some(requirements) else {
        return Err(Configuration)
      }
      match
        host.open_original_values_work(
          operation,
          principal,
          connection,
          request,
          prepared,
          run.compiled,
          run.definition,
          contracts,
          assets.values,
          Some(assets.fragment),
          assets.ordered,
          requirements,
          content=Some(
            @installed_host.ModelContentRun(
              reads,
              self.model.work,
              publisher,
              run.retention,
              stage => self.retain_publication_stage(stage),
            ),
          ),
          managed=Some(managed),
          decision_store=Some(store),
          scheduled_model=Some(model),
          schedule_clock=now,
          yield_turn~,
          retain_opened=Some(opened => {
            match opened {
              Ok(work) => self.work = Some(work)
              Err(failure) => self.work_failure = Some(failure)
            }
          }),
        ) {
        None => Err(InstalledLocalSubmissionIssue::UnsupportedProfile)
        Some(opened) => {
          if opened is Err(stopped) {
            let observed = @installed_host.native_client_values_work_failure_issue(
              stopped,
            )
            match
              reads.retain_values_input_refusal(
                operation,
                publisher,
                @installed_host.native_client_submitted_intent_reference(
                  accepted,
                ),
                stopped,
                self.model.work,
                clock,
                stage => self.retain_publication_stage(stage),
              ) {
              Ok(RecordedModelInputRefusal(state)) =>
                return Ok(ModelStateObserved(state))
              Ok(DeferredModelInputRefusal) => return Ok(ModelTerminalPending)
              Ok(NoModelInputRefusal) => ()
              Err(issue) =>
                return Err(Work(OriginalOperation(Some(observed), issue)))
            }
            if failure is Some(issue) {
              return Err(issue)
            }
            if self.model.issue is Some(issue) {
              return Err(ModelWork(issue))
            }
          }
          @installed_host.complete_original_model_values_work(
            opened, result_policy_cid,
          )
          .map(value => ModelWorkReady(value))
          .map_err(stopped => {
            Work(
              @installed_host.native_client_values_work_failure_issue(stopped),
            )
          })
        }
      }
    },
    issue => StoreOperation(issue),
    publication_store=store,
    finish_cancellation=cancellation.map(stage => {
      () => {
        stage
        .finish_acknowledged_http_cancellation(
          operation,
          issue => ModelWork(issue),
          issue => StoreOperation(issue),
          issue => ModelCancellationTerminal(issue),
          file=original.source.map(_ => self.file),
        )
        .map(saved => {
          saved.map(outcome => {
            match outcome {
              ObservedModelCancellation(state) => ModelStateObserved(state)
              DeferredFileModelCancellation => ModelTerminalPending
            }
          })
        })
      }
    }),
  )
}

///|
/// Supply the Model capability to the original Local Run.
fn InstalledLocalSubmission::original_model_execution(
  self : Self,
  host : @installed_host.NativeLocalHostConnection,
  journal : @installed_host.NativeLocalJournalCapture,
  policy : @installed_host.NativeLocalRunPolicyBinding,
  prepared : @host.PreparedClientProgram,
  input : InstalledLocalSubmissionInput,
  submitted : InstalledLocalSubmissionReference,
  selection : @installed_host.NativeLocalValuesRunSelection,
  original : InstalledLocalModelRequest,
  store_record_bytes : Int64,
  contracts : @client.ClientInstalledSequenceContracts,
  assets : @host.ClientLocalProductAssets,
  ports : @installed_host.NativeLocalValuesRunPorts[
    String,
    InstalledLocalSubmissionIssue,
  ],
  yield_turn : async () -> Bool noraise,
) -> @installed_host.NativeLocalSpecialRun[
  String,
  InstalledLocalSubmissionIssue,
] {
  let request = selection.request
  let durability = journal.journal_durability()
  let adopted = Ref(None)
  let result_policy_cid = "sha256:" +
    @sha.hex(@utf8.encode(assets.result_policy))
  {
    source_free_result_policy: Some((result_policy_cid, assets.result_policy)),
    compile: _ => Ok(@host.Tasks(original.plan.compilation)),
    adopt: run => {
      self
      .adopt_original_model_request(
        journal, input, original, prepared, request, run, contracts,
      )
      .map_err(issue => {
        match issue {
          SourceInstallationCapacity(original) =>
            @installed_host.NativeLocalRunAdoptionIssue::InstallationCapacity(
              original,
            )
          AdoptionRefusal(problem) =>
            @installed_host.AcquisitionRefused(problem)
          _ => @installed_host.CallbackFailed(issue)
        }
      })
      .map(value => {
        adopted.val = Some(value)
        self.managed
      })
    },
    infer_materials: Some(() => adopted.val.map(value => value.1)),
    model_http_installations: original.plan.installations[:],
    model_project_source: self.file.selected_project_model_source(
      original.source,
    ),
    prepare: (_, _, _) => {
      guard adopted.val is Some((requirements, _)) else {
        return Err(Configuration)
      }
      Ok(execution => {
        let { run, accepted, operation, store, publisher, } = execution
        let file_entry = if original.source is Some(_) {
          let (principal, connection) = policy.subjects()
          match
            self.prepare_original_model_file_entry(
              host, journal, operation, publisher, principal, connection, request,
              prepared, run,
            ) {
            Ok(entry) => Some(entry)
            Err(issue) => return Err(issue)
          }
        } else {
          None
        }
        // Deferred terminal work can already have returned the live Read.
        let ready_reply = fn() -> Result[String, InstalledLocalSubmissionIssue] {
          guard @installed_host.native_client_submitted_run_admission(accepted)
            is Some(admitted) &&
            durability is Some(original_durability) else {
            return Err(PublicationUnavailable)
          }
          installed_local_ready_outcome_for_journal(
            original_durability,
            admitted,
            submitted.reference,
            input.intent(),
            selection.namespace_id,
            @host.client_request_authority_scope_cid(request),
          ).map(outcome => {
            installed_local_submit_reply(submitted, "recorded", outcome)
          })
        }
        let evaluated = self.run_original_model(
          host,
          operation,
          publisher,
          store,
          store_record_bytes,
          policy,
          request,
          prepared,
          run,
          accepted,
          selection.attempt,
          original,
          requirements,
          file_entry,
          selection.namespace_id,
          contracts,
          assets,
          result_policy_cid,
          ports.clock,
          yield_turn,
        )
        if evaluated is Err(ModelWork(Model(Model(UnknownCalls)))) {
          self.model.retain_cancelled_model_admission(ready_reply())
        }
        evaluated.bind(outcome => {
          if outcome is ModelStateObserved(state) {
            return (ports.finish)(accepted, state, None)
          }
          if outcome
            is ModelWorkReady(
              @installed_host.CompletedOriginalModelValues(_, _)
              | @installed_host.CompletedOriginalWholeModelFiles(_, _) as work,
            ) {
            return ports
              .authoring_evidence(prepared)
              .bind(authoring => {
                publisher
                .original_values_publication_intent(
                  selection.attempt,
                  ports.publication_time(),
                )
                .map_err(issue => Publisher(issue))
                .bind(pair => {
                  journal
                  .publish_completed_original_model(
                    operation,
                    publisher,
                    @installed_host.native_client_submitted_intent_reference(
                      accepted,
                    ),
                    run,
                    work,
                    self.model.work,
                    original.plan.graphs,
                    selection.result_payload_bytes,
                    authoring,
                    pair.0,
                    pair.1,
                    stage => {
                      (ports.retain)(stage)
                      if stage is ObservedCapacityFailure(state) {
                        self.model.submitted_returned_reply = Some(
                          (ports.finish)(accepted, state, None),
                        )
                      }
                    },
                    issue => ModelWork(issue),
                    issue => self.publication_issue(issue),
                  )
                  .bind(state => {
                    self.model.evaluation_published = state.has_published_manifest()
                    (ports.finish)(accepted, state, None)
                  })
                })
              })
          }
          ready_reply()
        })
      })
    },
  }
}
