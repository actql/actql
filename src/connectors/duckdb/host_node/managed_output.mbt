///|
/// Installed Node Host provisional content/retention handle. Only the separate
/// selected-attempt completion entry can issue common managed completion. Store
/// binding and obligation authorization are trusted wiring, not Program options.
struct ManagedNodeOutput {
  receiver : ManagedNodeReceiver
  transport : @duckdb.TransportColumnLimits
  retention : @execution.ManagedOutputRetentionPort[ManagedNodeHolding, Int32]
  mut receipt : @execution.ManagedOutputValueReceipt?
  mut material : @execution.ManagedRetainedOutput[Int32]?
  mut material_allocation : @strategy.TaskRetainedAllocation?
  mut index_allocation : @strategy.TaskRetainedAllocation?
  mut strategy_allocation : (
    @strategy.CapturedDAG,
    @strategy.TaskExecution,
    Int64,
  )?
  mut open : Bool
  mut finishing : Bool
  valid : Ref[Bool]
}

///|
priv enum ManagedNodeReceiver {
  Values(@duckdb.ManagedPhysicalOutput)
  Compute(ComputeNodeRun, @duckdb_compute.ManagedDuckDBComputeOutput)
  View(@execution.ManagedViewOutputPort[Unit, Int32])
}

///|
#export_name("computeHostManagedPrepare")
pub fn compute_host_managed_prepare(
  run : ComputeNodeRun,
  profile : @execution.ManagedExecutionProfile,
  authorize : () -> Bool,
) -> @duckdb_compute.ManagedDuckDBCompletion[Int32] raise NodeHostFailure {
  if run.closed {
    raise InvalidCommand
  }
  let completion = match
    @duckdb_compute.prepare_managed_duckdb_completion(
      run.attempt,
      profile,
      authorize,
    ) {
    Ok(port) => port
    Err(issue) => raise Compute(issue)
  }
  guard @duckdb_compute.bind_managed_duckdb_completion_attempt(
    completion,
    run.managed_attempt,
  ) else {
    raise InvalidCommand
  }
  completion
}

///|
/// Product Host selection of the registered managed profile. Program input
/// cannot supply a replacement profile body or proof.
#export_name("computeHostSelectedManagedPrepare")
pub fn compute_host_selected_managed_prepare(
  run : ComputeNodeRun,
  authorize : () -> Bool,
) -> @duckdb_compute.ManagedDuckDBCompletion[Int32] raise NodeHostFailure {
  compute_host_managed_prepare(
    run,
    @execution.selected_managed_execution_profile(),
    authorize,
  )
}

///|
#export_name("managedOutputCompleteCompute")
pub fn managed_output_complete_compute(
  value : ManagedNodeOutput,
  completion : @duckdb_compute.ManagedDuckDBCompletion[Int32],
) -> @execution.ManagedCompletedOutput[Int32] raise NodeHostFailure {
  guard value.receiver is Compute(run, receiver) &&
    !run.closed &&
    value.valid.val &&
    value.material is Some(material) else {
    raise InvalidCommand
  }
  match
    @duckdb_compute.complete_managed_duckdb_compute_attempt(
      completion, receiver, material,
    ) {
    Ok(output) => output
    Err(issue) => raise Compute(issue)
  }
}

///|
/// Installed strategy success boundary for an acquisition-fed task. The
/// managed completion is published to the common DAG with its exact body
/// holding; no legacy CID-bearing output is synthesized. Managed predecessor
/// inputs use a separate entry once their dispatch preparation is installed.
#export_name("managedOutputCompleteStrategyCompute")
pub fn managed_output_complete_strategy_compute(
  value : ManagedNodeOutput,
  completion : @duckdb_compute.ManagedDuckDBCompletion[Int32],
) -> @execution.ManagedCompletedOutput[Int32] raise NodeHostFailure {
  guard value.receiver is Compute(run, _) &&
    run.strategy is Some((graph, _, task_handle)) &&
    !run.closed else {
    raise InvalidCommand
  }
  let completed = managed_output_complete_compute(value, completion)
  match
    @strategy.complete_managed_task_execution(
      graph,
      @duckdb_driver.captured_duckdb_execution(task_handle),
      completed,
      allocation?=value.material_allocation,
    ) {
    Err(issue) => {
      managed_output_cancel(value)
      @strategy.stop_captured_dag(graph)
      raise Strategy(issue)
    }
    Ok(_) => {
      // The graph now owns the body holding. The output still owns its Store
      // availability and measurement-index allocation until explicit revoke.
      value.material_allocation = None
      completed
    }
  }
}

