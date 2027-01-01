///|
/// Owned internal composition of generated, checked fragments. This is not a
/// Program permission token or an entry for externally supplied AoA JSON.
struct GeneratedSequence {
  contracts : RegisteredRelationContracts
  sequence : @lower.PreparedSequence
  selected_steps : Array[Int32]?
  selected_prefix_end : Int32?
  completion_scope : GeneratedCompletionScope
  prepaid_output_nodes : Int32?
  contexts : Array[FragmentRuntimeContext]
  retained_ids : Array[String]
  join_ceilings : Array[(Int32, Int64)]
  expansion_ceilings : Array[(Int32, Int64)]
  session_output_ceilings : Array[(Int32, Int64)]
  calendar_output_ceilings : Array[(Int32, Int64)]
  traversal_ceilings : Array[(Int32, Int64, Int64)]
  interval_search_ceilings : Array[(Int32, Int64)]
  asof_search_ceilings : Array[(Int32, Int64)]
  sequence_match_ceilings : Array[(Int32, Int64, Int64)]
  aggregate_outputs : Array[SelectedAggregateOutput]
  analytic_envelopes : Array[SelectedAnalyticEnvelope]
  nest_item_ceilings : Array[(Int32, Int64)]
  nest_grouped_byte_ceilings : Array[(Int32, Int64)]
  nest_attached_byte_ceilings : Array[(Int32, Int64)]
  query_time : @publication.QueryEvaluationTime?
  numeric : NumericAggregateExecution?
  working : WorkspaceGrowth?
}

///|
/// Immutable quantities, never counters shared between invocations.
/// In a Relation chain, max_work admits new Compute/handoff, not mandatory
/// physical stop. Diagnostic total work includes stop deltas and can exceed it.
pub(all) struct SequenceExecutionLimits {
  rows : SequenceRunLimits
  max_work : Int32
  max_frames : Int32
}

///|
fn selected_join_ceiling_at(
  ceilings : Array[(Int32, Int64)],
  step : Int32,
) -> (Int32, Int64)? {
  let mut selected : Int64? = None
  for (candidate, maximum) in ceilings {
    if candidate == step {
      selected = Some(
        match selected {
          Some(prior) => Int64::min(prior, maximum)
          None => maximum
        },
      )
    }
  }
  selected.map(maximum => (step, maximum))
}

///|
pub fn prepare_generated_sequence(
  contracts : RegisteredRelationContracts,
  sequence : @lower.PreparedSequence,
  contexts : Array[FragmentRuntimeContext],
  retained_ids : Array[String],
  max_work : Int32,
  max_entries : Int32,
) -> Result[GeneratedSequence, SequenceRunIssue] {
  if max_work < 0 || max_entries < 0 {
    return Err(InvalidLimits)
  }
  let control = { remaining: max_work, max_frames: 0, }
  let workspace = row_workspace(max_entries)
  match
    prepare_wiring(
      @lower.sequence_owner(sequence),
      retained_ids,
      control,
      workspace,
    ) {
    Ok(_) => ()
    Err(issue) => return Err(Wiring(issue))
  }
  // Wiring requires a fresh workspace; its retained allocation remains charged
  // while the owned containers and context preflight are allocated afterward.
  if !reserve_slots(workspace, contexts.length()) ||
    !reserve_slots(workspace, retained_ids.length()) ||
    !spend_control(control, contexts.length()) ||
    !spend_control(control, retained_ids.length()) {
    return Err(InputLimit)
  }
  let contexts = contexts.copy()
  let retained_ids = retained_ids.copy()
  match
    attach_fragment_budgets(
      contracts,
      sequence,
      contexts,
      Map([]),
      control,
      workspace,
    ) {
    Ok(_) =>
      Ok({
        contracts,
        sequence,
        selected_steps: None,
        selected_prefix_end: None,
        completion_scope: AuthoredSequence,
        prepaid_output_nodes: None,
        contexts,
        retained_ids,
        join_ceilings: [],
        expansion_ceilings: [],
        session_output_ceilings: [],
        calendar_output_ceilings: [],
        traversal_ceilings: [],
        interval_search_ceilings: [],
        asof_search_ceilings: [],
        sequence_match_ceilings: [],
        aggregate_outputs: [],
        analytic_envelopes: [],
        nest_item_ceilings: [],
        nest_grouped_byte_ceilings: [],
        nest_attached_byte_ceilings: [],
        query_time: None,
        numeric: None,
        working: None,
      })
    Err(issue) => Err(issue)
  }
}

