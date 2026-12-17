///|
/// Connector-free adaptive planning over an immutable implementation installation.
/// Statistics affect estimates only; the driver retains dispatch and input checks.
struct AdaptiveDispatch[E] {
  driver : DispatchDriver
  registry : @connector.CapabilityRegistry
  output_rows_per_mille : Array[Int32?]
  limits : @strategy.SearchLimits
  estimate_work : Int32
  fixed_registration : Bool
  implementations : @connector.CapabilityImplementations[
    (Unit, Int32, TaskEstimateQuantities) -> Result[
      Array[@strategy.TaskOffer],
      E,
    ],
  ]
  mut seen : (Int32, Int32, @resources.LedgerUsage)?
  mut pending_choice : @strategy.StrategyChoiceSet?
  mut failure : AdaptiveEstimateIssue[E]?
}

///|
pub(all) enum AdaptiveEstimateIssue[E] {
  InvalidConfiguration
  NoStrategy
  ForeignSelection
  EstimateOverflow
  Resources(@resources.LedgerIssue)
  Search(@strategy.SearchIssue)
  Implementation(E)
}

///|
/// Managed preparation compares the exact ready candidates rather than
/// refreshing the legacy whole-graph materialization offers.
pub fn[T] adaptive_managed_strategy_estimate(
  choice : @connector.ManagedFixedComputeChoice[T],
  registry : @connector.CapabilityRegistry,
  local_registration : @connector.CapabilityRegistration,
  resource_peaks? : @cost.TaskResourcePeaks,
) -> @strategy.ManagedStrategyEstimate? {
  let (position, estimated_fastest) = match
    @connector.managed_fixed_compute_choice_reason(choice) {
    @cost.EstimatedFastest(position, _) => (position, true)
    @cost.HostPreferred(position) => (position, false)
    _ => return None
  }
  let exclusions : Array[@strategy.ManagedStrategyExclusion] = []
  for index = 0; ; index = index + 1 {
    guard @connector.capability_registration_at(registry, index) is Some(entry) else {
      break
    }
    if !physical_equal(entry, local_registration) {
      let capability = @connector.capability_description(entry)
      exclusions.push({
        registration: capability.name,
        reason: if capability.fixed_compute {
          FixedRegistration
        } else {
          Unsupported
        },
      })
    }
  }
  Some({ position, estimated_fastest, resource_peaks, exclusions, })
}

///|
pub fn[E] open_adaptive_dispatch(
  driver : DispatchDriver,
  registry : @connector.CapabilityRegistry,
  implementations : @connector.CapabilityImplementations[
    (Unit, Int32, TaskEstimateQuantities) -> Result[
      Array[@strategy.TaskOffer],
      E,
    ],
  ],
  output_rows_per_mille : Array[Int32?],
  limits : @strategy.SearchLimits,
  estimate_work : Int32,
  fixed_registration~ : Bool = false,
) -> Result[AdaptiveDispatch[E], AdaptiveEstimateIssue[E]] {
  let run = driver.owner.run
  let first = @strategy.captured_compute_first_task(run)
  if dispatch_driver_pending(driver) ||
    limits.max_work < 0 ||
    limits.max_offers < 0 ||
    limits.max_strategies < 1 ||
    limits.max_revisions < 1 ||
    estimate_work < 0 ||
    estimate_work > limits.max_work ||
    output_rows_per_mille.length() > limits.max_work ||
    output_rows_per_mille.length() !=
    @strategy.graph_task_count(@strategy.captured_dag_graph(run)) - first {
    return Err(InvalidConfiguration)
  }
  let compute_count = output_rows_per_mille.length()
  if first > limits.max_work - compute_count {
    return Err(InvalidConfiguration)
  }
  let task_count = first + compute_count
  guard @connector.capability_implementation_registrations(
      implementations,
      limits.max_work - task_count,
    )
    is Some(registrations) else {
    return Err(InvalidConfiguration)
  }
  match
    @resources.charge_planning(
      @strategy.captured_dag_ledger(run),
      task_count + registrations.length(),
    ) {
    Err(issue) => return Err(Resources(issue))
    Ok(_) => ()
  }
  for registration in registrations {
    if !@connector.capability_registration_matches(registration, registry) ||
      !@connector.capability_registration_available(registration) {
      return Err(ForeignSelection)
    }
  }
  for fraction in output_rows_per_mille {
    if fraction is Some(value) && (value < 0 || value > 1000) {
      return Err(InvalidConfiguration)
    }
  }
  match @strategy.configure_strategy_search(run, limits) {
    Err(issue) => return Err(Search(issue))
    Ok(_) => ()
  }
  Ok({
    driver,
    registry,
    implementations,
    output_rows_per_mille: output_rows_per_mille.copy(),
    limits,
    estimate_work,
    fixed_registration,
    seen: None,
    pending_choice: None,
    failure: None,
  })
}

