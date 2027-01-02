///|
priv struct ManagedInferRelationPrefix {
  prefix : @execution.GeneratedSequence
  boundary : Int32
  children : Array[LocalRelationStepProvider]
}

///|
priv enum ManagedProviderStartExtension {
  Numeric(
    (
      @execution.GeneratedSequence,
      Array[ManagedProviderInput],
      Int32,
      Int32,
      @execution.SequenceExecutionLimits,
      @execution.NumericAggregateExecution?,
    ) -> Result[ManagedProviderExecution, @connector.FixedComputeIssue],
  )
}

///|
type ManagedRelationCapacity = (
  @execution.GeneratedSequence,
  @execution.SequenceExecutionLimits,
  @execution.FixedInputGuardMeasureLimits,
  Int32?,
) -> @execution.ExecutionCapacity?

///|
/// Bounds for each checked receiving occurrence, in operand order. A repeated
/// producer contributes to each slot that reads it.
pub struct ManagedInputRowBounds {
  ports : ArrayView[Int32]
  total : Int32
}

///|
pub enum ManagedProviderQuoteInput {
  UnobservedInput
  ReceivedRelationRows(ManagedInputRowBounds)
  ReceivedCarrier(@carrier_runtime.ProducerView)
}

///|
fn ManagedProviderQuoteInput::relation_rows(
  self : ManagedProviderQuoteInput,
) -> ManagedInputRowBounds? {
  match self {
    ReceivedRelationRows(rows) => Some(rows)
    _ => None
  }
}

///|
fn managed_input_row_bounds(ports : Array[Int32]) -> ManagedInputRowBounds? {
  let mut total = 0
  for rows in ports {
    if rows < 0 || rows > 2147483647 - total {
      return None
    }
    total += rows
  }
  Some({ ports: ports[:], total, })
}

///|
priv enum ManagedProviderCapacity {
  FixedCapacity((@execution.GeneratedSequence) -> @execution.ExecutionCapacity?)
  BoundedFamilyCapacity(
    (@execution.GeneratedSequence) -> @execution.ExecutionCapacity?,
    (
      @execution.GeneratedSequence,
      @execution.SequenceExecutionLimits,
      @execution.FixedInputGuardMeasureLimits,
      ManagedProviderQuoteInput,
    ) -> @execution.ExecutionCapacity?,
  )
  RelationCapacity(
    @execution.SequenceExecutionLimits,
    @execution.FixedInputGuardMeasureLimits,
    ManagedRelationCapacity,
  )
}

///|
/// One family execution selected before runtime data access. The common Local
/// driver owns selection and lifecycle; the provider owns only typed bounded
/// kernel progress for the exact prepared sequence.
struct ManagedProvider {
  accepts : (@execution.GeneratedSequence) -> Bool
  capacity : ManagedProviderCapacity
  start : (
    @execution.GeneratedSequence,
    Array[ManagedProviderInput],
    Int32,
    Int32,
    @execution.SequenceExecutionLimits,
  ) -> Result[ManagedProviderExecution, @connector.FixedComputeIssue]
  // Borrow only the selected provider family's original Task controls.
  start_extension : ManagedProviderStartExtension?
  // A trusted Model family can delegate its exact pre-boundary Relation
  // segment to the same bounded Local owner. This is not an acceptance Bool.
  infer_relation_prefix : ManagedInferRelationPrefix?
  relation_children : Array[LocalRelationStepProvider]
}

///|
/// One exact ordered input to a family provider. Carrier values remain
/// read-only views bound to their producer occurrence; they are not coerced
/// into Relation rows or family storage handles.
pub enum ManagedProviderInput {
  RelationInput(@execution.ProducerRead)
  SuppliedRelationInput(@execution.SuppliedRelationRead)
  CarrierInput(@carrier_runtime.ProducerView)
}

///|
pub fn managed_provider_relation_input(
  value : @execution.ProducerRead,
) -> ManagedProviderInput {
  RelationInput(value)
}