///|
#export_name("managedCompletedAvailable")
pub fn managed_completed_available(
  value : @execution.ManagedCompletedOutput[Int32],
) -> Bool {
  @execution.managed_completed_output_available(value)
}

///|
#export_name("managedCompletedProfileCid")
pub fn managed_completed_profile_cid(
  value : @execution.ManagedCompletedOutput[Int32],
) -> String {
  @execution.managed_completed_profile_cid(value)
}

///|
/// Diagnostic state for the standard managed task-output identity. This is
/// not an issuance entrypoint or a portable identity record.
pub fn managed_completed_task_output_identity_status(
  value : @execution.ManagedCompletedOutput[Int32],
) -> Array[String] raise NodeHostFailure {
  match
    @execution.managed_completed_identity_status(value, OrderedRows, TaskOutput) {
    Some(UnestablishedSourceRetained) => ["unestablished", "retained"]
    Some(UnestablishedSourceUnavailable) => ["unestablished", "unavailable"]
    Some(EstablishedSourceRetained(contract, cid)) =>
      ["established", "retained", contract, cid]
    Some(EstablishedSourceUnavailable(contract, cid)) =>
      ["established", "unavailable", contract, cid]
    None => raise InvalidCommand
  }
}

///|
#export_name("managedInputOutputValues")
pub fn managed_input_output_values(
  completion : @duckdb_compute.ManagedInputDuckDBCompletion[Int32],
) -> @execution.ManagedOutputValues {
  @duckdb_compute.managed_input_duckdb_output_values(completion)
}

///|
#export_name("managedOutputCompleteInput")
pub fn managed_output_complete_input(
  value : ManagedNodeOutput,
  completion : @duckdb_compute.ManagedInputDuckDBCompletion[Int32],
) -> @execution.ManagedCompletedOutput[Int32] raise NodeHostFailure {
  guard value.valid.val &&
    value.receipt is Some(receipt) &&
    value.material is Some(material) else {
    raise InvalidCommand
  }
  match
    @duckdb_compute.complete_managed_input_duckdb(completion, receipt, material) {
    Ok(completed) => completed
    Err(issue) => raise Compute(issue)
  }
}

///|
/// Installed Host common completion for a verified view realization. The port
/// must enforce the adopted operation's obligations, not just physical holding.
#export_name("managedOutputCompleteView")
pub fn managed_output_complete_view(
  value : ManagedNodeOutput,
  port : @execution.ManagedCompletionPort[
    (
      @execution.ManagedOutputValueReceipt,
      @execution.ManagedRetainedOutput[Int32],
    ),
    Int32,
  ],
) -> @execution.ManagedCompletedOutput[Int32] raise NodeHostFailure {
  guard value.valid.val &&
    value.receipt is Some(receipt) &&
    value.material is Some(material) else {
    raise InvalidCommand
  }
  match @execution.complete_managed_output(port, (receipt, material)) {
    Ok(output) => output
    Err(issue) => raise Completion(issue)
  }
}

///|
#export_name("managedInputCompletionCancel")
pub fn managed_input_completion_cancel(
  completion : @duckdb_compute.ManagedInputDuckDBCompletion[Int32],
) -> Bool {
  @duckdb_compute.cancel_managed_input_duckdb_completion(completion)
}

