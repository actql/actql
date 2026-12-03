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
/// A split task is legal only when a registered portable candidate can execute
/// this exact checked occurrence on its own. Other carrier pipelines remain
/// fused; this rule does not depend on the neighboring operation's name.
pub fn node_supports_selected_managed_execution(node : PreparedNode) -> Bool {
  match node.payload {
    // The installed Content family executes this exact boundary with an
    // immutable Relation input. Selection still requires that actual provider;
    // this does not make generation a portable AoA Relation kernel.
    Serialize(_) => true
    CalendarValue(checked) =>
      match @calendar_options.operation(@calendar.options(checked)) {
        Series => operation(node) == "TEA.calendar.series"
        Bucket => operation(node) == "TEA.calendar.bucket"
      }
    Values(_) | InnerJoin(_) | CrossJoinRows(_) | AppendRows(_) | SetRows(_) =>
      true
    GraphConstructionValue(_) => operation(node) == "BRIDGE.rows.to_graph"
    GraphTraverseRows(checked) =>
      operation(node) ==
      (if @graph.traverse_shortest(checked) is Some(_) {
        "SGA.shortest_path"
      } else if @graph.traverse_is_reach(checked) {
        "SGA.reachable"
      } else {
        "SGA.traverse"
      }) &&
      (
        (if @graph.traverse_shortest(checked) is Some(shortest) {
          let relation = fn(selector) {
            if @graph.selector_form(selector) is @graph.RelationIds(..) {
              1
            } else {
              0
            }
          }
          node.input_targets.length() ==
          1 +
          relation(@graph.shortest_starts(shortest)) +
          relation(@graph.shortest_targets(shortest))
        } else {
          false
        }) ||
        (
          @graph.traverse_shortest(checked) is None &&
          (
            node.input_targets.length() == 2 ||
            (
              @graph.traverse_emission(checked) == @graph.TraversedNodes &&
              node.input_targets.length() == 1
            )
          )
        )
      )
    GraphSubgraphValue(_) => operation(node) == "SGA.subgraph"
    GraphMatchRows(_) =>
      operation(node) == "SGA.match_nodes" ||
      operation(node) == "SGA.match_edges"
    GraphBoundsRows(_) => operation(node) == "SGA.bounds_check"
    GraphDegreeRows(_) => operation(node) == "SGA.degree_metrics"
    GraphEqualityRows(_) => operation(node) == "SGA.equal"
    GraphNormalizeValue(_) => operation(node) == "SGA.normalize"
    GraphUnionValue(checked) =>
      operation(node) ==
      (if @graph.union_is_graft(checked) {
        "SGA.graft"
      } else {
        "SGA.union_structural"
      }) &&
      node.input_targets.length() == @graph.union_input_count(checked)
    GraphMeanValue(checked) =>
      operation(node) == "SGA.mean_structural" &&
      node.input_targets.length() ==
      @graph.mean_sample_count(@graph.checked_mean_options(checked))
    GraphSubtractionValue(_) =>
      operation(node) == "SGA.diff_structural" &&
      node.input_targets.length() == 2
    GraphComponentsRows(_) => operation(node) == "SGA.components"
    GraphDeltaValue(checked) =>
      match @graph.delta_operation(checked) {
        @graph.Application(_) => operation(node) == "SGA.apply_delta"
        @graph.Difference => operation(node) == "SGA.diff"
      }
    VectorValue(_) =>
      operation(node) == "BRIDGE.rows.to_vectors" ||
      operation(node) == "VEC.normalize_l2" ||
      operation(node) == "VEC.score_sort"
    NearestValue(_) => true
    PoolValue(_) => operation(node) == "VEC.pool"
    RankingValue(_) => operation(node) == "VEC.merge_rankings"
    EventValue(_) =>
      operation(node) == "BRIDGE.rows.to_events" ||
      operation(node) == "TEA.watermark.label" ||
      operation(node) == "TEA.dedupe" ||
      operation(node) == "TEA.window.session_assign"
    SequenceRows(_) => operation(node) == "TEA.sequence.match"
    AsOfJoinRows(_) => operation(node) == "TEA.join.asof"
    RowWindow(_) => true
    CarrierProjection(_) =>
      operation(node) == "BRIDGE.events.to_rows" ||
      operation(node) == "BRIDGE.vectors.to_rows" ||
      operation(node) == "BRIDGE.graph.to_node_rows" ||
      operation(node) == "BRIDGE.graph.to_edge_rows"
    Where(_)
    | Derive(_)
    | Select(_)
    | Sort(_)
    | Limit(_)
    | TopK(_)
    | TopKBy(_)
    | Distinct(_)
    | Dedupe(_) => true
    Watermark(_) | Lag(_) | Pivot(_) | Unpivot(_) | Unnest(_) | JsonPick(_) =>
      true
    // Both exact count and general group descriptors have an existing
    // selected provider. Its complete kernel/context/numeric checks remain
    // authoritative when admitting the concrete execution candidate.
    CountGroup(_) => true
    AssertRows(_) =>
      operation(node) == "REL.assert_all" ||
      operation(node) == "REL.assert_unique"
    _ => false
  }
}

