///|
/// Installed in-process Local materialization authority. This immutable policy
/// is not an allocation, a debit, or a global/concurrent-Run memory claim. Each
/// Run retains its own ledger and must admit its complete original inventory.
struct ClientLocalResourcePolicy {
  retained_bytes : Int64
  execution_bytes : Int64
  dispatch_planning_work : Int32
  graph_work : Int32
  relation_wire_bytes : Int32
}

///|
let local_materialization_policy : ClientLocalResourcePolicy = {
  retained_bytes: 536870912L,
  execution_bytes: 536870912L,
  dispatch_planning_work: 100000,
  graph_work: @publication_host.client_standard_program_preparation_limits().max_graph_work,
  relation_wire_bytes: 1000000,
}

///|
pub fn client_local_resource_policy() -> ClientLocalResourcePolicy {
  local_materialization_policy
}

///|
fn client_local_retained_byte_ceiling() -> Int64 {
  local_materialization_policy.retained_bytes
}

///|
fn client_local_execution_byte_ceiling() -> Int64 {
  local_materialization_policy.execution_bytes
}

///|
fn client_local_joint_byte_ceiling() -> Int64 {
  Int64::min(
    client_local_retained_byte_ceiling(),
    client_local_execution_byte_ceiling(),
  )
}

///|
/// A necessary upper bound, never sufficient admission: even an empty-schema
/// materialized row consumes one output value node. The actual joint inventory
/// still funds every cell, name, input, intermediate, metadata and live workspace.
/// This fact does not apply to streaming or independently installed backends.
pub fn client_local_materialized_row_ceiling(
  policy : ClientLocalResourcePolicy,
  retained_bytes~ : Int64? = None,
  execution_bytes~ : Int64? = None,
) -> Int32? {
  guard client_local_preparation_initial_limits(
      policy,
      retained_bytes~,
      execution_bytes~,
    )
    is Some(limits) else {
    return None
  }
  let unit = @execution.execution_capacity_node_bytes()
  if unit <= 0L {
    return None
  }
  // Preserve the retained-row dimension. Execution workspace is independently
  // quoted by the selected constructor; it is not another retained-row cap.
  // This bound selects no capacity and allocates no row storage.
  let rows = limits.retained_bytes / unit
  if rows > 2147483647L {
    None
  } else {
    Some(rows.to_int())
  }
}

///|
/// Initial counters for a selected ordinary materializing-Local preparation.
/// Every graph task/edge insertion pays original graph work before allocation;
/// final Compute requirements are a narrowing of this same original ledger.
/// Compiler phase work counters remain distinct from dispatch planning work.
/// This does not cover Native acquisition, Model, Effect or Content recipes.
pub fn client_local_preparation_initial_limits(
  policy : ClientLocalResourcePolicy,
  retained_bytes~ : Int64? = None,
  execution_bytes~ : Int64? = None,
) -> @resources.LedgerLimits? {
  if !physical_equal(policy, local_materialization_policy) ||
    policy.graph_work < 0 ||
    policy.relation_wire_bytes < 0 {
    return None
  }
  // This DATA selects the SAME initial supplier before Request construction.
  // It is never a late resize or an allowance beside the original Ledger.
  // An explicit smaller ceiling is valid DATA too. The same initial owner
  // must admit its actual controls and each later constructor before use.
  let (retained, execution) = match (retained_bytes, execution_bytes) {
    (None, None) => (policy.retained_bytes, policy.execution_bytes)
    (Some(retained), Some(execution)) => {
      if retained <= 0L || execution <= 0L {
        return None
      }
      (retained, execution)
    }
    _ => return None
  }
  Some({
    planning_work: policy.dispatch_planning_work,
    attempts: policy.graph_work,
    holdings: policy.graph_work,
    transfer_bytes: policy.graph_work.to_int64() *
    policy.relation_wire_bytes.to_int64(),
    retained_bytes: retained,
    execution_bytes: execution,
  })
}

