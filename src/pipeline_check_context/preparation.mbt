///|
/// Independent accounting dimensions; none is a physical heap ceiling.
#derive(Eq, Debug)
pub(all) struct PreparationBudget {
  work : Int32
  text_bytes : Int32
  source_value_nodes : Int32
  source_comparison_pairs : Int32
  policy_nodes : Int32
  local_input_nodes : Int32
  pattern_ast_bytes : Int32
  pattern_ast_nodes : Int32
}

///|
#derive(Eq, Debug)
pub(all) enum PreparationIssue {
  InvalidLimits
  ForeignSelectedPolicy
  ForeignExpressionProfiles
  BudgetExceeded
}

///|
/// Owned assembly, not a lowering-ready Program or an execution permit.
struct ProgramPreparation {
  requests : SourceRequestContexts
  selected : SelectedPolicyContext
  sources : SourceProducerContext
  expressions : TextBoundsChecks
  profiles : ExpressionProfileChecks
  usage : PreparationBudget
}

///|
/// Join source and expression checks at their exact common selected policy.
/// Retains unresolved bindings, operation profile checks and runtime obligations.
pub fn assemble_preparation(
  sources : SourceProducerContext,
  expressions : TextBoundsChecks,
  profiles : ExpressionProfileChecks,
  limits : PreparationBudget,
) -> Result[ProgramPreparation, PreparationIssue] {
  if limits.work < 0 ||
    limits.text_bytes < 0 ||
    limits.source_value_nodes < 0 ||
    limits.source_comparison_pairs < 0 ||
    limits.policy_nodes < 0 ||
    limits.local_input_nodes < 0 ||
    limits.pattern_ast_bytes < 0 ||
    limits.pattern_ast_nodes < 0 {
    return Err(InvalidLimits)
  }
  let validation = expressions.patterns.context
  if !physical_equal(validation, profiles.context) {
    return Err(ForeignExpressionProfiles)
  }
  let selected = sources.capacity.context.policy
  if !physical_equal(selected, validation.selected) {
    return Err(ForeignSelectedPolicy)
  }
  // The exact shared selected-policy preparation is counted once. Each branch
  // retains monotonic usage, and subtraction precedes bounded addition.
  let extra_work = expressions.usage.work - selected.usage.work
  let profile_work = profiles.work - validation.usage.work
  let requests = sources.capacity.context.rows.requests
  if sources.work >= limits.work ||
    extra_work > limits.work - sources.work - 1 ||
    profile_work > limits.work - sources.work - 1 - extra_work ||
    expressions.usage.text_bytes > limits.text_bytes ||
    requests.text > limits.text_bytes - expressions.usage.text_bytes ||
    requests.nodes > limits.source_value_nodes ||
    requests.pairs > limits.source_comparison_pairs ||
    validation.usage.policy_nodes > limits.policy_nodes ||
    selected.usage.local_input_nodes > limits.local_input_nodes ||
    expressions.patterns.usage.ast_bytes > limits.pattern_ast_bytes ||
    expressions.patterns.usage.ast_nodes > limits.pattern_ast_nodes {
    return Err(BudgetExceeded)
  }
  Ok({
    requests,
    selected,
    sources,
    expressions,
    profiles,
    usage: {
      work: sources.work + extra_work + profile_work + 1,
      text_bytes: expressions.usage.text_bytes + requests.text,
      source_value_nodes: requests.nodes,
      source_comparison_pairs: requests.pairs,
      policy_nodes: validation.usage.policy_nodes,
      local_input_nodes: selected.usage.local_input_nodes,
      pattern_ast_bytes: expressions.patterns.usage.ast_bytes,
      pattern_ast_nodes: expressions.patterns.usage.ast_nodes,
    },
  })
}

///|
pub fn preparation_sources(v : ProgramPreparation) -> SourceProducerContext {
  v.sources
}

///|
pub fn preparation_expressions(v : ProgramPreparation) -> TextBoundsChecks {
  v.expressions
}

///|
pub fn preparation_profiles(v : ProgramPreparation) -> ExpressionProfileChecks {
  v.profiles
}

///|
pub fn preparation_usage(v : ProgramPreparation) -> PreparationBudget {
  v.usage
}