///|
pub fn managed_provider_supplied_relation_input(
  value : @execution.SuppliedRelationRead,
) -> ManagedProviderInput {
  SuppliedRelationInput(value)
}

///|
pub fn managed_provider_trusted_relation(
  input : ManagedProviderInput,
) -> @execution.TrustedOutputInput? {
  match input {
    RelationInput(read) => Some(@execution.trusted_output_relation_input(read))
    SuppliedRelationInput(read) =>
      Some(@execution.trusted_output_supplied_relation_input(read))
    CarrierInput(_) => None
  }
}

///|
fn managed_bounded_provider_failure(
  step : Int32,
  cause : @execution.BoundedProviderFailure,
) -> @connector.FixedComputeIssue {
  @connector.Execution(@execution.BoundedProvider(step, cause))
}

///|
pub fn managed_provider_carrier_input(
  value : @carrier_runtime.ProducerView,
) -> ManagedProviderInput {
  CarrierInput(value)
}

///|
struct ManagedProviderExecution {
  advance : (Int32) -> Result[ManagedProviderPoll, @connector.FixedComputeIssue]
  cancel : () -> Bool
  stopped : () -> Bool
  // True confirms that cleanup is complete. False keeps cleanup pending.
  cleanup : () -> Result[Bool, @connector.FixedComputeIssue]
  mut reported_work : Result[Int64, ManagedProviderWorkIssue]
  mut operation_work : Ref[Int64]?
  mut child_work_issue : () -> ManagedProviderWorkIssue?
  mut retained_completion : (() -> Bool)?
  mut cleanup_continuation : (() -> Int64)?
}

///|
/// A diagnostic accounting failure, not permission to bill or resume Compute.
#derive(Eq, Debug)
pub(all) enum ManagedProviderWorkIssue {
  InvalidReport
  CounterOverflow
}

///|
pub enum ManagedProviderPoll {
  Continue(progress~ : Int64, work~ : Int64)
  AwaitIo(progress~ : Int64, work~ : Int64)
  Waiting(progress~ : Int64, work~ : Int64)
  Settling(Int32, progress~ : Int64, work~ : Int64)
  Complete(@execution.CompletedOutput, progress~ : Int64, work~ : Int64)
  CarrierComplete(@carrier_runtime.Material, progress~ : Int64, work~ : Int64)
  Failed(@connector.FixedComputeIssue, progress~ : Int64, work~ : Int64)
  Stopped(progress~ : Int64, work~ : Int64)
}

///|
pub fn managed_provider_carrier_complete(
  material : @carrier_runtime.Material,
  progress : Int64,
  work : Int64,
) -> ManagedProviderPoll {
  CarrierComplete(material, progress~, work~)
}

///|
pub fn managed_provider_continue(
  progress : Int64,
  work : Int64,
) -> ManagedProviderPoll {
  Continue(progress~, work~)
}

///|
/// Physical readiness belongs to the same installed operation's wake port.
pub fn managed_provider_await_io(
  progress : Int64,
  work : Int64,
) -> ManagedProviderPoll {
  AwaitIo(progress~, work~)
}

///|
/// No Compute is ready until the existing Host supplies current authority.
/// This may report work already completed, but never invents progress.
pub fn managed_provider_waiting(
  progress : Int64,
  work : Int64,
) -> ManagedProviderPoll {
  Waiting(progress~, work~)
}

///|
/// The same Model slot remains paused until its Store custody is acknowledged.
pub fn managed_provider_settling(
  slot : Int32,
  progress : Int64,
  work : Int64,
) -> ManagedProviderPoll {
  Settling(slot, progress~, work~)
}

///|
pub fn managed_provider_complete(
  output : @execution.CompletedOutput,
  progress : Int64,
  work : Int64,
) -> ManagedProviderPoll {
  Complete(output, progress~, work~)
}

///|
pub fn managed_provider_failed(
  issue : @connector.FixedComputeIssue,
  progress : Int64,
  work : Int64,
) -> ManagedProviderPoll {
  Failed(issue, progress~, work~)
}

