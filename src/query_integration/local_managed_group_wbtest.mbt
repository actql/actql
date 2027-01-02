///|
let local_managed_test_column_limit : Int32 = 10

///|
// Import framing and output schema identity are independent selections. Keep
// the existing non-schema metadata defaults while explicitly selecting this
// fixture's authored Task transport bounds for its completed schema.
fn configure_local_managed_test_inputs(
  installed : @local_driver.LocalDispatchModule,
  imports : @local_connector.LocalImportLimits,
  limits : @dbhost.TaskDispatchLimits,
  schema? : @execution.RelationSchemaIdentityLimits,
) -> Unit {
  @local_driver.configure_local_retained_inputs(
    installed,
    imports,
    None,
    metadata=Some({
      name_bytes: imports.wire.max_bytes,
      bridge_entries: imports.wire.max_nodes,
      completion_entries: imports.wire.max_nodes,
      schema: schema.unwrap_or({
        max_fields: local_managed_test_column_limit,
        max_bytes: limits.transport.max_bytes,
        max_nodes: limits.transport.max_nodes,
        max_depth: limits.guards.max_depth,
      }),
      result_workspace_entries: imports.max_rows,
      result_rows_reserved: None,
      retained_bytes: 0L,
    }),
  ).unwrap()
}

///|
// The existing Task dispatch transport describes output rows independently
// of each fixture's smaller import frame/column window.
fn configure_local_managed_test_output(
  installed : @local_driver.LocalDispatchModule,
  limits : @dbhost.TaskDispatchLimits,
) -> Unit {
  @local_driver.configure_local_retained_output(
    installed,
    {
      max_rows: limits.capacity.max_rows,
      values: limits.local_execution.rows.output_values,
      wire: {
        max_bytes: limits.transport.max_bytes,
        max_nodes: limits.transport.max_nodes,
        max_depth: limits.guards.max_depth,
        max_columns: local_managed_test_column_limit,
        max_order_work: limits.guards.max_work,
      },
      max_batch_bytes: 64,
    },
    None,
  ).unwrap()
}

///|
fn start_local_managed_test_task_operations(
  installed : @local_driver.LocalDispatchModule,
  run : @strategy.CapturedDAG,
  task : Int32,
  inputs : Array[@execution.ManagedCompletedOutput[Int32]],
  rows : Array[Array[String]],
  obligations? : @execution.ManagedObligations,
  require_provider~ : Bool = false,
  finish_inputs~ : Bool = true,
  carrier_inputs~ : Array[
    (@execution.CarrierManagedCompletedOutput, @carrier_runtime.Material),
  ] = [],
  ordered_outputs~ : Array[@local_driver.LocalManagedAvailableOutput[Int32]]? = None,
  grant? : @strategy.TaskActivationGrant,
  before_start? : () -> Unit,
) -> @local_driver.LocalManagedDispatchOperations[Int32] raise {
  let owner = @strategy.graph_task_owner(
    @strategy.captured_dag_graph(run),
    task,
  ).unwrap()
  let prepared = if ordered_outputs is Some(outputs) {
    @local_driver.prepare_local_managed_dispatch_with_outputs(
      installed,
      outputs,
      obligations.unwrap_or_else(() => {
        @execution.process_managed_obligations(owner)
      }),
      0L,
    )
  } else if carrier_inputs.is_empty() {
    @local_driver.prepare_local_managed_dispatch(
      installed,
      inputs,
      obligations.unwrap_or_else(() => {
        @execution.process_managed_obligations(owner)
      }),
      0L,
    )
  } else if inputs.is_empty() {
    @local_driver.prepare_local_managed_dispatch_with_outputs(
      installed,
      carrier_inputs.map(pair => {
        @local_driver.local_managed_carrier_output(pair.0, pair.1)
      }),
      obligations.unwrap_or_else(() => {
        @execution.process_managed_obligations(owner)
      }),
      0L,
    )
  } else {
    Err(@local_driver.Configuration(@connector.InputUnavailable))
  }
  let setup = match prepared {
    Ok(Some(value)) => value
    Ok(None) => fail("Local managed candidate was not applicable")
    Err(UnsupportedManagedTask(_, _)) =>
      fail("Local managed task lacks its provider")
    Err(Configuration(_)) => fail("Local managed configuration failed")
    Err(Preparation(_)) => fail("Local managed preparation failed")
    Err(Dispatch(_)) => fail("Local managed dispatch setup failed")
    Err(Execution(_)) => fail("Local managed input setup failed")
    Err(Search(_)) => fail("Local managed search failed")
    Err(ManagedValues(_)) => fail("Local managed value setup failed")
    Err(ManagedCopy(_)) => fail("Local managed copy setup failed")
    Err(ManagedRetention(_)) => fail("Local managed retention setup failed")
    Err(ManagedCompletion(_)) => fail("Local managed completion setup failed")
    Err(IdentityExport(_)) => fail("Local managed identity export failed")
    Err(CarrierSnapshot(_)) =>
      fail("Unexpected Carrier snapshot during Relation setup")
    Err(
      @local_driver.LogicalWorkLimit(_, _, _)
      | @local_driver.CaptureWorkRefusal(_, _, _, _),
    ) => fail("Local managed setup exhausted logical work")
    Err(@local_driver.ControlWorkLimit(_)) =>
      fail("Local managed setup exhausted control work")
    Err(@local_driver.ExecutionCapacityRefusal(_, needed, available, policy)) =>
      fail(
        "Local managed setup capacity refused: needed=" +
        needed.to_string() +
        ", available=" +
        available.to_string() +
        ", policy=" +
        policy.to_string(),
      )
  }
  if grant is Some(value) {
    @strategy.authorize_captured_task_activation(run, task, value).unwrap()
  }
  if require_provider {
    assert_true(@local_driver.local_managed_dispatch_uses_provider(setup))
  }
  if before_start is Some(configure) {
    configure()
  }
  let operations = match
    @local_driver.start_local_managed_dispatch_node(setup) {
    Ok(value) => value
    Err(UnsupportedManagedTask(_, _)) =>
      fail("Local managed start lacks its provider")
    Err(Configuration(_)) => fail("Local managed start configuration failed")
    Err(Preparation(_)) => fail("Local managed start preparation failed")
    Err(Dispatch(_)) => fail("Local managed start dispatch failed")
    Err(Execution(NotReady)) => fail("Local managed start was not ready")
    Err(Execution(Stopped)) => fail("Local managed run was stopped")
    Err(Execution(MissingOutput)) => fail("Local managed start missed output")
    Err(Execution(ForeignCandidate)) =>
      fail("Local managed start had a foreign candidate")
    Err(Execution(UnsupportedGraph)) =>
      fail("Local managed start had an unsupported graph")
    Err(Execution(PreviewWorkLimit)) =>
      fail("Local managed start exhausted preview work")
    Err(Execution(ForeignCapture)) =>
      fail("Local managed start had a foreign capture")
    Err(Execution(Capture(_))) => fail("Local managed start capture failed")
    Err(Execution(Binding(_))) => fail("Local managed start binding failed")
    Err(Execution(Read(_))) => fail("Local managed start read failed")
    Err(Execution(Compute(_))) => fail("Local managed start compute failed")
    Err(Execution(Implementation(_))) =>
      fail("Local managed start implementation failed")
    Err(Execution(Physical(issue))) =>
      fail(
        "Local managed task " +
        task.to_string() +
        " physical failed: " +
        (match issue {
          @resources.InvalidLimits => "invalid limits"
          @resources.IdentityOverflow => "identity overflow"
          @resources.PlanningLimit => "planning limit"
          @resources.AttemptLimit => "attempt limit"
          @resources.HoldingLimit => "holding limit"
          @resources.TransferLimit => "transfer limit"
          @resources.RetentionLimit => "retention limit"
          @resources.ExecutionLimit => "execution limit"
          @resources.TokenLimit => "token limit"
          @resources.CostLimit => "cost limit"
          @resources.DurationLimit => "duration limit"
          @resources.ForeignOwner => "foreign owner"
          @resources.ClosedReservation => "closed reservation"
          @resources.ClosedHolding => "closed holding"
          @resources.InvalidCharge => "invalid charge"
          @resources.ResourceParked => "resource parked"
          @resources.ChildFundingUnavailable => "child funding unavailable"
        }),
      )
    Err(Execution(ActivationNotAuthorized)) =>
      fail("Local managed start was not authorized")
    Err(Search(_)) => fail("Local managed start search failed")
    Err(ManagedValues(_)) => fail("Local managed start value setup failed")
    Err(ManagedCopy(_)) => fail("Local managed start copy setup failed")
    Err(ManagedRetention(_)) => fail("Local managed start retention failed")
    Err(ManagedCompletion(_)) => fail("Local managed start completion failed")
    Err(IdentityExport(_)) => fail("Local managed identity export failed")
    Err(CarrierSnapshot(_)) =>
      fail("Unexpected Carrier snapshot during Relation start")
    Err(
      @local_driver.LogicalWorkLimit(_, _, _)
      | @local_driver.CaptureWorkRefusal(_, _, _, _),
    ) => fail("Local managed start exhausted logical work")
    Err(@local_driver.ControlWorkLimit(_)) =>
      fail("Local managed start exhausted control work")
    Err(@local_driver.ExecutionCapacityRefusal(_, needed, available, policy)) =>
      fail(
        "Local managed start capacity refused: needed=" +
        needed.to_string() +
        ", available=" +
        available.to_string() +
        ", policy=" +
        policy.to_string(),
      )
  }
  assert_eq(operations.inputs.length(), rows.length())
  if !finish_inputs {
    // The caller owns scheduling of the same prepared transfer operations.
    return operations
  }
  for index, transfer in operations.inputs {
    for row in rows[index] {
      match (transfer.append)(row) {
        Ok(_) => ()
        Err(UnsupportedManagedTask(_, _)) =>
          fail("Local managed row lacks its provider")
        Err(Configuration(_)) => fail("Local managed row configuration failed")
        Err(Preparation(_)) => fail("Local managed row preparation failed")
        Err(Dispatch(_)) => fail("Local managed row dispatch failed")
        Err(Execution(Physical(_))) =>
          fail(
            "Local managed row transfer capacity failed: " + task.to_string(),
          )
        Err(Execution(NotReady)) => fail("Local managed row was not ready")
        Err(Execution(Stopped)) => fail("Local managed row was stopped")
        Err(Execution(_)) => fail("Local managed row execution failed")
        Err(Search(_)) => fail("Local managed row search failed")
        Err(ManagedValues(_)) => fail("Local managed row value setup failed")
        Err(ManagedCopy(_)) => fail("Local managed row copy setup failed")
        Err(ManagedRetention(_)) =>
          fail("Local managed row retention setup failed")
        Err(ManagedCompletion(_)) =>
          fail("Local managed row completion setup failed")
        Err(IdentityExport(_)) => fail("Local managed identity export failed")
        Err(CarrierSnapshot(_)) =>
          fail("Unexpected Carrier snapshot during Relation transfer")
        Err(
          @local_driver.LogicalWorkLimit(_, _, _)
          | @local_driver.CaptureWorkRefusal(_, _, _, _),
        ) => fail("Local managed transfer exhausted logical work")
        Err(@local_driver.ControlWorkLimit(_)) =>
          fail("Local managed transfer exhausted control work")
        Err(
          @local_driver.ExecutionCapacityRefusal(_, needed, available, policy),
        ) =>
          fail(
            "Local managed transfer capacity refused: needed=" +
            needed.to_string() +
            ", available=" +
            available.to_string() +
            ", policy=" +
            policy.to_string(),
          )
      }
    }
    (transfer.finish)().unwrap()
  }
  operations
}

