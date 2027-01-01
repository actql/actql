///|
/// Compilation material for one checked Content barrier. The original input
/// fragment remains pure AoA; byte generation, policy and custody do not become
/// a synthetic REL.serialize operation or a caller-created Values completion.
pub struct ClientSerializationPlanGraph {
  owner : PreparedClientProgram
  task : Int32
  step : Int32
  barrier : @lower.PreparedSerialization
  input : ClientTaskFragmentNode
  output : ClientTaskFragmentNode
  graph : ClientTaskPlanGraph
  policy : @publication.CapturedEffectDependencyBody
  max_rows : Int32
  max_bytes : Int32
  // Keep the issuer's immutable component parts for the same Request compiler.
  // They are not reconstructed from saved wire or a copied Graph holder.
  priv original_graph : ClientTaskPlanGraph
  priv model_producer : ClientInferPlanGraph?
  priv result_receiver : ClientContentResultReceiver?
  priv direct_sources : ClientSerializationDirectSources?
  priv graph_nodes : Array[@canonical.CanonicalValue]
  priv graph_edges : Array[@canonical.CanonicalValue]
  priv graph_roots : Array[@canonical.CanonicalValue]
  priv graph_wire_bytes : Int32
  priv graph_wire_nodes : Int32
  priv graph_wire_depth : Int32
}

///|
priv struct ClientSerializationDirectSources {
  occurrences : ClientDirectAcquisitionOccurrences
  upstream : ClientSerializationUpstream
  unknown_source : Bool
}

///|
priv enum ClientSerializationUpstream {
  IndependentProducers(Map[Int32, ClientSerializationUpstreamBinding])
  CheckedGraphProducers
}

///|
priv struct ClientSerializationUpstreamBinding {
  edge : @strategy.DataEdge
  declaration : Int32
  acquisition : Int32?
}

///|
/// Read terminal generation bounds from the original checked Host policy.
/// The byte limit also bounds rows when each record carries a newline.
pub fn prepared_client_terminal_serialization_ceilings(
  owner : PreparedClientProgram,
) -> (Int32, Int32)? {
  read_client_content_bounds(owner, true).to_option()
}

///|
// Use the sealed scalar policy already admitted by Check. Its closed
// inventory is bounded independently of the Content constructor. Terminal
// Model generation retains its existing rows-from-bytes fallback.
fn read_client_content_bounds(
  owner : PreparedClientProgram,
  rows_from_bytes : Bool,
) -> Result[(Int32, Int32), ClientSerializationEffectPlanIssue] {
  let policy = @checked.checked_host_capacity_policy(
    @strategy.graph_program(owner.graph),
  )
  let rows = "max_artifact_rows"
  let bytes = "max_artifact_bytes"
  if rows_from_bytes {
    read_client_content_ceiling(policy, bytes, None).bind(byte_limit => {
      read_client_content_ceiling(policy, rows, Some(byte_limit)).map(row_limit => {
        (row_limit, byte_limit)
      })
    })
  } else {
    read_client_content_ceiling(policy, rows, None).bind(row_limit => {
      read_client_content_ceiling(policy, bytes, None).map(byte_limit => {
        (row_limit, byte_limit)
      })
    })
  }
}

///|
fn read_client_content_ceiling(
  policy : @capacity_policy.Policy,
  field : String,
  fallback : Int32?,
) -> Result[Int32, ClientSerializationEffectPlanIssue] {
  guard @capacity_policy.ceiling(policy, field) is Some(original) else {
    return match fallback {
      Some(value) => Ok(value)
      None => Err(MissingCeiling(field))
    }
  }
  let value = @capacity_policy.ceiling_value(original)
  if value >= 0L && value <= 2147483647L {
    Ok(value.to_int())
  } else {
    Err(InvalidCeiling(field))
  }
}