///|
pub fn managed_provider_stopped_poll(
  progress : Int64,
  work : Int64,
) -> ManagedProviderPoll {
  Stopped(progress~, work~)
}

///|
/// Bind a provider that consumes the common ordered Relation/Carrier input
/// set. Family code still owns all semantic interpretation and kernel work.
pub fn managed_provider_with_inputs(
  accepts : (@execution.GeneratedSequence) -> Bool,
  capacity : (@execution.GeneratedSequence) -> @execution.ExecutionCapacity?,
  start : (
    @execution.GeneratedSequence,
    Array[ManagedProviderInput],
    Int32,
    Int32,
    @execution.SequenceExecutionLimits,
  ) -> Result[ManagedProviderExecution, @connector.FixedComputeIssue],
) -> ManagedProvider {
  managed_provider_input_ports(accepts, FixedCapacity(capacity), start)
}

///|
/// Bind the installed family's actual Relation recipe and original physical
/// ceiling. A fixed provider has no estimate for a smaller receiving shape.
pub fn managed_provider_with_priced_relation_inputs(
  accepts : (@execution.GeneratedSequence) -> Bool,
  capacity : (@execution.GeneratedSequence) -> @execution.ExecutionCapacity?,
  start : (
    @execution.GeneratedSequence,
    Array[ManagedProviderInput],
    Int32,
    Int32,
    @execution.SequenceExecutionLimits,
  ) -> Result[ManagedProviderExecution, @connector.FixedComputeIssue],
  quote : (
    @execution.GeneratedSequence,
    @execution.SequenceExecutionLimits,
    @execution.FixedInputGuardMeasureLimits,
    ManagedInputRowBounds?,
  ) -> @execution.ExecutionCapacity?,
) -> ManagedProvider {
  managed_provider_with_priced_inputs(accepts, capacity, start, (
    sequence,
    execution,
    measurement,
    input,
  ) => {
    if input is ReceivedCarrier(_) {
      return None
    }
    quote(sequence, execution, measurement, input.relation_rows())
  })
}

///|
pub fn managed_provider_with_priced_inputs(
  accepts : (@execution.GeneratedSequence) -> Bool,
  capacity : (@execution.GeneratedSequence) -> @execution.ExecutionCapacity?,
  start : (
    @execution.GeneratedSequence,
    Array[ManagedProviderInput],
    Int32,
    Int32,
    @execution.SequenceExecutionLimits,
  ) -> Result[ManagedProviderExecution, @connector.FixedComputeIssue],
  quote : (
    @execution.GeneratedSequence,
    @execution.SequenceExecutionLimits,
    @execution.FixedInputGuardMeasureLimits,
    ManagedProviderQuoteInput,
  ) -> @execution.ExecutionCapacity?,
) -> ManagedProvider {
  managed_provider_input_ports(
    accepts,
    BoundedFamilyCapacity(capacity, quote),
    start,
  )
}

///|
fn managed_provider_input_ports(
  accepts : (@execution.GeneratedSequence) -> Bool,
  capacity : ManagedProviderCapacity,
  start : (
    @execution.GeneratedSequence,
    Array[ManagedProviderInput],
    Int32,
    Int32,
    @execution.SequenceExecutionLimits,
  ) -> Result[ManagedProviderExecution, @connector.FixedComputeIssue],
) -> ManagedProvider {
  {
    accepts,
    capacity,
    start,
    start_extension: None,
    infer_relation_prefix: None,
    relation_children: [],
  }
}

///|
/// A provider whose kernel runs selected common numeric reductions. The
/// driver passes the task-owned callbacks; without them the provider starts
/// as if the task had no numeric reduction slots.
pub fn managed_provider_with_numeric(
  accepts : (@execution.GeneratedSequence) -> Bool,
  capacity : (@execution.GeneratedSequence) -> @execution.ExecutionCapacity?,
  start : (
    @execution.GeneratedSequence,
    Array[ManagedProviderInput],
    Int32,
    Int32,
    @execution.SequenceExecutionLimits,
    @execution.NumericAggregateExecution?,
  ) -> Result[ManagedProviderExecution, @connector.FixedComputeIssue],
) -> ManagedProvider {
  managed_provider_numeric_ports(accepts, FixedCapacity(capacity), start)
}

