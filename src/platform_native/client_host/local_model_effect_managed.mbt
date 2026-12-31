///|
fn NativeClientMockModelWork::retain_effect_model_task_output(
  self : Self,
  active : @infer.Execution,
) -> Bool {
  guard self.effect_model_output is None &&
    self.active is Some(original) &&
    physical_equal(original, active) &&
    @infer.acquire_output(active) is Some(held) else {
    return false
  }
  self.effect_model_output = Some(held)
  true
}

///|
fn NativeLocalFileEffectWork::open_effect_model_task_input(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  work : NativeClientMockModelWork,
  prepared : NativePreparedEffectModelInput,
  funding : (@host.ClientModelReadPreparation, Int64, Int64),
  retention : @publication.PublicationContract,
  report : (NativeLocalEffectProposalIssue) -> Unit,
  task_sequence : @execution.GeneratedSequence,
  inputs : Array[@compute_local.ManagedProviderInput],
) -> Result[@infer.Execution, @infer.Issue] raise Error {
  let { sequence, sources, consumer, held, .. } = prepared
  guard @execution.borrow_generated_component_workspace(task_sequence, sequence)
    is Some(sequence) else {
    return Err(
      @infer.Input(
        @local.Local(@connector.Execution(@execution.InputOwnership)),
      ),
    )
  }
  let limits = work._retained_limits
  let (body, retained, execution) = funding
  let (task_sources, task_inputs) = require_model_effect_step(
    work.original_model_task_ports(sources, inputs),
  )
  require_model_effect_step(
    work.open(
      sequence,
      consumer,
      retained,
      execution,
      limits.mapping.logical.max_live_value_bytes,
      limits.identity.wire.max_bytes.to_int64(),
      sources=task_sources,
      input_body_read=Some(body),
      inputs=task_inputs,
      prior_input_work=0L,
    ),
  )
  self.bind_original_effect_model_source_units(
    run,
    held,
    work,
    retention,
    report,
    sources~,
  )
  Ok(require_model_effect_step(work.borrow_opened_original_model()))
}