///|
pub fn managed_input_comparison_usage(
  completion : @duckdb_compute.ManagedInputDuckDBCompletion[Int32],
) -> Array[String] raise NodeHostFailure {
  guard @duckdb_compute.managed_input_duckdb_demand_usage(completion)
    is Some(Comparison(usage)) else {
    raise InvalidCommand
  }
  [
    usage.rows.to_string(),
    usage.field_bytes.to_string(),
    usage.rhs_bytes.unwrap_or(-1).to_string(),
    usage.true_rows.to_string(),
    usage.false_rows.to_string(),
    usage.null_rows.to_string(),
    usage.predicate_bytes.to_string(),
    usage.physical_work.to_string(),
    usage.physical_bytes.to_string(),
    usage.physical_nodes.to_string(),
  ]
}

///|
/// Total form for common diagnostics. Direct count, view, and join demand are
/// valid and report zero scalar-comparison usage.
pub fn managed_input_logical_comparison_usage(
  completion : @duckdb_compute.ManagedInputDuckDBCompletion[Int32],
) -> Array[String] raise NodeHostFailure {
  guard @duckdb_compute.managed_input_duckdb_demand_usage(completion)
    is Some(demand) else {
    raise InvalidCommand
  }
  guard demand is Comparison(usage) else {
    return ["0", "0", "-1", "0", "0", "0", "0", "0", "0", "0"]
  }
  [
    usage.rows.to_string(),
    usage.field_bytes.to_string(),
    usage.rhs_bytes.unwrap_or(-1).to_string(),
    usage.true_rows.to_string(),
    usage.false_rows.to_string(),
    usage.null_rows.to_string(),
    usage.predicate_bytes.to_string(),
    usage.physical_work.to_string(),
    usage.physical_bytes.to_string(),
    usage.physical_nodes.to_string(),
  ]
}

///|
/// Exact logical comparison demand established by the acquisition-fed
/// managed output. Direct count and join demand report zero comparison usage.
#export_name("managedOutputLogicalComparisonUsage")
pub fn managed_output_logical_comparison_usage(
  value : ManagedNodeOutput,
) -> FixedArray[String] raise NodeHostFailure {
  guard value.receiver is Compute(_, output) &&
    @duckdb_compute.managed_duckdb_compute_output_demand_usage(output)
    is Some(demand) else {
    raise InvalidCommand
  }
  guard demand is Comparison(usage) else {
    return ["0", "0", "-1", "0", "0", "0", "0", "0", "0", "0"]
  }
  [
    usage.rows.to_string(),
    usage.field_bytes.to_string(),
    usage.rhs_bytes.unwrap_or(-1).to_string(),
    usage.true_rows.to_string(),
    usage.false_rows.to_string(),
    usage.null_rows.to_string(),
    usage.predicate_bytes.to_string(),
    usage.physical_work.to_string(),
    usage.physical_bytes.to_string(),
    usage.physical_nodes.to_string(),
  ]
}

///|
#export_name("managedOutputMaterial")
pub fn managed_output_material(
  value : ManagedNodeOutput,
) -> @execution.ManagedRetainedOutput[Int32]? {
  if managed_output_available(value) {
    value.material
  } else {
    None
  }
}

///|
#export_name("managedInputMatchesMaterial")
pub fn managed_input_matches_material(
  input : @execution.ManagedProducerRead[Int32],
  material : @execution.ManagedRetainedOutput[Int32],
) -> Bool {
  @execution.managed_producer_read_matches_material(input, material)
}

///|
priv struct ManagedNodeHolding {
  receipt : @execution.ManagedOutputValueReceipt
  bytes : Int64
  available : () -> Bool
}