///|
/// A failed refresh stays failed: retrying preparation cannot silently dispatch
/// the previously selected strategy or spend planning work again in a loop.
pub fn[E] refresh_adaptive_dispatch(
  policy : AdaptiveDispatch[E],
) -> Result[Unit, AdaptiveEstimateIssue[E]] {
  let run = policy.driver.owner.run
  if policy.failure is Some(issue) {
    return Err(issue)
  }
  // An external policy decision is outstanding. A routine refresh must not
  // replace it with the offline default while its response is in flight.
  if policy.pending_choice is Some(_) {
    return Ok(())
  }
  guard @strategy.next_captured_task(run) is Some(next) &&
    next >= @strategy.captured_compute_first_task(run) else {
    return Ok(())
  }
  let usage = @resources.ledger_usage(@strategy.captured_dag_ledger(run))
  let key = (
    next,
    @strategy.captured_dag_generation(run),
    { ..usage, planning_work: 0, },
  )
  if policy.seen == Some(key) {
    return Ok(())
  }
  let result = match rebuild_adaptive_dispatch(policy) {
    Err(issue) => Err(issue)
    Ok(choices) => {
      let position = if policy.fixed_registration &&
        @strategy.strategy_choice_count(choices) == 1 {
        @strategy.strategy_choice_assessment(choices, 0).map(assessment => {
          assessment.position
        })
      } else {
        None
      }
      match @strategy.commit_strategy_choice(choices, position) {
        Ok(Selected(_)) => Ok(())
        Ok(_) => Err(NoStrategy)
        Err(issue) => Err(Search(issue))
      }
    }
  }
  policy.seen = Some(key)
  if result is Err(issue) {
    policy.failure = Some(issue)
    // Failure cannot be bypassed by starting a ticket prepared outside this
    // policy. Existing completions and cleanup obligations remain owned.
    stop_dispatch_driver(policy.driver)
  }
  result
}

///|
/// Construct a bounded candidate set for a policy service at a planning
/// boundary. The Host may perform I/O while this owner-bound set is pending;
/// no task can dispatch until an explicit choice is committed.
pub fn[E] prepare_adaptive_policy_choice(
  policy : AdaptiveDispatch[E],
) -> Result[@strategy.StrategyChoiceSet?, AdaptiveEstimateIssue[E]] {
  if policy.failure is Some(issue) {
    return Err(issue)
  }
  if policy.pending_choice is Some(choices) {
    return Ok(Some(choices))
  }
  let run = policy.driver.owner.run
  guard @strategy.next_captured_task(run) is Some(next) &&
    next >= @strategy.captured_compute_first_task(run) else {
    return Ok(None)
  }
  let usage = @resources.ledger_usage(@strategy.captured_dag_ledger(run))
  let key = (
    next,
    @strategy.captured_dag_generation(run),
    { ..usage, planning_work: 0, },
  )
  if policy.seen == Some(key) {
    return Ok(None)
  }
  match rebuild_adaptive_dispatch(policy) {
    Ok(choices) => {
      policy.seen = Some(key)
      policy.pending_choice = Some(choices)
      Ok(Some(choices))
    }
    Err(issue) => {
      policy.seen = Some(key)
      policy.failure = Some(issue)
      stop_dispatch_driver(policy.driver)
      Err(issue)
    }
  }
}

///|
/// Accept only a current feasible candidate from the pending set. `None` is
/// an explicit decision to use the offline default after a policy failure.
pub fn[E] commit_adaptive_policy_choice(
  policy : AdaptiveDispatch[E],
  position : Int32?,
) -> Result[Unit, AdaptiveEstimateIssue[E]] {
  commit_adaptive_choice(policy, position)
}

///|
pub fn[E] prepare_adaptive_policy_request(
  policy : AdaptiveDispatch[E],
  request_id : String,
  run_identity : String,
  authority : String,
  deadline_ms : Int64,
  now_ms : Int64,
) -> Result[@strategy.PolicyRequest, AdaptiveEstimateIssue[E]] {
  guard policy.pending_choice is Some(choices) else {
    return Err(InvalidConfiguration)
  }
  @strategy.prepare_strategy_policy_request(
    choices, request_id, run_identity, authority, deadline_ms, now_ms,
  ).map_err(issue => Search(issue))
}

///|
pub fn[E] adaptive_policy_candidates(
  policy : AdaptiveDispatch[E],
) -> @strategy.PolicyCandidateSet? {
  policy.pending_choice.bind(choices => {
    @strategy.strategy_policy_candidates(choices)
  })
}