///|
// Bind the selected Model at the configured task's actual input entrance.
// The Model never advances outside the same DAG whose completion is pinned.
async fn[ScopeIssue] NativeLocalFileEffectWork::run_managed_effect_models_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  run : @local.ClientInstalledManagedRun,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  policy : NativeLocalRunPolicyBinding,
  models : Array[NativeClientMockModelWork],
  scope : @host.ClientModelReadScope,
  started_at : String,
  source_completed_at : String,
  retention : @publication.PublicationContract,
  record_bytes : Int32,
  await_io : async (
    NativeClientMockModelWork,
    NativeLocalStoreOperation,
    @publication_store.Store,
  ) -> @local.LocalModelDispatchRefusal? raise Error,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  capture_keyed : NativeModelKeyedCapture?,
  waiting : ((NativeClientMockModelWork, (Error) -> Unit) -> Result[
    @local.LocalScheduledModelStep,
    @local.LocalValuesExecutionIssue,
  ])?,
) -> Unit raise Error {
  guard models.get(0) is Some(first) && models.last() is Some(observation_owner) else {
    raise NativeLocalFileEffectModelIssue::WorkUnavailable
  }
  require_model_effect_step(
    journal.select_mock_model_output_policy_in_original_read(models),
  )
  let captured = ports.with_request(journal, () => {
    self.require_model_effect_proposal_route(
      first._retained_limits,
      ports.report_proposal,
    )
    self.open_effect_model_source_unit_host(run, ports.report_proposal)
  })
  let captured_graph = @strategy.captured_dag_graph(
    @strategy.captured_effect_run_dag(captured),
  )
  let program = @strategy.graph_program(captured_graph)
  let predecessors = native_model_predecessor_units(
    captured_graph,
    models.map(work => work.graph),
  ).require_original_effect_model_source_input()
  let host = self.effect_host.require_original_effect_model_source_input()
  let mut failure : Error? = None
  let report = issue => if failure is None { failure = Some(issue) }
  let drivers = models.map(work => {
    work.schedule_effect_model_in_original_read(
      journal,
      operation,
      store,
      record_bytes,
      await_io,
      ports,
      report,
      () => {
        match waiting {
          Some(save) => save(work, report)
          None => Ok(@local.ModelYield)
        }
      },
    )
  })
  defer (for work in models {
    work.effect_model_input = None
  })
  let current = () => {
    (ports.owner_current)() &&
    @local.check_installed_effect_managed_run(
      run,
      self._retained_prepared,
      self.first.request,
    )
    is Ok(_)
  }
  let content_producer = match self.store_content {
    Some(content) => {
      guard content.model_producer(models) is Some(producer) else {
        raise NativeLocalFileEffectModelIssue::WorkUnavailable
      }
      Some((content, producer))
    }
    None => None
  }
  let content_driver = if content_producer is Some((content, producer)) {
    guard journal.opening is JournalAcquired(original_host) else {
      raise NativeLocalFileEffectModelIssue::WorkUnavailable
    }
    Some(
      content.driver(
        journal,
        ports,
        () => {
          bind_file_effect_content_publisher(
            original_host,
            operation,
            store,
            policy,
            self.first,
          )
        },
        Model(producer, run, self._retained_plan, captured),
        () => current() && (ports.execution_current)(),
        report,
      ),
    )
  } else {
    None
  }
  let driver : @local.LocalScheduledModelDriver = (task, operations) => {
    for select in drivers {
      if select(task, operations) is Some(selected) {
        return Some(selected)
      }
    }
    content_driver.bind(select => select(task, operations))
  }
  let snapshots = native_local_carrier_snapshot_ports(
    Some(store),
    self.first.definition,
    @builtin.configured_local_module(@builtin.configured_host_modules(host)),
    false,
    @set.Set([]),
  )
  let tasks = match
    @local.open_retained_effect_local_tasks_guarded(
      host,
      captured,
      256,
      100000,
      current,
      acquire_input=(task, borrow_managed) => {
        let receiving = @strategy.captured_effect_run_dag(captured)
        let graph = @strategy.captured_dag_graph(receiving)
        let supplied = port => {
          @strategy.captured_task_has_prepared_supplied_input(
            receiving, task, port,
          )
        }
        let pending = () => {
          @strategy_view.graph_bound_source_lookup_ports(graph, task).filter(value => {
            !supplied(value.1.input)
          })
        }
        let count = pending().count()
        if count == 0 {
          return None
        }
        let selected = (item : NativeModelLookupOccurrence) => {
          guard item.at.1 == task else { return None }
          @host.bound_client_keyed_source_port(item.keyed, graph)
        }
        Some(async fn() noraise {
          // Acquisitions append to one physical receipt array. Every missing
          // slot here must belong to its next original ordinal before any Read.
          let prefix = self.model_lookups
            .iter()
            .filter(item => item.lookup is None)
            .take(count)
            .filter(item => {
              selected(item) is Some((_, slot, _)) && !supplied(slot.input)
            })
            .count()
          guard capture_keyed is Some(capture) && prefix == count else {
            return Err(@local.UnsupportedGraph)
          }
          for offset, item in self.model_lookups {
            guard item.lookup is None &&
              selected(item) is Some((_, slot, _)) && !supplied(slot.input) else {
              continue
            }
            capture(captured, offset, item, borrow_managed) catch {
              issue => {
                report(issue)
                return Err(@local.Compute(issue))
              }
            }
          }
          if pending().next() is None {
            Ok(())
          } else {
            Err(@local.UnsupportedGraph)
          }
        })
      },
      scheduled_model=Some(driver),
      carrier_storage=snapshots.map(ports => ports.0),
      cleanup_ready=Some(() => {
        // Task rejection tries cleanup before the File owner can bind the
        // original attempt. Let close_request retire it after binding.
        models.all(work => {
          work.effect_model_output is None && work.terminal_evidence() is None
        }) &&
        snapshots
        .map(ports => ports.1.retry_cleanup_in_original_operation(operation))
        .unwrap_or(true)
      }),
    ) {
    Ok(value) => value
    Err(issue) => {
      self.suffix_failure = Some(issue)
      raise native_managed_effect_model_failure(issue)
    }
  }
  let mut first_input : NativePreparedEffectModelInput? = None
  first.effect_model_input = Some((task_sequence, inputs) => {
    // Claim against the original ledger after the managed Task has reserved
    // its workspace, while its existing Request turn is entered.
    try {
      let input = self.prepare_effect_model_input_in_request(
        run,
        scope,
        first,
        started_at,
        source_completed_at,
        (ports.clock)(),
      )
      first_input = Some(input)
      self.open_effect_model_task_input(
        run,
        first,
        input,
        (input.held.read, input.held.retained, input.held.execution),
        retention,
        ports.report_proposal,
        task_sequence,
        inputs,
      )
    } catch {
      issue => {
        report(issue)
        Err(@infer.InvalidAdvance)
      }
    }
  })
  let mut next_model = 0
  let uses_original_read = task => {
    models.any(work => {
      let (selected, _, _) = @host.client_infer_occurrence_coordinates(
        work.graph.occurrence,
      )
      selected == task
    }) ||
    self.store_content.map(content => content.task == task).unwrap_or(false)
  }
  let request_turn = advance => {
    try {
      ports.with_request(journal, () => advance())
      true
    } catch {
      issue => {
        report(issue)
        false
      }
    }
  }
  let (task_turn, boundary_turn) = file_effect_task_request_turns(
    uses_original_read, request_turn,
  )
  let outcome = @local.drive_scheduled_local_tasks(
    tasks,
    next => {
      try {
        if content_producer is Some((content, producer)) &&
          content.task == next &&
          !physical_equal(producer, observation_owner) {
          // Reuse the original pre-consumer publisher before the serializer
          // borrows this output. The grouped observation still belongs to
          // observation_owner and issues only after all Works complete.
          self.retain_completed_effect_model_unit(
            journal, run, producer, models, tasks, retention, ports,
          )
        }
        if predecessors.count > 0L &&
          @strategy.graph_task_unit_index(captured_graph, next) is Some(stage) &&
          predecessors.receivers.get(next) is Some(Some(_)) {
          let count = @checked.unit_result_import_count(program, stage).unwrap_or(
            0,
          )
          for index in 0..<count {
            guard @host.client_graph_unit_result_import_edge(
                captured_graph, next, index,
              )
              is Some(import_edge) else {
              continue
            }
            let edge = @strategy.graph_data_at(captured_graph, import_edge).unwrap()
            let producer_task = @strategy.data_edge_producer(edge)
            let (unit, _) = @host.client_unit_result_import_at(
              program, stage, index,
            ).require_original_effect_model_source_input()
            match
              models
              .iter()
              .find_first(work => {
                @host.client_infer_occurrence_coordinates(work.graph.occurrence).0 ==
                producer_task
              }) {
              Some(original) =>
                self.retain_completed_effect_model_unit(
                  journal, run, original, models, tasks, retention, ports,
                )
              None =>
                ports.with_request(journal, () => {
                  self.retain_effect_model_unit_exports(
                    run,
                    captured,
                    unit,
                    ports.report_proposal,
                    managed_tasks=Some(tasks),
                  )
                  |> ignore
                })
            }
          }
        }
        for index, work in models {
          let (task, _, _) = @host.client_infer_occurrence_coordinates(
            work.graph.occurrence,
          )
          if next != task {
            continue
          }
          if index != next_model {
            raise NativeLocalFileEffectModelIssue::PlanUnavailable
          }
          if index != 0 {
            let input = first_input.require_original_effect_model_source_input()
            if work.requires_model_output_dependencies() {
              self.prepare_effect_model_dependencies(
                journal,
                run,
                operation,
                store,
                captured,
                tasks.borrow_effect_predecessors(captured),
                models,
                work,
                ports,
              )
            }
            self.prepare_following_effect_model_task(
              journal, run, work, index, input, retention, ports, report,
            )
          }
          next_model += 1
          break
        }
        Ok(())
      } catch {
        issue => Err(issue)
      }
    },
    () => 0.0,
    () => current(),
    with_task_turn=Some(task_turn),
    with_task_boundary_turn=Some(boundary_turn),
  )
  match outcome {
    Err((issue, cause)) => {
      self.suffix_failure = Some(issue)
      if failure is Some(original) {
        raise original
      }
      if cause is Some(original) {
        raise original
      }
      raise native_managed_effect_model_failure(issue)
    }
    Ok((suffix, _)) => {
      self.suffix = Some(suffix)
      guard next_model == models.length() &&
        models.all(work => work.effect_model_output is Some(_)) else {
        raise NativeLocalFileEffectModelIssue::WorkUnavailable
      }
    }
  }
}

