///|
/// Eligibility for the existing Local engine, not a language or DAG limit.
pub fn local_dispatch_rejection(
  installed : LocalDispatchModule,
  task : Int32,
) -> String? {
  if installed.estimate_configuration is Some(configuration) &&
    configuration.eligible.get(task - 1) is Some(false) {
    return Some("policy_ineligible")
  }
  let graph = @strategy.captured_dag_graph(installed.run)
  guard @strategy.graph_task_operation_count(graph, task) is Some(count) else {
    return Some("invalid_task")
  }
  for index in 0..<count {
    let requirement = @strategy.graph_task_operation_at(graph, task, index).unwrap()
    if requirement.disposition is ExecutionCheck(check) {
      match check {
        JoinOutputLimit(_)
        | JoinRowOrder(_)
        | JoinInputValidation(_)
        | JoinIdentity(_) => ()
        GroupExecution(_) =>
          if !@local.local_module_bounded_relation_obligation(
              installed.implementation,
              local_task_slot(installed, task),
              requirement.site.step,
              @local.Group,
            ) {
            return Some("unsupported_execution_obligation")
          }
        AnalyticExecution(_) | AnalyticEnvelope(_) =>
          if !@local.local_module_bounded_relation_obligation(
              installed.implementation,
              local_task_slot(installed, task),
              requirement.site.step,
              @local.Analytic,
            ) {
            return Some("unsupported_execution_obligation")
          }
        PivotExecution(_) =>
          if !@local.local_module_bounded_relation_obligation(
              installed.implementation,
              local_task_slot(installed, task),
              requirement.site.step,
              @local.Pivot,
            ) {
            return Some("unsupported_execution_obligation")
          }
        WindowExecution(_) | WindowMembershipLimit(_) =>
          if !@local.local_module_bounded_relation_obligation(
              installed.implementation,
              local_task_slot(installed, task),
              requirement.site.step,
              @local.RowWindow,
            ) {
            return Some("unsupported_execution_obligation")
          }
        TopKExecution(_) =>
          if !@local.local_module_bounded_relation_obligation(
              installed.implementation,
              local_task_slot(installed, task),
              requirement.site.step,
              @local.TopK,
            ) {
            return Some("unsupported_execution_obligation")
          }
        LagExecution(_) =>
          if !@local.local_module_bounded_relation_obligation(
              installed.implementation,
              local_task_slot(installed, task),
              requirement.site.step,
              @local.Lag,
            ) {
            return Some("unsupported_execution_obligation")
          }
        JsonPickExecution(_) =>
          if !@local.local_module_bounded_relation_obligation(
              installed.implementation,
              local_task_slot(installed, task),
              requirement.site.step,
              @local.JsonPick,
            ) {
            return Some("unsupported_execution_obligation")
          }
        WatermarkExecution(_) =>
          if !@local.local_module_bounded_relation_obligation(
              installed.implementation,
              local_task_slot(installed, task),
              requirement.site.step,
              @local.Watermark,
            ) {
            return Some("unsupported_execution_obligation")
          }
        DedupeTopTie(_) =>
          if !@local.local_module_bounded_relation_obligation(
              installed.implementation,
              local_task_slot(installed, task),
              requirement.site.step,
              @local.Dedupe,
            ) {
            return Some("unsupported_execution_obligation")
          }
        RowAssertion(_) =>
          if !@local.local_module_bounded_relation_obligation(
              installed.implementation,
              local_task_slot(installed, task),
              requirement.site.step,
              @local.Assertion,
            ) {
            return Some("unsupported_execution_obligation")
          }
        ValuesPublication(_) =>
          if !@local.local_module_bounded_values_obligation(
              installed.implementation,
              local_task_slot(installed, task),
              requirement.site.step,
            ) {
            return Some("unsupported_execution_obligation")
          }
        CalendarExecution(_) =>
          if !@local.local_module_bounded_temporal_relation_obligation(
              installed.implementation,
              local_task_slot(installed, task),
              requirement.site.step,
              @local.CalendarSeries,
            ) &&
            !@local.local_module_bounded_temporal_relation_obligation(
              installed.implementation,
              local_task_slot(installed, task),
              requirement.site.step,
              @local.CalendarBucket,
            ) {
            return Some("unsupported_execution_obligation")
          }
        SeriesExecution(_) =>
          if !@local.local_module_bounded_temporal_relation_obligation(
              installed.implementation,
              local_task_slot(installed, task),
              requirement.site.step,
              @local.TimeSeries,
            ) {
            return Some("unsupported_execution_obligation")
          }
        IntervalExecution(_) | IntervalSearch(_) =>
          if !@local.local_module_bounded_temporal_relation_obligation(
              installed.implementation,
              local_task_slot(installed, task),
              requirement.site.step,
              @local.IntervalJoin,
            ) {
            return Some("unsupported_execution_obligation")
          }
        AsOfExecution(_) | AsOfSearch(_) =>
          if !@local.local_module_bounded_temporal_relation_obligation(
              installed.implementation,
              local_task_slot(installed, task),
              requirement.site.step,
              @local.AsOfJoin,
            ) {
            return Some("unsupported_execution_obligation")
          }
        SequenceExecution(_) | SequenceMatch(_) | SequenceLimits(_) =>
          if !@local.local_module_bounded_temporal_relation_obligation(
              installed.implementation,
              local_task_slot(installed, task),
              requirement.site.step,
              @local.SequenceMatch,
            ) {
            return Some("unsupported_execution_obligation")
          }
        SessionExecution(_) | EventEnvelope(_) =>
          if !@local.local_module_bounded_session_relation_obligation(
              installed.implementation,
              local_task_slot(installed, task),
              requirement.site.step,
            ) {
            return Some("unsupported_execution_obligation")
          }
        EventExecution(check) => {
          // The Relation session child admits its role values, converts the
          // clock, and verifies identity uniqueness before emitting records.
          let session_check = match check.rule {
            AdmitEventValues | ValidateEventIdentities | ConvertEventClock =>
              @local.local_module_bounded_session_relation_obligation(
                installed.implementation,
                local_task_slot(installed, task),
                requirement.site.step,
              )
            _ => false
          }
          if !session_check {
            return Some("unsupported_execution_obligation")
          }
        }
        RankingExecution(_) =>
          if !@local.local_module_bounded_ranking_obligation(
              installed.implementation,
              local_task_slot(installed, task),
              requirement.site.step,
            ) {
            return Some("unsupported_execution_obligation")
          }
        NearestExecution(_) =>
          if !@local.local_module_bounded_nearest_obligation(
              installed.implementation,
              local_task_slot(installed, task),
              requirement.site.step,
            ) {
            return Some("unsupported_execution_obligation")
          }
        AppendRows(_) =>
          if !@local.local_module_bounded_append_obligation(
              installed.implementation,
              local_task_slot(installed, task),
              requirement.site.step,
            ) {
            return Some("unsupported_execution_obligation")
          }
        SetRows(_) =>
          if !@local.local_module_bounded_set_obligation(
              installed.implementation,
              local_task_slot(installed, task),
              requirement.site.step,
            ) {
            return Some("unsupported_execution_obligation")
          }
        CrossJoinRows(_) | CrossJoinIdentity(_) =>
          if !@local.local_module_bounded_cross_join_obligation(
              installed.implementation,
              local_task_slot(installed, task),
              requirement.site.step,
            ) {
            return Some("unsupported_execution_obligation")
          }
        ExpansionExecution(_) =>
          if !@local.local_module_bounded_relation_obligation(
              installed.implementation,
              local_task_slot(installed, task),
              requirement.site.step,
              @local.Expansion,
            ) {
            return Some("unsupported_execution_obligation")
          }
        NestExecution(_) | NestItems(_) | NestValues(_) =>
          if !@local.local_module_bounded_nest_obligation(
              installed.implementation,
              local_task_slot(installed, task),
              requirement.site.step,
            ) {
            return Some("unsupported_execution_obligation")
          }
        _ => return Some("unsupported_execution_obligation")
      }
    }
  }
  None
}

