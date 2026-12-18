///|
/// Select only the authenticated original Model target in the installed Host.
/// The same Host still owns the subsequent claim and Entry. Selection never
/// creates a submission or starts an external operation.
fn select_installed_local_model_resume(
  lease : InstalledLocalSdkLease,
  reference : InstalledLocalRunRef,
  now : Double,
) -> Result[
  @installed_host.NativeLocalCheckpointSelection,
  InstalledLocalRuntimeIssue,
] {
  let original = lease.original
  guard lease.connection.is_open() &&
    original.journal is Some(journal) &&
    original.submission is None else {
    return Err(Adoption(Closed))
  }
  journal
  .with_original_read(_ => {
    installed_local_adopted_run_policy(journal).bind(selected => {
      let (policy, installation) = selected
      guard installation.namespace_id == reference.namespace_id else {
        return Err(Adoption(CustodyLost))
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
        if selected.checkpoint_kind() != @checkpoint.ModelInvocation {
          return Err(Adoption(CustodyLost))
        }
        Ok(selected)
      })
    })
  })
  .map_err(issue => Adoption(issue))
  .bind(value => value)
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
    original.submission is None &&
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
) -> Result[InstalledLocalModelResumeOriginal, InstalledLocalRuntimeIssue] {
  let original = self.original
  guard self.connection.is_open() &&
    original.runtime is Some(runtime) &&
    original.submission is None &&
    original.saved_read is None &&
    original.checkpoint_answer is None else {
    return Err(Adoption(OriginalResourceScopePending))
  }
  installed_local_adopted_run_policy(journal).bind(pair => {
    let (policy, installation) = pair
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
      let input : InstalledLocalSubmissionInput = { intent, }
      let resource_policy = @client.client_local_resource_policy()
      guard original.read.prepare_local_request_scope(input) is Some(scope) &&
        @client.client_local_preparation_initial_limits(resource_policy)
        is Some(limits) else {
        return Err(Submission(Configuration))
      }
      let submission = new_installed_local_submission(self.connection, scope)
      original.submission = Some(submission)
      retain(submission)
      journal
      .suspend_original_read_for_preparation()
      .map_err(issue => Adoption(issue))
      .bind(_ => {
        let prepared = submission.begin_request_preparation(
          input, resource_policy, limits,
        )
        let returned = journal.resume_original_read_after_preparation()
        prepared
        .map_err(issue => Submission(issue))
        .bind(_ => returned.map_err(issue => Adoption(issue)))
      })
      .bind(_ => {
        guard scope.retained_execution() is Some(execution) else {
          return Err(Submission(Configuration))
        }
        submission.publication_store
        .open(
          runtime,
          journal,
          installation,
          original.root_primitives,
          execution~,
        )
        .map_err(issue => Submission(issue))
      })
      .bind(store => {
        guard submission.publication_store.operation is Some(operation) else {
          return Err(Submission(Configuration))
        }
        Ok({ submission, input, store, operation, policy, installation, })
      })
    })
  })
}

///|
fn InstalledLocalModelResumeOriginal::compile(
  self : Self,
  selected : @installed_host.NativeLocalCheckpointSelection,
  saved : @host.ClientModelResumePreparationOriginal,
) -> Result[
  (
    @host.ClientTaskRunMaterials,
    @host.ClientAuthoringContextPreparation,
    @host.ClientCompiledRun,
  ),
  InstalledLocalSubmissionIssue,
] {
  guard self.submission.parent is Some(parent) else {
    return Err(Configuration)
  }
  self.operation
  .enter_business_from_original_read()
  .map_err(issue => StoreOperation(issue))
  .bind(_ => {
    let restored = Ok(
      @installed_host.prepare_native_saved_model_request(
        parent,
        self.input,
        selected,
        saved,
      ),
    ) catch {
      @client.Preparation(issue) => Err(Request(issue))
      _ => Err(PublicationUnavailable)
    }
    let returned = self.operation
      .return_business_to_original_read()
      .map_err(issue => StoreOperation(issue))
    restored.bind(value => returned.map(_ => value))
  })
}

