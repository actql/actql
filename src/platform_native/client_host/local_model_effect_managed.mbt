///|
priv enum NativeEffectUnitAudience {
  PublicUnit
  InputUnit
}

///|
fn NativeLocalFileEffectWork::open_effect_model_task_input(
  self : Self,
  run : @local.ClientInstalledManagedRun,
  work : NativeClientMockModelWork,
  prepared : NativePreparedEffectModelInput,
  retention : @publication.PublicationContract,
  report : (NativeLocalEffectProposalIssue) -> Unit,
  task_sequence : @execution.GeneratedSequence,
  inputs : Array[@compute_local.ManagedProviderInput],
) -> Result[@infer.Execution, @infer.Issue] raise Error {
  let { sequence, sources, consumer, held, } = prepared
  guard @execution.borrow_generated_component_workspace(task_sequence, sequence)
    is Some(sequence) else {
    return Err(
      @infer.Input(
        @local.Local(@connector.Execution(@execution.InputOwnership)),
      ),
    )
  }
  let limits = work._retained_limits
  require_model_effect_step(work.check_original_model_task_ports(inputs))
  if @host.client_infer_occurrence_result_import_bound(work.graph.occurrence) >
    0 {
    let captured = self.effect_capture.require_original_effect_model_source_input()
    self.materialize_preconsumer_effect_units(
      run, captured, held, work, retention, report,
    )
  }
  require_model_effect_step(
    work.open(
      sequence,
      consumer,
      held.retained,
      held.execution,
      limits.mapping.logical.max_live_value_bytes,
      limits.identity.wire.max_bytes.to_int64(),
      sources~,
      input_body_read=Some(held.read),
      inputs~,
      prior_input_work=0L,
    ),
  )
  self.bind_original_effect_model_source_units(work, sources~)
  Ok(require_model_effect_step(work.borrow_opened_original_model()))
}

///|
priv struct NativeEffectModelOwners {
  tasks : FixedArray[Int32?]
  first_in_unit : FixedArray[Int32]
  next_in_unit : FixedArray[Int32]
}

