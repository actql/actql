///|
pub(all) enum NativeOriginalModelResumeIssue {
  ResumeJournal(NativeLocalAdoptionIssue)
  ResumeStore(NativeLocalStoreOperationIssue)
  ResumeRequest(@local.ClientRequestModelRecoveryMaterialsIssue)
  ResumeHttp(NativeClientModelHttpIssue)
  ResumePlan(NativeSavedModelWorkIssue)
  ResumeAdmission(NativeRecoveredModelAdmissionIssue)
  ResumeWork(NativeClientMockModelIssue)
  ResumeStoreRecordLimit
  ResumeFileUnavailable
}

///|
pub(all) struct NativeOriginalModelResumeRequest[Input] {
  parent : @local.ClientRequestPreparation[Input]
  input : Input
  operation : NativeLocalStoreOperation
  store : @publication_store.Store
  namespace_id : String
  subjects : (String, String)
  store_record_bytes : Int64
  contracts : @local.ClientInstalledSequenceContracts
  result_policy : String
  installations : ArrayView[LocalModelHttpInstallationSettings]
  claimant : String
  clock : () -> String
}

///|
pub struct NativeOriginalModelResumeExecution {
  recovery : NativeOriginalModelHttpRecovery
  work : NativeClientMockModelWork
  priv works : Array[NativeClientMockModelWork]
  priv claim : NativeClaimedModelResume
  priv managed : @local.ClientInstalledManagedRun
  priv requirements : @local.ClientLocalRequirements?
  driver : @local.LocalScheduledModelDriver
  priv operation : NativeLocalStoreOperation
  priv store : @publication_store.Store
  priv request : @host.ClientRequestIdentity
  priv subjects : (String, String)
  priv namespace_id : String
  priv contracts : @local.ClientInstalledSequenceContracts
  priv clock : () -> String
  priv terminal : Ref[NativeResumedModelPublication?]
}

///|
pub fn NativeOriginalModelResumeExecution::request_identity(
  self : Self,
) -> @host.ClientRequestIdentity {
  self.request
}

///|
pub enum NativeOriginalModelResumeStart {
  OriginalModelResumeReady(NativeOriginalModelResumeExecution)
  OriginalModelResumeStopped(String)
  OriginalModelResumeNotClaimed(@host.ClientModelResumeClaim)
}