///|
/// Every selected append/expansion must carry its exact checked output envelope.
/// A missing or foreign envelope keeps the task out of retained execution.
fn local_task_expansion_output_ceilings(
  run : @strategy.CapturedDAG,
  task : Int32,
) -> Array[(Int32, Int64)]? {
  let graph = @strategy.captured_dag_graph(run)
  guard @strategy.graph_task_operation_count(graph, task) is Some(count) else {
    return None
  }
  let expansion_steps : Array[Int32] = []
  let ceilings : Array[(Int32, Int64)] = []
  for index in 0..<count {
    let requirement = @strategy.graph_task_operation_at(graph, task, index).unwrap()
    if requirement.disposition is ExecutionCheck(AppendRows(check)) {
      let step = requirement.site.step
      if !expansion_steps.contains(step) {
        expansion_steps.push(step)
      }
      if check.rule is EnforceOutputEnvelope(ceiling) {
        let maximum = @policy.ceiling_value(ceiling)
        if maximum < 0L || ceilings.any(entry => entry.0 == step) {
          return None
        }
        ceilings.push((step, maximum))
      }
    }
    if requirement.disposition is ExecutionCheck(ExpansionExecution(check)) {
      let step = requirement.site.step
      match check.rule {
        EmitUnpivotOccurrences | EmitArrayOccurrences =>
          if !expansion_steps.contains(step) {
            expansion_steps.push(step)
          }
        EnforceOutputEnvelope(ceiling) => {
          let maximum = @policy.ceiling_value(ceiling)
          if maximum < 0L || ceilings.any(entry => entry.0 == step) {
            return None
          }
          ceilings.push((step, maximum))
          if !expansion_steps.contains(step) {
            expansion_steps.push(step)
          }
        }
      }
    }
  }
  for step in expansion_steps {
    if !ceilings.any(entry => entry.0 == step) {
      return None
    }
  }
  Some(ceilings)
}

