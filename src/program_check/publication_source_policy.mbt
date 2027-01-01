///|
pub struct PublicationSourcePolicy {
  // Acquisition provenance before predicate contributions, not the final policy.
  policy : DirectSourcePolicy?
  effective : EffectivePolicy
  cid : String
  prerequisite : SourceExecution?
  target : @pipeline.Target
  unknown_provenance : Bool
  imported_publication : PublicationExecution?
  priv unknown_values : Bool
  priv predicates : Array[PublicationPolicyPredicate]
  priv slices : Array[PublicationPolicySlice]
  priv sources : Array[SourceExecution]
  priv imports : Array[PublicationPolicyImport]
  priv edges : Array[PublicationPolicyEdge]
  priv generators : Array[PublicationPolicyGenerator]
  priv locals : Array[@context.LocalInputExecutionCheck]
  priv copies : Array[PublicationPolicyCopies]
  priv derivations : Array[PublicationPolicyDerivation]
  priv groups : Array[PublicationPolicyGroup]
  priv pivots : Array[PublicationPolicyPivot]
  priv analytics : Array[PublicationPolicyAnalytic]
  priv lags : Array[PublicationPolicyLag]
  priv unpivots : Array[PublicationPolicyUnpivot]
  priv json_picks : Array[PublicationPolicyJsonPick]
  priv unnests : Array[PublicationPolicyUnnest]
  priv top_ks : Array[PublicationPolicyTopK]
  priv watermarks : Array[PublicationPolicyWatermark]
  priv nests : Array[PublicationPolicyNest]
  priv temporal_joins : Array[PublicationPolicyTemporalJoin]
  priv carrier_steps : Array[PublicationPolicyCarrierStep]
  priv model_steps : Array[PublicationPolicyModelStep]
}

///|
/// An external model observation is not a pure transfer of the source policy.
/// Keep its checked occurrence for capture admission while retaining all of
/// its input provenance. Static preparation alone cannot attest its output.
pub struct PublicationPolicyModelStep {
  step : Int32
  infer : @evidence.CheckedInfer
}

///|
pub fn publication_policy_model_step_count(
  value : PublicationSourcePolicy,
) -> Int32 {
  value.model_steps.length()
}

///|
pub fn publication_policy_model_step_at(
  value : PublicationSourcePolicy,
  index : Int32,
) -> PublicationPolicyModelStep? {
  value.model_steps.get(index)
}

///|
pub struct PublicationPolicyCarrierStep {
  step : Int32
  operation : @pipeline.CheckedOperation
  unknown_provenance : Bool
}

///|
pub fn publication_policy_carrier_step_count(
  value : PublicationSourcePolicy,
) -> Int32 {
  value.carrier_steps.length()
}

///|
pub fn publication_policy_carrier_step_at(
  value : PublicationSourcePolicy,
  index : Int32,
) -> PublicationPolicyCarrierStep? {
  value.carrier_steps.get(index)
}

///|
pub struct PublicationPolicyTemporalJoin {
  step : Int32
  operation : @pipeline.CheckedOperation
  unknown_provenance : Bool
}

///|
pub fn publication_policy_temporal_join_count(
  value : PublicationSourcePolicy,
) -> Int32 {
  value.temporal_joins.length()
}

///|
pub fn publication_policy_temporal_join_at(
  value : PublicationSourcePolicy,
  index : Int32,
) -> PublicationPolicyTemporalJoin? {
  value.temporal_joins.get(index)
}

///|
pub struct PublicationPolicyNest {
  step : Int32
  operation : @nest.CheckedNest
  unknown_provenance : Bool
}

///|
pub fn publication_policy_nest_count(value : PublicationSourcePolicy) -> Int32 {
  value.nests.length()
}

///|
pub fn publication_policy_nest_at(
  value : PublicationSourcePolicy,
  index : Int32,
) -> PublicationPolicyNest? {
  value.nests.get(index)
}

///|
pub struct PublicationPolicyWatermark {
  step : Int32
  operation : @relation.CheckedOperation
  threshold : @relation.WatermarkSource
}

///|
pub fn publication_policy_watermark_count(
  value : PublicationSourcePolicy,
) -> Int32 {
  value.watermarks.length()
}

///|
pub fn publication_policy_watermark_at(
  value : PublicationSourcePolicy,
  index : Int32,
) -> PublicationPolicyWatermark? {
  value.watermarks.get(index)
}

///|
pub struct PublicationPolicyTopK {
  step : Int32
  operation : @relation.CheckedOperation
  count : @relation.CountValue
}

///|
pub fn publication_policy_top_k_count(value : PublicationSourcePolicy) -> Int32 {
  value.top_ks.length()
}

///|
pub fn publication_policy_top_k_at(
  value : PublicationSourcePolicy,
  index : Int32,
) -> PublicationPolicyTopK? {
  value.top_ks.get(index)
}

///|
pub struct PublicationPolicyUnnest {
  step : Int32
  operation : @relation.CheckedOperation
}

///|
pub fn publication_policy_unnest_count(
  value : PublicationSourcePolicy,
) -> Int32 {
  value.unnests.length()
}

///|
pub fn publication_policy_unnest_at(
  value : PublicationSourcePolicy,
  index : Int32,
) -> PublicationPolicyUnnest? {
  value.unnests.get(index)
}

///|
pub struct PublicationPolicyJsonPick {
  step : Int32
  operation : @relation.CheckedOperation
}

///|
pub fn publication_policy_json_pick_count(
  value : PublicationSourcePolicy,
) -> Int32 {
  value.json_picks.length()
}

///|
pub fn publication_policy_json_pick_at(
  value : PublicationSourcePolicy,
  index : Int32,
) -> PublicationPolicyJsonPick? {
  value.json_picks.get(index)
}

///|
pub struct PublicationPolicyUnpivot {
  step : Int32
  operation : @relation.CheckedOperation
}

///|
pub fn publication_policy_unpivot_count(
  value : PublicationSourcePolicy,
) -> Int32 {
  value.unpivots.length()
}

///|
pub fn publication_policy_unpivot_at(
  value : PublicationSourcePolicy,
  index : Int32,
) -> PublicationPolicyUnpivot? {
  value.unpivots.get(index)
}

///|
/// Unproved value provenance beyond checked predicates and field labels.
/// The effective policy still accounts for all of those contributions.
pub fn publication_policy_has_unknown_values(
  value : PublicationSourcePolicy,
) -> Bool {
  value.unknown_values
}