///|
suberror ManagedFinalizationStopped

///|
fn assert_local_managed_test_input_return(
  expected : @strategy.ManagedRelationInputCustody,
  actual : @strategy.ManagedRelationInputCustody,
) -> Unit raise {
  match (expected, actual) {
    (InputsReturned, InputsReturned) | (InputsRetained, InputsRetained) => ()
    _ => fail("Local managed input return did not match the fixture")
  }
}

///|
fn run_local_managed_test_task(
  installed : @local_driver.LocalDispatchModule,
  run : @strategy.CapturedDAG,
  task : Int32,
  inputs : Array[@execution.ManagedCompletedOutput[Int32]],
  rows : Array[Array[String]],
  payload : Int32,
  available : Ref[Bool],
  obligations? : @execution.ManagedObligations,
  finalization_quantum~ : Int32 = 16,
  execution_quantum~ : Int32 = 0,
  execution_advances~ : Ref[Int32]? = None,
  require_provider~ : Bool = false,
  carrier_inputs~ : Array[
    (@execution.CarrierManagedCompletedOutput, @carrier_runtime.Material),
  ] = [],
  ordered_outputs~ : Array[@local_driver.LocalManagedAvailableOutput[Int32]]? = None,
  grant? : @strategy.TaskActivationGrant,
  finalization_failure? : Ref[@local_driver.LocalDispatchIssue?],
  expected_input_return~ : @strategy.ManagedRelationInputCustody = InputsReturned,
  before_start? : () -> Unit,
) -> (
  @local_driver.LocalManagedDispatchOperations[Int32],
  @execution.ManagedCompletedOutput[Int32],
) raise {
  let operations = start_local_managed_test_task_operations(
    installed,
    run,
    task,
    inputs,
    rows,
    obligations?,
    require_provider~,
    carrier_inputs~,
    ordered_outputs~,
    grant?,
    before_start?,
  )
  fn execute_with_quantum() -> Result[Unit, @local_driver.LocalDispatchIssue] raise {
    if execution_quantum == 0 {
      return (operations.execute)()
    }
    let mut done = false
    let mut polls = 0
    while !done && polls < 10000 {
      polls += 1
      match (operations.advance)(execution_quantum) {
        Ok(observation) => {
          assert_true(observation.work >= 0L)
          assert_true(observation.work <= execution_quantum.to_int64())
          done = observation.complete
        }
        Err(issue) => return Err(issue)
      }
    }
    if !done {
      fail("Local managed execution did not make bounded progress")
    }
    if execution_advances is Some(counter) {
      counter.val = polls
    }
    Ok(())
  }
  match execute_with_quantum() {
    Ok(_) => ()
    Err(@local_driver.UnsupportedManagedTask(_, _)) =>
      fail("Local managed execution lacks its provider")
    Err(
      @local_driver.Configuration(
        @connector.Execution(@execution.Rows(_, @execution.RowLimit)),
      ),
    ) => fail("Local managed execution exceeded its row budget")
    Err(
      @local_driver.Configuration(
        @connector.Execution(
          @execution.Rows(_, @execution.MissingOrderedResourceContext),
        ),
      ),
    ) => fail("Local managed execution lacked an ordered resource context")
    Err(@local_driver.Configuration(@connector.Execution(InputOwnership))) =>
      fail("Local managed sequence rejected input ownership")
    Err(@local_driver.Configuration(@connector.Execution(InputSet))) =>
      fail(
        "Local managed sequence rejected the input set for task " +
        task.to_string(),
      )
    Err(@local_driver.Configuration(@connector.Execution(Wiring(_)))) =>
      fail("Local managed sequence rejected input wiring")
    Err(
      @local_driver.Configuration(@connector.Execution(Rows(_, InputMismatch))),
    ) => fail("Local managed sequence rejected aligned input fields")
    Err(
      @local_driver.Configuration(@connector.Execution(Rows(_, OwnerMismatch))),
    ) => fail("Local managed sequence rejected a row owner")
    Err(@local_driver.Configuration(@connector.Execution(InvalidLimits))) =>
      fail("Local managed sequence rejected its limits")
    Err(
      @local_driver.Configuration(
        @connector.Execution(InputExecutionEvidencePending(_)),
      ),
    ) => fail("Local managed sequence lacked execution evidence")
    Err(
      @local_driver.Configuration(
        @connector.Execution(InputRepresentationRequired(_)),
      ),
    ) => fail("Local managed sequence lacked an input representation")
    Err(@local_driver.Configuration(@connector.Execution(InputLimit))) =>
      fail("Local managed sequence exceeded an input limit")
    Err(@local_driver.Configuration(@connector.Execution(InputKey(_, _)))) =>
      fail("Local managed sequence rejected an input key")
    Err(
      @local_driver.Configuration(
        @connector.Execution(Capture(_, @execution.CaptureLimit)),
      ),
    ) => fail("Local managed sequence failed capture limit")
    Err(
      @local_driver.Configuration(
        @connector.Execution(Capture(_, @execution.ForeignCheckedValue(_, _))),
      ),
    ) => fail("Local managed sequence failed capture contract")
    Err(
      @local_driver.Configuration(
        @connector.Execution(Capture(_, @execution.InvalidCheckedRow)),
      ),
    ) => fail("Local managed sequence failed capture row")
    Err(
      @local_driver.Configuration(
        @connector.Execution(Capture(_, @execution.ClosedCapture)),
      ),
    ) => fail("Local managed sequence failed capture closed")
    Err(
      @local_driver.Configuration(
        @connector.Execution(Capture(_, @execution.NotRelationOutput)),
      ),
    ) => fail("Local managed sequence failed capture target")
    Err(@local_driver.Configuration(@connector.Execution(Capture(_, _)))) =>
      fail("Local managed sequence failed capture")
    Err(@local_driver.Configuration(@connector.Execution(Store(_)))) =>
      fail("Local managed sequence failed storage")
    Err(@local_driver.Configuration(@connector.Execution(OrderedContext(_, _)))) =>
      fail("Local managed sequence rejected ordered context")
    Err(
      @local_driver.Configuration(@connector.Execution(FragmentContext(_, _))),
    ) => fail("Local managed sequence rejected fragment context")
    Err(
      @local_driver.Configuration(
        @connector.Execution(MissingFragmentContext(_)),
      ),
    ) => fail("Local managed sequence missed fragment context")
    Err(
      @local_driver.Configuration(
        @connector.Execution(MixedExecutionConfiguration),
      ),
    ) => fail("Local managed sequence mixed execution configuration")
    Err(
      @local_driver.Configuration(
        @connector.Execution(UnsupportedRowComparison(_, _)),
      ),
    ) => fail("Local managed sequence lacked row comparison support")
    Err(@local_driver.Preparation(_)) =>
      fail("Local managed execution failed preparation")
    Err(@local_driver.Dispatch(_)) =>
      fail("Local managed execution failed dispatch")
    Err(
      @local_driver.Execution(
        @strategy.Compute(@connector.Execution(UnsupportedRowComparison(_, _))),
      ),
    ) => fail("Local managed runtime lacked row comparison support")
    Err(
      @local_driver.Execution(
        @strategy.Compute(@connector.Execution(Rows(_, Comparison(_)))),
      ),
    ) => fail("Local managed runtime failed scalar comparison")
    Err(@local_driver.Execution(@strategy.Compute(@connector.Execution(_)))) =>
      fail("Local managed runtime sequence failed")
    Err(@local_driver.Execution(@strategy.Compute(_))) =>
      fail("Local managed runtime compute failed")
    Err(@local_driver.Execution(@strategy.Physical(_))) =>
      fail("Local managed runtime physical accounting failed")
    Err(@local_driver.Execution(_)) => fail("Local managed runtime failed")
    Err(@local_driver.Search(_)) => fail("Local managed search failed")
    Err(@local_driver.ManagedValues(_)) =>
      fail("Local managed value setup failed")
    Err(@local_driver.ManagedCopy(_)) => fail("Local managed copy setup failed")
    Err(@local_driver.ManagedRetention(_)) =>
      fail("Local managed retention setup failed")
    Err(@local_driver.ManagedCompletion(_)) =>
      fail("Local managed completion setup failed")
    Err(@local_driver.IdentityExport(_)) =>
      fail("Local managed identity export failed")
    Err(@local_driver.CarrierSnapshot(_)) =>
      fail("Unexpected Carrier snapshot during Relation execution")
    Err(
      @local_driver.LogicalWorkLimit(_, _, _)
      | @local_driver.CaptureWorkRefusal(_, _, _, _),
    ) => fail("Local managed execution exhausted logical work")
    Err(@local_driver.ControlWorkLimit(_)) =>
      fail("Local managed execution exhausted control work")
    Err(@local_driver.ExecutionCapacityRefusal(_, needed, available, policy)) =>
      fail(
        "Local managed execution capacity refused: needed=" +
        needed.to_string() +
        ", available=" +
        available.to_string() +
        ", policy=" +
        policy.to_string(),
      )
    Err(
      @local_driver.Configuration(
        @connector.Execution(@execution.Rows(_, @execution.InvalidRows)),
      ),
    ) =>
      fail("Local managed task " + task.to_string() + " produced invalid rows")
    Err(
      @local_driver.Configuration(
        @connector.Execution(@execution.Rows(_, @execution.Aggregation(_))),
      ),
    ) => fail("Local managed sequence failed aggregate arithmetic")
    Err(@local_driver.Configuration(_)) =>
      fail("Local managed dispatch configuration failed")
  }
  (operations.prepare_finalization)(payload, operations.storage_bytes, fn() {
    available.val
  }).unwrap()
  let mut finalization_progress = -1L
  while true {
    let observation = match
      (operations.advance_finalization)(finalization_quantum) {
      Ok(value) => value
      // A caller that expects finalization to stop receives its issue.
      Err(issue) if finalization_failure is Some(expected) => {
        expected.val = Some(issue)
        raise ManagedFinalizationStopped
      }
      Err(Configuration(LogicalIdentityUnsupported)) =>
        fail("Local managed finalization lacked logical identity support")
      Err(Configuration(InvalidLimits)) =>
        fail("Local managed finalization rejected its limits")
      Err(UnsupportedManagedTask(_, _)) =>
        fail("Local managed finalization lacks its provider")
      Err(Configuration(_)) =>
        fail("Local managed finalization configuration failed")
      Err(Preparation(_)) =>
        fail("Local managed finalization preparation failed")
      Err(Dispatch(_)) => fail("Local managed finalization dispatch failed")
      Err(Execution(_)) => fail("Local managed finalization execution failed")
      Err(Search(_)) => fail("Local managed finalization search failed")
      Err(ManagedValues(_)) =>
        fail("Local managed finalization value setup failed")
      Err(ManagedCopy(_)) =>
        fail("Local managed finalization copy setup failed")
      Err(ManagedRetention(_)) =>
        fail("Local managed finalization retention failed")
      Err(ManagedCompletion(_)) =>
        fail("Local managed finalization completion failed")
      Err(IdentityExport(_)) => fail("Local managed identity export failed")
      Err(CarrierSnapshot(_)) =>
        fail("Unexpected Carrier snapshot during Relation finalization")
      Err(
        @local_driver.LogicalWorkLimit(_, _, _)
        | @local_driver.CaptureWorkRefusal(_, _, _, _),
      ) => fail("Local managed finalization exhausted logical work")
      Err(@local_driver.ControlWorkLimit(_)) =>
        fail("Local managed finalization exhausted control work")
      Err(@local_driver.ExecutionCapacityRefusal(_, needed, available, policy)) =>
        fail(
          "Local managed finalization capacity refused: needed=" +
          needed.to_string() +
          ", available=" +
          available.to_string() +
          ", policy=" +
          policy.to_string(),
        )
    }
    assert_true(observation.progress >= finalization_progress)
    assert_true(observation.work >= 0L)
    assert_true(observation.work <= finalization_quantum.to_int64())
    if !observation.complete {
      assert_true(observation.work > 0L)
    }
    finalization_progress = observation.progress
    if observation.complete {
      break
    }
  }
  assert_local_managed_test_input_return(
    expected_input_return,
    (operations.settle)().unwrap(),
  )
  let completed = match
    (operations.complete)(payload, operations.storage_bytes, fn() {
      available.val
    }) {
    Ok(value) => value
    Err(Configuration(LogicalIdentityUnsupported)) =>
      fail("Local managed identity establishment failed")
    Err(ManagedCompletion(_)) =>
      fail("Local managed completion port rejected identity issuers")
    Err(_) => fail("Local managed completion failed")
  }
  assert_true(
    @strategy.captured_managed_task_output_matches(
      run,
      task,
      @strategy.captured_task_target(run, task).unwrap(),
      completed,
    ),
  )
  (operations, completed)
}