///|
/// Bind the exact checked operation restrictions to the same generated task.
/// This reuses its existing step-indexed expansion restriction carrier.
fn local_task_constrain_expansion(
  run : @strategy.CapturedDAG,
  task : Int32,
  sequence : @execution.GeneratedSequence,
) -> @execution.GeneratedSequence? {
  guard local_task_expansion_output_ceilings(run, task) is Some(ceilings) else {
    return None
  }
  let mut constrained = sequence
  for (step, ceiling) in ceilings {
    constrained = match
      @execution.constrain_generated_expansion_output(
        constrained, step, ceiling,
      ) {
      Ok(value) => value
      Err(_) => return None
    }
  }
  Some(constrained)
}

///|
/// Session envelopes bind to their exact checked operation, not a final
/// projection that could discard rows after the private output was built.
fn local_task_session_output_ceilings(
  run : @strategy.CapturedDAG,
  task : Int32,
) -> Array[(Int32, Int64)]? {
  let graph = @strategy.captured_dag_graph(run)
  guard @strategy.graph_task_operation_count(graph, task) is Some(count) else {
    return None
  }
  let ceilings : Array[(Int32, Int64)] = []
  for index in 0..<count {
    let requirement = @strategy.graph_task_operation_at(graph, task, index).unwrap()
    if requirement.disposition is ExecutionCheck(EventEnvelope(check)) {
      let maximum = @policy.ceiling_value(check.ceiling)
      let step = requirement.site.step
      if maximum < 0L || ceilings.any(entry => entry.0 == step) {
        return None
      }
      ceilings.push((step, maximum))
    }
  }
  Some(ceilings)
}

///|
/// Read the two exact traversal envelopes from the existing captured owner.
/// Duplicate resource obligations do not create independent execution limits.
fn local_task_constrain_traversal(
  run : @strategy.CapturedDAG,
  task : Int32,
  sequence : @execution.GeneratedSequence,
) -> @execution.GeneratedSequence? {
  let graph = @strategy.captured_dag_graph(run)
  guard @strategy.graph_task_operation_count(graph, task) is Some(count) else {
    return None
  }
  let mut constrained = sequence
  for index in 0..<count {
    let requirement = @strategy.graph_task_operation_at(graph, task, index).unwrap()
    if requirement.disposition is ExecutionCheck(TraversalLimits(check)) {
      constrained = match
        @execution.constrain_generated_traversal(
          constrained,
          requirement.site.step,
          @traversal_limits.traversal_limit_effective_maximum(
            check.limits,
            SearchPaths,
          ),
          @traversal_limits.traversal_limit_effective_maximum(
            check.limits,
            OutputRows,
          ),
        ) {
        Ok(value) => value
        Err(_) => return None
      }
    }
  }
  Some(constrained)
}

