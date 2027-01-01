///|
// A synchronous callback can reenter cancellation. Its stack roots still
// belong to this execution until the callback returns.
fn[A] with_managed_scratch_use(
  uses : Ref[Int32],
  release : () -> Unit,
  action : () -> A,
) -> A {
  uses.val += 1
  let result = action()
  uses.val -= 1
  release()
  result
}

///|
/// Pure prepared reference managed task. Candidate support and cost comparison
/// perform no representation read, pin, task reservation or identity work.
struct NumericManagedDispatchConfiguration[T] {
  run : @strategy.CapturedDAG
  task : Int32
  choice : @connector.ManagedFixedComputeChoice[T]
  prepared : @connector.PreparedManagedCompute[
    T,
    @numeric.ManagedNumericCompute[T],
  ]
  generated : @execution.CompletionPreparation
  limits : @numeric.NumericExecutionLimits
  capacity : @connector.ExecutionCapacity
  identity_capability : @execution.ManagedIdentityIssuanceCapability
}

///|
pub struct NumericManagedInputTransfer[T] {
  input : @execution.ManagedProducerRead[T]
  append : (String) -> Result[Unit, @numeric.PlanIssue]
  finish : () -> Result[Unit, @numeric.PlanIssue]
}

///|
pub struct NumericManagedDispatchOperations[T] {
  inputs : Array[NumericManagedInputTransfer[T]]
  execute : () -> Result[Unit, @numeric.PlanIssue]
  settle : () -> Result[Unit, @numeric.PlanIssue]
  complete : (T, Int64, () -> Bool) -> Result[
    @execution.ManagedCompletedOutput[T],
    @numeric.PlanIssue,
  ]
  output_rows : () -> Int32
  output_row : (Int32) -> Result[String, @numeric.PlanIssue]
  material : () -> @execution.ManagedRetainedOutput[T]?
  storage_bytes : Int64
  close : () -> Unit
  cleanup_refresh : () -> Bool
}

///|
pub struct NumericManagedJsDispatchOperations[T] {
  inputs : FixedArray[NumericManagedInputTransfer[T]]
  execute : () -> Result[Unit, @numeric.PlanIssue]
  settle : () -> Result[Unit, @numeric.PlanIssue]
  complete : (T, Int64, () -> Bool) -> Result[
    @execution.ManagedCompletedOutput[T],
    @numeric.PlanIssue,
  ]
  output_rows : () -> Int32
  output_row : (Int32) -> Result[String, @numeric.PlanIssue]
  material : () -> @execution.ManagedRetainedOutput[T]?
  storage_bytes : Int64
  close : () -> Unit
  cleanup_refresh : () -> Bool
}

///|
priv enum NumericManagedPreparationIssue {
  Inapplicable
  Fatal(@strategy.RunIssue)
  Plan(@numeric.PlanIssue)
}

///|
fn managed_numeric_row_limits(
  limits : @numeric.NumericExecutionLimits,
) -> @execution.RetainedRowDecodeLimits {
  // The retained-row JSON decoder has an explicit structural ceiling of 64.
  // This connector only accepts a flat numeric row shape, so using that
  // implementation ceiling does not narrow any accepted plan value.
  let max_depth = if limits.physical.max_depth > 64 {
    64
  } else {
    limits.physical.max_depth
  }
  {
    max_bytes: limits.physical.max_bytes,
    max_nodes: limits.physical.max_nodes,
    max_depth,
    max_text_bytes: limits.values.max_text_bytes,
  }
}

///|
fn managed_numeric_wire_limits(
  limits : @numeric.NumericExecutionLimits,
) -> @execution.RowWireLimits {
  {
    max_columns: limits.max_entries,
    max_order_work: limits.max_work,
    max_bytes: limits.physical.max_bytes,
    max_nodes: limits.physical.max_nodes,
    max_depth: limits.physical.max_depth,
  }
}