///|
// The same immutable original read used by the Model component. This is DATA
// for compiler construction, not current authority or physical backing. The
// constructor caller retains the complete component before using these parts.
fn client_serialization_graph_original_parts(
  value : ClientSerializationPlanGraph,
  owner : PreparedClientProgram,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> (
  Array[@canonical.CanonicalValue],
  Array[@canonical.CanonicalValue],
  Array[@canonical.CanonicalValue],
)? {
  if !physical_equal(value.owner, owner) ||
    !physical_equal(value.graph, value.original_graph) ||
    max_wire_bytes <= 0 ||
    max_nodes <= 0 ||
    max_depth <= 0 ||
    value.graph_wire_bytes > max_wire_bytes ||
    value.graph_wire_nodes > max_nodes ||
    value.graph_wire_depth > max_depth {
    return None
  }
  Some((value.graph_nodes, value.graph_edges, value.graph_roots))
}

///|
pub(all) enum ClientSerializationPlanGraphIssue {
  InvalidLimits
  UnsupportedGraph
  UnsupportedOrder
  Policy(ClientCompiledRunIssue)
  PolicyClosure(@checked.LocalDependencyBodyIssue)
  SourcePolicy(@checked.UnitBuildFailure)
  Preparation(ClientSerializationPreparationIssue)
  Input(ClientSerializationPrefixIssue)
  Root(ClientResultPlanPartsIssue)
  Encoding
}

///|
pub fn client_serialization_plan_graph_wire(
  value : ClientSerializationPlanGraph,
) -> String {
  value.graph.wire
}

///|
pub fn client_serialization_plan_graph_coordinates(
  value : ClientSerializationPlanGraph,
) -> (Int32, Int32) {
  (value.task, value.step)
}

///|
/// The component's graph and operand belong to the original checked Program.
pub fn client_serialization_plan_matches_program(
  component : ClientSerializationPlanGraph,
  prepared : PreparedClientProgram,
) -> Bool {
  physical_equal(component.owner, prepared) &&
  physical_equal(component.graph, component.original_graph) &&
  @lower.serialization_step(component.barrier) == component.step &&
  client_serialization_original_input(
    prepared.graph,
    component.task,
    component.barrier,
  )
  is Some(_)
}

///|
/// Borrow the ordinary Direct inventory proved by this exact component. No
/// capture, read grant or completion is issued by this accessor.
pub fn client_serialization_plan_direct_occurrences(
  component : ClientSerializationPlanGraph,
  prepared : PreparedClientProgram,
) -> ClientDirectAcquisitionOccurrences? {
  guard physical_equal(component.owner, prepared) &&
    physical_equal(component.graph, component.original_graph) else {
    return None
  }
  component.direct_sources.map(selection => selection.occurrences)
}

///|
/// Read the retained receiving port, target and acquisition position for one
/// original producer. An absent acquisition proves this producer has no
/// checked Source input. An absent binding covers no producer.
pub fn client_serialization_plan_upstream_input(
  component : ClientSerializationPlanGraph,
  prepared : PreparedClientProgram,
  producer : Int32,
) -> (Int32, @pipeline.Target, Int32?)? {
  guard physical_equal(component.owner, prepared) &&
    physical_equal(component.graph, component.original_graph) &&
    component.direct_sources is Some(original) &&
    original.upstream is IndependentProducers(upstream) &&
    upstream.get(producer) is Some(binding) else {
    return None
  }
  Some((binding.declaration, binding.edge.target, binding.acquisition))
}

///|
/// Borrow the standalone Whole prefix only when every edge can execute its
/// producer independently. The ordinary graph owns the other Result edges.
pub fn client_serialization_plan_upstream_inputs(
  component : ClientSerializationPlanGraph,
  prepared : PreparedClientProgram,
) -> Iter[(Int32, (Int32, @pipeline.Target, Int32?))]? {
  guard physical_equal(component.owner, prepared) &&
    physical_equal(component.graph, component.original_graph) &&
    component.direct_sources is Some(original) &&
    original.upstream is IndependentProducers(upstream) else {
    return None
  }
  Some(
    upstream
    .iter()
    .map(pair => {
      let (producer, binding) = pair
      (
        producer,
        (binding.declaration, binding.edge.target, binding.acquisition),
      )
    }),
  )
}

///|
/// Terminal Content belongs to the checked Task that owns its barrier.
/// Acquired inputs and Model components still require their real producer
/// bindings; this issuer never fabricates them.
/// Host ceilings are plan-bound quantities, not proof of an actual row count.
pub fn issue_prepared_client_serialization_plan_graph(
  owner : PreparedClientProgram,
  task : Int32,
  step : Int32,
  source_free_policy : @publication.CapturedEffectDependencyBody,
  max_rows : Int32,
  max_bytes : Int32,
  max_preparation_work : Int32,
  sequence_limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientSerializationPlanGraph, ClientSerializationPlanGraphIssue] {
  issue_source_free_client_serialization_plan_graph(
    owner, task, step, source_free_policy, max_rows, max_bytes, max_preparation_work,
    sequence_limits, max_wire_bytes, max_nodes, max_depth, true,
  )
}

///|
/// A checked intermediate component has no invented public Result roots.
/// Its caller must incorporate the actual Content port and dependency edges
/// into the enclosing Plan, and retain this owner through physical generation.
/// This is not standalone Run admission or permission to publish that prefix.
pub fn issue_prepared_client_serialization_plan_component(
  owner : PreparedClientProgram,
  task : Int32,
  step : Int32,
  source_free_policy : @publication.CapturedEffectDependencyBody,
  max_rows : Int32,
  max_bytes : Int32,
  max_preparation_work : Int32,
  sequence_limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientSerializationPlanGraph, ClientSerializationPlanGraphIssue] {
  issue_source_free_client_serialization_plan_graph(
    owner, task, step, source_free_policy, max_rows, max_bytes, max_preparation_work,
    sequence_limits, max_wire_bytes, max_nodes, max_depth, false,
  )
}

///|
fn issue_source_free_client_serialization_plan_graph(
  owner : PreparedClientProgram,
  task : Int32,
  step : Int32,
  source_free_policy : @publication.CapturedEffectDependencyBody,
  max_rows : Int32,
  max_bytes : Int32,
  max_preparation_work : Int32,
  sequence_limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  include_results : Bool,
) -> Result[ClientSerializationPlanGraph, ClientSerializationPlanGraphIssue] {
  if max_rows < 0 ||
    max_bytes < 0 ||
    max_wire_bytes <= 0 ||
    max_nodes <= 0 ||
    max_depth <= 0 {
    return Err(InvalidLimits)
  }
  if @strategy.graph_task_interval(owner.graph, task) is None ||
    !@strategy.graph_source_free_inputs_complete(owner.graph) ||
    (include_results && @strategy.graph_program_has_effects(owner.graph)) {
    return Err(UnsupportedGraph)
  }
  issue_client_serialization_plan_graph_with_source_free_policy(
    owner,
    task,
    step,
    source_free_policy,
    max_rows,
    max_bytes,
    max_preparation_work,
    sequence_limits,
    max_wire_bytes,
    max_nodes,
    max_depth,
    include_results~,
  )
}

///|
// The explicit source-free policy binds the generated Content before any
// dispatch. It never replaces a checked acquired Source closure.
fn issue_client_serialization_plan_graph_with_source_free_policy(
  owner : PreparedClientProgram,
  task : Int32,
  step : Int32,
  source_free_policy : @publication.CapturedEffectDependencyBody,
  max_rows : Int32,
  max_bytes : Int32,
  max_preparation_work : Int32,
  sequence_limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  include_results~ : Bool,
  model_input~ : ClientTaskFragmentNode? = None,
) -> Result[ClientSerializationPlanGraph, ClientSerializationPlanGraphIssue] {
  let policy = match
    admit_source_free_result_policy_body(
      @publication.captured_effect_dependency_body_cid(source_free_policy),
      @publication.captured_effect_dependency_body_json(source_free_policy),
      max_wire_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Policy(issue))
  }
  issue_client_serialization_plan_graph_with_policy(
    owner,
    task,
    step,
    policy,
    max_rows,
    max_bytes,
    max_preparation_work,
    sequence_limits,
    max_wire_bytes,
    max_nodes,
    max_depth,
    include_results~,
    model_input~,
  )
}

///|
/// Bind an acquired component to its checked complete Source policy closure.
/// Capture and physical completion remain mandatory at execution/Invocation;
/// a Plan does not manufacture observations or authorize provider I/O.
pub fn issue_prepared_client_acquired_serialization_plan_graph(
  owner : PreparedClientProgram,
  task : Int32,
  step : Int32,
  max_rows : Int32,
  max_bytes : Int32,
  max_preparation_work : Int32,
  sequence_limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientSerializationPlanGraph, ClientSerializationPlanGraphIssue] {
  issue_acquired_client_serialization_plan_graph(
    owner, task, step, max_rows, max_bytes, max_preparation_work, sequence_limits,
    max_wire_bytes, max_nodes, max_depth, true,
  )
}

///|
/// Retain the complete acquired policy closure for an intermediate Content
/// barrier. No public Result is invented; the enclosing consumer must supply
/// its real dependency and completion evidence under this original owner.
pub fn issue_prepared_client_acquired_serialization_plan_component(
  owner : PreparedClientProgram,
  task : Int32,
  step : Int32,
  max_rows : Int32,
  max_bytes : Int32,
  max_preparation_work : Int32,
  sequence_limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
) -> Result[ClientSerializationPlanGraph, ClientSerializationPlanGraphIssue] {
  issue_acquired_client_serialization_plan_graph(
    owner,
    task,
    step,
    max_rows,
    max_bytes,
    max_preparation_work,
    sequence_limits,
    max_wire_bytes,
    max_nodes,
    max_depth,
    false,
    effect_component=@strategy.graph_program_has_effects(owner.graph),
  )
}