///|
/// There is deliberately no component-mode switch and no separate ordered
/// configuration. Input obligations remain checked by the sole sequence driver.
pub fn execute_generated_sequence(
  generated : GeneratedSequence,
  supplied : Array[CapturedRows],
  limits : SequenceExecutionLimits,
  produced~ : Array[BoundProducerInput] = [],
) -> Result[CompletedSequence, SequenceRunIssue] {
  if generated.selected_steps is Some(_) ||
    generated.selected_prefix_end is Some(_) ||
    !generated.sequence_match_ceilings.is_empty() ||
    !generated.session_output_ceilings.is_empty() ||
    !generated.calendar_output_ceilings.is_empty() ||
    !generated.traversal_ceilings.is_empty() {
    return Err(InputSet)
  }
  evaluate_sequence_components(
    generated.contracts,
    generated.sequence,
    supplied,
    generated.retained_ids,
    limits.rows,
    { remaining: limits.max_work, max_frames: limits.max_frames, },
    produced~,
    fragments=Some(generated.contexts),
    join_ceilings=generated.join_ceilings,
    expansion_ceilings=generated.expansion_ceilings,
    interval_search_ceilings=generated.interval_search_ceilings,
    asof_search_ceilings=generated.asof_search_ceilings,
    aggregate_outputs=generated.aggregate_outputs,
    analytic_envelopes=generated.analytic_envelopes,
    nest_item_ceilings=generated.nest_item_ceilings,
    nest_grouped_byte_ceilings=generated.nest_grouped_byte_ceilings,
    nest_attached_byte_ceilings=generated.nest_attached_byte_ceilings,
    numeric=generated.numeric,
  )
}

///|
/// Narrow one exact nest array occurrence. Repeated selection cannot weaken
/// an authored guard or an earlier selected ceiling.
pub fn constrain_generated_nest_items(
  generated : GeneratedSequence,
  step : Int32,
  maximum : Int64,
) -> Result[GeneratedSequence, SequenceRunIssue] {
  if maximum < 0L {
    return Err(InvalidLimits)
  }
  guard @lower.sequence_step(generated.sequence, step)
    is Some(@lower.NestStep(kernel)) else {
    return Err(InputSet)
  }
  if @lower.nest_kernel_item_limit(kernel) is Some(authored) &&
    maximum > authored {
    return Err(InputSet)
  }
  let ceilings = generated.nest_item_ceilings.copy()
  for index, (prior_step, prior) in ceilings {
    if prior_step == step {
      ceilings[index] = (step, Int64::min(prior, maximum))
      return Ok({ ..generated, nest_item_ceilings: ceilings, })
    }
  }
  ceilings.push((step, maximum))
  Ok({ ..generated, nest_item_ceilings: ceilings, })
}

///|
/// Attach one attempt-local numeric executor without changing checked meaning,
/// input ownership, selected ceilings, or any other execution constraint.
pub fn bind_generated_numeric_execution(
  generated : GeneratedSequence,
  numeric : NumericAggregateExecution,
) -> GeneratedSequence {
  { ..generated, numeric: Some(numeric), }
}

///|
/// Bind independently scoped Host ceilings to one bounded matcher occurrence.
/// A later binding can only narrow the earlier limits. Synchronous sequence
/// execution cannot consume this bounded-provider configuration.
pub fn constrain_generated_sequence_match_limits(
  generated : GeneratedSequence,
  step : Int32,
  matches_per_key : Int64,
  output_rows : Int64,
) -> Result[GeneratedSequence, SequenceRunIssue] {
  if matches_per_key < 0L || output_rows < 0L {
    return Err(InvalidLimits)
  }
  guard @lower.sequence_step(generated.sequence, step)
    is Some(@lower.SequenceMatchStep(_)) else {
    return Err(InputSet)
  }
  let ceilings = generated.sequence_match_ceilings.copy()
  for index, (prior_step, prior_matches, prior_output) in ceilings {
    if prior_step == step {
      ceilings[index] = (
        step,
        Int64::min(prior_matches, matches_per_key),
        Int64::min(prior_output, output_rows),
      )
      return Ok({ ..generated, sequence_match_ceilings: ceilings, })
    }
  }
  ceilings.push((step, matches_per_key, output_rows))
  Ok({ ..generated, sequence_match_ceilings: ceilings, })
}

///|
pub fn generated_sequence_match_limits(
  generated : GeneratedSequence,
  step : Int32,
) -> (Int64, Int64)? {
  for (candidate, matches, output) in generated.sequence_match_ceilings {
    if candidate == step {
      return Some((matches, output))
    }
  }
  None
}