///|
// Closed diagnostic tags for the managed boundary that otherwise collapses
// into the public Effect proposal refusal. Expected approval waiting has no
// refusal tag. Neither the cause's payload nor its addresses are observed.
fn managed_effect_model_failure_reason(
  issue : @local.LocalValuesExecutionIssue,
) -> Int32 {
  match issue {
    ModelApprovalPending(_) => 0
    Fenced => 1
    UnsupportedGraph => 2
    MissingOutput => 3
    MissingLocalModule => 4
    InvalidLimits => 5
    FinalizationLimit => 6
    ModelActivationRefused => 7
    ModelDispatchRefused(_) => 8
    Estimate(_) => 9
    Compute(_) => 10
    Driver(original) =>
      @local_driver.local_dispatch_failure_diagnostic(original).1
  }
}

///|
fn native_managed_effect_model_failure(
  failure : @local.LocalValuesExecutionFailure,
) -> NativeLocalDirectFileEffectIssue {
  let issue = @local.local_values_execution_failure_issue(failure)
  let reason = managed_effect_model_failure_reason(issue)
  if reason != 0 {
    native_model_dependency_failure(14, reason)
  }
  Execution(issue)
}

///|
// The Effect Store is already owned by the original File Request. Use its
// existing Read/Request phase exchange around the common scheduled step.
fn[ScopeIssue] NativeClientMockModelWork::schedule_effect_model_in_original_read(
  self : Self,
  journal : NativeLocalJournalCapture,
  operation : NativeLocalStoreOperation,
  store : @publication_store.Store,
  record_bytes : Int32,
  await_io : async (
    NativeClientMockModelWork,
    NativeLocalStoreOperation,
    @publication_store.Store,
  ) -> @local.LocalModelDispatchRefusal? raise Error,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  report : (Error) -> Unit,
  waiting : () -> Result[
    @local.LocalScheduledModelStep,
    @local.LocalValuesExecutionIssue,
  ],
) -> @local.LocalScheduledModelDriver {
  let (task, stage, step) = @host.client_infer_occurrence_coordinates(
    self.graph.occurrence,
  )
  let model_issue = issue => {
    report(
      NativeLocalFileEffectModelIssue::Step(
        "LocalOriginalModelExecutionUnavailable", issue,
      ),
    )
    @local.Fenced
  }
  let limits = @model.model_call_settlement_export_limits(
    record_bytes,
    self._retained_limits.model.max_work,
  )
  (selected, operations) => {
    if selected != task {
      return None
    }
    Some(quantum => {
      advance_original_model_task_turn(
        () => self.observe_step_in_original_read().map_err(model_issue),
        () => {
          ports.with_request(journal, () => (operations.advance)(quantum)) catch {
            issue => {
              report(issue)
              Err(Configuration(ComputeUnsupported))
            }
          }
        },
        () => {
          self.pending_scheduled_model_entry(
            step => step().map_err(model_issue),
            () => (),
            model_issue,
          )
        },
        () => {
          try {
            self.settle_file_effect_model_in_original_read(
              journal, store, limits, ports,
            )
            Ok(())
          } catch {
            issue => {
              report(issue)
              Err(@local.Fenced)
            }
          }
        },
        () => {
          Ok(
            @local.ModelAwaitIo(async fn() noraise {
              try {
                let refusal = await_io(self, operation, store)
                self.finish_returned_model_dispatch(
                  refusal,
                  () => (),
                  model_issue,
                )
              } catch {
                issue => {
                  report(issue)
                  Err(@local.Fenced)
                }
              }
            }),
          )
        },
        waiting,
        () => {
          // The managed driver erases provider failures to ComputeUnsupported.
          // Only this stopped Model's acknowledged settlement supplies a cause.
          if self.terminal_evidence() is Some(SettledFailure(issue)) {
            model_issue(Model(@infer.Model(issue))) |> ignore
          }
        },
        stage~,
        step~,
      )
    })
  }
}