///|
fn local_managed_test_rows(
  operations : @local_driver.LocalManagedDispatchOperations[Int32],
) -> Array[String] {
  Array::makei((operations.output_rows)(), index => {
    (operations.output_row)(index).unwrap()
  })
}

///|
priv struct LocalManagedGraphTestOutput {
  operations : @local_driver.LocalManagedDispatchOperations[Int32]
  output : @execution.ManagedCompletedOutput[Int32]
  rows : Array[String]
  live : Ref[Bool]
}

///|
fn local_managed_graph_test_result(
  graph : @strategy.CheckedDAG,
  stage : String,
  name : String,
) -> (Int32, @pipeline.Target) {
  let program = @strategy.graph_program(graph)
  let stages = @syntax.stages(@program_check.checked_source_program(program))
  let unit = stages.search_by(entry => entry.id == stage).unwrap()
  let stage_results = @program_check.checked_stage_results(program)
  let declared = @stage_results.stage_at(stage_results, unit).unwrap()
  let target = @relation_results.target(
    @relation_results.lookup(declared, name).unwrap(),
  )
  (@strategy.graph_stage_target_task(graph, unit, target).unwrap(), target)
}

///|
// The named expectations use authored Result positions. Task placement,
// readiness and the order of every receiving slot come from the live DAG.
fn check_local_managed_graph_results(
  installed : @local_driver.LocalDispatchModule,
  run : @strategy.CapturedDAG,
  expectations : ArrayView[(String, String, Array[String], Int32)],
) -> Unit raise {
  let graph = @strategy.captured_dag_graph(run)
  let results = expectations.map(expectation => {
    let (stage, name, rows, minimum_advances) = expectation
    let (task, target) = local_managed_graph_test_result(graph, stage, name)
    (task, target, rows, minimum_advances)
  })
  let checked_results = Ref(0)
  walk_local_managed_test_graph(run, (task, inputs) => {
    let live = Ref(true)
    let advances = Ref(0)
    let requires_bounded_provider = results
      .iter()
      .any(result => result.0 == task && result.3 > 0)
    let (operations, output) = run_local_managed_test_task(
      installed,
      run,
      task,
      inputs.map(input => input.output),
      inputs.map(input => input.rows),
      task,
      live,
      execution_quantum=1,
      execution_advances=Some(advances),
      require_provider=requires_bounded_provider,
    )
    let rows = local_managed_test_rows(operations)
    for result in results {
      let (producer, target, expected, minimum_advances) = result
      if producer == task {
        assert_true(
          @strategy.captured_managed_task_output_matches(
            run, task, target, output,
          ),
        )
        checked_results.val += 1
        assert_eq(rows, expected)
        assert_true(advances.val > minimum_advances)
      }
    }
    Some({ operations, output, rows, live, })
  })
  assert_eq(checked_results.val, results.length())
}

///|
// Each callback either completes one Task or exercises its terminal refusal.
// The walker continues to own every exact predecessor and its physical close.
fn walk_local_managed_test_graph(
  run : @strategy.CapturedDAG,
  execute : (Int32, Array[LocalManagedGraphTestOutput]) -> LocalManagedGraphTestOutput? raise,
) -> Unit raise {
  let graph = @strategy.captured_dag_graph(run)
  let completed : Map[Int32, LocalManagedGraphTestOutput] = Map([])
  let execution_order = []
  let mut deliberately_stopped = false
  while @strategy.next_captured_task(run) is Some(task) {
    let producers = @strategy.captured_next_managed_producers(run)
    assert_eq(
      Some(producers.length()),
      @strategy.graph_task_input_count(graph, task),
    )
    // Supplied slots are lent directly from the Run. Keep each remaining
    // receiving slot, including distinct slots that refer to one producer.
    let inputs = producers
      .iter()
      .filter(producer => producer != -1)
      .map(producer => completed.get(producer).unwrap())
      .collect()
    match execute(task, inputs) {
      Some(output) => {
        completed[task] = output
        execution_order.push(task)
      }
      None => {
        deliberately_stopped = true
        break
      }
    }
  }
  if !deliberately_stopped {
    for task in 0..<@strategy.graph_task_count(graph) {
      assert_true(@strategy.captured_task_completed(run, task))
    }
  }
  for offset in 0..<execution_order.length() {
    let task = execution_order[execution_order.length() - 1 - offset]
    let entry = completed.get(task).unwrap()
    close_retained_host_consumer(
      run,
      task,
      entry.operations,
      entry.live,
      entry.output,
    )
    completed.remove(task)
    for _, remaining in completed {
      assert_true(
        @execution.managed_completed_output_available(remaining.output),
      )
    }
  }
  @strategy.stop_captured_dag(run)
  for task in 0..<@strategy.graph_task_count(graph) {
    @strategy.close_captured_task_output(run, task)
  }
  @strategy.refresh_captured_retention(run)
  let usage = @resources.ledger_usage(@strategy.captured_dag_ledger(run))
  assert_eq(usage.reserved_execution_bytes, 0L)
  assert_eq(usage.reserved_retention_bytes, 0L)
  assert_eq(usage.held_bytes, 0L)
}