///|
/// Narrow one join's output only. Input admission, other operations and checked
/// identities are unchanged. Repeated application cannot weaken the ceiling.
pub fn constrain_generated_join_output(
  generated : GeneratedSequence,
  step : Int32,
  ceiling : Int64,
) -> Result[GeneratedSequence, SequenceRunIssue] {
  if ceiling < 0L {
    return Err(InvalidLimits)
  }
  guard @lower.sequence_step(generated.sequence, step) is Some(value) &&
    (
      value is @lower.JoinStep(_) ||
      value is @lower.IntervalJoinStep(_) ||
      value is @lower.AsOfJoinStep(_) ||
      value is @lower.CrossJoinStep(_)
    ) else {
    return Err(InputSet)
  }
  let ceilings = generated.join_ceilings.copy()
  let mut replaced = false
  for index, (prior_step, prior) in ceilings {
    if prior_step == step {
      ceilings[index] = (step, Int64::min(prior, ceiling))
      replaced = true
      break
    }
  }
  if !replaced {
    ceilings.push((step, ceiling))
  }
  Ok({ ..generated, join_ceilings: ceilings, })
}

///|
/// The selected output ceiling for one exact prepared join step. Absence
/// leaves the authored output limit and the enclosing execution limit in
/// force; it is not an implicit zero ceiling.
pub fn generated_join_output_ceiling(
  generated : GeneratedSequence,
  step : Int32,
) -> Int64? {
  selected_step_ceiling(generated.join_ceilings, step)
}

///|
/// Narrow one exact append, unpivot or unnest output to the selected Host policy.
/// Reapplying a ceiling cannot widen a previously selected bound.
pub fn constrain_generated_expansion_output(
  generated : GeneratedSequence,
  step : Int32,
  ceiling : Int64,
) -> Result[GeneratedSequence, SequenceRunIssue] {
  if ceiling < 0L {
    return Err(InvalidLimits)
  }
  guard @lower.sequence_step(generated.sequence, step) is Some(selected) else {
    return Err(InputSet)
  }
  match selected {
    @lower.AppendStep(_) => ()
    @lower.RowStep(kernel) if @lower.kernel_body(kernel)
      is @lower.Unpivot(_, _, _, _) ||
      @lower.kernel_body(kernel) is @lower.Unnest(_, _, _, _, _) => ()
    _ => return Err(InputSet)
  }
  let ceilings = generated.expansion_ceilings.copy()
  for index, (prior_step, prior) in ceilings {
    if prior_step == step {
      ceilings[index] = (step, Int64::min(prior, ceiling))
      return Ok({ ..generated, expansion_ceilings: ceilings, })
    }
  }
  ceilings.push((step, ceiling))
  Ok({ ..generated, expansion_ceilings: ceilings, })
}

///|
/// Bind the selected output quota to one original Calendar occurrence. This
/// does not replace its conservative preparation/capacity upper bound.
pub fn constrain_generated_calendar_output(
  generated : GeneratedSequence,
  step : Int32,
  ceiling : Int64,
) -> Result[GeneratedSequence, SequenceRunIssue] {
  if ceiling < 0L {
    return Err(InvalidLimits)
  }
  guard @lower.sequence_step(generated.sequence, step)
    is Some(@lower.CalendarStep(calendar)) &&
    @lower.calendar_step(calendar) == step else {
    return Err(InputSet)
  }
  let ceilings = generated.calendar_output_ceilings.copy()
  for index, (prior_step, prior) in ceilings {
    if prior_step == step {
      ceilings[index] = (step, Int64::min(prior, ceiling))
      return Ok({ ..generated, calendar_output_ceilings: ceilings, })
    }
  }
  ceilings.push((step, ceiling))
  Ok({ ..generated, calendar_output_ceilings: ceilings, })
}

///|
pub fn generated_calendar_output_ceiling(
  generated : GeneratedSequence,
  step : Int32,
) -> Int64? {
  selected_step_ceiling(generated.calendar_output_ceilings, step)
}