///|
/// Conservative owned-memory bound, not RSS or an observed byte count. It
/// includes the bridged input, numeric output, managed checked-value copy,
/// measurement/index administration and their generation-time overlap.
fn managed_numeric_capacity(
  limits : @numeric.NumericExecutionLimits,
) -> Result[@connector.ExecutionCapacity, @numeric.PlanIssue] {
  let base = match @numeric.numeric_execution_capacity(limits) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let work = limits.max_work.to_int64()
  let nodes = limits.values.max_nodes.to_int64() +
    limits.physical.max_nodes.to_int64()
  let bytes = limits.values.max_text_bytes.to_int64() +
    limits.physical.max_bytes.to_int64()
  if work < 0L ||
    nodes < 0L ||
    bytes < 0L ||
    work > 144115188075855871L ||
    nodes > 144115188075855871L ||
    bytes > 1152921504606846975L {
    return Err(@numeric.Limit)
  }
  let imported = work * 64L + nodes * 64L + bytes * 8L
  if base.retained_bytes > 4611686018427387903L ||
    imported > 9223372036854775807L - base.execution_bytes ||
    imported > 9223372036854775807L - base.retained_bytes * 2L {
    return Err(@numeric.Limit)
  }
  Ok({
    transfer_bytes: limits.physical.max_bytes.to_int64(),
    retained_bytes: base.retained_bytes * 2L + imported,
    scratch_bytes: base.execution_bytes + imported,
    execution_bytes: base.execution_bytes + imported,
  })
}

///|
fn[T] prepare_numeric_managed_dispatch_installed(
  installed : NumericDispatchModule,
  milliseconds : Int64?,
  outputs : ArrayView[@execution.ManagedCompletedOutput[T]],
  obligations : @execution.ManagedObligations,
  _output_file_bytes : Int64,
) -> Result[
  NumericManagedDispatchConfiguration[T],
  NumericManagedPreparationIssue,
] {
  let run = @host.dispatch_driver_run(installed.driver)
  guard @strategy.next_captured_task(run) is Some(task) &&
    @host.compute_author_sequence(installed.context, task) is Some(generated) else {
    return Err(Inapplicable)
  }
  let graph = @strategy.captured_dag_graph(run)
  if !@strategy.graph_task_covers_unit(graph, task) {
    return Err(Inapplicable)
  }
  guard @strategy.graph_task_input_origins(graph, task) is Some(origins) else {
    return Err(Fatal(ForeignCandidate))
  }
  let inputs = []
  for index, output in outputs {
    match
      @strategy.captured_managed_task_input(
        run,
        task,
        output,
        limits=Some(
          @execution.producer_read_visit_limits(
            installed.limits.max_work,
            installed.limits.max_name_bytes,
          ),
        ),
        input_index=index,
      ) {
      Ok(value) => inputs.push(value)
      Err(issue) => return Err(Fatal(issue))
    }
  }
  let request = match
    @connector.prepare_managed_fixed_compute_request(
      @execution.completion_preparation_owner(generated),
      origins,
      inputs,
      {
        contract_cid: "sha256:7d59718b965451d8a19ccf7095b92777ba0cdd8c3bb71f437ab387801fe7271f",
        max_rows: installed.limits.max_work,
        max_value_bytes: installed.limits.physical.max_bytes,
        common_fragment: None,
      },
      obligations,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Plan(@numeric.ManagedCandidate(issue)))
  }
  for requirement in @execution.managed_obligations_identities(obligations) {
    if requirement.need is @execution.EstablishedBy(_) &&
      (
        requirement.domain != @execution.OrderedRows ||
        requirement.subject != @execution.TaskOutput ||
        requirement.occurrence is Some(_)
      ) {
      return Err(Inapplicable)
    }
  }
  let prepared = match
    @numeric.offer_managed_numeric_compute(
      installed.registration,
      request,
      installed.limits.max_entries,
      installed.limits.max_name_bytes,
      installed.expressions,
      1,
      [{ work_slots: [0], milliseconds, }],
      { transfer_bytes: None, retained_bytes: None, money_units: None, },
    ) {
    Ok(value) => value
    Err(@numeric.Unsupported) => return Err(Inapplicable)
    Err(issue) => return Err(Plan(issue))
  }
  let choice = match
    @connector.choose_managed_fixed_compute_candidate(
      installed.registry,
      request,
      [@connector.prepared_managed_compute_candidate(prepared)],
      Some([0]),
      installed.limits.max_work,
    ) {
    Ok(@connector.Proposed(value)) => value
    Ok(_) => return Err(Inapplicable)
    Err(issue) => return Err(Plan(@numeric.ManagedCandidate(issue)))
  }
  let capacity = match managed_numeric_capacity(installed.limits) {
    Ok(value) => value
    Err(issue) => return Err(Plan(issue))
  }
  Ok({
    run,
    task,
    choice,
    prepared,
    generated,
    limits: installed.limits,
    capacity,
    identity_capability: installed.identity_capability,
  })
}