///|
// This is the common call made for an acknowledged answer and for a cold
// selection. The receiver still owns its original submission on every error.
fn[Work] InstalledLocalSdkLease::claim_original_model_resume_work(
  self : Self,
  selected : @installed_host.NativeLocalCheckpointSelection,
  clock : () -> String,
  prepare : (
    InstalledLocalModelResumeOriginal,
    @host.ClientModelResumePreparationOriginal,
  ) -> Result[
    @installed_host.NativeOriginalModelResumeSelection[Work],
    InstalledLocalSubmissionIssue,
  ],
  handoff : (
    @installed_host.NativeLocalHostConnection,
    InstalledLocalModelResumeOriginal,
    Work,
    @installed_host.NativeClaimedModelResume,
  ) -> Result[Unit, InstalledLocalSubmissionIssue],
  observe_reconciliation : (InstalledLocalModelResumeOriginal) -> Result[
    Unit,
    InstalledLocalRuntimeIssue,
  ],
) -> Result[
  @installed_host.NativeOriginalModelContinuation,
  InstalledLocalRuntimeIssue,
] {
  guard self.original.journal is Some(journal) else {
    return Err(Adoption(Closed))
  }
  let owner : Ref[InstalledLocalSubmission?] = Ref(None)
  let observed = journal
    .with_original_read(host => {
      self
      .open_original_model_resume_request(journal, selected, submission => {
        owner.val = Some(submission)
      })
      .bind(original => {
        let (principal, connection) = original.policy.subjects()
        journal
        .claim_original_model_work(
          selected,
          principal,
          connection,
          original.installation.namespace_id,
          original.store,
          clock,
          saved => prepare(original, saved),
          issue => Journal(issue),
        )
        .map_err(issue => Submission(issue))
        .bind(pair => {
          let (work, continuation) = pair
          match continuation {
            @installed_host.RunOriginalModel(claim) =>
              handoff(host, original, work, claim)
              .map_err(issue => Submission(issue))
              .map(_ => continuation)
            @installed_host.OriginalModelNotClaimed(
              @host.ModelClaimNeedsObservation,
            ) => observe_reconciliation(original).map(_ => continuation)
            @installed_host.StoppedOriginalModel(_)
            | @installed_host.OriginalModelNotClaimed(_) => Ok(continuation)
          }
        })
      })
    })
    .map_err(issue => Adoption(issue))
    .bind(value => value)
  guard owner.val is Some(submission) &&
    self.original.submission is Some(current) &&
    physical_equal(submission, current) else {
    return observed
  }
  if observed is Ok(@installed_host.RunOriginalModel(_)) &&
    submission.model.ready is Some(_) {
    return observed
  }
  let cleanup = submission.close().map_err(issue => Submission(issue))
  if cleanup is Ok(_) {
    self.original.submission = None
  }
  match observed {
    Ok(@installed_host.RunOriginalModel(_)) => Err(Submission(Configuration))
    _ => observed.bind(continuation => cleanup.map(_ => continuation))
  }
}

///|
// Retain the exact scheduled Work before returning the original Read. Its
// async driver has not run, even when the Read return itself fails.
fn InstalledLocalModelResumeOriginal::prepare_scheduled_work(
  self : Self,
  host : @installed_host.NativeLocalHostConnection,
  selected : @installed_host.NativeLocalCheckpointSelection,
  claim : @installed_host.NativeClaimedModelResume,
  definition : @publication.PublicationContract,
  prepared : @host.PreparedClientProgram,
  compiled : @host.ClientCompiledRun,
  contracts : @client.ClientInstalledSequenceContracts,
  assets : @host.ClientLocalProductAssets,
  requirements : @client.ClientLocalRequirements,
  claimant : String,
  clock : () -> String,
) -> Result[Unit, InstalledLocalSubmissionIssue] {
  let submission = self.submission
  guard submission.managed is Some(managed) &&
    submission.model.work is Some(_) &&
    submission.model.ready is None else {
    return Err(Configuration)
  }
  let (principal, connection) = self.policy.subjects()
  submission.model.ready = Some(async fn(model, now, yield_turn) noraise {
    host.run_original_scheduled_model(
      self.operation,
      principal,
      connection,
      selected.request(),
      prepared,
      compiled,
      definition,
      contracts,
      assets,
      requirements,
      managed,
      self.store,
      model,
      now,
      yield_turn,
      claim=Some((claim, claimant, clock)),
    )
  })
  Ok(())
}

