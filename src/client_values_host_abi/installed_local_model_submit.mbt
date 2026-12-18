///|
priv struct InstalledLocalModelRequest {
  occurrence : @host.ClientInferOccurrence
  graph : @host.ClientInferPlanGraph
  bounds : @infer.Limits
  installation : @installed_host.NativeModelHttpInstallation
  approval : @installed_host.NativeLocalModelApproval
  compilation : @host.ClientTaskCompilation
}

///|
/// Prepare the admitted Source-free occurrence on the installed submission's
/// original Request. Retain each borrow immediately for normal cleanup.
fn InstalledLocalSubmission::prepare_original_model_request(
  self : Self,
  journal : @installed_host.NativeLocalJournalCapture,
  runtime : @installed_host.NativeLocalPackagedRuntime,
  configured : ArrayView[@installed_host.LocalModelHttpInstallationSettings],
  environment : @checked.CheckEnvironment,
  input : InstalledLocalSubmissionInput,
  prepared : @host.PreparedClientProgram,
  contracts : @client.ClientInstalledSequenceContracts,
) -> Result[InstalledLocalModelRequest, InstalledLocalSubmissionIssue] {
  guard self.parent is Some(parent) &&
    self.body is Some(body) &&
    !@host.prepared_client_has_checked_sources(prepared) &&
    @host.prepared_client_composed_infer_count(prepared) is Some(1) else {
    return Err(UnsupportedProfile)
  }
  let approval = journal
    .adopted_sdk_model_authorization_in_original_read()
    .map_err(issue => InstalledLocalSubmissionIssue::Journal(issue))
    .bind(original => {
      guard original is Some((settings, original)) else {
        return Err(InstalledLocalSubmissionIssue::UnsupportedProfile)
      }
      journal
      .source_free_model_approval_in_original_read(
        settings, original, environment,
      )
      .map_err(issue => ModelApproval(issue))
    })
  approval.bind(approval => {
    let selected = self.with_request_preparation(journal, () => {
      @installed_host.return_native_client_submitted_request_body(body)
      .map_err(issue => RequestBody(issue))
      .bind(_ => {
        self.body = None
        @installed_host.borrow_native_client_model_plan_input(parent, input).map_err(issue => {
            Request(issue)
          },
        )
      })
      .bind(plan => {
        self.body = Some(plan)
        guard @installed_host.native_model_plan_occurrences(plan)
          is Some([occurrence]) else {
          return Err(UnsupportedProfile)
        }
        Ok(occurrence)
      })
    })
    selected.bind(occurrence => {
      journal
      .prepare_native_model_occurrence_in_original_read(
        runtime,
        configured,
        occurrence,
        @host.client_local_model_task_limits(),
      )
      .map_err(issue => ModelWork(Transport(issue)))
      .bind(selected => {
        let (execution, installation) = selected
        let checked = self.with_request_preparation(journal, () => {
          @installed_host.prepare_native_model_request_graph(
            parent, input, occurrence, execution, contracts, 1, false,
          ).map_err(issue => {
            match issue {
              @installed_host.GraphPlan(issue) => Compilation(issue)
              @installed_host.GraphBounds(issue) => ModelWork(Model(issue))
              @installed_host.GraphCapacity => PublicationUnavailable
            }
          })
        })
        checked.bind(pair => {
          let (graph, bounds) = pair
          guard @installed_host.native_model_http_output_policies_match(
            journal,
            [installation],
            [graph],
          ) else {
            return Err(ModelWork(Transport(ForeignOriginal)))
          }
          self.with_request_preparation(journal, () => {
            let compilation = @installed_host.compile_native_model_request(
              parent,
              input,
              [graph],
              contracts,
            ) catch {
              issue => return Err(Compilation(issue))
            }
            Ok({
              occurrence,
              graph,
              bounds,
              installation,
              approval,
              compilation,
            })
          })
        })
      })
    })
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
  store_record_bytes : Int64,
) -> Result[
  (
    @client.ClientLocalRequirements,
    @host.ClientLocalNodeInferFirstWriteMaterials,
  ),
  InstalledLocalSubmissionIssue,
] {
  guard self.parent is Some(parent) &&
    self.body is Some(body) &&
    self.managed is None &&
    store_record_bytes > 0L &&
    store_record_bytes <= 2147483647L &&
    @installed_host.native_model_plan_quantities([original.graph])
    is Some(quantities) else {
    return Err(Configuration)
  }
  let { occurrence, graph, bounds, compilation, .. } = original
  self.with_request_preparation(journal, () => {
    try {
      let model_module = @client.prepare_request_model_source_free_module(
        parent,
        input,
        request,
        run.compiled,
        run.definition,
        compilation,
        contracts,
        true,
        1,
        @installed_host.native_local_request_provider_factory(),
        component_factory=Some((_, prefix, suffix) => {
          self.original_model_provider(graph, bounds, prefix, suffix)
        }),
      ) catch {
        issue => raise InstalledLocalSubmissionStop(Compilation(issue))
      }
      guard model_module.model_local_requirements(prepared)
        is Some(requirements) else {
        return Err(PublicationUnavailable)
      }
      let plan = require_installed_local_submission(
        @client.prepare_request_model_source_free_plan(
          parent,
          input,
          model_module,
          request,
          run.compiled,
          run.definition,
          occurrence,
          graph,
          bounds.model.ledger,
          bounds.mapping.logical.max_live_value_bytes,
          bounds.identity.wire.max_bytes.to_int64(),
          bounds.input.rows.operation_entries,
          bounds.input.rows.retained_entries,
          bounds.input.rows.metadata_entries,
        ).map_err(issue => Managed(issue)),
      )
      let scope = require_installed_local_submission(
        @client.prepare_request_model_read_scope(
          parent,
          input,
          plan,
          quantity_limits=Some(quantities),
        ).map_err(issue => Managed(issue)),
      )
      self.model.reads = Some({
        compiled: run.compiled,
        definition: run.definition,
        graphs: [graph],
        scopes: [scope],
        reads: [None],
        completion: None,
        scopes_returned: false,
        settlement_limits: @model.model_call_settlement_export_limits(
          store_record_bytes.to_int(),
          bounds.model.max_work,
        ),
      })
      let material = @client.issue_request_model_run_materials(
        parent,
        input,
        request,
        run.compiled,
        run.definition,
      ) catch {
        issue => raise InstalledLocalSubmissionStop(Compilation(issue))
      }
      require_installed_local_submission(
        @client.complete_request_model_preparation(parent, input, plan).map_err(issue => {
            Request(issue)
          },
        ),
      )
      require_installed_local_submission(
        @installed_host.return_native_client_submitted_request_body(body).map_err(issue => {
            RequestBody(issue)
          },
        ),
      )
      |> ignore
      self.body = None
      let managed = require_installed_local_submission(
        @client.begin_request_model_managed_run(parent, request, scope).map_err(issue => {
            Managed(issue)
          },
        ),
      )
      self.parent = None
      self.managed = Some(managed)
      @client.prepare_installed_node_infer_journal_materials(
        managed,
        prepared,
        request,
        material,
        () => self.entered,
      )
      .map_err(_ => PublicationUnavailable)
      .map(materials => (requirements, materials))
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
  prefix : @execution.GeneratedSequence,
  suffix : @execution.GeneratedSequence?,
) -> @local_compute.ManagedProvider {
  let retain_issue = issue => {
    if self.model.issue is None {
      self.model.issue = Some(issue)
    }
  }
  @installed_host.native_original_managed_model_provider(
    graph,
    bounds,
    prefix,
    () => self.model.work,
    (work, inputs) => {
      guard self.model.reads is Some(reads) &&
        reads.scopes is [scope] &&
        reads.reads[0] is None else {
        return Err(@infer.InvalidAdvance)
      }
      work
      .open_with_original_model_scope(scope, prefix, suffix, inputs, read => {
        reads.reads[0] = Some(read)
      })
      .map_err(issue => {
        retain_issue(issue)
        @infer.InvalidAdvance
      })
    },
    active => {
      guard self.model.reads is Some(reads) &&
        reads.completion is None &&
        @infer.acquire_output(active) is Some(held) else {
        return false
      }
      reads.completion = Some(held)
      true
    },
    retain_issue,
  )
}

///|
/// Drive the first occurrence on the same task owner used for recovery.
/// A waiting result is exposed only after the original Store confirms it.
async fn InstalledLocalSubmission::run_original_model_to_checkpoint(
  self : Self,
  host : @installed_host.NativeLocalHostConnection,
  operation : @installed_host.NativeLocalStoreOperation,
  store : @local_store.Store,
  policy : @installed_host.NativeLocalRunPolicyBinding,
  request : @host.ClientRequestIdentity,
  prepared : @host.PreparedClientProgram,
  run : @installed_host.NativeLocalValuesRunDefinition,
  accepted : @installed_host.NativeClientSubmittedIntentRecord,
  original : InstalledLocalModelRequest,
  requirements : @client.ClientLocalRequirements,
  namespace_id : String,
  contracts : @client.ClientInstalledSequenceContracts,
  assets : @host.ClientLocalProductAssets,
  now : () -> Double,
) -> Result[Unit, InstalledLocalSubmissionIssue] noraise {
  guard self.managed is Some(managed) && self.model.work is None else {
    return Err(Configuration)
  }
  let (principal, connection) = policy.subjects()
  let clock = () => {
    @values.epoch_milliseconds_timestamp(now().to_int64()).unwrap_or("")
  }
  let work = match
    @installed_host.prepare_native_client_model_http_work(
      operation,
      request,
      run.compiled,
      run.definition,
      original.graph,
      original.installation,
      store,
      original.bounds,
      principal,
      connection,
      namespace_id,
      clock,
    ) {
    Err(issue) => return Err(ModelWork(issue))
    Ok(work) => work
  }
  self.model.work = Some(work)
  if !work.enable_model_waiting() {
    return Err(ModelWork(ForeignOriginal))
  }
  let mut failure = None
  let retain_issue = issue => {
    if failure is None {
      failure = Some(issue)
    }
    @client.Fenced
  }
  let model = work.original_scheduled_model_driver(
    step => {
      work.with_scheduled_model_original_read(
        operation,
        () => step().map_err(issue => retain_issue(ModelWork(issue))),
        issue => retain_issue(StoreOperation(issue)),
      )
    },
    () => Err(@client.Fenced),
    () => Err(@client.Fenced),
    () => {
      work
      .with_scheduled_model_original_read(
        operation,
        () => {
          let approval = original.approval
          match
            work.save_original_model_waiting(
              accepted,
              store,
              connection,
              approval.authorities,
              approval.limits,
              approval.binding,
            ) {
            Ok((projection, returned)) => {
              if returned is Some(issue) {
                retain_issue(Journal(issue)) |> ignore
              }
              Ok(projection.2.wire)
            }
            Err(@installed_host.WaitingWrite(issue)) =>
              Err(retain_issue(ModelWork(issue)))
            Err(@installed_host.WaitingConfirmation(issue)) =>
              Err(retain_issue(Journal(issue)))
          }
        },
        issue => retain_issue(StoreOperation(issue)),
      )
      .bind(wire => Err(@client.ModelApprovalPending(wire)))
    },
    () => (),
  )
  if operation.enter_business_from_original_read() is Err(issue) {
    return Err(StoreOperation(issue))
  }
  let result = match
    host.run_original_scheduled_model(
      operation,
      principal,
      connection,
      request,
      prepared,
      run.compiled,
      run.definition,
      contracts,
      assets,
      requirements,
      managed,
      store,
      model,
      now,
      () => true,
    ) {
    Ok(completed) => {
      self.work = Some(completed)
      Err(PublicationUnavailable)
    }
    Err(stopped) => {
      self.work_failure = Some(stopped)
      let observed = @installed_host.native_client_values_work_failure_issue(
        stopped,
      )
      match (failure, observed) {
        (Some(issue), _) => Err(issue)
        (None, Execution(ModelApprovalPending(_))) => Ok(())
        _ => Err(Work(observed))
      }
    }
  }
  let returned = operation
    .return_business_to_original_read()
    .map_err(issue => StoreOperation(issue))
  result.bind(_ => returned)
}

///|
/// Enter the usual Local acceptance and Store binding with the Model's
/// checked compilation. The original first Write retains the Model material.
async fn InstalledLocalSubmission::run_original_model_submit(
  self : Self,
  host : @installed_host.NativeLocalHostConnection,
  journal : @installed_host.NativeLocalJournalCapture,
  policy : @installed_host.NativeLocalRunPolicyBinding,
  installation : @client.ClientLocalRunInstallationData,
  prepared : @host.PreparedClientProgram,
  input : InstalledLocalSubmissionInput,
  submitted : InstalledLocalSubmissionReference,
  selection : @installed_host.NativeLocalValuesRunSelection,
  original : InstalledLocalModelRequest,
  contracts : @client.ClientInstalledSequenceContracts,
  assets : @host.ClientLocalProductAssets,
  ports : @installed_host.NativeLocalValuesRunPorts[
    String,
    InstalledLocalSubmissionIssue,
  ],
) -> Result[String, InstalledLocalSubmissionIssue] noraise {
  let request = selection.request
  let result_policy = "sha256:" + @sha.hex(@utf8.encode(assets.result_policy))
  let mut adopted = None
  let (run, accepted) = match
    journal.prepare_and_accept_original_local_run(
      policy,
      prepared,
      {
        original: selection.original,
        preparation: selection.preparation,
        request,
        namespace_id: selection.namespace_id,
        result_policy: SourceFree(result_policy, assets.result_policy),
      },
      {
        clock: ports.clock,
        issue_time: ports.issue_time,
        compile: _ => Ok(@host.Tasks(original.compilation)),
        adopt: run => {
          self
          .adopt_original_model_request(
            journal,
            input,
            original,
            prepared,
            request,
            run,
            contracts,
            installation.store_record_bytes,
          )
          .map_err(issue => @installed_host.CallbackFailed(issue))
          .map(value => {
            adopted = Some(value)
            None
          })
        },
        selection_current: ports.selection_current,
        refuse: issue => (ports.refuse)(CompiledRun(issue)),
      },
      infer_materials=() => adopted.map(value => value.1),
    ) {
    Ok(None) => return (ports.observe)()
    Ok(Some(value)) => value
    Err(issue) => return Err(issue)
  }
  guard adopted is Some((requirements, _)) else { return Err(Configuration) }
  let (operation, store, _, _) = match
    journal.prepare_accepted_local_run_publication(
      host,
      policy,
      prepared,
      run,
      accepted,
      {
        request,
        namespace_id: selection.namespace_id,
        installation_name: selection.installation_name,
        sdk_policy: selection.sdk_policy,
      },
      ports.selection_current,
      () => (ports.open_store)().map(value => (value.0, value.1, ())),
      (_, _, _) => Ok(()),
      ports.refuse,
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  guard @installed_host.native_client_submitted_run_admission(accepted)
    is Some(admitted) else {
    return Err(PublicationUnavailable)
  }
  self
  .run_original_model_to_checkpoint(
    host,
    operation,
    store,
    policy,
    request,
    prepared,
    run,
    accepted,
    original,
    requirements,
    selection.namespace_id,
    contracts,
    assets,
    ports.clock,
  )
  .bind(_ => {
    installed_local_ready_reply(
      admitted,
      submitted,
      input.intent,
      selection.namespace_id,
      @host.client_request_authority_scope_cid(request),
      "recorded",
    )
  })
}