///|
/// Generated common composition enters through the configured contribution,
/// preserving the same error projection as the legacy reference driver.
pub fn[T] prepare_numeric_managed_dispatch(
  configured : NumericComputeContribution,
  outputs : ArrayView[@execution.ManagedCompletedOutput[T]],
  obligations : @execution.ManagedObligations,
  output_file_bytes : Int64,
) -> Result[NumericManagedDispatchConfiguration[T]?, @strategy.RunIssue] {
  match
    prepare_numeric_managed_dispatch_installed(
      configured.installed,
      configured.milliseconds,
      outputs,
      obligations,
      output_file_bytes,
    ) {
    Ok(value) => Ok(Some(value))
    Err(Inapplicable) => Ok(None)
    Err(Fatal(issue)) => Err(issue)
    Err(Plan(issue)) => Err(numeric_dispatch_issue(issue))
  }
}

///|
/// Exact duration selected by the Host-installed reference cost policy. None
/// remains unknown and is excluded from automatic multi-Site comparison.
pub fn[T] numeric_managed_dispatch_duration(
  setup : NumericManagedDispatchConfiguration[T],
) -> Int64? {
  match
    @connector.managed_fixed_compute_candidate_duration(
      @connector.prepared_managed_compute_candidate(setup.prepared),
    ) {
    @cost.Complete(value) => Some(value)
    @cost.Unknown => None
  }
}

///|
pub fn[T] numeric_managed_dispatch_site_capacity(
  setup : NumericManagedDispatchConfiguration[T],
) -> (Int64, Int64)? {
  Some((setup.capacity.retained_bytes, setup.capacity.execution_bytes))
}

///|
pub fn[T] start_numeric_managed_dispatch(
  setup : NumericManagedDispatchConfiguration[T],
) -> Result[NumericManagedDispatchOperations[T], @numeric.PlanIssue] {
  start_numeric_managed_dispatch_projected(setup, (
    operations,
    guard_transfer,
    execute,
  ) => { ..operations, inputs: operations.inputs.map(guard_transfer), execute, })
}