///|
/// Bind one Relation session occurrence to its selected output envelope.
/// The input and intermediate workspace limits remain separate.
pub fn constrain_generated_session_output(
  generated : GeneratedSequence,
  step : Int32,
  ceiling : Int64,
) -> Result[GeneratedSequence, SequenceRunIssue] {
  if ceiling < 0L {
    return Err(InvalidLimits)
  }
  guard @lower.sequence_step(generated.sequence, step)
    is Some(@lower.EventStep(event)) &&
    @lower.node_at(
      @lower.bound_preparation(@lower.sequence_owner(generated.sequence)),
      step,
    ).map(node => @lower.operation(node)) ==
    Some("TEA.window.session_assign") &&
    @carrier.kind(@lower.event_output_carrier(event)) == @carrier.RelationKind else {
    return Err(InputSet)
  }
  let ceilings = generated.session_output_ceilings.copy()
  for index, (prior_step, prior) in ceilings {
    if prior_step == step {
      ceilings[index] = (step, Int64::min(prior, ceiling))
      return Ok({ ..generated, session_output_ceilings: ceilings, })
    }
  }
  ceilings.push((step, ceiling))
  Ok({ ..generated, session_output_ceilings: ceilings, })
}

///|
pub fn generated_session_output_ceiling(
  generated : GeneratedSequence,
  step : Int32,
) -> Int64? {
  selected_step_ceiling(generated.session_output_ceilings, step)
}

///|
/// Bind independent search-path and output-row envelopes to the checked
/// traversal occurrence. Neither quantity is inferred from the other.
pub fn constrain_generated_traversal(
  generated : GeneratedSequence,
  step : Int32,
  paths : Int64,
  rows : Int64,
) -> Result[GeneratedSequence, SequenceRunIssue] {
  if paths < 0L || rows < 0L {
    return Err(InvalidLimits)
  }
  guard @lower.sequence_step(generated.sequence, step)
    is Some(@lower.GraphTraverseStep(_)) else {
    return Err(InputSet)
  }
  let ceilings = generated.traversal_ceilings.copy()
  for index, (prior_step, prior_paths, prior_rows) in ceilings {
    if prior_step == step {
      ceilings[index] = (
        step,
        Int64::min(paths, prior_paths),
        Int64::min(rows, prior_rows),
      )
      return Ok({ ..generated, traversal_ceilings: ceilings, })
    }
  }
  ceilings.push((step, paths, rows))
  Ok({ ..generated, traversal_ceilings: ceilings, })
}

///|
pub fn generated_traversal_ceilings(
  generated : GeneratedSequence,
  step : Int32,
) -> (Int64, Int64)? {
  for (candidate, paths, rows) in generated.traversal_ceilings {
    if candidate == step {
      return Some((paths, rows))
    }
  }
  None
}

///|
fn selected_expansion_row_limit(
  ceilings : Array[(Int32, Int64)],
  step : Int32,
  max_rows : Int32,
) -> Int32 {
  match selected_step_ceiling(ceilings, step) {
    Some(value) if value < max_rows.to_int64() => value.to_int()
    _ => max_rows
  }
}

///|
/// Attach the separately selected ordered pair-visit ceiling for one interval
/// join. This is not inferred from observed input cardinality or output limits.
pub fn constrain_generated_interval_search(
  generated : GeneratedSequence,
  step : Int32,
  ceiling : Int64,
) -> Result[GeneratedSequence, SequenceRunIssue] {
  if ceiling < 0L {
    return Err(InvalidLimits)
  }
  guard @lower.sequence_step(generated.sequence, step)
    is Some(@lower.IntervalJoinStep(_)) else {
    return Err(InputSet)
  }
  let ceilings = generated.interval_search_ceilings.copy()
  let mut replaced = false
  for index, (prior_step, prior) in ceilings {
    if prior_step == step {
      ceilings[index] = (step, Int64::min(prior, ceiling))
      replaced = true
      break
    }
  }
  if !replaced {
    ceilings.push((step, ceiling))
  }
  Ok({ ..generated, interval_search_ceilings: ceilings, })
}

///|
/// The selected semantic search ceiling for one exact prepared interval step.
/// Absence is not a zero bound and must keep execution selection closed.
pub fn generated_interval_search_ceiling(
  generated : GeneratedSequence,
  step : Int32,
) -> Int64? {
  selected_step_ceiling(generated.interval_search_ceilings, step)
}

///|
pub fn constrain_generated_asof_search(
  generated : GeneratedSequence,
  step : Int32,
  ceiling : Int64,
) -> Result[GeneratedSequence, SequenceRunIssue] {
  if ceiling < 0L {
    return Err(InvalidLimits)
  }
  guard @lower.sequence_step(generated.sequence, step)
    is Some(@lower.AsOfJoinStep(_)) else {
    return Err(InputSet)
  }
  let ceilings = generated.asof_search_ceilings.copy()
  for index, (prior_step, prior) in ceilings {
    if prior_step == step {
      ceilings[index] = (step, Int64::min(prior, ceiling))
      return Ok({ ..generated, asof_search_ceilings: ceilings, })
    }
  }
  ceilings.push((step, ceiling))
  Ok({ ..generated, asof_search_ceilings: ceilings, })
}