///|
fn managed_provider_numeric_ports(
  accepts : (@execution.GeneratedSequence) -> Bool,
  capacity : ManagedProviderCapacity,
  start : (
    @execution.GeneratedSequence,
    Array[ManagedProviderInput],
    Int32,
    Int32,
    @execution.SequenceExecutionLimits,
    @execution.NumericAggregateExecution?,
  ) -> Result[ManagedProviderExecution, @connector.FixedComputeIssue],
) -> ManagedProvider {
  {
    accepts,
    capacity,
    start: (sequence, inputs, rows, bytes, execution) => {
      start(sequence, inputs, rows, bytes, execution, None)
    },
    start_extension: Some(Numeric(start)),
    infer_relation_prefix: None,
    relation_children: [],
  }
}

///|
/// Retain the bounded Local input recipe actually used by a trusted Model
/// family. Eligibility still checks the accepted whole sequence, its exact
/// Infer boundary and the original generated prefix under this recipe.
/// This supplies neither Model authority nor a resource/cleanup admission.
pub fn managed_provider_with_infer_relation_prefix(
  provider : ManagedProvider,
  prefix : @execution.GeneratedSequence,
  boundary_step : Int32,
  execution : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
) -> ManagedProvider {
  {
    ..provider,
    infer_relation_prefix: Some({
      prefix,
      boundary: boundary_step,
      children: if original_infer_prefix_intervals(prefix, boundary_step) {
        prepare_relation_children(prefix, execution, measurement, [])
        .to_option()
        .bind(value => value)
        .unwrap_or([])
      } else {
        []
      },
    }),
  }
}

///|
fn original_infer_prefix_intervals(
  prefix : @execution.GeneratedSequence,
  boundary : Int32,
) -> Bool {
  if boundary <= 0 ||
    @execution.generated_sequence_step_count(prefix) != boundary {
    return false
  }
  for index in 0..<boundary {
    if @execution.generated_sequence_step_index_at(prefix, index) != Some(index) {
      return false
    }
  }
  true
}

///|
pub fn managed_provider_execution(
  advance : (Int32) -> Result[ManagedProviderPoll, @connector.FixedComputeIssue],
  cancel : () -> Bool,
  stopped : () -> Bool,
  cleanup : () -> Result[Bool, @connector.FixedComputeIssue],
) -> ManagedProviderExecution {
  {
    advance,
    cancel,
    stopped,
    cleanup,
    reported_work: Ok(0L),
    operation_work: None,
    child_work_issue: fn() { None },
    retained_completion: None,
    cleanup_continuation: None,
  }
}

///|
pub fn managed_provider_accepts(
  provider : ManagedProvider,
  sequence : @execution.GeneratedSequence,
) -> Bool {
  (provider.accepts)(sequence)
}

///|
/// Internal composition binding, without changing the public constructor's
/// four-callback function type or creating another accounting owner.
fn managed_provider_execution_with_child_work_issue(
  advance : (Int32) -> Result[ManagedProviderPoll, @connector.FixedComputeIssue],
  cancel : () -> Bool,
  stopped : () -> Bool,
  cleanup : () -> Result[Bool, @connector.FixedComputeIssue],
  child_work_issue : () -> ManagedProviderWorkIssue?,
) -> ManagedProviderExecution {
  let owner = managed_provider_execution(advance, cancel, stopped, cleanup)
  owner.child_work_issue = child_work_issue
  owner
}

///|
pub fn managed_provider_capacity(
  provider : ManagedProvider,
  sequence : @execution.GeneratedSequence,
) -> @execution.ExecutionCapacity? {
  match provider.capacity {
    FixedCapacity(capacity) | BoundedFamilyCapacity(capacity, _) =>
      capacity(sequence)
    RelationCapacity(execution, measurement, quote) =>
      quote(sequence, execution, measurement, None)
  }
}