///|
fn run_local_managed_carrier_test_task(
  installed : @local_driver.LocalDispatchModule,
  run : @strategy.CapturedDAG,
  task : Int32,
  inputs : Array[@local_driver.LocalManagedAvailableOutput[Int32]],
  rows : Array[Array[String]],
  obligations? : @execution.ManagedObligations,
  expected_input_return~ : @strategy.ManagedRelationInputCustody = InputsReturned,
) -> (
  @local_driver.LocalManagedDispatchOperations[Int32],
  @execution.CarrierManagedCompletedOutput,
  @carrier_runtime.Material,
) raise {
  let owner = @strategy.graph_task_owner(
    @strategy.captured_dag_graph(run),
    task,
  ).unwrap()
  let setup = match
    @local_driver.prepare_local_managed_dispatch_with_outputs(
      installed,
      inputs,
      obligations.unwrap_or_else(() => {
        @execution.process_managed_obligations(owner)
      }),
      0L,
    ) {
    Ok(Some(value)) => value
    Ok(None) => fail("Local managed Carrier task was not selected")
    Err(@local_driver.Configuration(@connector.Execution(InputSet))) =>
      fail("Local managed Carrier provider rejected the input set")
    Err(@local_driver.Configuration(InputUnavailable)) =>
      fail("Local managed Carrier task lacked an exact input")
    Err(_) => fail("Local managed Carrier task setup failed")
  }
  let operations = @local_driver.start_local_managed_dispatch_node(setup).unwrap()
  assert_eq(operations.inputs.length(), rows.length())
  for index, transfer in operations.inputs {
    for row in rows[index] {
      (transfer.append)(row).unwrap()
    }
    (transfer.finish)().unwrap()
  }
  (operations.execute)().unwrap()
  assert_local_managed_test_input_return(
    expected_input_return,
    (operations.settle)().unwrap(),
  )
  let completed = (operations.complete_carrier)().unwrap()
  let material = (operations.carrier_material)().unwrap()
  if !@execution.carrier_managed_completed_output_available(completed) {
    fail("Local managed Carrier completion was unavailable")
  }
  if !@strategy.captured_carrier_managed_task_output_matches(
      run,
      task,
      @strategy.captured_task_target(run, task).unwrap(),
      completed,
    ) {
    fail(
      "Local managed Carrier completion did not match task " + task.to_string(),
    )
  }
  (operations, completed, material)
}

///|
fn local_managed_start_refused(
  installed : @local_driver.LocalDispatchModule,
  run : @strategy.CapturedDAG,
  task : Int32,
) -> Bool raise {
  let owner = @strategy.graph_task_owner(
    @strategy.captured_dag_graph(run),
    task,
  ).unwrap()
  guard @local_driver.prepare_local_managed_dispatch(
      installed,
      [],
      @execution.process_managed_obligations(owner),
      0L,
    )
    is Ok(Some(setup)) else {
    fail("Local managed candidate was not prepared")
  }
  @local_driver.start_local_managed_dispatch_node(setup)
  is Err(Execution(ActivationNotAuthorized))
}

