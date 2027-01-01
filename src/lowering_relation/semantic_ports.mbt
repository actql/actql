///|
/// Resolved Relation ports retained by the same preparation that allocates
/// canonical node identities. These views never revisit frontend operations,
/// invent input evidence, or grant execution authority.
pub fn preparation_input_count(prepared : Prepared) -> Int32 {
  prepared.input_carriers.length()
}

///|
pub fn preparation_input_schema(
  prepared : Prepared,
  index : Int32,
) -> @schema.Schema? {
  prepared.input_schemas.get(index).unwrap_or(None)
}

///|
/// Exact checked Carrier at one receiving input position. This is semantic
/// metadata only; it is not a runtime value, read authority, or completion.
pub fn preparation_input_carrier(
  prepared : Prepared,
  index : Int32,
) -> @carrier.Carrier? {
  prepared.input_carriers.get(index)
}

///|
/// Input provenance category, not proof that a producer has completed.
pub fn preparation_input_is_produced(
  prepared : Prepared,
  index : Int32,
) -> Bool {
  @pipeline.input_producer(prepared.owner, index) is Some(_)
}

///|
/// Original checked input category only. This does not discharge pending
/// SourceView keys/ranking, prove acquisition, or grant execution authority.
pub fn preparation_input_is_source_view(
  prepared : Prepared,
  index : Int32,
) -> Bool {
  @pipeline.input_contract_at(prepared.owner, index)
  is Some(@pipeline.SourceViewInput(_, _, _, _))
}

///|
pub fn preparation_input_keys(
  prepared : Prepared,
  index : Int32,
) -> @evidence.KeySet? {
  @pipeline.candidate_keys(prepared.owner, @pipeline.Input(index))
}

///|
/// Ordered input occurrences, not a deduplicated predecessor set. A self join
/// retains both occurrences even when they identify the same logical input.
pub fn node_input_target(
  node : PreparedNode,
  index : Int32,
) -> @pipeline.Target? {
  node.input_targets.get(index)
}

///|
pub fn node_input_count(node : PreparedNode) -> Int32 {
  node.input_targets.length()
}

///|
/// Whether the registered portable kernel boundary can consume this input as
/// an immutable managed Carrier view. This is execution capability metadata,
/// not authority to read a particular completion.
pub fn node_accepts_managed_carrier_view(
  node : PreparedNode,
  index : Int32,
) -> Bool {
  if index < 0 || index >= node.input_targets.length() {
    return false
  }
  match operation(node) {
    "SGA.normalize"
    | "SGA.bounds_check"
    | "SGA.degree_metrics"
    | "SGA.components"
    | "SGA.equal"
    | "SGA.diff"
    | "SGA.graft"
    | "SGA.union_structural"
    | "SGA.diff_structural"
    | "SGA.mean_structural"
    | "TEA.watermark.label"
    | "TEA.dedupe"
    | "TEA.window.session_assign"
    | "TEA.window.fixed_label"
    | "TEA.window.sliding_assign"
    | "TEA.sequence.match"
    | "VEC.normalize_l2"
    | "VEC.score_sort"
    | "VEC.pool"
    | "BRIDGE.events.to_rows"
    | "BRIDGE.graph.to_node_rows"
    | "BRIDGE.graph.to_edge_rows"
    | "BRIDGE.vectors.to_rows" => true
    "SGA.apply_delta" => index == 0
    "TEA.join.asof" => index == 0
    "SGA.reachable" => index == 0
    "SGA.traverse" => index == 0
    "SGA.shortest_path" => index == 0
    "SGA.subgraph" => index == 0
    "SGA.match_nodes" | "SGA.match_edges" => index == 0
    "VEC.knn_join" => true
    _ => false
  }
}

///|
/// Placement for a checked operation. External Source acquisition is bound
/// in the checked program before its receiving operation can run.
#derive(Eq, Debug)
pub(all) enum ManagedOperationPlacement {
  RelationInterval
  FamilyRelationInterval
  CarrierOperation
  ModelSend
  ContentCreation
}

///|
pub struct CheckedManagedOperation {
  placement : ManagedOperationPlacement
  standalone : Bool
}

///|
pub fn node_managed_operation(node : PreparedNode) -> CheckedManagedOperation {
  node.managed_operation
}

///|
pub fn managed_operation_requires_task(
  operation : CheckedManagedOperation,
) -> Bool {
  match operation.placement {
    RelationInterval | FamilyRelationInterval => false
    CarrierOperation | ModelSend | ContentCreation => true
  }
}

