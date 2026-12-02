///|
/// Custody of an existing managed operation, not a task counter or completion
/// Owner. Activation, progress and failure remain in the existing Core driver.
priv struct StoredManagedTask {
  compute : Int32
  current_configuration : Int32
  task : Int32
  mut invoked : Bool
  mut pending : Bool
  mut closing : Bool
  mut issue : @local_run.LocalComputeIssue?
  mut cleanup_issue : @managed.LocalDispatchIssue?
  mut operations : @managed.LocalManagedDispatchOperations[Int32]?
  mut progress : @managed.LocalManagedAdvance?
  producer_handles : Array[Int32]
  mut input_port : Int32
  mut input_row : Int32
  live : Ref[Bool]
  mut completed : @execution.ManagedCompletedOutput[Int32]?
  mut finalization_invoked : Bool
  mut execution_settled : Bool
}

///|
fn bind_managed_producer_handle(
  value : Instance,
  compute : Int32,
  task : Int32,
) -> Int32 {
  guard value.computes.get(compute) is Some(original) else { return -2 }
  if task < 0 {
    // Only the graph's explicit supplied Source marker can remain -1.
    return if task == -1 &&
      original.host is Some(host) &&
      @local_run.local_compute_uses_whole_model_source(host) {
      -1
    } else {
      -2
    }
  }
  // Captured task zero is the Source prefix. Source-free task zero has its
  // own registered handle, just like any other completed predecessor.
  if task == 0 && original.origin is Captured(_) {
    return 0
  }
  for handle, record in value.tasks {
    if record.compute == compute && record.task == task {
      return handle
    }
  }
  -2
}

///|
fn bound_managed_producer(
  value : Instance,
  compute : Int32,
  handle : Int32,
) -> StoredManagedTask? {
  guard handle > 0 &&
    value.tasks.get(handle) is Some(record) &&
    record.compute == compute else {
    return None
  }
  Some(record)
}

///|
/// Reobserve the same SDK physical-start claim at every bounded task boundary.
/// A later cancellation changes its original Run row; no further provider work
/// may use the old claim. Refusal is not cancellation completion or physical
/// stop. The same operations remain available to their existing cleanup Owner.
fn managed_task_run_current(
  value : Instance,
  record : StoredManagedTask,
) -> Int32 {
  guard value.computes.get(record.compute) is Some(compute) &&
    !compute.closing &&
    stored_compute_original_run(value, compute) is Some(original) &&
    value.run_configurations.get(original.configuration) is Some(configuration) &&
    value.run_configurations.get(record.current_configuration) is Some(current) else {
    return -2
  }
  if configuration.sdk is None {
    return 0
  }
  guard current.sdk is Some(_) &&
    original.outcome is Some(Ok(plan)) &&
    compute.origin is SourceFree(_, start) &&
    value.physical_starts.get(start) is Some({ sdk_step: Some(step), .. }) else {
    return -2
  }
  match run_configuration_current(value, current) {
    Err(code) => return code
    Ok(_) => ()
  }
  // Only a live same-instance start has the retained nominal row/material
  // originals. Cold/executable restoration keeps its full existing route.
  let code = if original.restoration is None {
    validate_live_sdk_started_run_current(value, step, plan)
  } else {
    validate_sdk_start_claim(value, step, plan)
  }
  if code != 0 {
    return code
  }
  portable_compute_task_current(
    value,
    compute,
    original,
    current,
    record.current_configuration,
  )
}

