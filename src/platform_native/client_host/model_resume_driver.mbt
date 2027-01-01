///|
pub(all) enum NativeOriginalModelResumeIssue {
  ResumeJournal(NativeLocalAdoptionIssue)
  ResumeObservation(NativeClientSavedRunStateIssue)
  ResumeStore(NativeLocalStoreOperationIssue)
  ResumeRequest(NativeSavedModelCompilerIssue)
  ResumeHttp(NativeClientModelHttpIssue)
  ResumePlan(NativeSavedModelWorkIssue)
  ResumeAdmission(NativeRecoveredModelAdmissionIssue)
  ResumeWork(NativeClientMockModelIssue)
  ResumeStoreRecordLimit
  ResumeFileUnavailable
  ResumeRecoveredFileSelection
  ResumeRecoveredFilePreparation(NativeLocalFilePreparationIssue)
  ResumeRecoveredFileCapture(NativeClientSourceWorkIssue)
  ResumeRecoveredFileCaptureCapacity(NativeClientSourceWorkIssue)
  ResumeRecoveredFileQuantities
}

///|
pub(all) struct NativeOriginalModelResumeRequest[Input] {
  parent : @local.ClientRequestPreparation[Input]
  input : Input
  operation : NativeLocalStoreOperation
  store : @publication_store.Store
  namespace_id : String
  subjects : (String, String)
  account_source : NativeOriginalModelAccount
  store_record_bytes : Int64
  contracts : @local.ClientInstalledSequenceContracts
  result_policy : String
  registrations : NativeLocalModelRegistrations
  claimant : String
  clock : () -> String
}

///|
/// Validate the same complete inventory before publishing a Model wait and
/// before claiming it. The registered plan supplies Graph providers on both paths.
/// Keyed inputs still require a separate, retained acquisition proof.
fn effect_model_resume_inputs_match(
  materials : @host.ClientEffectRunMaterials,
  compiled : @host.ClientCompiledRun,
) -> Bool {
  let graphs = materials.compilation.compiled.infers
  @host.client_compiled_run_matches_effect(
    compiled,
    materials.prepared,
    materials.compilation,
  ) &&
  !graphs.is_empty() &&
  effect_model_lookup_material(materials) is Ok(_)
}

///|
priv struct NativeModelLookupOccurrence {
  at : (Int32, Int32, Int32)
  model : Int32
  graph : @host.ClientInferPlanGraph
  keyed : @host.ClientKeyedAcquisition
  holding : Ref[@host.ClientKeyedLookupInput?]
  mut physical : (String, String)?
  mut dependencies : Array[@publication.CapturedEffectDependencyBody]?
  mut identity : @host.ClientKeyedLookupRequestIdentity?
}

///|
fn NativeLocalFileEffectWork::model_lookup(
  self : Self,
  graph : @host.ClientInferPlanGraph,
) -> NativeModelLookupOccurrence? {
  self.model_lookups
  .iter()
  .find_first(item => {
    @host.client_infer_occurrence_matches_keyed_source(
      graph.occurrence,
      item.keyed,
    )
  })
}

///|
/// One holding per acquisition, independent of the number of consumers.
/// A Result edge does not acquire the producer's source a second time.
fn effect_model_lookup_material(
  materials : @host.ClientEffectRunMaterials,
) -> Result[Array[NativeModelLookupOccurrence], Unit] {
  let occurrences : Array[NativeModelLookupOccurrence] = []
  for index, graph in materials.compilation.compiled.infers {
    match
      @host.select_client_effect_composed_model_keyed_acquisition(
        materials.prepared,
        graph,
      ) {
      Ok(None) => continue
      Ok(Some(keyed)) if @host.client_infer_plan_native_keyed_read_profile(
          graph,
        )
        is Some(profile) &&
        @host.client_keyed_acquisition_coordinates(keyed)
        is Some((stage, owner, step)) => {
        let at = (stage, owner, step)
        if occurrences.iter().find_first(previous => previous.at == at)
          is Some(previous) {
          guard physical_equal(
              @host.client_keyed_acquisition_check(previous.keyed),
              @host.client_keyed_acquisition_check(keyed),
            ) &&
            @host.client_infer_plan_native_keyed_read_profile(previous.graph)
            is Some(original_profile) &&
            @publication.publication_contract_identity(original_profile) ==
            @publication.publication_contract_identity(profile) else {
            return Err(())
          }
        } else {
          occurrences.push({
            at,
            model: index,
            graph,
            keyed,
            holding: Ref(None),
            physical: None,
            dependencies: None,
            identity: None,
          })
        }
      }
      _ => return Err(())
    }
  }
  // Plan task/step order owns both physical receipt ranges and the saved
  // Source ordinals, regardless of which Model mentions an acquisition first.
  occurrences.sort_by((left, right) => {
    if left.at.1 == right.at.1 {
      left.at.2.compare(right.at.2)
    } else {
      left.at.1.compare(right.at.1)
    }
  })
  Ok(occurrences)
}