///|
fn issue_acquired_client_serialization_plan_graph(
  owner : PreparedClientProgram,
  task : Int32,
  step : Int32,
  max_rows : Int32,
  max_bytes : Int32,
  max_preparation_work : Int32,
  sequence_limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  include_results : Bool,
  effect_component~ : Bool = false,
  model_input~ : ClientInferPlanGraph? = None,
) -> Result[ClientSerializationPlanGraph, ClientSerializationPlanGraphIssue] {
  if max_rows < 0 ||
    max_bytes < 0 ||
    max_wire_bytes <= 0 ||
    max_nodes <= 0 ||
    max_depth <= 0 {
    return Err(InvalidLimits)
  }
  if @strategy.graph_source_free_inputs_complete(owner.graph) ||
    (@strategy.graph_program_has_effects(owner.graph) && !effect_component) {
    return Err(UnsupportedGraph)
  }
  guard @strategy.graph_task_unit_index(owner.graph, task) is Some(unit) else {
    return Err(UnsupportedGraph)
  }
  let selected = @checked.prepare_serialization_output_source_policy(
    @strategy.graph_program(owner.graph),
    unit,
    step,
    max_preparation_work,
    max_wire_bytes,
    max_nodes,
    max_depth,
  ) catch {
    @checked.BudgetExceeded =>
      return Err(PolicyClosure(@checked.BudgetExceeded))
    @checked.Encoding(issue) =>
      return Err(PolicyClosure(@checked.Encoding(issue)))
    issue => return Err(SourcePolicy(issue))
  }
  guard selected is Some(selected) else {
    return Err(PolicyClosure(@checked.MissingDependency))
  }
  // A Model supplies the original completed relation on its checked data
  // edge. Otherwise the checked policy selects the original Source ports.
  let direct_sources = if model_input is Some(_) {
    None
  } else {
    client_serialization_direct_source_coverage(
      owner, task, unit, selected, max_preparation_work,
    )
  }
  if model_input is Some(model) {
    guard physical_equal(model.owner, owner) &&
      client_terminal_model_content_coordinates(model.occurrence) ==
      Some((task, step)) &&
      @strategy_view.checked_operand_provenance(owner.graph, task, step, 0)
      is Ok(provenance) &&
      provenance.reaches_step(model.stage, model.source_ordinal) &&
      (if model.stage == unit {
        // The checked operand selects the producer. Its upstream Models also
        // contribute to the policy, so match the producer's occurrence.
        for index in 0..<@checked.publication_policy_model_step_count(selected) {
          if @checked.publication_policy_model_step_at(selected, index)
            is Some(checked) &&
            checked.step == model.source_ordinal {
            break true
          }
        } nobreak {
          false
        }
      } else {
        !provenance.result_imports().is_empty() &&
        @checked.publication_policy_import_count(selected) > 0
      }) else {
      return Err(UnsupportedGraph)
    }
  } else if direct_sources is None &&
    !client_serialization_keyed_source_reaches(
      owner, task, step, max_preparation_work,
    ) {
    return Err(UnsupportedGraph)
  }
  // A component only lends its original Content and policy to its checked
  // consumer. Publishing Result roots also requires the output value proof.
  if include_results &&
    direct_sources is Some(sources) &&
    @checked.publication_policy_has_unknown_values(selected) &&
    !sources.unknown_source {
    return Err(UnsupportedGraph)
  }
  let bodies = match
    checked_client_source_policy_bodies(
      @strategy.graph_program(owner.graph),
      selected,
      max_wire_bytes,
      max_nodes,
      max_depth,
      Int32::min(max_nodes, 4096),
    ) {
    Ok(value) => value
    Err(issue) => return Err(PolicyClosure(issue))
  }
  guard !bodies.is_empty() && selected.cid == bodies[0].1 else {
    return Err(Policy(ClientCompiledRunIssue::InvalidResultPolicy))
  }
  let policy = match
    @publication.admit_catalog_effect_dependency_body(
      bodies[0].0,
      bodies[0].2,
      max_wire_bytes,
      max_nodes,
      max_depth,
    ) {
    Ok(value) => value
    Err(_) => return Err(Policy(ClientCompiledRunIssue::InvalidResultPolicy))
  }
  if @publication.captured_effect_dependency_body_cid(policy) != bodies[0].1 {
    return Err(Policy(ClientCompiledRunIssue::InvalidResultPolicy))
  }
  issue_client_serialization_plan_graph_with_policy(
    owner,
    task,
    step,
    policy,
    max_rows,
    max_bytes,
    max_preparation_work,
    sequence_limits,
    max_wire_bytes,
    max_nodes,
    max_depth,
    include_results~,
    direct_sources~,
    model_input=model_input.bind(model => {
      if client_serialization_model_output_direct(model.occurrence, task, step) {
        Some(model.output)
      } else {
        None
      }
    }),
  )
}

///|
/// The Model relation is the sole original input of this terminal Content
/// task. The coordinates convey no execution or publication authority.
pub fn client_terminal_model_content_coordinates(
  occurrence : ClientInferOccurrence,
) -> (Int32, Int32)? {
  guard client_infer_occurrence_matches(occurrence, occurrence.owner) &&
    checked_client_content_producer(occurrence.owner.graph)
    is ModelContentOutput(original) &&
    client_infer_occurrence_coordinates(occurrence) == original.model else {
    return None
  }
  Some(original.content)
}

///|
priv struct ClientTerminalModelContentProducer {
  slot : Int32
  model : (Int32, Int32, Int32)
  content : (Int32, Int32)
}

///|
priv enum CheckedClientContentProducer {
  NoContent
  RelationContent
  ModelContentInput
  ModelContentOutput(ClientTerminalModelContentProducer)
  UnsupportedContent
}

///|
/// Select the unique nearest Model on the serializer's original checked
/// input paths. The slot is the checked Model inventory position, not the
/// last Model in the Program. Ordinary and pre-Model Content stay distinct.
fn checked_client_content_producer(
  graph : @strategy.CheckedDAG,
) -> CheckedClientContentProducer {
  let (task, step) = match client_graph_serialization_occurrences(graph) {
    [] => return NoContent
    [(task, step)] => (task, step)
    _ => return UnsupportedContent
  }
  let expected = match
    @strategy_view.graph_serialization_original_models(graph, task, step) {
    Some([]) => None
    Some([(stage, step)]) => Some((stage, step))
    _ => return UnsupportedContent
  }
  // Terminal Content must have a separate receiving task with the original
  // Model result. An unbound Model cannot fall through as ordinary Content.
  let mut selected = match expected {
    None => RelationContent
    Some(_) => UnsupportedContent
  }
  let mut slot = 0
  guard visit_checked_client_infer_occurrences(graph, (
      model_task,
      stage,
      _,
      infer_step,
      preparation,
    ) => {
      if model_task != task &&
        expected == Some((stage, infer_step)) &&
        client_task_output_step(
          graph,
          model_task,
          @lower.node_count(@lower.bound_preparation(preparation)),
        )
        is Some(output) &&
        output >= infer_step &&
        @strategy.graph_stage_target_task(graph, stage, @pipeline.Step(output)) ==
        Some(model_task) {
        selected = ModelContentOutput({
          slot,
          model: (model_task, stage, infer_step),
          content: (task, step),
        })
      } else if selected is RelationContent &&
        @strategy_view.graph_model_content_input(graph, model_task, infer_step)
        is Some(input) &&
        @strategy.data_edge_producer(input.content) == task &&
        @strategy.data_edge_target(input.content) == @pipeline.Step(step) {
        selected = ModelContentInput
      }
      slot += 1
      Ok(())
    })
    is Ok(_) else {
    return UnsupportedContent
  }
  selected
}

///|
fn client_serialization_model_output_direct(
  occurrence : ClientInferOccurrence,
  task : Int32,
  step : Int32,
) -> Bool {
  let graph = occurrence.owner.graph
  client_task_receives_serialization_input(graph, task, step) &&
  @strategy.graph_task_owner(graph, task) is Some(owner) &&
  physical_equal(owner, occurrence.preparation) &&
  client_infer_occurrence_output_step(occurrence) is Some(output) &&
  graph
  .data_iter()
  .any(edge => {
    edge.consumer == task &&
    edge.operation_input == Some((step, 0)) &&
    edge.producer == occurrence.task &&
    edge.target == @pipeline.Step(output)
  })
}

///|
/// A selected Content operation borrows the checked input of its order plan.
pub fn client_serialization_relation_producer(
  graph : @strategy.CheckedDAG,
  task : Int32,
  barrier : @lower.PreparedSerialization,
) -> (Int32, Int32)? {
  client_selected_relation_producer(
    graph,
    task,
    @lower.serialization_owner(barrier),
    @lower.serialization_step(barrier),
    @pipeline.serialization_order_input(@lower.serialization_order(barrier)),
  )
}

///|
/// Resolve the original checked operand. An external Step needs its exact
/// producer edge. A declared input needs the operation's checked receiving
/// slot. A Step inside the receiving Task stays in its own prefix.
pub fn client_serialization_original_input(
  graph : @strategy.CheckedDAG,
  task : Int32,
  barrier : @lower.PreparedSerialization,
) -> (@pipeline.Target, (Int32, Int32)?)? {
  checked_client_serialization_input(graph, task, barrier).map(original => {
    (original.target, original.producer)
  })
}

///|
priv struct CheckedClientSerializationInput {
  target : @pipeline.Target
  producer : (Int32, Int32)?
  receiving_slot : Int32?
}