///|
pub fn reserve_managed_task(
  nonce : Int64,
  compute : Int32,
  current_configuration : Int32,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.computes.get(compute) is Some(record) &&
    record.outcome is Some(Ok(_)) &&
    !record.closing &&
    record.host is Some(host) &&
    record.start is Some(_) &&
    value.run_configurations.contains(current_configuration) &&
    @strategy.next_captured_task(@local_run.local_compute_run(host))
    is Some(task) else {
    return -2
  }
  if value.closing ||
    value.next_handle == 2147483647 ||
    value.tasks
    .values()
    .any(other => other.compute == compute && other.task == task) {
    return -3
  }
  let handle = value.next_handle
  // The ready task's predecessors have already completed. Resolve their
  // original registrations once in the fresh, port-ordered producer array.
  // These handles are never recycled by this Instance.
  let producer_handles = @local_run.local_compute_producers(host)
  for index, producer in producer_handles {
    producer_handles[index] = bind_managed_producer_handle(
      value, compute, producer,
    )
  }
  value.tasks[handle] = {
    compute,
    current_configuration,
    task,
    invoked: false,
    pending: false,
    closing: false,
    issue: None,
    cleanup_issue: None,
    operations: None,
    progress: None,
    producer_handles,
    input_port: 0,
    input_row: 0,
    live: Ref(true),
    completed: None,
    finalization_invoked: false,
    execution_settled: false,
  }
  value.next_handle += 1
  handle
}

///|
pub fn start_managed_task(nonce : Int64, handle : Int32) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.tasks.get(handle) is Some(record) &&
    value.computes.get(record.compute) is Some(compute) &&
    compute.host is Some(host) &&
    compute.start is Some(start) &&
    value.run_configurations.get(record.current_configuration) is Some(current) &&
    stored_compute_original_run(value, compute)
    is Some({ outcome: Some(Ok(plan)), .. }) else {
    return -2
  }
  if value.closing || record.closing || compute.closing {
    return -5
  }
  let code = managed_task_run_current(value, record)
  if code != 0 {
    return code
  }
  // Values and captured Source still require the existing publication scope
  // before activation. A configured Model has already checked its distinct
  // execution original above; its Result invocation needs the real capture.
  if @local_run.local_compute_model_run(host) is None {
    guard compute_publication_preflight(value, record.compute)
      is Some((_, preflight)) else {
      return -36
    }
    if !stored_preflight_current(value, preflight, current.account) {
      return -32
    }
  }
  if record.operations is Some(_) || record.issue is Some(_) {
    return 0
  }
  if record.invoked {
    return -33
  }
  record.invoked = true
  let completed : Array[@execution.ManagedCompletedOutput[Int32]] = []
  for producer in record.producer_handles {
    if producer == 0 && compute.origin is Captured(_) {
      continue
    }
    if producer == -1 && @local_run.local_compute_uses_whole_model_source(host) {
      continue
    }
    guard bound_managed_producer(value, record.compute, producer)
      is Some({ completed: Some(output), closing: false, .. }) else {
      record.issue = Some(@local_run.UnsupportedCapability)
      return 0
    }
    completed.push(output)
  }
  let subject = @host.prepared_client_identity(
      @local_run.local_run_prepared(plan),
    ).program_definition_cid
  let permit = match
    @authorization.bind_dispatch_authorization(
      current.account,
      current.tuple,
      @authorization.Activation,
      subject,
      current.context_cid,
    ) {
    Ok(permit) => permit
    Err(_) => {
      record.issue = Some(@local_run.AuthorizationMismatch)
      return 0
    }
  }
  record.pending = true
  match
    @local_run.start_local_compute_task(
      host,
      start,
      completed,
      permit,
      current.account,
      current.tuple,
      current.context_cid,
      // The existing input driver copies only the original parent's canonical row.
      canonical_managed_rows=true,
    ) {
    Ok(Some(operations)) => record.operations = Some(operations)
    Ok(None) => record.issue = Some(@local_run.UnsupportedCapability)
    Err(issue) => record.issue = Some(issue)
  }
  record.pending = false
  0
}

///|
pub fn managed_task_started(nonce : Int64, handle : Int32) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.tasks.get(handle) is Some(record) else {
    return -2
  }
  if record.closing {
    return -5
  }
  if record.pending {
    return -33
  }
  if record.issue is Some(_) {
    return -32
  }
  if record.operations is Some(_) {
    0
  } else {
    -33
  }
}