///|
priv enum NativeEffectModelResumeOriginal {
  ApprovedEffectModel(NativeClaimedModelResume, NativeLocalModelApproval)
  SettledEffectModel(NativeSettledModelCompletion, NativeModelSourceInventory)
}

///|
/// The surrounding Works retain the compiler order and their original
/// replay or waiting roles. A settled replay carries no dispatch approval.
pub struct NativeEffectModelResume {
  priv active : Int32
  priv works : Array[NativeClientMockModelWork]
  priv original : NativeEffectModelResumeOriginal
}

///|
fn NativeEffectModelResume::source_captures(
  self : Self,
) -> NativeModelSourceInventory {
  match self.original {
    ApprovedEffectModel(claim, _) => claim.original.source_captures
    SettledEffectModel(_, captures) => captures
  }
}

///|
fn NativeEffectModelResume::matches_work(
  self : Self,
  work : NativeClientMockModelWork,
) -> Bool {
  guard physical_equal(self.claimed(), work) &&
    work.resumption is Some({ mode: ClaimedModel, owner, .. }) else {
    return false
  }
  match (self.original, owner) {
    (ApprovedEffectModel(original, _), CheckpointOwner(selected)) =>
      original.permits_entry && physical_equal(original, selected)
    (SettledEffectModel(original, _), SettledOwner(selected)) =>
      original.saved.inventory.is_complete() &&
      physical_equal(original, selected)
    _ => false
  }
}

///|
fn NativeEffectModelResume::claimed(self : Self) -> NativeClientMockModelWork {
  self.works[self.active]
}

///|
pub struct NativeOriginalModelResumeExecution {
  plan : NativeOriginalModelHttpRecoveryPlan
  original : @host.ClientModelResumePreparationOriginal
  work : NativeClientMockModelWork
  priv works : Array[NativeClientMockModelWork]
  priv reads : NativeLocalModelReadOwnership?
  priv owner : NativeModelCompletionOwner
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
  OriginalEffectModelResumeReady
  OriginalModelResumeObserved(NativeClientSavedRunState)
  OriginalModelResumeNotClaimed(@host.ClientModelResumeClaim)
}

///|
pub fn NativeClientSavedRunState::model_resume_observation(
  self : Self,
) -> NativeOriginalModelResumeStart {
  OriginalModelResumeObserved(self)
}

///|
/// Store contention keeps the original producer in charge. The caller can
/// reobserve the authorized Run only once its own failed acquisition returns.
pub fn native_model_resume_after_store_open_refusal(
  issue : @publication_store.NativePublicationStoreIssue,
) -> NativeOriginalModelResumeStart? {
  match issue {
    Filesystem(AdvisoryLockHeld) =>
      Some(OriginalModelResumeNotClaimed(ModelClaimBusy))
    _ => None
  }
}