///|
/// A row-only retained-output offer requires the file-capable implementation.
/// A Carrier path can instead retain its typed managed generations, including
/// Relation views produced by a formal Bridge. Policy ineligibility is never
/// overridden by that alternative representation.
fn local_dispatch_offer_supported(
  installed : LocalDispatchModule,
  task : Int32,
) -> Bool {
  if installed.estimate_configuration is Some(configuration) &&
    configuration.eligible.get(task - 1) is Some(false) {
    return false
  }
  local_dispatch_rejection(installed, task) is None ||
  (
    @local.local_module_managed_sequence_supported(
      installed.implementation,
      local_task_slot(installed, task),
    ) &&
    (
      installed.output_policy is None ||
      local_dispatch_carrier_path(installed, task)
    )
  )
}

///|
/// The bounded managed route stays selected for every descendant that must
/// consume a managed Carrier or Relation generation from the same path.
/// Checked physical tasks are topologically ordered; index each dependency
/// once, then propagate along predecessors in task order.
fn carrier_path_table_from_edges(
  first : Int32,
  own_carrier : Array[Bool],
  edge_count : Int32,
  edge_at : (Int32) -> (Int32, Int32),
  scans : (Ref[Int32], Ref[Int32])?,
) -> Array[Bool] {
  let count = own_carrier.length()
  let predecessors : Array[Array[Int32]] = Array::makei(count, _ => [])
  for index in 0..<edge_count {
    let (producer, consumer) = edge_at(index)
    if scans is Some((edge_scans, _)) {
      edge_scans.val += 1
    }
    if consumer >= first &&
      consumer < count &&
      producer >= first &&
      producer < consumer {
      predecessors[consumer].push(producer)
    }
  }
  let paths = Array::make(count, false)
  for task in first..<count {
    let mut carrier = own_carrier[task]
    if !carrier {
      for producer in predecessors[task] {
        if scans is Some((_, predecessor_scans)) {
          predecessor_scans.val += 1
        }
        if paths[producer] {
          carrier = true
          break
        }
      }
    }
    paths[task] = carrier
  }
  paths
}

///|
fn local_dispatch_carrier_path_table(
  run : @strategy.CapturedDAG,
  implementation : @local.LocalComputeModule,
) -> Array[Bool] {
  let graph = @strategy.captured_dag_graph(run)
  let first = @strategy.captured_compute_first_task(run)
  let count = @strategy.graph_task_count(graph)
  let own_carrier = Array::make(count, false)
  for task in first..<count {
    let slot = task - first
    own_carrier[task] = @local.local_module_sequence_outputs_carrier(
        implementation, slot,
      ) ||
      @local.local_module_sequence_contains_carrier_step(implementation, slot) ||
      @local.local_module_sequence_has_carrier_input(implementation, slot)
  }
  carrier_path_table_from_edges(
    first,
    own_carrier,
    @strategy.graph_data_count(graph),
    index => {
      let edge = @strategy.graph_data_at(graph, index).unwrap()
      (edge.producer, edge.consumer)
    },
    None,
  )
}

///|
fn local_dispatch_carrier_path(
  installed : LocalDispatchModule,
  task : Int32,
) -> Bool {
  installed.carrier_paths.get(task).unwrap_or(false)
}

///|
fn local_task_sequence_match_ceilings(
  run : @strategy.CapturedDAG,
  task : Int32,
) -> Array[(Int32, Int64, Int64)]? {
  let graph = @strategy.captured_dag_graph(run)
  guard @strategy.graph_task_operation_count(graph, task) is Some(count) else {
    return None
  }
  let ceilings : Array[(Int32, Int64, Int64)] = []
  let required_steps : Array[Int32] = []
  for index in 0..<count {
    guard @strategy.graph_task_operation_at(graph, task, index)
      is Some(requirement) else {
      return None
    }
    if requirement.disposition is ExecutionCheck(check) {
      match check {
        SequenceExecution(_) | SequenceMatch(_) | SequenceLimits(_) =>
          if !required_steps.contains(requirement.site.step) {
            required_steps.push(requirement.site.step)
          }
        _ => ()
      }
    }
    if requirement.disposition is ExecutionCheck(SequenceLimits(check)) {
      let matches = @sequence_limits.effective_maximum(
        check.limits,
        MatchesPerKey,
      )
      let output = @sequence_limits.effective_maximum(check.limits, OutputRows)
      if matches < 0L ||
        output < 0L ||
        ceilings.any(entry => entry.0 == requirement.site.step) {
        return None
      }
      ceilings.push((requirement.site.step, matches, output))
    }
  }
  for step in required_steps {
    if !ceilings.any(entry => entry.0 == step) {
      return None
    }
  }
  Some(ceilings)
}