///|
pub struct PublicationPolicyLag {
  step : Int32
  operation : @relation.CheckedOperation
  field : @relation.KeyField
  output : String
  offset : @relation.CountValue
}

///|
pub fn publication_policy_lag_count(value : PublicationSourcePolicy) -> Int32 {
  value.lags.length()
}

///|
pub fn publication_policy_lag_at(
  value : PublicationSourcePolicy,
  index : Int32,
) -> PublicationPolicyLag? {
  value.lags.get(index)
}

///|
pub struct PublicationPolicyAnalytic {
  step : Int32
  operation : @relation.CheckedOperation
  analytic : @relation.CheckedAnalytic
  unknown_provenance : Bool
}

///|
pub fn publication_policy_analytic_count(
  value : PublicationSourcePolicy,
) -> Int32 {
  value.analytics.length()
}

///|
pub fn publication_policy_analytic_at(
  value : PublicationSourcePolicy,
  index : Int32,
) -> PublicationPolicyAnalytic? {
  value.analytics.get(index)
}

///|
pub struct PublicationPolicyPivot {
  step : Int32
  operation : @relation.CheckedOperation
  pivot : @relation.CheckedPivot
  unknown_provenance : Bool
}

///|
pub fn publication_policy_pivot_count(value : PublicationSourcePolicy) -> Int32 {
  value.pivots.length()
}

///|
pub fn publication_policy_pivot_at(
  value : PublicationSourcePolicy,
  index : Int32,
) -> PublicationPolicyPivot? {
  value.pivots.get(index)
}

///|
pub struct PublicationPolicyGroup {
  step : Int32
  operation : @relation.CheckedOperation
  group : @relation.CheckedGroup
  unknown_provenance : Bool
}

///|
pub fn publication_policy_group_count(value : PublicationSourcePolicy) -> Int32 {
  value.groups.length()
}

///|
pub fn publication_policy_group_at(
  value : PublicationSourcePolicy,
  index : Int32,
) -> PublicationPolicyGroup? {
  value.groups.get(index)
}

///|
pub struct PublicationPolicyDerivation {
  step : Int32
  operation : @relation.CheckedOperation
  unknown_provenance : Bool
}

///|
pub fn publication_policy_derivation_count(
  value : PublicationSourcePolicy,
) -> Int32 {
  value.derivations.length()
}

///|
pub fn publication_policy_derivation_at(
  value : PublicationSourcePolicy,
  index : Int32,
) -> PublicationPolicyDerivation? {
  value.derivations.get(index)
}

///|
pub struct PublicationPolicyCopies {
  step : Int32
  operation : @relation.CheckedOperation
}

///|
pub fn publication_policy_copy_count(value : PublicationSourcePolicy) -> Int32 {
  value.copies.length()
}

///|
pub fn publication_policy_copy_at(
  value : PublicationSourcePolicy,
  index : Int32,
) -> PublicationPolicyCopies? {
  value.copies.get(index)
}

///|
pub fn publication_policy_local_check_count(
  value : PublicationSourcePolicy,
) -> Int32 {
  value.locals.length()
}

///|
pub fn publication_policy_local_check_at(
  value : PublicationSourcePolicy,
  index : Int32,
) -> @context.LocalInputExecutionCheck? {
  value.locals.get(index)
}

///|
pub struct PublicationPolicyGenerator {
  step : Int32
  operation : @pipeline.CheckedOperation
}

///|
pub fn publication_policy_generator_count(
  value : PublicationSourcePolicy,
) -> Int32 {
  value.generators.length()
}

///|
pub fn publication_policy_generator_at(
  value : PublicationSourcePolicy,
  index : Int32,
) -> PublicationPolicyGenerator? {
  value.generators.get(index)
}

///|
pub struct PublicationPolicyEdge {
  step : Int32
  occurrence : @pipeline.InputOccurrence
}

///|
pub struct PublicationPolicyImport {
  input : Int32
  publication : PublicationExecution
}

///|
pub fn publication_policy_source_count(
  value : PublicationSourcePolicy,
) -> Int32 {
  value.sources.length()
}

///|
pub fn publication_policy_source_at(
  value : PublicationSourcePolicy,
  index : Int32,
) -> SourceExecution? {
  value.sources.get(index)
}

///|
pub fn publication_policy_import_count(
  value : PublicationSourcePolicy,
) -> Int32 {
  value.imports.length()
}

///|
pub fn publication_policy_import_at(
  value : PublicationSourcePolicy,
  index : Int32,
) -> PublicationPolicyImport? {
  value.imports.get(index)
}

///|
pub fn publication_policy_edge_count(value : PublicationSourcePolicy) -> Int32 {
  value.edges.length()
}

///|
pub fn publication_policy_edge_at(
  value : PublicationSourcePolicy,
  index : Int32,
) -> PublicationPolicyEdge? {
  value.edges.get(index)
}

///|
pub struct PublicationPolicySlice {
  step : Int32
  operation : @relation.CheckedOperation
  count : @relation.CountValue
  offset : @relation.CountValue
}

///|
pub fn publication_policy_slice_count(value : PublicationSourcePolicy) -> Int32 {
  value.slices.length()
}

///|
pub fn publication_policy_slice_at(
  value : PublicationSourcePolicy,
  index : Int32,
) -> PublicationPolicySlice? {
  value.slices.get(index)
}

///|
pub fn publication_policy_classification(
  value : PublicationSourcePolicy,
) -> @environment.DataClassification {
  effective_policy_classification(value.effective)
}

///|
pub struct PublicationPolicyPredicate {
  step : Int32
  expression : @typing.TypedExpression
  unknown_provenance : Bool
}

///|
pub fn publication_policy_predicate_count(
  value : PublicationSourcePolicy,
) -> Int32 {
  value.predicates.length()
}

///|
pub fn publication_policy_predicate_at(
  value : PublicationSourcePolicy,
  index : Int32,
) -> PublicationPolicyPredicate? {
  value.predicates.get(index)
}

///|
pub fn emit_publication_source_policy(
  value : PublicationSourcePolicy,
  writer : @encode.Writer,
) -> Unit raise @encode.EncodeFailure {
  emit_effective_policy(value.effective, writer)
}

///|
fn publication_authored_value_unknown(
  model_egress : Bool,
  authored_literal : Bool,
) -> Bool {
  !model_egress || !authored_literal
}