///|
fn managed_provider_has_relation_quote(provider : ManagedProvider) -> Bool {
  match provider.capacity {
    RelationCapacity(_, _, _) | BoundedFamilyCapacity(_) => true
    FixedCapacity(_) => false
  }
}

///|
/// The same checked family constructor's Relation recipe for these actual
/// execution/measurement bounds. No missing or unsupported recipe is inferred
/// from an operation name. Its output holding stays fully prepaid by the old
/// family capacity, and neither resource dimension may exceed that ceiling.
pub fn managed_provider_bounded_relation_capacity(
  provider : ManagedProvider,
  sequence : @execution.GeneratedSequence,
  execution : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
) -> @execution.ExecutionCapacity? {
  if managed_provider_accepts(provider, sequence) {
    managed_provider_relation_quote(
      provider,
      sequence,
      execution,
      measurement,
      observed_output=false,
    )
  } else {
    None
  }
}

///|
fn managed_provider_relation_quote(
  provider : ManagedProvider,
  sequence : @execution.GeneratedSequence,
  execution : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
  observed_output~ : Bool,
  received_rows~ : ManagedInputRowBounds? = None,
) -> @execution.ExecutionCapacity? {
  let input = match received_rows {
    Some(rows) => ReceivedRelationRows(rows)
    None => UnobservedInput
  }
  managed_provider_input_quote(
    provider, sequence, execution, measurement, observed_output, input,
  )
}

///|
fn managed_provider_input_quote(
  provider : ManagedProvider,
  sequence : @execution.GeneratedSequence,
  execution : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
  observed_output : Bool,
  input : ManagedProviderQuoteInput,
) -> @execution.ExecutionCapacity? {
  guard provider.capacity is BoundedFamilyCapacity(capacity, quote) else {
    return match provider.capacity {
      RelationCapacity(_, _, quote) =>
        if input is ReceivedCarrier(_) {
          None
        } else {
          quote(
            sequence,
            execution,
            measurement,
            input.relation_rows().map(rows => rows.total),
          )
        }
      FixedCapacity(_) | BoundedFamilyCapacity(_) => None
    }
  }
  guard capacity(sequence) is Some(original) &&
    quote(sequence, execution, measurement, input) is Some(selected) &&
    selected.retained_bytes <= original.retained_bytes else {
    return None
  }
  // Without a proof of the delivered rows, keep the original holding.
  // The recipe already includes its retained output beside private workspace.
  let retained = if observed_output {
    selected.retained_bytes
  } else {
    original.retained_bytes
  }
  guard @execution.checked_preparation_add_product(
      selected.execution_bytes,
      retained - selected.retained_bytes,
      1L,
    )
    is Some(execution_bytes) &&
    execution_bytes <= original.execution_bytes else {
    return None
  }
  @execution.execution_capacity(retained, execution_bytes)
}

///|
/// Select only a fixed constructor's actual bounded quote. Existing injected
/// providers, unsupported shapes and old two-argument callers retain their
/// original complete capacity and conservative lifecycle.
pub fn managed_provider_capacity_for_execution(
  provider : ManagedProvider,
  sequence : @execution.GeneratedSequence,
  execution : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
) -> @execution.ExecutionCapacity? {
  match
    managed_provider_bounded_relation_capacity(
      provider, sequence, execution, measurement,
    ) {
    Some(value) => Some(value)
    None => managed_provider_capacity(provider, sequence)
  }
}

///|
// Callers already hold the selected provider for this original interval.
fn selected_managed_provider_capacity(
  provider : ManagedProvider,
  sequence : @execution.GeneratedSequence,
  execution : @execution.SequenceExecutionLimits,
  measurement : @execution.FixedInputGuardMeasureLimits,
) -> @execution.ExecutionCapacity? {
  match
    managed_provider_relation_quote(
      provider,
      sequence,
      execution,
      measurement,
      observed_output=false,
    ) {
    Some(value) => Some(value)
    None => managed_provider_capacity(provider, sequence)
  }
}