///|
fn[ScopeIssue] NativeLocalFileEffectWork::prepare_following_effect_model_task(
  self : Self,
  journal : NativeLocalJournalCapture,
  run : @local.ClientInstalledManagedRun,
  work : NativeClientMockModelWork,
  index : Int32,
  first : NativePreparedEffectModelInput,
  retention : @publication.PublicationContract,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  report : (Error) -> Unit,
) -> Unit raise Error {
  ports.with_request(journal, () => {
    let scopes = self.scopes.require_original_effect_model_source_input()
    let scope = scopes.get(index).require_original_effect_model_source_input()
    let limits = work._retained_limits
    let original_retained = limits.mapping.logical.max_live_value_bytes
    let original_execution = limits.identity.wire.max_bytes.to_int64()
    let (read, consumer) = @host.prepare_claimed_client_model_read(
        scope,
        work.compiled,
        work.definition,
        work.graph,
        original_retained,
        original_execution,
        read => self.following_model_reads.push((index, read)),
      )
      .map_err(issue => NativeLocalEffectSourceIdentityIssue::Read(issue))
      .require_model_effect_source_identity()
    let (retained, execution) = model_effect_initial_read_extent(
      limits,
      first.held.captures.length(),
    ).require_original_effect_model_source_input()
    // Keep the declared group partition as the one-shot start. Fund the
    // receiving Source links on that same child before binding them.
    @host.grow_client_model_read_preparing_capacity(
      read,
      consumer,
      work.compiled,
      work.definition,
      work.graph,
      retained,
      execution,
    )
    .map_err(issue => NativeLocalEffectSourceIdentityIssue::Read(issue))
    .require_model_effect_source_identity()
    // A reservation callback may have returned this child.
    guard self.following_model_reads.last() is Some((selected, original)) &&
      selected == index &&
      physical_equal(original, read) else {
      refuse_model_effect_input("LocalOriginalNextModelScopeUnavailable")
    }
    let sources = first.sources.map(original => {
      let authority = @host.client_request_authority_scope_cid(work.request)
      let keyed = self
        .model_lookup(work.graph)
        .bind(item => item.lookup)
        .map(lookup => {
          @host.issue_client_keyed_lookup_observation(
            lookup,
            authority,
            first.held.completed_at,
          ).unwrap_or_else(() => {
            refuse_model_effect_input(
              "LocalOriginalModelKeyedObservationUnavailable",
            )
          })
        })
      require_model_effect_sibling_sources(
        @host.bind_client_infer_effect_sibling(
          original,
          work.graph.occurrence,
          first.held.captures,
          first.held.identities,
          first.held.logicals,
          first.held.observations,
          authority,
          first.started_at,
          first.held.completed_at,
          keyed,
        ),
      )
    })
    let sequence = @local.prepared_installed_effect_model_sequence(
        first.plan,
        work.graph,
      )
      .map_err(issue => NativeLocalEffectProposalIssue::Managed(issue))
      .require_native_local_effect_proposal(ports.report_proposal)
    let prepared : NativePreparedEffectModelInput = {
      sequence,
      sources,
      consumer,
      held: first.held,
      started_at: first.started_at,
      plan: first.plan,
    }
    work.effect_model_input = Some((task_sequence, inputs) => {
      self.open_effect_model_task_input(
        run,
        work,
        prepared,
        (read, retained, execution),
        retention,
        ports.report_proposal,
        task_sequence,
        inputs,
      ) catch {
        issue => {
          report(issue)
          Err(@infer.InvalidAdvance)
        }
      }
    })
  })
}