///|
fn run_local_managed_group_case(
  variant : String,
  input_expected : Array[String],
  group_expected : Array[String],
  second_expected : Array[String],
  activation~ : Bool = false,
  close_group_port~ : Bool = false,
  retain_result_export~ : Bool = false,
) -> Unit raise {
  let split = variant == "collections" ||
    variant == "numeric_filter" ||
    variant == "numeric_regroup"
  let (run, issuer) = captured_graph_fixture(
    local_values_group_chain=true,
    local_values_group_variant=variant,
    // This fixture retains every completed allocation through both consumers.
    // A split stage adds a fifth output (each reserves at most 8 MB), rather
    // than the four outputs covered by the shared fixture's 32 MB limit.
    ledger_limits=if split {
      Some({
        planning_work: 10000,
        attempts: 10,
        holdings: 10,
        transfer_bytes: 300000L,
        retained_bytes: 40000000L,
        execution_bytes: 134217728L,
      })
    } else {
      None
    },
  )
  let grant = if activation {
    @strategy.require_captured_task_activation(run)
    Some(@strategy.task_activation_covered())
  } else {
    None
  }
  let graph = @strategy.captured_dag_graph(run)
  let same_stage = variant == "keyed_same_stage" ||
    variant == "count_if_same_stage"
  let group_stage = if same_stage { 1 } else { 2 }
  let group_tasks = []
  for task in 0..<@strategy.graph_task_count(graph) {
    if @strategy.graph_task_unit_index(graph, task) == Some(group_stage) &&
      (
        !same_stage ||
        @strategy.graph_task_target(graph, task) == Some(@pipeline.Step(1))
      ) {
      group_tasks.push(task)
    }
  }
  if variant == "numeric" ||
    variant == "numeric_filter" ||
    variant == "numeric_regroup" {
    let numeric_steps : Array[Int32] = []
    let generated_steps : Array[Int32] = []
    let generated = dispatch_test_generated(run)
    let first_compute = @strategy.graph_captured_prefix(graph)
    for task in group_tasks {
      let count = @strategy.graph_task_numeric_observation_count(graph, task).unwrap()
      assert_eq(count % 2, 0)
      for index in 0..<(count / 2) {
        let mean = @strategy.graph_task_numeric_observation_at(
          graph,
          task,
          index * 2,
        ).unwrap()
        let total = @strategy.graph_task_numeric_observation_at(
          graph,
          task,
          index * 2 + 1,
        ).unwrap()
        let step = @strategy.task_numeric_observation_step(mean)
        assert_eq(@strategy.task_numeric_observation_step(total), step)
        assert_eq(@strategy.task_numeric_observation_name(mean), "mean")
        assert_eq(@strategy.task_numeric_observation_name(total), "total")
        numeric_steps.push(step)
      }
      // All Tasks in the group stage borrow the same authored sequence.
      if task == group_tasks[0] {
        @execution.generated_sequence_all_steps(
          generated[task - first_compute],
          fn(step) {
            match step {
              @lower.RowStep(kernel) =>
                if @lower.kernel_group(kernel) is Some(_) {
                  generated_steps.push(@lower.kernel_step(kernel))
                }
              _ => ()
            }
            true
          },
        )
        |> ignore
      }
    }
    let expected = if variant == "numeric_regroup" { [0, 1] } else { [0] }
    assert_eq(numeric_steps, expected)
    assert_eq(generated_steps, expected)
  }
  let registry = search_registry()
  let limits = dispatch_test_limits()
  let installed = @local_driver.prepare_local_dispatch_module(
    @host_driver.open_dispatch_driver(run),
    registry,
    @connector.capability_registration_at(registry, 0).unwrap(),
    dispatch_test_generated(run),
    limits.local_execution,
    limits.guards,
    limits.candidate_work,
  ).unwrap()
  let expanded = variant == "direct" ||
    variant == "ordered" ||
    variant == "collections" ||
    variant == "nested_distinct" ||
    variant == "filtered_expression" ||
    variant == "statistics" ||
    variant == "numeric" ||
    variant == "numeric_filter" ||
    variant == "numeric_regroup"
  let large_payload = variant == "global_counts_payload" ||
    variant == "long_text_key"
  configure_local_managed_test_inputs(
    installed,
    {
      max_rows: 100,
      values: limits.local_execution.rows.input_values,
      wire: {
        ..retained_attempt_wire_limits(),
        max_bytes: if large_payload {
          2048
        } else if expanded {
          512
        } else {
          100
        },
        max_nodes: if large_payload {
          512
        } else if expanded {
          100
        } else {
          20
        },
        max_depth: if variant == "nested_distinct" {
          10
        } else {
          4
        },
        max_columns: if expanded {
          6
        } else {
          4
        },
      },
      row: {
        max_bytes: if large_payload {
          2048
        } else if expanded {
          1000
        } else {
          100
        },
        max_nodes: if large_payload {
          512
        } else if expanded {
          100
        } else {
          20
        },
        max_depth: if variant == "nested_distinct" {
          10
        } else {
          4
        },
        max_text_bytes: if large_payload {
          2048
        } else if expanded {
          1000
        } else {
          100
        },
      },
      max_batch_bytes: if large_payload {
        2048
      } else if expanded {
        512
      } else {
        64
      },
    },
    limits,
  )
  configure_local_managed_test_output(installed, limits)

  let bounded_global = variant == "empty_global" ||
    variant == "global_counts" ||
    variant == "global_count_if" ||
    variant == "count_if_same_stage" ||
    variant == "global_counts_payload" ||
    variant == "long_text_key" ||
    variant == "keyed" ||
    variant == "keyed_same_stage" ||
    variant == "compound" ||
    variant == "empty_keyed" ||
    variant == "counts" ||
    // General direct aggregates use the bounded group provider.
    variant == "direct" ||
    variant == "ordered" ||
    variant == "collections" ||
    variant == "nested_distinct" ||
    variant == "filtered_expression" ||
    variant == "statistics" ||
    // Selected numeric reductions run inside the bounded group provider.
    variant == "numeric" ||
    variant == "numeric_filter" ||
    variant == "numeric_regroup"
  if !activation && !close_group_port && !retain_result_export {
    let expectations = []
    if !same_stage {
      expectations.push(("compute_a", "r", input_expected, 0))
    }
    expectations.push(
      ("compute_b", "r", group_expected, if bounded_global { 1 } else { 0 }),
    )
    expectations.push(("compute_c", "r", group_expected, 0))
    expectations.push(("compute_d", "r", second_expected, 0))
    check_local_managed_graph_results(installed, run, expectations[:])
    @mock.close_mock_query_issuer(issuer)
    return
  }
  let first_task = @strategy.graph_stage_target_task(
    graph,
    group_stage + 1,
    @pipeline.Step(0),
  ).unwrap()
  let second_task = @strategy.graph_stage_target_task(
    graph,
    group_stage + 2,
    @pipeline.Step(0),
  ).unwrap()
  let initial_task = @strategy.next_captured_task(run).unwrap()
  if activation {
    let usage = @resources.ledger_usage(@strategy.captured_dag_ledger(run))
    assert_true(local_managed_start_refused(installed, run, initial_task))
    assert_eq(
      @resources.ledger_usage(@strategy.captured_dag_ledger(run)),
      usage,
    )
    assert_false(@strategy.captured_task_completed(run, initial_task))
    // A descendant cannot use the grant for the actual ready Task.
    assert_true(
      @strategy.authorize_captured_task_activation(
        run,
        first_task,
        @strategy.task_activation_covered(),
      )
      is Err(NotReady),
    )
  }
  let values = if group_tasks.contains(initial_task) {
    None
  } else {
    let live = Ref(true)
    let (ops, output) = run_local_managed_test_task(
      installed,
      run,
      initial_task,
      [],
      [],
      initial_task,
      live,
      grant?,
    )
    let rows = local_managed_test_rows(ops)
    assert_eq(rows, input_expected)
    Some((initial_task, ops, live, output, rows))
  }

  // Execute every selected task owned by the GROUP stage. Its assertion,
  // aggregate, filter, and second aggregate may now have independent owners.
  let intermediates : Array[
    (Int32, @local_driver.LocalManagedDispatchOperations[Int32], Ref[Bool]),
  ] = []
  let mut previous_task = values.map(value => value.0)
  let mut previous_output = values.map(value => value.3)
  let mut group_rows = values.map(value => value.4).unwrap_or([])
  for task in group_tasks {
    let live = Ref(true)
    let execution_advances = Ref(0)
    let producers = @strategy.captured_next_managed_producers(run)
    let (inputs, rows) = match (previous_task, previous_output) {
      (Some(producer), Some(output)) => {
        assert_eq(producers, [producer])
        ([output], [group_rows])
      }
      _ => {
        assert_true(producers.is_empty())
        ([], [])
      }
    }
    let (ops, output) = run_local_managed_test_task(
      installed,
      run,
      task,
      inputs,
      rows,
      task,
      live,
      execution_quantum=if bounded_global { 1 } else { 0 },
      execution_advances=Some(execution_advances),
      require_provider=bounded_global,
      grant?,
    )
    if bounded_global {
      assert_true(execution_advances.val > 1)
    }
    intermediates.push((task, ops, live))
    previous_task = Some(task)
    previous_output = Some(output)
    group_rows = local_managed_test_rows(ops)
  }
  assert_eq(group_rows, group_expected)
  let groups = previous_output.unwrap()

  let retained = if retain_result_export {
    guard intermediates.last() is Some((producer_task, ops, _)) else {
      fail("missing the original Unit completion")
    }
    let unit = @strategy.pin_captured_completed_unit_results(
      run, group_stage, 1, 2,
    ).unwrap()
    let borrow = @strategy.captured_completed_unit_result_at(unit, 0).unwrap()
    let values = limits.local_execution.rows.input_values
    let row : @execution.RetainedRowDecodeLimits = {
      max_bytes: 1024,
      max_nodes: 24,
      max_depth: 6,
      max_text_bytes: 1024,
    }
    fn convert() {
      let bridge = @execution.prepare_managed_publication_bridge(
        groups,
        (ops.material)().unwrap(),
        10,
        values,
        16,
        1024,
      ).unwrap()
      for wire in group_rows {
        @execution.append_managed_publication_bridge_wire(bridge, wire, row).unwrap()
      }
      let completed = @execution.finish_managed_publication_bridge(bridge).unwrap()
      let wire = row_wire_limits()
      let preparation = @execution.start_completed_result_relation_export(
        completed,
        @strategy.captured_any_result_borrow_occurrence(borrow),
        {
          max_fields: 10,
          max_mapping_work: 100,
          max_order_work: 100,
          max_workspace_entries: 16,
        },
        10,
        values,
        wire,
        wire,
        { max_fields: 10, max_bytes: 1024, max_nodes: 100, max_depth: 10, },
        64,
      ).unwrap()
      for _ in 0..<64 {
        if @execution.advance_completed_result_relation_export(preparation, 16).unwrap().0 {
          break
        }
      }
      let stream = @execution.finish_completed_result_relation_export_preparation(
        preparation,
      ).unwrap()
      while @execution.next_completed_output_export(stream).unwrap() is Some(_) {

      }
      let (receipt, _) = @execution.finish_completed_relation_export(stream).unwrap()
      (bridge, preparation, receipt)
    }
    let (bridge, preparation, receipt) = convert()
    let handoff = @strategy.prepare_captured_completed_unit_result_handoff(
      unit,
      0,
      @strategy.ResidentUnitResultExport(groups, bridge),
      preparation,
      receipt,
    ).unwrap()
    let exported = @execution.completed_relation_export_original_source(receipt).unwrap()
    assert_true(
      @strategy.captured_completed_unit_result_export_matches_output(
        handoff, run, group_stage, producer_task, exported,
      ),
    )
    assert_false(
      @strategy.captured_completed_unit_result_export_matches_output(
        handoff, run, group_stage, first_task, exported,
      ),
    )
    assert_false(
      @strategy.captured_completed_unit_result_export_matches_output(
        handoff,
        run,
        group_stage + 1,
        producer_task,
        exported,
      ),
    )
    let edge_at = (task : Int32) => {
      for index in 0..<@strategy.graph_data_count(graph) {
        let edge = @strategy.graph_data_at(graph, index).unwrap()
        if @strategy.data_edge_consumer(edge) == task {
          return Some(index)
        }
      }
      None
    }
    let first = edge_at(first_task).unwrap()
    let second = edge_at(second_task).unwrap()
    assert_true(
      @strategy.retain_captured_completed_unit_result_input(
        handoff, second, 16, 1024,
      )
      is Err(ForeignCandidate),
    )
    assert_false(@strategy.captured_next_task_has_prepared_input(run, 0))
    let (first_input, first_read) = @strategy.retain_captured_completed_unit_result_input(
      handoff, first, 16, 1024,
    ).unwrap()
    let (same_input, same_read) = @strategy.retain_captured_completed_unit_result_input(
      handoff, first, 16, 1024,
    ).unwrap()
    assert_eq(same_input, first_input)
    assert_true(physical_equal(same_read, first_read))
    assert_true(@execution.producer_read_has_cell_access(first_read))
    assert_true(
      @strategy.captured_completed_unit_result_input_matches(
        handoff, first, first_read,
      ),
    )
    assert_false(
      @strategy.captured_completed_unit_result_input_matches(
        handoff, second, first_read,
      ),
    )
    let rebound = @execution.rebind_producer_representation(
      first_read,
      @execution.producer_read_original_output(first_read).unwrap(),
    ).unwrap()
    assert_true(@execution.producer_read_same_binding(first_read, rebound))
    assert_false(
      @strategy.captured_completed_unit_result_input_matches(
        handoff, first, rebound,
      ),
    )
    assert_true(
      physical_equal(
        first_read,
        @strategy.captured_task_input(
          run,
          first_task,
          16,
          1024,
          input_index=first_input,
        ).unwrap(),
      ),
    )
    // Re-admit equal bytes independently for the negative control. That
    // conversion cannot replace the one already attached to this receiver.
    let (foreign_bridge, foreign_preparation, foreign_receipt) = convert()
    assert_eq(
      @execution.output_stream_identity(
        @execution.completed_relation_export_content(receipt),
      ),
      @execution.output_stream_identity(
        @execution.completed_relation_export_content(foreign_receipt),
      ),
    )
    let competing = @execution.completed_relation_export_original_source(
      foreign_receipt,
    ).unwrap()
    // Both bridges retain the same upstream completion. The pending reader
    // below must still refuse the independently constructed receiving view.
    assert_true(
      @strategy.captured_completed_unit_result_export_matches_output(
        handoff, run, group_stage, producer_task, competing,
      ),
    )
    assert_true(
      @strategy.prepare_captured_completed_unit_result_handoff(
        unit,
        0,
        @strategy.ResidentUnitResultExport(groups, foreign_bridge),
        preparation,
        receipt,
      )
      is Err(ForeignCandidate),
    )
    let replacement = @strategy.prepare_captured_completed_unit_result_handoff(
      unit,
      0,
      @strategy.ResidentUnitResultExport(groups, foreign_bridge),
      foreign_preparation,
      foreign_receipt,
    ).unwrap()
    assert_false(
      @strategy.captured_completed_unit_result_input_matches(
        replacement, first, first_read,
      ),
    )
    assert_true(
      @strategy.retain_captured_completed_unit_result_input(
        replacement, first, 16, 1024,
      )
      is Err(ForeignCandidate),
    )
    @execution.cancel_completed_relation_export_receipt(foreign_receipt)
    @execution.close_managed_publication_bridge(foreign_bridge)
    let original = @strategy.captured_pending_task_input_output(
      run, first_task, 0,
    ).unwrap()
    Some(
      (
        unit, bridge, receipt, handoff, second, original, producer_task, first, first_read,
      ),
    )
  } else {
    None
  }
  let supplied = if retained is Some(_) {
    Some([@local_driver.local_managed_captured_relation_input()])
  } else {
    None
  }

  if close_group_port {
    assert_eq(@strategy.captured_next_managed_producers(run), [
      previous_task.unwrap(),
    ])
  }
  let first_live = Ref(true)
  let (first_ops, first) = run_local_managed_test_task(
    installed,
    run,
    first_task,
    [groups],
    if retained is Some(_) {
      []
    } else {
      [group_rows]
    },
    first_task,
    first_live,
    ordered_outputs=supplied,
    grant?,
  )
  if retained is Some(_) {
    assert_true(
      first_ops.inputs.is_empty() && first_ops.retained_inputs.is_empty(),
    )
  }
  assert_eq(local_managed_test_rows(first_ops), group_rows)
  let return_first_consumer = () => {
    assert_true(@execution.managed_completed_output_available(first))
    first_live.val = false
    @strategy.close_captured_task_output(run, first_task)
    (first_ops.close)()
    (first_ops.cleanup_refresh)() |> ignore
    assert_false(@execution.managed_completed_output_available(first))
    assert_true(@execution.managed_completed_output_available(groups))
  }

  if retained
    is Some((unit, _, _, handoff, edge, original, _, first_edge, first_read)) {
    assert_true(
      @strategy.captured_completed_unit_result_input_retained(
        handoff, first_edge, first_read,
      ),
    )
    let rebound = @execution.rebind_producer_representation(
      first_read, original,
    ).unwrap()
    assert_true(@execution.producer_read_same_binding(first_read, rebound))
    assert_false(
      @strategy.captured_completed_unit_result_input_retained(
        handoff, first_edge, rebound,
      ),
    )
    // Return the first physical consumer before the other receiving Task
    // starts. The shared Result export and its single producer pin still live.
    assert_false(@strategy.captured_task_completed(run, second_task))
    return_first_consumer()
    assert_eq(@strategy.captured_completed_unit_result_count(unit), 1)
    assert_true(
      @strategy.pin_captured_completed_unit_results(run, group_stage, 1, 2)
      is Err(Physical(HoldingLimit)),
    )
    let (input, read) = @strategy.retain_captured_completed_unit_result_input(
      handoff, edge, 16, 1024,
    ).unwrap()
    assert_true(@execution.producer_read_has_cell_access(read))
    assert_true(
      @strategy.captured_completed_unit_result_input_matches(
        handoff, edge, read,
      ),
    )
    assert_false(
      @strategy.captured_completed_unit_result_input_matches(
        handoff, edge, first_read,
      ),
    )
    assert_false(
      @strategy.captured_completed_unit_result_input_matches(
        handoff, first_edge, first_read,
      ),
    )
    assert_true(
      physical_equal(
        read,
        @strategy.captured_task_input(
          run,
          second_task,
          16,
          1024,
          input_index=input,
        ).unwrap(),
      ),
    )
    let received = @strategy.captured_pending_task_input_output(
      run, second_task, input,
    ).unwrap()
    assert_true(physical_equal(original, received))
  }
  if close_group_port {
    assert_eq(@strategy.captured_next_managed_producers(run), [
      previous_task.unwrap(),
    ])
  }
  let second_live = Ref(true)
  let (second_ops, second) = run_local_managed_test_task(
    installed,
    run,
    second_task,
    [groups],
    if retained is Some(_) {
      []
    } else {
      [group_rows]
    },
    second_task,
    second_live,
    ordered_outputs=supplied,
    grant?,
  )
  if retained is Some(_) {
    assert_true(
      second_ops.inputs.is_empty() && second_ops.retained_inputs.is_empty(),
    )
  }
  assert_eq(local_managed_test_rows(second_ops), second_expected)
  assert_true(@execution.managed_completed_output_available(second))
  if close_group_port {
    let (producer, operations, live) = intermediates.last().unwrap()
    let target = @strategy.captured_task_target(run, producer).unwrap()
    assert_true(
      @strategy.captured_managed_task_output_matches(
        run, producer, target, groups,
      ),
    )
    let ledger = @strategy.captured_dag_ledger(run)
    let held = @resources.ledger_usage(ledger).held_bytes
    let producer_bytes = @execution.managed_completed_output_storage_bytes(
      groups,
    ).unwrap()
    assert_true(producer_bytes > 0L)
    live.val = false
    @strategy.close_captured_task_output(run, producer)
    (operations.close)()
    (operations.cleanup_refresh)() |> ignore
    assert_false(
      @strategy.captured_managed_task_output_matches(
        run, producer, target, groups,
      ),
    )
    assert_eq(@resources.ledger_usage(ledger).held_bytes, held)
    assert_true(@execution.managed_completed_output_available(first))
    assert_true(@execution.managed_completed_output_available(second))
    assert_eq(local_managed_test_rows(first_ops), group_expected)
    assert_eq(local_managed_test_rows(second_ops), second_expected)
    close_retained_host_consumer(run, first_task, first_ops, first_live, first)
    assert_true(@execution.managed_completed_output_available(second))
    assert_eq(local_managed_test_rows(second_ops), second_expected)
    close_retained_host_consumer(
      run,
      second_task,
      second_ops,
      second_live,
      second,
      released_parent_bytes=producer_bytes,
    )
  } else {
    if retained is None {
      return_first_consumer()
    }
    assert_false(@execution.managed_completed_output_available(first))
    assert_true(@execution.managed_completed_output_available(second))
    assert_true(@execution.managed_completed_output_available(groups))
    second_live.val = false
    @strategy.close_captured_task_output(run, second_task)
    (second_ops.close)()
    (second_ops.cleanup_refresh)() |> ignore
  }
  if retained
    is Some(
      (
        unit,
        bridge,
        receipt,
        handoff,
        _,
        _,
        producer_task,
        first_edge,
        first_read,
      ),
    ) {
    let output = @execution.completed_relation_export_original_source(receipt).unwrap()
    assert_true(@strategy.release_captured_completed_unit_results(unit))
    assert_false(@strategy.release_captured_completed_unit_results(unit))
    assert_false(
      @strategy.captured_completed_unit_result_input_retained(
        handoff, first_edge, first_read,
      ),
    )
    assert_false(
      @strategy.captured_completed_unit_result_export_matches_output(
        handoff, run, group_stage, producer_task, output,
      ),
    )
    @execution.cancel_completed_relation_export_receipt(receipt)
    @execution.close_managed_publication_bridge(bridge)
  }
  for index = intermediates.length() - 1; index >= 0; index = index - 1 {
    let (task, ops, live) = intermediates[index]
    if live.val {
      live.val = false
      @strategy.close_captured_task_output(run, task)
      (ops.close)()
      (ops.cleanup_refresh)() |> ignore
    }
  }
  if values is Some((task, operations, live, _, _)) {
    live.val = false
    @strategy.close_captured_task_output(run, task)
    (operations.close)()
    (operations.cleanup_refresh)() |> ignore
  }
  @strategy.stop_captured_dag(run)
  @strategy.close_captured_task_output(run, 0)
  @strategy.refresh_captured_retention(run)
  let usage = @resources.ledger_usage(@strategy.captured_dag_ledger(run))
  assert_eq(usage.reserved_execution_bytes, 0L)
  assert_eq(usage.reserved_retention_bytes, 0L)
  assert_eq(usage.held_bytes, 0L)
  @mock.close_mock_query_issuer(issuer)
}