///|
fn checked_client_serialization_input(
  graph : @strategy.CheckedDAG,
  task : Int32,
  barrier : @lower.PreparedSerialization,
) -> CheckedClientSerializationInput? {
  let step = @lower.serialization_step(barrier)
  guard @strategy.graph_task_owner(graph, task) is Some(owner) &&
    physical_equal(owner, @lower.serialization_owner(barrier)) &&
    @strategy.graph_task_unit_index(graph, task) is Some(stage) &&
    @strategy.graph_stage_operation_task(graph, stage, step) == Some(task) else {
    return None
  }
  let target = @pipeline.serialization_order_input(
    @lower.serialization_order(barrier),
  )
  match target {
    @pipeline.Step(source) => {
      guard source < step &&
        @strategy.graph_stage_operation_task(graph, stage, source)
        is Some(producer) else {
        return None
      }
      let receiving_slot = if client_task_receives_serialization_input(
          graph, task, step,
        ) {
        Some(0)
      } else {
        None
      }
      if producer == task {
        Some({ target, producer: None, receiving_slot, })
      } else {
        guard client_serialization_relation_producer(graph, task, barrier)
          is Some(original) &&
          original == (producer, source) else {
          return None
        }
        Some({ target, producer: Some(original), receiving_slot, })
      }
    }
    @pipeline.Input(_) => {
      guard @strategy_view.graph_task_operation_receiving_slot(
          graph, task, owner, step, 0,
        )
        is Some(slot) else {
        return None
      }
      Some({ target, producer: None, receiving_slot: Some(slot), })
    }
  }
}

///|
/// A selected Model readmits the completion of its original Relation input.
pub fn client_infer_relation_producer(
  occurrence : ClientInferOccurrence,
) -> (Int32, Int32)? {
  if client_infer_content_input(occurrence) is Some(input) &&
    @strategy.data_edge_target(input.receiver) is @pipeline.Step(step) {
    return Some((@strategy.data_edge_producer(input.receiver), step))
  }
  let graph = occurrence.owner.graph
  let target = occurrence.input.provenance.operand_target()
  guard target is @pipeline.Step(step) &&
    client_infer_occurrence_operand_edge(occurrence, graph) is Some((_, edge)) &&
    @strategy.data_edge_operation_input(edge) == Some((occurrence.step, 0)) &&
    @strategy.data_edge_target(edge) == target &&
    @strategy.graph_task_target(graph, @strategy.data_edge_producer(edge)) ==
    Some(target) &&
    @strategy.graph_task_owner(graph, @strategy.data_edge_producer(edge))
    is Some(producer) &&
    physical_equal(producer, occurrence.preparation) else {
    return None
  }
  Some((@strategy.data_edge_producer(edge), step))
}

///|
/// Resolve the original serializer on this Model's unary input path. Crossing
/// a selected task requires the original Relation edge, even in the same Stage.
pub fn client_infer_input_content_coordinates(
  occurrence : ClientInferOccurrence,
) -> (Int32, Int32)? {
  guard client_infer_content_input(occurrence) is Some(input) &&
    @strategy.data_edge_target(input.content) is @pipeline.Step(step) else {
    return None
  }
  Some((@strategy.data_edge_producer(input.content), step))
}

///|
fn client_infer_content_input(
  occurrence : ClientInferOccurrence,
) -> @strategy_view.CheckedModelContentInput? {
  guard client_infer_occurrence_matches(occurrence, occurrence.owner) else {
    return None
  }
  @strategy_view.graph_model_content_input(
    occurrence.owner.graph,
    occurrence.task,
    occurrence.step,
  )
}

///|
fn checked_client_infer_occurrence(
  owner : PreparedClientProgram,
  input : CheckedInferInput,
) -> ClientInferOccurrence {
  {
    owner,
    task: input.task,
    stage: input.stage,
    step: input.step,
    preparation: input.preparation,
    input,
  }
}

///|
/// The original checked input path is already retained by the occurrence.
/// Consumers borrow the separately issued Content producer at that position.
fn client_infer_content_original_matches(
  occurrence : ClientInferOccurrence,
  content : ClientSerializationPlanGraph,
) -> Bool {
  physical_equal(content.owner, occurrence.owner) &&
  client_infer_content_input(occurrence) is Some(input) &&
  @strategy.data_edge_producer(input.content) == content.task &&
  @strategy.data_edge_target(input.content) == @pipeline.Step(content.step) &&
  content.task < occurrence.task &&
  @strategy.graph_task_owner(occurrence.owner.graph, content.task)
  is Some(owner) &&
  physical_equal(@lower.serialization_owner(content.barrier), owner) &&
  content.graph_roots.is_empty()
}

///|
/// Only a single exact DAG edge can lend its original Relation port.
fn client_selected_relation_producer(
  graph : @strategy.CheckedDAG,
  task : Int32,
  owner : @lower.BoundPrepared,
  step : Int32,
  target : @pipeline.Target,
) -> (Int32, Int32)? {
  guard client_selected_relation_edge(graph, task, owner, step, target)
    is Some(edge) &&
    @strategy.data_edge_target(edge) is @pipeline.Step(producer) else {
    return None
  }
  Some((@strategy.data_edge_producer(edge), producer))
}

///|
fn client_selected_relation_edge(
  graph : @strategy.CheckedDAG,
  task : Int32,
  owner : @lower.BoundPrepared,
  step : Int32,
  target : @pipeline.Target,
) -> @strategy.DataEdge? {
  guard target is @pipeline.Step(_) &&
    @strategy_view.graph_task_operation_receiving_slot(
      graph, task, owner, step, 0,
    )
    is Some(slot) else {
    return None
  }
  let mut original = None
  for edge in graph.data_iter() {
    if edge.consumer == task &&
      edge.input == slot &&
      edge.operation_input == Some((step, 0)) {
      guard original is None &&
        edge.target == target &&
        @strategy.graph_task_target(graph, edge.producer) == Some(target) &&
        @strategy.graph_task_owner(graph, edge.producer) is Some(producer) &&
        physical_equal(producer, owner) else {
        return None
      }
      original = Some(edge)
    }
  }
  original
}

///|
/// A Source route may prepare inputs for the same unique Model and Content
/// edge that the compiler will bind to the original components.
pub fn checked_client_has_terminal_model_content(
  graph : @strategy.CheckedDAG,
) -> Bool {
  checked_client_content_producer(graph) is ModelContentOutput(_)
}

///|
fn client_task_terminal_model_content_binding(
  compilation : ClientTaskCompilation,
) -> (Int32, ClientInferPlanGraph, ClientSerializationPlanGraph)? {
  guard compilation.serialization is Some(content) &&
    content.model_producer is Some(model) &&
    physical_equal(model.owner, compilation.owner) &&
    physical_equal(content.owner, compilation.owner) &&
    checked_client_content_producer(compilation.owner.graph)
    is ModelContentOutput(original) &&
    original.model == client_infer_occurrence_coordinates(model.occurrence) &&
    original.content == (content.task, content.step) &&
    compilation.infers.get(original.slot) is Some(issued) &&
    physical_equal(issued, model) else {
    return None
  }
  Some((original.slot, model, content))
}

///|
/// Read the terminal Content component from the same checked Model output.
/// An upstream serialization prefix belongs to the Model component itself.
pub fn client_task_compilation_terminal_model_content(
  compilation : ClientTaskCompilation,
) -> ClientSerializationPlanGraph? {
  client_task_terminal_model_content_binding(compilation).map(binding => {
    binding.2
  })
}

///|
/// The producer slot belongs to the compiler's original ordered inventory.
/// An independently issued Model Graph cannot supply this Content input.
pub fn client_compiled_run_terminal_model_content(
  compiled : ClientCompiledRun,
) -> (Int32, ClientInferPlanGraph, ClientSerializationPlanGraph)? {
  let tasks = match compiled.compilation {
    Tasks(original) => original
    Effects(original) => original.compilation.compiled
  }
  client_task_terminal_model_content_binding(tasks)
}

///|
priv struct ClientContentResultReceiver {
  graph : @strategy.CheckedDAG
  task : Int32
  slot : Int32
}