///|
fn[T] require_model_effect_sibling_sources(
  result : Result[T, @host.ClientInferCallScopeIssue],
) -> T raise NativeLocalFileEffectModelIssue {
  result.map_err(issue => {
    NativeClientMockModelIssue::Model(@infer.CallScope(issue))
  })
  |> require_model_effect_step
}

///|
// Validate requirements known from the checked plan before the physical Model
// starts. This runner has no completed key validation for a downstream Command;
// observed Result rows are still checked against their original Plan afterwards.
fn NativeLocalFileEffectWork::require_model_effect_proposal_route(
  self : Self,
  limits : @infer.Limits,
  report : (NativeLocalEffectProposalIssue) -> Unit,
) -> Unit raise NativeLocalEffectProposalStop {
  let checked = @host.prepared_client_effect_computation_candidate(
    self._retained_prepared,
  )
  let headers = @checked.effect_program_static_headers(checked)
  let effects = @checked.effect_program_static_effects(checked)
  let commands = @stage_results.effect_static_candidate_command_inputs(effects)
  let rules = @stage_results.effect_static_candidate_mapping_rules(effects)
  guard @syntax.effect_header_at(headers, 0) is Some(first) else {
    raise NativeLocalEffectProposalStop::Unavailable
  }
  let unit = @syntax.effect_header_stage(first)
  let registered = @local.installed_effect_registered_capture_codec(
      self._retained_plan,
    )
    is Some(_)
  let fields = limits.identity.wire.max_columns
  let work = limits.output_work
  for index in 0..<@syntax.effect_header_count(headers) {
    guard @syntax.effect_header_at(headers, index) is Some(header) &&
      @syntax.effect_header_stage(header) == unit else {
      raise NativeLocalEffectProposalStop::InvocationUnavailable
    }
    let codec = @local.installed_effect_registered_capture_codec(
      self._retained_plan,
      member_index=index,
    )
    if registered && codec is None {
      raise NativeLocalEffectProposalStop::Unavailable
    }
    let command = @stage_results.effect_command_input_for_member(
        commands, index, work,
      )
      .map_err(issue => NativeLocalEffectProposalIssue::Proposal(Plan(issue)))
      .require_native_local_effect_proposal(report)
    if command is Some(command) {
      if @stage_results.effect_command_input_key(command) is Some(_) {
        report(NativeLocalEffectProposalIssue::Proposal(NotReady))
        raise NativeLocalEffectProposalStop::Unavailable
      }
      if @stage_results.effect_command_input_field_count(command) > fields {
        report(
          NativeLocalEffectProposalIssue::Proposal(Plan(Terminal(FieldLimit))),
        )
        raise NativeLocalEffectProposalStop::Unavailable
      }
      continue
    }
    let mapping = @stage_results.effect_plan_terminal_for_member(
        rules, index, fields, work,
      )
      .map_err(issue => NativeLocalEffectProposalIssue::Proposal(Plan(issue)))
      .require_native_local_effect_proposal(report)
    if mapping is Some(_) {
      continue
    }
    let create = @stage_results.effect_create_row_terminal_for_member(
        rules,
        index,
        codec.map(value => value.max_nodes).unwrap_or(fields),
        work,
      )
      .map_err(issue => NativeLocalEffectProposalIssue::Proposal(Plan(issue)))
      .require_native_local_effect_proposal(report)
    if create is None {
      report(NativeLocalEffectProposalIssue::Proposal(MissingPlan))
      raise NativeLocalEffectProposalStop::Unavailable
    }
  }
}