///|
// Run asynchronously only after the synchronous handoff and Read return.
// Close and status still find the original submission, Work and Store.
async fn InstalledLocalSdkLease::drive_original_model_resume_work(
  self : Self,
  submission : InstalledLocalSubmission,
  model : @client.LocalScheduledModelDriver,
  now : () -> Double,
  yield_turn : async () -> Bool noraise,
) -> Result[@installed_host.NativeClientValuesWork, InstalledLocalRuntimeIssue] noraise {
  guard self.connection.is_open() &&
    self.original.journal is Some(journal) &&
    self.original.submission is Some(current) &&
    physical_equal(submission, current) &&
    physical_equal(submission.connection, self.connection) &&
    submission.model.ready is Some(ready) &&
    submission.publication_store.operation is Some(operation) else {
    return Err(Adoption(OriginalResourceScopePending))
  }
  let driven = journal.with_original_read_async(_ => {
    match operation.enter_business_from_original_read() {
      Err(issue) => Err(StoreOperation(issue))
      Ok(_) => {
        let result = match ready(model, now, yield_turn) {
          Ok(work) => {
            submission.work = Some(work)
            submission.model.ready = None
            Ok(work)
          }
          Err(failure) => {
            submission.work_failure = Some(failure)
            submission.model.ready = None
            match submission.model.issue {
              Some(issue) => Err(ModelWork(issue))
              None =>
                Err(
                  Work(
                    @installed_host.native_client_values_work_failure_issue(
                      failure,
                    ),
                  ),
                )
            }
          }
        }
        let returned = operation
          .return_business_to_original_read()
          .map_err(issue => StoreOperation(issue))
        result.bind(work => returned.map(_ => work))
      }
    }
  })
  driven
  .map_err(issue => Adoption(issue))
  .bind(value => value.map_err(issue => Submission(issue)))
}

///|
priv struct InstalledLocalModelReadOwnership {
  compiled : @host.ClientCompiledRun
  definition : @publication.PublicationContract
  graphs : Array[@host.ClientInferPlanGraph]
  scopes : Array[@host.ClientModelReadScope]
  reads : Array[@host.ClientModelReadPreparation?]
  mut completion : @infer.OutputUse?
  mut scopes_returned : Bool
  settlement_limits : @model.ModelCaptureExportLimits
}

///|
fn InstalledLocalModelReadOwnership::close(
  self : Self,
) -> Result[Bool, @host.ClientModelReadPreparationIssue] {
  if self.scopes_returned {
    return Ok(true)
  }
  @host.finish_client_model_work_reads(
    self.compiled,
    self.definition,
    self.graphs,
    self.scopes,
    self.reads,
    true,
  ).map(returned => {
    self.scopes_returned = returned
    returned
  })
}

///|
fn[T] InstalledLocalModelResumeOriginal::with_business_request(
  self : Self,
  step : () -> Result[T, InstalledLocalSubmissionIssue],
) -> Result[T, InstalledLocalSubmissionIssue] {
  self.operation
  .enter_business_from_original_read()
  .map_err(issue => StoreOperation(issue))
  .bind(_ => {
    let result = step()
    let returned = self.operation
      .return_business_to_original_read()
      .map_err(issue => StoreOperation(issue))
    result.bind(value => returned.map(_ => value))
  })
}

///|
// The same Model scopes precede the managed module on CLI and SDK. The
// submission remains the owner even if module construction or return fails.
fn[Providers] InstalledLocalModelResumeOriginal::adopt_managed_model(
  self : Self,
  selected : @installed_host.NativeLocalCheckpointSelection,
  saved : @host.ClientModelResumePreparationOriginal,
  prepared : @installed_host.NativeSavedModelWorkPreparation[Providers],
  contracts : @client.ClientInstalledSequenceContracts,
) -> Result[@client.ClientLocalRequirements, InstalledLocalSubmissionIssue] {
  let submission = self.submission
  guard submission.parent is Some(parent) &&
    submission.managed is None &&
    submission.model.reads is None &&
    self.installation.store_record_bytes > 0L &&
    self.installation.store_record_bytes <= 2147483647L else {
    return Err(Configuration)
  }
  let graphs = prepared.materials.compilation.infers
  guard @installed_host.native_model_plan_quantities(graphs) is Some(quantities) else {
    return Err(PublicationUnavailable)
  }
  let request = selected.request()
  self.with_business_request(() => {
    @installed_host.prepare_native_recovered_model_read_scopes(
      parent,
      self.input,
      request,
      saved.definition,
      prepared.materials,
      prepared.compiled,
      prepared.bounds,
      quantities,
    )
    .map_err(issue => Managed(issue))
    .bind(scopes => {
      let reads : InstalledLocalModelReadOwnership = {
        compiled: prepared.compiled,
        definition: saved.definition,
        graphs,
        scopes,
        reads: [None],
        completion: None,
        scopes_returned: false,
        settlement_limits: @model.model_call_settlement_export_limits(
          self.installation.store_record_bytes.to_int(),
          prepared.bounds.model.max_work,
        ),
      }
      submission.model.reads = Some(reads)
      let configured = Ok(
        @client.prepare_request_recovered_model_managed_run(
          parent,
          self.input,
          request,
          saved.definition,
          prepared.materials,
          prepared.compiled,
          contracts,
          scopes,
          1,
          @installed_host.native_local_request_provider_factory(),
          (_, _, prefix, suffix) => {
            submission.original_model_provider(
              prepared.graph,
              prepared.bounds,
              prefix,
              suffix,
            )
          },
        ),
      ) catch {
        issue => Err(InstalledLocalSubmissionIssue::Compilation(issue))
      }
      configured.map(pair => {
        let (managed, requirements) = pair
        submission.managed = Some(managed)
        submission.parent = None
        requirements
      })
    })
  })
}