///|
pub fn[E] adaptive_offline_policy_position(
  policy : AdaptiveDispatch[E],
) -> Result[Int32?, AdaptiveEstimateIssue[E]] {
  guard policy.pending_choice is Some(choices) else {
    return Err(InvalidConfiguration)
  }
  @strategy.strategy_offline_policy_position(choices).map_err(issue => {
    Search(issue)
  })
}

///|
pub fn[E] validate_adaptive_policy_request(
  policy : AdaptiveDispatch[E],
  request : @strategy.PolicyRequest,
  now_ms : Int64,
) -> Result[Unit, AdaptiveEstimateIssue[E]] {
  if policy.failure is Some(issue) {
    return Err(issue)
  }
  guard policy.pending_choice is Some(choices) else {
    return Err(InvalidConfiguration)
  }
  @strategy.validate_strategy_policy_request(choices, request, now_ms).map_err(issue => {
    Search(issue)
  })
}

///|
/// Exact search counts for the currently pending choice. These counts describe
/// planner metadata, not process memory or an allocator peak.
pub fn[E] adaptive_policy_search_diagnostics(
  policy : AdaptiveDispatch[E],
) -> @strategy.StrategySearchDiagnostics? {
  policy.pending_choice.bind(choices => {
    Some(@strategy.strategy_search_diagnostics(choices))
  })
}

///|
pub fn[E] commit_adaptive_policy_decision(
  policy : AdaptiveDispatch[E],
  request : @strategy.PolicyRequest,
  response : @strategy.PolicyResponse,
  now_ms : Int64,
) -> Result[Unit, AdaptiveEstimateIssue[E]] {
  if policy.failure is Some(issue) {
    return Err(issue)
  }
  guard policy.pending_choice is Some(choices) else {
    return Err(InvalidConfiguration)
  }
  finish_adaptive_policy_choice(
    policy,
    @strategy.commit_strategy_policy_decision(
      choices, request, response, now_ms,
    ),
  )
}

///|
/// The Host must authenticate the response peer before supplying its policy
/// identity. A decoded proposal still passes the exact pending-choice commit.
pub fn[E] commit_adaptive_policy_response_json(
  policy : AdaptiveDispatch[E],
  request : @strategy.PolicyRequest,
  body : String,
  authenticated_policy_id : String,
  now_ms : Int64,
) -> Result[Unit, AdaptiveEstimateIssue[E]] {
  let response = match
    @strategy.admit_placement_policy_response_json(
      body, request, authenticated_policy_id,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Search(issue))
  }
  commit_adaptive_policy_decision(policy, request, response, now_ms)
}

///|
fn[E] commit_adaptive_choice(
  policy : AdaptiveDispatch[E],
  position : Int32?,
) -> Result[Unit, AdaptiveEstimateIssue[E]] {
  if policy.failure is Some(issue) {
    return Err(issue)
  }
  guard policy.pending_choice is Some(choices) else {
    return Err(InvalidConfiguration)
  }
  finish_adaptive_policy_choice(
    policy,
    @strategy.commit_strategy_choice(choices, position),
  )
}

///|
fn[E] finish_adaptive_policy_choice(
  policy : AdaptiveDispatch[E],
  decision : Result[@strategy.StrategyDecision, @strategy.SearchIssue],
) -> Result[Unit, AdaptiveEstimateIssue[E]] {
  match decision {
    Ok(Selected(_)) => {
      policy.pending_choice = None
      Ok(())
    }
    Ok(_) => {
      policy.pending_choice = None
      policy.failure = Some(NoStrategy)
      stop_dispatch_driver(policy.driver)
      Err(NoStrategy)
    }
    Err(InvalidPreference) => Err(Search(InvalidPreference))
    Err(issue) => {
      policy.pending_choice = None
      policy.failure = Some(Search(issue))
      stop_dispatch_driver(policy.driver)
      Err(Search(issue))
    }
  }
}

