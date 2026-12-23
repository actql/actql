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
  submitted : InstalledLocalSubmissionReference,
  physical : InstalledLocalSourcePorts,
  preparation : @installed_host.NativeClientSubmittedPreparation,
  prepared : @host.PreparedClientEffectComputation,
  scope : String,
  observed_at : String,
  now : Double,
) -> Result[String, InstalledLocalSubmissionIssue] noraise {
  let sources = self.file.declared_sources()
  guard self.parent is Some(parent) &&
    self.body is Some(@installed_host.Effect(body)) &&
    self.scope.original_execution() is Some((arena, execution)) &&
    installation.store_record_bytes > 0L &&
    installation.store_record_bytes <= 2147483647L else {
    return Err(Configuration)
  }
  let max_bytes = installation.store_record_bytes.to_int()
  let reference = submitted.reference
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
        policy, reference, preparation, request, observed_at, now,
      ) {
      Ok(PrepareCompiledRun(retention, issued_at, until)) =>
        (retention, issued_at, until)
      Ok(ObserveAcceptedRun) =>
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
      Ok(RetentionUnavailable) => return Err(PublicationUnavailable)
      Err(issue) => return Err(Journal(issue))
    }
    let installation = { ..installation, retention, }
    let configuration = require_installed_local_submission(
      journal.configuration_in_original_read().map_err(issue => Journal(issue)),
    )
    let source_inputs = match sources {
      Some(files) =>
        match
          @installed_host.prepare_native_local_file_effect_sources(
            prepared,
            Some((files.declarations, files.listings)),
          ) {
          Some(inputs) => inputs
          None => return Err(UnsupportedProfile)
        }
      None => []
    }
    let create = if physical.site_request.has_create_transport() {
      require_installed_local_submission(
        journal
        .prepare_registered_create_in_original_read(
          prepared,
          physical.site_request.registered_create_sizing(),
        )
        .map_err(issue => Journal(issue)),
      )
    } else {
      None
    }
    let mock = journal.sdk_mock_project_selected()
    let models = if @host.prepared_client_effect_infer_count(prepared) ==
      Some(0) {
      []
    } else {
      guard mock || runtime.has_model_http_transport() else {
        return Err(UnsupportedProfile)
      }
      let occurrence = require_installed_local_submission(
        self.with_request_preparation(journal, () => {
          @installed_host.native_local_file_effect_http_occurrence(
            prepared,
            create~,
          ).map_err(installed_local_file_effect_model_plan_issue)
        }),
      )
      guard !source_inputs.is_empty() ||
        !@host.client_infer_occurrence_has_captured_sources(occurrence) else {
        return Err(UnsupportedProfile)
      }
      let (model_execution, provider) = require_installed_local_submission(
        if mock {
          journal
          .prepare_sdk_mock_model_occurrence(
            occurrence,
            @host.client_local_model_task_limits(),
          )
          .map_err(issue => ModelWork(issue))
        } else {
          journal
          .select_file_effect_http_model(runtime, configured, occurrence)
          .map(pair => {
            (pair.0.execution_contract(), @installed_host.HttpModel(pair.1))
          })
          .map_err(installed_local_file_effect_model_plan_issue)
        },
      )
      [
        require_installed_local_submission(
          self.with_request_preparation(journal, () => {
            @installed_host.prepare_file_effect_model_graph(
              parent, input, occurrence, model_execution, provider, contracts,
            ).map_err(installed_local_file_effect_model_plan_issue)
          }),
        ),
      ]
    }
    let first = require_installed_local_submission(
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
        registered_mapping=create is Some(_) || self.effect_mapping is Some(_),
        values=installation.source_free,
      ).map_err(_ => UnsupportedProfile),
    )
    let site_sources = match (sources, physical.site) {
      (None, Some(ports)) =>
        require_installed_local_submission(
          @installed_host.select_native_local_effect_site_sources(
            prepared,
            ports.describe,
          ).map_err(issue => Managed(issue)),
        )
      _ => []
    }
    let query_contracts = if source_inputs.is_empty() && site_sources.is_empty() {
      None
    } else {
      require_installed_local_submission(
        runtime.query_contract_assets().map_err(_ => Environment),
      )
    }
    let (work, managed) = require_installed_local_submission(
      self.with_request_preparation(journal, () => {
        if models is [selected] &&
          selected.provider is MockModel(profile, provider) {
          guard first.model_compiled is Some(compiled) &&
            self.model.work.is_empty() else {
            return Err(Configuration)
          }
          let (principal, _) = policy.subjects()
          match
            @installed_host.prepare_native_client_mock_model_work(
              journal,
              first.request,
              compiled,
              first.definition,
              selected.graph,
              profile,
              provider,
              selected._retained_limits,
              principal,
              installation.namespace_id,
              () => {
                @values.epoch_milliseconds_timestamp(
                  @env.now().to_double().to_int64(),
                ).unwrap_or(observed_at)
              },
            ) {
            Ok(work) => self.model.work.push(work)
            Err(issue) => return Err(ModelWork(issue))
          }
        }
        let adopted = try {
          match (create, sources) {
            (Some(create), _) => {
              guard runtime.installed_assets() is Ok((assets, _)) else {
                return Err(UnsupportedProfile)
              }
              create.adopt_work(
                first,
                parent,
                input,
                body,
                site_sources,
                query_contracts,
                contracts,
                assets,
                work => self.effect_work = Some(work),
                () => self.body = None,
                model_work=Some(() => self.model.work.get(0)),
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
                query_contracts~,
                model_work=Some(() => self.model.work.get(0)),
              )
            (None, None) => {
              guard source_inputs.is_empty() &&
                models.is_empty() &&
                runtime.installed_assets() is Ok((assets, _)) else {
                return Err(UnsupportedProfile)
              }
              guard self.effect_mapping is Some(mapping) else {
                return Err(UnsupportedProfile)
              }
              let plan = match
                mapping.prepare_registered_plan(
                  prepared,
                  request,
                  first.allowed.compilation,
                  contracts,
                  assets.values,
                  assets.fragment,
                  assets.ordered,
                  () => installed_effect_mapping_selection(prepared),
                  demands => {
                    @installed_host.prepare_native_local_registered_effect_plan(
                      site_sources, prepared, request, query_contracts, contracts,
                      assets, demands,
                    )
                  },
                ) {
                Some(Ok(value)) => value
                Some(Err(issue)) => return Err(Managed(issue))
                None => return Err(UnsupportedProfile)
              }
              first.adopt_effect_work_in_original_read(
                parent,
                input,
                body,
                plan,
                [],
                work => self.effect_work = Some(work),
                () => self.body = None,
              )
            }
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
    let current = () => self.connection.is_open()
    let registered_target : @installed_host.NativeLocalRegisteredEffectTarget? = match
      (create, self.effect_mapping) {
      (Some(plan), _) => {
        let transport_owner : InstalledRegisteredEffectWork = {
          site: physical.site_request,
          mapping: None,
          active: false,
          transport: None,
          returning: None,
        }
        let submission : @installed_host.NativeRegisteredCreateSubmission = {
          plan,
          runtime,
          transport: transport_owner
          .create_transport(journal, owner)
          .capture_transport(),
          close_key: @installed_host.NativeLocalHttpSourceCleanup::new(),
          diagnostic_ceiling: owner.diagnostic_ceiling,
        }
        self.registered_create = Some(submission)
        Some(InstalledCreate(submission))
      }
      (None, Some(mapping)) =>
        Some(
          TransitionalEffect({
            observe_target: async fn(input) noraise {
              mapping
              .observe_create_target(
                input,
                target => Ok(target),
                () => Err(RejectedTarget),
                issue => Err(Managed(issue)),
                (field, kind, expected_type) => {
                  Err(
                    @installed_host.native_local_effect_write_value_refusal(
                      field, kind, expected_type,
                    ),
                  )
                },
              )
              .wait() catch {
                _ => Err(ObservationUnavailable)
              }
            },
            retain_recovery: async fn(keys) noraise {
              Ok(mapping.retain_recovery(keys).wait()) catch {
                _ => Err(ObservationUnavailable)
              }
            },
            return_targets: async fn() noraise {
              mapping.return_targets().wait() catch {
                _ => false
              }
            },
          }),
        )
      (None, None) => None
    }
    let registered : @installed_host.NativeLocalRegisteredEffectPorts? = match
      registered_target {
      Some(target) if create is Some(_) || sources is None =>
        Some({
          source: physical.site
          .filter(_ => !site_sources.is_empty())
          .map(site => {
            sources: site_sources,
            read_source: async fn(
              source,
              prepared,
              request,
              index,
              managed,
              ledger,
              requirement,
              current,
            ) noraise {
              (site.read)({
                source: source.source_ref,
                occurrence: EffectSourceRead(
                  prepared,
                  index,
                  source.coordinates,
                  requirement,
                ),
                identity: request,
                definition: first.definition,
                owner: managed,
                ledger,
                live: () => self.connection.is_open(),
                current,
                read_scope: None,
                retain_returned_credential: None,
              })
            },
          }),
          target,
          stop: physical.site_stop.unwrap_or(() => ()),
        })
      _ => None
    }
    let model : @installed_host.NativeLocalFileEffectModelPorts = {
      files: if mock {
        sources.bind(files => files.listings)
      } else {
        None
      },
      adoption_cid: host.adoption_cid(),
      models: self.model.work,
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
      {
        arena,
        execution,
        root_primitives: Some(root_primitives),
        open_store: fn() raise Error {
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
        owner_current: current,
        execution_current: current,
        clock: () => {
          @values.epoch_milliseconds_timestamp(
            @env.now().to_double().to_int64(),
          ).unwrap_or(observed_at)
        },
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
        report_proposal: issue => if proposal is None { proposal = Some(issue) },
        report_target: issue => if target is None { target = Some(issue) },
      },
      model~,
      registered~,
    ) catch {
      issue => return Err(project_issue(issue))
    }
    guard @installed_host.native_client_submitted_run_admission(
        outcome.accepted,
      )
      is Some(admitted) else {
      return Err(PublicationUnavailable)
    }
    installed_local_ready_reply(
      admitted,
      submitted,
      input.intent(),
      installation.namespace_id,
      scope,
      "recorded",
    )
  } catch {
    InstalledLocalSubmissionStop(issue) => Err(issue)
  }
}

///|
fn installed_local_file_effect_model_plan_issue(
  issue : @installed_host.NativeLocalFileEffectModelPlanIssue,
) -> InstalledLocalSubmissionIssue {
  match issue {
    Configuration(cause)
    | Selection(ModelHttpInstallation(cause) | ModelHttpBinding(cause)) =>
      ModelWork(Transport(cause))
    Graph(cause) => Compilation(cause)
    Bounds => PublicationUnavailable
    Unsupported | Selection(ModelHttpOccurrence | ModelHttpSelection) =>
      UnsupportedProfile
  }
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
    @installed_host.NativeLocalFileEffectAcceptanceIssue::Journal(issue)
    | @installed_host.NativeLocalFileEffectAcceptanceIssue::Publication(
      Binding(issue),
    ) => Journal(issue)
    @installed_host.NativeLocalFileEffectAcceptanceIssue::Materials(issue) =>
      EffectAcceptance(issue)
    @installed_host.NativeLocalFileEffectAcceptanceIssue::Publication(
      Installation(issue),
    ) => Reference(issue)
    @installed_host.NativeLocalDirectFileEffectIssue::Journal(issue) =>
      Journal(issue)
    @installed_host.NativeLocalDirectFileEffectIssue::Authority(issue) =>
      SourceWork(issue)
    @installed_host.NativeLocalDirectFileEffectIssue::Host(issue) =>
      Managed(issue)
    @installed_host.NativeLocalDirectFileEffectIssue::Store(issue) =>
      StoreOperation(issue)
    @installed_host.NativeLocalDirectFileEffectIssue::Target(Managed(issue)) =>
      Managed(issue)
    @installed_host.NativeLocalDirectFileEffectIssue::Review(Persistence(issue))
    | @installed_host.NativeLocalFileEffectModelIssue::Work(issue)
    | @installed_host.NativeLocalFileEffectModelIssue::Start(issue)
    | @installed_host.NativeLocalFileEffectModelIssue::Authority(issue)
    | @installed_host.NativeLocalFileEffectModelIssue::Step(_, issue) =>
      ModelWork(issue)
    @installed_host.NativeLocalFileEffectModelIssue::Store(issue) =>
      StoreOperation(issue)
    _ =>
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