///|
type InstalledLocalSavedModelPlan = @installed_host.NativeSavedModelWorkPreparation[
  (
    Array[@installed_host.NativeModelHttpExecution],
    FixedArray[@host.ClientModelProviderSelection],
  ),
]

///|
priv struct InstalledLocalModelResumeWorkPlan {
  plan : InstalledLocalSavedModelPlan
  original : @host.ClientModelResumePreparationOriginal
}

///|
// Answered and cold targets borrow the same adopted Provider and approval.
// The caller installs a live Work only after the shared claim has excluded
// the StopOnly and no-claim cases.
fn InstalledLocalSdkLease::handoff_registered_original_model(
  self : Self,
  selected : @installed_host.NativeLocalCheckpointSelection,
  now : () -> Double,
  attach_work : (
    InstalledLocalModelResumeOriginal,
    InstalledLocalSavedModelPlan,
    @publication.PublicationContract,
    @installed_host.NativeClaimedModelResume,
    () -> String,
  ) -> Result[
    @installed_host.NativeClientMockModelWork,
    InstalledLocalSubmissionIssue,
  ],
  observe_reconciliation : (InstalledLocalModelResumeOriginal) -> Result[
    Unit,
    InstalledLocalRuntimeIssue,
  ],
) -> Result[
  @installed_host.NativeOriginalModelContinuation,
  InstalledLocalRuntimeIssue,
] {
  guard self.original.runtime is Some(runtime) &&
    self.original.journal is Some(journal) &&
    self.original.retained is Some(retained) &&
    retained.operator_model_http_installations() is Some(configured) &&
    runtime.installed_assets() is Ok((assets, contracts)) else {
    return Err(Submission(Environment))
  }
  let result_policy = "sha256:" + @sha.hex(@utf8.encode(assets.result_policy))
  let claimant = match
    @host.generate_local_opaque_cid(
      count => self.original.crypto.random_bytes(count),
      nonce => Ok(@sha.hex(nonce)),
    ) {
    Ok(value) => value
    Err(issue) => return Err(Crypto(issue))
  }
  let clock = () => {
    let observed = now()
    if observed.is_nan() || observed.is_inf() {
      ""
    } else {
      @values.epoch_milliseconds_timestamp(observed.to_int64()).unwrap_or("")
    }
  }
  self.claim_original_model_resume_work(
    selected,
    clock,
    (original, saved) => {
      journal
      .adopted_sdk_model_recovery_approval_in_original_read()
      .map_err(issue => ModelApproval(issue))
      .bind(approval => {
        @installed_host.prepare_native_saved_model_work(
          saved,
          selected,
          result_policy,
          () => original.compile(selected, saved),
          graphs => {
            journal
            .prepare_model_http_recovery_originals_in_original_read(
              configured,
              graphs,
              @host.client_local_model_task_limits(),
            )
            .map_err(issue => ModelWork(Transport(issue)))
          },
          issue => {
            match issue {
              SavedModelRequest(cause) => Reference(cause)
              SavedModelBounds(cause) => ModelWork(Model(cause))
              SavedModelResultPolicyChanged | SavedModelGraphUnavailable =>
                Configuration
            }
          },
        ).map(plan => {
          let work : InstalledLocalModelResumeWorkPlan = {
            plan,
            original: saved,
          }
          {
            compiled: plan.compiled,
            installed: approval.binding,
            providers: plan.providers.1,
            claimant,
            work,
          }
        })
      })
    },
    (host, original, retained, claim) => {
      let plan = retained.plan
      let saved = retained.original
      original
      .adopt_managed_model(selected, saved, plan, contracts)
      .bind(requirements => {
        attach_work(original, plan, saved.definition, claim, clock).bind(work => {
          original.submission.model.work = Some(work)
          original
          .retain_model_publication(
            host, selected, plan, saved, claimant, clock,
          )
          .bind(_ => {
            original.prepare_scheduled_work(
              host,
              selected,
              claim,
              saved.definition,
              plan.materials.prepared,
              plan.compiled,
              contracts,
              assets,
              requirements,
              claimant,
              clock,
            )
          })
        })
      })
    },
    observe_reconciliation,
  )
}