///|
/// Installed Host path for an adopted view executor. The callbacks must bind
/// the exact native execution and retained representation; callers cannot
/// replace value admission by submitting an untrusted metadata record.
#export_name("managedViewOutputOpen")
pub fn managed_view_output_open(
  values : @execution.ManagedOutputValues,
  plan : @execution.ManagedViewPlan[Int32],
  transport : @duckdb.TransportColumnLimits,
  verify : () -> Bool,
  facts : () -> @execution.ManagedViewOutputFacts,
) -> ManagedNodeOutput raise NodeHostFailure {
  let retention = match
    @execution.prepare_managed_output_retention_port(values, (
      proof : ManagedNodeHolding,
    ) => Some((proof.receipt, 1, proof.bytes, proof.available))) {
    Ok(port) => port
    Err(issue) => raise ManagedRetention(issue)
  }
  let port = match
    @execution.prepare_managed_view_output_port(plan, values, (_ : Unit) => {
      if verify() {
        Some(facts())
      } else {
        None
      }
    }) {
    Ok(port) => port
    Err(issue) => {
      @execution.cancel_managed_output_retention_port(retention) |> ignore
      raise ManagedView(issue)
    }
  }
  {
    receiver: View(port),
    transport,
    retention,
    receipt: None,
    material: None,
    material_allocation: None,
    index_allocation: None,
    strategy_allocation: None,
    open: true,
    finishing: false,
    valid: Ref(true),
  }
}

///|
pub fn managed_output_admission_usage(
  value : ManagedNodeOutput,
) -> Array[Int32] raise NodeHostFailure {
  guard value.receipt is Some(receipt) else { raise InvalidCommand }
  let usage = @execution.managed_output_value_usage(receipt)
  [usage.work, usage.nodes, usage.text_bytes]
}

///|
#export_name("managedSelectedOutputOpen")
pub fn managed_selected_output_open(
  values : @execution.ManagedOutputValues,
  selection : @execution.ManagedViewSelection[Int32],
  transport : @duckdb.TransportColumnLimits,
  verify : () -> Bool,
) -> ManagedNodeOutput raise NodeHostFailure {
  let retention = match
    @execution.prepare_managed_output_retention_port(values, (
      proof : ManagedNodeHolding,
    ) => Some((proof.receipt, 1, proof.bytes, proof.available))) {
    Ok(port) => port
    Err(issue) => raise ManagedRetention(issue)
  }
  let port = match
    @execution.prepare_managed_selected_view_output_port(selection, values, (
      _ : Unit,
    ) => verify()) {
    Ok(port) => port
    Err(issue) => {
      @execution.cancel_managed_output_retention_port(retention) |> ignore
      raise ManagedView(issue)
    }
  }
  {
    receiver: View(port),
    transport,
    retention,
    receipt: None,
    material: None,
    material_allocation: None,
    index_allocation: None,
    strategy_allocation: None,
    open: true,
    finishing: false,
    valid: Ref(true),
  }
}

///|
/// Optional metadata for future selected-row measurements. A strategy run must
/// have admitted the exact cell ceiling at open; this call converts that part
/// of the same task reservation into an independently releasable allocation.
/// Non-strategy callers still own their separate physical accounting boundary.
/// Configure once before the selected Compute emits its first row.
#export_name("computeHostManagedOutputEnableIndex")
pub fn compute_host_managed_output_enable_index(
  output : ManagedNodeOutput,
  max_cells : Int32,
) -> Unit raise NodeHostFailure {
  guard output.receiver is Compute(run, receiver) && !run.closed && output.open else {
    raise InvalidCommand
  }
  let allocation = match run.strategy {
    None => None
    Some((graph, _, task_handle)) => {
      guard run.managed_index_cells is Some(expected) &&
        expected == max_cells &&
        run.managed_index_bytes > 0L &&
        output.index_allocation is None else {
        raise InvalidCommand
      }
      match
        @strategy.retain_task_execution_allocation(
          graph,
          @duckdb_driver.captured_duckdb_execution(task_handle),
          run.managed_index_bytes,
        ) {
        Ok(value) => Some(value)
        Err(issue) => raise Physical(issue)
      }
    }
  }
  match
    @execution.enable_managed_row_measurements(
      @duckdb_compute.managed_duckdb_compute_output_values(receiver),
      max_cells,
    ) {
    Ok(_) => output.index_allocation = allocation
    Err(issue) => {
      if allocation is Some(value) {
        @strategy.release_task_execution_allocation(value) |> ignore
      }
      raise ManagedValues(Values(issue))
    }
  }
}