///|
test "Local siblings share the completed producer's one Result conversion" {
  run_local_managed_group_case(
    "keyed",
    ["{\"id\":null}", "{\"id\":1}", "{\"id\":1}"],
    ["{\"id\":null,\"n\":1}", "{\"id\":1,\"n\":2}"],
    ["{\"n\":1,\"id\":null}", "{\"n\":2,\"id\":1}"],
    retain_result_export=true,
  )
}

///|
test "Local managed group count orders nullable keys for two consumers" {
  run_local_managed_group_case(
    "keyed",
    ["{\"id\":null}", "{\"id\":1}", "{\"id\":1}"],
    ["{\"id\":null,\"n\":1}", "{\"id\":1,\"n\":2}"],
    ["{\"n\":1,\"id\":null}", "{\"n\":2,\"id\":1}"],
  )
}

///|
test "Local same-stage keyed count retains two independently ordered consumers" {
  run_local_managed_group_case(
    "keyed_same_stage",
    ["{\"id\":null}", "{\"id\":1}", "{\"id\":1}"],
    ["{\"id\":null,\"n\":1}", "{\"id\":1,\"n\":2}"],
    ["{\"n\":1,\"id\":null}", "{\"n\":2,\"id\":1}"],
    activation=true,
  )
}

///|
test "Local managed start refuses a required activation without a grant" {
  run_local_managed_group_case(
    "keyed",
    ["{\"id\":null}", "{\"id\":1}", "{\"id\":1}"],
    ["{\"id\":null,\"n\":1}", "{\"id\":1,\"n\":2}"],
    ["{\"n\":1,\"id\":null}", "{\"n\":2,\"id\":1}"],
    activation=true,
  )
}

///|
test "Local managed count carries a long text key to two consumers" {
  let key = local_count_long_key()
  run_local_managed_group_case(
    "long_text_key",
    ["{\"id\":\"" + key + "\"}"],
    ["{\"id\":\"" + key + "\",\"n\":1}"],
    ["{\"n\":1,\"id\":\"" + key + "\"}"],
  )
}

///|
test "Local managed group count preserves compound canonical order" {
  run_local_managed_group_case(
    "compound",
    [
      "{\"a\":1,\"b\":\"b\"}", "{\"a\":null,\"b\":\"a\"}", "{\"a\":1,\"b\":\"a\"}",
      "{\"a\":null,\"b\":\"a\"}",
    ],
    [
      "{\"a\":null,\"b\":\"a\",\"n\":2}", "{\"a\":1,\"b\":\"a\",\"n\":1}", "{\"a\":1,\"b\":\"b\",\"n\":1}",
    ],
    [
      "{\"n\":2,\"b\":\"a\",\"a\":null}", "{\"n\":1,\"b\":\"a\",\"a\":1}", "{\"n\":1,\"b\":\"b\",\"a\":1}",
    ],
  )
}