///|
/// Compile, claim, and attach the same retained Model task under its original
/// Request. The frontend holds each acquired child before the next operation
/// can fail and supplies the original authorization and physical receiver.
pub fn[Input, Issue] NativeLocalJournalCapture::prepare_original_model_resume_driver(
  self : Self,
  runtime : NativeLocalPackagedRuntime,
  selected : NativeLocalCheckpointSelection,
  request : NativeOriginalModelResumeRequest[Input],
  approval : () -> Result[NativeLocalModelApproval, Issue],
  provider : (
    NativeOriginalModelHttpRecoveryPlan,
    Int32,
    @execution.GeneratedSequence,
    @execution.GeneratedSequence?,
  ) -> @compute_local.ManagedProvider,
  retain_reads : (NativeLocalModelReadOwnership) -> Unit,
  retain_managed : (
    @local.ClientInstalledManagedRun,
    @local.ClientLocalRequirements?,
  ) -> Unit,
  retain_work : (NativeClientMockModelWork) -> Unit,
  issue : (NativeOriginalModelResumeIssue) -> Issue,
  model_issue : (NativeClientMockModelIssue) -> @local.LocalValuesExecutionIssue,
  operation_issue : (NativeLocalStoreOperationIssue) -> @local.LocalValuesExecutionIssue,
  cooperative~ : NativeModelCooperativeHttp? = None,
  registered~ : NativeRegisteredModelRecoverySelector? = None,
  file_admission~ : ((
    NativeOriginalModelResumeRequest[Input],
    NativeOriginalModelHttpRecovery,
    NativeClaimedModelResume,
    (NativeLocalModelReadOwnership) -> Unit,
    (@local.ClientInstalledManagedRun) -> Unit,
  ) -> Result[@local.ClientInstalledManagedRun, Issue])? = None,
) -> Result[NativeOriginalModelResumeStart, Issue] {
  guard request.store_record_bytes > 0L &&
    request.store_record_bytes <= 2147483647L else {
    return Err(issue(ResumeStoreRecordLimit))
  }
  let (principal, connection) = request.subjects
  let operation = request.operation
  let store = request.store
  let store_issue = cause => issue(ResumeStore(cause))
  self
  .claim_original_model_work(
    selected,
    principal,
    connection,
    request.namespace_id,
    store,
    request.clock,
    saved => {
      self.prepare_registered_model_resume_in_original_read(
        saved,
        selected,
        request.result_policy,
        request.installations,
        request.claimant,
        approval,
        () => {
          operation
          .enter_business_from_original_read()
          .map_err(store_issue)
          .bind(_ => {
            let compiled = Ok(
              prepare_native_saved_model_request(
                request.parent,
                request.input,
                selected,
                saved,
              ),
            ) catch {
              cause => Err(issue(ResumeRequest(cause)))
            }
            operation
            .finish_original_business(compiled, store_issue)
            .bind(prepared => {
              if @host.prepared_client_has_checked_sources(prepared.0.prepared) &&
                file_admission is None {
                Err(issue(ResumeFileUnavailable))
              } else {
                Ok(prepared)
              }
            })
          })
        },
        cause => issue(ResumeHttp(cause)),
        cause => issue(ResumePlan(cause)),
        registered=registered.map(select => (runtime, select)),
      )
    },
    cause => issue(ResumeJournal(cause)),
  )
  .bind(pair => {
    let (recovery, continuation) = pair
    let claim = match continuation {
      RunOriginalModel(claim) => claim
      StoppedOriginalModel(state) =>
        return Ok(OriginalModelResumeStopped(state))
      OriginalModelNotClaimed(reason) =>
        return Ok(OriginalModelResumeNotClaimed(reason))
    }
    let plan = recovery.plan
    let definition = recovery.original.definition
    let read_owner : Ref[NativeLocalModelReadOwnership?] = Ref(None)
    let keep_reads = reads => {
      read_owner.val = Some(reads)
      retain_reads(reads)
    }
    let admitted = if @host.prepared_client_has_checked_sources(
        plan.materials.prepared,
      ) {
      guard file_admission is Some(admit) else {
        return Err(issue(ResumeFileUnavailable))
      }
      admit(request, recovery, claim, keep_reads, managed => {
        retain_managed(managed, None)
      }).map(managed => (managed, None))
    } else {
      operation
      .enter_business_from_original_read()
      .map_err(store_issue)
      .bind(_ => {
        let admitted = admit_original_recovered_model_work(
            request.parent,
            request.input,
            selected.request(),
            definition,
            plan,
            request.contracts,
            (index, prefix, suffix) => provider(plan, index, prefix, suffix),
            keep_reads,
          )
          .map_err(cause => issue(ResumeAdmission(cause)))
          .map(pair => {
            let (managed, requirements) = pair
            retain_managed(managed, Some(requirements))
            (managed, Some(requirements))
          })
        operation.finish_original_business(admitted, store_issue)
      })
    }
    admitted.bind(pair => {
      let (managed, requirements) = pair
      match
        self.prepare_model_entry_construction(
          None,
          additional_controls=Some({
            // The driver retains the publication cell, its optional value,
            // and the failure observer for the same Work.
            record_headers: 3L,
            reference_slots: 8L,
            scalar_words: 0L,
            owned_utf16_units: 0L,
            owned_wire_bytes: 0L,
          }),
          retain_output=true,
        ) {
        Ok(_) => ()
        Err(cause) => return Err(issue(ResumeWork(Original(cause))))
      }
      self
      .attach_original_model_http_resume_in_original_read(
        runtime,
        plan,
        definition,
        claim,
        operation,
        store,
        principal,
        connection,
        request.namespace_id,
        request.clock,
        retain_work,
        cooperative~,
      )
      .map_err(cause => issue(ResumeWork(cause)))
      .bind(pair => {
        let (active, works) = pair
        let work = works[active]
        let wait = () => {
          if work.provider_role is PortableHttp(http) &&
            http.installation.cooperative is Some(_) {
            work.wait_cooperative_model_http(
              operation, model_issue, operation_issue,
            )
          } else {
            Ok(
              @local.ModelAwaitPhysical(() => {
                work.with_scheduled_model_original_read(
                  operation,
                  () => {
                    work.drive_native_model_http_step(
                      Some(runtime),
                      store,
                      model_issue,
                      model_issue,
                      model_issue,
                      missing_call=Some(() => model_issue(ForeignOriginal)),
                    )
                  },
                  operation_issue,
                )
              }),
            )
          }
        }
        let limits = @model.model_call_settlement_export_limits(
          request.store_record_bytes.to_int(),
          work._retained_limits.model.max_work,
        )
        let terminal : Ref[NativeResumedModelPublication?] = Ref(None)
        let driver = work.original_model_resume_driver(
          operation,
          store,
          limits,
          wait,
          model_issue,
          operation_issue,
          () => {
            if terminal.val is Some(publication) {
              publication.observe_terminal(
                request.clock,
                connection,
                model_issue,
                operation_issue,
              )
            }
          },
        )
        let driver = if works.length() == 1 {
          driver
        } else {
          guard read_owner.val is Some(reads) else {
            return Err(issue(ResumeFileUnavailable))
          }
          match
            self.original_resumed_model_group_driver(
              reads,
              works,
              active,
              driver,
              selected,
              claim,
              recovery.approval,
              operation,
              store,
              request.subjects,
              request.clock,
              model_issue,
              operation_issue,
            ) {
            Ok(value) => value
            Err(cause) => return Err(issue(ResumeWork(cause)))
          }
        }
        Ok(
          OriginalModelResumeReady({
            recovery,
            claim,
            managed,
            requirements,
            work,
            works,
            driver,
            operation,
            store,
            request: selected.request(),
            subjects: request.subjects,
            namespace_id: request.namespace_id,
            contracts: request.contracts,
            clock: request.clock,
            terminal,
          }),
        )
      })
    })
  })
}