///|
fn[E] rebuild_adaptive_dispatch(
  policy : AdaptiveDispatch[E],
) -> Result[@strategy.StrategyChoiceSet, AdaptiveEstimateIssue[E]] {
  let run = policy.driver.owner.run
  let graph = @strategy.captured_dag_graph(run)
  let count = @strategy.graph_task_count(graph)
  let first = @strategy.captured_compute_first_task(run)
  let edges = @strategy.graph_data_count(graph)
  if count > policy.limits.max_work || edges > policy.limits.max_work - count {
    return Err(InvalidConfiguration)
  }
  match
    @resources.charge_planning(
      @strategy.captured_dag_ledger(run),
      count + edges,
    ) {
    Err(issue) => return Err(Resources(issue))
    Ok(_) => ()
  }
  match
    @resources.charge_planning(
      @strategy.captured_dag_ledger(run),
      policy.estimate_work,
    ) {
    Err(issue) => return Err(Resources(issue))
    Ok(_) => ()
  }
  let parents : Array[Array[Int32]] = Array::makei(count, _ => [])
  for i in 0..<edges {
    let edge = @strategy.graph_data_at(graph, i).unwrap()
    parents[edge.consumer].push(edge.producer)
  }
  let captured_inputs = Array::makei(first, task => {
    @strategy.captured_execution_input_statistics(run, task).map(input => {
      (input.rows.to_int64(), input.canonical_wire_bytes.to_int64())
    })
  })
  let rows : Array[Int64?] = Array::make(count, None)
  for task, input in captured_inputs {
    rows[task] = input.map(value => value.0)
  }
  let offers = []
  for task in first..<count {
    let output_fraction = policy.output_rows_per_mille[task - first]
    let joins = @strategy.captured_task_join_output_count(run, task).unwrap()
    let quantities = match
      adaptive_task_input_quantities(
        parents[task],
        rows,
        captured_inputs,
        joins,
      ) {
      Ok(value) => value
      Err(issue) => return Err(issue)
    }
    rows[task] = if parents[task].is_empty() {
      // Zero input rows do not prove zero output from an intrinsic Values
      // task. Only its actual completion supplies that row count.
      None
    } else {
      match
        (
          if joins > 0 {
            quantities.pairs
          } else {
            quantities.rows
          },
          output_fraction,
        ) {
        (Some(value), Some(fraction)) => {
          let f = fraction.to_int64()
          Some(value / 1000L * f + (value % 1000L * f + 999L) / 1000L)
        }
        _ => None
      }
    }
    if @strategy.captured_task_target(run, task) is Some(target) &&
      @strategy.captured_task_output(run, task, target) is Some(output) {
      rows[task] = Some(@execution.completed_row_count(output).to_int64())
    }
    if @strategy.captured_task_completed(run, task) {
      continue
    }
    match
      collect_installed_task_offers(
        policy.driver,
        policy.implementations,
        (),
        task,
        quantities,
        policy.limits.max_work,
        policy.limits.max_offers - offers.length(),
      ) {
      Ok(proposed) =>
        for offer in proposed {
          offers.push(offer)
        }
      Err(Implementation(issue)) => return Err(Implementation(issue))
      Err(OfferLimit) => return Err(Search(OfferLimit))
      Err(InvalidLimits) => return Err(InvalidConfiguration)
      Err(Unavailable) | Err(ForeignOffer) => return Err(ForeignSelection)
    }
  }
  match
    @strategy.prepare_bounded_strategy_choices(run, offers, policy.registry) {
    Ok(choices) => Ok(choices)
    Err(issue) => Err(Search(issue))
  }
}

///|
fn[E] adaptive_task_input_quantities(
  producers : Array[Int32],
  rows : Array[Int64?],
  captured : Array[(Int64, Int64)?],
  joins : Int32,
) -> Result[TaskEstimateQuantities, AdaptiveEstimateIssue[E]] {
  let input_rows = match
    sum_dispatch_quantities(producers.map(task => rows[task])) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  // Downstream output wire sizes stay unknown without an observed producer.
  let input_bytes = match
    sum_dispatch_quantities(
      producers.map(task => {
        captured.get(task).bind(input => input).map(value => value.1)
      }),
    ) {
    Ok(value) => value
    Err(issue) => return Err(issue)
  }
  let pairs = if joins == 0 {
    Ok(Some(0L))
  } else if joins == 1 && producers.length() == 2 {
    dispatch_pair_quantity(rows[producers[0]], rows[producers[1]])
  } else {
    Ok(None)
  }
  pairs.map(value => {
    rows: input_rows,
    wire_bytes: input_bytes,
    pairs: value,
  })
}

///|
fn[E] sum_dispatch_quantities(
  values : Array[Int64?],
) -> Result[Int64?, AdaptiveEstimateIssue[E]] {
  let mut total = 0L
  let mut unknown = false
  for value in values {
    match value {
      None => unknown = true
      Some(value) => {
        if value > 9223372036854775807L - total {
          return Err(EstimateOverflow)
        }
        total += value
      }
    }
  }
  Ok(if unknown { None } else { Some(total) })
}

///|
/// Potential pairs are an estimate basis, never an output-cardinality proof.
fn[E] dispatch_pair_quantity(
  left : Int64?,
  right : Int64?,
) -> Result[Int64?, AdaptiveEstimateIssue[E]] {
  match (left, right) {
    (Some(0L), _) | (_, Some(0L)) => Ok(Some(0L))
    (Some(left), Some(right)) => {
      if left > 9223372036854775807L / right {
        return Err(EstimateOverflow)
      }
      Ok(Some(left * right))
    }
    _ => Ok(None)
  }
}