///|
fn local_task_interval_search_ceilings(
  run : @strategy.CapturedDAG,
  task : Int32,
) -> Array[(Int32, Int64)]? {
  guard @strategy.captured_task_interval_search_count(run, task) is Some(count) else {
    return None
  }
  let ceilings = []
  for index in 0..<count {
    guard @strategy.captured_task_interval_search_at(run, task, index)
      is Some(ceiling) else {
      return None
    }
    ceilings.push(ceiling)
  }
  Some(ceilings)
}

///|
fn local_task_asof_search_ceilings(
  run : @strategy.CapturedDAG,
  task : Int32,
) -> Array[(Int32, Int64)]? {
  guard @strategy.captured_task_asof_search_count(run, task) is Some(count) else {
    return None
  }
  let ceilings = []
  for index in 0..<count {
    guard @strategy.captured_task_asof_search_at(run, task, index)
      is Some(ceiling) else {
      return None
    }
    ceilings.push(ceiling)
  }
  Some(ceilings)
}

///|
fn local_task_join_output_ceilings(
  run : @strategy.CapturedDAG,
  task : Int32,
) -> Array[(Int32, Int64)]? {
  guard @strategy.captured_task_join_output_count(run, task) is Some(count) else {
    return None
  }
  let ceilings = []
  for index in 0..<count {
    guard @strategy.captured_task_join_output_at(run, task, index)
      is Some(ceiling) else {
      return None
    }
    ceilings.push(ceiling)
  }
  Some(ceilings)
}

///|
fn local_task_aggregate_output_ceilings(
  run : @strategy.CapturedDAG,
  task : Int32,
) -> Array[@connector.AggregateOutputCeiling]? {
  guard @strategy.captured_task_aggregate_output_count(run, task) is Some(count) else {
    return None
  }
  let ceilings = []
  for index in 0..<count {
    guard @strategy.captured_task_aggregate_output_at(run, task, index)
      is Some(ceiling) else {
      return None
    }
    ceilings.push(ceiling)
  }
  Some(ceilings)
}

///|
fn local_task_analytic_envelopes(
  run : @strategy.CapturedDAG,
  task : Int32,
) -> Array[@connector.AnalyticEnvelope]? {
  guard @strategy.captured_task_analytic_envelope_count(run, task)
    is Some(count) else {
    return None
  }
  let envelopes = []
  for index in 0..<count {
    guard @strategy.captured_task_analytic_envelope_at(run, task, index)
      is Some(envelope) else {
      return None
    }
    envelopes.push(envelope)
  }
  Some(envelopes)
}

///|
/// Project the checked Calendar output policy at the same original pipeline
/// occurrence. The conservative capacity bound and actual output quota differ.
fn local_task_constrain_calendar(
  run : @strategy.CapturedDAG,
  task : Int32,
  sequence : @execution.GeneratedSequence,
) -> @execution.GeneratedSequence? {
  let graph = @strategy.captured_dag_graph(run)
  guard @strategy.graph_task_operation_count(graph, task) is Some(count) else {
    return None
  }
  let mut constrained = sequence
  for index in 0..<count {
    let requirement = @strategy.graph_task_operation_at(graph, task, index).unwrap()
    if requirement.disposition is ExecutionCheck(CalendarExecution(check)) &&
      check.rule == EnforceCalendarOutputEnvelope {
      guard @lower.sequence_step(
          @execution.generated_prepared_sequence(sequence),
          requirement.site.step,
        )
        is Some(@lower.CalendarStep(calendar)) &&
        @lower.calendar_matches_occurrence(
          calendar,
          check.site.pipeline,
          requirement.site.step,
          check.operation,
        ) else {
        return None
      }
      constrained = match
        @execution.constrain_generated_calendar_output(
          constrained,
          requirement.site.step,
          @policy.ceiling_value(check.ceiling),
        ) {
        Ok(value) => value
        Err(_) => return None
      }
    }
  }
  Some(constrained)
}