///|
priv enum ClientSerializationGraphInput {
  ConstructPrefix
  BorrowedModel
  BorrowedOperand(ClientContentResultReceiver)
  SortBorrowedOperand(ClientContentResultReceiver)
}

///|
fn ClientSerializationGraphInput::constructs_prefix(self : Self) -> Bool {
  self is (ConstructPrefix | SortBorrowedOperand(_))
}

///|
fn ClientSerializationGraphInput::result_receiver(
  self : Self,
) -> ClientContentResultReceiver? {
  match self {
    ConstructPrefix | BorrowedModel => None
    BorrowedOperand(receiver) | SortBorrowedOperand(receiver) => Some(receiver)
  }
}

///|
/// Select the checked input and its receiving slot for both construction phases.
fn select_client_serialization_graph_input(
  graph : @strategy.CheckedDAG,
  task : Int32,
  barrier : @lower.PreparedSerialization,
  from_model : Bool,
) -> ClientSerializationGraphInput? {
  guard checked_client_serialization_input(graph, task, barrier) is Some(input) else {
    return None
  }
  if from_model {
    Some(BorrowedModel)
  } else if input.receiving_slot is Some(slot) {
    let receiver = ClientContentResultReceiver::{ graph, task, slot, }
    if @pipeline.serialization_sort(@lower.serialization_checked(barrier))
      is Some(_) {
      Some(SortBorrowedOperand(receiver))
    } else {
      Some(BorrowedOperand(receiver))
    }
  } else {
    Some(ConstructPrefix)
  }
}

///|
/// Use the checked receiving operand before choosing the executable prefix.
/// A borrowed operand supplies the sort, so only the sort operation is emitted.
fn client_serialization_prefix_steps(
  graph : @strategy.CheckedDAG,
  task : Int32,
  barrier : @lower.PreparedSerialization,
) -> Result[(Int32, Int32, Int32?), ClientSerializationPrefixIssue] {
  guard @strategy.graph_task_interval(graph, task) is Some(interval) else {
    return Err(Fragment(MissingTask))
  }
  guard checked_client_serialization_input(graph, task, barrier) is Some(input) else {
    return Err(ExternalInput)
  }
  let step = @lower.serialization_step(barrier)
  let sorted = @pipeline.serialization_sort(
      @lower.serialization_checked(barrier),
    )
    is Some(_)
  if sorted && input.receiving_slot is Some(_) {
    return Ok((step, step, Some(step)))
  }
  guard input.target is Step(terminal) &&
    (terminal >= interval.first || input.receiving_slot is Some(_)) else {
    return Err(ExternalInput)
  }
  if sorted {
    Ok((step, step, None))
  } else {
    Ok((terminal, step - 1, None))
  }
}

///|
fn client_task_receives_serialization_input(
  graph : @strategy.CheckedDAG,
  task : Int32,
  step : Int32,
) -> Bool {
  @strategy.graph_task_input_origin_at(graph, task, 0) ==
  Some(@execution.OperationOperand(step, 0))
}

///|
fn client_serialization_node_id(task : Int32, step : Int32) -> String {
  "task_" + task.to_string() + "_serialize_" + step.to_string()
}

///|
/// The checked policy follows the original Source occurrences through each
/// declared Result port. Keep the original acquisition order independently
/// of the execution route that supplies those ports.
fn client_serialization_direct_source_coverage(
  owner : PreparedClientProgram,
  task : Int32,
  unit : Int32,
  policy : @checked.PublicationSourcePolicy,
  max_work : Int32,
) -> ClientSerializationDirectSources? {
  let checks = @checked.source_execution_count(
    @strategy.graph_program(owner.graph),
  )
  let count = @checked.publication_policy_source_count(policy)
  guard count > 0 &&
    max_work > 0 &&
    checks <= max_work &&
    count <= (max_work - checks) / 3 &&
    client_direct_observations_cover_sources(owner, count) else {
    return None
  }
  let remaining = Ref(max_work - checks - 3 * count)
  guard select_client_direct_acquisition_occurrences_owned(
      DirectPure(owner),
      owner,
      remaining,
    )
    is Ok(occurrences) &&
    client_direct_acquisition_occurrence_count(occurrences) == count else {
    return None
  }
  let inputs : Map[(Int32, Int32), @checked.SourceExecution] = Map([])
  let mut unknown_source = false
  for index in 0..<count {
    guard @checked.publication_policy_source_at(policy, index) is Some(check) &&
      @checked.source_execution_kind(check) is @checked.CarrierResponse else {
      return None
    }
    let subject = @checked.source_execution_subject(check)
    guard subject.request is @acquisition.Direct(_, _) &&
      subject.direct_policy is Some(source_policy) &&
      !inputs.contains((subject.stage, subject.input)) else {
      return None
    }
    inputs.set((subject.stage, subject.input), check)
    unknown_source = unknown_source || source_policy.unknown_provenance
  }
  // Acquisition coverage selects the checked originals. The caller retains
  // the checked policy, including unknown classification and its identity.
  let mut earlier_stage = false
  for index in 0..<count {
    guard client_direct_acquisition_occurrence_at(occurrences, index)
      is Some((stage, input, _)) &&
      inputs.get((stage, input)) is Some(original) &&
      physical_equal(original, occurrences.checks[index]) else {
      return None
    }
    earlier_stage = earlier_stage || stage != unit
  }
  if !client_serialization_direct_import_closure(policy, remaining) {
    return None
  }
  // The retained Whole-input prefix executor can borrow this direct port
  // mapping. The ordinary graph executor binds its own checked edges.
  let upstream = if earlier_stage {
    match
      client_serialization_direct_source_imports(
        owner,
        task,
        policy,
        occurrences,
        remaining.val,
      ) {
      None => return None
      Some(original) => original
    }
  } else {
    IndependentProducers(Map([]))
  }
  Some({ occurrences, upstream, unknown_source, })
}

///|
/// The checked plan already owns local generators. Their contributions stay
/// in the effective policy, and the managed Content task still needs its real
/// completed input. Model responses and LocalInput obligations need separate
/// runtime evidence and cannot be satisfied by the Direct Source inventory.
fn client_serialization_direct_import_closure(
  policy : @checked.PublicationSourcePolicy,
  work : Ref[Int32],
) -> Bool {
  let pending = [policy]
  for index = 0; index < pending.length(); index = index + 1 {
    let original = pending[index]
    let count = @checked.publication_policy_import_count(original)
    if count > work.val ||
      @checked.publication_policy_model_step_count(original) > 0 ||
      @checked.publication_policy_local_check_count(original) > 0 {
      return false
    }
    work.val -= count
    for import_index in 0..<count {
      guard @checked.publication_policy_import_at(original, import_index)
        is Some(imported) &&
        @checked.publication_source_policy(imported.publication) is Some(parent) else {
        return false
      }
      pending.push(parent)
    }
  }
  true
}

///|
/// Borrow each checked Result import and its actual receiving slot.
/// A same-Unit Step edge lends its predecessor's result; it is not an import.
pub fn prepared_client_serialization_upstream_inputs(
  owner : PreparedClientProgram,
  task : Int32,
  step : Int32,
  count : Int32,
  max_work : Int32,
) -> ArrayView[@strategy_view.CheckedOperandResultImport]? {
  let graph = owner.graph
  let edges = @strategy.graph_data_count(graph)
  guard count > 0 &&
    count <= max_work / 4 &&
    edges <= max_work - 3 * count &&
    @strategy_view.checked_operand_provenance(graph, task, step, 0)
    is Ok(provenance) else {
    return None
  }
  let bindings : Map[Int32, (@strategy.DataEdge, @results.ResultPort)] = Map([])
  let receiving_slots = Set([])
  let imports = provenance.result_imports()
  for imported in imports {
    let edge = imported.receiver
    let slot = (edge.consumer, edge.input)
    guard !receiving_slots.contains(slot) &&
      edge.source_input is Some(declaration) &&
      edge.target is @pipeline.Step(_) &&
      client_task_edge_input(graph, edge) is Some(_) else {
      return None
    }
    receiving_slots.insert(slot)
    if bindings.get(declaration) is Some((previous, port)) {
      guard previous.producer == edge.producer &&
        previous.target == edge.target &&
        physical_equal(port, imported.port) else {
        return None
      }
    } else {
      bindings[declaration] = (edge, imported.port)
    }
  }
  if bindings.length() == count {
    Some(imports)
  } else {
    None
  }
}