///|
// Index the original Model occurrences once. The Task receiving an INFER and
// the Unit publishing a Result are different coordinates in the checked DAG.
fn native_effect_model_owners(
  graph : @strategy.CheckedDAG,
  plans : Array[@host.ClientInferPlanGraph],
) -> NativeEffectModelOwners? {
  guard native_model_task_receivers(graph, plans) is Some(tasks) else {
    return None
  }
  let units = @checked.unit_count(@strategy.graph_program(graph))
  let first_in_unit = FixedArray::make(units, -1)
  let next_in_unit = FixedArray::make(plans.length(), -1)
  for index = plans.length() - 1; index >= 0; index = index - 1 {
    let (_, unit, _) = @host.client_infer_plan_graph_coordinates(plans[index])
    guard unit >= 0 && unit < units else { return None }
    next_in_unit[index] = first_in_unit[unit]
    first_in_unit[unit] = index
  }
  Some({ tasks, first_in_unit, next_in_unit, })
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
  start : NativeValuesWorkStart,
  owner_current : () -> Bool,
  models : Array[NativeClientMockModelWork],
  scope : @host.ClientModelReadScope,
  started_at : String,
  retention : @publication.PublicationContract,
  record_bytes : Int32,
  await_io : async (
    NativeClientMockModelWork,
    NativeLocalStoreOperation,
    @publication_store.Store,
  ) -> @local.LocalModelDispatchRefusal? raise Error,
  ports : NativeLocalFileEffectPorts[ScopeIssue],
  receive_direct : NativeEffectDirectReceiver,
  capture_keyed : NativeModelKeyedCapture?,
  waiting : ((NativeClientMockModelWork, (Error) -> Unit) -> Result[
    @local.LocalScheduledModelStep,
    @local.LocalValuesExecutionIssue,
  ])?,
  initial_input : NativeInitialModelSettlementInput?,
) -> NativeClientMockModelWork? raise Error {
  guard models.get(0) is Some(first) && models.last() is Some(observation_owner) else {
    raise NativeLocalFileEffectModelIssue::WorkUnavailable
  }
  require_model_effect_step(
    journal.select_mock_model_output_policy_in_original_read(models),
  )
  let (host, captured) = ports.with_request(journal, () => {
    self.require_model_effect_proposal_route(
      first._retained_limits,
      ports.report_proposal,
    )
    let opened = self.open_file_effect_task_driver(
      run, operation, store, policy, start, owner_current,
    ) catch {
      NativeLocalDirectFileEffectIssue::Host(issue) =>
        Err(NativeLocalEffectProposalIssue::Managed(issue)).require_native_local_effect_proposal(
          ports.report_proposal,
        )
      issue => raise issue
    }
    opened.require_original_effect_model_source_input()
  })
  let captured_graph = @strategy.captured_dag_graph(
    @strategy.captured_effect_run_dag(captured),
  )
  let program = @strategy.graph_program(captured_graph)
  let units = @checked.unit_count(program)
  let task_count = @strategy.graph_task_count(captured_graph)
  let fund = capacity => {
    @local.reserve_effect_unit_publication_capacity(
      run,
      self._retained_plan,
      self.first.request,
      capacity,
    )
    is Ok(_)
  }
  let model_count = models.length().to_int64()
  guard self.model_producers is None &&
    @shape.collection_construction_extent({
      records: 1L,
      record_references: 3L,
      record_words: 0L,
      reference_arrays: 2L,
      reference_items: task_count.to_int64() + model_count,
      scalar_arrays: 2L,
      scalar_items: units.to_int64() + model_count,
      maps: 0L,
      map_entries: 0L,
    })
    .bind(layout => {
      @execution.preparation_representation_cost({
        record_headers: layout.record_headers,
        reference_slots: layout.reference_slots,
        scalar_words: layout.scalar_words,
        owned_utf16_units: 0L,
        owned_wire_bytes: 0L,
      })
    })
    .bind(bytes => @execution.execution_capacity(bytes, bytes))
    is Some(producer_controls) &&
    fund(producer_controls) &&
    native_effect_model_owners(captured_graph, models.map(work => work.graph))
    is Some(model_owners) &&
    native_task_result_input_edges(captured_graph, fund)
    is Some((input_offsets, result_edges)) else {
    raise NativeLocalFileEffectModelIssue::PlanUnavailable
  }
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
      initial_input,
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
        () => Model(producer, run, self._retained_plan, captured),
        () => current() && (ports.execution_current)(),
        report,
      ),
    )
  } else {
    None
  }
  let driver : @local.LocalScheduledModelDriver = (task, operations) => {
    if model_owners.tasks.get(task) is Some(Some(index)) {
      if drivers[index](task, operations) is Some(selected) {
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
  let mut next_model = 0
  let retain_unit = fn(
    unit : Int32,
    read : @local.LocalEffectResultRead,
    audience : NativeEffectUnitAudience,
  ) -> Unit raise Error {
    guard model_owners.first_in_unit.get(unit) is Some(first) else {
      raise NativeLocalFileEffectModelIssue::PlanUnavailable
    }
    if first >= 0 {
      self.retain_completed_effect_model_unit(
        journal, run, unit, model_owners, models, read, retention, ports,
      )
    } else {
      ports.with_request(journal, () => {
        match audience {
          PublicUnit =>
            self.retain_completed_effect_publication_unit(
              run,
              captured,
              unit,
              read,
              retention,
              (ports.clock)(),
              ports.report_proposal,
            )
          InputUnit =>
            self.retain_effect_unit_exports(
              run,
              captured,
              unit,
              ports.report_proposal,
              result_read=Some(read),
            )
            |> ignore
        }
      })
    }
  }
  let prepare_task = fn(
    next : Int32,
    preparation : @local.LocalTaskPreparation,
  ) -> Result[Unit, @local.LocalValuesExecutionIssue] {
    try {
      if content_producer is Some((content, producer)) &&
        content.task == next &&
        !physical_equal(producer, observation_owner) {
        // Reuse the original pre-consumer publisher before the serializer
        // borrows this output. The grouped observation still belongs to
        // observation_owner and issues only after all Works complete.
        let (_, unit, _) = @host.client_infer_plan_graph_coordinates(
          producer.graph,
        )
        retain_unit(
          unit,
          preparation
          .effect_result_read()
          .require_original_effect_model_source_input(),
          InputUnit,
        )
      }
      for slot in input_offsets[next]..<input_offsets[next + 1] {
        let import_edge = result_edges[slot]
        if import_edge < 0 {
          continue
        }
        let edge = @strategy.graph_data_at(captured_graph, import_edge).unwrap()
        let producer_task = @strategy.data_edge_producer(edge)
        let unit = @strategy.graph_task_unit_index(
          captured_graph, producer_task,
        ).require_original_effect_model_source_input()
        retain_unit(
          unit,
          preparation
          .effect_result_read()
          .require_original_effect_model_source_input(),
          InputUnit,
        )
        ports.with_request(journal, () => {
          self.stage_effect_model_result_input(
            run,
            captured,
            unit,
            import_edge,
            ports.report_proposal,
          )
        })
      }
      if model_owners.tasks[next] is Some(index) {
        if index != next_model {
          raise NativeLocalFileEffectModelIssue::PlanUnavailable
        }
        let work = models[index]
        if index != 0 && work.requires_model_output_dependencies() {
          self.prepare_effect_model_dependencies(
            journal,
            run,
            operation,
            store,
            captured,
            preparation.borrow_predecessors(
              @strategy.captured_effect_run_dag(captured),
              next,
            ),
            models,
            work,
            ports,
          )
        }
        next_model += 1
      }
      Ok(())
    } catch {
      issue => {
        report(issue)
        Err(@local.Compute(issue))
      }
    }
  }
  let tasks = match
    @local.open_retained_effect_local_tasks_guarded(
      host,
      captured,
      256,
      100000,
      current,
      receive_input=async fn(
        task,
        acquisition,
        decision,
        borrow_managed,
      ) noraise {
        if decision.direct_read_index() is Some(_) {
          receive_direct(captured, task, acquisition, decision) catch {
            issue => {
              report(issue)
              return Err(@local.Compute(issue))
            }
          }
          return Ok(())
        }
        let receiving = @strategy.captured_effect_run_dag(captured)
        let graph = @strategy.captured_dag_graph(receiving)
        guard decision.delivery is @strategy_view.Lookup(port, _, _) &&
          capture_keyed is Some(capture) else {
          return Err(@local.UnsupportedGraph)
        }
        for offset, item in self.model_lookups {
          if item.at.1 == task &&
            item.holding.val is None &&
            @host.bound_client_keyed_source_port(item.keyed, graph)
            is Some((index, selected, _)) &&
            index == acquisition &&
            physical_equal(port, selected) {
            capture(captured, offset, item, borrow_managed) catch {
              issue => {
                report(issue)
                return Err(@local.Compute(issue))
              }
            }
            return Ok(())
          }
        }
        Err(@local.UnsupportedGraph)
      },
      scheduled_model=Some(driver),
      prepare_task=Some(prepare_task),
      carrier_storage=snapshots.map(ports => ports.0),
      cleanup_ready=Some(() => {
        // Task rejection tries cleanup before the File owner can bind the
        // original attempt. Let close_request retire it after binding.
        self.model_source_units.is_empty() &&
        self.model_producers is None &&
        models.all(work => {
          work.managed_task_output is None && work.terminal_evidence() is None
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
  let scopes = self.scopes.require_original_effect_model_source_input()
  guard scopes.get(0) is Some(first_scope) &&
    physical_equal(first_scope, scope) &&
    scopes.length() == models.length() else {
    refuse_model_effect_input("LocalOriginalNextModelScopeUnavailable")
  }
  for index, work in models {
    let original_scope = scopes[index]
    work.effect_model_input = Some((task_sequence, inputs) => {
      // The scheduler has supplied this Task's original inputs. Claim the
      // corresponding Model Read inside the Task's current Request turn.
      try {
        let input = self.prepare_effect_model_input_in_request(
          run,
          original_scope,
          work,
          started_at,
          (ports.clock)(),
        )
        self.open_effect_model_task_input(
          run,
          work,
          input,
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
  }
  let uses_original_read = task => {
    model_owners.tasks.get(task) is Some(Some(_)) ||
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
  let outcome : Result[
    (@local.LocalValuesExecution, Array[(Int32, Double)]),
    (@local.LocalValuesExecutionFailure, Unit?),
  ] = @local.drive_scheduled_local_tasks(
    tasks,
    _ => if current() { Ok(()) } else { Err(()) },
    () => 0.0,
    () => current(),
    with_task_turn=Some(task_turn),
    with_task_boundary_turn=Some(boundary_turn),
    after_commit=Some(fn(task) {
      guard self.completed_effect_publication_unit(captured, task)
        is Some(unit) else {
        return true
      }
      try {
        guard current() &&
          (ports.execution_current)() &&
          tasks.committed_effect_result_read(captured, task) is Some(read) else {
          raise NativeLocalFileEffectModelIssue::PlanUnavailable
        }
        retain_unit(unit, read, PublicUnit)
        true
      } catch {
        issue => {
          report(issue)
          false
        }
      }
    }),
  )
  match outcome {
    Err((issue, _)) => {
      self.suffix_failure = Some(issue)
      if failure is Some(original) {
        raise original
      }
      raise native_managed_effect_model_failure(issue)
    }
    Ok((suffix, _)) => {
      self.suffix = Some(suffix)
      guard next_model == models.length() &&
        models.all(work => work.managed_task_output is Some(_)) else {
        raise NativeLocalFileEffectModelIssue::WorkUnavailable
      }
    }
  }
  content_producer.map(pair => pair.1)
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
    ReturnAfterFailure(original, _) =>
      managed_effect_model_failure_reason(original)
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
  initial_input : NativeInitialModelSettlementInput?,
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
          ports.with_request(journal, () => {
            self.advance_with_original_model_input(
              operations.advance,
              quantum,
              initial_input.map(input => input.submitted),
              model_issue,
            )
          }) catch {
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
            initial_input.map(input => input.submitted),
          )
        },
        () => {
          try {
            self.settle_file_effect_model_in_original_read(
              journal, store, limits, ports, initial_input,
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