///|
#export_name("managedOutputMeasurementIndexCells")
pub fn managed_output_measurement_index_cells(
  output : ManagedNodeOutput,
) -> Int32 raise NodeHostFailure {
  guard output.receipt is Some(receipt) &&
    @execution.managed_output_measurement_index_cells(receipt) is Some(count) else {
    raise InvalidCommand
  }
  count
}

///|
#export_name("managedOutputOpen")
pub fn managed_output_open(
  values : @execution.ManagedOutputValues,
  fields : String,
  physical : @duckdb.PhysicalResultLimits,
  transport : @duckdb.TransportColumnLimits,
  max_metadata_work : Int32,
) -> ManagedNodeOutput raise NodeHostFailure {
  managed_output_open_named(
    values,
    fields,
    physical,
    transport,
    max_metadata_work,
    None,
  )
}

///|
fn managed_output_open_named(
  values : @execution.ManagedOutputValues,
  fields : String,
  physical : @duckdb.PhysicalResultLimits,
  transport : @duckdb.TransportColumnLimits,
  max_metadata_work : Int32,
  expected_names : Array[String]?,
  signed_sum_columns~ : Array[Bool] = [],
) -> ManagedNodeOutput raise NodeHostFailure {
  let physical_fields = transport_fields(transport, fields)
  let prepared = match expected_names {
    None =>
      @duckdb.prepare_managed_physical_output(
        values, physical_fields, physical, max_metadata_work,
      )
    Some(names) =>
      @duckdb.prepare_managed_physical_output_named(
        values,
        names,
        physical_fields,
        physical,
        max_metadata_work,
        signed_sum_columns~,
      )
  }
  let receiver = match prepared {
    Ok(value) => value
    Err(issue) => raise ManagedValues(issue)
  }
  managed_node_output(Values(receiver), values, transport)
}

///|
fn managed_node_output(
  receiver : ManagedNodeReceiver,
  values : @execution.ManagedOutputValues,
  transport : @duckdb.TransportColumnLimits,
) -> ManagedNodeOutput raise NodeHostFailure {
  let retention = match
    @execution.prepare_managed_output_retention_port(values, (
      proof : ManagedNodeHolding,
    ) => Some((proof.receipt, 1, proof.bytes, proof.available))) {
    Ok(value) => value
    Err(issue) => raise ManagedRetention(issue)
  }
  {
    receiver,
    transport,
    retention,
    receipt: None,
    material: None,
    material_allocation: None,
    index_allocation: None,
    strategy_allocation: None,
    open: true,
    finishing: false,
    valid: Ref(true),
  }
}

///|
/// Installed Host entry for the actual selected Compute, not a caller-supplied
/// value stream. Identity/profile obligation admission remains the Host's job.
#export_name("computeHostManagedOutputBegin")
pub fn compute_host_managed_output_begin(
  run : ComputeNodeRun,
  fields : String,
) -> ManagedNodeOutput raise NodeHostFailure {
  if run.closed {
    raise InvalidCommand
  }
  let receiver = match
    @duckdb_compute.begin_managed_duckdb_compute_output(
      run.attempt,
      transport_fields(run.transport, fields),
    ) {
    Ok(value) => value
    Err(issue) => raise Compute(issue)
  }
  errdefer @duckdb_compute.cancel_managed_duckdb_compute_output(receiver)
  managed_node_output(
    Compute(run, receiver),
    @duckdb_compute.managed_duckdb_compute_output_values(receiver),
    run.transport,
  )
}