///|
fn checked_managed_operation(
  payload : Payload,
  inputs : Int32,
  relation_ports : Bool,
) -> CheckedManagedOperation {
  let placement = match payload {
    Infer(_) => ModelSend
    Serialize(_) => ContentCreation
    TimeSeriesValue(_)
    | CalendarValue(_)
    | IntervalJoinRows(_)
    | AsOfJoinRows(_)
    | SequenceRows(_)
    | EventValue(_)
    | RankingValue(_)
    | NearestValue(_)
    | PoolValue(_)
    | VectorValue(_) =>
      if relation_ports {
        FamilyRelationInterval
      } else {
        CarrierOperation
      }
    Values(_)
    | RowWindow(_)
    | Derive(_)
    | Where(_)
    | Select(_)
    | Limit(_)
    | TopK(_)
    | TopKBy(_)
    | Pivot(_)
    | Unnest(_)
    | Unpivot(_)
    | Distinct(_)
    | Dedupe(_)
    | Sort(_)
    | CountGroup(_)
    | WindowGroup(_)
    | Lag(_)
    | Watermark(_)
    | Analytic(_)
    | AssertRows(_)
    | JsonPick(_)
    | InnerJoin(_)
    | CrossJoinRows(_)
    | AppendRows(_)
    | SetRows(_)
    | NestRows(_)
    | GraphMatchRows(_)
    | GraphBoundsRows(_)
    | GraphDegreeRows(_)
    | GraphEqualityRows(_)
    | GraphNormalizeValue(_)
    | GraphDeltaValue(_)
    | GraphUnionValue(_)
    | GraphMeanValue(_)
    | GraphSubtractionValue(_)
    | GraphComponentsRows(_)
    | GraphSubgraphValue(_)
    | GraphTraverseRows(_)
    | GraphConstructionValue(_)
    | CarrierProjection(_) =>
      if relation_ports {
        RelationInterval
      } else {
        CarrierOperation
      }
  }
  { placement, standalone: has_standalone_managed_operation(payload, inputs), }
}

///|
// The checked capability does not offer authority or install an implementation.
// A physical owner must still match the original operation and its typed ports.
fn has_standalone_managed_operation(payload : Payload, inputs : Int32) -> Bool {
  match payload {
    GraphTraverseRows(checked) =>
      match @graph.traverse_shortest(checked) {
        Some(shortest) => {
          let relation_port = selector => {
            if @graph.selector_form(selector) is @graph.RelationIds(..) {
              1
            } else {
              0
            }
          }
          inputs ==
          1 +
          relation_port(@graph.shortest_starts(shortest)) +
          relation_port(@graph.shortest_targets(shortest))
        }
        None =>
          inputs == 2 ||
          (
            @graph.traverse_emission(checked) == @graph.TraversedNodes &&
            inputs == 1
          )
      }
    GraphUnionValue(checked) => inputs == @graph.union_input_count(checked)
    GraphMeanValue(checked) =>
      inputs == @graph.mean_sample_count(@graph.checked_mean_options(checked))
    GraphSubtractionValue(_) => inputs == 2
    Serialize(_)
    | CalendarValue(_)
    | Values(_)
    | InnerJoin(_)
    | CrossJoinRows(_)
    | AppendRows(_)
    | SetRows(_)
    | GraphConstructionValue(_)
    | GraphSubgraphValue(_)
    | GraphMatchRows(_)
    | GraphBoundsRows(_)
    | GraphDegreeRows(_)
    | GraphEqualityRows(_)
    | GraphNormalizeValue(_)
    | GraphComponentsRows(_)
    | GraphDeltaValue(_)
    | VectorValue(_)
    | NearestValue(_)
    | PoolValue(_)
    | RankingValue(_)
    | EventValue(_)
    | SequenceRows(_)
    | AsOfJoinRows(_)
    | RowWindow(_)
    | CarrierProjection(_)
    | Where(_)
    | Derive(_)
    | Select(_)
    | Sort(_)
    | Limit(_)
    | TopK(_)
    | TopKBy(_)
    | Distinct(_)
    | Dedupe(_)
    | Watermark(_)
    | Lag(_)
    | Pivot(_)
    | Unpivot(_)
    | Unnest(_)
    | JsonPick(_)
    | CountGroup(_)
    | AssertRows(_) => true
    Infer(_)
    | TimeSeriesValue(_)
    | WindowGroup(_)
    | Analytic(_)
    | IntervalJoinRows(_)
    | NestRows(_) => false
  }
}

