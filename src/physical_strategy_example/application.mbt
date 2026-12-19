///|
fn core_application_task_reference(
  app : Application,
  task : Int32,
) -> @strategy.CheckedTaskReference raise {
  match
    @strategy.prepare_checked_task_reference(
      @application.application_graph(app),
      task,
      20,
      1000,
    ) {
    Ok(reference) => reference
    Err(_) => fail("invalid checked task reference")
  }
}

///|
fn core_application_task_identity(
  reference : @strategy.CheckedTaskReference,
) -> @strategy.CheckedTaskIdentity {
  @strategy.checked_task_identity(reference)
}

///|
fn core_application_task_output_matches(
  reference : @strategy.CheckedTaskReference,
  output : @execution.CompletedOutput,
) -> Bool {
  @strategy.checked_task_output_matches(reference, output)
}

///|
/// Content-only revalidation for the installed fresh-reader example. This
/// projection neither runs the Local evaluator nor recreates task completion.
fn core_application_task_content_read(
  app : Application,
  task : Int32,
  descriptor : @execution.RetainedCompletionDescriptor,
) -> @execution.RetainedContentRead raise {
  guard @application.application_generated_task(app, task) is Some(generated) else {
    fail("invalid content task")
  }
  let data = @application.application_data_profile(app)
  match
    @execution.prepare_retained_content_read(
      @execution.generated_completion_preparation(generated),
      descriptor,
      data.map(value => value.task_rows).unwrap_or(100),
      {
        max_nodes: data.map(value => value.value_nodes).unwrap_or(100000),
        max_text_bytes: data.map(value => value.text_bytes).unwrap_or(100000),
        max_depth: 64,
        max_work: data.map(value => value.work).unwrap_or(1000000),
      },
      {
        max_bytes: data.map(value => value.wire_bytes).unwrap_or(100000),
        max_nodes: data.map(value => value.value_nodes).unwrap_or(10000),
        max_depth: 64,
        max_columns: data.map(value => value.columns).unwrap_or(10),
        max_order_work: data.map(value => value.work).unwrap_or(10000),
      },
      data.map(value => value.batch_bytes).unwrap_or(100000),
    ) {
    Ok(value) => value
    Err(_) => fail("content admission failed")
  }
}

///|
fn core_application_task_completion_preparation(
  app : Application,
  task : Int32,
) -> @execution.CompletionPreparation raise {
  guard @application.application_generated_task(app, task) is Some(generated) else {
    fail("invalid completion task")
  }
  @execution.generated_completion_preparation(generated)
}

///|
/// Bind a checked port only. This does not start or resume the consumer task.
fn core_application_bind_readmitted_output(
  app : Application,
  producer : Int32,
  consumer : Int32,
  input : Int32,
  output : @execution.CompletedOutput,
) -> @execution.ProducerRead raise {
  let mut connected = false
  for
    index in 0..<@strategy.graph_data_count(@application.application_graph(app)) {
    let edge = @strategy.graph_data_at(
      @application.application_graph(app),
      index,
    ).unwrap()
    if edge.producer == producer &&
      edge.consumer == consumer &&
      edge.input == input {
      connected = true
    }
  }
  guard connected &&
    @strategy.graph_task_owner(@application.application_graph(app), producer)
    is Some(owner) &&
    @strategy.graph_task_owner(@application.application_graph(app), consumer)
    is Some(receiver) else {
    fail("foreign readmitted input port")
  }
  let bound = match
    @execution.bind_completed_input(receiver, input, owner, output) {
    Ok(bound) => bound
    Err(_) => fail("readmitted binding rejected")
  }
  // Projection matching is metadata work, not a row-count allowance. Use the
  // same configured-profile ceiling as the normal Compute preparation path.
  let entries = if @application.application_data_profile(app) is Some(_) {
    100000
  } else {
    1000
  }
  match @execution.prepare_producer_read(receiver, bound, entries, 10000) {
    Ok(read) => read
    Err(_) => fail("readmitted producer unavailable")
  }
}

///|
// Bounded diagnostic hashing, not a transferable completion or publication grant.
fn core_application_output_cid(
  run : @strategy.CapturedDAG,
  task : Int32,
) -> String? {
  output_cid_with_limits(run, task, {
    max_columns: 10,
    max_order_work: 10000,
    max_bytes: 100000,
    max_nodes: 10000,
    max_depth: 100,
  })
}

///|
fn core_application_profile_output_cid(
  app : Application,
  run : @strategy.CapturedDAG,
  task : Int32,
) -> String? {
  if !physical_equal(
      @application.application_graph(app),
      @strategy.captured_dag_graph(run),
    ) {
    return None
  }
  let data = @application.application_data_profile(app)
  output_cid_with_limits(run, task, {
    max_columns: data.map(value => value.columns).unwrap_or(10),
    max_order_work: data.map(value => value.work).unwrap_or(10000),
    max_bytes: data.map(value => value.wire_bytes).unwrap_or(100000),
    max_nodes: data.map(value => value.value_nodes).unwrap_or(10000),
    max_depth: 100,
  })
}