///|
/// Advance the existing provider within the caller's finite quantum. No
/// expression evaluation, work accounting or async stop decision is duplicated.
pub fn advance_managed_task(
  nonce : Int64,
  handle : Int32,
  quantum : Int32,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.tasks.get(handle) is Some(record) &&
    record.operations is Some(operations) else {
    return -2
  }
  if value.closing || record.closing {
    return -5
  }
  if quantum <= 0 {
    return -3
  }
  if record.pending || record.issue is Some(_) {
    return -33
  }
  if record.finalization_invoked {
    return -5
  }
  if record.input_port < operations.inputs.length() {
    return -7
  }
  let code = managed_task_run_current(value, record)
  if code != 0 {
    return code
  }
  record.pending = true
  match (operations.advance)(quantum) {
    Ok(progress) => {
      record.progress = Some(progress)
      if progress.waiting {
        match bind_waiting_portable_model_scope(value, record) {
          Ok(_) => ()
          Err(issue) => record.issue = Some(issue)
        }
      }
    }
    Err(issue) => record.issue = Some(@local_run.Managed(issue))
  }
  record.pending = false
  if record.issue is Some(_) {
    -32
  } else {
    0
  }
}

///|
pub fn managed_task_progress(
  nonce : Int64,
  handle : Int32,
  field : Int32,
) -> Int64 {
  guard selected(nonce) is Some(value) &&
    value.tasks.get(handle) is Some(record) &&
    !record.pending else {
    return -33L
  }
  // Diagnostic-only POST-CLOSE CURRENT SNAPSHOT, not a retained last-close arm.
  // The same instance/task and pending refusal above remain required. These
  // fields never advance, settle, refresh, release or authorize the operation.
  if field == 6 {
    if !record.closing {
      return 0L
    }
    for result in value.result_exports.values() {
      if result.origin is TaskResult(task) && task == handle {
        return 1L
      }
    }
    for other in value.tasks.values() {
      if other.compute == record.compute &&
        other.producer_handles.contains(handle) {
        return 2L
      }
    }
    if record.operations is None {
      return 3L
    }
    if !record.execution_settled {
      // The stored fields do not distinguish stop-pending from a failed
      // settle. Do not invoke either operation to reconstruct the old arm.
      return 4L
    }
    // Settled operations still exist. Do not invoke cleanup_refresh to learn
    // what remains or authenticate which earlier close returned pending.
    return 5L
  }
  if field == 7 {
    return match record.cleanup_issue {
      None => 0L
      Some(issue) => managed_task_dispatch_issue_code(issue).to_int64()
    }
  }
  // A valid reserved task may not have reached provider activation. It has no
  // provider-local continuation; only close can acknowledge its retirement.
  // Missing/pending originals above still refuse, as does field4 without ops.
  if field == 5 && record.operations is None {
    return -1L
  }
  if field == 4 || field == 5 {
    guard record.operations is Some(operations) else { return -33L }
    // Existing original finite retirement cursor, never a physical ACK or a
    // grant to start another provider. Negative means no local continuation.
    return if field == 4 {
      (operations.cleanup_progress)()
    } else {
      (operations.cleanup_local_continuation)()
    }
  }
  guard record.progress is Some(progress) else { return -33L }
  match field {
    0 => if progress.complete { 1L } else { 0L }
    1 => if progress.waiting { 1L } else { 0L }
    2 => progress.progress
    3 => progress.work
    8 => if progress.await_io { 1L } else { 0L }
    _ => -3L
  }
}