///|
/// A claim that requires an observation cannot enter new Model work.
/// Read the same Run using the current subject and the already opened Store.
fn[Input] NativeLocalJournalCapture::observe_model_resume_in_original_read(
  self : Self,
  selected : NativeLocalCheckpointSelection,
  request : NativeOriginalModelResumeRequest[Input],
) -> Result[NativeClientSavedRunState, NativeOriginalModelResumeIssue] {
  let scope = @host.client_request_authority_scope_cid(selected.request())
  let definition = selected.run_definition_cid()
  let now = @values.timestamp_epoch_milliseconds((request.clock)())
  guard now is Some(now) else { return Err(ResumeJournal(InvalidInput)) }
  let original = match request.account_source {
    LocalModelAccount => {
      let (principal, connection) = request.subjects
      self
      .admit_run_read_in_original_read(principal, connection)
      .map_err(installed_run_read_admission_issue)
      .bind(authority => {
        self
        .lookup_retained_local_run_in_original_read(
          authority,
          request.namespace_id,
          scope,
          definition,
        )
        .map(value => (authority, value.0))
      })
    }
    ResumedHttpsModelAccount(principal, account) => {
      guard account() is Some(wire) else {
        return Err(ResumeJournal(Journal(AuthorizationDenied)))
      }
      self
      .select_configured_https_saved_run_in_original_read(
        principal,
        wire,
        request.namespace_id,
        scope,
        definition,
      )
      .map(value => (value.0, value.1))
    }
    SubmittedHttpsModelAccount(_) => Err(Journal(AuthorizationDenied))
  }
  original
  .map_err(cause => ResumeJournal(cause))
  .bind(value => {
    let (authority, original) = value
    self
    .restore_status_original_in_original_read(
      authority,
      original,
      now.to_double(),
      model_store=Some((request.store, request.namespace_id, request.operation)),
    )
    .map_err(cause => ResumeJournal(cause))
    .bind(state => state.map_err(cause => ResumeObservation(cause)))
  })
}