///|
/// Retain the original authorization and producer policies for the very same
/// checked input table used by Source selection and prefix execution.
fn client_serialization_direct_source_imports(
  owner : PreparedClientProgram,
  task : Int32,
  policy : @checked.PublicationSourcePolicy,
  occurrences : ClientDirectAcquisitionOccurrences,
  max_work : Int32,
) -> ClientSerializationUpstream? {
  let graph = owner.graph
  let count = @checked.publication_policy_import_count(policy)
  let acquisitions = client_direct_acquisition_occurrence_count(occurrences)
  // Budget the occurrence scan, the import table and the final join before
  // lending the remaining work to checked graph edge selection.
  guard client_direct_acquisition_occurrences_match_program(occurrences, owner) &&
    acquisitions > 0 &&
    policy.target is @pipeline.Step(step) &&
    count <= max_work / 6 &&
    acquisitions <= max_work - 6 * count &&
    prepared_client_serialization_upstream_inputs(
      owner,
      task,
      step,
      count,
      max_work - 2 * count - acquisitions,
    )
    is Some(bindings) else {
    return None
  }
  let original_sources : Map[(Int32, Int32), Int32] = Map([])
  for index in 0..<acquisitions {
    guard client_direct_acquisition_occurrence_at(occurrences, index)
      is Some((stage, input, producer)) &&
      !original_sources.contains((stage, input)) &&
      @strategy.graph_task_unit_index(graph, producer) == Some(stage) else {
      return None
    }
    original_sources[(stage, input)] = index
  }
  let imports = Map([])
  for index in 0..<count {
    let imported = @checked.publication_policy_import_at(policy, index).unwrap()
    guard !imports.contains(imported.input) else { return None }
    imports[imported.input] = imported.publication
  }
  let mut upstream = IndependentProducers(Map([]))
  let checked_declarations = Set([])
  let covered = Set([])
  let mut remaining = max_work -
    5 * count -
    acquisitions -
    @strategy.graph_data_count(graph)
  for binding in bindings {
    let edge = binding.receiver
    let producer = edge.producer
    guard edge.source_input is Some(declaration) else { return None }
    // All uses were checked above. A declaration's publication and transitive
    // Source obligations are the same at each of its actual receiving slots.
    if checked_declarations.contains(declaration) {
      continue
    }
    guard imports.get(declaration) is Some(publication) &&
      @checked.publication_source_policy(publication) is Some(parent) &&
      @checked.publication_policy_model_step_count(parent) == 0 &&
      @checked.publication_policy_local_check_count(parent) == 0 else {
      return None
    }
    let resolution = @context.publication_row_limit_result(
      @checked.publication_selection(publication),
    )
    guard @strategy.graph_stage_target_task(
        graph,
        resolution.stage,
        edge.target,
      ) ==
      Some(producer) &&
      physical_equal(resolution.port, binding.port) else {
      return None
    }
    checked_declarations.insert(declaration)
    // The policy for this exact imported Result includes its transitive
    // Source originals. The physical producer may be a different Task.
    let source_count = @checked.publication_policy_source_count(parent)
    guard source_count <= remaining / 2 else { return None }
    remaining -= 2 * source_count
    let original_acquisitions = Array(capacity=source_count)
    for source_index in 0..<source_count {
      let source = @checked.publication_policy_source_at(parent, source_index).unwrap()
      let subject = @checked.source_execution_subject(source)
      guard original_sources.get((subject.stage, subject.input)) is Some(index) &&
        physical_equal(source, occurrences.checks[index]) else {
        return None
      }
      original_acquisitions.push(index)
      covered.insert(index)
    }
    // A standalone prefix has one input per independent producer. Shared
    // outputs and dependent producers use the checked graph, which delivers
    // each original ResultPort to all of its bound receiving slots.
    if upstream is IndependentProducers(producers) {
      let independent = match original_acquisitions {
        [] if @strategy.graph_task_input_count(graph, producer) == Some(0) =>
          Some(None)
        [index] if @checked.publication_policy_generator_count(parent) == 0 &&
          @checked.publication_policy_import_count(parent) == 0 &&
          client_direct_acquisition_occurrence_at(occurrences, index)
          is Some((_, _, capture_task)) &&
          capture_task == producer => Some(Some(index))
        _ => None
      }
      if independent is Some(acquisition) && !producers.contains(producer) {
        producers[producer] = { edge, declaration, acquisition, }
      } else {
        upstream = CheckedGraphProducers
      }
    }
  }
  if checked_declarations.length() == count && covered.length() == acquisitions {
    Some(upstream)
  } else {
    None
  }
}

///|
/// A complete keyed selection is additional Source inventory, not permission
/// to discharge that Source with the Direct prefix's observation.
fn select_client_serialization_keyed_source(
  owner : PreparedClientProgram,
  task : Int32,
  step : Int32,
  max_work : Int32,
) -> Result[ClientKeyedAcquisition?, ClientKeyedAcquisitionIssue] {
  guard @strategy.graph_task_owner(owner.graph, task) is Some(preparation) &&
    @lower.node_at(@lower.bound_preparation(preparation), step) is Some(node) &&
    @lower.payload(node) is @lower.Serialize(_) else {
    return Err(ForeignPipeline)
  }
  checked_keyed_source_at_operation(owner, Some((task, step)), max_work).bind(original => {
    guard original is Some((check, binding)) else { return Ok(None) }
    bind_client_keyed_acquisition_original(
      KeyedPure(owner),
      owner,
      check,
      binding,
    ).map(value => Some(value))
  })
}

///|
fn client_serialization_keyed_source_reaches(
  owner : PreparedClientProgram,
  task : Int32,
  step : Int32,
  max_work : Int32,
) -> Bool {
  select_client_serialization_keyed_source(owner, task, step, max_work)
  is Ok(Some(_))
}

///|
/// Compare the same Lookup original with the checked serialization operand
/// lineage. Equal coordinates, contract or Source bytes grant no custody.
pub fn client_keyed_acquisition_reaches_serialization(
  prepared : PreparedClientProgram,
  keyed : ClientKeyedAcquisition,
  task : Int32,
  step : Int32,
  max_work~ : Int32 = 1000000,
) -> Bool {
  guard client_keyed_plan_program_matches(keyed, prepared) &&
    select_client_serialization_keyed_source(prepared, task, step, max_work)
    is Ok(Some(original)) else {
    return false
  }
  physical_equal(keyed.check, original.check)
}