///|
pub fn close_managed_task(nonce : Int64, handle : Int32) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.tasks.get(handle) is Some(record) else {
    return -2
  }
  // Seal new task/export admission immediately, but preserve the original
  // output's liveness and reservation until its existing pins are returned.
  record.closing = true
  if value.result_exports
    .values()
    .any(result => result.origin is TaskResult(task) && task == handle) ||
    value.run_invocations
    .values()
    .any(invocation => {
      invocation.compute == record.compute &&
      invocation.model_issuance is Some(_)
    }) {
    return -9
  }
  if value.tasks
    .values()
    .any(other => {
      other.compute == record.compute && other.producer_handles.contains(handle)
    }) {
    return -9
  }
  record.live.val = false
  if record.pending {
    return -33
  }
  if record.operations is Some(operations) {
    match portable_model_task_retained(value, record) {
      Err(_) => return -9
      Ok(Some((_, selected_task, _))) =>
        if selected_task.publication_output is Some(output) {
          if !@infer.release_output(output) {
            return -9
          }
          selected_task.publication_output = None
        }
      Ok(None) => ()
    }
    (operations.close)()
    if value.computes.get(record.compute) is Some({ host: Some(host), .. }) {
      @strategy.close_captured_task_output(
        @local_run.local_compute_run(host),
        record.task,
      )
    }
    if !(operations.execution_stopped)() {
      // Disposal already fenced activation. The SAME existing provider still
      // needs its bounded stop poll; a cancel request alone is no stop ACK.
      // Its operations retain their original failure independently of this
      // observation. No new provider may be started by the disposed driver.
      match (operations.advance)(1) {
        Err(@managed.Execution(@strategy.Stopped)) | Ok(_) => ()
        Err(issue) =>
          if record.cleanup_issue is None {
            record.cleanup_issue = Some(issue)
          }
      }
      if !(operations.execution_stopped)() {
        return -9
      }
    }
    // Supply the observed stop only to the original execution reservation.
    // Cleanup can remain pending after this; neither step is a Run terminal.
    if !record.execution_settled {
      match (operations.settle)() {
        Err(issue) => {
          if record.cleanup_issue is None {
            record.cleanup_issue = Some(issue)
          }
          return -9
        }
        Ok(_) => record.execution_settled = true
      }
    }
    if !(operations.cleanup_refresh)() {
      return -9
    }
  }
  value.tasks.remove(handle) |> ignore
  0
}

///|
/// Feed only the selected original Core Source/completed producer. Python
/// supplies neither rows nor identity, and each append is attempted once.
pub fn feed_managed_task(
  nonce : Int64,
  handle : Int32,
  quantum : Int32,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.tasks.get(handle) is Some(record) &&
    record.operations is Some(operations) &&
    value.computes.get(record.compute) is Some({ closing: false, .. }) else {
    return -2
  }
  if value.closing || record.closing {
    return -5
  }
  if quantum <= 0 {
    return -3
  }
  if record.pending || record.issue is Some(_) {
    return -33
  }
  // Captured and supplied reads are already bound by the existing driver.
  // Only managed completed-output ports require a row transfer here.
  let code = managed_task_run_current(value, record)
  if code != 0 {
    return code
  }
  for _ in 0..<quantum {
    let port = record.input_port
    // The original dispatch supplies its fixed, ordered transfer inventory.
    // Move the cursor only after the corresponding operation succeeds.
    if port == operations.inputs.length() {
      return 0
    }
    let transfer = operations.inputs[port]
    let input = @execution.managed_producer_read_input_index(transfer.input)
    guard record.producer_handles.get(input) is Some(producer) && producer > 0 else {
      record.issue = Some(@local_run.UnsupportedCapability)
      return -32
    }
    record.pending = true
    let outcome : Result[Unit, @local_run.LocalComputeIssue] = match
      bound_managed_producer(value, record.compute, producer) {
      Some({ completed: Some(output), operations: Some(parent), .. }) => {
        if !@execution.managed_producer_read_matches_reference(
            transfer.input,
            @execution.managed_completed_reference(output),
          ) {
          record.pending = false
          record.issue = Some(@local_run.UnsupportedCapability)
          return -32
        }
        let row = record.input_row
        if row == @execution.managed_completed_output_row_count(output) {
          (transfer.finish)()
          .map(_ => {
            record.input_port += 1
            record.input_row = 0
          })
          .map_err(issue => @local_run.Managed(issue))
        } else {
          match (parent.output_row)(row) {
            Err(issue) => Err(@local_run.Managed(issue))
            Ok(wire) =>
              (transfer.append)(wire)
              .map(_ => record.input_row += 1)
              .map_err(issue => @local_run.Managed(issue))
          }
        }
      }
      _ => Err(@local_run.UnsupportedCapability)
    }
    if outcome is Err(issue) {
      record.issue = Some(issue)
    }
    record.pending = false
    if record.issue is Some(_) {
      return -32
    }
  }
  0
}