///|
fn publication_aggregate_options_unknown(
  aggregate : @relation.CheckedAggregate,
  model_egress : Bool,
) -> Bool {
  let fraction = @relation.aggregate_fraction(aggregate)
  let items = @relation.aggregate_item_limit(aggregate)
  let bytes = @relation.aggregate_byte_limit(aggregate)
  (
    @relation.aggregate_delimiter(aggregate) is Some(_) ||
    fraction is Some(_) ||
    items is Some(_) ||
    bytes is Some(_)
  ) &&
  publication_authored_value_unknown(
    model_egress,
    !(fraction is Some(ParameterFraction(_))) &&
    !(items is Some(Parameter(_))) &&
    !(bytes is Some(Parameter(_))),
  )
}

///|
// Field leaves inherit the retained input provenance. An authored literal is
// neutral only at the Model input edge. Every other leaf still needs admitted
// provenance. Charge every node even after finding an unknown contribution.
fn publication_expression_unknown(
  expression : @typing.TypedExpression,
  budget : IdentityBudget,
  model_egress~ : Bool = false,
) -> Bool raise UnitBuildFailure {
  let mut missing = false
  for node in 0..<@typing.node_count(expression) {
    identity_charge(budget, 1)
    if @typing.child_count(expression, node) == Some(0) {
      match @typing.node_form(expression, node).unwrap() {
        Expression("field" | "join_field", _) => ()
        Expression("literal" | "typed_literal", _) =>
          missing = missing ||
            publication_authored_value_unknown(model_egress, true)
        _ => missing = true
      }
    }
  }
  missing
}

///|
// Visit checked vertices once; retain all input edges without expanding paths.
fn prepare_publication_source_policy(
  unit : BuiltUnit,
  publication : @context.PublicationResolution,
  budget : IdentityBudget,
  producers~ : Array[BuiltUnit]? = None,
) -> PublicationSourcePolicy? raise UnitBuildFailure {
  if unit.source_execution.is_empty() {
    return None
  }
  prepare_target_source_policy(
    unit,
    publication.stage,
    @publication.target(@publication.port_result(publication.port)),
    budget,
    producers~,
  )
}

///|
pub(all) enum CheckedInferInputPolicy {
  ClosedLocal
  CheckedSources(@environment.DataClassification)
  PendingModelOutputs(CheckedInferModelInputs)
}

///|
/// Checked producer occurrences and their original receiving imports. A
/// live admission must bind each settled output to the actual receiving read.
struct CheckedInferModelInputs {
  program : CheckedProgram
  receiving_stage : Int32
  receiving_step : Int32
  producers : Array[(Int32, Int32)]
  result_dependencies : Array[(BuiltResultInterface, Int32, Int32)]
  source_classification : @environment.DataClassification?
}

///|
pub fn checked_infer_model_inputs_match(
  value : CheckedInferModelInputs,
  program : CheckedProgram,
  stage : Int32,
  step : Int32,
) -> Bool {
  physical_equal(value.program, program) &&
  value.receiving_stage == stage &&
  value.receiving_step == step
}

///|
pub fn checked_infer_model_inputs_count(
  value : CheckedInferModelInputs,
) -> Int32 {
  value.producers.length()
}

///|
pub fn checked_infer_model_input_at(
  value : CheckedInferModelInputs,
  index : Int32,
) -> (Int32, Int32)? {
  value.producers.get(index)
}

///|
pub fn checked_infer_model_input_source_classification(
  value : CheckedInferModelInputs,
) -> @environment.DataClassification? {
  value.source_classification
}

///|
/// Count receiving-import / producer pairs, including distinct ports which
/// borrow the same producer. The producer coordinate count can be smaller.
pub fn checked_infer_model_result_dependency_count(
  value : CheckedInferModelInputs,
) -> Int32 {
  value.result_dependencies.length()
}

///|
/// Match the exact checked import used to reach this upstream Model. A
/// sibling import, an unused import and a different checked Program cannot
/// supply it. This is graph evidence only.
pub fn checked_infer_model_result_dependency_matches(
  value : CheckedInferModelInputs,
  receiving_import : BuiltResultInterface,
  producer_stage : Int32,
  producer_step : Int32,
) -> Bool {
  value.result_dependencies.any(dependency => {
    let (original, stage, step) = dependency
    physical_equal(original, receiving_import) &&
    stage == producer_stage &&
    step == producer_step
  })
}

///|
priv enum InferInputLocalEvidence {
  NotClosed
  ClosedProven
  ClosedUnproven
}

///|
priv struct InferInputWalk {
  producers : Array[(Int32, Int32)]
  seen : Map[(Int32, Int32), Bool]
  result_dependencies : Array[(BuiltResultInterface, Int32, Int32)]
  seen_result_dependencies : Map[(Int32, Int32, Int32), Bool]
  receiving_import : (Int32, BuiltResultInterface)?
  mut local_evidence : InferInputLocalEvidence
  mut has_models : Bool
}

