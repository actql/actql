///|
priv enum InstalledLocalFileEffectOrigin {
  SubmittedEffect(
    InstalledLocalSubmissionReference,
    @installed_host.NativeClientSubmittedIntentRecord,
  )
  ResumedTargetRead(@installed_host.NativeLocalTargetReadRecovery)
}

///|
fn InstalledLocalSubmission::file_effect_ports(
  self : Self,
  arena : @installed_arena.InstalledArenaHost,
  execution : @installed_arena.InstalledArenaRetainedExecution,
  root_primitives : @local_filesystem.LocalRootPrimitives,
  open_store : () -> (
    @installed_host.NativeLocalStoreOperation,
    @local_store.Store,
  ) raise Error,
  clock : () -> String,
  report_proposal : (@installed_host.NativeLocalEffectProposalIssue) -> Unit,
  report_target : (@installed_host.NativeLocalFileEffectTargetIssue) -> Unit,
) -> @installed_host.NativeLocalFileEffectPorts[
  @installed_arena.InstalledLocalRequestScopeIssue,
] {
  let current = () => self.connection.is_open()
  {
    arena,
    execution,
    root_primitives: Some(root_primitives),
    open_store,
    owner_current: current,
    execution_current: current,
    clock,
    enter_request: () => self.scope.enter().map(_ => self.entered = true),
    leave_request: () => self.scope.leave().map(_ => self.entered = false),
    request_scope_error: issue => {
      InstalledLocalSubmissionStop(
        installed_local_request_preparation_scope_issue(issue),
      )
    },
    request_body_error: (issue, returned) => {
      match returned {
        Err(LeavePreparation(_) as failure) =>
          InstalledLocalSubmissionStop(
            installed_local_request_preparation_scope_issue(failure),
          )
        _ => issue
      }
    },
    report_proposal,
    report_target,
  }
}

///|
fn InstalledLocalSubmission::bind_file_effect_target(
  self : Self,
  plan : @installed_host.NativeRegisteredEffectPlan,
  site : NodeConfiguredHttpsSite,
  runtime : @installed_host.NativeLocalPackagedRuntime,
  journal : @installed_host.NativeLocalJournalCapture,
  owner : InstalledLocalRuntime,
) -> Result[
  @installed_host.NativeLocalRegisteredEffectTarget,
  InstalledLocalSubmissionIssue,
] {
  let close_key = @installed_host.NativeLocalHttpSourceCleanup::new()
  guard plan.bind_original_target(
      runtime,
      close_key,
      owner.diagnostic_ceiling,
      () => {
        let transport_owner : InstalledRegisteredEffectWork = {
          site,
          active: false,
          transport: None,
          returning: None,
        }
        transport_owner.create_transport(journal, owner).capture_transport()
      },
    )
    is Some(target) else {
    return Err(UnsupportedProfile)
  }
  self.registered_target = Some(target)
  Ok(target)
}