///|
fn[T, Operations] start_numeric_managed_dispatch_projected(
  setup : NumericManagedDispatchConfiguration[T],
  project : (
    NumericManagedDispatchOperations[T],
    (NumericManagedInputTransfer[T]) -> NumericManagedInputTransfer[T],
    () -> Result[Unit, @numeric.PlanIssue],
  ) -> Operations,
) -> Result[Operations, @numeric.PlanIssue] {
  let live = Ref(true)
  let output_live = Ref(true)
  let settled = Ref(false)
  let disposed = Ref(false)
  let scratch_uses = Ref(0)
  let bridges : Array[Ref[@execution.ManagedProducerBridge[T]?]] = []
  let reads : Array[@execution.ProducerRead?] = []
  let ordinary : Ref[@execution.CompletedOutput?] = Ref(None)
  let retained : Ref[@execution.ManagedRetainedOutput[T]?] = Ref(None)
  let release_owned_scratch = fn() {
    if !(disposed.val || settled.val) || scratch_uses.val != 0 {
      return
    }
    for handle in bridges {
      handle.val = None
    }
    for index in 0..<reads.length() {
      reads[index] = None
    }
    // Numeric output and its managed checked copy are covered by the existing
    // retained bound; only the imported invocation workspace is scratch.
    if disposed.val && retained.val is None {
      ordinary.val = None
    }
  }
  let request = @connector.managed_fixed_compute_candidate_request(
    @connector.prepared_managed_compute_candidate(setup.prepared),
  )
  let managed_inputs = @connector.managed_fixed_compute_request_inputs(request)
  let bound = match
    @connector.bind_prepared_managed_execution(
      setup.choice,
      setup.prepared,
      setup.capacity,
      [],
      fn(_) {
        for input in managed_inputs {
          let bridge = match
            @execution.prepare_managed_producer_bridge(
              input,
              @connector.managed_fixed_compute_request_capacity(request).max_rows,
              setup.limits.values,
              setup.limits.max_entries,
              setup.limits.max_name_bytes,
            ) {
            Ok(value) => value
            Err(_) =>
              return Err(
                @strategy.RunIssue::Compute(@connector.InputUnavailable),
              )
          }
          bridges.push(Ref(Some(bridge)))
          reads.push(None)
        }
        let operations : @connector.ExecutionLifecycleOperations[
          @strategy.RunIssue,
        ] = {
          cancel: fn() {
            live.val = false
            if retained.val is None {
              output_live.val = false
            }
            for handle in bridges {
              if handle.val is Some(bridge) {
                @execution.close_managed_producer_bridge(bridge)
              }
            }
          },
          dispose: fn() {
            live.val = false
            if retained.val is None {
              output_live.val = false
            }
            for handle in bridges {
              if handle.val is Some(bridge) {
                @execution.close_managed_producer_bridge(bridge)
              }
            }
            disposed.val = true
            release_owned_scratch()
          },
          settled: fn() {
            settled.val = true
            release_owned_scratch()
          },
          // Observe actual roots after the synchronous input-use frame returns.
          scratch_released: fn() {
            (disposed.val || settled.val) &&
            scratch_uses.val == 0 &&
            bridges.all(handle => handle.val is None) &&
            reads.all(read => read is None) &&
            (!disposed.val || retained.val is Some(_) || ordinary.val is None)
          },
          retention_released: fn() {
            retained.val is None ||
            retained.val
            .map(value => {
              @execution.managed_retained_output_payload(value) is None
            })
            .unwrap()
          },
          // The accepted output can outlive execution disposal. Its existing
          // retention observation must confirm release before dropping rows.
          released: fn() {
            output_live.val = false
            ordinary.val = None
          },
          ready: fn() {
            if live.val && settled.val {
              Ok(())
            } else {
              Err(@strategy.RunIssue::NotReady)
            }
          },
        }
        Ok(((), operations))
      },
    ) {
    Ok(value) => value
    Err(issue) => return Err(@numeric.ManagedCandidate(issue))
  }
  let execution = match
    @strategy.start_captured_managed_execution(setup.run, setup.task, bound) {
    Ok((_, value)) => value
    Err(_) => return Err(@numeric.Unsupported)
  }
  guard @strategy.task_execution_managed_attempt(setup.run, execution)
    is Some(execution_attempt) else {
    return Err(@numeric.Unsupported)
  }
  let identity_permit : @execution.ManagedIdentityAttemptPermit? = {
    let mut selected = None
    for
      requirement in @execution.managed_obligations_identities(
        @connector.managed_fixed_compute_request_obligations(request),
      ) {
      if requirement.domain == @execution.OrderedRows &&
        requirement.subject == @execution.TaskOutput &&
        requirement.occurrence is None {
        match
          @execution.authorize_managed_identity_execution_attempt(
            setup.identity_capability,
            execution_attempt,
            setup.generated,
            requirement,
          ) {
          Ok(value) => selected = Some(value)
          Err(_) => return Err(@numeric.Unsupported)
        }
      }
    }
    selected
  }
  let row_limits = managed_numeric_row_limits(setup.limits)
  let wire_limits = managed_numeric_wire_limits(setup.limits)
  let transfers = Array::makei(bridges.length(), index => {
    let handle = bridges[index]
    NumericManagedInputTransfer::{
      input: managed_inputs[index],
      append: fn(row) {
        guard handle.val is Some(bridge) && live.val else {
          return Err(@numeric.Unsupported)
        }
        match
          @strategy.charge_task_execution_transfer(
            setup.run,
            execution,
            row.length().to_int64(),
          ) {
          Err(_) => Err(@numeric.Limit)
          Ok(_) =>
            @execution.append_managed_producer_bridge_wire(
              bridge, row, row_limits,
            ).map_err(issue => @numeric.ManagedBridge(issue))
        }
      },
      finish: fn() {
        guard handle.val is Some(bridge) && live.val else {
          return Err(@numeric.Unsupported)
        }
        @execution.finish_managed_producer_bridge(
          bridge,
          setup.limits.max_entries,
          setup.limits.max_name_bytes,
        )
        .map_err(issue => @numeric.ManagedBridge(issue))
        .bind(value => {
          guard @strategy.retain_captured_managed_result_view(
            setup.run,
            execution,
            index,
            bridge,
            value,
          ) else {
            return Err(@numeric.Unsupported)
          }
          reads[index] = Some(value)
          Ok(())
        })
      },
    }
  })
  let owner = @connector.managed_fixed_compute_request_owner(request)
  let output_target = @lower.preparation_output_target(
    @lower.bound_preparation(owner),
  )
  let operations : NumericManagedDispatchOperations[T] = {
    inputs: transfers,
    execute: fn() {
      guard live.val && reads.length() == 1 && reads[0] is Some(input) else {
        return Err(@numeric.Unsupported)
      }
      let output = match
        @numeric.execute_managed_numeric_output(
          setup.choice,
          setup.prepared,
          input,
          setup.generated,
          setup.limits,
          () => output_live.val,
        ) {
        Ok(value) => value
        Err(issue) => return Err(issue)
      }
      ordinary.val = Some(output)
      for handle in bridges {
        if handle.val is Some(bridge) {
          @execution.close_managed_producer_bridge(bridge)
        }
      }
      Ok(())
    },
    settle: fn() {
      @strategy.settle_task_execution(setup.run, execution, true).map_err(_ => {
        @numeric.Unsupported
      })
    },
    complete: fn(payload, storage_bytes, available) {
      guard ordinary.val is Some(output) &&
        output_target is Some(target) &&
        storage_bytes == setup.capacity.retained_bytes &&
        available() else {
        return Err(@numeric.Unsupported)
      }
      let values = match
        @execution.prepare_managed_output_values(
          owner,
          target,
          @connector.managed_fixed_compute_request_capacity(request).max_rows,
          setup.limits.values,
          @connector.managed_fixed_compute_request_capacity(request).max_value_bytes,
          setup.limits.physical,
        ) {
        Ok(value) => value
        Err(_) => return Err(@numeric.Limit)
      }
      let receipt_ref : Ref[@execution.ManagedOutputValueReceipt?] = Ref(None)
      let retention = match
        @execution.prepare_managed_output_retention_port(values, fn(
          proof : (@execution.ManagedOutputValueReceipt, T, Int64, () -> Bool),
        ) {
          let (receipt, proof_payload, bytes, proof_available) = proof
          if receipt_ref.val is Some(expected) &&
            physical_equal(receipt, expected) &&
            bytes == storage_bytes &&
            proof_available() &&
            available() {
            Some((receipt, proof_payload, bytes, proof_available))
          } else {
            None
          }
        }) {
        Ok(value) => value
        Err(_) => return Err(@numeric.Unsupported)
      }
      for row in 0..<@execution.completed_row_count(output) {
        match
          @execution.append_completed_projection_managed_values(
            values, output, row,
          ) {
          Ok(_) => ()
          Err(_) => return Err(@numeric.Unsupported)
        }
      }
      let receipt = match @execution.finish_managed_output_values(values) {
        Ok(value) => value
        Err(_) => return Err(@numeric.Unsupported)
      }
      receipt_ref.val = Some(receipt)
      let material = match
        @execution.retain_managed_output(
          retention,
          (receipt, payload, storage_bytes, available),
        ) {
        Ok(value) => value
        Err(_) => return Err(@numeric.Unsupported)
      }
      // The issuer is installed for this exact attempt only after the output
      // generation and its retained material both exist. It computes, rather
      // than approves, the registered canonical ordered-row identity.
      let issuer = match identity_permit {
        None => None
        Some(permit) =>
          match
            @execution.try_bind_managed_identity_issuer(permit, material, fn(
              source,
            ) {
              if !physical_equal(source, material) || !available() {
                return None
              }
              match @execution.identify_completed_rows(output, wire_limits) {
                Ok(identity) => Some(@execution.row_wire_cid(identity))
                Err(_) => None
              }
            }) {
            Ok(value) => Some(value)
            Err(_) => return Err(@numeric.Unsupported)
          }
      }
      let port = match
        @execution.prepare_managed_completion_port(
          @execution.selected_managed_execution_profile(),
          setup.generated,
          target,
          setup.limits.max_entries,
          setup.limits.max_name_bytes,
          fn(candidate : @execution.ManagedRetainedOutput[T]) {
            if physical_equal(candidate, material) {
              Some(material)
            } else {
              None
            }
          },
          managed_inputs~,
          obligations=@connector.managed_fixed_compute_request_obligations(
            request,
          ),
          identity_issuer?=issuer,
          attempt=execution_attempt,
        ) {
        Ok(value) => value
        Err(_) => return Err(@numeric.Unsupported)
      }
      let completed = match @execution.complete_managed_output(port, material) {
        Ok(value) => value
        Err(_) => return Err(@numeric.Unsupported)
      }
      for
        identity in @execution.managed_obligations_identities(
          @connector.managed_fixed_compute_request_obligations(request),
        ) {
        if identity.need is @execution.EstablishedBy(_) {
          match
            @execution.establish_managed_completed_identity(
              completed,
              identity.domain,
              identity.subject,
            ) {
            Ok(_) => ()
            Err(_) => return Err(@numeric.Unsupported)
          }
        }
      }
      if !@execution.managed_completed_deadline_satisfied(
          completed,
          @execution.BeforeCidOperation,
        ) ||
        !@execution.managed_completed_deadline_satisfied(
          completed,
          @execution.BeforeDiscard,
        ) {
        return Err(@numeric.Unsupported)
      }
      let allocation : @strategy.TaskRetainedAllocation? = if storage_bytes ==
        0L {
        None
      } else {
        match
          @strategy.retain_task_execution_allocation(
            setup.run,
            execution,
            storage_bytes,
          ) {
          Ok(value) => Some(value)
          Err(_) => return Err(@numeric.Limit)
        }
      }
      match
        @strategy.complete_managed_task_execution(
          setup.run,
          execution,
          completed,
          allocation?,
          managed_inputs~,
        ) {
        Err(_) => {
          if allocation is Some(value) {
            @strategy.release_task_execution_allocation(value) |> ignore
          }
          Err(@numeric.Unsupported)
        }
        Ok(_) => {
          retained.val = Some(material)
          Ok(completed)
        }
      }
    },
    output_rows: fn() {
      ordinary.val.map(@execution.completed_row_count).unwrap_or(0)
    },
    output_row: fn(row) {
      guard ordinary.val is Some(output) else {
        return Err(@numeric.Unsupported)
      }
      @execution.completed_output_row_wire(
        output,
        row,
        row_limits.max_bytes,
        row_limits.max_nodes,
        row_limits.max_depth,
      ).map_err(_ => @numeric.Unsupported)
    },
    material: fn() { retained.val },
    storage_bytes: setup.capacity.retained_bytes,
    close: fn() { @strategy.close_task_execution(setup.run, execution) },
    cleanup_refresh: fn() {
      release_owned_scratch()
      @strategy.refresh_task_execution_cleanup(setup.run, execution).unwrap_or(
        false,
      )
    },
  }
  let guard_transfer = fn(transfer : NumericManagedInputTransfer[T]) {
    {
      ..transfer,
      append: row => {
        with_managed_scratch_use(scratch_uses, release_owned_scratch, () => {
          (transfer.append)(row)
        })
      },
      finish: () => {
        with_managed_scratch_use(
          scratch_uses,
          release_owned_scratch,
          transfer.finish,
        )
      },
    }
  }
  let execute = fn() {
    with_managed_scratch_use(
      scratch_uses,
      release_owned_scratch,
      operations.execute,
    )
  }
  Ok(project(operations, guard_transfer, execute))
}

///|
pub fn start_numeric_managed_dispatch_node(
  setup : NumericManagedDispatchConfiguration[Int32],
) -> Result[NumericManagedDispatchOperations[Int32], @numeric.PlanIssue] {
  start_numeric_managed_dispatch(setup)
}

///|
/// Construct the JS Host's input list in the original guarded projection.
pub fn start_numeric_managed_dispatch_js(
  setup : NumericManagedDispatchConfiguration[Int32],
) -> Result[NumericManagedJsDispatchOperations[Int32], @numeric.PlanIssue] {
  start_numeric_managed_dispatch_projected(setup, (
    operations,
    guard_transfer,
    execute,
  ) => {
    inputs: FixedArray::makei(operations.inputs.length(), index => {
      guard_transfer(operations.inputs[index])
    }),
    execute,
    settle: operations.settle,
    complete: operations.complete,
    output_rows: operations.output_rows,
    output_row: operations.output_row,
    material: operations.material,
    storage_bytes: operations.storage_bytes,
    close: operations.close,
    cleanup_refresh: operations.cleanup_refresh,
  })
}