///|
#export_name("managedOutputCancel")
pub fn managed_output_cancel(value : ManagedNodeOutput) -> Unit {
  value.open = false
  value.valid.val = false
  match value.receiver {
    Values(receiver) =>
      @duckdb.cancel_managed_physical_output(receiver) |> ignore
    Compute(_, receiver) =>
      @duckdb_compute.cancel_managed_duckdb_compute_output(receiver)
    View(port) => @execution.cancel_managed_view_output_port(port) |> ignore
  }
  @execution.cancel_managed_output_retention_port(value.retention) |> ignore
  if value.receipt is Some(receipt) {
    @execution.discard_managed_output_measurement_index(receipt) |> ignore
  }
  if value.index_allocation is Some(allocation) {
    @strategy.release_task_execution_allocation(allocation) |> ignore
    value.index_allocation = None
  }
  if value.material_allocation is Some(allocation) {
    @strategy.release_task_execution_allocation(allocation) |> ignore
    value.material_allocation = None
  }
}

///|
#export_name("managedOutputAccept")
pub fn managed_output_accept(
  value : ManagedNodeOutput,
  rows : Int32,
  data : String,
) -> Unit raise NodeHostFailure {
  if !value.open || value.finishing {
    raise InvalidCommand
  }
  errdefer managed_output_cancel(value)
  let columns = chunk_columns(value.transport, data)
  match value.receiver {
    View(_) => raise InvalidCommand
    Values(receiver) =>
      match @duckdb.append_managed_physical_output(receiver, rows, columns) {
        Ok(_) => ()
        Err(issue) => raise ManagedValues(issue)
      }
    Compute(run, receiver) => {
      if run.closed {
        raise InvalidCommand
      }
      match
        @duckdb_compute.receive_managed_duckdb_compute_output(
          receiver, rows, columns,
        ) {
        Ok(_) => ()
        Err(issue) => raise Compute(issue)
      }
    }
  }
}

///|
/// Exact logical storage order for positional managed representations.
#export_name("managedOutputStorageOrder")
pub fn managed_output_storage_order(
  value : ManagedNodeOutput,
) -> FixedArray[Int32] raise NodeHostFailure {
  if !value.open {
    raise InvalidCommand
  }
  match value.receiver {
    Values(receiver) => @duckdb.managed_physical_output_storage_order(receiver)
    Compute(run, receiver) => {
      if run.closed {
        raise InvalidCommand
      }
      @duckdb_compute.managed_duckdb_compute_output_storage_order(receiver)
    }
    View(_) => raise InvalidCommand
  }
}

///|
#export_name("managedOutputFinish")
pub fn managed_output_finish(
  value : ManagedNodeOutput,
) -> Unit raise NodeHostFailure {
  if !value.open || value.finishing {
    raise InvalidCommand
  }
  value.open = false
  errdefer managed_output_cancel(value)
  value.receipt = Some(
    match value.receiver {
      View(port) =>
        match @execution.finish_managed_view_output(port, ()) {
          Ok(receipt) => receipt
          Err(issue) => raise ManagedView(issue)
        }
      Values(receiver) =>
        match @duckdb.finish_managed_physical_output(receiver) {
          Ok(receipt) => receipt
          Err(issue) => raise ManagedValues(issue)
        }
      Compute(run, receiver) => {
        if run.closed {
          raise InvalidCommand
        }
        match @duckdb_compute.finish_managed_duckdb_compute_output(receiver) {
          Ok(receipt) => receipt
          Err(issue) => raise Compute(issue)
        }
      }
    },
  )
}