///|
pub fn generated_asof_search_ceiling(
  generated : GeneratedSequence,
  step : Int32,
) -> Int64? {
  selected_step_ceiling(generated.asof_search_ceilings, step)
}

///|
/// Narrow one exact collection aggregate. A selected limit may strengthen an
/// authored guard but cannot weaken it or apply to another aggregate unit.
pub fn constrain_generated_aggregate_output(
  generated : GeneratedSequence,
  step : Int32,
  aggregate : String,
  unit : AggregateOutputUnit,
  maximum : Int64,
) -> Result[GeneratedSequence, SequenceRunIssue] {
  if maximum < 0L {
    return Err(InvalidLimits)
  }
  guard @lower.sequence_step(generated.sequence, step) is Some(prepared) else {
    return Err(InputSet)
  }
  if prepared is @lower.NestStep(kernel) {
    if aggregate != @lower.nest_kernel_into(kernel) {
      return Err(InputSet)
    }
    let ceilings = match unit {
      ArrayItems => generated.nest_item_ceilings.copy()
      NestGroupedBytes => generated.nest_grouped_byte_ceilings.copy()
      NestAttachedBytes => generated.nest_attached_byte_ceilings.copy()
      StringBytes => return Err(InputSet)
    }
    if unit == ArrayItems &&
      @lower.nest_kernel_item_limit(kernel) is Some(authored) &&
      maximum > authored {
      return Err(InputSet)
    }
    for (prior_step, _) in ceilings {
      if prior_step == step {
        return Err(InputSet)
      }
    }
    ceilings.push((step, maximum))
    return Ok(
      match unit {
        ArrayItems => { ..generated, nest_item_ceilings: ceilings, }
        NestGroupedBytes =>
          { ..generated, nest_grouped_byte_ceilings: ceilings, }
        NestAttachedBytes =>
          { ..generated, nest_attached_byte_ceilings: ceilings, }
        StringBytes => return Err(InputSet)
      },
    )
  }
  guard prepared is @lower.RowStep(kernel) else { return Err(InputSet) }
  let mut matched : @lower.PreparedAggregate? = None
  match @lower.kernel_group(kernel) {
    Some(group) =>
      for index in 0..<@lower.group_aggregate_count(group) {
        let candidate = @lower.group_aggregate_at(group, index).unwrap()
        if @lower.group_aggregate_name(candidate) == aggregate {
          if matched is Some(_) {
            return Err(InputSet)
          }
          matched = Some(candidate)
        }
      }
    None =>
      match @lower.kernel_analytic(kernel) {
        Some(analytic) =>
          for index in 0..<@lower.analytic_call_count(analytic) {
            let call = @lower.analytic_call_at(analytic, index).unwrap()
            if @lower.analytic_call_name(call) == aggregate {
              guard @lower.analytic_call_function(call)
                is @lower.PreparedFrameAggregate(candidate) else {
                return Err(InputSet)
              }
              if matched is Some(_) {
                return Err(InputSet)
              }
              matched = Some(candidate)
            }
          }
        None => return Err(InputSet)
      }
  }
  guard matched is Some(candidate) && aggregate_output_matches(candidate, unit) else {
    return Err(InputSet)
  }
  if authored_aggregate_output_limit(candidate, unit) is Some(authored) &&
    maximum > authored {
    return Err(InputSet)
  }
  for prior in generated.aggregate_outputs {
    if prior.step == step && prior.aggregate == aggregate && prior.unit == unit {
      return Err(InputSet)
    }
  }
  let aggregate_outputs = generated.aggregate_outputs.copy()
  aggregate_outputs.push({ step, aggregate, unit, maximum, })
  Ok({ ..generated, aggregate_outputs, })
}