///|
/// Bound the original keyed serialization input through unary row borrowers.
/// The Direct ceiling comes from the checked acquisition that will enforce it.
/// The keyed side uses the original declared complete-per-key response bound.
/// None preserves the ordinary conservative quote for other graph shapes.
pub fn client_keyed_serialization_row_bounds(
  selected : ClientSerializationPlanGraph,
  keyed : ClientKeyedAcquisition,
  direct_rows : Int32,
  max_work : Int32,
) -> (Int32, Int32)? {
  guard direct_rows >= 0 &&
    max_work > 0 &&
    client_keyed_acquisition_reaches_serialization(
      selected.owner,
      keyed,
      selected.task,
      selected.step,
      max_work~,
    ) &&
    @lower.serialization_step(selected.barrier) == selected.step &&
    physical_equal(@lower.serialization_owner(selected.barrier), keyed.owner) &&
    client_keyed_direct_acquisition_coordinates(keyed) is Some((_, direct, _)) &&
    client_keyed_acquisition_coordinates(keyed) is Some((_, _, joined)) else {
    return None
  }
  let join = @acquisition.keyed_source_join(keyed.facts)
  let right_rows = @environment.lookup_capacity_rows_per_key(
    @acquisition.keyed_source_capacity(keyed.facts),
  )
  guard right_rows > 0L && right_rows <= 2147483647L else { return None }
  let operation = @acquisition.keyed_join_operation(join)
  let per_left = match @join.kind(operation) {
    @join.Inner | @join.Left => right_rows
    @join.Semi | @join.Anti => 1L
    _ => return None
  }
  let source = @lower.bound_preparation(keyed.owner)
  guard @lower.node_at(source, selected.step) is Some(serialization) &&
    @lower.node_input_count(serialization) == 1 &&
    @lower.node_input_target(serialization, 0) is Some(input) else {
    return None
  }
  let mut before_join = @acquisition.keyed_join_left(join)
  let mut after_join = input
  let mut work = max_work
  while before_join != @pipeline.Input(direct) {
    if work <= 0 {
      return None
    }
    guard before_join is @pipeline.Step(step) &&
      step < joined &&
      @lower.node_at(source, step) is Some(node) &&
      @lower.node_borrows_rows_without_expansion(node) &&
      @lower.node_input_target(node, 0) is Some(previous) else {
      return None
    }
    before_join = previous
    work -= 1
  }
  while after_join != @pipeline.Step(joined) {
    if work <= 0 {
      return None
    }
    guard after_join is @pipeline.Step(step) &&
      step > joined &&
      step < selected.step &&
      @lower.node_at(source, step) is Some(node) &&
      @lower.node_borrows_rows_without_expansion(node) &&
      @lower.node_input_target(node, 0) is Some(previous) else {
      return None
    }
    after_join = previous
    work -= 1
  }
  let rows = direct_rows.to_int64() * per_left
  // Even a Semi/Anti join can hold every right row admitted for a key.
  // The output limit cannot price any of these intermediate rows.
  let peak_rows = direct_rows.to_int64() * right_rows
  if peak_rows <= 2147483647L {
    Some((peak_rows.to_int(), Int32::min(selected.max_rows, rows.to_int())))
  } else {
    None
  }
}

///|
/// The checked edge ports prove ancestry, including across a real Stage input.
/// The decreasing task order and shared work cursor bound the scan without a new
/// worklist, copied graph or caller-supplied ancestry assertion.
fn client_serialization_original_task_path(
  graph : @strategy.CheckedDAG,
  producer : Int32,
  consumer : Int32,
  max_work : Int32,
) -> Bool {
  if producer < 0 ||
    consumer < producer ||
    consumer >= @strategy.graph_task_count(graph) ||
    max_work <= 0 {
    return false
  }
  let mut current = consumer
  let mut remaining = max_work
  while current != producer {
    if current <= producer ||
      remaining <= 0 ||
      @strategy.graph_task_input_count(graph, current) != Some(1) {
      return false
    }
    let mut predecessor = None
    for index in 0..<@strategy.graph_data_count(graph) {
      if remaining <= 0 {
        return false
      }
      remaining -= 1
      guard @strategy.graph_data_at(graph, index) is Some(edge) else {
        return false
      }
      if @strategy.data_edge_consumer(edge) == current {
        let parent = @strategy.data_edge_producer(edge)
        guard predecessor is None &&
          @strategy.data_edge_input(edge) == 0 &&
          parent >= producer &&
          parent < current &&
          client_task_edge_input(graph, edge) is Some(_) else {
          return false
        }
        predecessor = Some(parent)
      }
    }
    guard predecessor is Some(producer) else { return false }
    current = producer
  }
  true
}

///|
/// The direct capture may be the Content task's same-pipeline prefix, or its
/// one exact checked Stage producer. Other inputs need their own inventory;
/// neither equal schema nor an authored Stage name proves this coverage.
fn client_serialization_single_capture_shape(
  owner : PreparedClientProgram,
  task : Int32,
  max_work~ : Int32 = 1000000,
) -> Bool {
  let graph = owner.graph
  if @strategy.graph_task_count(graph) == 1 && task == 0 {
    return true
  }
  if @strategy.graph_task_input_origin_at(graph, task, 0)
    is Some(OperationOperand(step, 0)) {
    // Split tasks still belong to the same original acquired Stage. The
    // ordinary graph verifies every exact operation edge and retains each
    // predecessor; source inventory is checked separately above.
    guard @strategy.graph_captured_prefix(graph) == 1 &&
      @strategy.graph_task_input_count(graph, task) == Some(1) else {
      return false
    }
    return match
      select_client_serialization_keyed_source(owner, task, step, max_work) {
      Ok(Some(_)) => true
      Ok(None) =>
        client_serialization_original_task_path(graph, 0, task, max_work)
      Err(_) => false
    }
  }
  guard @strategy.graph_task_count(graph) >= 2 &&
    task == 1 &&
    @strategy.graph_captured_prefix(graph) == 1 &&
    @strategy.graph_task_input_count(graph, task) == Some(1) else {
    return false
  }
  let mut inputs = 0
  for index in 0..<@strategy.graph_data_count(graph) {
    guard @strategy.graph_data_at(graph, index) is Some(edge) else {
      return false
    }
    if @strategy.data_edge_consumer(edge) == task {
      if @strategy.data_edge_producer(edge) != 0 ||
        @strategy.data_edge_operation_input(edge) is Some(_) {
        return false
      }
      inputs += 1
    }
  }
  inputs == 1
}