///|
/// Observe provenance at the checked receiving edge, independent of acquire
/// scheduling. The returned policy does not admit a Model response.
pub fn prepare_infer_input_policy(
  program : CheckedProgram,
  unit : Int32,
  index : Int32,
  max_work : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> CheckedInferInputPolicy? raise UnitBuildFailure {
  if max_work < 0 || max_bytes < 0 || max_nodes < 0 || max_depth < 0 {
    raise BudgetExceeded
  }
  guard program.units.get(unit) is Some(selected) &&
    @pipeline.step_at(selected.pipeline, index) is Some(step) &&
    step.operation is @pipeline.Infer(_) &&
    @pipeline.input_occurrence_count(step) == 1 &&
    @pipeline.input_occurrence_at(step, 0) is Some(input) else {
    raise ForeignOwner
  }
  let walk = {
    producers: [],
    seen: Map([]),
    result_dependencies: [],
    seen_result_dependencies: Map([]),
    receiving_import: None,
    local_evidence: NotClosed,
    has_models: false,
  }
  let policy = prepare_target_source_policy(
    selected,
    unit,
    input.target,
    { work: max_work, bytes: max_bytes, nodes: max_nodes, depth: max_depth, },
    producers=Some(program.units),
    infer_input=Some(walk),
    import_depth=max_depth,
  )
  if walk.local_evidence is (ClosedProven | ClosedUnproven) {
    return Some(ClosedLocal)
  }
  guard policy is Some(value) else { return None }
  if walk.has_models &&
    !value.unknown_provenance &&
    (
      value.sources.is_empty() ||
      value.effective.classification != @environment.Unknown
    ) {
    Some(
      PendingModelOutputs({
        program,
        receiving_stage: unit,
        receiving_step: index,
        producers: walk.producers,
        result_dependencies: walk.result_dependencies,
        source_classification: if value.sources.is_empty() {
          None
        } else {
          Some(value.effective.classification)
        },
      }),
    )
  } else {
    Some(CheckedSources(value.effective.classification))
  }
}

///|
/// SERIALIZE retains the provenance at its own checked output. A later Model
/// response or public projection cannot supply the generated bytes' policy.
pub fn prepare_serialization_output_source_policy(
  program : CheckedProgram,
  unit : Int32,
  index : Int32,
  max_work : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> PublicationSourcePolicy? raise UnitBuildFailure {
  if max_work < 0 || max_bytes < 0 || max_nodes < 0 || max_depth < 0 {
    raise BudgetExceeded
  }
  guard program.units.get(unit) is Some(selected) &&
    @pipeline.step_at(selected.pipeline, index) is Some(step) &&
    step.operation is @pipeline.Serialize(_) else {
    raise ForeignOwner
  }
  prepare_target_source_policy(
    selected,
    unit,
    @pipeline.Step(index),
    { work: max_work, bytes: max_bytes, nodes: max_nodes, depth: max_depth, },
    producers=Some(program.units),
  )
}

///|
/// Resolve the policy of a checked Unit Result without adding a Program
/// export. Even a private Result must use its original declared port and
/// its actual producing target.
pub fn prepare_local_result_source_policy(
  program : CheckedProgram,
  unit : Int32,
  port : @publication.ResultPort,
  max_work : Int32,
  max_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> (PublicationSourcePolicy, Int32)? raise UnitBuildFailure {
  if max_work < 0 || max_bytes < 0 || max_nodes < 0 || max_depth < 0 {
    raise BudgetExceeded
  }
  let wiring = @context.program_incoming_wiring(
    @context.incoming_links_requirements(
      @context.program_incoming_gates_owner(incoming_gates(program)),
    ),
  )
  guard program.units.get(unit) is Some(selected) &&
    @results.wiring_stage_at(wiring, unit) is Some(stage) else {
    raise ForeignOwner
  }
  let ports = @results.stage_port_publications(stage)
  let count = @publication.port_count(ports)
  if count > max_work {
    raise BudgetExceeded
  }
  let mut original = false
  for index in 0..<count {
    if physical_equal(@publication.port_at(ports, index).unwrap(), port) {
      original = true
      break
    }
  }
  guard original else { raise ForeignOwner }
  let budget : IdentityBudget = {
    work: max_work - count,
    bytes: max_bytes,
    nodes: max_nodes,
    depth: max_depth,
  }
  let policy = prepare_target_source_policy(
    selected,
    unit,
    @publication.port_target(port),
    budget,
    producers=Some(program.units),
    import_depth=max_depth,
  )
  policy.map(value => (value, budget.work))
}

///|
fn prepare_target_source_policy(
  unit : BuiltUnit,
  stage : Int32,
  original : @pipeline.Target,
  budget : IdentityBudget,
  producers~ : Array[BuiltUnit]? = None,
  infer_input~ : InferInputWalk? = None,
  import_depth~ : Int32 = 0,
) -> PublicationSourcePolicy? raise UnitBuildFailure {
  let model_egress = infer_input is Some(_)
  let pending = [original]
  let visited_steps : Map[Int32, Bool] = Map([])
  let visited_inputs : Map[Int32, Bool] = Map([])
  let source_ids : Map[String, Bool] = Map([])
  let sources : Array[SourceExecution] = []
  let imports : Array[PublicationPolicyImport] = []
  let edges : Array[PublicationPolicyEdge] = []
  let predicates : Array[PublicationPolicyPredicate] = []
  let slices : Array[PublicationPolicySlice] = []
  let generators : Array[PublicationPolicyGenerator] = []
  let locals : Array[@context.LocalInputExecutionCheck] = []
  let copies : Array[PublicationPolicyCopies] = []
  let derivations : Array[PublicationPolicyDerivation] = []
  let groups : Array[PublicationPolicyGroup] = []
  let pivots : Array[PublicationPolicyPivot] = []
  let analytics : Array[PublicationPolicyAnalytic] = []
  let lags : Array[PublicationPolicyLag] = []
  let unpivots : Array[PublicationPolicyUnpivot] = []
  let json_picks : Array[PublicationPolicyJsonPick] = []
  let unnests : Array[PublicationPolicyUnnest] = []
  let top_ks : Array[PublicationPolicyTopK] = []
  let watermarks : Array[PublicationPolicyWatermark] = []
  let nests : Array[PublicationPolicyNest] = []
  let temporal_joins : Array[PublicationPolicyTemporalJoin] = []
  let carrier_steps : Array[PublicationPolicyCarrierStep] = []
  let model_steps : Array[PublicationPolicyModelStep] = []
  // A single named keyed input can have several correlation producers. Index
  // the owned gates by join occurrence, never by response CID or input name.
  let keyed_responses : Map[Int32, SourceExecution] = Map([])
  for check in unit.source_execution {
    identity_charge(budget, 1)
    if check.subject.stage == stage && check.kind is KeyedResponse(binding) {
      let step = @sourceviews.keyed_join_step(binding.join)
      if keyed_responses.contains(step) {
        raise ForeignOwner
      }
      keyed_responses[step] = check
    }
  }
  let mut unknown = false
  let mut checked_authored_literals = false
  let mut unknown_predicates_or_labels = false
  let mut imported_unknown = false
  let mut local_import = false
  while pending.pop() is Some(target) {
    identity_charge(budget, 1)
    match target {
      @pipeline.Step(index) => {
        if visited_steps.contains(index) {
          continue
        }
        visited_steps[index] = true
        let step = @pipeline.step_at(unit.pipeline, index).unwrap()
        let mut keyed_right = false
        let mut defer_model_input = false
        let expected = match step.operation {
          @pipeline.Serialize(_) => {
            // Encoding does not make the captured input public. Retain its
            // exact provenance edge; byte custody and issuance are independent
            // runtime obligations, not facts established by this projection.
            identity_charge(budget, 1)
            carrier_steps.push({
              step: index,
              operation: step.operation,
              unknown_provenance: false,
            })
            1
          }
          @pipeline.Infer(infer) => {
            // Ordinary publication follows the input without attributing its
            // classification to the external response. For a receiving Model,
            // the exact producer output is a separate missing proof.
            if infer_input is Some(walk) {
              identity_charge(budget, 1)
              let coordinate = (stage, index)
              if !walk.seen.contains(coordinate) {
                walk.seen[coordinate] = true
                walk.producers.push(coordinate)
              }
              if walk.receiving_import is Some((input, imported)) {
                identity_charge(budget, 1)
                let dependency = (input, stage, index)
                if !walk.seen_result_dependencies.contains(dependency) {
                  walk.seen_result_dependencies[dependency] = true
                  walk.result_dependencies.push((imported, stage, index))
                }
              }
              walk.has_models = true
              defer_model_input = true
            } else {
              model_steps.push({ step: index, infer, })
              unknown = true
            }
            1
          }
          @pipeline.Values(values) => {
            identity_charge(budget, 1)
            generators.push({ step: index, operation: step.operation, })
            // The checked binding inventory keeps whole-cell Parameters
            // separate from admitted literals, even after runtime binding.
            let literals = @values.pending_binding_cell_at(values, 1) is None
            // A checked generator owns its literal cells. It proves where
            // they came from, without classifying them as Source data.
            if literals {
              checked_authored_literals = true
            } else {
              unknown = true
            }
            0
          }
          @pipeline.TimeSeries(_) => {
            identity_charge(budget, 1)
            generators.push({ step: index, operation: step.operation, })
            unknown = true
            0
          }
          @pipeline.Calendar(operation) => {
            identity_charge(budget, 1)
            if @calendar.input(operation) is Some(_) {
              carrier_steps.push({
                step: index,
                operation: step.operation,
                unknown_provenance: false,
              })
              1
            } else {
              generators.push({ step: index, operation: step.operation, })
              unknown = true
              0
            }
          }
          @pipeline.Unary(operation) | @pipeline.WindowGroup(operation) => {
            match @relation.operation(operation) {
              Select | Rename | Drop | Sort | Distinct | DedupeRows => ()
              WatermarkRows => {
                identity_charge(budget, 1)
                guard @relation.row_operation(operation)
                  is Some(Watermark(threshold~, ..)) else {
                  raise ForeignOwner
                }
                watermarks.push({ step: index, operation, threshold, })
                let literal = threshold
                  is (FixedThreshold(_) | PrefixSkew(Literal(_), ..))
                unknown = unknown ||
                  publication_authored_value_unknown(model_egress, literal)
              }
              TopK | TopKBy => {
                identity_charge(budget, 1)
                guard @relation.top_k_count(operation) is Some(count) else {
                  raise ForeignOwner
                }
                // Keep the exact operation to distinguish global and partitioned k.
                top_ks.push({ step: index, operation, count, })
                unknown = unknown ||
                  publication_authored_value_unknown(
                    model_egress,
                    count is Literal(_),
                  )
              }
              Unnest => {
                identity_charge(budget, 1)
                guard @relation.reshape(operation) is Some(Unnest(..)) else {
                  raise ForeignOwner
                }
                // Elements, positions and outer placeholders derive from the
                // input array. Retain its policy without inventing provenance.
                unnests.push({ step: index, operation, })
              }
              JsonPick => {
                identity_charge(budget, 1)
                guard @relation.json_pick_source(operation) is Some(_) &&
                  @relation.json_pick_path_count(operation) > 0 else {
                  raise ForeignOwner
                }
                // Paths denote structural object keys, not emitted values.
                json_picks.push({ step: index, operation, })
              }
              Unpivot => {
                identity_charge(budget, 1)
                guard @relation.unpivot_outputs(operation) is Some(_) &&
                  @relation.unpivot_columns_count(operation) > 0 else {
                  raise ForeignOwner
                }
                unpivots.push({ step: index, operation, })
                // These fixed field-reference labels become output values.
                unknown_predicates_or_labels = unknown_predicates_or_labels ||
                  publication_authored_value_unknown(model_egress, true)
              }
              Lag => {
                identity_charge(budget, 1)
                guard @relation.lag_navigation(operation)
                  is Some((field, output, offset)) else {
                  raise ForeignOwner
                }
                lags.push({ step: index, operation, field, output, offset, })
                unknown = unknown ||
                  publication_authored_value_unknown(
                    model_egress,
                    offset is Literal(_),
                  )
              }
              Analytic => {
                guard @relation.analytic(operation) is Some(analytic) else {
                  raise ForeignOwner
                }
                let mut missing = false
                for binding in 0..<@relation.binding_count(operation) {
                  identity_charge(budget, 1)
                  if publication_expression_unknown(
                      @relation.binding_expression_at(operation, binding).unwrap(),
                      budget,
                      model_egress~,
                    ) {
                    missing = true
                  }
                }
                if @relation.analytic_frame(analytic) is Some(frame) {
                  for boundary in [frame.start, frame.end] {
                    identity_charge(budget, 1)
                    match boundary {
                      Preceding(offset) | Following(offset) =>
                        missing = missing ||
                          publication_authored_value_unknown(
                            model_egress,
                            offset is Literal(_),
                          )
                      UnboundedPreceding | CurrentRow | UnboundedFollowing => ()
                    }
                  }
                }
                for call in 0..<@relation.analytic_call_count(analytic) {
                  identity_charge(budget, 1)
                  match
                    @relation.analytic_call_at(analytic, call).unwrap().function {
                    Lag(offset~, ..) | Lead(offset~, ..) | Ntile(offset) =>
                      missing = missing ||
                        publication_authored_value_unknown(
                          model_egress,
                          offset is Literal(_),
                        )
                    Aggregate(aggregate) =>
                      if publication_aggregate_options_unknown(
                          aggregate, model_egress,
                        ) {
                        missing = true
                      }
                    RowNumber
                    | Rank
                    | DenseRank
                    | PercentRank
                    | FirstValue(_)
                    | LastValue(_) => ()
                  }
                }
                identity_charge(budget, 1)
                analytics.push({
                  step: index,
                  operation,
                  analytic,
                  unknown_provenance: missing,
                })
                unknown = unknown || missing
              }
              Pivot => {
                guard @relation.pivot(operation) is Some(pivot) else {
                  raise ForeignOwner
                }
                // Declared bucket values are data comparisons as well as output
                // names. Authorship and typed fill admission are not policy
                // attestations. Retain their exact owner without copying axes.
                let missing = @relation.pivot_value_count(pivot) > 0 ||
                  @relation.pivot_fill(pivot) is Some(_)
                identity_charge(budget, 1)
                pivots.push({
                  step: index,
                  operation,
                  pivot,
                  unknown_provenance: missing,
                })
                unknown = unknown || missing
              }
              Group => {
                guard @relation.group(operation) is Some(group) else {
                  raise ForeignOwner
                }
                let mut missing = false
                for binding in 0..<@relation.binding_count(operation) {
                  identity_charge(budget, 1)
                  let expression = @relation.binding_expression_at(
                    operation, binding,
                  ).unwrap()
                  if publication_expression_unknown(
                      expression,
                      budget,
                      model_egress~,
                    ) {
                    missing = true
                  }
                }
                for call in 0..<@relation.aggregate_count(group) {
                  identity_charge(budget, 1)
                  let aggregate = @relation.aggregate_at(group, call).unwrap()
                  if publication_aggregate_options_unknown(
                      aggregate, model_egress,
                    ) {
                    missing = true
                  }
                }
                identity_charge(budget, 1)
                groups.push({
                  step: index,
                  operation,
                  group,
                  unknown_provenance: missing,
                })
                unknown = unknown || missing
              }
              Derive => {
                let mut all_copies = true
                let mut missing = false
                for binding in 0..<@relation.binding_count(operation) {
                  identity_charge(budget, 1)
                  if @relation.binding_copy_at(operation, binding).unwrap().input
                    is None {
                    all_copies = false
                  }
                  let expression = @relation.binding_expression_at(
                    operation, binding,
                  ).unwrap()
                  if publication_expression_unknown(
                      expression,
                      budget,
                      model_egress~,
                    ) {
                    missing = true
                  }
                }
                if all_copies {
                  copies.push({ step: index, operation, })
                }
                unknown = unknown || missing
                derivations.push({
                  step: index,
                  operation,
                  unknown_provenance: missing,
                })
              }
              Take => {
                identity_charge(budget, 2)
                guard @relation.row_operation(operation)
                  is Some(@relation.Take(count~, offset~)) else {
                  raise ForeignOwner
                }
                let literals = count is Literal(_) && offset is Literal(_)
                unknown = unknown ||
                  publication_authored_value_unknown(model_egress, literals)
                slices.push({ step: index, operation, count, offset, })
              }
              Filter | AssertRows =>
                for binding in 0..<@relation.binding_count(operation) {
                  identity_charge(budget, 1)
                  let expression = @relation.binding_expression_at(
                    operation, binding,
                  ).unwrap()
                  let missing = publication_expression_unknown(
                    expression,
                    budget,
                    model_egress~,
                  )
                  unknown_predicates_or_labels = unknown_predicates_or_labels ||
                    missing
                  predicates.push({
                    step: index,
                    expression,
                    unknown_provenance: missing,
                  })
                }
            }
            1
          }
          @pipeline.Nest(checked=operation, ..) => {
            identity_charge(budget, 1)
            let missing = @nest.item_guard(operation) is Some(_)
            nests.push({ step: index, operation, unknown_provenance: missing, })
            unknown = unknown || missing
            2
          }
          @pipeline.Traverse(selector~, checked=operation) => {
            identity_charge(budget, 1)
            let start = @graph.traverse_start(operation)
            let mut missing = !@graph.traverse_patterned(operation) ||
              @graph.selector_id_count(start) > 0 ||
              @graph.traverse_output_guard(operation) is Some(_)
            for hop in 0..<@graph.traverse_hop_count(operation) {
              identity_charge(budget, 1)
              let hop = @graph.traverse_hop_at(operation, hop).unwrap()
              if @graph.hop_type_count(hop).unwrap_or(0) > 0 {
                missing = true
              }
            }
            carrier_steps.push({
              step: index,
              operation: step.operation,
              unknown_provenance: missing,
            })
            unknown = unknown || missing
            if selector is Some(_) {
              2
            } else {
              1
            }
          }
          @pipeline.Subgraph(selector~, checked=operation) => {
            identity_charge(budget, 1)
            let mut missing = @graph.selector_id_count(
                @graph.subgraph_nodes(operation),
              ) >
              0
            if @graph.subgraph_edges(operation) is Some(predicate) &&
              publication_expression_unknown(
                @graph.predicate_expression(predicate),
                budget,
                model_egress~,
              ) {
              missing = true
            }
            carrier_steps.push({
              step: index,
              operation: step.operation,
              unknown_provenance: missing,
            })
            unknown = unknown || missing
            if selector is Some(_) {
              2
            } else {
              1
            }
          }
          @pipeline.GraphMatch(operation) => {
            identity_charge(budget, 1)
            let mut missing = @graph.match_id_count(operation) > 0 ||
              @graph.match_type_count(operation).unwrap_or(0) > 0
            if @graph.match_predicate(operation) is Some(predicate) {
              if publication_expression_unknown(
                  @graph.predicate_expression(predicate),
                  budget,
                  model_egress~,
                ) {
                missing = true
              }
            }
            carrier_steps.push({
              step: index,
              operation: step.operation,
              unknown_provenance: missing,
            })
            unknown = unknown || missing
            1
          }
          @pipeline.GraphBounds(_)
          | @pipeline.GraphDegree(_)
          | @pipeline.GraphComponents(_) => {
            identity_charge(budget, 1)
            carrier_steps.push({
              step: index,
              operation: step.operation,
              unknown_provenance: true,
            })
            unknown = true
            1
          }
          @pipeline.GraphEquality(..) => {
            identity_charge(budget, 1)
            carrier_steps.push({
              step: index,
              operation: step.operation,
              unknown_provenance: true,
            })
            unknown = true
            2
          }
          @pipeline.GraphNormalize(_) => {
            identity_charge(budget, 1)
            carrier_steps.push({
              step: index,
              operation: step.operation,
              unknown_provenance: false,
            })
            1
          }
          @pipeline.GraphUnion(inputs~, ..)
          | @pipeline.GraphMean(inputs~, ..) => {
            identity_charge(budget, 1)
            carrier_steps.push({
              step: index,
              operation: step.operation,
              unknown_provenance: true,
            })
            unknown = true
            inputs.length()
          }
          @pipeline.GraphDelta(..) | @pipeline.GraphSubtraction(..) => {
            // Both ordered operands contribute to the result. Until exact
            // Delta/subtraction field provenance is connected, do not grant a
            // stronger publication proof merely because checking retained a contract.
            identity_charge(budget, 1)
            carrier_steps.push({
              step: index,
              operation: step.operation,
              unknown_provenance: true,
            })
            unknown = true
            2
          }
          @pipeline.GraphConstruction(inputs~, ..) => {
            identity_charge(budget, 1)
            carrier_steps.push({
              step: index,
              operation: step.operation,
              unknown_provenance: false,
            })
            inputs.length()
          }
          @pipeline.Vector(operation) => {
            identity_charge(budget, 1)
            let missing = match @vector.operation(operation) {
              ToVectors | NormalizeVectors => false
              ScoreVectors => true
            }
            carrier_steps.push({
              step: index,
              operation: step.operation,
              unknown_provenance: missing,
            })
            unknown = unknown || missing
            1
          }
          @pipeline.Event(operation) => {
            identity_charge(budget, 1)
            let missing = match @event.options(operation) {
              ToEvents | Dedupe(_) => false
              Watermark(threshold, _) =>
                publication_authored_value_unknown(
                  model_egress,
                  threshold is FixedThreshold(_),
                )
              Session(session) =>
                publication_authored_value_unknown(
                  model_egress,
                  @event.session_gap(session) is Literal(_),
                )
            }
            carrier_steps.push({
              step: index,
              operation: step.operation,
              unknown_provenance: missing,
            })
            unknown = unknown || missing
            1
          }
          @pipeline.Sequence(operation) => {
            for pattern in 0..<@relation.sequence_pattern_count(operation) {
              identity_charge(budget, 1)
              ignore(
                publication_expression_unknown(
                  @relation.sequence_pattern_at(operation, pattern).unwrap().predicate,
                  budget,
                  model_egress~,
                ),
              )
            }
            identity_charge(budget, 1)
            // The required within value already lacks a policy attestation.
            // Still account for every predicate, including nonmatching events'
            // selection contributions, instead of stopping at that first fact.
            carrier_steps.push({
              step: index,
              operation: step.operation,
              unknown_provenance: true,
            })
            unknown = true
            1
          }
          @pipeline.Window(_) => {
            identity_charge(budget, 1)
            carrier_steps.push({
              step: index,
              operation: step.operation,
              unknown_provenance: true,
            })
            unknown = true
            1
          }
          @pipeline.Pool(_) | @pipeline.Projection(_) => {
            identity_charge(budget, 1)
            carrier_steps.push({
              step: index,
              operation: step.operation,
              unknown_provenance: false,
            })
            1
          }
          @pipeline.IntervalJoin(checked=operation, ..) => {
            identity_charge(budget, 1)
            let missing = @join.interval_output_guard(operation) is Some(_)
            temporal_joins.push({
              step: index,
              operation: step.operation,
              unknown_provenance: missing,
            })
            unknown = unknown || missing
            2
          }
          @pipeline.Ranking(operation) => {
            identity_charge(budget, 1)
            carrier_steps.push({
              step: index,
              operation: step.operation,
              unknown_provenance: true,
            })
            // k and fusion controls have no implicit policy attestation.
            // Retain every weighted occurrence, including zero-weight inputs.
            unknown = true
            @vector.merged_ranking_input_count(operation)
          }
          @pipeline.TextRank(..) | @pipeline.Nearest(..) => {
            identity_charge(budget, 1)
            carrier_steps.push({
              step: index,
              operation: step.operation,
              unknown_provenance: true,
            })
            // k and authored scoring controls are not policy attestations.
            // Both corpus/candidate and query edges remain contributors.
            unknown = true
            2
          }
          @pipeline.AsOfJoin(..) => {
            identity_charge(budget, 1)
            temporal_joins.push({
              step: index,
              operation: step.operation,
              unknown_provenance: true,
            })
            // Tolerance is a literal or bound value, not a policy attestation.
            unknown = true
            2
          }
          @pipeline.Join(right~, checked~) => {
            if keyed_responses.get(index) is Some(response) {
              guard response.kind is KeyedResponse(binding) &&
                physical_equal(
                  @sourceviews.keyed_join_operation(binding.join),
                  checked,
                ) &&
                step.input == Some(@sourceviews.keyed_join_left(binding.join)) &&
                right is @pipeline.Input(input) else {
                raise ForeignOwner
              }
              let (name, _) = @pipeline.input_at(unit.pipeline, input).unwrap()
              if identity_compare(
                  name,
                  @sourceviews.declaration(response.subject.source).input_name,
                  budget,
                ) !=
                0 {
                raise ForeignOwner
              }
              retain_policy_source(response, source_ids, sources, budget)
              keyed_right = true
            }
            2
          }
          @pipeline.Append(..) | @pipeline.Set(..) | @pipeline.CrossJoin(..) =>
            2
        }
        guard @pipeline.input_occurrence_count(step) == expected else {
          raise ForeignOwner
        }
        for index_in in 0..<expected {
          identity_charge(budget, 1)
          let occurrence = @pipeline.input_occurrence_at(step, index_in).unwrap()
          edges.push({ step: index, occurrence, })
          // The right keyed response belongs to this join, not to every use of
          // its input declaration. The left edge remains a policy contributor
          // even when no left column survives the output projection.
          if !defer_model_input && (!keyed_right || index_in != 1) {
            pending.push(occurrence.target)
          }
        }
      }
      @pipeline.Input(index) => {
        if visited_inputs.contains(index) {
          continue
        }
        visited_inputs[index] = true
        let (name, _) = @pipeline.input_at(unit.pipeline, index).unwrap()
        let mut found = false
        for check in unit.source_execution {
          identity_charge(budget, 1)
          let subject = check.subject
          if subject.stage == stage &&
            check.kind is CarrierResponse &&
            identity_compare(
              @sourceviews.declaration(subject.source).input_name,
              name,
              budget,
            ) ==
            0 {
            guard subject.direct_policy is Some(_) else { return None }
            retain_policy_source(check, source_ids, sources, budget)
            found = true
            break
          }
        }
        if found {
          continue
        }
        for interface in unit.interfaces {
          identity_charge(budget, 1)
          if identity_compare(interface.input_name, name, budget) != 0 {
            continue
          }
          guard @context.result_import_type_site(interface.row).requirement
            is @context.Result(_, producer, port) else {
            raise ForeignOwner
          }
          guard producers is Some(completed) else { return None }
          for prior_stage, prior in completed {
            identity_charge(budget, 1)
            if !physical_equal(prior.source, producer) {
              continue
            }
            guard physical_equal(
                @context.core_contract_identity(prior.contract_inventory),
                @context.core_contract_identity(unit.contract_inventory),
              ) &&
              prior.definition_cid == interface.producer_unit_definition_cid else {
              raise ForeignOwner
            }
            for output in prior.publications {
              identity_charge(budget, 1)
              let result = @context.publication_row_limit_result(
                output.selection,
              )
              if !physical_equal(
                  @publication.port_result(result.port),
                  @publication.port_result(@results.input_port(port)),
                ) {
                continue
              }
              let target = @publication.target(
                @publication.port_result(result.port),
              )
              let analyze_parent = match (infer_input, output.source_policy) {
                (Some(_), Some(policy)) =>
                  policy.sources.is_empty() ||
                  policy.effective.classification == @environment.Unknown
                (Some(_), None) => true
                (None, None) =>
                  prior.source_execution.is_empty() && import_depth > 0
                (None, Some(_)) => false
              }
              if infer_input is Some(_) || analyze_parent {
                guard prior_stage < stage &&
                  @pipeline.input_producer(unit.pipeline, index)
                  is Some(produced) &&
                  physical_equal(
                    @pipeline.producer_pipeline(produced),
                    prior.pipeline,
                  ) &&
                  @pipeline.producer_target(produced) == target else {
                  raise ForeignOwner
                }
              }
              let parent = if analyze_parent {
                // Follow the exact export with the same work and depth budget.
                // A public Result with no Source may have no saved policy.
                if import_depth == 0 {
                  raise BudgetExceeded
                }
                let child = infer_input.map(walk => {
                  producers: walk.producers,
                  seen: walk.seen,
                  result_dependencies: walk.result_dependencies,
                  seen_result_dependencies: walk.seen_result_dependencies,
                  receiving_import: match walk.receiving_import {
                    Some(original) => Some(original)
                    None => Some((index, interface))
                  },
                  local_evidence: NotClosed,
                  has_models: false,
                })
                let analyzed = prepare_target_source_policy(
                  prior,
                  prior_stage,
                  target,
                  budget,
                  producers=Some(completed),
                  infer_input=child,
                  import_depth=import_depth - 1,
                )
                if infer_input is Some(walk) && child is Some(child) {
                  walk.has_models = walk.has_models || child.has_models
                  if child.local_evidence is (ClosedProven | ClosedUnproven) {
                    // A checked local producer retains its authored values.
                    local_import = true
                    unknown = unknown || child.local_evidence is ClosedUnproven
                    found = true
                    break
                  }
                }
                analyzed
              } else {
                output.source_policy
              }
              guard parent is Some(parent) else { return None }
              imports.push({ input: index, publication: output, })
              imported_unknown = imported_unknown || parent.unknown_provenance
              unknown = unknown || parent.unknown_values
              for check in parent.sources {
                retain_policy_source(check, source_ids, sources, budget)
              }
              found = true
              break
            }
            if !found {
              return None
            }
            break
          }
          if !found {
            raise ForeignOwner
          }
          break
        }
        if !found {
          for i in 0..<@context.local_input_closure_count(unit.local_inputs) {
            identity_charge(budget, 1)
            let check = @context.local_input_closure_at(unit.local_inputs, i).unwrap()
            let subject = check.subject
            if subject.stage == stage &&
              subject.target == target &&
              physical_equal(subject.pipeline, unit.pipeline) {
              locals.push(check)
              found = true
              unknown = true
            }
          }
        }
        if !found {
          return None
        }
      }
    }
  }
  let unproven = unknown || unknown_predicates_or_labels || imported_unknown
  if infer_input is Some(walk) &&
    sources.is_empty() &&
    locals.is_empty() &&
    !walk.has_models &&
    (!generators.is_empty() || local_import) {
    walk.local_evidence = if unproven { ClosedUnproven } else { ClosedProven }
    return None
  }
  let occurrences : Array[SourcePolicyOccurrence] = []
  for source in sources {
    identity_charge(budget, 1)
    occurrences.push(
      match source.kind {
        KeyedResponse(_) => KeyedResponsePolicy(source)
        _ => DirectPolicy(source.subject.direct_policy.unwrap())
      },
    )
  }
  let effective = prepare_effective_policy(
    occurrences,
    unproven ||
    (
      checked_authored_literals &&
      publication_authored_value_unknown(model_egress, true)
    ),
    budget,
    model_egress~,
  )
  let writer = identity_writer(budget)
  emit_effective_policy(effective, writer) catch {
    e => raise Encoding(e)
  }
  let cid = identity_finish(budget, writer)
  {
    policy: if sources.length() == 1 {
      sources[0].subject.direct_policy
    } else {
      None
    },
    prerequisite: if sources.length() == 1 {
      Some(sources[0])
    } else {
      None
    },
    imported_publication: if imports.length() == 1 {
      Some(imports[0].publication)
    } else {
      None
    },
    effective,
    cid,
    target: original,
    unknown_provenance: effective.unknown_provenance,
    unknown_values: unknown,
    predicates,
    slices,
    sources,
    imports,
    edges,
    generators,
    locals,
    copies,
    derivations,
    groups,
    pivots,
    analytics,
    lags,
    unpivots,
    json_picks,
    unnests,
    top_ks,
    watermarks,
    nests,
    temporal_joins,
    carrier_steps,
    model_steps,
  }
  |> Some
}

///|
fn retain_policy_source(
  check : SourceExecution,
  seen : Map[String, Bool],
  sources : Array[SourceExecution],
  budget : IdentityBudget,
) -> Unit raise UnitBuildFailure {
  identity_charge(budget, 1)
  let key = check.subject.stage.to_string() +
    ":" +
    check.subject.input.to_string() +
    (match check.kind {
      KeyedResponse(binding) => ":join:" + binding.index.to_string()
      _ => ""
    })
  identity_charge(budget, key.length())
  if !seen.contains(key) {
    seen[key] = true
    sources.push(check)
  }
}

///|
pub fn publication_source_policy(
  value : PublicationExecution,
) -> PublicationSourcePolicy? {
  value.source_policy
}