///|
/// Compile, claim, and attach the same retained Model task under its original
/// Request. The frontend holds each acquired child before the next operation
/// can fail and supplies the original authorization and physical receiver.
pub fn[Input, Issue] NativeLocalJournalCapture::prepare_original_model_resume_driver(
  self : Self,
  runtime : NativeLocalPackagedRuntime,
  selection : NativeOriginalModelResumeStoreSelection,
  request : NativeOriginalModelResumeRequest[Input],
  approval : (
    @host.ClientModelResumePreparationOriginal,
    @host.ClientCompiledRun,
  ) -> Result[NativeLocalModelApproval, Issue],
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
  file_admission~ : ((
    NativeOriginalModelResumeRequest[Input],
    NativeWholeModelRecovery,
    (NativeLocalModelReadOwnership) -> Unit,
    (@local.ClientInstalledManagedRun) -> Unit,
  ) -> Result[@local.ClientInstalledManagedRun, Issue])? = None,
  adopt_effect~ : ((
    @host.ClientModelResumePreparationOriginal,
    @host.ClientEffectRunMaterials,
    NativeEffectModelResume,
  ) -> Result[Unit, Issue])? = None,
) -> Result[NativeOriginalModelResumeStart, Issue] {
  guard request.store_record_bytes > 0L &&
    request.store_record_bytes <= 2147483647L else {
    return Err(issue(ResumeStoreRecordLimit))
  }
  let selected = selection.selected
  if selection.action is ReadOriginalModelProof {
    return self
      .observe_model_resume_in_original_read(selected, request)
      .map(saved => saved.model_resume_observation())
      .map_err(issue)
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
        request.registrations,
        request.claimant,
        approval,
        () => {
          operation
          .enter_business_from_original_read()
          .map_err(store_issue)
          .bind(_ => {
            let compiled = Ok(
              prepare_native_saved_model_request(
                self,
                request.parent,
                request.input,
                selected.request(),
                selected.run_definition_cid(),
                saved,
              ),
            ) catch {
              cause => Err(issue(ResumeRequest(cause)))
            }
            operation
            .finish_original_business(compiled, store_issue)
            .bind(prepared => {
              if prepared.0 is EffectMaterials(materials) &&
                (
                  adopt_effect is None ||
                  !effect_model_resume_inputs_match(materials, prepared.2)
                ) {
                @host.clear_prepared_client_effect_custody_after_cleanup(
                  materials.prepared,
                )
                Err(issue(ResumeFileUnavailable))
              } else if @host.prepared_client_has_checked_sources(
                  prepared.2.owner,
                ) &&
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
        registered=self.registered_model_recovery_selector(runtime),
      )
    },
    cause => issue(ResumeJournal(cause)),
    account_source=request.account_source,
  )
  .bind(pair => {
    let (recovery, continuation) = pair
    let claim = match continuation {
      RunOriginalModel(claim) => claim
      StoppedOriginalModel(_)
      | OriginalModelNotClaimed(@host.ModelClaimNeedsObservation) =>
        return self
          .observe_model_resume_in_original_read(selected, request)
          .map(saved => saved.model_resume_observation())
          .map_err(issue)
      OriginalModelNotClaimed(reason) =>
        return Ok(OriginalModelResumeNotClaimed(reason))
    }
    if recovery.plan.materials is EffectMaterials(materials) {
      guard adopt_effect is Some(adopt) else {
        return Err(issue(ResumeFileUnavailable))
      }
      return self
        .prepare_original_effect_model_completion(
          runtime,
          request,
          recovery.plan,
          recovery.original,
          ApprovedEffectModel(claim, recovery.approval),
          retain_work,
          issue,
        )
        .bind(model => adopt(recovery.original, materials, model))
        .map(_ => OriginalEffectModelResumeReady)
    }
    self
    .prepare_original_model_completion_work(
      runtime,
      request,
      recovery.plan,
      recovery.original,
      CompleteCheckpointModel(selected, claim, recovery),
      provider,
      retain_reads,
      retain_managed,
      retain_work,
      issue,
      model_issue,
      operation_issue,
      file_admission,
    )
    .map(execution => OriginalModelResumeReady(execution))
  })
}

///|
/// Restore the same scheduled Effect Work from the authenticated Model owner.
/// Any new Model Entry still needs the original Run and its own current Allow.
fn[Input, Issue] NativeLocalJournalCapture::prepare_original_effect_model_completion(
  self : Self,
  runtime : NativeLocalPackagedRuntime,
  request : NativeOriginalModelResumeRequest[Input],
  plan : NativeOriginalModelHttpRecoveryPlan,
  saved : @host.ClientModelResumePreparationOriginal,
  original : NativeEffectModelResumeOriginal,
  retain_work : (NativeClientMockModelWork) -> Unit,
  issue : (NativeOriginalModelResumeIssue) -> Issue,
) -> Result[NativeEffectModelResume, Issue] {
  let (owner, bound_request) = match original {
    ApprovedEffectModel(claim, _) =>
      (CheckpointOwner(claim), claim.selected.request())
    SettledEffectModel(settled, _) => (SettledOwner(settled), settled.request)
  }
  let (principal, connection) = request.subjects
  self
  .attach_original_model_http_resume_in_original_read(
    runtime,
    plan,
    bound_request,
    saved.definition,
    owner,
    request.operation,
    request.store,
    principal,
    connection,
    request.namespace_id,
    request.clock,
    retain_work,
    request.account_source,
  )
  .map_err(cause => issue(ResumeWork(cause)))
  .bind(pair => {
    let (active, works) = pair
    let result : NativeEffectModelResume = { active, works, original, }
    guard works.get(active) is Some(work) && result.matches_work(work) else {
      return Err(issue(ResumeFileUnavailable))
    }
    Ok(result)
  })
}

///|
priv enum NativeModelCompletionSources {
  NoCompletionSources
  RecordedCompletionSources(NativeModelSourceInventory)
}

///|
priv enum NativeOriginalModelCompletionInputs {
  CompleteCheckpointModel(
    NativeLocalCheckpointSelection,
    NativeClaimedModelResume,
    NativeOriginalModelHttpRecovery,
  )
  CompleteSettledModel(
    NativeSettledModelCompletion,
    NativeModelCompletionSources,
  )
}

///|
fn[Input, Issue] NativeLocalJournalCapture::prepare_original_model_completion_work(
  self : Self,
  runtime : NativeLocalPackagedRuntime,
  request : NativeOriginalModelResumeRequest[Input],
  plan : NativeOriginalModelHttpRecoveryPlan,
  saved : @host.ClientModelResumePreparationOriginal,
  original : NativeOriginalModelCompletionInputs,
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
  file_admission : ((
    NativeOriginalModelResumeRequest[Input],
    NativeWholeModelRecovery,
    (NativeLocalModelReadOwnership) -> Unit,
    (@local.ClientInstalledManagedRun) -> Unit,
  ) -> Result[@local.ClientInstalledManagedRun, Issue])?,
) -> Result[NativeOriginalModelResumeExecution, Issue] {
  let definition = saved.definition
  // Restoration bound the managed Request to the selected checkpoint's
  // identity. The claim keeps its separately read identity for Journal work.
  let (owner, restored_request, sources) = match original {
    CompleteCheckpointModel(selected, claim, _) =>
      (
        CheckpointOwner(claim),
        selected.request(),
        RecordedCompletionSources(claim.original.source_captures),
      )
    CompleteSettledModel(settled, sources) =>
      (SettledOwner(settled), settled.request, sources)
  }
  let operation = request.operation
  let store = request.store
  let (principal, connection) = request.subjects
  let store_issue = cause => issue(ResumeStore(cause))
  let read_owner : Ref[NativeLocalModelReadOwnership?] = Ref(None)
  let keep_reads = reads => {
    read_owner.val = Some(reads)
    retain_reads(reads)
  }
  let admitted = if @host.prepared_client_has_checked_sources(
      plan.compiled.owner,
    ) {
    guard file_admission is Some(admit) &&
      sources is RecordedCompletionSources(captures) else {
      return Err(issue(ResumeFileUnavailable))
    }
    let recovery = {
      request: restored_request,
      definition,
      plan,
      owner,
      captures,
      project_source_selection: saved.project_source_selection,
    }
    admit(request, recovery, keep_reads, managed => {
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
          restored_request,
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
          // the failure observer, and a pending physical return of the same Work.
          record_headers: 4L,
          reference_slots: 10L,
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
      restored_request,
      definition,
      owner,
      operation,
      store,
      principal,
      connection,
      request.namespace_id,
      request.clock,
      retain_work,
      request.account_source,
    )
    .map_err(cause => issue(ResumeWork(cause)))
    .bind(pair => {
      let (active, works) = pair
      let work = works[active]
      let terminal : Ref[NativeResumedModelPublication?] = Ref(None)
      let observe_terminal = (
        model : NativeClientMockModelWork,
        physical_stop_confirmed : Bool,
      ) => {
        if terminal.val is Some(publication) {
          if publication.awaiting_http_stop is Some(_) {
            return
          }
          if requirements is Some(_) &&
            physical_stop_confirmed &&
            model.terminal_evidence() is Some(AwaitingStop) {
            publication.awaiting_http_stop = Some(model)
            return
          }
          model.retain_scheduled_http_terminal(
            operation,
            publication.publisher,
            publication.reference,
            connection,
            model_issue,
            operation_issue,
            physical_stop_confirmed,
          )
        }
      }
      let driver = work.original_model_execution_driver(
        operation,
        store,
        request.store_record_bytes,
        () => Err(@local.Fenced),
        model_issue,
        operation_issue,
        () => {
          work.observe_scheduled_model_terminal(
            read_owner.val.bind(reads => reads.file_children_closed()),
            observe_terminal,
          )
        },
        file_reads=read_owner.val,
      )
      let driver = if works.length() == 1 {
        driver
      } else if owner is SettledOwner(initial) {
        guard read_owner.val is Some(reads) &&
          initial.saved.inventory.can_resume_direct_group() else {
          return Err(issue(ResumeFileUnavailable))
        }
        let drivers = works.map(model => {
          model.original_model_execution_driver(
            operation,
            store,
            request.store_record_bytes,
            () => Err(@local.Fenced),
            model_issue,
            operation_issue,
            () => model.observe_scheduled_model_terminal(None, observe_terminal),
            initial_publication=() => {
              terminal.val.map(value => (initial.submitted, value.publisher))
            },
          )
        })
        reads.scheduled_driver(index => drivers.get(index))
      } else {
        guard read_owner.val is Some(reads) &&
          original is CompleteCheckpointModel(selected, claim, recovery) else {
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
            request.store_record_bytes,
            request.subjects,
            request.clock,
            model_issue,
            operation_issue,
            observe_terminal,
            () => terminal.val.map(publication => publication.publisher),
          ) {
          Ok(value) => value
          Err(cause) => return Err(issue(ResumeWork(cause)))
        }
      }
      Ok({
        plan,
        original: saved,
        owner,
        managed,
        requirements,
        work,
        works,
        reads: read_owner.val,
        driver,
        operation,
        store,
        request: restored_request,
        subjects: request.subjects,
        namespace_id: request.namespace_id,
        contracts: request.contracts,
        clock: request.clock,
        terminal,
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
  retain_publication : ((NativeLocalValuesPublicationStage) -> Unit)?,
  yield_turn~ : async () -> Bool noraise = () => true,
) -> Result[NativeCompletedOriginalModelWork, NativeClientValuesWorkFailure]? noraise {
  guard self.requirements is Some(requirements) else { return None }
  let (principal, connection) = self.subjects
  let plan = self.plan
  host
  .open_original_values_work(
    self.operation,
    principal,
    connection,
    self.request,
    plan.compiled.owner,
    plan.compiled,
    self.original.definition,
    self.contracts,
    assets.values,
    Some(assets.fragment),
    assets.ordered,
    requirements,
    content=self.reads.bind(reads => {
      self.terminal.val.bind(terminal => {
        retain_publication.map(retain => {
          ModelContentRun(
            reads,
            self.works,
            terminal.publisher,
            terminal.run.retention,
            retain,
          )
        })
      })
    }),
    managed=Some(self.managed),
    publisher=self.terminal.val.map(value => value.publisher),
    decision_store=Some(self.store),
    scheduled_model=Some(self.driver),
    schedule_clock~,
    yield_turn~,
    resumed_model=Some((self.owner, self.namespace_id, self.clock)),
    retain_opened=Some(retain_opened),
  )
  .map(opened => {
    complete_original_model_values_work(
      opened,
      @publication.captured_effect_dependency_body_cid(
        self.original.result_policy,
      ),
    )
  })
}

///|
pub(all) enum NativeCompletedOriginalModelWork {
  WaitingOriginalModel(String)
  CompletedOriginalEffectModel(NativeModelResumeReply?)
  CompletedOriginalModelValues(NativeClientValuesWork, String)
  CompletedOriginalWholeModelFiles(NativeClientRelationFileWork, Array[String])
  DeferredOriginalModelRefusal
  DeferredOriginalFileSourceRefusal(NativeClientSourceWorkIssue)
  UnresolvedOriginalModel
  ObservedOriginalModelRefusal(NativeClientSavedRunState)
}

///|
pub fn complete_original_model_values_work(
  opened : Result[NativeClientValuesWork, NativeClientValuesWorkFailure],
  result_policy_cid : String,
) -> Result[NativeCompletedOriginalModelWork, NativeClientValuesWorkFailure] {
  match opened {
    Ok(work) => Ok(CompletedOriginalModelValues(work, result_policy_cid))
    Err(failure) if failure.issue is Execution(ModelApprovalPending(wire)) =>
      Ok(WaitingOriginalModel(wire))
    Err(failure) => Err(failure)
  }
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
/// The managed driver projects Model failures to a shared compute issue.
/// Require the original typed cause as well as that driver's failure.
/// Journal and transport cleanup failures still belong to their own owner.
fn restored_unknown_failure(
  failure : NativeClientValuesWorkIssue,
  original : NativeClientMockModelIssue?,
) -> Bool {
  match (failure, original) {
    (
      Execution(Driver(Configuration(ComputeUnsupported))),
      Some(Model(@infer.Model(@model.UnknownCalls))),
    ) => true
    (Execution(Fenced), Some(Capture(@model.UnknownCalls))) => true
    _ => false
  }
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
  original_model_issue~ : () -> NativeClientMockModelIssue?,
  retain_publication~ : (NativeLocalValuesPublicationStage) -> Unit,
  yield_turn~ : async () -> Bool noraise = () => true,
) -> Result[NativeCompletedOriginalModelWork, NativeOriginalModelDriveIssue] noraise {
  self.operation.with_original_controlled_work(
    self.namespace_id,
    @host.client_request_authority_scope_cid(self.request),
    @publication.publication_contract_identity(self.original.definition),
    async fn() noraise {
      if file is Some(original) {
        guard self.terminal.val is Some(publication) else {
          return Err(ModelFileWork(FileWorkSourceBinding))
        }
        let entry = match
          original.entry.with_original_model_publication(
            publication.publisher,
            publication.reference,
            retain_publication,
          ) {
          Ok(entry) => entry
          Err(issue) => return Err(ModelFileWork(issue))
        }
        return match
          self.open_whole_file_work(
            host,
            original.file,
            entry,
            original.generations,
            original.attempt,
            original.reads,
            original.retention,
            retain_model_issue,
            yield_turn~,
          ) {
          Err(LocalExecution(issue)) if restored_unknown_failure(
              Execution(issue),
              original_model_issue(),
            ) &&
            restored_unknown_work(self.works) is Some(_) =>
            Ok(UnresolvedOriginalModel)
          Ok(work) => Ok(work)
          Err(issue) => Err(ModelFileWork(issue))
        }
      }
      match
        self.open_values_work(
          host,
          assets,
          now,
          retain_values,
          Some(retain_publication),
          yield_turn~,
        ) {
        Some(Ok(work)) => Ok(work)
        Some(Err(failure)) if restored_unknown_failure(
            failure.issue,
            original_model_issue(),
          ) &&
          restored_unknown_work(self.works) is Some(_) =>
          Ok(UnresolvedOriginalModel)
        Some(Err(failure)) => {
          if self.reads is Some(reads) && self.terminal.val is Some(publication) {
            match
              reads.retain_values_input_refusal(
                self.operation,
                publication.publisher,
                publication.reference,
                failure,
                self.works,
                self.clock,
                retain_publication,
              ) {
              Ok(RecordedModelInputRefusal(state)) =>
                return Ok(ObservedOriginalModelRefusal(state))
              Ok(NoModelInputRefusal | DeferredModelInputRefusal) => ()
              Err(issue) => return Err(ModelBusiness(issue))
            }
          }
          Err(ModelValuesWork(failure))
        }
        None => Err(ModelValuesUnavailable)
      }
    },
    issue => ModelBusiness(issue),
    publication_store=self.store,
    // Only the single resumed Values Work can attest to its returned HTTP
    // attempt here. File and grouped drivers own additional physical children.
    finish_cancellation=Some(() => {
      guard file is None &&
        self.works is [work] &&
        work.claimed_model_resume() is Some(_) &&
        self.terminal.val is Some(publication) else {
        return Ok(None)
      }
      let stage : NativeOriginalModelCancellation = {
        work,
        publisher: publication.publisher,
        reference: publication.reference,
      }
      // Preserve the primary driver failure. Any Model cleanup issue goes
      // to its original owner, and the saved Run carries the cancellation.
      match
        stage.finish_acknowledged_http_cancellation(
          self.operation,
          issue => {
            retain_model_issue(issue)
            None
          },
          issue => Some(issue),
          issue => Some(StoreOperationCapture(issue)),
        ) {
        Err(Some(issue)) => Err(ModelBusiness(issue))
        Err(None) | Ok(_) => Ok(None)
      }
    }),
    entered_business~,
  )
}

///|
/// Drive the restored File inputs on the same acknowledged Model execution.
async fn NativeOriginalModelResumeExecution::open_whole_file_work(
  self : Self,
  host : NativeLocalHostConnection,
  file : NativeLocalFileRun,
  entry : NativeOriginalWholeModelFileEntry,
  generations : Array[String],
  attempt : String,
  reads : NativeLocalModelReadOwnership,
  retention : @publication.PublicationContract,
  retain_issue : (NativeClientMockModelIssue) -> Unit,
  yield_turn~ : async () -> Bool noraise = () => true,
) -> Result[NativeCompletedOriginalModelWork, NativeClientSourceWorkIssue] noraise {
  let plan = self.plan
  match
    host.journal.validate_prepared_run_binding(
      self.request,
      plan.compiled.owner,
      plan.compiled,
      self.original.definition,
    ) {
    Err(issue) => return Err(Journal(issue))
    Ok(_) => ()
  }
  file.drive_original_whole_model(
    host,
    self.operation,
    self.store,
    entry,
    generations,
    attempt,
    self.clock,
    self.driver,
    reads,
    self.works,
    retention,
    retain_issue,
    yield_turn~,
  )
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
  priv models : Array[NativeClientMockModelWork]
  priv mut awaiting_http_stop : NativeClientMockModelWork?
  priv graphs : Array[@host.ClientInferPlanGraph]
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
  let plan = self.plan
  let saved = self.original
  if self.requirements is None &&
    host.journal.validate_prepared_run_binding(
      self.request,
      plan.compiled.owner,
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
      plan.compiled.owner,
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
          models: self.works,
          awaiting_http_stop: None,
          graphs: plan.graphs,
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
    self.result_payload_bytes,
    self.authoring,
    self.intent,
    self.occurrence,
    retain,
    refuse_model,
    refuse,
  )
}
