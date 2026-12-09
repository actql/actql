///|
fn join_family_step(step : @pipeline.CheckedStep) -> Bool {
  match step.operation {
    @pipeline.Join(..)
    | @pipeline.CrossJoin(..)
    | @pipeline.IntervalJoin(..)
    | @pipeline.AsOfJoin(..) => true
    _ => false
  }
}

///|
fn derive_join_limits(
  prepared : @stage_results.PreparedLocalSource,
  derived : RowCapacityResult,
  max_work : Int32,
  metadata : @wire.Limits,
  selected_policy : @policy.Policy,
) -> Result[RowCapacityResult, CapacityStageIssue] {
  if max_work < 0 ||
    metadata.max_bytes < 0 ||
    metadata.max_nodes < 0 ||
    metadata.max_depth < 0 {
    return Err(InvalidLimits)
  }
  let mut remaining = max_work
  let mut bytes = 0
  let mut nodes = 0
  fn spend(amount : Int32) -> Bool {
    if amount < 0 || amount > remaining {
      false
    } else {
      remaining -= amount
      true
    }
  }
  let materials = derived.materials.copy()
  let wiring = @stage_results.local_source_wiring(prepared)
  let relation_ceiling = @policy.ceiling(
    selected_policy, "max_relation_output_rows",
  )
  let temporal_ceiling = if relation_ceiling is None {
    @policy.ceiling(selected_policy, "max_temporal_output_rows")
  } else {
    relation_ceiling
  }
  for stage in 0..<materials.length() {
    if !spend(1) {
      return Err(BudgetExceeded)
    }
    let port = @stage_results.wiring_stage_at(wiring, stage).unwrap()
    let orders = @results.checked_producer_orders(
      @results.ports_orders(@stage_results.stage_port_publications(port)),
    )
    let pipeline = @pipeline.contextual_orders_pipeline(
      @pipeline.contextual_closure_at(orders, 0).unwrap(),
    )
    let material = materials[stage]
    let covered : Map[Int32, Bool] = Map([])
    if !spend(material.consumers.length()) {
      return Err(BudgetExceeded)
    }
    for consumer in material.consumers {
      if consumer is @capacity.Join(step~, ..) {
        covered[step] = true
      }
    }
    let relational : Array[(Int32, @host.ResolvedLimitRequest)] = []
    let temporal : Array[(Int32, @host.ResolvedLimitRequest)] = []
    for index in 0..<@pipeline.step_count(pipeline) {
      if !spend(1) {
        return Err(BudgetExceeded)
      }
      let step = @pipeline.step_at(pipeline, index).unwrap()
      if !join_family_step(step) || covered.contains(index) {
        continue
      }
      let candidates : Array[@wire.ProgramProofClaim] = []
      for bound in derived.applications[stage] {
        if !spend(1) {
          return Err(BudgetExceeded)
        }
        if @step_bounds.checked_step(bound) == index &&
          physical_equal(@step_bounds.checked_pipeline(bound), pipeline) {
          candidates.push(@step_bounds.checked_proof(bound))
        }
      }
      let uses_temporal_envelope = step.operation is @pipeline.IntervalJoin(..) ||
        step.operation is @pipeline.AsOfJoin(..)
      if !uses_temporal_envelope &&
        relation_ceiling is None &&
        candidates.is_empty() {
        // The actual-row executor prices each output before adding it. Keep
        // unknown output evidence unknown rather than installing a Host count.
        continue
      }
      let subject = "join:checked-step:" + index.to_string() + ":output"
      if !spend(subject.length()) {
        return Err(BudgetExceeded)
      }
      let request : @host.ResolvedLimitRequest = { subject, candidates, }
      if uses_temporal_envelope {
        temporal.push((index, request))
      } else {
        relational.push((index, request))
      }
    }
    if relational.is_empty() && temporal.is_empty() {
      continue
    }
    let consumers = material.consumers.copy()
    let mut sources = material.sources
    for
      (pending, ceiling) in [
        (relational, relation_ceiling),
        (temporal, temporal_ceiling),
      ] {
      if pending.is_empty() {
        continue
      }
      let requests = pending.map(pair => pair.1)
      let limits : @host.ResolvedLimitLimits = {
        max_work: remaining,
        max_bytes: metadata.max_bytes - bytes,
        max_nodes: metadata.max_nodes - nodes,
        max_depth: metadata.max_depth,
      }
      let issued = if ceiling is Some(ceiling) {
        @host.extend_resolved_limits(
          sources,
          ceiling,
          requests,
          @wire.EngineAtomic,
          limits,
        )
      } else {
        @host.extend_program_resolved_limits(
          sources,
          requests,
          @wire.EngineAtomic,
          limits,
        )
      }
      let extended = match issued {
        Ok(value) => value
        Err(issue) => return Err(ResolvedJoinLimits(stage, issue))
      }
      let usage = @host.resolved_limit_usage(extended)
      if !spend(usage.0) ||
        usage.1 > metadata.max_bytes - bytes ||
        usage.2 > metadata.max_nodes - nodes {
        return Err(BudgetExceeded)
      }
      bytes += usage.1
      nodes += usage.2
      sources = @host.resolved_limit_sources(extended)
      for request in 0..<pending.length() {
        guard @host.resolved_limit_index(extended, request) is Some(index) else {
          return Err(BudgetExceeded)
        }
        consumers.push(@capacity.Join(step=pending[request].0, output=index))
      }
    }
    materials[stage] = { sources, consumers, }
  }
  Ok({
    ..derived,
    materials,
    work: derived.work + max_work - remaining,
    bytes: derived.bytes + bytes,
    nodes: derived.nodes + nodes,
  })
}
