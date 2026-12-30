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
  upstream : Array[(Int32, @pipeline.Target)]
  upstream_acquisitions : Array[Int32?]
  unknown_source : Bool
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
    original.upstream.get(producer) is Some((port, target)) &&
    original.upstream_acquisitions.get(producer) is Some(acquisition) else {
    return None
  }
  Some((port, target, acquisition))
}

///|
/// The first installed component has a source-free checked Compute prefix and
/// terminal Serialize. Acquired inputs and later Compute/Model components must
/// supply their real producer bindings; this issuer never fabricates them.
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
  if @strategy.graph_task_count(owner.graph) != 1 ||
    task != 0 ||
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
      (if client_serialization_model_output_direct(model.occurrence, task, step) {
        @checked.publication_policy_model_step_count(selected) == 1 &&
        @checked.publication_policy_model_step_at(selected, 0) is Some(checked) &&
        checked.step == model.source_ordinal
      } else {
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
  guard @strategy.graph_task_owner(graph, task) is Some(owner) &&
    @lower.node_at(@lower.bound_preparation(owner), step) is Some(content) &&
    @lower.payload(content) is @lower.Serialize(_) &&
    @lower.node_input_target(content, 0) is Some(input) else {
    return UnsupportedContent
  }
  let prefix = client_serialization_prefix_input(
    @lower.bound_preparation(owner),
    input,
  )
  let mut selected = RelationContent
  let mut slot = 0
  guard visit_checked_client_infer_occurrences(graph, (
    model_task,
    stage,
    infer_step,
    preparation,
  ) => {
    if checked_client_content_reads_model(
        graph,
        (task, step),
        owner,
        input,
        prefix,
        (model_task, stage, infer_step),
        preparation,
      ) {
      selected = match selected {
        ModelContentOutput(_) | UnsupportedContent => UnsupportedContent
        _ =>
          ModelContentOutput({
            slot,
            model: (model_task, stage, infer_step),
            content: (task, step),
          })
      }
    } else if selected is RelationContent &&
      checked_client_infer_input_content_coordinates(
        graph, model_task, stage, infer_step, preparation,
      ) ==
      Some((task, step)) {
      selected = ModelContentInput
    }
    slot += 1
  }) else {
    return UnsupportedContent
  }
  selected
}

///|
fn checked_client_content_reads_model(
  graph : @strategy.CheckedDAG,
  coordinates : (Int32, Int32),
  owner : @lower.BoundPrepared,
  input : @pipeline.Target,
  prefix : Int32?,
  model : (Int32, Int32, Int32),
  preparation : @lower.BoundPrepared,
) -> Bool {
  let (model_task, stage, infer_step) = model
  guard client_task_output_step(
      graph,
      model_task,
      @lower.node_count(@lower.bound_preparation(preparation)),
    )
    is Some(output) &&
    output >= infer_step &&
    @strategy.graph_stage_target_task(graph, stage, @pipeline.Step(output)) ==
    Some(model_task) else {
    return false
  }
  let (task, step) = coordinates
  let mut matched_input = false
  for index in 0..<@strategy.graph_data_count(graph) {
    guard @strategy.graph_data_at(graph, index) is Some(edge) else {
      return false
    }
    if @strategy.data_edge_consumer(edge) != task {
      continue
    }
    let matched = match @strategy.data_edge_operation_input(edge) {
      Some(point) =>
        point == (step, 0) &&
        input == @pipeline.Step(output) &&
        physical_equal(owner, preparation)
      None =>
        prefix == Some(@strategy.data_edge_input(edge)) &&
        @strategy_view.graph_result_input_port(graph, index) is Ok(Some(_))
    }
    if matched {
      guard !matched_input &&
        @strategy.data_edge_producer(edge) == model_task &&
        @strategy.data_edge_target(edge) == @pipeline.Step(output) else {
        return false
      }
      matched_input = true
    }
  }
  matched_input ||
  client_selected_serialization_uses_model(
    graph, task, step, model_task, output,
  )
}

///|
/// Selected tasks are emitted in consumer order. Follow the original input
/// ports backwards from the serializer, including both sides of a JOIN.
/// A fused task or a different output target cannot supply such a proof.
fn client_selected_serialization_uses_model(
  graph : @strategy.CheckedDAG,
  content_task : Int32,
  content_step : Int32,
  model_task : Int32,
  model_step : Int32,
) -> Bool {
  guard model_task < content_task &&
    @strategy.graph_task_selected_step(graph, content_task) ==
    Some(content_step) else {
    return false
  }
  let needed = FixedArray::make(content_task + 1, false)
  needed[content_task] = true
  let mut last_consumer = @strategy.graph_task_count(graph)
  for index = @strategy.graph_data_count(graph) - 1
      index >= 0
      index = index - 1 {
    let edge = @strategy.graph_data_at(graph, index).unwrap()
    if edge.consumer > last_consumer ||
      edge.producer < 0 ||
      edge.producer >= edge.consumer {
      return false
    }
    last_consumer = edge.consumer
    if edge.consumer > content_task || !needed[edge.consumer] {
      continue
    }
    guard @strategy.graph_task_selected_step(graph, edge.consumer) is Some(step) &&
      edge.operation_input == Some((step, edge.input)) &&
      @strategy.graph_task_target(graph, edge.producer) == Some(edge.target) else {
      continue
    }
    if edge.consumer == content_task && edge.input != 0 {
      continue
    }
    if edge.producer == model_task && edge.target == @pipeline.Step(model_step) {
      return true
    }
    if @strategy.graph_task_owner(graph, edge.producer) is Some(owner) &&
      @strategy.graph_task_selected_step(graph, edge.producer)
      is Some(producer_step) &&
      @lower.node_at(@lower.bound_preparation(owner), producer_step)
      is Some(node) &&
      !(@lower.payload(node) is @lower.Infer(_)) {
      needed[edge.producer] = true
    }
  }
  false
}

///|
// A checked single-input prefix may reach a named Result port in another
// Unit. Walk its actual logical input with strictly decreasing step indices.
fn client_serialization_prefix_input(
  preparation : @lower.Prepared,
  selected : @pipeline.Target,
) -> Int32? {
  for target = selected {
    match target {
      @pipeline.Input(port) => return Some(port)
      @pipeline.Step(step) => {
        guard @lower.node_at(preparation, step) is Some(node) &&
          @lower.node_input_count(node) == 1 &&
          @lower.node_input_target(node, 0) is Some(previous) &&
          !(previous is @pipeline.Step(prior) && prior >= step) else {
          return None
        }
        continue previous
      }
    }
  }
}

///|
fn client_serialization_model_output_direct(
  occurrence : ClientInferOccurrence,
  task : Int32,
  step : Int32,
) -> Bool {
  let graph = occurrence.owner.graph
  @strategy.graph_task_selected_step(graph, task) == Some(step) &&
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
/// A selected Model readmits the completion of its original Relation input.
pub fn client_infer_relation_producer(
  occurrence : ClientInferOccurrence,
) -> (Int32, Int32)? {
  guard client_infer_original_input_target(occurrence) is Some(target) else {
    return None
  }
  client_selected_relation_producer(
    occurrence.owner.graph,
    occurrence.task,
    occurrence.preparation,
    occurrence.step,
    target,
  )
}

///|
/// Resolve the original serializer on this Model's unary input path. Crossing
/// a selected task requires the original Relation edge, even in the same Stage.
pub fn client_infer_input_content_coordinates(
  occurrence : ClientInferOccurrence,
) -> (Int32, Int32)? {
  guard client_infer_occurrence_matches(occurrence, occurrence.owner) else {
    return None
  }
  checked_client_infer_input_content_coordinates(
    occurrence.owner.graph,
    occurrence.task,
    occurrence.stage,
    occurrence.step,
    occurrence.preparation,
  )
}

///|
fn checked_client_infer_input_content_coordinates(
  graph : @strategy.CheckedDAG,
  model_task : Int32,
  stage : Int32,
  model_step : Int32,
  owner : @lower.BoundPrepared,
) -> (Int32, Int32)? {
  let prepared = @lower.bound_preparation(owner)
  guard client_infer_checked_input_target(owner, model_step) is Some(input) else {
    return None
  }
  for task = model_task, step = model_step, target = input {
    guard target is @pipeline.Step(producer) &&
      producer < step &&
      @lower.node_at(prepared, producer) is Some(node) &&
      @strategy.graph_stage_operation_task(graph, stage, producer)
      is Some(original) &&
      (
        original == task ||
        client_selected_relation_producer(graph, task, owner, step, target) ==
        Some((original, producer))
      ) else {
      return None
    }
    if @lower.payload(node) is @lower.Serialize(_) {
      return Some((original, producer))
    }
    guard !(@lower.payload(node) is @lower.Infer(_)) &&
      @lower.node_input_count(node) == 1 &&
      @lower.node_input_target(node, 0) is Some(previous) else {
      return None
    }
    continue original, producer, previous
  }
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
  guard target is @pipeline.Step(terminal) &&
    @strategy.graph_task_selected_step(graph, task) == Some(step) &&
    @strategy.graph_task_owner(graph, task) is Some(receiver) &&
    physical_equal(receiver, owner) else {
    return None
  }
  let mut original = None
  for edge in graph.data_iter() {
    if edge.consumer == task && edge.operation_input == Some((step, 0)) {
      guard original is None &&
        edge.target == target &&
        @strategy.graph_task_target(graph, edge.producer) == Some(target) &&
        @strategy.graph_task_owner(graph, edge.producer) is Some(producer) &&
        physical_equal(producer, owner) else {
        return None
      }
      original = Some((edge.producer, terminal))
    }
  }
  original
}

///|
/// A Source route may prepare inputs for the same unique Model and Content
/// edge that the compiler will bind to the original components.
pub fn prepared_client_has_terminal_model_content(
  prepared : PreparedClientProgram,
) -> Bool {
  checked_client_content_producer(prepared.graph) is ModelContentOutput(_)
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
fn client_serialization_borrows_input(
  barrier : @lower.PreparedSerialization,
  selected : Bool,
  from_model : Bool,
) -> Bool {
  from_model ||
  (
    selected &&
    @pipeline.serialization_sort(@lower.serialization_checked(barrier)) is None
  )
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
  let (upstream, upstream_acquisitions) = if earlier_stage {
    client_serialization_direct_source_imports(
      owner,
      task,
      policy,
      occurrences,
      remaining.val,
    ).unwrap_or(([], []))
  } else {
    ([], [])
  }
  Some({ occurrences, upstream, upstream_acquisitions, unknown_source, })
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
/// Visit the original checked DAG once. Each independent captured producer
/// must feed exactly one distinct input of the final Content computation.
pub fn prepared_client_serialization_upstream_inputs(
  owner : PreparedClientProgram,
  task : Int32,
  count : Int32,
  max_work : Int32,
) -> Array[(Int32, @pipeline.Target)]? {
  let graph = owner.graph
  guard count > 0 &&
    count <= max_work / 4 &&
    @strategy.graph_task_count(graph) - 1 == task &&
    task == count &&
    @strategy.graph_task_input_count(graph, task) == Some(count) &&
    @strategy.graph_data_count(graph) == count else {
    return None
  }
  let bindings : Array[(Int32, @pipeline.Target)?] = Array::make(count, None)
  let seen = Array::make(count, false)
  for index in 0..<count {
    guard @strategy.graph_data_at(graph, index) is Some(edge) &&
      @strategy.data_edge_consumer(edge) == task &&
      @strategy.data_edge_operation_input(edge) is None else {
      return None
    }
    let producer = @strategy.data_edge_producer(edge)
    let input = @strategy.data_edge_input(edge)
    let target = @strategy.data_edge_target(edge)
    guard bindings.get(producer) is Some(None) &&
      seen.get(input) == Some(false) &&
      target is @pipeline.Step(_) &&
      client_task_edge_input(graph, edge) is Some(_) &&
      client_task_output_target(graph, producer) == Some(target) &&
      @strategy.graph_task_owner(graph, producer) is Some(producer_owner) &&
      @lower.preparation_output_target(@lower.bound_preparation(producer_owner)) ==
      Some(target) else {
      return None
    }
    seen[input] = true
    bindings[producer] = Some((input, target))
  }
  // The count and uniqueness proofs above fill every position.
  Some(bindings.map(value => value.unwrap()))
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
) -> (Array[(Int32, @pipeline.Target)], Array[Int32?])? {
  let graph = owner.graph
  let count = @checked.publication_policy_import_count(policy)
  let acquisitions = client_direct_acquisition_occurrence_count(occurrences)
  guard acquisitions > 0 &&
    acquisitions <= count &&
    count <= max_work / 5 &&
    count <= (max_work - 5 * count) / (1 + count) &&
    prepared_client_serialization_upstream_inputs(owner, task, count, max_work)
    is Some(bindings) else {
    return None
  }
  let original_sources : Array[Int32?] = Array::make(count, None)
  for index in 0..<acquisitions {
    guard client_direct_acquisition_occurrence_at(occurrences, index)
      is Some((stage, _, producer)) &&
      original_sources.get(producer) is Some(None) &&
      @strategy.graph_task_unit_index(graph, producer) == Some(stage) else {
      return None
    }
    original_sources[producer] = Some(index)
  }
  for producer, binding in bindings {
    let (input, target) = binding
    guard @strategy.graph_task_unit_index(graph, producer) is Some(stage) else {
      return None
    }
    let mut has_exact_import = false
    for import_index in 0..<count {
      let imported = @checked.publication_policy_import_at(policy, import_index).unwrap()
      if imported.input != input {
        continue
      }
      let resolution = @context.publication_row_limit_result(
        @checked.publication_selection(imported.publication),
      )
      guard !has_exact_import &&
        resolution.stage == stage &&
        @results.target(@results.port_result(resolution.port)) == target &&
        @checked.publication_source_policy(imported.publication) is Some(parent) &&
        @checked.publication_policy_model_step_count(parent) == 0 &&
        @checked.publication_policy_local_check_count(parent) == 0 else {
        return None
      }
      match original_sources[producer] {
        Some(index) => {
          guard @checked.publication_policy_source_count(parent) == 1 &&
            @checked.publication_policy_generator_count(parent) == 0 &&
            @checked.publication_policy_source_at(parent, 0) is Some(source) &&
            physical_equal(source, occurrences.checks[index]) else {
            return None
          }
        }
        None => {
          guard @strategy.graph_task_input_count(graph, producer) == Some(0) &&
            @checked.publication_policy_source_count(parent) == 0 else {
            return None
          }
        }
      }
      has_exact_import = true
    }
    if !has_exact_import {
      return None
    }
  }
  Some((bindings, original_sources))
}

///|
/// A complete keyed selection is additional Source inventory, not permission
/// to discharge that Source with the Direct prefix's observation. Execution
/// must supply the original sealed lookup alongside the live Direct capture.
fn client_serialization_keyed_source_reaches(
  owner : PreparedClientProgram,
  task : Int32,
  step : Int32,
  max_work : Int32,
) -> Bool {
  guard select_client_single_keyed_acquisition(owner) is Ok(Some(keyed)) else {
    return false
  }
  client_keyed_acquisition_reaches_serialization(
    owner,
    keyed,
    task,
    step,
    max_work~,
  )
}

///|
/// Read correspondence in the original checked graph. A split JOIN and its
/// downstream Serialize need not share a physical task ordinal. Follow their
/// actual single-input producer edges under the same nominal lowered owner;
/// equal coordinates, contracts or source bytes do not supply this relation.
/// This query issues no Source observation, permission, capacity or completion.
pub fn client_keyed_acquisition_reaches_serialization(
  prepared : PreparedClientProgram,
  keyed : ClientKeyedAcquisition,
  task : Int32,
  step : Int32,
  max_work~ : Int32 = 1000000,
) -> Bool {
  let graph = prepared.graph
  guard max_work > 0 &&
    keyed.program is KeyedPure(original) &&
    physical_equal(original, prepared) &&
    client_keyed_acquisition_coordinates(keyed)
    is Some((stage, keyed_task, join)) &&
    join < step &&
    @strategy.graph_stage_operation_task(graph, stage, step) == Some(task) &&
    @strategy.graph_task_owner(graph, task) is Some(owner) &&
    physical_equal(owner, keyed.owner) &&
    client_keyed_direct_acquisition_coordinates(keyed) is Some(_) else {
    return false
  }
  client_serialization_original_task_path(
    graph,
    keyed_task,
    task,
    max_work,
    Some(keyed.owner),
  )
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
/// A keyed suffix additionally retains one exact nominal lowered owner. The
/// decreasing task order and shared work cursor bound the scan without a new
/// worklist, copied graph or caller-supplied ancestry assertion.
fn client_serialization_original_task_path(
  graph : @strategy.CheckedDAG,
  producer : Int32,
  consumer : Int32,
  max_work : Int32,
  original_owner : @lower.BoundPrepared?,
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
        if original_owner is Some(original) {
          guard @strategy.graph_task_owner(graph, current) is Some(child) &&
            physical_equal(child, original) &&
            @strategy.graph_task_owner(graph, parent) is Some(owner) &&
            physical_equal(owner, original) else {
            return false
          }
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
  if @strategy.graph_task_selected_step(graph, task) is Some(step) {
    // Split tasks still belong to the same original acquired Stage. The
    // ordinary graph verifies every exact operation edge and retains each
    // predecessor; source inventory is checked separately above.
    guard @strategy.graph_captured_prefix(graph) == 1 &&
      @strategy.graph_task_input_count(graph, task) == Some(1) else {
      return false
    }
    return match select_client_single_keyed_acquisition(owner) {
      Ok(Some(keyed)) =>
        client_keyed_acquisition_reaches_serialization(
          owner,
          keyed,
          task,
          step,
          max_work~,
        )
      Ok(None) =>
        client_serialization_original_task_path(graph, 0, task, max_work, None)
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
    step > 0 else {
    return Err(UnsupportedGraph)
  }
  let selected = @strategy.graph_task_selected_step(owner.graph, task) ==
    Some(step)
  let input = if client_serialization_borrows_input(
      barrier,
      selected,
      model_input is Some(_),
    ) {
    None
  } else {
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
    emit_client_serialization_node_body(
      writer,
      body,
      @canonical.emit_value,
      barrier_id,
      output_port,
      input_contract_cid,
      output_contract_cid,
      (cid, out) => @encode.string_value(out, cid),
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

///|
fn[B, C] emit_client_serialization_node_body(
  writer : @encode.Writer,
  body : B,
  emit_body : (B, @encode.Writer) -> Unit raise @encode.EncodeFailure,
  barrier_id : String,
  output_port : String,
  input_contract_cid : C,
  output_contract_cid : C,
  emit_cid : (C, @encode.Writer) -> Unit raise @encode.EncodeFailure,
) -> Unit raise @encode.EncodeFailure {
  @encode.begin_object(writer)
  @encode.key(writer, "barrier")
  emit_body(body, writer)
  @encode.key(writer, "barrier_contract_cid")
  @encode.string_value(
    writer,
    @environment.compiler_content_barrier_contract_cid(),
  )
  @encode.key(writer, "input_contracts")
  @encode.begin_object(writer)
  @encode.key(writer, "input_0")
  emit_cid(input_contract_cid, writer)
  @encode.end_object(writer)
  @encode.key(writer, "input_refs")
  @encode.begin_array(writer)
  @encode.string_value(writer, "input_0")
  @encode.end_array(writer)
  @encode.key(writer, "kind")
  @encode.string_value(writer, "content_barrier")
  @encode.key(writer, "node_id")
  @encode.string_value(writer, barrier_id)
  @encode.key(writer, "output_contracts")
  @encode.begin_object(writer)
  @encode.key(writer, output_port)
  emit_cid(output_contract_cid, writer)
  @encode.end_object(writer)
  @encode.key(writer, "output_ref")
  @encode.string_value(writer, output_port)
  @encode.key(writer, "profile_id")
  @encode.string_value(writer, "actql-content/0.1")
  @encode.end_object(writer)
}