///|
/// The common selected-operation Relation reader can preserve the checked
/// row kernel at this exact internal input. This is typed capability
/// metadata, not a second interpretation of the authored operation name.
pub fn node_accepts_managed_relation_view(
  node : PreparedNode,
  index : Int32,
) -> Bool {
  if node.payload is GraphConstructionValue(checked) {
    return operation(node) == "BRIDGE.rows.to_graph" &&
      index >= 0 &&
      index < node.input_targets.length() &&
      node.input_targets.length() ==
      @graph.construction_node_count(checked) +
      @graph.construction_edge_count(checked)
  }
  if node.payload is RankingValue(_) {
    return operation(node) == "VEC.merge_rankings" &&
      index >= 0 &&
      index < node.input_targets.length()
  }
  if node.payload is GraphTraverseRows(checked) &&
    @graph.traverse_shortest(checked) is Some(_) {
    return operation(node) == "SGA.shortest_path" &&
      node.managed_operation.standalone &&
      index > 0 &&
      index < node.input_targets.length()
  }
  if node.input_targets.length() == 2 && index >= 0 && index < 2 {
    return match node.payload {
      GraphTraverseRows(checked) =>
        index == 1 &&
        operation(node) ==
        (if @graph.traverse_is_reach(checked) {
          "SGA.reachable"
        } else {
          "SGA.traverse"
        })
      GraphSubgraphValue(_) => index == 1 && operation(node) == "SGA.subgraph"
      GraphDeltaValue(checked) =>
        index == 1 &&
        operation(node) == "SGA.apply_delta" &&
        @graph.delta_operation(checked) is @graph.Application(_)
      InnerJoin(_)
      | CrossJoinRows(_)
      | AppendRows(_)
      | SetRows(_)
      | NestRows(_)
      | IntervalJoinRows(_)
      | AsOfJoinRows(_)
      | NearestValue(_) => true
      _ => false
    }
  }
  if index != 0 || node.input_targets.length() != 1 {
    return false
  }
  match node.payload {
    // Both explicit sorting and PRESERVE ORDER consume the exact checked
    // Relation port. This metadata does not supply a byte-generation evaluator:
    // a boundary still requires its exact registered Content or Model provider.
    Serialize(_) | Infer(_) => true
    CalendarValue(checked) =>
      operation(node) == "TEA.calendar.bucket" &&
      @calendar_options.operation(@calendar.options(checked)) == Bucket
    EventValue(_) =>
      operation(node) == "BRIDGE.rows.to_events" ||
      (
        operation(node) == "TEA.window.session_assign" &&
        @carrier.kind(node.output_carrier) == @carrier.RelationKind
      )
    VectorValue(_) => operation(node) == "BRIDGE.rows.to_vectors"
    PoolValue(_) => operation(node) == "VEC.pool"
    Where(_)
    | Derive(_)
    | Select(_)
    | Sort(_)
    | Limit(_)
    | TopK(_)
    | TopKBy(_)
    | Distinct(_)
    | Dedupe(_)
    | CountGroup(_)
    | RowWindow(_)
    | Watermark(_)
    | Lag(_)
    | JsonPick(_) => true
    Pivot(_)
    | Unpivot(_)
    | Unnest(_)
    | WindowGroup(_)
    | Analytic(_)
    | SequenceRows(_) => true
    AssertRows(_) =>
      operation(node) == "REL.assert_all" ||
      operation(node) == "REL.assert_unique"
    _ => false
  }
}

///|
pub fn node_input_step(node : PreparedNode, index : Int32) -> Int32? {
  match node_input_target(node, index) {
    Some(@pipeline.Step(step)) => Some(step)
    _ => None
  }
}

///|
pub fn node_output_schema(node : PreparedNode) -> @schema.Schema {
  node.output_schema.unwrap()
}

///|
/// Relation schema when this node produces a Relation. Other Carrier kinds do
/// not acquire a synthetic row schema at the shared lowering boundary.
pub fn node_relation_schema(node : PreparedNode) -> @schema.Schema? {
  node.output_schema
}

///|
/// Exact checked Carrier produced by this node. Lowering retains the typed
/// result instead of reconstructing Carrier roles from an operation name.
pub fn node_output_carrier(node : PreparedNode) -> @carrier.Carrier {
  node.output_carrier
}

///|
pub fn preparation_schema_at(
  prepared : Prepared,
  target : @pipeline.Target,
) -> @schema.Schema? {
  match target {
    Input(index) => prepared.input_schemas.get(index).unwrap_or(None)
    Step(index) => prepared.nodes.get(index).bind(node => node.output_schema)
  }
}

///|
/// Exact checked Carrier at a prepared semantic port.
pub fn preparation_carrier_at(
  prepared : Prepared,
  target : @pipeline.Target,
) -> @carrier.Carrier? {
  match target {
    Input(index) => prepared.input_carriers.get(index)
    Step(index) => prepared.nodes.get(index).map(node => node.output_carrier)
  }
}

///|
/// Final output of the finite single-output sequence profile. An empty sequence
/// passes its first input through; an input-free empty preparation has no port.
pub fn preparation_output_target(prepared : Prepared) -> @pipeline.Target? {
  if !prepared.nodes.is_empty() {
    Some(@pipeline.Step(prepared.nodes.length() - 1))
  } else if !prepared.input_carriers.is_empty() {
    Some(@pipeline.Input(0))
  } else {
    None
  }
}

///|
/// Original input score assertions, before downstream metadata transfer.
pub fn preparation_input_ranking(
  prepared : Prepared,
  index : Int32,
) -> @evidence.RankingInput? {
  @pipeline.ranking_evidence(prepared.owner, @pipeline.Input(index))
}