///|
async fn InstalledLocalSubmission::run_file_effect(
  self : Self,
  journal : @installed_host.NativeLocalJournalCapture,
  runtime : @installed_host.NativeLocalPackagedRuntime,
  host : @installed_host.NativeLocalHostConnection,
  owner : InstalledLocalRuntime,
  configured : ArrayView[@installed_host.LocalModelHttpInstallationSettings],
  root_primitives : @local_filesystem.LocalRootPrimitives,
  contracts : @client.ClientInstalledSequenceContracts,
  policy : @installed_host.NativeLocalRunPolicyBinding,
  installation : @client.ClientLocalRunInstallationData,
  input : InstalledLocalSubmissionInput,
  origin : InstalledLocalFileEffectOrigin,
  physical : InstalledLocalSourcePorts,
  adopted_sources : @installed_host.NativeLocalInstalledSources?,
  preparation : @installed_host.NativeClientSubmittedPreparation,
  prepared : @host.PreparedClientEffectComputation,
  environment : @checked.CheckEnvironment,
  scope : String,
  observed_at : String,
  now : Double,
) -> Result[String, InstalledLocalSubmissionIssue] noraise {
  let sources = self.file.declared_sources()
  let effect_site = physical.site
  guard self.parent is Some(parent) &&
    self.body is Some(@installed_host.Effect(body)) &&
    self.scope.original_execution() is Some((arena, execution)) &&
    installation.store_record_bytes > 0L &&
    installation.store_record_bytes <= 2147483647L else {
    return Err(Configuration)
  }
  let max_bytes = installation.store_record_bytes.to_int()
  let (reference, target_recovery) = match origin {
    SubmittedEffect(submitted, _) => (submitted.reference, None)
    ResumedTargetRead(target) => (target.selected.reference(), Some(target))
  }
  let request_id = @installed_host.native_client_submission_request_id(
    reference,
  )
  let intent_cid = @host.client_submitted_intent_cid(input.intent())
  try {
    let request = require_installed_local_submission(
      @installed_host.native_local_effect_request_identity(
        preparation,
        scope,
        request_id,
        submitted_input_cid=Some(intent_cid),
      ).map_err(_ => UnsupportedProfile),
    )
    let (retention, issued_at, until) = match
      journal.prepare_local_compiled_run_in_original_read(
        policy,
        reference,
        preparation,
        request,
        observed_at,
        now,
        target_recovery~,
      ) {
      Ok(PrepareCompiledRun(retention, issued_at, until)) =>
        (retention, issued_at, until)
      Ok(ObserveAcceptedRun) => {
        guard origin is SubmittedEffect(submitted, _) else {
          return Err(PublicationUnavailable)
        }
        return installed_local_observe_accepted_reply(
          journal,
          policy,
          submitted,
          input,
          installation.namespace_id,
          scope,
          now,
        ).bind(reply => {
          match reply {
            Some(original) => Ok(original)
            None => Err(PublicationUnavailable)
          }
        })
      }
      Ok(RetentionUnavailable) => return Err(PublicationUnavailable)
      Err(issue) => return Err(Journal(issue))
    }
    let installation = { ..installation, retention, }
    let configuration = require_installed_local_submission(
      journal.configuration_in_original_read().map_err(issue => Journal(issue)),
    )
    let (principal, _) = policy.subjects()
    let http_sizing = if physical.site_request.has_create_transport() {
      Some(physical.site_request.registered_create_sizing())
    } else {
      None
    }
    let registered_plan = require_installed_local_submission(
      journal
      .prepare_registered_effect_in_original_read(
        prepared,
        http_sizing,
        store_principal=Some(principal),
      )
      .map_err(issue => Journal(issue)),
    )
    let registered_inputs = if registered_plan is Some(_) {
      let readers = self.file.request_source_readers(
        adopted_sources.map(sources => (sources, journal)),
        effect_site,
        declarations=sources,
        cooperative=Some(registration => {
          @engine.installed_engine_read(physical.engine, registration)
        }),
      )
      let selection = require_installed_local_submission(
        @installed_host.select_native_local_registered_effect_inputs(
          runtime, prepared,
        ).map_err(issue => Managed(issue)),
      )
      Some(
        require_installed_local_submission(
          self.with_request_preparation(journal, () => {
            selection
            .bind_readers(readers, contracts)
            .map_err(issue => Managed(issue))
          }),
        ),
      )
    } else {
      None
    }
    let source_inputs = match registered_inputs {
      Some(inputs) => inputs.files()
      None =>
        require_installed_local_submission(
          self.file
          .prepare_declared_effect_sources(
            prepared, sources, effect_site, adopted_sources,
          )
          .map_err(issue => Managed(issue)),
        )
    }
    let route = match
      journal
      .model_registrations(configured)
      .effect_route(
        @host.prepared_client_effect_infer_count(prepared),
        http_available=runtime.has_model_http_transport(),
      ) {
      Ok(route) => route
      Err(issue) if origin is SubmittedEffect(submitted, original) &&
        issue.submission_refusal() is Some(problem) =>
        return installed_local_record_preparation_refusal(
          journal,
          policy,
          original,
          submitted,
          scope,
          problem,
          unclaimed=None,
        )
      Err(issue) => return Err(EffectCompilation(issue))
    }
    let mock = route is Some(MockRoute)
    let prepared_models = if route is None {
      Ok([])
    } else if !mock {
      journal.prepare_file_effect_http_models(
        runtime,
        configured,
        prepared,
        parent,
        input,
        contracts,
        step => self.with_request_preparation(journal, step),
        installed_local_file_effect_model_plan_issue,
        registered=registered_plan,
        listings=self.file.model_listing_origins(
          sources.bind(files => files.listings),
        ),
      )
    } else {
      @installed_host.prepare_native_local_file_effect_mock_models(
        prepared,
        registered_plan,
        self.file.model_listing_origins(sources.bind(files => files.listings)),
        parent,
        input,
        contracts,
        occurrence => {
          journal
          .prepare_sdk_mock_model_occurrence(occurrence)
          .map_err(issue => ModelWork(issue))
        },
        step => self.with_request_preparation(journal, step),
        installed_local_file_effect_model_plan_issue,
      )
    }
    let models = match prepared_models {
      Ok(models) => models
      Err(EffectModelPlan(issue)) if origin
        is SubmittedEffect(submitted, original) &&
        @installed_host.NativeLocalEffectCompilationIssue::EffectModelPreparation(
          issue,
        ).submission_refusal()
        is Some(problem) =>
        return installed_local_record_preparation_refusal(
          journal,
          policy,
          original,
          submitted,
          scope,
          problem,
          unclaimed=None,
        )
      Err(issue) => return Err(issue)
    }
    let first = match
      self.with_request_preparation(journal, () => {
        @installed_host.compile_native_local_effect_in_request(
          parent,
          input,
          prepared,
          before_body => {
            @installed_host.compile_native_local_effect(
              preparation,
              scope,
              configuration.configuration_cid(),
              installation.namespace_id,
              request_id,
              issued_at,
              until,
              infers=models.map(model => model.graph),
              models~,
              request=Some(request),
              source_inputs~,
              registered_mapping=registered_plan is Some(_),
              values=installation.source_free,
              before_body~,
            )
          },
        ).map_err(issue => EffectCompilation(issue))
      }) {
      Ok(compilation) => compilation
      Err(EffectCompilation(issue)) if origin
        is SubmittedEffect(submitted, original) &&
        issue.submission_refusal() is Some(problem) =>
        return installed_local_record_preparation_refusal(
          journal,
          policy,
          original,
          submitted,
          scope,
          problem,
          unclaimed=None,
        )
      Err(issue) => return Err(issue)
    }
    let query_contracts = if registered_inputs is Some(_) ||
      source_inputs.is_empty() {
      None
    } else {
      require_installed_local_submission(
        runtime.query_contract_assets().map_err(issue => OriginalRuntime(issue)),
      )
    }
    let (work, managed) = require_installed_local_submission(
      self.with_request_preparation(journal, () => {
        let (principal, _) = policy.subjects()
        if first.prepare_mock_effect_model_works(
            journal,
            self.model.work,
            principal,
            installation.namespace_id,
            () => {
              @values.epoch_milliseconds_timestamp(
                @env.now().to_double().to_int64(),
              ).unwrap_or(observed_at)
            },
          )
          is Err(issue) {
          return Err(ModelWork(issue))
        }
        let adopted = try {
          match (registered_plan, sources) {
            (Some(plan), _) => {
              guard runtime.installed_assets() is Ok(_) &&
                registered_inputs is Some(inputs) else {
                return Err(UnsupportedProfile)
              }
              plan.adopt_work(
                first,
                parent,
                input,
                body,
                inputs,
                contracts,
                work => self.effect_work = Some(work),
                () => self.body = None,
                values=installation.source_free,
                model_work=self.model.work,
                live=() => self.connection.is_open(),
              )
            }
            (None, Some(files)) =>
              first.adopt_file_effect_work(
                parent,
                input,
                body,
                files.effect_writes,
                contracts,
                max_bytes,
                work => self.effect_work = Some(work),
                () => self.body = None,
                values=installation.source_free,
                query_contracts~,
                model_work=self.model.work,
              )
            (None, None) => return Err(UnsupportedProfile)
          }
        } catch {
          issue => return Err(EffectPlan(issue))
        }
        adopted
        .map(adopted => {
          self.managed = Some(adopted.1)
          self.parent = None
          adopted
        })
        .map_err(issue => {
          match issue {
            Body(cause) => RequestBody(cause)
            Plan(cause) | ModelScope(cause) => Managed(cause)
            _ => PublicationUnavailable
          }
        })
      }),
    )
    let mut proposal = None
    let mut target = None
    let project_issue = issue => {
      installed_local_file_effect_issue(issue, proposal, target)
    }
    let registered_target : @installed_host.NativeLocalRegisteredEffectTarget? = match
      registered_plan {
      Some(plan) => {
        let target = require_installed_local_submission(
          self.bind_file_effect_target(
            plan,
            physical.site_request,
            runtime,
            journal,
            owner,
          ),
        )
        Some(target)
      }
      None => None
    }
    let registered : @installed_host.NativeLocalRegisteredEffectPorts? = match
      registered_target {
      Some(target) if registered_plan is Some(_) || sources is None =>
        Some({ target, stop: physical.site_stop.unwrap_or(() => ()), })
      _ => None
    }
    self.model.evaluation = match origin {
      SubmittedEffect(_, _) => owner.evaluation
      ResumedTargetRead(_) => None
    }
    let approval = require_installed_local_submission(
      journal
      .submitted_effect_model_approval_in_original_read(
        environment, first, registered_inputs, target_recovery,
      )
      .map_err(issue => ModelApproval(issue)),
    )
    let model : @installed_host.NativeLocalFileEffectModelPorts = {
      files: sources.bind(files => files.listings),
      adoption_cid: host.adoption_cid(),
      models: self.model.work,
      approval,
      select_evaluation: self.model.evaluation.map(_ => {
        work => self.model.select_evaluation(work)
      }),
      await_io: async fn(work, operation, _) raise Error {
        work.await_cooperative_file_effect_http(operation)
      },
    }
    let outcome = work.run_in_original_read(
      journal,
      policy,
      installation,
      { reference, preparation, issued_at, now, },
      managed,
      sources.map(value => value.effect_writes).unwrap_or([]),
      max_bytes,
      self.file_effect_ports(
        arena,
        execution,
        root_primitives,
        fn() raise Error {
          let store = require_installed_local_submission(
            self.publication_store.open(
              runtime,
              journal,
              installation,
              root_primitives,
              execution~,
            ),
          )
          (self.publication_store.operation.unwrap(), store)
        },
        () => {
          @values.epoch_milliseconds_timestamp(
            @env.now().to_double().to_int64(),
          ).unwrap_or(observed_at)
        },
        issue => if proposal is None { proposal = Some(issue) },
        issue => if target is None { target = Some(issue) },
      ),
      model~,
      registered~,
      target_recovery~,
    ) catch {
      issue => return Err(project_issue(issue))
    }
    guard @installed_host.native_client_submitted_run_admission(
        outcome.accepted,
      )
      is Some(admitted) else {
      return Err(PublicationUnavailable)
    }
    let reply = match origin {
      SubmittedEffect(submitted, _) => {
        if outcome.evaluation_issuer is Some(issuer) {
          self.model.evaluation_published = true
          self.model.publish_evaluation(issuer=Some(issuer))
        }
        installed_local_ready_reply(
          journal,
          admitted,
          submitted,
          input.intent(),
          installation.namespace_id,
          scope,
          "recorded",
        )
      }
      ResumedTargetRead(_) =>
        installed_local_ready_outcome(
          journal,
          admitted,
          reference,
          input.intent(),
          installation.namespace_id,
          scope,
        ).map(reply => reply.stringify())
    }
    if outcome.awaiting_failure && outcome.failure is Some(issue) {
      self.model.submitted_capacity_reply = Some(reply)
      return Err(project_issue(issue))
    }
    reply
  } catch {
    InstalledLocalSubmissionStop(issue) => Err(issue)
  }
}