///|
pub fn start_managed_provider_with_execution(
  provider : ManagedProvider,
  sequence : @execution.GeneratedSequence,
  inputs : Array[@execution.ProducerRead],
  max_rows : Int32,
  max_value_bytes : Int32,
  execution : @execution.SequenceExecutionLimits,
) -> Result[ManagedProviderExecution, @connector.FixedComputeIssue] {
  start_managed_provider_with_inputs_and_execution(
    provider,
    sequence,
    inputs.map(input => RelationInput(input)),
    max_rows,
    max_value_bytes,
    execution,
  )
}

///|
pub fn start_managed_provider_with_inputs_and_execution(
  provider : ManagedProvider,
  sequence : @execution.GeneratedSequence,
  inputs : Array[ManagedProviderInput],
  max_rows : Int32,
  max_value_bytes : Int32,
  execution : @execution.SequenceExecutionLimits,
  numeric~ : @execution.NumericAggregateExecution? = None,
) -> Result[ManagedProviderExecution, @connector.FixedComputeIssue] {
  let execution = {
    ..execution,
    rows: {
      ..execution.rows,
      output_values: @execution.generated_prepaid_output_values(
        sequence,
        execution.rows.output_values,
      ),
    },
  }
  match provider.start_extension {
    Some(Numeric(start)) =>
      start(sequence, inputs, max_rows, max_value_bytes, execution, numeric)
    None =>
      (provider.start)(sequence, inputs, max_rows, max_value_bytes, execution)
  }
}

///|
/// Whether the provider runs selected common numeric reductions itself.
pub fn managed_provider_runs_numeric(provider : ManagedProvider) -> Bool {
  provider.start_extension is Some(Numeric(_))
}

///|
pub fn advance_managed_provider(
  execution : ManagedProviderExecution,
  quantum : Int32,
) -> Result[ManagedProviderPoll, @connector.FixedComputeIssue] {
  let result = (execution.advance)(quantum)
  if result is Ok(poll) {
    let (progress, work) = match poll {
      Continue(progress~, work~)
      | AwaitIo(progress~, work~)
      | Waiting(progress~, work~)
      | Settling(_, progress~, work~)
      | Complete(_, progress~, work~)
      | CarrierComplete(_, progress~, work~)
      | Failed(_, progress~, work~)
      | Stopped(progress~, work~) => (progress, work)
    }
    if execution.reported_work is Ok(total) {
      if progress < 0L ||
        work < 0L ||
        work > quantum.to_int64() ||
        (poll is Continue(..) && work == 0L) {
        execution.reported_work = Err(InvalidReport)
      } else if total > 9223372036854775807L - work {
        execution.reported_work = Err(CounterOverflow)
      } else {
        execution.reported_work = Ok(total + work)
      }
    }
  }
  // A composition must not turn an invalid child's unaccountable work into a
  // smaller normal parent total. Latch the fault before cleanup drops children.
  if execution.reported_work is Ok(_) &&
    (execution.child_work_issue)() is Some(issue) {
    execution.reported_work = Err(issue)
  }
  if execution.reported_work is Err(_) {
    // Accounting cannot authorize more Compute. Keep the same owner able to
    // poll its physical stop and retry cleanup even after this sticky fault.
    cancel_managed_provider(execution) |> ignore
  }
  result
}

///|
/// Sum of this owner's validated per-poll deltas, including terminal and
/// stop-only work. Reads and cleanup do not add work. Available after cleanup;
/// an overflow/invalid report remains an error, never a saturated normal total.
pub fn managed_provider_cumulative_work(
  execution : ManagedProviderExecution,
) -> Result[Int64, ManagedProviderWorkIssue] {
  execution.reported_work
}