///|
fn InstalledLocalSdkLease::handoff_retained_original_model(
  self : Self,
  selected : @installed_host.NativeLocalCheckpointSelection,
  now : () -> Double,
  observe_reconciliation : (InstalledLocalModelResumeOriginal) -> Result[
    Unit,
    InstalledLocalRuntimeIssue,
  ],
) -> Result[
  @installed_host.NativeOriginalModelContinuation,
  InstalledLocalRuntimeIssue,
] {
  self.handoff_registered_original_model(
    selected,
    now,
    (original, plan, definition, claim, clock) => {
      self.attach_retained_original_model_work(
        original, plan, definition, claim, clock,
      )
    },
    observe_reconciliation,
  )
}

///|
// A cold claim attaches to its original Provider and Store. The installed
// receiver is available only to the same Work after its Entry commits.
fn InstalledLocalSdkLease::attach_retained_original_model_work(
  self : Self,
  original : InstalledLocalModelResumeOriginal,
  plan : InstalledLocalSavedModelPlan,
  definition : @publication.PublicationContract,
  claim : @installed_host.NativeClaimedModelResume,
  clock : () -> String,
) -> Result[
  @installed_host.NativeClientMockModelWork,
  InstalledLocalSubmissionIssue,
] {
  guard self.original.runtime is Some(runtime) &&
    self.original.journal is Some(journal) &&
    plan.providers.0 is [execution] else {
    return Err(Configuration)
  }
  let (principal, connection) = original.policy.subjects()
  journal
  .admit_saved_model_http_installation_in_original_read(
    runtime,
    execution,
    plan.graph.occurrence,
    @host.client_local_model_task_limits().bodies,
    cooperative=self.original.model_http,
  )
  .map_err(issue => ModelWork(Transport(issue)))
  .bind(installation => {
    @installed_host.prepare_native_client_resumed_model_http_work(
      claim,
      original.operation,
      plan.compiled,
      definition,
      plan.graph,
      installation,
      original.store,
      plan.bounds,
      principal,
      connection,
      original.installation.namespace_id,
      clock,
    ).map_err(issue => ModelWork(issue))
  })
}

///|
// Retained replies and new transport responses use the same scheduled Model
// Work and Store settlement.
async fn InstalledLocalSdkLease::drive_retained_original_model_work(
  self : Self,
  submission : InstalledLocalSubmission,
  now : () -> Double,
  yield_turn : async () -> Bool noraise,
) -> Result[@installed_host.NativeClientValuesWork, InstalledLocalRuntimeIssue] noraise {
  guard submission.model.work is Some(work) &&
    submission.model.reads is Some(reads) &&
    submission.publication_store.operation is Some(operation) &&
    submission.publication_store.store is Some(store) else {
    return Err(Submission(Configuration))
  }
  let model_issue = issue => {
    if submission.model.issue is None {
      submission.model.issue = Some(issue)
    }
    @client.Fenced
  }
  let operation_issue = _ => @client.Fenced
  let model = work.original_scheduled_model_driver(
    step => {
      work.with_scheduled_model_original_read(
        operation,
        () => step().map_err(model_issue),
        operation_issue,
      )
    },
    () => {
      work.with_scheduled_model_original_read(
        operation,
        () => {
          work.settle_original_model_step(
            store,
            reads.settlement_limits,
            step => {
              operation
              .enter_business_from_original_read()
              .map_err(operation_issue)
              .bind(_ => {
                let result = step()
                let returned = operation
                  .return_business_to_original_read()
                  .map_err(operation_issue)
                result.bind(value => returned.map(_ => value))
              })
            },
            model_issue,
            model_issue,
          )
        },
        operation_issue,
      )
    },
    () => {
      work.wait_cooperative_model_http(operation, model_issue, operation_issue)
    },
    () => Err(@client.Fenced),
    () => (),
  )
  self.drive_original_model_resume_work(submission, model, now, yield_turn)
}
