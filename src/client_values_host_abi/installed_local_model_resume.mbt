///|
/// Continue Model work or settle the retained File Effect in its original Read.
fn[Reply] drive_installed_local_reconciliation(
  lease : InstalledLocalSdkLease,
  reference : InstalledLocalRunRef,
  now : Double,
  answer_origin : @installed_host.NativeLocalCheckpointAnswerOrigin,
  ports : @installed_host.NativeLocalRunReconciliationPorts[Reply],
) -> Result[Reply, InstalledLocalRuntimeIssue] {
  let attached = match answer_origin {
    @installed_host.ConfiguredHttpsCheckpointAnswer(_, _, _) => None
    @installed_host.AdoptedLocalCheckpointAnswer => Some(lease.connection)
  }
  with_installed_checkpoint_store(lease.original, attached, (
    original,
    work,
    journal,
    runtime,
  ) => {
    let policy = match
      installed_checkpoint_run_policy(journal, runtime, answer_origin) {
      Ok(policy) => policy
      Err(Adoption(issue)) =>
        return answer_origin
          .observe_reconciliation_after_policy_refusal(issue, ports)
          .map_err(issue => Adoption(issue))
      Err(issue) => return Err(issue)
    }
    guard policy.sdk_publication_store() is Some(installation) &&
      installation.namespace_id == reference.namespace_id else {
      return Err(Adoption(CustodyLost))
    }
    journal.reconcile_original_run_in_original_read(
      policy.subjects(),
      installation.namespace_id,
      reference.scope,
      reference.definition_cid,
      now,
      installed_reconciliation_recovery(
        original, work, journal, runtime, policy, installation, now,
      ),
      ports,
    )
  })
}

///|
/// Select the unpublished stop under the current RunRead before opening
/// the Store or constructing an Effect continuation.
fn recover_effect_stop_before_claim(
  original : InstalledLocalRuntime,
  work : InstalledLocalCheckpointAnswerWork,
  journal : @installed_host.NativeLocalJournalCapture,
  runtime : @installed_host.NativeLocalPackagedRuntime,
  policy : @installed_host.NativeLocalRunPolicyBinding,
  installation : @client.ClientLocalRunInstallationData,
  reference : InstalledLocalRunRef,
  now : Double,
) -> Result[
  @installed_host.NativeClientSavedRunState?,
  InstalledLocalRuntimeIssue,
] {
  let (principal, connection) = policy.subjects()
  journal.recover_unpublished_effect_stop_in_original_read(
    principal,
    connection,
    reference.scope,
    reference.definition_cid,
    reference.namespace_id,
    installed_reconciliation_recovery(
      original, work, journal, runtime, policy, installation, now,
    ),
    pending_only=true,
  )
}

///|
/// Loan the same Store and publication operation for a selected saved stop.
fn installed_reconciliation_recovery(
  original : InstalledLocalRuntime,
  work : InstalledLocalCheckpointAnswerWork,
  journal : @installed_host.NativeLocalJournalCapture,
  runtime : @installed_host.NativeLocalPackagedRuntime,
  policy : @installed_host.NativeLocalRunPolicyBinding,
  installation : @client.ClientLocalRunInstallationData,
  now : Double,
) -> @installed_host.NativeLocalCancelledSaveRecovery[
  InstalledLocalRuntimeIssue,
] {
  let (principal, connection) = policy.subjects()
  let at = @values.epoch_milliseconds_timestamp(now.to_int64())
  {
    clock: () => at.unwrap_or(""),
    bind_publisher: (request, definition) => {
      guard at is Some(_) && journal.original_host() is Some(host) else {
        return Err(Adoption(CustodyLost))
      }
      work.with_store(original, runtime, journal, installation, store => {
        guard work.publication_store.operation is Some(operation) else {
          return Err(Adoption(OriginalResourceScopePending))
        }
        host
        .bind_original_run_publisher(
          operation,
          principal,
          connection,
          request,
          definition,
          policy.run_installation_name(),
          store,
          journal_operation=Some(operation),
          sdk_policy=Some(policy),
        )
        .map_err(issue => Submission(Publisher(issue)))
      })
    },
    read_error: issue => Adoption(issue),
    save_error: issue => Adoption(issue),
  }
}