///|
/// The existing snapshot draws from the operation that produced its output.
/// An ordinary provider has one work counter. A Relation chain records the
/// last operation separately while the same provider reports every delta.
pub fn managed_provider_snapshot_remaining_work(
  execution : ManagedProviderExecution,
  limit : Int32,
) -> Int64? {
  guard execution.reported_work is Ok(total) else { return None }
  let used = execution.operation_work.map(work => work.val).unwrap_or(total)
  if used < 0L || used > limit.to_int64() {
    None
  } else {
    Some(limit.to_int64() - used)
  }
}

///|
/// Charge a validated handoff delta to the SAME provider accounting owner.
/// Stage cursors validate cumulative reports before calling this function;
/// reading totals, cleanup and physical file release never synthesize work.
pub fn managed_provider_record_handoff_work(
  execution : ManagedProviderExecution,
  work : Int64,
) -> Result[Unit, ManagedProviderWorkIssue] {
  match execution.reported_work {
    Err(issue) => Err(issue)
    Ok(total) => {
      if work < 0L {
        execution.reported_work = Err(InvalidReport)
      } else if total > 9223372036854775807L - work {
        execution.reported_work = Err(CounterOverflow)
      } else {
        execution.reported_work = Ok(total + work)
      }
      match execution.reported_work {
        Ok(_) => Ok(())
        Err(issue) => {
          cancel_managed_provider(execution) |> ignore
          Err(issue)
        }
      }
    }
  }
}

///|
pub fn cancel_managed_provider(execution : ManagedProviderExecution) -> Bool {
  (execution.cancel)()
}

///|
pub fn managed_provider_stopped(execution : ManagedProviderExecution) -> Bool {
  (execution.stopped)()
}

///|
/// Retry provider-owned cleanup. True confirms complete reclamation; false
/// preserves cleanup custody for a later retry.
pub fn cleanup_managed_provider(
  execution : ManagedProviderExecution,
) -> Result[Bool, @connector.FixedComputeIssue] {
  (execution.cleanup)()
}

///|
/// Observe a stopped provider's actual finite private reclamation cursor.
/// Absent, active or externally blocked owners cannot authorize continuation.
pub fn managed_provider_cleanup_continuation(
  execution : ManagedProviderExecution,
) -> Int64 {
  if !managed_provider_stopped(execution) {
    return -1L
  }
  execution.cleanup_continuation.map(observe => observe()).unwrap_or(-1L)
}

///|
/// The same provider may separately retain a completed output and all physical
/// cleanup duties after its enclosing Local task no longer needs scratch.
/// This observation is not provider reclamation, output release or a stop ACK.
/// The original four-callback constructor and its cleanup meaning are unchanged.
pub fn managed_provider_execution_with_retained_completion(
  advance : (Int32) -> Result[ManagedProviderPoll, @connector.FixedComputeIssue],
  cancel : () -> Bool,
  stopped : () -> Bool,
  cleanup : () -> Result[Bool, @connector.FixedComputeIssue],
  retained_completion : () -> Bool,
) -> ManagedProviderExecution {
  let owner = managed_provider_execution(advance, cancel, stopped, cleanup)
  owner.retained_completion = Some(retained_completion)
  owner
}

///|
/// Observe only the installed provider's distinct completed-scratch handoff.
/// A true value leaves its SAME cleanup handle and output obligations live.
pub fn managed_provider_retained_completion(
  execution : ManagedProviderExecution,
) -> Bool {
  (execution.stopped)() &&
  execution.retained_completion.map(check => check()).unwrap_or(false)
}

///|
/// A fixed constructor may expose its stopped private reclamation cursor on
/// the SAME execution. This is neither a cleanup ACK nor a new work owner.
pub fn managed_provider_execution_with_cleanup_continuation(
  advance : (Int32) -> Result[ManagedProviderPoll, @connector.FixedComputeIssue],
  cancel : () -> Bool,
  stopped : () -> Bool,
  cleanup : () -> Result[Bool, @connector.FixedComputeIssue],
  continuation : () -> Int64,
) -> ManagedProviderExecution {
  let owner = managed_provider_execution(advance, cancel, stopped, cleanup)
  owner.cleanup_continuation = Some(continuation)
  owner
}