///|
/// Open the same scheduled Work with the Store namespace that was used to
/// obtain the claim. The claimant identifies the lease and is not a namespace.
async fn NativeOriginalModelResumeExecution::open_values_work(
  self : Self,
  host : NativeLocalHostConnection,
  assets : @host.ClientLocalProductAssets,
  schedule_clock : () -> Double,
  retain_opened : (
    Result[NativeClientValuesWork, NativeClientValuesWorkFailure],
  ) -> Unit,
  yield_turn~ : async () -> Bool noraise = () => true,
) -> Result[NativeCompletedOriginalModelWork, NativeClientValuesWorkFailure]? noraise {
  guard self.requirements is Some(requirements) else { return None }
  let (principal, connection) = self.subjects
  let plan = self.recovery.plan
  host
  .open_original_values_work(
    self.operation,
    principal,
    connection,
    self.request,
    plan.materials.prepared,
    plan.compiled,
    self.recovery.original.definition,
    self.contracts,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
    requirements,
    managed=Some(self.managed),
    decision_store=Some(self.store),
    scheduled_model=Some(self.driver),
    schedule_clock~,
    yield_turn~,
    resumed_model=Some((self.claim, self.namespace_id, self.clock)),
    retain_opened=Some(retain_opened),
  )
  .map(opened => {
    match opened {
      Ok(work) => Ok(CompletedOriginalModelValues(work))
      Err(failure) if failure.issue is Execution(ModelApprovalPending(wire)) =>
        Ok(WaitingOriginalModel(wire))
      Err(failure) => Err(failure)
    }
  })
}

///|
pub enum NativeCompletedOriginalModelWork {
  WaitingOriginalModel(String)
  CompletedOriginalModelValues(NativeClientValuesWork)
  CompletedOriginalWholeModelFiles(NativeLocalFileRun, Array[String])
}

///|
pub(all) struct NativeOriginalModelFileResumeWork {
  file : NativeLocalFileRun
  entry : NativeClientRelationFileWorkEntry
  generations : Array[String]
  attempt : String
  reads : NativeLocalModelReadOwnership
  retention : @publication.PublicationContract
}

///|
pub(all) enum NativeOriginalModelDriveIssue {
  ModelBusiness(NativeLocalStoreOperationIssue)
  ModelFileWork(NativeClientSourceWorkIssue)
  ModelValuesWork(NativeClientValuesWorkFailure)
  ModelValuesUnavailable
}