///|
/// Poll provisional physical content without issuing a retained completion.
/// Views retain their aggregate/selection verifier and poll its common issuer.
#export_name("managedOutputAdvanceFinish")
pub fn managed_output_advance_finish(
  value : ManagedNodeOutput,
  quantum : Int32,
) -> (Bool, Int32) raise NodeHostFailure {
  if !value.open || quantum <= 0 {
    raise InvalidCommand
  }
  value.finishing = true
  errdefer managed_output_cancel(value)
  let poll = match value.receiver {
    Values(receiver) =>
      match @duckdb.advance_managed_physical_output_finish(receiver, quantum) {
        Ok(poll) => poll
        Err(issue) => raise ManagedValues(issue)
      }
    Compute(run, receiver) => {
      if run.closed {
        raise InvalidCommand
      }
      match
        @duckdb_compute.advance_managed_duckdb_compute_output_finish(
          receiver, quantum,
        ) {
        Ok(poll) => poll
        Err(issue) => raise Compute(issue)
      }
    }
    View(port) =>
      match @execution.advance_managed_view_output_finish(port, (), quantum) {
        Ok(poll) => poll
        Err(issue) => raise ManagedView(issue)
      }
  }
  if poll.receipt is Some(receipt) {
    value.receipt = Some(receipt)
    value.open = false
    (true, poll.steps)
  } else {
    (false, poll.steps)
  }
}

///|
/// Actual transport settlement, consumer demand and exact Store evidence are
/// required. A value-only receiver can never pass this execution boundary.
#export_name("managedOutputVerifyCompute")
pub fn managed_output_verify_compute(
  value : ManagedNodeOutput,
) -> Unit raise NodeHostFailure {
  errdefer managed_output_cancel(value)
  guard value.receiver is Compute(run, receiver) &&
    !run.closed &&
    value.material is Some(_) &&
    value.valid.val else {
    raise InvalidCommand
  }
  match @duckdb_compute.verify_managed_duckdb_compute_output(receiver) {
    Err(issue) => raise Compute(issue)
    Ok(_) => ()
  }
  if !managed_output_compute_verified(value) {
    raise InvalidCommand
  }
}

///|
#export_name("managedOutputComputeVerified")
pub fn managed_output_compute_verified(value : ManagedNodeOutput) -> Bool {
  guard value.receiver is Compute(run, receiver) &&
    !run.closed &&
    value.valid.val &&
    value.material is Some(material) else {
    return false
  }
  @duckdb_compute.verified_managed_duckdb_compute_material(receiver, material)
  is Some(_) &&
  !run.closed &&
  value.valid.val
}

///|
/// Only installed Store wiring calls this after verifying/sealing the exact
/// received representation. Physical bytes are not a logical CID or logical
/// byte measure. This does not replace Store pin/resource/use admission.
#export_name("managedOutputRetain")
pub fn managed_output_retain(
  value : ManagedNodeOutput,
  bytes : Int64,
  available : () -> Bool,
) -> Unit raise NodeHostFailure {
  guard value.receipt is Some(receipt) &&
    value.material is None &&
    value.material_allocation is None else {
    raise InvalidCommand
  }
  // A managed strategy output uses the same admitted task reservation as the
  // legacy retained path. Convert its exact sealed body size into a holding
  // before issuing the managed material. The Store callback proves continued
  // availability; it is not a substitute for physical capacity ownership.
  let allocation = match value.receiver {
    _ if value.strategy_allocation is Some(context) => {
      let (graph, execution, limit) = context
      guard bytes >= 0L && bytes <= limit else { raise Physical(InvalidCharge) }
      if bytes == 0L {
        None
      } else {
        match
          @strategy.retain_task_execution_allocation(graph, execution, bytes) {
          Ok(value) => Some(value)
          Err(issue) => raise Physical(issue)
        }
      }
    }
    Compute(run, _) if run.strategy is Some(_) => {
      guard run.managed_storage_bytes is Some(limit) &&
        bytes >= 0L &&
        bytes <= limit else {
        raise Physical(InvalidCharge)
      }
      if bytes == 0L {
        None
      } else {
        let (graph, _, task_handle) = run.strategy.unwrap()
        match
          @strategy.retain_task_execution_allocation(
            graph,
            @duckdb_driver.captured_duckdb_execution(task_handle),
            bytes,
          ) {
          Ok(value) => Some(value)
          Err(issue) => raise Physical(issue)
        }
      }
    }
    _ => None
  }
  let valid = value.valid
  match
    @execution.retain_managed_output(value.retention, {
      receipt,
      bytes,
      available: fn() { valid.val && available() && valid.val },
    }) {
    Err(issue) => {
      if allocation is Some(value) {
        @strategy.release_task_execution_allocation(value) |> ignore
      }
      raise ManagedRetention(issue)
    }
    Ok(material) => {
      value.material_allocation = allocation
      value.material = Some(material)
    }
  }
}

