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
  claim : NativeClaimedModelResume
  managed : @local.ClientInstalledManagedRun
  requirements : @local.ClientLocalRequirements
  work : NativeClientMockModelWork
  driver : @local.LocalScheduledModelDriver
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
    @execution.GeneratedSequence,
    @execution.GeneratedSequence?,
  ) -> @compute_local.ManagedProvider,
  retain_reads : (NativeLocalModelReadOwnership) -> Unit,
  retain_managed : (
    @local.ClientInstalledManagedRun,
    @local.ClientLocalRequirements,
  ) -> Unit,
  retain_work : (NativeClientMockModelWork) -> Unit,
  issue : (NativeOriginalModelResumeIssue) -> Issue,
  model_issue : (NativeClientMockModelIssue) -> @local.LocalValuesExecutionIssue,
  operation_issue : (NativeLocalStoreOperationIssue) -> @local.LocalValuesExecutionIssue,
  cooperative~ : NativeModelCooperativeHttp? = None,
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
            operation.finish_original_business(compiled, store_issue)
          })
        },
        cause => issue(ResumeHttp(cause)),
        cause => issue(ResumePlan(cause)),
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
          (prefix, suffix) => provider(plan, prefix, suffix),
          retain_reads,
        )
        .map_err(cause => issue(ResumeAdmission(cause)))
        .map(pair => {
          retain_managed(pair.0, pair.1)
          pair
        })
      operation.finish_original_business(admitted, store_issue)
    })
    .bind(pair => {
      let (managed, requirements) = pair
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
        cooperative~,
      )
      .map_err(cause => issue(ResumeWork(cause)))
      .map(work => {
        retain_work(work)
        let wait = () => {
          if cooperative is Some(_) {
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
          plan.bounds.model.max_work,
        )
        let driver = work.original_model_resume_driver(
          operation, store, limits, wait, model_issue, operation_issue,
        )
        OriginalModelResumeReady({
          recovery,
          claim,
          managed,
          requirements,
          work,
          driver,
        })
      })
    })
  })
}