///|
fn issue_client_serialization_plan_graph_with_policy(
  owner : PreparedClientProgram,
  task : Int32,
  step : Int32,
  policy : @publication.CapturedEffectDependencyBody,
  max_rows : Int32,
  max_bytes : Int32,
  max_preparation_work : Int32,
  sequence_limits : @lower.SequenceLimits,
  max_wire_bytes : Int32,
  max_nodes : Int32,
  max_depth : Int32,
  include_results~ : Bool = true,
  direct_sources~ : ClientSerializationDirectSources? = None,
  model_input~ : ClientTaskFragmentNode? = None,
) -> Result[ClientSerializationPlanGraph, ClientSerializationPlanGraphIssue] {
  let barrier = match
    prepare_client_serialization(
      owner,
      task,
      step,
      max_work=max_preparation_work,
    ) {
    Ok(value) => value
    Err(issue) => return Err(Preparation(issue))
  }
  let preparation = @lower.bound_preparation(
    @lower.serialization_owner(barrier),
  )
  guard @lower.preparation_output_target(preparation)
    is Some(@pipeline.Step(terminal)) &&
    terminal >= step &&
    (!include_results || terminal == step) &&
    select_client_serialization_graph_input(
      owner.graph,
      task,
      barrier,
      model_input is Some(_),
    )
    is Some(input_selection) else {
    return Err(UnsupportedGraph)
  }
  let input = if input_selection.constructs_prefix() {
    Some(
      match
        issue_prepared_client_serialization_prefix_fragment(
          owner, task, step, max_preparation_work, sequence_limits, max_wire_bytes,
          max_nodes, max_depth,
        ) {
        Ok(value) => value
        Err(issue) => return Err(Input(issue))
      },
    )
  } else {
    None
  }
  guard @lower.node_at(preparation, step) is Some(node) &&
    client_task_carrier_contract(
      @lower.node_output_carrier(node),
      max_wire_bytes,
      max_nodes,
      max_depth,
    )
    is Some(("relation", output_contract_cid)) else {
    return Err(UnsupportedGraph)
  }
  let input_contract_cid = match input {
    Some(input) => input.output_contract_cid
    None => {
      guard @lower.node_input_target(node, 0) is Some(target) &&
        @lower.preparation_carrier_at(preparation, target) is Some(carrier) &&
        client_task_carrier_contract(
          carrier, max_wire_bytes, max_nodes, max_depth,
        )
        is Some(("relation", cid)) else {
        return Err(UnsupportedGraph)
      }
      cid
    }
  }
  if model_input is Some(model) &&
    input_contract_cid != model.output_contract_cid {
    return Err(UnsupportedGraph)
  }
  let (row_guard, byte_guard) = @lower.serialization_author_guards(barrier)
  let rows = match row_guard {
    Some(value) if value < max_rows.to_int64() => value.to_int()
    _ => max_rows
  }
  let bytes = match byte_guard {
    Some(value) if value < max_bytes.to_int64() => value.to_int()
    _ => max_bytes
  }
  let barrier_id = client_serialization_node_id(task, step)
  let output_port = @lower.node_id(node)
  let policy_cid = @publication.captured_effect_dependency_body_cid(policy)
  try {
    let writer = @encode.writer(max_wire_bytes, max_nodes, max_depth)
    emit_client_serialization_barrier_body(
      writer,
      barrier,
      barrier_id,
      output_port,
      policy_cid,
      rows,
      bytes,
      None,
      (cid : String, out) => @encode.string_value(out, cid),
    )
    guard parse_plan_identity_value(
        @encode.finish(writer),
        max_wire_bytes,
        max_nodes,
        max_depth,
      )
      is Some(body) else {
      return Err(Encoding)
    }
    let barrier_cid = @canonical.cid_value(
      body, max_wire_bytes, max_nodes, max_depth,
    )
    guard @canonical.object_with_string_field(body, "barrier_cid", barrier_cid)
      is Some(body) else {
      return Err(Encoding)
    }
    let writer = @encode.writer(max_wire_bytes, max_nodes, max_depth)
    emit_client_barrier_node_body(
      writer,
      body,
      @canonical.emit_value,
      barrier_id,
      output_port,
      input_contract_cid,
      output_contract_cid,
      (cid, out) => @encode.string_value(out, cid),
      barrier_contract_cid=@environment.compiler_content_barrier_contract_cid(),
      kind="content_barrier",
      profile_id="actql-content/0.1",
    )
    let wire = @encode.finish(writer)
    guard parse_plan_identity_value(wire, max_wire_bytes, max_nodes, max_depth)
      is Some(content_node) else {
      return Err(Encoding)
    }
    let output : ClientTaskFragmentNode = {
      wire,
      node_id: barrier_id,
      output_port,
      logical_cid: barrier_cid,
      output_contract_cid,
      output_carrier: "relation",
    }
    let nodes = []
    let edges : Array[@canonical.CanonicalValue] = []
    if input is Some(input) {
      guard parse_plan_identity_value(
          input.wire,
          max_wire_bytes,
          max_nodes,
          max_depth,
        )
        is Some(input_node) else {
        return Err(Encoding)
      }
      nodes.push(input_node)
      let edge = "{\"carrier\":\"relation\",\"contract_cid\":\"" +
        input.output_contract_cid +
        "\",\"from\":{\"node_id\":\"" +
        input.node_id +
        "\",\"port\":\"" +
        input.output_port +
        "\"},\"to\":{\"node_id\":\"" +
        barrier_id +
        "\",\"port\":\"input_0\"}}"
      guard parse_plan_identity_value(
          edge, max_wire_bytes, max_nodes, max_depth,
        )
        is Some(edge) else {
        return Err(Encoding)
      }
      edges.push(edge)
    }
    nodes.push(content_node)
    let roots : Array[@canonical.CanonicalValue] = []
    let transformations : Array[ClientResultTransformation] = []
    let result_plans : Array[ClientResultPlanIdentity] = []
    for
      result in 0..<(if include_results {
        @strategy.graph_result_count(owner.graph)
      } else {
        0
      }) {
      guard @strategy.graph_result_task(owner.graph, result) == Some(task) else {
        return Err(UnsupportedGraph)
      }
      let parts = match
        issue_client_result_plan_parts(
          owner,
          result,
          barrier_id,
          output_port,
          output_contract_cid,
          max_wire_bytes,
          max_nodes,
          max_depth,
          serialization_output=Some(barrier),
        ) {
        Ok(value) => value
        Err(issue) => return Err(Root(issue))
      }
      if parts.transformation is Some((node, edge)) {
        nodes.push(node)
        edges.push(edge)
      }
      if parts.selection is Some(selection) {
        transformations.push(selection)
      }
      roots.push(parts.root)
      result_plans.push(parts.plan)
    }
    let writer = @encode.writer(max_wire_bytes, max_nodes, max_depth)
    @encode.begin_object(writer)
    @encode.key(writer, "data_edges")
    client_plan_emit_array(writer, edges, @canonical.emit_value)
    @encode.key(writer, "nodes")
    client_plan_emit_array(writer, nodes, @canonical.emit_value)
    @encode.key(writer, "root_refs")
    client_plan_emit_array(writer, roots, @canonical.emit_value)
    @encode.end_object(writer)
    let (wire, graph_wire_bytes, graph_wire_nodes, graph_wire_depth) = @encode.finish_text_usage(
      writer,
    )
    let original_graph : ClientTaskPlanGraph = {
      wire,
      transformations,
      result_plans,
      standard_progress_keys: None,
    }
    Ok({
      owner,
      task,
      step,
      barrier,
      input: model_input.unwrap_or(input.unwrap_or(output)),
      output,
      graph: original_graph,
      policy,
      max_rows: rows,
      max_bytes: bytes,
      original_graph,
      model_producer: None,
      result_receiver: input_selection.result_receiver(),
      direct_sources,
      graph_nodes: nodes,
      graph_edges: edges,
      graph_roots: roots,
      graph_wire_bytes,
      graph_wire_nodes,
      graph_wire_depth,
    })
  } catch {
    _ => Err(Encoding)
  }
}

///|
// Shared original Content emitters. Measurement substitutes only future CID
// encoded extents; real issuers retain all original policy/hash/port checks.
fn[C] emit_client_serialization_barrier_body(
  writer : @encode.Writer,
  barrier : @lower.PreparedSerialization,
  barrier_id : String,
  output_port : String,
  policy_cid : C,
  rows : Int32,
  bytes : Int32,
  cid : C?,
  emit_cid : (C, @encode.Writer) -> Unit raise @encode.EncodeFailure,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  if cid is Some(cid) {
    @encode.key(writer, "barrier_cid")
    emit_cid(cid, writer)
  }
  @encode.key(writer, "barrier_id")
  @encode.string_value(writer, barrier_id)
  @encode.key(writer, "effective_output_data_policy_cid")
  emit_cid(policy_cid, writer)
  @encode.key(writer, "input_data_policy_cids")
  @encode.begin_array(writer)
  emit_cid(policy_cid, writer)
  @encode.end_array(writer)
  @encode.key(writer, "input_ref")
  @encode.string_value(writer, "input_0")
  @encode.key(writer, "output_ref")
  @encode.string_value(writer, output_port)
  @encode.key(writer, "serialization")
  @encode.begin_object(writer)
  @encode.key(writer, "bounds")
  @encode.begin_object(writer)
  @encode.key(writer, "max_bytes")
  @encode.number_value(writer, bytes.to_double())
  @encode.key(writer, "max_rows")
  @encode.number_value(writer, rows.to_double())
  @encode.end_object(writer)
  @publication.emit_content_serialization_options(
    @pipeline.serialization_profile(@lower.serialization_checked(barrier)),
    writer,
  )
  @encode.key(writer, "preserve_order")
  @encode.bool_value(writer, true)
  @encode.end_object(writer)
  @encode.key(writer, "serialization_contract_cid")
  @encode.string_value(
    writer,
    @environment.compiler_content_serialization_contract_cid(),
  )
  @encode.key(writer, "version")
  @encode.string_value(writer, "actql-content-barrier/0.1")
  @encode.end_object(writer)
}