///|
#export_name("managedOutputAvailable")
pub fn managed_output_available(value : ManagedNodeOutput) -> Bool {
  guard value.material is Some(material) && value.receipt is Some(receipt) else {
    return false
  }
  @execution.managed_retained_output_matches(material, receipt)
}

///|
#export_name("managedOutputMeasurements")
pub fn managed_output_measurements(
  value : ManagedNodeOutput,
) -> FixedArray[Int32] raise NodeHostFailure {
  guard value.receipt is Some(receipt) else { raise InvalidCommand }
  let (work, bytes, nodes) = @execution.managed_output_value_measurement(
    receipt,
  )
  [@execution.managed_output_value_row_count(receipt), work, bytes, nodes]
}

///|
/// Combined logical ledger for a managed-input output. This is not physical
/// CPU/IO usage and must not be reported as repeated work actually performed.
pub fn managed_output_reused_measurements(
  value : ManagedNodeOutput,
) -> Array[Int32] raise NodeHostFailure {
  guard value.receipt is Some(receipt) &&
    @execution.managed_output_value_managed_measurement_usage(receipt)
    is Some((work, bytes, nodes)) else {
    raise InvalidCommand
  }
  [work, bytes, nodes]
}

///|
/// Logical input measurement charged to this output, whether its producer was
/// the legacy retained source or another managed output.
#export_name("managedOutputInputMeasurements")
pub fn managed_output_input_measurements(
  value : ManagedNodeOutput,
) -> FixedArray[Int32] raise NodeHostFailure {
  guard value.receipt is Some(receipt) else { raise InvalidCommand }
  let usage = match
    @execution.managed_output_value_fixed_measurement_usage(receipt) {
    Some(usage) => Some(usage)
    None => @execution.managed_output_value_managed_measurement_usage(receipt)
  }
  guard usage is Some(pair) else { raise InvalidCommand }
  [pair.0, pair.1, pair.2]
}

///|
#export_name("managedCompletedTaskOutputIdentityStatus")
pub fn managed_completed_task_output_identity_status__js(
  js_arg_0 : @execution.ManagedCompletedOutput[Int32],
) -> FixedArray[String] raise NodeHostFailure {
  let js_boundary_export_result = managed_completed_task_output_identity_status(
    js_arg_0,
  )
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("managedInputComparisonUsage")
pub fn managed_input_comparison_usage__js(
  js_arg_0 : @duckdb_compute.ManagedInputDuckDBCompletion[Int32],
) -> FixedArray[String] raise NodeHostFailure {
  let js_boundary_export_result = managed_input_comparison_usage(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("managedInputLogicalComparisonUsage")
pub fn managed_input_logical_comparison_usage__js(
  js_arg_0 : @duckdb_compute.ManagedInputDuckDBCompletion[Int32],
) -> FixedArray[String] raise NodeHostFailure {
  let js_boundary_export_result = managed_input_logical_comparison_usage(
    js_arg_0,
  )
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("managedOutputAdmissionUsage")
pub fn managed_output_admission_usage__js(
  js_arg_0 : ManagedNodeOutput,
) -> FixedArray[Int32] raise NodeHostFailure {
  let js_boundary_export_result = managed_output_admission_usage(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}

///|
#export_name("managedOutputReusedMeasurements")
pub fn managed_output_reused_measurements__js(
  js_arg_0 : ManagedNodeOutput,
) -> FixedArray[Int32] raise NodeHostFailure {
  let js_boundary_export_result = managed_output_reused_measurements(js_arg_0)
  FixedArray::from_array(js_boundary_export_result[:])
}