///|
/// Run the claimed continuation inside its original Business scope. Status
/// and cancellation can borrow control from the same Store during a yield.
pub async fn NativeOriginalModelResumeExecution::drive_work_in_original_read(
  self : Self,
  host : NativeLocalHostConnection,
  assets : @host.ClientLocalProductAssets,
  file : NativeOriginalModelFileResumeWork?,
  now : () -> Double,
  retain_values : (
    Result[NativeClientValuesWork, NativeClientValuesWorkFailure],
  ) -> Unit,
  retain_model_issue : (NativeClientMockModelIssue) -> Unit,
  entered_business : (Bool) -> Unit,
  yield_turn~ : async () -> Bool noraise = () => true,
) -> Result[NativeCompletedOriginalModelWork, NativeOriginalModelDriveIssue] noraise {
  let operation = self.operation
  let driven = operation.with_original_business_async(
    async fn() noraise {
      entered_business(true)
      let (result, _) = operation.with_original_run_control(
        self.namespace_id,
        @host.client_request_authority_scope_cid(self.request),
        @publication.publication_contract_identity(
          self.recovery.original.definition,
        ),
        async fn() noraise {
          if file is Some(original) {
            return self
              .open_whole_file_work(
                host,
                original.file,
                original.entry,
                original.generations,
                original.attempt,
                original.reads,
                original.retention,
                retain_model_issue,
                yield_turn~,
              )
              .map_err(issue => ModelFileWork(issue))
          }
          match
            self.open_values_work(host, assets, now, retain_values, yield_turn~) {
            Some(Ok(work)) => Ok(work)
            Some(Err(issue)) => Err(ModelValuesWork(issue))
            None => Err(ModelValuesUnavailable)
          }
        },
      )
      result
    },
    issue => ModelBusiness(issue),
  )
  if driven is Ok(_) {
    entered_business(false)
  }
  driven
}

///|
/// Drive the restored File inputs on the same acknowledged Model execution.
async fn NativeOriginalModelResumeExecution::open_whole_file_work(
  self : Self,
  host : NativeLocalHostConnection,
  file : NativeLocalFileRun,
  entry : NativeClientRelationFileWorkEntry,
  generations : Array[String],
  attempt : String,
  reads : NativeLocalModelReadOwnership,
  retention : @publication.PublicationContract,
  retain_issue : (NativeClientMockModelIssue) -> Unit,
  yield_turn~ : async () -> Bool noraise = () => true,
) -> Result[NativeCompletedOriginalModelWork, NativeClientSourceWorkIssue] noraise {
  let plan = self.recovery.plan
  match
    host.journal.validate_prepared_run_binding(
      self.request,
      plan.materials.prepared,
      plan.compiled,
      self.recovery.original.definition,
    ) {
    Err(issue) => return Err(Journal(issue))
    Ok(_) => ()
  }
  let opened = file.drive_original_whole_model(
    host,
    self.operation,
    self.store,
    entry,
    attempt,
    self.clock,
    self.driver,
    reads,
    self.works,
    retention,
    retain_issue,
    resumed_namespace=Some(self.namespace_id),
    yield_turn~,
  )
  match opened {
    Ok(_) => Ok(CompletedOriginalWholeModelFiles(file, generations))
    Err(failure) =>
      match failure.issue() {
        LocalExecution(ModelApprovalPending(wire)) =>
          Ok(WaitingOriginalModel(wire))
        issue => Err(issue)
      }
  }
}

///|
pub enum NativeResumedModelPublicationIssue {
  ResumePublisher(NativeLocalPublisherBindingIssue)
  ResumePublicationAuthoring
  ResumePublicationOccurrence(NativeLocalPublisherBindingIssue)
}

///|
/// The original output and authority selected after an acknowledged claim.
pub struct NativeResumedModelPublication {
  publisher : NativeLocalPublisherBinding
  run : NativeLocalValuesRunDefinition
  priv journal : NativeLocalJournalCapture
  priv operation : NativeLocalStoreOperation
  priv reference : NativeClientSubmissionReference
  priv model : NativeClientMockModelWork
  priv models : Array[NativeClientMockModelWork]
  priv graphs : Array[@host.ClientInferPlanGraph]
  priv result_policy_cid : String
  priv result_payload_bytes : Int64
  priv authoring : @publication.RunEvidenceValue
  priv intent : @native_publication.NativeRunPublicationIntent
  priv occurrence : @native_publication.NativeRunPublicationOccurrence
}

