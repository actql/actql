///|
priv enum InstalledLocalReconciliation {
  ResumeModel(@installed_host.NativeLocalCheckpointSelection)
  ResumeEffect(@installed_host.NativeLocalCheckpointSelection)
  RecoveredEffectStop(@installed_host.NativeClientSavedRunState)
  ObserveRetainedRun
}

///|
/// Continue Model work or settle the retained File Effect in its original Read.
fn select_installed_local_reconciliation(
  lease : InstalledLocalSdkLease,
  reference : InstalledLocalRunRef,
  now : Double,
  configured_reviewer : (String, () -> Bytes?)?,
) -> Result[InstalledLocalReconciliation, InstalledLocalRuntimeIssue] {
  let attached = match configured_reviewer {
    Some(_) => None
    None => Some(lease.connection)
  }
  with_installed_checkpoint_store(lease.original, attached, (
    original,
    work,
    journal,
    runtime,
  ) => {
    let policy = match
      installed_checkpoint_run_policy(journal, runtime, configured_reviewer) {
      Ok(policy) => policy
      // Reconciliation without current mutation authority retains the public
      // read-only observation. That Read admits its own current authority.
      Err(Adoption(Journal(AuthorizationDenied))) if configured_reviewer
        is Some(_) => return Err(Adoption(Journal(ForeignRun)))
      Err(issue) => return Err(issue)
    }
    guard policy.sdk_publication_store() is Some(installation) &&
      installation.namespace_id == reference.namespace_id else {
      return Err(Adoption(CustodyLost))
    }
    match
      recover_effect_stop_before_claim(
        original, work, journal, runtime, policy, installation, reference, now,
      ) {
      Ok(Some(saved)) => return Ok(RecoveredEffectStop(saved))
      Ok(None) => ()
      Err(issue) => return Err(issue)
    }
    let (principal, connection) = policy.subjects()
    journal
    .lookup_resuming_checkpoint_for_run_in_original_read(
      principal,
      connection,
      reference.scope,
      reference.definition_cid,
      now,
    )
    .map_err(issue => Adoption(issue))
    .bind(selected => {
      guard selected is Some(selected) else { return Ok(ObserveRetainedRun) }
      match selected.checkpoint_kind() {
        @checkpoint.ModelInvocation => Ok(ResumeModel(selected))
        @checkpoint.EffectSet | @checkpoint.ReadAccess =>
          Ok(ResumeEffect(selected))
        _ => Err(Adoption(CustodyLost))
      }
    })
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
  let at = @values.epoch_milliseconds_timestamp(now.to_int64())
  journal.recover_unpublished_effect_stop_in_original_read(
    principal,
    connection,
    reference.scope,
    reference.definition_cid,
    reference.namespace_id,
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
    },
    pending_only=true,
  )
}

///|
/// Discover a saved Model continuation on the same authorized SDK connection
/// when its existing submission slot is available. This does not claim or
/// enter the selected continuation.
#export_name("clientInstalledLocalReadModelResumeRecoveryPage")
pub fn client_installed_local_read_model_resume_recovery_page(
  lease : InstalledLocalSdkLease,
  after : String,
  now : Double,
) -> Result[
  @installed_host.NativeModelResumeRecoveryPage,
  InstalledLocalRuntimeIssue,
] {
  let original = lease.original
  guard lease.connection.is_open() &&
    original.journal is Some(journal) &&
    original.foreground_submission() is None &&
    original.saved_read is None &&
    original.checkpoint_answer is None else {
    return Err(Adoption(OriginalResourceScopePending))
  }
  journal
  .with_original_read(_ => {
    journal
    .bind_adopted_sdk_run_policy_in_original_read()
    .bind(policy => {
      let (principal, connection) = policy.subjects()
      guard policy.sdk_publication_store() is Some(installation) else {
        return Err(CustodyLost)
      }
      journal
      .authority_scope_cid_in_original_read(principal, connection)
      .bind(scope => {
        journal.read_model_resume_recovery_page_in_original_read(
          principal,
          connection,
          installation.namespace_id,
          scope,
          after,
          now,
        )
      })
    })
  })
  .bind(value => value)
  .map_err(issue => Adoption(issue))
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
// Reserve the original Request before opening the Store on its retained
// execution. The SDK owner keeps cleanup duty from the first acquisition.
fn InstalledLocalSdkLease::open_original_model_resume_request(
  self : Self,
  journal : @installed_host.NativeLocalJournalCapture,
  selected : @installed_host.NativeLocalCheckpointSelection,
  retain : (InstalledLocalSubmission) -> Unit,
  configured_reviewer : (String, () -> Bytes?)?,
) -> Result[InstalledLocalModelResumeOriginal, InstalledLocalRuntimeIssue] {
  let original = self.original
  guard self.connection.is_open() &&
    original.runtime is Some(runtime) &&
    original.foreground_submission() is None &&
    original.saved_read is None &&
    original.checkpoint_answer is None else {
    return Err(Adoption(OriginalResourceScopePending))
  }
  installed_checkpoint_run_policy(journal, runtime, configured_reviewer).bind(policy => {
    guard policy.sdk_publication_store() is Some(installation) else {
      return Err(Adoption(CustodyLost))
    }
    let (principal, connection) = policy.subjects()
    journal
    .read_original_model_resume_intent_in_original_read(
      selected,
      principal,
      connection,
      installation.namespace_id,
    )
    .map_err(issue => Adoption(issue))
    .bind(intent => {
      let input : InstalledLocalSubmissionInput = {
        admitted_intent: Some(intent),
      }
      open_installed_model_completion_request(
        original,
        self.connection,
        journal,
        runtime,
        policy,
        installation,
        input,
        retain,
      ).map_err(issue => {
        match issue {
          Journal(cause) => Adoption(cause)
          _ => Submission(issue)
        }
      })
    })
  })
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
  observe_reconciliation : (InstalledLocalModelResumeOriginal) -> Result[
    Unit,
    InstalledLocalRuntimeIssue,
  ],
  configured_reviewer~ : (String, () -> Bytes?)? = None,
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
        self
        .open_original_model_resume_request(
          journal,
          selected,
          submission => {
            submission.read_metadata = Some((journal, metadata))
            owner.val = Some(submission)
          },
          configured_reviewer,
        )
        .bind(original => {
          let submission = original.submission
          guard submission.parent is Some(parent) else {
            return Err(Submission(Configuration))
          }
          journal
          .prepare_original_model_resume_driver(
            runtime,
            selected,
            {
              parent,
              input: original.input,
              operation: original.operation,
              store: original.store,
              subjects: original.policy.subjects(),
              account_source: match configured_reviewer {
                Some((principal, account)) =>
                  @installed_host.ResumedHttpsModelAccount(principal, account)
                None => @installed_host.LocalModelAccount
              },
              namespace_id: original.installation.namespace_id,
              store_record_bytes: original.installation.store_record_bytes,
              contracts,
              result_policy: "sha256:" +
              @sha.hex(@utf8.encode(assets.result_policy)),
              installations: retained
              .operator_model_http_installations()
              .unwrap_or([][:]),
              claimant,
              clock,
            },
            saved => {
              journal
              .adopted_sdk_model_recovery_approval_in_original_read(
                original.policy,
                saved,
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
            registered=Some((graph, limits) => {
              self.original
              .prepare_registered_model_materials(
                graph.occurrence,
                limits,
                saved=Some(
                  @host.client_infer_plan_graph_execution_contract(graph),
                ),
              )
              .map(selected => selected.map(value => value.1))
            }),
            file_admission=Some(
              submission.whole_model_admission(
                journal,
                self.original.site_source_ports(),
                self.original.project_files,
              ),
            ),
            adopt_effect=Some((saved, materials, work) => {
              original.prepare_scheduled_effect_work(
                self.original,
                runtime,
                journal,
                selected,
                assets,
                contracts,
                ports,
                saved,
                materials,
                work,
                clock,
              )
            }),
          )
          .map_err(issue => Submission(issue))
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
              @installed_host.OriginalModelResumeStopped(_) => Ok(resumed)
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
              @installed_host.OriginalModelResumeNotClaimed(reason) =>
                if reason is @host.ModelClaimNeedsObservation {
                  observe_reconciliation(original).map(_ => resumed)
                } else {
                  Ok(resumed)
                }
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
    ignore(journal.return_original_read_metadata(metadata))
    return observed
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
  selected : @installed_host.NativeLocalCheckpointSelection,
  assets : @host.ClientLocalProductAssets,
  contracts : @client.ClientInstalledSequenceContracts,
  ports : InstalledLocalCheckpointPorts,
  saved : @host.ClientModelResumePreparationOriginal,
  materials : @host.ClientEffectRunMaterials,
  model : @installed_host.NativeClientMockModelWork,
  clock : () -> String,
) -> Result[Unit, InstalledLocalSubmissionIssue] {
  let submission = self.submission
  guard submission.model.ready is None &&
    submission.parent is Some(parent) &&
    submission.scope.original_execution() is Some((arena, execution)) &&
    runtime.query_contract_assets() is Ok(Some(query_contracts)) &&
    saved.retention is Some(retention) &&
    self.installation.store_record_bytes > 0L &&
    self.installation.store_record_bytes <= 2147483647L else {
    return Err(Configuration)
  }
  let adopted = match journal.adopted_sdk_source_in_original_read() {
    Ok(Some(context)) if context.source.bind(source => source.resident())
      is Some(_) => context.source
    Ok(_) => return Err(UnsupportedProfile)
    Err(issue) => return Err(Journal(issue))
  }
  let sizing = if ports.site.has_create_transport() {
    Some(ports.site.registered_create_sizing())
  } else {
    None
  }
  let (principal, _) = self.policy.subjects()
  let registered = match
    journal.prepare_registered_effect_in_original_read(
      materials.prepared,
      sizing,
      store_principal=Some(principal),
    ) {
    Ok(Some(plan)) => plan
    Ok(None) => return Err(UnsupportedProfile)
    Err(issue) => return Err(Journal(issue))
  }
  let readers = submission.file.request_source_readers(
    adopted,
    journal,
    None,
    declarations=None,
    cooperative=Some(registration => {
      @engine.installed_engine_read(ports.engine, registration)
    }),
  )
  let (work, managed) = match
    submission.with_request_preparation(journal, () => {
      registered
      .adopt_resumed_model_work(
        saved,
        materials,
        model,
        parent,
        self.input,
        query_contracts,
        contracts,
        assets,
        readers,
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
          _ => PublicationUnavailable
        }
      })
    }) {
    Ok(adopted) => adopted
    Err(issue) => return Err(issue)
  }
  let target = match
    submission.bind_file_effect_target(
      registered,
      ports.site,
      runtime,
      journal,
      owner,
    ) {
    Ok(target) => target
    Err(issue) => return Err(issue)
  }
  let installation = { ..self.installation, retention, }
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
    work.run_resumed_model_in_original_read(
      journal,
      managed,
      self.policy,
      self.operation,
      self.store,
      installation,
      saved,
      model,
      physical,
      { target, stop: ports.site.stop_port().unwrap_or(() => ()), },
      selected.reference(),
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
    Ok(@installed_host.WaitingOriginalEffectReview)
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
      retain_publication=Some(stage => {
        submission.retain_publication_stage(stage)
      }),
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
    ResumeFileUnavailable => UnsupportedProfile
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
  site : @installed_host.NativeLocalSiteSources?,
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
      site~,
      project_files~,
    )
    .map_err(installed_whole_model_resume_issue)
  }
}

///|
fn installed_whole_model_resume_issue(
  issue : @installed_host.NativeInstalledWholeModelResumeIssue,
) -> InstalledLocalSubmissionIssue {
  match issue {
    WholeModelAdoption(cause) | WholeModelFile(RecoveredFileRead(cause)) =>
      Journal(cause)
    WholeModelStore(cause) | WholeModelFile(RecoveredFileStore(cause)) =>
      StoreOperation(cause)
    WholeModelFile(RecoveredFileSelection) => UnsupportedProfile
    WholeModelFile(RecoveredFilePreparation(cause)) => FilePreparation(cause)
    WholeModelFile(RecoveredFileCapture(_)) => SourceWork(FileWorkSourceBinding)
    WholeModelFile(RecoveredFileModel(RecoveredModelQuantities)) =>
      PublicationUnavailable
    WholeModelFile(RecoveredFileModel(RecoveredModelScopes(cause))) =>
      Managed(cause)
    WholeModelFile(RecoveredFileModel(RecoveredModelModule(cause))) =>
      Compilation(cause)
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
      installations: configured,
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
    settled_only~,
    registered=Some((graph, limits) => {
      owner
      .prepare_registered_model_materials(
        graph.occurrence,
        limits,
        saved=Some(@host.client_infer_plan_graph_execution_contract(graph)),
      )
      .map(selected => selected.map(value => value.1))
    }),
    file_admission=Some(
      submission.whole_model_admission(
        journal,
        owner.site_source_ports(),
        owner.project_files,
      ),
    ),
  )
  let execution = match prepared {
    Err(issue) => return Err(issue)
    Ok(@installed_host.ModelUnchanged) => return Ok(false)
    Ok(@installed_host.ModelCancellationCommitted(_)) => return Ok(true)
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