///|
fn output_cid_with_limits(
  run : @strategy.CapturedDAG,
  task : Int32,
  limits : @execution.RowWireLimits,
) -> String? {
  guard @strategy.captured_task_target(run, task) is Some(target) &&
    @strategy.captured_task_output(run, task, target) is Some(output) else {
    return None
  }
  match @execution.identify_completed_rows(output, limits) {
    Ok(identity) => Some(@execution.row_wire_cid(identity))
    Err(_) => None
  }
}

///|
fn core_application_ledger() -> @resources.Ledger {
  @resources.create_ledger({
    planning_work: 100000,
    attempts: 10,
    holdings: 10,
    transfer_bytes: 500000L,
    retained_bytes: 200000000L,
    execution_bytes: 268435456L,
  }).unwrap()
}

///|
fn core_application_bounded_ledger(
  limits : @resources.LedgerLimits,
) -> @resources.Ledger raise {
  match @resources.create_ledger(limits) {
    Ok(ledger) => ledger
    Err(_) => fail("invalid application ledger limits")
  }
}

///|
fn core_application_ledger_limits(
  ledger : @resources.Ledger,
) -> @resources.LedgerLimits {
  @resources.ledger_limits(ledger)
}

///|
fn core_application_ledger_usage(
  ledger : @resources.Ledger,
) -> @resources.LedgerUsage {
  @resources.ledger_usage(ledger)
}

///|
fn core_application_dispatch(
  app : Application,
  run : @strategy.CapturedDAG,
  native_fixed_ms : Int64,
  resident : Bool,
) -> @builtin.ConfiguredComputeHost[@strategy.RunIssue] raise {
  @dbhost.dispatch_installation(
    @application.create_application_strategy_dispatch(
      app,
      run,
      native_fixed_ms,
      resident,
      None,
    ),
  )
}

///|
fn core_application_retained_dispatch(
  app : Application,
  run : @strategy.CapturedDAG,
  native_fixed_ms : Int64,
  file_bytes : Int64,
  file_work_ms : Int64,
  resident : Bool,
) -> @builtin.ConfiguredComputeHost[@strategy.RunIssue] raise {
  @dbhost.dispatch_installation(
    @application.create_application_strategy_dispatch(
      app,
      run,
      native_fixed_ms,
      resident,
      Some((file_bytes, Some(file_work_ms))),
    ),
  )
}

///|
fn core_application_managed_dispatch(
  app : Application,
  run : @strategy.CapturedDAG,
  native_fixed_ms : Int64,
  file_bytes : Int64,
  file_work_ms : Int64,
  resident : Bool,
) -> @builtin.ConfiguredComputeHost[@strategy.RunIssue] raise {
  @dbhost.dispatch_installation(
    @application.create_application_strategy_dispatch(
      app,
      run,
      native_fixed_ms,
      resident,
      Some((file_bytes, Some(file_work_ms))),
      managed_output=true,
    ),
  )
}

///|
fn core_application_materializing_dispatch(
  app : Application,
  run : @strategy.CapturedDAG,
  native_fixed_ms : Int64,
  file_bytes : Int64,
  file_work_ms : Int64,
  local_import_ms : Int64,
  resident : Bool,
) -> @builtin.ConfiguredComputeHost[@strategy.RunIssue] raise {
  @dbhost.dispatch_installation(
    @application.create_application_strategy_dispatch(
      app,
      run,
      native_fixed_ms,
      resident,
      Some((file_bytes, Some(file_work_ms))),
      local_import_ms=Some(local_import_ms),
    ),
  )
}

///|
fn core_application_retained_local_dispatch(
  app : Application,
  run : @strategy.CapturedDAG,
  native_fixed_ms : Int64,
  file_bytes : Int64,
  file_work_ms : Int64,
  local_import_ms : Int64,
  local_export_ms : Int64,
  native_task_ms : ArrayView[Int64],
  resident : Bool,
) -> @builtin.ConfiguredComputeHost[@strategy.RunIssue] raise {
  @dbhost.dispatch_installation(
    @application.create_application_strategy_dispatch(
      app,
      run,
      native_fixed_ms,
      resident,
      Some((file_bytes, Some(file_work_ms))),
      local_import_ms=Some(local_import_ms),
      local_export_ms=Some(local_export_ms),
      native_task_ms~,
    ),
  )
}

///|
fn core_application_retained_task_estimate_dispatch(
  app : Application,
  run : @strategy.CapturedDAG,
  native_fixed_ms : Int64,
  file_bytes : Int64,
  file_work_ms : Int64,
  local_import_ms : Int64,
  local_export_ms : Int64,
  local_task_ms : ArrayView[Int64],
  native_task_ms : ArrayView[Int64],
  local_eligible : Bool,
  resident : Bool,
) -> @builtin.ConfiguredComputeHost[@strategy.RunIssue] raise {
  @dbhost.dispatch_installation(
    @application.create_application_strategy_dispatch(
      app,
      run,
      native_fixed_ms,
      resident,
      Some((file_bytes, Some(file_work_ms))),
      local_import_ms=Some(local_import_ms),
      local_export_ms=Some(local_export_ms),
      local_task_ms~,
      native_task_ms~,
      local_eligible~,
    ),
  )
}