///|
/// Narrow one exact analytic operation. All scopes remain distinct and none
/// can be substituted by the request's general row or value ceilings.
pub fn constrain_generated_analytic_envelope(
  generated : GeneratedSequence,
  step : Int32,
  input_wire_bytes : Int64,
  output_wire_bytes : Int64,
  partition_wire_bytes : Int64,
  frame_memberships : Int64,
  output_rows : Int64?,
) -> Result[GeneratedSequence, SequenceRunIssue] {
  if step < 0 ||
    input_wire_bytes < 0L ||
    output_wire_bytes < 0L ||
    partition_wire_bytes < 0L ||
    frame_memberships < 0L ||
    (output_rows is Some(rows) && rows < 0L) {
    return Err(InvalidLimits)
  }
  guard @lower.sequence_step(generated.sequence, step)
    is Some(@lower.RowStep(kernel)) &&
    @lower.kernel_analytic(kernel) is Some(_) else {
    return Err(InputSet)
  }
  for prior in generated.analytic_envelopes {
    if prior.step == step {
      return Err(InputSet)
    }
  }
  let analytic_envelopes = generated.analytic_envelopes.copy()
  analytic_envelopes.push({
    step,
    input_wire_bytes,
    output_wire_bytes,
    partition_wire_bytes,
    frame_memberships,
    output_rows,
  })
  Ok({ ..generated, analytic_envelopes, })
}

///|
/// Read-only access to the exact owner of this prepared execution.
pub fn generated_sequence_owner(
  generated : GeneratedSequence,
) -> @lower.BoundPrepared {
  @lower.sequence_owner(generated.sequence)
}

///|
/// Read-only typed sequence for an installed execution provider. This remains
/// bound to the same owner and checked operations retained by the generation.
pub fn generated_prepared_sequence(
  generated : GeneratedSequence,
) -> @lower.PreparedSequence {
  generated.sequence
}

///|
/// Read the SAME selected kernel's immutable work policy. A task ordinal,
/// equal limit or another context cannot substitute for that original kernel.
/// This is explanatory DATA and never another counter or execution admission.
pub fn generated_sequence_logical_work_limit(
  generated : GeneratedSequence,
  step : Int32,
) -> Int64? {
  guard step >= 0 &&
    capacity_uses_fragment_step(generated, step) &&
    @lower.sequence_step(generated.sequence, step)
    is Some(@lower.RowStep(kernel)) else {
    return None
  }
  let mut selected : FragmentRuntimeContext? = None
  for context in generated.contexts {
    if physical_equal(context.kernel, kernel) {
      if selected is Some(_) || context.limits.max_work < 0L {
        return None
      }
      selected = Some(context)
    }
  }
  selected.map(context => context.limits.max_work)
}

///|
/// Retain a genuine same-binding refinement of an installed physical sequence.
/// Capacity constraints may change through their existing checked constructors;
/// original registered contracts, prepared sequence, contexts, query time and
/// numeric callbacks cannot be replaced by equal metadata or another issuer.
/// Returns the same candidate DATA, not an execution or capacity permission.
pub fn retain_generated_sequence_refinement(
  original : GeneratedSequence,
  candidate : GeneratedSequence,
) -> GeneratedSequence? {
  if !physical_equal(original.contracts, candidate.contracts) ||
    !physical_equal(original.sequence, candidate.sequence) ||
    !physical_equal(original.contexts, candidate.contexts) ||
    !physical_equal(original.query_time, candidate.query_time) ||
    !physical_equal(original.numeric, candidate.numeric) ||
    !physical_equal(original.working, candidate.working) ||
    original.retained_ids != candidate.retained_ids ||
    generated_sequence_step_count(original) !=
    generated_sequence_step_count(candidate) {
    return None
  }
  for index in 0..<generated_sequence_step_count(original) {
    if generated_sequence_step_index_at(original, index) !=
      generated_sequence_step_index_at(candidate, index) {
      return None
    }
  }
  Some(candidate)
}

///|
/// Select one original checked occurrence for an internal physical task.
/// The view retains its complete owner and global step coordinate; it does not
/// grant execution authority or permit the generic whole-sequence evaluator.
pub fn select_generated_sequence_step(
  generated : GeneratedSequence,
  step : Int32,
) -> GeneratedSequence? {
  guard @lower.sequence_step(generated.sequence, step) is Some(_) &&
    @lower.node_at(
      @lower.bound_preparation(@lower.sequence_owner(generated.sequence)),
      step,
    )
    is Some(node) else {
    return None
  }
  Some({
    ..generated,
    selected_steps: Some([step]),
    selected_prefix_end: None,
    completion_scope: AuthoredSequence,
    retained_ids: [@lower.node_id(node)],
  })
}