///|
pub fn prepare_managed_task_finalization(
  nonce : Int64,
  handle : Int32,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.tasks.get(handle) is Some(record) &&
    record.operations is Some(operations) &&
    record.progress is Some({ complete: true, .. }) else {
    return -2
  }
  if value.closing || record.closing {
    return -5
  }
  if record.pending || record.issue is Some(_) {
    return -33
  }
  if record.finalization_invoked {
    return 0
  }
  let code = managed_task_run_current(value, record)
  if code != 0 {
    return code
  }
  record.finalization_invoked = true
  record.pending = true
  record.progress = None
  let live = record.live
  let result = (operations.prepare_finalization)(
    handle,
    operations.storage_bytes,
    () => live.val,
  )
  if result is Err(issue) {
    record.issue = Some(@local_run.Managed(issue))
  }
  record.pending = false
  if record.issue is Some(_) {
    -32
  } else {
    0
  }
}

///|
pub fn advance_managed_task_finalization(
  nonce : Int64,
  handle : Int32,
  quantum : Int32,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.tasks.get(handle) is Some(record) &&
    record.operations is Some(operations) else {
    return -2
  }
  if value.closing || record.closing {
    return -5
  }
  if quantum <= 0 {
    return -3
  }
  if record.pending || record.issue is Some(_) {
    return -33
  }
  if !record.finalization_invoked {
    return -7
  }
  let code = managed_task_run_current(value, record)
  if code != 0 {
    return code
  }
  record.pending = true
  match (operations.advance_finalization)(quantum) {
    Ok(progress) => record.progress = Some(progress)
    Err(issue) => record.issue = Some(@local_run.Managed(issue))
  }
  record.pending = false
  if record.issue is Some(_) {
    -32
  } else {
    0
  }
}

///|
pub fn complete_managed_task(nonce : Int64, handle : Int32) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.tasks.get(handle) is Some(record) &&
    record.operations is Some(operations) else {
    return -2
  }
  if value.closing || record.closing {
    return -5
  }
  if record.pending || record.issue is Some(_) {
    return -33
  }
  if record.completed is Some(_) {
    return 0
  }
  let code = managed_task_run_current(value, record)
  if code != 0 {
    return code
  }
  if !record.finalization_invoked || record.progress is None {
    return -7
  }
  guard record.progress is Some({ complete: true, .. }) else { return -7 }
  record.pending = true
  let result = match (operations.settle)() {
    Err(issue) => Err(issue)
    Ok(_) => {
      record.execution_settled = true
      let live = record.live
      (operations.complete)(handle, operations.storage_bytes, () => live.val)
    }
  }
  match result {
    Ok(output) => record.completed = Some(output)
    Err(issue) => record.issue = Some(@local_run.Managed(issue))
  }
  record.pending = false
  if record.issue is Some(_) {
    -32
  } else {
    0
  }
}

///|
fn managed_task_next_phase(
  record : StoredManagedTask,
) -> @local_run.LocalManagedTaskPhase {
  @local_run.select_local_managed_task_phase(
    completed=record.completed is Some(_),
    invoked=record.invoked,
    operations_bound=record.operations is Some(_),
    input_pending=record.operations is Some(operations) &&
      record.input_port < operations.inputs.length(),
    progress_seen=record.progress is Some(_),
    progress_paused=record.progress is Some(progress) &&
      (progress.await_io || progress.waiting || progress.settlement is Some(_)),
    progress_complete=record.progress is Some({ complete: true, .. }),
    finalization_invoked=record.finalization_invoked,
  )
}

///|
fn managed_task_observe_phase(
  value : Instance,
  record : StoredManagedTask,
) -> Int32 {
  let code = managed_task_run_current(value, record)
  if code != 0 {
    return code
  }
  if record.completed is Some(_) {
    return if record.invoked && record.operations is Some(_) { 1 } else { -33 }
  }
  guard record.invoked &&
    record.operations is Some(_) &&
    record.progress is Some(progress) else {
    return -33
  }
  if progress.await_io {
    4
  } else if record.finalization_invoked {
    3
  } else {
    2
  }
}