///|
pub fn NativeOriginalModelResumeExecution::prepare_publication(
  self : Self,
  host : NativeLocalHostConnection,
  journal : NativeLocalJournalCapture,
  installation_name : String,
  reference : NativeClientSubmissionReference,
  retention : @publication.PublicationContract,
  result_payload_bytes : Int64,
  attempt : String,
  retain : (NativeLocalPublisherBinding) -> Unit,
  sdk_policy~ : NativeLocalRunPolicyBinding? = None,
) -> Result[NativeResumedModelPublication, NativeResumedModelPublicationIssue] {
  let (principal, connection) = self.subjects
  let plan = self.recovery.plan
  let saved = self.recovery.original
  if self.requirements is None &&
    host.journal.validate_prepared_run_binding(
      self.request,
      plan.materials.prepared,
      plan.compiled,
      saved.definition,
    )
    is Err(_) {
    return Err(ResumePublisher(InvalidOriginal))
  }
  let retention = match saved.retention {
    Some(retention) => retention
    None if sdk_policy is None => retention
    None => return Err(ResumePublisher(InvalidOriginal))
  }
  host
  .bind_original_run_publisher(
    self.operation,
    principal,
    connection,
    self.request,
    saved.definition,
    installation_name,
    self.store,
    sdk_policy~,
  )
  .map_err(issue => ResumePublisher(issue))
  .bind(publisher => {
    retain(publisher)
    @host.prepared_client_authoring_context_evidence(
      plan.materials.prepared,
      plan.authoring,
      65536,
      8192,
      64,
    )
    .map_err(_ => ResumePublicationAuthoring)
    .bind(authoring => {
      publisher
      .original_values_publication_intent(attempt, (self.clock)())
      .map_err(issue => ResumePublicationOccurrence(issue))
      .map(pair => {
        let (intent, occurrence) = pair
        let original = {
          publisher,
          journal,
          reference,
          run: {
            compiled: plan.compiled,
            definition: saved.definition,
            retention,
          },
          operation: self.operation,
          model: self.work,
          models: self.works,
          graphs: plan.materials.compilation.infers,
          result_policy_cid: @publication.captured_effect_dependency_body_cid(
            saved.result_policy,
          ),
          result_payload_bytes,
          authoring,
          intent,
          occurrence,
        }
        self.terminal.val = Some(original)
        original
      })
    })
  })
}

///|
/// Record a confirmed transport outcome while the resumed scheduler still
/// owns the same Work, Store and publication Read.
fn NativeResumedModelPublication::observe_terminal(
  self : Self,
  clock : () -> String,
  connection : String,
  model_issue : (NativeClientMockModelIssue) -> @local.LocalValuesExecutionIssue,
  operation_issue : (NativeLocalStoreOperationIssue) -> @local.LocalValuesExecutionIssue,
) -> Unit {
  let at = clock()
  guard @values.timestamp_epoch_milliseconds(at) is Some(now) else { return }
  self.model.observe_original_http_terminal(
    Some(self.publisher),
    self.reference,
    connection,
    () => at,
    () => now.to_double(),
    issue => ignore(model_issue(issue)),
    observe => {
      self.model.with_scheduled_model_original_read(
        self.operation,
        () => observe().map_err(issue => model_issue(Original(issue))),
        operation_issue,
      )
    },
  )
  |> ignore
}

///|
pub fn[E] NativeResumedModelPublication::publish(
  self : Self,
  work : NativeCompletedOriginalModelWork,
  retain : (NativeLocalValuesPublicationStage) -> Unit,
  refuse_model : (NativeClientMockModelIssue) -> E,
  refuse : (NativeLocalValuesExecutionPublicationIssue) -> E,
) -> Result[NativeClientSavedRunState, E] {
  self.journal.publish_completed_original_model(
    self.operation,
    self.publisher,
    self.reference,
    self.run,
    work,
    self.models,
    self.graphs,
    self.result_policy_cid,
    self.result_payload_bytes,
    self.authoring,
    self.intent,
    self.occurrence,
    retain,
    refuse_model,
    refuse,
  )
}