///|
/// Retain a checked prefix as one physical task when its internal operations
/// have no independent managed read boundary. The view cannot execute through
/// the whole-sequence evaluator or expose any later checked occurrence.
/// The checked owner determines the boundary even when only the prefix's
/// operations were lowered for this task.
pub fn select_generated_sequence_prefix(
  generated : GeneratedSequence,
  last : Int32,
) -> GeneratedSequence? {
  let checked = @lower.bound_preparation(
    @lower.sequence_owner(generated.sequence),
  )
  guard generated.selected_steps is None &&
    generated.selected_prefix_end is None &&
    last >= 0 &&
    last < @lower.sequence_count(generated.sequence) &&
    last < @lower.node_count(checked) - 1 &&
    @lower.node_at(checked, last) is Some(node) else {
    return None
  }
  Some({
    ..generated,
    selected_prefix_end: Some(last),
    completion_scope: AuthoredSequence,
    retained_ids: [@lower.node_id(node)],
  })
}

///|
/// Select a contiguous checked execution segment without renumbering its
/// occurrences. External inputs still require exact operation-port bindings;
/// selecting a segment neither executes its prefix nor grants input custody.
pub fn select_generated_sequence_range(
  generated : GeneratedSequence,
  first : Int32,
  last : Int32,
) -> GeneratedSequence? {
  guard generated.selected_steps is None &&
    last >= first &&
    last < generated_sequence_step_count(generated) else {
    return None
  }
  select_generated_sequence_interval(generated, first, last + 1)
}

///|
/// Borrow the checked Task interval with its original sequence, limits and
/// contexts. A proper subrange cannot take ownership of a different sequence.
pub fn borrow_generated_task_interval(
  generated : GeneratedSequence,
  owner : @lower.BoundPrepared,
  first : Int32,
  end : Int32,
) -> GeneratedSequence? {
  guard physical_equal(owner, @lower.sequence_owner(generated.sequence)) else {
    return None
  }
  let (prior_first, prior_end) = generated_sequence_interval(generated)
  if first == prior_first && end == prior_end {
    return Some(generated)
  }
  select_generated_sequence_interval(generated, first, end)
}

///|
fn generated_sequence_interval(generated : GeneratedSequence) -> (Int32, Int32) {
  match generated.selected_steps {
    Some(steps) => (steps[0], steps[steps.length() - 1] + 1)
    None => (0, generated_sequence_step_count(generated))
  }
}

///|
fn select_generated_sequence_interval(
  generated : GeneratedSequence,
  first : Int32,
  end : Int32,
) -> GeneratedSequence? {
  let (available_first, available_end) = generated_sequence_interval(generated)
  guard first >= available_first && first < end && end <= available_end else {
    return None
  }
  let last = end - 1
  guard @lower.node_at(
      @lower.bound_preparation(@lower.sequence_owner(generated.sequence)),
      last,
    )
    is Some(node) else {
    return None
  }
  let steps : Array[Int32] = []
  for step in first..<end {
    guard @lower.sequence_step(generated.sequence, step) is Some(_) else {
      return None
    }
    steps.push(step)
  }
  Some({
    ..generated,
    selected_steps: Some(steps),
    selected_prefix_end: None,
    completion_scope: AuthoredSequence,
    retained_ids: [@lower.node_id(node)],
  })
}

///|
pub fn generated_sequence_step_count(generated : GeneratedSequence) -> Int32 {
  if generated.selected_prefix_end is Some(last) {
    return last + 1
  }
  match generated.selected_steps {
    Some(steps) => steps.length()
    None => @lower.sequence_count(generated.sequence)
  }
}

///|
/// Original checked step coordinate at one selected physical position.
pub fn generated_sequence_step_index_at(
  generated : GeneratedSequence,
  position : Int32,
) -> Int32? {
  if generated.selected_prefix_end is Some(last) {
    if position >= 0 && position <= last {
      return Some(position)
    }
    return None
  }
  match generated.selected_steps {
    Some(steps) => steps.get(position)
    None =>
      if position < 0 || position >= @lower.sequence_count(generated.sequence) {
        None
      } else {
        Some(position)
      }
  }
}

///|
pub fn generated_sequence_step_at(
  generated : GeneratedSequence,
  position : Int32,
) -> @lower.PreparedStep? {
  generated_sequence_step_index_at(generated, position).bind(step => {
    @lower.sequence_step(generated.sequence, step)
  })
}

///|
pub fn generated_retained_count(generated : GeneratedSequence) -> Int32 {
  generated.retained_ids.length()
}