///|
/// Drive the same original task through one bounded Common continuation. The
/// Host gets a result on pause, effect, exhausted quantum or completion.
pub fn advance_managed_task_lifecycle(
  nonce : Int64,
  handle : Int32,
  quantum : Int32,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.tasks.get(handle) is Some(record) else {
    return -2
  }
  if value.closing || record.closing {
    return -5
  }
  if quantum <= 0 {
    return -3
  }
  if record.pending {
    return -33
  }
  if record.issue is Some(_) {
    return -32
  }
  let current = value.run_configurations
    .get(record.current_configuration)
    .bind(configuration => configuration_host_current(value, configuration))
  @local_run.advance_local_managed_task(
    () => managed_task_next_phase(record),
    phase => advance_managed_task_phase(value, record, handle, quantum, phase),
    () => Ok(current is Some({ installed_read: Some(_), .. })),
  )
}

///|
fn advance_managed_task_phase(
  value : Instance,
  record : StoredManagedTask,
  handle : Int32,
  quantum : Int32,
  phase : @local_run.LocalManagedTaskPhase,
) -> Int32 {
  if value.closing || record.closing {
    return -5
  }
  if record.pending {
    return -33
  }
  if record.issue is Some(_) {
    return -32
  }
  let nonce = value.nonce
  let code = match phase {
    @local_run.ObserveTask => return managed_task_observe_phase(value, record)
    @local_run.StartTask => {
      let started = start_managed_task(nonce, handle)
      return if started != 0 {
        started
      } else {
        managed_task_started(nonce, handle)
      }
    }
    @local_run.FeedTask => return feed_managed_task(nonce, handle, quantum)
    @local_run.ExecuteTask => advance_managed_task(nonce, handle, quantum)
    @local_run.PrepareTaskFinalization =>
      prepare_managed_task_finalization(nonce, handle)
    @local_run.FinalizeTask =>
      advance_managed_task_finalization(nonce, handle, quantum)
    @local_run.CompleteTask => complete_managed_task(nonce, handle)
  }
  if code != 0 {
    return code
  }
  if record.completed is Some(_) {
    return 1
  }
  if record.progress is Some(progress) {
    if progress.await_io {
      return 4
    }
    if progress.waiting || progress.settlement is Some(_) {
      return if record.finalization_invoked { 3 } else { 2 }
    }
  }
  0
}

///|
pub fn managed_task_inputs_ready(nonce : Int64, handle : Int32) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.tasks.get(handle) is Some(record) &&
    record.operations is Some(operations) else {
    return -2
  }
  if record.pending {
    return -33
  }
  if record.issue is Some(_) {
    return -32
  }
  if record.input_port < operations.inputs.length() {
    -7
  } else {
    0
  }
}

///|
/// Retained typed failure projection for the trusted physical Host. These
/// private categories neither publish diagnostics nor authorize re-execution.
pub fn managed_task_issue(nonce : Int64, handle : Int32) -> Int32 {
  guard selected(nonce) is Some(value) &&
    value.tasks.get(handle) is Some(record) else {
    return -2
  }
  match record.issue {
    None => if record.operations is Some(_) { 0 } else { -33 }
    Some(AuthorizationMismatch) => 1
    Some(UnsupportedCapability) => 2
    Some(Configuration) => 3
    Some(Task(_)) => 4
    Some(Obligations(_)) => 5
    Some(Dispatch(_)) => 6
    Some(Managed(issue)) => managed_task_dispatch_issue_code(issue)
    Some(Estimate(issue)) =>
      match issue {
        InvalidConfiguration => 91
        NoStrategy => 92
        ForeignSelection => 93
        EstimateOverflow => 94
        Resources(issue) =>
          match issue {
            RetentionLimit => 951
            ExecutionLimit => 952
            AttemptLimit => 953
            _ => 950
          }
        Search(_) => 96
        Implementation(_) => 97
      }
    Some(Start(_)) => 10
    Some(StartNotPermitted) => 11
  }
}

///|
// One closed projection for the separately retained execution and cleanup
// causes. No payload, formatted text or replacement error is constructed.
fn managed_task_dispatch_issue_code(
  issue : @managed.LocalDispatchIssue,
) -> Int32 {
  match issue {
    Configuration(_) => 71
    Preparation(_) => 72
    Dispatch(_) => 73
    Execution(_) => 74
    Search(_) => 75
    ManagedValues(_) => 76
    ManagedCopy(_) => 77
    ManagedRetention(_) => 78
    ManagedCompletion(_) => 79
    IdentityExport(_) => 80
    CarrierSnapshot(_) => 81
    ControlWorkLimit(_) => 82
    // Preserve the original Configuration(Rows(..)) classification.
    LogicalWorkLimit(_, _, _) => 71
    ExecutionCapacityRefusal(_, _, _, _) => 83
  }
}