///|
fn installed_local_file_effect_model_plan_issue(
  issue : @installed_host.NativeLocalFileEffectModelPlanIssue,
) -> InstalledLocalSubmissionIssue {
  EffectModelPlan(issue)
}

///|
fn installed_local_file_effect_issue(
  original : Error,
  proposal : @installed_host.NativeLocalEffectProposalIssue?,
  target : @installed_host.NativeLocalFileEffectTargetIssue?,
) -> InstalledLocalSubmissionIssue {
  match original {
    InstalledLocalSubmissionStop(issue) => issue
    @installed_host.NativeLocalFileEffectUnrecordedFailure(_, _) as failure =>
      EffectFailureUnrecorded(failure)
    _ => {
      if @installed_host.classify_file_effect_failure(
          original,
          journal=issue => InstalledLocalSubmissionIssue::Journal(issue),
          acceptance=issue => EffectAcceptance(issue),
          reference=issue => Reference(issue),
          source=issue => SourceWork(issue),
          managed=issue => Managed(issue),
          execution=issue => EffectProposal(HostExecution(issue)),
          store=issue => StoreOperation(issue),
          model=issue => ModelWork(issue),
          proposal=issue => EffectProposal(issue),
          computation=(_, issue) => EffectComputationFailure(issue),
        )
        is Some((_, issue)) {
        return issue
      }
      match (proposal, target) {
        (Some(issue), _) => EffectProposal(issue)
        (
          _,
          Some(@installed_host.NativeLocalFileEffectTargetIssue::Managed(issue)),
        ) => Managed(issue)
        _ => PublicationUnavailable
      }
    }
  }
}