///|
/// Finite Local-managed support predicate. It recognizes only a non-empty
/// sequence of checked projection kernels; adding another operation never
/// silently broadens this initial product connection.
pub fn generated_sequence_is_projection_only(
  generated : GeneratedSequence,
) -> Bool {
  generated_sequence_all_row_kernels(generated, fn(body) {
    body is @lower.Select(_)
  })
}

///|
/// Allocation-free typed capability inspection. It never exposes the owned
/// sequence, and rejects values, joins, or an empty sequence before invoking
/// the caller's finite body predicate.
pub fn generated_sequence_all_row_kernels(
  generated : GeneratedSequence,
  accepts : (@lower.KernelBody) -> Bool,
) -> Bool {
  generated_sequence_all_steps(generated, fn(step) {
    match step {
      @lower.RowStep(kernel) => accepts(@lower.kernel_body(kernel))
      @lower.ValuesStep(_)
      | @lower.TimeSeriesStep(_)
      | @lower.CalendarStep(_)
      | @lower.WindowStep(_)
      | @lower.JoinStep(_)
      | @lower.IntervalJoinStep(_)
      | @lower.AsOfJoinStep(_)
      | @lower.SequenceMatchStep(_)
      | @lower.CrossJoinStep(_)
      | @lower.AppendStep(_)
      | @lower.SetStep(_)
      | @lower.NestStep(_)
      | @lower.GraphMatchStep(_)
      | @lower.GraphSubgraphStep(_)
      | @lower.GraphTraverseStep(_)
      | @lower.GraphDiagnosticStep(_)
      | @lower.GraphEqualityStep(_)
      | @lower.GraphNormalizeStep(_)
      | @lower.GraphDeltaStep(_)
      | @lower.GraphUnionStep(_)
      | @lower.GraphMeanStep(_)
      | @lower.GraphSubtractionStep(_)
      | @lower.GraphConstructionStep(_)
      | @lower.VectorStep(_)
      | @lower.EventStep(_)
      | @lower.CarrierProjectionStep(_)
      | @lower.InferBoundary(_)
      | @lower.SerializationBoundary(_)
      | @lower.CompletedProducerBoundary(_) => false
    }
  })
}

///|
/// Allocation-free typed capability inspection over the prepared step view.
/// The owned sequence and its mutable construction arrays never escape.
pub fn generated_sequence_all_steps(
  generated : GeneratedSequence,
  accepts : (@lower.PreparedStep) -> Bool,
) -> Bool {
  let count = generated_sequence_step_count(generated)
  if count == 0 {
    return false
  }
  for position in 0..<count {
    guard generated_sequence_step_at(generated, position) is Some(step) &&
      accepts(step) else {
      return false
    }
  }
  true
}

///|
/// Bounded, non-copying inspection; never exposes the retained array.
pub fn generated_retained_at(
  generated : GeneratedSequence,
  index : Int32,
) -> String? {
  if index < 0 || index >= generated.retained_ids.length() {
    None
  } else {
    Some(generated.retained_ids[index])
  }
}

///|
/// Bind computation data to one invocation without mutating reusable compiled
/// fragments. The caller must already have matched the original Prepared,
/// admitted Run and query request; this grants no execution authority.
pub fn bind_generated_sequence_query_time(
  generated : GeneratedSequence,
  query_time : @publication.QueryEvaluationTime,
  max_work : Int32,
  max_entries : Int32,
) -> Result[GeneratedSequence, SequenceRunIssue] {
  if max_work < 0 || max_entries < 0 {
    return Err(InvalidLimits)
  }
  if generated.query_time is Some(prior) {
    return if physical_equal(prior, query_time) {
      Ok(generated)
    } else {
      Err(InputSet)
    }
  }
  let count = generated.contexts.length()
  // One returned record, its context array, and one copied context per entry.
  // This is a bounded workspace inventory, not physical capacity admission.
  if count > (max_entries - 2) / 2 || max_entries < 2 || count > max_work {
    return Err(InputLimit)
  }
  let contexts = []
  for context in generated.contexts {
    if context.query_time is Some(prior) && !physical_equal(prior, query_time) {
      return Err(InputSet)
    }
    contexts.push({ ..context, query_time: Some(query_time), })
  }
  Ok({ ..generated, contexts, query_time: Some(query_time), })
}

///|
/// Inspect only the retained invocation original for the request owner's
/// nominal match. Presence does not discharge that owner's admission checks.
pub fn generated_sequence_query_time(
  generated : GeneratedSequence,
) -> @publication.QueryEvaluationTime? {
  generated.query_time
}