///|
test "Local managed keyed group emits no group for empty input" {
  run_local_managed_group_case("empty_keyed", [], [], [])
}

///|
test "Local managed global group emits zero for empty input" {
  run_local_managed_group_case("empty_global", [], ["{\"n\":0}"], ["{\"n\":0}"])
}

///|
test "Local managed bounded global count distinguishes null fields" {
  run_local_managed_group_case(
    "global_counts",
    ["{\"id\":null}", "{\"id\":1}", "{\"id\":1}"],
    ["{\"n\":3,\"present\":2}"],
    ["{\"present\":2,\"n\":3}"],
  )
}

///|
test "Local managed count_if uses bounded provider with two consumers" {
  run_local_managed_group_case(
    "global_count_if",
    [
      "{\"flag\":true}", "{\"flag\":false}", "{\"flag\":null}", "{\"flag\":true}",
    ],
    ["{\"hits\":2,\"n\":4}"],
    ["{\"n\":4,\"hits\":2}"],
  )
}

///|
test "Local same-stage count_if uses bounded provider with two consumers" {
  run_local_managed_group_case(
    "count_if_same_stage",
    [
      "{\"flag\":true}", "{\"flag\":false}", "{\"flag\":null}", "{\"flag\":true}",
    ],
    ["{\"hits\":2,\"n\":4}"],
    ["{\"n\":4,\"hits\":2}"],
  )
}

///|
test "Local managed count with unused nested input reaches two consumers" {
  run_local_managed_group_case(
    "global_counts_payload",
    [local_count_payload_row()],
    ["{\"n\":1,\"present\":1}"],
    ["{\"present\":1,\"n\":1}"],
  )
}

///|
fn assert_standard_host_cancels_bounded_count(
  variant : String,
  before_cancel~ : Int32 = 1,
) -> Unit raise {
  let (run, issuer) = captured_graph_fixture(
    local_values_group_chain=true,
    local_values_group_variant=variant,
  )
  let registry = search_registry()
  let limits = dispatch_test_limits()
  let installed = @local_driver.prepare_local_dispatch_module(
    @host_driver.open_dispatch_driver(run),
    registry,
    @connector.capability_registration_at(registry, 0).unwrap(),
    dispatch_test_generated(run),
    limits.local_execution,
    limits.guards,
    limits.candidate_work,
  ).unwrap()
  let large_payload = variant == "global_counts_payload" ||
    variant == "long_text_key"
  let expanded = variant == "direct" ||
    variant == "ordered" ||
    variant == "collections" ||
    variant == "statistics" ||
    variant == "numeric"
  @local_driver.configure_local_retained_inputs(
    installed,
    {
      max_rows: 100,
      values: limits.local_execution.rows.input_values,
      wire: {
        ..retained_attempt_wire_limits(),
        max_bytes: if large_payload {
          2048
        } else if expanded {
          512
        } else {
          256
        },
        max_nodes: if large_payload {
          512
        } else if expanded {
          100
        } else {
          20
        },
        max_columns: if expanded {
          6
        } else {
          4
        },
      },
      row: {
        max_bytes: if large_payload {
          2048
        } else if expanded {
          1000
        } else {
          100
        },
        max_nodes: if large_payload {
          512
        } else if expanded {
          100
        } else {
          20
        },
        max_depth: 4,
        max_text_bytes: if large_payload {
          2048
        } else if expanded {
          1000
        } else {
          100
        },
      },
      max_batch_bytes: if large_payload {
        2048
      } else if expanded {
        512
      } else {
        256
      },
    },
    None,
  ).unwrap()
  let value_live = Ref(true)
  let (value_ops, values) = run_local_managed_test_task(
    installed,
    run,
    1,
    [],
    [],
    1,
    value_live,
  )
  let operations = start_local_managed_test_task_operations(
    installed,
    run,
    2,
    [values],
    [local_managed_test_rows(value_ops)],
    require_provider=true,
  )
  for _ in 0..<before_cancel {
    let next = (operations.advance)(1).unwrap()
    assert_false(next.complete)
    assert_eq(next.work, 1L)
  }
  assert_true((operations.request_cancel)())
  assert_true((operations.advance)(1) is Err(Execution(Stopped)))
  assert_true((operations.execution_stopped)())
  assert_true((operations.output_row)(0) is Err(_))
  assert_true(
    (operations.complete)(2, operations.storage_bytes, fn() { true }) is Err(_),
  )
  assert_true((operations.settle)().unwrap() is InputsRetained)
  assert_true((operations.cleanup_refresh)())
  assert_false(@strategy.captured_task_completed(run, 2))
  assert_true(@execution.managed_completed_output_available(values))
  value_live.val = false
  @strategy.close_captured_task_output(run, 1)
  (value_ops.close)()
  (value_ops.cleanup_refresh)() |> ignore
  @strategy.stop_captured_dag(run)
  @strategy.close_captured_task_output(run, 0)
  @strategy.close_captured_task_output(run, 2)
  @strategy.refresh_captured_retention(run)
  let usage = @resources.ledger_usage(@strategy.captured_dag_ledger(run))
  assert_eq(usage.reserved_execution_bytes, 0L)
  assert_eq(usage.reserved_retention_bytes, 0L)
  assert_eq(usage.held_bytes, 0L)
  @mock.close_mock_query_issuer(issuer)
}

///|
test "standard Host cancels global count after bounded work" {
  assert_standard_host_cancels_bounded_count("global_counts")
}

///|
test "standard Host cancels count_if after bounded work" {
  assert_standard_host_cancels_bounded_count(
    "global_count_if",
    before_cancel=20,
  )
}

///|
test "standard Host cancels same-stage count_if after bounded work" {
  assert_standard_host_cancels_bounded_count(
    "count_if_same_stage",
    before_cancel=20,
  )
}

///|
test "standard Host cancels keyed count after bounded work" {
  assert_standard_host_cancels_bounded_count("keyed")
}

///|
test "standard Host cancels same-stage keyed count after bounded work" {
  assert_standard_host_cancels_bounded_count(
    "keyed_same_stage",
    before_cancel=12,
  )
}

///|
test "standard Host cancels count inside unused nested input" {
  // Metadata and row entry take fewer than 80 steps; the 256 array elements
  // leave this request inside value measurement rather than row counting.
  assert_standard_host_cancels_bounded_count(
    "global_counts_payload",
    before_cancel=80,
  )
}

///|
test "standard Host cancels a long keyed count after positive work" {
  assert_standard_host_cancels_bounded_count("long_text_key", before_cancel=30)
}

///|
test "standard Host cancels direct aggregates after bounded work" {
  assert_standard_host_cancels_bounded_count("direct", before_cancel=20)
}

///|
test "standard Host cancels ordered aggregates after bounded work" {
  assert_standard_host_cancels_bounded_count("ordered", before_cancel=20)
}

///|
test "standard Host cancels collection aggregates after bounded work" {
  assert_standard_host_cancels_bounded_count("collections", before_cancel=20)
}

///|
test "standard Host cancels group statistics after bounded work" {
  assert_standard_host_cancels_bounded_count("statistics", before_cancel=20)
}

///|
test "standard Host cancels a numeric group after bounded work" {
  assert_standard_host_cancels_bounded_count("numeric", before_cancel=20)
}

///|
test "standard Host cancels filtered expression aggregates after bounded work" {
  assert_standard_host_cancels_bounded_count(
    "filtered_expression",
    before_cancel=20,
  )
}

///|
test "Local managed group distinguishes row and field counts" {
  run_local_managed_group_case(
    "counts",
    ["{\"id\":null}", "{\"id\":1}", "{\"id\":1}"],
    ["{\"id\":null,\"n\":1,\"present\":0}", "{\"id\":1,\"n\":2,\"present\":2}"],
    ["{\"present\":0,\"n\":1,\"id\":null}", "{\"present\":2,\"n\":2,\"id\":1}"],
  )
}

///|
test "Local managed direct aggregates reach two independent consumers" {
  run_local_managed_group_case(
    "direct",
    [
      "{\"amount\":\"1.25\",\"flag\":true,\"k\":2,\"label\":\"b\"}", "{\"amount\":\"-0.25\",\"flag\":true,\"k\":null,\"label\":\"a\"}",
      "{\"amount\":null,\"flag\":null,\"k\":1,\"label\":null}", "{\"amount\":\"2.00\",\"flag\":false,\"k\":2,\"label\":\"a\"}",
      "{\"amount\":\"0.50\",\"flag\":false,\"k\":null,\"label\":\"c\"}",
    ],
    [
      "{\"distinct_labels\":2,\"highest\":\"c\",\"hits\":1,\"k\":null,\"lowest\":\"a\",\"total\":\"0.25\"}",
      "{\"distinct_labels\":0,\"highest\":null,\"hits\":0,\"k\":1,\"lowest\":null,\"total\":null}",
      "{\"distinct_labels\":2,\"highest\":\"b\",\"hits\":1,\"k\":2,\"lowest\":\"a\",\"total\":\"3.25\"}",
    ],
    [
      "{\"total\":\"0.25\",\"lowest\":\"a\",\"k\":null,\"hits\":1,\"highest\":\"c\",\"distinct_labels\":2}",
      "{\"total\":null,\"lowest\":null,\"k\":1,\"hits\":0,\"highest\":null,\"distinct_labels\":0}",
      "{\"total\":\"3.25\",\"lowest\":\"a\",\"k\":2,\"hits\":1,\"highest\":\"b\",\"distinct_labels\":2}",
    ],
  )
}