///|
priv struct InstalledLocalModelResumeOriginal {
  submission : InstalledLocalSubmission
  input : InstalledLocalSubmissionInput
  store : @local_store.Store
  operation : @installed_host.NativeLocalStoreOperation
  policy : @installed_host.NativeLocalRunPolicyBinding
  installation : @client.ClientLocalRunInstallationData
}

///|
fn open_installed_model_completion_request(
  original : InstalledLocalRuntime,
  connection : @host.ClientLocalConnectionLease,
  journal : @installed_host.NativeLocalJournalCapture,
  runtime : @installed_host.NativeLocalPackagedRuntime,
  policy : @installed_host.NativeLocalRunPolicyBinding,
  installation : @client.ClientLocalRunInstallationData,
  input : InstalledLocalSubmissionInput,
  retain : (InstalledLocalSubmission) -> Unit,
  replacing~ : InstalledLocalSubmissionSlot? = None,
) -> Result[InstalledLocalModelResumeOriginal, InstalledLocalSubmissionIssue] {
  let resource_policy = @client.client_local_resource_policy()
  let limits = installation.request_limits
  guard original.read.prepare_local_request_scope(input) is Some(scope) else {
    return Err(Configuration)
  }
  let submission = new_installed_local_submission(connection, scope)
  submission.model.evaluation = original.evaluation
  match replacing {
    Some(slot) => slot.work = submission
    None => ignore(original.retain_submission(submission))
  }
  retain(submission)
  journal
  .suspend_original_read_for_preparation()
  .map_err(issue => InstalledLocalSubmissionIssue::Journal(issue))
  .bind(_ => {
    let prepared = submission.begin_request_preparation(
      input, resource_policy, limits,
    )
    let returned = journal.resume_original_read_after_preparation()
    prepared.bind(_ => {
      returned.map_err(issue => InstalledLocalSubmissionIssue::Journal(issue))
    })
  })
  .bind(_ => {
    guard scope.retained_execution() is Some(execution) else {
      return Err(Configuration)
    }
    submission.publication_store.open(
      runtime,
      journal,
      installation,
      original.root_primitives,
      execution~,
    )
  })
  .bind(store => {
    guard submission.publication_store.operation is Some(operation) else {
      return Err(Configuration)
    }
    Ok({ submission, input, store, operation, policy, installation, })
  })
}