///|
/// The installed Host opens before the operator Run is selected. Check,
/// submission and saved answers grow the same in-process loan with actual
/// demand for larger originals. The original Ledger limits still apply.
/// An explicitly sized physical domain must keep its fixed window.
pub fn client_local_request_window(
  limits : @resources.LedgerLimits,
  concurrent~ : Bool = false,
  physical_domain_bytes~ : Int64? = None,
) -> (Int64, Bool)? {
  guard limits.retained_bytes > 0L &&
    limits.execution_bytes > 0L &&
    @execution.checked_preparation_add_product(
      limits.retained_bytes,
      limits.execution_bytes,
      1L,
    )
    is Some(bytes) else {
    return None
  }
  if physical_domain_bytes is Some(fixed) {
    return if fixed > 0L { Some((fixed, false)) } else { None }
  }
  let ordinary = client_local_resource_policy()
  if concurrent || bytes > ordinary.retained_bytes + ordinary.execution_bytes {
    Some((2L * 1048576L, true))
  } else {
    Some((bytes, false))
  }
}

///|
/// A source-free managed Values run needs planning and its first attempt and
/// output holding on this ledger. Distinguish exhausted admission from a
/// later, input-dependent reservation refusal during execution.
pub fn client_local_values_start_capacity(
  ledger : @resources.Ledger,
) -> Result[Unit, @resources.LedgerIssue] {
  let limits = @resources.ledger_admission_limits(ledger)
  let usage = @resources.ledger_usage(ledger)
  if usage.holdings >= limits.holdings {
    Err(@resources.HoldingLimit)
  } else if usage.reserved_attempts >= limits.attempts - usage.attempts {
    Err(@resources.AttemptLimit)
  } else if usage.planning_work >= limits.planning_work {
    Err(@resources.PlanningLimit)
  } else {
    Ok(())
  }
}

///|
/// Confirmed quota exhaustion has the same terminal meaning whether a
/// reserve reports the original LedgerIssue alone or with its exact quote.
pub fn client_local_capacity_refusal(
  issue : @local_driver.LocalDispatchIssue,
) -> Bool {
  match issue {
    Execution(@strategy.Physical(resource))
    | ExecutionCapacityRefusal(resource, _, _, _) =>
      resource
      is (@resources.PlanningLimit
      | @resources.AttemptLimit
      | @resources.HoldingLimit
      | @resources.TransferLimit
      | @resources.RetentionLimit
      | @resources.ExecutionLimit)
    Configuration(
      @connector.Execution(@execution.Rows(_, AnalyticEnvelope(scope))),
    )
    | Execution(
      @strategy.Compute(
        @connector.Execution(@execution.Rows(_, AnalyticEnvelope(scope))),
      ),
    ) => !(scope is Measurement)
    Configuration(
      @connector.SerializationRowLimit
      | @connector.SerializationByteLimit
      | @connector.ModelRetentionLimit
      | @connector.ModelExecutionLimit,
    )
    | Execution(
      @strategy.Compute(
        @connector.SerializationRowLimit
        | @connector.SerializationByteLimit
        | @connector.ModelRetentionLimit
        | @connector.ModelExecutionLimit,
      ),
    ) => true
    Configuration(
      @connector.Execution(@execution.Rows(_, AggregateArrayItemsLimit(..))),
    )
    | Execution(
      @strategy.Compute(
        @connector.Execution(@execution.Rows(_, AggregateArrayItemsLimit(..))),
      ),
    ) => true
    _ => false
  }
}

///|
// With no installation limit, Compute uses the counter's representation
// bound, just as materializing owners do. Physical backing is reserved separately.
fn client_local_source_free_max_work(selected : Int32?) -> Int32? {
  let work = @execution.materialized_work_limit(selected)
  if work > 0 {
    Some(work)
  } else {
    None
  }
}

///|
/// The default counters bound the representation. Materializing owners fund
/// actual nodes, text, and row storage on their original reservation. An
/// explicit work limit also bounds value admission. Task work stays separate.
fn materialized_local_value_limits(
  original : @execution.ValueLimits,
  max_work~ : Int32? = None,
) -> @execution.ValueLimits {
  {
    ..original,
    max_nodes: 2147483647,
    max_text_bytes: 2147483647,
    max_work: @execution.materialized_work_limit(max_work),
  }
}