///|
/// A one-step fused prefix and its first selected consumer share a checked
/// managed handoff only where both existing providers preserve the exact view.
pub fn node_supports_bounded_managed_prefix(
  node : PreparedNode,
  consumer : PreparedNode,
) -> Bool {
  match (node.payload, consumer.payload) {
    (Values(_), Where(_))
    | (Values(_), Derive(_))
    | (Values(_), Distinct(_))
    | (Values(_), Dedupe(_))
    | (Values(_), Select(_))
    | (Values(_), Sort(_))
    | (Values(_), Limit(_))
    | (Values(_), RowWindow(_))
    | (Values(_), Watermark(_))
    | (Values(_), Lag(_))
    | (Values(_), Pivot(_))
    | (Values(_), Analytic(_))
    | (Values(_), Unpivot(_))
    | (Values(_), Unnest(_))
    | (Values(_), JsonPick(_))
    | (Values(_), CountGroup(_))
    | (RankingValue(_), Where(_))
    | (RankingValue(_), Derive(_))
    | (RankingValue(_), Select(_))
    | (RankingValue(_), Sort(_))
    | (NearestValue(_), Where(_))
    | (NearestValue(_), Derive(_))
    | (NearestValue(_), Select(_))
    | (CrossJoinRows(_), _) => true
    (Values(_), AssertRows(_)) =>
      operation(consumer) == "REL.assert_all" ||
      operation(consumer) == "REL.assert_unique"
    _ => false
  }
}

///|
/// Preserve an established fused Carrier provider when no later Relation
/// consumer needs the selected-view handoff. Selection is still decided
/// before execution, never as a retry after a provider failure.
pub fn node_prefers_fused_without_relation_consumer(
  node : PreparedNode,
) -> Bool {
  match node.payload {
    GraphMatchRows(_) =>
      operation(node) == "SGA.match_nodes" ||
      operation(node) == "SGA.match_edges"
    EventValue(_) =>
      operation(node) == "TEA.watermark.label" ||
      operation(node) == "TEA.dedupe" ||
      operation(node) == "TEA.window.session_assign"
    RowWindow(_) =>
      operation(node) == "TEA.window.fixed_label" ||
      operation(node) == "TEA.window.sliding_assign"
    VectorValue(_) => operation(node) == "VEC.normalize_l2"
    NearestValue(_) => true
    CarrierProjection(_) => operation(node) == "BRIDGE.vectors.to_rows"
    _ => false
  }
}

///|
/// This selected Carrier-to-Carrier step owns an independently retained
/// generation even when the following row consumer normally prefers fusion.
/// Other families keep their existing fused choice until their own handoff is
/// registered and tested.
pub fn node_can_split_carrier_transform(node : PreparedNode) -> Bool {
  (
    node.payload is GraphMeanValue(_) &&
    operation(node) == "SGA.mean_structural"
  ) ||
  (node.payload is GraphNormalizeValue(_) && operation(node) == "SGA.normalize") ||
  (
    node.payload is GraphUnionValue(checked) &&
    operation(node) ==
    (if @graph.union_is_graft(checked) {
      "SGA.graft"
    } else {
      "SGA.union_structural"
    })
  ) ||
  (
    node.payload is GraphSubtractionValue(_) &&
    operation(node) == "SGA.diff_structural"
  ) ||
  (
    node.payload is GraphDeltaValue(checked) &&
    operation(node) == "SGA.apply_delta" &&
    @graph.delta_operation(checked) is @graph.Application(_)
  )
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
      node_supports_selected_managed_execution(node) &&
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