///|
/// Read one existing Owner assessment, without rerunning search or dispatch.
/// Int64 quantities retain exact declared capacities and current reservations.
pub fn managed_task_assessment(
  nonce : Int64,
  handle : Int32,
  index : Int32,
  field : Int32,
) -> Int64 {
  guard selected(nonce) is Some(value) &&
    value.tasks.get(handle) is Some(record) &&
    value.computes.get(record.compute) is Some({ host: Some(host), .. }) else {
    return -2L
  }
  let run = @local_run.local_compute_run(host)
  guard @strategy.strategy_report_at(run, index) is Some(assessment) else {
    return -2L
  }
  let limits = @resources.ledger_admission_limits(value.root)
  let usage = @resources.ledger_usage(value.root)
  match field {
    0 =>
      match assessment.rejection {
        None => 0L
        Some(RetentionLimit) => 1L
        Some(ExecutionLimit) => 2L
        Some(TransferLimit) => 3L
        Some(AttemptLimit) => 4L
        Some(HoldingLimit) => 5L
        Some(_) => 6L
      }
    1 => assessment.transfer_bytes
    2 => assessment.retained_bytes
    3 => assessment.execution_bytes
    4 => limits.retained_bytes
    5 => usage.held_bytes + usage.reserved_retention_bytes
    6 => limits.execution_bytes
    7 => usage.reserved_execution_bytes
    _ => -3L
  }
}

///|
/// Explicit end comes from the original CapturedDAG's completed task facts,
/// never from a missing handle, transport error or Python scheduling decision.
pub fn reserve_next_sdk_task(
  nonce : Int64,
  compute : Int32,
  current_configuration : Int32,
) -> Int32 {
  guard selected(nonce) is Some(value) &&
    !value.closing &&
    !value.runtime_closing &&
    value.computes.get(compute)
    is Some(
      { closing: false, origin: SourceFree(_, start), host: Some(host), .. } as record,
    ) &&
    stored_compute_original_run(value, record)
    is Some(
      { configuration, outcome: Some(Ok(plan)), restoration, .. } as original,
    ) &&
    value.run_configurations.get(configuration) is Some({ sdk: Some(_), .. }) &&
    value.run_configurations.get(current_configuration) is Some(current) &&
    value.physical_starts.get(start) is Some({ sdk_step: Some(step), .. }) else {
    return -2
  }
  let preflight = if @local_run.local_compute_model_run(host) is None {
    guard compute_publication_preflight(value, compute) is Some((_, preflight)) else {
      return -2
    }
    Some(preflight)
  } else {
    None
  }
  match run_configuration_current(value, current) {
    Ok(_) => ()
    Err(code) => return code
  }
  let code = if restoration is None {
    validate_live_sdk_started_run_current(value, step, plan)
  } else {
    validate_sdk_start_claim(value, step, plan)
  }
  if code != 0 {
    return code
  }
  match preflight {
    Some(preflight) =>
      if !stored_preflight_current(value, preflight, current.account) {
        return -32
      }
    None => {
      let code = portable_compute_task_current(
        value, record, original, current, current_configuration,
      )
      if code != 0 {
        return code
      }
    }
  }
  let run = @local_run.local_compute_run(host)
  let graph = @strategy.captured_dag_graph(run)
  let first = @strategy.captured_compute_first_task(run)
  let count = @strategy.graph_task_count(graph)
  // Every task handle remains borrowed until its Result children close. The
  // original physical workspace selection bounds this retained inventory.
  if count < first || count - first > value.workspace_slots {
    return -4
  }
  if @strategy.next_captured_task(run) is Some(_) {
    return reserve_managed_task(nonce, compute, current_configuration)
  }
  for task in first..<count {
    if !@strategy.captured_task_completed(run, task) {
      return -33
    }
  }
  0
}