///|
fn InstalledLocalSdkLease::handoff_retained_original_model(
  self : Self,
  selected : @installed_host.NativeLocalCheckpointSelection,
  now : () -> Double,
  ports : InstalledLocalCheckpointPorts,
  answer_origin : @installed_host.NativeLocalCheckpointAnswerOrigin,
) -> Result[
  @installed_host.NativeOriginalModelResumeStart,
  InstalledLocalRuntimeIssue,
] {
  guard self.original.runtime is Some(runtime) &&
    self.original.journal is Some(journal) &&
    self.original.retained is Some(retained) &&
    runtime.installed_assets() is Ok((assets, contracts)) else {
    return Err(Submission(Environment))
  }
  let claimant = @host.generate_local_opaque_cid(
    count => self.original.crypto.random_bytes(count),
    nonce => Ok(@sha.hex(nonce)),
  ).map_err(issue => Crypto(issue))
  let claimant = match claimant {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let clock = () => {
    let observed = now()
    if observed.is_nan() || observed.is_inf() {
      ""
    } else {
      @values.epoch_milliseconds_timestamp(observed.to_int64()).unwrap_or("")
    }
  }
  let owner : Ref[InstalledLocalSubmission?] = Ref(None)
  guard journal.lend_original_read_metadata() is Some(metadata) else {
    return Err(Adoption(OriginalResourceScopePending))
  }
  let observed = journal
    .with_original_read(
      host => {
        guard self.connection.is_open() else {
          return Err(Adoption(OriginalResourceScopePending))
        }
        let policy = match
          installed_checkpoint_run_policy(journal, runtime, answer_origin) {
          Ok(value) => value
          Err(issue) => return Err(issue)
        }
        guard policy.sdk_publication_store() is Some(installation) else {
          return Err(Adoption(CustodyLost))
        }
        let (principal, connection) = policy.subjects()
        let selected_work = match
          journal.select_original_model_resume_in_original_read(
            selected,
            principal,
            connection,
            installation.namespace_id,
            clock(),
          ) {
          Ok(@installed_host.ObserveOriginalModelResume(saved)) =>
            return Ok(saved.model_resume_observation())
          Ok(@installed_host.OpenOriginalModelResumeStore(work)) => work
          Err(issue) => return Err(Adoption(issue))
        }
        let original = self.original
        guard original.foreground_submission() is None &&
          original.saved_read is None &&
          original.checkpoint_answer is None else {
          return Err(Adoption(OriginalResourceScopePending))
        }
        open_installed_model_completion_request(
          original,
          self.connection,
          journal,
          runtime,
          policy,
          installation,
          { admitted_intent: Some(selected_work.intent()), },
          submission => {
            submission.read_metadata = Some((journal, metadata))
            owner.val = Some(submission)
          },
        )
        .map_err(issue => {
          match issue {
            Journal(cause) => Adoption(cause)
            _ => Submission(issue)
          }
        })
        .bind(original => {
          let submission = original.submission
          guard submission.parent is Some(parent) else {
            return Err(Submission(Configuration))
          }
          journal
          .prepare_original_model_resume_driver(
            runtime,
            selected_work,
            {
              parent,
              input: original.input,
              operation: original.operation,
              store: original.store,
              subjects: original.policy.subjects(),
              account_source: match answer_origin {
                @installed_host.ConfiguredHttpsCheckpointAnswer(
                  principal,
                  account,
                  _,
                ) =>
                  @installed_host.ResumedHttpsModelAccount(principal, () => {
                    account(principal)
                  })
                @installed_host.AdoptedLocalCheckpointAnswer =>
                  @installed_host.LocalModelAccount
              },
              namespace_id: original.installation.namespace_id,
              store_record_bytes: original.installation.store_record_bytes,
              contracts,
              result_policy: "sha256:" +
              @sha.hex(@utf8.encode(assets.result_policy)),
              registrations: journal.model_registrations(
                retained.operator_model_http_installations().unwrap_or([][:]),
              ),
              claimant,
              clock,
            },
            (saved, compiled) => {
              journal
              .adopted_sdk_model_recovery_approval_in_original_read(
                runtime,
                original.policy,
                saved,
                compiled.owner,
                submission.file,
              )
              .map_err(issue => ModelApproval(issue))
            },
            (plan, index, prefix, suffix) => {
              submission.original_model_provider(
                plan.graphs[index],
                plan.bounds[index],
                index,
                prefix,
                suffix,
              )
            },
            reads => submission.model.reads = Some(reads),
            (managed, _) => {
              submission.managed = Some(managed)
              submission.parent = None
            },
            work => submission.model.retain_model_work(work),
            installed_model_resume_issue,
            issue => {
              if submission.model.issue is None {
                submission.model.issue = Some(issue)
              }
              @client.Fenced
            },
            _ => @client.Fenced,
            file_admission=Some(
              submission.whole_model_admission(
                journal,
                runtime,
                original.policy,
                self.original.site_source_ports(),
                self.original.project_files,
              ),
            ),
            adopt_effect=Some((saved, materials, work) => {
              original.prepare_scheduled_effect_work(
                self.original,
                runtime,
                journal,
                selected.reference(),
                contracts,
                ports.site,
                ports.engine,
                saved,
                materials,
                work,
                Some(answer_origin),
                clock,
              )
            }),
          )
          .map_err(issue => {
            match issue {
              SavedRunState(cause) => SavedState(cause)
              _ => Submission(issue)
            }
          })
          .bind(resumed => {
            match resumed {
              @installed_host.OriginalModelResumeReady(execution) =>
                original
                .retain_model_publication(
                  host,
                  journal,
                  selected.reference(),
                  execution,
                  claimant,
                )
                .bind(_ => {
                  original.prepare_scheduled_work(
                    host, journal, execution, assets, claimant,
                  )
                })
                .map_err(issue => Submission(issue))
                .map(_ => {
                  original.submission.model.resume_reference = Some({
                    namespace_id: original.installation.namespace_id,
                    scope: @host.client_request_authority_scope_cid(
                      selected.request(),
                    ),
                    definition_cid: selected.run_definition_cid(),
                  })
                  resumed
                })
              @installed_host.OriginalEffectModelResumeReady => {
                submission.model.resume_reference = Some({
                  namespace_id: original.installation.namespace_id,
                  scope: @host.client_request_authority_scope_cid(
                    selected.request(),
                  ),
                  definition_cid: selected.run_definition_cid(),
                })
                Ok(resumed)
              }
              @installed_host.OriginalModelResumeObserved(_)
              | @installed_host.OriginalModelResumeNotClaimed(_) => Ok(resumed)
            }
          })
        })
      },
      retained_metadata=metadata,
    )
    .map_err(issue => Adoption(issue))
    .bind(value => value)
  guard owner.val is Some(submission) &&
    self.original.submission_slot(submission) is Some(_) else {
    let returned = journal.return_original_read_metadata(metadata)
    return observed.bind(value => {
      if returned {
        Ok(value)
      } else {
        Err(Adoption(OriginalResourceScopePending))
      }
    })
  }
  if observed
    is Ok(
      @installed_host.OriginalModelResumeReady(_)
      | @installed_host.OriginalEffectModelResumeReady,
    ) &&
    submission.model.ready is Some(_) {
    return observed
  }
  let cleanup = submission.close().map_err(issue => Submission(issue))
  if cleanup is Ok(_) {
    self.original.forget_submission(submission)
    if observed is Err(Submission(Store(issue))) &&
      @installed_host.native_model_resume_after_store_open_refusal(issue)
      is Some(pending) {
      return Ok(pending)
    }
  }
  match observed {
    Ok(
      @installed_host.OriginalModelResumeReady(_)
      | @installed_host.OriginalEffectModelResumeReady,
    ) => Err(Submission(Configuration))
    _ => observed.bind(resumed => cleanup.map(_ => resumed))
  }
}

///|
/// Adopt the original registered Effect Plan using the same scoped Store
/// and physical providers already lent by the checkpoint entry.
fn InstalledLocalModelResumeOriginal::prepare_scheduled_effect_work(
  self : Self,
  owner : InstalledLocalRuntime,
  runtime : @installed_host.NativeLocalPackagedRuntime,
  journal : @installed_host.NativeLocalJournalCapture,
  reference : @installed_host.NativeClientSubmissionReference,
  contracts : @client.ClientInstalledSequenceContracts,
  site : NodeConfiguredHttpsSite,
  engine : NodeInstalledEngineLoader,
  saved : @host.ClientModelResumePreparationOriginal,
  materials : @host.ClientEffectRunMaterials,
  model : @installed_host.NativeEffectModelResume,
  answer_origin : @installed_host.NativeLocalCheckpointAnswerOrigin?,
  clock : () -> String,
) -> Result[Unit, InstalledLocalSubmissionIssue] {
  let submission = self.submission
  guard submission.model.ready is None &&
    submission.parent is Some(parent) &&
    submission.scope.original_execution() is Some((arena, execution)) else {
    return Err(Configuration)
  }
  let sizing = if site.has_create_transport() {
    Some(site.registered_create_sizing())
  } else {
    None
  }
  let selection = match
    journal.select_model_effect_in_original_read(
      runtime,
      self.policy,
      self.installation,
      submission.file,
      saved,
      materials,
      sizing,
      contracts,
      model,
      project_files=owner.project_files,
      cooperative=Some(registration => {
        @engine.installed_engine_read(engine, registration)
      }),
    ) {
    Ok(selection) => selection
    Err(ResumeEffectConfiguration) => return Err(Configuration)
    Err(ResumeEffectUnsupported) => return Err(UnsupportedProfile)
    Err(ResumeEffectJournal(issue)) => return Err(Journal(issue))
    Err(ResumeEffectFile(issue)) => return Err(FilePreparation(issue))
    Err(ResumeEffectSelection(issue)) => return Err(Managed(issue))
  }
  let (work, managed) = match
    submission.with_request_preparation(journal, () => {
      selection
      .adopt_resumed_model_work(
        saved,
        materials,
        model,
        parent,
        self.input,
        contracts,
        work => submission.effect_work = Some(work),
      )
      .map(adopted => {
        submission.managed = Some(adopted.1)
        submission.parent = None
        adopted
      })
      .map_err(issue => {
        match issue {
          Plan(cause) | ModelScope(cause) => Managed(cause)
          Body(cause) => RequestBody(cause)
          ProjectPlan(cause) => EffectPreparation(Construction(cause))
          _ => PublicationUnavailable
        }
      })
    }) {
    Ok(adopted) => adopted
    Err(issue) => return Err(issue)
  }
  let writers = match
    selection.bind_resumed_writers(plan => {
      submission
      .bind_file_effect_target(plan, site, runtime, journal, owner)
      .map(target => { target, stop: site.stop_port().unwrap_or(() => ()), })
    }) {
    Ok(writers) => writers
    Err(issue) => return Err(issue)
  }
  let installation = selection.installation
  submission.model.ready = Some(async fn(_now, _yield_turn) noraise {
    let mut proposal = None
    let mut target_issue = None
    let physical = submission.file_effect_ports(
      arena,
      execution,
      owner.root_primitives,
      () => (self.operation, self.store),
      clock,
      issue => if proposal is None { proposal = Some(issue) },
      issue => if target_issue is None { target_issue = Some(issue) },
    )
    let reply = work.run_resumed_model_in_original_read(
      journal,
      managed,
      self.policy,
      self.operation,
      self.store,
      installation,
      saved,
      model,
      answer_origin,
      physical,
      writers,
      reference,
      installation.store_record_bytes.to_int(),
      async fn(model, operation, _) raise Error {
        model.await_cooperative_file_effect_http(operation)
      },
    ) catch {
      issue =>
        return Err(
          installed_local_file_effect_issue(issue, proposal, target_issue),
        )
    }
    Ok(@installed_host.CompletedOriginalEffectModel(reply))
  })
  Ok(())
}

///|
// Retain the exact scheduled Work before returning the original Read. Its
// async driver has not run, even when the Read return itself fails.
fn InstalledLocalModelResumeOriginal::prepare_scheduled_work(
  self : Self,
  host : @installed_host.NativeLocalHostConnection,
  journal : @installed_host.NativeLocalJournalCapture,
  execution : @installed_host.NativeOriginalModelResumeExecution,
  assets : @host.ClientLocalProductAssets,
  claimant : String,
) -> Result[Unit, InstalledLocalSubmissionIssue] {
  let submission = self.submission
  guard submission.model.ready is None else { return Err(Configuration) }
  let file : @installed_host.NativeOriginalModelFileResumeWork? = if submission.file.model_recovery()
    is Some(_) {
    guard submission.model.reads is Some(reads) &&
      submission.model.publication is Some(publication) else {
      return Err(Configuration)
    }
    let (principal, connection) = self.policy.subjects()
    match
      submission.prepare_original_model_file_entry(
        host,
        journal,
        self.operation,
        publication.publisher,
        principal,
        connection,
        execution.request_identity(),
        execution.plan.compiled.owner,
        publication.run,
      ) {
      Ok((entry, generations)) =>
        Some({
          file: submission.file,
          entry,
          generations,
          attempt: claimant,
          reads,
          retention: publication.run.retention,
        })
      Err(issue) => return Err(issue)
    }
  } else {
    None
  }
  submission.model.ready = Some(async fn(now, yield_turn) noraise {
    execution
    .drive_work_in_original_read(
      host,
      assets,
      file,
      now,
      opened => {
        match opened {
          Ok(work) => submission.work = Some(work)
          Err(failure) => submission.work_failure = Some(failure)
        }
      },
      issue => {
        if submission.model.issue is None {
          submission.model.issue = Some(issue)
        }
      },
      _ => (),
      original_model_issue=() => submission.model.issue,
      retain_publication=stage => submission.retain_publication_stage(stage),
      yield_turn~,
    )
    .map_err(issue => {
      match issue {
        ModelBusiness(cause) => StoreOperation(cause)
        ModelValuesUnavailable => UnsupportedProfile
        ModelFileWork(cause) =>
          submission.model.issue
          .map(model => ModelWork(model))
          .unwrap_or(SourceWork(cause))
        ModelValuesWork(cause) =>
          submission.model.issue
          .map(model => ModelWork(model))
          .unwrap_or_else(() => {
            Work(@installed_host.native_client_values_work_failure_issue(cause))
          })
      }
    })
  })
  Ok(())
}

///|
// Run asynchronously only after the synchronous handoff and Read return.
// Close and status still find the original submission, Work and Store.
async fn InstalledLocalSdkLease::drive_retained_original_model_work(
  self : Self,
  submission : InstalledLocalSubmission,
  now : () -> Double,
  yield_turn : async () -> Bool noraise,
) -> Result[
  @installed_host.NativeCompletedOriginalModelWork,
  InstalledLocalRuntimeIssue,
] noraise {
  guard self.connection.is_open() &&
    self.original.journal is Some(journal) &&
    self.original.submission_slot(submission) is Some(_) &&
    physical_equal(submission.connection, self.connection) &&
    submission.read_metadata is Some((metadata_journal, metadata)) &&
    physical_equal(metadata_journal, journal) &&
    submission.model.ready is Some(ready) else {
    return Err(Adoption(OriginalResourceScopePending))
  }
  let driven = journal.with_original_read_async(
    _ => {
      let result = ready(now, yield_turn)
      submission.model.ready = None
      result
    },
    retained_metadata=metadata,
  )
  driven
  .map_err(issue => Adoption(issue))
  .bind(value => value.map_err(issue => Submission(issue)))
}

///|
fn installed_model_resume_issue(
  issue : @installed_host.NativeOriginalModelResumeIssue,
) -> InstalledLocalSubmissionIssue {
  match issue {
    ResumeJournal(cause) => Journal(cause)
    ResumeObservation(cause) => SavedRunState(cause)
    ResumeStore(cause) => StoreOperation(cause)
    ResumeHttp(cause) => ModelWork(Transport(cause))
    ResumeRequest(@installed_host.SavedTaskRecovery(@client.Preparation(cause)))
    | ResumeRequest(@installed_host.SavedEffectPreparation(cause)) =>
      Request(cause)
    ResumeRequest(_)
    | ResumeAdmission(@installed_host.RecoveredModelQuantities) =>
      PublicationUnavailable
    ResumePlan(@installed_host.SavedModelRequest(cause)) => Reference(cause)
    ResumePlan(@installed_host.SavedModelBounds(cause)) =>
      ModelWork(Model(cause))
    ResumePlan(_) | ResumeStoreRecordLimit => Configuration
    ResumeFileUnavailable | ResumeRecoveredFileSelection => UnsupportedProfile
    ResumeRecoveredFilePreparation(cause) => FilePreparation(cause)
    ResumeRecoveredFileCapture(cause)
    | ResumeRecoveredFileCaptureCapacity(cause) => SourceWork(cause)
    ResumeRecoveredFileQuantities => PublicationUnavailable
    ResumeAdmission(@installed_host.RecoveredModelScopes(cause)) =>
      Managed(cause)
    ResumeAdmission(@installed_host.RecoveredModelModule(cause)) =>
      Compilation(cause)
    ResumeWork(cause) => ModelWork(cause)
  }
}

///|
fn InstalledLocalSubmission::whole_model_admission(
  self : Self,
  journal : @installed_host.NativeLocalJournalCapture,
  runtime : @installed_host.NativeLocalPackagedRuntime,
  policy : @installed_host.NativeLocalRunPolicyBinding,
  site : @installed_host.NativeLocalSiteInventory?,
  project_files : @installed_host.NativeLocalProjectFiles?,
) -> (
  @installed_host.NativeOriginalModelResumeRequest[
    InstalledLocalSubmissionInput,
  ],
  @installed_host.NativeWholeModelRecovery,
  (@installed_host.NativeLocalModelReadOwnership) -> Unit,
  (@client.ClientInstalledManagedRun) -> Unit,
) -> Result[@client.ClientInstalledManagedRun, InstalledLocalSubmissionIssue] {
  (request, recovery, retain_reads, retain_managed) => {
    let query_contracts = match runtime.query_contract_assets() {
      Ok(value) => value
      Err(issue) => return Err(OriginalRuntime(issue))
    }
    self.file
    .admit_installed_whole_model_resume(
      journal,
      request,
      recovery,
      (index, prefix, suffix) => {
        self.original_model_provider(
          recovery.plan.graphs[index],
          recovery.plan.bounds[index],
          index,
          prefix,
          suffix,
        )
      },
      retain_reads,
      retain_managed,
      publication_original=(policy.run_installation_name(), Some(policy)),
      site~,
      project_files~,
      query_contracts~,
    )
    .map_err(installed_model_resume_issue)
  }
}

///|
/// Continue an already accepted Model in the existing restoration scope.
/// The original accepted Run still supplies the submit reply.
async fn InstalledLocalSubmission::complete_retained_model_submission(
  self : Self,
  host : @installed_host.NativeLocalHostConnection,
  journal : @installed_host.NativeLocalJournalCapture,
  runtime : @installed_host.NativeLocalPackagedRuntime,
  owner : InstalledLocalRuntime,
  runtime_assets : (
    @host.ClientLocalProductAssets,
    @client.ClientInstalledSequenceContracts,
  ),
  policy : @installed_host.NativeLocalRunPolicyBinding,
  current_policy : () -> Result[
    @installed_host.NativeLocalRunPolicyBinding,
    InstalledLocalSubmissionIssue,
  ],
  installation : @client.ClientLocalRunInstallationData,
  input : InstalledLocalSubmissionInput,
  attempt : String,
  admitted : @installed_host.NativeClientSubmittedRunAdmission,
  reference : @installed_host.NativeClientSubmissionReference,
  configured : ArrayView[@installed_host.LocalModelHttpInstallationSettings],
  answer_origin : @installed_host.NativeLocalCheckpointAnswerOrigin?,
  physical : InstalledLocalSourcePorts,
  yield_turn : async () -> Bool noraise,
) -> Result[Unit, InstalledLocalSubmissionIssue] noraise {
  // The intake Request has already consumed its codec phase. Return its
  // scope before opening the existing pristine Model restoration phase.
  guard owner.submission_slot(self) is Some(slot) else {
    return Err(Configuration)
  }
  let retained_metadata = self.read_metadata
  self.read_metadata = None
  let original = journal
    .outside_original_read(() => self.close())
    .map_err(issue => InstalledLocalSubmissionIssue::Journal(issue))
    .bind(result => result)
    .bind(_ => {
      open_installed_model_completion_request(
        owner,
        self.connection,
        journal,
        runtime,
        policy,
        installation,
        input,
        submission => submission.read_metadata = retained_metadata,
        replacing=Some(slot),
      )
    })
  if physical_equal(slot.work, self) {
    self.read_metadata = retained_metadata
  }
  let original = match original {
    Ok(original) => original
    Err(Store(Filesystem(@local_filesystem.AdvisoryLockHeld))) =>
      // The producer still holds this Store. The ordinary submission exit
      // returns this slot after the Journal Read has actually left.
      return Ok(())
    Err(issue) => return Err(issue)
  }
  original
  .complete_initial_model(
    host,
    journal,
    runtime,
    owner,
    runtime_assets,
    current_policy,
    attempt,
    admitted,
    reference,
    configured,
    answer_origin,
    physical.site_request,
    physical.engine,
    yield_turn,
    settled_only=false,
  )
  .map(_ => ())
}

///|
/// Submit replay and an authorized observation use the same retained
/// Request, original Work, publication and cleanup. Only explicit replay
/// may reconcile a missing or incomplete response.
async fn InstalledLocalModelResumeOriginal::complete_initial_model(
  original : Self,
  host : @installed_host.NativeLocalHostConnection,
  journal : @installed_host.NativeLocalJournalCapture,
  runtime : @installed_host.NativeLocalPackagedRuntime,
  owner : InstalledLocalRuntime,
  runtime_assets : (
    @host.ClientLocalProductAssets,
    @client.ClientInstalledSequenceContracts,
  ),
  current_policy : () -> Result[
    @installed_host.NativeLocalRunPolicyBinding,
    InstalledLocalSubmissionIssue,
  ],
  attempt : String,
  admitted : @installed_host.NativeClientSubmittedRunAdmission,
  reference : @installed_host.NativeClientSubmissionReference,
  configured : ArrayView[@installed_host.LocalModelHttpInstallationSettings],
  answer_origin : @installed_host.NativeLocalCheckpointAnswerOrigin?,
  site : NodeConfiguredHttpsSite,
  engine : NodeInstalledEngineLoader,
  yield_turn : async () -> Bool noraise,
  settled_only~ : Bool,
) -> Result[Bool, InstalledLocalSubmissionIssue] noraise {
  let submission = original.submission
  let policy = original.policy
  let installation = original.installation
  guard submission.parent is Some(parent) else { return Err(Configuration) }
  let (assets, contracts) = runtime_assets
  let now = () => @env.now().to_double()
  let clock = () => {
    @values.epoch_milliseconds_timestamp(now().to_int64()).unwrap_or("")
  }
  let prepared = journal.prepare_settled_model_completion_in_original_read(
    runtime,
    admitted,
    reference,
    {
      parent,
      input: original.input,
      operation: original.operation,
      store: original.store,
      namespace_id: installation.namespace_id,
      subjects: policy.subjects(),
      account_source: match policy.configured_https_write() {
        Some((_, write)) => @installed_host.SubmittedHttpsModelAccount(write)
        None => @installed_host.LocalModelAccount
      },
      store_record_bytes: installation.store_record_bytes,
      contracts,
      result_policy: "sha256:" + @sha.hex(@utf8.encode(assets.result_policy)),
      registrations: journal.model_registrations(configured),
      claimant: attempt,
      clock,
    },
    (plan, index, prefix, suffix) => {
      submission.original_model_provider(
        plan.graphs[index],
        plan.bounds[index],
        index,
        prefix,
        suffix,
      )
    },
    reads => submission.model.reads = Some(reads),
    (managed, _) => {
      submission.managed = Some(managed)
      submission.parent = None
    },
    work => submission.model.retain_model_work(work),
    installed_model_resume_issue,
    issue => {
      if submission.model.issue is None {
        submission.model.issue = Some(issue)
      }
      @client.Fenced
    },
    _ => @client.Fenced,
    definition => {
      current_policy().bind(policy => {
        let (principal, connection) = policy.subjects()
        host
        .bind_original_run_publisher(
          original.operation,
          principal,
          connection,
          @installed_host.native_client_submitted_run_request(admitted),
          definition,
          policy.run_installation_name(),
          original.store,
          sdk_policy=Some(policy),
        )
        .map_err(issue => Publisher(issue))
      })
    },
    adopt_effect=(saved, materials, model) => {
      current_policy().bind(policy => {
        { ..original, policy, }.prepare_scheduled_effect_work(
          owner, runtime, journal, reference, contracts, site, engine, saved, materials,
          model, answer_origin, clock,
        )
      })
    },
    settled_only~,
    file_admission=Some(
      submission.whole_model_admission(
        journal,
        runtime,
        original.policy,
        owner.site_source_ports(),
        owner.project_files,
      ),
    ),
  )
  let execution = match prepared {
    Err(issue) => return Err(issue)
    Ok(@installed_host.ModelUnchanged) => return Ok(false)
    Ok(@installed_host.ModelCancellationCommitted(_)) => return Ok(true)
    Ok(@installed_host.ContinueEffectModelWork) => {
      guard submission.model.ready is Some(ready) else {
        return Err(Configuration)
      }
      let result = ready(now, yield_turn)
      submission.model.ready = None
      return result.map(_ => true)
    }
    Ok(@installed_host.ContinueModelWork(execution)) => execution
  }
  let preparation = current_policy().bind(policy => {
    // The settled evidence Read uses the adopted Account memo. An HTTPS
    // publisher must borrow its own configured write memo after that Read.
    let publisher = { ..original, policy, }
    publisher
    .retain_model_publication(host, journal, reference, execution, attempt)
    .bind(_ => {
      publisher.prepare_scheduled_work(
        host, journal, execution, assets, attempt,
      )
    })
  })
  if preparation is Err(issue) {
    return Err(issue)
  }
  guard submission.model.ready is Some(ready) &&
    submission.model.publication is Some(publication) else {
    return Ok(false)
  }
  let result = ready(now, yield_turn)
  submission.model.ready = None
  let work = match result {
    Err(issue) => return Err(issue)
    Ok(work) => work
  }
  submission
  .publish_resumed_model(work, publication, original.operation, {
    namespace_id: original.installation.namespace_id,
    scope: @host.client_request_authority_scope_cid(
      @installed_host.native_client_submitted_run_request(admitted),
    ),
    definition_cid: @installed_host.native_client_submitted_run_definition_cid(
      admitted,
    ),
  })
  .map(_ => true)
}