///|
test "Local managed ordered aggregates reach two independent consumers" {
  run_local_managed_group_case(
    "ordered",
    [
      "{\"id\":1,\"k\":1,\"label\":null}", "{\"id\":2,\"k\":1,\"label\":\"low\"}",
      "{\"id\":3,\"k\":1,\"label\":\"high\"}", "{\"id\":1,\"k\":2,\"label\":null}",
    ],
    [
      "{\"first_asc\":\"low\",\"first_desc\":\"high\",\"k\":1,\"last_asc\":\"high\",\"last_desc\":\"low\"}",
      "{\"first_asc\":null,\"first_desc\":null,\"k\":2,\"last_asc\":null,\"last_desc\":null}",
    ],
    [
      "{\"last_desc\":\"low\",\"last_asc\":\"high\",\"k\":1,\"first_desc\":\"high\",\"first_asc\":\"low\"}",
      "{\"last_desc\":null,\"last_asc\":null,\"k\":2,\"first_desc\":null,\"first_asc\":null}",
    ],
  )
}

///|
test "Local managed collection aggregates reach two independent consumers" {
  run_local_managed_group_case(
    "collections",
    [
      "{\"id\":1,\"k\":1,\"label\":\"a\"}", "{\"id\":2,\"k\":1,\"label\":null}",
      "{\"id\":3,\"k\":1,\"label\":\"b\"}",
    ],
    ["{\"items\":[\"a\",\"b\"],\"k\":1,\"n\":3,\"text\":\"b|a\"}"],
    ["{\"text\":\"b|a\",\"n\":3,\"k\":1,\"items\":[\"a\",\"b\"]}"],
  )
}

///|
test "Local managed nested distinct count reaches two independent consumers" {
  run_local_managed_group_case(
    "nested_distinct",
    [
      "{\"v\":[[[[[[1]]]]]]}", "{\"v\":[[[[[[1]]]]]]}", "{\"v\":[[[[[[2]]]]]]}",
      "{\"v\":null}",
    ],
    ["{\"n\":2}"],
    ["{\"n\":2}"],
  )
}

///|
test "Local managed filtered expressions reach two independent consumers" {
  run_local_managed_group_case(
    "filtered_expression",
    [
      "{\"id\":0,\"k\":1}", "{\"id\":1,\"k\":1}", "{\"id\":2,\"k\":1}", "{\"id\":2,\"k\":1}",
    ],
    ["{\"k\":1,\"lowest\":5}"],
    ["{\"lowest\":5,\"k\":1}"],
  )
}

///|
test "Local managed group statistics reach two independent consumers" {
  run_local_managed_group_case(
    "statistics",
    ["{\"n\":1}", "{\"n\":2}", "{\"n\":3}", "{\"n\":null}"],
    [
      "{\"continuous\":2,\"discrete\":2,\"population\":" +
      "0.6666666666666666,\"population_deviation\":" +
      "0.816496580927726,\"sample\":1,\"sample_deviation\":1}",
    ],
    [
      "{\"sample_deviation\":1,\"sample\":1," +
      "\"population_deviation\":0.816496580927726," +
      "\"population\":0.6666666666666666,\"discrete\":2," +
      "\"continuous\":2}",
    ],
  )
}

///|
test "Local managed numeric reductions reach two independent consumers" {
  run_local_managed_group_case(
    "numeric",
    [
      "{\"k\":1,\"n\":10000000000000000}", "{\"k\":1,\"n\":1}", "{\"k\":1,\"n\":-10000000000000000}",
      "{\"k\":null,\"n\":null}",
    ],
    [
      "{\"k\":null,\"mean\":null,\"total\":null}", "{\"k\":1,\"mean\":0,\"total\":0}",
    ],
    [
      "{\"total\":null,\"mean\":null,\"k\":null}", "{\"total\":0,\"mean\":0,\"k\":1}",
    ],
  )
}

///|
test "Local seals numeric groups before a same-task filter" {
  run_local_managed_group_case(
    "numeric_filter",
    [
      "{\"k\":1,\"n\":10000000000000000}", "{\"k\":1,\"n\":1}", "{\"k\":1,\"n\":-10000000000000000}",
      "{\"k\":null,\"n\":null}",
    ],
    ["{\"k\":1,\"mean\":0,\"total\":0}"],
    ["{\"total\":0,\"mean\":0,\"k\":1}"],
  )
}

///|
test "Local seals each numeric group occurrence domain independently" {
  run_local_managed_group_case(
    "numeric_regroup",
    [
      "{\"k\":1,\"n\":10000000000000000}", "{\"k\":1,\"n\":1}", "{\"k\":1,\"n\":-10000000000000000}",
      "{\"k\":null,\"n\":null}",
    ],
    ["{\"mean\":0,\"total\":0}"],
    ["{\"total\":0,\"mean\":0}"],
  )
}

///|
test "Local split numeric Group keeps descendants after private port close" {
  run_local_managed_group_case(
    "numeric_regroup",
    [
      "{\"k\":1,\"n\":10000000000000000}", "{\"k\":1,\"n\":1}", "{\"k\":1,\"n\":-10000000000000000}",
      "{\"k\":null,\"n\":null}",
    ],
    ["{\"mean\":0,\"total\":0}"],
    ["{\"total\":0,\"mean\":0}"],
    close_group_port=true,
  )
}

///|
test "fixed consumer borrows only the Local managed predecessor's original Relation" {
  fn completed_values() -> (
    @strategy.CapturedDAG,
    @mock.MockQueryIssuer,
    @local_driver.LocalManagedDispatchOperations[Int32],
    @execution.ManagedCompletedOutput[Int32],
    @execution.CompletedOutput,
  ) raise {
    let (run, issuer) = captured_graph_fixture(local_values_group_chain=true)
    @strategy.configure_strategy_search(run, {
      max_offers: 6,
      max_strategies: 8,
      max_work: 1000,
      max_revisions: 4,
    }).unwrap()
    let registry = search_registry()
    let limits = dispatch_test_limits()
    let installed = @local_driver.prepare_local_dispatch_module(
      @host_driver.open_dispatch_driver(run),
      registry,
      @connector.capability_registration_at(registry, 0).unwrap(),
      dispatch_test_generated(run),
      limits.local_execution,
      limits.guards,
      limits.candidate_work,
    ).unwrap()
    configure_local_managed_test_inputs(
      installed,
      {
        max_rows: 100,
        values: limits.local_execution.rows.input_values,
        wire: { ..retained_attempt_wire_limits(), max_columns: 4, },
        row: {
          max_bytes: 100,
          max_nodes: 20,
          max_depth: 4,
          max_text_bytes: 100,
        },
        max_batch_bytes: 64,
      },
      limits,
    )
    configure_local_managed_test_output(installed, limits)
    let (operations, managed) = run_local_managed_test_task(
      installed,
      run,
      1,
      [],
      [],
      1,
      Ref(true),
    )
    let output = (operations.publication_output)(managed).unwrap()
    (run, issuer, operations, managed, output)
  }

  let (run, issuer, operations, managed, original) = completed_values()
  let (
    foreign,
    foreign_issuer,
    foreign_operations,
    foreign_managed,
    foreign_output,
  ) = completed_values()
  let graph = @strategy.captured_dag_graph(run)
  let task = @strategy.next_captured_task(run).unwrap()
  let registry = search_registry()
  let registration = @connector.capability_registration_at(registry, 1).unwrap()
  let offers = []
  for position in task..<@strategy.graph_task_count(graph) {
    offers.push(
      @strategy.prepare_task_offer(
        run,
        position,
        registration,
        1,
        [{ work_slots: [0], milliseconds: Some(1L), }],
        {
          transfer_bytes: 0L,
          retained_bytes: 8000000L,
          execution_bytes: 64000000L,
        },
        100,
      ).unwrap(),
    )
  }
  assert_true(
    @strategy.revise_strategy(run, offers, registry, None) is Ok(Selected(_)),
  )
  let revision = @strategy.captured_dag_strategy(run).unwrap()
  let ledger = @strategy.captured_dag_ledger(run)
  let before = @resources.ledger_usage(ledger)
  let borrowed = []
  let borrower = (producer : Int32) => {
    borrowed.push(producer)
    Some((managed, original))
  }
  let request = @host_driver.prepare_dispatch_inputs(
    @host_driver.open_dispatch_driver(run),
    task,
    revision,
    dispatch_test_limits().capacity,
    100,
    100,
    borrow_managed=Some(borrower),
  ).unwrap()
  assert_eq(@connector.fixed_compute_request_input_count(request), 1)
  let read = @strategy.captured_task_input(run, task, 100, 100).unwrap()
  assert_eq(borrowed, [1])
  assert_eq(@execution.producer_read_row_count(read), 3)
  let after = @resources.ledger_usage(ledger)
  assert_eq(after.planning_work, before.planning_work + 1)
  assert_eq(after.attempts, before.attempts)
  assert_eq(after.holdings, before.holdings)
  assert_eq(after.held_bytes, before.held_bytes)
  assert_true(@execution.producer_read_available(read))

  assert_true(
    @strategy.captured_task_input(
      foreign,
      @strategy.next_captured_task(foreign).unwrap(),
      100,
      100,
      borrow_managed=Some(_ => Some((foreign_managed, original))),
    )
    is Err(ForeignCandidate),
  )
  assert_true(@execution.completed_output_available(foreign_output))

  @strategy.close_captured_task_output(run, 1)
  assert_false(@execution.producer_read_available(read))
  for
    (captured, retained, owner) in [
      (run, operations, issuer),
      (foreign, foreign_operations, foreign_issuer),
    ] {
    @strategy.stop_captured_dag(captured)
    @strategy.close_captured_task_output(captured, 1)
    (retained.close)()
    (retained.cleanup_refresh)() |> ignore
    @strategy.refresh_captured_retention(captured)
    @mock.close_mock_query_issuer(owner)
  }
}
